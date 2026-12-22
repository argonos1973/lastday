extends SceneTree

class World extends Node3D:
	func _get_exact_ground_y(x: float, _z: float) -> float:
		# East of the shore the sea bed sits metres below the water surface.
		return -8.0 if x > 500.0 else 12.0

class Bird extends BirdController:
	func _build_bird() -> void:
		_bird_root = Node3D.new()
		add_child(_bird_root)
	func _build_hitbox() -> void:
		pass

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	seed(GameConst.WORLD_SEED)
	var world := World.new()
	root.add_child(world)
	current_scene = world
	# Two flockmates on the same tiny loop; both must regenerate identical routes
	var birds: Array[Bird] = []
	for index in range(2):
		var bird := Bird.new()
		world.add_child(bird)
		bird.set_flock_id(7)
		var offset := Vector3.BACK * index * 4
		bird.setup([offset, Vector3(8, 0, 0) + offset])
		bird._drink_cooldown = 99999.0
		birds.append(bird)
	# Flockmates have different speeds and offsets. Compare the same
	# generation, not whichever waypoint each has reached on a given tick.
	for tick in 6000:
		for bird in birds:
			if bird._route_generation == 0:
				bird._process(0.1)
		if birds[0]._route_generation == 1 and birds[1]._route_generation == 1:
			break
	check(birds[0]._route_generation == 1 and birds[1]._route_generation == 1, "Both birds complete the loop")
	check(birds[0].patrol_points.size() == 37, "Regenerated route has far waypoint plus roaming walk")
	check(birds[0].target_index == 0, "Waypoint index restarts after regeneration")
	var far: Vector3 = birds[0].patrol_points[0]
	check(Vector2(far.x, far.z).length() >= 370.0, "First waypoint of a new route is on a distant map rim")
	check(birds[0].patrol_points == birds[1].patrol_points, "Flockmates regenerate identical waypoints")
	# Successive generations must visit different distant regions
	var gen1_first: Vector3 = birds[0].patrol_points[0]
	birds[0]._regenerate_route()
	var gen2_first: Vector3 = birds[0].patrol_points[0]
	check(gen1_first != gen2_first, "Each generation targets a different region")
	# Over several generations the flock must cover most of the map
	var min_x := 0.0
	var max_x := 0.0
	var min_z := 0.0
	var max_z := 0.0
	for gen in range(8):
		birds[0]._regenerate_route()
		for point in birds[0].patrol_points:
			min_x = minf(min_x, point.x)
			max_x = maxf(max_x, point.x)
			min_z = minf(min_z, point.z)
			max_z = maxf(max_z, point.z)
	check(max_x - min_x > 500.0 and max_z - min_z > 500.0, "Routes across generations span most of the map")
	# Island coverage: over generations the flock must visit every island area
	var coast = load("res://scripts/EastCoast.gd")
	birds[0]._route_generation = 0
	var visited := {}
	var in_range := true
	for gen in range(10):
		birds[0]._regenerate_route()
		for point in birds[0].patrol_points:
			if point.x < -445.0 or point.x > coast.BOUNDS.end.x - 45.0:
				in_range = false
			for isl in coast.ISLANDS:
				if Vector2(point.x - isl.x, point.z - isl.z).length() < 120.0:
					visited[isl] = true
	check(visited.size() == coast.ISLANDS.size(), "Routes across generations visit every island (%d/%d)" % [visited.size(), coast.ISLANDS.size()])
	check(in_range, "All waypoints stay inside the extended bird range")
	# The far-first leg crosses the sea regularly: some generations start at an island
	var sea_starts := 0
	birds[0]._route_generation = 0
	for gen in range(10):
		birds[0]._regenerate_route()
		if (birds[0].patrol_points[0] as Vector3).x > 600.0:
			sea_starts += 1
	check(sea_starts >= 2, "Some generations open with a sea crossing (%d/10)" % sea_starts)
	# Boundary force: quiet over the open sea inside bounds, pushing back outside
	birds[0].global_position = Vector3(800, 50, 529)
	check(birds[0]._compute_boundary_force() == Vector3.ZERO, "No boundary force over the sea inside bounds")
	birds[0].global_position = Vector3(coast.BOUNDS.end.x+10.0, 50, 529)
	check(birds[0]._compute_boundary_force().x < 0.0, "Boundary force pushes back at the eastern rim")
	birds[0].global_position = Vector3(-500, 50, 0)
	check(birds[0]._compute_boundary_force().x > 0.0, "Boundary force pushes back at the western rim")
	# Flight height over the sea references the water surface, not the deep bed
	check(absf(birds[0]._flight_base_y(800.0, 529.0) - coast.WATER_Y) < 0.001, "Flight height over the sea references the water surface")
	check(absf(birds[0]._flight_base_y(0.0, 0.0) - 12.0) < 0.001, "Flight height inland still uses the terrain")
	for i in birds.size():
		birds[i].setup([Vector3(-1500 + i * 6, 0, 260), Vector3(-1700, 0, 260)])
		birds[i]._route_generation = 0
	for generation in 4:
		for bird in birds:
			bird._regenerate_route()
		check(birds[0].patrol_points == birds[1].patrol_points, "Western flock lost its shared route")
		for point: Vector3 in birds[0].patrol_points:
			check(point.x >= GameConst.MOUNTAIN_WEST and point.x <= GameConst.WEST_SEAM,
				"Western bird sent to the mainland")
	world.free()
	if failures == 0:
		print("PASS: bird flocks roam new routes across the whole map")
	quit(1 if failures else 0)
