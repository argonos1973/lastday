extends SceneTree
## Run with a renderer: verify what the batched trees actually draw, including
## the collectors that run before the northwest massif is created.
const Mountain = preload("res://scripts/HighMountainZone.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const Strike = preload("res://scripts/CannonStrike.gd")

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass
	func _create_grass_clump(_pos: Vector3, _height: float, _color: Color, _rng: RandomNumberGenerator = null) -> void: pass
	func _scatter_forest_grass(_p: Vector3) -> void: pass
	func _queue_grass_instance(_p: Vector3, _h: float, _r: float, _c: Color) -> void: pass
	func _build_forest_understory_multimeshes(_p: Array, _apron := false) -> void: pass

var errors := 0

func _initialize() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("AlpineForestRegression requires a renderer for MultiMesh readback")
		quit(1)
		return
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		if errors < 6:
			push_error(message)
		errors += 1

func _world(dedicated: bool) -> World:
	var world := World.new()
	world.net = {"is_dedicated_server": dedicated, "is_connected": false, "is_host": dedicated}
	root.add_child(world)
	world._world_rng.seed = GameConst.WORLD_SEED
	world._terrain_rng.seed = world.TERRAIN_SEED
	world._road_segments = world._generate_road_segments()
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(not dedicated)
	world._create_mountain_backdrop()
	await world._create_rocky_foothills()
	world.SouthValley.build_relief(world)
	await world._create_forest(dedicated)
	await Mountain.create(world, dedicated)
	Mountain.build_foothill_outcrops(world, world._boulder_registry, dedicated)
	return world

func _run() -> void:
	var server := await _world(true)
	_check(server._alpine_forest._meshes.is_empty() and server._alpine_forest.lod_cells.is_empty()
		and server.get_node("HighMountainZone").find_children("*", "VisualInstance3D", true, false).is_empty()
		and server.get_node("FoothillOutcrops").find_children("*", "VisualInstance3D", true, false).is_empty(),
		"Server loaded alpine visuals")
	for path in [Mountain.Sierra.DIR + "massif.res", Mountain.Sierra.TOWER_PATH, "res://shaders/mountain_rock.gdshader",
			"res://shaders/alpine_pine.gdshader", "res://assets/models/environment/pines/alpine_pines.glb",
			"res://assets/models/environment/pines/alpine_sprays.png", "res://assets/models/environment/pines/alpine_crowns.png"]:
		_check(not ResourceLoader.has_cached(path), "Server loaded " + path)
	var client := await _world(false)
	await physics_frame
	await physics_frame
	_check(server._generated_hills == client._generated_hills and client._terrain_rng.state == server._terrain_rng.state,
		"Planting changed terrain generation")
	client._cover_ground.reserve(client)
	_check_cover(client)
	_check_outcrops(client, server)
	await _verify(client, server)
	client.free()
	server.free()
	print("ALPINE errors=", errors)
	quit(1 if errors else 0)

func _check_cover(world: World) -> void:
	# Same rotated ridge, with the dry meadow and the painted cliff only
	# metres apart. The cliff's geometry alone still allows a grass tuft.
	var cover := world._cover_ground
	var meadow := Vector3(-194.1291, 0, 139.1442)
	var cliff := Vector3(-198.7811, 0, 153.761)
	var ledge := Vector3(-473.9975, 0, -344.5434)
	var tuft := Basis.from_scale(Vector3(.28, .45, .28))
	var state := world._world_rng.state
	var root := cover.grass(world, Transform3D(tuft, meadow))
	_check(root != Transform3D.IDENTITY and absf(root.origin.y - world._get_ground_height(meadow) - cover.ROOT_LIFT) < .001,
		"Meadow roots do not follow the visible hillside")
	cliff.y = world._get_ground_height(cliff)
	_check(cover.bare_rock(world, cliff) and cover.grass(world, Transform3D(tuft, cliff)) == Transform3D.IDENTITY,
		"Grass growing through the painted rock face")
	_check(cover.grass(world, Transform3D(tuft, ledge)) == Transform3D.IDENTITY, "Grass straddles the edge of a cliff")
	for p in [Vector3(-462.0217, 0, -313.986), Vector3(310.4231, 0, 974.8548)]:
		p.y = world._get_ground_height(p)
		_check(cover.bare_rock(world, p), "Averaged footprint hides a steep root triangle at " + str(p))
	_check(world._world_rng.state == state, "Decorative cover changed the gameplay RNG")

func _check_outcrops(client: World, server: World) -> void:
	var sites := client._boulder_registry
	_check(sites == server._boulder_registry, "Different ridge outcrops on server")
	var drawn := PackedVector3Array()
	var floor_faces := PackedVector3Array()
	var visuals := 0
	for node in client.get_node("FoothillOutcrops").get_children():
		if node is StaticBody3D:
			var body := server.get_node("FoothillOutcrops/" + node.name)
			var faces: PackedVector3Array = node.get_child(0).shape.get_faces()
			_check(faces == body.get_child(0).shape.get_faces() and body.collision_layer & Mountain.Ridge.AIRCRAFT_LAYER,
				"Foothill flight surface differs from ground")
			floor_faces.append_array(faces)
		elif node is MeshInstance3D:
			_check(node.get_active_material(0) == MaterialFactory.make_mountain_terrain_material(true),
				"Foothill outcrop without granite")
			drawn.append_array(node.global_transform * node.mesh.get_faces())
			visuals += 1
	_check(visuals == sites.size() and not drawn.is_empty() and drawn == floor_faces, "Foothill render / physics mismatch")
	var ids := {}
	var lower_slopes := 0
	var space := client.get_world_3d().direct_space_state
	for site in sites:
		var p: Vector3 = site.pos
		if site.has("id"):
			ids[site.id] = true
		elif p.y < 2.8 and p.y > Mountain.DRY_HEIGHT:
			lower_slopes += 1
		var query := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 10, p, Mountain.OUTCROP_LAYER)
		_check(not space.intersect_ray(query).is_empty() and server._is_near_wildlife_blocker(p, 0),
			"Missing foothill rock or navigation obstacle at " + str(p))
		_check(client._cover_ground.bare_rock(client, p), "Grass can grow under an outcrop at " + str(p))
		_check(not client._alpine_forest.crowded(client, p, site.radius + .3)
			and not client._is_near_road(p, site.radius), "Rock overlaps road or trunk at " + str(p))
	_check(ids.size() == 54, "Missing stone pickups")
	_check(lower_slopes > 0, "Southern granite stops before the foot of the ridges")
	print("FOOTHILLS sites=", sites.size(), " pickups=", ids.size(), " triangles=", drawn.size() / 3)

func _verify(client: World, server: World) -> void:
	var trees := {}
	var local_trees := {}
	for w in [client, server]:
		var index: Dictionary = local_trees if w == client else trees
		for cells: Dictionary in [w._tree_grid, w.get_meta(Trees.EXTRA, {})]:
			for entries in cells.values():
				for entry in entries:
					index[entry.pos] = entry
	var forest_meshes := []
	for entry in client._forest_tree_meshes:
		forest_meshes.append_array([entry.mesh, entry.get("branch_mesh"), entry.get("multimesh_mesh")])
	var families := {}
	var regions := [0, 0, 0]
	var trees_at_height := [0, 0, 0, 0]
	var highest := [0.0, 0.0, 0.0, 0.0]
	var bad := 0
	var woods := 0
	var shrubs := 0
	var harvest := {}
	var infill := []
	var checked_roots := 0
	for node: MultiMeshInstance3D in client.find_children("*", "MultiMeshInstance3D", true, false):
		var scrub := node.name.begins_with("MountainJuniperMM_")
		var alpine := node.name.begins_with("MountainAlpineForestMM_")
		if not (node.name.begins_with("ForestMM_") or alpine or scrub):
			continue
		var mm := node.multimesh
		var bounds := mm.mesh.get_aabb()
		for i in mm.instance_count:
			var xf := mm.get_instance_transform(i)
			if xf.basis.x.length() < .001:
				continue
			var p := xf.origin
			var height := (xf * bounds).end.y - p.y
			if alpine or scrub:
				_check(not Mountain.blocks_vegetation(p) and not client._is_near_road(p, 2.4)
					and not client._is_inside_river_band(p, 2.0), "Vegetation in protected corridor: " + str(p))
				_check(absf(server._get_ground_height(p) - p.y) < .005, "Unseated plant at " + str(p))
				checked_roots += 1
				if alpine:
					var entry: Dictionary = local_trees.get(p, {})
					if entry.has("id"):
						var action := "fell_tree_%d" % entry.id
						_check(server._tree_entry_for_action(action).get("pos") == p
							and client._tree_entry_for_action(action).get("pos") == p,
							"Harvest ID resolves to another tree: %s at %s" % [action, p])
			if p.x > 470 or p.y < 3.0:
				if p.y < .1 and height > 10 and mm.mesh in forest_meshes:
					woods += 1
				continue
			var band := 0 if p.y < 15 else (1 if p.y < 35 else (2 if p.y < 48 else 3))
			highest[band] = maxf(highest[band], height)
			if mm.mesh in forest_meshes or height > [5.6, 4.8, 3.0, 1.0][band]:
				bad += 1
			if scrub:
				shrubs += 1
				_check(not local_trees.has(p), "Ground cover registered as a tree")
				continue
			families[mm.mesh] = true
			regions[0 if Mountain.in_bounds_xz(p.x, p.z) else (1 if p.z >= 900 else 2)] += 1
			trees_at_height[band] += 1
			var crown: Dictionary = trees.get(p, {})
			var local: Dictionary = local_trees.get(p, {})
			_check(not crown.is_empty() and not local.is_empty(), "Missing tree at " + str(p))
			if crown.is_empty() or local.is_empty():
				continue
			_check(local.variant_idx == crown.variant_idx and absf(Trees.TOP[crown.variant_idx] * crown.tree_scale - height) < .03,
				"Collision does not fit drawn crown at " + str(p))
			if client.get_meta(Trees.EXTRA, {}).get(client._tree_grid_key(p), []).has(local):
				if infill.is_empty():
					infill = [mm, i]
			elif local.has("id") and Mountain.in_bounds_xz(p.x, p.z) and p.y > 15:
				_check(crown.get("id") == local.id, "Different client and server tree IDs")
				harvest[local.variant_idx] = local
	for p: Vector3 in local_trees:
		if p.y >= 3 and p.x < 470:
			var item: Dictionary = local_trees[p]
			_check(item.variant_idx >= 3 and p.y < 48, "Valley tree or high-altitude trunk: " + str(p))
	print("ALPINE ranges=3-15/15-35/35-48/48+ max_m=", highest, " trees=", trees_at_height,
		" regions=", regions, " shrubs=", shrubs, " tall_lowland=", woods, " roots=", checked_roots, " invalid=", bad)
	_check(bad == 0 and families.size() >= 3 and woods > 1000, "Distinct short alpine species, unchanged lowland forest")
	_check(regions.min() > 0 and shrubs > 0 and trees_at_height[2] < trees_at_height[0], "Missing region, scrub or treeline")
	_check(harvest.size() == 3, "Missing harvestable mountain species")
	client.player = Node3D.new()
	client.add_child(client.player)
	for tree in harvest.values():
		await _growth(client, tree)
	_check(not infill.is_empty(), "No ornamental pine on the summit slopes")
	if not infill.is_empty():
		await _shell_infill(client, server, infill[0], infill[1])

func _shell_infill(client: World, server: World, mm: MultiMesh, index: int) -> void:
	var original := mm.get_instance_transform(index)
	var p := original.origin
	var action := "fell_tree_%d" % client._tree_slot_id(p)
	_check(server._tree_entry_for_action(action).get("pos") == p, "Server resolves the same summit pine")
	client.player.position = p + Vector3.RIGHT
	server.server_proxies[2] = client.player
	_check(not server._pickup_within_reach(action, 2), "A cannon-only pine became an axe target")
	server.server_proxies.erase(2)
	# On the client the fall arrives before the replicated stump.
	Strike.animate_fall(client, p, Vector3.RIGHT)
	var trunk := get_first_node_in_group("fallen_trees") as Node3D
	_check(trunk != null and trunk.transform.is_equal_approx(original), "Falling pine changed orientation or scale")
	_check(client._net_world_action_completed(action, [], "tree_remains", p), "Summit pine ignored the hit")
	await process_frame
	_check(mm.get_instance_transform(index).basis.x.length() < .001, "Original pine still standing after impact")
	Growth.show_growth(client, action, .5)
	_check(mm.get_instance_transform(index).is_equal_approx(original.scaled_local(Vector3.ONE * .5)),
		"An ornamental sapling must reuse its original draw slot")
	_check(Growth.finish(client, action) and mm.get_instance_transform(index).is_equal_approx(original),
		"Regrowth left the original summit pine hidden")

func _streamed_trunk(world: World, p: Vector3) -> CylinderShape3D:
	var size: float = world._forest_collision_grid_size
	var key := Vector2i(int(p.x / size), int(p.z / size))
	var body: StaticBody3D = world._forest_collision_active_cells.get(key)
	if body != null:
		for child in body.get_children():
			if child is CollisionShape3D and world._tree_mm_slot_key(child.position) == world._tree_mm_slot_key(p):
				return child.shape
	return null

func _growth(world: World, tree: Dictionary) -> void:
	var p: Vector3 = tree.pos
	var slots: Array = world._tree_mm_slots[world._tree_mm_slot_key(p)]
	var mm: MultiMesh = slots[0][0]
	var index: int = slots[0][1]
	var original := mm.get_instance_transform(index)
	var far := p + 150.0 * Vector3.RIGHT
	world.player.position = far
	world._update_forest_visibility()
	var crown := mm.mesh
	_check(crown.get_faces().size() == 24 and is_equal_approx(crown.get_aabb().end.y, 1.0),
		"Missing fitted distant crown")
	world.player.position = p
	world._update_forest_visibility()
	world._update_forest_collision(true)
	var shape := _streamed_trunk(world, p)
	_check(shape != null and is_equal_approx(shape.height, original.basis.y.length()), "Streamed trunk height differs from model")
	_check(mm.mesh != crown and mm.get_instance_transform(index).is_equal_approx(original),
		"Lost tree when approaching the cell")
	world._activate_tree(tree)
	var visual := world.get_node(tree.visual_name + "/Trunk") as MeshInstance3D
	_check(visual.mesh == mm.mesh and visual.global_transform.is_equal_approx(original),
		"Approaching a mountain pine turned it into a valley tree")
	var blockers: int = world.wildlife_blockers.size()
	world._deactivate_tree(tree)
	await process_frame
	world._activate_tree(tree)
	_check(world.wildlife_blockers.size() == blockers, "Revisiting the same pine duplicated its navigation blocker")
	world._deactivate_tree(tree)
	var action := "fell_tree_%d" % tree.id
	var flight := Trees.new()
	world.add_child(flight)
	flight.refresh(world, p)
	_check(flight._active.has(p), "Missing nearby aircraft collision")
	world.player.position = far
	world._update_forest_visibility()
	_check(world._net_world_action_completed(action, [], "tree_remains", p), "Remote felling not applied")
	await process_frame
	flight.refresh(world, p)
	_check(not flight._active.has(p) and _streamed_trunk(world, p) == null and mm.get_instance_transform(index).basis.x.length() < .001
		and world._tree_regrow.has(action), "Remote cut left a crown, collider or no regrowth")
	var remains: Array = world._cut_remains_nodes.get(Growth.remains_key(p), [])
	_check(remains.size() >= 4 and remains[0].get_meta("tree_stump", false), "Missing cut stump or deadwood")
	if shape != null and not remains.is_empty():
		var stump := remains[0].get_child(1) as CollisionShape3D
		_check(is_equal_approx(stump.shape.radius, shape.radius), "Cut stump wider than the trunk")
	Growth.show_growth(world, action, .5)
	world.player.position = p
	world._update_forest_visibility()
	var young := mm.get_instance_transform(index)
	_check(young.is_equal_approx(original.scaled_local(Vector3.ONE * .5)), "Regrowth left its slot or changed orientation")
	_check(Growth.finish(world, action) and mm.get_instance_transform(index).is_equal_approx(original),
		"Mature pine did not return at its original size")
	flight.refresh(world, p)
	_check(flight._active.has(p) and _streamed_trunk(world, p) != null and not world._cut_remains_nodes.has(Growth.remains_key(p)),
		"Regrowth failed to restore collision or clean up remains")
	flight.free()
