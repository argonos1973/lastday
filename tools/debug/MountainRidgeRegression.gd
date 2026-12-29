extends SceneTree
## Run with --headless. Exercises production placement and actual physics
## without starting a game, spawning a network peer or modifying saves.

const Ridge = preload("res://scripts/MountainRidge.gd")
const Mountain = preload("res://scripts/HighMountainZone.gd")
const Fixtures = preload("res://scripts/RowboatRegression.gd")

class Walker extends Fixtures.TestPlayer:
	func _ready() -> void:
		super()
		_create_body()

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
	var cave := client.SouthCaves.stone_material(client, Vector2.ZERO)
	var tex := stone.get_shader_parameter("rock_albedo") as Texture2D
	if tex == null or not tex.resource_path.ends_with("/rock_face_03_diff_disp_2k.webp") \
			or outcrop.get_shader_parameter("rock_albedo") != tex or cave.get_shader_parameter("rock_albedo") != tex:
		push_error("Ridges, outcrops and caves must share the packed rock colour and relief")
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
	var unused: Dictionary = Ridge._data().get_meta("sizes").duplicate()
	for hill: Dictionary in terrain:
		if not unused.erase(hill.key):
			push_error("Duplicate or unbaked terrain stamp at " + str(hill.key))
			errors += 1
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
			if p.y > .003 and (p.x < GameConst.MOUNTAIN_WEST or p.z < GameConst.MOUNTAIN_NORTH or p.z > GameConst.MOUNTAIN_SOUTH):
				push_error("Exposed ridge vertex outside the playable mainland: " + str(p))
				errors += 1
				break
			if p.y > 0.1 and client._is_on_road(p):
				if errors < 4:
					push_error("Terrain raised above road at %s" % p)
				errors += 1
	# Six of the 264 original stamps overlap the new outflow. Account for
	# each missing peak, not just the remaining number of rendered meshes.
	for key: Vector2i in unused:
		var size: Vector3 = unused[key]
		var p := Vector3(key.x,0,key.y)
		if size.y < 9.5 or not server.NorthRiver.in_outflow_plain(p) \
				or not server._is_near_river(p,maxf(size.x,size.z)*1.35+1.0):
			push_error("Lost a peak outside the river clearance at " + str(key))
			errors += 1
	if unused.size() != 6 or shapes != terrain.size() or painted+unused.size() != 264 or peaks+unused.size() != 69:
		push_error("Unexpected ridge coverage: %d painted, %d peaks, %d reserved" % [painted,peaks,unused.size()])
		errors += 1
	print("RIDGES hills=", shapes, " painted=", painted, " peaks=", peaks, " sweeps=", terrain.size(),
		" rays=", tested, " worst_m=", worst_error, " errors=", errors)
	errors += await _summit(client, server, rng)
	errors += await _approaches(client, server)
	quit(0 if errors == 0 else 1)

func _approaches(client: World, server: World) -> int:
	var errors := 0
	# Both fixture worlds share physics. Check dedicated ground at dry gaps,
	# then remove it so it cannot mask a missing client collision.
	server._create_river_ground(false)
	server._high_mountain_ready = true
	await physics_frame
	await physics_frame
	for point in [Vector3(-515,0,-120), Vector3(233,0,-504), Vector3(-512,0,985), Vector3(0,0,1240)]:
		var hit := server.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(point + Vector3.UP * 90, point - Vector3.UP, 1))
		if hit.is_empty() or hit.collider.get_parent() != server or absf(hit.position.y - server._get_ground_height(point)) > .005:
			push_error("Missing physical or analytical mountain approach at " + str(point))
			errors += 1
	server.free()
	client.net = null
	current_scene = client
	client._create_river_ground(false)
	client._create_leafy_floor_ground()
	client._high_mountain_ready = true
	var planes := client.find_children("MountainApproach*", "MeshInstance3D", false, false)
	# The eastern wedge is now surveyed coast, not a fourth apron. The
	# northern strip must use the channel mask and have no solid slab.
	if planes.size() != 3 or client.has_node("MountainGround1") \
			or planes.filter(func(p): return p.material_override == client._cached_leafy_material).size() != 1:
		push_error("Expected west, south and river-cut north approaches")
		errors += 1
	var walker := Walker.new()
	client.add_child(walker)
	client.player = walker
	walker.stats.set_process(false)
	await physics_frame
	await physics_frame
	# Cross each old edge and return with movement input, not a teleport.
	for route in [[Vector3(-495,.15,-120), Vector3.LEFT, 55.0],
			[Vector3(240,.15,-495), Vector3.FORWARD, 38.0],
			[Vector3(-495,.15,925), Vector3.LEFT, 32.0],
			[Vector3(-265,.15,1175), Vector3.BACK, 30.0]]:
		var start: Vector3 = route[0]
		var heading: Vector3 = route[1]
		var distance: float = route[2]
		walker.position = start
		walker.velocity = Vector3.ZERO
		var peak := 0.0
		var crossed := false
		var returned := false
		var covered := true
		Input.action_press("move_forward")
		for i in 4000:
			var dir := -heading if crossed else heading
			walker.rotation.y = atan2(-dir.x, -dir.z)
			walker._physics_process_impl(1.0 / 60.0)
			var p := walker.position
			var along := (p-start).dot(heading)
			peak = maxf(peak, p.y)
			if p.y < -.01 or walker.is_dead:
				break
			if along > 5.1 and i % 10 == 0:
				var found := false
				for plane: MeshInstance3D in planes:
					var local := plane.to_local(p)
					var bounds: Vector2 = plane.mesh.size * .5
					if absf(local.x) <= bounds.x and absf(local.z) <= bounds.y and plane.visible:
						found = true
				covered = covered and found
			if along >= distance:
				crossed = true
			elif crossed and along < .5 and walker.is_on_floor():
				returned = true
				break
		Input.action_release("move_forward")
		print("RIDGE WALK ", start, " reached=", crossed, " returned=", returned, " peak=", peak, " visible=", covered, " end=", walker.position)
		var correct_profile := true
		if heading == Vector3.FORWARD:
			correct_profile = peak < .2
		elif heading == Vector3.LEFT and start.z < 0:
			correct_profile = peak > 5.0
		if not returned or not covered or not correct_profile:
			push_error("Incorrect approach profile at " + str(start))
			errors += 1
	var space := client.get_world_3d().direct_space_state
	if not space.intersect_ray(PhysicsRayQueryParameters3D.create(Vector3(-502,2,-16), Vector3(-700,2,-16), 1)).is_empty():
		push_error("Old western fence still seals the pass")
		errors += 1
	# The plains continue beyond the old apron. Check the actual perimeter,
	# not an earlier wall that would cut off the farms or the beach.
	var origin := Vector3(0,68,0)
	for rim in [Vector3(GameConst.MOUNTAIN_WEST,68,0), Vector3(0,68,GameConst.SOUTH_FAR)]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(origin, rim + origin.direction_to(rim) * 10, 1))
		if hit.is_empty() or not str(hit.collider.name).begins_with("MountainLimit") or hit.position.distance_to(rim) > 1.0:
			push_error("Missing or misplaced outer edge at " + str(rim))
			errors += 1
	# Z=-700 is no longer a wall inside the surveyed first valley. The boundary
	# moved to the valley's outer rim; probe it above the 225 m terrain so the
	# ray tests the containment wall rather than the rock itself.
	for pair in [
		[Vector3(GameConst.NORTH_WEST-5,240,-700),Vector3(GameConst.NORTH_WEST+5,240,-700)],
		[Vector3(540,240,GameConst.NORTH_FAR-5),Vector3(540,240,GameConst.NORTH_FAR+5)],
		[Vector3(0,240,GameConst.NORTH_FAR-5),Vector3(0,240,GameConst.NORTH_FAR+5)],
	]:
		var rim_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pair[0],pair[1],1))
		if rim_hit.is_empty() or not str(rim_hit.collider.name).begins_with("MountainLimit"):
			push_error("Open northern rim at " + str(pair[1]))
			errors += 1
	for pair in [
		[Vector3(0,68,GameConst.MOUNTAIN_SOUTH-10),Vector3(0,68,GameConst.MOUNTAIN_SOUTH+10)],
		[Vector3(450,68,1210),Vector3(530,68,1210)],
		[Vector3(0,68,-635),Vector3(0,68,-650)],
		[Vector3(GameConst.NORTH_EAST-5,68,-700),Vector3(GameConst.NORTH_EAST+5,68,-700)],
		[Vector3(490,4,-615),Vector3(520,4,-615)],
		[Vector3(440,4,-630),Vector3(440,4,-650)],
	]:
		var mouth_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pair[0],pair[1],1))
		if not mouth_hit.is_empty() and str(mouth_hit.collider.name).begins_with("MountainLimit"):
			push_error("Walking seam is accidentally sealed at "+str(pair[0]))
			errors += 1
	print("RIDGE APPROACH errors=", errors)
	return errors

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
