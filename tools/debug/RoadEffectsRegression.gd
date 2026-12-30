extends "res://tools/debug/LinceClientRegression.gd"
## Actual road, river bed and vehicle GLBs, without loading distant districts.
## Run with a renderer and --fixed-fps 60. Optional -- --preview-output=<dir>.
const PARK := Vector3(9,.02,461)
var camera: Camera3D

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("RoadEffectsRegression needs a renderer")
		quit(1)
		return
	output = _preview_output()
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	world.net.is_host = true
	root.add_child(world)
	current_scene = world
	world._create_environment()
	world._create_day_night()
	world.day_cycle.set_process(false)
	world._road_segments = world._generate_road_segments()
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(true)
	world._create_leafy_floor_ground()
	world._draw_channels(world.RiverCourse.mainland_water_segments())
	await physics_frame
	world._create_road()
	var actor := Pilot.new()
	world.player = actor
	world.add_child(actor)
	actor.stats.set_process(false)
	camera = Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	if not "--tyres-only" in OS.get_cmdline_user_args():
		await _landing_light(world,actor)
	for car: Truck in [world.Willys.new(),Truck.new(),CivilCar.new(true),CivilCar.new()]:
		world._register_vehicle(car,world.ground_vehicles,car.vehicle_kind,PARK,0)
		car.set_physics_process(false)
		await physics_frame
		actor.position = car.to_global(car._exit_spots[0])
		car.interact(actor)
		check(actor.rowing_boat==car,"Board "+car.vehicle_kind)
		if actor.rowing_boat==car:
			if not "--tyres-only" in OS.get_cmdline_user_args():
				world.day_cycle.time_of_day = 23.
				world.day_cycle._update_lighting()
				await _lights(car,actor)
			if not "--lights-only" in OS.get_cmdline_user_args():
				await _surfaces(world,car)
			check(car.try_exit(1),"Release "+car.vehicle_kind)
		world.ground_vehicles.erase(car.vehicle_kind)
		car.free()
		var tracks := world.get_node_or_null("TyreTracks")
		if tracks != null:
			tracks._process(tracks.SECONDS+1.)
			check(not tracks.is_processing() and tracks.multimesh.visible_instance_count==0,
				"Old marks expire even if the vehicle has left the scene")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	print("ROAD_EFFECTS failures=",failures)
	quit(int(failures>0))

func _view(car: Truck, eye: Vector3, target: Vector3, degrees: float) -> void:
	camera.make_current()
	camera.fov = degrees
	camera.position = car.to_global(eye)
	camera.look_at(car.to_global(target))

func _luma() -> float:
	var picture := root.get_texture().get_image()
	picture.resize(32,18,Image.INTERPOLATE_LANCZOS)
	var total := 0.
	for x in range(13,19):
		for y in range(8,12):
			total += picture.get_pixel(x,y).get_luminance()
	return total / 24.

func _landing_light(world: World, actor: Pilot) -> void:
	world.day_cycle.time_of_day = 23.
	world.day_cycle._update_lighting()
	world._spawn_helicopter("rescue_helicopter",PARK,0)
	var heli = world.helicopters.rescue_helicopter
	heli.set_physics_process(false)
	actor.position = heli.to_global(heli._exit_spots[0])
	heli.interact(actor)
	check(actor.rowing_boat == heli,"Board ET-071")
	heli.landed = false
	heli.position.y += 48
	heli.rpm = 1
	heli._attach_pilot()
	camera.make_current()
	camera.position = PARK+Vector3(18,32,12)
	camera.look_at(PARK+Vector3(0,0,-16))
	camera.fov = 47
	await _frame("rescue_off")
	var dark := _luma()
	_key(actor,KEY_L)
	await _frame("rescue_on")
	var lit := _luma()
	print("SEARCHLIGHT ET-071 off=",dark," on=",lit)
	check(heli.searchlight and lit>dark+.065 and not heli.service(1,"fuel"),"L lights ground, not refuelling, in flight")
	camera.position = PARK+Vector3(24,61,29)
	camera.look_at(PARK+Vector3(0,27,-6))
	camera.fov = 59
	await _frame("rescue_aerial")
	_key(actor,KEY_L)
	check(not heli.searchlight,"Pilot extinguishes the spotlight")
	heli.position.y -= 48
	heli.landed = true
	heli.rpm = 0
	check(heli.try_exit(1),"Exit ET-071")
	world.helicopters.clear()
	heli.free()

func _lights(car: Truck, actor: Pilot) -> void:
	var tag := car.vehicle_kind
	actor._boat_prompt_timer = 0
	_view(car,Vector3(0,4.55,-.8),Vector3(0,0,-15),42)
	await _frame(tag+"_off")
	var dark := _luma()
	_key(actor,KEY_L)
	await _frame(tag+"_beam")
	var lit := _luma()
	print("LOW_BEAM ",tag," off=",dark," on=",lit)
	check(car.headlights and lit>dark+.045,"L actually lights the road in front of "+tag)
	var lenses := car._lamps.get_child(0) as MeshInstance3D
	check(lenses.mesh!=null and lenses.get_aabb().end.z<-1.5 and lenses.get_aabb().size.x>.9,
		"Front lenses only "+tag)
	check(car._lamps.find_children("*","SpotLight3D",false,false).size()==2,"Two beams "+tag)
	if tag=="humvee":
		_view(car,Vector3(0,6,4),Vector3(1,0,-36),31)
		await _frame("humvee_low")
		var low := _luma()
		_key(actor,KEY_L,true)
		await _frame("humvee_high")
		var high := _luma()
		print("SEARCHLIGHT Humvee low=",low," both=",high)
		check(car.headlights and car.searchlight and high>low+.04,"Shift+L adds a separate long-range beam")
	actor.camera.make_current()
	_key(actor,KEY_1)
	await _frame(tag+"_driver")
	var panel := Instruments.new()
	panel.player = actor
	root.add_child(panel)
	_key(actor,KEY_0)
	await _frame(tag+"_help")
	check(panel.visible and panel._headlights and panel._help>0,"Headlight indicator and controls "+tag)
	panel.free()
	_key(actor,KEY_6)
	_view(car,Vector3(5.9,2.75,-10.8),Vector3(0,1.26,-1),30)
	await _frame(tag+"_lamps")
	_key(actor,KEY_L)
	check(not car.headlights and not car._lamps.is_visible_in_tree(),"L also switches off "+tag)
	if tag=="humvee":
		check(car.searchlight and car._searchlight_mount.is_visible_in_tree(),"Roof lamp stays lit without low beams")
		_view(car,Vector3(7,5.5,8),Vector3(0,1,-13),45)
		await _frame("humvee_roof")
		_key(actor,KEY_L,true)
		check(not car.searchlight,"Switch roof light off")
		car.world.day_cycle.time_of_day = 12.
		car.world.day_cycle._update_lighting()
		for side in [-1,1]:
			_view(car,Vector3(side*9,4.,side*8),Vector3(0,1.77,0),33)
			await _frame("armour_%d"%side)

func _leg(car: Truck, axes: Vector4, ticks: int, eye := Vector3(6.8,2.1,8.7)) -> void:
	car.accept_input(1,axes)
	for tick in ticks:
		car.simulate(STEP)
		car._attach_pilot()
		if eye.is_finite():
			_view(car,eye,Vector3(0,1.08,.9),34)
		await process_frame

func _start(car: Truck, pad: Vector3, speed: float) -> void:
	car.global_transform = Transform3D(Basis.IDENTITY,pad)
	car.accept_input(1,Vector4(1,0,0,0))
	for tick in 480:
		car.simulate(STEP)
		if car.velocity.length()>=speed:
			break
	check(car.velocity.length()>=speed,"Reach test speed on approach to "+str(pad))

func _stop(car: Truck) -> void:
	car.accept_input(1,Vector4(0,0,0,1))
	for tick in 160:
		car.simulate(STEP)
		if car.landed:
			break
	await process_frame
	await process_frame
	check(car.landed and (car._tyres==null or _throwing(car)==0),"No more material comes off a stationary wheel")

func _throwing(car: Truck) -> int:
	var count := 0
	for p in car._tyres.clods:
		count += int(p.emitting)
	return count

func _surfaces(world: World, car: Truck) -> void:
	var tag := car.vehicle_kind+"_"
	world.day_cycle.time_of_day = 13.
	world.day_cycle._update_lighting()
	_start(car,Vector3(9,.02,493),11.)
	await _leg(car,Vector4(1,0,0,0),24)
	var fx := car._tyres
	check(fx!=null and _throwing(car)==0 and not fx.dust[0].emitting,"Asphalt stays clean while driving normally")
	if fx==null:
		return
	await _leg(car,Vector4(0,0,0,1),6)
	check(fx.dust[0].emitting and not fx.clods[0].emitting,"Hard braking scuffs asphalt without throwing clods")
	await _leg(car,Vector4(0,-1,1,0),36,Vector3(4.7,4.9,9.4))
	await _frame(tag+"brake",0)
	check(car.handbrake and fx.dust[2].emitting and world.has_node("TyreTracks"),"Rear lock leaves rubber and smoke")
	await _stop(car)
	_start(car,Vector3(12,.02,471),6.)
	await _leg(car,Vector4(.5,0,0,0),24)
	check(not fx.clods[0].emitting and not fx.clods[2].emitting and fx.clods[1].emitting and fx.clods[3].emitting,
		"Only the two wheels beyond the road edge kick up dirt")
	await _frame(tag+"verge",0)
	await _stop(car)
	_start(car,Vector3(-54,.02,475),3.)
	await _leg(car,Vector4(.35,0,0,0),42)
	await _frame(tag+"slow",0)
	var slow := fx.clods[2].amount_ratio
	check(_throwing(car)==4 and car.velocity.length()<4.5,"Ordinary low-speed travel throws soil")
	await _stop(car)
	_start(car,Vector3(-27,.02,477),11.)
	await _leg(car,Vector4(.7,0,0,0),56)
	await _frame(tag+"earth",0)
	var normal := fx.clods[2].amount_ratio
	check(_throwing(car)==4 and normal>slow and fx.dust[0].emitting,"Dirt increases with speed without braking")
	world.player.camera.make_current()
	await _leg(car,Vector4(.7,0,0,0),12,Vector3.INF)
	await _frame(tag+"chase",0)
	await _leg(car,Vector4(0,1,1,0),37,Vector3(-7,2.6,8.6))
	await _frame(tag+"slide",0)
	check(fx.clods[2].amount_ratio>normal and car.velocity.dot(car.global_basis.x)>2.5,
		"Sliding increases dirt throw with real lateral slip")
	world._weather_visual.rain = 2.
	await _leg(car,Vector4(.5,-1,0,0),30)
	await _frame(tag+"mud",0)
	check(_throwing(car)==4 and not fx.dust[0].emitting,"Rain leaves heavy clods, not dry dust")
	world._weather_visual.rain = 0.
	camera.position = car.position+Vector3.UP*105
	await process_frame
	await process_frame
	check(_throwing(car)==0 and not fx.dust[0].emitting,"Distance stops emission")
	await _stop(car)
	_start(car,Vector3(9,.02,403),4.)
	var split := false
	for step in 350:
		await _leg(car,Vector4(.48,0,0,0),1,Vector3(8.9,2.35,-9.1))
		if car._wading and not split:
			split = fx._last[0]==Vector3.INF and fx._last[2].is_finite()
		if car.position.z<385:
			break
	await _frame(tag+"water",0)
	check(split,"Front tyres enter the ford while the rear axle still marks the bank")
	check(car._wading and _throwing(car)==0 and not fx.dust[0].emitting and not fx.dust[3].emitting,
		"All submerged tyres stop throwing soil")
	var jets: Array = world.get_meta(&"water_contacts",[])
	for wheel: Vector3 in car._contacts:
		var p := car.to_global(wheel*Truck.UNIT)
		p.y = car._water_level(p)
		check(jets.any(func(s): return s.emitting and s.global_position.distance_to(p)<.16),"Jet at "+str(p))
	check(jets.size()<=PlayerController.WaterContact.LIMIT and fx.get_child_count()==8,
		"One emitter pair per wheel and a bounded water pool")
	# Like the real exit probe, require a dry bank before dismounting.
	for tick in 260:
		car.simulate(STEP)
		if car.position.z<373:
			break
	await _stop(car)
	check(not car._wading and car.position.z<374,"Cross to the dry bank")
	print("TYRES ",tag," clods=4 normal=",normal," sprays=",jets.size()," split=",split)
