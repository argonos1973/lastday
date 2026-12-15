extends RefCounted

# Comprension del lenguaje natural de la conversacion con bots, pura y
# determinista (sin estado, sin mundo): dado un mensaje de texto
# devuelve los ACTOS DE DIALOGO que contiene y cuanto peso tiene
# cada uno segun la personalidad del oyente. La persuasion se aplica en
# SurvivorBotManager; aqui solo vive el lenguaje (espanol e ingles).

# Actos persuasivos: suman confianza y enfrian hostilidad al hablar.
const PERSUASIVE := [
	"argue_safety", "argue_supplies", "argue_protection", "argue_shared_fight",
	"compliment", "plead", "peace", "apology",
]

const _ACT_KEYWORDS := {
	"argue_safety": [
		"juntos somos", "juntos podemos", "solo no vas", "sola no vas", "solo no sobreviv",
		"sola no sobreviv", "no vas a durar", "es peligroso solo", "es peligroso andar solo",
		"en solitario no", "la union hace la fuerza", "unidos somos", "mas fuertes juntos",
		"juntos mas fuertes", "dos pares de ojos", "cuatro ojos", "no sobreviviras solo",
		"no sobreviviras sola", "necesitas a alguien", "solo no llegaras", "sola no llegaras",
		"stronger together", "together we ", "won't survive alone", "wont survive alone",
		"not survive alone", "alone out here", "dangerous alone", "strength in numbers",
		"two pairs of eyes", "watch each other", "safer together", "can't make it alone",
		"cant make it alone",
	],
	"argue_supplies": [
		"tengo comida", "tengo agua", "me sobra comida", "me sobra agua", "te traigo comida",
		"te traere comida", "te dare comida", "comida para ti", "agua para ti", "te comparto",
		"compartire contigo", "no te faltara", "tengo provisiones", "tengo suministros",
		"te consigo comida", "te traere de comer",
		"i have food", "i have water", "food for you", "water for you", "i'll bring you",
		"i will bring you", "share with you", "i can share", "supplies for you",
		"you won't lack", "i got food", "i've got food",
	],
	"argue_protection": [
		"te protejo", "te protegere", "te cubro", "te cubrire", "te cuido", "te cuidare",
		"nadie te tocara", "cuido tu espalda", "te cuido la espalda", "te defiendo",
		"te defendere", "estare contigo", "me quedo contigo",
		"i protect you", "i'll protect you", "i will protect you", "cover your back",
		"i'll cover you", "i will cover you", "watch your back", "i'll watch over you",
		"keep you safe", "i'll keep you safe", "nobody will touch you", "i got your back",
	],
	"argue_shared_fight": [
		"los lobos nos", "el peligro nos", "nos acecha", "nos atacan a los dos",
		"mismo enemigo", "enemigo comun", "los bandidos nos", "nosotros contra",
		"hay que unirse", "tenemos que unirnos",
		"wolves are after", "same enemy", "common enemy", "danger threatens us",
		"they hunt us both", "us against",
	],
	"compliment": [
		"eres fuerte", "eres valiente", "eres el mejor", "eres la mejor", "alguien como tu",
		"eres habil", "eres bueno con", "eres buena con", "te admiro", "impresionante",
		"eres capaz", "vales mucho", "eres util",
		"you are strong", "you're strong", "you are brave", "you're brave",
		"someone like you", "i admire you", "you are the best", "you're the best",
		"you are skilled", "you're skilled", "impressive",
	],
	"plead": [
		"por favor", "te lo suplico", "te lo ruego", "por piedad", "hazlo por mi",
		"please", "i beg you", "i'm begging", "im begging",
	],
	"peace": [
		"vengo en paz", "son de paz", "no quiero pelear", "no quiero pelea",
		"no soy tu enemigo", "no te hare dano", "no te voy a hacer dano",
		"no quiero hacerte dano", "convivir en paz", "podemos convivir", "sin peleas",
		"no busco pelea", "no busco problemas", "no te voy a atacar", "no te atacare",
		"i come in peace", "in peace", "don't want to fight", "dont want to fight",
		"not your enemy", "won't hurt you", "wont hurt you", "no harm", "peaceful",
		"not looking for trouble", "won't attack you", "wont attack you",
	],
	"apology": [
		"lo siento", "perdon", "perdoname", "disculpa", "no volvera a pasar",
		"me equivoque", "fue un error",
		"i'm sorry", "im sorry", "sorry", "forgive me", "my mistake",
		"won't happen again", "wont happen again",
	],
	"greet": [
		"hola", "buenas", "buenos dias", "buenas tardes", "buenas noches", "que tal",
		"hello", "hi ", "hey",
	],
	"ask_terms": [
		"que tengo que hacer", "como te convenzo", "por que no confias", "como confiaras",
		"que debo hacer", "que quieres a cambio", "a cambio de que",
		"what must i do", "what do i have to do", "how do i convince",
		"why don't you trust", "why dont you trust", "what do you want in return",
	],
	"ask_need": [
		"que necesitas", "que quieres", "que te falta", "que te hace falta", "que buscas",
		"necesitas ayuda", "necesitas algo", "te puedo ayudar", "como puedo ayudarte", "te ayudo",
		"what do you need", "what do you want", "what are you missing",
		"what are you looking for", "do you need help", "can i help you", "how can i help",
	],
	"ask_hunger": ["tienes hambre", "necesitas comida", "are you hungry", "do you need food"],
	"ask_thirst": ["tienes sed", "necesitas agua", "are you thirsty", "do you need water"],
	"ask_health": [
		"estas bien", "como estas", "te encuentras bien", "estas herido", "estas herida",
		"estas sangrando", "como vas de salud", "are you ok", "are you hurt", "are you injured",
		"are you bleeding", "how are you feeling",
	],
	"ask_who": [
		"quien eres", "como te llamas", "tu nombre",
		"who are you", "your name", "what's your name", "whats your name",
	],
	"ask_doing": [
		"que haces", "que estas haciendo", "a donde vas", "adonde vas", "donde vas", "sigues viniendo",
		"what are you doing", "where are you going", "where are you headed", "are you coming",
	],
	"ask_where": [
		"donde hay", "donde puedo", "donde encontrar", "donde encuentro", "donde consigo",
		"donde esta ", "donde queda", "donde beber", "donde buscar", "sabes donde",
		"where is ", "where can i", "where's ", "where to find",
	],
}

# Normalizacion compartida por todos los parseos: minusculas, sin tildes ni
# signos, espacios colapsados y orillas acolchadas para los contains.
static func normalize(text: String) -> String:
	var t := text.to_lower().replace("’", "'")
	for a in ["á", "é", "í", "ó", "ú", "ü", "ñ"]:
		t = t.replace(a, {"á": "a", "é": "e", "í": "i", "ó": "o", "ú": "u", "ü": "u", "ñ": "n"}[a])
	for p in [",", ".", "?", "¿", "!", "¡", ";", ":", "(", ")", "\"", "'", "-", "\t", "\n"]:
		t = t.replace(p, " ")
	while t.contains("  "):
		t = t.replace("  ", " ")
	return " " + t.strip_edges() + " "

static func affirmative(t: String, phrase: String) -> bool:
	if not t.contains(phrase):
		return false
	for prefix in [" no", " nunca", " not", " never", " don t", " dont"]:
		if t.contains(prefix + phrase):
			return false
	return true

static func is_uncertain(t: String) -> bool:
	for cue in [" no se si ", " si hay ", " creo que ", " quiza ", " quizas ", " tal vez ", " a lo mejor ",
			" puede que ", " parece que ", " no estoy seguro ", " no estoy segura ", " dicen que ",
			" maybe ", " might ", " not sure ", " if there ", " i think ", " probably ", " not any ",
			" i don t know if ", " i dont know if "]:
		if cue in t:
			return true
	return false

# Devuelve los actos presentes en el texto, sin repetir: [{act, topic}].
# Solo una respuesta reciente de este mismo hilo puede aportar contexto.
static func classify_acts(text: String, focus := "") -> Array:
	var t := normalize(text)
	var out: Array = []
	var topic := _where_topic(t)
	var brief := t.strip_edges()
	var question := "?" in text or "¿" in text
	if brief in ["donde estas", "donde te encuentras", "por donde andas", "where are you"]:
		return [{"act": "ask_where", "topic": "self"}]
	if focus.begins_with("where:"):
		if brief in ["donde", "por donde", "a que distancia", "queda lejos", "how far", "where"]:
			out.append({"act": "ask_where", "topic": focus.get_slice(":", 1)})
		elif not topic.is_empty() and brief.get_slice_count(" ") <= 3 and (brief.begins_with("y ") or brief.begins_with("and ") or (focus == "where:" and " " not in brief)):
			out.append({"act": "ask_where", "topic": topic})
	if not topic.is_empty() and (question and (" hay " in t or " is there " in t)
			or is_uncertain(t) and (" hay " in t or " here " in t or " there " in t)):
		out = [{"act": "ask_where", "topic": topic}]
	elif out.is_empty():
		var stock := _stock_question(t, question)
		if not stock.is_empty():
			out.append({"act": "ask_stock", "topic": stock})
	for act in _ACT_KEYWORDS.keys():
		if act == "ask_where" and not out.is_empty() and out[0].act == "ask_where":
			continue
		for kw in _ACT_KEYWORDS[act]:
			var phrase := " " + str(kw).replace("'", " ")
			if not t.contains(phrase):
				continue
			if t.contains(" no" + phrase) or t.contains(" not" + phrase):
				continue
			out.append({"act": act, "topic": topic if act == "ask_where" else ""})
			break
	return out

static func _where_topic(t: String) -> String:
	for word in t.split(" ", false):
		match word:
			"agua", "water", "beber", "drink", "fuente", "rio": return "water"
			"comida", "food", "comer", "lata", "carne", "caza": return "food"
			"loot", "suministros", "supplies", "arma", "weapon", "municion", "ammo": return "loot"
			"refugio", "campamento", "dormir", "camp", "shelter": return "camp"
	return ""

# Una oferta y una petición interpretan igual «pan, no agua».
const SUPPLY_WORDS := {"water": "agua", "food": "comida", "bread": "pan", "meat": "carne", "fruit": "fruta",
	"bandage": "venda", "bandages": "vendas", "medicine": "medicina", "bottle": "botella",
	"canteen": "cantimplora", "of": "de"}

static func positive_items(t: String) -> String:
	var negative := false
	var words := PackedStringArray()
	for word in t.split(" ", false):
		if word in ["no", "ni", "sin", "not", "without"]:
			negative = true
		elif word in ["pero", "sino", "but"]:
			negative = false
		elif not negative:
			words.append(SUPPLY_WORDS.get(word, word))
	return (" " + " ".join(words) + " ").replace(" agua botella ", " botella de agua ")

static func requested_item(t: String) -> String:
	var item := ""
	var items := positive_items(t).replace(" botella de agua ", " botella ").replace(" cantimplora de agua ", " cantimplora ")
	for word in items.split(" ", false):
		var candidate := ""
		match word:
			"agua", "beber", "drink": candidate = "agua"
			"comida", "comer": candidate = "comida"
			"botella", "cantimplora", "pan", "lata", "carne", "verduras", "fruta", "botiquin", "medicina": candidate = word
			"vendaje", "venda", "vendas": candidate = "vendas"
			"arma", "pistola", "rifle", "fusil", "cuchillo", "hacha", "municion", "balas": candidate = word
			_: continue
		if not item.is_empty() and item != candidate:
			return ""
		item = candidate
	return item

# Tras «¿qué te hace falta?» se acepta un objeto, no cualquier frase que
# lo mencione. «Una botella de agua» sí, «ya tengo una botella de agua» no.
static func item_answer(t: String) -> String:
	var answer := t.replace(" por favor ", " ").replace(" please ", " ").strip_edges()
	for prefix in ["un ", "una ", "unas ", "algo de ", "a ", "an ", "some ", "any "]:
		if answer.begins_with(prefix):
			answer = answer.trim_prefix(prefix)
			break
	if " " in answer and answer not in ["botella de agua", "cantimplora de agua", "bottle of water", "water bottle", "canteen of water"]:
		return ""
	return requested_item(answer)

const STOCK_VERBS := [" tienes ", " llevas ", " te queda ", " te quedan ", " do you have ", " have you got ", " are you carrying ", " you have "]

static func _stock_question(t: String, question: bool) -> String:
	for verb in STOCK_VERBS:
		if verb not in t:
			continue
		var before := t.get_slice(verb, 0).strip_edges()
		var after := t.get_slice(verb, 1).strip_edges().trim_suffix(" encima").trim_suffix(" left")
		if after.is_empty() and (before.get_slice(" ", 0) in ["cuanta", "cuantas", "cuanto", "cuantos"]
				or before.begins_with("how much ") or before.begins_with("how many ")):
			return requested_item(before)
		if question or before in ["", "oye", "hola", "hey"] or is_uncertain(t):
			return item_answer(" " + after + " ")
	return ""

static func is_help_call(t: String) -> bool:
	for phrase in [" no necesito ", " no quiero ayuda ", " gracias por ", " necesitas ayuda ", " te ayudo ", " te puedo ayudar ",
			" te ofrezco ayuda ", " puedo ayudarte ", " quieres ayuda ", " do you need help ", " can i help ",
			" thanks for ", " thank you for ", " don t help me ", " do not help me ", " i don t need help "]:
		if phrase in t:
			return false
	for phrase in [" ayuda ", " ayudame ", " me ayudas ", " puedes ayudarme ", " podrias ayudarme ",
			" me puedes ayudar ", " me podrias ayudar ", " auxilio ", " socorro ",
			" me atacan ", " me pega", " me mata", " ven rapido ", " ven ya ", " un lobo me ", " un oso me ", " me dispara",
			" echame una mano ", " echame un cable ", " help me ", " can you help ", " could you help ", " i need help ", " send help "]:
		if phrase in t:
			return true
	return t.strip_edges() in ["help", "please help", "help please"]

# Solo una negativa explícita puede afectar a la relación. «No necesito»
# describe al hablante y «no puedo» no implica que se niegue a compartir.
static func supply_reply(t: String) -> String:
	if is_uncertain(t) or " no tengo hambre " in t or " no tengo sed " in t:
		return ""
	for phrase in [" no puedo ", " no tengo ", " no me queda", " me falta a mi ", " voy justo ", " voy justa ",
			" i can t ", " i cannot ", " i don t have ", " i have no ", " i m out of "]:
		if phrase in t:
			return "unable"
	if t.strip_edges() in ["no", "no gracias", "que no", "jamas", "nunca", "nanai", "nope", "no thanks"]:
		return "refuse"
	for phrase in [" ni de cona ", " largate ", " vete ", " buscate la vida ", " no te doy ", " no pienso ",
			" olvidate ", " ni lo suenes ", " no comparto ", " no me pidas ", " i won t ", " no way "]:
		if phrase in t:
			return "refuse"
	return ""

# Cuanto convence un acto segun la personalidad del oyente (0.05-1.5):
# la adulacion funciona con los sociables y no con los paranoicos; la
# proteccion con los cautos; la seguridad con los cooperativos...
static func argument_weight(act: String, pers: Dictionary) -> float:
	var coop := float(pers.get("cooperation", 0.5))
	var soc := float(pers.get("sociability", 0.5))
	var dis := float(pers.get("distrust", 0.35))
	var agg := float(pers.get("aggression", 0.35))
	var bra := float(pers.get("bravery", 0.5))
	var cur := float(pers.get("curiosity", 0.5))
	var surv := float(pers.get("survival_instinct", 0.7))
	var w := 0.5
	match act:
		"argue_safety":
			w = 0.6 + coop * 0.5 + surv * 0.3 - agg * 0.2
		"argue_supplies":
			w = 0.6 + coop * 0.6 - dis * 0.1
		"argue_protection":
			w = 0.55 + dis * 0.4 + surv * 0.2 - bra * 0.25
		"argue_shared_fight":
			w = 0.65 + coop * 0.3
		"compliment":
			w = 0.5 + soc * 0.7 - dis * 0.5
		"plead":
			w = 0.45 + soc * 0.4 - agg * 0.3
		"peace":
			w = 0.7 + coop * 0.2
		"apology":
			w = 0.6 + soc * 0.3
		"teach":
			w = 0.55 + cur * 0.6
	return clampf(w, 0.05, 1.5)

# Cuanto escucha un bot las palabras en abstracto (0-1): cooperacion manda,
# luego sociabilidad; la desconfianza cierra el oido.
static func receptivity(pers: Dictionary) -> float:
	return clampf(float(pers.get("cooperation", 0.5)) * 0.6 \
		+ float(pers.get("sociability", 0.5)) * 0.3 \
		+ (1.0 - float(pers.get("distrust", 0.35))) * 0.1, 0.0, 1.0)

# Techo de confianza alcanzable SOLO con palabras: Elena (cooperativa) puede
# llegar a unirse sin regalos; Kael (paranoico) apenas se mueve — con el hacen
# falta hechos. Por encima del techo solo empujan las pruebas (regalos,
# auxilios, convivencia).
static func talk_cap(pers: Dictionary) -> float:
	return 0.08 + 0.34 * receptivity(pers)
