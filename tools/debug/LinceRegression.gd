extends "res://tools/debug/NorthPassRegression.gd"
## Full dedicated map. No listener, saved world or external bot services.
const Site = Pass.Airbase
const Attack = preload("res://scripts/Apache.gd")
const Truck = preload("res://scripts/Humvee.gd")
const STEP := 1.0/60.0

func run() -> void:
	var world := await generate_world()
	check(not SaveGameHooks.is_multiplayer_world(world), "Local pilots and drivers require an offline test world")
	check_presentation(world,"Lince")
	var mgr := TestManager.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.set_process(false)
	check(world.has_node("BaseLince") and world.helicopters.size()==7, "Missing base or aircraft")
	check_ground_fleet(world)
	if failures == 0:
		for vehicle in world.helicopters.values()+world.ground_vehicles.values():
			vehicle.set_physics_process(false)
		await _site(world)
		await _aircraft(world,mgr)
		await _ground_fleet(world,mgr)
		await _civilians(world)
		_vega_slope(world.ground_vehicles.vega_3)
		_tree_recovery(world.ground_vehicles.jeep_1)
		_city_jeep(world.ground_vehicles.jeep_2)
	print("LINCE failures=",failures)
	quit(int(failures>0))

func _vega_slope(vega: Truck) -> void:
	# The front left tyre dug into the western heightmap in both gears.
	# The next rise is right at the dry suspension limit on a yaw-only load.
	var parked := {"pos":[-3672.83203125,57.622837,-171.959365845],"yaw":-.121736921,
		"health":457.0,"fuel":58.0,"reserve":12.0}
	for direction in [-1,1]:
		vega.restore_state(parked)
		var start := vega.position
		var heading := -vega.basis.z
		check(absf(vega._articulation)>.1 and vega.health==457 and vega.fuel==58 and vega.reserve==12,
			"Seat the saved Vega on the slope without repairs or refuelling")
		vega.occupant = 1
		vega.accept_input(1,Vector4(direction,0,0,0))
		for tick in 240: vega.simulate(STEP)
		check((vega.position-start).dot(heading)*direction>6 and vega.health==457,
			"Drive the Vega clear of the uneven ground, direction "+str(direction))
		vega.occupant = 0
	var edge := vega.position
	var saved: Dictionary = JSON.parse_string(JSON.stringify(vega.save_state()))
	vega.restore_state(saved)
	check(vega.position.distance_to(edge)<.01 and vega.fuel==saved.fuel,"Reload at the next rise")
	vega.occupant = 1
	vega.accept_input(1,Vector4(-1,0,0,0))
	for tick in 200: vega.simulate(STEP)
	check((vega.position-edge).dot(vega.basis.z)>4 and vega.health==457,"Reverse off the rise after reloading")
	vega.occupant = 0

func _tree_recovery(jeep: Truck) -> void:
	# Field reports on the western slope (front wing) and in Ciudad
	# (rear corner). Include the terrain articulation from loading a save.
	for parked in [
			{"pos":[-5060.727051,56.017822,502.180908],"yaw":2.580026865},
			{"pos":[66.394821,.13,733.066284],"yaw":-1.719933987}]:
		for direction: int in [-1,1]:
			jeep.occupant = 0
			jeep.restore_state(parked)
			var start := jeep.position
			var heading := -jeep.basis.z*direction
			jeep.occupant = 1
			jeep.accept_input(1,Vector4(direction,0,0,0))
			for tick in 210:
				jeep.simulate(STEP)
			check((jeep.position-start).dot(heading)>5 and jeep.health==jeep.MAX_HEALTH,
				"Release trapped Willys %s direction %d: %s"%[start,direction,jeep.position])
	jeep.occupant = 0

func _city_jeep(jeep: Truck) -> void:
	# The left side cleared the trunk at (0,644) but grazed the flight
	# profile where the northern pavement meets the road.
	var parked := {"pos":[.449511,.13,645.48474],"yaw":-1.466696}
	for direction in [1,-1]:
		jeep.occupant = 0
		jeep.restore_state(parked)
		var start := jeep.position
		var axis := -jeep.basis.z
		jeep.occupant = 1
		jeep.accept_input(1,Vector4(direction,0,0,0))
		for tick in 275:
			jeep.simulate(STEP)
			if (jeep.position-start).dot(axis)*direction>8:
				break
		check((jeep.position-start).dot(axis)*direction>8 and jeep.health==jeep.MAX_HEALTH,
			"Drive the parked Willys out of the avenue, direction "+str(direction))
		if direction>0:
			# Holding the same heading across the road aims at the opposite trunk.
			for tick in 160:
				jeep.simulate(STEP)
				if jeep.landed:
					break
			var hit := jeep._obstacle.get_collision_point()
			print("LINCE avenue stop=",jeep.position," impact=",hit," hp=",jeep.health)
			check(jeep.landed and jeep.health<jeep.MAX_HEALTH and Vector2(hit.x-18,hit.z-644).length()<.32,
				"The opposite trunk, not its branches, stops the Willys")

func _site(world: World) -> void:
	var low := INF
	var high := -INF
	var wet := 0
	for x in range(-88,89,2):
		for z in range(-60,61,2):
			var p := Site.ORIGIN+Vector3(x,0,z)
			var height := world.north_terrain.height(p.x,p.z)
			low = minf(height,low)
			high = maxf(height,high)
			wet += int(world.get_river_depth_at(p)>.02)
	var trees := 0
	for key in world.north_terrain.trees:
		for group: PackedVector4Array in world.north_terrain.trees[key].values():
			for tree in group:
				trees += int(Site.cleared(tree.x,tree.z))
	print("LINCE apron=",low,"..",high," wet=",wet," trees=",trees)
	check(wet==0 and trees==0 and low>93.96 and high<94.04, "Dry, cleared and level airfield")
	check(world.world_actions_by_id.has("lince_ration") and world.world_actions_by_id.has("lince_bottle"),
		"Shared garage supplies")
	check(not world.is_wildlife_allowed_at(Site.ORIGIN) and not world.is_wolf_allowed_at(Site.ORIGIN),
		"Wild animals avoid the compound")
	check(world.is_bot_blocked_at(Site.ORIGIN+Vector3(-70,0,38),.3)
		and not world.is_bot_blocked_at(Site.ORIGIN+Vector3(0,0,38),.3),"Tower solid; hangar open")
	var first: Attack = world.helicopters.apache_1
	check(first.scan_landing(Site.VISITOR,0,0,true).distance_to(Site.VISITOR)<.06,
		"Free arrival pad next to the tower")
	for i in 3:
		var center := Site.pad(i)+Vector3(0,0,Site.HANGAR_Z)
		check(world._is_player_in_house(center) and not world._is_player_in_house(Site.pad(i))
			and not world._is_player_in_house(center+Vector3.UP*11),
			"Hangar %d shelters survivors" % (i+1))
		var ray := PhysicsRayQueryParameters3D.create(center+Vector3.UP,center+Vector3.UP*10,1)
		var roof := world.get_world_3d().direct_space_state.intersect_ray(ray)
		check(roof.get("collider")==world.get_node("BaseLince"),"Solid hangar roof %d" % (i+1))
	var line := Site.paths()[0] as Array
	await _hike(world,line.duplicate(),"gate_to_gate")
	await _hike(world,Site.paths()[1].slice(0,3)+Site.paths()[2].slice(1),"garage")
	var garage := Site.ORIGIN+Vector3(Site.GARAGE.x,0,Site.GARAGE.y)
	await _check_bot_travel(world,Site.EAST,garage,"lince_motor_pool",2200)
	await _check_bot_travel(world,garage,Site.WEST,"lince_pass",3000)

func _aircraft(world: World, mgr: SurvivorBotManager) -> void:
	var pilot := Walker.new()
	world.add_child(pilot)
	world.player = pilot
	pilot.stats.set_process(false)
	await physics_frame
	for i in 3:
		var heli: Attack = world.helicopters["apache_%d" % (i+1)]
		var pad := Site.pad(i)
		var door := heli.to_global(Site.APACHE_DOOR)
		pilot.position = pad+Vector3(8,.05,18)
		var approach := pilot.move_and_collide(Vector3(0,0,Site.APACHE_DOOR.z-18))
		check(not approach and not pilot.move_and_collide(door-pilot.position) and pilot._nearby_rowboat()==heli,
			"Reach the Apache door from the service lane: "+heli.boat_id)
		pilot._interact()
		check(heli.occupant==1 and world.piloted_aircraft(1)==heli and pilot.rowing_boat==heli,
			"Board with F: "+heli.boat_id)
		if heli.occupant != 1:
			continue
		check(not heli.accept_gunner(2,Vector2.ZERO,true) and not heli.accept_gunner(1,Vector2.INF,true),
			"Reject wrong seat and non-finite aim")
		heli.accept_input(1,Vector4(0,0,0,1))
		for step in 310:
			heli.simulate(STEP)
		check(not heli.landed and heli.position.y > pad.y+17 and not heli.try_exit(1),"Airborne with doors closed")
		heli.accept_input(1,Vector4.ZERO)
		for step in 60:
			heli.simulate(STEP)
		# The middle pad now faces the cargo between the supply tents.
		var freight := Site.ORIGIN+Vector3(-7,0,-49)
		var angles := heli._bearing(heli.to_local(freight+Vector3(1.4,1,0))) if i==1 else Vector2(.1,-.68)
		check(heli.accept_gunner(1,angles,true),"Pilot operates turret")
		heli.simulate(STEP)
		var shot := world.get_node_or_null("ApacheRound")
		check(shot != null and heli.ammo==heli.CAPACITY-1,"One live server round")
		if shot != null:
			var contact := []
			shot.impact.connect(func(body,point,_d,_n): contact.append([body,point]))
			for frame in 10:
				if not contact.is_empty():
					break
				await physics_frame
			check(contact.size()==1 and contact[0][0] is StaticBody3D,"One solid impact: "+str(contact))
			if not contact.is_empty():
				if i==1:
					check(contact[0][0].global_position.distance_to(freight)<.01 and contact[0][1].y>pad.y+.5,
						"Pallet stops the shell before the ground: "+str(contact))
				else:
					check(absf(contact[0][1].y-pad.y)<.05,"Turret pitch hits the actual apron: "+str(contact))
		heli.accept_gunner(1,Vector2.ZERO,false)
		heli.accept_input(1,Vector4(0,0,0,-1))
		for step in 500:
			heli.simulate(STEP)
			if heli.landed:
				break
		check(heli.landed and heli.position.distance_to(pad)<.06 and heli.try_exit(1) and pilot.rowing_boat==null
			and heli.can_board_from(pilot.position),"Apache landing and safe dismount: "+heli.boat_id)
		check(heli.fuel<heli.fuel_capacity-1.0,"Powered flight burns fuel")
		print("LINCE Apache ",i+1," pad=",heli.position," exit=",pilot.position," rounds=",heli.ammo)
	world.player = null
	pilot.free()
	var first: Attack = world.helicopters.apache_1
	for p: Vector3 in [Vector3(North.LAKE_CENTER.x,North.LAKE_LEVEL,North.LAKE_CENTER.y),Vector3(1260,.265,-325)]:
		var round_ := Attack.Round.new()
		var contact := []
		round_.water_impact.connect(func(point): contact.append(point))
		round_.impact.connect(func(_body,point,_d,_n): contact.append(point))
		round_.position = p+Vector3.UP*10
		round_.velocity = Vector3.DOWN*Attack.SPEED
		world.add_child(round_)
		round_._physics_process(.04)
		check(contact.size()==1 and contact.front().distance_to(p)<.02,
			"Shell splashes at the surface instead of detonating on the bed: "+str(contact))
	mgr._spawn_bot(mgr.BOT_CONFIGS[0])
	var bot: Dictionary = mgr.bots[901]
	bot.proxy.position = first.to_global(Site.APACHE_DOOR)
	check(mgr.flight_travel._available(first,901) and first.reserve_for_bot(901) and first.try_board(901)
		and first.occupant==901 and first.try_exit(901) and first.reserved_by==0,
		"An explorer can take and release the pilot seat of a free Apache")
	check(first.apply_hull_damage(120,2),"Live hull damage")
	var state: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
	first.free()
	world._spawn_helicopter("apache_1",Vector3.ZERO,0)
	SaveGameHooks.restore_boats(world,state)
	first = world.helicopters.apache_1
	check(first.position.distance_to(Site.pad(0))<.06 and first.ammo==first.CAPACITY-1
		and first.health==first.MAX_HEALTH-120 and world.helicopters.apache_2.health==first.MAX_HEALTH,
		"Restart keeps independent position, hull and ammunition")
	var door := first.to_global(Site.APACHE_DOOR)
	check(first.restore_rider(2,{"boat_id":first.boat_id,"seat":0,"return":[door.x,door.y,door.z]})
		and first.occupant==0 and first.has_crew(2),"Restore the copilot without a pilot")
	check(mgr.get_full_web_status().helicopters.apache_1.occupied,"Monitor keeps the copilot-only Apache occupied")
	check(first.try_exit(2) and not mgr.get_full_web_status().helicopters.apache_1.occupied,
		"Monitor clears the Apache when the last person gets out")

func _drive_route(truck: Truck, route: Array[Vector3], step := STEP, throttle := .35) -> void:
	var next := 0
	var peak := 0.0
	var height_change := 0.0
	var length := truck.position.distance_to(route[0])
	for i in range(1,route.size()):
		length += route[i-1].distance_to(route[i])
	# Include the acceleration, bends and braking on the longer west road.
	var seconds := length/(truck.gearbox.top_speed*throttle)+18
	for i in ceili(seconds/step):
		var q := truck.to_local(route[next])
		var distance := Vector2(q.x,q.z).length()
		while next < route.size()-1 and distance < 7.5:
			next += 1
			q = truck.to_local(route[next])
			distance = Vector2(q.x,q.z).length()
		var speed := truck.velocity.length()
		var stopping := speed*speed/(2.0*Truck.Transmission.BRAKE)+speed*step
		if next == route.size()-1 and distance < maxf(1.0,stopping+.4):
			next += 1
			break
		var steer := clampf(atan2(-q.x,-q.z)*2.6,-1,1)
		# Slow before a right-angle junction rather than entering at 45 km/h
		# and demanding a parking-speed turning radius.
		var corner := absf(steer) > .7
		if next+1 < route.size() and distance < 12.0+stopping:
			corner = corner or (route[next]-truck.position).angle_to(route[next+1]-route[next]) > .8
		var brake := corner and speed > 7.8
		truck.accept_input(1,Vector4(throttle,steer,0,int(brake)))
		var previous := truck.position.y
		truck.simulate(step)
		if i % 60 == 59:
			# Flush moved shapes and the streamed tree contacts on long routes.
			await physics_frame
		peak = maxf(peak,truck.velocity.length())
		height_change = maxf(height_change,absf(previous-truck.position.y))
		if i==80:
			check(not truck.try_exit(1),"Moving driver cannot dismount")
		if i>10 and truck.landed:
			break
	truck.accept_input(1,Vector4(0,0,0,1))
	for i in ceili(2.0/step):
		truck.simulate(step)
		if truck.landed:
			break
	print("LINCE ",truck.boat_id," route=",next,"/",route.size()," end=",truck.position,
		" peak=",peak," step=",height_change," hp=",truck.health)
	check(next==route.size() and truck.position.distance_to(route.back())<2.5
		and peak>6 and peak<=truck.gearbox.top_speed+.001 and height_change<maxf(.08,peak*step*.2)
		and truck.landed and truck.health==truck.MAX_HEALTH,"Drive away from the apron over the graded approach")

func _ground_fleet(world: World, mgr: SurvivorBotManager) -> void:
	var driver := Walker.new()
	world.add_child(driver)
	world.player = driver
	driver.stats.set_process(false)
	await physics_frame
	var parking := []
	for i in 2:
		var truck: Truck = world.ground_vehicles["humvee_%d" % (i+1)]
		var bay := Site.parking(i)
		check(truck.position.distance_to(bay)<.05 and not truck.test_move(truck.global_transform,Vector3.FORWARD*3),
			"Truck rests at its own bay with a straight departure")
		driver.position = truck.to_global(Truck.DOORS[0])
		check(driver._nearby_rowboat()==truck,"The driver door can be selected")
		driver._interact()
		check(driver.rowing_boat==truck and world.occupied_vehicle(1)==truck and world.piloted_aircraft(1)==null
			and not truck.apply_hull_damage(100,1),"Board as driver, not as pilot or damage source")
		if truck.occupant != 1:
			continue
		var gate: Vector3 = Site.JUNCTIONS[i]
		await _drive_route(truck,[Vector3(bay.x,bay.y,bay.z-44),Vector3(gate.x,94,Site.ORIGIN.z-32),
			Vector3(gate.x,94,Site.ORIGIN.z-60),gate+Vector3(0,0,10)])
		parking.append(truck.position)
		truck.request_exit()
		check(driver.rowing_boat==null and truck.can_board_from(driver.position) and not driver.is_in_water,
			"Stop, leave and return to the Humvee on the slope")
	if parking.size()==2:
		var first: Truck = world.ground_vehicles.humvee_1
		var second: Truck = world.ground_vehicles.humvee_2
		first.apply_hull_damage(120,2)
		var status := mgr.get_full_web_status()
		check(status.ground_vehicles.size()==world.ground_vehicles.size() and status.ground_vehicles.humvee_1.health==480
			and status.ground_vehicles.jeep_1.kind=="jeep" and status.ground_vehicles.jeep_1.fuel==57
			and status.helicopters.size()==world.helicopters.size() and status.helicopters.cessna_1.kind=="cessna"
			and status.helicopters.apache_2.ammo==119,"Monitor tracks both fleets")
		check(status.boats.size()==world.east_boats.size()+1 and status.boats.has("lake")
			and status.boats.get("eastlarge",{}).get("kind")=="cruiser" and status.boats.get("eastsail",{}).get("kind")=="sail"
			and status.boats.get("eastfish",{}).get("kind")=="fishing"
			and status.boats.get("east6",{}).get("pos",[0,0,0])[2]==4696.0,"Monitor tracks the lake, coast and Salinas boats")
		var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
		first.position = Site.parking(0)
		second.position = Site.parking(1)
		SaveGameHooks.restore_boats(world,saved)
		check(first.position.distance_to(parking[0])<.08 and first.health==480
			and second.position.distance_to(parking[1])<.08 and second.health==600,"Independent Humvee saves on a slope")
		var depot := Site.parking(1)+Vector3.UP*.02
		second.restore_state({"pos":[depot.x,depot.y,depot.z]})
		driver.position = second.to_global(Truck.DOORS[1])
		driver._interact()
		second.accept_input(1,Vector4(1,0,0,0))
		for i in 600:
			second.simulate(STEP)
			if second.landed:
				break
		check(second.landed and second.health<600 and second.position.z>Site.ORIGIN.z-46
			and second.position.z<Site.ORIGIN.z-36,"The container stops a fast vehicle and damages the armour")
		check(second.service(1,"lights_on") and second.trunk_reaches(driver,1),"Use lights and trunk before the blast")
		second.apply_hull_damage(600,3)
		driver.position = second.to_global(Vector3(0,0,4.65))
		check(second.destroyed and driver.rowing_boat==null and not second.try_board(1) and not second.headlights
			and not second.trunk_reaches(driver),"A wreck releases occupants and disables lights and cargo access")
	world.player = null
	driver.free()

func _civilians(world: World) -> void:
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	await physics_frame
	for id: String in ["senda_1","vega_1","jeep_1"]:
		var vehicle: Truck = world.ground_vehicles[id]
		var at := vehicle.position
		vehicle.restore_state(JSON.parse_string(JSON.stringify(vehicle.save_state())))
		check(vehicle.position.distance_to(at)<.001,"First reload keeps all four wheels seated "+id)
		actor.position = vehicle.to_global(vehicle._exit_spots[0])
		actor._interact()
		check(actor.rowing_boat==vehicle and vehicle.at_depot(),"Drivable civilian access "+id)
		if actor.rowing_boat!=vehicle:
			continue
		var van := id=="senda_1"
		if id=="jeep_1":
			check(not world._player_aboard_weather_cover(),"The open Jeep has no weatherproof roof")
			var berth := {"boat_id":id,"seat":0,"return":[at.x,at.y,at.z]}
			check(vehicle.restore_rider(22,berth),"Willys front passenger")
			berth.seat = 1
			check(vehicle.restore_rider(23,berth),"Willys rear cushion")
			berth.seat = 2
			check(not vehicle.restore_rider(24,berth) and vehicle.try_exit(22) and vehicle.try_exit(23)
				and vehicle.crew_exit[22].distance_to(vehicle.crew_exit[23])>1,"Two separate exits, no additional rear occupant")
		check(vehicle.camper==van and vehicle.service(1,"fold")==van and not vehicle.service(1,"fold"),
			"Only a Senda starts with a deployed kit; folding it twice is harmless")
		check(not vehicle.service(1,"sleep") and vehicle.service(1,"convert")==van and not vehicle.service(1,"convert"),
			"Only a deployed Senda has a berth")
		if van:
			check(vehicle.service(1,"sleep") and vehicle.is_sleeping_aboard(1) and actor.is_sleeping
				and not vehicle.service(1,"fold") and not vehicle.trunk_reaches(actor,1)
				and world._player_aboard_weather_cover(),"Camper bed grants sheltered sleep and cannot fold under its occupant")
			vehicle.accept_input(1,Vector4(1,0,0,0))
			vehicle.simulate(.5)
			check(vehicle.position==at and not vehicle.service(2,"wake") and vehicle.service(1,"wake")
				and not actor.is_sleeping,"Sleeping driver stays parked until waking")
		vehicle.fuel = 0
		vehicle.accept_input(1,Vector4(1,0,0,0))
		vehicle.simulate(.25)
		check(vehicle.position==at and vehicle.rpm==0 and not vehicle.service(2,"fuel") and vehicle.service(1,"fuel")
			and vehicle.fuel==vehicle.fuel_capacity,"Only stopped driver refuels an empty tank")
		for i in 180:
			vehicle.simulate(STEP)
		var distance := vehicle.position.distance_to(at)
		print("LINCE ",id," distance=",distance," fuel=",vehicle.fuel," camper=",vehicle.camper)
		check(distance>5.0 and distance<10.0 and vehicle.gearbox.gear==2 and vehicle.health==vehicle.MAX_HEALTH
			and vehicle.fuel<vehicle.fuel_capacity and not vehicle.service(1,"fuel")
			and not vehicle.service(1,"fold") and not vehicle.service(1,"sleep") and not vehicle.trunk_reaches(actor,1)
			and not vehicle.try_exit(1),"Drive, consume fuel and block servicing in motion "+id)
		check(not vehicle.service(2,"lights_on") and vehicle.service(1,"lights_on") and not vehicle.service(1,"lights_on")
			and vehicle.headlights and vehicle._lamps==null,"Moving driver only, idempotent headlight switch "+id)
		vehicle.accept_input(1,Vector4(0,0,0,1))
		for i in 80:
			vehicle.simulate(STEP)
		var tank := vehicle.fuel
		var parcel := Item.create("Piedra","resource",.5,3) as Item
		parcel.wetness = .35
		vehicle.hold_from_dict({"items":[parcel.to_dict()]})
		check(vehicle.try_exit(1),"Civilian doors usable on arrival")
		var state: Dictionary = JSON.parse_string(JSON.stringify(vehicle.save_state()))
		vehicle.fuel = 0.0
		vehicle.camper = false
		vehicle.headlights = false
		vehicle.hold_from_dict({})
		vehicle.restore_state(state)
		check(vehicle.camper==van and absf(vehicle.fuel-tank)<.001 and vehicle.headlights and vehicle.hold_weight()==1.5
			and is_equal_approx(vehicle.hold_items[0].wetness,.35),"Keep camper, lights, fuel and wet cargo "+id)
		vehicle.restore_state({"pos":[at.x,at.y,at.z]})
		check(vehicle.camper==van and vehicle.fuel==vehicle.fuel_capacity and not vehicle.headlights
			and vehicle.hold_items.is_empty(),"Legacy parked state")
	world.player = null
	actor.free()
