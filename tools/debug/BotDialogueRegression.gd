extends SceneTree

# Regresion del dialogo persuasivo con los bots (chat de texto o voz
# transcrita — ambos entran por SurvivorBotManager.on_chat_received):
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
	func relay_actor_chat(sender_id: int, sender_name: String, text: String, target_peer_id: int, target_name: String = "") -> void:
		relay_log.append({"from_id": sender_id, "from": sender_name, "to_id": target_peer_id, "to": target_name, "text": text})
	func bot_gift_taken(item_name: String, item_type: String) -> void:
		gift_taken_log.append({"name": item_name, "type": item_type})

class TestWorld extends "res://scripts/Main.gd":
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

	# ================= D) Avisos de voz al jugador =================
	# La voz nunca se pierde en silencio: si nadie puede oir al jugador, el
	# juego se lo dice; si nombra a un bot que esta lejos, tambien.
	mgr._voice_notice_log = []
	# D1) Hablar sin ningun bot al alcance deja aviso para el jugador
	var pos0: Vector3 = human.global_position
	human.global_position = Vector3(-9000.0, 0.0, -9000.0) # ningun bot cerca
	mgr._voice_far_notice = {}
	mgr.on_voice_received(0, 7, "Tester", PackedByteArray([1, 2, 3, 4]))
	var n0 := ""
	for e in mgr._voice_notice_log:
		if int((e as Dictionary).get("sid", 0)) == 7:
			n0 = str((e as Dictionary).get("msg", ""))
	check(n0.contains("cerca") or n0.contains("oír") or n0.contains("oir"),
		"D1 sin bot al alcance la voz avisa al jugador: '%s'" % n0)
	# D1b) El aviso se modera: repetir la frase no machaca a avisos
	var count_before: int = mgr._voice_notice_log.size()
	mgr.on_voice_received(0, 7, "Tester", PackedByteArray([1, 2, 3, 4]))
	check(mgr._voice_notice_log.size() == count_before,
		"D1b el aviso de nadie-oye se repite como mucho cada 10 s")
	human.global_position = pos0

	# D2) Nombrar a un bot que esta demasiado lejos avisa de que no le oye
	var kael_pos0: Vector3 = (kael["proxy"] as Node3D).global_position
	(kael["proxy"] as Node3D).global_position = Vector3(9000.0, 0.0, 9000.0)
	human.global_position = (elena["proxy"] as Node3D).global_position + Vector3(3.0, 0.0, 0.0)
	mgr._voice_notice_log = []
	mgr._voice_far_notice = {}
	var vdir := ProjectSettings.globalize_path("user://voice_jobs/")
	DirAccess.make_dir_recursive_absolute(vdir)
	var vbase := "v_test_named_far"
	mgr._voice_jobs[vbase] = {"bot_id": 901, "sender_id": 7, "sender_name": "Tester", "born": Time.get_ticks_msec()}
	var vf := FileAccess.open(vdir + vbase + ".txt", FileAccess.WRITE)
	vf.store_string("kael ven aqui conmigo")
	vf.close()
	mgr._voice_poll_jobs()
	var n2 := ""
	for e in mgr._voice_notice_log:
		if int((e as Dictionary).get("sid", 0)) == 7:
			n2 = str((e as Dictionary).get("msg", ""))
	check(n2.to_lower().contains("kael"), "D2 nombrar a un bot lejano avisa nombrandolo: '%s'" % n2)
	(kael["proxy"] as Node3D).global_position = kael_pos0

	# D3) Con un bot al alcance la voz sigue el cauce normal sin aviso alguno
	mgr._voice_notice_log = []
	mgr._voice_far_notice = {}
	mgr.on_voice_received(0, 7, "Tester", PackedByteArray([1, 2, 3, 4]))
	check(mgr._voice_notice_log.is_empty(),
		"D3 con un bot al alcance no hay aviso de error")
	mgr._voice_bufs.clear()

	print("BotDialogueRegression: failures=%d" % failures)
	if failures > 0:
		quit(1)
	else:
		quit(0)

func ataulfo_personality(mgr) -> Dictionary:
	return (mgr.bots[904].get("cfg", {}) as Dictionary).get("personality", SurvivorBotManagerScript.BOT_CONFIGS[3]["personality"])
