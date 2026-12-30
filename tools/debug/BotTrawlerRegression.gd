extends "res://tools/debug/BotBoatRegression.gd"
## The survivor starts on land, not aboard. Only the actual trip controller
## may move the ship, choose a ladder, claim a rod or resolve the catch.
const Ship = preload("res://scripts/Gelliswick.gd")
const South = preload("res://scripts/SouthTerrain.gd")
const Guide = preload("res://scripts/bot_ai/SouthNavigation.gd")
const DT := .1
var ship: Ship
var mgr: TestManager
var survivor: Dictionary

static func create_angler(world, start: Vector3) -> TestManager:
	var manager := TestManager.new()
	world.survivor_bot_mgr = manager
	world.add_child(manager)
	manager.world = world
	manager._spawn_bot(manager.BOT_CONFIGS[0])
	var b: Dictionary = manager.bots[901]
	b.proxy.global_position = start
	b.pos = start
	b.camp_spot = start
	for stat in ["thirst","health","hunger","sleep","energy"]:
		b[stat] = 100.0
		b.vstats.set(stat,100.0)
	b.proxy.set_meta("saved_inventory", [])
	return manager

func run() -> void:
	var world := CoastTest.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = BotTests.FakeNet.new()
	world.add_child(world.net)
	world.west_terrain = load(world.WestTerrain.FILE)
	world.south_terrain = load(South.FILE)
	world.south_terrain.install_floor(world)
	Coast.create(world,true)
	ship = world.east_boats.eastfish
	for vessel in world.east_boats.values():
		vessel.set_physics_process(false)
		vessel.set_process(false)
	await physics_frame
	await physics_frame
	world.bot_nav = NavPathfinding.new() if "--fallback-nav" in OS.get_cmdline_user_args() else world._new_nav_pathfinding()
	world.bot_nav.build([],[])
	world.south_nav = Guide.new(world)
	var road: Vector3 = South.Roads.BEACH[-1]
	mgr = create_angler(world,road)
	survivor = mgr.bots[901]
	survivor.thirst = 60.0
	check(not mgr._bot_try_fish(survivor,DT), "Reserve water for the walks, both passages and the return to fresh water")
	survivor.thirst = 100.0
	ship.crew[0] = 17
	check(not mgr._bot_try_fish(survivor,DT), "No trip with a human still aboard")
	ship.crew[0] = 0
	ship.rods_taken = 3
	check(not mgr._bot_try_fish(survivor,DT), "No gear on shore or in either rack: no free rod")
	ship.rods_taken = 0
	await _voyage(false)
	var loss := "--shipwreck" in OS.get_cmdline_user_args()
	if not failures and not loss:
		survivor.erase("_boat_retry_until")
		survivor.fish_cd = 0.0
		await _voyage(true)
	if not failures and not loss:
		for frame in 450:
			mgr._move_bot_towards(survivor,road,3.5,DT,"walk")
			if survivor.proxy.position.distance_to(road) < 1.0:
				break
		check(survivor.proxy.position.distance_to(road) < 1.0, "Walk back from Salinas without falling into the sea")
	check(ship.visual == null and ship._audio.is_empty(), "Dedicated navigation uses no render assets")
	world.free()
	await process_frame
	print("BOT_TRAWLER_ERRORS=",failures)
	quit(int(failures > 0))

func _voyage(interrupt: bool) -> void:
	var b := survivor
	var origin := ship.position
	check(mgr._bot_try_fish(b,DT) and b.get("_boat_journey",{}).get("boat_id") == "eastfish",
		"Ordinary fishing decision selects the trawler")
	if not b.has("_boat_journey"):
		return
	var restored := {}
	var stairs := {}
	var supported := true
	var dry := true
	var clips := {}
	var boarded := false
	var farthest := 0.0
	var last_stage := ""
	for frame in 2000:
		var before: Vector3 = b.proxy.global_position
		var feet := ship.standing_offset(b.bot_id)
		if float(b.get("_fish_state",{}).get("t",0)) >= mgr.BOT_FISH_WAIT_SEC - DT and not restored.has("bite"):
			seed(1) # Deterministic bite, not a grant.
		mgr._tick_bot(b,DT)
		mgr._finish_bot_motion_tick(b,before,DT)
		ship._physics_process(DT)
		var trip: Dictionary = b.get("_boat_journey",{})
		if trip.is_empty():
			break
		if last_stage != trip.stage or frame % 300 == 0:
			last_stage = trip.stage
			print("SALINAS t=",frame*DT," ",last_stage," at=",b.proxy.position,
				" ship=",ship.position," step=",trip.step," feet=",ship.standing_offset(b.bot_id),
				" danger=",mgr.boat_travel._unsafe_reason(mgr,b)," temp=",b.vstats.body_temperature)
		if ship.occupant == 0:
			dry = dry and mgr.world.get_sea_walk_depth_at(b.proxy.position) == 0
			continue
		var next := ship.standing_offset(b.bot_id)
		if not boarded:
			check(Ship.Deck.gate(next) and ship.reserved_by == b.bot_id, "Board through the ladder under exclusive reservation")
			boarded = true
		if next.is_finite():
			supported = supported and ship.deck.supported(next) and ship.anchored
			if feet.is_finite():
				supported = supported and absf(next.y-feet.y) <= Ship.Deck.STEP
				if absf(next.y-feet.y) > .15:
					stairs[roundi((maxf(next.y,feet.y)-Ship.Deck.DECK)*4)] = true
			if absf(next.y-4.1) < .05 and not restored.has("stair"):
				_reload("stair",restored)
		elif not ship.anchored:
			farthest = maxf(farthest, ship.position.distance_to(origin))
			if farthest > 20 and not restored.has("helm"):
				_reload("helm",restored)
				mgr.night = interrupt
		if not b.get("_fish_state",{}).is_empty():
			clips[mgr._bot_effective_net_anim(b)] = true
			if not restored.has("rack"):
				check(ship.anchored and ship.rods_taken == 1 and next.z < -14 and ship.deck.supported(next),
					"Claim one physical rod and cast from the anchored stern")
				_reload("rack",restored)
			elif b._fish_state.get("bite",false) and not restored.has("bite"):
				_reload("bite",restored)
				if "--shipwreck" in OS.get_cmdline_user_args():
					var gear: Array = b.proxy.get_meta("saved_inventory").duplicate(true)
					check(ship.sink_from_cannon(ship.to_global(next)), "Lose the trawler during a cast")
					check(not b.has("_boat_journey") and not b.has("_fish_state") and not ship.reserved_by
						and not ship.occupant and not ship.reserve_for_bot(b.bot_id) and mgr._bot_stranded_at_sea(b)
						and b.pos == b.proxy.global_position and gear == b.proxy.get_meta("saved_inventory"),
						"Release the angler in the water, with gear but no catch or reservation")
					var start: Vector3 = b.proxy.position
					for tick in 12:
						mgr._tick_bot(b,DT)
					check(start.distance_to(b.proxy.position) > .5 and not b.has("_boat_journey")
						and not ship.save_state().has("bot_journey"), "Swim towards land without resuming the lost voyage")
					return
		if frame % 100 == 0:
			await physics_frame
	print("SALINAS max_distance=",farthest," stairs=",stairs.size()," return=",ship.position.distance_to(origin))
	check(boarded and supported and stairs.size() == 28 and dry and b.vstats.wetness == 0,
		"Bot stays dry and uses both flights with real deck support")
	check(restored.has("stair") and restored.has("helm") and (interrupt or restored.has("bite")),
		"Survive JSON restarts on the stairs and at sea")
	check(not b.has("_boat_journey") and ship.occupant == 0 and ship.reserved_by == 0
		and ship.anchored and ship.position.distance_to(origin) < .5 and ship.can_board_from(b.proxy.position),
		"Return only through a dry ladder, release the berth")
	if interrupt:
		check(clips.is_empty() and farthest < 50, "Nightfall interrupts the passage before the fishing ground")
	else:
		check(clips.has_all(["rod/RodFishStartExternal","rod/RodIdleExternal","rod/RodFishEndExternal"])
			and farthest > 70 and mgr._bot_item_count(b.proxy,"Pez crudo") == 1,
			"Pilot offshore, wait with the rod and keep the real catch")
	var rods: Array = b.proxy.get_meta("saved_inventory").filter(func(item): return item.type == "tool_fishing")
	check(ship.rods_taken == 1 and rods.size() == 1 and rods[0].durability == rods[0].max_durability-3,
		"No duplicated rod or extra wear on restart or interruption")

func _reload(label: String, restored: Dictionary) -> void:
	var b := survivor
	var pos: Vector3 = b.proxy.position
	var save: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(mgr.world)))
	var berth := ship.mooring
	ship.free()
	ship = Ship.new()
	ship.boat_id = "eastfish"
	ship.position = berth
	ship.rotation.y = PI/2
	mgr.world.east_boats.eastfish = ship
	mgr.world.add_child(ship)
	ship.set_process(false)
	ship.set_physics_process(false)
	b.erase("_boat_journey")
	b.erase("_fish_state")
	b.proxy.position = Vector3.ZERO
	b.proxy.set_meta("saved_inventory",[])
	SaveGameHooks.restore_boats(mgr.world,save)
	mgr.boat_travel.restore_pending(mgr)
	check(ship.occupant == b.bot_id and ship.reserved_by == b.bot_id and pos.distance_to(b.proxy.position) < .025
		and (label != "bite" or b.get("_fish_state",{}).get("bite",false)),
		"Restore rider at "+label+", not hull centre")
	restored[label] = true
