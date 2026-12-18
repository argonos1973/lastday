extends SceneTree

# Regression: a bot that dies well-equipped remembers its corpse loot, walks
# back to it after respawning beyond the opportunistic scan radius, picks the
# backpack first and recovers its gear; worthless corpses, night without
# light, theft and rot each close or suspend the mission correctly.

const SurvivorBotManagerScript = preload("res://scripts/SurvivorBotManager.gd")

class TestWorld extends "res://scripts/Main.gd":
	var save_requests := 0
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void:
		pass
	func _save_world_change_silent() -> void:
		save_requests += 1
	func _get_exact_ground_y(_x: float, _z: float, _from_y: float = 500.0) -> float:
		return 0.4

class FakeNet extends Node:
	var is_host := true
	var is_connected := false
	var is_dedicated_server := true
	var peer = null
	var players := {}
	func get_my_id() -> int:
		return 1
	func peer_alive(_pid: int) -> bool:
		return false

class FakeDayCycle extends Node:
	var time_of_day := 12.0
	var weather_darkness := 0.0
	func is_night() -> bool:
		return DayNightCycle.is_night_at(time_of_day)
	func is_dark() -> bool:
		return DayNightCycle.is_dark_at(time_of_day, weather_darkness)

var failures := 0

func check(ok: bool, msg: String) -> void:
	if ok:
		print("PASS: ", msg)
	else:
		failures += 1
		print("FAIL: ", msg)

func _initialize() -> void:
	call_deferred("run")

func corpse_drops(world: Node, bot_id: int) -> Array:
	var out: Array = []
	var prefix := "death_loot_%d_" % bot_id
	for e in world._dropped_items:
		if str(e.get("id", "")).begins_with(prefix) and not world.is_action_depleted(str(e.get("id", ""))):
			out.append(e)
	return out

func run() -> void:
	seed(913)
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

	var mgr := SurvivorBotManagerScript.new()
	mgr.name = "SurvivorBotManager"
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.setup(world)
	await process_frame

	# --- 1) Un bot bien equipado muere: memoria del cadaver + drops reales ---
	var b: Dictionary = mgr.bots[901]
	var proxy: Node3D = b["proxy"]
	proxy.global_position = Vector3(120.0, 0.4, 120.0)
	proxy.set_meta("saved_inventory", [
		{"name": "Fusil de asalto", "type": "weapon_rifle", "weight": 2.8, "quantity": 1, "use_value": 0.0},
		{"name": "Cargador de M4", "type": "ammo", "weight": 0.45, "quantity": 2, "use_value": 30.0},
		{"name": "Hacha", "type": "tool_axe", "weight": 1.4, "quantity": 1, "use_value": 0.0},
		{"name": "Venda", "type": "medical", "weight": 0.1, "quantity": 2, "use_value": 30.0},
	])
	proxy.set_meta("saved_backpack", "Mochila militar")
	proxy.set_meta("saved_clothing", "Camiseta militar,Pantalones militares,Botas militares")
	b["clothing"] = "Camiseta militar,Pantalones militares,Botas militares"
	b["backpack"] = "Mochila militar"
	mgr._kill_bot(b, "rifle")
	var mem: Dictionary = mgr._ensure_bot_memory(901)
	var cl: Dictionary = mem.get("corpse_loot", {})
	check(not cl.is_empty() and float(cl.get("gear", 0.0)) >= mgr.CORPSE_RECOVERY_MIN_GEAR,
		"well-equipped death records corpse loot memory (gear=%.1f)" % float(cl.get("gear", 0.0)))
	var drops := corpse_drops(world, 901)
	check(drops.size() >= 7, "corpse gear drops on the ground (%d pickups)" % drops.size())
	check(proxy.get_meta("loot_dropped", false), "inventory cleared by the drop, snapshot was taken before")

	# El botin de una muerte no tiene temporizador de limpieza: incluso con el
	# desgaste heredado al borde del antiguo limite, el tick conserva el drop.
	for corpse_entry in drops:
		corpse_entry["wear"] = 99.9
	var persistent_count := corpse_drops(world, 901).size()
	world._update_loot_wear()
	check(corpse_drops(world, 901).size() == persistent_count,
		"death loot persists instead of expiring on the cleanup timer")

	# --- 2) Tras el respawn (>=220 m), el escaneo elige el botin del cadaver
	# mucho mas alla del radio oportunista, y la mochila va primero ---
	mgr._respawn_bot(b)
	await process_frame
	var rb: Dictionary = mgr.bots[901]
	var rproxy: Node3D = rb["proxy"]
	rproxy.global_position = Vector3(-160.0, 0.4, -160.0)
	rb["pos"] = rproxy.global_position
	var flat_d := Vector2(rproxy.global_position.x - 120.0, rproxy.global_position.z - 120.0).length()
	check(flat_d > 200.0, "respawn fixture is far from the corpse (%.0f m)" % flat_d)
	rb["sense_t"] = 0.0
	var best: Dictionary = mgr._find_nearby_valuable_loot(rb, 28.0)
	check(str(best.get("name", "")) == "Mochila militar",
		"scan selects the corpse backpack first across the map (got '%s')" % str(best.get("name", "")))
	check(str(best.get("id", "")).begins_with("death_loot_901_"), "selected loot is the bot's own corpse drop")

	# Otro bot no hereda la mision: el prefijo es por bot_id.
	var other: Dictionary = mgr.bots[902]
	other["proxy"].global_position = Vector3(-158.0, 0.4, -158.0)
	var other_best: Dictionary = mgr._find_nearby_valuable_loot(other, 28.0)
	check(not str(other_best.get("id", "")).begins_with("death_loot_901_"),
		"another bot does not treat the corpse as its mission")

	# --- 3) Puerta horaria: de noche sin luz la mision se suspende, no se borra ---
	dc.time_of_day = 23.0
	rb["_mem"]["corpse_loot"] = mem.get("corpse_loot", {})
	var night_best: Dictionary = mgr._find_nearby_valuable_loot(rb, 28.0)
	check(not str(night_best.get("id", "")).begins_with("death_loot_901_"),
		"night without light suspends the corpse run")
	check(not (rb["_mem"] as Dictionary).get("corpse_loot", {}).is_empty(),
		"the mission survives the night in memory")
	dc.time_of_day = 12.0

	# --- 4b) Integracion de decision: el tick completo elige el viaje al
	# cadaver y el bot camina hacia el, sin sprint de agotamiento.
	dc.time_of_day = 12.0
	rb["proxy"].global_position = Vector3(-60.0, 0.4, -60.0)
	rb["pos"] = rb["proxy"].global_position
	rb["_s_loot"] = {}
	rb["sense_t"] = 0.0
	var before_flat := Vector2(rb["proxy"].global_position.x - 120.0, rb["proxy"].global_position.z - 120.0).length()
	var saw_loot_act := false
	var sprinted := false
	for i in 40:
		mgr._tick_bot(rb, 0.2)
		if str(rb.get("_act", "")) == "loot":
			saw_loot_act = true
		if str(rb.get("anim", "")) == "run" and float(rb.get("energy", 100.0)) < 60.0:
			sprinted = true
	var after_flat := Vector2(rb["proxy"].global_position.x - 120.0, rb["proxy"].global_position.z - 120.0).length()
	check(saw_loot_act, "decision tick commits to the corpse run (act=%s)" % str(rb.get("_act", "")))
	check(str((rb.get("_s_loot", {}) as Dictionary).get("id", "")).begins_with("death_loot_901_"),
		"the committed loot target is the corpse")
	check(after_flat < before_flat - 2.0, "the bot actually walks toward the corpse (%.0f -> %.0f m)" % [before_flat, after_flat])
	check(not sprinted, "travel gait does not sprint the bot into exhaustion")
	# --- 3b) Equipo: la romeria rompe la formacion — sin mision sigue al lider ---
	var leader_bot: Dictionary = mgr.bots[902]
	leader_bot["proxy"].global_position = rb["proxy"].global_position + Vector3(4.0, 0.0, 2.0)
	leader_bot["pos"] = leader_bot["proxy"].global_position
	rb["team_leader_id"] = 902
	rb["sense_t"] = 0.0
	mgr._tick_bot(rb, 0.2)
	check(str(rb.get("_act", "")) == "loot",
		"corpse mission breaks team formation (act=%s)" % str(rb.get("_act", "")))
	var saved_mem901: Dictionary = (rb["_mem"] as Dictionary).get("corpse_loot", {})
	(rb["_mem"] as Dictionary).erase("corpse_loot")
	rb["sense_t"] = 0.0
	mgr._tick_bot(rb, 0.2)
	check(str(rb.get("_act", "")) == "team",
		"without the mission the bot follows its leader again (act=%s)" % str(rb.get("_act", "")))
	rb["team_leader_id"] = 0
	rb["_s_leader"] = null
	if not saved_mem901.is_empty():
		(rb["_mem"] as Dictionary)["corpse_loot"] = saved_mem901
	leader_bot["proxy"].global_position = Vector3(-200.0, 0.4, -200.0)
	leader_bot["pos"] = leader_bot["proxy"].global_position

	# --- 4) Recorrido real: el bot viaja, recoge primero la mochila y se reequipa ---
	rb["_s_loot"] = best
	mgr._loot_commit_claim(rb)
	check(int(world._pickup_claims.get(str(best.get("id", "")), 0)) == 901,
		"corpse piece reserved while traveling")
	# Llegada al cadaver: recogida real pieza a pieza con la capacidad del modelo.
	rproxy.global_position = Vector3(120.0, 0.4, 120.0)
	var picked := 0
	for e in corpse_drops(world, 901).duplicate():
		var entry: Dictionary = e
		rproxy.global_position = mgr._loot_entry_pos(entry) + Vector3(0.4, 0.0, 0.4)
		mgr._collect_loot_entry(rb, entry)
		picked += 1
	check(mgr._bot_item_count(rproxy, "Fusil de asalto") >= 1 or str(rb.get("held_item", "")) == "Fusil de asalto",
		"rifle recovered from the corpse")
	check(str(rb.get("backpack", "")) == "Mochila militar" or str(rproxy.get_meta("saved_backpack", "")) == "Mochila militar",
		"backpack recovered and equipped")
	check(mgr._bot_item_count(rproxy, "Hacha") >= 1 or str(rb.get("held_item", "")) == "Hacha",
		"axe recovered")
	check(corpse_drops(world, 901).is_empty(), "corpse ground is empty after the pickup (%d pieces)" % picked)
	# El escaneo siguiente sin drops del cadaver cierra la memoria de la mision.
	mgr._find_nearby_valuable_loot(rb, 28.0)
	check((rb["_mem"] as Dictionary).get("corpse_loot", {}).is_empty(),
		"mission memory clears once the corpse is fully recovered")

	# --- 5) Muerte pobre: sin equipo que valga el viaje no hay romeria ---
	var poor: Dictionary = mgr.bots[903]
	var pproxy: Node3D = poor["proxy"]
	pproxy.global_position = Vector3(60.0, 0.4, 60.0)
	pproxy.set_meta("saved_inventory", [
		{"name": "Palo", "type": "resource", "weight": 0.3, "quantity": 2, "use_value": 0.0},
		{"name": "Seta amanita", "type": "food", "weight": 0.1, "quantity": 1, "use_value": 12.0},
	])
	pproxy.set_meta("saved_backpack", "")
	pproxy.set_meta("saved_clothing", "Camiseta,Pantalones,Zapatillas")
	mgr._kill_bot(poor, "starved")
	var poor_mem: Dictionary = mgr._ensure_bot_memory(903)
	check((poor_mem.get("corpse_loot", {}) as Dictionary).is_empty(),
		"a worthless corpse starts no recovery mission")
	check(not corpse_drops(world, 903).is_empty(), "poor corpse still drops its rags for anyone")

	# --- 6) Robo del cadaver: si otro saquea el botin, la mision se cierra sola ---
	var rb2: Dictionary = mgr.bots[902]
	rb2["_mem"] = mgr._ensure_bot_memory(902)
	(rb2["_mem"] as Dictionary)["corpse_loot"] = {"pos": [60.0, 0.4, 60.0], "unix": int(Time.get_unix_time_from_system()), "gear": 6.0}
	rb2["proxy"].global_position = Vector3(-100.0, 0.4, -100.0)
	# Simular el cadaver propio de 902 con un rifle: dos drops con su prefijo.
	world._spawn_ground_pickup("Fusil de asalto", "weapon_rifle", Vector3(60.0, 0.4, 60.0), 2.8, 1, 0.0, "death_loot_902_111_0")
	world._spawn_ground_pickup("Mochila militar", "backpack", Vector3(61.0, 0.4, 60.5), 0.8, 1, 0.0, "death_loot_902_111_1")
	dc.time_of_day = 12.0
	var stolen_scan: Dictionary = mgr._find_nearby_valuable_loot(rb2, 28.0)
	check(str(stolen_scan.get("id", "")).begins_with("death_loot_902_"),
		"corpse mission active before the theft")
	# Un saqueador se lo lleva todo: drops agotados y retirados del mundo.
	for did in ["death_loot_902_111_0", "death_loot_902_111_1"]:
		if not world._depleted_action_ids.has(did):
			world._depleted_action_ids.append(did)
		for i in range(world._dropped_items.size() - 1, -1, -1):
			if str(world._dropped_items[i].get("id", "")) == did:
				world._dropped_items.remove_at(i)
	mgr._find_nearby_valuable_loot(rb2, 28.0)
	check((rb2["_mem"] as Dictionary).get("corpse_loot", {}).is_empty(),
		"looted corpse closes the mission instead of walking for nothing")

	# --- 6b) Drops agotados que aun cuelgan del array no cuentan como "vistos":
	# si cada pieza quedo recogida/marcada, la mision se cierra igualmente.
	(rb2["_mem"] as Dictionary)["corpse_loot"] = {"pos": [60.0, 0.4, 60.0], "unix": int(Time.get_unix_time_from_system()), "gear": 6.0}
	world._dropped_items.append({"id": "death_loot_902_333_0", "name": "Fusil de asalto", "type": "weapon_rifle", "qty": 1, "pos": Vector3(60.0, 0.4, 60.0)})
	if not world._depleted_action_ids.has("death_loot_902_333_0"):
		world._depleted_action_ids.append("death_loot_902_333_0")
	mgr._find_nearby_valuable_loot(rb2, 28.0)
	check((rb2["_mem"] as Dictionary).get("corpse_loot", {}).is_empty(),
		"depleted corpse drops still listed do not keep the mission alive")
	for i in range(world._dropped_items.size() - 1, -1, -1):
		if str(world._dropped_items[i].get("id", "")) == "death_loot_902_333_0":
			world._dropped_items.remove_at(i)

	# --- 6c) Ruta imposible: cada abandono por navegacion cuenta, al tercero
	# la romeria se da por inviable y la mision termina.
	(rb2["_mem"] as Dictionary)["corpse_loot"] = {"pos": [60.0, 0.4, 60.0], "unix": int(Time.get_unix_time_from_system()), "gear": 6.0}
	world._spawn_ground_pickup("Fusil de asalto", "weapon_rifle", Vector3(60.0, 0.4, 60.0), 2.8, 1, 0.0, "death_loot_902_444_0")
	for attempt in 2:
		rb2["_s_loot"] = {"id": "death_loot_902_444_0", "name": "Fusil de asalto", "type": "weapon_rifle", "pos": Vector3(60.0, 0.4, 60.0)}
		mgr._abandon_unreachable_goal(rb2, Vector3(60.0, 0.4, 60.0), "stuck_window")
		check((rb2["_mem"] as Dictionary).get("corpse_loot", {}).get("fails", 0) == attempt + 1,
			"nav failure %d counts once without ending the mission" % (attempt + 1))
	rb2["_s_loot"] = {"id": "death_loot_902_444_0", "name": "Fusil de asalto", "type": "weapon_rifle", "pos": Vector3(60.0, 0.4, 60.0)}
	mgr._abandon_unreachable_goal(rb2, Vector3(60.0, 0.4, 60.0), "deep_water")
	check(not rb2["_mem"].has("corpse_loot"),
		"third nav failure ends the impossible recovery mission")
	# Un fallo de navegacion con botin ordinario no toca la memoria del cadaver.
	(rb2["_mem"] as Dictionary)["corpse_loot"] = {"pos": [60.0, 0.4, 60.0], "unix": int(Time.get_unix_time_from_system()), "gear": 6.0}
	rb2["_s_loot"] = {"id": "mil_supply_1", "name": "Venda", "type": "medical", "pos": Vector3(10.0, 0.4, 10.0)}
	mgr._abandon_unreachable_goal(rb2, Vector3(10.0, 0.4, 10.0), "stuck_window")
	check(int((rb2["_mem"] as Dictionary).get("corpse_loot", {}).get("fails", 0)) == 0,
		"ordinary loot nav failure does not count against the corpse mission")
	for i in range(world._dropped_items.size() - 1, -1, -1):
		if str(world._dropped_items[i].get("id", "")) == "death_loot_902_444_0":
			world._dropped_items.remove_at(i)

	# --- 6d) Ataulfo: los drops persisten aunque ya no haya mision. Tanto el
	# saqueo normal como la busqueda de materiales pueden reservarlos de nuevo.
	var ataulfo: Dictionary = mgr.bots[904]
	var memory: Dictionary = mgr._ensure_bot_memory(904)
	ataulfo["_mem"] = memory
	memory.erase("corpse_loot")
	for drop in [
		{"id": "death_loot_904_4012570_16", "name": "Mochila pequena", "type": "backpack", "pos": Vector3(168.295, 0, 660.987)},
		{"id": "death_loot_904_11280356_5", "name": "Cerillas", "type": "tool_matches", "pos": Vector3(142.243, 0, 675.531)},
	]:
		var reason := "macro_oscillation" if drop.type == "tool_matches" else "stuck_window"
		ataulfo["_s_loot"] = drop
		ataulfo["path"] = [drop.pos]
		mgr._loot_commit_claim(ataulfo)
		check(world._pickup_claims.get(drop.id) == 904, "%s: old drop reserved without a mission" % reason)
		mgr._abandon_unreachable_goal(ataulfo, drop.pos, reason)
		check(not memory.has("corpse_loot") and ataulfo["_s_loot"].is_empty() and ataulfo["_loot_claim"] == ""
			and not world._pickup_claims.has(drop.id) and not world._pickup_claim_until.has(drop.id),
			"%s: release stale corpse loot without recreating the mission" % reason)
		check(ataulfo["path"].is_empty() and mgr._is_goal_blacklisted(ataulfo, drop.pos),
			"%s: clear the path and veto the unreachable drop" % reason)

	# --- 7) Botin propio cercano sigue siendo botin normal aunque la puerta este cerrada ---
	dc.time_of_day = 23.0
	(rb2["_mem"] as Dictionary)["corpse_loot"] = {"pos": [-99.0, 0.4, -100.0], "unix": int(Time.get_unix_time_from_system()), "gear": 6.0}
	world._spawn_ground_pickup("Fusil de asalto", "weapon_rifle", Vector3(-99.0, 0.4, -100.0), 2.8, 1, 0.0, "death_loot_902_222_0")
	var near_best: Dictionary = mgr._find_nearby_valuable_loot(rb2, 28.0)
	check(str(near_best.get("id", "")) == "death_loot_902_222_0",
		"own corpse loot beside the bot is ordinary loot even at night")
	rb2["_mem"].erase("corpse_loot")
	check(mgr._find_nearby_valuable_loot(rb2, 28.0).get("id") == "death_loot_902_222_0",
		"nearby own loot remains selectable after the recovery mission ends")
	dc.time_of_day = 12.0

	# --- 8) Persistencia: la mision de recuperacion sobrevive a un reinicio
	# del servidor (el botin de cadaver persiste en el mundo).
	var tmp_mem := "user://botcorpse_test_mem.json"
	mgr.memory_path = tmp_mem
	mgr.force_memory_io = true
	(rb2["_mem"] as Dictionary)["corpse_loot"] = {"pos": [60.0, 0.4, 60.0], "unix": int(Time.get_unix_time_from_system()), "gear": 6.0, "fails": 1}
	mgr._ai_save_memory()
	# El volcado es asincrono en worker: esperar a que el archivo exista.
	var wait_ms := 0
	while not FileAccess.file_exists(tmp_mem) and wait_ms < 4000:
		OS.delay_msec(100)
		wait_ms += 100
	check(FileAccess.file_exists(tmp_mem), "memory file written for restart test")
	if FileAccess.file_exists(tmp_mem):
		var parsed = JSON.parse_string(FileAccess.open(tmp_mem, FileAccess.READ).get_as_text())
		var sd: Dictionary = (parsed as Dictionary).get("bots", {}).get("902", {})
		check(sd.get("corpse_loot", {}) is Dictionary and not (sd.get("corpse_loot", {}) as Dictionary).is_empty(),
			"corpse_loot memory is serialized to disk")
		# Carga en un manager "reiniciado": la mision sigue activa.
		var mgr2 := SurvivorBotManagerScript.new()
		world.add_child(mgr2)
		mgr2.memory_path = tmp_mem
		mgr2.force_memory_io = true
		mgr2.world = world
		mgr2._ai_load_memory()
		var mem2: Dictionary = mgr2._ensure_bot_memory(902)
		var cl2: Dictionary = mem2.get("corpse_loot", {}) if mem2.get("corpse_loot", {}) is Dictionary else {}
		check(not cl2.is_empty() and float(cl2.get("gear", 0.0)) == 6.0 and int(cl2.get("fails", 0)) == 1,
			"corpse mission survives server restart with fail count (gear=%.1f fails=%d)" % [float(cl2.get("gear", 0.0)), int(cl2.get("fails", -1))])
		mgr2.free()
		DirAccess.remove_absolute(tmp_mem)
	mgr.force_memory_io = false
	mgr.memory_path = SurvivorBotManagerScript.AI_MEMORY_PATH

	mgr.free()
	world.free()
	await process_frame
	if failures == 0:
		print("BotCorpseLootRegression: ALL PASS")
	else:
		print("BotCorpseLootRegression: %d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
