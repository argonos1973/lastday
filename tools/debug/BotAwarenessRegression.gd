extends "res://tools/debug/BotHelpPromiseRegression.gd"

# Real bot state and social decisions. Isolate geometry and record navigation
# commands so a blocked line of sight can be simulated without building a map.
class Manager extends "res://scripts/SurvivorBotManager.gd":
	var clear := true
	var moved_to := Vector3.INF
	func _has_clear_shot(_from: Vector3, _to: Vector3) -> bool:
		return clear
	func _chat_attempt_llm(b: Dictionary, kind: String, to_id: int, to_name: String, _ctx: String, _intent: String, _note: String = "") -> bool:
		if kind != "greet":
			return false
		_chat_pending = {"bot_id": b.bot_id, "to_id": to_id, "to_name": to_name, "kind": kind, "t": Time.get_ticks_msec()}
		return true
	func _move_bot_travel(_b: Dictionary, goal: Vector3, _d: float, _walk: float, _run: float, _delta: float) -> void:
		moved_to = goal

func run() -> void:
	var env := _make_world()
	var world: TestWorld = env[0]
	var net: FakeNet = env[1]
	var m := Manager.new()
	world.add_child(m)
	world.survivor_bot_mgr = m
	m.memory_path = "user://test_bot_awareness.json"
	DirAccess.remove_absolute(ProjectSettings.globalize_path(m.memory_path))
	m.setup(world)
	for id in m.bots:
		var bot: Dictionary = m.bots[id]
		bot.proxy.global_position = Vector3(800.0, 0.4, 800.0)
		m._set_bot_faction(bot, "friendly")
		bot._mem.identity.faction = "friendly"
		bot._mem.known_locations = {}
		bot._mem.relationships = {}
		bot._mem.killers = {}
		bot["_chat_cd"] = 100.0
		bot["team_leader_id"] = 0
		bot["sleeping"] = false
		bot["thirst"] = 90.0
		bot["hunger"] = 90.0
		bot["rot"] = 0.0
		bot["explore_target"] = Vector3.INF
		bot["ai_directive"] = {}
		bot.erase("_social_contacts")
	var a: Dictionary = m.bots[901]
	var b: Dictionary = m.bots[902]
	var c: Dictionary = m.bots[903]
	a.proxy.global_position = Vector3(0, 0.4, 0)
	b.proxy.global_position = Vector3(0, 0.4, -7)
	for pair in [[901, 902], [902, 901], [901, 903], [903, 901]]:
		var rel := m._chat_touch_rel(pair[0], "bot_%d" % pair[1], str(pair[1]))
		rel.trust = 0.85
		rel.hostility = 0.0
	m.clear = false
	a["_soc_t"] = 0.0
	m._bot_social_update(a)
	check(a.team_leader_id == 0 and a.get("_meet_id", 0) == 0, "Una pared impide formar equipo")
	check(m.get_bot_relationship(901, "bot_902").trust == 0.85, "Sin verse no sube la confianza")
	check(m._chat_greet_candidate(a, 1000).is_empty() and m._chat_req_recipient(a).is_empty(), "No habla a través de paredes")
	check(m._nearest_friendly_bot_pos(901) == Vector3.INF, "La planificación tampoco ve a través del muro")
	a.last_heard_actor = 0
	a.last_heard_pos = b.proxy.global_position
	a.last_heard_until = Time.get_ticks_msec() * 0.001 + 5.0
	a.last_heard_kind = "footsteps"
	b.proxy.set_meta("moving", false)
	b.proxy.set_meta("sprinting", false)
	check(not m._can_bot_hear_actor(a, b.proxy, 7.0), "Un ruido anónimo de fauna no identifica a una persona quieta")
	m.clear = true
	check(m._chat_greet_candidate(a, 1000).get("id",0) == 902, "El compañero visible sí recibe el saludo")
	m._set_bot_faction(b, "hostile")
	check(m._bot_considers_foe(a, b.proxy) and m._chat_greet_candidate(a, 1000).is_empty() \
		and m._chat_req_recipient(a).is_empty(), "No saluda ni pide provisiones a alguien que considera una amenaza")
	m._set_bot_faction(b, "friendly")
	b._mem.killers = {"bot_901": {"count": 2, "helped_at_death": 0}}
	check(m._chat_greet_candidate(a, 1000).is_empty(), "El saludo respeta la desconfianza de la víctima")
	a["_soc_t"] = 0.0
	m._bot_social_update(a)
	check(a.team_leader_id == 0 and a.get("_meet_id", 0) == 0, "Las muertes no se olvidan por coincidir cerca")
	b._mem.killers = {}
	b.proxy.global_position = Vector3(0, 0.4, 25)
	check(not m._social_visible(a, b.proxy), "No reconoce de espaldas a otra persona a 25 m")
	b.proxy.global_position.z = -25
	check(m._social_visible(a, b.proxy), "Sí reconoce a la misma persona de frente")
	b.proxy.global_position.z = -115
	m.on_chat_received(901, 902, "Carlos", "Socorro, un lobo me mata")
	var reported: Vector3 = b.proxy.global_position
	b.proxy.global_position.x = 50.0
	c.proxy.global_position = Vector3(0, 0.4, -6)
	a["_soc_t"] = 0.0
	m._bot_social_update(a)
	check(a.get("_meet_id", 0) == 902 and a.explore_target == reported, "El auxilio gana a un encuentro casual, sin rastrear al solicitante")
	a["ai_directive"] = {"mode":"poi", "_dest_pos":Vector3(70,0.4,70), "action":"explore", "until":Time.get_ticks_msec()+60000}
	check(m._bot_answer_call(a, 0.1) and m.moved_to == reported, "Avanza al punto comunicado antes que a un destino opcional")
	a.proxy.global_position = reported
	m._meet_promise_check(a)
	check(a._meet_promise.is_empty() and m.get_bot_relationship(902, "bot_901").get("refused",0)==0, "Llegar al lugar solicitado cuenta aunque el compañero se mueva")
	a.proxy.global_position = Vector3(0, 0.4, 0)
	b.proxy.global_position = Vector3(0, 0.4, -5)
	c.proxy.global_position = Vector3(0, 0.4, -600)
	a._mem.known_locations = {}
	b._mem.known_locations = {}
	m.observe_location(901, "house:27:28", "house", Vector3(27,0.4,28), "observed", true)
	m._try_share_allied_knowledge(a, 44.0)
	check(not b._mem.known_locations.has("house:27:28"), "La ubicación no se comparte antes de 45 s")
	m.clear = false
	m._try_share_allied_knowledge(a, 2.0)
	m.clear = true
	m._try_share_allied_knowledge(a, 1.0)
	check(not b._mem.known_locations.has("house:27:28"), "Separarse interrumpe la conversación")
	m._try_share_allied_knowledge(a, 44.0)
	check(b._mem.known_locations.has("house:27:28"), "Comparte recuerdos tras 45 s de convivencia")
	a.erase("_asked")
	a["_chat_cd"] = 20.0
	m._chat_dispatch(a,"request",902,"Carlos","comida")
	check(not a.has("_asked"), "Una petición cancelada por espera no genera una deuda")
	b.proxy.set_meta("saved_inventory", [])
	m._bot_chat_send(a,902,"Carlos","Oye, ¿tienes algo de comida?", "request", "comida")
	check(a.get("_asked",{}).is_empty() and m.get_bot_relationship(901,"bot_902").get("refused",0)==0, "No tener comida no es negar ayuda")
	check(m.chat_log.any(func(entry): return entry.from_id == 901 and entry.kind == "request" and entry.to_id == 902), "La petición llegó al compañero")
	var human := Node3D.new()
	world.add_child(human)
	world.server_proxies[42] = human
	human.global_position = Vector3(5,0.4,0)
	net.players = {42: {"name":"Visitante","pos":human.global_position,"anim":"walk","held_item":"Caña de pescar"}}
	m.clear = false
	a.erase("_asked")
	m._bot_chat_send(a,42,"Visitante","¿Compartes algo de comida?", "request", "comida")
	check(not a.has("_asked") and not m._chat_pair_until.has("42:901") and m._chat_req_recipient(a).is_empty(),
		"Una petición bloqueada por una pared no reserva turno ni permite entregar al compañero")
	m.clear = true
	m._bot_chat_send(a,42,"Visitante","¿Compartes algo de comida?", "request", "comida")
	check(a.get("_asked",{}).get("need") == "comida", "Reconoce la petición emitida")
	a.erase("_asked")
	m._bot_chat_send(a,42,"Visitante","¿Compartes algo de comida?", "request", "comida")
	check(not a.has("_asked"), "Una frase duplicada descartada no cuenta como petición")
	var bottle := {"name":"Botella de agua llena", "type":"water", "quantity":1, "use_value":35.0}
	var meal := {"name":"Carne asada", "type":"food", "quantity":1, "use_value":25.0}
	b.proxy.set_meta("saved_inventory", [bottle, {"name":"Pez crudo","type":"food","quantity":1}, meal,
		{"name":"Botella de agua","type":"water","quantity":1,"durability":0.0}])
	b.hunger = 15.0
	b.thirst = 11.0
	check(m._chat_give_item(b,"") == "nothing", "Una petición genérica respeta las reservas y descarta alimentos crudos")
	check(m._chat_give_item(b,"comida") == "keep_food" and m._bot_has_edible_food(b.proxy), "Con hambre conserva la última comida")
	b.hunger = 90.0
	check(m._chat_give_item(b,"comida").is_empty() and not m._bot_has_edible_food(b.proxy), "Entrega la comida preparada y no el pescado crudo")
	b.thirst = 11.0
	check(m._chat_give_item(b,"agua") == "keep_water" and m._bot_has_drink(b.proxy), "Con sed conserva la última botella")
	b.thirst = 90.0
	check(m._chat_give_item(b,"agua").is_empty() and not m._bot_has_drink(b.proxy), "Entrega una botella del tipo water")
	b.proxy.set_meta("saved_inventory", [bottle.duplicate(), meal.duplicate()])
	m._bot_chat_send(a, 902, "Carlos", "Dame agua, hay comida aquí.", "reply")
	check(m._bot_has_drink(b.proxy) and m._bot_has_edible_food(b.proxy),
		"La redacción de una respuesta entre bots no ejecuta otra petición")
	m._bot_chat_send(a, 902, "Carlos", "¿Te sobra un poco?", "request", "comida")
	check(m._bot_has_drink(b.proxy) and not m._bot_has_edible_food(b.proxy) and a._asked.is_empty(),
		"El destinatario conoce la necesidad real aun si el modelo omite la palabra comida")
	var sent := m.chat_log.size()
	m._chat_pending = {"bot_id": 901, "to_id": 42, "kind": "greet", "t": Time.get_ticks_msec()}
	m.clear = false
	m._chat_on_response(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		'{"choices":[{"message":{"content":"Ey, que tal"}}]}'.to_utf8_buffer())
	check(m.chat_log.size() == sent, "No inicia una conversación si perdió el contacto mientras se redactaba el saludo")
	m.clear = true
	m._chat_pending = {"bot_id": 901, "to_id": 902, "kind": "help", "ctx": "un lobo", "t": Time.get_ticks_msec()}
	m._chat_on_response(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		'{"choices":[{"message":{"content":"Socorro, ven a ayudarme"}}]}'.to_utf8_buffer())
	check(m.chat_log.size() == sent and b.get("_meet_promise", {}).is_empty(),
		"No moviliza a otro bot si el peligro ya pasó al llegar la redacción")
	a["_chat_cd"] = 0.0
	m._chat_pair_until.clear()
	m._chat_dispatch(a, "greet", 902, "Carlos")
	check(m._chat_pending.get("kind") == "greet", "El saludo espera la redacción")
	a["_last_attacker_msec"] = Time.get_ticks_msec()
	m._chat_on_response(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		'{"choices":[{"message":{"content":"Qué día tan tranquilo"}}]}'.to_utf8_buffer())
	check(m.chat_log.size() == sent and m._chat_greet_until.is_empty() and m._chat_pair_until.is_empty()
		and a._chat_cd == 0.0, "Interrumpir un saludo en curso no gasta el turno")
	a.erase("_last_attacker_msec")
	m._chat_dispatch(a, "greet", 902, "Carlos")
	m._chat_on_response(HTTPRequest.RESULT_SUCCESS, 200, PackedStringArray(),
		'{"choices":[{"message":{"content":"¿Qué tal, Carlos?"}}]}'.to_utf8_buffer())
	check(m.chat_log.size() == sent + 1 and m._chat_greet_until.has("901:902")
		and a._chat_cd > 0.0, "El saludo sí consume su espera cuando llega a enviarse")
	a["rot"] = 0.0
	a["_speed"] = 5.0
	a.proxy.set_meta("moving",true)
	a.last_heard_pos = Vector3(9,0.4,0)
	a.last_heard_until = Time.get_ticks_msec() * 0.001 + 5.0
	m._bot_idle_look(a, 0.05, 5.0)
	check(a.rot < 0 and a.rot > -0.15 and is_equal_approx(a.proxy.rotation.y,a.rot), "Gira hacia el ruido, sin salto de orientación")
	check(a._speed == 0.0 and not a.proxy.get_meta("moving"), "En pausa no simula pasos")
	a.last_heard_until = 0.0
	a["_gaze_until"] = 0
	a["rot"] = 0.0
	var min_rot := 0.0
	var max_rot := 0.0
	for tick in range(1,101):
		a["_ground_tick"] = tick
		m._bot_idle_look(a, 0.05, 5.0 - tick * 0.05)
		min_rot = minf(min_rot, a.rot)
		max_rot = maxf(max_rot, a.rot)
	check(min_rot < -0.35 and max_rot > 0.35, "Mira hacia ambos lados al explorar")
	b.proxy.global_position = Vector3(200, 0.4, 200)
	a._mem.observed_players = []
	a["_obs_pt"] = 0
	m._observe_players(a)
	check(a._mem.observed_players.is_empty(), "Llevar una caña por el pueblo no enseña un lugar de pesca")
	human.set_meta("client_live",false)
	net.players[42].anim = "rod/RodIdleExternal"
	a["_obs_pt"] = 0
	m._observe_players(a)
	check(a._mem.observed_players.is_empty() and m._chat_greet_candidate(a,1000).is_empty(), "Un jugador cargando no recibe saludos ni enseña lugares")
	human.set_meta("client_live",true)
	for i in 8:
		a._mem.observed_players.append({"key": str(i),"t":Time.get_unix_time_from_system()-20.0})
	a["_obs_pt"] = 0
	m._observe_players(a)
	check(a._mem.observed_players.size() == 8 and a._mem.observed_players[0].get("what") == "fish", "La acción recién observada tiene prioridad en una memoria llena")
	DirAccess.remove_absolute(ProjectSettings.globalize_path(m.memory_path))
	print("BotAwarenessRegression failures=", failures)
	quit(1 if failures else 0)
