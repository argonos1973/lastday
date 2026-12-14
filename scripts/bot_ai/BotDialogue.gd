extends RefCounted

# Comprension del lenguaje natural de la conversacion con bots, pura y
# determinista (sin estado, sin mundo): dado un texto — escrito o transcrito
# de voz — devuelve los ACTOS DE DIALOGO que contiene y cuanto peso tiene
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
	"ask_need": [
		"que necesitas", "que quieres", "que te falta", "que te hace falta", "que buscas",
		"what do you need", "what do you want", "what are you missing",
		"what are you looking for",
	],
	"ask_terms": [
		"que tengo que hacer", "como te convenzo", "por que no confias", "como confiaras",
		"que debo hacer", "que quieres a cambio", "a cambio de que",
		"what must i do", "what do i have to do", "how do i convince",
		"why don't you trust", "why dont you trust", "what do you want in return",
	],
	"ask_who": [
		"quien eres", "como te llamas", "tu nombre",
		"who are you", "your name", "what's your name", "whats your name",
	],
	"ask_doing": [
		"que haces", "a donde vas", "adonde vas", "donde vas",
		"what are you doing", "where are you going", "where are you headed",
	],
	"ask_where": [
		"donde hay", "donde puedo encontrar", "donde encuentro",
		"where is ", "where can i find", "where's ",
	],
}

# Normalizacion compartida por todos los parseos: minusculas, sin tildes ni
# signos, espacios colapsados y orillas acolchadas para los contains.
static func normalize(text: String) -> String:
	var t := text.to_lower()
	for a in ["á", "é", "í", "ó", "ú", "ü", "ñ"]:
		t = t.replace(a, {"á": "a", "é": "e", "í": "i", "ó": "o", "ú": "u", "ü": "u", "ñ": "n"}[a])
	for p in [",", ".", "?", "¿", "!", "¡", ";", ":", "(", ")", "\"", "'", "-"]:
		t = t.replace(p, " ")
	while t.contains("  "):
		t = t.replace("  ", " ")
	return " " + t.strip_edges() + " "

# Devuelve los actos presentes en el texto, sin repetir: [{act, topic}].
# topic solo se rellena en ask_where ("water"/"food"/"loot" o "").
static func classify_acts(text: String) -> Array:
	var t := normalize(text)
	var out: Array = []
	for act in _ACT_KEYWORDS.keys():
		for kw in _ACT_KEYWORDS[act]:
			if t.contains(kw):
				var entry := {"act": act, "topic": ""}
				if act == "ask_where":
					entry["topic"] = _where_topic(t)
				out.append(entry)
				break
	return out

static func _where_topic(t: String) -> String:
	for w in ["agua", "water", "beber", "drink", "fuente"]:
		if t.contains(w):
			return "water"
	for w in ["comida", "food", "comer", "lata", "carne", "caza"]:
		if t.contains(w):
			return "food"
	for w in ["loot", "suministros", "supplies", "arma", "weapon", "municion", "ammo"]:
		if t.contains(w):
			return "loot"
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
