extends "res://tools/debug/NorthValleyClientRegression.gd"
## Aim at every actual eyepiece in the client, including both moving decks.

const Optics = preload("res://scripts/FieldOptics.gd")
const EastCoast = preload("res://scripts/EastCoast.gd")

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("FieldOpticsRegression requires a renderer")
		quit(1)
		return
	var out := _preview_output()
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
	var world := await generate_world(World.new(),false,true)
	world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()
	var actor := Hiker.new()
	world.player = actor
	world.add_child(actor)
	actor.set_physics_process(false)
	actor.stats.set_process(false)
	actor.camera.make_current()
	var seen := {}
	var count := 0
	var ship = world.east_boats.eastfish
	ship.set_process(false)
	ship.set_physics_process(false)
	await physics_frame
	for device: Optics.Instrument in get_nodes_in_group("field_optics"):
		var kind := "tent"
		var at: Vector3 = device.to_global(Vector3(0,-device.position.y,1.52))
		actor.rowing_boat = device.aboard
		actor._boat_standing = device.aboard != null
		if device.objective.is_finite():
			kind = "telescope"
			at = device.to_global(Vector3(0,-device.position.y,2.38))
		elif device.aboard != null:
			var bridge := device.position.y>9
			kind = "bridge" if bridge else "cabin"
			var feet := Vector3(1.8,9.1,3.45) if bridge else Vector3(-2.32,5.6,4.63)
			check(ship.deck.supported(feet),"Aisle aboard "+kind)
			at = ship.to_global(feet)
		elif device.get_parent().name == &"Observatory":
			kind = "observatory"
			at = device.to_global(Vector3(0,-device.position.y,-1.54))
		elif device.get_parent().name == &"Briefing":
			kind = "station"
			at.y += EastCoast.STATION_GROUND+EastCoast.FLOOR_HEIGHT
		var label := kind+" "+str(at)
		var point := device.global_position
		actor.global_position = at
		actor.camera.global_position = at+Vector3.UP*1.65
		if device.aboard != null:
			ship.hull_swell = Transform3D(Basis(Vector3.BACK,.05),Vector3.DOWN*.32)
			ship.visual.transform = ship.hull_swell
			point = ship.visual.to_global(device.position)
			actor.camera.global_position = ship.visual.to_global(ship.to_local(actor.camera.global_position))
		actor.camera.look_at(point)
		var target = actor._get_aimed_interaction_target()
		check(target==device,"Reticle "+label+" hit "+str(target))
		if target!=device:
			continue
		actor.camera.look_at(actor.camera.global_position+Vector3.RIGHT.rotated(Vector3.UP,.5))
		check(actor._get_interaction_target()!=device,"No proximity-only view "+label)
		actor.camera.look_at(point)
		actor.global_position += Vector3.UP*7
		check(not device.in_reach(actor),"Distance measured from player "+label)
		actor.global_position = at
		var fov := actor.camera.fov
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_key(actor,KEY_F)
		var view := actor._optics
		check(view!=null and view.lens.current and view.lens.fov<30,"F opens optics "+label)
		if view==null:
			continue
		if not seen.has(kind) and not out.is_empty():
			for i in 6:
				await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join(kind+".png"))
		seen[kind] = true
		var initial := view.lens.fov
		var direction := view.lens.global_basis.z
		var zoom := InputEventMouseButton.new()
		zoom.button_index = MOUSE_BUTTON_WHEEL_UP
		zoom.pressed = true
		actor._input(zoom)
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(200,80)
		actor._input(motion)
		check(view.lens.fov < initial and not direction.is_equal_approx(view.lens.global_basis.z),
			"Pan and zoom "+label)
		_key(actor,[KEY_F,KEY_ESCAPE,KEY_T][count%3])
		check(actor._optics==null and actor.camera.current and is_equal_approx(fov,actor.camera.fov)
			and actor.position.is_equal_approx(at) and actor.rowing_boat==device.aboard,"Return to player "+label)
		count += 1
	check(seen.size()==6 and count==world._camp_tents.size()+5,"All observation posts: "+str(seen))
	actor.rowing_boat = null
	print("FIELD_OPTICS devices=",count," failures=",failures)
	quit(int(failures>0))

func _key(actor: Hiker, code: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.pressed = true
	actor._input(event)
