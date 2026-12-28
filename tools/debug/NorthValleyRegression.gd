extends "res://tools/debug/ServerWorldRegression.gd"
## Full-map regression for the first northern valley. The same generated
## world proves the physical seam, the walking route, refuge interaction,
## lake queries and deterministic survey ownership on a server.

const Fixtures = preload("res://scripts/RowboatRegression.gd")
const North = preload("res://scripts/NorthTerrain.gd")
const NorthAnimals = preload("res://scripts/NorthWildlife.gd")
const NorthSites = preload("res://scripts/NorthSites.gd")
const NorthRiver = preload("res://scripts/NorthRiver.gd")
const NorthCoast = preload("res://scripts/NorthCoastTerrain.gd")
const EastCoast = preload("res://scripts/EastCoast.gd")
const FlightTravel = preload("res://scripts/bot_ai/BotFlightTravel.gd")

class Walker extends Fixtures.TestPlayer:
	func _ready() -> void:
		super()
		_create_body()
	func _sync_held_item() -> void:
		if hands != null:
			hands.current_item = get_held_item()
	func play_action_animation(_action: String, _duration := 1.1): pass
	func _play_consumption_audio(_drink: bool, _duration: float, _serial: int): pass
	func _play_bottle_fill_audio(_duration: float, _serial: int): pass
	func _stop_consumption_audio(): pass

class WeatherDouble extends Node:
	var _real_weather_code := 81
	var _real_temp_parsed := 0.0
	var _real_rain := 3.0
	var _real_snow := 0.0
	var _real_cloud_cover := .9
	var _real_wind_speed := 12.0
	var _real_wind_direction := 0.0

func run() -> void:
	var world: World = await generate_world()
	await physics_frame
	_check_survey(world)
	_check_trail_corridor(world)
	_check_ground_cover_permission(world)
	_check_seam(world)
	_check_water(world)
	_check_outflow(world)
	_check_coast(world)
	_check_bot_paths(world)
	_check_wildlife(world)
	await _check_walk(world,true)
	await _check_walk(world,false)
	await _check_bot_travel(world,Vector3(-150,0,-330),Vector3(-520,0,-1234),"outbound")
	await _check_bot_travel(world,Vector3(-520,0,-1234),Vector3(-150,0,-330),"return")
	var crossing := Vector3(-114.5,0,-661)
	var beach := Vector3(532,0,-680)
	await _check_bot_travel(world,crossing,beach,"valley_beach")
	await _check_bot_travel(world,beach,crossing,"beach_valley")
	await _check_bot_travel(world,Vector3(532,0,-680),Vector3(500,0,-1200),"coast_summit")
	await _check_refuge(world)
	await _check_refuge_survival(world)
	_check_survival_systems(world)
	_check_mushrooms(world)
	_check_wildlife_connectivity(world)
	_check_flight(world)
	print("NORTH_VALLEY failures=", failures)
	quit(1 if failures else 0)

func _check_survey(world: World) -> void:
	check(world.north_terrain != null and world.north_terrain.heights.size() == North.NX*North.NZ,
		"Northern survey loaded")
	check(world.get_node_or_null("NorthValleyFloor") is StaticBody3D,
		"Northern floor collision exists on the server")
	check(not world.north_terrain.trees.is_empty() and world.north_terrain.fruit_trees.size() >= 4,
		"Northern forest and orchard are baked")
	var interior := 0
	var west_half := 0
	var high_forest := 0
	var low_forest := 0
	var highest_tree := -INF
	# The 36 new sectors must not mask a bare lake valley.
	var trees := world.north_terrain.tree_positions()
	for tree_pos: Vector3 in trees:
		if tree_pos.z > GameConst.MOUNTAIN_NORTH or tree_pos.z < -1408 or tree_pos.x < North.ORIGIN.x:
			continue
		interior += 1
		if tree_pos.x < -600.0:
			west_half += 1
		if tree_pos.y > 92.0:
			high_forest += 1
		if tree_pos.y < 35.0:
			low_forest += 1
		highest_tree = maxf(highest_tree,tree_pos.y)
	print("NORTH_FOREST interior=",interior," west=",west_half," low=",low_forest," high=",high_forest," highest=",highest_tree)
	check(interior >= 6500,
		"Baked northern valley is continuous forest instead of a huge empty meadow (%d trees)" % interior)
	check(low_forest >= 1200,
		"Northern forest fills the low valley instead of stopping at the unrelated lake level (%d trees)" % low_forest)
	check(west_half >= interior*.20,
		"Northern forest reaches the lake side instead of clustering in the east (%d/%d)" % [west_half,interior])
	check(high_forest >= 1500 and highest_tree > 100.0,
		"Vegetation climbs the green northern mountains (high=%d highest=%.1f)" % [high_forest,highest_tree])
	var owned := 0
	for pos: Vector3 in trees:
		if world._tree_grid.get(world._tree_grid_key(pos),[]).any(func(tree): return tree.pos == pos):
			owned += 1
	check(owned == trees.size(),
		"Every baked northern tree owns its deterministic position (%d/%d)" % [owned,trees.size()])

func _check_trail_corridor(world: World) -> void:
	var intrusions := []
	var nearby := 0
	for cell: Array in world._tree_grid.values():
		for entry: Dictionary in cell:
			var pos: Vector3 = entry.pos
			if pos.z > -230.0 or pos.z < GameConst.MOUNTAIN_NORTH-12.0:
				continue
			var info := North.route_info(pos.x,pos.z)
			var width := North.route_clearance_width(info.y)
			if info.x < width+2.0:
				nearby += 1
			if info.x < width:
				intrusions.append(pos)
	print("NORTH_TRAIL_CLEARANCE intrusions=",intrusions.size()," nearby=",nearby)
	check(intrusions.is_empty(),
		"Cima junction and northern walking corridor are visibly clear of tree trunks "+str(intrusions.slice(0,4)))

func _check_ground_cover_permission(world: World) -> void:
	# The eastern half of the valley is still decorative forest floor. A legacy
	# west-only crossing rule must not strip its ferns, roots and mossy rocks.
	var east := Vector3.INF
	var west := Vector3.INF
	for pos: Vector3 in world.north_terrain.tree_positions():
		if not world.north_terrain.allows_cover(pos):
			continue
		if pos.x > -300.0 and not east.is_finite():
			east = pos
		if pos.x < -700.0 and not west.is_finite():
			west = pos
		if east.is_finite() and west.is_finite():
			break
	check(east.is_finite() and west.is_finite(), "Northern cover probe finds surveyed trees in both halves")
	if east.is_finite():
		check(world._can_place_forest_floor(east,.4),
			"Eastern northern forest accepts decorative floor cover at "+str(east))
	if west.is_finite():
		check(world._can_place_forest_floor(west,.4),
			"Western northern forest accepts decorative floor cover at "+str(west))

func _check_seam(world: World) -> void:
	var worst := 0.0
	var at := Vector2.ZERO
	var river_worst := 0.0
	for i in 65:
		var x := lerpf(GameConst.NORTH_WEST+8.0,GameConst.NORTH_EAST-8.0,float(i)/64.0)
		var south := world._get_ground_height(Vector3(x,0,GameConst.MOUNTAIN_NORTH+0.02))
		var north := world._get_ground_height(Vector3(x,0,GameConst.MOUNTAIN_NORTH-0.02))
		var error := absf(south-north)
		var river := NorthRiver.sample(Vector2(x,GameConst.MOUNTAIN_NORTH))
		# The shared channel crosses the seam. Both sides use the same centreline,
		# so a 4 cm horizontal offset inside its steep bank legitimately measures
		# a larger height difference; away from the bank the old 35 mm rule stays.
		var tolerance := .16 if not river.is_empty() and float(river.edge) < NorthRiver.BANK else .035
		if error > worst and error > tolerance:
			worst = error
			at = Vector2(x,error)
		river_worst = maxf(river_worst,error)
	print("NORTH_SEAM river_worst=",river_worst)
	check(worst == 0.0,
		"South and north ground join across the opened mouth (worst=%.4f x=%.1f)" % [worst,at.x])
	var space := world.get_world_3d().direct_space_state
	var misses := 0
	var worst_ray := 0.0
	for z in [-700.0,-820.0,-980.0,-1160.0,-1300.0]:
		for x in [-760.0,-520.0,-260.0,40.0,280.0]:
			var p := Vector3(x,0,z)
			if not North.contains(p):
				continue
			p.y = world._get_ground_height(p)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*8,p-Vector3.UP*5,1))
			if hit.is_empty():
				misses += 1
			else:
				worst_ray = maxf(worst_ray,absf(hit.position.y-p.y))
	check(misses == 0 and worst_ray < .025,
		"Physics floor matches the analytic northern survey (misses=%d error=%.4f)" % [misses,worst_ray])

func _check_water(world: World) -> void:
	var centre := Vector3(North.LAKE_CENTER.x,0,North.LAKE_CENTER.y)
	centre.y = world._get_ground_height(centre)
	check(world.get_river_depth_at(centre) > 3.0,
		"Northern lake has a real deep bed")
	check(is_equal_approx(world.get_river_surface_y_at(centre),North.LAKE_LEVEL),
		"Northern lake surface is level")
	var dry_pass := Vector3(-220.0,0.0,-800.0)
	check(world.get_river_depth_at(dry_pass) == 0.0 and world.get_river_surface_y_at(dry_pass) == -INF,
		"Dry northern ground does not inherit the lake surface")
	var shore := Vector3.ZERO
	var fish := {}
	# The outlet shore itself is shallow running water, not a fishing swim.
	# Survey the whole littoral and use the first dry shore which really reaches
	# deep water instead of assuming the old outletless shoreline at angle zero.
	for i in 96:
		var q := Vector2(North.LAKE_CENTER.x,North.LAKE_CENTER.y)+Vector2.RIGHT.rotated(TAU*i/96.0)*(North.LAKE_RADII.x+8.0)
		var p := Vector3(q.x,0,q.y)
		p.y = world._get_ground_height(p)
		if world.get_river_depth_at(p) <= .02 and world._is_near_lake(p,2.0):
			var candidate := world.get_nearest_fishing_water_point(p,5.0)
			if bool(candidate.get("valid",false)) and world.get_river_depth_at(candidate.point) > .4:
				shore = p
				fish = candidate
				break
	check(shore.is_finite(),"Northern lake has a dry fishing shore")
	check(not fish.is_empty(),"Fishing query reaches northern water from the shore")

func _check_outflow(world: World) -> void:
	var wet := 0
	var monotone := true
	var previous := INF
	for section: Dictionary in NorthRiver.segments():
		var center: Vector3 = section.center
		if center.y > previous+.02:
			monotone = false
		previous = center.y
		if world.get_river_depth_at(center) > .05:
			wet += 1
	print("NORTH_OUTFLOW sections=",NorthRiver.segments().size()," wet=",wet)
	check(wet == NorthRiver.segments().size() and monotone,
		"Northern lake drains through one continuous downhill watercourse (%d/%d sections wet)" % [wet,NorthRiver.segments().size()])
	var ford := Vector3(-110.6,0,-639.2)
	ford.y = world._get_exact_ground_y(ford.x,ford.z)
	var ford_depth := world.get_river_depth_at(ford)
	check(ford_depth > .16 and ford_depth <= .45 and North.ford_at(ford),
		"Cima trail crosses the outflow at a shallow wet ford (depth %.2f)" % ford_depth)
	var bed_errors := []
	var tree_intrusions := []
	for cell: Array in world._tree_grid.values():
		for entry: Dictionary in cell:
			var p: Vector3 = entry.pos
			if p.z > -230.0 or p.z < GameConst.NORTH_FAR:
				continue
			var sample := NorthRiver.sample(Vector2(p.x,p.z))
			if not sample.is_empty() and float(sample.edge) < -.05:
				tree_intrusions.append(p)
	# An analytical ground query cannot detect a second slab over the river.
	# Trace the actual layer-1 triangles, including the lip and the confluence.
	var space := world.get_world_3d().direct_space_state
	var start := Vector3(North.LAKE_CENTER.x,North.LAKE_LEVEL,North.LAKE_CENTER.y)
	var samples := 0
	var shallowest := INF
	for section: Dictionary in [{"a":start,"b":NorthRiver.POINTS[0]}]+NorthRiver.segments():
		var count := ceili((section.a as Vector3).distance_to(section.b)*2.0)
		for i in count:
			var p: Vector3 = section.a.lerp(section.b,float(i)/count)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*1.5,p-Vector3.UP*10,1))
			var physical := p.y-float(hit.position.y) if not hit.is_empty() else -INF
			var reported := world.get_river_depth_at(p)
			if physical < .05 or absf(physical-reported) > .045:
				bed_errors.append([p,physical,reported])
			shallowest = minf(shallowest,physical)
			samples += 1
	print("NORTH_BED_RAYS samples=",samples," shallowest=",shallowest)
	# Count usable sections on each side, not the invisible trigger boxes
	# that used to overlap the sloping water at the ford.
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	var drink_banks := [0,0]
	for section: Dictionary in NorthRiver.segments():
		var mid: Vector3 = section.center
		if not NorthRiver.in_outflow_plain(mid):
			continue
		var normal: Vector2 = (section.normal_a+section.normal_b).normalized()
		for side in 2:
			var outward := Vector3(normal.x,0,normal.y)*(2*side-1)
			var bank: Vector3 = mid+outward*((section.wa+section.wb)*.5+.45)
			bank.y = world._get_ground_height(bank)
			if world.get_river_depth_at(bank) > .02:
				continue
			actor.position = bank
			actor.rotation.y = atan2(outward.x,outward.z)
			var sip := bank-outward*2.0
			sip.y = world.get_river_surface_y_at(sip)
			if not is_finite(sip.y):
				continue
			var tap := world.west_water_target(actor,bank+Vector3.UP*1.6,sip,actor.interaction_distance)
			if tap and tap.position.distance_to(sip) < .04 and world._water_action_error(tap,actor).is_empty():
				drink_banks[side] += 1
	actor.free()
	print("NORTH_OUTFLOW_BED errors=",bed_errors.size()," tree_intrusions=",tree_intrusions.size()," drink_banks=",drink_banks," detail=",bed_errors.slice(0,3))
	check(drink_banks.min() >= 20,
		"Northern outflow plain offers drinking/bottle-fill actions on both sides")
	check(bed_errors.is_empty(),
		"Mainland outflow bed is physically carved along the centreline "+str(bed_errors.slice(0,3)))
	check(tree_intrusions.is_empty(),
		"No tree trunks occupy the northern outflow water "+str(tree_intrusions.slice(0,4)))
	var junction := Vector3(437,0,-239)
	check(world.get_river_depth_at(junction) > .7 and world.get_river_surface_y_at(junction) > .2,
		"Northern outflow joins the navigable outlet before the sea")
	check(world._is_near_river(ford,2.0) and world._is_inside_river_band(ford,2.0),
		"Northern water proximity queries see the ford inside the valley")
	var corridor_water := Vector3(420,0,-550)
	check(world._is_near_river(corridor_water,2.0) and world._is_inside_river_band(corridor_water,2.0),
		"Northern water proximity queries see the outflow east of the valley")
	check(not world._is_near_river(Vector3(420,0,-570),1.0),
		"Northern water proximity queries do not flood the dry corridor banks")

func _check_coast(world: World) -> void:
	check(world.north_coast_terrain != null and world.north_coast_terrain.heights.size() == NorthCoast.NX*NorthCoast.NZ,
		"Northern coastal mountain survey is loaded")
	check(world.get_node_or_null("NorthCoastFloor") is StaticBody3D,
		"Northern coastal floor collision exists on the server")
	var space := world.get_world_3d().direct_space_state
	var misses := 0
	var worst_ray := 0.0
	var max_depth := 0.0
	for z in range(int(GameConst.MOUNTAIN_NORTH)+1,-500,2):
		var span := NorthCoast.inland_edge(z)-EastCoast.BOUNDS.position.x
		if span <= 0:
			continue
		for i in range(1,9):
			var p := Vector3(EastCoast.BOUNDS.position.x+span*i/9,0,z)
			var hit := world.east_ground_hit(p)
			if hit.is_empty() or hit.position.y < -.08:
				misses += 1
			max_depth = maxf(max_depth,world.get_sea_walk_depth_at(p))
	check(misses == 0 and max_depth < .35,"No seabed trench inside the shifted beach: "+str(max_depth))
	for probe: Vector3 in [Vector3(420,0,-680),Vector3(500,0,-760),Vector3(620,0,-1050),Vector3(740,0,-1320),Vector3(408,0,-1240)]:
		var p: Vector3 = probe
		p.y = world.north_coast_terrain.height(p.x,p.z)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*7,p-Vector3.UP*5,1))
		if hit.is_empty():
			misses += 1
		else:
			worst_ray = maxf(worst_ray,absf(hit.position.y-p.y))
	check(misses == 0 and worst_ray < .025,
		"Physics floor matches the coastal mountain survey (misses=%d error=%.4f)" % [misses,worst_ray])
	var worst := 0.0
	for iz in range(0,NorthCoast.NZ,8):
		var z := NorthCoast.ORIGIN.y+iz*NorthCoast.STEP
		worst = maxf(worst,absf(world.north_terrain.height(North.END.x-.01,z)-world.north_coast_terrain.height(NorthCoast.ORIGIN.x,z)))
	check(worst < .02,
		"Coastal mountains continue the valley's eastern rim within 20 mm (worst %.4f)" % worst)
	var tree_count := world.north_coast_terrain.tree_positions().size()
	var high := 0
	for p: Vector3 in world.north_coast_terrain.tree_positions():
		if p.y > 80.0:
			high += 1
	print("NORTH_COAST_TREES total=",tree_count," high=",high)
	check(tree_count >= 2400 and high >= 500,
		"Coastal mountains are continuously vegetated rather than bare rock (%d trees, %d high)" % [tree_count,high])
	var missing_harvest := 0
	var sample_action := ""
	for tree_pos: Vector3 in world.north_coast_terrain.tree_positions():
		var found := false
		for entry: Dictionary in world._tree_grid.get(world._tree_grid_key(tree_pos),[]):
			if entry.pos == tree_pos:
				found = true
				if sample_action.is_empty():
					sample_action = "fell_tree_%d" % int(entry.id)
				break
		if not found:
			missing_harvest += 1
	check(missing_harvest == 0 and not sample_action.is_empty(),
		"Every coastal tree keeps its deterministic harvest identity (%d missing)" % missing_harvest)
	var slope_probe := Vector3(600,0,-1000)
	check(world.north_coast_terrain.height(slope_probe.x,slope_probe.z) > 10.0 and world.get_sea_depth_at(slope_probe) == 0.0,
		"Playable sea does not flood the vegetated coastal mountainside")
	var z := -1200.0
	var edge := NorthCoast.inland_edge(z)
	check(world.get_sea_depth_at(Vector3(edge+30.0,0,z)) > .5,
		"Shifted northern coastline reaches real salt water east of the mountain front")

func _route() -> Array[Vector3]:
	var line: Array[Vector2] = []
	var started := false
	for point: Vector2 in North.APPROACH:
		if point == Vector2(-127,-493):
			started = true
		if started:
			line.append(point)
	for point: Vector2 in North.TRAIL:
		if line.is_empty() or line.back().distance_squared_to(point) > .01:
			line.append(point)
	var route: Array[Vector3] = []
	for i in range(1,line.size()):
		var a: Vector2 = line[i-1]
		var b: Vector2 = line[i]
		var count := maxi(1,ceili(a.distance_to(b)/5.0))
		for j in range(1,count+1):
			var p := a.lerp(b,float(j)/count)
			route.append(Vector3(p.x,0,p.y))
	return route

func _check_walk(world: World, outbound: bool) -> void:
	var route := _route()
	if not outbound:
		route.reverse()
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	actor.position = route.front()
	actor.position.y = world._get_exact_ground_y(actor.position.x,actor.position.z)+.03
	actor.velocity = Vector3.ZERO
	actor.walk_speed = 6.0
	await physics_frame
	await physics_frame
	var start := actor.position
	var waypoint := 1
	var blocked_ticks := 0
	var max_step := 0.0
	var lowest := INF
	var highest := -INF
	Input.action_press("move_forward")
	for tick in 9000:
		var heading: Vector3 = route[waypoint]-actor.position
		heading.y = 0
		actor.rotation.y = atan2(-heading.x,-heading.z)
		# Four ordinary 60 Hz substeps keep capsule collision resolution unchanged
		# while preventing this long survey walk from dominating the test runtime.
		for substep in 4:
			var before := actor.position.y
			actor._physics_process_impl(1.0/60.0)
			max_step = maxf(max_step,absf(actor.position.y-before))
		await physics_frame
		lowest = minf(lowest,actor.position.y)
		highest = maxf(highest,actor.position.y)
		if Vector2(actor.position.x-route[waypoint].x,actor.position.z-route[waypoint].z).length() < .7:
			waypoint += 1
			if waypoint == route.size():
				break
		elif tick % 180 == 179 and actor.velocity.length_squared() < .04:
			blocked_ticks += 1
	Input.action_release("move_forward")
	var end := route.back()
	var flat_end := Vector2(actor.position.x-end.x,actor.position.z-end.z).length()
	var label := "outbound" if outbound else "return"
	print("NORTH_WALK ",label," start=",start," end=",actor.position," target=",end,
		" waypoint=",waypoint,"/",route.size()," lowest=",lowest," highest=",highest)
	check(waypoint == route.size() and flat_end < .9,
		"Player walks the Cima passage and refuge trail %s (pos=%s target=%s)" % [label,actor.position,end])
	check(blocked_ticks <= 1 and max_step < .42,
		"Northern walking route has no wall or impossible step %s (blocked=%d step=%.2f)" % [label,blocked_ticks,max_step])
	actor.free()
	await process_frame


func _check_bot_paths(world: World) -> void:
	var entry := preload("res://scripts/bot_ai/NorthNavigation.gd").ENTRY
	var exit := preload("res://scripts/bot_ai/NorthNavigation.gd").EXIT
	var refuge := Vector3(North.REFUGE.x,0,North.REFUGE.y)
	var outbound: Array = world.north_nav.find_path(entry,refuge)
	var home: Array = world.north_nav.find_path(refuge,exit)
	check(outbound.size() > 8 and outbound.back() == refuge,
		"Northern bot guide routes from the mainland overlap to the refuge")
	check(home.size() > 8 and home.back() == exit,
		"Northern bot guide routes back to the mainland overlap")
	var beach := Vector3(532,0,-680)
	var collado := Vector3(500,0,-1200)
	var coast_route: Array = world.north_nav.find_path(beach,collado)
	var refuge_beach: Array = world.north_nav.find_path(refuge,beach)
	for pair in [[refuge,beach],[beach,refuge],[beach,collado],[collado,beach]]:
		var escort := world.find_path_tamed_wolf(pair[0],pair[1])
		check(not escort.is_empty() and escort.back() == pair[1],"Tamed wolf follows the northern guide "+str(pair))
		for p: Vector3 in escort:
			if p.x < 0.0:
				continue
			if world.clamp_tamed_wolf_position(p) != p or not world.is_tamed_wolf_allowed_at(p):
				check(false,"Tamed wolf can cross the coastal trail at "+str(p))
				break
	check(coast_route.size() > 60 and coast_route.back() == collado,
		"Northern bot guide follows the coastal footpath from beach to green collado")
	check(refuge_beach.size() > 120 and refuge_beach.back() == beach,
		"Northern bot guide connects the refuge, Cima trail and northern beach")
	for p: Vector3 in coast_route:
		if NorthCoast.contains(p) or p.x > GameConst.NORTH_EAST:
			check(not world.is_bot_blocked_at(p,.15),
				"Coastal bot route is unblocked at "+str(p))
	for p: Vector3 in outbound:
		if North.contains(p):
			var blocked := world.is_bot_blocked_at(p,.15)
			if blocked:
				print("NORTH_BLOCK_DETAIL p=",p," depth=",world.get_river_depth_at(p),
					" tree=",world.north_terrain.tree_blocked(world,p,.15,Vector2.INF),
					" contains=",North.contains(p)," passage=",North.in_passage(p),
					" near_blocker=",world._is_near_wildlife_blocker(p,.15))
			var depth := world.get_river_depth_at(p)
			var dry_or_ford: bool = depth <= .02 or (North.ford_at(p) and depth <= .45)
			check(dry_or_ford and not blocked,
				"Northern bot route stays dry or uses only the shallow ford, unblocked at "+str(p))

func _check_bot_travel(world: World, start: Vector3, goal: Vector3, label: String, limit := 14000) -> void:
	var manager := SurvivorBotManager.new()
	root.add_child(manager)
	manager.world = world
	var proxy := Node3D.new()
	world.add_child(proxy)
	if not North.Pass.inside_gallery(start):
		start.y = world._get_exact_ground_y(start.x,start.z)
	if not North.Pass.inside_gallery(goal):
		goal.y = world._get_exact_ground_y(goal.x,goal.z)
	proxy.global_position = start
	proxy.set_meta("saved_pos",start)
	var state := {"bot_id":902,"proxy":proxy,"path":[],"path_timer":0.0,"path_idx":0,
		"rot":0.0,"stuck_timer":0.0,"_stuck_count":0,"avoid_t":0.0,"avoid_sign":1.0,
		"health":100.0,"hunger":90.0,"thirst":90.0,"pos":start}
	var ticks := 0
	for tick in limit:
		ticks = tick+1
		manager._move_bot_towards(state,goal,3.8,.05,"walk")
		if Vector2(proxy.global_position.x-goal.x,proxy.global_position.z-goal.z).length() < .8:
			break
	var reached := Vector2(proxy.global_position.x-goal.x,proxy.global_position.z-goal.z).length() < .8
	if North.Pass.inside_gallery(start) or North.Pass.inside_gallery(goal):
		reached = reached and absf(proxy.global_position.y-goal.y)<.35
	print("NORTH_BOT ",label," start=",start," pos=",proxy.global_position," goal=",goal,
		" reached=",reached," ticks=",ticks," path_goal=",state.get("_path_goal",Vector3.INF),
		" block=",state.get("_last_step_block",{}))
	check(reached,"Bot travels through the northern network "+label)
	manager.free()
	proxy.free()
	await process_frame

func _check_refuge(world: World) -> void:
	for id in ["north_refuge_axe","north_refuge_matches","north_refuge_food","north_refuge_bottle","north_refuge_log_0"]:
		check(world.world_actions_by_id.has(id),"Refuge supply exists: "+id)
	var center := Vector3(-526,0,-1238)
	var yaw := deg_to_rad(NorthSites.HUT_YAW)
	var door := center + Vector3(-2.8,0,0).rotated(Vector3.UP,yaw)
	door.y = world._get_ground_height(door)+.2
	var inside := center
	inside.y = world._get_ground_height(inside)+.2
	var hit := world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(door,inside,1))
	check(hit.is_empty(),"Refuge doorway remains passable")
	var side := center + Vector3(2.2,0,0).rotated(Vector3.UP,yaw)
	side.y = world._get_ground_height(side)+1.1
	var wall_hit := world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(inside+Vector3.UP,side,1))
	check(not wall_hit.is_empty(),"Refuge wall blocks movement")
	var high_side := side
	high_side.y = world._get_ground_height(side)+1.9
	var high_hit := world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(inside+Vector3.UP*1.8,high_side,1))
	check(not high_hit.is_empty(),"Refuge wall reaches the roof instead of stopping at chest height")
	var roof_hit := world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(inside+Vector3.UP*.5,inside+Vector3.UP*3.4,1))
	check(not roof_hit.is_empty(),"Refuge roof collision shelters the interior")
	var slope := center + Vector3(0,0,2.35).rotated(Vector3.UP,yaw)
	slope.y = world._get_ground_height(slope)+1.25
	var slope_hit := world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(inside+Vector3.UP*1.25,slope,1))
	check(not slope_hit.is_empty(),"Sloped A-frame roof blocks the survivor before visual clipping")
	check(world._is_player_in_house(inside),"Northern refuge counts as weather shelter")
	var exposed := center + Vector3(-4.2,0,0).rotated(Vector3.UP,yaw)
	exposed.y = world._get_ground_height(exposed)+.2
	check(not world._is_player_in_house(exposed),"Northern refuge shelter ends outside its doorway")
	await _check_refuge_entry(world,door,inside)

func _check_refuge_entry(world: World, door: Vector3, inside: Vector3) -> void:
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	actor.position = door
	actor.position.y = world._get_exact_ground_y(door.x,door.z)+.03
	actor.velocity = Vector3.ZERO
	actor.walk_speed = 3.2
	await physics_frame
	Input.action_press("move_forward")
	for tick in 420:
		var heading := inside-actor.position
		heading.y = 0
		actor.rotation.y = atan2(-heading.x,-heading.z)
		for substep in 4:
			actor._physics_process_impl(1.0/60.0)
		await physics_frame
		if Vector2(actor.position.x-inside.x,actor.position.z-inside.z).length() < .48:
			break
	Input.action_release("move_forward")
	var flat := Vector2(actor.position.x-inside.x,actor.position.z-inside.z).length()
	print("NORTH_REFUGE entry pos=",actor.position," inside=",inside," flat=",flat)
	check(flat < .55,"Player walks through the northern refuge doorway (pos=%s target=%s)" % [actor.position,inside])
	var picked := 0
	for id in ["north_refuge_axe","north_refuge_matches","north_refuge_food","north_refuge_bottle","north_refuge_log_0"]:
		var action: WorldAction = world.world_actions_by_id.get(id)
		if action == null:
			continue
		actor.position = action.position
		actor._held_item_reference = null
		await world._execute_world_action(action,actor)
		if world.is_action_depleted(id):
			picked += 1
	print("NORTH_REFUGE picked=",picked," inventory=",actor.inventory.items.size())
	check(picked == 5,"Player can pick up every northern refuge supply (%d/5)" % picked)
	var supplies := {}
	for item in actor.inventory.items:
		supplies[item.item_name] = item
	var axe = supplies.get("Hacha")
	var matches = supplies.get("Cerillas")
	var food = supplies.get("Lata de comida")
	var bottle = supplies.get("Botella de plastico")
	check(axe != null and axe.item_type == "tool_axe" and axe.durability > 0.0,
		"Northern refuge axe is a usable felling tool")
	check(matches != null and matches.item_type == "tool_matches" and matches.durability >= 10.0,
		"Northern refuge matches carry their real fire-lighting charges")
	check(food != null and food.item_type == "food" and food.use_value >= 30.0,
		"Northern refuge canned food is nourishing")
	check(bottle != null and bottle.item_type == "misc",
		"Northern refuge empty bottle enters the inventory")
	if bottle != null:
		await _check_lake_bottle_fill(world,actor,bottle)
	actor.free()
	await process_frame

func _lake_bank(world: World) -> Dictionary:
	var centre := North.LAKE_CENTER
	for i in 48:
		var dir := Vector2.RIGHT.rotated(TAU*i/48.0)
		var previous := Vector3.INF
		for step in 240:
			var point := centre + dir*(120.0-step*.5)
			var p := Vector3(point.x,0,point.y)
			p.y = world._get_ground_height(p)
			if world.get_river_depth_at(p) > .05:
				if previous.is_finite():
					return {"bank":previous,"water":p}
				break
			previous = p
	return {}

func _check_lake_bottle_fill(world: World, actor: Walker, bottle) -> void:
	var probe := _lake_bank(world)
	check(not probe.is_empty(),"Northern lake exposes a dry bank within arm's reach of deep water")
	if probe.is_empty():
		return
	var bank: Vector3 = probe.bank
	var water: Vector3 = probe.water
	actor.position = bank
	actor.velocity = Vector3.ZERO
	var toward := water-bank
	toward.y = 0
	actor.rotation.y = atan2(-toward.x,-toward.z)
	actor._update_walk_motion(.1,0)
	actor.camera.look_at(water)
	if actor.hands == null:
		actor.hands = preload("res://scripts/PlayerHands.gd").new()
		actor.add_child(actor.hands)
	actor.clear_hands()
	var tap := actor._get_interaction_target() as WorldAction
	if tap == null or tap.action_type != "drink_water":
		# The camera height differs in the lightweight fixture. Query the same
		# production water action along the exact eye-to-water ray before failing.
		tap = world.west_water_target(actor,actor.camera.global_position,water,3.5)
	check(tap != null and tap.action_type == "drink_water",
		"Northern lake offers a real drink/refill interaction from the dry bank")
	if tap == null:
		return
	actor.stats.thirst = 20.0
	tap.interact(actor)
	world._tick_drink_hold(1.0)
	check(actor.stats.thirst > 20.0,"Player can drink directly from the northern lake")
	actor.cancel_active_action()
	var index: int = actor.inventory.items.find(bottle)
	check(index >= 0,"Northern bottle remains in inventory before filling")
	if index < 0:
		return
	actor._select_held_item(index)
	check(tap.get_interaction_text(actor).contains("Llenar"),
		"Northern lake refill prompt appears for the refuge bottle")
	await world.handle_world_action(tap,actor)
	check(actor.get_held_item() == bottle and bottle.item_name == "Botella de agua llena" and bottle.durability >= 99.0,
		"Refuge bottle fills with northern lake water (name=%s durability=%.1f)" % [bottle.item_name,bottle.durability])


func _refuge_points(world: World) -> Dictionary:
	var center: Vector3 = NorthSites.HUT_POS
	center.y = world._get_ground_height(center)
	var yaw := deg_to_rad(NorthSites.HUT_YAW)
	var inside := center
	inside.y = world._get_ground_height(inside)+.2
	var exposed := center + Vector3(-4.2,0,0).rotated(Vector3.UP,yaw)
	exposed.y = world._get_ground_height(exposed)+.2
	return {"inside":inside,"exposed":exposed}

func _thermal_probe(actor: Walker, pos: Vector3, world: World) -> Dictionary:
	actor.position = pos
	actor.stats.wetness = .65
	actor.stats.body_temperature = 35.2
	actor.stats.thermal_target = 35.2
	actor.stats.thermal_rest_target = 35.2
	# The same inputs Main supplies every frame: 0 °C, a 12 m/s night wind and
	# no fire, movement or clothing bonus. Only the queried roof state changes.
	var sheltered := world._is_player_in_house(pos)
	actor.stats.tick(30.0,false,0.0,sheltered,0.0,true,false,false,0.0,false,false,0.0,12.0)
	return {"sheltered":sheltered,"target":actor.stats.thermal_rest_target,"body":actor.stats.body_temperature}

func _check_refuge_survival(world: World) -> void:
	var points := _refuge_points(world)
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	var weather := WeatherDouble.new()
	world.add_child(weather)
	world.hud = weather
	world.player = actor
	# Rain must wet the survivor at the open approach but not under the roof.
	actor.position = points.exposed
	actor.wetness = 0.0
	actor.stats.wetness = 0.0
	world._cached_in_house = world._is_player_in_house(actor.global_position)
	world._weather_effect_timer = 0.0
	world._tick_weather(2.0)
	var exposed_wet := float(actor.stats.wetness)
	check(actor._rain_wetting and exposed_wet > .15,
		"Northern storm wets the exposed refuge approach (wet=%.2f)" % exposed_wet)
	actor.position = points.inside
	actor.wetness = 0.0
	actor.stats.wetness = 0.0
	actor._rain_wetting = true
	world._cached_in_house = world._is_player_in_house(actor.global_position)
	world._weather_effect_timer = 0.0
	world._tick_weather(2.0)
	check(world._cached_in_house and not actor._rain_wetting and actor.stats.wetness <= .001,
		"Northern refuge roof stops rain wetting (inside=%s wet=%.2f)" % [world._cached_in_house,actor.stats.wetness])
	# A roof is useful only if it changes the thermal outcome, not merely the
	# rain particle gate. Compare the real shelter query at both positions.
	var outside := _thermal_probe(actor,points.exposed,world)
	var inside := _thermal_probe(actor,points.inside,world)
	print("NORTH_REFUGE_SURVIVAL rain_out=",exposed_wet," thermal_out=",outside," thermal_in=",inside)
	check(not outside.sheltered and inside.sheltered and inside.target > outside.target + 1.5
		and inside.body > outside.body + .8,
		"Northern refuge gives a real cold-weather survival benefit: outside=%s inside=%s" % [outside,inside])
	world.player = null
	actor.free()
	weather.free()
	await process_frame

func _check_survival_systems(world: World) -> void:
	var manager := SurvivorBotManager.new()
	root.add_child(manager)
	manager.world = world
	var from := Vector3(-500,0,-1260)
	from.y = world._get_exact_ground_y(from.x,from.z)
	var water: Vector3 = manager._nearest_water_pos(from,{})
	check(water.is_finite() and North.contains(water) and world.get_river_depth_at(water) <= .02 and world._is_near_lake(water,1.5),
		"Thirsty bots find a dry northern lakeshore from the upper valley: "+str(water))
	var preferred := Vector3(-310,0,-956)
	preferred.y = world._get_exact_ground_y(preferred.x,preferred.z)
	var camp: Vector3 = manager._find_valid_camp_spot(preferred,preferred)
	check(camp.is_finite() and North.contains(camp) and manager._is_valid_camp_pos(camp),
		"Bots can claim a valid camp inside the first northern valley: "+str(camp))
	if camp.is_finite():
		check(not North.on_trail(camp,2.2) and Vector2(camp.x-North.REFUGE.x,camp.z-North.REFUGE.y).length() >= 18.0 \
			and Vector2(camp.x-North.LANDING.x,camp.z-North.LANDING.y).length() >= 16.0,
			"Northern camps keep the trail, refuge and landing clear")
	var north_pois := []
	for poi: Dictionary in manager._explore_pois():
		if North.contains(poi.pos):
			north_pois.append(poi)
	check(north_pois.size() >= 8,"Exploration covers the passage, clearings, lake shores and refuge (%d)" % north_pois.size())
	for poi: Dictionary in north_pois:
		var pos: Vector3 = poi.pos
		var path: Array = world.north_nav.find_path(preload("res://scripts/bot_ai/NorthNavigation.gd").ENTRY,pos)
		check(not path.is_empty(),"Northern guide admits exploration POI "+str(pos))
	var tree_target: Dictionary = world._find_bot_tree_target(Vector3(-310,0,-956),120.0,camp)
	check(not tree_target.is_empty() and North.contains(tree_target.pos),
		"Bot firewood search owns real trees in the northern forest")
	var fruit := 0
	for site: Vector4 in world.north_terrain.fruit_trees:
		var pos := Vector3(site.x,site.y,site.z)
		if world.world_actions_by_id.has("pick_fruit_%d" % world._tree_slot_id(pos)):
			fruit += 1
	check(fruit == world.north_terrain.fruit_trees.size(),
		"Every baked northern fruit tree has its persistent pickup action (%d/%d)" % [fruit,world.north_terrain.fruit_trees.size()])
	manager.free()


func _check_mushrooms(world: World) -> void:
	var pos := Vector3.INF
	for cell: Vector2i in world.north_terrain.mushrooms:
		var sites: PackedVector3Array = world.north_terrain.mushrooms[cell]
		if not sites.is_empty():
			pos = sites[0]
			break
	check(pos.is_finite(),"Northern bake contains streamed mushrooms")
	if not pos.is_finite():
		return
	var observer := Node3D.new()
	world.add_child(observer)
	world.player = observer
	observer.global_position = pos
	world._update_north_mushrooms()
	var id := North.mushroom_id(pos)
	var action: WorldAction = world.world_actions_by_id.get(id)
	check(action != null and action.action_type == "eat_food" and str(action.get_meta("item_name")) == "Seta amanita",
		"Northern mushroom streams in as a persistent food action near a visitor")
	observer.global_position = Vector3(0,0,300)
	world._update_north_mushrooms()
	check(not world.world_actions_by_id.has(id),
		"Northern mushroom streams out without duplicating its persistent id")
	world.player = null
	observer.free()

func _check_wildlife_connectivity(world: World) -> void:
	var outside := Vector3(-150,0,-330)
	var inside := Vector3(-420,0,-1010)
	var inward: Array = world.find_path_wildlife(outside,inside)
	var outward: Array = world.find_path_wildlife(inside,outside)
	check(inward.size() > 4 and (inward.back() as Vector3).distance_squared_to(inside) < .01,
		"Wildlife can path back into the northern valley through the pass")
	check(outward.size() > 4 and (outward.back() as Vector3).distance_squared_to(outside) < .01,
		"Wildlife can path out of the northern valley through the pass")
	var tamed_in: Array = world.find_path_tamed_wolf(outside,inside)
	var tamed_out: Array = world.find_path_tamed_wolf(inside,outside)
	check(tamed_in.size() > 4 and tamed_out.size() > 4,
		"A tamed wolf can follow its owner across the northern handoff")

func _check_wildlife(world: World) -> void:
	var counts := {"deer":0,"fox":0,"wolf":0,"bear":0,"bird":0}
	for node in get_nodes_in_group("wildlife"):
		if (node is WildlifeController or node is BirdController) and North.contains(node.global_position):
			counts[node.animal_type] += 1
			if node is WildlifeController:
				check((node as WildlifeController)._clamp_movement_position(node.global_position).distance_squared_to(node.global_position) < .01,
					"Northern wildlife movement clamp keeps "+node.animal_type+" in the joined pass")
	check(int(counts.deer) >= 3 and int(counts.fox) == 3 and int(counts.wolf) == 3 and int(counts.bear) == 1 and int(counts.bird) == 2,
		"Northern fauna populates without increasing predator census: "+str(counts))
	for kind in ["deer","fox"]:
		for home: Vector3 in NorthAnimals.HOMES[kind].slice(0,2):
			check(world.north_wildlife.patrol(kind,home,RandomNumberGenerator.new()).size() >= 12,
				"Northern %s habitat has a connected patrol at %s" % [kind,home])
	var bear_route: Array = world.north_wildlife.patrol("bear",NorthAnimals.BEARS[0],RandomNumberGenerator.new())
	check(bear_route.size() >= 12,"Northern bear territory is connected")
	for p: Vector3 in bear_route:
		check(world.north_wildlife.allows(p) and world.get_river_depth_at(p) <= .02,
			"Northern bear patrol stays on dry traversable ground")

func _check_flight(world: World) -> void:
	var heli = null
	for candidate in world.helicopters.values():
		if is_instance_valid(candidate):
			heli = candidate
			break
	check(heli != null,"A real helicopter exists for northern flight regression")
	if heli == null:
		return
	var pad := Vector3(North.LANDING.x,0,North.LANDING.y)
	pad.y = world._get_exact_ground_y(pad.x,pad.z)
	var site: Vector3 = heli.scan_landing(pad,42.0,0.0,true)
	check(site.is_finite() and Vector2(site.x-pad.x,site.z-pad.z).length() < 8.0,
		"Autopilot landing scan accepts the northern clearing: "+str(site))
	var lake := Vector3(North.LAKE_CENTER.x,0,North.LAKE_CENTER.y)
	lake.y = world._get_exact_ground_y(lake.x,lake.z)
	check(not heli.scan_landing(lake,20.0,0.0,true).is_finite(),
		"Autopilot landing scan rejects the northern lake bed")
	var travel := FlightTravel.new()
	var south := Vector3(-150,0,-330)
	var outbound: Array = travel._north_air_route(south,pad)
	var back: Array = travel._north_air_route(pad,south)
	check(outbound.size() >= 4 and back.size() == outbound.size(),
		"Northern autopilot uses the air corridor in both directions")
	if outbound.size() >= 2:
		var descending := true
		for i in range(1,outbound.size()):
			descending = descending and (outbound[i] as Vector3).z < (outbound[i-1] as Vector3).z
		check(descending,"Outbound air gates progress north through the pass")
	var cruise: float = travel._cruise_altitude(heli,south,pad,outbound)
	check(cruise >= 100.0 and cruise <= 150.0,
		"Northern air corridor cruise stays below the existing ceiling and above trees (%.1f)" % cruise)
