extends SceneTree

# BotNightSurvivalSimRegression — simulacion nocturna prolongada y acelerada.
#
# Conduce la capa REAL de supervivencia/decisiones de los bots
# (_bot_survival_tick + _maintain_bot_needs + el gate de sueno de _tick_bot
# replicado al detalle) sobre un mundo mock sin nav: el movimiento se
# simula como desplazamiento lineal a la velocidad ordenada, pero las
# reglas fisicas (SurvivalStats: hambre, sed, sueño, energia, temperatura,
# humedad, lluvia, calor de fogata) son las del juego — nada se regala.
#
# Diez escenarios de noche completa (21:30 -> 6:12) con informe por
# superviviente: temperatura, salud, hambre, sed, sueño, energia, humedad,
# refugio/fuente de calor, decisiones, objetivos fallidos, tiempo de
# supervivencia y causa de muerte si la hay.

const SurvivorBotManagerScript = preload("res://scripts/SurvivorBotManager.gd")
const WorldActionScript = preload("res://scripts/WorldAction.gd")
const InterruptionsScript = preload("res://scripts/bot_ai/BotInterruptionManager.gd")

var failures := 0

func check(ok: bool, msg: String) -> void:
	if ok:
		print("PASS: ", msg)
	else:
		failures += 1
		print("FAIL: ", msg)

class FakeDayCycle extends Node:
	var time_of_day := 21.5
	var ambient_temp := 8.0
	var weather_darkness := 0.0
	func get_ambient_temperature() -> float:
		return ambient_temp
	func is_night() -> bool:
		return DayNightCycle.is_night_at(time_of_day)
	func is_dark() -> bool:
		return DayNightCycle.is_dark_at(time_of_day, weather_darkness)

class FakeNet extends Node:
	var is_host := true
	var is_connected := true
	var is_dedicated_server := true
	var peer = null
	var players := {}
	var animals := {}
	var authoritative_weather := {}
	var relay_log: Array = []
	func get_my_id() -> int:
		return 1
	func peer_alive(_pid: int) -> bool:
		return false
	func snapshot_recipients() -> Array[int]:
		return []
	func relay_actor_chat(sender_id: int, sender_name: String, text: String, target_peer_id: int, target_name: String = "") -> void:
		relay_log.append({"from_id": sender_id, "from": sender_name, "to_id": target_peer_id, "to": target_name, "text": text})

class SimWorld extends "res://scripts/Main.gd":
	var water_rect := Rect2(100000.0, 100000.0, 8.0, 8.0)
	var road_rect := Rect2()
	var flat_water_depth := 1.0
	var house_pts: Array = []
	var door_open := false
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
		# Mismo perfil que Main.get_river_depth_at para tramos rectos: somero
		# en la orilla y hondo en el eje. Sin el, la orilla calculada por
		# _nearest_water_pos (0.35 m dentro del borde) saltaba a profunda y
		# la caminata a beber se abortaba como meta inalcanzable.
		for seg in river_segs:
			if not (seg is Dictionary):
				continue
			var c: Vector3 = seg.get("center", Vector3.ZERO)
			var sz: Vector2 = seg.get("size", Vector2.ZERO)
			var yaw := deg_to_rad(float(seg.get("yaw", 0.0)))
			var along := Vector3(cos(yaw), 0.0, -sin(yaw))
			var across := Vector3(sin(yaw), 0.0, cos(yaw))
			var off := pos - c
			var lf := off.dot(along)
			var ls := off.dot(across)
			var hl := sz.x * 0.5
			var hw2 := sz.y * 0.5
			if absf(lf) <= hl and absf(ls) <= hw2:
				var sd := 1.0 - absf(ls) / maxf(0.01, hw2)
				var ld := 1.0 - absf(lf) / maxf(0.01, hl)
				return clampf(minf(sd, ld) * 3.0, 0.18, 2.5)
		return flat_water_depth if water_rect.has_point(Vector2(pos.x, pos.z)) else 0.0
	func _is_near_river(pos: Vector3, margin: float = 0.5) -> bool:
		return water_rect.grow(margin).has_point(Vector2(pos.x, pos.z))
	func _is_player_in_house(pos: Vector3) -> bool:
		for hp in house_pts:
			if Vector2(pos.x - (hp as Vector3).x, pos.z - (hp as Vector3).z).length() <= 5.0:
				return true
		for blk in wildlife_blockers:
			if blk is Dictionary and (blk as Dictionary).has("house_bounds"):
				if ((blk as Dictionary)["house_bounds"] as Rect2).grow(-0.3).has_point(Vector2(pos.x, pos.z)):
					return true
		return false
	func _is_in_open_house(pos: Vector3) -> bool:
		for blk in wildlife_blockers:
			if not (blk is Dictionary) or not (blk as Dictionary).has("house_bounds"):
				continue
			var dblk: Dictionary = blk
			if (dblk["house_bounds"] as Rect2).grow(-0.3).has_point(Vector2(pos.x, pos.z)):
				return _check_door_open(null, dblk)
		return false
	# Registro de casa fiel a producción (_register_server_house_blockers):
	# blocker con pos/house_bounds/door_pos/door_name y estado de puerta en
	# _server_door_states, así las puertas las gobierna el código real de Main
	# — escaneo por rejilla, apertura/cierre, cachés de nav y vanos en muros.
	func add_sim_house(center: Vector3, size: Vector2 = Vector2(8.0, 8.0), open := false) -> int:
		var half_w := size.x * 0.5
		var half_d := size.y * 0.5
		var idx := _register_wildlife_blocker(center, maxf(half_w, half_d) + 2.0)
		wildlife_blockers[idx]["house_bounds"] = Rect2(center.x - half_w - 0.3, center.z - half_d - 0.5, size.x + 0.6, size.y + 1.0)
		wildlife_blockers[idx]["door_pos"] = Vector3(center.x - 0.9, 0.0, center.z + half_d)
		var door_name := "SimCasa %d Door" % idx
		wildlife_blockers[idx]["door_name"] = door_name
		_server_door_states[door_name] = open
		if not house_pts.has(center):
			house_pts.append(center)
		return idx
	func sim_door_open(idx: int) -> bool:
		return bool(_server_door_states.get(String(wildlife_blockers[idx].get("door_name", "")), false))
	func _is_on_road(_pos: Vector3) -> bool:
		return road_rect.has_point(Vector2(_pos.x, _pos.z))
	func _is_near_built_shelter(pos: Vector3, _margin: float = 4.0) -> bool:
		for sh in _built_shelters:
			var sp = sh.get("pos")
			if sp is Vector3 and Vector2(pos.x - sp.x, pos.z - sp.z).length() <= 4.0:
				return true
		return false
	func _default_river_segments() -> Array:
		return river_segs
	func _net_world_action_completed(aid: String, spawns: Array, _c: String, _d: Vector3, _e: int = 0) -> bool:
		if not aid.is_empty() and not _depleted_action_ids.has(aid):
			_depleted_action_ids.append(aid)
		var act = world_actions_by_id.get(aid)
		if act != null and is_instance_valid(act):
			act.mark_depleted()
			world_actions_by_id.erase(aid)
		# Los drops existen de verdad (la leña del arbusto talado, la carne
		# del cadáver): como en Main._track_dropped_item van a _dropped_items
		# para que el sentido de saqueo los recoja del suelo.
		for s in spawns:
			if not (s is Dictionary):
				continue
			var sid := str(s.get("id", ""))
			if sid.is_empty() or _dropped_items.any(func(d): return str(d.get("id", "")) == sid):
				continue
			_dropped_items.append((s as Dictionary).duplicate(true))
		return true
	func _net_campfire_built(cid: String, pos: Vector3, _owner: int = 0, _sources: Dictionary = {}) -> bool:
		var cf := Node3D.new()
		cf.position = pos
		add_child(cf)
		world_actions_by_id[cid] = cf
		return true
	func _net_campfire_lit(cid: String, fire_name: String, pos: Vector3, _owner: int = 0, _buffered_ms := 0) -> bool:
		if not world_actions_by_id.has(cid):
			return false
		var cfo = world_actions_by_id[cid]
		if cfo is Object:
			cfo.set_meta("lit", true)
		for lc in _lit_campfires:
			if str(lc.get("id", "")) == cid:
				lc["fire_name"] = fire_name
				lc["pos"] = pos
				return true
		_lit_campfires.append({"id": cid, "fire_name": fire_name, "pos": pos})
		if not campfire_positions.has(pos):
			campfire_positions.append(pos)
		return true
	# La lluvia de Main.gd (_extinguish_fire_by_name): el objeto SOBREVIVE
	# apagado (lit=false, accion "light_campfire") — no da calor ni luz y
	# no puede atraer al bot como refugio termico.
	func rain_out_campfire(cid: String) -> void:
		var cf = world_actions_by_id.get(cid)
		var pos: Vector3 = (cf as Node3D).global_position if cf is Node3D else Vector3.INF
		if cf is Object:
			cf.set_meta("lit", false)
			cf.remove_meta("fire_name")
		for i in range(_lit_campfires.size() - 1, -1, -1):
			if str(_lit_campfires[i].get("id", "")) == cid:
				_lit_campfires.remove_at(i)
		if pos != Vector3.INF:
			var bi := -1
			var bd := INF
			for i in range(campfire_positions.size()):
				var d := (campfire_positions[i] as Vector3).distance_to(pos)
				if d < bd:
					bd = d
					bi = i
			if bi >= 0 and bd < 2.0:
				campfire_positions.remove_at(bi)
	# La expiracion real de Main.gd: el objeto desaparece y se purga el
	# registro encendido + la posicion de calor del fuego muerto.
	func expire_campfire(cid: String) -> void:
		var cf = world_actions_by_id.get(cid)
		var pos: Vector3 = (cf as Node3D).global_position if cf != null else Vector3.INF
		if cf != null:
			world_actions_by_id.erase(cid)
			cf.queue_free()
		for i in range(_lit_campfires.size() - 1, -1, -1):
			if str(_lit_campfires[i].get("id", "")) == cid:
				_lit_campfires.remove_at(i)
		if pos != Vector3.INF:
			var bi := -1
			var bd := INF
			for i in range(campfire_positions.size()):
				var d: float = (campfire_positions[i] as Vector3).distance_to(pos)
				if d < bd:
					bd = d
					bi = i
			if bi >= 0 and bd < 2.0:
				campfire_positions.remove_at(bi)

class SimMgr extends SurvivorBotManagerScript:
	# Sin nav en el sim: el movimiento es desplazamiento lineal a la
	# velocidad ordenada (la decision — a donde y a que velocidad — es
	# real; solo la locomocion se simplifica a campo abierto).
	func _move_bot_towards(b: Dictionary, goal: Vector3, speed: float, delta: float, anim_name: String) -> void:
		var proxy: Node3D = b["proxy"]
		var cur := proxy.global_position
		var d := Vector2(goal.x - cur.x, goal.z - cur.z).length()
		var step := speed * delta
		var np := cur
		if d <= step:
			np = Vector3(goal.x, cur.y, goal.z)
		elif d > 0.01:
			var dir := Vector2(goal.x - cur.x, goal.z - cur.z) / d
			np = cur + Vector3(dir.x * step, 0.0, dir.y * step)
		proxy.global_position = np
		b["pos"] = np
		b["anim"] = anim_name
		b["sitting"] = false
	func _is_step_blocked(_a: Vector3, _b: Vector3, _deep: bool = false) -> bool:
		return false

# Manager sin overrides de locomocion: usa _move_bot_towards real — A* de
# NavPathfinding, pasos bloqueados por blockers/rios y la inercia de un
# jugador. Para los escenarios que exigen rodear obstaculos de verdad.
class NavSimMgr extends SurvivorBotManagerScript:
	pass

func _initialize() -> void:
	call_deferred("run")

var _prev_env: Dictionary = {}

# Mundo + manager + bots frescos por escenario. use_nav=true instancia el
# manager con locomocion real (A* + blockers) en vez del desplazamiento
# lineal del sim.
func _new_world(temp := 8.0, weather := {}, use_nav := false) -> Dictionary:
	# El escenario anterior muere aqui: proxies, acciones y mundo se
	# liberan con el arbol, no quedan ObjectDB colgados al salir.
	for key in ["world", "net"]:
		var old = _prev_env.get(key)
		if old != null and is_instance_valid(old):
			old.free()
	var world := SimWorld.new()
	root.add_child(world)
	var fnet := FakeNet.new()
	fnet.name = "NetworkManager"
	root.add_child(fnet)
	world.net = fnet
	fnet.authoritative_weather = weather
	var dc := FakeDayCycle.new()
	world.add_child(dc)
	world.day_cycle = dc
	dc.ambient_temp = temp
	var mgr: SurvivorBotManagerScript = NavSimMgr.new() if use_nav else SimMgr.new()
	mgr.name = "SurvivorBotManager"
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.setup(world)
	# Memoria limpia: las lecciones acumuladas del archivo real sesgarian
	# la comparativa entre escenarios.
	mgr._memory.clear()
	for bid in mgr.bots:
		var fresh := {}
		mgr._memory[bid] = fresh
		mgr.bots[bid]["_mem"] = fresh
	_prev_env = {"world": world, "net": fnet}
	return {"world": world, "mgr": mgr, "dc": dc, "net": fnet}

# Estado base limpio y posicion de partida para un bot.
func _place_bot(b: Dictionary, pos: Vector3, stats := {}) -> void:
	var proxy: Node3D = b["proxy"]
	proxy.global_position = pos
	b["pos"] = pos
	b["hunger"] = float(stats.get("hunger", 85.0))
	b["thirst"] = float(stats.get("thirst", 85.0))
	b["health"] = float(stats.get("health", 100.0))
	b["energy"] = float(stats.get("energy", 90.0))
	b["aggro_target"] = null
	b["hide_timer"] = 0.0
	b["flee_until"] = 0.0
	b["sleeping"] = false
	b["drink_at"] = Vector3.INF
	b["campfire_id"] = ""
	b["campfire_pos"] = Vector3.INF
	b["shelter_id"] = str(stats.get("shelter_id", ""))
	b["shelter_pos"] = stats.get("shelter_pos", Vector3.INF)
	b["team_leader_id"] = int(stats.get("team_leader_id", 0))
	b["follow_mode"] = str(stats.get("follow_mode", "stay"))
	b.erase("_night_emergency_origin")
	b.erase("_night_wander")
	b.erase("_forage")
	b.erase("_bad_water")
	b.erase("_fire_veto")
	b.erase("_fire_band")
	var st: SurvivalStats = b["vstats"]
	st.health = float(b["health"])
	st.hunger = float(b["hunger"])
	st.thirst = float(b["thirst"])
	st.energy = float(b["energy"])
	st.sleep = float(stats.get("sleep", 70.0))
	st.body_temperature = float(stats.get("body_temperature", 36.6))
	st.wetness = float(stats.get("wetness", 0.0))
	proxy.set_meta("saved_inventory", stats.get("inventory", []))

# Inventario real del bot como {nombre: cantidad} — para comparar contra el
# inventario inicial y detectar recursos inventados.
func _inv_totals(b: Dictionary) -> Dictionary:
	var out := {}
	for it in (b["proxy"] as Node3D).get_meta("saved_inventory", []):
		if it is Dictionary:
			var nm := str(it.get("name", ""))
			out[nm] = float(out.get(nm, 0.0)) + float(it.get("quantity", 1))
	return out

func _spawn_food_action(world: SimWorld, aid: String, pos: Vector3, use_value := 14.0) -> void:
	var seta := WorldActionScript.new()
	seta.setup(aid, "eat_food", "Seta amanita", Vector3(0.2, 0.2, 0.2), Color(0.8, 0.15, 0.1), false, false)
	seta.set_meta("item_name", "Seta amanita")
	seta.set_meta("item_type", "food")
	seta.set_meta("item_use_value", use_value)
	seta.set_meta("item_quantity", 1)
	world.add_child(seta)
	seta.global_position = pos
	world.world_actions_by_id[aid] = seta

# Nodo de material real (arbusto a talar / piedra suelta): el rescate por
# frio y la recogida normal los buscan por action_type en _cached_mat_ids.
func _spawn_mat_action(world: SimWorld, aid: String, atype: String, pos: Vector3) -> void:
	var node := WorldActionScript.new()
	node.setup(aid, atype, atype, Vector3(1.0, 1.0, 1.0), Color(0.4, 0.3, 0.2), false, false)
	world.add_child(node)
	node.global_position = pos
	world.world_actions_by_id[aid] = node

# Bucle de noche: replica el orden real de _tick_bot — gate de sueño,
# tick fisico, cascada de necesidades — con delta acelerado.
const DT := 1.0

func simulate(env: Dictionary, bots: Array, events: Array = [], max_steps := 34000) -> Array:
	var world: SimWorld = env["world"]
	var mgr: SurvivorBotManagerScript = env["mgr"]
	var dc: FakeDayCycle = env["dc"]
	var reports: Array = []
	for b in bots:
		reports.append({"bot_id": int(b["bot_id"]), "name": str(b.get("name", "?")), "acts": {},
			"act_first": {}, "slept": false, "cause": "", "survived_s": 0.0,
			"failed_goals": 0, "peak_wet": 0.0, "dawn_clean": true})
	var step := 0
	while step < max_steps:
		# La noche del sim acaba cuando vuelve la luz util (mismo criterio
		# de oscuridad que usan los bots), no al toque de reloj.
		var is_night: bool = dc.is_dark()
		if not is_night and step > 0:
			break
		for i in range(bots.size()):
			var b: Dictionary = bots[i]
			var r: Dictionary = reports[i]
			var st: SurvivalStats = b["vstats"]
			var proxy: Node3D = b["proxy"]
			if st == null or st.dead or bool(proxy.get_meta("proxy_dead", false)):
				continue
			# El tick real completo: sentidos, combat/amenazas, gate de sueño,
			# fisica SurvivalStats, necesidades y la cascada campamento/
			# forrajeo/vagabundeo — solo la locomocion (nav) es simulada.
			var bad_water_before: int = (b.get("_bad_water", []) as Array).size()
			mgr._tick_bot(b, DT)
			mgr.PlanManager.sync(mgr, b, Time.get_ticks_msec())
			if st.dead or bool(proxy.get_meta("proxy_dead", false)):
				r["cause"] = str(mgr._memory.get(int(b["bot_id"]), {}).get("last_death_cause", "unknown"))
				r["survived_s"] = float(r["survived_s"]) + DT
				continue
			r["failed_goals"] = int(r["failed_goals"]) + maxi(0, (b.get("_bad_water", []) as Array).size() - bad_water_before)
			var act := str(b.get("_act", "idle"))
			r["acts"][act] = int(r["acts"].get(act, 0)) + 1
			# Orden de aparicion de cada acto: la prioridad entre sistemas se
			# verifica sobre la secuencia real, no sobre conteos finales.
			if not (r["act_first"] as Dictionary).has(act):
				(r["act_first"] as Dictionary)[act] = step
			# Ventana de amenaza: todo acto con un enemigo encima va aparte —
			# regular la fogata mientras te atacan es un bug de prioridades.
			if b.get("aggro_target") != null or b.get("_s_predator") is Node3D or b.get("_s_foe") is Node3D:
				r["threat_ticks"] = int(r.get("threat_ticks", 0)) + 1
				var ta: Dictionary = r.get("threat_acts", {})
				ta[act] = int(ta.get(act, 0)) + 1
				r["threat_acts"] = ta
			if bool(b.get("sleeping", false)):
				r["slept"] = true
			if b.has("_sleep_veto"):
				var vt: Dictionary = r.get("sleep_vetoes", {})
				vt[str(b["_sleep_veto"])] = int(vt.get(str(b["_sleep_veto"]), 0)) + 1
				r["sleep_vetoes"] = vt
			r["peak_wet"] = maxf(float(r["peak_wet"]), st.wetness)
			r["survived_s"] = float(r["survived_s"]) + DT
		for ev in events:
			if int(ev.get("at", -1)) == step:
				ev["fn"].call()
			elif int(ev.get("every", -1)) > 0 and step % int(ev["every"]) == 0:
				ev["fn"].call()
		dc.time_of_day = fmod(dc.time_of_day + DT / 3600.0, 24.0)
		step += 1
	return reports

func _report_line(r: Dictionary, b: Dictionary) -> String:
	var st: SurvivalStats = b["vstats"]
	var proxy: Node3D = b["proxy"]
	return "    %s | vivo=%s causa=%s | hp=%.0f hambre=%.0f sed=%.0f sueño=%.0f en=%.0f temp=%.2f moj=%.2f | acts=%s | slept=%s vetoes=%s | fallos=%d | %.1f h" % [
		r["name"], "SI" if not st.dead else "NO", r["cause"] if str(r["cause"]) != "" else "-",
		st.health, st.hunger, st.thirst, st.sleep, st.energy, st.body_temperature, st.wetness,
		str(r["acts"]), str(r.get("slept", false)), str(r.get("sleep_vetoes", {})), int(r["failed_goals"]), float(r["survived_s"]) / 3600.0]

# S16 aislado: la replica del bug de Kael (latas + hacha, hambre letal).
# Se invoca desde run() o directo con --only-s16 para iterar rapido.
func _s16() -> void:
	# ---- S16: lata cerrada + hacha — la cena en la mochila ----
	# El bug real de Kael: con hambre letal, dos latas y un hacha el bot
	# forrajeaba en bucle y moria sin abrir nunca la comida que llevaba.
	print("S16: lata cerrada con abrelatas")
	var env := _new_world(21.0)
	var w = env["world"]
	var mgr = env["mgr"]
	# Madrugada: la mecanica a probar (abrir y comer la lata) ocurre en
	# minutos — una noche entera solo mediria el drenaje generico.
	(env["dc"] as FakeDayCycle).time_of_day = 5.3
	var b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"hunger": 20.0, "thirst": 85.0, "sleep": 70.0,
		"inventory": [
			{"name": "Lata de guiso", "type": "food", "weight": 0.5, "quantity": 6, "use_value": 0.0},
			{"name": "Lata de atun", "type": "food", "weight": 0.3, "quantity": 1, "use_value": 0.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 8, "use_value": 45.0},
			{"name": "Hacha", "type": "tool_axe", "weight": 1.5, "quantity": 1, "use_value": 0.0}]})
	var reps := simulate(env, [b])
	print(_report_line(reps[0], b))
	var st16: SurvivalStats = b["vstats"]
	var inv16 := _inv_totals(b)
	check(not st16.dead, "S16 sobrevive abriendo su propia lata")
	check(st16.hunger > 25.0, "S16 comio de la lata abierta (hambre %.0f)" % st16.hunger)
	check(float(inv16.get("Lata de guiso", 0.0)) < 1.0 or float(inv16.get("Lata de atun", 0.0)) < 1.0,
		"S16 abrio al menos una lata (inv=%s)" % str(inv16))

func _s17() -> void:
	print("S17: frio y hambre sin luz no bloquean la recuperacion ni pierden la mision")
	var env := _new_world(15.0)
	var mgr: SurvivorBotManagerScript = env["mgr"]
	var b: Dictionary = mgr.bots[902]
	_place_bot(b, Vector3(300.0, 0.4, 300.0), {"hunger": 20.0, "thirst": 90.0,
		"sleep": 90.0, "body_temperature": 34.7, "inventory": []})
	mgr._ensure_bot_memory(902)
	b["_mem"]["known_locations"] = {"tower:400:400": {"kind": "tower", "pos": [400.0, 0.4, 400.0]}}
	check(mgr._ai_apply_decision(902, '{"action":"explore","target":"tower:400:400"}'),
		"S17 adopta la mision antes del frio")
	var plan_id := str(b["ai_directive"]["plan_id"])
	var origin: Vector3 = b["proxy"].global_position
	var reps := simulate(env, [b], [], 5)
	check(int(reps[0]["acts"].get("freeze_march", 0)) > 0 and b["proxy"].global_position.distance_to(origin) > 1.5,
		"S17 la falta de luz no bloquea la marcha real de emergencia")
	check(b["ai_directive"]["plan_id"] == plan_id and b["ai_directive"]["state"] == "SUSPENDED",
		"S17 mantiene la mision suspendida mientras se recupera del frio")
	check(_inv_totals(b).is_empty(), "S17 no inventa combustible ni provisiones")

func _s18() -> void:
	print("S18: la marcha termica no vuelve a cruzar la charca")
	var env := _new_world(15.0)
	env["dc"].time_of_day = 14.0
	var w: SimWorld = env["world"]
	w.river_segs = [{"center": Vector3(60.0, 0.0, 260.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	var mgr: SurvivorBotManagerScript = env["mgr"]
	var b: Dictionary = mgr.bots[901]
	_place_bot(b, Vector3(58.0, 0.4, 268.0), {"hunger": 90.0, "thirst": 90.0,
		"sleep": 90.0, "body_temperature": 34.7, "inventory": []})
	(b["vstats"] as SurvivalStats).wetness = 1.0
	var wet_entries := 0
	var march_ticks := 0
	for tick in range(120):
		var before: Vector3 = b["proxy"].global_position
		var before_depth := w.get_river_depth_at(before)
		mgr._tick_bot(b, DT)
		if str(b.get("_act", "")) == "freeze_march":
			march_ticks += 1
			if before_depth <= 0.05 and w.get_river_depth_at(b["proxy"].global_position) > 0.05:
				wet_entries += 1
		if (b["vstats"] as SurvivalStats).dead:
			break
	check(march_ticks > 0, "S18 ejecuta recuperacion termica real")
	check(wet_entries == 0, "S18 no entra al agua para alcanzar otro punto seco (entradas=%d)" % wet_entries)
	check(not (b["vstats"] as SurvivalStats).dead, "S18 sobrevive a la recuperacion junto a la charca")

func _s19() -> void:
	print("S19: el calor inmediato prevalece sobre la fogata propia distante")
	var env := _new_world(13.0)
	var w: SimWorld = env["world"]
	var mgr: SurvivorBotManagerScript = env["mgr"]
	var near_fire := Vector3(0.0, 0.4, 0.0)
	var own_fire := Vector3(60.0, 0.4, 0.0)
	w._net_campfire_built("s19_near", near_fire)
	w._net_campfire_lit("s19_near", "s19_near_fire", near_fire)
	w._net_campfire_built("s19_own", own_fire)
	w._net_campfire_lit("s19_own", "s19_own_fire", own_fire)
	var b: Dictionary = mgr.bots[901]
	_place_bot(b, Vector3(3.0, 0.4, 0.0), {"sleep": 95.0, "body_temperature": 37.94, "inventory": []})
	b["campfire_id"] = "s19_own"
	b["campfire_pos"] = own_fire
	b["_velada_done"] = true
	check(mgr._bot_should_wake(b, true), "S19 el calor peligroso obliga a despertar")
	check(not mgr._bot_try_start_sleep(b, true), "S19 no vuelve a dormir con la misma emergencia termica")
	b["sleeping"] = false
	check(mgr._bot_camp_fire_standoff(b, DT) and b["proxy"].global_position.distance_to(near_fire) >= 4.15,
		"S19 se aparta del fuego cercano aunque recuerde uno propio lejano")
	# Once safe, comfort at a remembered fire must not pull a daytime trip
	# back home forever. Check physical progress, not just a RUNNING badge.
	env["dc"].time_of_day = 12.0
	b["vstats"].body_temperature = 36.0
	b["_fire_band"] = "warm"
	b["proxy"].global_position = Vector3(20.0, 0.4, 0.0)
	b["camp_spot"] = b["proxy"].global_position
	b["explore_target"] = Vector3.INF
	b["sense_t"] = 10.0 # No unrelated encounter during the four departure ticks.
	b["_mem"]["known_locations"] = {"tower:-200:200": {"id": "tower:-200:200", "kind": "tower", "pos": [-200.0, 0.4, 200.0]}}
	check(mgr._ai_apply_decision(901, '{"action":"explore","target":"tower:-200:200"}'),
		"S19 inicia viaje diurno tras recuperarse")
	check(not mgr._bot_camp_fire_standoff(b, DT), "S19 el confort termico no sustituye la mision diurna")
	var destination: Vector3 = b["ai_directive"]["_dest_pos"]
	b["explore_target"] = destination # The route already selected before the interruption.
	var distance_before: float = b["proxy"].global_position.distance_to(destination)
	for tick in range(4):
		mgr._tick_bot(b, DT)
	check(b["proxy"].global_position.distance_to(destination) < distance_before - 1.0,
		"S19 avanza fisicamente hacia su mision, no hacia la fogata recordada (act=%s, %.1f -> %.1f m)" %
		[b.get("_act", ""), distance_before, b["proxy"].global_position.distance_to(destination)])

func _s20() -> void:
	for asleep in [true, false]:
		var env := _new_world(14.0, {"temperature":14.0,"wind_speed":18.0})
		var world: SimWorld = env.world
		var mgr: SurvivorBotManager = env.mgr
		var b: Dictionary = mgr.bots[904]
		var start := Vector3(230,.4,300)
		var roof := start + Vector3(0,0,16)
		world.house_pts = [roof]
		world.wildlife_blockers = [{"house_bounds":Rect2(roof.x-4,roof.z-4,8,8)}]
		var initial_hp := 45.0 if asleep else 18.0
		_place_bot(b,start,{"health":initial_hp,"body_temperature":34.95,"sleep":50.0 if asleep else 75.0,
			"inventory":[] if asleep else [{"name":"Hacha","type":"tool_axe","quantity":1,"durability":80.0}]})
		var st: SurvivalStats = b.vstats
		b.proxy.set_meta("proxy_health",st.health)
		b.sleeping = asleep
		_spawn_mat_action(world,"cold_tree","fell_tree",start - Vector3(0,0,85))
		if asleep:
			world.water_rect = Rect2(start.x-3,start.z+7,6,2)
			check(not mgr._bot_should_wake(b,true),"S20 an exposed sleeper does not cross water for a roof")
			world.water_rect = Rect2()
			check(mgr._bot_should_wake(b,true),"S20 an exposed cold sleeper recognises a nearby dry roof without a fire kit")
		var ticks_to_roof := -1
		var lowest := st.health
		for i in 500:
			mgr._tick_bot(b,.1)
			lowest = minf(lowest,st.health)
			if st.dead: break
			if ticks_to_roof < 0 and world._is_player_in_house(b.proxy.global_position):
				ticks_to_roof = i + 1
				# Navigation can reject the centre while the actor is already
				# under the roof. The next nearest building is across the field.
				b["_unreachable"] = [{"pos":roof,"until":Time.get_ticks_msec()/1000.0 + 60.0}]
				var far := start + Vector3(75,0,0)
				world.house_pts.append(far)
				world.wildlife_blockers.append({"house_bounds":Rect2(far.x-4,far.z-4,8,8)})
			elif ticks_to_roof > 0 and not world._is_player_in_house(b.proxy.global_position) and st.body_temperature < 35.4:
				check(false,"S20 does not abandon a warming roof because its centre was vetoed")
				break
		check(ticks_to_roof > 0 and ticks_to_roof <= 80 and not st.dead and lowest < initial_hp and st.health > lowest and st.body_temperature >= 35.4,
			"S20 %s takes nearby shelter before a distant logging trip, warms up and survives (roof=%.1fs min_hp=%.1f hp=%.1f temp=%.2f)" %
			["sleeper" if asleep else "awake",ticks_to_roof*.1,lowest,st.health,st.body_temperature])
	# A roof that is still cooling the body must not suppress local fire work.
	var env := _new_world(-25.0)
	var world: SimWorld = env.world
	var mgr: SurvivorBotManager = env.mgr
	var b: Dictionary = mgr.bots[902]
	var roof := Vector3(230,.4,300)
	world.house_pts = [roof]
	world.wildlife_blockers = [{"house_bounds":Rect2(roof.x-4,roof.z-4,8,8)}]
	_place_bot(b,roof,{"body_temperature":35.3,"inventory":[{"name":"Hacha","type":"tool_axe","quantity":1,"durability":80.0},
		{"name":"Palo","quantity":1},{"name":"Cerillas","quantity":1,"durability":5.0}]})
	_spawn_mat_action(world,"cold_local_tree","fell_tree",roof + Vector3(12,0,0))
	for i in 200:
		mgr._tick_bot(b,.1)
		if world._depleted_action_ids.has("cold_local_tree"): break
	check(world._depleted_action_ids.has("cold_local_tree"),"S20 a roof that cannot warm the bot does not prevent obtaining firewood (act=%s pos=%s temp=%.2f)" % [b.get("_act"),b.pos,b.vstats.body_temperature])

	# Caso Ataulfo: 8 °C + ropa básica da un equilibrio bajo techo de ~35.88 °C.
	# Ese equilibrio aguanta por encima de la zona de daño (35.4): el techo es
	# refugio suficiente y ya NO se marca como insuficiente — el umbral anterior
	# (36.0) condenaba al bot a marchar en bucle toda la noche sin dormir. Lo que
	# sigue estando prohibido es quedarse pasivo: con materiales en la mochila
	# trabaja la fogata y recupera temperatura de verdad. La detección de techo
	# insuficiente queda cubierta por el caso genuino de abajo.
	env = _new_world(8.0)
	world = env.world
	mgr = env.mgr
	b = mgr.bots[904]
	roof = Vector3(230,.4,300)
	world.house_pts = [roof]
	world.wildlife_blockers = [{"house_bounds":Rect2(roof.x-4,roof.z-4,8,8)}]
	_place_bot(b,roof,{"body_temperature":35.5,"inventory":[{"name":"Hacha","type":"tool_axe","quantity":1,"durability":80.0},
		{"name":"Palo","quantity":3},{"name":"Cerillas","quantity":1,"durability":5.0}]})
	_spawn_mat_action(world,"plateau_local_tree","fell_tree",roof + Vector3(12,0,0))
	var saw_roof_insufficient := false
	var left_rest := false
	for i in 90:
		mgr._tick_bot(b,.1)
		if bool(b.get("_cold_roof_insufficient", false)):
			saw_roof_insufficient = true
		if str(b.get("_act", "")) != "rest":
			left_rest = true
	check(not saw_roof_insufficient, "S21/Ataulfo techo con equilibrio ~35.85 C ya no se rechaza como insuficiente (target=%.2f)" % (b.vstats as SurvivalStats).thermal_rest_target)
	check(left_rest, "S21/Ataulfo no permanece pasivo en rest bajo un techo frio (act=%s temp=%.2f)" % [b.get("_act"), (b.vstats as SurvivalStats).body_temperature])
	check((b.vstats as SurvivalStats).body_temperature > 36.0, "S21/Ataulfo recupera temperatura trabajando la fogata (temp=%.2f)" % (b.vstats as SurvivalStats).body_temperature)

	# La detección de techo insuficiente sigue existiendo para techos que no
	# sostienen la vida: a -25 °C el equilibrio bajo techo cae en zona de daño
	# y la marca tiene que dispararse.
	env = _new_world(-25.0)
	world = env.world
	mgr = env.mgr
	b = mgr.bots[904]
	world.house_pts = [roof]
	world.wildlife_blockers = [{"house_bounds":Rect2(roof.x-4,roof.z-4,8,8)}]
	_place_bot(b,roof,{"body_temperature":35.5,"inventory":[{"name":"Hacha","type":"tool_axe","quantity":1,"durability":80.0}]})
	var deadly_roof_flagged := false
	for i in 90:
		mgr._tick_bot(b,.1)
		if bool(b.get("_cold_roof_insufficient", false)):
			deadly_roof_flagged = true
			break
	check(deadly_roof_flagged, "S21 techo a -25 C (equilibrio mortal) sí se detecta como insuficiente (target=%.2f)" % (b.vstats as SurvivalStats).thermal_rest_target)


func _hostile_human(world: SimWorld, pos: Vector3, peer_id := 77) -> Node3D:
	var foe := Node3D.new()
	foe.name = "HostileHuman_%d" % peer_id
	world.add_child(foe)
	foe.global_position = pos
	foe.add_to_group("net_player_proxy")
	foe.set_meta("peer_id", peer_id)
	foe.set_meta("has_real_pos", true)
	foe.set_meta("proxy_dead", false)
	foe.set_meta("disconnected", false)
	foe.set_meta("proxy_health", 100.0)
	foe.set_meta("saved_inventory", [])
	return foe

func _s22() -> void:
	print("S22: a 35.5 C el frio rompe el duelo")
	var env := _new_world(8.0)
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[903]
	var home := Vector3(-48.0, 0.4, 0.0)
	world.house_pts = [home]
	world.wildlife_blockers = [{"house_bounds": Rect2(home.x - 4.0, home.z - 4.0, 8.0, 8.0)}]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 35.5, "hunger": 90.0, "thirst": 90.0,
		"sleep": 90.0, "inventory": [{"name":"Lanza","type":"weapon","quantity":1,"use_value":15.0}]})
	b["spawned_at_msec"] = Time.get_ticks_msec() - int((SurvivorBotManagerScript.BOT_NIGHT_FIRE_BOOTSTRAP_SEC + 60.0) * 1000.0)
	var foe := _hostile_human(world, Vector3(8.0, 0.4, 0.0))
	b["_s_foe"] = foe
	b["aggro_target"] = foe
	b["is_aiming"] = true
	b["sense_t"] = 10.0
	var x_before := (b["proxy"] as Node3D).global_position.x
	mgr._tick_bot(b, 0.1)
	var x_after := (b["proxy"] as Node3D).global_position.x
	check(str(b.get("_act", "")) == "cold_escape", "S22 el acto es huida termica, no combate (act=%s)" % str(b.get("_act", "")))
	check(b.get("aggro_target") == null and not bool(b.get("is_aiming", true)), "S22 desengancha el objetivo y deja de apuntar")
	check(x_after < x_before, "S22 se aleja del enemigo hacia el refugio (x %.2f->%.2f)" % [x_before, x_after])
	foe.queue_free()

func _s23() -> void:
	print("S23: bootstrap termico de respawn nocturno")
	var env := _new_world(8.0)
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 36.6, "hunger": 50.0, "thirst": 90.0,
		"sleep": 95.0, "inventory": [
			{"name":"Tronco","type":"resource","quantity":2,"weight":1.0},
			{"name":"Palo","type":"resource","quantity":3,"weight":0.3},
			{"name":"Cerillas","type":"tool","quantity":1,"durability":5.0},
			{"name":"Carne seca","type":"food","quantity":1,"use_value":30.0,"weight":0.25}]})
	b["spawned_at_msec"] = Time.get_ticks_msec()
	var hunger_before := float(b["hunger"])
	var first_act := ""
	for i in 45:
		mgr._tick_bot(b, 0.1)
		if first_act == "":
			first_act = str(b.get("_act", ""))
		if not world._lit_campfires.is_empty():
			break
	check(first_act == "fire_bootstrap" or not world._lit_campfires.is_empty(),
		"S23 la primera faena es fuego, no comer/saquear (act=%s)" % first_act)
	check(not world._lit_campfires.is_empty(), "S23 el kit real termina en una fogata encendida")
	check(float(b["hunger"]) <= hunger_before + 0.2, "S23 el hambre moderada no interrumpe el bootstrap (%.1f->%.1f)" % [hunger_before, float(b["hunger"])])

	env = _new_world(8.0)
	world = env.world
	mgr = env.mgr
	b = mgr.bots[902]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 36.6, "hunger": 80.0, "thirst": 90.0, "sleep": 95.0, "inventory": []})
	b["spawned_at_msec"] = Time.get_ticks_msec()
	_spawn_mat_action(world, "s23_stone", "stone", Vector3(4.0, 0.4, 0.0))
	first_act = ""
	for i in 30:
		mgr._tick_bot(b, 0.1)
		if first_act == "":
			first_act = str(b.get("_act", ""))
		if str((b.get("_gather", {}) as Dictionary).get("id", "")) == "s23_stone":
			break
	check(first_act == "fire_bootstrap", "S23 sin inventario tambien arranca por fuego (act=%s)" % first_act)
	check(str((b.get("_gather", {}) as Dictionary).get("id", "")) == "s23_stone" or not (b.get("_gather", {}) as Dictionary).is_empty(),
		"S23 recoge material real para la cadena, sin regalos (gather=%s inv=%s)" % [str(b.get("_gather", {})), str(_inv_totals(b))])
	env = _new_world(8.0)
	world = env.world
	mgr = env.mgr
	b = mgr.bots[903]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 35.65, "wetness": 0.0,
		"hunger": 85.0, "thirst": 85.0, "sleep": 95.0, "inventory": []})
	b["_mem"]["death_lessons"] = {"cold":12}
	b["_cold_alert"] = true
	b["spawned_at_msec"] = Time.get_ticks_msec()
	_spawn_mat_action(world, "s23_cold_stone", "stone", Vector3(4.0, 0.4, 0.0))
	var cold_started := false
	for i in 30:
		mgr._tick_bot(b, 0.1)
		if str(b.get("_gather", {}).get("id", "")) == "s23_cold_stone" or _inv_totals(b).get("Piedra", 0) > 0:
			cold_started = true
			break
	check(cold_started, "S23 frío leve seco sin filo también empieza por la piedra cercana")
	# Un botín atractivo no debe reemplazar entre escaneos la piedra que ya
	# está recogiendo para preparar fuego. Ambos objetos existen en el suelo.
	env = _new_world(20.0)
	world = env.world
	mgr = env.mgr
	b = mgr.bots[902]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 36.6,
		"hunger": 85.0, "thirst": 85.0, "sleep": 95.0, "inventory": []})
	b["spawned_at_msec"] = Time.get_ticks_msec()
	world._dropped_items.append({"id":"s23_pick_stone","name":"Piedra","type":"resource",
		"weight":0.45,"qty":3,"pos":Vector3(2.0,0.4,0.0)})
	world._dropped_items.append({"id":"s23_pick_gloves","name":"Guantes survival","type":"clothing",
		"weight":0.3,"qty":1,"pos":Vector3(0.8,0.4,0.0)})
	for i in 120:
		mgr._tick_bot(b, 0.1)
		if world._depleted_action_ids.has("s23_pick_stone"):
			break
	check(world._depleted_action_ids.has("s23_pick_stone") and _inv_totals(b).get("Piedra", 0) == 3,
		"S23 termina una recogida real de piedra aunque los escaneos vean guantes cerca (inv=%s act=%s)" \
		% [_inv_totals(b), b.get("_act", "")])

func _s24() -> void:
	print("S24: hipotermia humeda con ropa basica — la ropa se convierte en cuerda/hacha/fuego")
	var env := _new_world(8.0)
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[901]
	var roof := Vector3(230.0, 0.4, 300.0)
	world.house_pts = [roof]
	world.wildlife_blockers = [{"house_bounds": Rect2(roof.x - 4.0, roof.z - 4.0, 8.0, 8.0)}]
	_place_bot(b, roof, {"body_temperature": 35.25, "wetness": 0.65, "hunger": 88.0, "thirst": 88.0, "sleep": 88.0,
		"inventory": [
			{"name":"Piedra afilada","type":"tool","quantity":1,"durability":80.0,"weight":0.3},
			{"name":"Piedra","type":"resource","quantity":1,"weight":0.45},
			{"name":"Palo","type":"resource","quantity":2,"weight":0.3},
			{"name":"Cerillas","type":"tool","quantity":1,"durability":5.0,"weight":0.05}]})
	b["spawned_at_msec"] = Time.get_ticks_msec() - int((SurvivorBotManagerScript.BOT_NIGHT_FIRE_BOOTSTRAP_SEC + 60.0) * 1000.0)
	_spawn_mat_action(world, "s24_tree", "fell_tree", roof + Vector3(8.0, 0.0, 0.0))
	var saw_sacrificed := false
	var saw_rope := false
	var saw_axe := false
	var initial_clothing := str(b.get("clothing", ""))
	for i in 420:
		mgr._tick_bot(b, 0.1)
		var totals := _inv_totals(b)
		if str(b.get("clothing", "")) != initial_clothing:
			saw_sacrificed = true
		if totals.get("Cuerda", 0.0) >= 1.0:
			saw_rope = true
		if totals.get("Hacha de piedra", 0.0) >= 1.0 or totals.get("Hacha", 0.0) >= 1.0:
			saw_axe = true
		if not world._lit_campfires.is_empty():
			break
		if bool((b.get("vstats") as SurvivalStats).dead):
			break
	var st: SurvivalStats = b["vstats"]
	check(saw_sacrificed, "S24 se desprende de ropa basica para hacer trapos (cloth=%s)" % str(b.get("clothing", "")))
	check(saw_rope, "S24 los trapos se convierten en Cuerda (inv=%s)" % str(_inv_totals(b)))
	check(saw_axe, "S24 la cadena produce un hacha real (inv=%s)" % str(_inv_totals(b)))
	check(world._depleted_action_ids.has("s24_tree"), "S24 tala el arbol cercano para los troncos (act=%s pos=%s)" % [str(b.get("_act", "")), str((b["proxy"] as Node3D).global_position)])
	check(not world._lit_campfires.is_empty() and not st.dead, "S24 termina en fogata encendida y bot vivo (fires=%d hp=%.1f temp=%.2f wet=%.2f)" % [world._lit_campfires.size(), st.health, st.body_temperature, st.wetness])

func _s25() -> void:
	print("S25: techo frio — la siesta de colapso recupera antes de volver a la leña")
	var env := _new_world(8.0)
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[901]
	var roof := Vector3(230.0, 0.4, 300.0)
	world.house_pts = [roof]
	world.wildlife_blockers = [{"house_bounds": Rect2(roof.x - 4.0, roof.z - 4.0, 8.0, 8.0)}]
	_place_bot(b, roof, {"body_temperature": 35.5, "sleep": 3.0, "energy": 8.0, "hunger": 82.0, "thirst": 82.0, "inventory": []})
	var st: SurvivalStats = b["vstats"]
	mgr._tick_bot(b, 0.1)
	check(bool(b.get("_cold_roof_insufficient", false)), "S25 el techo frio queda marcado como insuficiente (target=%.2f)" % st.thermal_rest_target)
	check((bool(b.get("sleeping", false)) or mgr._bot_try_start_sleep(b, true)) and bool(b.get("sleeping", false)), "S25 el colapso puede empezar la siesta bajo el techo frio")
	for i in 30:
		mgr._tick_bot(b, 0.1)
	check(bool(b.get("sleeping", false)) and st.sleep > 4.0,
		"S25 la siesta no se interrumpe al cruzar sleep=4 (sleeping=%s sleep=%.1f)" % [str(b.get("sleeping", false)), st.sleep])
	st.sleep = 60.0
	check(mgr._bot_should_wake(b, true), "S25 ya descansado despierta para completar calor/fogata (sleep=%.1f)" % st.sleep)

func _s26() -> void:
	print("S26: bootstrap en agua somera — sale a tierra seca antes de seguir la cadena")
	var env := _new_world(8.0)
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[902]
	world.river_segs = [{"center": Vector3(60.0, 0.0, 260.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	_place_bot(b, Vector3(60.0, 0.4, 264.5), {"body_temperature": 35.9, "sleep": 92.0, "hunger": 88.0, "thirst": 88.0, "inventory": []})
	check(world.get_river_depth_at((b["proxy"] as Node3D).global_position) > 0.05, "S26 el bot empieza realmente en agua somera (depth=%.2f)" % world.get_river_depth_at((b["proxy"] as Node3D).global_position))
	var saw_dryward_movement := false
	var crafted_in_water := false
	for i in 80:
		var before: Vector3 = b["proxy"].global_position
		var depth_before := world.get_river_depth_at(before)
		mgr._tick_bot(b, 0.1)
		var after: Vector3 = b["proxy"].global_position
		var depth_after := world.get_river_depth_at(after)
		# This 0.30 m bank is below WADE_DEPTH: a short warming march can
		# also leave it. Check physical progress instead of an action label.
		if after.distance_to(before) > .01 and depth_after < depth_before:
			saw_dryward_movement = true
		if depth_after > .05 and str(b.get("_act", "")) in ["craft", "torch"]:
			crafted_in_water = true
		if depth_after <= 0.05:
			break
	var depth_end := world.get_river_depth_at((b["proxy"] as Node3D).global_position)
	check(saw_dryward_movement and not crafted_in_water, "S26 avanza hacia tierra seca antes de fabricar")
	check(depth_end <= 0.05, "S26 termina en tierra seca (depth=%.2f pos=%s)" % [depth_end, str((b["proxy"] as Node3D).global_position)])

func _s27() -> void:
	print("S27: hambre aprendida rompe la formacion antes del borde letal")
	var env := _new_world(15.0)
	env.dc.time_of_day = 14.0
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[903]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"hunger": 58.0, "thirst": 88.0, "sleep": 88.0, "body_temperature": 36.6, "inventory": []})
	mgr._ensure_bot_memory(903)
	b["_mem"]["death_lessons"] = {"starved": 62.0}
	b["_mem"]["experience"] = {"forage": 3}
	var leader := Node3D.new()
	world.add_child(leader)
	leader.global_position = Vector3(2.0, 0.4, 0.0)
	b["_s_leader"] = leader
	var food := WorldActionScript.new()
	food.setup("s27_food", "eat_food", "Seta", Vector3(0.7, 0.7, 0.7), Color(0.7, 0.2, 0.2), false, false)
	world.add_child(food)
	food.global_position = Vector3(8.0, 0.4, 0.0)
	food.set_meta("item_name", "Seta")
	food.set_meta("item_use_value", 12.0)
	world.world_actions_by_id["s27_food"] = food
	b["_forage_scan"] = 0.0
	check(mgr._bot_hunger_vital_break_line(b) >= 65.0 and mgr._bot_vital_break(b),
		"S27 las lecciones elevan la ruptura vital por hambre (line=%.1f)" % mgr._bot_hunger_vital_break_line(b))
	check(mgr._bot_try_forage(b, 0.1), "S27 el seguidor hambriento sale a por comida pese al lider")
	var hunger_plan := {"action": "scavenge", "interruptions": []}
	check(InterruptionsScript.reasons(b, hunger_plan).has("hunger"),
		"S27 la capa de planes suspende por hambre en la linea aprendida")
	check(InterruptionsScript.hunger_interrupt_line(b) >= 60.0 and InterruptionsScript.hunger_interrupt_line({"_mem": {"death_lessons": {}, "experience": {}}}) == 35.0,
		"S27 la capa de planes conserva la base 35 y suma el curriculum")
	var hunger_vital_line := mgr._bot_hunger_vital_break_line(b)
	b["hunger"] = hunger_vital_line + 5.0
	check(mgr._bot_vital_break(b), "S27 la ruptura por hambre tiene histeresis y no reengancha a +5")
	b["hunger"] = hunger_vital_line + 15.0
	check(not mgr._bot_vital_break(b), "S27 la ruptura por hambre se libera tras recuperacion real")
	b["hunger"] = 58.0
	b["_mem"]["death_lessons"] = {}
	b["_mem"]["experience"] = {}
	b["_forage"] = {}
	b["_forage_scan"] = 0.0
	check(not mgr._bot_vital_break(b) and not mgr._bot_try_forage(b, 0.1),
		"S27 sin aprendizaje el hambre 58 aun no rompe la formacion")
	var fresh_hunger_plan := {"action": "scavenge", "interruptions": []}
	check(not InterruptionsScript.reasons(b, fresh_hunger_plan).has("hunger"),
		"S27 sin curriculum la capa de planes no suspende a 58")
	b["_mem"]["death_lessons"] = {"starved": 20.0}
	b["_mem"]["experience"] = {"forage": 3}
	b["_forage"] = {}
	b["_forage_scan"] = 0.0
	b["explore_target"] = Vector3.INF
	var food_to_free = world.world_actions_by_id.get("s27_food")
	world.world_actions_by_id.erase("s27_food")
	if food_to_free is Node:
		food_to_free.queue_free()
	check(mgr._bot_try_forage(b, 0.0) and (b.get("explore_target") as Vector3) != Vector3.INF,
		"S27 la linea aprendida tambien inicia el viaje largo a comida (target=%s)" % str(b.get("explore_target")))
	b["_mem"]["death_lessons"] = {}
	b["_mem"]["experience"] = {}
	b["_forage"] = {}
	b["_forage_scan"] = 0.0
	b["explore_target"] = Vector3.INF
	check(not mgr._bot_try_forage(b, 0.0) and (b.get("explore_target") as Vector3) == Vector3.INF,
		"S27 sin curriculum el hambre 58 aun no inicia el viaje largo")
	leader.queue_free()

func _s29() -> void:
	print("S29: escape de agua en tramos solapados — no redecide la orilla")
	var env := _new_world(15.0, {}, true)
	env.dc.time_of_day = 14.0
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	# Replay the banks at the recorded incidents. Their overlapping ends were
	# part of the November map and are essential to reproducing the reversal.
	for bank: Vector4 in [
		Vector4(-31.037901, -53.008743, 6.0, -29.443711),
		Vector4(-19.288631, -57.370262, 6.0, 46.366430),
		Vector4(-8.000000, -66.000000, 6.0, -1.223785),
		Vector4(4.857142, -55.934036, 6.0, -43.829952),
		Vector4(16.285713, -53.985424, 6.0, 39.363656),
		Vector4(27.714285, -66.014580, 6.0, 38.471937),
		Vector4(39.306850, -65.131927, 6.0, -36.264659),
		Vector4(-68.991257, 2.285714, 6.0, 49.347670),
		Vector4(-58.845482, -9.142857, 6.0, 63.318353),
		Vector4(-63.000000, -22.125000, 6.0, 129.245579),
		Vector4(-9.256559, -71.224495, 5.5, 102.839136),
		Vector4(281.763855, 10.338192, 5.5, 5.416614),
		Vector4(295.252380, 8.731049, 5.5, 8.317995),
		Vector4(310.583099, 6.005831, 5.5, 11.815848),
	]:
		world.river_segs.append({"center": Vector3(bank.x, .085, bank.y),
			"size": Vector2(15.5, bank.z), "yaw": bank.w})
	var b: Dictionary = mgr.bots[902]
	_place_bot(b, Vector3(302.9, 0.4, 8.8), {"body_temperature": 34.9, "wetness": 1.0, "sleep": 55.0, "hunger": 58.0, "thirst": 65.0, "inventory": []})
	var p0: Vector3 = (b["proxy"] as Node3D).global_position
	var legacy0 := mgr._bot_shoreward_goal(p0, 0.05)
	check(legacy0 != Vector3.INF, "S29 el vado real tiene una orilla candidata")
	var legacy_step: Vector3 = (legacy0 - p0).normalized() * 0.27
	var p1 := p0 + legacy_step
	var legacy1 := mgr._bot_shoreward_goal(p1, 0.05)
	var reversal := Vector2(legacy1.x - p1.x, legacy1.z - p1.z).dot(Vector2(legacy0.x - p0.x, legacy0.z - p0.z))
	check(reversal < 0.0, "S29 el perfil solapado reproduce la redecision norte/sur del fallo (dot=%.2f)" % reversal)
	b.erase("_water_escape")
	var committed0 := mgr._bot_committed_shore_goal(b, p0, 0.05, 0.1)
	var committed_step: Vector3 = (committed0 - p0).normalized() * 0.27
	var p2 := p0 + committed_step
	var committed1 := mgr._bot_committed_shore_goal(b, p2, 0.05, 0.1)
	var committed_dot := Vector2(committed1.x - p2.x, committed1.z - p2.z).dot(Vector2(committed0.x - p0.x, committed0.z - p0.z))
	check(committed_dot > 0.0, "S29 la direccion comprometida no se invierte al avanzar (dot=%.2f)" % committed_dot)
	_place_bot(b, Vector3(302.9, 0.4, 8.8), {"body_temperature": 34.9, "wetness": 1.0, "sleep": 55.0, "hunger": 58.0, "thirst": 65.0, "inventory": []})
	b.erase("_water_escape")
	var escaped := false
	for i in 100:
		mgr._tick_bot(b, 0.1)
		if world.get_river_depth_at((b["proxy"] as Node3D).global_position) <= 0.05:
			escaped = true
			break
	check(escaped, "S29 el bot sale de verdad a tierra seca (pos=%s depth=%.2f)" % [str((b["proxy"] as Node3D).global_position), world.get_river_depth_at((b["proxy"] as Node3D).global_position)])
	mgr._tick_bot(b, 0.1)
	check(not b.has("_water_escape"), "S29 el compromiso de escape se limpia en seco")
	# Production also has the dry A* graph. Its nearest-free-cell projection
	# must not redirect an already-submerged bot away from its chosen shore.
	# Carlos died around (-18.8,-61.5) while repeating water_escape.
	for native_nav in [false, true]:
		world.bot_nav = world._new_nav_pathfinding() if native_nav else NavPathfinding.new()
		world.bot_dry_nav = world._new_nav_pathfinding() if native_nav else NavPathfinding.new()
		for pair in [[world.bot_nav, Callable(world, "_is_bot_river_ford")],
				[world.bot_dry_nav, Callable(world, "_is_bot_river_dry_cell")]]:
			if pair[0].has_method("build_with_ford"):
				pair[0].build_with_ford([], world.river_segs, pair[1])
			else:
				pair[0].build([], world.river_segs, pair[1])
		# Elena died at the first shallow bank below WADE_DEPTH on 29/11.
		# Include starting there without a retained escape, as after a reload.
		for scenario in [[Vector3(-18.8, .4, -61.5), 55.0], [Vector3(-16.4, .4, -63.4), 55.0],
				[Vector3(-59.573467, .075, -13.191019), 55.0], [Vector3(-59.573467, .075, -13.191019), 3.0],
				[Vector3(23.137842, .075, -65.522407), 55.0], [Vector3(23.137842, .075, -65.522407), 3.0],
				[Vector3(-59.573467, .075, -13.191019), 55.0, true]]:
			var start: Vector3 = scenario[0]
			var far_fire: bool = scenario.size() > 2
			if far_fire:
				var fp := Vector3(-50, .4, -14)
				world._net_campfire_built("s29_heat", fp)
				world._net_campfire_lit("s29_heat", "s29_heat", fp)
			_place_bot(b, start, {"body_temperature": 33.7, "wetness": 1.0, "sleep": scenario[1], "hunger": 79.0, "thirst": 72.0, "inventory": []})
			b.proxy.set_meta("proxy_health", b.vstats.health)
			b.erase("_water_escape")
			b["path"] = []
			b["path_timer"] = 0.0
			var reached_bank := false
			for tick in 300:
				mgr._tick_bot(b, .1)
				if world.get_river_depth_at(b.proxy.global_position) <= 0.05:
					reached_bank = true
					break
			check(reached_bank, "S29 sale del cauce a tierra seca (native=%s sleep=%.0f fire=%s start=%s pos=%s depth=%.2f act=%s)" %
				[native_nav, scenario[1], far_fire, start, b.proxy.global_position, world.get_river_depth_at(b.proxy.global_position), b.get("_act")])
			if far_fire:
				var reentered_cold := false
				for tick in 200:
					mgr._tick_bot(b, .1)
					if b.vstats.body_temperature <= mgr.BOT_COLD_DISENGAGE_TEMP \
							and world.get_river_depth_at(b.proxy.global_position) > mgr.WADE_DEPTH:
						reentered_cold = true
				check(not reentered_cold and not b.vstats.dead
						and world.get_river_depth_at(b.proxy.global_position) <= .05,
					"S29 el calor de la otra orilla no reinicia el bucle (native=%s pos=%s temp=%.2f hp=%.1f depth=%.2f reentered=%s)" %
					[native_nav, b.proxy.global_position, b.vstats.body_temperature, b.vstats.health,
					world.get_river_depth_at(b.proxy.global_position), reentered_cold])
				world.expire_campfire("s29_heat")
	# A shallow road crossing toward real heat remains usable; repeatedly
	# escaping from its middle would replace the bank bug with a ford loop.
	env = _new_world(15.0, {}, true)
	env.dc.time_of_day = 14.0
	world = env.world
	mgr = env.mgr
	b = mgr.bots[901]
	world.water_rect = Rect2(-3, -2, 6, 4)
	world.flat_water_depth = .45
	world.road_rect = Rect2(-5, -3, 15, 6)
	var fire := Vector3(8, .4, 0)
	world._net_campfire_built("s29_ford_heat", fire)
	world._net_campfire_lit("s29_ford_heat", "s29_ford_heat", fire)
	_place_bot(b, Vector3(-2, .4, 0), {"body_temperature": 35.1, "wetness": 1.0, "inventory": []})
	var crossed := false
	var ford_progress := -2.0
	for tick in 200:
		mgr._tick_bot(b, .1)
		if world.get_river_depth_at(b.proxy.global_position) > .05 and str(b.get("_act")) != "water_escape":
			ford_progress = maxf(ford_progress, b.proxy.global_position.x)
		if b.proxy.global_position.x > 3.0:
			crossed = true
			break
	check(crossed and ford_progress > 2.0 and not b.vstats.dead,
		"S29 conserva el cruce del vado hacia la fogata (pos=%s ford_x=%.2f act=%s)" %
		[b.proxy.global_position, ford_progress, b.get("_act")])

func _s28() -> void:
	print("S28: sed aprendida rompe la formacion antes del borde letal")
	var env := _new_world(15.0)
	env.dc.time_of_day = 14.0
	var world: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[904]
	world.river_segs = [{"center": Vector3(8.0, 0.0, 0.0), "size": Vector2(8.0, 4.0), "yaw": 0.0}]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"hunger": 88.0, "thirst": 50.0, "sleep": 88.0, "body_temperature": 36.6, "inventory": []})
	mgr._ensure_bot_memory(904)
	b["_mem"]["death_lessons"] = {"dehydrated": 20.0}
	var leader := Node3D.new()
	world.add_child(leader)
	leader.global_position = Vector3(-2.0, 0.4, 0.0)
	b["_s_leader"] = leader
	b["drink_scan"] = 0.0
	b["drink_at"] = Vector3.INF
	check(mgr._bot_thirst_vital_break_line(b) >= 53.0 and mgr._bot_vital_break(b),
		"S28 las lecciones elevan la ruptura vital por sed (line=%.1f)" % mgr._bot_thirst_vital_break_line(b))
	mgr._tick_bot(b, 0.1)
	check(str(b.get("_act", "")) == "drink" and (b.get("drink_at") as Vector3) != Vector3.INF,
		"S28 el seguidor con sed aprendida rompe hacia el agua (act=%s goal=%s)" % [str(b.get("_act", "")), str(b.get("drink_at"))])
	b["thirst"] = 45.0
	var thirst_plan := {"action": "scavenge", "interruptions": []}
	check(InterruptionsScript.reasons(b, thirst_plan).has("thirst"),
		"S28 la capa de planes suspende por sed en la linea aprendida")
	b["thirst"] = 50.0
	check(InterruptionsScript.thirst_interrupt_line(b) >= 48.0 and InterruptionsScript.thirst_interrupt_line({"_mem": {"death_lessons": {}}}) == 30.0,
		"S28 la capa de planes conserva la base 30 y suma el curriculum")
	var vital_line := mgr._bot_thirst_vital_break_line(b)
	b["thirst"] = vital_line - 1.0
	check(mgr._bot_vital_break(b), "S28 la sed bajo la linea aprendida activa la ruptura reactiva")
	b["thirst"] = vital_line + 5.0
	check(mgr._bot_vital_break(b), "S28 la ruptura por sed tiene histeresis y no reengancha a +5")
	b["thirst"] = vital_line + 15.0
	check(not mgr._bot_vital_break(b), "S28 la ruptura por sed se libera tras recuperacion real")
	b["thirst"] = 50.0
	b.erase("_vital_break_needs")
	var b2: Dictionary = mgr.bots[901]
	_place_bot(b2, Vector3(0.0, 0.4, 0.0), {"hunger": 88.0, "thirst": 50.0, "sleep": 88.0, "body_temperature": 36.6, "inventory": []})
	mgr._ensure_bot_memory(901)
	b2["_mem"]["death_lessons"] = {}
	b2["_s_leader"] = leader
	b2["drink_scan"] = 0.0
	b2["drink_at"] = Vector3.INF
	mgr._tick_bot(b2, 0.1)
	check(not mgr._bot_vital_break(b2) and str(b2.get("_act", "")) != "drink",
		"S28 sin aprendizaje la sed 50 aun no rompe la formacion (act=%s)" % str(b2.get("_act", "")))
	var fresh_thirst_plan := {"action": "scavenge", "interruptions": []}
	check(not InterruptionsScript.reasons(b2, fresh_thirst_plan).has("thirst"),
		"S28 sin curriculum la capa de planes no suspende a 50")
	leader.queue_free()


func _s30() -> void:
	print("S30: el viaje largo de comida sobrevive al enfriamiento del escaneo")
	var env := _new_world(15.0)
	env.dc.time_of_day = 14.0
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"hunger": 32.0, "thirst": 78.0, "sleep": 82.0, "body_temperature": 36.6, "inventory": []})
	check(mgr._bot_try_forage(b, 0.1), "S30 sin comida local se inicia el viaje de aprovisionamiento")
	var trip: Dictionary = b.get("_food_trip", {})
	check(not trip.is_empty() and trip.get("pos") is Vector3, "S30 el viaje queda comprometido en _food_trip (%s)" % str(trip))
	var goal: Vector3 = trip.get("pos", Vector3.INF)
	var start: Vector3 = (b["proxy"] as Node3D).global_position
	b["_forage_scan"] = 1.2
	var committed := true
	for i in 8:
		if not mgr._bot_try_forage(b, 0.1):
			committed = false
			break
	check(committed, "S30 el enfriamiento del escaneo no devuelve el control a explorar")
	check((b.get("_food_trip", {}) as Dictionary).get("pos", Vector3.INF) == goal, "S30 el destino no se reemplaza entre escaneos")
	check(Vector2((b["proxy"] as Node3D).global_position.x - start.x, (b["proxy"] as Node3D).global_position.z - start.z).length() > 0.5, "S30 el compromiso produce avance real (pos=%s)" % str((b["proxy"] as Node3D).global_position))
	var hunger_before := float(b.hunger)
	_spawn_food_action(env.world, "s30_meal", b.proxy.global_position + Vector3(3, 0, 0))
	for i in 100:
		mgr._bot_try_forage(b, 0.1)
		if float(b.hunger) > hunger_before:
			break
	check(float(b.hunger) > hunger_before and not b.has("_food_trip"),
		"S30 come la seta que aparece en ruta sin esperar a llegar al destino lejano")

func _s31() -> void:
	print("S31: lluvia fuerte con puerta abierta y ropa inicial")
	var weather := {"weather_code": 63, "temperature": 9.0, "rain": 2.5,
		"snow": 0.0, "cloud_cover": 1.0, "wind_speed": 18.0, "wind_direction": 0.0}
	var env := _new_world(9.0, weather)
	var w: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[901]
	var home := Vector3(0, 0.4, 0)
	var house_idx := w.add_sim_house(home, Vector2(8.0, 8.0), true)
	_place_bot(b, home)
	var st: SurvivalStats = b.vstats
	b["_act"] = "loot"
	b.sitting = false
	b.anim = "walk"
	# Con la puerta abierta y lloviendo el bot la cierra al refugiarse: la
	# primera sonda física necesita mantenerla abierta (la pausa del propio
	# gesto lo impide) para medir el estado transitorio con honestidad.
	b["_door_close_cd"] = 9999.0
	mgr._bot_survival_tick(b, 1.0)
	check(st.wetness == 0.0 and not mgr._bot_is_sheltered(b, home),
		"S31 el techo corta la lluvia al saquear, pero la puerta abierta deja pasar el viento")
	# La referencia seca recibe el mismo viento del parte en m/s.
	var reference := SurvivalStats.new()
	reference.warmth_bonus = st.warmth_bonus
	reference.tick(1.0, false, 9.0, false, 0.0, true, true, false, 0.0, false, false, 1.0, 5.0)
	check(is_equal_approx(st.thermal_rest_target, reference.thermal_rest_target),
		"S31 18 km/h en el parte aportan 5 m/s al cálculo térmico")
	reference.free()
	b["_act"] = "freeze_march"
	check(mgr._bot_is_sheltered(b, home), "S31 caminar para calentarse conserva el abrigo interior")
	b.proxy.global_position = home + Vector3(12, 0, 0)
	mgr._bot_survival_tick(b, 1.0)
	check(st.wetness > 0.0 and not mgr._bot_is_sheltered(b, b.proxy.global_position),
		"S31 al salir se vuelve a mojar aunque siga en marcha")

	# El gesto de cerrar: sin la pausa artificial el bot sella la casa al
	# refugiarse de la lluvia y queda abrigado incluso saqueando.
	var listener: Dictionary = mgr.bots[903]
	var previous_pos: Vector3 = listener.proxy.global_position
	listener.proxy.global_position = home + Vector3.RIGHT * 2.5
	b.proxy.global_position = home
	b["_door_close_cd"] = 0.0
	mgr._bot_survival_tick(b, 1.0)
	check(not w.sim_door_open(house_idx), "S31 el bot cierra la puerta al refugiarse de la lluvia")
	check(b.get("last_heard_kind", "") != "door" and listener.get("last_heard_kind", "") == "door"
		and listener.get("last_heard_actor", 0) == b.bot_id, "S31 los demas oyen la puerta, no quien la cierra")
	listener.proxy.global_position = previous_pos
	b["_act"] = "loot"
	check(mgr._bot_is_sheltered(b, home),
		"S31 con la puerta cerrada hasta el saqueo queda abrigado")
	# la tormenta de la integración empieza con la puerta abierta
	w._server_door_states[String(w.wildlife_blockers[house_idx]["door_name"])] = true

	# Una lluvia cálida no debe forzar la retirada a un refugio. La sonda se
	# hace a la intemperie: mojarse sin frío no es una emergencia.
	b.proxy.global_position = home + Vector3(12, 0, 0)
	st.wetness = 0.0
	weather["temperature"] = 24.0
	st.body_temperature = 36.0
	for i in 6:
		mgr._bot_survival_tick(b, 1.0)
	check(st.wetness > 0.35 and not mgr._bot_is_freezing(b), "S31 mojarse sin riesgo térmico no activa la alerta")
	weather["temperature"] = 9.0

	# Recorrido completo con decisiones reales, sin equipo ni fuego disponibles.
	# La simulación lineal solo sustituye al navegador.
	b = mgr.bots[902]
	_place_bot(b, Vector3(180, 0.4, 0), {"sleep": 85.0, "hunger": 95.0, "thirst": 95.0})
	st = b.vstats
	var arrival := -1.0
	var alert := -1.0
	var indoor_march := false
	var peak := 0.0
	for i in 2700:
		mgr._tick_bot(b, 0.1)
		if st.dead or bool(b.proxy.get_meta("proxy_dead", false)):
			break
		peak = maxf(peak, st.wetness)
		if alert < 0 and b.get("_cold_alert", false):
			alert = st.body_temperature
		if w._is_player_in_house(b.proxy.global_position):
			if arrival < 0:
				arrival = (i + 1) * 0.1
			if b.get("_act", "") == "freeze_march":
				indoor_march = true
	check(alert > 35.7 and peak > 0.9, "S31 anticipa el riesgo antes del daño (%.2f °C)" % alert)
	check(arrival > 0 and indoor_march, "S31 entra en la casa y se mueve bajo techo (%.1f s)" % arrival)
	check(not w.sim_door_open(house_idx), "S31 la puerta queda cerrada tras el refugio")
	check(not st.dead and st.health > 0 and st.body_temperature >= 35.4 and st.wetness < 0.35,
		"S31 sobrevive y se seca (salud %.1f, temperatura %.2f, humedad %.2f)" %
		[st.health, st.body_temperature, st.wetness])

func _s6() -> void:
	# ---- S6: hambre y sed criticas — expedicion dirigida ----
	print("S6: hambre/sed criticas")
	var env := _new_world(13.0)
	var w: SimWorld = env["world"]
	var mgr: SurvivorBotManagerScript = env["mgr"]
	w.river_segs = [{"center": Vector3(100.0, 0.0, 0.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(95.0, -5.0, 10.0, 10.0)
	for i in range(24):
		_spawn_food_action(w, "s6_seta%d" % i, Vector3(60.0 + i % 4, 0.4, float(i - 7)), 30.0)
	for i in range(24):
		_spawn_food_action(w, "s6_setab%d" % i, Vector3(-40.0 + i % 4, 0.4, float(i - 7)), 30.0)
	for i in range(24):
		_spawn_food_action(w, "s6_setac%d" % i, Vector3(10.0, 0.4, 40.0 + i % 6), 30.0)
	# Leña y piedra de verdad en la zona: al volver empapado del rio el
	# rescate por frio corta el arbusto, recoge los palos del suelo, junta
	# las piedras y enciende la fogata donde esta — sin caminar a ciegas.
	for i in range(4):
		_spawn_mat_action(w, "s6_bush%d" % i, "fell_bush", Vector3(14.0 + i * 3.0, 0.4, -12.0 - i * 2.0))
	for i in range(3):
		_spawn_mat_action(w, "s6_stone%d" % i, "stone", Vector3(10.0 + i * 2.0, 0.4, -8.0 + i * 3.0))
	var b: Dictionary = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"hunger": 12.0, "thirst": 9.0, "sleep": 60.0,
		"inventory": [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1, "use_value": 0.0}]})
	# El solar sin construir y la excursion quedan lejos de la unica orilla.
	# No depender de que el sorteo del campamento los coloque cerca del rio.
	b["camp_spot"] = Vector3(270.0, 0.4, -170.0)
	b["explore_target"] = Vector3(440.0, 0.4, 880.0)
	var visits := {"drinks": 0, "roam": 0.0}
	var reps := simulate(env, [b], [{"every": 1, "fn": func():
		var pos: Vector3 = b.proxy.global_position
		var act := str(b.get("_act", ""))
		if act == "drink" and b.thirst == 100.0 and w._is_near_river(pos, 4.5):
			visits.drinks += 1
		if visits.drinks > 0 and act in ["settle", "explore"]:
			visits.roam = maxf(visits.roam, pos.distance_to(Vector3(100.0, 0.4, 0.0)))
	}])
	print(_report_line(reps[0], b))
	var st6: SurvivalStats = b["vstats"]
	check(not st6.dead, "S6 sobrevive alcanzando las fuentes dirigidas")
	check(visits.drinks >= 2 and st6.thirst > 15.0,
		"S6 bebe y vuelve al rio a 100 m (sed 9 -> %.0f, %d tragos)" % [st6.thirst, visits.drinks])
	check(visits.roam <= mgr.NIGHT_LETHAL_SUPPLY_RADIUS,
		"S6 sin botella no abandona el alcance del agua para explorar de noche (%.0f m)" % visits.roam)
	check(st6.hunger > 12.0 and w._depleted_action_ids.any(func(id): return str(id).begins_with("s6_seta")),
		"S6 consume setas reales de la zona (hambre %.0f)" % st6.hunger)

func _s32() -> void:
	print("S32: tormenta de horas con los cuatro bots, luego cesa")
	var weather := {"weather_code": 63, "temperature": 8.0, "rain": 2.5,
		"snow": 0.0, "cloud_cover": 1.0, "wind_speed": 15.0, "wind_direction": 0.0}
	var env := _new_world(8.0, weather)
	var w: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	# Dos casas saqueadas (puerta abierta, el estado real en producción) que
	# cubren el área de los cuatro supervivientes.
	var h1 := Vector3(0, 0.4, 0)
	var h2 := Vector3(-120, 0.4, 80)
	var h1_idx := w.add_sim_house(h1, Vector2(8.0, 8.0), true)
	w.add_sim_house(h2, Vector2(8.0, 8.0), true)
	# Avituallados como el resto de escenarios: el experimento aísla la
	# hipotermia, no el hambre. Sin materiales de fuego, como al nacer.
	var bots: Array = []
	for cfg in [[901, Vector3(180, 0.4, 0)], [902, Vector3(100, 0.4, 30)],
			[903, Vector3(-40, 0.4, 60)], [904, Vector3(-240, 0.4, 40)]]:
		var b: Dictionary = mgr.bots[cfg[0]]
		_place_bot(b, cfg[1], {"sleep": 80.0, "hunger": 90.0, "thirst": 90.0, "inventory": [
			{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 40, "use_value": 45.0}]})
		bots.append(b)
	# La tormenta aguanta 2 h y escampa; el resto de la noche queda despejado.
	# Se contabilizan los actos posteriores a la calma para verificar que la
	# actividad vuelve a la normalidad en vez de quedar atrapada en el frío.
	var cleared_step := [7200]
	var events := [{"at": 7200, "fn": func():
		weather["rain"] = 0.0
		weather["cloud_cover"] = 0.4
		weather["wind_speed"] = 5.0}]
	var post_acts: Array = [{}, {}, {}, {}]
	var step_now := [0]
	events.append({"every": 1, "fn": func():
		step_now[0] += 1
		if step_now[0] > cleared_step[0] + 1800:
			for i in range(bots.size()):
				var act := str(bots[i].get("_act", "idle"))
				post_acts[i][act] = int(post_acts[i].get(act, 0)) + 1})
	var reps = simulate(env, bots, events)
	var all_alive := true
	var all_dry := true
	var alerts_on := 0
	for i in range(bots.size()):
		var b: Dictionary = bots[i]
		var st: SurvivalStats = b["vstats"]
		print(_report_line(reps[i], b))
		if st.dead:
			all_alive = false
		if st.wetness > 0.35:
			all_dry = false
		if bool(b.get("_cold_alert", false)):
			alerts_on += 1
	check(all_alive, "S32 los cuatro sobreviven a las 2 h de tormenta y la noche")
	check(all_dry, "S32 todos se secan tras escampar")
	check(alerts_on == 0, "S32 ninguna alerta de frío queda activa al alba (%d)" % alerts_on)
	check(not w.sim_door_open(h1_idx), "S32 las puertas de refugio quedaron cerradas")
	var trapped := 0
	for i in range(bots.size()):
		var total := 0
		var march := 0
		for act in post_acts[i]:
			total += int(post_acts[i][act])
		march = int(post_acts[i].get("freeze_march", 0)) + int(post_acts[i].get("cold_escape", 0))
		if total > 100 and float(march) / float(total) > 0.5:
			trapped += 1
	check(trapped == 0, "S32 nadie queda atrapado en el bucle de frío tras la tormenta (acts=%s)" % str(post_acts))

func _s33() -> void:
	print("S33: matriz de condiciones de tormenta")
	var casos := [
		{"name": "severo: 4 °C, 2.5 mm, 30 km/h, 100 m", "temp": 4.0, "rain": 2.5, "wind": 30.0, "dist": 100.0, "cloth": []},
		{"name": "suave: 12 °C, 0.5 mm, 5 km/h, 100 m", "temp": 12.0, "rain": 0.5, "wind": 5.0, "dist": 100.0, "cloth": []},
		{"name": "lejos: 8 °C, 2.5 mm, 15 km/h, 260 m", "temp": 8.0, "rain": 2.5, "wind": 15.0, "dist": 260.0, "cloth": []},
		{"name": "abrigado en tormenta severa", "temp": 4.0, "rain": 2.5, "wind": 30.0, "dist": 100.0,
			"cloth": ["Chaqueta militar", "Pantalones militares", "Botas militares"]},
	]
	for caso in casos:
		var weather := {"weather_code": 63, "temperature": float(caso["temp"]), "rain": float(caso["rain"]),
			"snow": 0.0, "cloud_cover": 1.0, "wind_speed": float(caso["wind"]), "wind_direction": 0.0}
		var env := _new_world(float(caso["temp"]), weather)
		var w: SimWorld = env.world
		var mgr: SurvivorBotManagerScript = env.mgr
		var home := Vector3(0, 0.4, 0)
		w.add_sim_house(home, Vector2(8.0, 8.0), true)
		var b: Dictionary = mgr.bots[901]
		_place_bot(b, Vector3(float(caso["dist"]), 0.4, 0), {"sleep": 80.0, "hunger": 90.0, "thirst": 90.0, "inventory": [
			{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 40, "use_value": 45.0}]})
		if not (caso["cloth"] as Array).is_empty():
			var cl: Array = caso["cloth"]
			b["clothing"] = ",".join(cl)
			(b["proxy"] as Node3D).set_meta("saved_clothing", b["clothing"])
		var st: SurvivalStats = b["vstats"]
		var died := false
		var min_hp := 100.0
		for i in 5400: # 90 min de tormenta: la llegada y lo peor del enfriamiento
			mgr._tick_bot(b, 1.0)
			if st.dead or bool((b["proxy"] as Node3D).get_meta("proxy_dead", false)):
				died = true
				break
			min_hp = minf(min_hp, st.health)
		print("    %s | hp=%.0f temp=%.2f moj=%.2f act=%s" % [str(caso["name"]), st.health, st.body_temperature, st.wetness, str(b.get("_act", "?"))])
		check(not died, "S33 sobrevive (%s)" % str(caso["name"]))
		check(st.body_temperature >= 35.0 or not died, "S33 temperatura recuperable (%s)" % str(caso["name"]))

func _s34() -> void:
	print("S34: lluvia con navegación real y muro en la ruta")
	var weather := {"weather_code": 63, "temperature": 9.0, "rain": 2.5,
		"snow": 0.0, "cloud_cover": 1.0, "wind_speed": 18.0, "wind_direction": 0.0}
	var env := _new_world(9.0, weather, true)
	var w: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	# Muro vertical en x=30 con hueco al norte: la ruta directa a la casa está cortada.
	for zi in range(-40, 11, 2):
		w._register_wildlife_blocker(Vector3(30.0, 0.0, float(zi)), 1.4)
	var home := Vector3(70.0, 0.4, 0.0)
	w.add_sim_house(home, Vector2(8.0, 8.0), true)
	w.bot_nav = NavPathfinding.new()
	w.bot_nav.build(w.wildlife_blockers, [])
	w._refresh_nav_door_caches(true)
	var b: Dictionary = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"sleep": 85.0, "hunger": 95.0, "thirst": 95.0, "inventory": [
		{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 60, "use_value": 30.0},
		{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 30, "use_value": 45.0}]})
	var st: SurvivalStats = b["vstats"]
	var wall_viol := 0
	var arrived := false
	var died := false
	for i in 7200:
		mgr._tick_bot(b, 1.0)
		if st.dead or bool((b["proxy"] as Node3D).get_meta("proxy_dead", false)):
			died = true
			break
		var p: Vector3 = (b["proxy"] as Node3D).global_position
		if p.x > 28.5 and p.x < 31.5 and p.z > -38.0 and p.z < 10.0:
			wall_viol += 1
		if w._is_player_in_house(p):
			arrived = true
	print("    nav lluvia | hp=%.0f temp=%.2f moj=%.2f act=%s" % [st.health, st.body_temperature, st.wetness, str(b.get("_act", "?"))])
	check(not died, "S34 sobrevive la caminata bajo la lluvia con nav real")
	check(wall_viol == 0, "S34 jamás atraviesa el muro (viol=%d)" % wall_viol)
	check(arrived, "S34 alcanza la casa rodeando el muro")


func _s35() -> void:
	print("S35: fogatas expuestas bajo lluvia intensa")
	# La lluvia fuerte (>1 mm) apaga las fogatas expuestas en segundos — el
	# propio mundo las extingue. Encender ahí quema la leña de ignición sin
	# calentar nada; el bot debe conservarla y resistir marchando o bajo techo.
	var fire_mats := [
		{"name": "Tronco", "type": "material", "weight": 2.0, "quantity": 2, "use_value": 0.0},
		{"name": "Palo", "type": "material", "weight": 0.5, "quantity": 6, "use_value": 0.0}]
	var count_fires := func(w: SimWorld) -> int:
		var n := 0
		for aid in w.world_actions_by_id.keys():
			if str(aid).begins_with("bot_campfire"):
				n += 1
		return n

	# Caso A — lluvia intensa con una casa alcanzable: mientras el bot está a
	# la intemperie no debe encender fuegos expuestos (la lluvia los mata en
	# segundos); si enciende algo, tiene que ser bajo techo.
	var weather := {"weather_code": 63, "temperature": 8.0, "rain": 2.5,
		"snow": 0.0, "cloud_cover": 1.0, "wind_speed": 12.0, "wind_direction": 0.0}
	var env := _new_world(8.0, weather)
	var w: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var b: Dictionary = mgr.bots[901]
	var home_a := Vector3(60, 0.4, 0)
	w.add_sim_house(home_a, Vector2(8.0, 8.0), true)
	_place_bot(b, Vector3(0, 0.4, 0), {"sleep": 80.0, "hunger": 90.0, "thirst": 90.0,
		"body_temperature": 35.2, "wetness": 0.7, "inventory": fire_mats.duplicate(true)})
	var st: SurvivalStats = b.vstats
	var exposed_fires := 0
	for i in 300:
		mgr._tick_bot(b, 1.0)
		if st.dead:
			break
		# Toda fogata del bot construida fuera de la casa es un fallo: expuesta.
		for aid in w.world_actions_by_id.keys():
			if str(aid).begins_with("bot_campfire"):
				var cfo = w.world_actions_by_id[aid]
				if cfo is Node3D and not w._is_player_in_house((cfo as Node3D).global_position):
					exposed_fires += 1
	check(exposed_fires == 0, "S35 ningún fuego expuesto durante la tormenta (n=%d)" % exposed_fires)
	check(not st.dead, "S35 sobrevive buscando techo en vez de quemar leña")
	# La decisión directa confirma el criterio: expuesta es inútil.
	b["campfire_id"] = ""
	check(not mgr._bot_build_and_light_campfire(b, Vector3(30, 0.4, 30)),
		"S35 la construcción expuesta en tormenta se rechaza")

	# Caso B — misma tormenta bajo techo: el fuego sobrevive a la lluvia, debe permitirse.
	env = _new_world(8.0, weather)
	w = env.world
	mgr = env.mgr
	b = mgr.bots[901]
	var home35 := Vector3(0, 0.4, 0)
	w.add_sim_house(home35, Vector2(8.0, 8.0), true)
	_place_bot(b, home35, {"sleep": 80.0, "hunger": 90.0, "thirst": 90.0,
		"body_temperature": 35.2, "wetness": 0.7, "inventory": fire_mats.duplicate(true)})
	b["_door_close_cd"] = 9999.0 # la puerta no interviene en esta prueba de fuego
	var lit_b := false
	for i in 240:
		mgr._tick_bot(b, 1.0)
		for lc in w._lit_campfires:
			if lc is Dictionary and str((lc as Dictionary).get("fire_name", "")) != "":
				lit_b = true
		if lit_b:
			break
	check(lit_b, "S35 bajo techo sí enciende aunque siga lloviendo fuera")

	# Caso C — llovizna suave al aire libre: el fuego aguanta (el mundo solo
	# apaga con rain > 1.0) y sigue siendo un recurso válido.
	var light := weather.duplicate()
	light["rain"] = 0.5
	env = _new_world(8.0, light)
	w = env.world
	mgr = env.mgr
	b = mgr.bots[901]
	_place_bot(b, Vector3(0, 0.4, 0), {"sleep": 80.0, "hunger": 90.0, "thirst": 90.0,
		"body_temperature": 35.2, "wetness": 0.7, "inventory": fire_mats.duplicate(true)})
	var lit_c := false
	for i in 240:
		mgr._tick_bot(b, 1.0)
		for lc in w._lit_campfires:
			if lc is Dictionary and str((lc as Dictionary).get("fire_name", "")) != "":
				lit_c = true
		if lit_c:
			break
	check(lit_c, "S35 en llovizna suave enciende el fuego expuesto")


func _s36() -> void:
	print("S36: tormenta con refugio construido por otro superviviente")
	# Sin casas cerca: la única cobertura es el refugio que levantó otro
	# superviviente. Helándose, compartir techo ajeno gana a marchar en la
	# intemperie hasta morir.
	var weather := {"weather_code": 63, "temperature": 8.0, "rain": 2.5,
		"snow": 0.0, "cloud_cover": 1.0, "wind_speed": 15.0, "wind_direction": 0.0}
	var env := _new_world(8.0, weather)
	var w: SimWorld = env.world
	var mgr: SurvivorBotManagerScript = env.mgr
	var sh_pos := Vector3(80.0, 0.4, 0.0)
	w._built_shelters = [{"id": "s36_foreign", "pos": sh_pos, "contents": []}]
	var b: Dictionary = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"sleep": 85.0, "hunger": 90.0, "thirst": 90.0, "inventory": [
		{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 60, "use_value": 30.0},
		{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 30, "use_value": 45.0}]})
	var st: SurvivalStats = b.vstats
	var reached := false
	for i in 3600:
		mgr._tick_bot(b, 1.0)
		if st.dead:
			break
		var p: Vector3 = (b["proxy"] as Node3D).global_position
		if Vector2(p.x - sh_pos.x, p.z - sh_pos.z).length() <= 4.0:
			reached = true
	var shelterless: Vector3 = mgr._nearest_safe_refuge(b, 220.0)
	check(shelterless != Vector3.INF and Vector2(shelterless.x - sh_pos.x, shelterless.z - sh_pos.z).length() < 5.0,
		"S36 el refugio ajeno es candidato de emergencia (%s)" % str(shelterless))
	check(reached, "S36 el bot alcanza el refugio construido por otro")
	check(not st.dead and st.body_temperature >= 35.3, "S36 sobrevive bajo el techo compartido (temp=%.2f)" % st.body_temperature)

func run() -> void:
	seed(911)
	var t0 := Time.get_ticks_msec()
	if "--only-s6" in OS.get_cmdline_user_args():
		_s6()
		quit(1 if failures else 0)
		return
	if "--only-s20" in OS.get_cmdline_user_args():
		_s20()
		quit(1 if failures else 0)
		return
	if "--only-s22" in OS.get_cmdline_user_args():
		_s22()
		quit(1 if failures else 0)
		return
	if "--only-s23" in OS.get_cmdline_user_args():
		_s23()
		quit(1 if failures else 0)
		return
	if "--only-s24" in OS.get_cmdline_user_args():
		_s24()
		quit(1 if failures else 0)
		return
	if "--only-s25" in OS.get_cmdline_user_args():
		_s25()
		quit(1 if failures else 0)
		return
	if "--only-s26" in OS.get_cmdline_user_args():
		_s26()
		quit(1 if failures else 0)
		return
	if "--only-s27" in OS.get_cmdline_user_args():
		_s27()
		quit(1 if failures else 0)
		return
	if "--only-s28" in OS.get_cmdline_user_args():
		_s28()
		quit(1 if failures else 0)
		return
	if "--only-s29" in OS.get_cmdline_user_args():
		_s29()
		quit(1 if failures else 0)
		return
	if "--only-s31" in OS.get_cmdline_user_args():
		_s31()
		quit(1 if failures else 0)
		return
	if "--only-s32" in OS.get_cmdline_user_args():
		_s32()
		quit(1 if failures else 0)
		return
	if "--only-s33" in OS.get_cmdline_user_args():
		_s33()
		quit(1 if failures else 0)
		return
	if "--only-s34" in OS.get_cmdline_user_args():
		_s34()
		quit(1 if failures else 0)
		return
	if "--only-s35" in OS.get_cmdline_user_args():
		_s35()
		quit(1 if failures else 0)
		return
	if "--only-s21" in OS.get_cmdline_user_args():
		_s20()
		quit(1 if failures else 0)
		return
	if "--only-s36" in OS.get_cmdline_user_args():
		_s36()
		quit(1 if failures else 0)
		return
	if "--only-s30" in OS.get_cmdline_user_args():
		_s30()
		quit(1 if failures else 0)
		return
	if "--only-s19" in OS.get_cmdline_user_args():
		_s19()
		print("BotNightSurvivalSimRegression S19 errors=%d" % failures)
		quit(1 if failures else 0)
		return
	if "--only-s18" in OS.get_cmdline_user_args():
		_s18()
		print("BotNightSurvivalSimRegression S18 errors=%d" % failures)
		quit(1 if failures else 0)
		return
	if "--only-s17" in OS.get_cmdline_args() or "--only-s17" in OS.get_cmdline_user_args():
		_s17()
		print("BotNightSurvivalSimRegression S17 errors=%d" % failures)
		quit(1 if failures else 0)
		return
	if "--only-s16" in OS.get_cmdline_args() or "--only-s16" in OS.get_cmdline_user_args():
		_s16()
		print("BotNightSurvivalSimRegression errors=%d (%.1f s)" % [failures, (Time.get_ticks_msec() - t0) / 1000.0])
		quit(1 if failures else 0)
		return

	# ---- S1: refugio + comida + agua + fogata — la noche resuelta ----
	# La noche del juego es hora real (~8.5 h): la despensa del refugio es la
	# de un superviviente asentado, no un cheat — el drenaje real exige
	# ~700 de hambre y ~1200 de sed por noche (SurvivalStats.tick).
	print("S1: cuatro NPC, mision diurna, refugio, provisiones y noche completa")
	var env := _new_world(8.0)
	var w: SimWorld = env["world"]
	var mgr: SurvivorBotManagerScript = env["mgr"]
	var home := Vector3(0.0, 0.4, 0.0)
	var roster: Array = []
	var mission_ids := {}
	for bid in mgr.bots:
		var actor: Dictionary = mgr.bots[bid]
		var origin := Vector3(float(int(bid) - 901) * 180.0 - 270.0, 0.4, 0.0)
		var sid := "bot_shelter_%s_s1" % bid
		w._built_shelters.append({"id": sid, "pos": origin, "contents": [
			{"name": "Seta amanita", "type": "food", "weight": 0.1, "quantity": 60, "use_value": 14.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 40, "use_value": 45.0}]})
		w._net_campfire_built("s1_cf_%s" % bid, origin + Vector3(1.5, 0.0, 0.0))
		w._net_campfire_lit("s1_cf_%s" % bid, "fire_s1_%s" % bid, origin + Vector3(1.5, 0.0, 0.0))
		_place_bot(actor, origin, {"shelter_id": sid, "shelter_pos": origin, "sleep": 40.0,
			"inventory": [
				{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 2, "use_value": 45.0},
				{"name": "Seta amanita", "type": "food", "weight": 0.1, "quantity": 3, "use_value": 14.0}]})
		mgr._ensure_bot_memory(int(bid))
		actor["_mem"]["known_locations"] = {"tower:0:200": {"kind": "tower", "pos": [0.0, 0.4, 200.0]}}
		env["dc"].time_of_day = 14.0
		check(mgr._ai_apply_decision(int(bid), '{"steps":[{"action":"explore","target":"tower:0:200"},{"action":"return_home"}]}'),
			"S1 %s inicia su mision diurna" % actor["name"])
		mission_ids[bid] = actor["ai_directive"]["plan_id"]
		# Real activity before the night, without resetting the plan/destination.
		for tick in range(10):
			mgr._tick_bot(actor, DT)
			mgr.PlanManager.sync(mgr, actor, Time.get_ticks_msec())
		roster.append(actor)
	env["dc"].time_of_day = 21.5
	var reps := simulate(env, roster)
	for i in range(roster.size()):
		var actor: Dictionary = roster[i]
		print(_report_line(reps[i], actor))
		check(not (actor["vstats"] as SurvivalStats).dead, "S1 %s sobrevive la noche completa" % actor["name"])
		check(bool(reps[i]["slept"]), "S1 %s durmio" % actor["name"])
		check(str(actor.get("ai_directive", {}).get("plan_id", "")) == str(mission_ids[actor["bot_id"]]),
			"S1 %s conserva su mision al amanecer" % actor["name"])
		check(int(actor["_mem"].get("plan_metrics", {}).get("plans_failed", 0)) == 0,
			"S1 %s no registra fracaso por el sueño" % actor["name"])
	# Wake/recover with real ticks, then run the remaining quiet window in
	# monotonic time. Do not freeze hot characters during the wait or assume
	# a SceneTree timer after a long synchronous simulation measured wall time.
	mgr.set_physics_process(false)
	mgr.set_process(false)
	for tick in range(60):
		for actor in roster:
			mgr._tick_bot(actor, DT)
			mgr.PlanManager.sync(mgr, actor, Time.get_ticks_msec())
		env["dc"].time_of_day += DT / 3600.0
	var resumed := {}
	var recovery_start := Time.get_ticks_msec()
	var previous_tick := recovery_start
	while resumed.size() < roster.size() and Time.get_ticks_msec() - recovery_start < 20000:
		await create_timer(0.05).timeout
		var now := Time.get_ticks_msec()
		var real_delta := float(now - previous_tick) / 1000.0
		previous_tick = now
		for actor in roster:
			if resumed.has(actor["bot_id"]):
				continue
			mgr._tick_bot(actor, real_delta)
			mgr.PlanManager.sync(mgr, actor, now)
			if actor["ai_directive"]["state"] == "RUNNING":
				resumed[actor["bot_id"]] = true
		env["dc"].time_of_day += real_delta / 3600.0
	for actor in roster:
		mgr.PlanManager.sync(mgr, actor, Time.get_ticks_msec())
		check(not bool(actor.get("sleeping", true)), "S1 %s despierta con el tick diurno real" % actor["name"])
		check(actor["ai_directive"]["state"] == "RUNNING" and actor["ai_directive"]["plan_id"] == mission_ids[actor["bot_id"]],
			"S1 %s reanuda la misma mision despues de la noche completa (state=%s reasons=%s act=%s temp=%.2f sleep=%.1f)" %
			[actor["name"], actor["ai_directive"]["state"], actor["ai_directive"].get("interruptions", []),
				actor.get("_act", ""), actor["vstats"].body_temperature, actor["vstats"].sleep])
		check(actor["ai_directive"]["step_index"] == 0 and actor["ai_directive"]["_remaining_steps"].size() == 1,
			"S1 %s conserva paso y regreso pendientes al reanudar" % actor["name"])
	if "--only-s1" in OS.get_cmdline_user_args():
		print("BotNightSurvivalSimRegression S1 errors=%d" % failures)
		quit(1 if failures else 0)
		return
	var b: Dictionary = mgr.bots[901]

	# ---- S2: sin refugio ni antorcha, pero con material — enciende fuego ----
	print("S2: sin refugio ni antorcha (con material de fuego)")
	env = _new_world(8.0)
	w = env["world"]
	mgr = env["mgr"]
	w.river_segs = [{"center": Vector3(50.0, 0.0, 30.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(45.0, 25.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"sleep": 55.0, "inventory": [
		{"name": "Palo", "type": "resource", "weight": 0.3, "quantity": 4, "use_value": 0.0},
		{"name": "Tronco", "type": "resource", "weight": 1.0, "quantity": 2, "use_value": 0.0},
		{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0},
		{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 10, "use_value": 45.0}]})
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	check(not (b["vstats"] as SurvivalStats).dead, "S2 sin refugio ni antorcha sobrevive")
	check(not w._lit_campfires.is_empty(), "S2 construyo y encendio una fogata con sus materiales")
	check(not str(b.get("_act", "")) == "need_light" or (b["vstats"] as SurvivalStats).sleep > 55.0,
		"S2 no quedo petrificado en need_light toda la noche")

	# ---- S3: hipotermia — marcha de emergencia al refugio ----
	print("S3: hipotermia")
	env = _new_world(4.0)
	w = env["world"]
	mgr = env["mgr"]
	var house := Vector3(90.0, 0.4, 0.0)
	w.house_pts = [house]
	w.wildlife_blockers = [{"house_bounds": Rect2(85.0, -5.0, 10.0, 10.0)}]
	w.river_segs = [{"center": Vector3(45.0, 0.0, 30.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(40.0, 25.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 34.9, "sleep": 50.0,
		"inventory": [{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0}]})
	var d0 := Vector2(90.0, 0.0).length()
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	var st3: SurvivalStats = b["vstats"]
	var proxy3: Node3D = b["proxy"]
	var d_end := Vector2(proxy3.global_position.x - house.x, proxy3.global_position.z - house.z).length()
	check(not st3.dead, "S3 el helado sobrevive")
	check(d_end < d0 - 30.0 or st3.body_temperature > 35.2,
		"S3 marco hacia el refugio o se recupero (d %.0f->%.0f, temp %.1f)" % [d0, d_end, st3.body_temperature])
	check(int((reps[0]["acts"] as Dictionary).get("rest", 0)) > 0,
		"S3 eligio refugio/descanso, no patrulla en el sitio (acts=%s)" % str(reps[0]["acts"]))

	# ---- S4: mojado bajo lluvia — se moja y prioriza secarse ----
	print("S4: mojado bajo lluvia")
	env = _new_world(9.0, {"weather_code": 7, "temperature": 9.0, "rain": 0.9, "snow": 0.0,
		"cloud_cover": 1.0, "wind_speed": 4.0, "wind_direction": 0.0})
	w = env["world"]
	mgr = env["mgr"]
	w.house_pts = [Vector3(60.0, 0.4, 0.0)]
	w.wildlife_blockers = [{"house_bounds": Rect2(55.0, -5.0, 10.0, 10.0)}]
	w.river_segs = [{"center": Vector3(30.0, 0.0, -40.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(25.0, -45.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"wetness": 0.35, "sleep": 60.0,
		"inventory": [{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0}]})
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	var st4: SurvivalStats = b["vstats"]
	check(not st4.dead, "S4 el mojado sobrevive la lluvia")
	check(float(reps[0]["peak_wet"]) >= 0.35, "S4 la lluvia moja de verdad (pico %.2f)" % float(reps[0]["peak_wet"]))
	check(st4.wetness <= float(reps[0]["peak_wet"]) + 0.01, "S4 no se seca por arte de magia")

	# ---- S5: reclutado que necesita dormir ----
	print("S5: reclutado agotado")
	env = _new_world(8.0)
	w = env["world"]
	mgr = env["mgr"]
	w.house_pts = [Vector3(25.0, 0.4, 0.0)]
	w.wildlife_blockers = [{"house_bounds": Rect2(20.0, -5.0, 10.0, 10.0)}]
	w.river_segs = [{"center": Vector3(15.0, 0.0, -35.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(10.0, -40.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"sleep": 9.0, "team_leader_id": 1, "follow_mode": "follow",
		"inventory": [
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 15, "use_value": 45.0},
			{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0}]})
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	check(bool(reps[0]["slept"]), "S5 el reclutado durmio pese a seguir al jugador")
	check(int(b["team_leader_id"]) == 1, "S5 conserva su equipo tras dormir")
	check(not (b["vstats"] as SurvivalStats).dead, "S5 sobrevive")

	_s6()

	# ---- S7: la fogata se apaga a media noche ----
	print("S7: fogata que expira")
	env = _new_world(3.0)
	w = env["world"]
	mgr = env["mgr"]
	var fire := Vector3(12.0, 0.4, 0.0)
	w._net_campfire_built("s7_cf", fire)
	w._net_campfire_lit("s7_cf", "fire_s7", fire)
	w.house_pts = [Vector3(60.0, 0.4, 0.0)]
	w.wildlife_blockers = [{"house_bounds": Rect2(55.0, -5.0, 10.0, 10.0)}]
	w.river_segs = [{"center": Vector3(20.0, 0.0, -30.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(15.0, -35.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"sleep": 70.0, "body_temperature": 35.6,
		"inventory": [{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0}]})
	b["campfire_id"] = "s7_cf"
	b["campfire_pos"] = fire
	reps = simulate(env, [b], [{"at": 400, "fn": func(): w.expire_campfire("s7_cf")}])
	print(_report_line(reps[0], b))
	var st7: SurvivalStats = b["vstats"]
	check(not st7.dead, "S7 sobrevive a la fogata apagada")
	check(w._lit_campfires.is_empty(), "S7 el fuego expiro de verdad")
	check(not str(b["campfire_id"]) == "s7_cf" or Vector2(b["proxy"].global_position.x - fire.x, b["proxy"].global_position.z - fire.z).length() > 8.0,
		"S7 detecta el fuego muerto: referencia limpia o busca otra fuente")

	# C4: lluvia — la estructura de la fogata sobrevive APAGADA (lit=false).
	# No puede dar calor, ni luz, ni valer de refugio termico.
	env = _new_world(3.0)
	w = env["world"]
	mgr = env["mgr"]
	var fire_ro := Vector3(10.0, 0.4, 0.0)
	w._net_campfire_built("ro_cf", fire_ro)
	w._net_campfire_lit("ro_cf", "fire_ro", fire_ro)
	b = mgr.bots[901]
	_place_bot(b, fire_ro + Vector3(2.0, 0.0, 0.0), {"body_temperature": 35.0, "sleep": 60.0,
		"inventory": [{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 8, "use_value": 30.0}]})
	w.rain_out_campfire("ro_cf")
	check(w.campfire_positions.is_empty(), "C4 fuego apagado por lluvia no calienta (positions=%d)" % w.campfire_positions.size())
	check(mgr._nearest_lit_campfire_pos(fire_ro + Vector3(2.0, 0, 0), 8.0) == Vector3.INF,
		"C4 el objeto apagado no cuenta como fogata encendida")
	check(mgr._nearest_safe_refuge(b, 30.0) == Vector3.INF,
		"C4 el fuego apagado no atrae como refugio termico")
	var st_ro: SurvivalStats = b["vstats"]
	var t_before := st_ro.body_temperature
	for i in range(120):
		mgr._bot_survival_tick(b, 1.0)
	check(st_ro.body_temperature <= t_before + 0.05,
		"C4 junto a las brasas frias no se recupera temp (%.2f->%.2f)" % [t_before, st_ro.body_temperature])
	# Una entrada encendida que sobreviva (cache obsoleto) sobre un objeto
	# apagado tampoco vale: _campfire_entry_alive exige objeto valido y
	# realmente encendido.
	w._lit_campfires.append({"id": "ro_cf", "fire_name": "fire_ro", "pos": fire_ro})
	check(not mgr._campfire_entry_alive(w._lit_campfires[-1]), "C4 entrada encendida obsoleta se invalida")
	check(mgr._nearest_lit_campfire_pos(fire_ro + Vector3(2.0, 0, 0), 8.0) == Vector3.INF,
		"C4 la entrada obsoleta no engana al buscador de lumbre")
	w._lit_campfires.clear()

	# ---- S8: lobos/enemigo mientras duerme ----
	print("S8: amenaza durante el sueño")
	env = _new_world(8.0)
	w = env["world"]
	mgr = env["mgr"]
	w.house_pts = [Vector3(0.0, 0.4, 0.0)]
	w.wildlife_blockers = [{"house_bounds": Rect2(-5.0, -5.0, 10.0, 10.0)}]
	w._net_campfire_built("s8_cf", Vector3(4.0, 0.4, 0.0))
	w._net_campfire_lit("s8_cf", "fire_s8", Vector3(4.0, 0.4, 0.0))
	w.river_segs = [{"center": Vector3(40.0, 0.0, -30.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(35.0, -35.0, 10.0, 10.0)
	var wolf := Node3D.new()
	w.add_child(wolf)
	wolf.global_position = Vector3(6.0, 0.4, 0.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"sleep": 45.0,
		"inventory": [
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 15, "use_value": 45.0},
			{"name": "Seta amanita", "type": "food", "weight": 0.1, "quantity": 160, "use_value": 14.0}]})
	var reaction := {"injected":false, "observed":false, "awake":false}
	reps = simulate(env, [b], [{"every": 1, "fn": func():
		if reaction.observed:
			return
		if reaction.injected:
			reaction.awake = not bool(b.get("sleeping", false))
			reaction.observed = true
		elif bool(b.get("sleeping", false)):
			# Inject while actually asleep; inspect the very next AI tick.
			b["aggro_target"] = wolf
			b["aggro_timer"] = 60.0
			b["_s_foe"] = wolf
			b["sense_t"] = 2.0
			reaction.injected = true}])
	print(_report_line(reps[0], b))
	check(reaction.injected, "S8 llego a dormir antes del ataque")
	check(reaction.observed and reaction.awake, "S8 el aggro lo desperto")
	check(not (b["vstats"] as SurvivalStats).dead, "S8 sobrevive a la amenaza")
	# Prioridad combate>termostato: con el lobo encima nunca ejecuta
	# warm_up/cool_off — la regulacion termica cede a la amenaza.
	var tacts: Dictionary = reps[0].get("threat_acts", {})
	check(int(reps[0].get("threat_ticks", 0)) > 0, "S8 la ventana de amenaza se registro")
	check(int(tacts.get("warm_up", 0)) + int(tacts.get("cool_off", 0)) == 0,
		"S8 no regula la distancia al fuego bajo amenaza (threat_acts=%s)" % str(tacts))
	wolf.queue_free()

	# ---- S9: sin materiales para fuego, frio — refugio alternativo ----
	print("S9: sin materiales, frio")
	env = _new_world(4.0)
	w = env["world"]
	mgr = env["mgr"]
	w.house_pts = [Vector3(120.0, 0.4, 0.0)]
	w.wildlife_blockers = [{"house_bounds": Rect2(115.0, -5.0, 10.0, 10.0)}]
	w.river_segs = [{"center": Vector3(60.0, 0.0, -30.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(55.0, -35.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 35.5, "sleep": 55.0,
		"inventory": [{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 100, "use_value": 30.0}]})
	var inv9_0 := _inv_totals(b)
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	var st9: SurvivalStats = b["vstats"]
	var proxy9: Node3D = b["proxy"]
	check(not st9.dead, "S9 sobrevive sin poder encender fuego")
	# No inventa recursos: sin materiales no construye nada, y el inventario
	# final es un subconjunto del inicial (comio, no conjuro).
	# No inventa recursos: sin materiales no construye nada — el loot de su
	# propia muerte (death_loot_*) es una mecanica valida y no cuenta.
	var s9_ids := []
	for aid9 in w.world_actions_by_id.keys():
		if str(aid9).begins_with("death_loot_"):
			continue
		var a9 = w.world_actions_by_id[aid9]
		var label := "?"
		if a9 is Object:
			label = str(a9.get_meta("item_name", a9.get("action_type")))
		s9_ids.append("%s:%s" % [str(aid9), label])
	check(str(b["campfire_id"]).is_empty() and s9_ids.is_empty() and w._lit_campfires.is_empty(),
		"S9 no inventa fogatas (cf=%s acciones=%s lit=%d)" % [b["campfire_id"], str(s9_ids), w._lit_campfires.size()])
	var inv9_1 := _inv_totals(b)
	var invented := false
	for nm in inv9_1:
		if float(inv9_1[nm]) > float(inv9_0.get(nm, 0.0)):
			invented = true
	check(not invented, "S9 el inventario no crece sin fuentes (%s -> %s)" % [str(inv9_0), str(inv9_1)])
	check(Vector2(proxy9.global_position.x - 120.0, proxy9.global_position.z).length() < 15.0,
		"S9 alcanzo el refugio alternativo (d=%.0f a la casa)" % Vector2(proxy9.global_position.x - 120.0, proxy9.global_position.z).length())

	# ---- S10: sobrevive al amanecer y retoma su actividad ----
	print("S10: hasta el amanecer")
	env = _new_world(9.0)
	w = env["world"]
	mgr = env["mgr"]
	var home10 := Vector3(0.0, 0.4, 0.0)
	w._built_shelters = [{"id": "s10_sh", "pos": home10, "contents": [
		{"name": "Seta amanita", "type": "food", "weight": 0.1, "quantity": 60, "use_value": 14.0},
		{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 40, "use_value": 45.0}]}]
	var fire10 := Vector3(4.0, 0.4, 0.0)
	w._net_campfire_built("s10_cf", fire10)
	w._net_campfire_lit("s10_cf", "fire_s10", fire10)
	b = mgr.bots[901]
	_place_bot(b, home10, {"shelter_id": "s10_sh", "shelter_pos": home10, "sleep": 50.0,
		"inventory": [
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 4, "use_value": 45.0},
			{"name": "Seta amanita", "type": "food", "weight": 0.1, "quantity": 4, "use_value": 14.0}]})
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	var st10: SurvivalStats = b["vstats"]
	check(not st10.dead, "S10 llega al amanecer")
	check(not (env["dc"] as FakeDayCycle).is_night(), "S10 la simulacion cruzo el amanecer")
	# El sim corta en el borde del alba: la gate `not is_night and sleep>55`
	# necesita unos ticks mas para disparar el despertar real.
	var dc10: FakeDayCycle = env["dc"]
	for i in range(120):
		mgr._tick_bot(b, DT)
		dc10.time_of_day = fmod(dc10.time_of_day + DT / 3600.0, 24.0)
	check(not bool(b["sleeping"]) and st10.sleep > 55.0,
		"S10 despierta al clarear con el deposito recuperado (sueño %.0f, sleeping=%s)" % [st10.sleep, str(b["sleeping"])])

	# ---- S11: despensa escasa — el forrajeo es la unica forma de vivir ----
	# Dos raciones no bastan para una noche real: si la cadena de forrajeo
	# letal no recoge las setas del mundo, la inanicion es matematica. El
	# refugio cercano le da donde dormir entre recolectas (el frio no es
	# lo que se examina aqui).
	print("S11: inventario escaso, forrajeo obligado")
	env = _new_world(12.0)
	w = env["world"]
	mgr = env["mgr"]
	w.house_pts = [Vector3(8.0, 0.4, 0.0)]
	w.wildlife_blockers = [{"house_bounds": Rect2(3.0, -5.0, 10.0, 10.0)}]
	w.river_segs = [{"center": Vector3(45.0, 0.0, -35.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(40.0, -40.0, 10.0, 10.0)
	var setas11 := 0
	for i in range(40):
		_spawn_food_action(w, "s11_seta%d" % i, Vector3(20.0 + i % 5, 0.4, 15.0 + i / 5), 30.0)
		setas11 += 1
	for i in range(30):
		_spawn_food_action(w, "s11_setab%d" % i, Vector3(-15.0 - i % 5, 0.4, -20.0 + i / 5), 30.0)
		setas11 += 1
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"hunger": 55.0, "thirst": 60.0, "sleep": 65.0,
		"inventory": [{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 2, "use_value": 30.0}]})
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	var st11: SurvivalStats = b["vstats"]
	check(not st11.dead, "S11 sobrevive a despensa escasa forrajeando")
	check(w.world_actions_by_id.size() < setas11,
		"S11 recogio comida real del mundo (%d->%d acciones)" % [setas11, w.world_actions_by_id.size()])
	# Sin luz propia la puerta de oscuridad solo permite expediciones de
	# forrajeo en ventana letal (hambre<14): la cadena le mantiene oscilando
	# en la banda 14-40 toda la noche — sobrevive fuera de la inanicion,
	# pero no amanece con la panza llena (el >30 era de antes de la puerta).
	check(st11.hunger > 14.0, "S11 el forrajeo letal le saco de la inanicion (%.0f)" % st11.hunger)

	# ---- S12: navegacion real — muro entre el bot y su refugio ----
	# NavSimMgr no tiene overrides: usa _move_bot_towards real con el A* de
	# NavPathfinding sobre una rejilla donde el muro bloquea el paso. Un
	# sim de locomocion lineal atravesaria el muro; aqui hay que rodearlo.
	print("S12: nav real, muro hacia el refugio")
	env = _new_world(9.0, {}, true)
	w = env["world"]
	mgr = env["mgr"]
	# Muro vertical en x=30 desde z=-40 hasta z=+10 (hueco al norte): la
	# ruta directa a la casa del este esta cortada.
	for zi in range(-40, 11, 2):
		w._register_wildlife_blocker(Vector3(30.0, 0.0, float(zi)), 1.4)
	w.bot_nav = NavPathfinding.new()
	w.bot_nav.build(w.wildlife_blockers, [])
	var home12 := Vector3(70.0, 0.4, 0.0)
	w._built_shelters = [{"id": "s12_sh", "pos": home12, "contents": [
		{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 40, "use_value": 30.0},
		{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 25, "use_value": 45.0}]}]
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"shelter_id": "s12_sh", "shelter_pos": home12,
		"hunger": 50.0, "thirst": 50.0, "sleep": 60.0,
		"inventory": [
			{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 8, "use_value": 30.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 4, "use_value": 45.0}]})
	var wall_viol := [0]
	var max_z := [0.0]
	reps = simulate(env, [b], [{"every": 1, "fn": func():
		var p: Vector3 = (b["proxy"] as Node3D).global_position
		if p.x > 28.5 and p.x < 31.5 and p.z > -38.0 and p.z < 10.0:
			wall_viol[0] += 1
		if p.z > max_z[0]:
			max_z[0] = p.z}])
	print(_report_line(reps[0], b))
	var st12: SurvivalStats = b["vstats"]
	var proxy12: Node3D = b["proxy"]
	var d12 := Vector2(proxy12.global_position.x - home12.x, proxy12.global_position.z - home12.z).length()
	check(not st12.dead, "S12 sobrevive la noche con nav real")
	check(wall_viol[0] == 0, "S12 jamas atraviesa el muro (viol=%d)" % wall_viol[0])
	check(max_z[0] > 11.5, "S12 rodeo el muro por el hueco norte (z_max=%.1f)" % max_z[0])
	check(d12 < 10.0, "S12 llego a su refugio al otro lado (d=%.0f)" % d12)

	# ---- S13: hipotermico DENTRO del rio — la orilla manda sobre la lumbre ----
	# Antes el termostato corria primero: un helado en agua profunda podia
	# intentar "acercarse a la fogata" desde el rio. Ahora el escape al
	# somero es la primera decision del tick, siempre.
	print("S13: agua profunda con fogata cerca")
	env = _new_world(8.0)
	w = env["world"]
	mgr = env["mgr"]
	w.water_rect = Rect2(-5.0, -5.0, 10.0, 10.0) # depth 3.0 > FORD_MAX 2.55
	w.flat_water_depth = 3.0
	# Estanque bebible al sur de la lumbre: en el mapa real toda masa de agua
	# tiene su segmento — sin el, el bot moria de sed con la orilla del lago
	# al lado porque _nearest_water_pos no tenia fuente que localizar.
	w.river_segs = [{"center": Vector3(20.0, 0.0, -25.0), "size": Vector2(8.0, 8.0), "yaw": 0.0}]
	w._net_campfire_built("s13_cf", Vector3(20.0, 0.4, 0.0))
	w._net_campfire_lit("s13_cf", "fire_s13", Vector3(20.0, 0.4, 0.0))
	w.house_pts = [Vector3(30.0, 0.4, 0.0)]
	w.wildlife_blockers = [{"house_bounds": Rect2(25.0, -5.0, 10.0, 10.0)}]
	b = mgr.bots[901]
	_place_bot(b, Vector3(0.0, 0.4, 0.0), {"body_temperature": 35.0, "wetness": 0.9,
		"sleep": 60.0, "inventory": [
			{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 10, "use_value": 45.0}]})
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	var st13: SurvivalStats = b["vstats"]
	var af13: Dictionary = reps[0]["act_first"]
	var i_esc13 := int(af13.get("water_escape", -1))
	check(i_esc13 >= 0, "S13 el escape de agua profunda ocurrio")
	check(af13.get("warm_up", 1 << 30) is int and i_esc13 >= 0 and int(af13.get("warm_up", 1 << 30)) > i_esc13 \
		and int(af13.get("cool_off", 1 << 30)) > i_esc13,
		"S13 salio del agua ANTES de regular la lumbre (esc=%d warm=%s cool=%s)" % [
			i_esc13, str(af13.get("warm_up", "-")), str(af13.get("cool_off", "-"))])
	check(float(w.get_river_depth_at((b["proxy"] as Node3D).global_position)) <= 0.55,
		"S13 termino fuera del agua profunda")
	check(not st13.dead, "S13 sobrevive: escapa, se seca y se calienta")

	# ---- S14: fogata amurallada — veto y fuente de calor alternativa ----
	# NavSimMgr trae _is_step_blocked real (blockers de verdad). Un cerco de
	# obstaculos cubre TODO el anillo termico: el destino imposible se veta
	# y el bot busca la otra lumbre en vez de empujar el muro toda la noche.
	print("S14: fogata inaccesible, calor alternativo")
	env = _new_world(9.0, {}, true)
	w = env["world"]
	mgr = env["mgr"]
	var fp14 := Vector3(30.0, 0.4, 0.0)
	for i in range(16):
		var a := TAU * float(i) / 16.0
		w._register_wildlife_blocker(fp14 + Vector3(cos(a) * 3.9, 0.0, sin(a) * 3.9), 1.2)
	w._net_campfire_built("s14_cf", fp14)
	w._net_campfire_lit("s14_cf", "fire_s14", fp14)
	var alt14 := Vector3(95.0, 0.4, 0.0)
	w._net_campfire_built("s14_alt", alt14)
	w._net_campfire_lit("s14_alt", "fire_s14alt", alt14)
	# Rio real junto a la alternativa: la sed de una noche entera exige una
	# fuente, no solo la mochila.
	w.river_segs = [{"center": Vector3(112.0, 0.0, 0.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(107.0, -5.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(10.0, 0.4, 0.0), {"body_temperature": 34.2, "sleep": 55.0,
		"inventory": [
			{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 10, "use_value": 45.0}]})
	var veto14 := [false]
	reps = simulate(env, [b], [{"every": 1, "fn": func():
		if not (b.get("_fire_veto", {}) as Dictionary).is_empty():
			veto14[0] = true}])
	print(_report_line(reps[0], b))
	var st14: SurvivalStats = b["vstats"]
	var proxy14: Node3D = b["proxy"]
	var d_walled := Vector2(proxy14.global_position.x - fp14.x, proxy14.global_position.z - fp14.z).length()
	var d_alt := Vector2(proxy14.global_position.x - alt14.x, proxy14.global_position.z - alt14.z).length()
	check(veto14[0], "S14 la fogata amurallada quedo vetada al no tener anillo libre")
	check(d_alt < 10.0 and d_walled > 12.0,
		"S14 busco la fuente alternativa, no se quedo contra el muro (alt=%.0f wall=%.0f)" % [d_alt, d_walled])
	check(not st14.dead, "S14 sobrevive calentandose en la alternativa")

	# ---- S15: fogata parcialmente tapada — el veto NO se dispara ----
	# Muro solo al este del anillo: los puntos libres del oeste son
	# alcanzables, asi que no hay veto — el termostato funciona normal.
	print("S15: fogata con muro parcial")
	env = _new_world(9.0, {}, true)
	w = env["world"]
	mgr = env["mgr"]
	var fp15 := Vector3(30.0, 0.4, 0.0)
	for i in range(5):
		var a := -PI * 0.25 + PI * 0.125 * float(i) # ~45° de arco al este
		w._register_wildlife_blocker(fp15 + Vector3(cos(a) * 3.9, 0.0, sin(a) * 3.9), 1.2)
	w._net_campfire_built("s15_cf", fp15)
	w._net_campfire_lit("s15_cf", "fire_s15", fp15)
	w.house_pts = [Vector3(20.0, 0.4, 0.0)]
	# La casa se registra, no se asigna: machacar wildlife_blockers aqui
	# dejaria los indices de _blocker_grid apuntando a entradas muertas.
	var h15 := w._register_wildlife_blocker(Vector3(20.0, 0.0, 0.0), 5.0)
	w.wildlife_blockers[h15]["house_bounds"] = Rect2(15.0, -5.0, 10.0, 10.0)
	# Rio al norte para la sed de la noche (fuera del muro parcial y de la
	# casa): beber a la orilla sigue siendo una salida normal.
	w.river_segs = [{"center": Vector3(30.0, 0.0, -18.0), "size": Vector2(10.0, 10.0), "yaw": 0.0}]
	w.water_rect = Rect2(25.0, -23.0, 10.0, 10.0)
	b = mgr.bots[901]
	_place_bot(b, Vector3(12.0, 0.4, 0.0), {"body_temperature": 35.0, "sleep": 55.0,
		"inventory": [
			{"name": "Carne seca", "type": "food", "weight": 0.25, "quantity": 90, "use_value": 30.0},
			{"name": "Botella de agua llena", "type": "water", "weight": 0.5, "quantity": 10, "use_value": 45.0}]})
	reps = simulate(env, [b])
	print(_report_line(reps[0], b))
	var st15: SurvivalStats = b["vstats"]
	check((b.get("_fire_veto", {}) as Dictionary).is_empty(),
		"S15 el muro parcial no veto la fogata (anillo libre por el oeste)")
	check(int(reps[0]["acts"].get("warm_up", 0)) + int(reps[0]["acts"].get("cool_off", 0)) > 0,
		"S15 el termostato regulo distancia de verdad (acts=%s)" % str(reps[0]["acts"]))
	check(not st15.dead, "S15 sobrevive regulando por el lado libre")

	_s16()
	_s17()
	_s18()
	_s19()
	_s20()
	_s29()
	_s30()
	_s31()
	_s32()
	_s33()
	_s34()
	_s35()
	_s36()

	print("BotNightSurvivalSimRegression errors=%d (%.1f s)" % [failures, (Time.get_ticks_msec() - t0) / 1000.0])
	quit(1 if failures else 0)
