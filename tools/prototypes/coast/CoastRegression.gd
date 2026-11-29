extends SceneTree

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
	print("PASS " if ok else "FAIL ", message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var pilot = load("res://Coast.tscn").instantiate()
	root.add_child(pilot)
	pilot.set_physics_process(false)
	await physics_frame
	await physics_frame
	var dt := 1.0 / Engine.physics_ticks_per_second
	var start_x: float = pilot.walker.position.x
	for code in [KEY_D,KEY_RIGHT]:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = true
		Input.parse_input_event(key)
		Input.flush_buffered_events()
		for step in 8:
			await physics_frame
			pilot._physics_process(dt)
		key.pressed = false
		Input.parse_input_event(key)
		Input.flush_buffered_events()
		check(is_equal_approx(start_x,pilot.walker.position.x) if code==KEY_D else pilot.walker.position.x>start_x+.2,
			"La letra no mueve; la flecha si (tecla %s)"%OS.get_keycode_string(code))
	pilot._reset()
	for i in 152:
		await physics_frame
		pilot._walk(Vector3.FORWARD, dt)
	check(pilot.walker.position.z < 1 and pilot.walker.position.y > .9,
		"La capsula entra por la puerta desde el camino: %s" % pilot.walker.position)
	for i in 150:
		await physics_frame
		pilot._walk(Vector3.RIGHT, dt)
	check(pilot.walker.position.x < 7, "La pared lateral no es atravesable")
	for index in 2:
		var sign_x := 1 if index == 0 else -1
		var dock_z := 13 if index == 0 else -15
		pilot.walker.position = Vector3(36*sign_x,.94,dock_z)
		pilot._interact()
		check(pilot.helm == pilot.boats[index], "Embarque en muelle %d" % index)
		if pilot.helm == null:
			continue
		var start: Vector3 = pilot.helm.position
		var other: Vector3 = pilot.boats[1-index].position
		for i in 180:
			pilot._row(Vector2.UP,dt)
		check((pilot.helm.position.x-start.x)*sign_x > 12 and pilot.boats[1-index].position == other,
			"El bote navega y el otro sigue amarrado: %s" % pilot.helm.position)
		pilot._interact()
		check(pilot.helm != null, "Sin desembarco en mar abierto")
		var island := Vector3(290,0,6) if index == 0 else Vector3(-235,0,-4)
		var direction: Vector3 = island - pilot.helm.position
		pilot.helm.rotation.y = atan2(direction.x,direction.z)
		for i in 4000:
			pilot._row(Vector2.UP,dt)
		var stopped: Vector3 = pilot.helm.position
		pilot._row(Vector2.UP,dt)
		check(stopped.is_equal_approx(pilot.helm.position) and stopped.distance_to(island) > 7,
			"El casco se detiene frente a la isla: %s" % stopped)
		pilot._interact()
		check(pilot.helm == null and pilot.walker.position.y > 0,
			"Desembarco sobre la playa, no en el agua")
		pilot._reset()
	if "--render" in OS.get_cmdline_user_args():
		for point in [Vector3(0,2.5,12),Vector3(4,2.9,1.6),Vector3(43,2.3,16)]:
			pilot.cam.position = point
			pilot.cam.look_at(Vector3(4.25,2.15,-.65) if point.x == 4 else
				(Vector3(71,2,6) if point.x > 40 else Vector3(0,2.5,0)))
			for frame in 12:
				await RenderingServer.frame_post_draw
			print("RENDER ",point," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				" primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
	print("CoastRegression errors=",failures)
	quit(1 if failures else 0)
