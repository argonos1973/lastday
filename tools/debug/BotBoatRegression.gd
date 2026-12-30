extends SceneTree

const CoastTest=preload("res://tools/debug/EastCoastRegression.gd")
const Coast=preload("res://scripts/EastCoast.gd")
const Manager=preload("res://scripts/SurvivorBotManager.gd")
const BotTests=preload("res://tools/debug/SurvivorBotsAndCombatRegression.gd")
const Travel=preload("res://scripts/bot_ai/BotBoatTravel.gd")

class TestManager extends Manager:
	var night := false
	func _ai_memory_enabled() -> bool: return false
	func _is_world_night() -> bool: return night
	func _is_pre_night() -> bool: return false
	func _random_bot_spawn(_cfg: Dictionary, _avoid: Vector3=Vector3.INF) -> Vector3:
		return Vector3(495,.4,690)

class Human extends Node3D:
	var is_dead:=false

var failures:=0
var route_seconds := 0.0
func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ",message)
	failures+=int(not ok)
func _initialize() -> void:
	call_deferred("run")

func route(mgr, b: Dictionary, goal: Vector3, boat, seconds:=400.0, survival:=false) -> bool:
	var elapsed:=0.0
	var last_stage:=""
	while elapsed<seconds:
		var before: Vector3=b.proxy.global_position
		var aboard_before: int=boat.occupant
		if not mgr.boat_travel.tick(mgr,b,.05):
			mgr._move_bot_towards(b,goal,3.5,.05,"walk")
		# Toda la flota avanza como en producción: el crucero remolca el
		# bote auxiliar y congelarlo lo dejaría anclado al muelle.
		for vessel in mgr.world.east_boats.values():
			vessel._physics_process(.05)
		b["pos"]=b.proxy.global_position
		if survival:
			mgr._bot_survival_tick(b,.05)
		elapsed+=.05
		var stage: String=str(b.get("_boat_journey",{}).get("stage","land"))
		if stage!=last_stage or int(elapsed*20)%600==0:
			print("ROUTE t=%.1f stage=%s bot=%s boat=%s yaw=%.2f axis=%s path=%s" %
				[elapsed,stage,b.proxy.global_position,boat.global_position,boat.rotation.y,boat._axis,
				b.get("_boat_journey",{}).get("path_index",-1)])
			last_stage=stage
		var boarding: bool = aboard_before != boat.occupant
		var half_len: float = boat.hull_contact_half_length() if boat.has_method("hull_contact_half_length") else boat.HALF_LENGTH
		var reach: float = half_len * 2 + boat._board_reach() if boarding and boat.has_method("rider_pose") else 5.2
		if b.proxy.global_position.distance_to(before)>reach:
			check(false,"Movement stays within sailing speed or the hull's boarding reach")
			return false
		if aboard_before==0 and boat.occupant==0 and mgr.world.get_sea_walk_depth_at(b.proxy.global_position)>.06:
			check(false,"No walking through the sea: "+str(b.proxy.global_position))
			return false
		if aboard_before==0 and boat.occupant==0 and b.proxy.global_position.distance_to(before)>1.0:
			print("BOAT_REJECTION ",b.get("_boat_last_rejection",{}))
			check(false,"No ground height jumps: "+str(b.proxy.global_position-before))
			return false
		if boat.occupant==0 and b.proxy.global_position.distance_to(goal)<2:
			print("ARRIVED seconds=",elapsed)
			route_seconds = elapsed
			return true
		if int(elapsed*20)%100==0:
			await physics_frame
	return false

func run() -> void:
	var world:=CoastTest.CoastWorld.new()
	root.add_child(world)
	current_scene=world
	world.net=BotTests.FakeNet.new()
	world.net.is_connected=false
	world.net.is_dedicated_server=true
	world.add_child(world.net)
	world.river_segments_data=[{"center":Vector3(250,.085,-307),"size":Vector2(150,90),"yaw":0.0}]
	world.create_mainland_ground()
	Coast.create(world,true)
	world._create_house_loot()
	world._create_lake_rowboat(Vector3(250,.085,-307),Vector2(150,90),0)
	world.lake_rowboat.set_physics_process(false)
	world.lake_rowboat.set_process(false)
	var cruiser := "--cruiser" in OS.get_cmdline_user_args()
	var sailing := cruiser or "--sail" in OS.get_cmdline_user_args()
	var boat = world.east_boats["eastlarge"] if cruiser else (world.east_boats["eastsail"] if sailing else world.east_rowboat)
	for vessel in world.east_boats.values():
		vessel.set_physics_process(false)
		vessel.set_process(false)
		# A towed boat is already unavailable; a fake reservation there
		# would sever the line and leave the old berth obstructed on return.
		if sailing and vessel != boat and not vessel.has_meta("towed_by_large") \
				or not sailing and vessel.boat_id in ["eastsail", "eastlarge"]:
			vessel.reserved_by = 999
	await physics_frame
	await physics_frame
	var mgr:=TestManager.new()
	world.survivor_bot_mgr=mgr
	world.add_child(mgr)
	mgr.world=world
	if sailing:
		check(mgr.boat_travel._sea_boats(mgr).has(boat), "Production lets survivors use the sailboat")
	var nav_started:=Time.get_ticks_usec()
	mgr.boat_travel.navigation.prepare(world)
	print("COAST_NAV_BUILD ms=",(Time.get_ticks_usec()-nav_started)/1000.0)
	mgr._spawn_bot(mgr.BOT_CONFIGS[0])
	var b: Dictionary=mgr.bots[901]
	world.bot_nav=NavPathfinding.new() if "--fallback-nav" in OS.get_cmdline_user_args() else world._new_nav_pathfinding()
	world.bot_nav.build([],[])
	print("MAINLAND_NAV ",world.bot_nav.get_class()," script=",world.bot_nav.get_script())
	b.proxy.position=Vector3(450,mgr._ground_y(450,690),690)
	b["pos"]=b.proxy.position
	b["hunger"]=100.0
	b["thirst"]=100.0
	b["health"]=100.0
	b["backpack"]="Mochila militar"
	b.proxy.set_meta("saved_backpack","Mochila militar")
	b.proxy.set_meta("saved_inventory",[
		{"name":"Caña de pescar","type":"tool_fishing","durability":12.0,"max_durability":12.0,"quantity":1,"weight":.5},
		{"name":"Botella de agua","type":"water","quantity":2,"use_value":35.0,"weight":.6},
		{"name":"Carne cocinada","type":"food","quantity":2,"use_value":40.0,"weight":.5},
	])
	var home: Vector3=b.proxy.global_position
	if "--shore-escape" in OS.get_cmdline_user_args():
		check_shore_escape(mgr,b,world)
		print("BOT_SHORE_ESCAPE_ERRORS=", failures)
		world.free()
		quit(int(failures > 0))
		return
	if "--stranded-return" in OS.get_cmdline_user_args():
		await check_stranded_return(mgr, b, world, boat)
		print("BOT_STRANDED_RETURN_ERRORS=", failures)
		world.free()
		quit(int(failures > 0))
		return
	if sailing:
		await check_sailing_trip(mgr, b, world, boat)
		print("BOT_SAILING_ERRORS=", failures)
		world.free()
		quit(int(failures > 0))
		return
	if "--depot-loot" in OS.get_cmdline_user_args():
		await check_depot_loot(mgr,b,world)
		print("BOT_DEPOT_LOOT_ERRORS=",failures)
		world.free()
		quit(int(failures>0))
		return
	if "--loot-on-arrival" in OS.get_cmdline_user_args():
		await check_arrival_loot(mgr,b,world,boat)
		print("BOT_ISLAND_LOOT_ERRORS=",failures)
		world.free()
		quit(int(failures>0))
		return
	if "--without-water" in OS.get_cmdline_user_args():
		await check_unprovisioned_trip(mgr,b,world)
		print("BOT_BOAT_WATER_ERRORS=",failures)
		world.free()
		quit(int(failures>0))
		return
	if "--realistic-coast" in OS.get_cmdline_user_args() or "--inland-coast" in OS.get_cmdline_user_args() \
			or "--inland-thirsty" in OS.get_cmdline_user_args():
		await check_realistic_coast_expedition(mgr,b,world)
		print("BOT_REALISTIC_COAST_ERRORS=",failures)
		world.free()
		quit(int(failures>0))
		return
	if "--south-beach" in OS.get_cmdline_user_args():
		var start:=Vector3(9,0,850)
		b.proxy.global_position=start
		b["pos"]=start
		var goal:=Vector3(494.0+Coast.shore_shift(1136.0),0,1136.0)
		goal.y=mgr._ground_y(goal.x,goal.z)
		check(not world.is_bot_blocked_at(goal),"Southern beach exploration goal is walkable")
		check(await route(mgr,b,goal,boat,320),"Bot walks from the city edge through South Valley onto the new beach")
		print("BOT_SOUTH_BEACH_ERRORS=",failures)
		world.free()
		quit(int(failures>0))
		return
	if "--explore-coast" in OS.get_cmdline_user_args():
		# Start inland after an actual local visit. Do not give the bot an
		# island goal or a boat: use the normal POI picker for both legs.
		var start:=Vector3(360,0,-440)
		b.proxy.global_position=start
		b["pos"]=start
		mgr._mark_poi_visited(b,start)
		# Use the same only_kinds the production "explore" directive builds —
		# beach/island POIs are kind "wild" and must stay in the candidate set.
		var spec: Dictionary=mgr._situational_action_spec("explore",0.3,0.8,0.4,"city")
		var first:=mgr._ai_pick_poi(b,spec.get("only_kinds",[]),[],false)
		var shore: Vector3=first.get("pos",Vector3.ZERO)
		check(shore.x>465 and shore.x<510,"Daylight exploration selects a mainland beach: "+str(shore))
		var reached:=await route(mgr,b,shore,boat,260)
		check(reached,"Walks from inland navigation to the actual beach")
		if reached:
			mgr._mark_poi_visited(b,shore)
			var second:=mgr._ai_pick_poi(b,spec.get("only_kinds",[]),[],false)
			var island: Vector3=second.get("pos",Vector3.ZERO)
			check(mgr.boat_travel.navigation.island_at(island)>0,"Next exploration selects an island: "+str(island))
			mgr.boat_travel.travel(mgr,b,island,.05)
			var id:=str(b.get("_boat_journey",{}).get("boat_id",""))
			check(id in Coast.BEACH_BOATS,"Selects a free beach boat: "+id)
			if id in Coast.BEACH_BOATS:
				check(await route(mgr,b,island,world.east_boats[id]),"Rows selected boat and walks ashore at island goal")
		print("BOT_COAST_EXPLORATION_ERRORS=",failures)
		world.free()
		quit(int(failures>0))
		return
	if "--unprepared" in OS.get_cmdline_user_args():
		await check_unprepared_trip(mgr,b,world)
		print("BOT_BOAT_UNPREPARED_ERRORS=",failures)
		world.free()
		quit(int(failures>0))
		return
	var goal: Vector3=Coast.Military.tents()[0].pos+Vector3(0,.1,0)
	mgr.boat_travel.travel(mgr,b,goal,.05)
	check_approach_restore(mgr, b, boat)
	var arrived:=await route(mgr,b,goal,boat)
	check(arrived,"Bot rows from mainland, lands and enters the island tent")
	check(boat.reserved_by==901 and boat.occupant==0,"Return boat remains reserved while ashore")
	if arrived:
		# The tent stocks both rifle systems. Let the normal loot selector choose
		# one, then match the depleted world ID to that exact inventory item.
		var tent_prefix := "coast_%s_loot_" % Coast.Military.tents()[0].id
		var rifles := {}
		for entry: Dictionary in world._dropped_items:
			if str(entry.id).begins_with(tent_prefix) and entry.get("type") == "weapon_rifle":
				rifles[entry.id] = entry.name
		var rifle_ids := rifles.keys()
		b["equip_mission"]=true
		b["sense_t"]=0.0
		for step in 500:
			mgr._tick_bot(b,.05)
			boat._physics_process(.05)
			if step%100==0:
				print("LOOT act=",b.get("_act")," pos=",b.proxy.global_position," selected=",b.get("_s_loot",{}).get("id"))
			if rifle_ids.any(world.is_action_depleted):
				break
			if step%100==0:
				await physics_frame
		var taken := rifle_ids.filter(world.is_action_depleted)
		var guns_carried := 0
		for item: Dictionary in b.proxy.get_meta("saved_inventory", []):
			if item.get("type") == "weapon_rifle":
				guns_carried += int(item.get("quantity", 1))
		check(taken.size() == 1 and world._depleted_action_ids.count(taken[0]) == 1 and guns_carried == 1
				and mgr._bot_item_count(b.proxy, rifles[taken[0]]) == 1,
			"Actual decision and pickup loop depletes one tent rifle and carries that rifle exactly once: %s" % str(taken))
		var ashore: Vector3=b.proxy.global_position
		mgr._spawn_bot(mgr.BOT_CONFIGS[1])
		var other: Dictionary=mgr.bots[902]
		other.proxy.global_position=boat.find_exit_position().position
		check(not boat.reserve_for_bot(902),"Second bot cannot claim a reserved return boat")
		boat.request_action(902,"enter")
		check(boat.occupant==0,"Second bot cannot board the reserved boat")
		other.proxy.set_meta("proxy_dead",true)
		b.proxy.set_meta("bot_gun_ammo",{"initialized":true,"magazine":2,"reserve":7,"m4_initialized":true,"m4_magazine":9,"m4_reserve":11})
		var saved: Dictionary=boat.save_state()
		var inventory_before: Array=b.proxy.get_meta("saved_inventory").duplicate(true)
		boat.reserved_by=0
		b.erase("_boat_journey")
		b.proxy.position=home
		b.proxy.set_meta("saved_inventory",[])
		b.proxy.set_meta("bot_gun_ammo",{})
		boat.restore_state(JSON.parse_string(JSON.stringify(saved)))
		mgr.boat_travel.restore_pending(mgr)
		check(b.proxy.global_position.distance_to(ashore)<.01 and boat.reserved_by==901,
			"World restore preserves the visiting bot and its return boat")
		check(b.proxy.get_meta("saved_inventory")==inventory_before,"Restore preserves inventory without another grant")
		check(b.proxy.get_meta("bot_gun_ammo").get("m4_magazine")==9 and b.proxy.get_meta("bot_gun_ammo").get("reserve")==7,
			"Restore preserves both gun calibres without refilling magazines")
		var camp_goal: Vector3=Coast.Military.tents().back().pos+Vector3(0,.1,0)
		var camp_arrived:=await route(mgr,b,camp_goal,boat)
		check(camp_arrived,"Bot leaves the first island, sails to the second and enters its tent")
		var returned:=await route(mgr,b,home,boat)
		check(returned and boat.reserved_by==0 and boat.occupant==0,"Bot boards again, rows home and releases the boat")
		if returned:
			await check_fishing_and_survival(mgr,b,boat)
			await check_safety_return(mgr,b,boat)
			await check_fishing_and_survival(mgr,b,world.lake_rowboat)
			check_contention_and_death(mgr,b,boat)
	print("BOT_BOAT_ERRORS=",failures)
	world.free()
	quit(int(failures>0))

func check_shore_escape(mgr, b: Dictionary, world) -> void:
	var pier := Vector3(508, 0, Coast.PIER.z)
	check(world.get_sea_depth_at(pier) > .05 and world.get_sea_walk_depth_at(pier) <= .05
		and Manager.InterruptionManager.dry_recovery_leg(world, pier, pier + Vector3.RIGHT),
		"A raised pier is dry even with water beneath it")
	var start := Vector3(517, Coast.WATER_Y - 1.42, 40)
	b.proxy.global_position = start
	b.pos = start
	b.sleeping = true
	b.vstats.sleep = 24.0
	b.vstats.body_temperature = 35.1
	b.vstats.wetness = 1.0
	var depth := float(world.get_sea_walk_depth_at(start))
	check(depth > 1.0 and world.occupied_boat(901) == null, "Survivor starts in deep seawater, not aboard")
	var continuous := true
	for step in 400:
		var previous: Vector3 = b.proxy.global_position
		mgr._tick_bot(b, .05)
		var p: Vector3 = b.proxy.global_position
		var next := float(world.get_sea_walk_depth_at(p))
		continuous = continuous and next <= depth + .01 and p.distance_to(previous) < .4
		depth = next
		if depth <= .05:
			break
	check(continuous and not b.sleeping and depth <= .05 and not b.has("_boat_journey"),
		"Wakes up and reaches dry ground in physical steps without going deeper")
	check(mgr._is_step_blocked(b.proxy.global_position, start), "Escaping does not open a sea shortcut from land")

func check_approach_restore(mgr, b: Dictionary, boat) -> void:
	# Distant plans do not lock boats. Checkpoint the committed approach,
	# once the actor is close enough to own the reservation, still on foot.
	for step in 350:
		if boat.reserved_by == b.bot_id:
			break
		mgr.boat_travel.tick(mgr, b, .05)
	var approach_save: Dictionary = boat.save_state()
	var approach_position: Vector3 = b.proxy.global_position
	b.erase("_boat_journey")
	boat.reserved_by = 0
	b.proxy.position = Vector3.ZERO
	boat.restore_state(JSON.parse_string(JSON.stringify(approach_save)))
	mgr.boat_travel.restore_pending(mgr)
	var trip: Dictionary = b.get("_boat_journey", {})
	check(trip.get("stage") == "approach" and trip.get("boat_id") == boat.boat_id and boat.occupant == 0 \
		and boat.reserved_by == b.bot_id and b.proxy.global_position.distance_to(approach_position) < .01,
		"Restore while approaching keeps the actor on land and reserves the same boat")

func check_sailing_trip(mgr, b: Dictionary, world, boat) -> void:
	var wind_source = preload("res://scripts/SeaWind.gd")
	var speed := 4.2 if "--light-wind" in OS.get_cmdline_user_args() else 7.7
	var limit := 300.0 * 7.7 / speed
	wind_source.test_reading = Vector2(speed, 90)
	wind_source.steady = true
	var landing: Dictionary = boat.find_exit_position()
	check(not landing.is_empty(), "El velero tiene un acceso seco desde el muelle")
	if landing.is_empty():
		return
	# A voyage returns through dock_exit to land. Start there too, rather
	# than asking the completed return to walk back onto the pier.
	var home := Vector3(495,mgr._ground_y(495,690),690)
	b.proxy.global_position = home
	b["pos"] = home
	var goal: Vector3 = Coast.CAY + Vector3(-20, 0, 35)
	goal.y = mgr._ground_y(goal.x, goal.z)
	var island: int = mgr.boat_travel.navigation.island_at(goal)
	var launch = world.east_rowboat
	var supplies: Array = b.proxy.get_meta("saved_inventory").duplicate(true)
	# In light wind the slower cruiser needs two full, refillable bottles
	# rather than the two smaller drinks carried on the short rowing trip.
	if boat.boat_id == "eastlarge" and "--light-wind" in OS.get_cmdline_user_args():
		supplies[1] = {"name":"Botella de agua llena","type":"water","quantity":2,"use_value":45.0,"weight":.6}
	b.proxy.set_meta("saved_inventory", [])
	var sail_budget: float = mgr.boat_travel._trip_hydration_needed(b, boat, island)
	var row_budget: float = mgr.boat_travel._trip_hydration_needed(b, launch, island)
	b["thirst"] = minf(100.0, (sail_budget + row_budget) * .5)
	launch.reserved_by = 0
	check(mgr.boat_travel._pick_boat(mgr, b, island) == launch,
		"Un velero más cercano no oculta una lancha cuyo presupuesto de agua sí alcanza")
	launch.reserved_by = 999
	b["thirst"] = 100.0
	b.proxy.set_meta("saved_inventory", supplies)
	check(mgr.boat_travel.can_visit(mgr, b, goal), "El presupuesto de agua cubre la travesía a vela")
	mgr.boat_travel.travel(mgr, b, goal, .05)
	check(str(b.get("_boat_journey", {}).get("boat_id", "")) == str(boat.boat_id),
		"El bot elige el velero disponible sin ocupar los botes reservados")
	check_approach_restore(mgr, b, boat)
	var arrived := await route(mgr, b, goal, boat, limit)
	var outbound_seconds := route_seconds
	check(arrived and boat.occupant == 0 and boat.reserved_by == 901,
		"El bot ciñe hasta el cayo, arría las velas, desembarca y conserva el bote de vuelta")
	if arrived:
		var saved: Dictionary = boat.save_state()
		var ashore: Vector3 = b.proxy.global_position
		var inventory: Array = b.proxy.get_meta("saved_inventory").duplicate(true)
		b.erase("_boat_journey")
		boat.reserved_by = 0
		boat.sheet = 0.0
		boat.restore_state(JSON.parse_string(JSON.stringify(saved)))
		mgr.boat_travel.restore_pending(mgr)
		check(b.proxy.global_position.distance_to(ashore) < .01 and boat.reserved_by == 901
			and b.proxy.get_meta("saved_inventory") == inventory
			and is_equal_approx(boat.sheet, float(saved.sailing.sheet)),
			"El guardado recupera viaje, inventario, reserva y escota")
		wind_source.test_reading = Vector2(speed, 180.0 if "--adverse-wind" in OS.get_cmdline_user_args() else 270.0)
		var returned := await route(mgr, b, home, boat, limit)
		check(returned and boat.occupant == 0 and boat.reserved_by == 0,
			"El bot vuelve contra el viento, desembarca en el muelle y libera el velero")
		if boat.boat_id == "eastlarge":
			var tender = world.east_boats.easttender
			check(boat.towed_boat == tender and tender.position.distance_to(boat.position)<boat.TOW_BREAK_DISTANCE
				and tender.contains_hull_at(tender.position,tender.rotation.y,true),
				"The tender follows the cruiser back to the pier without grounding")
		if not "--adverse-wind" in OS.get_cmdline_user_args():
			check(returned and sail_budget >= 35.0 + (outbound_seconds + route_seconds + 60.0) * .2,
				"El presupuesto de sed cubre las maniobras, la caminata y el regreso al agua potable")
		if returned:
			# Start another departure with the hull pivoting in place. Only a
			# subsequent stretch with no turn or displacement should force a replan.
			b["_boat_retry_until"] = 0
			# Fleet physics releases the absent owners' test reservations.
			# Reboard the same ship on foot, even after a crosswind landing.
			for other in world.east_boats.values():
				if other != boat and not other.has_meta("towed_by_large"):
					other.reserved_by = 999
			mgr.boat_travel.travel(mgr, b, goal, .05)
			var trip: Dictionary = b.get("_boat_journey", {})
			for j in 400:
				if not b.has("_boat_journey") or trip.stage != "approach":
					break
				mgr.boat_travel.tick(mgr,b,.05)
			check(boat.occupant == 901 and trip.get("stage") == "row",
				"Reboard %s from land: bot=%s exit=%s rejection=%s" %
				[boat.boat_id,b.proxy.global_position,boat.find_exit_position(),b.get("_boat_last_rejection",{})])
			# A close departure gate may already be in the capture radius.
			# Consume those normally before timing an immobile hull.
			for j in trip.get("path",[]).size():
				var before: int = trip.path_index
				mgr.boat_travel.tick(mgr,b,.05)
				if trip.path_index == before:
					break
			boat.rotate_y(.4)
			mgr.boat_travel.tick(mgr, b, 15.1)
			check(boat.occupant == 901 and trip.get("stage") == "row", "The first turn before making headway is not a stall")
			mgr.boat_travel.tick(mgr, b, 15.1)
			check(trip.get("stage") == "approach", "An immobile hull still triggers replanning")
	wind_source.test_reading = Vector2(-1, 0)
	wind_source.steady = false

func check_realistic_coast_expedition(mgr, b: Dictionary, world) -> void:
	var thirsty := "--inland-thirsty" in OS.get_cmdline_user_args()
	var inland := thirsty or "--inland-coast" in OS.get_cmdline_user_args()
	var start := Vector3(45.5,0,125.2) if inland else Vector3(450,0,690)
	start.y=mgr._ground_y(start.x,start.z)
	b.proxy.global_position=start
	b["pos"]=start
	b.proxy.set_meta("saved_inventory",[])
	b["thirst"]=60.0 if thirsty else (79.0 if inland else 70.0)
	b.vstats.thirst=float(b.thirst)
	b.vstats.hunger=100.0
	b.vstats.sleep=100.0
	if inland:
		mgr.night=true
		b["explore_target"]=Coast.CAY
		check(mgr.boat_travel._can_visit_reason(mgr,b,Coast.CAY)=="night",
			"A nighttime expedition reports night before its remediable water deficit")
		mgr.boat_travel.travel(mgr,b,Coast.CAY,.05)
		check(b.explore_target==Coast.CAY and b.get("_trip_water_leg",{}).is_empty(),
			"Night defers the island goal without starting an unsafe preparation walk")
		mgr.night=false
		b.vstats.sleep=20.0
		mgr.boat_travel.travel(mgr,b,Coast.CAY,.05)
		check(b.explore_target==Coast.CAY and b.get("_trip_water_leg",{}).is_empty(),
			"An exhausted explorer can rest before starting its water preparation")
		b.vstats.sleep=100.0
		check(mgr.boat_travel.can_visit(mgr,b,Coast.CAY,true),
			"An inland explorer can plan the Cayo crossing through the pier water source")
		for poi in mgr._explore_pois():
			if mgr.boat_travel.navigation.island_at(poi.pos) == 0:
				mgr._mark_poi_visited(b,poi.pos)
	# A bot that has already scouted this strand should treat the islands as
	# the next expedition instead of walking to another faraway beach POI.
	mgr._mark_poi_visited(b,Vector3(498.7675,.236291,650.0))
	var spec: Dictionary=mgr._situational_action_spec("explore",0.3,0.8,0.4,"city")
	var pick: Dictionary=mgr._ai_pick_poi(b,spec.get("only_kinds",[]),[],false)
	var goal: Vector3=pick.get("pos",Vector3.ZERO)
	var island:int=mgr.boat_travel.navigation.island_at(goal)
	check(island>0,"Realistic daylight picker chooses an island POI from "+str(start)+": "+str(pick))
	if island<=0:
		return
	var plan_id := ""
	if inland:
		var accepted: bool=mgr._ai_apply_decision(int(b.bot_id),JSON.stringify({
			"action":"explore","target":pick.kind,"goal":"explore_new_locations","priority":3
		}),"local_fallback")
		check(accepted,"The ordinary planner accepts the selected island expedition")
		if not accepted:
			return
		goal=b.ai_directive.get("_dest_pos",Vector3.INF)
		check(mgr.boat_travel.navigation.island_at(goal)==1,"The accepted exploration plan targets the Cayo")
		if not goal.is_finite():
			return
		pick["id"]=b.ai_directive.get("_dest_id","")
		plan_id=str(b.get("ai_directive",{}).get("plan_id",""))
	b["explore_target"]=goal
	mgr.boat_travel.travel(mgr,b,goal,.05)
	var leg: Dictionary=b.get("_trip_water_leg",{})
	check(bool(leg.get("boat_prep",false)),"An unprovisioned explorer starts water preparation instead of cancelling")
	check(b.get("explore_target",Vector3.INF)==goal,"Preparation preserves the island target")
	if leg.get("pos") is Vector3:
		var prep_pos: Vector3=leg.pos
		var pier_pump := Vector3(Coast.Supplies.MAINLAND_PUMPS.pier.x,0,Coast.Supplies.MAINLAND_PUMPS.pier.y)
		var distance_to_pier := Vector2(prep_pos.x-pier_pump.x,prep_pos.z-pier_pump.z).length()
		check(mgr.boat_travel.navigation.island_at(prep_pos)==0 \
				and (distance_to_pier>100.0 if thirsty else distance_to_pier<9.0),
			"Preparation uses affordable mainland water before the berth: "+str(prep_pos))
	check(not mgr._is_goal_blacklisted(b,goal) and not mgr._is_poi_unreachable(b,str(pick.get("id",""))),
		"The island is not blacklisted before the boat attempt")
	var drank:=false
	var admitted_after:=false
	var journey_started:=false
	var lowest_thirst := float(b.thirst)
	var refills := 0
	var deadlines_fit := true
	var preparation_suspended := true
	for step in (10000 if thirsty else 5000):
		if not inland and b.get("_boat_journey",{}).is_empty():
			b["explore_target"]=goal
		var thirst_before := float(b.thirst)
		mgr._tick_bot(b,.05)
		for vessel in world.east_boats.values():
			vessel._physics_process(.05)
		if float(b.thirst)>thirst_before+20.0:
			refills+=1
		var current_leg: Dictionary=b.get("_trip_water_leg",{})
		if inland:
			Manager.PlanManager.sync(mgr,b,Time.get_ticks_msec())
		if bool(current_leg.get("boat_prep",false)):
			var walking_seconds: float=b.proxy.global_position.distance_to(current_leg.pos)/Travel.WALK_SPEED
			deadlines_fit=deadlines_fit and int(current_leg.until)-Time.get_ticks_msec()>=int(walking_seconds*1000.0)
			preparation_suspended=preparation_suspended and b.get("ai_directive",{}).get("state")=="SUSPENDED"
		lowest_thirst=minf(lowest_thirst,float(b.thirst))
		drank=drank or float(b.get("thirst",0.0))>=99.0
		if float(b.get("thirst",0.0))>=99.0 and mgr.boat_travel.can_visit(mgr,b,goal):
			admitted_after=true
		if not b.get("_boat_journey",{}).is_empty():
			journey_started=true
			break
		if step%400==0:
			print("REALPREP t=%.1f act=%s pos=%s thirst=%.1f leg=%s reject=%s" %
				[step*.05,str(b.get("_act")),b.proxy.global_position,float(b.get("thirst",0.0)),
				not b.get("_trip_water_leg",{}).is_empty(),b.get("_boat_last_rejection",{})])
		if step%100==0:
			await physics_frame
	check(drank,"Realistic preparation drinks at the coast pump")
	check(admitted_after,"Strict admission passes after drinking even without bottles")
	check(journey_started,"The prepared bot creates a real boat journey")
	if inland:
		check(lowest_thirst>=35.0,"The inland preparation preserves its water reserve: %.1f" % lowest_thirst)
		check(deadlines_fit,"Preparation deadlines cover the remaining walk")
		check(preparation_suspended and not plan_id.is_empty() and b.get("ai_directive",{}).get("plan_id")==plan_id,
			"Water preparation suspends the same expedition instead of spending its execution deadline")
	if thirsty:
		check(refills>=2,"A depleted inland explorer drinks locally and again at the departure berth")
	check(not mgr._is_goal_blacklisted(b,goal) and not mgr._is_poi_unreachable(b,str(pick.get("id",""))),
		"No path_empty/deep_water veto appears while preparing or boarding")
	if not journey_started:
		print("REALPREP_END pos=",b.proxy.global_position," thirst=",b.get("thirst")," act=",b.get("_act"),
			" leg=",b.get("_trip_water_leg",{})," original_leg=",leg," nav=",b.get("_last_nav_block",{}),
			" bad_water=",b.get("_bad_water",[])," rejections=",b.get("_boat_rejections",[]))
		return
	if inland:
		var resume_deadline := Time.get_ticks_msec()+3500
		while b.get("ai_directive",{}).get("state")=="SUSPENDED" and Time.get_ticks_msec()<resume_deadline:
			Manager.PlanManager.sync(mgr,b,Time.get_ticks_msec())
			await process_frame
		check(b.get("ai_directive",{}).get("state")=="RUNNING" and b.ai_directive.plan_id==plan_id,
			"The same exploration plan resumes after its real water preparation")
	var boat_id:=str(b.get("_boat_journey",{}).get("boat_id",""))
	var vessel=world.east_boats.get(boat_id)
	check(vessel!=null and boat_id!="eastsail","A rowboat within the water budget is selected: "+boat_id)
	if vessel==null:
		return
	var crossed:=await route(mgr,b,goal,vessel,420,inland)
	check(crossed,"The same bot rows across and reaches the selected island POI")
	check(not mgr._is_goal_blacklisted(b,goal) and not mgr._is_poi_unreachable(b,str(pick.get("id",""))),
		"The completed crossing leaves no unreachable veto")
	if inland and crossed:
		var home: Vector3=b["_boat_journey"]["home"]
		for step in 4000:
			mgr._tick_bot(b,.05)
			vessel._physics_process(.05)
			if b.get("_boat_journey",{}).get("returning",false):
				break
			if step%100==0:
				await physics_frame
		check(b.get("_boat_journey",{}).get("returning",false),"The visit retains its return journey")
		check(await route(mgr,b,home,vessel,420,true),"The inland explorer completes the return with survival active")
		check(float(b.health)>0 and float(b.thirst)>35 and vessel.occupant==0 and vessel.reserved_by==0,
			"The explorer returns alive with water remaining and releases the boat")

func check_unprepared_trip(mgr, b: Dictionary, world) -> void:
	var boat=world.east_boats["east4"]
	boat.set_physics_process(false)
	boat.set_process(false)
	var home:=Vector3(470,0,530)
	home.y=mgr._ground_y(home.x,home.z)
	b.proxy.global_position=home
	b["pos"]=home
	b.proxy.set_meta("saved_inventory",[
		{"name":"Botella de plastico","type":"misc","quantity":1,"weight":.1},
		{"name":"Lata de guiso","type":"food","quantity":2,"use_value":35.0,"weight":.5}])
	var hydrated := "--hydrated" in OS.get_cmdline_user_args()
	var initial_thirst := 96.0 if hydrated else 75.0
	b["thirst"]=initial_thirst
	b["hunger"]=100.0
	b["health"]=100.0
	b.vstats.thirst=initial_thirst
	b.vstats.hunger=100.0
	b.vstats.sleep=100.0
	var goal: Vector3=Coast.SALT_ISLAND if hydrated else Coast.CAY
	if hydrated:
		for other in world.east_boats.values():
			if other != boat and not other.has_meta("towed_by_large"):
				other.reserved_by = 999
		check(mgr.boat_travel._trip_hydration_needed(b, boat, 2) > 100,
			"La travesía larga necesita agua embotellada incluso con el cuerpo al máximo")
	goal.y=mgr._ground_y(goal.x,goal.z)
	check(not mgr.boat_travel.can_visit(mgr,b,goal),"Strict admission refuses a bot short of total provisions")
	check(mgr.boat_travel.can_visit(mgr,b,goal,true),"Prepared feasibility keeps the same island pickable")
	if hydrated:
		# A previous failed expedition to another island must not spend this
		# island's attempts. The same island becomes eligible after cooldown.
		var now := Time.get_ticks_msec()
		b["_boat_water_retries"] = {1:{"count":2,"until":now + 300000},2:{"count":2,"until":now + 300000}}
		check(not mgr.boat_travel._prepare_for_crossing(mgr,b,goal),"El mismo destino respeta el límite de reintentos")
		b["_boat_water_retries"][2]["until"] = now - 1
	mgr.boat_travel.travel(mgr,b,goal,.05)
	var leg: Dictionary=b.get("_trip_water_leg",{})
	check(bool(leg.get("boat_prep",false)) and leg.get("pos") is Vector3,
		"Refusal triggers the preparation leg instead of dropping the goal: "+str(leg))
	check(leg.has("pos") and mgr.boat_travel.navigation.island_at(leg.pos) == 0,
		"Busca agua en tierra firme antes de embarcar, aunque una bomba isleña esté más cerca")
	# The mechanism chain under test: refusal → preparation walk → drink →
	# refilled bottle → strict admission now passes → journey creation. The
	# long approach walk, boarding, rowing and landing are existing machinery
	# covered by the explore-coast and normal modes of this regression.
	var drank:=false
	var refilled:=false
	var admitted_after:=false
	var journey_started:=false
	for step in 4000:
		if b.get("_boat_journey",{}).is_empty():
			b["explore_target"]=goal
		mgr._tick_bot(b,.05)
		boat._physics_process(.05)
		drank=drank or float(b.get("thirst",0.0))>=99.0
		for it in b.proxy.get_meta("saved_inventory",[]):
			if it is Dictionary and str(it.get("name",""))=="Botella de agua llena":
				refilled=true
		if float(b.get("thirst",0.0))>=99.0 and mgr.boat_travel.can_visit(mgr,b,goal):
			admitted_after=true
		if not b.get("_boat_journey",{}).is_empty():
			journey_started=true
			break
		if step%200==0:
			print("PREP t=%.1f act=%s pos=%s thirst=%.1f leg=%s journey=%s" %
				[step*.05,str(b.get("_act")),b.proxy.global_position,float(b.get("thirst",0.0)),
				not b.get("_trip_water_leg",{}).is_empty(),str(b.get("_boat_journey",{}).get("stage",""))])
		if step%100==0:
			await physics_frame
	print("PREP_END pos=",b.proxy.global_position," thirst=",b.get("thirst")," leg=",b.get("_trip_water_leg",{}),
		" journey=",b.get("_boat_journey",{})," inv=",b.proxy.get_meta("saved_inventory",[]))
	check(drank,"Preparation walks to fresh water and drinks the body full")
	check(refilled,"The same drink refills the carried empty bottle")
	check(admitted_after,"Strict admission passes once the bot is watered")
	check(journey_started,"The crossing itself starts after preparing (no human ordering)")

func check_depot_loot(mgr, b: Dictionary, world) -> void:
	b.proxy.global_position=Coast.Military.DEPOT.pos+Vector3(-6,.03,0)
	b["pos"]=b.proxy.global_position
	b["sense_t"]=0.0
	b.proxy.set_meta("saved_inventory",[])
	# Keep actual pickups and geometry, isolating the depot's supplies so the
	# bot does not choose a rifle in a neighbouring tent instead.
	var supplies: Array=[]
	for entry in world._dropped_items:
		if str(entry.get("id","")).begins_with("coast_depot_") \
				or str(entry.get("id","")) in ["coast_tool_0","coast_tool_1"]:
			supplies.append(entry)
	world._dropped_items=supplies.duplicate()
	var food:=false
	var water:=false
	var stays_on_floor:=true
	for step in 1800:
		var previous_y: float=b.proxy.global_position.y
		mgr._tick_bot(b,.05)
		stays_on_floor=stays_on_floor and absf(b.proxy.global_position.y-previous_y)<.6 \
			and b.proxy.global_position.y<Coast.Military.DEPOT.pos.y+1.0
		for entry in supplies:
			if world.is_action_depleted(str(entry.id)):
				food=food or entry.type=="food"
				water=water or entry.type=="water"
		if food and water: break
		if step%100==0: await physics_frame
	check(food and water,"Walks into the depot and physically collects food and water from shelves")
	check(stays_on_floor,"Depot approach stays on the floor instead of jumping onto the roof")
	check(mgr._bot_has_drink(b.proxy),"Collected shelf water reaches the inventory")
	if not food or not water:
		print("DEPOT_BLOCK pos=",b.proxy.global_position," act=",b.get("_act")," selected=",b.get("_s_loot",{}))
		print("DEPOT_INV ",b.proxy.get_meta("saved_inventory",[]))
		for entry in supplies:
			var p: Vector3=mgr._loot_entry_pos(entry)
			var q:=PhysicsRayQueryParameters3D.create(b.proxy.global_position+Vector3.UP*1.2,p+Vector3.UP*.15,5)
			var hit: Dictionary=world.get_world_3d().direct_space_state.intersect_ray(q)
			print("DEPOT_ITEM ",entry.id," taken=",world.is_action_depleted(str(entry.id)),
				" wall=",mgr._wall_between(b.proxy.global_position,p),
				" ray=",hit.get("collider")," forbidden=",mgr._is_goal_blacklisted(b,p))

func check_arrival_loot(mgr, b: Dictionary, world, boat) -> void:
	var goal: Vector3=Coast.CAY
	goal.y=mgr._ground_y(goal.x,goal.z)
	b["equip_mission"]=false
	mgr.boat_travel.travel(mgr,b,goal,.05)
	for step in 6000:
		mgr.boat_travel.tick(mgr,b,.05)
		boat._physics_process(.05)
		if b.get("_boat_journey",{}).get("stage")=="ashore":
			break
		if step%100==0: await physics_frame
	check(b.get("_boat_journey",{}).get("stage")=="ashore","Exploring visitor really disembarks on the cay")
	var all_drops: Array=world._dropped_items
	var island_gear: Array=[]
	for entry in all_drops:
		if str(entry.get("id","")).begins_with("coast_cay_base_tent_") and entry.get("type")=="weapon_rifle":
			island_gear.append(entry)
	world._dropped_items=island_gear
	var pick: Dictionary=mgr._find_nearby_valuable_loot(b,120.0)
	check(not pick.is_empty(),"A visitor on the beach finds reachable loot on the raised base yard")
	world._dropped_items=all_drops
	if pick.is_empty():
		return
	var chosen_pos: Vector3=mgr._loot_entry_pos(pick)
	check(mgr.boat_travel.navigation.island_at(chosen_pos)==1,"The arrival search stays on the current island")
	check(not b.get("equip_mission",false),"Exploration needs no forced equipment mission to loot")
	b["sense_t"]=0.0
	var collected:=false
	for step in 4000:
		mgr._tick_bot(b,.05)
		boat._physics_process(.05)
		if not mgr._bot_usable_gun(b.proxy).is_empty() or mgr._bot_item_count(b.proxy,"Fusil de asalto")>0 \
				or mgr._bot_item_count(b.proxy,"Rifle francotirador")>0:
			collected=true
			break
		if step%400==0:
			print("ISLAND_LOOT act=",b.get("_act")," pos=",b.proxy.global_position,
				" selected=",b.get("_s_loot",{}).get("id"))
		if step%100==0: await physics_frame
	check(collected,"Normal decisions walk into the base and collect useful island equipment")
	var consumed:=0
	for entry in island_gear:
		if world.is_action_depleted(str(entry.id)): consumed+=1
	check(consumed>0,"Collected gear depletes its real world pickup")
	var before_return: int=world._depleted_action_ids.size()
	b["health"]=40.0
	var stats: SurvivalStats=b.get("vstats")
	if stats!=null: stats.health=40.0
	mgr.boat_travel.tick(mgr,b,.05)
	check(bool(b.get("_boat_journey",{}).get("returning",false)) and mgr._bot_island_visit(b)==0,
		"Survival danger stops the island loot visit and requests return")
	check(world._depleted_action_ids.size()==before_return,"The safety interruption collects no extra loot")
	b["health"]=100.0
	if stats!=null: stats.health=100.0
	var home:=Vector3(450,mgr._ground_y(450,690),690)
	var back:=await route(mgr,b,home,boat,360,true)
	check(back and boat.reserved_by==0 and boat.occupant==0,"A loaded visitor returns and releases the boat")

func check_unprovisioned_trip(mgr, b: Dictionary, world) -> void:
	var boat=world.east_boats["east2"]
	boat.set_physics_process(false)
	boat.set_process(false)
	var home:=Vector3(496,0,-430)
	home.y=mgr._ground_y(home.x,home.z)
	b.proxy.global_position=home
	b["pos"]=home
	b.proxy.set_meta("saved_inventory",[])
	b.vstats.thirst=100.0
	b.vstats.hunger=100.0
	b.vstats.sleep=100.0
	var goal: Vector3=Coast.NORTH_ISLAND
	goal.y=mgr._ground_y(goal.x,goal.z)
	var allowed: bool=mgr.boat_travel.can_visit(mgr,b,goal)
	check(allowed,"A hydrated bot can scout a nearby island without owning a bottle")
	b.proxy.set_meta("saved_inventory",[{"name":"Botella de plastico","type":"misc","quantity":1,"weight":.1}])
	check(mgr.boat_travel.can_visit(mgr,b,goal)==allowed,"An empty bottle supplies no extra drinking reserve")
	b.proxy.set_meta("saved_inventory",[])
	b["thirst"]=70.0
	check(not mgr.boat_travel.can_visit(mgr,b,goal),"Insufficient round-trip hydration keeps the bot ashore")
	b["thirst"]=100.0
	check(not mgr.boat_travel.can_visit(mgr,b,Coast.SALT_ISLAND),"A long crossing still requires carried water")
	# Presupuesto provisionado: el agua embotellada suma al total del viaje.
	# Una sola botella (45) no alcanza para Salt, pero si para Norte con sed
	# media; dos botellas ya abren el cruce largo. Y un sorbo suelto ya no
	# desactiva el calculo: el presupuesto se aplica siempre.
	b["thirst"]=55.0
	b.proxy.set_meta("saved_inventory",[{"name":"Botella de agua llena","type":"water","quantity":1,"use_value":45.0,"weight":.5}])
	check(not mgr.boat_travel.can_visit(mgr,b,Coast.SALT_ISLAND),"One bottle cannot waive the long-crossing budget")
	check(mgr.boat_travel.can_visit(mgr,b,goal),"Body plus one full bottle covers the short crossing")
	# El presupuesto incluye el paseo hasta el embarque: para la isla larga el
	# bot esta en la playa de en frente, no a 900 m al norte. Con dos
	# recipientes llenos el cruce largo se abre; sin ellos queda vetado.
	var south_home:=Vector3(496,0,470)
	south_home.y=mgr._ground_y(south_home.x,south_home.z)
	b.proxy.global_position=south_home
	b["pos"]=south_home
	check(not mgr.boat_travel.can_visit(mgr,b,Coast.SALT_ISLAND),"The long crossing stays shut without carried water")
	b.proxy.set_meta("saved_inventory",[
		{"name":"Botella de agua llena","type":"water","quantity":1,"use_value":45.0,"weight":.5},
		{"name":"Cantimplora","type":"water","quantity":1,"use_value":55.0,"weight":.7}])
	check(mgr.boat_travel.can_visit(mgr,b,Coast.SALT_ISLAND),"Two full containers open the long crossing")
	b.proxy.global_position=home
	b["pos"]=home
	b["thirst"]=10.0
	check(not mgr.boat_travel.can_visit(mgr,b,goal),"A dehydrated body cannot depart even provisioned")
	b["thirst"]=100.0
	b.proxy.set_meta("saved_inventory",[])
	b["health"]=50.0
	check(not mgr.boat_travel.can_visit(mgr,b,goal),"A healthy water budget never overrides low health")
	b["health"]=100.0
	b.vstats.sleep=20.0
	check(not mgr.boat_travel.can_visit(mgr,b,goal),"Exhausted bots still cannot sail")
	b.vstats.sleep=100.0
	if not allowed:
		return
	mgr.boat_travel.travel(mgr,b,goal,.05)
	var arrived:=await route(mgr,b,goal,boat,400,true)
	check(arrived,"Actual survival and rowing ticks reach the island without carried drinks")
	if not arrived:
		return
	for step in 4000:
		mgr._bot_survival_tick(b,.05)
		mgr.boat_travel.tick(mgr,b,.05)
		boat._physics_process(.05)
		if b.get("_boat_journey",{}).get("returning",false):
			break
		if step%100==0: await physics_frame
	check(b.get("_boat_journey",{}).get("returning",false),"The visit ends while hydration still covers the return")
	check(await route(mgr,b,home,boat,400,true),"Unprovisioned visitor returns to the mainland with survival active")
	check(float(b.thirst)>35 and float(b.health)>0,"The real round trip leaves a drinking reserve")
	check(boat.occupant==0 and boat.reserved_by==0,"Return releases the boat for another actor")
	check(mgr._bot_container_count(b.proxy)==0,"Travel does not grant bottles or water")

func check_fishing_and_survival(mgr, b: Dictionary, boat) -> void:
	print("FISHING_BOAT ",boat.boat_id)
	var berth: Vector3=boat.global_position
	b.proxy.global_position=boat.find_exit_position().position
	b["pos"]=b.proxy.global_position
	b["_boat_retry_until"]=0
	b["fish_cd"]=0.0
	b["hunger"]=100.0
	b["thirst"]=100.0
	b["equip_mission"]=false
	b.proxy.set_meta("saved_inventory",[{"name":"Caña de pescar","type":"tool_fishing","quantity":1,
		"weight":.5,"durability":12.0,"max_durability":12.0}])
	if boat.boat_id=="east":
		check(mgr.boat_travel.fishing_shore(mgr,b)!=Vector3.INF,"Dry coastal fishing position is independent of drinking water")
		var pilot := b.duplicate()
		pilot["_flight_journey"] = {"stage": "ashore"}
		check(not mgr.boat_travel.try_fishing_trip(mgr, pilot), "A pilot ashore cannot start a second journey by boat")
	check(mgr._bot_try_fish(b,.05) and b.has("_boat_journey"),"Normal fishing decision chooses an available nearby boat")
	var stood:=false
	var spent_rod:=false
	var restored_mid_sea:=false
	seed(1)
	for step in 2200:
		mgr.boat_travel.tick(mgr,b,.05)
		boat._physics_process(.05)
		stood=stood or boat.occupant_standing
		if boat.occupant==901 and boat.global_position.distance_to(berth)>8 and not restored_mid_sea:
			var before: Vector3=boat.global_position
			var save: Dictionary=boat.save_state()
			var hp: float=b.vstats.health
			b.vstats.wetness=0.0
			b.proxy.set_meta("saved_extra",{})
			mgr._bot_survival_tick(b,1.0)
			check(b.vstats.wetness==0.0 and b.vstats.health>=hp,"A seated bot stays dry and takes no immersion damage")
			boat.occupant=0
			boat.reserved_by=0
			b.erase("_boat_journey")
			b.proxy.position=Vector3.ZERO
			boat.restore_state(JSON.parse_string(JSON.stringify(save)))
			mgr.boat_travel.restore_pending(mgr)
			check(boat.occupant==901 and boat.global_position.distance_to(before)<.01 \
				and b.proxy.global_position.distance_to(boat.global_position)<.01,"Restore in open sea reattaches the live bot without teleporting the boat")
			restored_mid_sea=true
		for item: Dictionary in b.proxy.get_meta("saved_inventory",[]):
			if str(item.get("type",""))=="tool_fishing":
				spent_rod=spent_rod or float(item.get("durability",12))==9
		if not b.has("_boat_journey"):
			break
		if step%100==0:
			await physics_frame
	if not stood or not spent_rod:
		print("FISH_INCOMPLETE boat=",boat.global_position," speed=",boat.speed,
			" journey=",b.get("_boat_journey",{})," state=",b.get("_fish_state",{}))
	check(stood and spent_rod,"Bot stands, waits for a bite and pays the normal rod durability cost")
	check(mgr._bot_item_count(b.proxy,"Pez crudo")==1,"Seeded real fishing catch adds one fish to inventory")
	check(boat.occupant==0 and boat.reserved_by==0 and not b.has("_boat_journey"),
		"Fishing trip returns to dry shore and releases the boat")
	b["_boat_retry_until"]=0
	b["thirst"]=35.0
	check(not mgr.boat_travel.can_visit(mgr,b,Coast.CAY),"A thirsty bot does not embark on an island expedition")
	b["thirst"]=100.0

## The live cay return left a bot at the shore until sleep reached zero.
## Preserve the surrounding boats and run the complete decision/physics loop.
func check_stranded_return(mgr, b: Dictionary, world, boat) -> void:
	var home := Vector3(495, mgr._ground_y(495, 690), 690)
	boat.restore_state({"x": 697.5624, "z": 690.0251, "yaw": 1.6110})
	world.east_boats.easttender.restore_state({"x": 690.4807, "z": 681.4276, "yaw": 1.9735})
	world.east_boats.eastlarge.restore_state({"x": 670.5581, "z": 686.0123, "yaw": 2.7819})
	await physics_frame
	await physics_frame
	b.proxy.global_position = Vector3(700.8, .4, 686.3)
	b["pos"] = b.proxy.global_position
	b.vstats.sleep = 55.0
	b.vstats.energy = 100.0
	b.vstats.body_temperature = 36.6
	check(mgr.boat_travel.travel(mgr, b, home, .05), "An island survivor can plan a fresh mainland return")
	check(mgr.boat_travel.navigation.island_at(b.get("_boat_journey", {}).get("home", Vector3.INF)) == 0,
		"A fresh return keeps its destination on the mainland")
	var returned := false
	for step in 3600:
		mgr._tick_bot(b, .05)
		boat._physics_process(.05)
		if step % 600 == 0:
			print("STRANDED_RETURN t=", step * .05, " actor=", b.proxy.global_position,
				" boat=", boat.global_position, " aboard=", boat.occupant,
				" stage=", b.get("_boat_journey", {}).get("stage", "land"),
				" act=", b.get("_act"), " sleep=", b.vstats.sleep,
				" path=", b.get("_boat_journey", {}).get("path_index"),
				" stalled=", b.get("_boat_journey", {}).get("stalled"))
		if not b.has("_boat_journey"):
			returned = boat.occupant == 0 and b.proxy.global_position.distance_to(home) < 18.0 \
				and world.get_sea_walk_depth_at(b.proxy.global_position) <= .05
			break
		if step % 100 == 0:
			await physics_frame
	check(returned and b.health > 0, "The stranded cay return reaches dry mainland instead of circling the shore")
	if not returned:
		print("STRANDED_RETURN_FINAL actor=", b.proxy.global_position, " boat=", boat.global_position,
			" trip=", b.get("_boat_journey", {}), " rejection=", b.get("_boat_last_rejection", {}))
		return
	b["_boat_retry_until"] = 0
	boat.restore_state({"x": 697.5624, "z": 690.0251, "yaw": 1.6110})
	b.proxy.global_position = Vector3(700.8, .4, 686.3)
	b["pos"] = b.proxy.global_position
	b.vstats.sleep = 55.0
	check(mgr.boat_travel.travel(mgr, b, home, .05), "The next shore return can be prepared")
	b.vstats.sleep = 4.0
	var rested := false
	var boarded_tired := false
	for step in 1200:
		mgr._tick_bot(b, .1)
		boat._physics_process(.1)
		rested = rested or bool(b.get("sleeping", false))
		boarded_tired = boarded_tired or (boat.occupant == int(b.bot_id) and b.vstats.sleep < 12.0)
		if rested and b.vstats.sleep >= 12.0:
			break
		if step % 50 == 0:
			await physics_frame
	check(rested and b.vstats.sleep >= 12.0 and b.health > 0 and not boarded_tired,
		"An exhausted island survivor sleeps before boarding and recovers without canceling the return")
	var trip: Dictionary = b.get("_boat_journey", {})
	check(not trip.is_empty(), "Rest preserves the pending mainland return")
	trip["stage"] = "dock_exit"
	check(not mgr.boat_travel.tick(mgr, b, .05) and not b.has("_boat_journey"),
		"An island cannot retain a stale mainland pier walk-off")

func check_safety_return(mgr, b: Dictionary, boat) -> void:
	b["_boat_retry_until"]=0
	b.proxy.global_position=boat.find_exit_position().position
	b.proxy.set_meta("saved_inventory",[{"name":"Botella de agua","type":"water","quantity":1,"use_value":35.0,"weight":.6}])
	check(mgr.boat_travel.travel(mgr,b,Coast.CAY,.05),"Prepared bot starts another expedition")
	for step in 1400:
		mgr.boat_travel.tick(mgr,b,.05)
		boat._physics_process(.05)
		if boat.global_position.x>565:
			break
	var before: Vector3=boat.global_position
	b["thirst"]=40.0
	b.proxy.set_meta("saved_inventory",[])
	mgr._tick_bot(b,.05)
	check(bool(b.get("_boat_journey",{}).get("safety_return",false)) \
		and boat.occupant==901 and boat.global_position.distance_to(before)<.3,
		"Full decision loop turns back for thirst while keeping the bot aboard")
	var reasons: Array=preload("res://scripts/bot_ai/BotInterruptionManager.gd").reasons(b,{"action":"explore"})
	check(reasons.has("recovery"),"Safety crossing suspends the strategic plan instead of teaching a navigation failure")
	var return_save: Dictionary=boat.save_state()
	b.erase("_boat_journey")
	boat.occupant=0
	boat.reserved_by=0
	boat.restore_state(JSON.parse_string(JSON.stringify(return_save)))
	mgr.boat_travel.restore_pending(mgr)
	check(boat.occupant==901 and bool(b.get("_boat_journey",{}).get("returning",false)),
		"Restore during the return keeps the homeward destination and seat")
	var returned:=false
	for step in 1800:
		mgr._tick_bot(b,.05)
		boat._physics_process(.05)
		if not b.has("_boat_journey"):
			returned=boat.occupant==0 and mgr.world.get_sea_walk_depth_at(b.proxy.global_position)<.05
			break
		if step%100==0:
			await physics_frame
	check(returned and b.health>0 and b.vstats.wetness==0,"Full survival loop returns to shore alive and dry")
	b["thirst"]=100.0

func check_contention_and_death(mgr, b: Dictionary, boat) -> void:
	var human:=Human.new()
	mgr.world.add_child(human)
	mgr.world.player=human
	human.global_position=boat.find_exit_position().position
	b.proxy.global_position=human.global_position
	b.proxy.set_meta("saved_inventory",[{"name":"Botella de agua","type":"water","quantity":1,"use_value":35.0}])
	boat.request_action(1,"enter")
	var alternate=mgr.boat_travel._pick_boat(mgr,b)
	check(boat.occupant==1 and not boat.reserve_for_bot(901) and is_instance_valid(alternate) \
		and alternate!=boat and alternate.occupant==0,
		"Bot skips the human's occupied boat and finds another dry berth")
	boat._request_times.erase(1)
	boat.request_action(1,"exit")
	b.proxy.global_position=boat.find_exit_position().position
	check(boat.reserve_for_bot(901),"A free boat can be reserved by a nearby live bot")
	boat.request_action(901,"enter")
	boat._request_times.erase(1)
	boat.request_action(1,"enter")
	check(boat.occupant==901,"Human cannot replace the bot occupying the seat")
	b.proxy.set_meta("proxy_dead",true)
	boat._physics_process(.05)
	check(boat.occupant==0 and boat.reserved_by==0,"Bot death releases both seat and reservation")
	mgr.world.player=null
	human.free()
