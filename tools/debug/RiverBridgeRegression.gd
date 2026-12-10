extends SceneTree
## Real capsule, AI path/step logic, and independent rays through exported art.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Bridges = preload("res://scripts/RiverBridges.gd")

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
	check(world._river_bridges.size() == 2, "Both road crossings have a physical bridge")
	for bridge: Node3D in world._river_bridges:
		await _geometry(world, bridge)
	await _roads(world)
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	for bridge: Node3D in world._river_bridges:
		for direction in [-1.0, 1.0]:
			await _walk(world, actor, bridge, direction)
	world.net.is_dedicated_server = false
	for bridge: Node3D in world._river_bridges:
		for direction in [-1.0, 1.0]:
			await _row(world, actor, bridge, direction)
	world.net.is_dedicated_server = true
	actor.free()
	world.player = null
	await _bots(world)
	world.free()
	print("RIVER_BRIDGE_ERRORS=", errors)
	quit(1 if errors else 0)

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
			if Bridges.surface_height(world._river_bridges,point) == -INF:
				continue
			samples += 1
			max_lift = maxf(max_lift,point.y-world._get_ground_height(point))
	check(north < -100.0, "Bridge height cannot truncate the northern road's terrain slope scan")
	check(samples > 100 and max_lift < .04,
		"Actual road and ford meshes stay on the bed under both bridges (samples=%d lift=%.3f)" % [samples,max_lift])

func _geometry(world: Fixtures.TestWorld, bridge: Node3D) -> void:
	var art: Node3D = load(Bridges.MODEL).instantiate()
	bridge.add_child(art)
	var mesh: MeshInstance3D = art.find_children("*", "MeshInstance3D", true, false)[0]
	var bounds := mesh.transform * mesh.get_aabb()
	check(bounds.size.z <= 18.1 and bounds.size.x <= 2.3 and bounds.end.y <= 3.1,
		"%s: compact log bridge retains the supplied model's open silhouette" % bridge.name)
	check(mesh.mesh.get_surface_count() == 1, "%s: bark and beams share one draw surface" % bridge.name)
	var body := StaticBody3D.new()
	body.collision_layer = 64
	body.collision_mask = 0
	var shape := CollisionShape3D.new()
	shape.shape = mesh.mesh.create_trimesh_shape()
	body.add_child(shape)
	world.add_child(body)
	body.global_transform = mesh.global_transform
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var error := 0.0
	var supports := true
	# Sample each original log's crown across the usable width. The six-mm
	# seams stay visual; the capsule walks on a continuous support profile.
	var half_length := float(Bridges.SPEC.data.profile.back()[0])
	var count := ceili(2.0*half_length/float(Bridges.SPEC.data.log_pitch))
	for i in count:
		for x in [-.75, 0.0, .75]:
			var point := bridge.global_position + Vector3(x, 0, -half_length+(i+.5)*2.0*half_length/count)
			var a := point + Vector3.UP*10
			var b := point - Vector3.UP*2
			var visible := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 64))
			var physical := space.intersect_ray(PhysicsRayQueryParameters3D.create(a, b, 1))
			if visible.is_empty() or physical.is_empty():
				supports = false
				continue
			error = maxf(error, absf(visible.position.y-physical.position.y))
			supports = supports and absf(world._get_exact_ground_y(point.x,point.z)-physical.position.y) < .035
	check(supports and error < .04, "%s: original logs, collision and server support agree (%.3f m)" % [bridge.name,error])
	var joins := true
	for side in [-1.0, 1.0]:
		var end := bridge.global_position+Vector3(0,0,side*half_length)
		joins = joins and world.get_river_depth_at(end) <= .05 and absf(Bridges.deck_height(side*half_length)-world._get_ground_height(end)) < .08
	check(joins, "%s: both ends meet the dry banks without a floating ramp" % bridge.name)
	var edge := bridge.global_position+Vector3(-2,Bridges.deck_height(0)+.5,0)
	check(space.intersect_ray(PhysicsRayQueryParameters3D.create(edge,edge+Vector3.RIGHT*4,65)).is_empty(),
		"%s: no invisible railings remain above the open log deck" % bridge.name)
	var water: float = world.get_river_surface_y_at(bridge.global_position)
	var clear := true
	for offset in [-1.5, 0.0, 1.5]:
		for elevation in [.2, 1.0, 1.8]:
			var start := bridge.global_position+Vector3(-5,water+elevation,offset)
			clear = clear and space.intersect_ray(PhysicsRayQueryParameters3D.create(start,start+Vector3.RIGHT*10,1)).is_empty()
	check(clear, "%s: central boat corridor has 1.8 metres of unobstructed headroom" % bridge.name)
	body.free()
	art.free()

func _walk(world: Fixtures.TestWorld, actor: Walker, bridge: Node3D, direction: float) -> void:
	var center := bridge.global_position
	var beyond := float(Bridges.SPEC.data.profile.back()[0])+3.0
	actor.position = center + Vector3(0,.12,-direction*beyond)
	actor.rotation.y = PI if direction > 0 else 0.0
	actor.velocity = Vector3.ZERO
	actor._water_query_timer = .25
	var highest := 0.0
	var dry := true
	var support_error := 0.0
	Input.action_press("move_forward")
	for tick in 1500:
		await physics_frame
		actor._physics_process_impl(1.0/60.0)
		var z := actor.global_position.z-center.z
		highest = maxf(highest,actor.position.y)
		if absf(z) < 4.0:
			dry = dry and not actor.is_in_water and not actor._is_swimming
			support_error = maxf(support_error,absf(actor.position.y-Bridges.deck_height(z)))
		if z*direction > beyond-.5:
			break
	Input.action_release("move_forward")
	check((actor.position.z-center.z)*direction > beyond-.5 and highest > Bridges.deck_height(0)-.1 and dry and support_error < .1,
		"%s: real player crosses %s on dry deck (pos=%s, support=%.3f)" % [bridge.name,direction,actor.position,support_error])

func _row(world: Fixtures.TestWorld, actor: Walker, bridge: Node3D, direction: float) -> void:
	var center := bridge.global_position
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
	check(boat.occupant == 1 and actor.rowing_boat == boat, "%s: rower boards normally" % bridge.name)
	var skeleton: Skeleton3D = actor._find_skeleton(actor.third_person_model)
	var clearance := INF
	for tick in 360:
		boat.accept_input(1,Vector2(0,-1))
		boat.simulate(1.0/30.0)
		boat.wave_seconds += 1.0/30.0
		boat._process(1.0/30.0)
		skeleton.force_update_all_bone_transforms()
		var head := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.find_bone("mixamorig_Head")).origin)+Vector3.UP*.17
		var local := bridge.to_local(head)
		if absf(local.x) < float(Bridges.SPEC.data.width)*.5:
			clearance = minf(clearance,Bridges.deck_height(local.z)-float(Bridges.SPEC.data.deck_thickness)-local.y)
		if (boat.position-center).dot(along) > 5.5:
			break
	check((boat.position-center).dot(along) > 5.5 and clearance > .08 and clearance < INF,
		"%s: actual hull and animated rower pass underneath dir=%s (pos=%s headroom=%.3f)" %
		[bridge.name,direction,boat.position,clearance])
	actor.end_rowing(center+Vector3(0,.1,18))
	boat.occupant = 0
	boat.free()
	world.lake_rowboat = null

func _bots(world: Fixtures.TestWorld) -> void:
	var manager := SurvivorBotManager.new()
	root.add_child(manager)
	manager.world = world
	var proxy := Node3D.new()
	world.add_child(proxy)
	for navigator in [world._new_nav_pathfinding(), NavPathfinding.new()]:
		world.bot_nav = navigator
		if navigator.has_method("build_with_ford"):
			navigator.build_with_ford(world.wildlife_blockers,world.river_segments_data,world._is_bot_river_ford)
		else:
			navigator.build(world.wildlife_blockers,world.river_segments_data,world._is_bot_river_ford)
		for bridge: Node3D in world._river_bridges:
			for lateral in [0.0, 6.0]:
				for direction in [-1.0, 1.0]:
					var center := bridge.global_position
					var beyond := float(Bridges.SPEC.data.profile.back()[0])+4.0
					var start := center + Vector3(-lateral,0,-direction*beyond)
					var goal := center + Vector3(lateral,0,direction*beyond)
					start.y = world._get_exact_ground_y(start.x,start.z)-.025
					proxy.position = start
					var state := {"bot_id": 902, "proxy": proxy, "path": [], "path_timer": 0.0, "path_idx": 0,
						"rot": 0.0, "stuck_timer": 0.0, "_stuck_count": 0, "avoid_t": 0.0, "avoid_sign": 1.0}
					var highest := 0.0
					var dry := true
					var step_height := 0.0
					for tick in 1200:
						var before_y := proxy.position.y
						manager._move_bot_towards(state,goal,3.8,.05,"walk")
						step_height = maxf(step_height,absf(proxy.position.y-before_y))
						highest = maxf(highest,proxy.position.y)
						var depth: float = world.get_river_depth_at(proxy.position)
						dry = dry and GameConst.wading_depth(world,proxy.position,depth) <= .05
						if Vector2(proxy.position.x-goal.x,proxy.position.z-goal.z).length() < .7:
							break
					var reached := Vector2(proxy.position.x-goal.x,proxy.position.z-goal.z).length() < .7
					check(reached and dry and highest > Bridges.deck_height(0)-.1 and step_height < .25,
						"%s %s lateral=%s dir=%s: bot takes the dry bridge (pos=%s peak=%.2f dry=%s step=%.2f diag=%s)" %
						[navigator.get_class(),bridge.name,lateral,direction,proxy.position,highest,dry,step_height,manager._last_step_block_diag])
	proxy.free()
	manager.free()
