class_name PlayerData
extends RefCounted
## Datos de un jugador. No contiene reglas del juego.

## HUMAN: la persona en este dispositivo. AI: la juega la IA local.
## REMOTE: otra persona online; sus acciones llegan del servidor.
enum PlayerType { HUMAN, AI, REMOTE }

var id: int
var display_name: String
var type: PlayerType
var hand: Array[CardData] = []
var bid: int = -1  # -1 = todavía no apostó
var tricks_won: int = 0
var total_tricks_won: int = 0
var score: int = 0
var is_current_turn: bool = false


func _init(p_id: int, p_name: String, p_type: PlayerType = PlayerType.AI) -> void:
	id = p_id
	display_name = p_name
	type = p_type


func has_bid() -> bool:
	return bid >= 0


func reset_for_round() -> void:
	hand = []
	bid = -1
	tricks_won = 0
	is_current_turn = false


func find_card(card_id: int) -> CardData:
	for c in hand:
		if c.id == card_id:
			return c
	return null


func remove_card(card_id: int) -> bool:
	for i in hand.size():
		if hand[i].id == card_id:
			hand.remove_at(i)
			return true
	return false
