extends "res://tools/debug/ServerWorldRegression.gd"
## Real course, clock, inventory, actor and hull. Advance simulation ticks rather
## than changing rowing speed. No listener, player save or external adviser.
const River = preload("res://scripts/bot_ai/BotRiverPassage.gd")
const West = River.West
const DT := .1

class LocalManager extends "res://scripts/SurvivorBotManager.gd":
	func _ai_memory_enabled() -> bool: return false
	func _ai_provider_key(_provider := -1) -> String: return ""
	func _ai_router_key() -> String: return ""

func run() -> void:
	var world := await generate_world()
	var manager := LocalManager.new()
	world.survivor_bot_mgr.free()
	world.survivor_bot_mgr = manager
	world.add_child(manager)
	manager.world = world
	manager.set_process(false)
	world.day_cycle = DayNightCycle.new()
	world.add_child(world.day_cycle)
	world.day_cycle.set_process(false)
	world.day_cycle.time_of_day = 12.0
	world.west_lock.set_physics_process(false)
	for hull in [world.lake_rowboat] + world.east_boats.values():
		hull.set_physics_process(false)
		hull.set_process(false)
	var reverse := "--downstream" in OS.get_cmdline_user_args()
	var boat = world.east_boats.west_village if reverse else world.east_boats.east2
	if not reverse:
		boat.settle_mooring()
	var start: Vector3 = West.LANDING if reverse else River.shore(River.BEACH)
	var goal: Vector3 = River.shore(River.BEACH) if reverse else West.LANDING
	start.y = manager._ground_y(start.x,start.z)
	manager._spawn_bot(manager.BOT_CONFIGS[0])
	var b: Dictionary = manager.bots[901]
	b.proxy.global_position = start
	b.pos = start
	b._act = "explore"
	b.vstats.sleep = 100.0
	b.vstats.body_temperature = 37
	b.vstats.energy = 100.0
	b.thirst = 100.0
	b.hunger = 100.0
	b.health = 100.0
	b.proxy.set_meta("proxy_health",100.0)
	b.proxy.set_meta("saved_inventory",[])
	var pick := manager._ai_pick_poi(b,["wild"],[],false)
	check(pick.get("pos",Vector3.INF).distance_to(goal) > 2, "No long expedition with an empty pack")
	b.proxy.set_meta("saved_inventory",[
		{"name":"Carne seca","type":"food","weight":.25,"use_value":30.0,"quantity":4},
		{"name":"Botella de agua llena","type":"water","weight":.5,"use_value":45.0,"quantity":1},
	])
	pick = manager._ai_pick_poi(b,["wild"],[],false)
	var destination: Vector3 = pick.get("pos",Vector3.INF)
	print("WEST departure ",start," picked=",destination," vessel=",boat.boat_id)
	check(destination.distance_to(goal) < 2,"Select the far shore autonomously with provisions")
	if failures == 0:
		b.explore_target = destination
		manager._move_bot_towards(b,destination,3.5,DT,"walk")
		_cross(world,manager,b,boat,destination)
	world.free()
	await process_frame
	print("WEST_BOT_ERRORS=",failures)
	quit(int(failures != 0))

func _restart(world: World, manager: LocalManager, b: Dictionary, boat) -> void:
	var before: Vector3 = boat.position
	var actor: Vector3 = b.proxy.position
	var aboard: bool = boat.occupant == b.bot_id
	var inv: Array = b.proxy.get_meta("saved_inventory").duplicate(true)
	var save := SaveGameHooks.collect_world_data(world)
	var data: Dictionary = JSON.parse_string(JSON.stringify({"west_lock":save.west_lock,
		"east_boats":{boat.boat_id:save.east_boats[boat.boat_id]}}))
	boat.occupant = 0
	boat.reserved_by = 0
	boat.position = boat.mooring
	b.erase("_boat_journey")
	b.proxy.position = Vector3.ZERO
	b.proxy.set_meta("saved_inventory",[])
	world.west_lock.restore_state({})
	SaveGameHooks.restore_boats(world,data)
	manager.boat_travel.restore_pending(manager)
	check(b.has("_boat_journey") and boat.reserved_by == b.bot_id and (boat.occupant == b.bot_id) == aboard
		and boat.position.distance_to(before) < .01 and b.proxy.position.distance_to(actor) < .02
		and b.proxy.get_meta("saved_inventory") == inv, "Lost journey, cargo or seat at restart: "+str(before))

func _cross(world: World, manager: LocalManager, b: Dictionary, boat, goal: Vector3) -> void:
	var home: Vector3 = boat.position
	var calls := []
	var saved_on_bank := false
	var strokes := 0
	var rests := 0
	var refills := 0
	var on_foot := false
	var elapsed := 0.0
	var low := 100.0
	var stage := ""
	var night := 0.0
	var last_motion := 0.0
	var anchor: Vector3 = b.pos
	var hours: DayNightCycle = world.day_cycle
	var busy := "--busy" in OS.get_cmdline_user_args()
	var visitors := {River.MILL:world.east_boats.east3, River.HALL:world.east_boats.east4,
		River.VILLAGE:world.east_boats.east5}
	var parked := {}
	var diversions := 0
	while elapsed < 7200 and failures == 0:
		var aboard: bool = boat.occupant == b.bot_id
		var asleep: bool = b.sleeping
		var before: Vector3 = b.proxy.position
		var carried := manager._bot_carried_water_value(b.proxy)
		manager._tick_bot(b,DT)
		world.west_lock._physics_process(DT)
		boat._physics_process(DT)
		elapsed += DT
		var p: Vector3 = b.proxy.position
		low = minf(low,b.thirst)
		var aboard_now: bool = boat.occupant == b.bot_id
		var trip: Dictionary = b.get("_boat_journey",{})
		var current := str(trip.get("stage","released"))
		if busy and current == "row":
			var port: int = trip.bound
			# A second skiff takes the visitor side AFTER the leg was planned.
			# Both hulls stay there for the return in the opposite direction.
			if visitors.has(port) and port != trip.river_origin and not parked.has(port) \
					and p.distance_to(River.DOCKS[port]) < 110:
				var other = visitors[port]
				other.position = West.berth(River.DOCKS[port],-1) - Vector3.UP*other.FLOAT_OFFSET
				other.rotation.y = PI
				parked[port] = other.position
			for key: int in parked:
				check(visitors[key].position.distance_to(parked[key]) < .01, "Do not push a moored skiff at port "+str(key))
		if current != stage or ("--trace" in OS.get_cmdline_user_args() and int(elapsed/DT)%500 == 0):
			stage = current
			print("WEST t=%.1f %s %s at=%s water=%.1f hunger=%.1f sleep=%.1f next=%s" %
				[elapsed,stage,b._act,p,b.thirst,b.hunger,b.vstats.sleep,
				trip.path[trip.path_index] if trip.has("path") and trip.path_index < trip.path.size() else "-"])
		check(not b.vstats.dead and b.health > 60 and b.thirst > 0 and b.hunger > 0 and b.vstats.sleep > 0, "Unsafe survival state")
		check(before.distance_to(p) < (5.2 if aboard != aboard_now else 1.0),"Movement jump at "+str(p))
		if not aboard_now:
			check(GameConst.wading_depth(world,p,world.get_river_depth_at(p)) < .05
				and world.get_sea_walk_depth_at(p) < .05,"No swimming or standing on the bed at "+str(p))
			if p.distance_to(goal) < 3.0:
				on_foot = true
			if aboard:
				calls.append(p)
				if parked.has(trip.get("at_port",0)):
					diversions += 1
			if b.sleeping and not asleep:
				rests += 1
			if manager._bot_carried_water_value(b.proxy) > carried:
				check(world._is_near_river(p,3.2) and p.x < 460,"Never fill from seawater or at a distance")
				refills += 1
		if trip.is_empty():
			break
		if p.distance_to(anchor) > 2:
			last_motion = elapsed
			anchor = p
		if elapsed-last_motion > 75.0:
			print("WEST stopped ",boat.position," yaw=",boat.rotation.y," input=",boat._axis," block=",b.get("last_nav_block",{})," reason=",b.get("_boat_last_rejection",{}))
			check(false,"Stalled at "+str(p))
		if calls.size() == 3 and night == 0:
			hours.time_of_day = 23
			night = elapsed
		if night > 0 and elapsed < night+12:
			check(not aboard_now, "Do not depart after dark")
			if elapsed > night+6 and not saved_on_bank:
				_restart(world,manager,b,boat)
				saved_on_bank = true
		elif night > 0:
			hours.time_of_day = 12
		if aboard_now and West.in_lock(p) and world.west_lock.level > 22 and world.west_lock.level < 30 \
				and strokes == int(trip.returning):
			_restart(world,manager,b,boat)
			strokes += 1
	print("WEST expedition seconds=",elapsed," landings=",calls.size()," refills=",refills,
		" rests=",rests," min_water=",low," restarts=",strokes+int(saved_on_bank)," reached=",on_foot)
	check(on_foot and manager._is_pos_already_visited(b,goal),"Record a real visit on foot")
	if busy:
		check(diversions == (4 if boat.boat_id == "west_village" else 5), "Use dry alternatives to occupied quays: "+str(diversions))
	check(saved_on_bank and strokes == 2 and rests >= 2 and refills >= 2 and calls.size() >= 12,"Stages, rest and saved transfers both ways")
	check(not b.has("_boat_journey") and boat.occupant == 0 and boat.reserved_by == 0
		and boat.position.distance_to(home) < 2,"Return and release the original skiff")
