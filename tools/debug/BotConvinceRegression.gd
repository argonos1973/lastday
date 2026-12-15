extends SceneTree

# Regresion del sistema "bots hostiles -> aliados por confianza":
#  - Los 3 bots (Elena 901, Carlos 902, Kael 903) nacen hostiles.
#  - Un hostil armado elige como objetivo a un humano proximo.
#  - La tregua por chat ("alto ahi") crea una pausa de fuego contra el emisor.
#  - "sigueme" con confianza suficiente convierte hostil -> friendly
#    (umbral por personalidad: Kael exige mucho mas que Elena).
#  - Hostilidad/ataques bloquean la conversion.
#  - "te doy pan" retira el item del inventario del jugador y lo da al bot.
#  - La allegiance persiste en memoria y el bot renace friendly.

const SurvivorBotManagerScript = preload("res://scripts/SurvivorBotManager.gd")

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

# Proxy de jugador humano remoto (servidor dedicado) con inventario propio.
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

func run() -> void:
	var mem_path := "user://test_bot_convince_mem.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(mem_path))
	var w := _make_world()
	var world: TestWorld = w[0]
	var fnet: FakeNet = w[1]

	var mgr := SurvivorBotManagerScript.new()
	mgr.name = "SurvivorBotManager"
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.memory_path = mem_path
	mgr.setup(world)

	# --- 1) Los 3 bots nacen hostiles ---
	check(mgr.bots.size() == SurvivorBotManagerScript.BOT_CONFIGS.size(), "Se crean todos los bots configurados")
	var all_hostile := true
	for bid in [901, 902, 903]:
		if str(mgr.bots[bid]["faction"]) != "hostile":
			all_hostile = false
	check(all_hostile, "Elena, Carlos y Kael nacen TODOS hostiles")

	# --- 1b) Un hostil SIN ARMA detecta al humano que se acerca y sale huyendo ---
	# Antes, _find_combat_foe devolvia null con las manos vacias: el bot se
	# quedaba quieto. Ahora el desarmado registra la amenaza y huye aunque el
	# humano tampoco lleve nada en la mano.
	var kael0: Dictionary = mgr.bots[903]
	kael0["proxy"].set_meta("saved_inventory", []) # manos vacias
	var kael0_pos0: Vector3 = (kael0["proxy"] as Node3D).global_position
	var human0 := _make_human_proxy(world, 71, kael0_pos0 + Vector3(18.0, 0.0, 0.0))
	kael0["sense_t"] = 0.0
	kael0["flee_until"] = 0.0
	kael0["sleeping"] = false
	var foe0 := mgr._find_combat_foe(kael0)
	check(foe0 == human0, "El bot desarmado detecta al humano cercano como amenaza")
	mgr._tick_bot(kael0, 0.2)
	check(float(kael0.get("flee_until", 0.0)) > 0.0 or float(kael0.get("hide_timer", 0.0)) > 0.0
		or (kael0["proxy"] as Node3D).global_position.distance_to(human0.global_position) > 18.0,
		"El bot desarmado sale huyendo del humano (flee/hide o alejamiento)")
	# La tregua vigente le permite acercarse sin que el bot huya
	kael0["_truce_peer"] = 71
	kael0["_truce_t"] = 60.0
	check(mgr._find_combat_foe(kael0) == null, "Con tregua el humano deja de ser amenaza para el desarmado")
	kael0["_truce_peer"] = 0
	kael0["_truce_t"] = 0.0
	# Armado de nuevo: NO huye del humano (cambia a combatir)
	kael0["proxy"].set_meta("saved_inventory", [{"name": "Cuchillo", "type": "weapon", "weight": 0.6, "quantity": 1, "use_value": 0.0}])
	kael0["flee_until"] = 0.0
	kael0["hide_timer"] = 0.0
	kael0["sense_t"] = 0.0
	var d_arm := (kael0["proxy"] as Node3D).global_position.distance_to(human0.global_position)
	mgr._tick_bot(kael0, 0.2)
	check(float(kael0.get("flee_until", 0.0)) <= 0.0 and float(kael0.get("hide_timer", 0.0)) <= 0.0
		and (kael0["proxy"] as Node3D).global_position.distance_to(human0.global_position) <= d_arm + 0.01,
		"El bot ARMADO no huye del humano: se queda a combatir")
	# Limpieza: sin huir, sin enemigo, posicion restaurada
	kael0["flee_until"] = 0.0
	kael0["hide_timer"] = 0.0
	kael0["aggro_target"] = null
	kael0["aggro_timer"] = 0.0
	kael0["_s_foe"] = null
	(kael0["proxy"] as Node3D).global_position = kael0_pos0
	world.server_proxies.erase(71)
	human0.queue_free()

	# --- 2) Un hostil armado elige al humano proximo como objetivo ---
	var kael: Dictionary = mgr.bots[903]
	var pan_stack := {"name": "Pan", "type": "food", "weight": 0.2, "quantity": 2, "use_value": 30.0}
	var human := _make_human_proxy(world, 7, kael["pos"] + Vector3(6.0, 0.0, 0.0), [pan_stack])
	_give_bot_weapon(kael, "Cuchillo")
	var foe := mgr._find_combat_foe(kael)
	check(foe == human, "Kael hostil armado toma al jugador cercano como objetivo")

	# --- 3) Tregua por chat: deja de disparar al emisor ---
	kael["_s_foe"] = human
	kael["aggro_target"] = human
	kael["is_aiming"] = true
	mgr.on_chat_received(903, 7, "Tester", "alto ahi, basta de disparar")
	check(int(kael.get("_truce_peer", 0)) == 7 and float(kael.get("_truce_t", 0.0)) > 0.0,
		"'alto ahi' activa la tregua (_truce_peer=7, _truce_t>0)")
	foe = mgr._find_combat_foe(kael)
	check(foe != human, "Con tregua vigente Kael ya no apunta al jugador")
	check(kael["_s_foe"] == null and not kael["is_aiming"], "La tregua baja el arma sin esperar otro escaneo")
	# A delayed team report can arrive after the chat response.
	kael["aggro_target"] = human
	kael["aggro_timer"] = 25.0
	check(mgr._find_combat_foe(kael) != human and kael["aggro_target"] == null, "Un aviso atrasado no rompe la tregua")
	kael["_truce_t"] = 0.0 # expira la tregua para el resto del test

	# --- 4) "sigueme" con confianza baja NO convierte; la respuesta llega al chat ---
	var elena: Dictionary = mgr.bots[901]
	mgr.on_chat_received(901, 7, "Tester", "sigueme")
	check(str(elena["faction"]) == "hostile", "'sigueme' sin confianza NO convierte a Elena")
	var replied := false
	for m in fnet.relay_log:
		if int(m.get("from_id", 0)) == 901 and int(m.get("to_id", 0)) == 7:
			replied = true
	check(replied, "La respuesta del bot llega al chat del jugador (relay_actor_chat)")

	# --- 5) La confianza sube con chat positivo ---
	var rel_e := mgr.get_bot_relationship(901, "tester_7")
	var trust_before := float(rel_e.get("trust", 0.0))
	mgr.on_chat_received(901, 7, "Tester", "hola buenas, que tal")
	rel_e = mgr.get_bot_relationship(901, "tester_7")
	check(float(rel_e.get("trust", 0.0)) > trust_before, "El saludo sube la confianza del bot")

	# --- 6) Confianza alta + "sigueme" convierte a Elena ---
	rel_e = mgr.get_bot_relationship(901, "tester_7")
	rel_e["trust"] = 0.9
	rel_e["hostility"] = 0.1
	mgr.on_chat_received(901, 7, "Tester", "sigueme")
	check(str(elena["faction"]) == "friendly", "Elena se convierte en aliada con confianza alta")
	check(int(elena.get("team_leader_id", 0)) == 7, "Elena convertida sigue al jugador (team_leader_id=7)")
	check(str(elena["proxy"].get_meta("bot_faction", "")) == "friendly", "El meta bot_faction del proxy se actualiza")
	check(str(fnet.players.get(901, {}).get("bot_faction", "")) == "friendly" or str(fnet.players.get(901, {}).get("faction", "")) == "friendly",
		"El estado publicado al jugador remoto refleja la nueva faccion")

	# --- 7) Kael exige MUCHA mas confianza (paranoico) ---
	var rel_k := mgr.get_bot_relationship(903, "tester_7")
	rel_k["trust"] = 0.5
	rel_k["hostility"] = 0.1
	mgr.on_chat_received(903, 7, "Tester", "sigueme")
	check(str(kael["faction"]) == "hostile", "Kael NO se convierte con trust=0.5 (umbral ~0.64)")
	rel_k["trust"] = 0.8
	mgr.on_chat_received(903, 7, "Tester", "sigueme")
	check(str(kael["faction"]) == "friendly", "Kael SI se convierte con trust=0.8")

	# --- 8) La hostilidad bloquea la conversion ---
	var carlos: Dictionary = mgr.bots[902]
	var rel_c := mgr.get_bot_relationship(902, "tester_7")
	rel_c["trust"] = 0.9
	rel_c["hostility"] = 0.95
	rel_c["attacked"] = 3
	mgr.on_chat_received(902, 7, "Tester", "sigueme")
	check(str(carlos["faction"]) == "hostile", "Carlos sigue hostil: te ha atacado 3 veces (hostilidad 0.95)")
	# Y el regalo de un iracundo tambien se rechaza (la relacion es por emisor)
	var pan_offer := {"name": "Pan", "type": "food", "weight": 0.2, "quantity": 1, "use_value": 30.0}
	var human2 := _make_human_proxy(world, 8, carlos["pos"] + Vector3(4.0, 0.0, 0.0), [pan_offer])
	var rel_c8 := mgr._chat_touch_rel(902, "tester_8", "Tester8")
	rel_c8["hostility"] = 0.95
	rel_c8["attacked"] = 3
	mgr.on_chat_received(902, 8, "Tester8", "te doy pan")
	var carlos_inv: Array = carlos["proxy"].get_meta("saved_inventory", [])
	var got_pan := false
	for it in carlos_inv:
		if str(it.get("name", "")) == "Pan":
			got_pan = true
	check(not got_pan, "Carlos iracundo rechaza el pan de un agresor")

	# --- 9) Regalo normal: el item sale del jugador y entra al bot ---
	# El regalo exige cercania (<=16 m): acerco al jugador junto a Elena.
	human.global_position = (elena["proxy"] as Node3D).global_position + Vector3(3.0, 0.0, 0.0)
	mgr.on_chat_received(901, 7, "Tester", "te doy pan")
	var elena_inv: Array = elena["proxy"].get_meta("saved_inventory", [])
	var pan_in_bot := false
	for it in elena_inv:
		if str(it.get("name", "")) == "Pan":
			pan_in_bot = true
	check(pan_in_bot, "Elena (ya aliada) acepta el pan: entra en su inventario")
	var sinv7: Array = human.get_meta("saved_inventory", [])
	var pan_left := 0
	for it in sinv7:
		if str(it.get("name", "")) == "Pan":
			pan_left += int(it.get("quantity", 1))
	check(pan_left == 1, "El pan sale del inventario del jugador que lo regala (queda 1 de 2)")
	# La faccion de Carlos sigue hostil tras el intento fallido de 902? (ya verificado)
	# Relacion de Carlos con tester_8: el regalo rechazado no debio dar item.
	var c_inv2: Array = carlos["proxy"].get_meta("saved_inventory", [])
	var pan_in_carlos := false
	for it in c_inv2:
		if str(it.get("name", "")) == "Pan":
			pan_in_carlos = true
	check(not pan_in_carlos, "El regalo rechazado no duplica el item")

	# --- 10) Los ataques reales bajan la confianza ---
	var rel_e2 := mgr.get_bot_relationship(901, "tester_7")
	var tr_before_atk := float(rel_e2.get("trust", 0.0))
	mgr.record_social_event(901, "tester_7", "Tester", "attack", 0.5, "shot")
	rel_e2 = mgr.get_bot_relationship(901, "tester_7")
	check(float(rel_e2.get("trust", 0.0)) < tr_before_atk, "Atacar al bot baja su confianza")

	# --- 10b) Orden de lider bajo fuego: el peligro gana a la obediencia ---
	# Elena (friendly, team_leader=7) recibe un "come" del lider estando en
	# combate: debe negarse ("busy"); en calma lo acepta como antes.
	elena["team_leader_id"] = 7
	elena["aggro_target"] = human
	var gate_busy := mgr._chat_order_gate(elena, 7, "tester_7", "come")
	check(not bool(gate_busy.get("ok", true)) and str(gate_busy.get("why", "")) == "busy",
		"Miembro bajo fuego desobedece el 'ven' del lider (busy)")
	var gate_stay := mgr._chat_order_gate(elena, 7, "tester_7", "stay")
	check(bool(gate_stay.get("ok", false)), "La orden 'stay' del lider si pasa bajo fuego")
	elena["aggro_target"] = null
	var gate_calm := mgr._chat_order_gate(elena, 7, "tester_7", "come")
	check(bool(gate_calm.get("ok", false)), "En calma la orden del lider sigue siendo automatica")
	elena["team_leader_id"] = 0

	# --- 10c) Las advertencias viajan entre aliados ---
	# Elena sabe que "sami_nem" mato a 2 y teme a "bot_902" (Carlos); al
	# compartir con Kael, su memoria aprende la amenaza sin haberla sufrido.
	var mem_e: Dictionary = mgr._ensure_bot_memory(901)
	var mem_k: Dictionary = mgr._ensure_bot_memory(903)
	(mem_e["killers"] as Dictionary)["sami_nem"] = {"name": "Sami", "count": 2}
	var rel_e3 := mgr._chat_touch_rel(901, "bot_902", "Carlos")
	rel_e3["hostility"] = 0.9
	rel_e3["fear"] = 0.7
	rel_e3["attacked"] = 1
	# Una relacion sana NO viaja como advertencia (clave limpia dedicada)
	var rel_e4 := mgr._chat_touch_rel(901, "friend_a", "Amigo")
	rel_e4["trust"] = 0.9
	mgr.share_bot_knowledge(901, 903)
	var killers_k: Dictionary = mem_k.get("killers", {})
	check(killers_k.has("sami_nem") and int((killers_k["sami_nem"] as Dictionary).get("count", 0)) == 2,
		"El aliado hereda la ficha del asesino conocido")
	var rel_k3 := mgr.get_bot_relationship(903, "bot_902")
	check(float(rel_k3.get("hostility", 0.0)) > 0.0 and bool(rel_k3.get("heard_about", false)),
		"El rumor enemigo levanta desconfianza marcada como oida (x0.8, sin inventar ataque)")
	check(not (rel_k3 as Dictionary).has("attacked") or int(rel_k3.get("attacked", 0)) == 0,
		"El rumor no inventa la agresion sufrida")
	var rel_k7 := mgr.get_bot_relationship(903, "friend_a")
	check(not bool((rel_k7 as Dictionary).get("heard_about", false)),
		"Las relaciones sanas no viajan como advertencias")

	# --- 11) La allegiance persiste: respawn con memoria -> friendly ---
	mgr.force_memory_io = true
	mgr._ai_save_memory()
	mgr._ai_flush_writes()
	var mgr2 := SurvivorBotManagerScript.new()
	mgr2.name = "SurvivorBotManager2"
	world.add_child(mgr2)
	mgr2.memory_path = mem_path
	mgr2.force_memory_io = true
	mgr2.setup(world)
	check(str(mgr2.bots[901]["faction"]) == "friendly", "Elena renace aliada: la conversion persiste en memoria")
	check(str(mgr2.bots[903]["faction"]) == "friendly", "Kael tambien persiste como aliado")
	check(str(mgr2.bots[902]["faction"]) == "hostile", "Carlos sigue hostil: nunca se convencio")

	# --- 12) Sin GroqCloud el cerebro local sigue decidiendo ---
	# El bot renacido por memoria no se congela esperando una IA que no existe:
	# la revision offline le asigna un objetivo ejecutable.
	var kael2: Dictionary = mgr2.bots[903]
	kael2["ai_directive"] = {}
	kael2["flee_until"] = 0.0
	kael2["hide_timer"] = 0.0
	kael2["_craft_state"] = {}
	kael2["team_leader_id"] = 0
	mgr2._ai_next_at[903] = 0
	mgr2._ai_review_local_goal(903, Time.get_ticks_msec() + 60000)
	check(not (kael2.get("ai_directive", {}) as Dictionary).is_empty(),
		"Sin Groq la revision local asigna un objetivo ejecutable")
	check(str((kael2.get("ai_directive", {}) as Dictionary).get("action", "")) != "",
		"El objetivo local lleva una accion del catalogo")

	# The leader calls a rendezvous, then leaves the meeting point. This
	# order must work even if the follower was waiting with a cached foe.
	var member: Dictionary = mgr2.bots[901]
	var follower: Node3D = member.proxy
	follower.global_position = Vector3(390, 0.4, 390)
	member["pos"] = follower.global_position
	member["team_leader_id"] = 7
	member["follow_mode"] = "stay"
	member["sense_t"] = 1000.0
	member["_s_foe"] = mgr2.bots[902].proxy
	member["aggro_target"] = member["_s_foe"]
	member["aggro_timer"] = 20.0
	human.global_position = follower.global_position + Vector3(12, 0, 0)
	var meeting := human.global_position
	var mate: Dictionary = mgr2.bots[903]
	var far_mate: Dictionary = mgr2.bots[904]
	mate["team_leader_id"] = 7
	mate.proxy.global_position = meeting + Vector3(8,0,0)
	far_mate["team_leader_id"] = 7
	far_mate.proxy.global_position = meeting + Vector3(80,0,0)
	mgr2.on_chat_received(901, 8, "Otro", "reagrupaos")
	check(not member.has("_regroup"), "Otro jugador no puede retirar al equipo")
	human.position.x += 100.0
	mgr2.on_chat_received(901, 7, "Tester", "reagrupaos")
	check(not member.has("_regroup"), "Una llamada fuera de alcance no mueve al equipo")
	human.global_position = meeting
	mgr2.on_chat_received(901, 7, "Tester", "¡Reagrupaos!")
	check(member.has("_regroup") and member["follow_mode"] == "follow", "El lider llama al equipo incluso durante un encuentro")
	check(mate.has("_regroup") and not far_mate.has("_regroup"), "Solo se suman los miembros al alcance de la llamada plural")
	mgr2.on_chat_received(903, 7, "Tester", "quedate aqui")
	check(not mate.has("_regroup") and mate["follow_mode"] == "stay", "Una nueva orden de esperar sustituye la reunion")
	human.position.z += 25.0
	var walked := false
	for i in 100:
		mgr2._tick_bot(member, 0.1)
		walked = walked or member.get("_act") == "regroup"
		if not member.has("_regroup"): break
	check(walked and not member.has("_regroup") and follower.global_position.distance_to(meeting) <= 3.0,
		"Llega por sus medios al punto comunicado, no a la posicion oculta posterior del lider")

	# Autonomous case: an independent bot leader just used its own dressing.
	# A busy follower cannot abandon an immediate danger on someone else's say-so.
	member["team_leader_id"] = 0
	member["_s_foe"] = null
	member["_shot_alert_t"] = 0.0
	member["_last_attacker_msec"] = -999999
	mate["team_leader_id"] = 901
	mgr2._chat_touch_rel(903, "bot_901", "Elena")["trust"] = 0.8
	mate["follow_mode"] = "follow"
	mate["aggro_target"] = null
	far_mate["team_leader_id"] = 901
	far_mate["follow_mode"] = "follow"
	mgr2._set_bot_faction(far_mate, "friendly")
	far_mate.proxy.global_position = meeting + Vector3(15,0,0)
	# El humano a 29 m es un rival visto, no un animal a distancia de mordisco.
	far_mate["_s_foe"] = human
	check(mgr2._bot_under_immediate_threat(far_mate), "El compañero ocupado percibe una amenaza inmediata")
	member["vstats"].apply_bleeding(1.0)
	follower.set_meta("saved_inventory", [{"name":"Venda", "type":"medical", "quantity":1, "use_value":24.0}])
	mgr2._maintain_bot_needs(member, 0.1)
	check(member["vstats"].bleeding == 0.0 and member.has("_regroup") and mate.has("_regroup") and not far_mate.has("_regroup"),
		"Tras vendarse, el lider bot reune al companero libre y no reclama al que esta en peligro")
	var waiting_at := follower.global_position
	var waited := false
	var arrived := false
	for i in 90:
		mgr2._tick_bot(member, 0.1)
		waited = waited or member.get("_act") == "regroup_wait"
		mgr2._tick_bot(mate, 0.1)
		arrived = arrived or (not mate.has("_regroup") and mate.proxy.global_position.distance_to(waiting_at) <= 3.0)
		if not member.has("_regroup"): break
	check(waited and arrived and not member.has("_regroup"),
		"El lider espera la llegada real y despues libera al grupo (lider=%s, miembro=%s, distancia=%.1f)" %
		[member.get("_act"), mate.get("_act"), mate.proxy.global_position.distance_to(waiting_at)])

	# El mismo líder vuelve a llamar a su acompañante tras pedirle que espere.
	member["team_leader_id"] = 7
	follower.set_meta("team_leader_id", 7)
	member["aggro_target"] = null
	member["_s_foe"] = null
	member["_s_predator"] = null
	human.global_position = follower.global_position + Vector3(12, 0, 0)
	mgr2.on_chat_received(901, 7, "Tester", "Quédate aquí")
	mgr2._tick_teammate_behavior(member, human, 0.1)
	check(member.sitting and member.follow_mode == "stay", "Al esperar se sienta de verdad")
	var rel_follow := mgr2.get_bot_relationship(901, "tester_7")
	var helped_before := int(rel_follow.get("helped", 0))
	member["sleeping"] = true
	mgr2.on_chat_received(901, 7, "Tester", "Sígueme")
	mgr2.on_chat_received(901, 7, "Tester", "Sígueme")
	check(not member.sitting and not member.sleeping and member.follow_mode == "follow"
		and follower.get_meta("bot_follow_mode") == "follow" and fnet.players[901].bot_follow_mode == "follow",
		"El seguidor se incorpora al recibir la orden y publica el cambio")
	check(int(mgr2.get_bot_relationship(901, "tester_7").get("helped", 0)) == helped_before,
		"Repetir la orden no concede favores ficticios al líder")
	mgr2.on_chat_received(901, 7, "Tester", "Quédate aquí")
	mgr2._tick_teammate_behavior(member, human, 0.1)
	var leader_pos := human.global_position
	human.global_position += Vector3(80, 0, 0)
	mgr2.on_chat_received(901, 7, "Tester", "¡Ayúdame!")
	check(not member.has("_regroup") and member.follow_mode == "stay", "Un auxilio lejano no revela la posición del líder")
	human.global_position = leader_pos
	mgr2.on_chat_received(901, 7, "Tester", "¡Ayúdame!")
	var call_pos := human.global_position
	check(member.get("_regroup", {}).get("pos") == call_pos and member.follow_mode == "follow"
		and not member.sitting and member.team_leader_id == 7, "El auxilio del líder sustituye la espera")
	for i in 80:
		mgr2._tick_bot(member, 0.1)
		if not member.has("_regroup"): break
	check(follower.global_position.distance_to(call_pos) <= 3.0 and not member.has("_regroup"),
		"El seguidor llega caminando al punto de auxilio")
	check(member.get("_meet_promise", {}).is_empty() and "lleg" in fnet.relay_log.back().text,
		"El auxilio al líder se confirma al terminar la reunión")
	mgr2.on_chat_received(901, 7, "Tester", "Quédate aquí")
	var stranger := _make_human_proxy(world, 79, call_pos + Vector3(5, 0, 0))
	var rel_other := mgr2._chat_touch_rel(901, "tester_79", "Otro")
	rel_other.trust = 0.95
	rel_other.hostility = 0.0
	var last_target: Vector3 = member.explore_target
	mgr2.on_chat_received(901, 79, "Otro", "¡Ayúdame!")
	check(member.team_leader_id == 7 and member.follow_mode == "stay" and not member.has("_regroup")
		and member.explore_target == last_target, "Otra persona no puede contradecir la espera del líder")
	mgr2.on_chat_received(901, 7, "Tester", "Vete")
	mgr2.on_chat_received(901, 79, "Otro", "¡Ayúdame!")
	check(member.team_leader_id == 0 and not member.has("_regroup") and member.explore_target == stranger.global_position,
		"Un superviviente libre puede acudir a otra persona sin que esta pase a liderarlo")
	mgr2.on_chat_received(901, 79, "Otro", "Ya no necesito ayuda")
	check(member.get("_meet_promise", {}).is_empty() and member.explore_target != stranger.global_position,
		"El solicitante puede cancelar sin dejar un destino fantasma")
	member["_trip_water_leg"] = {"pos": call_pos, "boat_prep": true, "until": Time.get_ticks_msec() + 60000}
	mgr2.on_chat_received(901, 79, "Otro", "¡Socorro!")
	check(member.get("_meet_promise", {}).is_empty() and "viaje" in fnet.relay_log.back().text,
		"No promete salir mientras está reponiendo el agua de la expedición")
	member._trip_water_leg.until = Time.get_ticks_msec() - 1
	mgr2.on_chat_received(901, 79, "Otro", "¿Me puedes ayudar?")
	check(member.get("_meet_id", 0) == 79, "Una etapa de agua vencida no impide aceptar ayuda")
	member.erase("_trip_water_leg")
	mgr2.on_chat_received(901, 79, "Otro", "No vengas")
	stranger.global_position = follower.global_position + Vector3(32, 0, 0)
	var reported := stranger.global_position
	member["ai_directive"] = {"mode": "poi", "action": "explore", "target": "wild",
		"_dest_pos": follower.global_position - Vector3(80, 0, 0), "until": Time.get_ticks_msec() + 180000}
	mgr2.on_chat_received(901, 79, "Otro", "¡Socorro!")
	SurvivorBotManagerScript.PlanManager.sync(mgr2, member, Time.get_ticks_msec())
	check(member.get("_meet_promise", {}).get("point") == reported and member.ai_directive.get("state") == "SUSPENDED",
		"El auxilio de un humano pausa la exploración sin destruirla")
	mgr2.on_chat_received(901, 79, "Otro", "¿Dónde estás?")
	check("32 m" in fnet.relay_log.back().text and "oeste" in fnet.relay_log.back().text,
		"El rescatador se sitúa respecto a quien lo espera sin cambiar de destino")
	mgr2.on_chat_received(901, 79, "Otro", "Where are you going?")
	check("encuentro" in fnet.relay_log.back().text, "No confunde el destino con su posición")
	human.global_position = follower.global_position - Vector3(175, 0, 0)
	mgr2.on_chat_received(901, 7, "Tester", "Where are you?")
	check("prefiero" in fnet.relay_log.back().text.to_lower() and fnet.relay_log.back().to_id == 7,
		"Un tercero fuera de la vista no puede localizar al rescatador con la misma pregunta")
	human.global_position = leader_pos
	mgr2.on_chat_received(901, 7, "Tester", "Ayúdame")
	mgr2.on_chat_received(901, 7, "Tester", "No vengas")
	check(member.get("_meet_id", 0) == 79 and member.explore_target == reported,
		"Un segundo solicitante no roba ni cancela una promesa activa")
	member.thirst = 4.0
	check(not mgr2._bot_answer_call(member, 0.1) and member.get("_meet_id", 0) == 79,
		"Una urgencia sobrevenida interrumpe la marcha sin borrar el auxilio")
	mgr2.on_chat_received(901, 79, "Otro", "¿Sigues viniendo?")
	check("agua" in fnet.relay_log.back().text.to_lower() and member.get("_meet_id", 0) == 79,
		"Si no puede avanzar explica la pausa sin cancelar el encuentro")
	member.thirst = 95.0
	stranger.global_position += Vector3(0, 0, 100)
	var assisted := false
	for i in 150:
		mgr2._tick_bot(member, 0.1)
		assisted = assisted or member.get("_act") == "assist"
		if member.get("_meet_promise", {}).is_empty(): break
	check(assisted and follower.global_position.distance_to(reported) < 3.0 and member.team_leader_id == 0
		and member.get("_meet_promise", {}).is_empty(), "Llega al punto comunicado sin rastrear al jugador oculto ni reclutarlo")
	check(fnet.relay_log.back().to_id == 79 and "lleg" in fnet.relay_log.back().text,
		"Quien pidió ayuda se entera de la llegada real")
	var now := Time.get_ticks_msec()
	SurvivorBotManagerScript.PlanManager.sync(mgr2, member, now)
	SurvivorBotManagerScript.PlanManager.sync(mgr2, member, now + 2100)
	check(member.ai_directive.get("state") == "RUNNING" and member.ai_directive.get("action") == "explore",
		"Tras ayudar continúa el mismo plan")
	member.thirst = 4.0
	follower.set_meta("saved_inventory", [])
	mgr2.on_chat_received(901, 79, "Otro", "Ayúdame")
	check(member.get("_meet_promise", {}).is_empty() and "agua" in fnet.relay_log.back().text.to_lower(),
		"Deshidratado explica su prioridad en vez de prometer un viaje")
	member.thirst = 95.0
	mgr2.on_chat_received(901, 79, "Otro", "Ayúdame")
	var accepted: Dictionary = member.get("_meet_promise", {})
	accepted["t"] = Time.get_ticks_msec() - mgr2.BOT_HELP_PROMISE_MS - 1
	var replies := fnet.relay_log.size()
	mgr2._meet_promise_check(member)
	mgr2._meet_promise_check(member)
	check(fnet.relay_log.size() == replies + 1 and "no" in fnet.relay_log.back().text.to_lower()
		and member.get("_meet_id", 0) == 0 and not mgr2._memory.has(79),
		"El plazo vencido se explica una sola vez sin crear memoria de bot para el humano")
	mgr2.on_chat_received(901, 79, "Otro", "Ven aquí")
	check(member.get("_meet_id", 0) == 79, "Ven aquí también deja una tarea ejecutable")
	member["_unreachable"] = [{"pos": stranger.global_position, "until": Time.get_ticks_msec() * 0.001 + 60.0}]
	replies = fnet.relay_log.size()
	mgr2._meet_promise_check(member)
	check(member.get("_meet_promise", {}).is_empty() and fnet.relay_log.size() == replies + 1
		and "camino" in fnet.relay_log.back().text, "Una ruta imposible se comunica sin agotar los dos minutos")
	member.erase("_unreachable")
	mgr2.on_chat_received(901, 79, "Otro", "Ven aquí")
	replies = fnet.relay_log.size()
	stranger.set_meta("disconnected", true)
	mgr2._meet_promise_check(member)
	check(member.get("_meet_promise", {}).is_empty() and fnet.relay_log.size() == replies
		and member.explore_target != stranger.global_position, "Si se desconecta no persigue ni escribe a un jugador ausente")
	world.server_proxies.erase(79)
	stranger.queue_free()

	DirAccess.remove_absolute(ProjectSettings.globalize_path(mem_path))
	print("BotConvinceRegression: %d failures" % failures)
	quit(1 if failures > 0 else 0)
