class_name NetClient
extends Node
## Conexión WebSocket con el servidor online. Si se corta (por ejemplo, el celular
## bloqueó la pantalla), reintenta sola mientras `keep_connected` sea true.

signal message_received(msg: Dictionary)
## true al conectar (también al reconectar), false al perder la conexión.
signal connection_changed(connected: bool)

## Dirección del servidor publicado en Render (ver bazas_servidor/README.md).
const PRODUCTION_URL := "wss://bazas.onrender.com"
const LOCAL_URL := "ws://localhost:%d" % NetProtocol.DEFAULT_PORT
const RETRY_SECONDS := 2.0
const PING_SECONDS := 5.0
## Si no llega nada del servidor en este tiempo, la conexión está muerta aunque
## figure abierta (pasa en celulares al volver de otra app): se reconecta.
const DEAD_SECONDS := 15.0
## Al volver al juego (desde WhatsApp, por ejemplo) el servidor tiene este tiempo
## para contestar un ping; si no contesta, se reconecta enseguida.
const WAKE_CHECK_SECONDS := 4.0

var url: String = ""
var keep_connected: bool = false
var _ws: WebSocketPeer = null
var _open: bool = false
var _retry_in: float = -1.0
var _ping_in: float = PING_SECONDS
## Segundos desde el último mensaje recibido.
var _silent_for: float = 0.0
var _last_wall: float = 0.0


## Dónde está el servidor: --server=URL en la línea de comandos o ?server=URL en la
## página; si no, el local cuando el juego corre en esta compu, y si no, el publicado.
static func default_url() -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--server="):
			return a.trim_prefix("--server=")
	if OS.has_feature("web"):
		var from_page: Variant = JavaScriptBridge.eval(
			"new URLSearchParams(location.search).get('server') || ''")
		if from_page is String and from_page != "":
			return from_page
		var host: Variant = JavaScriptBridge.eval("location.hostname")
		if host is String and (host == "localhost" or host == "127.0.0.1"):
			return LOCAL_URL
		return PRODUCTION_URL
	return LOCAL_URL


func is_open() -> bool:
	return _open


func connect_to_server(p_url: String) -> void:
	url = p_url
	keep_connected = true
	_retry_in = -1.0
	_open_socket()


func disconnect_from_server() -> void:
	keep_connected = false
	if _ws != null:
		_ws.close()
	_ws = null
	if _open:
		_open = false
		connection_changed.emit(false)


func send(msg: Dictionary) -> bool:
	if not _open:
		return false
	return _ws.send_text(NetProtocol.encode(msg)) == OK


func _open_socket() -> void:
	if url == "":
		_retry_in = -1.0
		return
	_ws = WebSocketPeer.new()
	if _ws.connect_to_url(url) != OK:
		_ws = null
		_retry_in = RETRY_SECONDS


func _process(delta: float) -> void:
	if _ws == null:
		if keep_connected and _retry_in >= 0.0:
			_retry_in -= delta
			if _retry_in < 0.0:
				_open_socket()
		return
	_ws.poll()
	match _ws.get_ready_state():
		WebSocketPeer.STATE_OPEN:
			if not _open:
				_open = true
				_ping_in = PING_SECONDS
				_silent_for = 0.0
				connection_changed.emit(true)
			# Si el reloj saltó, la app estuvo congelada (otra app, pantalla bloqueada):
			# ese tiempo no cuenta como silencio, pero hay que comprobar la conexión ya.
			var wall := Time.get_unix_time_from_system()
			if _last_wall > 0.0 and wall - _last_wall > 3.0:
				_wake_check()
			_last_wall = wall
			_silent_for += minf(delta, 1.0)
			while _ws != null and _ws.get_available_packet_count() > 0:
				_silent_for = 0.0
				var msg := NetProtocol.decode(_ws.get_packet().get_string_from_utf8())
				if not msg.is_empty() and msg["t"] != "pong":
					message_received.emit(msg)
			if _ws == null:
				return
			if _silent_for >= DEAD_SECONDS:
				_drop_dead_socket()
				return
			_ping_in -= delta
			if _ping_in <= 0.0:
				_ping_in = PING_SECONDS
				send({"t": "ping"})
		WebSocketPeer.STATE_CLOSED:
			_ws = null
			if _open:
				_open = false
				connection_changed.emit(false)
			if keep_connected:
				_retry_in = RETRY_SECONDS


## La conexión figura abierta pero no responde: se tira y se abre otra. Al
## reconectar, OnlineLobby vuelve a pedir el estado de la sala (rejoin).
func _drop_dead_socket() -> void:
	_ws.close()
	_ws = null
	_open = false
	connection_changed.emit(false)
	if keep_connected:
		_retry_in = 0.0


func _notification(what: int) -> void:
	if what == NOTIFICATION_APPLICATION_FOCUS_IN or what == NOTIFICATION_APPLICATION_RESUMED:
		_wake_check()


## Volvió al juego: comprobar enseguida que la conexión sigue viva.
func _wake_check() -> void:
	if _open:
		send({"t": "ping"})
		_silent_for = maxf(_silent_for, DEAD_SECONDS - WAKE_CHECK_SECONDS)
