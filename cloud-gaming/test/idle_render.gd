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
	print("IDLE_RENDER warmup=", warmup_ok, " suspended=", suspended, " frozen=", frozen, " simulation=", running, " resumed=", resumed)
	var cloud := OS.get_cmdline_user_args().has("--cloud-mode")
	quit(0 if warmup_ok and suspended == cloud and frozen == cloud and running and resumed else 1)
