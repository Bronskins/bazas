class_name Deck
extends RefCounted
## Construcción, mezcla y reparto del mazo (2 mazos, según GameConfig).

var cards: Array[CardData] = []
var _rng := RandomNumberGenerator.new()
var _next_id: int = 0


## Con seed >= 0 la mezcla es reproducible (útil para tests).
func _init(seed_value: int = -1) -> void:
	if seed_value >= 0:
		_rng.seed = seed_value
	else:
		_rng.randomize()


func build(config: GameConfig) -> void:
	cards.clear()
	_next_id = 0
	var suits: Array = [
		CardData.Suit.HEARTS, CardData.Suit.DIAMONDS,
		CardData.Suit.CLUBS, CardData.Suit.SPADES,
	]
	for deck_index in config.deck_count:
		for rank_value in CardData.Rank.values():
			var rank: CardData.Rank = rank_value
			if rank == CardData.Rank.JOKER:
				for _j in config.jokers_per_deck:
					_add(rank, CardData.Suit.NONE, deck_index)
			else:
				for suit_value in suits:
					var suit: CardData.Suit = suit_value
					# Las numéricas solo existen en corazones y diamantes.
					if CardData.is_valid_combo(rank, suit):
						_add(rank, suit, deck_index)


func _add(rank: CardData.Rank, suit: CardData.Suit, deck_index: int) -> void:
	cards.append(CardData.new(_next_id, rank, suit, deck_index))
	_next_id += 1


## Fisher-Yates.
func shuffle() -> void:
	for i in range(cards.size() - 1, 0, -1):
		var j: int = _rng.randi_range(0, i)
		var tmp: CardData = cards[i]
		cards[i] = cards[j]
		cards[j] = tmp


func can_deal(num_players: int, cards_each: int) -> bool:
	return num_players > 0 and cards_each > 0 and num_players * cards_each <= cards.size()


## Reparte cards_each cartas a cada jugador, una a una. Devuelve un Array con
## una mano (Array[CardData]) por jugador, en orden de asiento. Si no alcanzan
## las cartas devuelve [] y no modifica el mazo.
func deal(num_players: int, cards_each: int) -> Array:
	if not can_deal(num_players, cards_each):
		push_error("No hay cartas suficientes para repartir.")
		return []
	var hands: Array = []
	for _p in num_players:
		var hand: Array[CardData] = []
		hands.append(hand)
	for _round in cards_each:
		for p in num_players:
			hands[p].append(cards.pop_back())
	return hands
