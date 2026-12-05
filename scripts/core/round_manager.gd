class_name RoundManager
extends RefCounted
## Una ronda: reparto, apuestas y bazas. No conoce la UI ni el flujo de estados.

var round_number: int  # 1-based
var cards_per_player: int
var hand_seat: int
var players: Array[PlayerData]
var deck: Deck
## IDs de jugador empezando por la mano. Define el orden de apuestas y quién abre
## la primera baza. (Ya no desempata: en un empate gana la carta jugada primero.)
var priority_order: Array[int] = []
var current_trick: Trick = null
var tricks_played: int = 0
var last_trick_winner_id: int = -1
var trick_history: Array = []  # [{ "winner_id": int, "plays": Array }]
var _bids_in_order: Array[int] = []


func _init(p_round_number: int, p_players: Array[PlayerData], p_hand_seat: int, p_deck: Deck) -> void:
	round_number = p_round_number
	cards_per_player = GameConfig.cards_for_round(p_round_number)
	players = p_players
	hand_seat = p_hand_seat
	deck = p_deck
	priority_order = order_from_seat(players, hand_seat)
	for p in players:
		p.reset_for_round()


## IDs de jugador en orden de asiento a partir de `seat` (módulo seguro).
static func order_from_seat(p_players: Array[PlayerData], seat: int) -> Array[int]:
	var order: Array[int] = []
	var n: int = p_players.size()
	for i in n:
		order.append(p_players[(seat + i) % n].id)
	return order


func get_player(player_id: int) -> PlayerData:
	for p in players:
		if p.id == player_id:
			return p
	return null


func shuffle_deck(config: GameConfig) -> void:
	deck.build(config)
	deck.shuffle()


## Devuelve "" o un mensaje de error.
func deal() -> String:
	var hands: Array = deck.deal(players.size(), cards_per_player)
	if hands.is_empty():
		return "No hay cartas suficientes en el mazo."
	for i in players.size():
		players[i].hand = hands[i]
	return ""


# ---- Apuestas ----

func next_bidder_id() -> int:
	if bidding_complete():
		return -1
	return priority_order[_bids_in_order.size()]


func bidding_complete() -> bool:
	return _bids_in_order.size() == players.size()


## Los jugadores apuestan en orden desde la mano. Devuelve "" o el motivo del rechazo.
func submit_bid(player_id: int, bid: int) -> String:
	if bidding_complete():
		return "Las apuestas ya están completas."
	if player_id != next_bidder_id():
		return "No es el turno de apostar de este jugador."
	var err: String = BiddingRules.validate_bid_range(bid, cards_per_player)
	if err != "":
		return err
	var is_last: bool = _bids_in_order.size() == players.size() - 1
	if is_last:
		var all_bids: Array = _collect_bids()
		all_bids.append(bid)
		err = BiddingRules.validate_totals(all_bids, cards_per_player)
		if err != "":
			return err
	get_player(player_id).bid = bid
	_bids_in_order.append(player_id)
	return ""


func _collect_bids() -> Array:
	var bids: Array = []
	for pid in _bids_in_order:
		bids.append(get_player(pid).bid)
	return bids


func all_bids() -> Array:
	return _collect_bids()


# ---- Bazas ----

## La mano abre la primera baza; luego abre quien ganó la anterior.
func start_trick() -> void:
	var leader_id: int = priority_order[0] if last_trick_winner_id == -1 else last_trick_winner_id
	var leader_seat: int = _seat_of(leader_id)
	current_trick = Trick.new(order_from_seat(players, leader_seat))
	_refresh_turn_flags()


func _seat_of(player_id: int) -> int:
	for i in players.size():
		if players[i].id == player_id:
			return i
	push_error("Jugador inexistente: %d" % player_id)
	return 0


func current_player_id() -> int:
	if current_trick == null:
		return -1
	return current_trick.current_player_id()


func _refresh_turn_flags() -> void:
	var current: int = current_player_id()
	for p in players:
		p.is_current_turn = (p.id == current)


## Devuelve "" o un mensaje de error. Valida turno, carta en mano y jugada única.
func play_card(player_id: int, card_id: int) -> String:
	if current_trick == null or current_trick.is_complete():
		return "No hay una baza en curso."
	var player: PlayerData = get_player(player_id)
	if player == null:
		return "Jugador inexistente."
	var card: CardData = player.find_card(card_id)
	if card == null:
		return "Esa carta no está en la mano del jugador."
	var err: String = current_trick.play(player_id, card)
	if err != "":
		return err
	player.remove_card(card_id)
	_refresh_turn_flags()
	return ""


func is_trick_complete() -> bool:
	return current_trick != null and current_trick.is_complete()


## Resuelve la baza completa, suma la baza al ganador y devuelve su ID.
func resolve_trick() -> int:
	if not is_trick_complete():
		return -1
	var winner_id: int = current_trick.resolve()
	get_player(winner_id).tricks_won += 1
	trick_history.append({"winner_id": winner_id, "plays": current_trick.plays.duplicate()})
	tricks_played += 1
	last_trick_winner_id = winner_id
	for p in players:
		p.is_current_turn = false
	return winner_id


func is_over() -> bool:
	return tricks_played >= cards_per_player
