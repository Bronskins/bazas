class_name GameController
extends RefCounted
## Conecta GameManager con los jugadores IA. Juega automáticamente los turnos de
## la IA y se DETIENE cuando hace falta una acción del humano o de la UI:
##   SHOW_HAND (confirmar que vio su mano), BIDDING/PLAYER_TURN de un humano,
##   TRICK_WINNER (fin de animación de baza) y ROUND_SCORE (ver resultados).
## Con auto_continue = true también avanza esos pasos (simulaciones y tests).

var gm: GameManager
var auto_continue: bool = false
var _strategies: Dictionary = {}  # player_id -> AIStrategy
var _default_strategy: AIStrategy = BasicAI.new()


func _init(p_gm: GameManager) -> void:
	gm = p_gm


func set_strategy(player_id: int, strategy: AIStrategy) -> void:
	_strategies[player_id] = strategy


func _strategy_for(player_id: int) -> AIStrategy:
	return _strategies.get(player_id, _default_strategy)


## Ejecuta acciones automáticas hasta que haga falta al humano/UI.
## Devuelve la cantidad de acciones realizadas.
func run_ai_until_blocked() -> int:
	var actions := 0
	while actions < 100000:  # tope de seguridad contra bucles
		if not _step():
			break
		actions += 1
	return actions


## Ejecuta UNA acción automática (la UI la usa para animar cada jugada de la IA).
## false = bloqueado (turno humano, paso de UI o juego terminado).
func step() -> bool:
	return _step()


## Una acción automática. false = bloqueado (o juego terminado).
func _step() -> bool:
	match gm.state:
		GameManager.State.SHOW_HAND:
			if auto_continue:
				return gm.confirm_hand_seen() == ""
		GameManager.State.BIDDING:
			return _ai_bid()
		GameManager.State.PLAYER_TURN:
			return _ai_play()
		GameManager.State.TRICK_WINNER:
			if auto_continue:
				return gm.continue_after_trick() == ""
		GameManager.State.ROUND_SCORE:
			if auto_continue:
				return gm.continue_to_next_round() == ""
	return false


func _ai_bid() -> bool:
	var rm: RoundManager = gm.current_round
	var pid: int = rm.next_bidder_id()
	var player: PlayerData = rm.get_player(pid)
	if player == null or player.type != PlayerData.PlayerType.AI:
		return false
	var tricks: int = rm.cards_per_player
	var previous: Array = rm.all_bids()
	var forbidden := -1
	if previous.size() == gm.players.size() - 1:
		forbidden = BiddingRules.forbidden_bid_for_last(previous, tricks)
	var ctx: Dictionary = {
		"hand": gm.get_hand_view(pid, pid),
		"tricks": tricks,
		"forbidden": forbidden,
		"num_players": gm.players.size(),
	}
	var bid: int = _strategy_for(pid).choose_bid(ctx)
	if gm.submit_bid(pid, bid) == "":
		return true
	# Estrategia defectuosa: caer en la primera apuesta válida para no trabar la partida.
	for fallback in range(0, tricks + 1):
		if gm.submit_bid(pid, fallback) == "":
			return true
	return false


func _ai_play() -> bool:
	var rm: RoundManager = gm.current_round
	var pid: int = gm.current_player_id()
	var player: PlayerData = rm.get_player(pid)
	if player == null or player.type != PlayerData.PlayerType.AI:
		return false
	var hand: Array[CardData] = gm.get_hand_view(pid, pid)
	var ctx: Dictionary = {
		"hand": hand,
		"plays": rm.current_trick.plays.duplicate(),  # información pública
		"bid": player.bid,
		"tricks_won": player.tricks_won,
		"tricks_left": rm.cards_per_player - rm.tricks_played,
		"num_players": gm.players.size(),
	}
	var card: CardData = _strategy_for(pid).choose_card(ctx)
	if card != null and gm.play_card(pid, card.id) == "":
		return true
	# Estrategia defectuosa: jugar la primera carta de la mano.
	return not hand.is_empty() and gm.play_card(pid, hand[0].id) == ""
