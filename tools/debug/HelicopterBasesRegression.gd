extends "res://tools/debug/ServerWorldRegression.gd"
## The real terrain, compound walls, trees, city streets and navigation grids.
## No live connection, disk saves, bot memory or external services.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Flights = preload("res://tools/debug/BotFlightRegression.gd")
const H = preload("res://scripts/RescueHelicopter.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const Navigation = preload("res://scripts/bot_ai/BotCoastNavigation.gd")
const West = preload("res://scripts/WestTerrain.gd")
const North = preload("res://scripts/NorthTerrain.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const South = preload("res://scripts/SouthSites.gd")
const DT := .05

class LocalManager extends Flights.TestManager:
	func _ai_provider_key(_provider := -1) -> String: return ""
	func _ai_router_key() -> String: return ""

class RainHUD extends "res://scripts/HUD.gd":
	func hide_countdown() -> void: pass

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	super.check(ok, label)

func run() -> void:
	var world := await generate_world()
	var mgr := LocalManager.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.set_process(false)
	var cay = world.rescue_helicopter
	var summit = world.vessel_by_id(H.SUMMIT_ID)
	var city = world.vessel_by_id(H.CITY_ID)
	check(cay != null and summit != null and city != null and world.helicopters.size() == 7
		and world.vessel_by_id("unknown_helicopter") == null, "Six helicopters and one fixed-wing aircraft, no fallback for unknown IDs")
	if failures == 0:
		check(cay.name == "RescueHelicopter" and cay.position.distance_to(Coast.Military.HELIPAD) < .03,
			"Cayo retains its original spawn and RPC path")
		for heli in world.helicopters.values():
			heli.set_physics_process(false)
			if heli.vehicle_kind=="cessna":
				check(heli._rotor_disc==null and heli._exit_point().is_finite(),"Usable apron without a rotor disc")
				continue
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
		if "--autonomous" in OS.get_cmdline_user_args():
			_autonomous(world, mgr, [city_gate, peak_gate])
		elif "--west" in OS.get_cmdline_user_args():
			_west(world, mgr, [city_gate, peak_gate])
			if failures == 0:
				_wet_pilot(world, summit)
		elif "--dam" in OS.get_cmdline_user_args() or "--observatory" in OS.get_cmdline_user_args() or "--vega" in OS.get_cmdline_user_args():
			# A helicopter parked by a previous expedition must return to
			# Valdebruma, not fly the Cima approach backwards.
			var pad: Vector3 = summit.scan_landing(West.POWER+West.PAD,8.0,0.0,true)
			check(pad.is_finite(),"Usable departure pad by the dam")
			if pad.is_finite():
				summit.restore_state({"pos":[pad.x,pad.y,pad.z]})
				await physics_frame
				check(summit.position.distance_to(pad)<.1,"Restore the parked helicopter at Valdebruma")
				await _survey_roundtrip(world, mgr, pad+Vector3(6,0,4), true)
		elif "--north" in OS.get_cmdline_user_args() or "--mine" in OS.get_cmdline_user_args():
			await _survey_roundtrip(world, mgr, peak_gate, "--mine" in OS.get_cmdline_user_args())
		elif "--routes" in OS.get_cmdline_user_args():
			_routes(world, mgr, [city_gate, peak_gate])
		else:
			_bot_flights(world, mgr, [peak_gate, city_gate])
			_legacy_and_wreck(world)
	world.free()
	await process_frame
	print("HELICOPTER_BASE_ERRORS=", failures)
	quit(int(failures > 0))

func _explorer(mgr: SurvivorBotManager, index: int, start: Vector3) -> Dictionary:
	mgr._spawn_bot(mgr.BOT_CONFIGS[index])
	var b: Dictionary = mgr.bots[901 + index]
	b.proxy.global_position = start
	b.pos = start
	b.camp_spot = start
	for key in ["thirst", "hunger", "health"]:
		b[key] = 100.0
		b.vstats.set(key, 100.0)
	b.vstats.sleep = 100.0
	b.vstats.energy = 100.0
	return b

func _autonomous(world: World, mgr: SurvivorBotManager, starts: Array) -> void:
	# No directive, destination, artificial POI list, inventory or boarding
	# command. Run the local advisor, survival, whole-map picker and physics.
	mgr.boat_travel.navigation.prepare(world)
	var fleet := [world.helicopters[H.CITY_ID], world.helicopters[H.SUMMIT_ID]]
	var pads := [fleet[0].position, fleet[1].position]
	var visits := {}
	var walked := {}
	var returns := {}
	for i in fleet.size():
		_explorer(mgr, i, starts[i])
	for step in 8000:
		if step % 100 == 0:
			mgr._ai_next_at.clear() # One local review per ten simulated seconds.
		mgr.tick(.1)
		for i in fleet.size():
			var heli: H = fleet[i]
			heli._physics_process(.1)
			var b: Dictionary = mgr.bots[901 + i]
			var trip: Dictionary = b.get("_flight_journey", {})
			if trip.get("stage") == "ashore" and trip.aircraft_id == heli.boat_id:
				if not visits.has(i):
					var island := Navigation.island_at(b.pos)
					check(island > 0 and island == Navigation.island_at(trip.destination) and heli.landed
						and heli.occupant == 0 and heli.reserved_by == 0 and not b.has("_boat_journey"),
						"%s chose %s, landed and released its pilot on island %d" % [heli.name, trip.destination, island])
					visits[i] = b.pos
				if b.pos.distance_to(visits[i]) > 3.0:
					walked[i] = true
			elif visits.has(i) and trip.is_empty() and not returns.has(i):
				check(heli.landed and heli.position.distance_to(pads[i]) < 3.0 and heli.health == H.MAX_HEALTH
					and heli.occupant == 0 and heli.reserved_by == 0 and not b.proxy.get_meta("proxy_dead", false)
					and not b.has("_flight_last_rejection"), "%s returned to its own pad at %.1fs" % [heli.name, step * .1])
				returns[i] = true
		if returns.size() == fleet.size():
			break
	check(walked.size() == 2 and returns.size() == 2,
		"Both survivors explored on foot and completed their trips: walks=%s returns=%s" % [walked, returns])

func _west(world: World, mgr: SurvivorBotManager, starts: Array) -> void:
	world.day_cycle = DayNightCycle.new()
	world.add_child(world.day_cycle)
	world.day_cycle.set_process(false)
	world.day_cycle.time_of_day = 12.0
	for i in starts.size():
		var heli: H = world.helicopters[[H.CITY_ID, H.SUMMIT_ID][i]]
		var pad := heli.position
		var b := _explorer(mgr,i,starts[i])
		# After scouting the islands, the ordinary picker should discover
		# western clearings without a boat at the departure base.
		for poi in mgr._explore_pois():
			if Navigation.island_at(poi.pos) > 0:
				b._mem.visited.append(mgr._poi_id(poi))
		var pick := mgr._ai_pick_poi(b,["wild"],[],false)
		check(pick.get("pos",Vector3.INF).x < GameConst.WEST_SEAM,
			"%s considers the west after visiting the islands: %s" % [heli.name,pick])
		b.vstats.sleep = 38.0
		check(not mgr.flight_travel.can_reach_from_pad(mgr,b,pad,West.LANDING),
			"Do not commit a tired pilot to the reservoir round trip")
		b.vstats.sleep = 100.0
		b.thirst = 68.0
		check(not mgr.flight_travel.can_reach_from_pad(mgr,b,pad,West.LANDING),
			"Budget the flight back from the reservoir")
		for goal: Vector3 in West.SITES:
			b.erase("_flight_retry_until")
			b.erase("_flight_last_rejection")
			b._act = "explore"
			b.explore_target = goal
			b.health = 100.0
			b.hunger = 100.0
			b.thirst = 100.0
			b.vstats.sleep = 100.0
			b.vstats.energy = 100.0
			b.vstats.body_temperature = 36.6
			mgr._move_bot_towards(b,goal,3.5,.1,"walk")
			var visited := false
			var elapsed := 0.0
			var landing := Vector3.INF
			var last_stage := ""
			var reloaded := false
			while b.has("_flight_journey") and elapsed < 1050:
				mgr._tick_bot(b,.1)
				heli._physics_process(.1)
				elapsed += .1
				var stage: String = b.get("_flight_journey",{}).get("stage","done")
				if "--trace" in OS.get_cmdline_user_args() and (stage != last_stage or int(elapsed * 10) % 200 == 0):
					var reason := mgr.flight_travel._unsafe_reason(mgr,b,true) if stage == "ashore" else ""
					print("WEST AIR %.1f %s %s heli=%s bot=%s water=%.1f sleep=%.1f safety=%s" %
						[elapsed,stage,b._act,heli.position,b.pos,b.thirst,b.vstats.sleep,reason])
				last_stage = stage
				if stage == "ashore":
					if not landing.is_finite():
						landing = heli.position
					if not reloaded and goal == West.LANDING:
						var saved := mgr.flight_travel.save_journey(mgr,heli)
						var before: Vector3 = b.proxy.position
						b.erase("_flight_journey")
						b.proxy.position = pad
						heli.pending_bot_restore = saved
						mgr.flight_travel.restore_pending(mgr)
						check(b.proxy.position.distance_to(before) < .01 and heli.reserved_by == 0
							and b.get("_flight_journey",{}).get("destination") == goal, "Restore the pilot ashore, not on the pad")
						reloaded = true
					visited = visited or b.proxy.position.distance_to(goal) < 4.0
			check(visited and landing.distance_to(goal+West.PAD) < 3 and mgr._is_pos_already_visited(b,goal)
					and not b.has("_flight_journey") and heli.position.distance_to(pad) < 3 and heli.landed
					and b.pos.is_equal_approx(b.proxy.global_position) and b.pos.distance_to(heli.position) < 4
					and b.explore_target == Vector3.INF and (goal != West.LANDING or reloaded)
					and heli.health == H.MAX_HEALTH and heli.occupant == 0 and heli.reserved_by == 0 and b.thirst > 0 and b.health >= 65,
				"%s visits %s and returns in %.1fs: landing=%s end=%s bot=%s thirst=%.1f rejection=%s" %
				[heli.name,goal,elapsed,landing,heli.position,b.pos,b.thirst,b.get("_flight_last_rejection",{})])
			if not visited or not heli.landed or heli.position.distance_to(pad) > 3:
				return


func _survey_roundtrip(world: World, mgr: SurvivorBotManager, start: Vector3, mine: bool) -> void:
	var heli: H = world.helicopters[H.SUMMIT_ID]
	var pad := heli.position
	var b := _explorer(mgr,1,start)
	var goal := Pass.MINE+Pass.LEVELS[0] if mine else Vector3(North.REFUGE.x,0,North.REFUGE.y)
	var high := "--observatory" in OS.get_cmdline_user_args()
	var airport := "--vega" in OS.get_cmdline_user_args()
	if high:
		goal = Pass.High.OBSERVATORY
	if airport:
		goal = South.TERMINAL
	goal.y = world._get_ground_height(goal)
	b._act = "explore"
	b.explore_target = goal
	b.vstats.body_temperature = 36.6
	mgr._move_bot_towards(b,goal,3.5,.1,"walk")
	check(b.has("_flight_journey"),"Survey destination engages the helicopter from %s: %s" % [pad,goal])
	var visited := false
	var from_dam := West.contains(pad) and not airport
	var dam_pass := [false,false]
	var easternmost := pad.x
	var elapsed := 0.0
	var landing := Vector3.INF
	var highest := 0.0
	var cruise_target := 0.0
	var last_stage := ""
	var physics_ticks := 0
	var real_frames := "--real-frames" in OS.get_cmdline_user_args()
	while b.has("_flight_journey") and elapsed < 900:
		mgr._tick_bot(b,.1)
		heli._physics_process(.1)
		physics_ticks += 1
		elapsed += .1
		if real_frames and physics_ticks % 100 == 0:
			# Exercise the production physics step as well as the accelerated
			# simulation. This is the mixture that once exposed a native crash.
			await physics_frame
		highest = maxf(highest,heli.position.y)
		var trip: Dictionary = b.get("_flight_journey",{})
		var stage: String = trip.get("stage","done")
		if from_dam and stage == "cruise":
			easternmost = maxf(easternmost,heli.position.x)
			var gate: Vector3 = Pass.AIR_GATES[-1]
			if Vector2(heli.position.x-gate.x,heli.position.z-gate.z).length() < 32.0:
				dam_pass[int(trip.returning)] = true
		if stage == "cruise" and cruise_target == 0.0:
			cruise_target = float(trip.get("cruise_alt",0.0))
		if stage != last_stage:
			print(("SOUTH" if airport else "NORTH")+" AIR %.1f stage=%s heli=%s bot=%s" % [elapsed,stage,heli.position,b.pos])
			last_stage = stage
		if stage == "ashore":
			# A subsequent island visit must not replace the surveyed touchdown.
			if not landing.is_finite():
				landing = heli.position
			visited = visited or b.proxy.position.distance_to(goal) < (3.0 if mine else 8.0)
	var clearing := Pass.LANDING if mine else Vector3(North.LANDING.x,0,North.LANDING.y)
	if high:
		clearing = Pass.High.LANDING
	if airport:
		clearing = South.Roads.AIRPAD
	if from_dam:
		check(dam_pass[0] and dam_pass[1] and easternmost < Pass.LANDING.x+40,
			"Both legs cross the dam saddle without a detour to Cima: %s, east %.1f" % [dam_pass,easternmost])
	check(visited,"The pilot reaches the actual destination on foot: "+str(goal))
	check(landing.is_finite() and Vector2(landing.x-clearing.x,landing.z-clearing.z).length() < 8.0,
		"Autopilot lands in the clearing: "+str(landing))
	check(highest <= H.ALTITUDE_LIMIT + .1 and cruise_target <= 150.0 and highest < cruise_target + 3.0,
		"Flight stays below the existing ceiling without skimming the rim (max %.1f, cruise %.1f)" % [highest,cruise_target])
	check(not b.has("_flight_journey") and heli.landed and heli.position.distance_to(pad) < 3.0
		and heli.occupant == 0 and heli.reserved_by == 0 and heli.health == H.MAX_HEALTH
		and b.pos.is_equal_approx(b.proxy.global_position) and b.thirst > 0.0 and b.health >= 65.0,
		"Autopilot completes the round trip in %.1fs: heli=%s bot=%s rejection=%s" %
		[elapsed,heli.position,b.pos,b.get("_flight_last_rejection",{})])

func _wet_pilot(world: World, heli: H) -> void:
	# Reproduce the rainy ford-to-flight sequence with a human, not a bot.
	var pilot := Fixtures.TestPlayer.new()
	world.add_child(pilot)
	world.player = pilot
	pilot.position = heli.to_global(H.EXIT_DOORS[1])
	pilot.inventory.add_item(Item.create("Chaqueta de piel", "clothing", 1.8))
	var jacket: Item = pilot.inventory.items.back()
	pilot.equip_clothing(jacket.item_name, Color.TRANSPARENT, jacket)
	pilot.apply_precipitation_wetness(1.5)
	pilot.stats.body_temperature = 35.1
	pilot.stats.health = 55.0
	var wet := jacket.wetness
	world.hud = RainHUD.new()
	world.hud._real_weather_code = 81
	world.hud._real_rain = 3.0
	world.hud._real_temp_parsed = 10.0
	world._tick_weather(2.0)
	check(heli.try_board(1) and pilot._rain_wetting, "Wet player boards at Cima")
	var pad := West.LANDING + West.PAD
	var target := Vector3(heli.position.x, 150, heli.position.z)
	var descending := false
	for i in int(360 / DT):
		if heli.position.y > 148.0 and not descending:
			target = Vector3(pad.x, 150, pad.z)
			descending = heli.position.distance_to(target) < 6.0
		if descending:
			target = pad - Vector3.UP * 1.2
		heli.accept_input(1, heli.autopilot_input(target, descending))
		heli.simulate(DT)
		heli._attach_pilot()
		world._tick_weather(DT)
		pilot._physics_process(DT)
		pilot.stats.tick(DT, false, 10.0, world._player_aboard_weather_cover())
		if pilot.stats.dead or heli.occupant != 1 or pilot.rowing_boat != heli:
			check(false, "Pilot lost during the approach to San Miguel")
			break
		if i == int(140 / DT):
			check(not pilot._rain_wetting and jacket.wetness > 0.0 and jacket.wetness < wet,
				"Rain stays outside and the wet jacket dries gradually in flight")
		if descending and heli.landed:
			break
	check(heli.landed and heli.position.distance_to(pad) < 3.0 and heli.velocity.is_zero_approx()
		and heli.occupant == 1 and pilot.stats.health > 55.0 and pilot.stats.body_temperature > 35.4,
		"Pilot recovers and lands at San Miguel: %s, %.1f C, %.1f HP" %
		[heli.position, pilot.stats.body_temperature, pilot.stats.health])
	heli.request_exit()
	world._tick_weather(2.0)
	check(pilot.rowing_boat == null and pilot.position.distance_to(pad) < 6.0 and pilot._rain_wetting,
		"Rain resumes only after leaving the aircraft at San Miguel")
	world.hud.free()
	world.hud = null

func _routes(world: World, mgr: SurvivorBotManager, starts: Array) -> void:
	for i in starts.size():
		var heli: H = world.helicopters[[H.CITY_ID, H.SUMMIT_ID][i]]
		var pad := heli.position
		var b := _explorer(mgr, i, starts[i])
		var inland := HighMountainZone.BASE_ORIGIN if i == 0 else Vector3(39, 12.66, 750)
		b["_act"] = "explore"
		b.explore_target = starts[i] + Vector3.RIGHT * 75.0
		check(not mgr.flight_travel.travel(mgr, b, b.explore_target, DT), "A local walk does not claim the helicopter")
		b.thirst = 46.0
		b.vstats.thirst = b.thirst
		check(not mgr.flight_travel.can_visit(mgr, b, Coast.NEEDLE_ISLAND)
			and not mgr.flight_travel.travel(mgr, b, Coast.NEEDLE_ISLAND, DT),
			"A survivor without enough water for the return does not depart for Aguja")
		b.thirst = 100.0
		b.vstats.thirst = b.thirst
		var destinations := Coast.INNER.duplicate()
		for j in Coast.Supplies.OUTER.size():
			destinations.append(Coast.Supplies.hut(j))
		for goal: Vector3 in destinations + [inland]:
			b.erase("_flight_retry_until")
			b.erase("_flight_last_rejection")
			b["_act"] = "explore"
			b.explore_target = goal
			var island := Navigation.island_at(goal)
			if island == Coast.ISLANDS.size() or (i == 1 and island == Coast.ISLANDS.size()-1):
				b.proxy.set_meta("saved_inventory",[])
				check(not mgr.flight_travel.can_visit(mgr,b,goal),
					"%s needs a water reserve to return from %s" % [heli.name,goal])
				b.proxy.set_meta("saved_inventory",[
					{"name":"Botella de agua llena","type":"water","quantity":1,"use_value":45.0,"weight":.6}])
			mgr._move_bot_towards(b, goal, 3.5, DT, "walk")
			_finish_leg(mgr, b, heli)
			check(b.get("_flight_journey", {}).get("stage") == "ashore" and heli.landed and heli.occupant == 0
				and Navigation.island_at(b.pos) == Navigation.island_at(goal) and heli.position.distance_to(goal) < 92.0
				and absf(heli.position.y - world._get_ground_height(heli.position)) < .65
				and not mgr._bot_stranded_at_sea(b), "%s landed on terrain near %s: %s, rejection=%s" %
				[heli.name, goal, heli.position,b.get("_flight_last_rejection",{})])
			if failures:
				return
			if goal in [Coast.CAY, Coast.SALT_ISLAND]:
				# Return from outside the walls. Salt has only a south gate;
				# replay the stranded pilot's position and its eastern mirror.
				if goal == Coast.SALT_ISLAND:
					b.pos = Vector3(926.49 if i == 0 else 953.51, 0, 498.16)
				else:
					b.pos = Vector3(798.56, 0, 720.41) if i == 0 else Vector3(771.3, 0, 659.9)
				b.pos.y = mgr._ground_y(b.pos.x, b.pos.z)
				b.proxy.global_position = b.pos
			mgr._move_bot_towards(b, starts[i], 3.5, DT, "walk")
			_finish_leg(mgr, b, heli)
			check(heli.landed and heli.position.distance_to(pad) < 3.0 and heli.health == H.MAX_HEALTH
				and not b.has("_flight_journey") and heli.occupant == 0 and heli.reserved_by == 0,
				"%s returned with no damage or stale reservation: %s, bot %s, stage %s" %
				[heli.name, heli.position, b.pos, b.get("_flight_journey", {}).get("stage", "done")])
			if failures:
				return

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
	check(status.helicopters.size() == 7 and not status.helicopter.occupied
		and status.helicopters.apache_1.kind == "apache" and not status.helicopters.apache_1.occupied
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
	# Horizonte lies over 5 km from the old bases. Keep a hard deadline,
	# allowing for the actual cruise time in addition to climb and descent.
	var trip: Dictionary = b.get("_flight_journey",{})
	var destination: Vector3 = trip.get("destination",heli.position)
	var limit := 180.0 + heli.position.distance_to(destination)/mgr.flight_travel.CRUISE_SPEED
	for tick in ceili(limit/DT):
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
