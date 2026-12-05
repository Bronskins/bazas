class_name GameConfig
extends RefCounted
## Configuración central del juego. Todo lo que el documento deja "pendiente"
## o "configurable" vive aquí, para poder cambiarlo sin tocar la lógica.

enum FailPenaltyMode {
	NONE,                  ## PROVISIONAL: sin penalización (0 puntos). Regla real PENDIENTE.
	FIXED,                 ## Resta fail_penalty_value puntos al fallar.
	PER_TRICK_DIFFERENCE,  ## Resta |apuesta - bazas| * fail_penalty_value.
}

## Confirmado (2026-12-05): de 2 a 4 jugadores, con las mismas rondas y el mismo mazo.
const MIN_PLAYERS := 2
const MAX_PLAYERS := 4

## Cartas por jugador en cada ronda (documento, sección 6).
const ROUND_SEQUENCE: Array[int] = [1, 3, 5, 7, 9, 11, 13, 15, 13, 11, 9, 7, 5, 3, 1]

## Composición del mazo (PENDIENTE de definir en el documento; configurables).
var deck_count: int = 2
## PROVISIONAL: el documento no define cuántos Jokers hay.
var jokers_per_deck: int = 2

## Puntuación (sección 12).
var hit_bonus: int = 2
var fail_penalty_mode: FailPenaltyMode = FailPenaltyMode.NONE
var fail_penalty_value: int = 0

## Asiento (índice) del primer jugador mano. La mano luego avanza +1 por ronda.
var first_hand_seat: int = 0


static func total_rounds() -> int:
	return ROUND_SEQUENCE.size()


## round_number es 1-based. Devuelve -1 si es inválido.
static func cards_for_round(round_number: int) -> int:
	if round_number < 1 or round_number > ROUND_SEQUENCE.size():
		return -1
	return ROUND_SEQUENCE[round_number - 1]
