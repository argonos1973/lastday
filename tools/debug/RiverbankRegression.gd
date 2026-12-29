extends SceneTree
const Banks = preload("res://scripts/RiverbankDetails.gd")

class World extends Node3D:
	var blocked := false
	var road := false
	var river_segments_data: Array = []
	func _is_on_road(_pos: Vector3) -> bool:
		return road
	func get_river_depth_at(_pos: Vector3) -> float:
		return 1.0 if blocked else 0.0
	func _can_place_ground_vegetation(_pos: Vector3, _margin: float, _short_grass := false) -> bool:
		return true
	func _get_ground_height(pos: Vector3) -> float:
		return .3 + .2*sin(pos.x*.11) + .15*cos(pos.z*.19)

class HarvestWorld extends "res://scripts/Main.gd":
	var saves := 0
	func _ready() -> void: set_process(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: saves += 1

class Actor extends Node3D:
	signal notice(message: String)
	var held: Item
	var is_dead := false
	func get_held_item(): return held

var errors := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		errors += 1
		push_error(msg)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run with a real renderer to read MultiMesh transforms")
		quit(1)
		return
	var world := World.new()
	root.add_child(world)
	for yaw in [0.0, 48.0, 180.0]:
		var center := Vector3(150,0,-130)
		var bank := Banks.create(world, center, Vector2(30,8), yaw)
		var batches := Banks.placements(world, center, Vector2(30,8), yaw)
		var across := Vector3(sin(deg_to_rad(yaw)),0,cos(deg_to_rad(yaw)))
		var sides := [0,0]
		var placed_count := 0
		var rendered_count := 0
		var grass_colors := {}
		var min_height := INF
		var max_height := 0.0
		for node in bank.get_children():
			var mm: MultiMesh = node.multimesh
			check(mm.mesh.get_aabb().size.x < 3.0, "Individual plants replace rigid six-metre bank shelves")
			check(node.find_children("*","CollisionObject3D",true,false).is_empty(),"Bank plants have no gameplay colliders")
			rendered_count += mm.instance_count
			for i in mm.instance_count:
				var pos: Vector3 = node.transform * mm.get_instance_transform(i).origin
				check(absf(pos.y-world._get_ground_height(pos)-.008) < .001,"Batched roots remain grounded on an uneven bank")
				if str(node.name).begins_with("BankVariant0_"):
					grass_colors[mm.get_instance_color(i).to_html()] = true
					var height := mm.get_instance_transform(i).basis.get_scale().y * mm.mesh.get_aabb().size.y
					min_height = minf(min_height,height)
					max_height = maxf(max_height,height)
		for batch in batches:
			for t: Transform3D in batch:
				var side := (t.origin-center).dot(across)
				sides[0 if side < 0 else 1] += 1
				placed_count += 1
		check(sides[0] > 0 and sides[1] > 0, "Both river banks receive rooted plants")
		check(rendered_count == placed_count, "Spatial batching retains every selected plant")
		var along := Vector3(cos(deg_to_rad(yaw)),0,-sin(deg_to_rad(yaw)))
		var covered := 0
		var samples := 0
		for side in [-1.0,1.0]:
			for x in range(-14,15,2):
				for offset in [1.0,2.0,3.0,4.0,5.0]:
					var point: Vector3 = center+along*x+across*side*(4.0+offset)
					var nearest := INF
					for t: Transform3D in batches[0]:
						nearest = minf(nearest,Vector2(point.x-t.origin.x,point.z-t.origin.z).length())
					samples += 1
					covered += int(nearest < .9)
		check(float(covered)/samples > .50 and float(covered)/samples < .95,
			"Riverbanks retain planted groups and small clearings")
		check(batches[0].size() > 120 and batches[0].size() < 280,
			"A thirty-metre reach has moderate grass density instead of a continuous wall")
		check(grass_colors.size() >= 3 and min_height < .70 and max_height > 1.15,
			"Rendered grass batches mix green tones and short, medium and tall tufts")
		check(Banks.placements(world,center,Vector2(30,8),yaw,false)[1] == batches[1],
			"Authoritative shrubs are independent of cosmetic grass generation")
		bank.free()
	var lake := Banks.create(world, Vector3.ZERO, Vector2(150,90), 0)
	var count := 0
	for batch in Banks.placements(world, Vector3.ZERO, Vector2(150,90), 0):
		for t: Transform3D in batch:
			check(absf(t.origin.y-world._get_ground_height(t.origin)-.008) < .001,"Lake roots use actual ground height")
			count += 1
	check(count > 40 and count < 500, "Lake coverage remains bounded")
	lake.free()
	for i in 12:
		world.river_segments_data.append({"reach":"headwater","center":Vector3(150+i*8,0,-130),"size":Vector2(9.4,8),"yaw":0.0})
	var course := Banks.create_course(world)
	check(course.get_child_count() < world.river_segments_data.size()*2, "Adjacent reaches share spatial batches instead of separate draw objects")
	course.free()
	world.road = true
	var path := Banks.create(world,Vector3(150,0,-130),Vector2(30,8),0)
	check(path.get_child_count() == 0,"Bank vegetation keeps road approaches clear")
	path.free()
	world.road = false
	world.blocked = true
	var joint := Banks.create(world, Vector3.ZERO, Vector2(30,8), 0)
	check(joint.get_child_count() == 0, "Overlapping water at a junction suppresses bank props")
	world.free()
	await shore_regression()
	await harvest_regression()
	if errors == 0:
		print("PASS: varied grounded banks, clear approaches, cuttable shrubs, observer depletion and saved cuts")
	print("RIVERBANK_ERRORS=",errors)
	quit(1 if errors else 0)

func shore_regression() -> void:
	var server := HarvestWorld.new()
	root.add_child(server)
	server.river_segments_data = server._default_river_segments()
	server._create_river_ground(false)
	server._create_lake_granite_shore(server.RiverCourse.LAKE, server.RiverCourse.LAKE_SIZE, 0, true)
	var shapes := {}
	for rock: Node3D in server.find_children("LakeGranite*", "Node3D", false, false):
		var col := rock.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D
		shapes[rock.name] = col.global_transform * col.shape.get_faces()
	check(not shapes.is_empty() and server.find_children("*", "VisualInstance3D", true, false).is_empty(),
		"Dedicated lake has granite collision without visuals")
	server.free()
	var world := HarvestWorld.new()
	root.add_child(world)
	world.river_segments_data = world._default_river_segments()
	world._road_segments = world._generate_road_segments()
	world._create_river_ground(true)
	var state := world._world_rng.state
	world._create_lake_granite_shore(world.RiverCourse.LAKE, world.RiverCourse.LAKE_SIZE, 0)
	for rock: Node3D in world.find_children("LakeGranite*", "Node3D", false, false):
		var mi := rock.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
		var col := rock.find_children("*", "CollisionShape3D", true, false)[0] as CollisionShape3D
		var visible_faces := mi.global_transform * mi.mesh.get_faces()
		check(shapes.get(rock.name) == visible_faces and col.global_transform * col.shape.get_faces() == visible_faces,
			"Lake collision differs from the visible scan: " + str(rock.name))
		shapes.erase(rock.name)
	check(shapes.is_empty(), "Unexpected lake blockers on dedicated server")
	world._cover_ground.reserve(world)
	await physics_frame
	await physics_frame
	# The centre of each 30 cm cell is clear but the root touches the lip.
	for edge in [Vector3(303.7291, 0, -330.0093), Vector3(301.7921, 0, -282.9844)]:
		edge.y = world._cover_surface_y(edge)
		check(world._cover_ground.bare_rock(world, edge), "Missed granite lip at " + str(edge))
	var bodies := world.find_children("*", "CollisionObject3D", true, false).size()
	await world.CityExpansion._ford(world)
	for segment: Dictionary in world.river_segments_data:
		world._scatter_shore_props(segment.center, segment.size, segment.yaw)
	await world._flush_prop_batches()
	check(world._world_rng.state == state, "Shore dressing leaves the gameplay RNG alone")
	check(world.find_children("*", "CollisionObject3D", true, false).size() == bodies,
		"Decorative gravel and wood must not add client-only obstacles at the ford")
	var branches := {}
	var stones := 0
	var ungrounded := 0
	var wrong_material := 0
	var bark := world.ForestDeadwood.mesh().surface_get_material(0) as BaseMaterial3D
	for node: MultiMeshInstance3D in world.find_children("ShorePropMM_*","MultiMeshInstance3D",false,false):
		var mm := node.multimesh
		var path := mm.mesh.resource_path.get_slice("::",0)
		var wood := path in world.SHORE_DRIFTWOOD
		var mat := node.material_override as BaseMaterial3D
		if not mat or not mat.albedo_texture or not mat.normal_texture or (mat == bark) != wood:
			wrong_material += 1
		if not wood:
			stones += mm.instance_count
			continue
		branches[path] = int(branches.get(path,0)) + mm.instance_count
		var half := mm.mesh.get_aabb().size.x * .5
		for i in mm.instance_count:
			var t := node.global_transform * mm.get_instance_transform(i)
			for sign_x: int in [-1, 0, 1]:
				var p := t.origin + t.basis.x * (half * sign_x)
				if absf(p.y - world._cover_surface_y(p)) > .025 or world.get_river_depth_at(p) > .01:
					ungrounded += 1
	print("SHORE wood=", branches, " stones=", stones, " materials=", wrong_material, " unsupported=", ungrounded)
	check(branches.size() == 2 and stones > 0, "Both branch scans and stones reach the renderer")
	check(wrong_material == 0, "Shore meshes keep their own photographic colour and normal maps")
	check(ungrounded == 0, "Both ends of the driftwood rest on dry bank triangles")
	world.free()

func harvest_world(depleted: Array = []) -> HarvestWorld:
	var world := HarvestWorld.new()
	root.add_child(world)
	current_scene = world
	world._depleted_action_ids.assign(depleted)
	world.river_segments_data = world._default_river_segments()
	Banks.create_harvestable_bushes(world,false)
	return world

func harvest_regression() -> void:
	var world := harvest_world()
	check(world.world_actions_by_id.size() > 100,"Production river and lake banks offer cuttable shrubs")
	if world.world_actions_by_id.is_empty():
		world.free()
		return
	var ids: Array = world.world_actions_by_id.keys()
	var cut_ids: Array = []
	var actor := Actor.new()
	world.add_child(actor)
	for tool in ["Cuchillo","Hacha"]:
		var id: String = ids[cut_ids.size()]
		var action: WorldAction = world.world_actions_by_id[id]
		actor.position = action.position
		check(WorldAction.get_nearby_interactables(actor.position,3.0).has(action),
			"The normal interaction index exposes the riverside bush")
		check(action.collision_layer == 0,"Cuttable bushes do not obstruct bank traversal")
		actor.held = null
		var drops_before: int = world._dropped_items.size()
		await world._execute_world_action(action,actor)
		check(not action.depleted and world._dropped_items.size() == drops_before,
			"Empty hands cannot cut a bush or create extra resources")
		actor.held = Item.create(tool,"tool_axe" if tool == "Hacha" else "weapon",.8,1,0.0)
		var durability: float = actor.held.durability
		var entry: Dictionary = world._bush_mm_entries[world._bush_pos_key(action.position)]
		var old_transform: Transform3D = entry.mmis[0].multimesh.get_instance_transform(entry.inst)
		await world._execute_world_action(action,actor)
		check(action.depleted and world.is_action_depleted(id),"Cutting with "+tool+" depletes the actual bush")
		check(actor.held.durability < durability,"Cutting wears the held tool")
		var hidden: Transform3D = entry.mmis[0].multimesh.get_instance_transform(entry.inst)
		check(hidden.basis.get_scale().length() < .001 and hidden.origin.is_equal_approx(old_transform.origin),
			"Only the cut bush disappears from its shared render batch")
		cut_ids.append(id)
	var sticks := 0
	var seeds := 0
	for drop: Dictionary in world._dropped_items:
		sticks += int(drop.name == "Palo")
		seeds += int(drop.name == "Semillas")
	check(sticks == 6 and seeds == 2 and world.saves == 2,
		"Two real cuts save depletion and produce six sticks and two seed drops")
	var observer := harvest_world()
	var untouched_id: String = ids[2]
	for id: String in cut_ids:
		var action: WorldAction = observer.world_actions_by_id[id]
		var entry: Dictionary = observer._bush_mm_entries[observer._bush_pos_key(action.position)]
		observer._net_world_action_completed(id,[], "",Vector3.ZERO)
		check(observer.is_action_depleted(id) and entry.mmis[0].multimesh.get_instance_transform(entry.inst).basis.get_scale().length() < .001,
			"Replicated depletion hides the same riverside bush for an observer")
	check(not observer.is_action_depleted(untouched_id),"Neighbouring bushes remain available")
	var restored := harvest_world(world._depleted_action_ids)
	for id: String in cut_ids:
		check(not restored.world_actions_by_id.has(id),"Saved cuts stay absent when the world is rebuilt")
	check(restored.world_actions_by_id.has(untouched_id),"Uncut bushes survive a world rebuild")
	world.free()
	observer.free()
	restored.free()
