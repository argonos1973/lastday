extends "res://tools/debug/ServerWorldRegression.gd"
## Full survey, physics and JSON saves, without a player scene or a listener.
const Cessna = preload("res://scripts/Cessna.gd")
const Shots = preload("res://scripts/VehicleShots.gd")
const West = preload("res://scripts/WestTerrain.gd")
const SEA := Vector3(620,Cessna.Coast.WATER_Y,691)
const DT := 1.0/60.0

func run() -> void:
	var world := await generate_world()
	world.survivor_bot_mgr = null
	for vehicle in world.helicopters.values()+world.ground_vehicles.values():
		vehicle.set_physics_process(false)
	var plane: Cessna = world.helicopters[Cessna.ID]
	check(plane.landed and plane.on_wheels and plane.gear_down and not plane.afloat
		and plane.position.distance_to(Cessna.STAND)<.03,"Four wheels at La Vega")
	_cover(plane)
	_controls(plane)
	await _pushback(plane)
	await _runway(plane,Vector3(1640,Cessna.Coast.WATER_Y,588),-PI*.5,"open sea")
	await _runway(plane,SEA,0,"coast")
	await _runway(plane,Vector3(-4300,West.RESERVOIR,336),0,"reservoir")
	await _runway(plane,Vector3(-3440,West.TAILWATER,159),-1.08,"western channel")
	await _runway(plane,Vector3(211,.42,-307),-PI*.5,"lake",false)
	await _rowboat(plane)
	await _obstacles(plane)
	await _salinas(plane)
	_glide(plane)
	await _crash(plane)
	check_presentation(world,"amphibian")
	print("CESSNA failures=",failures)
	quit(int(failures>0))

func _cover(plane: Cessna) -> void:
	plane.occupant = 1
	plane.crew.assign([2,3,4])
	var shots := Shots.new(plane)
	for id in range(1,5):
		var seat := plane.to_local(plane.rider_position(id))
		var eye := plane.to_global(seat+Vector3(signf(seat.x)*7,1.5,0))
		check(shots.visible_target(id,eye).is_finite(),"Side glazing exposes seat "+str(id))
	for down in [true,false]:
		plane.gear_down = down
		shots = Shots.new(plane)
		for z: float in [Cessna.BOW,Cessna.MAIN]:
			var axle := plane.to_global(Vector3(-Cessna.TRACK,.18,z))
			var ray := plane.basis.x*2
			check(shots.intersect(axle-ray,axle).is_empty()!=down,"Only deployed tyres stop low rounds")
			axle.y += .40
			check(shots.intersect(axle-ray,axle).get("collider")==plane,"The float remains solid")
	plane.occupant = 0
	plane.crew.fill(0)

func _controls(plane: Cessna) -> void:
	for hz: int in [30,60]:
		for flying: bool in [false,true]:
			var start: Vector3 = Cessna.Roads.RUNWAY+Vector3.UP*(65.0 if flying else .02)
			plane.restore_state({"pos":[start.x,start.y,start.z],"yaw":PI*.5})
			plane.occupant = 1
			plane.landed = false
			plane.on_wheels = not flying
			plane.velocity = Vector3.LEFT*(45 if flying else 5)
			plane.accept_input(1,Vector4(0,1,0,0))
			for tick in roundi(hz*.25):
				plane.simulate(1.0/hz)
			var tap := rad_to_deg(plane.rotation.y-PI*.5)
			plane.accept_input(1,Vector4.ZERO)
			for tick in hz:
				plane.simulate(1.0/hz)
			var total := rad_to_deg(plane.rotation.y-PI*.5)
			print("TAP hz=",hz," flight=",flying," keyup=",tap," total=",total)
			check(tap>.4 and total<(1.1 if flying else 3.0) and total-tap<.75
				and is_zero_approx(plane._yaw_rate),"Short tap centres promptly")
			plane.occupant = 0

func _pushback(plane: Cessna) -> void:
	# Old save at the west end of La Vega. The right wing is already
	# touching the crown and a second tree leaves no room to turn forward.
	plane.restore_state({"pos":[-4740.867188,24.164761,3914.811523],"yaw":2.208104})
	plane._trees.refresh(plane.world,plane.position)
	await physics_frame
	var start := plane.global_transform
	var hit := KinematicCollision3D.new()
	var t := Time.get_ticks_usec()
	var blocked := plane.test_move(start,-start.basis.z*2,hit,.001,true)
	var elapsed := Time.get_ticks_usec()-t
	check(blocked and hit.get_collider() is Cessna.Trees and elapsed<250000,
		"First sweep after load sees the local tree, not the whole map: %d us"%elapsed)
	plane.occupant = 1
	plane.accept_input(1,Vector4(-1,0,0,0))
	for tick in 30:
		plane.simulate(DT)
	check(plane.global_transform==start and plane.landed,"The brake alone cannot drive in reverse")
	plane.accept_input(1,Vector4(-1,1,0,0))
	for tick in 780:
		plane.simulate(DT)
		if tick%60==0:
			await physics_frame
	plane.accept_input(1,Vector4.ZERO)
	for tick in 24:
		plane.simulate(DT)
	var clear := plane.position
	check(plane.landed and plane.gear_down and (clear-start.origin).dot(start.basis.z)>6,
		"Free the wing on the wheels, then secure the new stand")
	plane.accept_input(1,Vector4(.48,-1,0,0))
	for tick in 490:
		if plane.rotation.y<-.91 and plane.rotation.y>-1.68:
			plane.accept_input(1,Vector4(.65,0,0,0))
		plane.simulate(DT)
	check(plane.on_wheels and plane.position.x-clear.x>30 and plane.health==plane.MAX_HEALTH,
		"Taxi back onto the apron without damaging either wing: "+str(plane.position))
	plane.occupant = 0

func _approach(plane: Cessna, water: Vector3, yaw: float, speed := 24.0) -> void:
	plane.restore_state({"pos":[water.x,water.y+1.2,water.z],"yaw":yaw})
	# Set only the initial glide. Use ordinary, full keyboard inputs to flare.
	plane.landed = false
	plane.on_wheels = false
	plane.gear_down = false
	plane.occupant = 1
	plane.velocity = -plane.basis.z*speed+Vector3.DOWN*2.1
	var slowest := 0
	var steps := 0
	for tick in 100:
		# First move immediately after relocation, second on the next physics
		# frame. Waiting two frames here hid a multi-second body sweep.
		if tick==1:
			await physics_frame
		plane.accept_input(1,Vector4(0,0,0,-1 if plane.position.y>water.y+.22 else 0))
		var start := Time.get_ticks_usec()
		plane.simulate(DT)
		slowest = maxi(slowest,Time.get_ticks_usec()-start)
		steps += 1
		if plane.afloat or plane.destroyed or plane.on_wheels:
			break
	print("APPROACH ",water," steps=",steps," peak_us=",slowest)

func _brake(plane: Cessna) -> void:
	plane.accept_input(1,Vector4(-1,0,0,0))
	for tick in 440:
		plane.simulate(DT)
		if plane.landed or plane.destroyed:
			break

func _runway(plane: Cessna, water: Vector3, yaw: float, label: String, departure := true) -> void:
	await _approach(plane,water,yaw)
	var touch := plane.position
	check(plane.afloat and not plane.landed and not plane.on_wheels and not plane.gear_down
		and plane.velocity.length()>23 and not plane.try_exit(1),"Touch down on the step: "+label)
	_brake(plane)
	var stop := plane.position
	for tick in 180:
		plane.simulate(DT)
	var exit := plane._exit_point()
	check(plane.afloat and plane.landed and plane.health==plane.MAX_HEALTH and plane.position==stop
		and absf(water.y-stop.y-.56)<.01 and touch.y>stop.y+.12 and not plane.can_cover(),
		"Stable displacement at rest: "+label+" "+str(stop))
	check(exit.is_finite() and plane.can_board_from(exit) and exit.y<water.y
		and plane.return_position_for(1).distance_to(exit)<.1,"Swimmer can return: "+label)
	print("FLOAT ",label," contact=",touch," stopped=",stop," hp=",plane.health)
	if not departure or not plane.afloat or not plane.landed:
		plane.try_exit(1)
		return
	plane._set_health(487,false)
	plane.reserve = 8.5
	var fuel := plane.fuel
	var saved: Dictionary = JSON.parse_string(JSON.stringify(plane.save_state()))
	check(plane.try_exit(1),"Leave the stopped plane: "+label)
	plane.restore_state({"pos":[-4040,24.02,3904]})
	check(not plane.afloat and plane.gear_down and plane.on_wheels,"Legacy dry save")
	SaveGameHooks.restore_boats(plane.world,{Cessna.ID:saved})
	check(plane.landed and plane.afloat and not plane.on_wheels and not plane.gear_down
		and plane.position.distance_to(stop)<.002 and plane.health==487 and absf(plane.fuel-fuel)<.01
		and plane.reserve==8.5,"Restore amphibian from JSON: "+label)
	plane.occupant = 1
	plane.accept_input(1,Vector4(1,0,0,1))
	for tick in 920:
		plane.simulate(DT)
		if plane.position.y>water.y+2 or plane.destroyed:
			break
	print("LIFTOFF ",label," at=",plane.position," speed=",plane.velocity.length()," hp=",plane.health)
	check(not plane.afloat and not plane.gear_down and not plane.on_wheels
		and plane.position.y>water.y+2 and plane.velocity.length()>23 and plane.health==487,
		"Take off from "+label)
	check(plane.save_state().get("afloat",false),"Airborne save retains the last safe surface")
	plane.release_disconnected_peer(1)
	check(plane.landed and plane.afloat and plane.position.distance_to(stop)<.002
		and not plane.occupant and plane.velocity.is_zero_approx(),"Return to the last safe mooring")

func _rowboat(plane: Cessna) -> void:
	plane.restore_state({"pos":[SEA.x,-.295,SEA.z],"afloat":true})
	var skiff = plane.world.east_boats.east2
	skiff.set_physics_process(false)
	var berth: Transform3D = skiff.global_transform
	var mooring := plane.global_transform
	skiff.global_position = SEA+Vector3(11,-.2,0)
	skiff.rotation.y = -PI*.5
	skiff.occupant = 1
	for tick in 420:
		skiff.accept_input(1,Vector2(0,-1))
		skiff.simulate(DT)
	check(skiff.position.x>SEA.x+4.2 and skiff.position.x<SEA.x+4.7 and plane.global_transform==mooring,
		"The moving boat cannot row through the parked float: "+str(skiff.position))
	skiff.occupant = 0
	skiff.speed = 0
	skiff.drift_velocity = Vector3.ZERO
	skiff.drift_yaw_rate = 0
	skiff.global_transform = berth

	# A narrow slip has deep water but no room to push either keel astern.
	var wall: StaticBody3D = plane.world._create_invisible_collision_box("EndOfSlip",
		plane.to_global(Vector3(0,0,2.96)),Vector3(12,1.4,.16))
	await physics_frame
	plane.occupant = 1
	plane.accept_input(1,Vector4(-1,1,0,0))
	for tick in 150:
		plane.simulate(DT)
	plane.accept_input(1,Vector4.ZERO)
	plane.simulate(DT)
	check(plane.landed and plane.afloat and plane.position.distance_to(mooring.origin)<.25
		and plane.health==plane.MAX_HEALTH,"Manual push cannot cross the end of a slip: "+str(plane.position))
	check(plane.try_exit(1),"Exit from a blocked berth")
	wall.free()

func _obstacles(plane: Cessna) -> void:
	var pier := Cessna.Coast.PIER
	check(not plane._floats_clear(pier,Basis.IDENTITY,Cessna.Coast.WATER_Y),"Pier is not open water")
	var bad := {"pos":[pier.x,-.295,pier.z],"afloat":true}
	var last := plane.position
	plane.restore_state(bad)
	check(plane.position==last,"Reject forged parking inside the pier")
	var marker: Vector2 = Cessna.Coast.Supplies.BUOYS[15]
	var centre := Vector3(marker.x+Cessna.TRACK,-.295,marker.y)
	check(not plane._floats_clear(centre,Basis.IDENTITY,Cessna.Coast.WATER_Y),"One keel overlaps a marker buoy")
	# One float meets the real harbour traffic before the fuselage reaches it.
	var boat: Node3D = plane.world.east_boats.eastlarge
	var start := boat.position+Vector3.RIGHT*25
	plane.restore_state({"pos":[start.x,-.295,start.z],"yaw":PI*.5,"afloat":true})
	await physics_frame
	await physics_frame
	plane.occupant = 1
	plane.accept_input(1,Vector4(.6,0,0,0))
	for tick in 460:
		plane.simulate(DT)
		if plane.landed or plane.destroyed:
			break
	check(plane.landed and plane.afloat and plane.health<plane.MAX_HEALTH and plane.position.x>boat.position.x+3 and plane.position.x<start.x-5,
		"Do not pass through Aurora: "+str(plane.position))
	plane.try_exit(1)

func _salinas(plane: Cessna) -> void:
	plane.restore_state({"pos":[545,-.295,4674],"yaw":PI,"afloat":true})
	await physics_frame
	plane.occupant = 1
	plane.accept_input(1,Vector4(.65,0,0,0))
	for tick in 460:
		plane.simulate(DT)
		if plane.landed or plane.destroyed:
			break
	var hit := plane.position
	var hp := plane.health
	check(plane.landed and plane.afloat and hp>0 and hp<plane.MAX_HEALTH and hit.z>4700 and hit.z<4702,
		"Both keels stop short of the Salinas quay: "+str(hit))
	plane.accept_input(1,Vector4(-1,1,0,0))
	for tick in 560:
		plane.simulate(DT)
	check(not plane.try_exit(1) and plane.position.z<hit.z-5,"Fend off before swinging the wing")
	plane.accept_input(1,Vector4(0,1,0,0))
	for tick in 400:
		plane.simulate(DT)
	_brake(plane)
	check(plane.landed and plane.basis.z.z>.95,"Pivot in place on the water")
	plane.accept_input(1,Vector4(.44,0,0,0))
	for tick in 360:
		plane.simulate(DT)
	check(plane.afloat and plane.position.z<hit.z-25 and plane.health==hp,"Clear the quay without repeated damage")
	_brake(plane)
	check(plane.try_exit(1),"Swim from the new mooring")

func _glide(plane: Cessna) -> void:
	plane.restore_state({"pos":[620,8,691],"fuel":0})
	plane.landed = false
	plane.on_wheels = false
	plane.occupant = 1
	plane.velocity = Vector3.FORWARD*26
	plane.accept_input(1,Vector4(1,0,0,1))
	for tick in 300:
		plane.simulate(DT)
		if plane.afloat:
			break
	check(plane.afloat and not plane.gear_down and plane.position.z<SEA.z-60
		and plane.health==plane.MAX_HEALTH and plane.rpm==0,"Glide onto the floats without engine power")
	_brake(plane)
	check(plane.try_exit(1),"Leave an unpowered plane on the water")

func _crash(plane: Cessna) -> void:
	await _approach(plane,SEA,0,55)
	for tick in 90:
		plane.simulate(DT)
		if plane.landed:
			break
	var hit := plane.position
	check(plane.destroyed and plane.landed and not plane.occupant,"A cruise-speed impact is not a safe landing")
	var wreck: Dictionary = JSON.parse_string(JSON.stringify(plane.save_state()))
	plane.restore_state({"pos":[-4000,24.02,3904]})
	plane.restore_state(wreck)
	check(plane.destroyed and plane.landed and plane.position.distance_to(hit)<.002
		and not plane.can_board_from(hit),"Water wreck survives restart")
