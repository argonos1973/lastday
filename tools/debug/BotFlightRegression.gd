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
func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ", message)
	failures += int(not ok)

func _initialize() -> void:
	call_deferred("run")

# Step the automated flight and the airframe together. Movement assertions
# only apply while the survivor is walking: airborne, the aircraft owns them.
func fly_route(mgr, b: Dictionary, goal: Vector3, heli, stop_stage := "ashore", seconds := 500.0) -> bool:
	var elapsed := 0.0
	var last_stage := ""
	while elapsed < seconds:
		if not mgr.flight_travel.tick(mgr, b, .05):
			mgr._move_bot_towards(b, goal, 3.5, .05, "walk")
		heli._physics_process(.05)
		b["pos"] = b.proxy.global_position
		elapsed += .05
		var stage: String = str(b.get("_flight_journey", {}).get("stage", "done"))
		if stage != last_stage:
			print("FLIGHT t=%.1f stage=%s bot=%s heli=%s hvel=%.1f alt=%.1f" %
				[elapsed, stage, b.proxy.global_position, heli.global_position,
				Vector2(heli.velocity.x, heli.velocity.z).length(), heli.global_position.y])
			last_stage = stage
		if stage == stop_stage:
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

	# Admission: the helicopter is the only way off the island here.
	check(mgr.flight_travel.can_visit(mgr, b, goal), "a bot beside the pad can plan the flight")
	check(str(mgr.flight_travel._can_visit_reason(mgr, b, b.proxy.global_position)) == "",
		"same-island goals never engage the aircraft")
	mgr.flight_travel.travel(mgr, b, goal, .05)
	check(b.has("_flight_journey"), "cross-sea goal starts the flight journey")
	var arrived := await fly_route(mgr, b, goal, heli, "ashore", 500.0)
	check(arrived, "the survivor flies off the cay and lands on the mainland")
	check(heli.occupant == 0 and heli.reserved_by == 0, "aircraft released after the landing")
	if arrived:
		check(heli.landed and heli.global_position.distance_to(goal) < 90.0,
			"the pad is near the goal: " + str(heli.global_position))
	# Force the end of the visit: the return leg flies back to the island pad.
	if b.has("_flight_journey"):
		b["_flight_journey"]["ashore_seconds"] = 999.0
		var home_goal: Vector3 = b["_flight_journey"].home
		var cruise_back := await fly_route(mgr, b, home_goal, heli, "done", 500.0)
		check(cruise_back and not b.has("_flight_journey"), "the round trip completes and the journey closes")
		check(heli.global_position.distance_to(Coast.Military.HELIPAD) < 45.0,
			"the aircraft rests near its original pad: " + str(heli.global_position))
	# Persistence: a mid-journey save restores the reservation and the plan.
	# The restart path restores the parked aircraft before any survivor takes
	# a seat, then the survivor reclaims its berth from the serialized journey.
	b.erase("_flight_journey")
	heli.release_reservation(901)
	mgr.flight_travel.travel(mgr, b, goal, .05)
	for step in 400:
		mgr.flight_travel.tick(mgr, b, .05)
		heli._physics_process(.05)
		if heli.occupant == 901:
			break
	check(heli.occupant == 901, "the survivor boards again for the persistence check")
	if b.has("_flight_journey") and heli.occupant == 901:
		var saved: Dictionary = heli.save_state()
		check(saved.has("bot_journey") and str(saved.bot_journey) != "", "the aircraft save carries the flight journey")
		var snapshot: Dictionary = JSON.parse_string(JSON.stringify(saved))
		b.erase("_flight_journey")
		# Server restart: the aircraft comes back parked and empty, the
		# survivor body returns with it, and only then the journey resumes.
		heli.occupant = 0
		heli.reserved_by = 0
		heli.pending_bot_restore = ""
		heli.restore_state(snapshot)
		mgr.flight_travel.restore_pending(mgr)
		if not (b.has("_flight_journey") and heli.reserved_by == 901):
			print("RESTORE_DEBUG pending='", heli.pending_bot_restore.left(80), "' journey=", b.has("_flight_journey"),
				" reserved=", heli.reserved_by, " occupant=", heli.occupant)
		check(b.has("_flight_journey") and heli.reserved_by == 901,
			"the restart restores the reservation and the flight plan")
		check(heli.occupant == 901, "the survivor reclaims its seat aboard the parked aircraft")
		mgr.flight_travel._cancel(mgr, b, heli)
		heli.try_exit(901)
	print("BOT_FLIGHT_ERRORS=", failures)
	world.free()
	quit(int(failures > 0))
