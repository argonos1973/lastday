extends SceneTree
## The ordinary POI selector and bot movement choose, board, row and release
## an oared boat using the shipping riverbed and the beach collision mesh.
const Cases = preload("res://tools/debug/BotBoatRegression.gd")
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Bots = preload("res://tools/debug/SurvivorBotsAndCombatRegression.gd")
const River = preload("res://scripts/bot_ai/BotRiverPassage.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const EastBoat = preload("res://scripts/EastBoat.gd")
const DT := .1
var failures := 0

class PassageManager extends Cases.TestManager:
	var water_search_origin := Vector3.INF

	func _nearest_water_pos(from: Vector3, b: Dictionary = {}) -> Vector3:
		# Exercise a different reachable source, as when local ones have
		# failed. The world supplies the actual drinkable location.
		if water_search_origin.is_finite() and not b.is_empty():
			return super(water_search_origin, b)
		return super(from, b)

func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ", message)
	failures += int(not ok)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Bots.FakeNet.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = true
	world.add_child(world.net)
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(false)
	Coast.install_part(world, "estuary_mainland", Vector3(500,0,0), true, 0)
	var sea_centre := Coast.BOUNDS.get_center()
	world._create_invisible_collision_box("EastSeabed", Vector3(sea_centre.x,-6.4,sea_centre.y),
			Vector3(Coast.BOUNDS.size.x,.4,Coast.BOUNDS.size.y), 1|Coast.BED_LAYER)
	world._create_lake_rowboat(River.Course.LAKE, River.Course.LAKE_SIZE, 0)
	var beach_boat := EastBoat.new()
	beach_boat.boat_id = "east2"
	beach_boat.rowboat_visual = true
	beach_boat.mooring = Vector3(505.0 + Coast.shore_shift(-300), Coast.MOORING.y, -300)
	beach_boat.position = beach_boat.mooring
	beach_boat.rotation.y = PI/2
	world.add_child(beach_boat)
	world.east_boats = {"east2":beach_boat}
	world.east_rowboat = beach_boat
	for boat in [world.lake_rowboat, beach_boat]:
		boat.set_physics_process(false)
		boat.set_process(false)
	await physics_frame
	await physics_frame
	beach_boat.settle_mooring()
	var bank_sample := Vector3(Coast.shore_x(-300), Coast.WATER_Y, -300)
	var bed: Dictionary = world.east_ground_hit(bank_sample)
	check(not bed.is_empty() and bed.position.y > -.7, "Real coastal collision mesh supplies the landing bank")
	var manager := PassageManager.new()
	world.survivor_bot_mgr = manager
	world.add_child(manager)
	manager.world = world
	manager._spawn_bot(manager.BOT_CONFIGS[0])
	var b: Dictionary = manager.bots[901]
	world.bot_nav = NavPathfinding.new() if "--fallback-nav" in OS.get_cmdline_user_args() else world._new_nav_pathfinding()
	print("River navigator: ",world.bot_nav.get_class())
	world.bot_nav.build([], world.river_segments_data)
	var controller = manager.boat_travel
	var inland := River.Course.LAKE
	var sea := Vector3(550, Coast.WATER_Y, River.Course.Mouth.Z)
	check(not controller.navigation.sea_path(inland, sea).is_empty()
			and not controller.navigation.sea_path(sea, inland).is_empty(), "The water planner connects the lake and open sea in both directions")
	for port in [River.LAKE, River.BEACH]:
		var vessel = world.lake_rowboat if port == River.LAKE else beach_boat
		var home: Dictionary = vessel.find_exit_position()
		check(not home.is_empty(), "Original berth has a dry exit for %s" % vessel.boat_id)
		if home.is_empty():
			continue
		var start: Vector3 = home.position
		start += Vector3.BACK * 4 if port == River.LAKE else Vector3.LEFT * 4
		start.y = manager._ground_y(start.x, start.z)
		b.proxy.global_position = start
		b["pos"] = start
		b["_act"] = "explore"
		b.erase("_boat_retry_until")
		b["hunger"] = 100.0
		b["thirst"] = 100.0
		b["health"] = 100.0
		b.vstats.hunger = 100.0
		b.vstats.thirst = 100.0
		b.vstats.health = 100.0
		b.vstats.energy = 100.0
		b.vstats.sleep = 100.0
		b.vstats.body_temperature = 37.0
		b.proxy.set_meta("saved_inventory", [{"name":"Botella de agua","type":"water","quantity":2,"use_value":35.0}])
		var opposite := River.BEACH if port == River.LAKE else River.LAKE
		vessel.reserved_by = 937
		check(controller.river_destination(manager,b) == 0, "A reserved boat is excluded")
		vessel.reserved_by = 0
		check(not controller.travel(manager,b,start+Vector3.RIGHT*10,DT), "An ordinary land goal stays on foot")
		if port == River.LAKE:
			b["thirst"] = 70.0
			b.vstats.thirst = 70.0
			b.proxy.set_meta("saved_inventory", [{"name":"Botella de plastico","type":"misc","quantity":1}])
			check(controller.river_destination(manager,b) == opposite, "A refillable bottle keeps a feasible river destination visible")
		var pick := manager._ai_pick_poi(b, ["wild"], [], false)
		var goal: Vector3 = pick.get("pos", Vector3.INF)
		check(River.port_near(goal, 2) == opposite, "The bot selects the opposite shore from %s: %s" % [vessel.boat_id,goal])
		if River.port_near(goal,2) != opposite:
			continue
		b["explore_target"] = goal
		if port == River.LAKE:
			manager.water_search_origin = Vector3(193,0,-190)
			controller.travel(manager, b, goal, DT)
			manager.water_search_origin = Vector3.INF
			var leg: Dictionary = b.get("_trip_water_leg", {})
			check(bool(leg.get("boat_prep",false)) and not b.has("_boat_journey"), "Strict departure prepares water before boarding")
			if leg.is_empty():
				break
			check(River.port_near(leg.pos, River.ACCESS_RADIUS) == 0, "The freshwater leg is outside the original boarding radius")
			var water_target: Vector3 = leg.pos
			for i in range(2000):
				manager._tick_bot(b, DT)
				if b.has("_boat_journey") or not b.has("_trip_water_leg"):
					break
				if i % 50 == 0:
					await physics_frame
			var refilled: bool = (b.proxy.get_meta("saved_inventory",[]) as Array).any(func(item): return item.name == "Botella de agua llena")
			print("River provisions ", water_target, " actor ", b.proxy.global_position, " stage ",b.get("_boat_journey",{}).get("stage","none"))
			check(refilled and b.proxy.global_position.distance_to(water_target) < 5
					and b.get("_boat_journey",{}).get("destination") == goal,
					"Walks to freshwater, fills the bottle, then resumes the original boat approach")
			if not b.has("_boat_journey"):
				break
		var continuous := "--continuous" in OS.get_cmdline_user_args()
		var restored := false
		var landed := false
		var crossed := false
		var embarked := false
		var finished := false
		for step in range(8000):
			var before: Vector3 = b.proxy.global_position
			var was_aboard: bool = vessel.occupant == int(b.bot_id)
			manager._bot_survival_tick(b, DT)
			manager._maintain_bot_needs(b, DT)
			if not controller.tick(manager,b,DT):
				b["_act"] = "explore"
				manager._move_bot_towards(b, start if landed else goal, 3.5, DT, "walk")
			vessel._physics_process(DT)
			var aboard: bool = vessel.occupant == int(b.bot_id)
			embarked = embarked or aboard
			crossed = crossed or (aboard and vessel.global_position.x > 520)
			if b.proxy.global_position.distance_to(before) > (5.2 if was_aboard != aboard else 1.0):
				check(false, "Movement exceeds boarding or rowing speed")
				break
			if not continuous and not restored and aboard and absf(vessel.global_position.x - 412) < 2:
				var at: Vector3 = vessel.global_position
				vessel.pending_bot_restore = controller.save_journey(manager, vessel)
				vessel.occupant = 0
				vessel.reserved_by = 0
				b.erase("_boat_journey")
				controller.restore_pending(manager)
				restored = vessel.occupant == int(b.bot_id) and vessel.reserved_by == int(b.bot_id) \
						and vessel.global_position.distance_to(at) < .01 and b.proxy.global_position.distance_to(at) < .01
				check(restored, "Mid-river save restores the bot and reservation at the same real boat position")
				if not restored:
					break
			var trip: Dictionary = b.get("_boat_journey",{})
			if not landed and str(trip.get("stage","")) == "ashore" and b.proxy.global_position.distance_to(goal) < 4:
				landed = true
				manager._mark_poi_visited(b, goal)
			if landed and trip.is_empty() and not aboard:
				finished = b.proxy.global_position.distance_to(home.position) < 6
				break
			if trip.is_empty() and step > 5:
				break
			if step % 800 == 0 and "--trace" in OS.get_cmdline_user_args():
				print("t=",step*DT," stage=",trip.get("stage","")," at=",vessel.global_position," target=",trip.get("path",[])[trip.path_index] if trip.has("path") and trip.path_index < trip.path.size() else null," yaw=",vessel.rotation.y," axis=",vessel._axis, " stalled=",trip.get("stalled",0), " depth=",world.get_river_depth_at(vessel.global_position), " sea=",world.get_sea_depth_at(vessel.global_position))
			if step % 100 == 0:
				await physics_frame
		print("River passage ", vessel.boat_id, " ended ", b.proxy.global_position, " ", b.get("_boat_journey",{}).get("stage","released"))
		check(embarked and crossed and (continuous or restored) and landed, "Rows through open sea, then reaches the selected dry POI")
		check(finished and vessel.occupant == 0 and vessel.reserved_by == 0, "Rows back and releases the original berth")
		if not finished:
			break
	world.free()
	print("BOT_RIVER_PASSAGE_ERRORS=", failures)
	quit(int(failures > 0))
