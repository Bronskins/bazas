class_name GameServer
extends Node
## Servidor online: acepta conexiones WebSocket, crea salas (NetRoom) y les pasa
## los mensajes. Se ejecuta sin pantalla con scripts/net/server_main.gd.

const MAX_CONNECTIONS := 400
const MAX_ROOMS := 200
const HANDSHAKE_TIMEOUT_MS := 10000
## Una sala sin nadie conectado se borra después de este tiempo.
const ROOM_TTL_MS := 15 * 60 * 1000
## Los clientes mandan "ping" seguido. Si una conexión no manda nada en este
## tiempo, está muerta (pasa con celulares que suspenden el navegador sin cerrar
## el socket): se la cierra para que la sala la vea desconectada.
const SILENT_TIMEOUT_MS := 45000

var _tcp := TCPServer.new()
var _peers: Dictionary = {}  # id -> WebSocketPeer
var _peer_opened_at: Dictionary = {}  # id -> ms (para el tiempo de conexión)
var _peer_last_rx: Dictionary = {}  # id -> ms del último mensaje recibido
var _peer_room: Dictionary = {}  # id -> código de sala
var _rooms: Dictionary = {}  # código -> NetRoom
var _next_peer_id := 1
var _rng := RandomNumberGenerator.new()
var _tick_accum := 0.0


func start(port: int) -> Error:
	_rng.randomize()
	return _tcp.listen(port, "*")


func _process(delta: float) -> void:
	var now := Time.get_ticks_msec()
	while _tcp.is_connection_available():
		var conn := _tcp.take_connection()
		if _peers.size() >= MAX_CONNECTIONS:
			conn.disconnect_from_host()
			continue
		var ws := WebSocketPeer.new()
		ws.accept_stream(conn)
		_peers[_next_peer_id] = ws
		_peer_opened_at[_next_peer_id] = now
		_peer_last_rx[_next_peer_id] = now
		_next_peer_id += 1

	for id in _peers.keys():
		var ws: WebSocketPeer = _peers[id]
		ws.poll()
		# Leer lo recibido antes de mirar el estado: si el cliente mandó "leave" y
		# cerró enseguida, primero hay que procesar el "leave".
		while ws.get_available_packet_count() > 0:
			_peer_last_rx[id] = now
			_on_text(id, ws.get_packet().get_string_from_utf8(), now)
		match ws.get_ready_state():
			WebSocketPeer.STATE_OPEN:
				if now - _peer_last_rx[id] > SILENT_TIMEOUT_MS:
					ws.close()
					_on_closed(id, now)
			WebSocketPeer.STATE_CONNECTING:
				if now - _peer_opened_at[id] > HANDSHAKE_TIMEOUT_MS:
					ws.close()
					_on_closed(id, now)
			WebSocketPeer.STATE_CLOSED:
				_on_closed(id, now)

	_tick_accum += delta
	if _tick_accum >= 1.0:
		_tick_accum = 0.0
		for code in _rooms.keys():
			var room: NetRoom = _rooms[code]
			room.tick(now)
			if room.seats.is_empty() or room.abandoned_for(now, ROOM_TTL_MS):
				_rooms.erase(code)
				print("Sala %s cerrada (%d activas)" % [code, _rooms.size()])


func _send(id: int, msg: Dictionary) -> void:
	var ws: WebSocketPeer = _peers.get(id)
	if ws != null and ws.get_ready_state() == WebSocketPeer.STATE_OPEN:
		ws.send_text(NetProtocol.encode(msg))


func _error(id: int, text: String) -> void:
	_send(id, {"t": "error", "msg": text})


func _on_text(id: int, text: String, now: int) -> void:
	var msg := NetProtocol.decode(text)
	if msg.is_empty():
		return
	var room: NetRoom = _rooms.get(_peer_room.get(id, ""))
	match msg["t"]:
		"ping":
			_send(id, {"t": "pong"})
		"create":
			_leave_current(id, now)
			if _rooms.size() >= MAX_ROOMS:
				_error(id, "El servidor está lleno. Probá en un rato.")
				return
			var code := NetRoom.random_code(_rng)
			while _rooms.has(code):
				code = NetRoom.random_code(_rng)
			room = NetRoom.new(code, _send)
			_rooms[code] = room
			_peer_room[id] = code
			room.add_player(str(msg.get("name", "")), id, NetRoom.random_token(_rng), now)
			print("Sala %s creada (%d activas)" % [code, _rooms.size()])
		"join":
			_leave_current(id, now)
			var code := str(msg.get("code", "")).strip_edges().to_upper()
			room = _rooms.get(code)
			if room == null:
				_error(id, "No existe una sala con el código %s." % code)
				return
			var err := room.add_player(str(msg.get("name", "")), id, NetRoom.random_token(_rng), now)
			if err != "":
				_error(id, err)
				return
			_peer_room[id] = code
		"rejoin":
			var code := str(msg.get("code", "")).to_upper()
			room = _rooms.get(code)
			if room != null and room.rejoin(str(msg.get("token", "")), id, now):
				_peer_room[id] = code
			else:
				_send(id, {"t": "rejoin_failed"})
		"start":
			if room == null:
				_error(id, "No estás en ninguna sala.")
				return
			var err := room.start(id)
			if err != "":
				_error(id, err)
		"ready":
			if room == null:
				return
			var err := room.set_ready(id, bool(msg.get("v", true)))
			if err != "":
				_error(id, err)
		"voice":
			if room != null:
				room.set_voice(id, bool(msg.get("on", true)))
		"rtc":
			if room != null:
				room.relay_rtc(id, int(msg.get("to", -1)), msg.get("d"))
		"bid", "play":
			if room == null:
				return
			var err := room.handle_action(id, msg)
			if err != "":
				_error(id, err)
		"leave":
			_leave_current(id, now)


func _leave_current(id: int, now: int) -> void:
	var room: NetRoom = _rooms.get(_peer_room.get(id, ""))
	if room != null:
		room.leave(id, now)
	_peer_room.erase(id)


## Se cortó la conexión (no es lo mismo que salir con el botón: puede volver).
func _on_closed(id: int, now: int) -> void:
	var room: NetRoom = _rooms.get(_peer_room.get(id, ""))
	if room != null:
		room.on_disconnect(id, now)
	_peer_room.erase(id)
	_peers.erase(id)
	_peer_opened_at.erase(id)
	_peer_last_rx.erase(id)
