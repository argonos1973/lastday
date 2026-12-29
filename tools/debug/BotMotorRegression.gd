extends "res://tools/debug/HelicopterBasesRegression.gd"
## No artificial axis inputs: the normal movement funnel chooses a vehicle,
## walks to it, drives both legs and releases the seat on the real survey.
const Base = Pass.Airbase
const Truck = preload("res://scripts/Humvee.gd")
const Cessna = preload("res://scripts/Cessna.gd")

func run() -> void:
	var world := await generate_world()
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
	var args := OS.get_cmdline_user_args()
	if "--civilian" in args:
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

func _civilian_trips(world: World, mgr: SurvivorBotManager, b: Dictionary) -> void:
	var goals := {
		"senda_1":Vector3(9,0,455),"vega_1":world.west_terrain.road_at(-1536),
		"jeep_1":South.Roads.STOPS[0],"vega_2":Vector3(-22,0,180),"senda_2":Vector3(9,0,-188)
	}
	for id in world.ground_vehicles:
		var car: Truck = world.ground_vehicles[id]
		if car.armed:
			continue
		var bay := car.global_position
		var exit := car._exit_point()
		var goal: Vector3 = goals.get(id,Vector3(9,0,425) if bay.z<736 else Vector3(65,0,1029))
		var trip := mgr.flight_travel._road.plan(car,bay,goal)
		check(not trip.is_empty() and exit.is_finite(),"Reach the road from bay "+id)
		if trip.is_empty() or not exit.is_finite():
			continue
		b.proxy.global_position = exit
		check(car.reserve_for_bot(b.bot_id) and car.try_board(b.bot_id),"Board at "+id)
		for leg in 2:
			trip.returning = leg==1
			check(mgr.flight_travel.Road.begin(car,trip),"Begin road trip "+id)
			var wet := false
			for i in ceili(trip.cost/DT):
				mgr.flight_travel.Road.drive(car,trip,DT)
				car._physics_process(DT)
				wet = wet or car._wading
				if trip.stage=="park" or trip.stopped>=6:
					break
				if i%50==0:
					await physics_frame
			check(trip.stage=="park" and car.landed and car.health==car.MAX_HEALTH,
				"Complete leg %d without obstruction or damage: %s at %s" % [leg,id,car.position])
			if id=="senda_2":
				check(wet,"Cross the village ford on leg %d" % leg)
		check(car.position.distance_to(bay)<3 and car.try_exit(b.bot_id) and not car.reserved_by,
			"Return to the same bay and release it: "+id)

func _trip(world: World, mgr: SurvivorBotManager, b: Dictionary, craft: H, goal: Vector3) -> void:
	var pad := craft.position
	var id := craft.boat_id
	var driving := craft.road_vehicle
	var facing_garage := driving and craft.global_basis.z.z < 0
	b._act = "explore"
	b.explore_target = goal
	b.vstats.body_temperature = 36.6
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
		if not restarted and stage in ["drive","cruise"] and craft.position.distance_to(pad)>65:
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
				and b.get("_flight_journey",{}).get("destination")==goal,"JSON restart retains pilot and route: "+id)
			restarted = true
			if craft.occupant != b.bot_id:
				break
		if stage == "ashore" and not visited:
			visited = true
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
	print("MOTOR end ", id," peak=",peak," at=",craft.position," health=",craft.health," fuel=",craft.fuel," rejected=",b.get("_flight_last_rejection",{}))
	check(visited and restarted and not b.has("_flight_journey") and craft.position.distance_to(pad)<3.0
		and craft.landed and craft.occupant==0 and craft.reserved_by==0 and craft.health==H.MAX_HEALTH
		and craft.fuel<craft.fuel_capacity and peak>(6 if driving else 24),"Autonomous round trip, released undamaged: "+id)
