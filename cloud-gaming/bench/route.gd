extends SceneTree
## Run the real client camera route, without a connection or a save. Hold the
## faster loader at the start line so both streams measure the same movement.

class Route extends "res://tools/debug/CombatProfileRunner.gd":
	var marker: ColorRect
	var presses := 0
	var releases := 0
	var rates: Array[float] = []
	var window_started := 0
	var window_frames := 0
	var hud_probe := {}

	func _exercise_hud() -> void:
		# CombatProfileRunner normally releases the cursor for scripted turns.
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var yaw: float = player.rotation.y
		marker.color = Color.CYAN
		while not world.hud.inventory_visible or Input.mouse_mode != Input.MOUSE_MODE_VISIBLE:
			await get_tree().process_frame
		marker.color = Color.MAGENTA
		while world.hud.inventory_visible or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED:
			await get_tree().process_frame
		hud_probe.menu_yaw = angle_difference(yaw, player.rotation.y)
		yaw = player.rotation.y
		var start: Vector3 = player.global_position
		marker.color = Color.YELLOW
		while not player.is_sprinting or player.global_position.distance_to(start) < .2:
			await get_tree().process_frame
		hud_probe.turn_yaw = angle_difference(yaw, player.rotation.y)
		hud_probe.distance = player.global_position.distance_to(start)
		marker.color = Color.WHITE
		while Input.is_action_pressed("move_forward") or Input.is_action_pressed("sprint") or player.is_sprinting:
			await get_tree().process_frame

	func _sample_rate() -> void:
		window_frames += 1
		var now := Time.get_ticks_usec()
		if now - window_started >= 1000000:
			rates.append(1000000.0 * window_frames / (now - window_started))
			window_frames = 0
			window_started = now

	func _scenario(label: String, seconds: float, tick: Callable) -> void:
		if label != "client_turn":
			return
		# CombatProfileRunner disables VSync to measure work over budget.
		if OS.get_cmdline_user_args().has("--session-vsync") and GraphicsSettings.vsync():
			DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_ENABLED)
		var layer := CanvasLayer.new()
		layer.layer = 1000
		add_child(layer)
		marker = ColorRect.new()
		marker.position = Vector2(8, 8)
		marker.size = Vector2(96, 96)
		marker.mouse_filter = Control.MOUSE_FILTER_IGNORE
		layer.add_child(marker)
		if OS.get_cmdline_user_args().has("--check-hud"):
			await _exercise_hud()
		# Godot dispatches input in reverse tree order. Only the timed
		# probe should receive its Q pulses, not the world's build menu.
		get_parent().move_child(self, -1)
		marker.color = Color.BLUE
		print("BENCH_READY fps=", Engine.max_fps)
		while not FileAccess.file_exists("/out/go"):
			await get_tree().create_timer(0.2).timeout
		marker.color = Color.RED
		window_started = Time.get_ticks_usec()
		get_tree().process_frame.connect(_sample_rate)
		await super._scenario(label, seconds, tick)
		get_tree().process_frame.disconnect(_sample_rate)
		var sky: Sky = world.get_node("WorldEnvironment").environment.sky
		var result := FileAccess.open("/out/route.json", FileAccess.WRITE)
		result.store_string(JSON.stringify({"game": rows[0], "fps_windows": rates, "hud": hud_probe, "presses": presses,
			"shared_sky": sky.process_mode == Sky.PROCESS_MODE_INCREMENTAL and sky.radiance_size == Sky.RADIANCE_SIZE_64,
			"scale": get_viewport().scaling_3d_scale,
			"vsync": DisplayServer.window_get_vsync_mode(),
			"releases": releases, "cap": Engine.max_fps}))
		result.close()

	func _input(event: InputEvent) -> void:
		if marker == null or not event is InputEventKey or event.keycode != KEY_Q:
			return
		get_viewport().set_input_as_handled()
		if event.echo:
			return
		if event.pressed:
			presses += 1
			marker.color = Color.GREEN if presses % 2 else Color.RED
		else:
			releases += 1

func _initialize() -> void:
	root.add_child.call_deferred(Route.new())
