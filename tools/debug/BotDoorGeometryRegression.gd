extends SceneTree

const CityBlock = preload("res://scripts/CityBlock.gd")
const CityExpansion = preload("res://scripts/CityExpansion.gd")

class Village extends "res://scripts/Main.gd":
	func _ready() -> void: pass
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass

var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func check_building_index(manager: SurvivorBotManager) -> void:
	var village := Village.new()
	root.add_child(village)
	manager.world = village
	var center := Vector3(160, 0, 60)
	var door := center + Vector3.BACK * 4
	village._register_wildlife_blocker(center + Vector3.LEFT * 18, 2.0)
	check(manager._nearest_door_portal(door).is_empty(), "A tree is not a doorway")
	var index := village._register_wildlife_blocker(center, 6.0)
	village.wildlife_blockers[index].merge({"house_bounds": Rect2(156, 56, 8, 8),
		"door_center": door, "door_name": "TestDoor"})
	check(manager._nearest_door_portal(door).get("blocker") == index and manager._wall_between(center, center + Vector3.LEFT * 6),
		"Late house registration preserves the global blocker ID and adds the walls")
	check(manager.CQB.closed_door_muffle(manager, center), "Closed door muffles indoor sounds")
	village._server_door_states["TestDoor"] = true
	check(not manager.CQB.closed_door_muffle(manager, center), "Opening a door updates hearing without adding blockers")
	village.wildlife_blockers = [{"pos": center}, {"pos": door}]
	check(manager._nearest_door_portal(door).is_empty() and not manager._wall_between(center, center + Vector3.LEFT * 6),
		"Replacing a same-size layout leaves no ghost portals or walls")
	manager.world = null
	village.free()

# Isolate the movement contract on an indexed circular blocker. Exercise both
# the AI step validator and its normal steering at 20 Hz.
func check_clearance_escape(village: Village, manager: SurvivorBotManager, actor: Node3D) -> void:
	var start := Vector3(142.58, 0.08, 672.17)
	var centre := start - Vector3.RIGHT * 2.1
	village._register_wildlife_blocker(centre, 2.0)
	check(village.is_bot_blocked_at(start, 0.25), "actor begins inside the steering margin")
	check(manager._is_step_blocked(start, start - Vector3.RIGHT * 0.06), "cannot step deeper into a circle")
	check(not manager._is_step_blocked(start, start + Vector3.RIGHT * 0.06), "can step out of a circle margin")
	check(not manager._is_step_blocked(start, start + Vector3.FORWARD * 0.06), "can follow a circle tangent")
	check(manager._is_step_blocked(start, centre), "circle core remains blocked")

	actor.position = start
	var goal := centre - Vector3(6, 0, 6)
	var state := {"bot_id": 902, "proxy": actor, "path": [], "path_timer": 0.0, "path_idx": 0,
		"rot": 0.0, "stuck_timer": 0.0, "_stuck_count": 0, "avoid_t": 0.0, "avoid_sign": 1.0}
	var min_radius := 1000.0
	for tick in 280:
		manager._move_bot_towards(state, goal, 3.8, 0.05, "walk")
		var dxz := Vector2(actor.position.x - centre.x, actor.position.z - centre.z)
		min_radius = minf(min_radius, dxz.length())
		if actor.position.distance_to(goal) < 0.6:
			break
	check(actor.position.distance_to(goal) < 0.6 and min_radius >= 2.09,
		"normal movement exits the ring and reaches its goal without clipping: pos=%s minimum radius=%.2f" % [actor.position, min_radius])

	# Put a real wall across a geometrically safe outward step.
	var body := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(0.2, 2.4, 2.0)
	shape.shape = box
	body.add_child(shape)
	village.add_child(body)
	body.position = start + Vector3(0.55, 1.0, 0.0)
	await physics_frame
	await physics_frame
	check(manager._is_step_blocked(start, start + Vector3.RIGHT * 0.06)
		and manager._last_step_block_diag.get("branch", "") == "physics_ray", "clearance recovery respects a real collision")
	body.free()

	village._register_wildlife_blocker(start + Vector3.RIGHT * 2.1, 2.0)
	check(manager._is_step_blocked(start, start + Vector3.RIGHT * 0.06),
		"escaping one circle cannot enter an overlapping obstacle")
	check(not manager._is_step_blocked(start, start + Vector3.FORWARD * 0.06),
		"the common tangent remains available between two circles")

	actor.position = start
	state = {"bot_id": 902, "proxy": actor, "path": [], "path_timer": 0.0, "path_idx": 0,
		"rot": 0.0, "stuck_timer": 0.0, "_stuck_count": 0, "avoid_t": 0.0}
	var target := start - Vector3.RIGHT * 8.0
	for tick in 200:
		manager._move_bot_towards(state, target, 3.8, 0.05, "walk")
		if actor.position.distance_to(target) < 0.6:
			break
	check(actor.position.distance_to(target) < 0.6, "steering finds the exact common tangent between two circles")

# The live "military:159:680" location fixes the generated wall layout. Carlos
# stood 1.86 m and 2.11 m from adjacent barrier centres in their overlapping
# clearance rings. Use the real server colliders and his original water goal.
func check_military_perimeter_escape(manager: SurvivorBotManager) -> void:
	var world := Village.new()
	root.add_child(world)
	manager.world = world
	world._city_tent_pos = Vector3(159, 0, 680)
	world._find_flat_area_for_city_tent2()
	world._build_city_military_base_perimeter(true)
	await physics_frame
	await physics_frame
	var actor := Node3D.new()
	world.add_child(actor)
	var start := Vector3(142.58, 0.08, 672.17)
	var goal := Vector3(13.15, 0.71, 180.16)
	check(world.is_bot_blocked_at(start, 0.25) and not world.is_bot_blocked_at(start, -0.45),
		"live position lies in production military wall padding")
	for navigator in [null, world._new_nav_pathfinding(), NavPathfinding.new()]:
		world.bot_nav = navigator
		var pathfinder := "listen server, direct"
		if navigator != null:
			if world.net == null:
				world.net = preload("res://tools/debug/SurvivorBotsAndCombatRegression.gd").FakeNet.new()
				world.add_child(world.net)
			navigator.build(world.wildlife_blockers, [])
			pathfinder = "GDScript" if navigator is NavPathfinding else navigator.get_class()
		actor.position = start
		var state := {"bot_id": 902, "proxy": actor, "path": [], "path_timer": 0.0, "path_idx": 0,
			"rot": 0.0, "stuck_timer": 0.0, "_stuck_count": 0, "avoid_t": 0.0, "avoid_sign": 1.0, "_act": "drink"}
		var highest := actor.position.y
		var min_outside := INF
		var distance_closed := 0.0
		for tick in 180:
			manager._move_bot_towards(state, goal, 6.2, 0.05, "run")
			var local := (actor.position - world._city_tent_pos).rotated(Vector3.UP, -deg_to_rad(world.CITY_TENT_YAW))
			highest = maxf(highest, actor.position.y)
			min_outside = minf(min_outside, local.z)
			distance_closed = start.distance_to(goal) - actor.position.distance_to(goal)
			if distance_closed >= 10.0:
				break
		print("Carlos at military perimeter (%s): %.2f m closer to water" % [pathfinder, distance_closed])
		check(distance_closed >= 10.0 and min_outside >= 14.02 and highest < 0.15,
			"Carlos moves toward water on the original side of the barricades: %s" % actor.position)
	world.free()

func run() -> void:
	var manager := SurvivorBotManager.new()
	root.add_child(manager)
	check_building_index(manager)
	for i in range(CityBlock.BUILDINGS.size()):
		var building: Dictionary = CityBlock.BUILDINGS[i]
		var origin: Vector3 = CityExpansion.CENTER + building.position
		var yaw := float(building.yaw)
		var hinge: Vector3 = building.get("door_position", Vector3(-0.85,0.12,6.08))
		var size: Vector3 = building.get("door_size", Vector3(1.7,2.8,0.12))
		var center_x := hinge.x + size.x * 0.5
		# Use the actual entrance waypoint followed by bots, with rotated houses
		# and the high-rise's wider door included. Door.position is its hinge.
		var outside := origin + Vector3(0.15, 0.12, 8.3).rotated(Vector3.UP, yaw)
		var inside := origin + Vector3(0.15, 0.12, 4.6).rotated(Vector3.UP, yaw)
		check(not manager._wall_between(outside, inside), building.id + " entrance is a clear passage")
		for side in [-1.0, 1.0]:
			var wall_x: float = center_x + side * (size.x * 0.5 + 0.3)
			outside = origin + Vector3(wall_x,0.12,8.3).rotated(Vector3.UP,yaw)
			inside = origin + Vector3(wall_x,0.12,4.6).rotated(Vector3.UP,yaw)
			check(manager._wall_between(outside, inside), building.id + " adjacent facade stays blocked (side %s)" % side)
	var village := Village.new()
	root.add_child(village)
	village.nav = NavPathfinding.new()
	village._register_server_house_blockers()
	manager.world = village
	var door := Vector3(42.15, 0, 31)
	var inside := Vector3(42, 0, 26)
	var outside := door + Vector3(0, 0, 0.95)
	var actor := Node3D.new()
	village.add_child(actor)
	actor.position = inside
	var crossings := 0
	var state := {"bot_id": 904, "proxy": actor, "path": [], "path_timer": 0.0, "path_idx": 0,
		"rot": 0.0, "stuck_timer": 0.0, "_stuck_count": 0}
	for i in 160:
		var was_inside := village._is_player_in_house(actor.position)
		manager._move_bot_towards(state, outside, 3.8, 0.1, "walk")
		if was_inside != village._is_player_in_house(actor.position):
			crossings += 1
	check(Vector2(actor.position.x-outside.x, actor.position.z-outside.z).length() < 0.4 and crossings == 1,
		"bot reaches the outdoor destination beside the door without re-entering (at %s; crossings=%d)" % [actor.position, crossings])
	await check_clearance_escape(village, manager, actor)
	village.free()
	await check_military_perimeter_escape(manager)
	manager.free()
	print("BotDoorGeometryRegression failures=", failures)
	quit(1 if failures else 0)
