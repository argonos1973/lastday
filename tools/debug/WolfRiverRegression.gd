extends SceneTree

class World extends Node3D:
	var nav := NavPathfinding.new()
	var no_route := false
	var coastal_path_calls := 0
	func find_path_wildlife(start: Vector3, goal: Vector3) -> Array:
		return [] if no_route else nav.find_path(start, goal)
	func find_path_tamed_wolf(_start: Vector3, goal: Vector3) -> Array:
		coastal_path_calls += 1
		return [goal]
	func clamp_tamed_wolf_position(pos: Vector3) -> Vector3:
		return Vector3(clampf(pos.x,-GameConst.WORLD_LIMIT,2000.0),pos.y,clampf(pos.z,-GameConst.WORLD_LIMIT,GameConst.WORLD_LIMIT_Z))
	func is_wildlife_allowed_at(pos: Vector3) -> bool:
		return not no_route and not nav.is_cell_blocked(nav.world_to_grid(pos))
	func _get_exact_ground_y(_x: float, _z: float) -> float:
		return 0.0

class Wolf extends WildlifeController:
	func _play_wolf_sound(_kind: String) -> void:
		pass
	func _update_wolf_sounds(_delta: float) -> void:
		pass

var failures := 0
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world := World.new()
	root.add_child(world)
	current_scene = world
	# A small river outside the old +/-182 m navigation coverage.
	world.nav.build([], [{"center": Vector3(300, 0, 0), "size": Vector2(40, 8), "yaw": 25.0}])
	var start := Vector3(300, 0, -15)
	var goal := Vector3(300, 0, 15)
	var path := world.nav.find_path(start, goal)
	check(path.size() > 1, "River requires a detour beyond the old grid boundary")
	var previous := start
	for point in path:
		check(world.nav._is_path_clear(previous, point), "Smoothed route crossed a blocked river cell")
		previous = point
	check(previous.distance_to(goal) < 3.0, "Detour reaches the far bank")
	var player := Node3D.new()
	world.add_child(player)
	player.position = goal
	var wolf := Wolf.new()
	world.add_child(wolf)
	wolf.set_process(false)
	wolf.animal_type = "wolf"
	wolf.move_speed = 2.0
	wolf._wolf_hunger = 90.0
	wolf._player = player
	wolf.patrol_points = [start, start + Vector3(5, 0, 0)]
	wolf.position = start
	for frame in range(900):
		wolf._process(1.0 / 30.0)
		check(world.is_wildlife_allowed_at(wolf.position), "Chasing wolf entered the river")
		if wolf.position.distance_to(player.position) < 4.1:
			break
	check(wolf.position.distance_to(player.position) < 4.1, "Wolf must complete the detour and reach the player")
	check(wolf._chase_cooldown == 0.0, "River must not make the wolf abandon pursuit")
	# Reproject a target inside water to a safe shore, including same-cell cases.
	var water_goal := Vector3(300, 0, 0)
	path = world.nav.find_path(wolf.position, water_goal)
	check(not path.is_empty() and world.is_wildlife_allowed_at(path.back()), "Water goal must end on land")
	wolf.position = water_goal
	for frame in range(300):
		if not wolf._escape_if_trapped(1.0 / 30.0):
			break
	check(world.is_wildlife_allowed_at(wolf.position), "Trapped wolf must walk to a stable shore target")
	# A disconnected bank must return a partial path, never a water shortcut.
	world.nav.build([], [{"center": Vector3.ZERO, "size": Vector2(1200, 12), "yaw": 0.0}])
	path = world.nav.find_path(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check(not path.is_empty() and path.back().z < 0.0, "Disconnected target must stop on reachable shore")
	var runner := Wolf.new()
	world.add_child(runner)
	runner.set_process(false)
	runner.animal_type = "wolf"
	runner.move_speed = 2.0
	runner._wolf_hunger = 95.0
	runner.position = Vector3(0, 0, -11)
	runner.patrol_points = [Vector3(0, 0, 30), Vector3(30, 0, -25)]
	runner._wander_timer = 60.0
	runner._process(1.0 / 30.0)
	check(runner.target_index == 1, "Patrol skips a waypoint on a disconnected bank instead of camping at the partial endpoint")
	var threat := Vector3(0, 0, -25)
	runner.flee_from_gunshot(threat, 50.0)
	var crossed := false
	for frame in range(180):
		runner._process(1.0 / 30.0)
		crossed = crossed or runner.position.z > 0.0 or not world.is_wildlife_allowed_at(runner.position)
	var escaped := runner.position.distance_to(threat)
	check(escaped > 24.0, "A shot towards the river sends the wolf along its own bank")
	for frame in range(150):
		runner._process(1.0 / 30.0)
		crossed = crossed or runner.position.z > 0.0 or not world.is_wildlife_allowed_at(runner.position)
	check(runner.position.distance_to(threat) >= escaped - 1.0, "Wolf does not immediately return to the blocked patrol target after panic")
	check(not crossed, "Escape stays on the reachable side for the entire run")
	runner.position = Vector3(0, 0, -11)
	player.position = Vector3(0, 0, -155)
	runner._wolf_eating_timer = 7.0
	runner.take_damage(5.0, false, player)
	for frame in range(120):
		runner._process(1.0 / 30.0)
	check(runner._state == "flee" and absf(runner.position.x) > 10.0 and runner.position.z < 0.0, "A distant confirmed hit interrupts feeding and triggers same-bank flight")
	runner.free()
	player.position = Vector3(0, 0, 20)
	wolf.position = Vector3(0, 0, -20)
	wolf._current_path.clear()
	wolf._path_recalc_timer = 0.0
	wolf._reach_check_timer = 0.0
	var initial_distance := wolf.position.distance_to(player.position)
	for frame in range(90):
		wolf._process(1.0 / 30.0)
	check(wolf._state == "retreat" and wolf._chase_cooldown > 0.0, "Wolf abandons an unreachable player")
	check(wolf._chase_target == null, "Retreat clears the chase target")
	check(wolf.position.distance_to(player.position) > initial_distance + 5.0, "Wolf moves away instead of waiting at the shore")
	check(world.is_wildlife_allowed_at(wolf.position) and wolf.position.z < 0.0, "Retreating wolf stays on reachable land")
	player.position = wolf.position + Vector3(8, 0, 0)
	wolf._process(1.0 / 30.0)
	check(wolf._state == "retreat", "Wolf must not immediately chase again during retreat")
	for frame in range(900):
		wolf._process(1.0 / 30.0)
		if wolf.position.distance_to(player.position) < 4.1:
			break
	check(wolf.position.distance_to(player.position) < 4.1, "Wolf resumes pursuit when the player returns to reachable land")
	# Bot nav (road_test): una carretera que cruza el rio abre un vado en el grid
	# — el pathing cruza por el corredor en vez de parar en la orilla.
	var bot_nav := NavPathfinding.new()
	var river_seg: Array = [{"center": Vector3.ZERO, "size": Vector2(1200, 12), "yaw": 0.0}]
	bot_nav.build([], river_seg)
	var blocked_path: Array = bot_nav.find_path(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check(not blocked_path.is_empty() and blocked_path.back().z < 0.0, "Sin vado el rio sigue siendo infranqueable")
	bot_nav.build([], river_seg, func(p: Vector3) -> bool: return absf(p.x) < 3.0)
	var ford_path: Array = bot_nav.find_path(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check(not ford_path.is_empty(), "El vado debe producir una ruta")
	if not ford_path.is_empty():
		check(ford_path.back().distance_to(Vector3(0, 0, 20)) < 3.0, "La ruta del vado alcanza la otra orilla")
		var fp_prev := Vector3(0, 0, -20)
		for fp in ford_path:
			check(bot_nav._is_path_clear(fp_prev, fp), "La ruta del vado no pisa celdas bloqueadas")
			fp_prev = fp
		check(ford_path.back().z > 6.0, "El cruce termina al otro lado del rio")
	# Un vado lejano igualmente conecta las orillas (detour hasta la carretera).
	bot_nav.build([], river_seg, func(p: Vector3) -> bool: return absf(p.x - 200.0) < 3.0)
	ford_path = bot_nav.find_path(Vector3(0, 0, -20), Vector3(0, 0, 20))
	check(not ford_path.is_empty() and ford_path.back().z > 6.0, "Ruta desvia hasta el vado lejano y cruza")
	# A wild land wolf must not patrol the sandy beach. Its mainland clamp keeps
	# the target west of the coastal strip; a tamed wolf may still cross it with
	# the stitched owner-following route.
	var beach_wolf := Wolf.new()
	world.add_child(beach_wolf)
	beach_wolf.set_process(false)
	beach_wolf.animal_type = "wolf"
	beach_wolf.position = Vector3(100, 0, 1162)
	var beach_target := Vector3(502, 0, 1140)
	check(beach_wolf._clamp_movement_position(beach_target).x <= GameConst.WORLD_LIMIT,
		"Wild wolves stay off the sandy beach")
	beach_wolf._request_path(beach_wolf.position, beach_target)
	check(world.coastal_path_calls == 0, "Wild wolves do not use the coastal beach route")
	beach_wolf.tamed_to = "owner"
	var coastal_route: Array = beach_wolf._request_path(beach_wolf.position, beach_target)
	check(world.coastal_path_calls == 1 and not coastal_route.is_empty() and coastal_route.back() == beach_target,
		"Tamed wolves keep the stitched coastal route")
	beach_wolf.free()
	# Door updates must also reach the native path search.
	var door := Node3D.new()
	world.add_child(door)
	var blockers := [{"pos": Vector3.ZERO, "radius": 4.0, "barn_door_always_open": true, "house_bounds": Rect2(-4, -4, 8, 8)}]
	world.nav.build(blockers, [])
	var center := world.nav.world_to_grid(Vector3.ZERO)
	check(world.nav._search.is_point_solid(center), "Closed building blocks path search")
	world.nav.update_door_cache(blockers, func(_p, _b): return false, func(_p, _b): return true, Callable())
	check(not world.nav._search.is_point_solid(center), "Open doorway updates path search")
	world.nav.update_door_cache([], func(_p, _b): return false, func(_p, _b): return false, Callable())
	check(world.nav._search.is_point_solid(center), "Closed doorway restores path obstacle")
	world.nav.build([], [])
	wolf.position = Vector3.ZERO
	player.position = Vector3(0, 3, 0)
	wolf._state = "patrol"
	wolf._chase_cooldown = 0.0
	var retreat := wolf._wolf_ai(1.0 / 30.0)
	check(wolf._state == "retreat" and retreat["target"].distance_to(wolf.position) > 20.0, "Wolf retreats from an elevated player, even directly overhead")
	for frame in range(90):
		wolf._process(1.0 / 30.0)
	check(wolf.position.distance_to(player.position) > 8.0, "Elevated player triggers sustained retreat, not a one-frame turn")
	wolf._chase_cooldown = 0.0
	wolf._state = "chase_player"
	wolf._reach_check_timer = 0.0
	wolf._attack_cooldown = 0.0
	player.position = wolf.position + Vector3(2, 0, 0)
	world.no_route = true
	wolf._wolf_ai(1.0 / 30.0)
	check(wolf._state == "retreat", "Empty route triggers retreat even within attack range")
	check(wolf._attack_cooldown == 0.0, "Wolf must not attack an unreachable nearby player")
	# Spawn protection must drop a proxy even mid-chase: the timer only covers
	# real gameplay now (refreshed on the client's first position sync), so a
	# wolf camping the spawn cannot maul a player still on the loading screen.
	var proxy := Node3D.new()
	world.add_child(proxy)
	proxy.add_to_group("net_player_proxy")
	proxy.set_meta("peer_id", 99)
	proxy.set_meta("has_real_pos", true)
	proxy.set_meta("protection_timer", 30.0)
	proxy.position = wolf.position + Vector3(5, 0, 0)
	world.no_route = false
	wolf._player = proxy
	wolf._state = "patrol"
	wolf._chase_cooldown = 0.0
	wolf._attack_cooldown = 0.0
	wolf._wolf_ai(1.0 / 30.0)
	check(wolf._state != "chase_player", "Spawn-protected proxy must not be chased, even mid-lock")
	proxy.set_meta("protection_timer", 0.0)
	wolf._chase_cooldown = 0.0
	wolf._attack_cooldown = 0.0
	wolf._wolf_ai(1.0 / 30.0)
	check(wolf._state == "chase_player", "Expired protection makes the proxy attackable again")
	proxy.free()
	world.free()
	if failures == 0:
		print("PASS: river detour, full-map coverage, safe shores, retreat from unreachable players and pursuit after cooldown")
	quit(1 if failures else 0)
