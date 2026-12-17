extends "res://tools/debug/RiverMouthPreview.gd"
## Use with the imported game or its isolated preview, not the Terrain3D editor.
## RiverMouthPreview replaces save I/O and generates the full client world.

const TRAVEL := [
	[Vector3(-176,36,-349), Vector3(-222,62,-391), Vector3(-327,38,-462), Vector3(-373,51,-473), 39.0],
	[Vector3(-220,82,-227), Vector3(-314,108,-196), Vector3(-373,45,-377), Vector3(-403,53,-385), 46.0],
	[Vector3(-316,91,-411), Vector3(-401,81,-401), Vector3(-443,54,-465), Vector3(-484,43,-366), 52.0],
]
const RANGE_TRAVEL := [
	[Vector3(-100,38,95), Vector3(-135,31,202), Vector3(-187,14,151), Vector3(-184,15,172), 44.0],
	[Vector3(-92,28,1022), Vector3(-205,45,1110), Vector3(-245,14,1040), Vector3(-359,31,1131), 45.0],
	[Vector3(1967,51,-98), Vector3(2090,34,-132), Vector3(2068,16,-175), Vector3(2092,25,-187), 46.0],
]
const HIKERS := {
	"escala-pino": Vector2(-357.62, -272.18),
	"escala-abeto": Vector2(-320.83, -271.94),
	"escala-ladera": Vector2(-301.45, -280.94),
}
var _timing := false

func _initialize() -> void:
	if "--stills-only" not in OS.get_cmdline_user_args():
		DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	process_frame.connect(_draw_when_hidden, CONNECT_DEFERRED)
	super()

func _draw_when_hidden() -> void:
	if not DisplayServer.window_can_draw():
		# A forced draw can emit a second frame_post_draw in the same tick.
		# It is fine for stills, but would double the speed of the benchmark.
		if _timing:
			push_error("Window hidden during flight; discard this timing run")
			quit(1)
			return
		RenderingServer.force_draw(false, 1.0 / 60.0)

func _inventory() -> void:
	# The full world reads live weather independently of the --noon clock.
	world._weather_effect_timer = -INF
	world._weather_target = {"cloud": 0.15, "rain": 0.0, "darkness": 0.0, "fog": 0.0}
	world._weather_visual = world._weather_target.duplicate()
	world._cloud_displacement = Vector3.ZERO
	for particles in [world._rain_particles, world._snow_particles, world._rain_splash_particles]:
		if particles != null:
			particles.emitting = false
			particles.hide()
	world._update_weather_visuals(0.1)
	world.day_cycle.set_process(false)
	# Reproduce the seasonal sun used for the reference on 15 December, CET.
	world.day_cycle._sunrise = 6.93268721
	world.day_cycle._sunset = 19.43268721
	world.day_cycle._peak_elevation = 26.68491598
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()
	print("VIEWPORT ", root.size, " scale=", root.scaling_3d_scale, " limit=", Engine.max_fps,
		" lod=", root.mesh_lod_threshold, " fog=", world.day_cycle.world_environment.environment.fog_density,
		" sun=", world.day_cycle.sun.rotation_degrees)

func _shots() -> Array:
	if "--ranges" in OS.get_cmdline_user_args():
		return [
			["sierra", Vector3(-231,97,-228), Vector3(-378,43,-373), 45.0],
			["noreste", Vector3(196,58,-421), Vector3(287,20,-547), 39.0],
			["oeste", Vector3(-389,43,-139), Vector3(-569,27,-254), 39.0],
			["cadenas", Vector3(-244,51,429), Vector3(-316,23,558), 41.0],
			["libre", Vector3(115,42,487), Vector3(275,25,554), 40.0],
			["paso", Vector3(-66,25,512), Vector3(-193,15,571), 42.0],
			["monte", Vector3(-68,25,-352), Vector3(-113,11,-389), 41.0],
			["interior", Vector3(-116,30,114), Vector3(-186,11,166), 37.0],
			["monte-este", Vector3(364,27,242), Vector3(308,10,252), 40.0],
			["loma", Vector3(-188,33,259), Vector3(-158,9,296), 40.0],
			["pinares", Vector3(263,52,399), Vector3(362,10,361), 42.0],
			["sur", Vector3(-264,48,1059), Vector3(-362,23,1131), 45.0],
			["valle", Vector3(65,67,983), Vector3(28,22,1175), 38.0],
			["paso-sur", Vector3(-93,28,1022), Vector3(-246,12,1040), 34.0],
			["costa", Vector3(490,52,1032), Vector3(336,26,1147), 40.0],
			["aguja", Vector3(2000,52,-121), Vector3(2076,15,-172), 39.0],
			["aguja-doble", Vector3(2090,34,-132), Vector3(2092,25,-187), 48.0],
			["faro", Vector3(1497,54,188), Vector3(1576,18,127), 42.0],
			["islanorte", Vector3(830,47,-231), Vector3(763,6,-310), 40.0],
			["pinos", Vector3(927,48,730), Vector3(821,6,687), 39.0],
			["sal", Vector3(1012,33,562), Vector3(949,5,530), 40.0],
			["route", Vector3.ZERO, Vector3.ONE, 44.0],
		]
	return [
		["conjunto", Vector3(-231,97,-228), Vector3(-378,43,-373), 45.0],
		["cumbre", Vector3(-226,98,-230), Vector3(-375,37,-375), 55.0],
		["norte", Vector3(-220,34,-391), Vector3(-355,24,-511), 49.0],
		["este", Vector3(-164,33,-392), Vector3(-366,39,-479), 33.0],
		["circo", Vector3(-270,78,-373), Vector3(-395,53,-482), 43.0],
		["vuelta", Vector3(-367,50,-446), Vector3(-475,62,-463), 58.0],
		["torre", Vector3(-308,81,-319), Vector3(-405,61,-415), 52.0],
		["entrada", Vector3(-321,57,-349), Vector3(-327,61,-437), 61.0],
		["collado", Vector3(-347,75,-425), Vector3(-423,58,-472), 45.0],
		["oeste", Vector3(-367,112,-266), Vector3(-482,51,-388), 45.0],
		["cauce", Vector3(-339,13,-216), Vector3(-375,59,-375), 52.0],
		["ramal", Vector3(-449,28,-305), Vector3(-490,52,-364), 58.0],
		["espalda", Vector3(-449,106,-416), Vector3(-350,49,-452), 48.0],
		["panorama", Vector3(-297,100,-159), Vector3(-367,39,-376), 41.0],
		["sur", Vector3(-403,37,-182), Vector3(-434,35,-331), 43.0],
		["rasante", Vector3(-216,24,-452), Vector3(-352,47,-479), 43.0],
		["macizo", Vector3(-180,111,-347), Vector3(-370,54,-407), 38.0],
		["cerca", Vector3(-228,27,-417), Vector3(-310,15,-478), 52.0],
		["giro", Vector3(-438,45,-424), Vector3(-457,67,-464), 64.0],
		["cabecera", Vector3(-380,49,-448), Vector3(-366,68,-475), 63.0],
		["pie", Vector3(-226,2.6,-263), Vector3(-266,2.7,-268), 58.0],
		["arcen", Vector3(-159,0.48,-253.6), Vector3(-173,0.6,-252), 57.0],
		["asfalto", Vector3(-340,12.35,-258), Vector3(-376,16.5,-261), 60.0],
		["curva", Vector3(-437,43.2,-433), Vector3(-404,46.6,-451), 60.0],
		["pinar", Vector3(-276,32,-338), Vector3(-336,36,-331), 48.0],
		["ladera", Vector3(-238,53,-346), Vector3(-332,31,-391), 38.0],
		["limite", Vector3(-345,61,-421), Vector3(-396,54,-431), 49.0],
		["explanada", Vector3(-330,59,-348), Vector3(-368,58,-358), 65.0],
		["espolon", Vector3(-285,39,-279), Vector3(-354,21,-282), 48.0],
		["escala-pino", Vector3(-364.34,16.26,-270.28), Vector3(-358.33,17.65,-273.47), 48.0],
		["escala-abeto", Vector3(-326.87,10.28,-268.28), Vector3(-321.94,10.31,-272.96), 51.0],
		["escala-ladera", Vector3(-294.53,6.06,-282.15), Vector3(-300.79,7.46,-279.49), 51.0],
		["aciculas", Vector3(-315.60,13.41,-282.76), Vector3(-316.5,14.22,-284.37), 54.0],
		["ramas", Vector3(-303.31,14.93,-294.74), Vector3(-304.45,15.67,-296.2), 54.0],
		["tronco", Vector3(-299.68,6.12,-278.01), Vector3(-300.79,6.60,-279.49), 54.0],
		["sierra-sur", Vector3(-264,48,1059), Vector3(-362,23,1131), 45.0],
		["monte-interior", Vector3(-68,25,-352), Vector3(-120,11,-389), 41.0],
		["manantial", Vector3(-349,6,-225), Vector3(-347,3,-247), 55.0],
		["vado-pueblo", Vector3(24,4,-48), Vector3(8,.1,-65), 65.0],
		["vado-paso", Vector3(8,2,-49), Vector3(8,.1,-65), 72.0],
		["vado-ciudad", Vector3(27,4,371), Vector3(8,.1,385.5), 65.0],
		["route", Vector3.ZERO, Vector3.ONE, 44.0],
	]

func _frustum_breakdown(label: String) -> void:
	print("CAMERA ", label, " ", camera.global_transform, " fov=", camera.fov, " hour=", world.day_cycle.time_of_day)

func _shot(label: String, pos: Vector3, target: Vector3, fov: float) -> void:
	if label != "route":
		var hiker: PlayerController
		if HIKERS.has(label) and label in OS.get_cmdline_user_args():
			var site: Vector2 = HIKERS[label]
			var foot := Vector3(site.x, 0, site.y)
			foot.y = world._get_ground_height(foot) + .025
			hiker = PlayerController.new()
			hiker.is_puppet = true
			world.add_child(hiker)
			hiker.setup_as_puppet()
			hiker.puppet_apply_visuals("Camiseta,Pantalones,Botas militares", "", "Mochila pequena",
				[Color("b65124"), Color("484639"), Color("392b22")])
			hiker.puppet_apply(foot, atan2(foot.x - target.x, foot.z - target.z), "idle")
		await super._shot(label, pos, target, fov)
		if hiker != null:
			hiker.free()
		return
	var args := OS.get_cmdline_user_args()
	if "--stills-only" not in args:
		await _travel(false)
		if "--repeat" in args:
			await _travel(false, "route-2.json")
		if "--film" in args:
			await _travel(true)
	world.queue_free()
	await process_frame
	await process_frame

func _travel(record: bool, report := "route.json") -> void:
	var vp := root.get_viewport_rid()
	var samples := {"frames": [], "gpu": [], "cpu": [], "triangles": [], "draws": []}
	var count := 150 if record else 240
	var frame := 0
	if record:
		DirAccess.make_dir_recursive_absolute(output_dir.path_join("vuelo"))
	var routes := RANGE_TRAVEL if "--ranges" in OS.get_cmdline_user_args() else TRAVEL
	for path in routes:
		await _settle_view(path[0], path[2], path[4])
		print("TRACK ", path, " count=", count)
		_timing = not record
		var tick := Engine.get_process_frames()
		var now := Time.get_ticks_usec()
		for i in count:
			var t := float(i) / float(count - 1)
			camera.global_position = path[0].lerp(path[1], t)
			camera.look_at(path[2].lerp(path[3], t))
			var p := camera.global_position
			p.y = world._get_ground_height(p) + .30
			world.player.global_position = p
			world._update_grass_visibility()
			world._update_near_ground_cover()
			await RenderingServer.frame_post_draw
			if record:
				var name := output_dir.path_join("vuelo/%04d.jpg" % frame)
				if root.get_texture().get_image().save_jpg(name, .96) != OK:
					push_error(name)
					quit(1)
					return
			else:
				var next := Time.get_ticks_usec()
				if Engine.get_process_frames() == tick or not DisplayServer.window_can_draw():
					push_error("Duplicate or occluded frame during flight; discard this timing run")
					quit(1)
					return
				tick = Engine.get_process_frames()
				samples.frames.append((next-now)*.001)
				now = next
				samples.gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(vp))
				samples.cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(vp) + RenderingServer.get_frame_setup_time_cpu())
				samples.triangles.append(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
				samples.draws.append(Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
			frame += 1
		_timing = false
		print("ROUTE film=", record, " frames=", frame)
	if not record:
		samples.memory = Performance.get_monitor(Performance.MEMORY_STATIC)
		samples.vram = Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)
		samples.renderer = RenderingServer.get_current_rendering_method()
		samples.device = RenderingServer.get_video_adapter_name()
		samples.resolution = str(root.size)
		samples.scale = root.scaling_3d_scale
		samples.limit = Engine.max_fps
		samples.lod = root.mesh_lod_threshold
		var trace := FileAccess.open(output_dir.path_join(report), FileAccess.WRITE)
		trace.store_string(JSON.stringify(samples))
		trace.close()
