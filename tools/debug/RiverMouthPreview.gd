extends SceneTree
## Real-world captures of the river mouth: production generation, renderer and
## water. Run windowed (frame_post_draw never fires headless):
##   Godot --path . --script tools/debug/RiverMouthPreview.gd -- --client-visuals --noon \
##     [--measure] [--preview-output=/abs/dir] [shot names...]
## Prints draw calls, primitives and CPU/GPU render time per view.
## Add --mountains to compare the summit and ridges under the same game lighting.
const Profile := preload("res://tools/debug/CombatProfileRunner.gd")
const Mouth := preload("res://scripts/RiverMouth.gd")
const Coast := preload("res://scripts/EastCoast.gd")
const Fixtures := preload("res://scripts/RowboatRegression.gd")
var output_dir := "res://build/tmp/mouth"
var camera: Camera3D
var world

func _initialize() -> void:
	call_deferred("run")

func _shots() -> Array:
	var z := Mouth.Z
	var seam := Mouth.SURFACE_SEAM_X
	if "--valley" in OS.get_cmdline_user_args():
		return [
			["granja", Vector3(-118,6,984), Vector3(-78,3,953), 55.0],
			["valle", Vector3(3,56,835), Vector3(-12,0,990), 65.0],
			["huertos", Vector3(50,3,1068), Vector3(71,3,1032), 64.0],
			["entrada", Vector3(72,3,840), Vector3(65,1,923), 67.0],
			["prado", Vector3(-109,2,968), Vector3(-58,2,963), 68.0],
		]
	if "--mountains" in OS.get_cmdline_user_args():
		return [
			["paso-oeste", Vector3(-494,2.7,-45), Vector3(-514,4,-127), 65.0],
			["paso-norte", Vector3(243,2.6,-493), Vector3(259,14,-549), 65.0],
			["paso-sur", Vector3(-159,88,1240), Vector3(-170,10,1145), 62.0],
			["norte", Vector3(-220,34,-391), Vector3(-355,15,-517), 52.0],
			["sur", Vector3(188,50,377), Vector3(300,14,522), 52.0],
			["interior", Vector3(-99,29,116), Vector3(-193,12,168), 52.0],
			["cumbre", Vector3(-226,98,-230), Vector3(-375,37,-375), 55.0],
			["cerca", Vector3(-228,27,-417), Vector3(-310,15,-478), 52.0],
			["corta", Vector3(-289,46,-425), Vector3(-288,38,-455), 52.0],
		]
	if "--archipelago" in OS.get_cmdline_user_args():
		var cape: Vector3 = Coast.Supplies.Lighthouse.origin()
		return [
			["pueblo", Vector3(-12,3.8,-1), Vector3(-25,2.4,-18), 51.0],
			["casas", Vector3(24,5.1,38), Vector3(32,2.5,20), 54.0],
			["vado-ciudad", Vector3(27,4,371), Vector3(8,.1,385.5), 65.0],
			["playa-control", Vector3(Coast.shore_x(200.0)+.5,1.75,222), Vector3(Coast.shore_x(200.0)-.5,.2,200), 64.0],
			["faro", cape+Vector3(24,12,35), cape+Vector3(-3,12,0), 48.0],
			["cala", Vector3(1934,5,-126), Vector3(2020,7,-154), 46.0],
			["aguja", Coast.NEEDLE_ISLAND+Vector3(-149,66,114), Coast.NEEDLE_ISLAND+Vector3(6,7,0), 45.0],
		]
	if "--water" in OS.get_cmdline_user_args():
		return [
			["agua-rio", Vector3(14,1.8,113), Vector3(14,.35,128), 68.0],
			["agua-vado", Vector3(10,1.8,-59), Vector3(8,.15,-67), 68.0],
			["agua-lago", Vector3(304,1.8,-307), Vector3(332,.42,-304), 66.0],
			["agua-desembocadura", Vector3(seam-12.0,1.55,z+.6), Vector3(seam+30.0,.15,z-1.5), 66.0],
			["agua-mar", Vector3(565,2.3,220), Vector3(650,.3,240), 65.0],
			["agua-playa", Vector3(Coast.shore_x(200.0)+.5,1.75,222.0), Vector3(Coast.shore_x(200.0)-.5,.2,200.0), 64.0],
		]
	if "--rivers" in OS.get_cmdline_user_args():
		return [
			["vado-pueblo", Vector3(24,4,-48), Vector3(8,.1,-65), 65.0],
			["vado-paso", Vector3(8,2,-49), Vector3(8,.1,-65), 72.0],
			["vado-ciudad", Vector3(27,4,371), Vector3(8,.1,385.5), 65.0],
			["lago-salida-union", Vector3(315,30,-306), Vector3(312,.42,-307), 57.0],
			["lago-salida-barca", Vector3(304,1.8,-307), Vector3(332,.42,-304), 66.0],
			["lago-entrada-union", Vector3(240,30,-272), Vector3(237,.42,-269), 57.0],
			["rio-pueblo", Vector3(23,2.2,98), Vector3(13,.5,122), 68.0],
			["rio-vado", Vector3(17,2.4,374), Vector3(1,.6,391), 68.0],
			["rio-bosque", Vector3(-77,2.2,-52), Vector3(-60,.6,-66), 68.0],
			["rio-confluencia", Vector3(80,2.2,-34), Vector3(66,.64,-46), 68.0],
			["norte-vado", Vector3(-92,6.0,-620), Vector3(-115,.4,-640), 65.0],
			["norte-cauce", Vector3(260,8.0,-610), Vector3(340,.3,-580), 64.0],
			["norte-union", Vector3(420,10.0,-270), Vector3(437,.3,-239), 62.0],
			["rio-salida-lago", Vector3(328,2.4,-290), Vector3(343,.4,-297), 68.0],
			["lago-ribera", Vector3(265,2.2,-261), Vector3(270,.4,-273), 68.0],
			["rio-cenital", Vector3(14,32,121), Vector3(14,.1,120), 68.0],
			["boca-aerea", Vector3(seam + 26.0,28.0,z + 34.0), Vector3(seam - 6.0,0.0,z), 60.0],
			["boca-barca", Vector3(seam - 12.0,1.55,z + .6), Vector3(seam + 30.0,.15,z - 1.5), 66.0],
			["playa-control", Vector3(Coast.shore_x(200.0) + .5,1.75,222.0), Vector3(Coast.shore_x(200.0) - .5,.2,200.0), 64.0],
		]
	if "--beach" in OS.get_cmdline_user_args():
		return [
			["bosque-playa-aerea", Vector3(511,34,188), Vector3(481,0,220), 64.0],
			["bosque-playa-paseo", Vector3(492,1.85,190), Vector3(493,.6,232), 68.0],
			["bosque-playa-tierra", Vector3(506,2.0,212), Vector3(474,1,221), 67.0],
			["bosque-playa-norte", Vector3(507,21,-363), Vector3(484,0,-330), 64.0],
			["bosque-playa-sur", Vector3(513,25,582), Vector3(482,0,618), 64.0],
		]
	return [
		["boca-playa", Vector3(seam + 2.0, 1.75, z + 22.0), Vector3(seam + 1.0, .2, z), 64.0],
		["boca-rio", Vector3(seam - 30.0, 2.1, z + 7.0), Vector3(seam + 14.0, .1, z - 1.0), 64.0],
		["boca-mar", Vector3(seam + 34.0, 2.4, z + 9.0), Vector3(seam - 8.0, .3, z), 62.0],
		["boca-barca", Vector3(seam - 12.0, 1.55, z + .6), Vector3(seam + 30.0, .15, z - 1.5), 66.0],
		["boca-aerea", Vector3(seam + 26.0, 28.0, z + 34.0), Vector3(seam - 6.0, 0.0, z), 60.0],
		["boca-cenital", Vector3(seam - 2.0, 46.0, z + .1), Vector3(seam - 2.0, 0.0, z), 62.0],
		["boca-orilla", Vector3(seam - 6.0, 1.6, z - 14.0), Vector3(seam + 4.0, .1, z - 2.0), 62.0],
		# Same framing on an untouched stretch of beach, for comparison.
		["playa-control", Vector3(Coast.shore_x(200.0) + .5, 1.75, 222.0), Vector3(Coast.shore_x(200.0) - .5, .2, 200.0), 64.0],
	]

func _hide_overlays() -> void:
	if world.player is Node3D:
		world.player.visible = false
	for layer in root.find_children("*", "CanvasLayer", true, false):
		(layer as CanvasLayer).visible = false
		(layer as CanvasLayer).offset = Vector2(100000, 100000)

const _GENERIC := ["Node3D", "MeshInstance3D", "MultiMeshInstance3D", "StaticBody3D", "Object"]

static func _clean(name_: String) -> String:
	if name_.begins_with("@"):
		name_ = name_.get_slice("@", 1)
	return RegEx.create_from_string("[-_0-9]+$").sub(name_, "")

func _key(node: Node) -> String:
	var parts: Array[String] = []
	var cursor := node
	for depth in 4:
		if cursor == null or cursor == world:
			break
		var clean := _clean(str(cursor.name))
		parts.push_front(clean)
		if clean not in _GENERIC and depth > 0 or (depth == 0 and clean not in _GENERIC):
			break
		cursor = cursor.get_parent()
	return node.get_class().trim_suffix("Instance3D") + ":" + "/".join(parts)

# Main-pass draw estimate: frustum + visibility range, one draw per surface.
func _frustum_breakdown(label: String) -> void:
	var planes := camera.get_frustum()
	var eye := camera.global_position
	var draws := {}
	var shadow := 0
	var transparent := 0
	var stack: Array[Node] = [world]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if not node is GeometryInstance3D or not (node as Node3D).is_visible_in_tree():
			continue
		var g := node as GeometryInstance3D
		var mesh: Mesh = null
		if g is MeshInstance3D:
			mesh = (g as MeshInstance3D).mesh
		elif g is MultiMeshInstance3D and (g as MultiMeshInstance3D).multimesh != null:
			if (g as MultiMeshInstance3D).multimesh.visible_instance_count == 0 or (g as MultiMeshInstance3D).multimesh.instance_count == 0:
				continue
			mesh = (g as MultiMeshInstance3D).multimesh.mesh
		if mesh == null:
			continue
		var box := g.global_transform * g.get_aabb()
		var dist := eye.distance_to(box.get_center())
		if g.visibility_range_end > 0.0 and dist > g.visibility_range_end + g.visibility_range_end_margin:
			continue
		if g.visibility_range_begin > 0.0 and dist < g.visibility_range_begin:
			continue
		var outside := false
		for plane: Plane in planes:
			var corner := Vector3(box.position.x if plane.normal.x > 0.0 else box.end.x,
				box.position.y if plane.normal.y > 0.0 else box.end.y,
				box.position.z if plane.normal.z > 0.0 else box.end.z)
			if plane.distance_to(corner) > 0.0:
				outside = true
				break
		if outside:
			continue
		var surfaces := mesh.get_surface_count()
		var key := _key(node)
		draws[key] = int(draws.get(key, 0)) + surfaces
		if g.cast_shadow != GeometryInstance3D.SHADOW_CASTING_SETTING_OFF:
			shadow += surfaces
		var mat := g.material_override
		if mat is ShaderMaterial and str((mat as ShaderMaterial).shader.code).contains("blend_mix"):
			transparent += surfaces
	var keys := draws.keys()
	keys.sort_custom(func(a, b): return int(draws[a]) > int(draws[b]))
	var parts: Array = []
	var total := 0
	for key in keys:
		total += int(draws[key])
	for key in keys.slice(0, 18):
		parts.append("%s=%d" % [key, draws[key]])
	print("MOUTH_DRAWS ", label, " main_estimate=", total, " shadow_casters=", shadow, " water_like=", transparent, " :: ", ", ".join(parts))

func _settle_view(pos: Vector3, target: Vector3, fov: float) -> void:
	_hide_overlays()
	camera.global_position = pos
	camera.fov = fov
	camera.look_at(target)
	var under := Vector3(pos.x, 0.0, pos.z)
	world.player.global_position = Vector3(under.x, world._get_ground_height(under) + .3, under.z)
	# A camera cut can cross the entire sea before the next two-second forest tick.
	world._update_forest_visibility()
	for i in 40:
		world._update_grass_visibility()
		world._update_near_ground_cover()
		await RenderingServer.frame_post_draw
	while is_instance_valid(world._near_ground_cover) and not world._near_ground_cover.pending.is_empty():
		world._update_near_ground_cover()
		await RenderingServer.frame_post_draw

	for i in 20:
		await RenderingServer.frame_post_draw

func _measure(frames: int) -> Dictionary:
	var vp := root.get_viewport_rid()
	var cpu: Array[float] = []
	var gpu: Array[float] = []
	var draws: Array[float] = []
	for i in 8:
		await RenderingServer.frame_post_draw
	var started := Time.get_ticks_usec()
	for i in frames:
		await RenderingServer.frame_post_draw
		cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
		gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
		draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	cpu.sort()
	gpu.sort()
	draws.sort()
	return {"fps": frames * 1000000.0 / (Time.get_ticks_usec() - started), "cpu": cpu[frames / 2], "gpu": gpu[frames / 2],
		"gpu_p95": gpu[int(frames * .95)], "draws": draws[frames / 2]}

# Hide one mouth-related category at a time and report the frame-cost delta.
func _ablation_groups() -> Dictionary:
	var groups := {"agua_rio": [], "mar": [], "orillas": [], "props_orilla": [], "lecho": [], "peces": [], "oleaje": []}
	for node in world.find_children("*", "", true, false):
		if node is RiverWater:
			if node.open_sea:
				groups.mar.append(node)
			elif not node._is_lake:
				groups.agua_rio.append(node)
		elif node is FishController:
			groups.peces.append(node)
		elif node is MultiMeshInstance3D and str(node.name).begins_with("BankVariant"):
			groups.orillas.append(node)
		elif node is MultiMeshInstance3D and str(node.name).begins_with("ShorePropMM"):
			groups.props_orilla.append(node)
		elif node is MeshInstance3D and str(node.get_parent().name) == "GroundCollision":
			groups.lecho.append(node)
		elif node.get_script() == preload("res://scripts/ShoreWaves.gd"):
			groups.oleaje.append(node)
	return groups

func _ablate(label: String) -> void:
	var groups := _ablation_groups()
	var base := await _measure(90)
	var parts: Array = ["base cpu=%.2f gpu=%.2f draws=%d fps=%.0f" % [base.cpu, base.gpu, base.draws, base.fps]]
	for key in groups:
		var nodes: Array = groups[key]
		if nodes.is_empty():
			continue
		var was: Array = []
		for n in nodes:
			was.append(n.visible)
			n.visible = false
		var hidden := await _measure(90)
		root.get_texture().get_image().save_png(output_dir.path_join("ablation-%s-%s.png" % [label, key]))
		for i in nodes.size():
			nodes[i].visible = was[i]
		parts.append("%s(n=%d) dcpu=%.2f dgpu=%.2f ddraws=%d" % [key, nodes.size(), base.cpu - hidden.cpu, base.gpu - hidden.gpu, base.draws - hidden.draws])
	print("MOUTH_ABLATION ", label, " :: ", " | ".join(parts))

func _shot(label: String, pos: Vector3, target: Vector3, fov: float) -> void:
	var selected := OS.get_cmdline_user_args()
	var names: Array = []
	for arg in selected:
		if not str(arg).begins_with("--"):
			names.append(arg)
	if not names.is_empty() and label not in names:
		return
	await _settle_view(pos, target, fov)
	var vp := root.get_viewport_rid()
	var row := {"view": label}
	if "--measure" in selected:
		var cpu: Array[float] = []
		var gpu: Array[float] = []
		var draws: Array[float] = []
		var frame_ms: Array[float] = []
		var over_50 := 0
		var over_100 := 0
		var started := Time.get_ticks_usec()
		var previous := started
		for i in 180:
			await RenderingServer.frame_post_draw
			var now := Time.get_ticks_usec()
			var elapsed := (now-previous)*.001
			previous = now
			frame_ms.append(elapsed)
			if elapsed > 50.0: over_50 += 1
			if elapsed > 100.0: over_100 += 1
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
			draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
		cpu.sort()
		gpu.sort()
		draws.sort()
		frame_ms.sort()
		row.merge({"fps": 180.0 * 1000000.0 / (Time.get_ticks_usec() - started), "cpu_median_ms": cpu[90], "cpu_p95_ms": cpu[171],
			"gpu_median_ms": gpu[90], "gpu_p95_ms": gpu[171], "draws_median": draws[90],
			"frame_p95_ms": frame_ms[171], "frame_max_ms": frame_ms.back(),
			"frames_over_50_ms": over_50, "frames_over_100_ms": over_100})
	row.merge({"draws": Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		"primitives": Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		"objects": Performance.get_monitor(Performance.RENDER_TOTAL_OBJECTS_IN_FRAME)})
	var image := root.get_texture().get_image()
	row.merge({"width": image.get_width(), "height": image.get_height()})
	image.save_png(output_dir.path_join("mouth-" + label + ".png"))
	print("MOUTH_VIEW ", JSON.stringify(row))
	_frustum_breakdown(label)
	if "--ablate" in selected:
		await _ablate(label)

func _inventory() -> void:
	# What the mouth area instantiates, independent of the camera.
	var centre := Vector3(Mouth.SURFACE_SEAM_X, 0, Mouth.Z)
	var counts := {}
	var stack: Array[Node] = [world]
	while not stack.is_empty():
		var node: Node = stack.pop_back()
		for child in node.get_children():
			stack.append(child)
		if not node is GeometryInstance3D or not (node as Node3D).is_visible_in_tree():
			continue
		var g := node as GeometryInstance3D
		var aabb := g.get_aabb()
		var bounds := g.global_transform * aabb
		var nearest := Vector3(clampf(centre.x, bounds.position.x, bounds.end.x), 0, clampf(centre.z, bounds.position.z, bounds.end.z))
		if Vector2(nearest.x - centre.x, nearest.z - centre.z).length() > 120.0:
			continue
		var key := "%s:%s" % [node.get_class(), str(node.name).rstrip("0123456789").trim_suffix("_")]
		counts[key] = int(counts.get(key, 0)) + 1
	var keys := counts.keys()
	keys.sort_custom(func(a, b): return int(counts[a]) > int(counts[b]))
	var parts: Array = []
	for key in keys.slice(0, 40):
		parts.append("%s=%d" % [key, counts[key]])
	print("MOUTH_INVENTORY ", ", ".join(parts))

# Light scene: production coast, riverbed, river surfaces, banks and props
# around the mouth, without the rest of the map. Seconds instead of minutes.
func _fast_world() -> void:
	world = Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.net.is_connected = false
	world.add_child(world.net)
	world._create_environment()
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(true)
	world._create_leafy_floor_ground()
	if "--rivers" in OS.get_cmdline_user_args() or "--water" in OS.get_cmdline_user_args():
		world._create_road()
		await preload("res://scripts/CityExpansion.gd")._ford(world)
	Coast.create(world, false)
	world._world_rng.seed = GameConst.WORLD_SEED
	await world._create_mountain_river()
	world._cover_ground.reserve(world)
	preload("res://scripts/RiverbankDetails.gd").create_course(world)
	preload("res://scripts/RiverbankDetails.gd").create_harvestable_bushes(world,false)
	await world._flush_prop_batches()
	world._load_forest_tree_pack()
	var trees: Node3D = Coast.Landscape.preview_forest(world._forest_tree_meshes, true)
	trees.position = Coast.LANDSCAPE_OFFSET
	world.add_child(trees)
	world.player = Node3D.new()
	world.add_child(world.player)
	for i in 6:
		await physics_frame

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if str(arg).begins_with("--preview-output="):
			output_dir = str(arg).trim_prefix("--preview-output=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	Engine.max_fps = 0
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	DisplayServer.window_move_to_foreground()
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(), true)
	# The fast river fixture omits the entire summit and its outcrops.
	if "--fast" in OS.get_cmdline_user_args() and "--mountains" not in OS.get_cmdline_user_args() and "--valley" not in OS.get_cmdline_user_args():
		await _fast_world()
	else:
		root.get_node("SaveGameManager").free()
		var stub := Profile.NoSave.new()
		stub.name = "SaveGameManager"
		root.add_child(stub)
		root.get_node("GameSession").selected_character_id = ""
		world = Profile.ProbeWorld.new()
		root.add_child(world)
		current_scene = world
		await world.profile_ready
		world.survivor_bot_mgr = null
		for animal in get_nodes_in_group("wildlife"):
			if animal is WildlifeController:
				animal.is_puppet = true
			elif animal is BirdController:
				animal.is_puppet = true
		world.player.set_physics_process(false)
		world.player.set_process(false)
		world.player.set_process_input(false)
	camera = Camera3D.new()
	camera.far = 2400.0
	world.add_child(camera)
	camera.make_current()
	await create_timer(2.0).timeout
	# Timers run after skeleton updates. Let rigs created by _shots() bind
	# their skins before the first draw, including the shadow pass.
	await process_frame
	_inventory()
	for spec in _shots():
		await _shot(spec[0], spec[1], spec[2], spec[3])
	print("MOUTH_PREVIEW_DONE")
	quit(0)
