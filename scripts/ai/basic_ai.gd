class_name BasicAI
extends AIStrategy
## IA funcional y simple, pensada para mejorarse después.
## - Apuesta: suma una probabilidad aproximada de ganar baza por cada carta alta.
## - Juega: si le faltan bazas para cumplir, intenta ganar con la carta más baja
##   que alcance; si ya cumplió, intenta perder gastando sus cartas altas.

## Peso (≈ probabilidad de ganar una baza) de cada rango. Ajustable.
const BID_WEIGHTS: Dictionary = {
	CardData.Rank.JOKER: 1.0,
	CardData.Rank.ACE: 0.8,
	CardData.Rank.KING: 0.5,
	CardData.Rank.QUEEN: 0.3,
	CardData.Rank.JACK: 0.15,
}


func choose_bid(ctx: Dictionary) -> int:
	var hand: Array[CardData] = ctx["hand"]
	var tricks: int = ctx["tricks"]
	var forbidden: int = ctx["forbidden"]
	var expected := 0.0
	# Los pesos están pensados para 4 jugadores (3 rivales). Con menos rivales una
	# carta alta gana más seguido: si p es la chance de superar a UN rival, con 3
	# rivales w = p³, y con k rivales la chance es p^k = w^(k/3).
	var rivals: int = int(ctx.get("num_players", 4)) - 1
	for c in hand:
		var w := float(BID_WEIGHTS.get(c.rank, 0.0))
		expected += pow(w, rivals / 3.0) if w > 0.0 else 0.0
	var bid: int = clampi(roundi(expected), 0, tricks)
	if bid != forbidden:
		return bid
	# La apuesta elegida haría la suma igual a las bazas: tomar la vecina más cercana.
	var down: int = bid - 1
	var up: int = bid + 1
	if down < 0:
		return up
	if up > tricks:
		return down
	return down if absf(expected - down) <= absf(expected - up) else up


func choose_card(ctx: Dictionary) -> CardData:
	var hand: Array[CardData] = ctx["hand"]
	var plays: Array = ctx["plays"]
	var need_win: bool = int(ctx["bid"]) > int(ctx["tricks_won"])
	var ascending: Array[CardData] = _sorted_ascending(hand)

	# Abre la baza.
	if plays.is_empty():
		return ascending[ascending.size() - 1] if need_win else ascending[0]

	var best_on_table: CardData = plays[0]["card"]
	for p in plays:
		if CardRules.compare(p["card"], best_on_table) > 0:
			best_on_table = p["card"]

	if need_win:
		for c in ascending:  # la más baja que supere a la mesa
			if CardRules.compare(c, best_on_table) > 0:
				return c
		return ascending[0]  # no alcanza: gastar la más baja

	# Ya cumplió: gastar la carta más alta que pierda seguro. Empatar también
	# pierde, porque en un empate gana la carta que se jugó primero.
	for i in range(ascending.size() - 1, -1, -1):
		if CardRules.compare(ascending[i], best_on_table) <= 0:
			return ascending[i]
	return ascending[0]


func _sorted_ascending(hand: Array[CardData]) -> Array[CardData]:
	var sorted: Array[CardData] = hand.duplicate()
	sorted.sort_custom(func(a: CardData, b: CardData) -> bool:
		var sa: int = CardRules.strength(a)
		var sb: int = CardRules.strength(b)
		if sa != sb:
			return sa < sb
		return a.id < b.id)
	return sorted
