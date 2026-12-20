extends SceneTree
## Exercise the graphical cloud client with a private, temporary session marker.

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var marker := ProjectSettings.globalize_path("res://build/tmp/idle-%d" % OS.get_process_id())
	if FileAccess.file_exists(marker) or DisplayServer.get_name() == "headless":
		quit(2)
		return
	OS.set_environment("LD_CLOUD_IDLE_FILE", marker)
	var session := preload("res://scripts/GameSession.gd").new()
	session.selected_character_id = "survivor"
	var world := Node.new()
	root.add_child(world)
	current_scene = world
	world.add_child(session)
	var overlay := CanvasLayer.new()
	overlay.name = "LoadingOverlay"
	world.add_child(overlay)
	Engine.max_fps = 45
	var file := FileAccess.open(marker, FileAccess.WRITE)
	file.close()
	await create_timer(.6).timeout
	var warmup_ok := RenderingServer.render_loop_enabled
	overlay.free()
	await create_timer(.6).timeout
	var suspended := not RenderingServer.render_loop_enabled
	var ticks := Engine.get_physics_frames()
	await create_timer(.4).timeout
	var running := Engine.get_physics_frames() > ticks and not paused and Engine.max_fps == 45
	DirAccess.remove_absolute(marker)
	await create_timer(.6).timeout
	var resumed := RenderingServer.render_loop_enabled and session.selected_character_id == "survivor"
	print("IDLE_RENDER warmup=", warmup_ok, " suspended=", suspended, " simulation=", running, " resumed=", resumed)
	quit(0 if warmup_ok and suspended == OS.get_cmdline_user_args().has("--cloud-mode") and running and resumed else 1)
