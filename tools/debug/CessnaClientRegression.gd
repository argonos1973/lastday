extends "res://tools/debug/CessnaRegression.gd"
## Render the real floatplane, pilot, instruments and coast. No network or save.
const Pilot = preload("res://tools/debug/SailboatRegression.gd").VisualPlayer
const Instruments = preload("res://scripts/HelicopterInstruments.gd")
var output := ""
var actor: Pilot
var lens: Camera3D
var plane: Cessna

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("CessnaClientRegression needs a renderer")
		quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.trim_prefix("--preview-output=")
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	var world := await generate_world(World.new(),false,true)
	world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 10.5
	world.day_cycle._update_lighting()
	plane = world.helicopters[Cessna.ID]
	plane.set_physics_process(false)
	actor = Pilot.new()
	world.add_child(actor)
	world.player = actor
	actor.position = plane.to_global(Cessna.DOORS[0])
	actor.stats.set_process(false)
	lens = Camera3D.new()
	lens.far = 1600
	world.add_child(lens)
	await physics_frame
	await _outside("La-Vega",Vector3(-12,4.3,-18),28)
	check(plane.set_camo(true) and not plane.try_board(1),"The folded aircraft is covered")
	await _outside("red",Vector3(-15,10,-17),39)
	check(plane.set_camo(false),"Recover the net")
	plane.interact(actor)
	check(actor.rowing_boat==plane and actor._flight_view!=null,"Board through the pilot door")
	if not actor._flight_view:
		quit(1)
		return
	plane.simulate(.5)
	await _interior(1,"piloto")
	check(plane._readout.visible and plane._readout.piston and plane._readout.altitude==24
		and plane._readout._wheels_down and not plane._readout._afloat,"Live engine and landing gear panel")
	await _interior(2,"copiloto")
	var guest := Pilot.new()
	guest.is_puppet = true
	world.remote_players[71] = guest
	world.add_child(guest)
	guest.setup_as_puppet()
	guest.puppet_apply_visuals("Camiseta,Pantalones,Zapatillas","","")
	var door := plane.to_global(Cessna.DOORS[1])
	check(plane.restore_rider(71,{"boat_id":plane.boat_id,"seat":0,"return":[door.x,door.y,door.z]}),
		"Claim the right seat without displacing the pilot")
	await _interior(5,"cabina")
	await _contacts(actor)
	await _contacts(guest)
	await _interior(2,"derecha")
	await _interior(1,"tripulacion")
	plane.accept_input(1,Vector4(0,.68,0,.58))
	await _frame("giro")
	await _contacts(actor)
	plane.accept_input(1,Vector4.ZERO)
	check(plane.try_exit(71) and guest.rowing_boat==null,"Passenger can leave independently")
	world.remote_players.erase(71)
	guest.queue_free()
	actor._flight_view.select(actor.camera,6)
	var stand := plane.position
	_keys([KEY_S,KEY_A],true)
	for tick in 60:
		plane._physics_process(DT)
	_keys([KEY_S,KEY_A],false)
	plane._physics_process(DT)
	check(plane.landed and (plane.position-stand).dot(plane.basis.z)>.7 and plane.health==plane.MAX_HEALTH,
		"Brake and left key push the wheels back, releasing both parks")
	await _frame("exterior")
	for side: int in [-1,1]:
		check(actor.camera.is_position_in_frustum(plane.to_global(Vector3(7.9*side,3.46,0))),
			"The default chase camera keeps both wingtips in view")
	check(plane.try_exit(1),"Leave on the apron")
	await _approach(plane,SEA,0)
	plane._attach_pilot()
	check(plane.afloat and not plane.gear_down and actor.rowing_boat==plane,"Water contact and seated pilot")
	await _outside("amerizaje",Vector3(13,3.8,-16),30)
	check(plane._gear._rush.playing and world.get_meta(&"water_contacts",[]).size()>=2,"Spray from both floats and hull wash")
	_brake(plane)
	# Simulation ran the whole braking manoeuvre between two rendered frames.
	await create_timer(.42).timeout
	await _outside("flotadores",Vector3(-9,2.4,-8),35)
	check(plane.landed and plane.afloat and not plane._gear._rush.playing
		and plane._gear._rudders.rotation.x>-.03 and not plane.set_camo(true),"Lower rudders, silent at rest")
	for wheel in plane._gear._wheels:
		check(wheel.position.y+wheel.get_aabb().position.y>.40,"Wheel clears the keel")
	check(plane.try_exit(1),"Leave directly into water")
	actor._sample_wading_depth(.3)
	actor._update_swimming_state()
	check(actor._is_swimming and actor._nearby_rowboat()==plane,"A swimmer can reach the float steps")
	plane.interact(actor)
	check(actor.rowing_boat==plane and not actor._is_swimming,"Board from deep water")
	if actor.rowing_boat==plane:
		# The single-player load order is character, hull, then the berth.
		var person: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_player_data(actor)))
		var parked: Dictionary = JSON.parse_string(JSON.stringify(plane.save_state()))
		check(plane.try_exit(1) and not person.rowboat_aboard,"Save the airframe, not a rowing boat")
		plane.restore_state({"pos":[-4143,24.02,3796]})
		SaveGameHooks.apply_saved_player_data(actor,person)
		SaveGameHooks.restore_boats(world,{Cessna.ID:parked})
		SaveGameHooks._restore_local_seat(world,person)
		plane._physics_process(DT)
		check(plane.landed and plane.afloat and actor.rowing_boat==plane
			and actor.position.distance_to(plane.pilot_position())<.01,"Solo restore in the pilot seat above the floats")
		if actor.rowing_boat!=plane:
			quit(1)
			return
		await _interior(1,"a-flote")
		check(plane._readout._afloat and not plane._readout._wheels_down,"Float gear annunciator follows the saved berth")
		var panel := Instruments.new()
		panel.player = actor
		root.add_child(panel)
		actor._boat_prompt_timer = 5
		await _frame("mandos")
		panel.queue_free()
		actor._flight_view.select(actor.camera,6)
		_keys([KEY_W,KEY_SPACE],true)
		plane.accept_input(1,plane.flight_controls())
		_keys([KEY_W,KEY_SPACE],false)
		for tick in 850:
			plane.simulate(DT)
			if tick%4==0:
				await process_frame
			if tick==414:
				await _outside("carrera",Vector3(-13,5,16),32)
				check(plane._gear._wake.mesh.get_surface_count()>0,"Two float wakes stay on the surface")
			if plane.position.y>5:
				break
		await _outside("despegue",Vector3(-14,3,-19),27)
		check(not plane.afloat and not plane.gear_down and plane.position.y>5 and not plane._gear._rush.playing
			and plane._gear._rudders.rotation.x < -1.3 and plane.health==plane.MAX_HEALTH,"Clean lift-off, rudders clear")
	print("CESSNA_CLIENT failures=",failures)
	quit(int(failures>0))

func _keys(keys: Array, pressed: bool) -> void:
	if pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	for code in keys:
		var key := InputEventKey.new()
		key.keycode = code
		key.physical_keycode = code
		key.pressed = pressed
		Input.parse_input_event(key)
	Input.flush_buffered_events()
	if not pressed:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _contacts(rider: Pilot) -> void:
	# Read the solver output before Skeleton3D resets the pose for the next frame.
	var bones: Skeleton3D = rider._find_skeleton(rider.third_person_model)
	if not bones or rider.rowing_boat!=plane:
		check(false,"A seated character needs a rig")
		return
	var actual := {}
	bones.skeleton_updated.connect(func():
		for name in ["Head","LeftHand","RightHand","LeftFoot","RightFoot"]:
			var bone := bones.find_bone(rider._resolve_mixamo_bone_name(bones,"mixamorig_"+name))
			actual[name] = plane._visual.to_local(bones.global_transform*bones.get_bone_global_pose(bone).origin)
	,CONNECT_ONE_SHOT)
	await process_frame
	await process_frame
	var pose := plane.rider_pose(rider)
	check(actual.size()==5 and actual.Head.y>2.75 and actual.Head.y<3.4
		and actual.LeftHand.distance_to(pose.left)<.20 and actual.RightHand.distance_to(pose.right)<.20
		and actual.LeftFoot.distance_to(pose.left_foot)<.07 and actual.RightFoot.distance_to(pose.right_foot)<.07,
		"Seat, headroom, pedals and yoke on %d: %s"%[plane._rider_index(rider),actual])

func _outside(label: String, offset: Vector3, angle: float) -> void:
	lens.make_current()
	lens.fov = angle
	lens.position = plane.to_global(offset)
	lens.look_at(plane.to_global(Vector3(0,1.87,.42)))
	plane.world._update_forest_visibility()
	await _frame(label)

func _interior(seat: int, label: String) -> void:
	actor.camera.make_current()
	actor._flight_view.select(actor.camera,seat)
	actor._sync_camera_lens()
	await _frame(label)
	var frame := plane.global_transform*plane.hull_swell
	var eye := frame.affine_inverse()*actor.camera.global_position
	check(eye.distance_to(plane.view_seats[seat-1])<.02,"Camera follows the cabin: "+label)

func _frame(label: String) -> void:
	for i in 13:
		await process_frame
	await RenderingServer.frame_post_draw
	if not output.is_empty():
		check(root.get_texture().get_image().save_png(output.path_join(label+".png"))==OK,label)
	print("CESSNA_VIEW ",label," at=",plane.position," speed=",plane.velocity.length())
