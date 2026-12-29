extends "res://tools/debug/HelicopterBasesRegression.gd"
## No artificial axis inputs: the normal movement funnel chooses a vehicle,
## walks to it, drives both legs and releases the seat on the real survey.
const Base = Pass.Airbase
const Truck = preload("res://scripts/Humvee.gd")
const Cessna = preload("res://scripts/Cessna.gd")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var local := "--senda" in args and "--local" in args
	var world := await generate_world(World.new(),not local)
	check_ground_fleet(world)
	var mgr := LocalManager.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.set_process(false)
	for vehicle in world.helicopters.values()+world.ground_vehicles.values():
		vehicle.set_physics_process(false)
	world.day_cycle = DayNightCycle.new()
	world.add_child(world.day_cycle)
	world.day_cycle.set_process(false)
	world.day_cycle.time_of_day = 12
	if "--senda" in args:
		# The expected car is only checked *after* the first autonomous tick.
		# Leave the whole fleet, inventory, directives and POIs untouched.
		mgr.boat_travel.navigation.prepare(world)
		var village := "--village" in args
		var walker := _explorer(mgr,0,Vector3(-50,-.025,61) if village else Vector3(145,.075,812))
		var van := "senda_2" if village else "senda_1"
		await _trip(world,mgr,walker,world.ground_vehicles[van],Vector3.INF)
		if local:
			check(is_instance_valid(world.remote_players.get(walker.bot_id)) and world.ground_vehicles[van]._visual != null,
				"Single-player keeps its survivor and Senda models")
		else:
			check(world.remote_players.is_empty(),"Dedicated driver only needs the server proxy")
			check_presentation(world,"autonomous Senda")
		world.free()
		await process_frame
		print("BOT_SENDA_ERRORS=",failures)
		quit(int(failures>0))
		return
	var start := Base.ORIGIN+Vector3(57,0,19)
	var driver := _explorer(mgr,0,start)
	var pilot := _explorer(mgr,1,Base.ORIGIN+Vector3(-27,0,18))
	var truck: Truck = world.ground_vehicles.humvee_1
	var attack: H = world.helicopters.apache_1
	check(attack._max_speed > world.rescue_helicopter._max_speed and attack._passenger_seats.size()==1,
		"Apache faster than the transports, exactly two seats")
	for craft in [truck,attack]:
		var b := driver if craft.road_vehicle else pilot
		check(craft.set_camo(true) and not mgr.flight_travel._available(craft,b.bot_id)
			and not craft.reserve_for_bot(b.bot_id) and craft.set_camo(false),"Bots respect netting: "+craft.boat_id)
		var door: Vector3 = craft.to_global(craft._exit_spots[0])
		var before: Vector3 = b.proxy.position
		b.proxy.position = door
		check(craft.restore_rider(52,{"boat_id":craft.boat_id,"seat":0,"return":[door.x,door.y,door.z]})
			and not craft.reserve_for_bot(b.bot_id) and not craft.try_board(b.bot_id) and craft.try_exit(52),
			"No takeover of a parked vehicle with a passenger: "+craft.boat_id)
		b.proxy.position = before
	for car in world.ground_vehicles.values():
		check(mgr.flight_travel._available(car,901),"Bot can drive "+car.boat_id)
	if "--civilian" in args:
		_check_admission(mgr,driver,pilot,world.ground_vehicles.senda_2)
		await _civilian_trips(world, mgr, driver)
		check_presentation(world,"civilian trips")
		world.free()
		await process_frame
		print("BOT_ROAD_ERRORS=",failures)
		quit(int(failures>0))
		return
	if "--plane" in args:
		var plane: Cessna = world.vessel_by_id(Cessna.ID)
		var aviator := _explorer(mgr,2,South.TOWER+Vector3(7,0,11))
		check(not mgr.flight_travel.can_visit(mgr,aviator,Coast.CAY),"Fixed-wing aircraft cannot land at a helipad")
		await _trip(world,mgr,aviator,plane,South.hut(2))
		print("BOT_AIRSTRIP_ERRORS=",failures)
		quit(int(failures>0))
		return
	if "--air" not in OS.get_cmdline_user_args():
		await _trip(world,mgr,driver,truck,Pass.MOUTH+Vector3.BACK*6)
		if "--again" in OS.get_cmdline_user_args() and not failures:
			driver.erase("_flight_retry_until")
			await _trip(world,mgr,driver,world.ground_vehicles.humvee_1,Pass.MOUTH+Vector3.BACK*6)
	if "--road" not in OS.get_cmdline_user_args():
		await _trip(world,mgr,pilot,attack,Pass.SPINE[0])
	check_presentation(world,"motor trips")
	world.free()
	await process_frame
	print("BOT_MOTOR_ERRORS=",failures)
	quit(int(failures>0))

func _check_admission(mgr: SurvivorBotManager, b: Dictionary, other: Dictionary, van: Truck) -> void:
	var door := van._exit_point()
	b.proxy.global_position = door
	b.vstats.body_temperature = 36.6
	var goal := Vector3(39.6,29.46,750.8)
	var travel := mgr.flight_travel
	var chosen := func(): return travel._plan_drive(mgr,b,door,goal).get("aircraft_id","") == van.boat_id
	check(chosen.call() and van.reserved_by==0,"A trip to the clock tower favours the free village Senda without reserving it")
	check(travel._plan_drive(mgr,b,door,door+Vector3.RIGHT*40).is_empty(),"No car for a short walk")
	var previous: Vector3 = other.proxy.global_position
	other.proxy.global_position = door
	check(van.reserve_for_bot(other.bot_id) and not chosen.call(),"Skip another driver's reservation")
	van.release_reservation(other.bot_id)
	other.proxy.global_position = previous
	check(van.restore_rider(52,{"boat_id":van.boat_id,"seat":0,"return":[door.x,door.y,door.z]})
		and not chosen.call() and van.try_exit(52),"Do not take the Senda with a passenger inside")
	var tank := van.fuel
	van.fuel = .5
	check(not van.at_depot() and not chosen.call(),"Do not set off without fuel for the return")
	var cars := travel.expedition_cars(mgr,b,door)
	check(not cars.is_empty() and cars.front()==van and travel.drive_saving(mgr,b,cars,goal)>0 \
		and travel._plan_drive(mgr,b,door,goal).get("aircraft_id")=="vega_2",
		"A nearly empty Senda does not hide the next usable car")
	van.fuel = tank
	b.thirst = 45.0
	check(mgr._bot_can_expedition(b) and not chosen.call(),"A long drive also needs drinking water for the return")
	b.thirst = 100.0
	b.hunger = 42.0
	check(not chosen.call(),"Food before an expedition")
	b.hunger = 100.0
	b.vstats.sleep = 20.0
	check(not chosen.call(),"Rest before an expedition")
	b.vstats.sleep = 100.0
	check(chosen.call(),"Restocking and resting make the route available again")

func _civilian_trips(world: World, mgr: SurvivorBotManager, b: Dictionary) -> void:
	check(world.fuel_sites.size()==9 and world.helicopters.values().all(func(aircraft): return aircraft.at_depot()),
		"Nine road stations; aircraft still have service at every home stand")
	for pad: Vector3 in world.aviation_sites.values():
		check(not South.Fuel.nearby(world,pad,true),"No invisible road pump at "+str(pad))
	for key in world.fuel_sites:
		check(world.has_node("Fuel_"+key),"Road service has a physical pump: "+key)
	var goals := {
		"senda_1":Vector3(9,0,455),"senda_2":Vector3(9,0,-188),
		"senda_3":South.Roads.AIRPORT[-3],"senda_4":South.Roads.RING[13],
		"jeep_1":South.Roads.STOPS[0],"jeep_2":Vector3(9,0,425),
		"jeep_3":South.Roads.EAST[14],"jeep_4":South.Roads.CAUSEWAY[3],
		"vega_1":world.west_terrain.road_at(-1536),"vega_2":Vector3(-22,0,180),
		"vega_3":world.west_terrain.road_at(-3312),"vega_4":South.Roads.EAST[6],"vega_5":South.Roads.WEST[13]
	}
	for id in world.ground_vehicles:
		var car: Truck = world.ground_vehicles[id]
		if car.armed:
			continue
		var bay := car.global_position
		var exit := car._exit_point()
		if West.contains(bay) or South.Roads.in_corridor(bay):
			check(car._support(car.global_transform,true).origin.distance_to(bay)<.01,"Dry, level turnout: "+id)
		if not car.at_depot():
			var reachable := false
			for pump: Vector3 in world.fuel_sites.values():
				var route := mgr.flight_travel._road.plan(car,bay,pump)
				if not route.is_empty() and route.road[-1].distance_to(Vector2(pump.x,pump.z)) <= South.Fuel.RADIUS:
					reachable = true
					break
			check(reachable,"Fuel in range via the road graph from "+id)
		if South.Roads.in_corridor(bay):
			# The nose can overhang a curved lane even with all four tyres off it.
			for x in [-1,1]:
				for z in [-1,1]:
					var corner := car.to_global(Vector3(x*car._half_size.x,0,z*car._half_size.y)*car.UNIT)
					check(South.Roads.shoulder(corner)>.2,"Park clear of the road: "+id)
		var goal: Vector3 = goals[id]
		var trip := mgr.flight_travel._road.plan(car,bay,goal)
		check(not trip.is_empty() and exit.is_finite(),"Reach the road from bay "+id)
		if trip.is_empty() or not exit.is_finite():
			continue
		b.proxy.global_position = exit
		check(car.reserve_for_bot(b.bot_id) and car.try_board(b.bot_id),"Board at "+id)
		# Check repeated parking against the original kerb, not the last stop.
		for leg in (4 if id=="jeep_2" else 2):
			if leg==2:
				trip = mgr.flight_travel._road.plan(car,car.position,goal)
				check(not trip.is_empty(),"Leave the same bay a second time")
				if trip.is_empty():
					break
			trip.returning = leg%2==1
			check(mgr.flight_travel.Road.begin(car,trip),"Begin road trip "+id)
			var wet := false
			var backed := 0.0
			for i in ceili(trip.cost/DT):
				mgr.flight_travel.Road.drive(car,trip,DT)
				car._physics_process(DT)
				backed += maxf(0,car.velocity.dot(car.global_basis.z))*DT
				wet = wet or car._wading
				if trip.stage=="park" or trip.stopped>=6:
					break
				if i%50==0:
					await physics_frame
			check(trip.stage=="park" and car.landed and car.health==car.MAX_HEALTH,
				"Complete leg %d without obstruction or damage: %s at %s" % [leg,id,car.position])
			check(backed < 30.0,"Reverse only to manoeuvre: %s leg %d (%.1f m)" % [id,leg,backed])
			if id=="senda_2":
				check(wet,"Cross the village ford on leg %d" % leg)
		check(car.position.distance_to(bay)<3 and car.try_exit(b.bot_id) and not car.reserved_by,
			"Return to the same bay and release it: "+id)

func _trip(world: World, mgr: SurvivorBotManager, b: Dictionary, craft: H, goal: Vector3) -> void:
	var pad := craft.position
	var id := craft.boat_id
	var driving := craft.road_vehicle
	var facing_garage := driving and craft.global_basis.z.z < 0
	var autonomous := not goal.is_finite()
	b.vstats.body_temperature = 36.6
	if autonomous:
		mgr.tick(DT)
		check(b._act=="board_senda" and craft.reserved_by==0,"Walk to the Senda before claiming the seat")
		goal = b.get("_flight_journey",{}).get("destination",Vector3.INF)
		var decision: Dictionary = mgr.get_bot_debug_snapshot(b.bot_id).road_decision
		check(decision.get("vehicle_id")==id and decision.reason=="selected" and decision.drive_s<decision.foot_s
			and decision.fuel>=decision.fuel_needed,"Road decision includes actual driver choice, time and return fuel")
		print("ROAD_DECISION ",JSON.stringify(decision))
	else:
		b._act = "explore"
		b.explore_target = goal
		mgr._move_bot_towards(b,goal,3.5,DT,"walk")
	var trip: Dictionary = b.get("_flight_journey",{})
	check(trip.get("aircraft_id")==id,"Selected %s for %s (%s)"%[id,goal,trip.get("aircraft_id","none")])
	if trip.get("aircraft_id")!=id:
		return
	var restarted := false
	var visited := false
	var detour := id == "apache_1" and "--detour" in OS.get_cmdline_user_args()
	var nearest := INF
	var stage := ""
	var peak := 0.0
	var backed := 0.0
	for i in 13500:
		if driving and "--trace" in OS.get_cmdline_user_args() and trip.get("stage") == "drive" \
				and (i % 20 == 0 or is_equal_approx(trip.stopped,.5)):
			var hit := KinematicCollision3D.new()
			var motion := craft.global_basis.z*(1.2+craft.velocity.length_squared()/22.0)*(-1 if not trip.reverse else 1)
			var blocked := craft.test_move(craft.global_transform,motion,hit)
			print("STEER ",i," ",craft.position," next=",trip.next," yaw=",craft.rotation_degrees.y,
				" ctrl=",craft._controls," stop=",trip.stopped," hit=",hit.get_collider().get_path() if blocked else null,
				" origin=",hit.get_collider().global_position if blocked else null," shape=",hit.get_collider_shape() if blocked else null,
				" at=",hit.get_position() if blocked else null," support=",craft._support(Transform3D(craft.basis,craft.position+motion*.01)) != Transform3D())
		if autonomous:
			if i%200==0:
				mgr._ai_next_at.clear()
			mgr.tick(DT)
		else:
			mgr._tick_bot(b,DT)
		craft._physics_process(DT)
		peak = maxf(peak,craft.velocity.length())
		if driving:
			backed += maxf(0,craft.velocity.dot(craft.global_basis.z))*DT
		if i % 12 == 0:
			await physics_frame
		if not b.has("_flight_journey"):
			break
		trip = b._flight_journey
		if stage != trip.stage or i%600==0:
			print("MOTOR ",id," t=",i*DT," stage=",trip.stage," at=",craft.position," bot=",b.pos," next=",trip.get("next",-1)," speed=",craft.velocity.length())
			stage = trip.stage
		var restart := craft.position.distance_to(pad)>65
		if autonomous:
			restart = trip.get("turn",{}).get("arc")==2 and not craft.landed
		if not restarted and stage in ["drive","cruise"] and restart:
			var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
			var parking := craft._parked.origin
			var script := craft.get_script() as Script
			var van := craft.vehicle_kind == "van"
			craft.free()
			b.erase("_flight_journey")
			if driving:
				world._register_vehicle(script.new(true) if van else script.new(),world.ground_vehicles,id,pad,0)
			elif id == Cessna.ID:
				world._register_vehicle(Cessna.new(),world.helicopters,id,pad,PI*.5)
			else:
				world._spawn_helicopter(id,Base.pad(0),0)
			craft = world.vessel_by_id(id)
			craft.set_physics_process(false)
			SaveGameHooks.restore_boats(world,saved)
			mgr.flight_travel.restore_pending(mgr)
			check(craft.occupant==b.bot_id and craft.reserved_by==b.bot_id and craft.position.distance_to(parking)<.12
				and b.get("_flight_journey",{}).get("destination")==trip.destination,"JSON restart retains pilot and route: "+id)
			if autonomous:
				var resumed: Dictionary = b.get("_flight_journey",{})
				check(resumed.get("turn",{}).get("arc")==2 and resumed.next==trip.next and resumed.road==trip.road
					and resumed.reverse==trip.reverse and resumed.returning==trip.returning,"Resume the interrupted parking turn")
			restarted = true
			if craft.occupant != b.bot_id:
				break
		if stage == "ashore" and not visited:
			visited = true
			if autonomous:
				check(b._act=="drive_senda","Monitor identifies the Senda driver")
			check(craft.landed and not craft.occupant and not craft.reserved_by and craft.position.distance_to(goal)<75,
				"Safe arrival near the requested site: "+id)
		if stage == "ashore":
			nearest = minf(nearest,b.proxy.position.distance_to(goal))
			if detour and nearest < 4:
				# The visit and the departure pad both belong to mainland island 0.
				# There is enough water to fly home, but not to visit Horizonte.
				var onward: Vector3 = Coast.Supplies.OUTER[-1]
				var cost := mgr.flight_travel._outbound_cost(b,craft.position,onward)
				check(mgr.flight_travel._unsafe_reason(mgr,b,false,cost)=="body_water_low",
					"An optional onward flight would exhaust the pilot's water")
				mgr._move_bot_towards(b,onward,3.5,DT,"walk")
				var back: Dictionary = b.get("_flight_journey",{})
				check(back.get("returning",false) and back.get("aircraft_id")==id and back.get("home_pad")==pad,
					"Refusing a second island preserves the aircraft and the return flight")
				detour = false
			if "--trace" in OS.get_cmdline_user_args() and i%40 == 0:
				print("VISIT ",b.proxy.position," ",b._act," target=",b.explore_target," path=",b.path.slice(0,2))
	check(nearest < 4,"Reached the actual POI on foot: %s (%.1f m)"%[id,nearest])
	if driving:
		check(backed>4 and backed<(70 if facing_garage else 22),"Only reverse in the parking areas (%.1f m)"%backed)
	if autonomous:
		check(b._act=="drive_senda_return","Correct vehicle on the return leg")
	print("MOTOR end ", id," peak=",peak," at=",craft.position," health=",craft.health," fuel=",craft.fuel," rejected=",b.get("_flight_last_rejection",{}))
	check(visited and restarted and not b.has("_flight_journey") and craft.position.distance_to(pad)<3.0
		and craft.landed and craft.occupant==0 and craft.reserved_by==0 and craft.health==H.MAX_HEALTH
		and craft.fuel<craft.fuel_capacity and peak>(6 if driving else 24),"Autonomous round trip, released undamaged: "+id)
