class_name NetRoom
extends RefCounted
## Una sala online, del lado del servidor. Tiene la partida "real" (GameManager):
## reparte, valida cada jugada y se la reenvía a todos. A cada jugador le manda
## solo su propia mano. No sabe nada de sockets: para enviar llama a `send`.
##
## Asiento = índice en `seats`, en orden de juego. El que crea la sala es el
## anfitrión: es el único que puede empezar la partida.

enum Phase { LOBBY, PLAYING, FINISHED }

## Si alguien se desconecta en plena partida y no vuelve en este tiempo, la IA toma
## su lugar (se avisa a todos). Si vuelve, retoma su lugar. Si sale con el botón,
## la IA lo reemplaza enseguida.
const AI_TAKEOVER_MS := 15000
## En la sala de espera, si alguien pierde la conexión (por ejemplo, salió del
## navegador para mandar el código por WhatsApp) se le guarda el lugar este tiempo.
const LOBBY_GRACE_MS := 3 * 60 * 1000
const CODE_LETTERS := "ABCDEFGHJKLMNPQRSTUVWXYZ"  # sin I ni O, que se confunden
## Chat de voz: tamaño máximo de un mensaje entre navegadores (oferta, respuesta o candidato).
const MAX_RTC_SIZE := 12000

var code: String
var phase: Phase = Phase.LOBBY
## Un asiento: { name, token, peer (-1 = desconectado), since (ms del último cambio),
## ai (true = la IA juega en su lugar), ready (en la sala de espera: tocó "Estoy listo"),
## vid (id de voz: fijo aunque cambien los asientos), voice (está en el chat de voz) }
var seats: Array[Dictionary] = []
var _next_vid: int = 1
var host: int = 0
var gm: GameManager = null
## Todas las jugadas de la partida en curso, en orden (para reconectar).
var action_log: Array = []
## Mano de cada asiento al empezar la ronda actual (para reconectar).
var round_hands: Array = []
## send.call(peer_id: int, msg: Dictionary)
var send: Callable
var _deck_seed: int


func _init(p_code: String, p_send: Callable, deck_seed: int = -1) -> void:
	code = p_code
	send = p_send
	_deck_seed = deck_seed


static func random_code(rng: RandomNumberGenerator) -> String:
	var s := ""
	for i in 4:
		s += CODE_LETTERS[rng.randi_range(0, CODE_LETTERS.length() - 1)]
	return s


static func random_token(rng: RandomNumberGenerator) -> String:
	return "%08x%08x" % [rng.randi(), rng.randi()]


# ======================================================================
# Entrar, salir y reconectar
# ======================================================================

## Devuelve "" o el motivo del rechazo.
func add_player(player_name: String, peer: int, token: String, now: int) -> String:
	if phase != Phase.LOBBY:
		return "La partida de esta sala ya empezó."
	if seats.size() >= GameConfig.MAX_PLAYERS:
		return "La sala está llena (máximo %d)." % GameConfig.MAX_PLAYERS
	seats.append({"name": _unique_name(player_name), "token": token, "peer": peer, "since": now,
		"ai": false, "ready": false, "vid": _next_vid, "voice": false})
	_next_vid += 1
	send.call(peer, {"t": "joined", "code": code, "token": token})
	_broadcast_lobby()
	return ""


## Vuelve a asociar un asiento con una conexión nueva. Devuelve false si el token no es de esta sala.
func rejoin(token: String, peer: int, now: int) -> bool:
	var seat := _seat_of_token(token)
	if seat < 0:
		return false
	var was_offline: bool = seats[seat]["peer"] < 0
	seats[seat]["peer"] = peer
	seats[seat]["since"] = now
	# Conexión nueva: su voz arranca de cero (el cliente vuelve a pedir entrar).
	_set_voice_flag(seat, false)
	send.call(peer, {"t": "joined", "code": code, "token": token})
	if phase == Phase.LOBBY:
		_broadcast_lobby()
		return true
	if seats[seat]["ai"]:
		seats[seat]["ai"] = false
		_notice("%s volvió y retoma su lugar." % seats[seat]["name"], seat)
	elif was_offline:
		_notice("%s volvió." % seats[seat]["name"], seat)
	send.call(peer, _sync_message(seat))
	_broadcast_presence()
	return true


## Se cortó la conexión. Se guarda el asiento: en la sala de espera, hasta
## LOBBY_GRACE_MS; en partida, si no vuelve en AI_TAKEOVER_MS juega la IA (ver tick).
func on_disconnect(peer: int, now: int) -> void:
	var seat := _seat_of_peer(peer)
	if seat < 0:
		return
	seats[seat]["peer"] = -1
	seats[seat]["since"] = now
	_set_voice_flag(seat, false)
	if phase == Phase.LOBBY:
		_broadcast_lobby()
		return
	if phase == Phase.PLAYING:
		_notice("%s perdió la conexión. Si no vuelve en %d segundos, la IA juega en su lugar." % [
			seats[seat]["name"], AI_TAKEOVER_MS / 1000])
	_broadcast_presence()


## El jugador sale con el botón. En partida, la IA lo reemplaza enseguida.
func leave(peer: int, now: int) -> void:
	var seat := _seat_of_peer(peer)
	if seat < 0:
		return
	if phase == Phase.LOBBY:
		_remove_seat(seat)  # salió a propósito: se libera el lugar
		return
	if phase == Phase.FINISHED:
		on_disconnect(peer, now)  # la revancha deja afuera a los desconectados
		return
	seats[seat]["peer"] = -1
	seats[seat]["since"] = now
	seats[seat]["ai"] = true
	_set_voice_flag(seat, false)
	_notice("%s salió de la partida. La IA juega en su lugar." % seats[seat]["name"])
	_broadcast_presence()
	_run_ai_seats()


## Sala de espera: el jugador marca (o desmarca) que está listo para empezar.
func set_ready(peer: int, value: bool) -> String:
	var seat := _seat_of_peer(peer)
	if seat < 0:
		return "No estás en esta sala."
	if phase != Phase.LOBBY:
		return ""
	seats[seat]["ready"] = value
	_broadcast_lobby()
	return ""


## Nombres de los que todavía no están listos (o no están conectados). El
## anfitrión no cuenta: él decide cuándo empezar.
func not_ready_names() -> Array:
	var out: Array = []
	for i in seats.size():
		if i != host and (not seats[i]["ready"] or seats[i]["peer"] < 0):
			out.append(seats[i]["name"])
	return out


## Chat de voz: el jugador entra (on = true) o sale de la voz.
func set_voice(peer: int, on: bool) -> void:
	var seat := _seat_of_peer(peer)
	if seat >= 0:
		_set_voice_flag(seat, on, true)


## Chat de voz: pasa un mensaje de un navegador a otro (para que se conecten
## directo entre ellos). Solo entre jugadores de esta sala que están en la voz.
func relay_rtc(peer: int, to_vid: int, data: Variant) -> void:
	var seat := _seat_of_peer(peer)
	if seat < 0 or not seats[seat]["voice"] or not data is String or data.length() > MAX_RTC_SIZE:
		return
	for s in seats:
		if s["vid"] == to_vid and s["voice"] and s["peer"] >= 0:
			send.call(s["peer"], {"t": "rtc", "from": seats[seat]["vid"], "d": data})
			return


func has_peer(peer: int) -> bool:
	return _seat_of_peer(peer) >= 0


## Nadie conectado desde hace más de `ms`.
func abandoned_for(now: int, ms: int) -> bool:
	for s in seats:
		if s["peer"] >= 0 or now - s["since"] < ms:
			return false
	return true


# ======================================================================
# Partida
# ======================================================================

## Devuelve "" o el motivo del rechazo.
func start(peer: int) -> String:
	var seat := _seat_of_peer(peer)
	if seat < 0:
		return "No estás en esta sala."
	if phase == Phase.PLAYING:
		return "La partida ya empezó."
	if seat != host:
		return "Solo %s puede empezar la partida." % seats[host]["name"]
	if phase == Phase.FINISHED:
		# Revancha: quedan los que siguen conectados.
		for i in range(seats.size() - 1, -1, -1):
			if seats[i]["peer"] < 0:
				_remove_seat(i)
	if seats.size() < GameConfig.MIN_PLAYERS:
		return "Hacen falta al menos %d jugadores." % GameConfig.MIN_PLAYERS
	if phase == Phase.LOBBY:
		var waiting := not_ready_names()
		if not waiting.is_empty():
			return "Falta que estén listos: %s." % ", ".join(waiting)
	var players: Array[PlayerData] = []
	for i in seats.size():
		seats[i]["ai"] = false
		seats[i]["ready"] = false
		players.append(PlayerData.new(i, seats[i]["name"], PlayerData.PlayerType.HUMAN))
	gm = GameManager.new(GameConfig.new(), _deck_seed)
	var err := gm.start_game(players)
	if err != "":
		gm = null
		return err
	phase = Phase.PLAYING
	action_log.clear()
	var names := _names()
	for i in seats.size():
		_send_seat(i, {"t": "start", "names": names, "seat": i})
	_advance()
	_broadcast_presence()
	return ""


## Una apuesta o una carta de un jugador. Devuelve "" o el motivo del rechazo.
func handle_action(peer: int, msg: Dictionary) -> String:
	var seat := _seat_of_peer(peer)
	if seat < 0:
		return "No estás en esta sala."
	if phase != Phase.PLAYING:
		return "No hay una partida en curso."
	var err := "Acción desconocida."
	match msg.get("t", ""):
		"bid":
			err = _apply_bid(seat, int(msg.get("v", -1)), false)
		"play":
			err = _apply_play(seat, int(msg.get("c", -1)), false)
	if err == "":
		_run_ai_seats()
	return err


## Llamar seguido (por ejemplo, cada segundo): la IA toma el lugar de quien está
## desconectado hace rato, y juega si le toca.
func tick(now: int) -> void:
	if phase == Phase.LOBBY:
		# Sala de espera: se libera el lugar de quien no volvió a tiempo.
		for i in range(seats.size() - 1, -1, -1):
			if seats[i]["peer"] < 0 and now - seats[i]["since"] >= LOBBY_GRACE_MS:
				_remove_seat(i)
		return
	if phase != Phase.PLAYING:
		return
	var changed := false
	for s in seats:
		if s["peer"] < 0 and not s["ai"] and now - s["since"] >= AI_TAKEOVER_MS:
			s["ai"] = true
			changed = true
			_notice("%s no volvió. La IA juega en su lugar hasta que vuelva." % s["name"])
	if changed:
		_broadcast_presence()
	_run_ai_seats()


## Mientras le toque a un asiento manejado por la IA, juega la IA. No lo hace si
## no queda nadie conectado (la partida espera a que vuelva alguien).
func _run_ai_seats() -> void:
	if not seats.any(func(s: Dictionary) -> bool: return s["peer"] >= 0):
		return
	var guard := 0
	while phase == Phase.PLAYING and guard < 10000:
		var actor := _current_actor()
		if actor < 0 or not seats[actor]["ai"]:
			return
		auto_play(actor)
		guard += 1


## Juega con la IA por ese asiento (solo si le toca).
func auto_play(seat: int) -> void:
	if seat != _current_actor():
		return
	var p: PlayerData = gm.players[seat]
	p.type = PlayerData.PlayerType.AI
	var was_bidding := gm.state == GameManager.State.BIDDING
	var ok := GameController.new(gm).step()
	p.type = PlayerData.PlayerType.HUMAN
	if not ok:
		return
	if was_bidding:
		_record({"t": "bid", "p": seat, "v": p.bid}, true)
	else:
		var last: Dictionary = gm.current_round.current_trick.plays.back()
		_record({"t": "play", "p": seat, "c": NetProtocol.card_to_array(last["card"])}, true)
	_advance()


func _apply_bid(seat: int, bid: int, auto: bool) -> String:
	if gm.state != GameManager.State.BIDDING or gm.current_round.next_bidder_id() != seat:
		return "No es tu turno de apostar."
	var err := gm.submit_bid(seat, bid)
	if err != "":
		return err
	_record({"t": "bid", "p": seat, "v": bid}, auto)
	_advance()
	return ""


func _apply_play(seat: int, card_id: int, auto: bool) -> String:
	if gm.current_player_id() != seat:
		return "No es tu turno."
	var card: CardData = gm.players[seat].find_card(card_id)
	if card == null:
		return "Esa carta no está en tu mano."
	var err := gm.play_card(seat, card_id)
	if err != "":
		return err
	_record({"t": "play", "p": seat, "c": NetProtocol.card_to_array(card)}, auto)
	_advance()
	return ""


func _record(action: Dictionary, auto: bool) -> void:
	action_log.append(action)
	_broadcast({"t": "act", "a": action, "auto": auto})


## Avanza solo por los pasos que no necesitan a nadie: mostrar la mano, cerrar
## la baza y pasar de ronda. Se detiene cuando alguien tiene que apostar o jugar.
func _advance() -> void:
	while true:
		match gm.state:
			GameManager.State.SHOW_HAND:
				round_hands.clear()
				for p in gm.players:
					round_hands.append(p.hand.duplicate())
				for i in seats.size():
					_send_seat(i, _hand_message(i))
				gm.confirm_hand_seen()
			GameManager.State.TRICK_WINNER:
				gm.continue_after_trick()
			GameManager.State.ROUND_SCORE:
				gm.continue_to_next_round()
			GameManager.State.GAME_END:
				phase = Phase.FINISHED
				return
			_:
				return


## Asiento al que le toca apostar o jugar, o -1.
func _current_actor() -> int:
	if gm == null:
		return -1
	if gm.state == GameManager.State.BIDDING:
		return gm.current_round.next_bidder_id()
	if gm.state == GameManager.State.PLAYER_TURN:
		return gm.current_player_id()
	return -1


# ======================================================================
# Mensajes
# ======================================================================

func _hand_message(seat: int) -> Dictionary:
	var cards: Array[CardData] = []
	if seat < round_hands.size():
		cards.assign(round_hands[seat])
	return {"t": "hand", "round": gm.round_index + 1, "cards": NetProtocol.cards_to_array(cards)}


func _sync_message(seat: int) -> Dictionary:
	return {
		"t": "sync", "names": _names(), "seat": seat, "log": action_log,
		"hand": _hand_message(seat), "connected": _connected(), "ai": _ai_flags(),
	}


func _broadcast_lobby() -> void:
	var list: Array = []
	for s in seats:
		list.append({"name": s["name"], "connected": s["peer"] >= 0, "ready": s["ready"]})
	for i in seats.size():
		_send_seat(i, {"t": "lobby", "players": list, "host": host, "you": i})


## force: mandar la lista aunque no haya cambiado (el que entra la necesita).
func _set_voice_flag(seat: int, on: bool, force: bool = false) -> void:
	if seats[seat]["voice"] == on and not force:
		return
	seats[seat]["voice"] = on
	_broadcast_voice()


## A cada uno en la voz: quiénes están en la voz (id y nombre) y cuál es su propio id.
func _broadcast_voice() -> void:
	var list: Array = []
	for s in seats:
		if s["voice"] and s["peer"] >= 0:
			list.append({"v": s["vid"], "n": s["name"]})
	for s in seats:
		if s["voice"] and s["peer"] >= 0:
			send.call(s["peer"], {"t": "voice", "you": s["vid"], "peers": list})


func _broadcast_presence() -> void:
	_broadcast({"t": "presence", "connected": _connected(), "ai": _ai_flags()})


## Aviso para mostrar a los jugadores (salvo a `except`, que es de quien se habla).
func _notice(text: String, except: int = -1) -> void:
	for i in seats.size():
		if i != except:
			_send_seat(i, {"t": "notice", "msg": text})


func _broadcast(msg: Dictionary) -> void:
	for i in seats.size():
		_send_seat(i, msg)


func _send_seat(seat: int, msg: Dictionary) -> void:
	var peer: int = seats[seat]["peer"]
	if peer >= 0:
		send.call(peer, msg)


# ======================================================================
# Utilidades
# ======================================================================

func _remove_seat(seat: int) -> void:
	var had_voice: bool = seats[seat]["voice"]
	seats.remove_at(seat)
	if had_voice:
		_broadcast_voice()
	if seat == host:
		host = 0  # si se va el anfitrión, pasa a serlo el primero de la lista
	elif seat < host:
		host -= 1
	_broadcast_lobby()


func _names() -> Array:
	var out: Array = []
	for s in seats:
		out.append(s["name"])
	return out


func _connected() -> Array:
	var out: Array = []
	for s in seats:
		out.append(s["peer"] >= 0)
	return out


func _ai_flags() -> Array:
	var out: Array = []
	for s in seats:
		out.append(s["ai"])
	return out


func _seat_of_peer(peer: int) -> int:
	for i in seats.size():
		if seats[i]["peer"] == peer:
			return i
	return -1


func _seat_of_token(token: String) -> int:
	for i in seats.size():
		if seats[i]["token"] == token:
			return i
	return -1


## Si el nombre ya está en la sala, le agrega un número ("Pablo 2").
func _unique_name(wanted: String) -> String:
	var base := wanted.strip_edges().left(12)
	if base == "":
		base = "Jugador"
	var taken: Array = _names().map(func(n: String) -> String: return n.to_lower())
	if not taken.has(base.to_lower()):
		return base
	var k := 2
	while taken.has(("%s %d" % [base, k]).to_lower()):
		k += 1
	return "%s %d" % [base, k]
