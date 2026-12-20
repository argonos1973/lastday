extends "res://tools/debug/ServerWorldRegression.gd"
## The real terrain, compound walls, trees, city streets and navigation grids.
## No live connection, disk saves, bot memory or external services.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Flights = preload("res://tools/debug/BotFlightRegression.gd")
const H = preload("res://scripts/RescueHelicopter.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const DT := .05

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	super.check(ok, label)

func run() -> void:
	var world := await generate_world()
	var mgr := Flights.TestManager.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.set_process(false)
	var cay = world.rescue_helicopter
	var summit = world.vessel_by_id(H.SUMMIT_ID)
	var city = world.vessel_by_id(H.CITY_ID)
	check(cay != null and summit != null and city != null and world.helicopters.size() == 3
		and world.vessel_by_id("unknown_helicopter") == null, "Three registered aircraft, no fallback for unknown IDs")
	if failures == 0:
		check(cay.name == "RescueHelicopter" and cay.position.distance_to(Coast.Military.HELIPAD) < .03,
			"Cayo retains its original spawn and RPC path")
		for heli in world.helicopters.values():
			heli.set_physics_process(false)
			check(not heli.is_in_group("east_coast") and heli._pad_valid(heli.position, heli.rotation.y)
				and not heli.test_move(heli.global_transform, Vector3.UP * 72.0),
				"%s: dry pad, doors, tail and vertical rotor clearance" % heli.name)
		var actor := Fixtures.TestPlayer.new()
		world.add_child(actor)
		world.player = actor
		actor._create_body()
		await physics_frame
		var peak := Transform3D(Basis(Vector3.UP, deg_to_rad(HighMountainZone.BASE_YAW_DEG)), HighMountainZone.BASE_ORIGIN)
		var town := Transform3D(Basis(Vector3.UP, deg_to_rad(world.CITY_TENT_YAW)), world._city_tent_pos)
		var peak_gate := peak * Vector3(0, .02, 25)
		var city_gate := town * Vector3(-5.8, .12, 17)
		_walk_and_fly(world, actor, summit, [peak_gate, peak * Vector3(0, .02, 1), peak * Vector3(-8.8, .02, -4.3)])
		_walk_and_fly(world, actor, city, [city_gate, town * Vector3(-5.8, .12, 8.7), town * Vector3(-22, .12, 8.7)])
		world.player = null
		actor.free()
		_bot_flights(world, mgr, [peak_gate, city_gate])
		_legacy_and_wreck(world)
	world.free()
	await process_frame
	print("HELICOPTER_BASE_ERRORS=", failures)
	quit(int(failures > 0))

func _walk_and_fly(world: World, actor: Fixtures.TestPlayer, heli: H, path: Array) -> void:
	var pad := heli.global_position
	var label := str(heli.name) + ": "
	path.append(heli.to_global(H.EXIT_DOORS[1]))
	actor.global_position = path[0]
	var clear := true
	for point: Vector3 in path.slice(1):
		if actor.move_and_collide(point - actor.global_position) != null:
			clear = false
			break
	check(clear and actor._nearby_rowboat() == heli, label + "player capsule reaches the door from outside the gate")
	actor._interact()
	check(actor.rowing_boat == heli and world.piloted_aircraft(1) == heli and actor._flight_view != null,
		label + "on-foot interaction selects this cockpit")
	if heli.occupant != 1:
		return
	heli.accept_input(1, Vector4(0, 0, 0, 1))
	for i in 120:
		heli.simulate(DT)
	check(not heli.landed and heli.position.y > pad.y + 25.0 and not heli.try_exit(1), label + "unobstructed takeoff")
	heli.accept_input(1, Vector4(0, 0, 0, -1))
	for i in 300:
		heli.simulate(DT)
		if heli.landed:
			break
	heli.request_exit()
	check(heli.landed and heli.position.distance_to(pad) < .05 and actor.rowing_boat == null
		and heli.can_board_from(actor.position), label + "landing and safe walk-off at the original pad")

func _bot_flights(world: World, mgr: SurvivorBotManager, starts: Array) -> void:
	var ids := [H.SUMMIT_ID, H.CITY_ID]
	var targets := [Coast.NORTH_ISLAND, Coast.SALT_ISLAND]
	var pads := {}
	for i in ids.size():
		var heli: H = world.helicopters[ids[i]]
		pads[heli.boat_id] = heli.global_transform
		mgr._spawn_bot(mgr.BOT_CONFIGS[i])
		var b: Dictionary = mgr.bots[901 + i]
		b.proxy.global_position = starts[i]
		b.pos = starts[i]
		b.thirst = 100.0
		b.hunger = 100.0
		b.vstats.thirst = 100.0
		b.vstats.hunger = 100.0
		b.vstats.sleep = 100.0
		mgr._move_bot_towards(b, targets[i], 3.5, DT, "walk")
		check(b.get("_flight_journey", {}).get("aircraft_id") == heli.boat_id,
			"Bot %d plans with the aircraft at its own base" % b.bot_id)
		for tick in 1200:
			mgr.flight_travel.tick(mgr, b, DT)
			heli._physics_process(DT)
			if heli.position.y > starts[i].y + 10:
				break
		check(heli.occupant == b.bot_id and heli.reserved_by == b.bot_id and not heli.landed,
			"Bot %d walks from the gate, reserves and takes off (%s)" % [b.bot_id, b.proxy.position])
	if failures:
		return
	var status := mgr.get_full_web_status()
	check(status.helicopters.size() == 3 and not status.helicopter.occupied
		and status.helicopters[H.SUMMIT_ID].occupied and status.helicopters[H.CITY_ID].occupied,
		"The monitor distinguishes simultaneous flights from the stationary Cayo aircraft")
	world.helicopters[H.CITY_ID].apply_hull_damage(100, 2)
	var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
	for i in ids.size():
		var id: String = ids[i]
		world.helicopters[id].free()
		mgr.bots[901 + i].erase("_flight_journey")
		world._spawn_helicopter(id, Vector3.ZERO, 0)
		world.helicopters[id].set_physics_process(false)
	SaveGameHooks.restore_boats(world, saved)
	mgr.flight_travel.restore_pending(mgr)
	for i in ids.size():
		var heli: H = world.helicopters[ids[i]]
		var b: Dictionary = mgr.bots[901 + i]
		check(heli.global_transform.is_equal_approx(pads[heli.boat_id]) and heli.occupant == b.bot_id
			and heli.reserved_by == b.bot_id and heli.health == H.MAX_HEALTH - i * 100
			and b.get("_flight_journey", {}).get("destination") == targets[i],
			"%s restores only its own parking, damage, pilot and destination" % heli.name)
		_finish_leg(mgr, b, heli)
		check(heli.landed and heli.occupant == 0 and heli.position.distance_to(targets[i]) < 92.0
			and b.get("_flight_journey", {}).get("stage") == "ashore",
			"%s completes the crossing after a restart: %s" % [heli.name, heli.position])
		if not b.has("_flight_journey"):
			continue
		mgr._move_bot_towards(b, starts[i], 3.5, DT, "walk")
		_finish_leg(mgr, b, heli)
		check(heli.landed and heli.occupant == 0 and heli.reserved_by == 0 and not b.has("_flight_journey")
			and heli.position.distance_to(pads[heli.boat_id].origin) < 3.0,
			"%s returns to its own original pad: %s" % [heli.name, heli.position])
	check(world.rescue_helicopter.health == H.MAX_HEALTH and world.rescue_helicopter.occupant == 0,
		"Neither automated flight used or damaged the Cayo aircraft")

func _finish_leg(mgr: SurvivorBotManager, b: Dictionary, heli: H) -> void:
	for tick in 5000:
		mgr.flight_travel.tick(mgr, b, DT)
		heli._physics_process(DT)
		if not b.has("_flight_journey") or b._flight_journey.stage == "ashore":
			break

func _legacy_and_wreck(world: World) -> void:
	var summit: H = world.helicopters[H.SUMMIT_ID]
	var city: H = world.helicopters[H.CITY_ID]
	var summit_pos := summit.position
	var city_pos := city.position
	var legacy := {"rescue_helicopter": {"pos": [470, .12, 655], "yaw": .4, "health": 380.0}}
	SaveGameHooks.restore_boats(world, legacy)
	check(world.rescue_helicopter.health == 380.0 and world.rescue_helicopter.position == Vector3(470, .12, 655)
		and summit.position == summit_pos and city.position == city_pos,
		"A pre-fleet save restores only the Cayo aircraft")
	city.position += Vector3(4, 0, 0)
	city.apply_hull_damage(H.MAX_HEALTH, 42)
	var crash := city.position
	var saved: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
	city.free()
	world._spawn_helicopter(H.CITY_ID, world._city_helipad_position(), world.CITY_HELIPAD_YAW)
	SaveGameHooks.restore_boats(world, saved)
	city = world.helicopters[H.CITY_ID]
	check(city.destroyed and city.position.is_equal_approx(crash) and not summit.destroyed
		and summit.position.is_equal_approx(summit_pos) and world.rescue_helicopter.health == 380.0,
		"Only the city wreck stays destroyed at its crash location")
