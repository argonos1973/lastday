extends "res://tools/debug/ServerWorldRegression.gd"
## Full valley, including the forest and both production navigation grids.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Caves = preload("res://scripts/SouthCaves.gd")
const ORIGIN := Vector3(-172, .1, 956)
const NORTH := [Vector2(10,-40), Vector2(10,-26), Vector2(4,-20), Vector2(4,-14), Vector2(0,-6)]
const WEST := [Vector2(0,-6), Vector2(-10,0), Vector2(-12,6), Vector2(-12,12), Vector2(-6,18), Vector2(0,18)]
const EAST := [Vector2(0,-6), Vector2(10,-2), Vector2(12,6), Vector2(12,10), Vector2(6,16), Vector2(0,18)]
const SOUTH := [Vector2(0,18), Vector2(-8,26), Vector2(-8,40)]
const SUMMITS := [Vector2(-88,10), Vector2(-44,106)]

class Residents extends SurvivorBotManager:
	var night := false
	var spawn := Vector3(-162, .075, 916)
	func _ai_memory_enabled() -> bool: return false
	func _is_world_night() -> bool: return night
	func _is_pre_night() -> bool: return false
	func _random_bot_spawn(_cfg: Dictionary, _avoid: Vector3 = Vector3.INF) -> Vector3:
		return spawn

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	super.check(ok, label)

func point(p: Vector2) -> Vector3:
	return ORIGIN + Vector3(p.x, 0, p.y)

func run() -> void:
	var world := await generate_world()
	check(world.has_node("SouthCaves"), "The dedicated map builds the karst")
	check(world._is_player_in_house(point(WEST[0])), "The great hall is a real refuge")
	if not failures:
		check_presentation(world, "caves")
		for path in [Caves.SURFACE, "res://scripts/SouthCaveDetails.gd", Caves.DIR + "cave_growth.glb",
				Caves.DIR + "cave_leaves.png", Caves.DIR + "east_coast/hand_pump.glb", world.BED_MODEL_PATH]:
			check(not ResourceLoader.has_cached(path), "No dedicated load of " + path)
		for lip: Vector2 in Caves.MOUTHS:
			var flanks := {}
			for tree: Dictionary in world._tree_entries_by_id.values():
				var delta: Vector3 = tree.pos - point(lip)
				if Vector2(delta.x, delta.z).length() < 14 and absf(delta.x) > 3:
					flanks[signf(delta.x)] = true
			check(flanks.size() == 2, "Harvestable trees flank the rock at %s" % lip)
		print("CAVE nav=", world.bot_nav.get_class())
		await _traverse(world)
		await _bots(world)
	world.free()
	await process_frame
	print("SOUTH_CAVES_ERRORS=", failures)
	quit(int(failures > 0))

func _traverse(world: World) -> void:
	var actor := Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	actor._create_body()
	actor.collision_layer = 0
	actor.collision_mask = 5
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	for peak: Vector2 in SUMMITS:
		var foot := point(peak)
		var roof := space.intersect_ray(PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 50, foot, 1))
		var flight := space.intersect_ray(PhysicsRayQueryParameters3D.create(foot + Vector3.UP * 50, foot, world.MountainRidge.AIRCRAFT_LAYER))
		check(Caves.inside(foot) and not roof.is_empty() and roof.position.y > 15.0
			and not flight.is_empty() and absf(roof.position.y - flight.position.y) < .01
			and absf(roof.position.y - world._get_ground_height(foot)) < .01
			and absf(world._get_exact_ground_y(foot.x,foot.z,roof.position.y + .5) - roof.position.y) < .01
			and absf(world._get_exact_ground_y(foot.x,foot.z) - foot.y) < .01,
			"Walk under intact mountain terrain, not on the summit at %s" % peak)
	for route: Array in [NORTH, WEST, EAST, SOUTH, Caves.DEEP_ROUTE]:
		actor.position = point(route.front())
		var clear := true
		var covered := 0
		var samples := 0
		for target: Vector2 in route.slice(1):
			var goal := point(target)
			while actor.position.distance_to(goal) > .01:
				var p := actor.position.move_toward(goal, .35)
				var hit := actor.move_and_collide(p - actor.position)
				if hit:
					print("CAVE stopped at ", p, " by ", hit.get_collider().name)
					clear = false
					break
				samples += 1
				var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p - Vector3.UP, 5))
				clear = clear and not floor_hit.is_empty() and absf(floor_hit.position.y - p.y) < .03 \
					and absf(world._get_exact_ground_y(p.x,p.z) - p.y) < .03 \
					and not world.is_bot_blocked_at(p, .42) and not world.SouthValley.on_road(p, 4.0) \
					and not world.SouthValley.farm_clearing(p) and world.get_river_depth_at(p) == 0
				if world._is_player_in_house(p):
					covered += 1
					var vault := space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.UP * 20, 5))
					clear = clear and not vault.is_empty() and vault.position.y > p.y + 2.75
				if not clear:
					print("CAVE invalid at ", p, " floor=",floor_hit, " blocked=",world.is_bot_blocked_at(p,.42),
						" vault=",space.intersect_ray(PhysicsRayQueryParameters3D.create(p + Vector3.UP, p + Vector3.UP * 20, 5)),
						" cut=",world.SouthCaves.section(Vector2(p.x,p.z)))
					break
			if not clear:
				break
		check(clear and samples > 35 and covered > 30, "Continuous player and bot clearance %s: %d samples, %d under rock" % [route.front(), samples, covered])
		if route == Caves.DEEP_ROUTE:
			check(covered == samples, "The mountain loop has no exposed gaps or new entrances")
	for nav in [world.bot_nav, world.bot_dry_nav]:
		for start: Vector2 in [WEST[2], SOUTH[1]]:
			for summit: Vector2 in SUMMITS:
				var route: Array = nav.find_path(point(start), point(summit))
				check(not route.is_empty() and route.back().distance_to(point(summit)) < 1,
					"Reach the gallery under %s from %s" % [summit, start])
	for mouth in [point(NORTH.front()), point(SOUTH.back())]:
		check(not world._is_player_in_house(mouth), "No shelter on the approach at %s" % mouth)
		for nav in [world.bot_nav, world.bot_dry_nav]:
			var path: Array = nav.find_path(mouth, point(WEST[2]))
			check(path.size() >= 3 and path.back().distance_to(point(WEST[2])) < 1, "Route around the stone core from %s" % mouth)
	for chamber: Vector3 in Caves.CHAMBERS:
		var floor_pos := ORIGIN + chamber
		check(not world.is_wildlife_allowed_at(floor_pos) and not world.is_wolf_allowed_at(floor_pos)
			and not world.can_tamed_wolf_catch_up(point(NORTH.front()), floor_pos),
			"Wild animals and following wolves stay outside chamber %s" % chamber)
		var cell: Vector2i = world.nav.world_to_grid(floor_pos)
		check(world.nav.is_cell_blocked(cell) and world.wolf_nav.is_cell_blocked(cell)
			and not world.bot_nav.is_cell_blocked(cell) and not world.bot_dry_nav.is_cell_blocked(cell),
			"Only survivor grids route through chamber %s" % chamber)
	var centre := point(Vector2(0,6))
	var wall := space.intersect_ray(PhysicsRayQueryParameters3D.create(point(WEST[2]) + Vector3.UP, point(EAST[2]) + Vector3.UP, 1))
	check(not wall.is_empty() and world.is_bot_blocked_at(centre) and not world._is_player_in_house(centre),
		"Solid pillar separates the galleries and stops a chest-height ray")
	check(not world._is_player_in_house(point(WEST[0]) + Vector3.UP * 15), "No protection above the vault")
	var clipped := world.constrain_shelter_camera(point(WEST[2]), point(EAST[2]) + Vector3.UP * 2)
	check(clipped.x < centre.x and clipped.x > point(WEST[2]).x and Caves.inside(clipped),
		"Third person camera stops on the near side of the pillar")
	check(Caves.restored_position(point(WEST[0])) == point(WEST[0]) and not Caves.blocked(Caves.restored_position(centre), .42),
		"An old save in new solid stone recovers without moving legitimate sleepers")
	check(not world.get_structures_for_minimap().any(func(e): return Caves.BOUNDS.has_point(Vector2(e.pos.x,e.pos.z))),
		"Neither mouth nor the rooms give a map marker")
	world.player = null
	actor.free()

func _walk(mgr: Residents, b: Dictionary, goal: Vector3) -> bool:
	for tick in 690:
		var p: Vector3 = b.proxy.global_position
		if p.distance_to(goal) < .85:
			return true
		mgr._move_bot_towards(b, goal, 3.8, .1, "walk")
		var next: Vector3 = b.proxy.global_position
		if next.distance_to(p) > .65 or Caves.blocked(next, .1) or absf(next.y - ORIGIN.y) > .2:
			print("CAVE invalid bot step ", p, " -> ", next)
			return false
		b.pos = next
		if tick % 60 == 0:
			await physics_frame
	print("CAVE stopped at ", b.proxy.position, " -> ", goal, " ", mgr._last_step_block_diag)
	return false

func _bots(world: World) -> void:
	var mgr := Residents.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.boat_travel.navigation.prepare(world)
	# The memory file can outlive the world whose chests it describes.
	mgr._ensure_bot_memory(901).shelter = {"id": "cave_cache_north", "pos": [-176, .1, 948]}
	mgr._spawn_bot(mgr.BOT_CONFIGS.front())
	var b: Dictionary = mgr.bots[901]
	var proxy: Node3D = b.proxy
	check(b.shelter_id.is_empty() and b._mem.shelter.is_empty(), "External memory alone cannot claim a fresh cave")
	check(mgr._bot_weather_cover(b, proxy.position) == mgr.WeatherCover.EXPOSED, "Bot starts outside")
	for key: String in Caves.CAMPS:
		proxy.position = point(NORTH.front() if key == "cave_cache_north" else SOUTH.back())
		var refuge := mgr._nearest_safe_refuge(b, 44, Vector3.INF, true)
		check(refuge.is_finite() and world._is_player_in_house(refuge) and Caves.inside(refuge)
			and mgr._bot_is_sheltered(b, refuge) and world._is_loot_sheltered(refuge), "Bot selects the same dry chamber as the player from " + key)
	proxy.position = point(NORTH.front())
	for pair in [["west gallery",point(WEST[2])], ["west mountain",point(SUMMITS[0])],
			["south mountain",point(SUMMITS[1])], ["south room",point(SOUTH[0])], ["east spring",point(EAST[2])],
			["north room",point(NORTH.back())], ["south exit",point(SOUTH.back())]]:
		var ok := await _walk(mgr, b, pair[1])
		check(ok, "Bot traverses " + pair[0] + " without warping or crossing a wall")
		if not ok:
			break
	await _overnight(world, mgr, b)

func _overnight(world: World, mgr: Residents, b: Dictionary) -> void:
	var proxy: Node3D = b.proxy
	var st: SurvivalStats = b.vstats
	var id := "cave_cache_south"
	var home: Vector3 = world.south_caves.homes[id].pos
	mgr.night = true
	st.sleep = 19
	st.hunger = 90
	st.thirst = 90
	b.hunger = st.hunger
	b.thirst = st.thirst
	proxy.set_meta("saved_inventory", [])
	# A disconnected player is still sleeping on the first southern cot.
	var neighbour := Node3D.new()
	world.add_child(neighbour)
	neighbour.position = world.south_caves.beds[2].bed_position
	neighbour.set_meta("saved_sleeping", true)
	world.proxy_by_client_id["camper"] = neighbour
	var free_bed := world.south_caves.beds[3].bed_position
	var acts := {}
	var walked := true
	for tick in 400:
		var p := proxy.global_position
		mgr._tick_bot(b, .1)
		acts[b._act] = int(acts.get(b._act, 0)) + 1
		var getting_into_bed: bool = b.sleeping and p.distance_to(home) < .8 and proxy.position.is_equal_approx(free_bed)
		walked = walked and (getting_into_bed or p.distance_to(proxy.global_position) < .8) and not Caves.blocked(proxy.global_position, .1)
		if b.sleeping:
			break
		if tick % 50 == 0:
			await physics_frame
	print("CAVE night pos=", proxy.position, " acts=", acts, " sleep=", st.sleep, " inv=", proxy.get_meta("saved_inventory").size())
	check(walked and b.shelter_id == id and b._mem.get("shelter", {}).get("id") == id and home == b.shelter_pos,
		"Exhausted bot independently walks into the south chamber and remembers its camp")
	check(mgr._bot_is_sheltered(b, proxy.position) and mgr._is_bot_wolf_protected(b)
		and world._is_wolf_victim_protected(proxy.position, proxy), "Resident is dry and protected from wild predators")
	check(b.sleeping and proxy.position.is_equal_approx(free_bed) and is_equal_approx(b.rot, Caves.cot_yaw(free_bed)),
		"Bot sleeps along the free cot, not on the offline camper")
	if not b.sleeping or b.shelter_id != id:
		return
	var before := st.sleep
	for step in 30:
		mgr._tick_bot(b, .1)
		if not b.sleeping:
			print("CAVE interruption at ", step, " temp=", st.body_temperature, " act=",b._act, " veto=",b.get("_sleep_veto"))
			break
	check(st.sleep - before > 19.0 and b.sleeping, "Cot sleep gives the resident the same recovery bonus as the player")
	var pit: WorldAction = world.world_actions_by_id[Caves.CAMPS[id].fire_id]
	var matches := 0.0
	for item in proxy.get_meta("saved_inventory"):
		if item.name == "Cerillas":
			matches = item.durability
	check(pit.get_meta("lit", false) and matches == 9 and world.campfire_positions.size() == 1,
		"Resident uses one real match on a shared pit before sleeping")
	var night_save: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
	var asleep_at := proxy.position
	var rest := st.sleep
	var chest: WorldAction = world.world_actions_by_id[id]
	var inv: Array = proxy.get_meta("saved_inventory")
	inv.append(Item.create("Venda", "medical", .12, 9, 24).to_dict())
	proxy.set_meta("saved_inventory", inv)
	st.hunger = 32
	b.hunger = st.hunger
	st.thirst = 48
	b.thirst = st.thirst
	var moved := mgr._bot_sync_own_shelter_stash(b)
	var contents: Array = chest.get_meta("contents")
	check(moved > 0 and mgr._bot_item_count(proxy, "Lata de guiso") == 1 and mgr._bot_has_drink(proxy)
		and contents.any(func(it): return it.name == "Venda") and contents == world.south_caves.homes[id].contents,
		"Bot exchanges surplus for dinner and a bottle in the actual shared chest")
	check(not mgr._bot_try_dismantle_shelter(b, world.south_caves.homes[id]), "The cave cannot be dismantled for sticks")
	mgr.night = false
	st.sleep = 100
	mgr._tick_bot(b, .1)
	check(not b.sleeping and absf(proxy.position.y - home.y) < .1 and not world.is_bot_blocked_at(proxy.position, .35),
		"On waking, the resident steps back into the walkable aisle")
	for step in 140:
		mgr._tick_bot(b, .1)
		if b.hunger > 40:
			break
	check(b.hunger > 40, "Resident opens and eats the food from the chest")
	# With the carried bottle empty, use the east gallery, not the far side
	# of the rock, to drink and replenish the reserve.
	proxy.set_meta("saved_inventory", [Item.create("Botella de plastico", "resource", .1).to_dict()])
	b.thirst = 12
	st.thirst = 12
	var nearest := mgr._bot_drink_destination(b)
	check(nearest == Caves.PUMP_STAND, "The cave pump is a valid water destination")
	for tick in 350:
		mgr._tick_bot(b, .1)
		if "--trace" in OS.get_cmdline_user_args() and (tick < 25 or tick % 20 == 0):
			print("TRACE ", tick, " ", proxy.position, " temp=",st.body_temperature, " act=", b._act, " move=", b.get("_interior_last_waypoint"), " path=",b.get("path"), " dir=", b.get("_mdir"))
		if b.thirst > 60:
			break
		if tick % 50 == 0:
			await physics_frame
	print("CAVE water=", proxy.position, " thirst=", b.thirst, " act=", b._act, " target=", b.drink_at)
	check(b.thirst > 60 and proxy.global_position.distance_to(Caves.PUMP_STAND) < 1.1 and mgr._bot_has_drink(proxy),
		"Bot reaches the east spring before drinking and refilling")
	check(mgr._bot_sync_own_shelter_stash(b) == 0 and chest.get_meta("contents") == contents,
		"No remote withdrawals from the spring")
	mgr.spawn = Vector3(80, .1, 35)
	mgr._respawn_bot(b)
	var fresh: Dictionary = mgr.bots[901]
	check(fresh.shelter_id == id and fresh.camp_spot == home and fresh.proxy.position == mgr.spawn,
		"A distant respawn remembers a permanent shelter without teleporting there")
	# No external AI memory in a single-player game. Restore a fresh bot
	# against the saved world, not against yesterday's in-memory references.
	fresh._mem.shelter = {}
	mgr._respawn_bot(fresh)
	fresh = mgr.bots[901]
	check(fresh.shelter_id.is_empty(), "An unclaimed cave is not assigned at spawn")
	SaveGameHooks.apply_saved_world_data(world, night_save)
	check(fresh.shelter_id == id and fresh._mem.shelter.id == id and fresh.camp_spot == home
		and fresh.proxy.position.distance_to(asleep_at) < .01 and fresh.sleeping and absf(fresh.vstats.sleep - rest) < .01,
		"World JSON restores the resident asleep at the same camp without external AI memory")
	check(fresh.proxy.get_meta("saved_inventory").any(func(it): return it.name == "Cerillas" and it.durability == 9)
		and not chest.get_meta("contents").any(func(it): return it.name == "Cerillas"),
		"The resident and the shared chest never lose or duplicate the matchbox on reload")
	_refuel(world, mgr, fresh)
	await _storm(world, mgr, fresh)

func _refuel(world: World, mgr: Residents, b: Dictionary) -> void:
	# First use carried wood twice, then the reserve in the shared chest.
	# This is an established resident, outside the new-spawn fire bootstrap.
	mgr.night = true
	b.spawned_at_msec = 0
	b.vstats.sleep = 100
	b.vstats.energy = 100
	var site: Vector3 = ORIGIN + Caves.CAMPS[b.shelter_id].pit
	for load_index in 3:
		if world._lit_campfires.size() != 1:
			check(false, "One occupied hearth before burnout")
			return
		world.campfire_fire_timers[world._lit_campfires[0].fire_name] = 0
		world._tick_campfire_fires(false)
		var stored := load_index == 2
		var stock: Array = mgr._get_shelter_contents(b.shelter_id) if stored else b.proxy.get_meta("saved_inventory")
		stock.append(Item.create("Tronco", "resource", 1, 3 if stored else 2).to_dict())
		stock.append(Item.create("Palo", "resource", .3).to_dict())
		if stored:
			mgr._commit_shelter_contents(b.shelter_id, stock)
		for tick in 100:
			mgr._tick_bot(b, .1)
			if not world._lit_campfires.is_empty():
				break
		if "--trace" in OS.get_cmdline_user_args():
			print("CAVE load=", load_index + 1, " pos=", b.proxy.position, " act=", b._act,
				" pit=", b.campfire_id, " active=", world._lit_campfires, " logs=", mgr._bot_item_count(b.proxy, "Tronco"))
		check(world._lit_campfires.size() == 1 and world._lit_campfires[0].pos.is_equal_approx(site)
			and b.proxy.position.distance_to(site) <= GameConst.CAMPFIRE_REACH
			and mgr._bot_item_count(b.proxy, "Tronco") == 0 and mgr._bot_item_count(b.proxy, "Palo") == 0
			and b.proxy.get_meta("saved_inventory").any(func(it): return it.name == "Cerillas" and it.durability == 8 - load_index),
			"Resident refills the same stone ring with real wood and one match, load %d" % (load_index + 1))
	var left: Array = world.world_actions_by_id[b.shelter_id].get_meta("contents")
	check(left.any(func(it): return it.name == "Tronco" and it.quantity == 1) and not left.any(func(it): return it.name == "Palo"),
		"One load leaves the spare log in the shared chest")

func _storm(world: World, mgr: Residents, b: Dictionary) -> void:
	world.day_cycle = DayNightCycle.new()
	world.add_child(world.day_cycle)
	world.day_cycle.set_process(false)
	world.day_cycle.time_of_day = 23
	world.net.is_connected = true
	world.net.authoritative_weather = {"temperature":4.0, "rain":2.5, "wind_speed":30.0, "updated_at":Time.get_unix_time_from_system()}
	b.proxy.position = point(SOUTH.back())
	b.pos = b.proxy.position
	b.vstats.sleep = 46
	var peak := 0.0
	# Allow a full five-minute burn for drying even without standing on the fire.
	for tick in 3000:
		mgr._tick_bot(b, .1)
		peak = maxf(peak, b.vstats.wetness)
		if tick % 100 == 0:
			if "--trace" in OS.get_cmdline_user_args():
				print("CAVE storm ", tick, " ", b.proxy.position, " ", b._act, " wet=", b.vstats.wetness, " temp=", b.vstats.body_temperature)
			await physics_frame
	world.net.is_connected = false
	var stats: SurvivalStats = b.vstats
	print("CAVE storm pos=", b.proxy.position, " hp=", stats.health, " temp=", stats.body_temperature, " peak=", peak, " wet=", stats.wetness)
	check(peak > .2 and stats.wetness < .1 and stats.health > 0 and stats.body_temperature >= 35.4
		and Caves.inside(b.proxy.position), "The resident gets wet outside and recovers under rock in a severe storm")
