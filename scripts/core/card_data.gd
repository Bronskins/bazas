class_name CardData
extends RefCounted
## Representa una carta. No contiene lógica de comparación: eso vive en CardRules.

enum Suit { NONE, HEARTS, DIAMONDS, CLUBS, SPADES }

## Los valores del enum coinciden con la jerarquía (mayor número = carta más fuerte),
## pero NUNCA se debe comparar por este valor fuera de CardRules.
enum Rank { TWO = 2, THREE, FOUR, FIVE, SIX, SEVEN, EIGHT, NINE, TEN, JACK, QUEEN, KING, ACE, JOKER }

var id: int
var rank: Rank
var suit: Suit
var deck_index: int  # De cuál de los mazos proviene (0, 1, ...)


func _init(p_id: int, p_rank: Rank, p_suit: Suit, p_deck_index: int = 0) -> void:
	id = p_id
	rank = p_rank
	suit = p_suit
	deck_index = p_deck_index


func is_joker() -> bool:
	return rank == Rank.JOKER


## Combinaciones válidas según el documento:
## - Joker: sin palo.
## - Figuras y As: los 4 palos.
## - Numéricas (2-10): solo corazones y diamantes.
static func is_valid_combo(p_rank: Rank, p_suit: Suit) -> bool:
	if p_rank == Rank.JOKER:
		return p_suit == Suit.NONE
	if p_suit == Suit.NONE:
		return false
	if p_rank >= Rank.TWO and p_rank <= Rank.TEN:
		return p_suit == Suit.HEARTS or p_suit == Suit.DIAMONDS
	return true


static func rank_label(p_rank: Rank) -> String:
	match p_rank:
		Rank.JOKER: return "Joker"
		Rank.ACE: return "A"
		Rank.KING: return "K"
		Rank.QUEEN: return "Q"
		Rank.JACK: return "J"
		_: return str(int(p_rank))


static func suit_symbol(p_suit: Suit) -> String:
	match p_suit:
		Suit.HEARTS: return "♥"
		Suit.DIAMONDS: return "♦"
		Suit.CLUBS: return "♣"
		Suit.SPADES: return "♠"
		_: return ""


func label() -> String:
	return rank_label(rank) + suit_symbol(suit)
