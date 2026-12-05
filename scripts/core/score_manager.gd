class_name ScoreManager
extends RefCounted
## Cálculo de puntos (documento, sección 12). La penalización por fallar está
## PENDIENTE: se resuelve mediante GameConfig, sin tocar el resto de la lógica.

var config: GameConfig


func _init(p_config: GameConfig) -> void:
	config = p_config


func points_for(bid: int, tricks_won: int) -> int:
	if bid == tricks_won:
		return bid + config.hit_bonus
	return _penalty_points(bid, tricks_won)


func _penalty_points(bid: int, tricks_won: int) -> int:
	match config.fail_penalty_mode:
		GameConfig.FailPenaltyMode.FIXED:
			return -config.fail_penalty_value
		GameConfig.FailPenaltyMode.PER_TRICK_DIFFERENCE:
			return -absi(bid - tricks_won) * config.fail_penalty_value
		_:
			return 0


## Puntúa la ronda, actualiza score/total_tricks_won de cada jugador y devuelve
## el resumen: [{ player_id, bid, tricks_won, hit, points, total_score }].
func apply_round(players: Array[PlayerData]) -> Array:
	var results: Array = []
	for p in players:
		var pts: int = points_for(p.bid, p.tricks_won)
		p.score += pts
		p.total_tricks_won += p.tricks_won
		results.append({
			"player_id": p.id,
			"bid": p.bid,
			"tricks_won": p.tricks_won,
			"hit": p.bid == p.tricks_won,
			"points": pts,
			"total_score": p.score,
		})
	return results


## Ranking final. Los empates de puntuación comparten posición (1, 2, 2, 4):
## el criterio real de desempate está PENDIENTE de definir, por eso no se
## desempata y se marca "tied". El orden interno entre empatados es solo por id.
func final_ranking(players: Array[PlayerData]) -> Array:
	var sorted: Array[PlayerData] = players.duplicate()
	sorted.sort_custom(func(a: PlayerData, b: PlayerData) -> bool:
		if a.score != b.score:
			return a.score > b.score
		return a.id < b.id)
	var ranking: Array = []
	for i in sorted.size():
		var p: PlayerData = sorted[i]
		var position: int = i + 1
		if i > 0 and sorted[i - 1].score == p.score:
			position = ranking[i - 1]["position"]
		ranking.append({
			"player_id": p.id,
			"name": p.display_name,
			"score": p.score,
			"total_tricks_won": p.total_tricks_won,
			"position": position,
			"tied": false,
		})
	for i in ranking.size():
		for j in ranking.size():
			if i != j and ranking[i]["position"] == ranking[j]["position"]:
				ranking[i]["tied"] = true
	return ranking
