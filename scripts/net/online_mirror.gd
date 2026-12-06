class_name OnlineMirror
extends RefCounted
## La copia de la partida online en este dispositivo. Usa el mismo GameManager que
## el juego local, alimentado con lo que manda el servidor:
## - Al empezar cada ronda reemplaza las manos repartidas al azar: la propia por las
##   cartas reales y la de cada rival por cartas "tapadas" (id negativo). Así nunca
##   se conocen las cartas ajenas.
## - Cuando un rival juega una carta, una de sus tapadas pasa a ser esa carta.
##
## Numeración: el servidor numera los asientos desde el anfitrión. Acá se rotan para
## que vos seas siempre el jugador 0 (abajo en pantalla), sin cambiar el orden de juego.

var my_seat: int
var names: Array = []
var n: int
## Ronda (1-based) -> tus cartas de esa ronda.
var hands: Dictionary = {}
## Rondas anteriores a esta se reconstruyen sin tus cartas (reconexión).
var first_known_round: int = 1
## Jugadas recibidas y todavía no aplicadas, ya en numeración local:
## {t:"bid", p, v, auto} o {t:"play", p, card: CardData, auto}.
var queue: Array = []
var connected: Array = []
## true = la IA juega en lugar de ese jugador (se desconectó o salió).
var ai: Array = []


func _init(p_names: Array, p_my_seat: int) -> void:
	names = p_names
	my_seat = p_my_seat
	n = names.size()
	for i in n:
		connected.append(true)
		ai.append(false)


func local_id(seat: int) -> int:
	return (seat - my_seat + n) % n


func server_seat(local: int) -> int:
	return (local + my_seat) % n


## Jugadores para el GameManager local: vos (HUMAN) y el resto (REMOTE).
func make_players() -> Array[PlayerData]:
	var out: Array[PlayerData] = []
	for local in n:
		var type := PlayerData.PlayerType.HUMAN if local == 0 else PlayerData.PlayerType.REMOTE
		out.append(PlayerData.new(local, names[server_seat(local)], type))
	return out


## Config con la mano inicial en el asiento 0 del servidor (en numeración local).
func make_config() -> GameConfig:
	var cfg := GameConfig.new()
	cfg.first_hand_seat = local_id(0)
	return cfg


## Procesa un mensaje del servidor de la partida ("hand", "act", "presence").
func handle_message(msg: Dictionary) -> void:
	match msg.get("t", ""):
		"hand":
			hands[int(msg["round"])] = NetProtocol.cards_from_array(msg["cards"])
		"act":
			queue.append(_to_local(msg["a"], bool(msg.get("auto", false))))
		"presence":
			_set_presence(msg)


## Para reconectar: carga todo lo jugado. Se aplica después con catch_up().
func load_sync(msg: Dictionary) -> void:
	var hand_msg: Dictionary = msg["hand"]
	first_known_round = int(hand_msg["round"])
	handle_message(hand_msg)
	for a in msg["log"]:
		queue.append(_to_local(a, false))
	_set_presence(msg)


func _set_presence(msg: Dictionary) -> void:
	var list: Array = msg.get("connected", [])
	for seat in list.size():
		connected[local_id(seat)] = bool(list[seat])
	var ai_list: Array = msg.get("ai", [])
	for seat in ai_list.size():
		ai[local_id(seat)] = bool(ai_list[seat])


func _to_local(a: Dictionary, auto: bool) -> Dictionary:
	var out := {"t": a["t"], "p": local_id(int(a["p"])), "auto": auto}
	if a["t"] == "bid":
		out["v"] = int(a["v"])
	else:
		out["card"] = NetProtocol.card_from_array(a["c"])
	return out


# ======================================================================
# Aplicar al GameManager local
# ======================================================================

## ¿Ya se pueden poner las manos de esta ronda? (Hace falta tu mano, salvo en
## las rondas anteriores a una reconexión.)
func can_set_hands(round_number: int) -> bool:
	return hands.has(round_number) or round_number < first_known_round


## Reemplaza las manos repartidas por el GameManager local (en SHOW_HAND).
func set_hands(gm: GameManager) -> void:
	var round_number := gm.round_index + 1
	var count := gm.current_round.cards_per_player
	for p in gm.players:
		var hand: Array[CardData] = []
		if p.id == 0 and hands.has(round_number):
			for c in hands[round_number]:
				hand.append(c)
		else:
			for k in count:
				hand.append(_hidden_card(p.id, k))
		p.hand = hand


static func _hidden_card(local: int, k: int) -> CardData:
	return CardData.new(-(local * 100 + k + 1), CardData.Rank.TWO, CardData.Suit.HEARTS)


## La próxima jugada pendiente, si le toca a ese jugador. {} si no hay.
func peek_for(player_id: int) -> Dictionary:
	if queue.is_empty() or queue[0]["p"] != player_id:
		return {}
	return queue[0]


## Aplica la próxima jugada al GameManager local. Devuelve "" o un error (que
## indicaría que la copia se desincronizó del servidor).
func apply_next(gm: GameManager) -> String:
	if queue.is_empty():
		return "No hay jugadas pendientes."
	var a: Dictionary = queue.pop_front()
	if a["t"] == "bid":
		return gm.submit_bid(a["p"], a["v"])
	var card: CardData = a["card"]
	reveal(gm, a["p"], card)
	return gm.play_card(a["p"], card.id)


## Si la carta no está en la mano (era una tapada), reemplaza una tapada por ella.
func reveal(gm: GameManager, player_id: int, card: CardData) -> void:
	var p: PlayerData = gm.players[player_id]
	if p.find_card(card.id) != null:
		return
	for i in p.hand.size():
		if p.hand[i].id < 0:
			p.hand[i] = card
			return
	p.hand.append(card)  # no debería pasar: el servidor ya validó la jugada


## Aplica todo lo que se pueda sin animaciones. Lo usan la reconexión y los tests.
## Devuelve "" o el primer error.
func catch_up(gm: GameManager) -> String:
	while true:
		match gm.state:
			GameManager.State.SHOW_HAND:
				if not can_set_hands(gm.round_index + 1):
					return ""
				set_hands(gm)
				gm.confirm_hand_seen()
			GameManager.State.BIDDING, GameManager.State.PLAYER_TURN:
				if queue.is_empty():
					return ""
				var err := apply_next(gm)
				if err != "":
					return err
			GameManager.State.TRICK_WINNER:
				gm.continue_after_trick()
			GameManager.State.ROUND_SCORE:
				gm.continue_to_next_round()
			_:
				return ""
	return ""
