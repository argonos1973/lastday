extends SceneTree

const C = preload("res://scripts/EastCoast.gd")

class ProfileWorld extends "res://scripts/Main.gd":
	signal loaded
	func _ready() -> void:
		await super()
		loaded.emit()
	func _save_world_change_silent() -> void:
		pass

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var old := root.get_node("SaveGameManager")
	root.remove_child(old)
	old.free()
	root.get_node("GameSession").selected_character_id = ""
	root.size = Vector2i(1280,720)
	var world := ProfileWorld.new()
	var load_started:=Time.get_ticks_msec()
	root.add_child(world)
	current_scene = world
	await world.loaded
	print("COAST_LOAD ms=",Time.get_ticks_msec()-load_started)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	world.player.set_physics_process(false)
	# The independent benchmark camera must not look through the avatar's shoes.
	world.player.hide()
	if world.hud!=null:
		world.hud.set_process(false)
		world.hud.visible=false
	if world._debug_overlay!=null:
		world._debug_overlay.visible=false
	if world._bot_ai_debug_overlay!=null:
		world._bot_ai_debug_overlay.visible=false
	for spec in [["fachada",C.STATION+Vector3(12,8,18),C.STATION+Vector3.UP*4],
			["interior",C.STATION+Vector3(.8,1.75,3.5),C.STATION+Vector3(-2.7,1.2,-.6)],
			["planta2",C.STATION+Vector3(-3.25,5.55,-3.85),C.STATION+Vector3(.5,4.9,.5)],
			["muelle",C.PIER+Vector3(4,2,4),C.CAY],
			["norte",Vector3(513,2.6,-400),Vector3(499,.3,-320)],
			["isla",C.CAY+Vector3(-90,7,15),C.CAY+Vector3.UP*10],
			["base_militar",C.CAY+Vector3(-58,13,43),C.CAY+Vector3.UP*5],
			["campamento",C.SALT_ISLAND+Vector3(0,12,43),C.SALT_ISLAND+Vector3.UP*4],
			["pueblo",Vector3(9,2,0),Vector3(9,2,45)]]:
		world.player.position = spec[1]
		camera.position = spec[1]
		camera.look_at(spec[2])
		for enabled in [false,true]:
			for node in get_nodes_in_group("east_coast"):
				if node is Node3D:
					node.visible = enabled
			for i in 45:
				await process_frame
			var samples: Array[float]=[]
			var draws := 0.0
			var tris := 0.0
			var physics_ms:=0.0
			for i in 90:
				var t:=Time.get_ticks_usec()
				await RenderingServer.frame_post_draw
				samples.append((Time.get_ticks_usec()-t)*.001)
				draws+=Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME)
				tris+=Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)
				physics_ms+=Performance.get_monitor(Performance.TIME_PHYSICS_PROCESS)*1000.0
			samples.sort()
			print("COAST_FRAME ",spec[0]," visible=",enabled," p50_ms=",samples[45]," p95_ms=",samples[85],
				" draws=",roundi(draws/90)," primitives=",roundi(tris/90)," physics_ms=",physics_ms/90,
				" renderer_texture_bytes=",Performance.get_monitor(Performance.RENDER_TEXTURE_MEM_USED))
			if enabled:
				root.get_texture().get_image().save_png("res://build/tmp/east-"+str(spec[0])+".png")
	world._scene_quitting=true
	world.queue_free()
	for i in 8:
		await process_frame
	quit()
