class_name CardRules
extends RefCounted
## Sistema CENTRALIZADO de jerarquía. Ningún otro script debe comparar cartas
## por su cuenta: todos deben pasar por strength() / compare().

## De mayor a menor (documento, sección 5). El palo no interviene.
const HIERARCHY_DESC: Array = [
	CardData.Rank.JOKER,
	CardData.Rank.ACE,
	CardData.Rank.KING,
	CardData.Rank.QUEEN,
	CardData.Rank.JACK,
	CardData.Rank.TEN,
	CardData.Rank.NINE,
	CardData.Rank.EIGHT,
	CardData.Rank.SEVEN,
	CardData.Rank.SIX,
	CardData.Rank.FIVE,
	CardData.Rank.FOUR,
	CardData.Rank.THREE,
	CardData.Rank.TWO,
]


## Fuerza de la carta: mayor número = carta más fuerte. El 2 vale 1.
static func strength(card: CardData) -> int:
	var idx: int = HIERARCHY_DESC.find(card.rank)
	if idx == -1:
		push_error("Rango sin jerarquía definida: %s" % str(card.rank))
		return 0
	return HIERARCHY_DESC.size() - idx


## 1 si a gana a b, -1 si b gana a a, 0 si empatan (mismo valor, sin importar palo).
static func compare(a: CardData, b: CardData) -> int:
	return signi(strength(a) - strength(b))
