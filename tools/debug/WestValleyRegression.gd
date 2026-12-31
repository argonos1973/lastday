extends "res://tools/debug/ServerWorldRegression.gd"
## Full production terrain, no network peer, bot services or player saves.
const West = preload("res://scripts/WestTerrain.gd")
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const PIER_PATH := [West.LANDING, West.LANDING+Vector3(-8,0,-26), West.PIER, West.PIER+Vector3(0,0,-32)]

class Hiker extends Fixtures.TestPlayer:
	func _sync_held_item() -> void:
		if hands != null:
			hands.current_item = get_held_item()
	func play_action_animation(_action: String, _duration := 1.1): pass
	func _play_consumption_audio(_drink: bool, _duration: float, _serial: int): pass
	func _play_bottle_fill_audio(_duration: float, _serial: int): pass

func run() -> void:
	var world := await generate_world()
	check_presentation(world, "west")
	_survey(world)
	_woodland(world)
	_apron(world)
	_forage(world)
	var actor := Hiker.new()
	world.add_child(actor)
	world.player = actor
	actor._create_body()
	# The dedicated massif uses the same height field on the aircraft layer.
	actor.collision_mask |= preload("res://scripts/MountainRidge.gd").AIRCRAFT_LAYER
	# Hold the same nearby walking trunks for this accelerated traversal
	# instead of waiting for a client frame after every simulated step.
	var trunks := StaticBody3D.new()
	for cells: Dictionary in [world._tree_grid,world.get_meta(world.FlightTrees.EXTRA,{})]:
		for cell: Array in cells.values():
			for tree in cell:
				var p: Vector3 = tree.pos
				var summit := p.x <= -300 and p.x >= West.PASS.x-6 and p.z <= 12
				var pass_road := p.x >= GameConst.WEST_SEAM-80 and p.x < West.PASS.x-6 and absf(p.z+16) < 14
				var approach := absf(p.x-West.PIER.x) < 6 and p.z >= West.PIER.z and p.z <= West.LANDING.z
				if not summit and not pass_road and not approach and world.west_terrain.tributary_at(p.x,p.z).w == 0:
					continue
				var shape := CollisionShape3D.new()
				shape.shape = world._trunk_shape(p)
				shape.position = p + Vector3.UP*shape.shape.height*.5
				trunks.add_child(shape)
	world.add_child(trunks)
	actor.stats.set_process(false)
	await physics_frame
	_summit(world,actor)
	_road(world, actor)
	_sites(world, actor)
	await _quay_drops(world, actor)
	_water(world, actor)
	await _pools(world, actor)
	await _pass_bank(world, actor)
	world.free()
	await process_frame
	print("WEST_ERRORS=", failures)
	quit(int(failures > 0))

func _survey(world: World) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = 917
	var space := world.get_world_3d().direct_space_state
	var worst := 0.0
	var hits := 0
	for i in 3000:
		var p := Vector3(rng.randf_range(West.ORIGIN.x+2,GameConst.WEST_SEAM),0,
			rng.randf_range(West.ORIGIN.y+2,GameConst.MOUNTAIN_SOUTH-2))
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*190,p-Vector3.UP*5,1))
		if hit.is_empty() or hit.collider.name != &"WestValleyFloor":
			continue
		hits += 1
		worst = maxf(worst, absf(hit.position.y - world._get_ground_height(p)))
	print("WEST ground hits=", hits, " worst_m=",worst)
	check(hits > 2950 and worst < .005, "Western survey disagrees with the physical ground")
	var heli = world.helicopters[world.Helicopter.SUMMIT_ID]
	for site: Vector3 in West.SITES:
		var p := site + West.PAD + Vector3.UP*.02
		check(heli._bounded(p) == p and heli._pad_valid(p,0), "Unusable clearing: " + str(p))
	check(heli._bounded(Vector3(-6000,130,0)).x == GameConst.MOUNTAIN_WEST + 16,
		"The aircraft must stop before the new perimeter")

func _woodland(world: World) -> void:
	# Sample a hectare on each leg, rather than counting trees on distant ridges.
	var stands := [Rect2(-1090,-80,100,100), Rect2(-1610,180,100,100),
		Rect2(-2670,155,100,100), Rect2(-3290,-120,100,100), Rect2(-4900,645,100,100)]
	var counts := [0,0,0,0,0]
	var leafy := [0,0,0,0,0]
	var variants := {}
	var misplaced := 0
	for tree: Dictionary in world._tree_entries_by_id.values():
		var p: Vector3 = tree.pos
		if not West.contains(p):
			continue
		# Fruit is indexed for cannon damage but has its own flight profile,
		# not the harvestable forest's height/collision dictionary.
		if tree.get("cannon_only",false):
			var cells: Dictionary = world.get_meta(world.FlightTrees.EXTRA)
			check(cells.get(world._tree_grid_key(p),[]).has(tree),"Missing extra crown at "+str(p))
			continue
		var v: int = tree.variant_idx
		variants[v] = variants.get(v,0) + 1
		var height: float = tree.tree_scale * world.FlightTrees.TOP[v]
		var pier_path := absf(p.x-West.PIER.x) < 1 and p.z >= West.PIER.z and p.z <= West.LANDING.z
		if pier_path or absf(world.west_terrain.height(p.x,p.z)-p.y) > .005 or world.west_terrain.depth(p) > 0 \
				or world.west_terrain.on_road(p,1) or absf(world._alpine_forest.heights.get(p,INF)-height) > .01:
			misplaced += 1
		for i in stands.size():
			if stands[i].has_point(Vector2(p.x,p.z)):
				counts[i] += 1
				if v == world.FlightTrees.FOREST and height >= 10:
					leafy[i] += 1
	print("WEST forest species=",variants," trees/ha=",counts," tall forest/ha=",leafy," misplaced=",misplaced)
	check(counts.min() >= 110 and leafy.min() >= 30, "Continuous mature woods from the pass to the reservoir")
	check(variants.get(world.FlightTrees.BIRCH,0) > 1000 and variants.size() >= 5, "Missing birch or mountain species")
	check(misplaced == 0, "Trees must be grounded, dry, outside roads and match the flight canopy")

func _apron(world: World) -> void:
	# A healthy count across the valley used to hide a 150 m wide treeless
	# strip. Check the entire join, including both ends beyond the pass.
	var tall: Array[int] = []
	tall.resize(ceili((GameConst.MOUNTAIN_SOUTH-GameConst.MOUNTAIN_NORTH)/100))
	var misplaced := 0
	for tree: Dictionary in world._tree_entries_by_id.values():
		var p: Vector3 = tree.pos
		if p.x <= GameConst.WEST_SEAM or p.x >= -world.MAP_EXTENT*.98:
			continue
		# This regression owns the historic apron between Valdebruma and the
		# original map. The same X range continues into the separate northern
		# valley, where lake/river margins are intentionally different.
		if p.z < GameConst.MOUNTAIN_NORTH or p.z > GameConst.MOUNTAIN_SOUTH:
			continue
		var height: float = tree.tree_scale * world.FlightTrees.TOP[tree.variant_idx]
		if height >= 8.0:
			tall[floori((p.z-GameConst.MOUNTAIN_NORTH)/100)] += 1
		if absf(world._get_ground_height(p)-p.y) > .005 or world._is_inside_river_band(p,2) \
				or world._is_near_road(p,2.4) or absf(world._alpine_forest.heights.get(p,INF)-height) > .01:
			misplaced += 1
	print("WEST apron tall trees per 100 m=", tall, " misplaced=", misplaced)
	check(tall.min() >= 30, "A section of the old mountain apron lacks a mature canopy")
	check(misplaced == 0, "Apron trunks must match the terrain and flight index and leave the pass clear")

func _forage(world: World) -> void:
	# Follow the same unrendered proxy that a human or a bot uses on the HP.
	var walker := Node3D.new()
	world.add_child(walker)
	world.server_proxies[901] = walker
	var stops := [world.west_terrain.road_at(-700), West.MILL, West.HALL, West.POWER, West.LANDING]
	var counts := []
	for stop: Vector3 in stops:
		walker.position = stop
		world._update_render_sectors()
		var local := {"Seta amanita":0, "Higo":0, "Naranja":0}
		for action: WorldAction in world.world_actions_by_id.values():
			if not West.contains(action.position) or action.position.distance_to(stop) > 60:
				continue
			if action.action_type == "pick_fruit":
				local[action.get_meta("fruit_type_name")] += 1
			elif action.action_type == "eat_food" and action.action_id.begins_with("mushroom_"):
				local[action.get_meta("item_name")] += 1
		counts.append(local.values())
		check(local.values().min() > 0, "No accessible mushrooms, oranges or figs at " + str(stop))
	print("WEST mushrooms, figs and oranges within 60 m: ",counts)
	world.server_proxies.erase(901)
	walker.free()
	world._update_render_sectors()
	check_presentation(world,"forage")

func _walk(actor, road: Array, label: String, crosses_ford := false) -> float:
	actor.position = road[0] + Vector3.UP * .05
	actor.velocity = Vector3.ZERO
	actor._sample_wading_depth(1)
	var total := 0.0
	var peak := 0.0
	var waded := false
	Input.action_press("move_forward")
	for target: Vector3 in road.slice(1):
		var t := 0
		var limit := 180 + ceili(actor.position.distance_to(target)*25)
		while Vector2(actor.position.x-target.x,actor.position.z-target.z).length() > .5:
			var prev: Vector3 = actor.position
			actor.rotation.y = atan2(prev.x-target.x, prev.z-target.z)
			actor._physics_process_impl(1.0/60.0)
			total += prev.distance_to(actor.position)
			peak = maxf(peak,actor.position.y)
			t += 1
			var in_ford: bool = crosses_ford and West.Course.at_pass_ford(actor.position) and actor._water_depth <= .451
			waded = waded or (in_ford and actor._water_depth >= .44)
			if t > limit or actor.position.y < -.1 or actor.is_dead or actor._is_swimming or (actor.is_in_water and not in_ford):
				Input.action_release("move_forward")
				check(false,"%s stalled at %s -> %s after %.1fm" % [label,actor.position,target,total])
				return 0.0
	Input.action_release("move_forward")
	check(waded == crosses_ford and not actor.is_in_water, label + " must end dry after the expected fords")
	print("WEST ",label," distance=",total," highest=",peak," arrived=",actor.position)
	check(actor.position.distance_to(road.back()) < 1, label + " surface at destination")
	return total

## The rendered walk follows the same bends, stairs and ford as the collision test.
static func summit_path(world: Node3D) -> Array[Vector3]:
	var road: Array[Vector3] = [HighMountainZone.BASE_ORIGIN + Vector3(0,0,25).rotated(Vector3.UP,deg_to_rad(HighMountainZone.BASE_YAW_DEG))]
	var curve := HighMountainZone.get_road_polyline_3d()
	for i in range(curve.size()-2,0,-1):
		road.append(curve[i])
		if curve[i].z > -273 and curve[i].x > -411:
			break
	road.append(West.STEPS + Vector3(0,0,-4))
	road.append_array([West.STEPS, West.STEPS + Vector3(0,-9,24)])
	for v: Vector2 in West.TRAIL:
		road.append(Vector3(v.x, world._get_ground_height(Vector3(v.x,0,v.y)), v.y))
	return road

func _summit(world: World, actor) -> void:
	var road := summit_path(world)
	# Cross the survey boundary with the capsule, not just up to its edge.
	for i in range(1,19):
		var p := world.west_terrain.road_at(GameConst.WEST_SEAM-i*West.STEP)
		p.y = world._get_ground_height(p)
		road.append(p)
	_walk(actor,road,"summit descent",true)
	road.reverse()
	_walk(actor,road,"summit ascent",true)

func _road(world: World, actor) -> void:
	var road: Array = [West.PASS] + world.west_nav.find_path(West.PASS, West.LANDING)
	check(road.size() > 450, "The pass must lead to the far settlement")
	var total := _walk(actor,road,"forest road")
	check(total > 4300 and actor.position.distance_to(West.LANDING) < 1, "Walk the whole dry forest road")

func _sites(world: World, actor) -> void:
	for quay: Vector3 in West.QUAYS:
		var site := West.MILL if quay == West.MILL_QUAY else West.HALL
		var approach := [site+Vector3(17,0,0) if site == West.HALL else site,
			Vector3(quay.x,site.y,site.z),quay,quay+Vector3(0,0,-15)]
		_walk(actor,approach,"quay " + str(quay))
		check(world.get_nearest_fishing_water_point(actor.position).valid,"Fishing from the quay")
		approach.reverse()
		_walk(actor,approach,"back to "+str(site))
	var crest := [West.DAM + Vector3(-1,0,236), West.DAM + Vector3(-1,0,-180)]
	_walk(actor,crest,"dam north")
	crest.reverse()
	_walk(actor,crest,"dam south")
	_walk(actor,PIER_PATH,"pier")
	check(not world._is_water_drop_position(actor.position) and world.get_nearest_fishing_water_point(actor.position).valid,
		"Fish from a dry pier above the reservoir")
	for site in [West.MILL,West.POWER,West.LANDING,West.HALL]:
		var access := [site, site+Vector3(0,.04,-14)]
		if site == West.LANDING:
			access = [site,site+Vector3(-15,0,0),site+Vector3(-15,.04,-15)]
		elif site == West.HALL:
			access = [site+Vector3(25,0,0),site+Vector3(8,.04,0),site+Vector3(8,.04,-5)]
		_walk(actor,access,"building "+str(site))
		check(world._is_player_in_house(actor.position) and not world.west_terrain.yard_blocked(actor.position),
			"Dry interior reachable at " + str(site))
		access.reverse()
		_walk(actor,access,"exit")
	for key in ["Mill","Power","Landing","Hall"]:
		for kind in ["gear","food"]:
			check(world.world_actions_by_id.has("west_%s_%s" % [key,kind]), "Missing %s supplies" % key)

func _quay_drops(world: World, actor: Hiker) -> void:
	actor.item_dropped.connect(world._on_item_dropped)
	for dock: Vector3 in West.PORTS.values():
		var boards := dock + Vector3.FORWARD * (32. if dock == West.PIER else 12.)
		# One berth already has a real skiff. Throw into the unoccupied one.
		var beside := West.berth(dock, -1.)
		beside.y = boards.y
		check(world.get_river_depth_at(boards) > .5 and not world._is_water_drop_position(boards)
			and world._is_water_drop_position(beside), "Only the planks mask the water at " + str(dock))
		var before := world._dropped_items.size()
		for target: Vector3 in [boards, beside]:
			var stone: Dictionary = Fixtures.ItemScript.create("Piedra", "resource", .45).to_dict()
			stone.flight_id = Time.get_ticks_usec()
			actor.inventory.in_flight.append(stone)
			await actor._spawn_thrown_item_physics(stone, Color.WHITE, false, target + Vector3.UP * 1.5,
				Vector3.DOWN, Node3D.new())
		var landed := world._dropped_items.slice(before)
		check(landed.size() == 1 and absf(West.deck_height(landed[0].pos) - landed[0].pos.y) < .1
			and actor.inventory.in_flight.is_empty(), "Only the throw onto the quay survives at " + str(dock))
	actor.item_dropped.disconnect(world._on_item_dropped)

func _water(world: World, actor) -> void:
	for site in [West.DAM + Vector3(-80,0,0), West.DAM + Vector3(100,0,0)]:
		var level := West.water_level(site.x)
		actor.position = Vector3(site.x,level-1,site.z)
		actor.velocity = Vector3.ZERO
		actor._sample_wading_depth(1)
		check(actor._is_swimming and world.get_river_surface_y_at(actor.position) == level,
			"Swimmer at wrong height " + str(actor.position))
		for i in 100:
			actor._physics_process_impl(1.0/60)
		print("WEST swimmer=",actor.position," level=",level)
		check(absf(actor.position.y - (level - actor.SWIM_SUBMERGED)) < .1, "Buoyancy must use the local pool")
		check(not world.helicopters[world.Helicopter.SUMMIT_ID]._ground(actor.position,80).is_finite(),
			"Do not land the helicopter on the submerged bed")

func _pools(world: World, actor: Fixtures.TestPlayer) -> void:
	var terrain := world.west_terrain
	check(terrain.cascades.size() == 5, "Each drop must have its own plunge pool")
	actor.hands = preload("res://scripts/PlayerHands.gd").new()
	actor.add_child(actor.hands)
	var exits := 0
	var refills := 0
	for pool in terrain.cascades:
		var row := terrain.tributary_at(pool.x,pool.z+2*West.STEP)
		var start := Vector3(row.x,terrain.surface_y(row.x,row.z),row.z)
		for side: int in [-1,1]:
			# Filling a bottle resumes on an idle timer. move_and_slide() must
			# use the physics step again, not the headless render interval.
			await physics_frame
			actor.position = start - Vector3.UP*minf(1.2,terrain.depth(start)-.06)
			actor.velocity = Vector3.ZERO
			actor.rotation.y = -side*PI*.5
			actor._sample_wading_depth(1)
			check(actor._is_swimming, "Cannot swim below "+str(pool))
			var waded := false
			Input.action_press("move_forward")
			for i in 660:
				actor._physics_process_impl(1.0/60)
				waded = waded or (actor.is_in_water and not actor._is_swimming)
				var p := actor.position
				if not actor.is_in_water and actor.is_on_floor() and p.y > terrain.surface_y(p.x,p.z)+.18:
					break
			Input.action_release("move_forward")
			var bank := actor.position
			if not waded or actor.is_in_water or not actor.is_on_floor() or terrain.depth(bank) > .02:
				check(false,"Cannot walk out of pool at "+str(bank))
				continue
			exits += 1
			if await _use_bank(world, actor, side):
				refills += 1
	# Also sample a narrow upstream reach on each creek, away from the pools.
	for rows in terrain.tributaries:
		var row := rows[rows.size()/3]
		for side: int in [-1,1]:
			var p := Vector3(row.x,0,row.z)
			for i in 120:
				p.x += side*.15
				p.y = terrain.height(p.x,p.z)
				if p.y > terrain.surface_y(p.x,p.z)+.12:
					break
			actor.position = p
			if await _use_bank(world, actor, side):
				refills += 1
	print("WEST pool exits=",exits," banks with sip and refill=",refills)
	check(exits == 10 and refills == 16, "Both banks of five pools and three tributaries must be usable")

func _pass_bank(world: World, actor: Hiker) -> void:
	# Saved bank just downstream of the western ford, with the full camera boom.
	var bank := Vector3(-407.3899,1.230825,-39.75421)
	actor.position = bank
	actor.rotation.y = -.608795
	actor.is_sitting = true
	actor._update_walk_motion(.1,0)
	var sip := bank-actor.basis.z*2.25
	sip.y = world.get_river_surface_y_at(sip)
	actor.camera.look_at(sip)
	var tap := actor._get_interaction_target() as WorldAction
	check(tap != null and tap == world._west_drink and tap.position.distance_to(sip)<.05
		and world.get_river_depth_at(tap.position)>.02,"Aim at reachable water in the pass")
	if tap == null or tap != world._west_drink:
		return
	actor.stats.thirst = 8
	actor._interact()
	world._tick_drink_hold(1)
	check(actor.stats.thirst==13,"Drink while seated on the pass bank")
	actor.rotation.y += PI
	world._tick_drink_hold(1)
	check(world._drink_hold_actor==null and actor.stats.thirst==13,"No further sip facing away")
	actor.rotation.y -= PI
	actor.is_sitting = false
	actor._update_walk_motion(.1,0)
	actor.camera.look_at(sip)
	var eye := actor.camera.global_position
	var reach := actor.interaction_distance
	check(world.west_water_target(actor,eye,eye.lerp(sip,.95),reach)==null,"Do not extend the trace through a pier")
	var far := bank-actor.basis.z*(reach+1)
	far.y = world.get_river_surface_y_at(far)
	check(world.west_water_target(actor,eye,eye.lerp(far,1.1),reach)==null,"Camera boom does not extend reach")
	var stone := world._create_invisible_collision_box("PassRock",bank.lerp(sip,.5),Vector3(.4,.65,.4))
	await physics_frame
	check(actor._get_interaction_target()!=tap and not world._water_action_error(tap,actor).is_empty(),
		"A rock across the arm blocks an otherwise visible spot")
	stone.free()
	await physics_frame
	var bottle = Fixtures.ItemScript.create("Botella de plastico","resource",.05)
	actor.inventory.items = [bottle]
	actor._select_held_item(0)
	check(actor._get_interaction_target()==tap and tap.get_interaction_text(actor).contains("Llenar"),"Refill from the same bank")
	await world.handle_world_action(tap,actor)
	check(actor.get_held_item()==bottle and bottle.item_name=="Botella de agua llena" and bottle.durability==100,
		"Fill the held bottle from the pass")
	print("WEST pass water=",tap.position," thirst=",actor.stats.thirst," bottle=",bottle.durability)
	for side in [-1,1]:
		var stand := Vector3(GameConst.WEST_SEAM+side*.65,0,-23.4)
		stand.y = world._get_ground_height(stand)-GameConst.CHARACTER_FOOT_CLEARANCE
		var target := Vector3(GameConst.WEST_SEAM-side*.65,0,-25.7)
		target.y = world.get_river_surface_y_at(target)
		actor.position = stand
		actor.rotation.y = atan2(stand.x-target.x,stand.z-target.z)
		eye = stand+Vector3.UP*1.65
		check(world.west_water_target(actor,eye,eye.lerp(target,1.1),reach)==tap
			and tap.position.distance_to(target)<.05 and world._water_action_error(tap,actor).is_empty(),
			"Draw water across the survey boundary in either direction")

func _use_bank(world: World, actor: Fixtures.TestPlayer, side: int) -> bool:
	var bank := actor.position
	var sip := bank - Vector3.RIGHT*side*2
	sip.y = world.west_terrain.surface_y(sip.x,sip.z)
	actor.rotation.y = side*PI*.5
	actor._update_walk_motion(.1,0)
	actor.camera.look_at(sip)
	actor.clear_hands()
	var tap := actor._get_interaction_target() as WorldAction
	if tap == null or tap.action_type != "drink_water":
		check(false,"No fresh water within reach from "+str(bank))
		return false
	actor.stats.thirst = 20
	tap.interact(actor)
	world._tick_drink_hold(1)
	check(actor.stats.thirst == 25, "Drink from "+str(bank))
	actor.cancel_active_action()
	var bottle = Fixtures.ItemScript.create("Botella de plastico","resource",.05)
	actor.inventory.items = [bottle]
	actor._select_held_item(0)
	check(tap.get_interaction_text(actor).contains("Llenar"), "Missing refill prompt at "+str(bank))
	await world.handle_world_action(tap,actor)
	var filled: bool = actor.get_held_item() == bottle and bottle.item_name == "Botella de agua llena" and bottle.durability == 100
	check(filled, "Refill the held bottle at "+str(bank))
	actor.clear_hands()
	actor.camera.look_at(bank + Vector3.RIGHT*side*2)
	var dry := actor._get_interaction_target() as WorldAction
	check(dry == null or dry.action_type != "drink_water", "Cannot drink from a dry bank")
	return filled
