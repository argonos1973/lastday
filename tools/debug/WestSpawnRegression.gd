extends "res://tools/debug/ServerWorldRegression.gd"
## Survey the real server map without a listener, saves or external advisers.

const West = preload("res://scripts/WestTerrain.gd")
const South = preload("res://scripts/SouthValley.gd")
const Manager = preload("res://tools/debug/WestBotPassageRegression.gd").LocalManager
const DT := .1

func run() -> void:
	var world := await generate_world()
	var zones := world._spawn_zones.filter(West.contains)
	print("SPAWN west=", zones.size(), " total=", world._spawn_zones.size())
	if "--survivors" not in OS.get_cmdline_user_args():
		_fauna(world)
	if "--fauna" not in OS.get_cmdline_user_args():
		check(zones.size() == 20 and world._spawn_zones.size() == 60, "Missing survivor starts")
		if not zones.is_empty():
			_survivors(world, zones)
	if "--survivors" not in OS.get_cmdline_user_args():
		_replacements(world)
	world.free()
	await process_frame
	print("WEST_SPAWN_ERRORS=", failures)
	quit(int(failures > 0))

func _survivors(world: World, zones: Array) -> void:
	var manager := Manager.new()
	world.survivor_bot_mgr.free()
	world.survivor_bot_mgr = manager
	world.add_child(manager)
	manager.world = world
	manager.set_process(false)
	world.day_cycle = DayNightCycle.new()
	world.add_child(world.day_cycle)
	world.day_cycle.set_process(false)
	world.day_cycle.time_of_day = 12.0
	var original := world._spawn_zones
	var open := 0
	for zone: Vector3 in original:
		var usable := true
		for direction in [Vector3.ZERO, Vector3.LEFT, Vector3.RIGHT, Vector3.FORWARD, Vector3.BACK]:
			if not world.resolve_spawn_point(zone + direction * 2).is_finite():
				usable = false
				break
		if usable:
			open += 1
		check(usable, "Obstructed start or approach: " + str(zone))
	print("OPEN zones=",open,"/",original.size())
	for bad: Vector3 in [West.BELFRY, West.HALL, West.DAM, West.MILL+West.PAD,
			Vector3(GameConst.MOUNTAIN_WEST-2,0,0), Vector3(-3000,0,GameConst.MOUNTAIN_SOUTH+8)]:
		check(not world.resolve_spawn_point(bad).is_finite(), "Unsafe start accepted: " + str(bad))
	var regions := {}
	var new_starts := zones + South.STARTS
	for zone: Vector3 in new_starts:
		check(zone in original, "Missing clearing: " + str(zone))
		world._spawn_zones = [zone]
		var food := INF
		if West.contains(zone):
			regions[floori(-zone.x / 1000)] = true
		for action in world.world_actions_by_id.values():
			if action.action_type in ["pick_fruit", "eat_food"]:
				food = minf(food, zone.distance_to(action.global_position))
		check(food < 90, "No food near " + str(zone))
		var camp := manager._find_valid_camp_spot(manager._pick_camp_anchor(901, zone, {}), zone)
		check(camp.distance_to(zone) < 250 and manager._is_valid_camp_pos(camp), "Unusable camp at %s: %s" % [zone,camp])
		for attempt in 4:
			var player := world._get_random_spawn_pos()
			var bot := manager._random_bot_spawn(manager.BOT_CONFIGS[0])
			for p: Vector3 in [player, bot]:
				var ground := world._spawn_support_height(p)
				var offset := .4 if p == player else -.025
				check(p.distance_to(zone) < 5 and absf(p.y-ground-offset) < .02
					and not world.is_bot_blocked_at(p,.65) and not world._is_player_in_house(p) and not world._is_on_road(p)
					and world.get_river_depth_at(p) == 0 and world._is_pos_in_spawn_wolf_safe_radius(p),
					"Bad start near %s: %s" % [zone,p])
	check(regions.size() >= 5, "Starts should extend from the pass to beyond San Miguel")
	world._spawn_zones = original
	manager.spawn_all_bots()
	var samples := {"west":0,"south":0,"mainland":0}
	for attempt in 180:
		var p := world._get_random_spawn_pos()
		var region := "west" if West.contains(p) else ("south" if p.z > 900 else "mainland")
		samples[region] += 1
		check(not world._is_on_road(p), "Spawn on a carriageway: " + str(p))
		check(world._spawn_survivor_distance(p) >= 80.0, "Player next to an existing survivor")
		for a in get_nodes_in_group("wildlife"):
			if a.animal_type in ["wolf","bear"] and not a._is_dead:
				check(Vector2(p.x-a.global_position.x,p.z-a.global_position.z).length() >= 120,
					"Player in predator range at "+str(p))
	print("DRAWS ",samples)
	check(samples.west > 12 and samples.south > 3 and samples.mainland > 12, "Biased or missing spawn region")
	var western := 0
	for b: Dictionary in manager.bots.values():
		western += int(West.contains(b.pos))
		check(b.proxy.get_meta("protection_timer") == 30.0, "Missing initial protection for " + str(b.bot_id))
		for other: Dictionary in manager.bots.values():
			if b.bot_id != other.bot_id:
				check(b.pos.distance_to(other.pos) >= 80, "Two survivors share a spawn")
	check(western > 0 and western < manager.bots.size(), "A new roster should cover both sides of the pass")
	world._spawn_zones = zones
	for zone: Vector3 in zones:
		var fresh := manager._random_bot_spawn(manager.BOT_CONFIGS[0], zone)
		check(West.contains(fresh) and Vector2(fresh.x-zone.x,fresh.z-zone.z).length() >= 220, "Death separation")
	world._spawn_zones = original
	var old: Dictionary = manager.bots[901]
	var death: Vector3 = old.proxy.global_position
	old._mem.last_death_pos = death
	var survivor: Vector3 = manager.bots[902].proxy.global_position
	manager._respawn_bot(old)
	check(manager.bots.size() == 4 and manager.bots[901].proxy != old.proxy
		and Vector2(manager.bots[901].pos.x-death.x,manager.bots[901].pos.z-death.z).length() >= 220
		and manager.bots[902].proxy.global_position == survivor, "Replacement moved a survivor or reused the death site")
	var b: Dictionary = manager.bots[901]
	for zone: Vector3 in new_starts:
		b.pos = zone
		b.proxy.global_position = zone
		b.path = []
		b.path_timer = 0.0
		var source := manager._nearest_water_pos(zone)
		check(source.is_finite() and West.contains(source) == West.contains(zone), "No local water from " + str(zone))
		if not source.is_finite():
			continue
		var ticks := 0
		while ticks < 1500 and Vector2(b.pos.x-source.x,b.pos.z-source.z).length() > 1.8:
			manager._move_bot_towards(b, source, 4.0, DT, "walk")
			b.pos = b.proxy.global_position
			b.path_timer -= DT
			ticks += 1
		print("WALK ", zone, " to ", source, " end=", b.pos, " t=", ticks*DT)
		check(ticks < 1500 and absf(b.pos.y-source.y) < 1.2 and world.get_river_depth_at(b.pos) < .05,
			"Cannot reach fresh water on foot from " + str(zone))
	print("ROSTER west=", western, " mainland=", manager.bots.size()-western)
	_bot_grace(world, manager, b, zones[0])

func _bot_grace(world: World, manager: Manager, b: Dictionary, clearing: Vector3) -> void:
	# Keep the respawned bot still while its normal simulation clock advances.
	b.pos = clearing
	b.proxy.global_position = clearing
	b.flinch_timer = 31.0
	var wolf := WildlifeController.new()
	world.add_child(wolf)
	wolf.setup("wolf", [clearing + Vector3.RIGHT, clearing])
	wolf.set_process(false)
	wolf._wolf_hunger = 100.0
	wolf._chase_cooldown = 0.0
	manager._tick_bot(b, 29.0)
	wolf._resolve_player()
	check(b.proxy.get_meta("protection_timer") == 1.0 and wolf._player != b.proxy
		and world._is_wolf_victim_protected(clearing,b.proxy), "A fresh bot is already prey")
	manager._tick_bot(b, 1.0)
	wolf._resolve_player()
	check(wolf._player == b.proxy and not world._is_wolf_victim_protected(clearing,b.proxy),
		"An active bot stayed protected in the clearing")
	var hp: float = b.health
	wolf._wolf_ai(.016)
	for frame in 32:
		wolf._bite_anim_timer = maxf(0, wolf._bite_anim_timer-.016)
		wolf._wolf_ai(.016)
	check(b.health < hp, "A wolf should land a real bite once protection expires")
	wolf.free()

func _fauna(world: World) -> void:
	var counts := {}
	var west := {}
	var south := {}
	var packs := {}
	var flocks := {}
	var distances := {}
	var legs := 0
	for a in get_nodes_in_group("wildlife"):
		var kind: String = a.animal_type
		counts[kind] = counts.get(kind,0) + 1
		var start: Vector3 = a.global_position
		if kind == "bird":
			if flocks.has(a.flock_id):
				var mate: BirdController = flocks[a.flock_id]
				check(a.patrol_points == mate.patrol_points and start != mate.global_position,
					"Flockmates need distinct starts but one circuit: " + str(a.flock_id))
			else:
				flocks[a.flock_id] = a
		else:
			_check_feet(world,a)
		if start.z > 900:
			south[kind] = south.get(kind,0)+1
		if not West.contains(start):
			continue
		west[kind] = west.get(kind,0) + 1
		distances[a] = 0.0
		if kind == "wolf":
			packs[a.pack.id] = true
		var previous: Vector3 = a.patrol_points.back()
		for point: Vector3 in a.patrol_points:
			check(West.contains(point), "Patrol snaps to the mainland: " + str(point))
			if kind != "bird":
				var leg := a._request_path(previous,point) as Array
				check(not leg.is_empty() and leg.back().distance_to(point) < 1.6,
					"Broken leg for %s: %s to %s" % [a.name,previous,point])
				legs += 1
				previous = point
		if kind != "bird":
			var escape: Vector3 = a._clamp_flee_goal(start, Vector3.LEFT, 30.0)
			check(West.contains(escape) and escape.distance_to(start) <= 30.1, "Flee goal left the forest")
	# Advance the entire group together, including the distant one-second
	# updates. Running the leader 30 seconds ahead forces a false catch-up.
	for tick in 300:
		for a in distances:
			var before: Vector3 = a.global_position
			a._process(DT)
			var p: Vector3 = a.global_position
			distances[a] += before.distance_to(p)
			if not West.contains(p) or p.distance_to(before) > 9:
				check(false, "Invalid step for %s: %s to %s" % [a.name,before,p])
				return
			if a.animal_type == "bird" or p == before:
				continue
			var steps := maxi(1,ceili(Vector2(p.x-before.x,p.z-before.z).length()/.5))
			for i in range(1,steps+1):
				var foot := before.lerp(p,float(i)/steps)
				if world.get_river_depth_at(foot) > 0 or world.is_bot_blocked_at(foot,.2):
					check(false, "Crossed water or a trunk: %s from %s to %s" % [a.name,before,p])
					return
	for a in distances:
		check(distances[a] > 6, "Stationary animal: " + str(a.name))
	print("WILDLIFE west=", west, " south=",south," total=", counts," connected legs=",legs)
	check(counts == {"deer":18,"fox":12,"wolf":23,"bear":8,"bird":20}, "Do not raise the initial server budget")
	for kind: String in counts:
		check(west.get(kind,0) >= 2 and west.get(kind,0) < counts[kind], "Missing habitat for " + kind)
		check(south.has(kind),"Missing southern habitat for " + kind)
	check(packs.size() >= 2 and world._wolf_packs.size() == 7, "Western wolves need intact packs")
	check(flocks.size() == 10, "Keep ten two-bird flocks")

func _check_feet(world: World, a: Node3D) -> void:
	var p := a.global_position
	check(world.get_river_depth_at(p) == 0 and world.get_sea_depth_at(p) == 0
		and not world._is_on_road(p) and not world._is_player_in_house(p)
		and not world.is_bot_blocked_at(p,.35) and not world.west_terrain.tree_blocked(world,p,.35,Vector2.INF)
		and absf(p.y-world._spawn_support_height(p)) < .08, "Unsafe birth for %s: %s" % [a.name,p])

func _replacements(world: World) -> void:
	# Empty every western range, except for the first pack's grey members.
	# Leave two eastern birds to trigger the original flock refill threshold.
	var original := get_nodes_in_group("wildlife")
	var east_birds := 0
	var guide: WildlifeController
	for a in original:
		var kind: String = a.animal_type
		if not West.contains(a.global_position):
			if kind != "bird":
				continue
			east_birds += 1
			if east_birds <= 2:
				continue
		if kind == "wolf":
			if guide == null:
				guide = a.pack.members[1]
			elif a.pack == guide.pack:
				continue
		# A bear caps rifle damage at 240 per hit.
		for shot in (3 if kind == "bear" else 1):
			a.take_damage(260.0,false)
		check(a._is_dead, "No death recorded for " + str(a.name))
	# Map generation has populated both grids and the animals, but the
	# save has not been restored. Even an expired cooldown must wait.
	var cooldowns := world._wildlife_death_time
	world._wildlife_death_time = {}
	world._check_wildlife_respawn()
	check(get_nodes_in_group("wildlife").size() == original.size(), "Population refilled before world restoration")
	world._wildlife_death_time = cooldowns
	world._world_resources_ready = true
	world._check_wildlife_respawn()
	check(get_nodes_in_group("wildlife").size() == original.size(),"Population refilled during cooldown")
	check(world._wildlife_death_sites.size() == 5, "Missing death sites")
	if not world._wildlife_death_sites.has("bear"):
		return
	for kind in world._wildlife_death_sites:
		world._wildlife_death_time[kind] -= world.WILDLIFE_RESPAWN_DELAY+1
	var born := {}
	var occupied := []
	for cycle in 6:
		if cycle == 1:
			world._wildlife_death_time.bear -= world.BEAR_RESPAWN_DELAY
		var sites := world._wildlife_death_sites.duplicate(true)
		var before := get_nodes_in_group("wildlife")
		world._check_wildlife_respawn()
		for a in get_nodes_in_group("wildlife"):
			if a in before:
				continue
			var kind: String = a.animal_type
			born[kind] = born.get(kind,0)+1
			var p: Vector3 = a.global_position
			check(West.contains(p), "Did not refill the depleted western range: %s at %s" % [a.name,p])
			if kind != "bird":
				_check_feet(world,a)
				for other: Vector3 in occupied:
					check(p.distance_to(other) >= 2.5, "Stacked replacements: %s at %s" % [a.name,p])
				occupied.append(p)
			for death: Vector3 in sites[kind]:
				var distance := Vector2(p.x-death.x,p.z-death.z).length()
				check(distance >= (150 if kind == "bear" else 200),"Reused death site: "+str(a.name))
			if kind == "wolf" and cycle == 0 and guide != null:
				var path := world.find_path_wolf(p,guide.global_position)
				check(a.pack == guide.pack and not guide.black_coat and not path.is_empty()
					and path.back().distance_to(guide.global_position)<4, "Lost the surviving pack or its route")
		if cycle == 0:
			check(born == {"deer":2,"fox":1,"wolf":1,"bird":1}, "Refill cadence or bear cooldown changed")
	var live := {}
	var leaders := 0
	for a in get_nodes_in_group("wildlife"):
		if a._is_dead:
			continue
		var kind: String = a.animal_type
		live[kind] = live.get(kind,0)+1
		if kind == "wolf" and a.is_pack_leader() and a.black_coat:
			leaders += 1
	print("REPLACEMENTS ",born," living=",live," leaders=",leaders)
	check(live == world.WILDLIFE_REFILL and leaders == 7 and world._wolf_packs.size()==7, "Replenishment changed the population budget")
	# Multiple waves can block every initial roost at once. Flying replacements
	# must still have a valid western range without ignoring pending deaths.
	for wave in 5:
		var flock := get_nodes_in_group("wildlife").filter(func(a):
			return a.animal_type == "bird" and not a._is_dead and West.contains(a.global_position))
		if flock.size() != 1:
			check(false, "Missing or duplicated western bird in wave " + str(wave))
			break
		flock.front().take_damage(260, false)
		var deaths: Array = world._wildlife_death_sites.bird.duplicate()
		world._wildlife_death_time.bird -= world.WILDLIFE_RESPAWN_DELAY + 1
		world._check_wildlife_respawn()
		var replacement := get_nodes_in_group("wildlife").back() as BirdController
		if replacement == null:
			check(false, "No bird replacement")
			break
		var p := replacement.global_position
		check(West.contains(p) and p.y > maxf(world._get_ground_height(p), world.get_river_surface_y_at(p)),
			"Invalid roost: " + str(p))
		for death: Vector3 in deaths:
			check(Vector2(p.x-death.x,p.z-death.z).length() >= 200, "Reused a blocked roost")
