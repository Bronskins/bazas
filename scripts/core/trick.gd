class_name Trick
extends RefCounted
## Una baza: cada jugador juega exactamente una carta, en orden de turno.

## IDs de jugador en el orden en que deben jugar en esta baza.
var turn_order: Array[int] = []
## Cada jugada: { "player_id": int, "card": CardData }
var plays: Array = []


func _init(p_turn_order: Array[int]) -> void:
	turn_order = p_turn_order.duplicate()


func is_complete() -> bool:
	return plays.size() == turn_order.size()


## ID del jugador al que le toca, o -1 si la baza ya está completa.
func current_player_id() -> int:
	if is_complete():
		return -1
	return turn_order[plays.size()]


func has_played(player_id: int) -> bool:
	for p in plays:
		if p["player_id"] == player_id:
			return true
	return false


## Devuelve "" si la jugada es válida, o un mensaje de error.
func play(player_id: int, card: CardData) -> String:
	if is_complete():
		return "La baza ya está completa."
	if has_played(player_id):
		return "Este jugador ya jugó en esta baza."
	if player_id != current_player_id():
		return "No es el turno de este jugador."
	plays.append({"player_id": player_id, "card": card})
	return ""


## Determina el ganador: la carta más alta. En empate de valor gana la que se
## jugó primero en la baza (regla confirmada por el usuario el 2026-12-05).
func resolve() -> int:
	if not is_complete():
		return -1
	var best: Dictionary = plays[0]
	for p in plays:
		if CardRules.compare(p["card"], best["card"]) > 0:  # empatar no alcanza
			best = p
	return best["player_id"]
