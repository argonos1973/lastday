extends SceneTree

# Regresion del dialogo persuasivo con los bots (chat de texto que entra
# por SurvivorBotManager.on_chat_received):
#  - El lenguaje natural persuasivo (espanol e ingles) sube confianza con
#    efecto segun la personalidad del bot: Elena es receptiva, Kael inmune.
#  - Repetir la misma cantinela cansa (diminishing returns); la charla sola
#    tiene un techo por personalidad — los hechos (regalos) empujan mas alla.
#  - Camino de paz: "vengo en paz" abre tregua; seguir hablando en calma la
#    consolida en un pacto duradero que sobrevive al temporizador de la tregua.
#  - Atacar rompe el pacto y reanuda la hostilidad.
#  - Al rechazar una alianza el bot explica que le falta (comida, pruebas,
#    que bajes el arma...) en vez de un "no me fio" generico.
#  - Preguntas frecuentes (quien eres, que necesitas, que haces) reciben
#    respuestas concretas y honestas.

const SurvivorBotManagerScript = preload("res://scripts/SurvivorBotManager.gd")
const BotDialogue = preload("res://scripts/bot_ai/BotDialogue.gd")

var failures := 0

func check(ok: bool, msg: String) -> void:
	if ok:
		print("PASS: ", msg)
	else:
		failures += 1
		print("FAIL: ", msg)

class FakeDayCycle extends Node:
	var time_of_day := 14.0
	var ambient_temp := 15.0
	var weather_darkness := 0.0
	func get_ambient_temperature() -> float:
		return ambient_temp
	func is_night() -> bool:
		return DayNightCycle.is_night_at(time_of_day)

class FakeNet extends Node:
	var is_host := true
	var is_connected := false
	var is_dedicated_server := false
	var peer = null
	var players := {}
	var animals := {}
	var authoritative_weather := {}
	var relay_log: Array = []
	var gift_taken_log: Array = []
	func get_my_id() -> int:
		return 1
	func peer_alive(_pid: int) -> bool:
		return true
	func snapshot_recipients() -> Array[int]:
		return []
	func _broadcast_player_list() -> void:
		pass
	func relay_actor_chat(sender_id: int, sender_name: String, text: String, target_peer_id: int, target_name: String = "") -> void:
		relay_log.append({"from_id": sender_id, "from": sender_name, "to_id": target_peer_id, "to": target_name, "text": text})
	func bot_gift_taken(item_name: String, item_type: String) -> void:
		gift_taken_log.append({"name": item_name, "type": item_type})

class TestWorld extends "res://scripts/Main.gd":
	var reject_pickup := false
	func is_action_depleted(action_id: String) -> bool:
		return (reject_pickup and action_id.begins_with("pickup_")) or super.is_action_depleted(action_id)
	var water_rect := Rect2(100000.0, 100000.0, 4.0, 4.0)
	var water_depth := 1.0
	var road_rect := Rect2(200000.0, 200000.0, 4.0, 4.0)
	var river_segs: Array = []
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void:
		pass
	func _save_world_change_silent() -> void:
		pass
	func _get_exact_ground_y(_x: float, _z: float, _from_y: float = 500.0) -> float:
		return 0.4
	func get_river_depth_at(pos: Vector3) -> float:
		return water_depth if water_rect.has_point(Vector2(pos.x, pos.z)) else 0.0
	func _is_on_road(pos: Vector3) -> bool:
		return road_rect.has_point(Vector2(pos.x, pos.z))
	func _is_player_in_house(_pos: Vector3) -> bool:
		return false
	func _default_river_segments() -> Array:
		return river_segs
	func _net_player_hit_event(_peer_id: int, _kind: String, _pos: Vector3) -> void:
		pass
	func _can_place_ground_vegetation(_pos: Vector3, _river_margin := 0.8, _short_grass := false) -> bool:
		return true

func _initialize() -> void:
	call_deferred("run")

func _make_world() -> Array:
	var world := TestWorld.new()
	root.add_child(world)
	current_scene = world
	var fnet := FakeNet.new()
	fnet.name = "NetworkManager"
	root.add_child(fnet)
	world.net = fnet
	var dc := FakeDayCycle.new()
	world.add_child(dc)
	world.day_cycle = dc
	return [world, fnet]

func _make_human_proxy(world, sender_id: int, pos: Vector3, items: Array = []) -> Node3D:
	var p := Node3D.new()
	p.name = "ServerProxy_%d" % sender_id
	world.add_child(p)
	p.global_position = pos
	p.set_meta("peer_id", sender_id)
	p.set_meta("client_id", "tester_%d" % sender_id)
	p.set_meta("bot_name", "Tester")
	p.set_meta("has_real_pos", true)
	p.set_meta("proxy_dead", false)
	p.set_meta("saved_inventory", items.duplicate(true))
	p.set_meta("saved_health", 100.0)
	p.set_meta("saved_hunger", 100.0)
	p.set_meta("saved_thirst", 100.0)
	world.server_proxies[sender_id] = p
	world.net.players[sender_id] = {"name": "Tester", "char_name": "Tester"}
	p.add_to_group("net_player_proxy")
	return p

func _give_bot_weapon(b: Dictionary, weapon_name: String) -> void:
	var inv: Array = b["proxy"].get_meta("saved_inventory", [])
	inv.append({"name": weapon_name, "type": "weapon", "weight": 3.0, "quantity": 1, "use_value": 0.0})
	b["proxy"].set_meta("saved_inventory", inv)

func _last_reply_to(fnet: FakeNet, bot_id: int, player_id: int) -> String:
	var out := ""
	for m in fnet.relay_log:
		if int(m.get("from_id", 0)) == bot_id and int(m.get("to_id", 0)) == player_id:
			out = str(m.get("text", ""))
	return out

func _acts_include(text: String, act: String) -> bool:
	for a in BotDialogue.classify_acts(text):
		if str(a.get("act", "")) == act:
			return true
	return false

func run() -> void:
	var mem_path := "user://test_bot_dialogue_mem.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(mem_path))

	# ================= A) NLU pura =================
	check(_acts_include("escuchame, juntos somos mas fuertes que los lobos", "argue_safety"),
		"A1 'juntos somos mas fuertes' se entiende como argumento de seguridad")
	check(_acts_include("you won't survive alone out here", "argue_safety"),
		"A2 ingles: 'you won't survive alone' tambien es argumento de seguridad")
	check(_acts_include("te protejo, conmigo nadie te tocara", "argue_protection"),
		"A3 'te protejo' se entiende como oferta de proteccion")
	check(_acts_include("i will cover your back", "argue_protection"),
		"A4 ingles: 'i will cover your back' es proteccion")
	check(_acts_include("tengo comida y agua para ti si vienes", "argue_supplies"),
		"A5 'tengo comida y agua para ti' es argumento de suministros")
	check(_acts_include("vengo en paz, no quiero pelear contigo", "peace"),
		"A6 'vengo en paz / no quiero pelear' es intencion de paz")
	check(_acts_include("que necesitas?", "ask_need") and _acts_include("what do you need?", "ask_need"),
		"A7 la pregunta por necesidades se entiende en ambos idiomas")
	check(_acts_include("por que no confias en mi?", "ask_terms"),
		"A8 'por que no confias en mi' pregunta por las condiciones")
	check(_acts_include("quien eres?", "ask_who") and _acts_include("what are you doing?", "ask_doing"),
		"A9 preguntas de identidad y de actividad")
	check(not _acts_include("hola buenas", "argue_safety") and _acts_include("hola buenas", "greet"),
		"A10 un saludo simple no se confunde con argumentos")
	check(_acts_include("I'll protect you", "argue_protection") and _acts_include("Where's water?", "ask_where"),
		"Las contracciones se normalizan igual en frases y palabras clave")
	check(not _acts_include("no tengo comida", "argue_supplies") and not _acts_include("no eres fuerte", "compliment"),
		"Las negaciones no se convierten en promesas ni en halagos")

	var elena_pers: Dictionary = SurvivorBotManagerScript.BOT_CONFIGS[0]["personality"]
	var kael_pers: Dictionary = SurvivorBotManagerScript.BOT_CONFIGS[2]["personality"]
	var w_e: float = BotDialogue.argument_weight("compliment", elena_pers)
	var w_k: float = BotDialogue.argument_weight("compliment", kael_pers)
	check(w_e > 0.7 and w_k < 0.35,
		"A11 la adulacion convence a Elena (%.2f) y no a Kael (%.2f)" % [w_e, w_k])
	var cap_e: float = BotDialogue.talk_cap(elena_pers)
	var cap_k: float = BotDialogue.talk_cap(kael_pers)
	check(cap_e >= 0.30 and cap_k < 0.16,
		"A12 el techo de palabra de Elena (%.2f) permite convencerla hablando; el de Kael (%.2f) no" % [cap_e, cap_k])

	# ================= B) Integracion persuasiva =================
	var w := _make_world()
	var world: TestWorld = w[0]
	var fnet: FakeNet = w[1]
	var mgr := SurvivorBotManagerScript.new()
	mgr.name = "SurvivorBotManager"
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.memory_path = mem_path
	mgr.setup(world)

	var elena: Dictionary = mgr.bots[901]
	var carlos: Dictionary = mgr.bots[902]
	var kael: Dictionary = mgr.bots[903]
	var ataulfo: Dictionary = mgr.bots[904]
	var human := _make_human_proxy(world, 7, (elena["proxy"] as Node3D).global_position + Vector3(3.0, 0.0, 0.0))
	_give_bot_weapon(kael, "Cuchillo")

	# B1) Argumentos variados suben la confianza de Elena sin regalos
	var rel_e := mgr._chat_touch_rel(901, "tester_7", "Tester")
	rel_e["trust"] = 0.0
	rel_e["hostility"] = 0.65
	var trust0 := 0.0
	mgr.on_chat_received(901, 7, "Tester", "escucha, juntos somos mas fuertes, solo no vas a durar")
	var t1 := float(mgr.get_bot_relationship(901, "tester_7").get("trust", 0.0))
	check(t1 > trust0 + 0.02, "B1 un argumento de seguridad sube la confianza (+%.3f)" % (t1 - trust0))
	mgr.on_chat_received(901, 7, "Tester", "te protejo, conmigo nadie te tocara")
	var t2 := float(mgr.get_bot_relationship(901, "tester_7").get("trust", 0.0))
	mgr.on_chat_received(901, 7, "Tester", "eres fuerte, necesito a alguien como tu")
	var t3 := float(mgr.get_bot_relationship(901, "tester_7").get("trust", 0.0))
	check(t2 > t1 + 0.02 and t3 > t2 + 0.02, "B1b argumentos variados siguen sumando confianza")

	# B2) Repetir la misma cantinela cansa: rendimiento decreciente
	mgr.on_chat_received(901, 7, "Tester", "juntos somos mas fuertes, de verdad")
	var t4 := float(mgr.get_bot_relationship(901, "tester_7").get("trust", 0.0))
	check(t4 - t3 < (t1 - trust0) * 0.6,
		"B2 repetir el mismo argumento apenas suma (%.3f vs %.3f la primera vez)" % [t4 - t3, t1 - trust0])

	# B3) Techo de palabra: a Kael la charla no le mueve apenas
	var rel_k0 := mgr._chat_touch_rel(903, "tester_7", "Tester")
	rel_k0["trust"] = 0.0
	rel_k0["hostility"] = 0.65
	for line in ["juntos somos mas fuertes", "te protejo con mi vida", "eres el mejor, te admiro",
			"por favor, te lo suplico, hazme caso", "tengo comida y agua para ti",
			"vengo en paz, no soy tu enemigo", "los lobos nos acechan a los dos"]:
		mgr.on_chat_received(903, 7, "Tester", line)
	var tk := float(mgr.get_bot_relationship(903, "tester_7").get("trust", 0.0))
	check(tk < 0.16, "B3 Kael no se convence con palabras (trust=%.3f < 0.16)" % tk)

	# B4) Elena SI se convence solo hablando: argumentos variados + sigueme
	var rel_e2 := mgr.get_bot_relationship(901, "tester_7")
	rel_e2["hostility"] = 0.2
	for line in ["los lobos nos acechan a los dos, hay que unirse",
			"tengo comida y agua para ti, no te faltara",
			"por favor, ven conmigo, no quiero que te pase nada",
			"vengo en paz, jamas te haria dano"]:
		mgr.on_chat_received(901, 7, "Tester", line)
	var te := float(mgr.get_bot_relationship(901, "tester_7").get("trust", 0.0))
	mgr.on_chat_received(901, 7, "Tester", "sigueme")
	check(str(elena["faction"]) == "friendly",
		"B4 Elena se convierte en aliada SOLO HABLANDO (trust alcanzado=%.2f)" % te)
	# Deshacer la conversion para el resto de pruebas
	mgr._set_bot_faction(elena, "hostile")
	elena["team_leader_id"] = 0
	elena["proxy"].set_meta("team_leader_id", 0)

	# B5) Kael rechaza la alianza explicando que quiere PRUEBAS, no un no generico
	fnet.relay_log.clear()
	mgr.on_chat_received(903, 7, "Tester", "sigueme")
	var kref := _last_reply_to(fnet, 903, 7).to_lower()
	check(not kref.is_empty() and (kref.contains("prueba") or kref.contains("municion") or kref.contains("arma") or kref.contains("balas") or kref.contains("pala")),
		"B5 Kael explica que quiere pruebas/municion en vez de un no generico: '%s'" % kref)

	# B6) "vengo en paz" abre tregua igual que "alto ahi"
	kael["aggro_target"] = human
	kael["aggro_timer"] = 20.0
	mgr.on_chat_received(903, 7, "Tester", "vengo en paz, no quiero pelear")
	check(int(kael.get("_truce_peer", 0)) == 7 and float(kael.get("_truce_t", 0.0)) > 0.0,
		"B6 'vengo en paz' activa la tregua con el hostil")

	# B7) La paz se consolida en PACTO duradero: la charla en calma lo sella
	var rel_k2 := mgr.get_bot_relationship(903, "tester_7")
	rel_k2["trust"] = 0.30
	rel_k2["hostility"] = 0.4
	mgr.on_chat_received(903, 7, "Tester", "no soy tu enemigo, podemos convivir en paz")
	var pact_k := bool(mgr.get_bot_relationship(903, "tester_7").get("pact", false))
	check(pact_k, "B7 con confianza suficiente y hostilidad baja la charla sella un pacto duradero")
	# Con el pacto, ni siquiera con la tregua expirada Kael elige al jugador como presa
	kael["_truce_t"] = 0.0
	kael["_truce_peer"] = 0
	kael["aggro_target"] = null
	kael["aggro_timer"] = 0.0
	human.global_position = (kael["proxy"] as Node3D).global_position + Vector3(5.0, 0.0, 0.0)
	var foe_pact := mgr._find_combat_foe(kael)
	check(foe_pact != human, "B7b el pacto mantiene la paz aunque la tregua haya expirado")

	# B8) Atacar rompe el pacto y reanuda la hostilidad
	mgr.record_social_event(903, "tester_7", "Tester", "attack", 0.5, "shot")
	check(not bool(mgr.get_bot_relationship(903, "tester_7").get("pact", false)),
		"B8 un ataque real rompe el pacto")
	var rel_k3 := mgr.get_bot_relationship(903, "tester_7")
	rel_k3["hostility"] = 0.9
	rel_k3["attacked"] = 3
	kael["sense_t"] = 0.0
	var foe_broken := mgr._find_combat_foe(kael)
	check(foe_broken == human, "B8b roto el pacto, el hostil vuelve a ver al jugador como amenaza")
	kael["aggro_target"] = null
	kael["aggro_timer"] = 0.0
	kael["_s_foe"] = null

	# B9) Preguntas concretas, respuestas concretas
	elena["hunger"] = 25.0
	fnet.relay_log.clear()
	mgr.on_chat_received(901, 7, "Tester", "que necesitas?")
	var need_reply := _last_reply_to(fnet, 901, 7).to_lower()
	check(need_reply.contains("comida") or need_reply.contains("comer") or need_reply.contains("hambre"),
		"B9 hambrienta, 'que necesitas' responde comida: '%s'" % need_reply)
	elena["hunger"] = 90.0
	fnet.relay_log.clear()
	mgr.on_chat_received(901, 7, "Tester", "quien eres?")
	var who_reply := _last_reply_to(fnet, 901, 7)
	check(who_reply.to_lower().contains("elena"), "B9b 'quien eres' responde con su nombre: '%s'" % who_reply)

	# B10) La persuasion tambien funciona en ingles
	var rel_c := mgr._chat_touch_rel(902, "tester_7", "Tester")
	rel_c["trust"] = 0.0
	rel_c["hostility"] = 0.65
	mgr.on_chat_received(902, 7, "Tester", "we are stronger together, i will protect you")
	var tc := float(mgr.get_bot_relationship(902, "tester_7").get("trust", 0.0))
	check(tc > 0.04, "B10 argumentos en ingles tambien convencen (+%.3f)" % tc)

	# B11) La charla pacifica enfria la hostilidad de un hostil
	var rel_a := mgr._chat_touch_rel(904, "tester_7", "Tester")
	rel_a["trust"] = 0.0
	rel_a["hostility"] = 0.65
	var h0 := 0.65
	mgr.on_chat_received(904, 7, "Tester", "vengo en paz, no te voy a hacer dano")
	var h1 := float(mgr.get_bot_relationship(904, "tester_7").get("hostility", 1.0))
	check(h1 < h0 - 0.02, "B11 las palabras de paz enfrian la hostilidad (%.2f -> %.2f)" % [h0, h1])

	# B12) Ataulfo, el curioso: enseñarle algo vale mas que la adulacion
	var wteach_a: float = BotDialogue.argument_weight("teach", ataulfo_personality(mgr))
	var wcomp_a: float = BotDialogue.argument_weight("compliment", ataulfo_personality(mgr))
	check(wteach_a > wcomp_a, "B12 a Ataulfo le convencen mas los descubrimientos que los halagos")

	# ================= C) El LLM habla sabiendo lo decidido =================
	# C1) El prompt describe el caracter EN PALABRAS, no solo en numeros:
	# Kael (agresividad 0.86, desconfianza 0.92) es muy agresivo y extremadamente
	# desconfiado; el modelo escribe acorde sin tener que interpretar floats.
	var prompt_k: String = mgr._chat_build_prompt(kael, "reply", 7, "Tester", "hola", "talk")
	check(prompt_k.contains("muy agresivo") and prompt_k.contains("extremadamente desconfiado"),
		"C1 el prompt describe el caracter de Kael en palabras")
	var prompt_e: String = mgr._chat_build_prompt(elena, "reply", 7, "Tester", "hola", "talk")
	check(not prompt_e.contains("extremadamente desconfiado"),
		"C1b el caracter de Elena no se confunde con el de Kael")

	# C2) Memoria de la conversacion: el prompt de respuesta incluye lo que
	# cada uno dijo antes — el bot puede referirse a ello en vez de improvisar.
	mgr._chat_conv_log = {}
	mgr.on_chat_received(901, 7, "Tester", "hola elena, venimos del pueblo del rio")
	mgr._bot_chat_send(elena, 7, "Tester", "hola, que tal por el pueblo", "reply", "")
	var prompt_m: String = mgr._chat_build_prompt(elena, "reply", 7, "Tester", "seguimos hablando", "talk")
	check(prompt_m.contains("venimos del pueblo") and prompt_m.contains("que tal por el pueblo"),
		"C2 el prompt incluye la conversacion reciente de ambos")

	# C3) La decision persuasiva llega al hilo de respuesta: un argumento puro
	# (sin orden ni pregunta) deja nota de lo que esta consiguiendo el jugador.
	elena["_chat_inbox"] = {}
	mgr.on_chat_received(901, 7, "Tester", "te protejo, conmigo estaras a salvo de los lobos")
	var inbox_c: Dictionary = elena.get("_chat_inbox", {})
	check(not str(inbox_c.get("note", "")).is_empty(),
		"C3 un argumento persuasivo deja nota de decision para la respuesta")

	# C4) Y esa nota entra en el prompt del modelo: sabe que le ofrecen
	# proteccion y si le esta convenciendo o no.
	var prompt_n: String = mgr._chat_build_prompt(elena, "reply", 7, "Tester", "te protejo, conmigo estaras a salvo", "talk",
		"te ofrece proteccion; te esta convenciendo poco a poco")
	check(prompt_n.contains("proteccion") and prompt_n.contains("convenciendo"),
		"C4 la nota de decision aparece en el prompt del modelo")

	# C5) La nota dice la verdad sobre la relacion: cuando la confianza no da,
	# el bot sabe que aun no se fia; cuando roza el umbral, que casi esta.
	var note_low: String = mgr._chat_persuasion_note(elena, "tester_7", ["argue_protection"], false)
	var rel_c5 := mgr.get_bot_relationship(901, "tester_7")
	rel_c5["trust"] = 0.02
	note_low = mgr._chat_persuasion_note(elena, "tester_7", ["argue_protection"], false)
	check(note_low.contains("proteccion") and (note_low.contains("no te fias") or note_low.contains("apenas")),
		"C5 con confianza baja la nota admite la desconfianza: '%s'" % note_low)
	rel_c5["trust"] = 0.30
	var note_high: String = mgr._chat_persuasion_note(elena, "tester_7", ["argue_protection"], false)
	check(note_high.contains("casi") or note_high.contains("empieza"), 
		"C5b cerca del umbral la nota reconoce el acercamiento: '%s'" % note_high)

	# ================= D) La voz ya no va con bots =================
	# El canal de voz es exclusivamente entre jugadores humanos: el manager
	# no expone maquinaria de escucha STT ni de voz sintetizada.
	for gone in ["on_voice_received", "_voice_tick", "_tts_enqueue_job", "_voice_poll_jobs"]:
		check(not mgr.has_method(gone), "D1 el manager ya no expone %s" % gone)
	check(mgr.get("_voice_notice_log") == null and mgr.get("_tts_jobs") == null,
		"D2 ni avisos de voz ni trabajos TTS existen en el manager")

	_check_conversations(mgr, world, fnet, human)
	print("BotDialogueRegression: failures=%d" % failures)
	if failures > 0:
		quit(1)
	else:
		quit(0)

func _check_conversations(mgr: SurvivorBotManager, world: TestWorld, net: FakeNet, player: Node3D) -> void:
	var b: Dictionary = mgr.bots[902]
	mgr._set_bot_faction(b, "friendly")
	var pos: Vector3 = b.proxy.global_position
	player.global_position = pos + Vector3(3, 0, 0)
	_make_human_proxy(world, 8, player.global_position)
	for id in [7, 8]:
		var rel := mgr._chat_touch_rel(902, "tester_%d" % id, "Tester")
		rel.trust = 0.9
		rel.hostility = 0.0
		rel.pact = true
	var bread := {"name": "Pan", "type": "food", "quantity": 1, "use_value": 20.0}
	var bottle := {"name": "Botella de agua llena", "type": "water", "quantity": 1, "use_value": 35.0}
	player.set_meta("saved_inventory", [bread.duplicate()])
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "No te doy pan")
	mgr.on_chat_received(902, 7, "Tester", "No necesito agua, gracias")
	check(player.get_meta("saved_inventory").size() == 1 and b.proxy.get_meta("saved_inventory").size() == 2,
		"La negación de un regalo o de una petición no mueve objetos")
	player.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Te doy pan si me das agua")
	check(player.get_meta("saved_inventory").size() == 2 and b.proxy.get_meta("saved_inventory").size() == 2,
		"Proponer un intercambio no autoriza a llevarse un regalo")
	mgr.on_chat_received(902, 7, "Tester", "Te doy pan o agua, elige")
	check(player.get_meta("saved_inventory").size() == 2 and "?" in _last_reply_to(net, 902, 7),
		"Si la oferta es ambigua pide concretar antes de retirar nada")
	mgr.on_chat_received(902, 7, "Tester", "Quizá te doy pan")
	check(player.get_meta("saved_inventory").size() == 2, "Una posible oferta no autoriza retirar el pan")
	mgr.on_chat_received(902, 7, "Tester", "Te doy las gracias por el agua")
	check(player.get_meta("saved_inventory").size() == 2, "Dar las gracias no devuelve una botella")
	net.relay_log.clear()
	mgr.on_chat_received(902, 7, "Tester", "Te doy algo")
	check("?" in _last_reply_to(net, 902, 7), "Pide concretar un regalo sin objeto")
	player.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Tengo agua, te doy pan")
	check(player.get_meta("saved_inventory").size() == 1 and player.get_meta("saved_inventory")[0].type == "water",
		"Mencionar el agua que lleva antes de ofrecer pan no autoriza regalarla")
	player.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Te doy pan, no agua")
	check(player.get_meta("saved_inventory").size() == 1 and player.get_meta("saved_inventory")[0].type == "water",
		"Al regalar pan no se retira la alternativa negada")
	var flask := bottle.duplicate()
	flask.name = "Cantimplora"
	player.set_meta("saved_inventory", [bottle.duplicate(), flask])
	mgr.on_chat_received(902, 7, "Tester", "Te doy una botella de agua")
	check(player.get_meta("saved_inventory").size() == 1 and player.get_meta("saved_inventory")[0].name == flask.name,
		"Una botella de agua no se sustituye por la cantimplora")
	player.set_meta("saved_inventory", [flask.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "I give you a bottle of water")
	check(player.get_meta("saved_inventory").size() == 1, "Si falta la botella ofrecida no retira otro recipiente")
	b.proxy.set_meta("saved_inventory", [bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Dame la cantimplora de agua")
	check(mgr._bot_has_drink(b.proxy) and "no llevo" in _last_reply_to(net, 902, 7).to_lower(),
		"Pedir la cantimplora tampoco autoriza soltar una botella ni inventar que tiene sed")
	player.set_meta("saved_inventory", [bread.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "I give you bread")
	check(player.get_meta("saved_inventory").is_empty(), "Una oferta afirmativa en inglés entrega el objeto nombrado")
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Do not give me water")
	mgr.on_chat_received(902, 7, "Tester", "No bebas agua")
	mgr.on_chat_received(902, 7, "Tester", "Don't drink water")
	check(mgr._bot_has_drink(b.proxy) and not b.get("_forced_drink", false), "Una orden negada no transfiere ni consume la botella")
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "No tengo sed")
	mgr.on_chat_received(902, 7, "Tester", "¿Tienes hambre?")
	check(b.proxy.get_meta("saved_inventory").size() == 2 and "hambre" in _last_reply_to(net, 902, 7),
		"Una pregunta por el estado del bot y una necesidad negada no piden suministros")
	mgr.on_chat_received(902, 7, "Tester", "¿Tienes sed o necesitas agua?")
	check(mgr._bot_has_drink(b.proxy) and "sed" in _last_reply_to(net, 902, 7),
		"Preguntar por su sed no le hace soltar una botella")
	var before_stock := world._dropped_items.size()
	var rations := bread.duplicate()
	rations.quantity = 3
	var empty := bottle.duplicate()
	empty.durability = 0.0
	b.proxy.set_meta("saved_inventory", [rations, bottle.duplicate(), empty])
	mgr.on_chat_received(902, 7, "Tester", "¿Cuánta comida llevas?")
	check("3" in _last_reply_to(net, 902, 7), "Cuenta raciones, no pilas, al preguntar por la comida")
	mgr.on_chat_received(902, 7, "Tester", "How much water do you have?")
	check("1" in _last_reply_to(net, 902, 7) and "agua" in _last_reply_to(net, 902, 7),
		"Cuenta solo los recipientes que aún contienen agua")
	mgr.on_chat_received(902, 7, "Tester", "¿Tienes agua?")
	mgr.on_chat_received(902, 7, "Tester", "Do you have food?")
	check(world._dropped_items.size() == before_stock and mgr._bot_drink_count(b.proxy) == 1
		and mgr._bot_food_meals_carried(b.proxy) == 3, "Consultar las reservas no ordena una entrega")
	for question in ["Carlos, ¿tienes agua?", "Do you have any water left?", "¿Llevas agua encima?"]:
		net.relay_log.clear()
		mgr.on_chat_received(902, 7, "Tester", question)
		check("agua" in _last_reply_to(net, 902, 7) and mgr._bot_drink_count(b.proxy) == 1
			and world._dropped_items.size() == before_stock, "Responde sin soltar agua: " + question)
	mgr.on_chat_received(902, 7, "Tester", "Quizá necesito comida")
	mgr.on_chat_received(902, 7, "Tester", "I'm not sure if I need bread")
	check(mgr._bot_food_meals_carried(b.proxy) == 3, "Dudar de una necesidad no ordena una entrega")
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	var rel7 := mgr.get_bot_relationship(902, "tester_7")
	var refused := int(rel7.get("refused", 0))
	b["_asked"] = {"id": 7, "need": "comida", "t": Time.get_ticks_msec()}
	mgr.on_chat_received(902, 7, "Tester", "No sé si tienes agua")
	mgr.on_chat_received(902, 7, "Tester", "No necesito una venda")
	check(mgr._bot_has_drink(b.proxy) and not b._asked.is_empty() and int(rel7.get("refused", 0)) == refused,
		"Una duda y una necesidad negada no ordenan una entrega ni rechazan otra petición pendiente")
	mgr.on_chat_received(902, 7, "Tester", "No puedo darte comida")
	check(b._asked.is_empty() and int(rel7.get("refused", 0)) == refused,
		"No poder ayudar no es negarse")
	_check_gifts(mgr, world, net, player, b, bread)
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	net.relay_log.clear()
	mgr.on_chat_received(902, 7, "Tester", "Dame algo, por favor")
	check("agua" in _last_reply_to(net, 902, 7).to_lower() and b.proxy.get_meta("saved_inventory").size() == 2,
		"Si falta el objeto pregunta en vez de escogerlo al azar")
	mgr.on_chat_received(902, 8, "Tester", "Agua")
	check(mgr._bot_has_drink(b.proxy), "Otra persona no puede completar la petición")
	mgr.on_chat_received(902, 7, "Tester", "Agua, por favor")
	check(not mgr._bot_has_drink(b.proxy) and mgr._bot_has_edible_food(b.proxy),
		"La aclaración de la misma persona entrega solo lo que pidió")
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), flask.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Dame algo")
	mgr.on_chat_received(902, 7, "Tester", "Una botella de agua, por favor")
	check(mgr._bot_drink_count(b.proxy) == 1 and mgr._bot_item_count(b.proxy, "Cantimplora") == 1,
		"Una aclaración con artículo mantiene el recipiente que se pidió")
	mgr.on_chat_received(902, 7, "Tester", "Give me something")
	mgr.on_chat_received(902, 7, "Tester", "A canteen, please")
	check(not mgr._bot_has_drink(b.proxy) and mgr._bot_has_edible_food(b.proxy),
		"La aclaración también admite un artículo en inglés")
	mgr.on_chat_received(902, 7, "Tester", "Dame algo")
	mgr.on_chat_received(902, 7, "Tester", "Ya tengo pan")
	check(mgr._bot_has_edible_food(b.proxy), "Una afirmación con el nombre de un objeto no es una aclaración")
	world.reject_pickup = true
	mgr.on_chat_received(902, 7, "Tester", "Dame comida")
	check(mgr._bot_has_edible_food(b.proxy) and "no" in _last_reply_to(net, 902, 7).to_lower(),
		"Si falla la entrega en el suelo no pierde el objeto ni dice que lo dejó")
	world.reject_pickup = false
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Tengo comida, pero necesito agua")
	check(mgr._bot_has_edible_food(b.proxy) and not mgr._bot_has_drink(b.proxy),
		"Selecciona lo que falta y no lo que la persona ya lleva")
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Dame agua, no comida")
	check(mgr._bot_has_edible_food(b.proxy) and not mgr._bot_has_drink(b.proxy),
		"Descarta la alternativa negada, no la que se pide")
	var hints: int = b._mem.known_locations.size()
	mgr.on_chat_received(902, 7, "Tester", "Dame comida aquí")
	check(not mgr._bot_has_edible_food(b.proxy) and b._mem.known_locations.size() == hints,
		"El lugar de entrega no se aprende como una fuente de comida")
	b.proxy.set_meta("saved_inventory", [bottle.duplicate()])
	player.global_position.x += 100
	for i in 2:
		mgr.on_chat_received(902, 7, "Tester", "Dame agua")
	check(mgr._bot_has_drink(b.proxy) and "acércate" in _last_reply_to(net, 902, 7).to_lower(),
		"No deja provisiones a cien metros y explica cómo acercarse")
	player.global_position = pos + Vector3(3, 0, 0)
	b.thirst = 10.0
	mgr.on_chat_received(902, 7, "Tester", "¿Tienes agua?")
	check(mgr._bot_has_drink(b.proxy) and "sed" in _last_reply_to(net, 902, 7).to_lower(),
		"Dice por qué necesita su última botella")
	net.relay_log.clear()
	mgr.on_chat_received(902, 7, "Tester", "I'm thirsty, can you spare a drink?")
	check(mgr._bot_has_drink(b.proxy) and "sed" in _last_reply_to(net, 902, 7).to_lower(),
		"Entiende una petición de agua en inglés y respeta la misma reserva")
	b.proxy.set_meta("saved_inventory", [])
	b.hunger = 42.0
	mgr.on_chat_received(902, 7, "Tester", "¿Qué necesitas?")
	check("agua" in _last_reply_to(net, 902, 7).to_lower() and mgr._chat_request_need(b) == "agua",
		"La respuesta coincide con la necesidad más urgente")
	b.hunger = 95.0
	b.thirst = 70.0
	b.proxy.set_meta("saved_inventory", [bread.duplicate(), bottle.duplicate()])
	mgr.on_chat_received(902, 7, "Tester", "Bebe agua")
	mgr._maintain_bot_needs(b, 0.1)
	check(b.thirst > 70 and not mgr._bot_has_drink(b.proxy) and mgr._bot_has_edible_food(b.proxy),
		"Beber consume la botella, no una comida")
	var outsider: Dictionary = mgr.bots[903]
	outsider._mem.known_locations.clear()
	mgr.on_chat_received(902, 7, "Tester", "Aquí hay comida")
	player.global_position.x -= 40
	mgr.on_chat_received(902, 7, "Tester", "¿Dónde hay comida?")
	check("40 m" in _last_reply_to(net, 902, 7) and outsider._mem.known_locations.is_empty(),
		"Recuerda la comida sin difundir la pista a extraños")
	mgr.on_chat_received(902, 7, "Tester", "¿Hacemos equipo?")
	check(b.team_leader_id == 7, "Una alianza aceptada de palabra forma equipo")
	mgr.on_chat_received(902, 7, "Tester", "Quédate aquí")
	mgr.on_chat_received(902, 7, "Tester", "No te haré daño, sígueme")
	check(b.follow_mode == "follow", "La negación de una amenaza no invalida la orden siguiente")
	mgr.on_chat_received(902, 8, "Tester", "Espera aquí")
	check(b.follow_mode == "follow" and "equipo" in _last_reply_to(net, 902, 8).to_lower(),
		"No promete esperar a un tercero ignorando la orden del líder")
	world.river_segs = [{"center": player.global_position}]
	mgr.on_chat_received(902, 7, "Tester", "Aquí hay agua, quédate aquí")
	mgr.on_chat_received(902, 7, "Tester", "¿Qué haces?")
	check(b.follow_mode == "stay" and mgr._known_water_pos(b).is_finite() and "esper" in _last_reply_to(net, 902, 7).to_lower(),
		"Recuerda la pista y espera de verdad en vez de decir que está siguiendo al líder")
	mgr.on_chat_received(902, 7, "Tester", "Hola")
	mgr.on_chat_received(902, 7, "Tester", "¿Quién eres?")
	check(b._chat_inbox.is_empty(), "La pregunta resuelta sustituye al saludo pendiente de la misma persona")
	mgr._chat_pending = {"bot_id": 902, "to_id": 7, "to_name": "Tester", "kind": "reply", "t": Time.get_ticks_msec()}
	mgr.on_chat_received(902, 7, "Tester", "¿Qué necesitas?")
	var before := net.relay_log.size()
	mgr._chat_on_response(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		'{"choices":[{"message":{"content":"Antes iba por otro camino"}}]}'.to_utf8_buffer())
	check(net.relay_log.size() == before, "El modelo no contesta a un turno ya sustituido")
	mgr._bot_chat_send(b, 7, "Tester", "El mensaje privado de ayer", "reply")
	check("mensaje privado" not in mgr._chat_build_prompt(b, "reply", 8, "Tester", "hola", "greet"),
		"El modelo no recibe mensajes de otra conversación")
	mgr.on_chat_received(902, 8, "Tester", "Hola, secreto del viajero")
	mgr._chat_pending = {"bot_id": 902, "to_id": 8, "kind": "reply", "t": Time.get_ticks_msec()}
	world._on_remote_player_disconnected(8)
	_make_human_proxy(world, 8, player.global_position)
	before = net.relay_log.size()
	mgr._chat_on_response(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		'{"choices":[{"message":{"content":"Respuesta para el anterior"}}]}'.to_utf8_buffer())
	check(net.relay_log.size() == before and b._chat_inbox.is_empty()
		and "secreto del viajero" not in mgr._chat_build_prompt(b, "reply", 8, "Nuevo", "hola", "greet")
		and "mensaje privado" in mgr._chat_build_prompt(b, "reply", 7, "Tester", "hola", "greet"),
		"Reutilizar el ID de conexión no hereda mensajes ni respuestas y no borra otros hilos")
	_check_shared_water(mgr, world, bottle)

func _check_gifts(mgr: SurvivorBotManager, world: TestWorld, net: FakeNet, player: Node3D, b: Dictionary, bread: Dictionary) -> void:
	var rel := mgr.get_bot_relationship(902, "tester_7")
	var credit := int(rel.get("helped", 0))
	var drops := world._dropped_items.size()
	var tin := {"name": "Lata de judias abierta", "type": "food", "quantity": 1,
		"weight": 0.2, "use_value": 12.0, "durability": 2.0, "max_durability": 10.0}
	player.set_meta("saved_inventory", [tin.duplicate()])
	b.proxy.set_meta("saved_inventory", [])
	mgr.on_chat_received(902, 7, "Tester", "Te doy pan")
	check(player.get_meta("saved_inventory").size() == 1 and b.proxy.get_meta("saved_inventory").is_empty(),
		"Si no hay pan no se lleva otra comida del jugador")
	player.set_meta("saved_inventory", [bread.duplicate()])
	b.proxy.set_meta("saved_inventory", [{"name": "Tronco", "type": "resource", "weight": 4.0, "quantity": 50}])
	b["_asked"] = {"id": 7, "need": "comida", "t": Time.get_ticks_msec()}
	mgr.on_chat_received(902, 7, "Tester", "Te doy pan")
	check(player.get_meta("saved_inventory").size() == 1 and world._dropped_items.size() == drops
		and not b._asked.is_empty() and int(rel.get("helped", 0)) == credit and "cabe" in _last_reply_to(net, 902, 7),
		"Sin espacio rechaza la oferta sin perder objetos ni dar por cumplida la petición")
	player.set_meta("saved_inventory", [tin.duplicate()])
	b.proxy.set_meta("saved_inventory", [])
	mgr.on_chat_received(902, 7, "Tester", "Te doy una lata")
	var inv: Array = b.proxy.get_meta("saved_inventory")
	check(player.get_meta("saved_inventory").is_empty() and inv.size() == 1
		and inv[0].get("durability") == 2.0 and inv[0].get("max_durability") == 10.0
		and b._asked.is_empty() and int(rel.get("helped", 0)) == credit + 1,
		"El regalo conserva las porciones reales y solo entonces completa la petición")
	mgr.on_chat_received(902, 7, "Tester", "Dame pan")
	check(mgr._bot_has_edible_food(b.proxy) and world._dropped_items.size() == drops,
		"Si le piden pan no entrega una lata en su lugar")
	b.proxy.set_meta("saved_inventory", [tin.duplicate()])
	var fuller := tin.duplicate()
	fuller.durability = 8.0
	player.set_meta("saved_inventory", [fuller])
	mgr.on_chat_received(902, 7, "Tester", "Te doy una lata")
	inv = b.proxy.get_meta("saved_inventory")
	check(inv.size() == 2 and inv[0].durability == 2.0 and inv[1].durability == 8.0,
		"Dos latas con porciones diferentes no se rellenan ni se vacían al apilarlas")
	b["_asked"] = {"id": 7, "need": "comida", "t": Time.get_ticks_msec()}
	b.proxy.set_meta("saved_inventory", [])
	player.set_meta("saved_inventory", [{"name": "Carne cruda", "type": "food", "quantity": 1}])
	mgr.on_chat_received(902, 7, "Tester", "Te doy carne")
	check(mgr._bot_item_count(b.proxy, "Carne cruda") == 1 and not b._asked.is_empty(),
		"Aceptar carne cruda no satisface una petición de comida lista para comer")
	b["_asked"] = {}
	b.proxy.set_meta("saved_inventory", [{"name": "Venda", "type": "medical", "quantity": 1}])
	b.vstats.bleeding = 1.0
	mgr.on_chat_received(902, 7, "Tester", "¿Estás bien?")
	check("sangr" in _last_reply_to(net, 902, 7).to_lower() and mgr._bot_item_count(b.proxy, "Venda") == 1,
		"Responde según su herida real sin gastar la venda por la pregunta")
	mgr.on_chat_received(902, 7, "Tester", "Dame una venda")
	check(mgr._bot_item_count(b.proxy, "Venda") == 1 and "curar" in _last_reply_to(net, 902, 7),
		"Si sangra explica que necesita su última venda")
	b.vstats.bleeding = 0.0
	b.proxy.set_meta("saved_inventory", [{"name": "Venda", "type": "medical", "quantity": 2}])
	mgr.on_chat_received(902, 7, "Tester", "Can you spare a bandage?")
	check(mgr._bot_item_count(b.proxy, "Venda") == 1, "Sin urgencia sí comparte una venda de repuesto")
	var quarter := {"name": "Botella de agua llena", "type": "water", "quantity": 1,
		"weight": 0.5, "use_value": 40.0, "max_durability": 100.0, "durability": 25.0}
	player.set_meta("saved_inventory", [quarter])
	b.proxy.set_meta("saved_inventory", [])
	mgr.on_chat_received(902, 7, "Tester", "Te doy agua")
	check(is_equal_approx(mgr._bot_carried_water_value(b.proxy), 10.0), "El viaje solo cuenta el agua que queda en la botella")
	b.thirst = 30.0
	b.eat_cooldown = 0.0
	mgr._maintain_bot_needs(b, 0.1)
	check(is_equal_approx(b.thirst, 40.0), "Beber la botella regalada no multiplica el agua restante")
	b.thirst = 90.0

func _check_shared_water(mgr: SurvivorBotManager, world: TestWorld, bottle: Dictionary) -> void:
	var elena: Dictionary = mgr.bots[901]
	var carlos: Dictionary = mgr.bots[902]
	# B4 dejó a Elena hostil. Una petición autónoma solo la hace un aliado.
	mgr.bots[903].proxy.global_position = Vector3(-100, 0.4, 100)
	mgr.bots[904].proxy.global_position = Vector3(-120, 0.4, 100)
	for bot in [elena, carlos]:
		mgr._set_bot_faction(bot, "friendly")
		bot.team_leader_id = 0
		bot.proxy.set_meta("team_leader_id", 0)
		bot.hunger = 90.0
		bot.thirst = 90.0
		bot.health = 100.0
		bot.aggro_target = null
		bot._s_foe = null
		bot._soc_t = 30.0
		bot.eat_cooldown = 0.0
		bot._mem.killers = {}
		bot._mem.relationships = {}
	for pair in [[901, 902], [902, 901]]:
		var rel := mgr._chat_touch_rel(pair[0], "bot_%d" % pair[1], str(pair[1]))
		rel.trust = 0.9
		rel.hostility = 0.0
	elena.proxy.global_position = Vector3(100, 0.4, 100)
	elena.pos = elena.proxy.global_position
	elena.thirst = 5.0
	elena.proxy.set_meta("saved_inventory", [])
	carlos.proxy.global_position = Vector3(108, 0.4, 100)
	carlos.proxy.set_meta("saved_inventory", [bottle.duplicate()])
	world.river_segs = [{"center": Vector3(0, 0.4, 100)}]
	elena._chat_inbox = {}
	elena._chat_cd = 0.0
	var count := world._dropped_items.size()
	mgr._bot_chat_tick(elena)
	check(world._dropped_items.size() == count + 1 and elena.has("_handoff"),
		"La sed activa una petición autónoma al compañero cercano y deja una sola botella")
	if world._dropped_items.size() != count + 1:
		return
	var drop: Dictionary = world._dropped_items.back()
	check(not mgr._bot_has_drink(carlos.proxy) and not mgr._bot_has_drink(elena.proxy)
		and mgr._find_nearby_valuable_loot(carlos, 4.0).is_empty(),
		"El donante no vuelve a recoger la botella mientras se acerca quien la pidió")
	check(int(mgr.get_bot_relationship(901, "bot_902").get("helped", 0)) == 0,
		"La mera promesa de una entrega no cuenta como ayuda recibida")
	for tick in 80:
		mgr._tick_bot(elena, 0.1)
		if elena.thirst > 30.0:
			break
	check(elena.thirst > 30.0 and world.is_action_depleted(drop.id)
		and elena.proxy.global_position.distance_to(mgr._loot_entry_pos(drop)) < 3.0,
		"La solicitante recoge y bebe el agua ofrecida en vez de irse al río lejano")
	mgr._collect_loot_entry(elena, drop)
	check(int(mgr.get_bot_relationship(901, "bot_902").get("helped", 0)) == 1 and not elena.has("_handoff")
		and not world._pickup_claims.has(drop.id) and not mgr._bot_has_drink(elena.proxy),
		"Una entrada de sentidos atrasada no repite la entrega ni deja una reserva")
	elena.thirst = 5.0
	carlos.proxy.set_meta("saved_inventory", [bottle.duplicate()])
	mgr._chat_give_item(carlos, "agua", 901)
	var other: Dictionary = world._dropped_items.back()
	elena["_last_attacker_msec"] = Time.get_ticks_msec()
	check(not mgr._bot_try_handoff(elena, 0.1) and not world._pickup_claims.has(other.id)
		and not world.is_action_depleted(other.id) and int(mgr.get_bot_relationship(901, "bot_902").helped) == 1,
		"Ante peligro inmediato libera la botella sin cobrar otra ayuda")

func ataulfo_personality(mgr) -> Dictionary:
	return (mgr.bots[904].get("cfg", {}) as Dictionary).get("personality", SurvivorBotManagerScript.BOT_CONFIGS[3]["personality"])
