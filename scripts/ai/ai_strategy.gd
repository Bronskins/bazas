class_name AIStrategy
extends RefCounted
## Interfaz de una estrategia de IA. Recibe SOLO información legítima en `ctx`:
## su propia mano y datos públicos (jugadas sobre la mesa, apuestas, bazas ganadas).
## Nunca recibe las manos de otros jugadores.
##
## ctx de apuesta:  { hand: Array[CardData], tricks: int, forbidden: int (-1 si ninguna), num_players: int }
## ctx de jugada:   { hand: Array[CardData], plays: Array, bid: int, tricks_won: int,
##                    tricks_left: int, num_players: int }


## Devuelve la apuesta (0..tricks, distinta de `forbidden`).
func choose_bid(ctx: Dictionary) -> int:
	var forbidden: int = ctx["forbidden"]
	return 1 if forbidden == 0 else 0


## Devuelve una carta de ctx["hand"].
func choose_card(ctx: Dictionary) -> CardData:
	var hand: Array[CardData] = ctx["hand"]
	return hand[0]
