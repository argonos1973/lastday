extends SceneTree
## Real capsules, both bot navigators, and occupied rowboats cross the bare fords.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const BRIDGE_SITES := [Vector3(8,0,-65), Vector3(8,0,385.5)]
const APPROACH := 13.0

class Walker extends Fixtures.TestPlayer:
	func _ready() -> void:
		super()
		_create_body()

var errors := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, text: String) -> void:
	print("PASS " if ok else "FAIL ", text)
	if not ok:
		errors += 1

func run() -> void:
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = true
	world.add_child(world.net)
	world._road_segments = world._generate_road_segments()
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(false)
	await physics_frame
	await physics_frame
	check(get_nodes_in_group("river_bridge").is_empty() and world.wildlife_blockers.is_empty(),
		"River generation leaves no bridges or bridge navigation blockers")
	for center: Vector3 in BRIDGE_SITES:
		_geometry(world,center)
	await _roads(world)
	var fords := _road_fords(world)
	if "--bots-only" in OS.get_cmdline_user_args():
		_bots(world,fords)
		world.free()
		print("RIVER_CROSSING_ERRORS=",errors)
		quit(1 if errors else 0)
		return
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	for ford: Dictionary in fords:
		for direction in [-1.0,1.0]:
			await _walk(world,actor,ford,direction)
	world.net.is_dedicated_server = false
	for center: Vector3 in BRIDGE_SITES:
		for direction in [-1.0,1.0]:
			await _row(world,actor,center,direction)
	world.net.is_dedicated_server = true
	actor.free()
	world.player = null
	_bots(world,fords)
	world.free()
	print("RIVER_CROSSING_ERRORS=",errors)
	quit(1 if errors else 0)

func _geometry(world: Fixtures.TestWorld, center: Vector3) -> void:
	var space := world.get_world_3d().direct_space_state
	var support := true
	var max_error := 0.0
	for x in [-2.0,0.0,2.0]:
		for z in [-4.0,0.0,4.0]:
			var point := center+Vector3(x+.35,0,z+.6)
			if world.get_river_depth_at(point) <= .05:
				continue
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(point+Vector3.UP*6,point-Vector3.UP*3,1))
			if hit.is_empty():
				support = false
				continue
			max_error = maxf(max_error,absf(hit.position.y-world._get_exact_ground_y(point.x,point.z)))
			support = support and hit.position.y < world.get_river_surface_y_at(point)+.1
	check(support and max_error < .001,
		"Site z=%.1f: physical bed and server agree between grid vertices without an invisible deck (error=%.3f)" % [center.z,max_error])
	var expected := 1.25 if center.z < 0 else world.FORD_DEPTH
	check(is_equal_approx(world.get_river_depth_at(center),expected),
		"Site z=%.1f: existing channel depth is preserved" % center.z)

## The northern road bends west of the removed bridge; follow its actual ford.
func _road_fords(world: Fixtures.TestWorld) -> Array:
	var fords := []
	for site: Vector3 in BRIDGE_SITES:
		var nearest := {}
		var distance := 25.0
		for i in world._road_segments.size():
			var segment: Dictionary = world._road_segments[i]
			var point: Vector3 = segment.center
			if world.get_river_depth_at(point) < world.FORD_DEPTH-.01:
				continue
			if point.distance_to(site) >= distance:
				continue
			distance = point.distance_to(site)
			var yaw := deg_to_rad(float(segment.yaw))
			nearest = {"center":point,"along":Vector3(cos(yaw),0,-sin(yaw)),"index":i}
		check(not nearest.is_empty(),"A shallow road ford remains near z=%.1f" % site.z)
		if nearest.is_empty():
			continue
		var route: Array[Vector3] = []
		for side in [-1,1]:
			var bank: Array[Vector3] = []
			var index: int = nearest.index+side
			while index >= 0 and index < world._road_segments.size():
				var point: Vector3 = world._road_segments[index].center
				bank.append(point)
				if point.distance_to(nearest.center) >= APPROACH and not world._is_near_river(point,7.0):
					break
				index += side
			check(not bank.is_empty() and not world._is_near_river(bank.back(),7.0),
				"The road reaches dry land beyond each river bank")
			if side == -1:
				bank.reverse()
				route.append_array(bank)
				route.append(nearest.center)
			else:
				route.append_array(bank)
		nearest["route"] = route
		fords.append(nearest)
		var across := Vector3(nearest.along.z,0,-nearest.along.x)
		for side in [-2.0,0.0,2.0]:
			var point: Vector3 = nearest.center+across*side
			check(world._is_bot_river_ford(point) == 1.0 and world._is_bot_river_dry_cell(point) == 1.0,
				"Ford near z=%.1f: both navigation graphs use the road's full width" % site.z)
	return fords

func _roads(world: Fixtures.TestWorld) -> void:
	world._create_road()
	await preload("res://scripts/CityExpansion.gd")._ford(world)
	var north := INF
	var max_lift := 0.0
	var samples := 0
	for segment: Dictionary in world._road_segments:
		north = minf(north,segment.center.z)
	var overlays := world.find_children("DirtRoad_*","MeshInstance3D",false,false)
	overlays.append(world.get_node("FordGravel"))
	for road in overlays:
		var vertices: PackedVector3Array = road.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		for point in vertices:
			for center: Vector3 in BRIDGE_SITES:
				if absf(point.z-center.z) > APPROACH or absf(point.x-center.x) > 6:
					continue
				samples += 1
				max_lift = maxf(max_lift,point.y-world._get_ground_height(point))
	check(north < -100.0,"The northern road remains connected beyond the river")
	check(samples > 100 and max_lift < .04,
		"Road and gravel follow both riverbeds (samples=%d lift=%.3f)" % [samples,max_lift])

func _walk(world: Fixtures.TestWorld, actor: Walker, ford: Dictionary, direction: float) -> void:
	var center: Vector3 = ford.center
	var route: Array = ford.route.duplicate()
	if direction < 0:
		route.reverse()
	actor.position = route.front()
	actor.position.y = world._get_exact_ground_y(actor.position.x,actor.position.z)+.025
	actor.velocity = Vector3.ZERO
	actor._water_query_timer = .25
	var waded := false
	var shallow := true
	var highest := 0.0
	var waypoint := 1
	Input.action_press("move_forward")
	for tick in 2400:
		await physics_frame
		var heading: Vector3 = route[waypoint]-actor.position
		heading.y = 0
		actor.rotation.y = atan2(-heading.x,-heading.z)
		actor._physics_process_impl(1.0/60.0)
		highest = maxf(highest,actor.position.y)
		waded = waded or actor.is_in_water
		shallow = shallow and not actor._is_swimming and actor._water_depth <= world.FORD_DEPTH+.06
		if Vector2(actor.position.x-route[waypoint].x,actor.position.z-route[waypoint].z).length() < .6:
			waypoint += 1
			if waypoint == route.size():
				break
	Input.action_release("move_forward")
	check(waypoint == route.size() and world.get_river_depth_at(actor.position) <= .05 and waded and shallow and highest < world.get_river_surface_y_at(center)+.25,
		"Ford z=%.1f dir=%s: player wades across without swimming or floating (pos=%s)" % [center.z,direction,actor.position])

func _row(world: Fixtures.TestWorld, actor: Walker, center: Vector3, direction: float) -> void:
	var along: Vector3 = world.get_river_current_at(center).normalized()*direction
	var boat := Fixtures.TestBoat.new()
	boat.position = center-along*6
	boat.position.y = world.get_river_surface_y_at(boat.position)-boat.FLOAT_OFFSET
	boat.rotation.y = atan2(along.x,along.z)
	world.lake_rowboat = boat
	world.add_child(boat)
	boat.set_process(false)
	boat.set_physics_process(false)
	actor.position = boat.position
	await physics_frame
	await physics_frame
	boat.request_action(1,"enter")
	check(boat.occupant == 1 and actor.rowing_boat == boat,"Rower boards normally at z=%.1f" % center.z)
	var skeleton: Skeleton3D = actor._find_skeleton(actor.third_person_model)
	var clear := true
	for tick in 360:
		boat.accept_input(1,Vector2(0,-1))
		boat.simulate(1.0/30.0)
		boat.wave_seconds += 1.0/30.0
		boat._process(1.0/30.0)
		skeleton.force_update_all_bone_transforms()
		var head := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_Head")).origin)+Vector3.UP*.17
		clear = clear and world.get_world_3d().direct_space_state.intersect_ray(
			PhysicsRayQueryParameters3D.create(head,head+Vector3.UP*4,1)).is_empty()
		if (boat.position-center).dot(along) > 5.5:
			break
	check((boat.position-center).dot(along) > 5.5 and clear,
		"Ford z=%.1f dir=%s: actual hull and animated rower pass without overhead collisions (pos=%s)" %
		[center.z,direction,boat.position])
	actor.end_rowing(center+Vector3(0,.1,18))
	boat.occupant = 0
	boat.free()
	world.lake_rowboat = null

func _bots(world: Fixtures.TestWorld, fords: Array) -> void:
	var manager := SurvivorBotManager.new()
	root.add_child(manager)
	manager.world = world
	var proxy := Node3D.new()
	world.add_child(proxy)
	for navigator in [world._new_nav_pathfinding(),NavPathfinding.new()]:
		world.bot_nav = navigator
		if navigator.has_method("build_with_ford"):
			navigator.build_with_ford(world.wildlife_blockers,world.river_segments_data,world._is_bot_river_ford)
		else:
			navigator.build(world.wildlife_blockers,world.river_segments_data,world._is_bot_river_ford)
		for ford: Dictionary in fords:
			var center: Vector3 = ford.center
			var along: Vector3 = ford.along
			var across := Vector3(along.z,0,-along.x)
			for lateral in [0.0,6.0]:
				for direction in [-1.0,1.0]:
					var start: Vector3 = (ford.route.front() if direction > 0 else ford.route.back())-across*lateral
					var goal: Vector3 = (ford.route.back() if direction > 0 else ford.route.front())+across*lateral
					check(world.get_river_depth_at(start) <= .05 and world.get_river_depth_at(goal) <= .05,
						"Bot approach and destination lie on opposite dry banks")
					start.y = world._get_exact_ground_y(start.x,start.z)-.025
					proxy.position = start
					var state := {"bot_id":902,"proxy":proxy,"path":[],"path_timer":0.0,"path_idx":0,
						"rot":0.0,"stuck_timer":0.0,"_stuck_count":0,"avoid_t":0.0,"avoid_sign":1.0}
					var step_height := 0.0
					var deepest := 0.0
					for tick in 1200:
						var before_y := proxy.position.y
						manager._move_bot_towards(state,goal,3.8,.05,"walk")
						step_height = maxf(step_height,absf(proxy.position.y-before_y))
						deepest = maxf(deepest,world.get_river_depth_at(proxy.position))
						if Vector2(proxy.position.x-goal.x,proxy.position.z-goal.z).length() < .7:
							break
					var reached := Vector2(proxy.position.x-goal.x,proxy.position.z-goal.z).length() < .7
					if not reached:
						print("CROSSING_BLOCK ",{"goal":goal,"goal_depth":world.get_river_depth_at(goal),"reached":reached,"blocked":manager._last_step_block_diag})
					check(reached and world.get_river_depth_at(proxy.position) <= .05 and deepest > .05 and deepest <= 1.3 and step_height < .25,
						"%s ford z=%.1f lateral=%s dir=%s: bot reaches the opposite dry bank (pos=%s depth=%.2f step=%.2f)" %
						[navigator.get_class(),center.z,lateral,direction,proxy.position,deepest,step_height])
	proxy.free()
	manager.free()
