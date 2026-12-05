class_name GameManager
extends RefCounted
## Máquina de estados de la partida (documento, sección 19). Solo lógica:
## la UI y la IA llaman a estos métodos y escuchan las señales.
## NOTA: no registrar como Autoload con el nombre "GameManager" (choca con class_name);
## instanciar con GameManager.new() desde la escena principal.

signal state_changed(old_state: State, new_state: State)
signal round_scored(results: Array)
signal game_finished(ranking: Array)

enum State {
	MENU, SETUP, ROUND_START, SHUFFLE, DEAL, SHOW_HAND, BIDDING,
	BIDDING_VALIDATION, TRICK_START, PLAYER_TURN, TRICK_RESOLUTION,
	TRICK_WINNER, ROUND_END, ROUND_SCORE, NEXT_ROUND, GAME_END,
}

## Única fuente de verdad de transiciones válidas.
const TRANSITIONS: Dictionary = {
	State.MENU: [State.SETUP],
	State.SETUP: [State.ROUND_START],
	State.ROUND_START: [State.SHUFFLE],
	State.SHUFFLE: [State.DEAL],
	State.DEAL: [State.SHOW_HAND],
	State.SHOW_HAND: [State.BIDDING],
	State.BIDDING: [State.BIDDING_VALIDATION],
	State.BIDDING_VALIDATION: [State.TRICK_START, State.BIDDING],
	State.TRICK_START: [State.PLAYER_TURN],
	State.PLAYER_TURN: [State.TRICK_RESOLUTION],
	State.TRICK_RESOLUTION: [State.TRICK_WINNER],
	State.TRICK_WINNER: [State.TRICK_START, State.ROUND_END],
	State.ROUND_END: [State.ROUND_SCORE],
	State.ROUND_SCORE: [State.NEXT_ROUND],
	State.NEXT_ROUND: [State.ROUND_START, State.GAME_END],
	State.GAME_END: [State.MENU],
}

var state: State = State.MENU
var config: GameConfig
var players: Array[PlayerData] = []
var current_round: RoundManager = null
var score_manager: ScoreManager
var round_index: int = -1  # 0-based
var hand_seat: int = 0
var last_trick_winner_id: int = -1
var last_round_results: Array = []
var final_ranking: Array = []
var _deck_seed: int = -1


func _init(p_config: GameConfig = null, deck_seed: int = -1) -> void:
	config = p_config if p_config != null else GameConfig.new()
	score_manager = ScoreManager.new(config)
	_deck_seed = deck_seed


# ---- Flujo público ----

## MENU -> SETUP -> ... -> SHOW_HAND. Devuelve "" o un mensaje de error.
func start_game(p_players: Array[PlayerData]) -> String:
	if state != State.MENU:
		return "Ya hay una partida en curso."
	var n: int = p_players.size()
	if n < GameConfig.MIN_PLAYERS or n > GameConfig.MAX_PLAYERS:
		if GameConfig.MIN_PLAYERS == GameConfig.MAX_PLAYERS:
			return "La partida es de %d jugadores." % GameConfig.MAX_PLAYERS
		return "La partida admite entre %d y %d jugadores." % [GameConfig.MIN_PLAYERS, GameConfig.MAX_PLAYERS]
	var probe := Deck.new()
	probe.build(config)
	var max_cards: int = n * GameConfig.ROUND_SEQUENCE.max()
	if probe.cards.size() < max_cards:
		return "El mazo configurado (%d cartas) no alcanza para la ronda más grande (%d)." % [probe.cards.size(), max_cards]
	_go(State.SETUP)
	players = p_players
	for p in players:
		p.score = 0
		p.total_tricks_won = 0
		p.reset_for_round()
	round_index = -1
	last_trick_winner_id = -1
	_begin_round()
	return ""


## SHOW_HAND -> BIDDING. La UI lo llama cuando el jugador ya vio sus cartas.
func confirm_hand_seen() -> String:
	if state != State.SHOW_HAND:
		return "No es el momento de confirmar la mano."
	_go(State.BIDDING)
	return ""


func submit_bid(player_id: int, bid: int) -> String:
	if state != State.BIDDING:
		return "No se puede apostar en este momento."
	var err: String = current_round.submit_bid(player_id, bid)
	if err != "":
		return err
	if current_round.bidding_complete():
		_go(State.BIDDING_VALIDATION)
		var verr: String = BiddingRules.validate_totals(current_round.all_bids(), current_round.cards_per_player)
		if verr != "":
			# No debería ocurrir (submit_bid ya lo impide), pero se protege el estado.
			push_error("Apuestas inválidas llegaron a validación: " + verr)
			return verr
		_go(State.TRICK_START)
		current_round.start_trick()
		_go(State.PLAYER_TURN)
	return ""


func play_card(player_id: int, card_id: int) -> String:
	if state != State.PLAYER_TURN:
		return "No se puede jugar una carta en este momento."
	var err: String = current_round.play_card(player_id, card_id)
	if err != "":
		return err
	if current_round.is_trick_complete():
		_go(State.TRICK_RESOLUTION)
		last_trick_winner_id = current_round.resolve_trick()
		_go(State.TRICK_WINNER)
	return ""


## TRICK_WINNER -> siguiente baza, o fin de ronda y puntuación (ROUND_SCORE).
## La UI lo llama al terminar la animación de recolección.
func continue_after_trick() -> String:
	if state != State.TRICK_WINNER:
		return "No hay una baza recién resuelta."
	if current_round.is_over():
		_go(State.ROUND_END)
		last_round_results = score_manager.apply_round(players)
		_go(State.ROUND_SCORE)
		round_scored.emit(last_round_results)
	else:
		_go(State.TRICK_START)
		current_round.start_trick()
		_go(State.PLAYER_TURN)
	return ""


## ROUND_SCORE -> siguiente ronda (hasta SHOW_HAND) o GAME_END.
func continue_to_next_round() -> String:
	if state != State.ROUND_SCORE:
		return "No se puede avanzar de ronda en este momento."
	_go(State.NEXT_ROUND)
	if round_index + 1 >= GameConfig.total_rounds():
		_go(State.GAME_END)
		final_ranking = score_manager.final_ranking(players)
		game_finished.emit(final_ranking)
	else:
		_begin_round()
	return ""


func return_to_menu() -> void:
	if state == State.GAME_END:
		_go(State.MENU)


# ---- Consultas ----

func current_player_id() -> int:
	if state == State.PLAYER_TURN and current_round != null:
		return current_round.current_player_id()
	return -1


func current_cards_per_player() -> int:
	return GameConfig.cards_for_round(round_index + 1)


## PRIVACIDAD: solo se puede ver la mano propia. La IA y la UI deben usar esto.
func get_hand_view(viewer_id: int, target_id: int) -> Array[CardData]:
	if viewer_id != target_id or current_round == null:
		return []
	var view: Array[CardData] = []
	var p: PlayerData = current_round.get_player(target_id)
	if p != null:
		view.append_array(p.hand)
	return view


# ---- Interno ----

## ROUND_START -> SHUFFLE -> DEAL -> SHOW_HAND. Se detiene ahí: las cartas
## quedan visibles ANTES de apostar (sección 7).
func _begin_round() -> void:
	round_index += 1
	if round_index == 0:
		hand_seat = config.first_hand_seat % players.size()
	else:
		hand_seat = (hand_seat + 1) % players.size()  # rota una posición por ronda
	_go(State.ROUND_START)
	current_round = RoundManager.new(round_index + 1, players, hand_seat, Deck.new(_deck_seed))
	last_trick_winner_id = -1
	_go(State.SHUFFLE)
	current_round.shuffle_deck(config)
	_go(State.DEAL)
	var err: String = current_round.deal()
	if err != "":
		push_error(err)
	_go(State.SHOW_HAND)


func _go(new_state: State) -> void:
	var allowed: Array = TRANSITIONS.get(state, [])
	if not allowed.has(new_state):
		push_error("Transición inválida: %s -> %s" % [State.keys()[state], State.keys()[new_state]])
		return
	var old: State = state
	state = new_state
	state_changed.emit(old, new_state)
