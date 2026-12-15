extends SceneTree

class FakeNet extends Node:
	var sent: Array = []
	var players := {}
	func relay_actor_chat(_id: int, _name: String, message: String, to_id: int, _to_name: String = "") -> void:
		sent.append({"to": to_id, "text": message})

class Arena extends Node3D:
	var server_proxies := {}
	var net: FakeNet
	func _default_river_segments() -> Array:
		return [{"center": Vector3(5, 0, 5)}, {"center": Vector3(65, 0, 65)},
			{"center": Vector3(130, 0, 5)},
			{"center": Vector3(110, 0, 110), "potable": false}]

class Manager extends SurvivorBotManager:
	pass

var checks := 0
var errors := 0
func check(ok: bool, label: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(label)

func _initialize() -> void: call_deferred("run")
func run() -> void:
	var arena := Arena.new()
	root.add_child(arena)
	var net := FakeNet.new()
	arena.add_child(net)
	arena.net = net
	var m := Manager.new()
	arena.add_child(m)
	m.world = arena
	var proxy := Node3D.new()
	var teacher := Node3D.new()
	arena.add_child(proxy)
	arena.add_child(teacher)
	arena.server_proxies[8] = teacher
	var b := {"bot_id": 902, "proxy": proxy, "name": "Carlos", "faction": "friendly", "thirst": 20.0}
	m.bots[902] = b
	m._ensure_bot_memory(902)
	teacher.position = Vector3(5, 0, 5)
	for message in ["¿Dónde hay agua?", "¿Hay agua aquí?", "Aquí no hay agua", "No queda agua aquí",
			"There isn't any water here", "I can't find water here"]:
		m.on_chat_received(902, 8, "Profe", message)
	check(b._mem.known_locations.is_empty() and b.get("drink_at", Vector3.INF) == Vector3.INF,
		"asking about water or reporting its absence cannot send a thirsty bot to dry land")
	check(int(m.get_bot_relationship(902, "player_8").get("helped", 0)) == 0,
		"no social credit for a question")
	for comment in ["No tengo agua aquí", "I have water here", "Tengo comida aquí"]:
		m.on_chat_received(902, 8, "Profe", comment)
	check(b._mem.known_locations.is_empty() and b.get("drink_at", Vector3.INF) == Vector3.INF,
		"talking about personal supplies here does not mark a source on the map")
	for doubt in ["No sé si hay agua aquí", "Quizá hay agua cerca", "Maybe there's water here", "I'm not sure there's water here"]:
		m.on_chat_received(902, 8, "Profe", doubt)
	check(b._mem.known_locations.is_empty() and b.get("drink_at", Vector3.INF) == Vector3.INF
		and int(m.get_bot_relationship(902, "player_8").get("helped", 0)) == 0,
		"a guess is not a report, even if there really is water at that location")
	net.sent.clear()
	# Llenar el historial antes de contestar reproduce el límite real del
	# monitor: enviar otro mensaje ya no aumenta el tamaño de chat_log.
	for i in m.BOT_CHAT_LOG_MAX:
		m.chat_log.append({"kind": "greet", "text": "viejo %d" % i})
	teacher.position = Vector3(5, 0, 5)
	m.on_chat_received(902, 8, "Profe", "aqui hay agua, bebe de esta fuente")
	check(net.sent.size() == 1, "first teaching gets an acknowledgement")
	check(m.chat_log.size() == m.BOT_CHAT_LOG_MAX and m.chat_log.back().kind == "teach", "reply survives a full bounded chat history")
	check(b.drink_at == teacher.position, "the taught water source is used")
	# Una segunda fuente válida usa la misma frase de confirmación. El
	# antispam no debe silenciar una respuesta solicitada por el jugador.
	teacher.position = Vector3(65, 0, 65)
	b.drink_walk_t = 11.9
	b._drink_best_d = 0.5
	m.on_chat_received(902, 8, "Profe", "aqui hay agua, bebe de esta fuente")
	check(net.sent.size() == 2, "a second teaching gets a reply even when its wording repeats")
	check(b.drink_at == teacher.position, "the second teaching changes the water destination")
	check(b._mem.known_locations.size() == 2, "both separate water sources are retained")
	check(b.drink_walk_t == 0.0 and b._drink_best_d == INF, "a new destination does not inherit the previous route timeout")
	var helped := int(m.get_bot_relationship(902, "player_8").get("helped", 0))
	for dry in [Vector3(-75, 0, -75), Vector3(110, 0, 110)]:
		teacher.position = dry
		m.on_chat_received(902, 8, "Profe", "Aquí hay agua")
		check(b.drink_at == Vector3(65, 0, 65) and b._mem.known_locations.size() == 2
			and "no" in net.sent.back().text.to_lower(), "a dry or undrinkable tip cannot replace a real water trip")
	check(int(m.get_bot_relationship(902, "player_8").get("helped", 0)) == helped,
		"an unusable tip earns no trust and is never passed on")
	teacher.position = Vector3(-35, 0, 5)
	m.on_chat_received(902, 8, "Profe", "Oye, ¿dónde hay agua?")
	check("40 m" in net.sent.back().text and "este" in net.sent.back().text
		and b.drink_at == Vector3(65, 0, 65) and b._mem.known_locations.size() == 2,
		"directions use memory relative to the player without changing the current water trip")
	teacher.position.x += 10
	m.on_chat_received(902, 8, "Profe", "¿A qué distancia?")
	check("30 m" in net.sent.back().text, "a follow-up recomputes the distance from the new position")
	m.on_chat_received(902, 8, "Profe", "¿Y comida?")
	check("comida" in net.sent.back().text and not "30 m" in net.sent.back().text,
		"changing topic never reports a water source as food")
	teacher.position = Vector3(130, 0, 5)
	b["_unreachable"] = [{"pos":teacher.position, "until":Time.get_ticks_msec() * 0.001 + 60.0}]
	m.on_chat_received(902, 8, "Profe", "Aquí hay agua")
	check(b.drink_at == Vector3(65, 0, 65) and b._mem.known_locations.size() == 2
		and int(m.get_bot_relationship(902, "player_8").helped) == helped,
		"a real but unreachable spring does not replace the current route or earn credit")
	b.erase("_unreachable")
	b["_bad_water"] = [{"pos": teacher.position, "until": Time.get_ticks_msec() / 1000.0 + 60.0}]
	m.on_chat_received(902, 8, "Profe", "Aquí hay agua")
	check("no" in net.sent.back().text.to_lower() and b._mem.known_locations.size() == 2,
		"a rejected water tip is not acknowledged as learned")
	b.erase("_bad_water")
	m.on_chat_received(902, 8, "Profe", "There's no water here")
	check(b.drink_at == Vector3(65, 0, 65), "English negation does not teach a spring")
	m.on_chat_received(902, 8, "Profe", "There's water here")
	check(b.drink_at == teacher.position and b._mem.known_locations.size() == 3,
		"an English report can teach a real spring once the route is open")
	teacher.position = Vector3(65, 0, 65)
	var ally := {"proxy":proxy, "_mem":{"known_locations":{
		"taught:dry":{"kind":"water", "pos":[65,0,65]},
		"taught:spring":{"kind":"water", "pos":[76,0,65]}}}}
	m.bots[901] = ally
	m._forget_false_water_report(b, teacher.position)
	check(not ally._mem.known_locations.has("taught:dry") and ally._mem.known_locations.has("taught:spring"),
		"retracting the shared dry tip does not erase another spring")
	check(m._known_water_pos(ally) == Vector3(76,0,65), "allies can use a shared water hint regardless of its memory key")
	# Las conversaciones espontáneas conservan su filtro antirrepetición.
	m._bot_chat_send(b, 8, "Profe", "Buenos días.", "greet")
	var sent_before := net.sent.size()
	m._bot_chat_send(b, 8, "Profe", "Buenos días.", "greet")
	check(net.sent.size() == sent_before, "duplicate unsolicited greeting is still suppressed")
	m.bots.clear()
	arena.free()
	print("BotTeachReplyRegression checks=", checks, " errors=", errors)
	quit(1 if errors else 0)
