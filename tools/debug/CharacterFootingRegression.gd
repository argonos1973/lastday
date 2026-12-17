extends SceneTree
## Windowed, --fixed-fps 60. Compare the rendered footwear (not the toe bones)
## to the pavement triangles and the real support while walking with W.
const Mountain = preload("res://scripts/HighMountainZone.gd")
const PAVEMENT := 1 << 27
const DT := 1.0 / 60.0

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass

class Walker extends PlayerController:
	func _capture_mouse() -> void: pass

var world: World
var walker: Walker
var subject: Walker
var shoe: MeshInstance3D
var camera: Camera3D
var errors := 0
var output := ""
var args := OS.get_cmdline_user_args()

func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Footwear readback requires a renderer")
		quit(1)
		return
	process_frame.connect(_draw_hidden, CONNECT_DEFERRED)
	call_deferred("_run")

func _draw_hidden() -> void:
	if not DisplayServer.window_can_draw():
		RenderingServer.force_draw(false, DT)

func _observe(mesh: MeshInstance3D) -> void:
	# This test-only layer is invisible to the capsule. A real pavement
	# collider here would hide the original floating-asphalt regression.
	var body := StaticBody3D.new()
	body.collision_layer = PAVEMENT
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = mesh.mesh.create_trimesh_shape()
	body.add_child(shape)
	mesh.add_child(body)

func _hit(p: Vector3, mask: int) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 2, p - Vector3.UP * 3, mask, [walker.get_rid()])
	return world.get_world_3d().direct_space_state.intersect_ray(q)

func _run() -> void:
	for arg in args:
		if arg.begins_with("--out="):
			output = arg.trim_prefix("--out=")
			DirAccess.make_dir_recursive_absolute(output)
	world = World.new()
	root.add_child(world)
	current_scene = world
	world._world_rng.seed = GameConst.WORLD_SEED
	world._terrain_rng.seed = world.TERRAIN_SEED
	world._road_segments = world._generate_road_segments()
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(false)
	world._create_leafy_floor_ground()
	world._create_environment()
	world._create_day_night()
	world.day_cycle.set_process(false)
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()
	await physics_frame
	world._create_road()
	for segment in world.find_children("DirtRoad_*", "MeshInstance3D", false, false):
		_observe(segment)
	world._high_mountain_ready = true
	Mountain._build_mountain_terrain_mesh(world, world)
	await physics_frame
	await physics_frame
	Mountain._build_mountain_road_mesh(world, world)
	_observe(world.get_node("HighMountainRoad"))
	if not output.is_empty():
		await Mountain._build_mountain_road_verges(world)
		await world._flush_grass_batches()

	walker = Walker.new()
	world.add_child(walker)
	world.player = walker
	walker.set_process(false)
	walker.set_physics_process(false)
	walker.set_process_input(false)
	walker.stats.set_process(false)
	var item := "Zapatillas"
	if "--boots" in args: item = "Botas militares"
	if "--hiking" in args: item = "Botas de monta\u00f1a"
	if "--survival" in args: item = "Botas survival"
	if "--barefoot" in args: item = ""
	if "--fur" in args: item = "Botas de piel"
	subject = walker
	if "--remote" in args:
		walker.hide()
		subject = Walker.new()
		subject.is_puppet = true
		world.add_child(subject)
		subject.setup_as_puppet()
		subject.puppet_apply_visuals("Camiseta,Pantalones" + ("," + item if not item.is_empty() else ""), "", "")
	elif item.is_empty():
		walker.unequip_clothing("Zapatillas")
	elif item != "Zapatillas":
		walker.equip_clothing(item)
	camera = Camera3D.new()
	camera.near = 0.025
	camera.fov = 40
	world.add_child(camera)
	camera.make_current()
	await physics_frame
	await physics_frame
	for mi: MeshInstance3D in subject.third_person_model.find_children("*", "MeshInstance3D", true, false):
		if mi.is_visible_in_tree() and mi.name in ["Shoes", "military_boots", "cloth_feet", "autumn_boots", "Desnudo_feet"]:
			shoe = mi
	if shoe == null:
		push_error("Missing visible footwear: " + item)
		quit(1)
		return
	print("ACTOR ", item, " mesh=", shoe.name, " remote=", subject.is_puppet)
	var segment: Dictionary = world._road_segments[world._road_segments.size() / 3]
	var angle := deg_to_rad(segment.yaw)
	await _walk("principal", segment.center, Vector3(cos(angle), 0, -sin(angle)))
	var path := Mountain.get_road_polyline_3d()
	for spec in [["valle", -155, -248, 0.0], ["enlace", -222, -263, 0.0],
			["subida", -348, -258, 0.0], ["izquierda", -348, -258, -3.1],
			["derecha", -348, -258, 3.1], ["curva", -430, -438, 0.0],
			["bajada", -468, -346, 0.0], ["transversal", -380, -448, 0.0],
			["cima", -350, -350, 0.0]]:
		var closest := 0
		var best := INF
		for i in path.size():
			var d := Vector2(path[i].x - spec[1], path[i].z - spec[2]).length_squared()
			if d < best:
				closest = i
				best = d
		var forward := path[mini(path.size()-1, closest+1)] - path[maxi(0, closest-1)]
		forward.y = 0.0
		forward = forward.normalized()
		if spec[0] == "transversal": forward = Vector3.UP.cross(forward)
		if spec[0] == "bajada": forward = -forward
		await _walk(spec[0], path[closest] + forward.cross(Vector3.UP) * spec[3], forward)
	world.free()
	print("FOOTING errors=", errors)
	quit(1 if errors else 0)

func _walk(label: String, center: Vector3, forward: Vector3) -> void:
	var crossing := label == "transversal"
	var ticks := 165 if crossing else (90 if label == "cima" else 120)
	var start := center - forward * (4.5 if crossing else 2.2)
	start.y = world._get_exact_ground_y(start.x, start.z) + 0.2
	walker.position = start
	walker.rotation.y = atan2(-forward.x, -forward.z)
	walker.velocity = Vector3.ZERO
	var samples := 0
	var floor_min := INF
	var floor_max := -INF
	var sole_min := INF
	var sole_max := -INF
	for tick in range(-55, ticks):
		await physics_frame
		if tick == 0:
			Input.action_press("move_forward")
		walker._physics_process_impl(DT)
		if subject.is_puppet and tick % 3 == 0:
			subject.puppet_apply(walker.position, walker.rotation.y, "idle" if tick < 0 else "walk")
		var p := subject.position
		var ground := _hit(p, 1)
		if ground.is_empty():
			errors += 1
			continue
		var focus: Vector3 = ground.position + Vector3.UP * 0.31
		camera.position = focus + forward.cross(Vector3.UP) * 1.87 + forward * 0.35 + Vector3.UP * 0.16
		camera.look_at(focus)
		await RenderingServer.frame_post_draw
		if tick < -3:
			continue
		if not output.is_empty() and (tick in [-1, 20, 36, 54, 80, 106] or ("--film" in args and tick >= 0)):
			if root.get_texture().get_image().save_jpg(output.path_join("%s%04d.jpg" % [label, tick]), 0.97) != OK:
				errors += 1
		# The shader discards the part of the terrain grid outside the road.
		if crossing and not Mountain.on_road(p, 0.75):
			continue
		var road := _hit(p, PAVEMENT)
		if road.is_empty():
			if not crossing or Mountain.on_road(p, -0.15):
				errors += 1
			continue
		var lift: float = road.position.y - ground.position.y
		floor_min = minf(floor_min, lift)
		floor_max = maxf(floor_max, lift)
		var foot := _lowest_point(ground.position)
		if crossing and not Mountain.on_road(foot, 0.04):
			continue
		var under := _hit(foot, PAVEMENT)
		if under.is_empty():
			errors += 1
			continue
		var gap: float = foot.y - under.position.y
		sole_min = minf(sole_min, gap)
		sole_max = maxf(sole_max, gap)
		samples += 1
	Input.action_release("move_forward")
	print("STEP %s n=%d pavement_mm=[%.2f, %.2f] sole_mm=[%.2f, %.2f]" %
		[label, samples, floor_min * 1000, floor_max * 1000, sole_min * 1000, sole_max * 1000])
	if samples < 75 or floor_min < 0.0 or floor_max > 0.003 or sole_min < -0.0005 or sole_max > 0.012 \
			or forward.dot(walker.position - start) < 4.0 or subject.third_person_animation_player.current_animation != subject.third_person_walk_animation:
		errors += 1
		push_error("Missing stride or incorrect shoe/ground contact: " + label)

func _lowest_point(origin: Vector3) -> Vector3:
	var mesh := shoe.bake_mesh_from_current_skeleton_pose()
	var pose := shoe.global_transform
	var lowest := Vector3.ZERO
	var distance := INF
	var mountain := Mountain.in_bounds_xz(origin.x, origin.z)
	for i in mesh.get_surface_count():
		for v: Vector3 in mesh.surface_get_arrays(i)[Mesh.ARRAY_VERTEX]:
			var p := pose * v
			# Select across both soles on the folded grid, then measure
			# the winner against the actual road mesh via the pavement ray.
			var d := p.y - (maxf(Mountain.DRY_HEIGHT, Mountain.ground_height_at(p)) if mountain else origin.y)
			if d < distance:
				distance = d
				lowest = p
	return lowest
