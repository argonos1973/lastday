extends "res://tools/debug/SailboatRegression.gd"
## Run headless or add -- --preview to inspect the boats on coastal water.
## Never load a save or join a live session.
const OUTPUT := "res://build/tmp/sailing_spray/"

func run() -> void:
	var preview := "--preview" in OS.get_cmdline_user_args()
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = SailNetwork.new()
	world.net.is_dedicated_server = false
	world.net.is_connected = false
	world.add_child(world.net)
	wind(8.0, 270.0)
	var camera: Camera3D
	if preview:
		camera = _preview_camera(world)
		C.create(world, false)
		world.east_boats.eastlarge.release_tow()
		for craft in world.east_boats.values():
			craft.set_process(false)
			craft.set_physics_process(false)
	else:
		world.east_boats = {"eastsail": preload("res://scripts/Sailboat.gd").new(),
			"eastlarge": preload("res://scripts/LargeSailboat.gd").new(),
			"eastfish": preload("res://scripts/Gelliswick.gd").new()}
		for craft in world.east_boats.values():
			world.add_child(craft)
			craft.set_process(false)
			craft.set_physics_process(false)
	for id in ["eastsail", "eastlarge"]:
		var boat = world.east_boats[id]
		reset(boat, OPEN_WATER, 0)
		boat._process(DT)
		check(boat.visual.find_child("FittedMarineHardware", true, false) != null, id + " fitted Blender details")
		check(not boat._bow_crests[0].visible and not boat._bow_spray[1].emitting, id + " no spray at rest")
		boat.heel = .16
		boat.boom = -.72
		boat.jib = -.48
		boat.sail_fill = -.82
		boat.velocity = boat.global_basis.z * 4.1
		for i in 25:
			boat.position += boat.velocity * DT
			boat._process(DT)
		var bow: Vector3 = boat._bow_foam[0].global_position
		var bow_z := 6.4 if id == "eastlarge" else 3.05
		check(absf(boat._bow_foam[0].position.z - bow_z) < .15 and boat._wake.position.z < -bow_z,
			id + " foam and wake placed at opposite waterline ends")
		check(absf(bow.y - boat.surface_height_at(bow)) < .001, id + " spray starts at local swell height")
		check(boat._bow_crests[0].visible and boat._bow_spray[0].emitting and
			boat._bow_spray[0].amount_ratio > boat._bow_spray[1].amount_ratio, id + " leeward bow throws more spray")
		# Drive the stem into a crest while the boat moves at constant speed.
		boat._bow_cooldown = 0.0
		boat.visual.position.y -= .35
		boat._emit_sail_fx(DT, false)
		check(boat._bow_cooldown > 0 and boat._fx.slam.position.z > bow_z - .15, id + " bow impact pulse")
		if preview:
			await _capture(camera, boat, id)
		boat.velocity = boat.global_basis.z * -2.0
		for i in 32:
			boat.position += boat.velocity * DT
			boat._process(DT)
		check(boat._wake.position.z > bow_z and boat._bow_spray[0].position.z < -bow_z,
			id + " reversal swaps entry and wake")
		boat.position.x += 120
		boat._process(DT)
		check(boat._surface_wake.samples.is_empty() and not boat._bow_crests[1].visible and
			not boat._bow_foam[0].emitting and is_zero_approx(boat._bow_rise), id + " network jump clears wake")
	await _trawler(world.east_boats.eastfish, camera)
	world._scene_quitting = true
	world._quit_final_sent = true
	print("SAILING_SPRAY_ERRORS=", errors)
	quit(1 if errors else 0)


func _trawler(boat, camera: Camera3D) -> void:
	reset(boat, OPEN_WATER + Vector3.RIGHT * 90, PI / 2)
	boat._process(DT)
	var wake = boat._surface_wake
	check(wake.samples.is_empty() and not boat._wake.emitting, "No diesel wash at the mooring")
	boat.anchored = false
	var dt := 1.0 / 24
	for stage in ["slow", "cruise", "turn", "reverse", "stop"]:
		var speed: float = {"slow":1.4, "cruise":boat.CRUISE, "turn":boat.CRUISE,
			"reverse":-boat.ASTERN, "stop":0.0}[stage]
		var previous_track: int = wake.track
		var before: Vector3 = boat._wake.global_position
		for i in (216 if stage in ["cruise", "stop"] else 82):
			if stage == "turn":
				boat.rotation.y -= .17 * dt
			boat.velocity = boat.global_basis.z * speed
			boat.global_position += boat.velocity * dt
			boat._process(dt)
		if stage == "stop":
			check(not boat._wake.emitting and wake.samples.is_empty() and wake.mesh.get_surface_count() == 0,
				"Residual trail dissipates at rest")
			continue
		if wake.samples.is_empty():
			check(false, "Missing trail: " + stage)
			return
		var tip: Dictionary = wake.samples.back()
		var off: Vector3 = boat.to_local(tip.pos)
		check(absf(off.x) < 1.0 and absf(off.z + signf(speed) * 18.4) < 1.1
			and absf(tip.pos.y - boat.surface_height_at(tip.pos) - .02) < .01,
			"Foam starts at the trailing waterline: " + stage)
		if stage == "cruise":
			check(tip.span < 5.9 and tip.span + tip.width < 8.6 and wake.samples[0].span > 14,
				"Quarter waves leave the rounded stern before spreading")
		if stage == "turn":
			var held := false
			for row in wake.samples:
				held = held or (row.pos.distance_to(before) < 1.4 and row.right.angle_to(tip.right) > .45)
			check(held, "The stern turns without dragging older foam sideways")
		if stage == "reverse":
			check(tip.track != previous_track and tip.span < 1.6, "No band across the ship on reversal")
		if camera != null:
			var sign_z := signf(speed)
			camera.position = boat.to_global(Vector3(32, 46, -52 * sign_z))
			camera.look_at(boat.to_global(Vector3(0, 1, -19 * sign_z)))
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OUTPUT + "eastfish_" + stage + ".png")
	boat.position.x += 200
	boat._process(DT)
	check(wake.samples.is_empty() and not boat._wake.emitting, "No foam after a network snap")


func _preview_camera(world) -> Camera3D:
	root.size = Vector2i(1350, 810)
	root.msaa_3d = Viewport.MSAA_4X
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(OUTPUT))
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color(.16, .39, .63)
	sky.sky_horizon_color = Color(.72, .81, .86)
	sky.ground_horizon_color = sky.sky_horizon_color
	env.environment.sky.sky_material = sky
	env.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(.75, .85, 1)
	env.environment.ambient_light_energy = .35
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, 50, 0)
	sun.light_energy = .65
	sun.shadow_enabled = true
	world.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 52
	world.add_child(camera)
	camera.make_current()
	return camera


func _capture(camera: Camera3D, boat, id: String) -> void:
	var scale_ := 1.93 if id == "eastlarge" else 1.0
	for i in 68:
		boat.position += boat.velocity * DT
		boat._process(DT)
		var eye := Vector3(3.1, 1.77, 5.2)
		var target := Vector3(.51, .8, 2.55)
		var shot := "bow"
		if i >= 44:
			eye = Vector3(10.7, 3.5, 6.7)
			target = Vector3(.34, 4.35, .35)
			shot = "underway"
		if i >= 56:
			eye = Vector3(3.6, 2.4, -6.55)
			target = Vector3(.15, .95, -2.30)
			shot = "stern"
		camera.global_position = boat.to_global(eye * scale_)
		camera.look_at(boat.to_global(target * scale_))
		await process_frame
		if i in [43, 55, 67]:
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(OUTPUT + id + "_" + shot + ".png")
