extends RefCounted
const CityExpansion = preload("res://scripts/CityExpansion.gd")
const CityBlock = preload("res://scripts/CityBlock.gd")
const ElevationRoutes = preload("res://scripts/BotElevationRoutes.gd")
const PlanManager = preload("res://scripts/bot_ai/BotPlanManager.gd")
const PlanDiagnostics = preload("res://scripts/bot_ai/BotPlanDiagnostics.gd")
const InterruptionManager = preload("res://scripts/bot_ai/BotInterruptionManager.gd")
const BoatTravel = preload("res://scripts/bot_ai/BotBoatTravel.gd")
## Movimiento y navegacion de bots: paso a paso con inercia de jugador, malla
## exterior, waypoints 3D de edificios/torres/montana, vadeo y agua profunda,
## rodeos previos al veto y detectores de atasco (ventana de 2 s y oscilacion
## macro). Extraido de SurvivorBotManager en la fase 1 de la division del
## monolito — mismo comportamiento, el manager delega manteniendo su API.
## `m` es siempre el SurvivorBotManager coordinador; el estado de los bots
## vive en sus diccionarios y el diagnostico compartido en el manager.

func _ground_y(m, x: float, z: float, from_y: float = -INF) -> float:
	var ty := 0.375
	if m.world != null and m.world.has_method("_get_exact_ground_y"):
		ty = m.world._get_exact_ground_y(x, z) - 0.025
	if x < -210.0 and z < -210.0:
		ty = maxf(ty, HighMountainZone.ground_height_at(Vector3(x, 0.0, z)) - 0.025)
	if from_y == -INF or not (m.world is Node3D):
		return ty
	# Escaleras, rampas y pisos transitables sobre el terreno: mismo sondeo
	# hacia abajo que usa el jugador, para subir escaleras de casas y torres.
	var w3d := (m.world as Node3D).get_world_3d()
	if w3d == null or w3d.direct_space_state == null:
		return ty
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, from_y + 1.15, z), Vector3(x, from_y - 1.15, z), 5)
	var hit := w3d.direct_space_state.intersect_ray(q)
	if not hit.is_empty():
		var hy := float((hit["position"] as Vector3).y)
		if hy >= ty - 0.05 and hy <= from_y + 1.15:
			return hy - 0.025
	return ty

# Terreno firme y seguro: tierra seca, sin carretera ni edificio, libre de
# obstaculos/bloqueadores, con pendiente suave y lejos de zonas habitadas.
# ignore_shelter_id permite a un bot validar su propia fogata junto a su refugio.
const NAV_CAMP_MAX_X := 476.0
const NAV_CAMP_MIN_Z := -480.0
const NAV_CAMP_MAX_Z := 880.0

func _sanitize_ground_point(m, preferred: Vector3) -> Vector3:
	var p := Vector3(preferred.x, _ground_y(m, preferred.x, preferred.z), preferred.z)
	if not _is_pos_blocked(m, p, 0.7):
		return p
	for radius in [2.5, 5.0, 9.0, 14.0]:
		for i in range(8):
			var ang := TAU * float(i) / 8.0
			var cand := Vector3(preferred.x + cos(ang) * radius, 0.0, preferred.z + sin(ang) * radius)
			cand.y = _ground_y(m, cand.x, cand.z)
			if not _is_pos_blocked(m, cand, 0.7):
				return cand
	return p

func _mark_poi_unreachable(m, b: Dictionary, pos: Vector3, cause: String, nav_reason: String = "") -> void:
	var mem: Dictionary = b.get("_mem", {})
	if mem.is_empty():
		return
	# Ultimo bloqueo de ruta para el monitor: donde y por que murio el viaje.
	# reason distingue malla vacia, agua profunda, atasco local u oscilacion;
	# sin ese dato un veto legitimo y un bug de puerta/terreno son identicos.
	var proxy_nb: Node3D = b.get("proxy")
	var nav_diag := {"pos": pos, "cause": cause, "t": Time.get_unix_time_from_system(),
		"reason": nav_reason, "act": str(b.get("_act", "")), "goal": str(b.get("current_goal", "")),
		"from": proxy_nb.global_position if proxy_nb != null and is_instance_valid(proxy_nb) else Vector3.INF}
	var step_nb: Dictionary = b.get("_last_step_block", {})
	if not step_nb.is_empty():
		nav_diag["step"] = step_nb.duplicate(true)
	b["_last_nav_block"] = nav_diag
	var un: Dictionary = mem.get("unreachable_pois", {})
	# Borrado de vetos caducados: un POI marcado hace mas de una hora sale del
	# registro — su contador de fallos vuelve a cero y necesita fallos NUEVOS
	# para revetar (un tropiezo no puede revivir un veto muerto).
	var now_u := Time.get_unix_time_from_system()
	for uk in un.keys():
		var ue: Dictionary = un[uk]
		if now_u - float(ue.get("t", 0.0)) >= m.UNREACHABLE_VETO_TTL:
			un.erase(uk)
	# A tower and its equipment POI can occupy exactly the same position.
	# Attribute one failed movement to the closest site on its floor. At
	# identical coordinates the plan's explicit destination breaks the tie.
	var nearest: Dictionary = {}
	var nearest_distance := INF
	var intended_id := str(b.get("ai_directive", {}).get("_dest_id", ""))
	for p in m._explore_pois():
		var pp: Vector3 = p["pos"]
		if absf(pos.y - pp.y) >= 2.6 or Vector2(pos.x - pp.x, pos.z - pp.z).length_squared() >= 196.0:
			continue
		var distance := pos.distance_squared_to(pp)
		if distance < nearest_distance or (is_equal_approx(distance, nearest_distance) and m._poi_id(p) == intended_id):
			nearest = p
			nearest_distance = distance
	if not nearest.is_empty():
		var id = m._poi_id(nearest)
		var e: Dictionary = un.get(id, {})
		e["n"] = int(e.get("n", 0)) + 1
		e["t"] = now_u
		e["cause"] = cause
		un[id] = e
		m.record_bot_event(int(b.get("bot_id", 0)), "goal_unreachable", "", str(nearest["kind"]), nearest["pos"], cause)
	while un.size() > 24:
		var oldest := ""
		var old_t := INF
		for k in un.keys():
			if float((un[k] as Dictionary).get("t", 0.0)) < old_t:
				old_t = float((un[k] as Dictionary).get("t", 0.0))
				oldest = str(k)
		if oldest.is_empty():
			break
		un.erase(oldest)
	mem["unreachable_pois"] = un

func _bot_nav_detour(m, b: Dictionary, cur: Vector3, goal: Vector3, bot_nav_ref) -> Vector3:
	if bot_nav_ref == null:
		return Vector3.INF
	var dir := Vector3(goal.x - cur.x, 0.0, goal.z - cur.z)
	var dist := dir.length()
	if dist < 0.5:
		return Vector3.INF
	dir = dir.normalized()
	var perp := Vector3(-dir.z, 0.0, dir.x)
	var cands: Array = []
	# Flancos del objetivo: el muro/rio de la linea recta se rodea por el lado
	for side in [1.0, -1.0]:
		var cg: Vector3 = goal + perp * 30.0 * side
		cg.y = _ground_y(m, cg.x, cg.z)
		cands.append(cg)
	# Salto corto hacia el objetivo: encadenar tramos navegables
	var hop := cur + dir * minf(35.0, dist)
	hop.y = _ground_y(m, hop.x, hop.z)
	cands.append(hop)
	# Salto diagonal corto a cada lado del rumbo
	for side2 in [1.0, -1.0]:
		var cd: Vector3 = cur + (dir + perp * side2).normalized() * 25.0
		cd.y = _ground_y(m, cd.x, cd.z)
		cands.append(cd)
	for cand in cands:
		if not (bot_nav_ref.find_path(cur, cand) as Array).is_empty():
			return cand
	return Vector3.INF

func _abandon_unreachable_goal(m, b: Dictionary, goal: Vector3, nav_reason: String = "") -> void:
	var now_s := float(Time.get_ticks_msec()) / 1000.0
	var bl: Array = b.get("_unreachable", [])
	var kept: Array = []
	for entry in bl:
		if entry is Dictionary and float(entry.get("until", 0.0)) > now_s:
			kept.append(entry)
	if goal != Vector3.INF:
		kept.append({"pos": goal, "until": now_s + 240.0})
		_mark_poi_unreachable(m, b, goal, "nav_blocked", nav_reason)
	var et: Vector3 = b.get("explore_target", Vector3.INF)
	# The movement command reports its own destination. A failure while
	# fetching water provides no evidence about the pending expedition.
	if et.is_finite() and et.distance_squared_to(goal) < 4.0:
		b["explore_target"] = Vector3.INF
		b["explore_dwell"] = 0.0
	var sl: Dictionary = b.get("_s_loot", {})
	var sl_pos = m._loot_entry_pos(sl)
	var sl_id := str(sl.get("id", ""))
	if not sl.is_empty() and (sl_pos.distance_squared_to(goal) < 4.0 or
			preload("res://scripts/CoastMilitary.gd").loot_approach(sl_id, sl_pos).distance_squared_to(goal) < 4.0):
		if not sl_pos.is_equal_approx(goal):
			kept.append({"pos": sl_pos, "until": now_s + 240.0})
		if sl_id.begins_with("death_loot_%d_" % int(b.get("bot_id", 0))):
			# La ruta al cadaver no existe (agua, interior sellado, malla rota):
			# un tropiezo aislado puede ser transitorio — al tercer bloqueo la
			# romeria se da por imposible y la mision termina.
			var cm: Dictionary = b.get("_mem", {})
			if cm is Dictionary and cm.get("corpse_loot", {}) is Dictionary:
				var cl_ab: Dictionary = cm["corpse_loot"]
				cl_ab["fails"] = int(cl_ab.get("fails", 0)) + 1
				if int(cl_ab["fails"]) >= 3:
					cm.erase("corpse_loot")
		m._loot_clear(b)
	b["_unreachable"] = kept
	b["path"] = []
	b["path_timer"] = 0.0
	b["climb_route"] = []
	var d0: Dictionary = b.get("ai_directive", {})
	if not d0.is_empty() and str(d0.get("mode", "")) == "pos" \
			and PlanManager.Interruptions.reasons(b, d0).is_empty() \
			and m._ai_step_target_pos(b, d0).distance_to(goal) < 6.0:
		var bid0 := int(b.get("bot_id", 0))
		PlanManager.finish(b, d0, "FAILED", "nav_blocked", Time.get_ticks_msec())
		PlanDiagnostics.metric(b, "real_blocks")
		PlanDiagnostics.metric(b, "steps_failed")
		b["ai_directive"] = {}
		b["_plan_last_result"] = "nav_unreachable"
		# La ruta al objetivo no existe: fallo de NAVEGACION, no de recursos.
		# El paso, el plan y el pendiente guardado quedan invalidados — no se
		# reanuda lo que esta demostrado inalcanzable.
		m.record_strategy_outcome(bid0, str(d0.get("action", "")), false, 0.16, "nav_blocked")
		var root0 := str(d0.get("_plan_root", d0.get("action", "")))
		m.record_plan_outcome(bid0, root0, false, 0.08, "plan_broken")
		m._ai_note_failed_goal(b, d0, "nav_blocked")
		m._ensure_bot_memory(bid0, b.get("cfg", {}))["pending_goals"] = []
		m._ai_stat_inc(b, "steps_failed")
		m._ai_stat_inc(b, "plans_failed")
		m._ai_stat_inc(b, "blocked_recoveries")
		m._ai_enqueue_request(int(b.get("bot_id", 0)), 4, "plan_blocked", true)
	if str(b.get("_act", "")) == "drink" and b.get("drink_at", Vector3.INF) != Vector3.INF and Vector2(goal.x - b["drink_at"].x, goal.z - b["drink_at"].z).length() < 6.0:
		# Un nav_blocked antes de salir del edificio no demuestra que la fuente
		# exterior sea mala. Si se vetara aqui, cada oscilacion en puerta/escalera
		# sustituia la fuente cercana por rios lejanos y el bot moria de sed en el
		# ciclo. Reintentar el mismo acceso con repath; solo varios fallos duros
		# seguidos lo abandonan, como en el timeout de acceso al agua.
		if m._bot_water_failure_is_building_exit(b):
			var exit_retries := int(b.get("_drink_exit_retries", 0)) + 1
			if exit_retries >= 3:
				b.erase("_drink_exit_retries")
				m._abandon_water_access(b)
			else:
				b["_drink_exit_retries"] = exit_retries
				b["drink_walk_t"] = 0.0
				b["_drink_best_d"] = INF
		else:
			m._abandon_water_access(b)
	var ft: Dictionary = b.get("_food_trip", {})
	var ft_pos = ft.get("pos")
	if ft_pos is Vector3 and Vector2(goal.x - (ft_pos as Vector3).x, goal.z - (ft_pos as Vector3).z).length() < 10.0:
		b.erase("_food_trip")
	var gst: Dictionary = b.get("_gather", {})
	var gpos = gst.get("pos")
	if not gst.is_empty() and gpos is Vector3 and Vector2(goal.x - (gpos as Vector3).x, goal.z - (gpos as Vector3).z).length() < 6.0:
		m._bot_release_gather_claim(b, gst)
		b["_gather"] = {}
	if not (b.get("_forage", {}) as Dictionary).is_empty():
		b["_forage"] = {}
		b["_forage_scan"] = 0.0
	var cur_aggro: Node3D = b.get("aggro_target")
	if cur_aggro != null and is_instance_valid(cur_aggro) and Vector2(goal.x - cur_aggro.global_position.x, goal.z - cur_aggro.global_position.z).length() < 6.0:
		b["aggro_target"] = null
		b["aggro_timer"] = 0.0
		b["flee_until"] = maxf(float(b.get("flee_until", 0.0)), 6.0)
	var pat: Array = b.get("patrol", [])
	if not pat.is_empty():
		b["patrol_idx"] = (int(b["patrol_idx"]) + 1) % pat.size()

func _is_pos_blocked(m, pos: Vector3, margin: float = 0.45, allow_deep: bool = false) -> bool:
	if m.world == null:
		return false
	if m.world.has_method("get_sea_depth_at") and m.world.get_sea_depth_at(pos)>.05:
		return true
	if not allow_deep and m.world.has_method("get_river_depth_at") and float(m.world.get_river_depth_at(pos)) > m.FORD_MAX_DEPTH:
		return true
	# The wildlife exclusion disk is deliberately wider than the real tower.
	# Only the verified stair/ladder corridor overrides it; physical wall rays
	# below still apply, and arbitrary shortcuts through the shaft stay blocked.
	var tower := _bot_tower_at(m, pos)
	if not tower.is_empty() and ElevationRoutes.on_corridor(pos,tower["points"]):
		return false
	if m.world.has_method("is_bot_blocked_at"):
		return m.world.is_bot_blocked_at(pos, margin)
	if m.world.has_method("_is_near_wildlife_blocker") and m.world._is_near_wildlife_blocker(pos, margin):
		return true
	return false

func _is_step_blocked(m, from_pos: Vector3, to_pos: Vector3, allow_deep: bool = false) -> bool:
	m._last_step_block_diag = {}
	if _is_pos_blocked(m, to_pos, 0.42, allow_deep):
		if _is_pos_blocked(m, to_pos,-.45,allow_deep):
			m._mark_step_block("pos_blocked_core", from_pos, to_pos)
			return true
		var origin := Vector2(from_pos.x, from_pos.z)
		if not m.world.has_method("is_bot_blocked_at") or m.world.is_bot_blocked_at(to_pos, 0.42, origin):
			m._mark_step_block("pos_blocked_margin", from_pos, to_pos)
			return true
	elif _is_pos_blocked(m, from_pos,0.42,allow_deep) and _wall_between(m, from_pos,to_pos):
		# A free interior must not turn a step out of the facade margin into
		# a shortcut through a window (the chest ray can see through one).
		m._mark_step_block("margin_wall_shortcut", from_pos, to_pos)
		return true
	if m.world != null and (m.world is Node3D) and (m.world as Node3D).get_world_3d() != null:
		var space: PhysicsDirectSpaceState3D = (m.world as Node3D).get_world_3d().direct_space_state
		if space != null:
			var seg := to_pos - from_pos
			seg.y = 0.0
			var seg_len := seg.length()
			if seg_len > 0.01:
				var probe_end := from_pos + (seg / seg_len) * maxf(seg_len + 0.45, 0.85)
				var q := PhysicsRayQueryParameters3D.create(from_pos + Vector3(0.0, 0.9, 0.0), probe_end + Vector3(0.0, 0.9, 0.0), 1)
				var hit: Dictionary = space.intersect_ray(q)
				if not hit.is_empty():
					var col = hit.get("collider")
					if col is Node and (col as Node).is_in_group("stair_surface"):
						return false
					var nrm: Vector3 = hit.get("normal", Vector3.UP)
					if nrm.y > 0.42:
						return false
					var cinfo := {"hit": hit.get("position", Vector3.INF), "normal": nrm}
					if col is Node:
						cinfo["collider"] = str((col as Node).name)
						cinfo["collider_type"] = (col as Node).get_class()
						var groups: Array = []
						for g in (col as Node).get_groups(): groups.append(str(g))
						cinfo["groups"] = groups
						if col is CollisionObject3D:
							cinfo["layer"] = int((col as CollisionObject3D).collision_layer)
					m._mark_step_block("physics_ray", from_pos, to_pos, cinfo)
					return true
	return false

const CT_ORIGIN := Vector3(41.0, 0.0, 750.0)

func _bot_tower_at(m, pos: Vector3, elevated_only: bool = false) -> Dictionary:
	for route in m._bot_tower_routes():
		if ElevationRoutes.contains(route, pos, elevated_only):
			return route
	return {}

func _is_in_any_building_3d(m, pos: Vector3) -> bool:
	if preload("res://scripts/EastCoast.gd").station_contains(pos,.2):
		return true
	if not _bot_tower_at(m, pos).is_empty():
		return true
	if m._is_in_clock_tower(pos, 0.35):
		return true
	if m._find_city_building_for_pos(pos, 0.35) >= 0:
		return true
	if m.world != null and m.world.has_method("_is_player_in_house") and bool(m.world._is_player_in_house(pos)):
		return true
	return false

func _resolve_building_interior_waypoint(m, b: Dictionary, cur: Vector3, goal: Vector3) -> Vector3:
	# Finish crossing the doorway before returning to outdoor steering. The
	# inside test stops at the wall, while the actor still overlaps the jamb.
	var exit_wp: Vector3 = b.get("_building_exit_wp", Vector3.INF)
	if exit_wp.is_finite():
		var distance := Vector2(cur.x - exit_wp.x, cur.z - exit_wp.z).length()
		if distance > 0.2 and distance < 6.0 and Time.get_ticks_msec() < int(b.get("_building_exit_until", 0)):
			return exit_wp
		b.erase("_building_exit_wp")
		b.erase("_building_exit_until")
	var waypoint = m._resolve_building_interior_waypoint_uncached(b, cur, goal)
	if waypoint != goal and _is_in_any_building_3d(m, cur) and not _is_in_any_building_3d(m, waypoint) and cur.distance_to(waypoint) < 6.0:
		b["_building_exit_wp"] = waypoint
		b["_building_exit_until"] = Time.get_ticks_msec() + 8000
	return waypoint

func _building_exterior_waypoint(m, b: Dictionary, cur: Vector3, goal: Vector3) -> Vector3:
	var cached: Array = b.get("_facade_path",[])
	if b.get("_facade_goal") == goal:
		while not cached.is_empty() and Vector2(cur.x-cached[0].x,cur.z-cached[0].z).length() < .35:
			cached.pop_front()
		if not cached.is_empty() and cur.distance_to(cached[0]) < 35.0:
			return cached[0]
	b["_facade_path"] = []
	if not _wall_between(m, cur,goal): return goal
	var shapes: Array = []
	if m.world != null and "wildlife_blockers" in m.world:
		for blk in m.world.wildlife_blockers:
			if blk is Dictionary and blk.has("house_bounds") and int(blk.get("city_building_index",-1)) < 0:
				shapes.append({"origin":Vector3.ZERO,"yaw":0.0,"bounds":blk.house_bounds})
	for tent in m._bot_tent_defs():
		shapes.append({"origin": tent["pos"], "yaw": float(tent["yaw"]), "bounds": Rect2(-4.5, -6.0, 9.0, 12.0)})
	for def in CityBlock.BUILDINGS:
		var fp: Vector2 = def.get("footprint",Vector2(6,6))
		shapes.append({"origin":CityExpansion.CENTER+def.position,"yaw":float(def.get("yaw",0.0)),"bounds":Rect2(-fp,fp*2.0)})
	shapes.append({"origin":CT_ORIGIN,"yaw":0.0,"bounds":Rect2(-9,-8,18,16)})
	var nearby: Array = []
	var nodes: Array[Vector3] = [cur,goal]
	var blocked := false
	for shape in shapes:
		var origin: Vector3 = shape.origin
		var yaw: float = shape.yaw
		var lc := (cur-origin).rotated(Vector3.UP,-yaw)
		var lg := (goal-origin).rotated(Vector3.UP,-yaw)
		var a := Vector2(lc.x,lc.z)
		var z := Vector2(lg.x,lg.z)
		var wall: Rect2 = shape.bounds
		if wall.has_point(a) or wall.has_point(z) or not wall.grow(25.0).has_point(a): continue
		nearby.append(shape)
		blocked = blocked or m._seg2d_crosses_rect_wall(a,z,wall,[])
		var r := wall.grow(1.5)
		for corner in [r.position,Vector2(r.end.x,r.position.y),r.end,Vector2(r.position.x,r.end.y)]:
			nodes.append(origin+Vector3(corner.x,lc.y,corner.y).rotated(Vector3.UP,yaw))
	if not blocked: return goal
	var cost: Array[float] = []
	var prev: Array[int] = []
	cost.resize(nodes.size()); cost.fill(INF); cost[0] = 0.0
	prev.resize(nodes.size()); prev.fill(-1)
	var used := {}
	for _iteration in nodes.size():
		var at := -1
		for j in nodes.size():
			if not used.has(j) and (at < 0 or cost[j] < cost[at]): at = j
		if at < 0 or is_inf(cost[at]) or at == 1: break
		used[at] = true
		for j in range(1,nodes.size()):
			if used.has(j): continue
			var clear := true
			for shape in nearby:
				var la := (nodes[at]-(shape.origin as Vector3)).rotated(Vector3.UP,-float(shape.yaw))
				var lb := (nodes[j]-(shape.origin as Vector3)).rotated(Vector3.UP,-float(shape.yaw))
				var wall: Rect2 = (shape.bounds as Rect2).grow(.8)
				# Endpoints may lie in the safety margin outside the real wall.
				# Allow leaving/approaching that margin while keeping the actual
				# footprint solid; otherwise loot beside a tent has no route.
				if (at == 0 and wall.has_point(Vector2(la.x,la.z))) \
						or (j == 1 and wall.has_point(Vector2(lb.x,lb.z))):
					wall = shape.bounds
				if wall.has_point(Vector2(lb.x,lb.z)) or m._seg2d_crosses_rect_wall(Vector2(la.x,la.z),Vector2(lb.x,lb.z),wall,[]):
					clear = false
					break
			if not clear: continue
			var c: float = cost[at]+nodes[at].distance_to(nodes[j])
			if c < cost[j]: cost[j] = c; prev[j] = at
	if prev[1] < 0: return goal
	var route: Array = []
	var at := 1
	while prev[at] >= 0:
		route.push_front(nodes[at])
		at = prev[at]
	b["_facade_path"] = route
	b["_facade_goal"] = goal
	return route[0]

func _wall_between(m, a: Vector3, bpt: Vector3) -> bool:
	var pa := Vector2(a.x, a.z)
	var pb := Vector2(bpt.x, bpt.z)
	if (pb - pa).length() < 0.05:
		return false
	var seg_rect := Rect2(pa, Vector2.ZERO).expand(pb)
	for tent in m._bot_tent_defs():
		var origin: Vector3 = tent["pos"]
		if not seg_rect.grow(8.0).has_point(Vector2(origin.x, origin.z)):
			continue
		var yaw := float(tent["yaw"])
		var la := (Vector3(pa.x, 0.0, pa.y) - origin).rotated(Vector3.UP, -yaw)
		var lb := (Vector3(pb.x, 0.0, pb.y) - origin).rotated(Vector3.UP, -yaw)
		var half_w:=float(tent.get("half_w",4.5))+.3
		var half_d:=float(tent.get("half_d",6.0))+.3
		var rect := Rect2(-half_w, -half_d, half_w*2, half_d*2)
		if m._seg2d_crosses_rect_wall(Vector2(la.x, la.z), Vector2(lb.x, lb.z), rect,
				[{"edge": 2, "at": 0.0, "half": float(tent.get("gap_half",2.0))}]):
			return true
	if m.world != null and ("wildlife_blockers" in m.world):
		for blk in m.world.wildlife_blockers:
			if not (blk is Dictionary) or not (blk as Dictionary).has("house_bounds"):
				continue
			var dblk: Dictionary = blk
			# Los edificios de ciudad los evalua el bucle CityBlock de abajo,
			# que conoce footprint/yaw/puerta reales (city_17 desplaza la suya).
			if int(dblk.get("city_building_index", -1)) >= 0:
				continue
			var hb: Rect2 = dblk["house_bounds"]
			if not hb.grow(0.6).intersects(seg_rect):
				continue
			if m._seg2d_crosses_rect_wall(pa, pb, hb, m._house_wall_gaps(dblk, hb)):
				return true
	for i in range(CityBlock.BUILDINGS.size()):
		var def: Dictionary = CityBlock.BUILDINGS[i]
		if not (def.get("position") is Vector3):
			continue
		var origin: Vector3 = CityExpansion.CENTER + (def["position"] as Vector3)
		var fp: Vector2 = def.get("footprint", Vector2(6.0, 6.0))
		if not seg_rect.grow(fp.length() + 0.5).has_point(Vector2(origin.x, origin.z)):
			continue
		var yaw := float(def.get("yaw", 0.0))
		var la := (Vector3(pa.x, 0.0, pa.y) - origin).rotated(Vector3.UP, -yaw)
		var lb := (Vector3(pb.x, 0.0, pb.y) - origin).rotated(Vector3.UP, -yaw)
		var rect := Rect2(-fp.x - 0.3, -fp.y - 0.3, fp.x * 2.0 + 0.6, fp.y * 2.0 + 0.6)
		# Door.position es la BISAGRA; la hoja se extiende hacia +x local.
		# Usar la bisagra como centro bloqueaba el vano del bloque alto y
		# consideraba transitable parte del muro contiguo.
		var hinge: Vector3 = def.get("door_position", Vector3(-0.85, 0.12, 6.08))
		var door_size: Vector3 = def.get("door_size", Vector3(1.7, 2.8, 0.12))
		var gap := {"edge": 2, "at": hinge.x + door_size.x * 0.5, "half": door_size.x * 0.5}
		if m._seg2d_crosses_rect_wall(Vector2(la.x, la.z), Vector2(lb.x, lb.z), rect, [gap]):
			return true
	return false

func _resolve_mountain_road_waypoint(m, cur: Vector3, goal: Vector3) -> Vector3:
	var on_summit_cur: bool = Vector2(cur.x, cur.z).distance_to(HighMountainZone.SUMMIT_CENTER) < 38.0 and cur.y >= 55.0
	var goal_is_summit: bool = Vector2(goal.x, goal.z).distance_to(HighMountainZone.SUMMIT_CENTER) < 38.0 and goal.y >= 55.0
	var goal_on_mountain: bool = goal.x < -235.0 and goal.z < -235.0 and goal.y > 1.3
	var on_road_slope: bool = not on_summit_cur and cur.x < -210.0 and cur.z < -210.0 and ((cur.x < -235.0 and cur.z < -235.0) or cur.y > 4.0)
	if not goal_on_mountain and not on_summit_cur and not on_road_slope:
		return goal
	if on_summit_cur and goal_is_summit:
		return goal
	var pts := HighMountainZone.get_road_polyline_3d()
	if pts.size() < 70:
		return goal
	var foot_idx := 0
	var foot_d := INF
	for i in range(pts.size()):
		var d := Vector2(pts[i].x, pts[i].z).distance_squared_to(HighMountainZone.ROAD_START)
		if d < foot_d:
			foot_d = d
			foot_idx = i
	var top_idx := pts.size() - 1 # (-356.0, 56.0, -356.0) puerta sureste de la base
	if goal_on_mountain and not goal_is_summit:
		# Comida/botin en una ladera intermedia no significa bajar al valle.
		# Seguir la carretera en el sentido del destino, y abandonarla junto
		# a ese tramo; alcanzar siempre la cima o el pie crea un pendulo.
		if not on_road_slope and not on_summit_cur and Vector2(cur.x - pts[foot_idx].x, cur.z - pts[foot_idx].z).length() > 14.0:
			return pts[foot_idx]
		if on_summit_cur and Vector2(cur.x - pts[top_idx].x, cur.z - pts[top_idx].z).length() > 8.0:
			return pts[top_idx]
		var cur_i := foot_idx
		var goal_i := foot_idx
		var cur_score := INF
		var goal_score := INF
		for i in range(foot_idx, pts.size()):
			var point: Vector3 = pts[i]
			var cd := Vector2(cur.x - point.x, cur.z - point.z).length() + absf(cur.y - point.y) * 2.5
			var gd := Vector2(goal.x - point.x, goal.z - point.z).length() + absf(goal.y - point.y) * 2.5
			if cd < cur_score:
				cur_score = cd
				cur_i = i
			if gd < goal_score:
				goal_score = gd
				goal_i = i
		if absi(cur_i - goal_i) <= 1:
			return goal
		return pts[mini(cur_i + 3, goal_i)] if cur_i < goal_i else pts[maxi(cur_i - 3, goal_i)]
	if goal_is_summit:
		# Ascenso: desde el valle ir primero al pie de la carretera (foot_idx)
		if not on_road_slope and Vector2(cur.x - pts[foot_idx].x, cur.z - pts[foot_idx].z).length() > 14.0:
			return pts[foot_idx]
		var best_i := foot_idx
		var best_d := 1e9
		for i in range(foot_idx, pts.size()):
			var p: Vector3 = pts[i]
			var d := Vector2(cur.x - p.x, cur.z - p.z).length() + absf(cur.y - p.y) * 2.5
			if d < best_d:
				best_d = d
				best_i = i
		if best_i >= top_idx - 1 and Vector2(cur.x - pts[top_idx].x, cur.z - pts[top_idx].z).length() < 9.0:
			return goal
		return pts[mini(best_i + 3, top_idx)]
	# Descenso: desde la meseta o la ladera hacia el valle
	var best_i2 := top_idx
	var best_d2 := 1e9
	for i in range(foot_idx, pts.size()):
		var p2: Vector3 = pts[i]
		var d2 := Vector2(cur.x - p2.x, cur.z - p2.z).length() + absf(cur.y - p2.y) * 2.5
		if d2 < best_d2:
			best_d2 = d2
			best_i2 = i
	if on_summit_cur and best_d2 > 8.0:
		return pts[top_idx]
	# Alcanzado el tramo inferior, devolver el control a la ruta del valle.
	# Limitar esta salida a un radio de 10 m volvia a atraer al bot al pie
	# justo al alejarse: ni siquiera podia interrumpir la subida para beber.
	if best_i2 <= foot_idx + 1:
		return goal
	return pts[maxi(foot_idx, best_i2 - 3)]

func _stop_bot_motion(m, b: Dictionary) -> void:
	b["_speed"] = 0.0
	b["_mdir"] = Vector3.ZERO
	b["anim"] = "idle"
	var proxy: Node3D = b.get("proxy")
	if is_instance_valid(proxy):
		proxy.set_meta("moving", false)
		proxy.set_meta("sprinting", false)

func _exterior_nav_start(m, cur: Vector3, path: Array) -> int:
	# Snapping a blocked outdoor grid cell can choose a free cell INSIDE a
	# house. The map path is valid from that cell, but reaching it through the
	# facade is not. Join the nearby visible outdoor part of the same path.
	if path.size() < 2 or _is_in_any_building_3d(m, cur) \
			or not _is_in_any_building_3d(m, path[0]) or not _wall_between(m, cur, path[0]):
		return 0
	var best := 0
	for index in range(1, mini(5, path.size())):
		var point: Vector3 = path[index]
		point.y = cur.y
		if cur.distance_to(point) > 10.0 or _is_in_any_building_3d(m, point) or _wall_between(m, cur, point):
			continue
		if not InterruptionManager.dry_recovery_leg(m.world, cur, point) or _is_step_blocked(m, cur, point):
			continue
		best = index
	return best

func _move_bot_towards_impl(m, b: Dictionary, raw_goal: Vector3, speed: float, delta: float, anim_name: String) -> void:
	if m.boat_travel.travel(m,b,raw_goal,delta):
		return
	var proxy: Node3D = b["proxy"]
	# Moverse implica estar de pie: si una rama de decision pone a correr a un
	# bot sentado/dormido/tumbado sin levantarlo (la huida lo hacia), en los
	# clientes se deslizaba manteniendo la pose de descanso. Todas las rutas
	# de descanso legitimas ponen el flag y retornan sin llamar aqui.
	b["sitting"] = false
	b["sleeping"] = false
	b["prone"] = false
	# El sprint no es gratis: agotada la energia el bot no corre, trota
	# (histeresis _tired 16->45 para no aletear walk/run cada segundo).
	if anim_name == "run":
		var en = m._bot_energy(b)
		if bool(b.get("_tired", false)):
			if en >= 45.0:
				b["_tired"] = false
			else:
				anim_name = "walk"
				speed *= 0.75
		elif en < 16.0:
			b["_tired"] = true
			anim_name = "walk"
			speed *= 0.75
	var cur := proxy.global_position
	var road_goal := raw_goal if not _bot_tower_at(m, cur, true).is_empty() else _resolve_mountain_road_waypoint(m, cur, raw_goal)
	var goal := _resolve_building_interior_waypoint(m, b, cur, road_goal)
	var exterior_goal := _building_exterior_waypoint(m, b,cur,goal)
	var facade_route := exterior_goal != goal
	goal = exterior_goal
	var previous_waypoint: Vector3 = b.get("_interior_last_waypoint", Vector3.INF)
	if goal != previous_waypoint and previous_waypoint.is_finite() and cur.distance_to(previous_waypoint) < .45:
		b["macro_timer"] = 0.0
		b["macro_pos"] = cur
		b["_stuck_count"] = 0
		b["_water_block_count"] = 0
	b["_interior_last_waypoint"] = goal
	var on_mountain_3d: bool = road_goal != raw_goal or (cur.x < -235.0 and cur.z < -235.0 and cur.y > 2.0)
	var flat_dist := Vector2(goal.x - cur.x, goal.z - cur.z).length()
	var in_building_3d: bool = _is_in_any_building_3d(m, cur) or (goal != road_goal and flat_dist <= 8.5 and not _wall_between(m, cur, goal))
	# Inercia como un jugador: tras una pausa >0.5 s arranca desde parado, sin
	# saltos bruscos de velocidad ni giros instantaneos.
	var now := float(Time.get_ticks_msec()) / 1000.0
	if now - float(b.get("_last_move_t", -99.0)) > 0.5:
		b["_speed"] = 0.0
		b["_mdir"] = Vector3.ZERO
	b["_last_move_t"] = now
	var next_goal := goal
	var nav_guided := false
	b["path_timer"] = float(b["path_timer"]) - delta
	var direct_blocked := _is_step_blocked(m, cur, cur + (goal - cur).normalized() * minf(flat_dist, 1.5)) if (flat_dist > 0.2 and not in_building_3d) else false
	# Usar la malla de navegacion en exterior cuando el objetivo este a >3.5 m o
	# haya un obstaculo directo; dentro de edificios/escaleras/vanos seguir los
	# waypoints 3D exactos sin cuantizarlos a la rejilla de 2.0 m.
	var bot_nav_ref = m.world.get("bot_nav") if m.world != null else null
	if m.world != null and m.world.get("bot_dry_nav") != null and _bot_prefers_dry_nav(m, b):
		bot_nav_ref = m.world.get("bot_dry_nav")
	if bot_nav_ref == null and m.world != null:
		bot_nav_ref = m.world.get("wolf_nav")
	var coastal_island:=BoatTravel.Navigation.island_at(cur)
	if coastal_island!=0 and is_instance_valid(m.world) and is_instance_valid(m.world.get("east_rowboat")):
		bot_nav_ref=m.boat_travel.navigation.island_nav(m.world,coastal_island)
	elif is_instance_valid(m.world) and is_instance_valid(m.world.get("east_rowboat")) and cur.x>465 and cur.z>BoatTravel.Coast.BOUNDS.position.y and cur.z<BoatTravel.Coast.BOUNDS.end.y:
		bot_nav_ref=m.boat_travel.navigation.island_nav(m.world,0)
		if goal.x<465:
			goal=Vector3(460,cur.y,clampf(goal.z,BoatTravel.Coast.BOUNDS.position.y+10,BoatTravel.Coast.BOUNDS.end.y-10))
	if facade_route or in_building_3d or (on_mountain_3d and (cur.x < -235.0 and cur.z < -235.0)):
		nav_guided = true
	elif (flat_dist > 3.5 or direct_blocked) and bot_nav_ref != null:
		if bot_nav_ref.has_method("is_built") and not bot_nav_ref.is_built():
			# Malla aun en construccion: esperar parado. Caminar en recta
			# atravesaria casas/muros/rio y abandonar vetaria objetivos validos.
			_stop_bot_motion(m, b)
			return
		var path: Array = b["path"]
		var prev_pgoal: Vector3 = b.get("_path_goal", Vector3.INF) if b.get("_path_goal") is Vector3 else Vector3.INF
		var goal_shifted: bool = prev_pgoal == Vector3.INF or Vector2(goal.x - prev_pgoal.x, goal.z - prev_pgoal.z).length() > 2.5
		# A new destination on the opposite side supersedes the old path
		# immediately. Compare commanded goals, not bends on the same route.
		if goal_shifted and not path.is_empty() and prev_pgoal.is_finite() and float(b["path_timer"]) > 1.2 \
				and previous_waypoint.is_finite() and previous_waypoint != goal:
			var old_dir := Vector2(previous_waypoint.x - cur.x, previous_waypoint.z - cur.z)
			if old_dir.dot(Vector2(goal.x - cur.x, goal.z - cur.z)) < 0.0:
				# Use checked local steering until the next allowed nav query.
				path = []
				b["path"] = path
				b["path_idx"] = 0
				b["_path_goal"] = Vector3.INF
		if float(b["path_timer"]) <= 0.0 or (goal_shifted and float(b["path_timer"]) <= 1.2):
			var _npt := Time.get_ticks_usec()
			b["path"] = bot_nav_ref.find_path(cur, goal)
			if CombatProf.enabled: CombatProf.mark("bot.find_path", _npt)
			b["_path_goal"] = goal
			b["path_idx"] = 0
			b["path_timer"] = 1.8
			path = b["path"]
			if path.is_empty() and flat_dist > 8.0:
				# Antes de quemar el plan, un rodeo: el fallo es de la linea
				# recta, no necesariamente del destino (lago, muro, hueco de
				# la malla). Un intento por objetivo; si tampoco navega,
				# entonces si es inalcanzable.
				var last_det: Vector3 = b.get("_detour_goal", Vector3.INF)
				if not in_building_3d and (last_det == Vector3.INF or Vector2(raw_goal.x - last_det.x, raw_goal.z - last_det.z).length() > 4.0):
					b["_detour_goal"] = raw_goal
					var detour := _bot_nav_detour(m, b, cur, goal, bot_nav_ref)
					if detour != Vector3.INF:
						b["path"] = bot_nav_ref.find_path(cur, detour)
						b["_path_goal"] = detour
						b["path_idx"] = 0
						b["path_timer"] = 1.8
						path = b["path"]
				if path.is_empty():
					_abandon_unreachable_goal(m, b, raw_goal, "path_empty")
					_stop_bot_motion(m, b)
					return
		var pidx := int(b["path_idx"])
		if pidx == 0:
			pidx = _exterior_nav_start(m, cur, path)
		# Si find_path devuelve un unico punto (_nearest_free_cell) que queda
		# MAS LEJOS del objetivo que la posicion actual, el nav esta intentando
		# tirar hacia atras desde el margen de un rio o edificio: ignorar ese
		# retroceso evita el pendulo infinito de 6 m en la orilla.
		if path.size() == 1 and Vector2(path[0].x - goal.x, path[0].z - goal.z).length() >= flat_dist - 0.2:
			pidx = 1
		while pidx < path.size() and Vector2(path[pidx].x - cur.x, path[pidx].z - cur.z).length() < 1.5:
			pidx += 1
		b["path_idx"] = pidx
		if pidx < path.size():
			next_goal = path[pidx]
			nav_guided = true
	# Agua somera: vadeable (mas lento, como un humano). Agua profunda: solo se
	# cruza si hay puente/piso encima; si no, rodear o abandonar el objetivo.
	var depth_cur := 0.0
	var depth_next := 0.0
	var depth_ahead := 0.0
	var ahead_xz := next_goal
	if not in_building_3d and m.world != null and m.world.has_method("get_river_depth_at"):
		depth_cur = float(m.world.get_river_depth_at(cur))
		depth_next = float(m.world.get_river_depth_at(next_goal))
		# La meta puede estar en tierra al otro lado del rio: sondear el tramo
		# inmediato para no internarse en agua profunda tras un destino seco.
		var flat_next := Vector3(next_goal.x - cur.x, 0.0, next_goal.z - cur.z)
		var look := minf(flat_next.length(), 1.4)
		if look > 0.05:
			var probe := cur + flat_next.normalized() * look
			depth_ahead = float(m.world.get_river_depth_at(probe))
			if depth_ahead > depth_next:
				ahead_xz = probe
	var deep_now: bool = depth_cur > m.FORD_MAX_DEPTH
	if not in_building_3d and (depth_next > m.FORD_MAX_DEPTH or (not nav_guided and depth_ahead > m.FORD_MAX_DEPTH)) and depth_cur <= m.FORD_MAX_DEPTH:
		var surf_y := _ground_y(m, ahead_xz.x, ahead_xz.z, cur.y)
		var ty := 0.375
		if m.world.has_method("_get_exact_ground_y"):
			ty = m.world._get_exact_ground_y(ahead_xz.x, ahead_xz.z) - 0.025
		if surf_y - ty < 0.5:
			_stop_bot_motion(m, b)
			b["path"] = []
			b["_water_block_count"] = int(b.get("_water_block_count", 0)) + 1
			if int(b["_water_block_count"]) >= 2:
				# Orilla equivocada != destino inalcanzable: un rodeo por el
				# flanco (puente/vado) antes de vetar el sitio para siempre.
				var last_det2: Vector3 = b.get("_detour_goal", Vector3.INF)
				if not in_building_3d and (last_det2 == Vector3.INF or Vector2(raw_goal.x - last_det2.x, raw_goal.z - last_det2.z).length() > 4.0):
					b["_detour_goal"] = raw_goal
					var detour2 := _bot_nav_detour(m, b, cur, goal, bot_nav_ref)
					if detour2 != Vector3.INF:
						b["path"] = bot_nav_ref.find_path(cur, detour2)
						b["_path_goal"] = detour2
						b["path_idx"] = 0
						b["path_timer"] = 1.8
						b["_water_block_count"] = 0
						return
				b["_water_block_count"] = 0
				_abandon_unreachable_goal(m, b, raw_goal, "deep_water")
			return
	else:
		# Fuera del bloqueo de orilla (rodeando, en tierra o ya cruzando): cada
		# encuentro con agua profunda empieza con el contador a cero.
		b["_water_block_count"] = 0
	var to_next := Vector3(next_goal.x - cur.x, 0.0, next_goal.z - cur.z)
	var d := to_next.length()
	var vertical_ladder := in_building_3d and d < .25 and absf(next_goal.y-cur.y) > .3 and not _bot_tower_at(m, cur).is_empty()
	if d < 0.05 or vertical_ladder:
		_stop_bot_motion(m, b)
		if in_building_3d and absf(next_goal.y-cur.y) > .05 and not _bot_tower_at(m, cur).is_empty():
			cur.x = move_toward(cur.x, next_goal.x, delta*3.2)
			cur.z = move_toward(cur.z, next_goal.z, delta*3.2)
			cur.y = move_toward(cur.y, next_goal.y, delta*3.2)
			proxy.global_position = cur
			proxy.set_meta("saved_pos", cur)
			proxy.set_meta("moving", true)
			b["pos"] = cur
			b["anim"] = preload("res://scripts/LadderClimbAnimation.gd").NAME
			b["crouching"] = false
			b["is_aiming"] = false
			var tower := _bot_tower_at(m, cur)
			var center: Vector3 = tower.get("center",cur)
			var inward := center-cur
			if Vector2(inward.x,inward.z).length() > .01:
				b["rot"] = atan2(-inward.x,-inward.z)
				proxy.rotation.y = float(b["rot"])
			b["last_move_pos"] = cur
			b["stuck_timer"] = 0.0
		return
	var dir := to_next / d
	# Sumar repulsion suave de bloqueadores cercanos solo en exterior libre:
	# dentro de edificios, escaleras o umbrales de puerta empujaria contra el marco.
	if not in_building_3d and not facade_route and m.world != null and m.world.has_method("get_wildlife_avoidance_vector_at"):
		b["avoid_t"] = float(b.get("avoid_t", 0.0)) - delta
		if float(b["avoid_t"]) <= 0.0:
			b["avoid_t"] = 0.15
			b["_avoid"] = m.world.get_wildlife_avoidance_vector_at(cur)
		var av: Vector3 = b.get("_avoid", Vector3.ZERO)
		av.y = 0.0
		if av.length_squared() > 0.001:
			dir = (dir + av.normalized() * 0.55).normalized()
	# Suavizado de rumbo y aceleracion: en giros > ~75° (p.ej. darse la vuelta
	# para huir de un animal) asentar el rumbo directo evita que sm + (dir - sm)
	# se anule o siga apuntando hacia la amenaza al normalizarse.
	var sm: Vector3 = b.get("_mdir", Vector3.ZERO)
	if sm.length_squared() < 0.001 or sm.dot(dir) < 0.25:
		sm = dir
	else:
		var turn_rate := 18.0 if in_building_3d else 10.0
		sm = (sm + (dir - sm) * minf(1.0, delta * turn_rate)).normalized()
	b["_mdir"] = sm
	var on_stair_segment: bool = in_building_3d and absf(next_goal.y - cur.y) > 0.25
	# Gestion de estamina como en PlayerController: fuera de combate/huida,
	# cuando la energia cae a <=12 pasa a caminar hasta recuperar >=45, evitando
	# que corran con energia 0 (lo que multiplicaba x1.875 el desgaste de sueno).
	var in_urgent_chase: bool = b.get("aggro_target") != null or m._bot_active_predator(b) != null or m._sensed_node(b, "_s_foe") != null or float(b.get("flee_until", 0.0)) > 0.0
	var cur_energy := float(b.get("energy", 100.0))
	if cur_energy <= 12.0 and not in_urgent_chase:
		b["_stamina_recover"] = true
	elif cur_energy >= 45.0 or in_urgent_chase:
		b["_stamina_recover"] = false
	if anim_name == "run" and bool(b.get("_stamina_recover", false)):
		anim_name = "walk"
		speed = minf(speed, 3.8)
	# Match the player's crouched gait (2 m/s). Tactical callers may still
	# request run/4-6.5 m/s while keeping crouching set; never sprint in that pose.
	var crouched_move := bool(b.get("crouching", false))
	if crouched_move:
		speed = minf(speed, 2.0)
		anim_name = "walk"
	var base_spd := maxf(speed, 6.2) if (anim_name == "run" and not on_stair_segment) else speed
	var eff_speed := minf(base_spd, 3.2) if on_stair_segment else base_spd
	var wading := GameConst.wading_depth(m.world, cur, depth_cur) if depth_cur > 0.02 else 0.0
	if wading > 0.0:
		anim_name = "walk"
		eff_speed = minf(speed, GameConst.CHARACTER_WALK_SPEED) * GameConst.wading_speed_factor(wading)
	# A la cintura el bot nada como el jugador: animacion de crawl y el cuerpo
	# sube a la lamina en vez de caminar por el fondo.
	var boating := b.has("_boat_journey") or bool(b.get("sitting", false))
	var swim_now := bool(b.get("_swim", false))
	swim_now = wading > 0.55 and not boating if swim_now else wading >= 0.8 and not boating
	b["_swim"] = swim_now
	if swim_now:
		anim_name = "swim"
	# Sobrepeso: frena igual que al jugador humano (walk * (1 - carry * 0.2))
	var carry_ratio = m._bot_carry_ratio(b)
	if carry_ratio > 0.0:
		eff_speed *= 1.0 - carry_ratio * 0.2
	var cur_spd := float(b.get("_speed", 0.0))
	if crouched_move or wading > 0.0:
		cur_spd = minf(cur_spd, eff_speed)
	if anim_name == "run" and not on_stair_segment and cur_spd < 3.8:
		cur_spd = 3.8
	var spd := move_toward(cur_spd, eff_speed, delta * 15.0)
	b["_speed"] = spd
	var step := minf(spd * delta, d)
	var chosen_dir := dir if in_building_3d else (sm if sm.length_squared() > 0.001 else dir)
	var new_pos := cur + chosen_dir * step
	# Helado no se adentra en agua fria: solo puede salir a lo somero o usar
	# los vados de carretera (~0.45 m); internarse mas hondo es suicida.
	var freeze_wet_limit := -1.0
	if not in_building_3d and m.world != null and m.world.has_method("get_river_depth_at"):
		# El escape comprometido ya elige una salida mas somera; si el fondo
		# sube unos centimetros antes de la orilla, el veto termico no debe
		# convertir ese unico paso en una trampa mortal dentro del cauce.
		if str(b.get("_act", "")) != "water_escape" and not b.has("_water_escape"):
			freeze_wet_limit = m._bot_cold_water_limit(b, depth_cur)
	var front_blocked := false if on_stair_segment else _is_step_blocked(m, cur, new_pos, deep_now)
	var step_diag: Dictionary = m._last_step_block_diag.duplicate(true) if front_blocked else {}
	if not front_blocked and freeze_wet_limit >= 0.0 and float(m.world.get_river_depth_at(new_pos)) > freeze_wet_limit:
		front_blocked = true
		step_diag = {"branch": "cold_water_limit", "from": cur, "to": new_pos,
			"depth_from": depth_cur, "depth_to": float(m.world.get_river_depth_at(new_pos)), "limit": freeze_wet_limit}
	# Una puerta cerrada no es un muro: si el paso choca y hay una puerta
	# cerrada al alcance, el bot la abre como un jugador y repatha ya libre.
	if front_blocked and m.world != null and m.world.has_method("bot_try_open_door_at") and m.world.bot_try_open_door_at(cur):
		b["path"] = []
		b["path_timer"] = 0.0
		_stop_bot_motion(m, b)
		return
	# Si el paso frontal choca contra un obstaculo/agua, tantear angulos libres
	# A bot already in a clearance margin also needs the steering probes.
	# Each candidate still has to clear the core, walls, water and all margins.
	if front_blocked and not _is_pos_blocked(m, cur, -0.45, deep_now):
		var sign_pref := float(b.get("avoid_sign", 1.0))
		var steered := false
		var candidates := PackedVector3Array()
		for deg in [28.0, -28.0, 56.0, -56.0, 88.0, -88.0, 125.0, -125.0]:
			candidates.append(dir.rotated(Vector3.UP, deg_to_rad(deg * sign_pref)))
		if step_diag.get("branch", "") == "pos_blocked_margin" and m.world.has_method("bot_margin_tangents"):
			candidates.append_array(m.world.bot_margin_tangents(cur, 0.42))
		for cand_dir in candidates:
			var cand_pos := cur + cand_dir * step
			if not _is_step_blocked(m, cur, cand_pos, deep_now) \
					and (freeze_wet_limit < 0.0 or float(m.world.get_river_depth_at(cand_pos)) <= freeze_wet_limit):
				chosen_dir = cand_dir
				new_pos = cand_pos
				steered = true
				front_blocked = false
				break
		if not steered:
			# Bloqueado en todas direcciones: invertir sentido de rodeo y recalcular ruta tras enfriamiento
			b["avoid_sign"] = -sign_pref
			b["path"] = []
			b["path_timer"] = maxf(float(b["path_timer"]), 0.8)
	# Si todos los tanteos fallan, no aplicar el paso frontal que ya sabemos
	# bloqueado. Conservar el detector de atasco para que busque otra ruta.
	if not step_diag.is_empty():
		# A successful sideways probe can still oscillate forever against the
		# same wall. Preserve the original obstacle even when steering moves.
		step_diag["t"] = Time.get_unix_time_from_system()
		step_diag["act"] = str(b.get("_act", ""))
		step_diag["waypoint"] = next_goal
		step_diag["raw_goal"] = raw_goal
		step_diag["steered"] = not front_blocked
		b["_last_step_block"] = step_diag
	if front_blocked:
		new_pos = cur
	elif anim_name == "run" and not in_building_3d and m.world != null and m.world.has_method("get_river_depth_at"):
		# The first step off the bank starts dry; check the actual (possibly
		# steered) landing point before committing a sprint into the water.
		var landing_depth := GameConst.wading_depth(m.world, new_pos, float(m.world.get_river_depth_at(new_pos)))
		if landing_depth > 0.0:
			anim_name = "walk"
			var wet_speed := minf(speed, GameConst.CHARACTER_WALK_SPEED) * GameConst.wading_speed_factor(landing_depth)
			step = minf(step, wet_speed * (1.0 - carry_ratio * 0.2) * delta)
			new_pos = cur + chosen_dir * step
	var gy := _ground_y(m, new_pos.x, new_pos.z, cur.y)
	# On a listen server the sky probe can see the TOP of a barricade
	# while a grounded actor is stepping out of its padding. The local
	# foot probe reaches only 1.15 m above the actor; stay at the current
	# height if there is no walkable step to that surface.
	if gy > cur.y + 1.15 and not in_building_3d and m.world != null \
			and m.world.has_method("is_bot_blocked_at") and m.world.is_bot_blocked_at(cur, 0.42):
		gy = cur.y
	if front_blocked:
		new_pos.y = cur.y
	elif on_stair_segment or (in_building_3d and absf(next_goal.y - cur.y) > 0.01):
		var t_ramp := clampf(step / maxf(d, 0.01), 0.0, 1.0)
		var ramp_y := lerpf(cur.y, next_goal.y, t_ramp)
		new_pos.y = ramp_y if absf(gy - ramp_y) > 0.4 else (maxf(gy, ramp_y) if next_goal.y > cur.y else minf(gy, ramp_y))
	elif in_building_3d and cur.y > 1.8 and gy < cur.y - .4:
		new_pos.y = cur.y
	else:
		new_pos.y = gy
		if swim_now and m.world != null and m.world.has_method("get_river_surface_y_at"):
			new_pos.y = maxf(gy, float(m.world.get_river_surface_y_at(new_pos)) - 1.42)
	proxy.global_position = new_pos
	proxy.set_meta("saved_pos", new_pos)
	b["pos"] = new_pos
	# La animación lateral y la velocidad reflejan el paso REAL, incluyendo
	# desvíos por obstáculos y la frenada al llegar al objetivo.
	var displacement := new_pos - cur
	var moved := displacement.length_squared() > 0.000001
	var flat_displacement := Vector3(displacement.x, 0.0, displacement.z)
	# La aceleración controla X/Z: un ajuste vertical al suelo o una escalera
	# no puede convertirse en velocidad horizontal extra en el siguiente tick.
	b["_speed"] = flat_displacement.length() / maxf(delta, 0.001)
	b["_mdir"] = flat_displacement.normalized()
	var target_yaw := atan2(-chosen_dir.x, -chosen_dir.z)
	if not moved:
		target_yaw = float(b["rot"])
	if absf(angle_difference(float(b["rot"]), target_yaw)) > 1.2:
		b["rot"] = target_yaw
	else:
		b["rot"] = lerp_angle(float(b["rot"]), target_yaw, minf(1.0, delta * 15.0))
	proxy.rotation.y = float(b["rot"])
	var climbing_stairs_now: bool = on_stair_segment or (in_building_3d and absf(new_pos.y - cur.y) > delta * 0.16)
	# Same selection as PlayerController: stairs clip ascending; normal
	# locomotion descending, with the existing armed/torch/rod walk variants.
	var stair_clip := new_pos.y-cur.y > delta*.04 and not bool(b.get("has_rifle",false)) and str(b.get("held_item","")) not in ["Antorcha","Caña de pescar"]
	b["anim"] = ("stairs" if stair_clip else "walk") if climbing_stairs_now else anim_name
	if not moved:
		_stop_bot_motion(m, b)
	proxy.set_meta("crouching", bool(b.get("crouching", false)))
	proxy.set_meta("prone", bool(b.get("prone", false)))
	proxy.set_meta("sprinting", moved and anim_name == "run" and not climbing_stairs_now)
	proxy.set_meta("moving", moved)
	# Ledger de acercamiento por objetivo: "best" es la menor distancia lograda
	# y "grace" cuenta ventanas seguidas sin mejorarla. Un tropiezo de 2-6 s en
	# un viaje de 500 m no prueba que el destino sea inalcanzable — el veto solo
	# procede tras DOS ventanas sin nuevo acercamiento.
	var gp: Dictionary = b.get("_goal_prog", {})
	if gp.get("g") != raw_goal:
		gp = {"g": raw_goal, "best": INF, "grace": 0}
		b["_stuck_count"] = 0
		b["_water_block_count"] = 0
	var _goal_dist_now := cur.distance_to(raw_goal)
	if _goal_dist_now < float(gp.get("best", INF)) - 6.0:
		gp["best"] = _goal_dist_now
		gp["grace"] = 0
	b["_goal_prog"] = gp
	# Deteccion real de atasco: mide el avance 3D acumulado durante la ventana
	# completa de 2.0 s (incluyendo ascenso vertical en escaleras).
	b["stuck_timer"] = float(b["stuck_timer"]) + delta
	if float(b["stuck_timer"]) >= 2.0:
		var last_pos: Vector3 = b.get("last_move_pos", cur)
		var window_moved: float = new_pos.distance_to(last_pos)
		b["last_move_pos"] = new_pos
		b["stuck_timer"] = 0.0
		if window_moved < 0.75:
			b["_stuck_count"] = int(b.get("_stuck_count", 0)) + 1
			var level := int(b["_stuck_count"])
			if level == 1:
				var side := Vector3(-chosen_dir.z, 0.0, chosen_dir.x) * float(b.get("avoid_sign", 1.0))
				var detour := _sanitize_ground_point(m, cur + side * 4.5)
				b["path"] = [detour]
				b["path_idx"] = 0
			elif level == 2:
				b["avoid_sign"] = -float(b.get("avoid_sign", 1.0))
				b["path"] = []
				b["path_timer"] = 0.0
			else:
				b["_stuck_count"] = 0
				gp["grace"] = int(gp.get("grace", 0)) + 1
				if int(gp["grace"]) >= 2:
					gp["grace"] = 0
					_abandon_unreachable_goal(m, b, raw_goal, "stuck_window")
				else:
					b["path"] = []
					b["path_timer"] = 0.0
		else:
			b["_stuck_count"] = 0
	# Detector de oscilacion (macro-progreso 3D cada 6 s): usa distancia 3D para
	# que subir escaleras en zigzag (donde X/Z vuelve al mismo rellano un piso
	# mas arriba) nunca se confunda con un bucle en el sitio.
	b["macro_timer"] = float(b.get("macro_timer", 0.0)) + delta
	if not b.has("macro_pos"):
		b["macro_pos"] = cur
	if float(b["macro_timer"]) >= 6.0:
		var mpos: Vector3 = b.get("macro_pos", cur)
		var macro_moved: float = new_pos.distance_to(mpos)
		b["macro_pos"] = new_pos
		b["macro_timer"] = 0.0
		if macro_moved < 3.0 and cur.distance_to(raw_goal) > 4.0:
			b["avoid_sign"] = -float(b.get("avoid_sign", 1.0))
			gp["grace"] = int(gp.get("grace", 0)) + 1
			if int(gp["grace"]) >= 2:
				gp["grace"] = 0
				_abandon_unreachable_goal(m, b, raw_goal, "macro_oscillation")
			else:
				b["path"] = []
				b["path_timer"] = 0.0

func _bot_prefers_dry_nav(m, b: Dictionary) -> bool:
	if not m._bot_cold_water_guard(b):
		return false
	# Mild thermal recovery can use a short weighted ford. Near hypothermia
	# use the dry graph even when heading to heat: otherwise each completed
	# escape immediately replans through the same channel. Road fords remain
	# open in the dry graph too.
	var st: SurvivalStats = b.get("vstats")
	return st == null or st.wetness < 0.30 or m._bot_cold_disengage_temp_reached(b) \
		or str(b.get("_act", "")) not in ["rest", "fire_rescue", "cold_escape"]
