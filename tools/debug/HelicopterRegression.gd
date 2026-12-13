extends SceneTree
## --headless for simulation. Add -- --preview with a renderer to capture the real island and character.
const Fixture = preload("res://tools/debug/EastCoastRegression.gd")
const C = preload("res://scripts/EastCoast.gd")
const H = preload("res://scripts/RescueHelicopter.gd")
const Sailing = preload("res://tools/debug/SailboatRegression.gd")
const DT := 1.0/60.0
const PAD := C.Military.HELIPAD
var errors := 0
var preview := false
var camera: Camera3D

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ",message)
	errors += int(not ok)

func move(heli: H, seconds: float, axes: Vector4) -> void:
	heli._controls = axes
	for i in roundi(seconds / DT):
		heli.simulate(DT)
	heli._attach_pilot()

func press_f(actor) -> void:
	# The dummy display cannot capture the mouse. The rendered run below
	# exercises the actual keyboard dispatch, including the capture check.
	if DisplayServer.get_name() == "headless":
		if is_instance_valid(actor.rowing_boat):
			actor.rowing_boat.request_exit()
		else:
			actor._interact()
		return
	var key := InputEventKey.new()
	key.keycode = KEY_F
	key.physical_keycode = KEY_F
	key.pressed = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(key)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func capture(label: String, eye: Vector3, aim: Vector3, fov: float) -> void:
	camera.global_position = eye
	camera.fov = fov
	camera.look_at(aim)
	camera.make_current()
	await save_frame(label)

func save_frame(label: String) -> void:
	for i in 12:
		await process_frame
	await RenderingServer.frame_post_draw
	var dir := ProjectSettings.globalize_path("res://build/tmp/helicopter/")
	DirAccess.make_dir_recursive_absolute(dir)
	check(root.get_texture().get_image().save_png(dir+label+".png")==OK,label)

func run() -> void:
	preview = "--preview" in OS.get_cmdline_user_args()
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Sailing.SailNetwork.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = false
	world.add_child(world.net)
	if preview:
		root.size = Vector2i(1440,810)
		world._create_environment()
		C.create(world,false)
		world._load_forest_tree_pack()
		var trees := C.Landscape.preview_forest(world._forest_tree_meshes,true)
		trees.position = C.LANDSCAPE_OFFSET
		world.add_child(trees)
		world._create_day_night()
		world.day_cycle.set_process(false)
		world.day_cycle.time_of_day = 10.75
		world.day_cycle._update_lighting()
		camera = Camera3D.new()
		camera.far = 2300
		world.add_child(camera)
	else:
		C.install_part(world,"cay",C.LANDSCAPE_OFFSET,true,650)
		C.Military.create(world,true)
	var heli := H.new()
	heli.name = "RescueHelicopter"
	heli.position = PAD + Vector3.UP*.02
	heli.rotation.y = C.Military.HELIPAD_YAW
	world.rescue_helicopter = heli
	world.add_child(heli)
	heli.set_physics_process(false)
	var actor = Sailing.VisualPlayer.new() if preview else Fixture.Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	actor.position = PAD + Vector3(12,.05,0)
	await physics_frame
	await physics_frame
	check(not heli.try_board(1), "distant actor rejected")
	check(heli._main_rotor != null and heli._tail_rotor != null and heli._visual.find_child("PilotSeat",true,false).position.distance_to(H.SEAT) < .001,"GLB seat and both pivots")
	var paint = heli._visual.find_child("Airframe", true, false).get_active_material(0)
	check(paint.vertex_color_use_as_albedo,"rescue paint survives GLB import")
	var door := heli.to_global(Vector3(2.1,.05,-1.23))
	actor.position = door
	if preview:
		await capture("helipuerto",PAD+Vector3(8,5.7,12.5),PAD+Vector3(-1.5,1.14,0),42)
	check(actor._nearby_rowboat() == heli,"accessible door in the game interaction list")
	press_f(actor)
	check(heli.occupant == 1 and actor.rowing_boat == heli and world.piloted_aircraft(1) == heli,"F boards character")
	check(not heli.try_board(1) and not heli.try_board(2),"pilot seat is exclusive")
	if heli.occupant != 1:
		quit(1)
		return
	move(heli,1,Vector4(1,0,0,1))
	check(heli.landed and heli.global_position.distance_to(PAD)<.08,"cannot lift until rotor spools up")
	move(heli,1.1,Vector4.ZERO)
	heli._process(DT)
	check(actor.camera.global_position.distance_to(heli.global_position)>9.0,"external flight camera")
	if preview:
		await capture("cabina",heli.to_global(Vector3(2.31,1.89,-3.75)),heli.to_global(Vector3(.24,1.53,-1.27)),40)
		var skel: Skeleton3D = actor._find_skeleton(actor.third_person_model)
		# Read the final pose while the hand/foot modifiers are still applied.
		var contacts := {}
		skel.skeleton_updated.connect(func():
			for suffix in ["Head", "LeftHand", "RightHand", "LeftFoot", "RightFoot"]:
				var idx = skel.find_bone(actor._resolve_mixamo_bone_name(skel, "mixamorig_"+suffix))
				contacts[suffix] = heli.to_local(skel.global_transform*skel.get_bone_global_pose(idx).origin)
		, CONNECT_ONE_SHOT)
		await process_frame
		await process_frame
		var pose := heli.rider_pose(actor)
		check(contacts.size() == 5 and contacts.Head.y < 2.32 and contacts.Head.y > 1.86
			and contacts.LeftFoot.distance_to(pose.left_foot) < .05 and contacts.RightFoot.distance_to(pose.right_foot) < .05
			and contacts.LeftHand.distance_to(pose.left) < .20 and contacts.RightHand.distance_to(pose.right) < .20,
			"pilot fits in cabin with feet on pedals and wrists within reach of both controls")
	move(heli,3.8,Vector4(0,0,0,1))
	move(heli,1.2,Vector4.ZERO)
	var hover := heli.global_position
	check(not heli.landed and hover.y > PAD.y+20,"lift and hover " + str(hover))
	check(not heli.try_exit(1),"no airborne dismount")
	move(heli,1,Vector4.ZERO)
	check(heli.global_position.distance_to(hover)<.05,"hands-off hover")
	if preview:
		var data := preload("res://scripts/SaveGameHooks.gd").collect_player_data(actor)
		check(not data.rowboat_aboard and Vector3(data.pos[0],data.pos[1],data.pos[2]).distance_to(door)<.3,
			"mid-flight save restores pilot on land")
		await capture("en-vuelo",hover+Vector3(9,8.5,-11),hover+Vector3(-1.4,1.25,0),43)
		actor.camera.make_current()
		await save_frame("pilotando")
	move(heli,7.6,Vector4(0,0,0,-1))
	check(heli.landed and absf(heli.position.y-PAD.y)<.09,"real skid landing " + str(heli.position))
	press_f(actor)
	check(heli.occupant == 0 and actor.rowing_boat == null and actor.position.distance_to(door)<.3,"exit and restore player controls")
	actor.position = door
	heli.interact(actor)
	move(heli,4,Vector4(0,0,0,1))
	move(heli,1.4,Vector4(0,1,0,0))
	check(absf(angle_difference(heli.rotation.y,C.Military.HELIPAD_YAW))>1.0,"steering")
	move(heli,1,Vector4.ZERO)
	var old := heli.position
	move(heli,3.4,Vector4(1,0,0,0))
	check(heli.position.distance_to(old)>49,"forward acceleration " + str(heli.position))
	# Hold descent over the open channel, away from authored terrain.
	heli.global_position = Vector3(1250,15,600)
	heli.velocity = Vector3.ZERO
	move(heli,5,Vector4(0,0,0,-1))
	check(heli.position.y > C.WATER_Y and not heli.landed and not heli.try_exit(1),"no underwater landing or dismount")
	heli.position.y = C.WATER_Y + .15
	move(heli,1,Vector4(1,0,0,0))
	check(heli.position.y >= C.WATER_Y + .79 and not heli.landed, "level flight out from a low shore recovers water clearance")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(heli.save_state()))
	heli.release_disconnected_peer(1)
	check(heli.position.distance_to(PAD)<.1 and actor.global_position.distance_to(door)<.3,"disconnected pilot restored to last landing")
	heli.position = Vector3.ZERO
	heli.restore_state(saved)
	check(heli.position.distance_to(PAD)<.1,"save and load on dry ground")
	heli.restore_state({"pos":[100000,15,0]})
	check(heli.position.distance_to(PAD)<.1,"invalid landing ignored")
	# A dedicated server has heightmap-only ridges on their own physics layer.
	var summit := Vector3(80,16,150)
	var heights := PackedFloat32Array()
	heights.resize(21*21)
	preload("res://scripts/MountainRidge.gd").add_flight_surface(world,summit,0,Vector2.ONE,21,heights)
	await physics_frame
	await physics_frame
	actor.position = door
	heli.interact(actor)
	heli.position = summit + Vector3.UP*12.0
	heli.landed = false
	move(heli,5,Vector4(0,0,0,-1))
	check(heli.landed and heli.position.distance_to(summit) < .1, "dedicated mountain collision supports landing")
	check(heli.try_exit(1) and absf(actor.position.y-summit.y)<.2, "exit onto a mountain")
	print("HelicopterRegression errors=",errors)
	world.queue_free()
	await process_frame
	quit(1 if errors else 0)
