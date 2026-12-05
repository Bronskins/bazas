class_name BiddingRules
extends RefCounted
## Reglas de apuestas (documento, sección 11). Funciones puras, sin estado.


static func validate_bid_range(bid: int, tricks_available: int) -> String:
	if bid < 0:
		return "La apuesta no puede ser negativa."
	if bid > tricks_available:
		return "La apuesta no puede superar las %d bazas de la ronda." % tricks_available
	return ""


static func total_of(bids: Array) -> int:
	var total := 0
	for b in bids:
		total += int(b)
	return total


## La suma de apuestas no puede ser EXACTAMENTE igual a las bazas de la ronda.
## Devuelve "" si es válida, o el motivo para mostrar al usuario.
static func validate_totals(bids: Array, tricks_available: int) -> String:
	var total := total_of(bids)
	if total == tricks_available:
		return "La suma de las apuestas (%d) no puede ser igual a las bazas de la ronda (%d). Alguien debe cambiar su apuesta." % [total, tricks_available]
	return ""


## Valor que el ÚLTIMO jugador en apostar no puede elegir, dadas las apuestas
## anteriores. Devuelve -1 si no hay ningún valor prohibido (queda fuera de 0..N).
static func forbidden_bid_for_last(previous_bids: Array, tricks_available: int) -> int:
	var forbidden: int = tricks_available - total_of(previous_bids)
	if forbidden < 0 or forbidden > tricks_available:
		return -1
	return forbidden
