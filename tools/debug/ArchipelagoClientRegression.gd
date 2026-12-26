extends "res://tools/debug/NorthValleyClientRegression.gd"
## Exercise the rendered island approaches in a local, unsaved world.
const Coast = preload("res://scripts/EastCoast.gd")
const Supplies = Coast.Supplies
const Walker = preload("res://tools/debug/NorthCoastAccessRegression.gd").Walker

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("ArchipelagoClientRegression requires a renderer")
		quit(1)
		return
	var out := _preview_output()
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
	var world := await generate_world(World.new(),false,true)
	world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 12.0
	world.day_cycle._update_lighting()
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	var camera := Camera3D.new()
	camera.far = 4000
	world.add_child(camera)
	camera.make_current()
	world.player = camera
	for i in Supplies.OUTER.size():
		var key: String = Supplies.KEYS[i]
		var at := Supplies.hut(i)
		var pad := Supplies.pad(i)
		var floor := world.east_ground_hit(pad)
		check(not floor.is_empty() and absf(floor.position.y-pad.y)<.01
			and world.has_node("IslandPad_"+key),key+": landing mark on the collision surface")
		check(world.has_node("IslandLodge_"+key+"/TimberLodge") and world.has_node("CoastPump_"+key),
			key+": lodge and water supply visible")
		camera.position = at+Vector3(-85,87,-125)
		world._north_landscape.follow(camera.position,Vector3.ZERO)
		await _drain_sectors(world._north_landscape._sectors)
		if not out.is_empty():
			await _capture(world,camera,out,key,camera.position,Supplies.OUTER[i]+Vector3.UP*8,12)
			await _capture(world,camera,out,key+"-lodge",at+Vector3(-3,2.2,-15),at+Vector3.UP*2,8)
		world.player = actor
		actor.position = at+Vector3(0,.05,-8)
		actor.velocity = Vector3.ZERO
		await physics_frame
		for target: Vector3 in [at,at+Vector3.FORWARD*8]:
			actor.rotation.y = PI if target==at else 0.0
			Input.action_press("move_forward")
			for step in 240:
				actor._physics_process_impl(1.0/60)
				if absf(actor.position.z-target.z)<.15:
					break
			Input.action_release("move_forward")
			check(actor.position.distance_to(target)<.4 and world._is_player_in_house(actor.position)==(target==at),
				key+": walk through the door at "+str(actor.position))
		world.player = camera
	print("ARCHIPELAGO_CLIENT failures=",failures)
	quit(int(failures>0))
