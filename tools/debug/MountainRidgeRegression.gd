extends SceneTree
## Run with --headless. Exercises production placement and actual physics
## without starting a game, spawning a network peer or modifying saves.

const Ridge = preload("res://scripts/MountainRidge.gd")
const Mountain = preload("res://scripts/HighMountainZone.gd")

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass
	func _create_grass_clump(_pos: Vector3, _height: float, _color: Color, _rng: RandomNumberGenerator = null) -> void: pass
	func _create_tree(_pos: Vector3, _interactive: bool = true, _rng = null, _height_resolved := false) -> void: pass

func _initialize() -> void:
	call_deferred("_run")

func _generate(server: bool) -> World:
	var world := World.new()
	root.add_child(world)
	world.net = {"is_dedicated_server": server}
	world._world_rng.seed = GameConst.WORLD_SEED
	world._terrain_rng.seed = world.TERRAIN_SEED
	world._road_segments = world._generate_road_segments()
	world.river_segments_data = world._default_river_segments()
	world._create_mountain_backdrop()
	await world._create_rocky_foothills()
	world.SouthValley.build_relief(world)
	# A vertical sweep at the southern limit must measure terrain, not the
	# top of the boundary fence. SouthValleyRegression exercises the fences.
	for wall in ["ValleyEdge", "ValleyEnd"]:
		world.get_node(wall).collision_layer = 0
	return world

func _run() -> void:
	var server := await _generate(true)
	var errors := 0
	if ResourceLoader.has_cached("res://assets/models/environment/mountains/meshes.res"):
		push_error("Server loaded the Terrain3D visual atlas")
		errors += 1
	var client := await _generate(false)
	var aircraft := CharacterBody3D.new()
	aircraft.collision_layer = 0
	aircraft.collision_mask = Ridge.AIRCRAFT_LAYER
	var hull := CollisionShape3D.new()
	hull.shape = BoxShape3D.new()
	hull.shape.size = Vector3(2.12, 2.64, 4.93)
	aircraft.add_child(hull)
	root.add_child(aircraft)
	await physics_frame
	await physics_frame
	var tested := 0
	var worst_error := 0.0
	var shapes := 0
	var stone := MaterialFactory.make_mountain_terrain_material()
	var outcrop := MaterialFactory.make_mountain_terrain_material(true)
	if stone == outcrop or stone.get_shader_parameter("outcrop") or not outcrop.get_shader_parameter("outcrop"):
		push_error("Rock blocks must keep their own surface on the horizontal faces")
		errors += 1
	for param in ["rock_albedo", "rock_height"]:
		var tex := stone.get_shader_parameter(param) as Texture2D
		if tex == null or not tex.resource_path.contains("/rock_face_03/") or outcrop.get_shader_parameter(param) != tex:
			push_error("Missing or mismatched mountain texture " + param)
			errors += 1
	var terrain := client._generated_hills
	if terrain != server._generated_hills or client._terrain_rng.state != server._terrain_rng.state:
		push_error("Dedicated and rendered terrain diverged")
		errors += 1
	var body := server.get_node_or_null("MountainFlightCollision") as StaticBody3D
	if body == null or body.collision_layer != Ridge.AIRCRAFT_LAYER or body.collision_mask != 0 or body.get_child_count() != terrain.size():
		push_error("Missing or leaking aircraft collision")
		errors += 1
	if not server.find_children("*", "MeshInstance3D", true, false).is_empty():
		push_error("Dedicated terrain built client assets")
		errors += 1
	var query := PhysicsRayQueryParameters3D.new()
	var space := client.get_world_3d().direct_space_state
	var rng := RandomNumberGenerator.new()
	rng.seed = 1234
	for hill: Dictionary in terrain:
		aircraft.position = hill.pos + Vector3.UP * 100
		var contact := aircraft.move_and_collide(Vector3.DOWN * 110, true)
		if contact == null or contact.get_collider() != body or contact.get_position().y <= 0.0:
			push_error("Aircraft missed terrain at %s" % hill.pos)
			errors += 1
		for i in 45:
			var p: Vector3 = hill.pos + Vector3(hill.radius_x * rng.randf_range(-1, 1), 0, hill.radius_z * rng.randf_range(-1, 1))
			query.from = p + Vector3.UP * 100
			query.to = p - Vector3.UP * 10
			query.collision_mask = 1
			var hit := space.intersect_ray(query)
			var y := 0.0 if hit.is_empty() else maxf(0.0, hit.position.y)
			query.collision_mask = Ridge.AIRCRAFT_LAYER
			var air := space.intersect_ray(query)
			var flight_y := 0.0 if air.is_empty() else maxf(0.0, air.position.y)
			var error := maxf(absf(y - server._get_ground_height(p)), absf(y - flight_y))
			worst_error = maxf(worst_error, error)
			if error > 0.005:
				if errors < 4:
					push_error("Ground mismatch at %s by %.3f m" % [p, error])
				errors += 1
			tested += 1
	var painted := 0
	var peaks := 0
	for body_node in client.get_children():
		if not body_node is StaticBody3D or body_node.get_child_count() != 2:
			continue
		var node := body_node.get_child(1) as MeshInstance3D
		if node == null:
			continue
		var hill: Dictionary = terrain[shapes]
		shapes += 1
		if node.get_active_material(0) != stone:
			errors += 1
		var arrays: Array = node.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var collision: Shape3D = body_node.get_child(0).shape
		var valid: bool = collision is HeightMapShape3D and collision.map_data == hill.heights \
			and node.global_position == hill.pos and colors.size() == vertices.size() \
			and hill.key == Vector2i(roundi(hill.pos.x), roundi(hill.pos.z)) and node.transform == Transform3D.IDENTITY
		var exposure := 0.0
		for color in colors:
			valid = valid and color.a == 0
			exposure = maxf(exposure, color.g)
		if hill.backdrop or hill.height >= 9.5:
			peaks += 1
			valid = valid and hill.cells > 38 and exposure > .3
		if not valid:
			if errors < 4:
				push_error("Missing painted Terrain3D surface or shared ground grid: " + str(hill.pos))
			errors += 1
			continue
		painted += 1
		for vertex in vertices:
			var x := roundi(vertex.x / hill.step.x + hill.cells * .5)
			var z := roundi(vertex.z / hill.step.y + hill.cells * .5)
			if vertex.y != hill.heights[z * (hill.cells + 1) + x]:
				push_error("Render / physics grid mismatch: " + str(hill.pos))
				errors += 1
				break
			var p: Vector3 = node.global_transform * vertex
			if p.y > 0.1 and client._is_on_road(p):
				if errors < 4:
					push_error("Terrain raised above road at %s" % p)
				errors += 1
	if shapes != terrain.size() or painted != 264 or peaks != 69:
		errors += 1
	print("RIDGES hills=", shapes, " painted=", painted, " peaks=", peaks, " sweeps=", terrain.size(),
		" rays=", tested, " worst_m=", worst_error, " errors=", errors)
	errors += await _summit(client, server, rng)
	quit(0 if errors == 0 else 1)

func _summit(client: World, server: World, rng: RandomNumberGenerator) -> int:
	var started := Time.get_ticks_msec()
	Mountain._build_mountain_terrain_mesh(server, server, true)
	var elapsed := Time.get_ticks_msec() - started
	Mountain._build_mountain_terrain_mesh(client, client)
	await physics_frame
	await physics_frame
	var space := client.get_world_3d().direct_space_state
	var worst := 0.0
	var errors := 0
	var massif := client.get_node("HighMountainMassif") as MeshInstance3D
	var massif_body := massif.get_node("HighMountainMassifCol")
	if massif.get_active_material(0) != MaterialFactory.make_mountain_terrain_material():
		errors += 1
	var surface_tests := 0
	for i in 1024:
		var p := Vector3(rng.randf_range(-510,-220), 0, rng.randf_range(-510,-220))
		var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 120, p, 1)
		var hit := space.intersect_ray(query)
		query.collision_mask = Ridge.AIRCRAFT_LAYER
		var air := space.intersect_ray(query)
		var y: float = 0.0 if hit.is_empty() else hit.position.y
		var flight_y: float = 0.0 if air.is_empty() else air.position.y
		# A secondary ridge can be the topmost hit at the edges of the massif.
		if hit.get("collider") == massif_body:
			surface_tests += 1
			if absf(Mountain._massif_surface(p.x, p.z).y - y) > 0.005:
				push_error("Rock seating height differs from the rendered triangle at " + str(p))
				errors += 1
		worst = maxf(worst, absf(y - flight_y))
		if absf(y - flight_y) > 0.005:
			errors += 1
	if surface_tests == 0:
		errors += 1
	print("SUMMIT rays=1024 surface=", surface_tests, " worst_m=", worst, " server_ms=", elapsed, " errors=", errors)
	return errors
