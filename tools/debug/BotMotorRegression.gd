extends "res://tools/debug/HelicopterBasesRegression.gd"
## No artificial axis inputs: the normal movement funnel chooses a vehicle,
## walks to it, drives both legs and releases the seat on the real survey.
const Base = Pass.Airbase
const Truck = preload("res://scripts/Humvee.gd")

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
	for id in ["senda_1","vega_1","jeep_1"]:
		check(not mgr.flight_travel._available(world.ground_vehicles[id],901),"Civilian transport stays with players: "+id)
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
				" ctrl=",craft._controls," stop=",trip.stopped," hit=",hit.get_collider() if blocked else null,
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
			craft.free()
			b.erase("_flight_journey")
			if driving:
				world._register_vehicle(Truck.new(),world.ground_vehicles,id,Base.parking(0),0)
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
			if "--trace" in OS.get_cmdline_user_args() and i%40 == 0:
				print("VISIT ",b.proxy.position," ",b._act," target=",b.explore_target," path=",b.path.slice(0,2))
	check(nearest < 4,"Reached the actual POI on foot: %s (%.1f m)"%[id,nearest])
	if driving:
		check(backed>4 and backed<(70 if facing_garage else 22),"Only reverse in the parking areas (%.1f m)"%backed)
	print("MOTOR end ", id," peak=",peak," at=",craft.position," health=",craft.health," fuel=",craft.fuel," rejected=",b.get("_flight_last_rejection",{}))
	check(visited and restarted and not b.has("_flight_journey") and craft.position.distance_to(pad)<3.0
		and craft.landed and craft.occupant==0 and craft.reserved_by==0 and craft.health==H.MAX_HEALTH
		and craft.fuel<craft.fuel_capacity and peak>(6 if driving else 24),"Autonomous round trip, released undamaged: "+id)
