extends "res://tools/debug/NorthValleyClientRegression.gd"
## Inspect the actual client, including the baked apron material, GLB pivots,
## animated seating, camera projection and mouse dispatch. No game save.
const Site = Pass.Airbase
const Attack = preload("res://scripts/Apache.gd")
const Truck = preload("res://scripts/Humvee.gd")
const CivilCar = preload("res://scripts/CivilVehicle.gd")
const Pilot = preload("res://tools/debug/SailboatRegression.gd").VisualPlayer
const Instruments = preload("res://scripts/HelicopterInstruments.gd")
const STEP := 1.0/60.0
var output := ""

class TrunkHUD extends Control:
	var chat_open := false
	var inventory_visible := false
	var craft_panel_visible := false

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("Run LinceClientRegression with a renderer")
		quit(1)
		return
	output = _preview_output()
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	var world := await generate_world(World.new(),false,true)
	world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 12.0
	world.day_cycle._update_lighting()
	var camera := Camera3D.new()
	camera.far = 2500
	world.add_child(camera)
	camera.make_current()
	var focus := Node3D.new()
	world.player = focus
	world.add_child(focus)
	check(world.has_node("BaseLince/LinceApron") and world.has_node("LinceVisitor"),"Base and visitor pad installed")
	for i in 3:
		check(world.has_node("LincePad%d" % (i+1)),"Visible pad marking %d" % (i+1))
	var heli: Attack = world.helicopters.apache_2
	var truck: Truck = world.ground_vehicles.humvee_1
	heli.set_physics_process(false)
	truck.set_physics_process(false)
	check(heli.crew.size()==1 and heli._visual.get_node("PilotSeat").position.distance_to(heli._pilot_seat)<.001
		and heli._visual.get_node("FrontSeat").position.distance_to(heli._passenger_seats[0])<.001,
		"Two tandem seats match the flight model")
	check(heli._turret.position.distance_to(Attack.PIVOT)<.001
		and absf(heli._turret.get_node("Muzzle").position.z+Attack.BARREL)<.001
		and is_equal_approx(heli._main_rotor.position.y,heli._rotor_disc.position.y),"Muzzle, radar and rotor pivots")
	check(truck._wheels.size()==4 and truck._engine.stream.loop_mode==AudioStreamWAV.LOOP_FORWARD,
		"Four separate wheels and looping engine")
	check(truck._visual.get_node("DriverSeat").position.distance_to(truck._pilot_seat)<.001,
		"Driver sits behind the imported steering column")
	check(heli._tail_rotor.position.distance_to(heli._tail_disc.position)<.001
		and absf(heli._tail_rotor.get_aabb().size.y*.5-heli._tail_disc.shape.radius)<.02,
		"Tail rotor sweeps the same circle on the host and the client")
	for car in world.ground_vehicles.values():
		if car.vehicle_kind=="van":
			check(car.camper and car._kit.is_visible_in_tree() and car._reading_light.is_visible_in_tree()
				and car._door.position.z>1,"Camper ready at spawn: "+car.boat_id)
		for i in 4:
			var contact: Vector3 = car._wheels[i].position-Vector3.UP*car._wheel_radius
			check(contact.distance_to(car._contacts[i]*Truck.UNIT)<.001,"Wheel pivot on suspension contact "+car.boat_id)
			if car is CivilCar:
				var rim: MeshInstance3D = car._wheels[i]
				var bounds := rim.get_aabb()
				check(absf(bounds.position.y + car._wheel_radius)<.004 and bounds.get_center().length()<.004,
					"Tyre sits on the road without wobbling "+car.boat_id)
	var jeep: Truck = world.ground_vehicles.jeep_1
	check(jeep._visual.get_node("DriverSeat").position.distance_to(jeep._pilot_seat)<.001
		and jeep._visual.get_node("FrontSeat").position.distance_to(jeep._passenger_seats[0])<.001
		and jeep._visual.get_node("Bench").position.distance_to(jeep._passenger_seats[1])<.001,
		"Three seated rigs on the original Willys cushions")
	for vehicle in [heli,truck,jeep,world.ground_vehicles.vega_1,world.ground_vehicles.senda_1]:
		var frame: MeshInstance3D = vehicle._visual.get_node("Airframe")
		var painted := false
		var glass := false
		for surface in frame.mesh.get_surface_count():
			var material := frame.get_active_material(surface) as StandardMaterial3D
			if material.albedo_texture != null and material.albedo_texture.get_width() >= 1024 \
					and (not vehicle is CivilCar or (material.normal_enabled and material.normal_texture != null)):
				painted = true
			# Godot can import glTF BLEND with a depth prepass. Opaque decals do not count as glass.
			if material.transparency in [BaseMaterial3D.TRANSPARENCY_ALPHA,BaseMaterial3D.TRANSPARENCY_ALPHA_DEPTH_PRE_PASS] \
					and material.albedo_color.a > 0 and material.albedo_color.a < 1:
				glass = true
		check(painted,"Body paint map "+vehicle.boat_id)
		check(glass,"Translucent glazing "+vehicle.boat_id)
	var north := world.get_node("NorthValley")
	north.follow(Site.ORIGIN,Vector3.ZERO)
	focus.position = Site.ORIGIN
	world._update_forest_visibility()
	for i in 24:
		await process_frame
	if not output.is_empty():
		for shot in [
			["base",Vector3(40,125,-135),Vector3(0,0,1),54],
			["gate",Vector3(35,2,-77),Vector3(30,3,-45),51],
			["west-gate",Vector3(-51,1.68,-44),Vector3(-56,3,-60),48],
			["fence",Vector3(25,1.68,-64),Vector3(18,1.47,-60),52],
			["freight",Vector3(-27,1.68,-38),Vector3(-30,1.12,-43),54],
			["windsock",Vector3(-77,5.7,-61),Vector3(-80,7.1,-51),40],
			["flood",Vector3(-13,4,13),Vector3(-18,9,29),55],
			["apron",Vector3(-68,7,-22),Vector3(0,2,9),49],
			["apache",Vector3(14,4.65,-15),Vector3(0,2.79,1.86),36],
			["humvee",Vector3(52,3.1,2),Vector3(60,1.68,12),29],
		]:
			camera.fov = shot[3]
			await _capture(world,camera,output,shot[0],Site.ORIGIN+shot[1],Site.ORIGIN+shot[2],8)
	var actor := Pilot.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	actor.camera.make_current()
	var panel := Instruments.new()
	panel.player = actor
	root.add_child(panel)
	await physics_frame
	await _controls(actor,panel,heli,truck)
	await _civilians(world,actor,camera)
	await _ford(world,actor,camera,panel)
	await _netting(world,actor,camera)
	await _blast(world,actor,camera)
	await _wash(world,camera)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	print("LINCE_CLIENT failures=",failures)
	quit(int(failures>0))

func _blast(world: World,actor: Pilot,camera: Camera3D) -> void:
	var target: Truck = world.ground_vehicles.humvee_2
	var gun: Attack = world.helicopters.apache_3
	camera.make_current()
	camera.fov = 47
	camera.position = target.position+Vector3(9,4,-12)
	camera.look_at(target.hull_center())
	actor.position = camera.position
	world._update_forest_visibility()
	await _frame("convoy")
	Engine.time_scale = .22
	gun._contact(target,target.position+Vector3(.23,.86,-2.18)*Truck.UNIT,32,Vector3.FORWARD,1,actor)
	await _frame("shell")
	check(world.has_node("ShellBurst/Sparks") and target.health==480 and not world.has_node("ShellBurst/Fuel")
		and not world.has_node("ShellBurst/Dust"),"Metal strike sprays sparks, not a fuel explosion")
	target.apply_hull_damage(target.health,1)
	await create_timer(.12).timeout
	await _frame("blast")
	var wreck := target._damage_fx._burst
	check(is_instance_valid(wreck) and wreck.has_node("Flash") and wreck.has_node("Fuel") and wreck.has_node("Dust")
		and wreck.has_node("Fragments") and wreck.has_node("Report"),"Fuel ignition and ground shock")
	await create_timer(.19).timeout
	await _frame("blast_roll")
	await create_timer(.48).timeout
	await _frame("blast_soot")
	check(is_instance_valid(wreck) and not wreck.has_node("Ignition") and wreck.has_node("Smoke"),
		"Blast light fades before the drifting soot")
	var ground := target.position+Vector3(3,0,-5)
	gun._contact(null,ground,40,Vector3.UP,1,actor)
	await _frame("shell_ground")
	var sea := Vector3(1260,.265,-325)
	camera.position = sea+Vector3(4,3,10)
	camera.look_at(sea+Vector3.UP)
	gun._splash(sea)
	await create_timer(.23).timeout
	await _frame("plume")
	check(world.has_node("WaterPlume/Jet") and world.has_node("WaterPlume/Crown") and not world.has_node("WaterPlume/Flash"),
		"Shell splash at sea without flame")
	Engine.time_scale = 1

func _wash(world, camera: Camera3D) -> void:
	var water: RiverWater = world.get_node("CoastalWater")
	var material: ShaderMaterial = water.material_override
	var sea := Vector3(1260,.265,-325)
	var apache: Attack = world.helicopters.apache_3
	var rescue = world.helicopters.rescue_helicopter
	for heli in [apache,rescue]:
		heli.set_physics_process(false)
		heli.occupant = 3
		heli.rpm = 1
		heli.landed = false
	camera.make_current()
	camera.fov = 50
	camera.position = sea+Vector3(15,18,16)
	camera.look_at(sea+Vector3.UP*1.5)
	apache.position = sea+Vector3.UP*28
	await _frame("wash_clear")
	check(water._wash._count==0,"High pass leaves the sea undisturbed")
	apache.position.y = 2.6
	await _frame("wash_hover")
	var rows: PackedVector4Array = material.get_shader_parameter("rotor_wash")
	var hover := rows[0].w
	check(material.get_shader_parameter("rotor_count")==1 and hover>.87 and water.has_node("RotorMist"),
		"An Apache hovering over open sea stirs the shared water and throws spray")
	camera.position = sea+Vector3(13,4,-11)
	camera.look_at(sea+Vector3.UP*2)
	await _frame("wash_low")
	apache.position.y = 11.5
	await process_frame
	await process_frame
	var weaker: PackedVector4Array = material.get_shader_parameter("rotor_wash")
	print("ROTOR_WASH hover=",hover," climb=",weaker[0].w)
	check(weaker[0].w>0 and weaker[0].w<hover,"Wash fades with increasing height")
	rescue.position = sea+Vector3(-19,3,5)
	apache.position.y = 2.6
	apache.rpm = .59
	camera.position = sea+Vector3(8,25,30)
	camera.look_at(sea+Vector3.LEFT*9)
	await _frame("wash_pair")
	var pair: PackedVector4Array = material.get_shader_parameter("rotor_wash")
	check(material.get_shader_parameter("rotor_count")==2 and minf(pair[0].w,pair[1].w)<.55,
		"Each rotor has independent thrust on the same sea material")
	apache.landed = true
	rescue.position = preload("res://scripts/EastCoast.gd").Military.HELIPAD+Vector3.UP*2
	camera.position = rescue.position+Vector3(14,12,11)
	camera.look_at(rescue.position)
	await create_timer(.8).timeout
	await _frame("wash_land")
	check(material.get_shader_parameter("rotor_count")==0 and water._wash._sprays.is_empty(),
		"Touchdown and dry island ground clear spray, including from a distant observer")

func _key(actor: Pilot, code: int, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.shift_pressed = shift
	event.pressed = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(event)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _button(actor: Pilot, button: int, pressed: bool) -> void:
	var event := InputEventMouseButton.new()
	event.button_index = button
	event.pressed = pressed
	actor._input(event)

func _frame(label: String, settle := 9) -> void:
	for i in settle:
		await process_frame
	await RenderingServer.frame_post_draw
	if not output.is_empty():
		check(root.get_texture().get_image().save_png(output.path_join(label+".png"))==OK,"Save "+label)

func _controls(actor: Pilot, panel: Instruments, heli: Attack, truck: Truck) -> void:
	var lens := Vector2(actor.camera.near,actor.camera.fov)
	heli.fuel = 312
	heli.reserve = 14
	actor.position = heli.to_global(Site.APACHE_DOOR)
	_key(actor,KEY_F)
	if actor.rowing_boat!=heli:
		check(false,"Enter with F")
		return
	for i in 145:
		heli.simulate(STEP)
	await _frame("flight")
	check(panel._box.is_empty(),"No road supply guide on an aircraft")
	check(panel.visible and panel._kind=="apache" and panel._aim.is_finite() and panel._ammo.count("120")==2,
		"Pilot sees both the cannon and the Lince reserve")
	heli.ammo = 117
	heli._fire_control(1.5)
	await _frame("rearm")
	check("117" in panel._ammo and "120" in panel._ammo and "+4s" in panel._ammo,
		"Keep depot stock visible during a reload")
	heli._fire_control(3.51)
	await _frame("rearmed")
	check(heli.ammo==120 and "117" in panel._ammo and not "+" in panel._ammo,
		"Deduct only the rounds loaded into the Apache")
	actor._boat_prompt_timer = 0
	check("[R]" in panel._service and "312" in panel._fuel and "14" in panel._reserve,
		"The pad offers fuel with the actual tank and reserve")
	_key(actor,KEY_R)
	await _frame("refuel_apache")
	check(heli.fuel==heli.fuel_capacity and heli.reserve==heli.reserve_capacity and panel._confirmed>0,
		"Confirmation follows the two replenished tanks")
	_key(actor,KEY_1)
	await _frame("pilot")
	check(heli._readout!=null and heli._readout.visible,"Local cockpit screen")
	var copilot := Pilot.new()
	heli.world.add_child(copilot)
	copilot.stats.set_process(false)
	copilot.is_puppet = true
	copilot.third_person_model.show()
	actor.camera.make_current()
	heli.world.remote_players[2] = copilot
	var berth := {"boat_id":heli.boat_id,"seat":0,"return":[0,0,0]}
	check(heli.restore_rider(2,berth) and not heli.restore_rider(3,{"boat_id":heli.boat_id,"seat":1,"return":[0,0,0]}),
		"No extra cabin seats on the Apache")
	heli._sync_crew()
	await _frame("tandem")
	check(heli.crew_actors.size()==1 and copilot.rowing_boat==heli
		and heli.rider_pose(copilot).seat.origin.is_equal_approx(heli._passenger_seats.front()),"Copilot at the front stick")
	check(heli.try_exit(2) and copilot.rowing_boat==null and heli.crew_actors.is_empty(),"Copilot leaves without a stale puppet")
	# Flush the puppet's dismount transform before simulating a whole ascent.
	await physics_frame
	await physics_frame
	_key(actor,KEY_6)
	var from := heli.position.y
	heli.accept_input(1,Vector4(0,0,0,1))
	for i in 165:
		heli.simulate(STEP)
	check(heli.position.y>from+12,"The aircraft clears the dismounted copilot at the door")
	heli.world.remote_players.erase(2)
	copilot.queue_free()
	heli.accept_input(1,Vector4.ZERO)
	for i in 60:
		heli.simulate(STEP)
	heli._attach_pilot()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(-74,120)
	actor._input(motion)
	_button(actor,MOUSE_BUTTON_LEFT,true)
	_button(actor,MOUSE_BUTTON_LEFT,false)
	heli._physics_process(STEP)
	var shot := heli.world.get_node_or_null("ApacheRound") as Attack.Round
	check(not heli.sight and heli.ammo==119 and heli.aim.x>.1 and heli.aim.y<-.2 and shot!=null
		and shot.velocity.normalized().dot(-heli._gun_basis().z)>.999,
		"An exterior tap fires a live round without RMB: aim=%s ammo=%d shot=%s rpm=%.2f landed=%s" %
		[heli.aim,heli.ammo,shot,heli.rpm,heli.landed])
	var start_shell := heli._shell.global_position
	heli._process(STEP)
	check(heli._shell.visible and heli._shell.mesh.get_aabb().size.length()<.5
		and heli._shell.global_position.distance_to(start_shell)>8 and not heli.world.has_node("BulletTracer"),
		"A compact moving shell, not the rifle's long streak")
	for i in 12:
		heli._physics_process(STEP)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await _frame("exterior_fire")
	check(actor.camera.is_position_in_frustum(heli.to_global(heli._landing_points.back())),
		"Default firing view keeps the tailwheel in frame when aiming down")
	check(panel._aim.distance_to(root.get_visible_rect().size*.5)<2 and heli.ammo==119 and not heli._trigger,
		"Exterior reticle stays clear of the airframe and release ends the burst")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_button(actor,MOUSE_BUTTON_RIGHT,true)
	motion.relative = Vector2(-227,262)
	actor._input(motion)
	_button(actor,MOUSE_BUTTON_LEFT,true)
	heli._physics_process(STEP)
	_button(actor,MOUSE_BUTTON_LEFT,false)
	heli._physics_process(STEP)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check(heli.sight and heli.ammo==118 and heli._flash.visible and heli._sound.playing and not heli._trigger,
		"RMB tracks, LMB shoots exactly once with flash and audio")
	await _frame("sight")
	check(heli.aim.x>.15 and heli.aim.y<-.25 and actor.camera.fov==42
		and panel._aim.distance_to(root.get_visible_rect().size*.5)<2.0,"Sight camera aligned with the cannon")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_button(actor,MOUSE_BUTTON_RIGHT,false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	heli.accept_input(1,Vector4(0,0,0,-1))
	for i in 480:
		heli.simulate(STEP)
		if heli.landed:
			break
	_key(actor,KEY_F)
	check(actor.rowing_boat==null and lens.is_equal_approx(Vector2(actor.camera.near,actor.camera.fov)),"Restore lens on exit")
	actor.position = truck.to_global(Truck.DOORS[0])
	check("[G]" in truck.get_interaction_text(actor),"The door explains how to reach the roof gun")
	_key(actor,KEY_F)
	if actor.rowing_boat!=truck:
		check(false,"Enter truck with F")
		return
	truck.fuel = 8
	actor._boat_prompt_timer = 0
	await _frame("refuel_humvee")
	check("La Veta" in panel._box and not panel._box_distance.is_empty(),
		"Nearest building supplies remain visible while the pump offers R")
	check(panel.visible and panel._low and "[R]" in panel._service and "95" in panel._fuel,
		"The driver sees a persistent refuel key and low tank after the help card closes")
	_key(actor,KEY_R)
	await process_frame
	await process_frame
	check(truck.fuel==truck.fuel_capacity and panel._confirmed>0,"Road service updates the driver HUD")
	_key(actor,KEY_M)
	_key(actor,KEY_E)
	await process_frame
	check(panel._gear=="MAN 2" and truck.gearbox.gear==2,"M and E change the actual transmission")
	for i in 20:
		truck.simulate(STEP)
	_key(actor,KEY_Q)
	check(truck.gearbox.gear==1,"Q downshifts without steering")
	var start := truck.position
	truck.accept_input(1,Vector4(.52,.25,0,0))
	for i in 160:
		truck.simulate(STEP)
	truck._attach_pilot()
	await _frame("drive")
	check(truck.position.distance_to(start)>2 and not truck._wheels[0].basis.is_equal_approx(Basis.IDENTITY)
		and panel._kind=="humvee" and panel._ammo.is_empty() and truck._engine.playing
		and panel._gear=="MAN 1" and "km/h" in panel._status,"Road HUD, wheels and engine")
	_key(actor,KEY_1)
	actor._boat_prompt_timer = 0
	await _frame("driver")
	_key(actor,KEY_G)
	_key(actor,KEY_F)
	check(actor.rowing_boat==truck and truck.occupant==1,"Do not jump out or abandon the wheel at speed")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Input.action_press("sprint")
	var front := truck._wheels[0].basis
	var rear := truck._wheels[2].basis
	truck._physics_process(STEP)
	truck._process(STEP)
	Input.action_release("sprint")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	check(truck.handbrake and truck._wheels[2].basis.is_equal_approx(rear)
		and not truck._wheels[0].basis.is_equal_approx(front),"Shift locks the rear wheels only")
	truck.accept_input(1,Vector4(0,0,0,1))
	for i in 60:
		truck.simulate(STEP)
	_key(actor,KEY_G)
	_key(actor,KEY_6)
	await _frame("gunner")
	check(panel._box.is_empty(),"Moving to the gun clears the driver's guide")
	check(truck.gunner_actor()==actor and not truck.occupant and "120" in panel._ammo and panel._aim.is_finite(),
		"G from the wheel to the turret keeps the rider and opens the exterior sight")
	if truck.gunner_actor()==actor:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		motion.relative = Vector2(305,-60)
		actor._input(motion)
		_button(actor,MOUSE_BUTTON_LEFT,true)
		_button(actor,MOUSE_BUTTON_LEFT,false)
		truck._physics_process(STEP)
		check(truck.ammo==119 and not truck.sight and truck._shell.visible and absf(truck.aim.x)>.35,
			"Humvee exterior mouse aim and left tap without RMB")
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		_key(actor,KEY_1)
		await _frame("gunner_bore")
		var eye: Vector3 = truck._turret.to_global(Truck.EYE*Truck.UNIT)
		check(eye.distance_to(actor.camera.global_position)<.01,"Camera follows the turning sight")
		var observer := Camera3D.new()
		truck.world.add_child(observer)
		observer.make_current()
		observer.fov = 34
		actor._boat_prompt_timer = 0
		observer.position = truck.to_global(Vector3(5.7,4.45,-3.6))
		observer.look_at(truck.to_global(Vector3(0,3.45,.85)))
		await _frame("gunner_mount")
		actor.camera.make_current()
		observer.queue_free()
		_key(actor,KEY_G)
		truck._physics_process(STEP)
		check(truck.occupant==1 and not truck.gunner_id() and not truck._trigger,"Return to the wheel releases trigger")
	_key(actor,KEY_F)
	check(actor.rowing_boat==null and lens.is_equal_approx(Vector2(actor.camera.near,actor.camera.fov)),"Stop and dismount with F")
	await _trunk(truck.world,truck,actor)

func _trunk(world: World,truck: Truck,actor: Pilot) -> void:
	var tag := truck.vehicle_kind
	actor.position = truck.to_global(Vector3(0,0,truck._half_size.y*Truck.UNIT+1.85))
	check(not truck.trunk_reaches(actor),"Out of reach behind "+tag)
	actor.position = truck.to_global(Vector3(0,0,truck._half_size.y*Truck.UNIT+.96))
	world.hud = TrunkHUD.new()
	root.add_child(world.hud)
	world.hud.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var before: int = actor.inventory.get_item_count("Tronco")
	actor.inventory.add_item(Item.create("Tronco","resource",1.2,2,0.0))
	var key := InputEventKey.new()
	key.keycode = KEY_K
	key.pressed = true
	world._input(key)
	check(world._backpack_action==truck and "[K]" in truck.get_interaction_text(actor)
		and actor._nearby_rowboat()==truck,"Rear prompt opens the trunk of "+tag)
	if world._backpack_panel == null:
		return
	_double_click_log(world._backpack_panel)
	await _frame("trunk_"+tag)
	check(is_equal_approx(truck.hold_weight(),1.2) and actor.inventory.get_item_count("Tronco")==before+1,"Move one unit to "+tag)
	_double_click_log(world._backpack_panel)
	world._input(key)
	check(truck.hold_items.is_empty() and actor.inventory.get_item_count("Tronco")==before+2 and world._backpack_panel==null,
		"Take back the same unit and close "+tag+" with K")
	actor.inventory.remove_index(actor.inventory.items.find_custom(func(item): return item.item_name=="Tronco"),2)
	world.hud.queue_free()
	world.hud = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func _double_click_log(panel: Control) -> void:
	for card in panel.find_children("*","PanelContainer",true,false):
		if card.gui_input.has_connections() and card.find_children("*","Label",true,false).any(
				func(label): return "Tronco" in label.text):
			var click := InputEventMouseButton.new()
			click.button_index = MOUSE_BUTTON_LEFT
			click.double_click = true
			click.pressed = true
			card.gui_input.emit(click)
			return
	check(false,"Missing log in the visible container")

func _netting(world: World, actor: Pilot, camera: Camera3D) -> void:
	camera.make_current()
	for craft in [world.helicopters.apache_1,world.rescue_helicopter,world.ground_vehicles.humvee_2,
			world.ground_vehicles.jeep_1,world.ground_vehicles.vega_1,world.ground_vehicles.senda_1]:
		craft.set_physics_process(false)
		for tick in 180:
			if craft.rpm==0:
				break
			craft.simulate(STEP)
		actor.position = craft.to_global(craft._exit_spots[0])
		world._update_forest_visibility()
		if craft.vehicle_kind == "apache":
			actor.inventory.add_item(Item.create("Linterna","tool",.3))
			actor.flashlight_charge = 90
			_key(actor,KEY_L)
			check(actor.flashlight.visible,"Without a net L still lights the way beside a vehicle")
			_key(actor,KEY_L)
			actor.inventory.add_item(Item.create(GameConst.HEADLAMP_ITEM_NAME,"clothing",.22))
			actor.equip_clothing(GameConst.HEADLAMP_ITEM_NAME)
			actor.inventory.add_item(Item.create("Tela de camuflaje","material",.8))
		if craft.road_vehicle:
			craft.headlights = true
		craft.searchlight = true
		check(craft.searchlight == (craft.vehicle_kind in ["humvee","rescue"]), "Only the roof and belly lamps are fitted")
		check("[E]" in craft.get_interaction_text(actor) and "[L]" not in craft.get_interaction_text(actor),
			"Prompt offers E for netting: "+craft.boat_id)
		var keys: bool = craft.vehicle_kind in ["apache","humvee"]
		if keys:
			# Let the actual forage clip finish so F isn't consumed as a cancellation.
			actor.set_physics_process(true)
			_key(actor,KEY_L)
			check(actor.has_headlamp_equipped() and actor.flashlight.visible and not actor.is_performing_interruptible_action(),
				"L lights the headlamp without starting to cover "+craft.boat_id)
			_key(actor,KEY_E)
			await create_timer(2.6).timeout
			check(actor.flashlight.visible and not world._player_has_camo_net(actor),"E uses one net and keeps the headlamp on")
		else:
			craft.set_camo(true)
		if not craft.camo:
			actor.set_physics_process(false)
			check(false,"Cannot drape parked "+craft.boat_id)
			continue
		var door: Vector3 = craft._exit_spots[0]
		actor.position = craft.to_global(door+Vector3.RIGHT*signf(door.x)*1.8)
		check(actor._nearby_rowboat()==craft and "[F]" in craft.get_interaction_text(actor),"Reach net from outside "+craft.boat_id)
		check(craft._net_cover.is_visible_in_tree() and not craft.try_board(1) and craft.save_state().camo,
			"Visible net blocks boarding and survives in save: "+craft.boat_id)
		camera.fov = 41
		camera.position = craft.to_global(Vector3(7,5.2,-8) if craft.road_vehicle else Vector3(17,12,-15))
		camera.look_at(craft.to_global(Vector3(0,1.6,0) if craft.road_vehicle else Vector3(0,3,1.5)))
		await _frame("net_"+craft.vehicle_kind)
		if craft.road_vehicle:
			check(not craft.headlights and not craft._lamps.is_visible_in_tree(),"Lights out under the net")
		check(not craft.searchlight and (not craft._searchlight_mount or not craft._searchlight_mount.is_visible_in_tree()),
			"No spotlight under the net")
		if craft.vehicle_kind == "van":
			check(craft.camper and not craft._reading_light.is_visible_in_tree()
				and craft._door.position.is_zero_approx(),"Shut and darken the camper under the net")
		if keys:
			check(not actor.is_performing_interruptible_action(),"Covering action finished")
			_key(actor,KEY_F)
			await create_timer(2.6).timeout
			actor.set_physics_process(false)
			check(actor.inventory.get_item_count("Tela de camuflaje")==1 and actor.rowing_boat==null,"F recovers a single net without boarding")
			_key(actor,KEY_L)
			check(not actor.flashlight.visible and not actor.is_performing_interruptible_action(),"L turns the headlamp off with the recovered net")
		else:
			craft.set_camo(false)
		check(not craft.camo and craft._net_cover==null,"Recover net: "+craft.boat_id)

func _civilians(world: World,actor: Pilot,camera: Camera3D) -> void:
	for car in [world.ground_vehicles.jeep_1,world.ground_vehicles.vega_1,world.ground_vehicles.senda_1]:
		car.set_physics_process(false)
		await _trunk(world,car,actor)
		if car is CivilCar:
			check(car._speedometer.rotation.z > 2 and car._tachometer.rotation.z > 2,
				"Parked needles point to zero before the first drive "+car.boat_id)
			check(car._visual.get_node("DriverSeat").position.distance_to(car._pilot_seat)<.001
				and car._visual.get_node("FrontSeat").position.distance_to(car._passenger_seats[0])<.001,
				"Front seats match the model "+car.boat_id)
			if car.vehicle_kind=="pickup":
				check(car._visual.get_node("RearDriverSeat").position.distance_to(car._passenger_seats[1])<.001
					and car._visual.get_node("RearFrontSeat").position.distance_to(car._passenger_seats[2])<.001,
					"Both rear passengers fit the extended cab")
		if not output.is_empty():
			camera.make_current()
			camera.fov = 29
			var p: Vector3 = car.position
			var focus := Node3D.new()
			world.add_child(focus)
			world.player = focus
			world._west_landscape.follow(p,Vector3.ZERO)
			world._north_landscape.follow(p,Vector3.ZERO)
			var jeep: bool = car.vehicle_kind=="jeep"
			var view := Vector3(5.4,2.87,-7.4) if jeep else Vector3(7.2,3.4,-10.2)
			await _capture(world,camera,output,car.boat_id,car.to_global(view),p+Vector3.UP*(1.08 if jeep else 1.57),16)
			world.player = actor
			focus.free()
		if car is CivilCar:
			actor.position = car.to_global(Truck.DOORS[0])
			actor.camera.make_current()
			_key(actor,KEY_F)
			check(actor.rowing_boat==car,"Enter "+car.boat_id)
			if actor.rowing_boat!=car:
				continue
			if car.vehicle_kind=="van":
				await _camper(car,actor)
			_key(actor,KEY_1)
			actor._boat_prompt_timer = 0
			var start: Vector3 = car.position
			var rest: float = car._speedometer.rotation.z
			car.accept_input(1,Vector4(.55,.24,0,0))
			for i in 150:
				car.simulate(STEP)
			car._attach_pilot()
			await _frame(car.boat_id+"_driver")
			check(car.position.distance_to(start)>2 and car.fuel<car.fuel_capacity and car._engine.playing
				and car._speedometer.rotation.z<rest and car._tachometer.rotation.z<rest
				and car._steering.rotation.z>0 and car._wheels[0].basis!=car._wheels[2].basis,
				"Live gauges, front steering and fuel consumption "+car.boat_id)
			if car.camper:
				check(car._door.position.is_zero_approx(),"Close camper while moving")
			car.accept_input(1,Vector4(0,0,0,1))
			for i in 60:
				car.simulate(STEP)
			_key(actor,KEY_F)
			check(actor.rowing_boat==null,"Brake and exit "+car.boat_id)

func _ford(world: World, actor: Pilot, camera: Camera3D, panel: Instruments) -> void:
	var car: CivilCar = world.ground_vehicles.vega_2
	car.set_physics_process(false)
	var site := Vector3(9,0,385)
	var at := site+Vector3.BACK*14
	at.y = world._get_ground_height(at)+.02
	car.global_transform = Transform3D(Basis.IDENTITY,at)
	actor.position = car.to_global(Truck.DOORS[0])
	world._update_forest_visibility()
	await physics_frame
	_key(actor,KEY_F)
	check(actor.rowing_boat==car,"Board pickup on the river bank")
	if actor.rowing_boat!=car:
		return
	_key(actor,KEY_6)
	actor._boat_prompt_timer = 0
	car.accept_input(1,Vector4(.5,0,0,0))
	for i in 450:
		car.simulate(STEP)
		if car.position.z < site.z:
			break
	car._attach_pilot()
	camera.make_current()
	camera.fov = 33
	camera.position = car.position+Vector3(9,3.1,-9)
	camera.look_at(car.hull_center())
	await _frame("vega_ford")
	check("Ciudad" in panel._box and panel._box_distance.ends_with(" m") and panel._box_bearing.x>0 and panel._box_bearing.y>.9
		and not panel._distance.is_empty(),"Vega: the city toolbox is behind and right alongside the fuel guide")
	check(car._wading and "km/h" in panel._status and panel._status==car.passenger_prompt(),
		"The driver sees the current ford speed")
	# Only the first burst keeps the name WaterSplash. It can expire while
	# the later bursts are still being rendered at all four tyre contacts.
	var sprays := world.find_children("*","GPUParticles3D",false,false)
	for wheel: Vector3 in car._contacts:
		var contact := car.to_global(wheel*Truck.UNIT)
		contact.y = car._water_level(contact)
		check(sprays.any(func(s): return s.emitting and s.global_position.distance_to(contact)<.1),
			"Water thrown at the submerged tyre "+str(contact))
	var supplies = world.construction.supplies
	var saved: Dictionary = supplies.banks.duplicate()
	var fuel := panel._distance
	supplies.banks.Ciudad = world._regrowth_now()+1800
	panel._process(.25)
	check("Aserradero" in panel._box and panel._box_bearing.x<-.9 and panel._distance==fuel,
		"The toolbox guide turns west without changing the fuel destination")
	await _frame("vega_next_box")
	for id in supplies.YARDS:
		supplies.banks[id] = world._regrowth_now()+90
	panel._process(.25)
	check("2 min" in panel._box and panel._box_distance.is_empty() and panel._box_bearing==Vector2.ZERO,
		"When all depots are empty, replace the arrow with the next restock time")
	supplies.banks = saved
	for i in 320:
		car.simulate(STEP)
	car.accept_input(1,Vector4(0,0,0,1))
	for i in 80:
		car.simulate(STEP)
	car._attach_pilot()
	_key(actor,KEY_F)
	check(not car._wading and car.position.z<site.z-10 and actor.rowing_boat==null,
		"Drive out and dismount on the dry opposite bank")

func _camper(van: CivilCar,actor: Pilot) -> void:
	check(van.camper and van._kit.is_visible_in_tree() and van._door.position.z>1,
		"A new Senda opens with the bed and galley already installed")
	van.fuel = 0.0
	_key(actor,KEY_R)
	_key(actor,KEY_C)
	check(not van.camper and not van._kit.visible and not van._reading_light.is_visible_in_tree()
		and not van._galley.visible and not van._stove._heat.visible and van._door.position.is_zero_approx(),
		"Fold the kit and shut the sliding door")
	_key(actor,KEY_C)
	_key(actor,KEY_3)
	actor._boat_prompt_timer = 0
	await _frame("camper_interior")
	_key(actor,KEY_4)
	actor._boat_prompt_timer = 0
	await _frame("converted")
	var door := van._door as MeshInstance3D
	check(van.fuel==van.fuel_capacity and van.camper and van._kit.visible and van._door.position.z>1,
		"R fills the tank; C installs furniture and opens the side door")
	var tyre := van._wheels[3] as MeshInstance3D
	check((door.transform*door.get_aabb()).position.x > (tyre.transform*tyre.get_aabb()).end.x,
		"Sliding panel passes outside the rear tyre")
	_key(actor,KEY_B)
	await _frame("bunk")
	var skel: Skeleton3D = actor._find_skeleton(actor.third_person_model)
	var head := skel.find_bone(actor._resolve_mixamo_bone_name(skel,"mixamorig_Head"))
	var pillow: Vector3 = van._visual.get_node("Pillow").global_position
	check(actor.is_sleeping and van.bunk and actor.camera.is_position_in_frustum(pillow)
		and skel.to_global(skel.get_bone_global_pose(head).origin).distance_to(pillow)<.27,
		"B places the sleeper's head on the visible camper pillow")
	_key(actor,KEY_B)
	await process_frame
	check(not actor.is_sleeping and not van.bunk,"Wake before driving")
	_key(actor,KEY_C)
	_key(actor,KEY_F)
	await physics_frame
	actor.position = van.to_global(Truck.DOORS[3])
	check(not van.camper and "[F]" in van.get_interaction_text(actor),"Reach the slider even when folded")
	_key(actor,KEY_F)
	await _frame("camper_panel")
	check(van.in_camper(1) and not van.occupant and actor._flight_view.mode==3 and van._galley.is_visible_in_tree()
		and van._visual.get_node("CamperSeat").position.distance_to(van.REAR_CHAIR)<.001
		and van._visual.get_node("GalleyPan").position.distance_to(van.Stove.PAN)<.001,
		"F deploys the rear seat and kitchen at their authored sockets without claiming the wheel")
	actor._boat_prompt_timer = 0
	await _frame("camper_asiento")
	var bag: Inventory = actor.inventory
	var fish: Item = Item.create("Pez crudo","food",.35,2,15)
	bag.items.append(fish)
	_key(actor,KEY_C)
	await _frame("camper_cocina")
	var pan := van._stove._fish
	check(van._stove._heat.is_visible_in_tree() and pan.is_visible_in_tree() and actor._flight_view.mode==4
		and actor.camera.is_position_in_frustum(pan.global_position) and van.galley_heat_at(actor.position)>0
		and fish.quantity==2,"C lights the stove and frames the unspent fish")
	_key(actor,KEY_F)
	await physics_frame
	check(actor.rowing_boat==null and van.to_local(actor.position).distance_to(Truck.DOORS[3])<.15
		and not van._stove.flags and fish.quantity==2,"Leaving through the slider cancels cooking without charging")
	_key(actor,KEY_F)
	fish.spoilage = 100.0
	check(not van.use_galley(1) and not van._stove.flags,"Reject rotten fish")
	fish.spoilage = 0.0
	var slots := bag.max_slots
	bag.max_slots = bag.get_stored_count()
	check(not van.use_galley(1) and fish.quantity==2,"Splitting a stack needs an extra pocket")
	var venison: Item = Item.create("Carne cruda de ciervo","food",.5,1,15)
	bag.items[bag.items.find(fish)] = venison
	_key(actor,KEY_C)
	await _frame("camper_carne")
	check(van._stove._meat.is_visible_in_tree() and not pan.visible and not van.use_galley(1)
		and van.galley_heat_at(van.pilot_position())==0,"Only one serving on the stove, heat stays in the camper")
	van._stove._physics_process(van.Stove.Galley.SECONDS)
	var meal: String = GameConst.COOKED_MEAT["ciervo"][0]
	check(not van._stove.flags and not van._stove._meat.visible and not bag.items.has(venison)
		and bag.get_item_count(meal)==1,"One piece of venison frees its slot for exactly one hot meal")
	bag.max_slots = slots
	bag.items.append(fish)
	_key(actor,KEY_B)
	await _frame("camper_descanso")
	check(van.is_sleeping_aboard(1) and actor.is_sleeping and not van.occupant and not van.use_galley(1),
		"Rear seat uses the same bed; no sleeping cook")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_player_data(actor)))
	_key(actor,KEY_F)
	await physics_frame
	check(actor.rowing_boat==null and not actor.is_sleeping and not van.carries(1),"Exit straight from the berth")
	SaveGameHooks._restore_local_seat(van.world,saved)
	await _frame("camper_recuperada")
	check(actor.rowing_boat==van and actor.is_sleeping and van.is_sleeping_aboard(1) and not van.occupant,
		"Solo save restores the rear berth without taking the wheel")
	_key(actor,KEY_B)
	await process_frame
	_key(actor,KEY_G)
	check(van.passenger==actor and van.occupant==1 and not van.in_camper(1) and not van.use_galley(1),
		"G returns to the wheel, which is out of cooking range")
