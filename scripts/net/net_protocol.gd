class_name NetProtocol
extends RefCounted
## Formato de los mensajes entre el servidor y los clientes: JSON sobre WebSocket.
## Cada mensaje es un diccionario con "t" (tipo) y sus datos.
##
## Cliente -> servidor:
##   {t:"create", name}                 crear sala (quien la crea es el anfitrión)
##   {t:"join", code, name}             entrar a una sala que todavía no empezó
##   {t:"rejoin", code, token}          volver a la sala después de un corte
##   {t:"ready", v}                     sala de espera: v=true "estoy listo", false lo desmarca
##   {t:"start"}                        el anfitrión empieza la partida (2 a 4 personas,
##                                      todos los demás listos; en la revancha no hace falta)
##   {t:"bid", v}  {t:"play", c}        apuesta / carta jugada (id de carta)
##   {t:"leave"}  {t:"ping"}            el cliente manda "ping" cada 5 s; el servidor
##                                      cierra las conexiones que pasan 45 s sin mandar nada
##   {t:"voice", on}                    chat de voz: entrar (on=true) o salir
##   {t:"rtc", to, d}                   chat de voz: mensaje para el navegador del jugador
##                                      con id de voz "to" (d = texto JSON de WebRTC)
##
## Servidor -> cliente:
##   {t:"joined", code, token}          entraste a la sala (guardar el token para volver)
##   {t:"lobby", players:[{name, connected, ready}], host, you}   sala antes de empezar
##   {t:"start", names, seat}           empezó la partida; seat = tu asiento
##   {t:"hand", round, cards}           tus cartas de la ronda (1-based)
##   {t:"act", a, auto}                 una jugada aceptada (de cualquiera, también tuya)
##   {t:"sync", names, seat, log, hand, connected, ai}  reconexión: todo lo jugado
##   {t:"presence", connected:[bool], ai:[bool]}  quién está conectado y a quién reemplaza la IA
##   {t:"notice", msg}                  aviso para mostrar (alguien se fue, volvió...)
##   {t:"error", msg}  {t:"pong"}
##   {t:"voice", you, peers:[{v, n}]}   chat de voz: quiénes están (id de voz y nombre)
##                                      y cuál es tu id. Se manda a cada uno en la voz.
##   {t:"rtc", from, d}                 chat de voz: mensaje de otro navegador
##
## El audio del chat de voz no pasa por el servidor: va directo entre navegadores
## (WebRTC). El servidor solo hace de "cartero" para que se encuentren.
##
## Diferencia entre "leave" y cortar la conexión: con "leave" la IA reemplaza al
## jugador enseguida; si se corta, tiene NetRoom.AI_TAKEOVER_MS para volver.
##
## Una jugada ("a") es {t:"bid", p, v} o {t:"play", p, c:[id, rank, suit]}, donde
## p es el asiento en el servidor. Los asientos van en orden de juego ("hacia la derecha").

const DEFAULT_PORT := 9080
const MAX_MESSAGE_BYTES := 16384


static func encode(msg: Dictionary) -> String:
	return JSON.stringify(msg)


## Devuelve {} si el texto no es un mensaje válido.
static func decode(text: String) -> Dictionary:
	if text.length() > MAX_MESSAGE_BYTES:
		return {}
	var data: Variant = JSON.parse_string(text)
	if typeof(data) != TYPE_DICTIONARY or not (data as Dictionary).has("t"):
		return {}
	return data


static func card_to_array(c: CardData) -> Array:
	return [c.id, int(c.rank), int(c.suit)]


## JSON convierte los números a float: se vuelven a int acá.
static func card_from_array(a: Array) -> CardData:
	return CardData.new(int(a[0]), int(a[1]) as CardData.Rank, int(a[2]) as CardData.Suit)


static func cards_to_array(cards: Array[CardData]) -> Array:
	var out: Array = []
	for c in cards:
		out.append(card_to_array(c))
	return out


static func cards_from_array(a: Array) -> Array[CardData]:
	var out: Array[CardData] = []
	for item in a:
		out.append(card_from_array(item))
	return out
