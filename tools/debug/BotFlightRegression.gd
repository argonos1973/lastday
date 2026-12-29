extends SceneTree

const CoastTest = preload("res://tools/debug/EastCoastRegression.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const Manager = preload("res://scripts/SurvivorBotManager.gd")
const BotTests = preload("res://tools/debug/SurvivorBotsAndCombatRegression.gd")
const H = preload("res://scripts/RescueHelicopter.gd")

class TestManager extends Manager:
	var night := false
	func _ai_memory_enabled() -> bool: return false
	func _is_world_night() -> bool: return night
	func _is_pre_night() -> bool: return false
	func _random_bot_spawn(_cfg: Dictionary, _avoid: Vector3 = Vector3.INF) -> Vector3:
		return Vector3(495, .4, 690)

var failures := 0
var touchdown_save := {}

func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ", message)
	failures += int(not ok)

func _initialize() -> void:
	call_deferred("run")

# Exercise the normal survival and transport decisions, not just the autopilot.
func fly_route(mgr, b: Dictionary, goal: Vector3, heli, stop_stage := "ashore", seconds := 500.0) -> bool:
	var elapsed := 0.0
	var last_stage := ""
	var thirst_before := float(b.thirst)
	var crossed_sea := false
	while elapsed < seconds:
		if b.has("_flight_journey"):
			mgr._tick_bot(b, .05)
		else:
			mgr._move_bot_towards(b, goal, 3.5, .05, "walk")
		heli._physics_process(.05)
		b["pos"] = b.proxy.global_position
		if not crossed_sea and not heli.landed and mgr.world.get_sea_walk_depth_at(b.pos) > 1.0:
			crossed_sea = true
			check(not mgr._bot_stranded_at_sea(b) and b.vstats.wetness == 0.0,
				"The pilot stays dry over deep water and needs no swimming rescue")
			check(mgr._bot_is_sheltered(b, b.pos), "The bot pilot has cabin cover over open sea")
		elapsed += .05
		var stage: String = str(b.get("_flight_journey", {}).get("stage", "done"))
		# _land requests a save one AI tick before the pilot steps out.
		if stage == "descend" and heli.landed and touchdown_save.is_empty():
			touchdown_save = JSON.parse_string(JSON.stringify(heli.save_state()))
		if stage != last_stage:
			print("FLIGHT t=%.1f stage=%s bot=%s heli=%s hvel=%.1f alt=%.1f" %
				[elapsed, stage, b.proxy.global_position, heli.global_position,
				Vector2(heli.velocity.x, heli.velocity.z).length(), heli.global_position.y])
			last_stage = stage
		if stage == stop_stage:
			check(crossed_sea and float(b.thirst) < thirst_before, "Survival needs continue during the crossing")
			print("REACHED ", stop_stage, " seconds=", elapsed)
			return true
		if int(elapsed * 20) % 200 == 0:
			await physics_frame
	return false

func run() -> void:
	var world := CoastTest.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = BotTests.FakeNet.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = true
	world.add_child(world.net)
	world.river_segments_data = [{"center": Vector3(250, .085, -307), "size": Vector2(150, 90), "yaw": 0.0}]
	world.create_mainland_ground()
	Coast.create(world, true)
	world._create_house_loot()
	for vessel in world.east_boats.values():
		vessel.set_physics_process(false)
		vessel.set_process(false)
	var heli := H.new()
	heli.name = "RescueHelicopter"
	heli.position = Coast.Military.HELIPAD + Vector3.UP * .02
	heli.rotation.y = Coast.Military.HELIPAD_YAW
	world.rescue_helicopter = heli
	world.add_child(heli)
	heli.set_physics_process(false)
	heli.set_process(false)
	await physics_frame
	await physics_frame
	var mgr := TestManager.new()
	world.survivor_bot_mgr = mgr
	world.add_child(mgr)
	mgr.world = world
	mgr.boat_travel.navigation.prepare(world)
	mgr._spawn_bot(mgr.BOT_CONFIGS[0])
	var b: Dictionary = mgr.bots[901]
	world.bot_nav = world._new_nav_pathfinding()
	world.bot_nav.build([], [])
	b["hunger"] = 100.0
	b["thirst"] = 100.0
	b["health"] = 100.0
	b.vstats.thirst = 100.0
	b.vstats.hunger = 100.0
	b.vstats.sleep = 100.0
	b.proxy.set_meta("saved_inventory", [])

	# The survivor is already on the cay, close to the pad but on foot.
	var start := Coast.Military.HELIPAD + Vector3(-38, 0, 18)
	start.y = mgr._ground_y(start.x, start.z)
	b.proxy.global_position = start
	b["pos"] = start
	var goal := Vector3(470, 0, 660)
	goal.y = mgr._ground_y(goal.x, goal.z)

	# Exercise the actual planners with no boat on the survivor's shore.
	check(mgr.flight_travel.can_visit(mgr, b, goal), "a bot beside the pad can plan the flight")
	check(not mgr.flight_travel.travel(mgr, b, start, .05) and not b.has("_flight_journey"),
		"same-island goals never engage the aircraft")
	mgr._poi_cache = [{"pos": goal, "kind": "military"}]
	mgr._poi_cache_built = true
	check(mgr._ai_pick_poi(b, ["military"], [], false).get("pos") == goal,
		"Exploration can select a mainland destination reachable only by air")
	b._mem["known_locations"] = {"mainland": {"kind": "military", "pos": [goal.x, goal.y, goal.z]}}
	var raid := {"action": "scavenge", "target": "military"}
	check(Manager.GoalValidator.bind_gear_target(mgr, b, raid) and raid._dest_pos == goal,
		"Equipment missions can reach the same destination by air")
	check(mgr._cross_sea_goal_viable(b, goal), "A flight off the cay is a viable crossing")
	mgr._move_bot_towards(b, goal, 3.5, .05, "walk")
	mgr.night = true
	mgr.flight_travel.tick(mgr, b, .05)
	check(not b.has("_flight_journey"), "Night before boarding cancels a departure from the cay too")
	mgr.night = false
	b.erase("_flight_retry_until")
	mgr._move_bot_towards(b, goal, 3.5, .05, "walk")
	check(b.has("_flight_journey"), "cross-sea goal starts the flight journey")
	var arrived := await fly_route(mgr, b, goal, heli, "ashore", 500.0)
	check(arrived, "the survivor flies off the cay and lands on the mainland")
	check(heli.occupant == 0 and heli.reserved_by == 0, "aircraft released after the landing")
	if arrived:
		check(heli.landed and heli.global_position.distance_to(goal) < 90.0,
			"the pad is near the goal: " + str(heli.global_position))
		var visitor: Dictionary = JSON.parse_string(JSON.stringify(heli.save_state()))
		var on_foot: Vector3 = b.proxy.global_position
		# Rebuilding a fleet can leave a freed node in the registry for a tick.
		heli.free()
		check(not mgr.flight_travel.tick(mgr,b,.05) and not b.has("_flight_journey")
			and b.pos.is_equal_approx(on_foot), "A missing aircraft ends the visit without moving the survivor")
		world._spawn_helicopter(H.BOAT_ID,Coast.Military.HELIPAD,Coast.Military.HELIPAD_YAW)
		heli = world.rescue_helicopter as H
		heli.set_physics_process(false)
		heli.set_process(false)
		b.erase("_flight_retry_until")
		b.proxy.global_position = start
		heli.restore_state(visitor)
		mgr.flight_travel.restore_pending(mgr)
		check(b.get("_flight_journey", {}).get("stage") == "ashore" and b.proxy.global_position.is_equal_approx(on_foot)
			and heli.occupant == 0 and heli.reserved_by == 0, "A restart ashore preserves the trip without locking the empty cabin")
	# An explicit return to the island is a return, not a second outward visit.
	if b.has("_flight_journey"):
		var home_goal: Vector3 = b["_flight_journey"].home
		mgr._move_bot_towards(b, home_goal, 3.5, .05, "walk")
		check(b.get("_flight_journey", {}).get("returning", false), "Home is the departure island, not always the mainland")
		var cruise_back := await fly_route(mgr, b, home_goal, heli, "done", 500.0)
		check(cruise_back and not b.has("_flight_journey") and heli.occupant == 0 and heli.reserved_by == 0,
			"the round trip completes and the journey closes")
		check(heli.global_position.distance_to(Coast.Military.HELIPAD) < 45.0,
			"the aircraft rests near its original pad: " + str(heli.global_position))
	# Persistence: a mid-journey save restores the reservation and the plan.
	# The restart path restores the parked aircraft before any survivor takes
	# a seat, then the survivor reclaims its berth from the serialized journey.
	b.vstats.body_temperature = 35.9
	check(not mgr.flight_travel.can_visit(mgr, b, goal) and not mgr.flight_travel.travel(mgr, b, goal, .05)
		and not b.has("_flight_journey"), "A cold pilot cannot plan or start another outbound flight")
	b.vstats.body_temperature = 36.6
	mgr.flight_travel.travel(mgr, b, goal, .05)
	for step in 1600:
		mgr.flight_travel.tick(mgr, b, .05)
		heli._physics_process(.05)
		if b.get("_flight_journey", {}).get("stage") == "descend":
			break
	check(heli.occupant == 901 and not heli.landed and b.get("_flight_journey", {}).get("stage") == "descend",
		"The survivor reaches final approach for the midair save")
	if b.has("_flight_journey") and heli.occupant == 901:
		var saved: Dictionary = heli.save_state()
		check(saved.has("bot_journey") and str(saved.bot_journey) != "", "the aircraft save carries the flight journey")
		var snapshot: Dictionary = JSON.parse_string(JSON.stringify(saved))
		heli.apply_hull_damage(H.MAX_HEALTH, 2)
		check(mgr.flight_travel.tick(mgr, b, .05) and heli.occupant == 901,
			"A pilot cannot resume walking while the wreck is falling")
		for step in 200:
			heli._physics_process(.05)
			mgr.flight_travel.tick(mgr, b, .05)
			if heli.landed:
				break
		check(heli.landed and heli.occupant == 0 and heli.reserved_by == 0 and not b.has("_flight_journey")
			and b.pos.is_equal_approx(b.proxy.global_position), "The crash releases the bot at the actual exit")
		# Server restart: the aircraft comes back parked and empty, the
		# survivor body returns with it, and only then the journey resumes.
		heli.free()
		heli = H.new()
		world.rescue_helicopter = heli
		world.add_child(heli)
		heli.set_physics_process(false)
		heli.restore_state(snapshot)
		mgr.flight_travel.restore_pending(mgr)
		check(b.get("_flight_journey", {}).get("stage") == "board" and heli.reserved_by == 901,
			"A restart during descent replans from the previous pad")
		check(heli.occupant == 901 and b.proxy.global_position.is_equal_approx(heli.pilot_position())
			and heli.can_board_from(heli.return_position_for(901)), "The saved pilot has a seat and a safe exit after restart")
		if b.has("_flight_journey"):
			mgr.flight_travel.tick(mgr, b, .05)
			# The rotors could not start: no aircraft physics during the timeout.
			mgr.flight_travel.tick(mgr, b, Manager.FlightTravel.CLIMB_TIMEOUT + 1.0)
			check(not b.has("_flight_journey") and heli.occupant == 0 and heli.reserved_by == 0
				and heli.can_board_from(b.proxy.global_position), "An aborted takeoff frees both pilot and reservation")
		# The deployed version stored no rider block. Restore that format and
		# simulate a blocked outbound leg followed by a blocked return.
		var legacy: Dictionary = str_to_var(snapshot.bot_journey)
		legacy.erase("rider")
		legacy.trip.erase("aircraft_id")
		snapshot.erase("boat_id")
		snapshot.bot_journey = var_to_str(legacy)
		heli.restore_state(snapshot)
		mgr.flight_travel.restore_pending(mgr)
		check(heli.occupant == 901 and heli.can_board_from(heli.return_position_for(901))
			and b.get("_flight_journey", {}).get("aircraft_id") == H.BOAT_ID,
			"Older saves recover the pilot at a usable door")
		for step in 800:
			mgr.flight_travel.tick(mgr, b, .05)
			heli._physics_process(.05)
			if heli.position.distance_to(Coast.Military.HELIPAD) > 110.0:
				break
		mgr.flight_travel.tick(mgr, b, Manager.FlightTravel.CRUISE_TIMEOUT + 1.0)
		check(not heli.landed and b.get("_flight_journey", {}).get("returning", false),
			"A blocked flight first attempts to return under its own power")
		for step in 4:
			mgr.flight_travel.tick(mgr, b, Manager.FlightTravel.CRUISE_TIMEOUT + 1.0)
		check(heli.landed and heli.occupant == 0 and heli.reserved_by == 0 and not b.has("_flight_journey")
			and heli.can_board_from(b.proxy.global_position), "A failed return cannot lock a pilot in an endless flight")
	if not touchdown_save.is_empty():
		heli.restore_state(touchdown_save)
		mgr.flight_travel.restore_pending(mgr)
		mgr.flight_travel.tick(mgr, b, .05)
	check(heli.landed and heli.occupant == 0 and heli.reserved_by == 0
		and b.get("_flight_journey", {}).get("stage") == "ashore" and heli.can_board_from(b.proxy.global_position),
		"A save at touchdown resumes with a walk-off, not a second takeoff")
	if b.has("_flight_journey"):
		b.proxy.global_position = heli.position + Vector3.LEFT * 12.0
		mgr.flight_travel.travel(mgr, b, b._flight_journey.home, .05)
		check(heli.reserved_by == 901 and heli.occupant == 0, "The returning pilot has reserved the empty aircraft")
		mgr._kill_bot(b, "dehydrated")
		heli._physics_process(.05)
		check(heli.reserved_by == 0 and not b.has("_flight_journey") and mgr.flight_travel.save_journey(mgr, heli).is_empty(),
			"Death on the walk back releases the aircraft and ends the journey")
	print("BOT_FLIGHT_ERRORS=", failures)
	world.free()
	quit(int(failures > 0))
