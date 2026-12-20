extends SceneTree
## Exercise the graphical cloud client with a private, temporary session marker.

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var marker := ProjectSettings.globalize_path("res://build/tmp/idle-%d" % OS.get_process_id())
	var shared := marker + "-shared"
	if FileAccess.file_exists(marker) or FileAccess.file_exists(shared) or DisplayServer.get_name() == "headless":
		quit(2)
		return
	OS.set_environment("LD_CLOUD_IDLE_FILE", marker)
	OS.set_environment("LD_CLOUD_SHARED_FILE", shared)
	var session := preload("res://scripts/GameSession.gd").new()
	session.selected_character_id = "survivor"
	var world := Node.new()
	root.add_child(world)
	current_scene = world
	world.add_child(session)
	var env := WorldEnvironment.new()
	env.name = "WorldEnvironment"
	env.environment = Environment.new()
	var sky := Sky.new()
	sky.radiance_size = Sky.RADIANCE_SIZE_128
	sky.process_mode = Sky.PROCESS_MODE_QUALITY
	env.environment.sky = sky
	world.add_child(env)
	var size := root.size
	var patch := ColorRect.new()
	patch.size = Vector2(64, 64)
	patch.color = Color.RED
	world.add_child(patch)
	var overlay := CanvasLayer.new()
	overlay.name = "LoadingOverlay"
	world.add_child(overlay)
	Engine.max_fps = 45
	var file := FileAccess.open(marker, FileAccess.WRITE)
	file.close()
	await create_timer(.6).timeout
	var warmup_ok := RenderingServer.render_loop_enabled and root.get_texture().get_image().get_pixel(10, 10).r > .8
	overlay.free()
	await create_timer(.6).timeout
	var suspended := not RenderingServer.render_loop_enabled
	# Emulate a pending resource flush: it draws without presenting the window.
	patch.color = Color.GREEN
	await process_frame
	RenderingServer.force_draw(false)
	await process_frame
	var frozen := root.get_texture().get_image().get_pixel(10, 10).r > .8
	var ticks := Engine.get_physics_frames()
	await create_timer(.4).timeout
	var running := Engine.get_physics_frames() > ticks and not paused and Engine.max_fps == 45
	DirAccess.remove_absolute(marker)
	await create_timer(.6).timeout
	var resumed := RenderingServer.render_loop_enabled and session.selected_character_id == "survivor"
	resumed = resumed and root.get_texture().get_image().get_pixel(10, 10).g > .8
	var cloud := OS.get_cmdline_user_args().has("--cloud-mode")
	var budget_ok := true
	for scale: float in [1.0, .75]:
		root.scaling_3d_scale = scale
		FileAccess.open(shared, FileAccess.WRITE).close()
		await create_timer(.5).timeout
		budget_ok = budget_ok and root.size == size and Engine.max_fps == 45
		budget_ok = budget_ok and is_equal_approx(root.scaling_3d_scale, minf(scale, .85) if cloud else scale)
		budget_ok = budget_ok and sky.radiance_size == (Sky.RADIANCE_SIZE_64 if cloud else Sky.RADIANCE_SIZE_128)
		budget_ok = budget_ok and sky.process_mode == (Sky.PROCESS_MODE_INCREMENTAL if cloud else Sky.PROCESS_MODE_QUALITY)
		DirAccess.remove_absolute(shared)
		await create_timer(.5).timeout
		budget_ok = budget_ok and root.size == size and is_equal_approx(root.scaling_3d_scale, scale)
		budget_ok = budget_ok and sky.radiance_size == Sky.RADIANCE_SIZE_128 and sky.process_mode == Sky.PROCESS_MODE_QUALITY
	print("IDLE_RENDER warmup=", warmup_ok, " suspended=", suspended, " frozen=", frozen, " simulation=", running,
		" resumed=", resumed, " shared_budget=", budget_ok)
	quit(0 if warmup_ok and suspended == cloud and frozen == cloud and running and resumed and budget_ok else 1)
