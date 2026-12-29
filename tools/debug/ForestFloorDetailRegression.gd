extends SceneTree
## Decorative scanned floor detail: bounded streaming, deterministic content,
## valid support and no use of the gameplay random stream. Real renderer only.
const WorldTest = preload("res://tools/debug/NaturalGroundCoverRegression.gd")
const Detail = preload("res://scripts/ForestFloorDetailCover.gd")

func _initialize() -> void: call_deferred("run")

func _fill_trees(world: Node3D) -> void:
	for x in range(184, 217, 4):
		for z in range(164, 197, 4):
			var p := Vector3(x, 0, z)
			p.y = world._get_ground_height(p)
			var variant := 3 if (x + z) % 3 == 0 else 0
			var tree_scale := 8.5 if variant >= 3 else 1.05
			var xf := Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * tree_scale), p)
			world._tree_grid.get_or_add(world._tree_grid_key(p), []).append({"pos": p, "variant_idx": variant, "mm_transform": xf})

func _drain(cover: Node3D, focus: Vector3, quality: float) -> void:
	for i in 800:
		cover.update_focus(focus, quality)
		if cover.pending.is_empty():
			await RenderingServer.frame_post_draw
			return
		await process_frame
	push_error("Forest floor detail never finished streaming")
	quit(1)

func _instances(cover: Node3D) -> Array:
	var out: Array = []
	for key: Vector2i in cover.chunks:
		for node: MultiMeshInstance3D in cover.chunks[key]:
			for i in node.multimesh.instance_count:
				out.append([key, node, node.global_transform * node.multimesh.get_instance_transform(i)])
	return out

func _buffers(cover: Detail) -> Dictionary:
	var cells := {}
	for key: Vector2i in cover.chunks:
		var batches := {}
		for node: MultiMeshInstance3D in cover.chunks[key]:
			batches[node.multimesh.mesh] = node.multimesh.buffer
		cells[key] = batches
	return cells

func _roots_at(cover: Detail, tree: Vector3) -> int:
	var count := 0
	for row in _instances(cover):
		var mesh: Mesh = row[1].multimesh.mesh
		if mesh in [cover.meshes.pine_roots_a, cover.meshes.pine_roots_b] and tree.distance_to(row[2].origin) < 1.0:
			count += 1
	return count

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Use a real renderer to read forest-floor transforms")
		quit(1)
		return
	var errors := 0
	var world := WorldTest.TestWorld.new()
	root.add_child(world)
	world.river_segments_data = world._default_river_segments()
	world._road_segments = world._generate_road_segments()
	world._world_rng.seed = 9137
	var rng_state := world._world_rng.state
	_fill_trees(world)
	var mushroom := Vector3(198, 0, 178)
	var regrowing := Vector3(200, 0, 184)
	var pickup := Vector3(204, 0, 180.5)
	world._create_world_action("mushroom_1", "eat_food", "Seta", mushroom, Vector3.ONE, Color.WHITE, false, false)
	world._mushroom_regrow["mushroom_2"] = {"pos":regrowing}
	world._create_world_action("loose_bottle", "pickup_item", "Botella", pickup, Vector3.ONE, Color.WHITE, false, false)
	world._forest_floor_cover = Detail.Cover.new()
	world._forest_floor_cover.setup(world)
	var cover := Detail.new()
	world._forest_floor_detail = cover
	world.add_child(cover)
	cover.setup(world)
	for type in ["pine_roots_a", "pine_roots_b", "dry_branches_medium_01_b", "rock_moss_set_02_rock08", "fern0", "curled"]:
		if not cover.meshes.has(type):
			push_error("Missing forest-floor mesh " + type)
			errors += 1
	for type in ["pine_roots_a", "dry_branches_medium_01_b", "rock_moss_set_02_rock08"]:
		if cover.materials.has(type):
			var mat: ShaderMaterial = cover.materials[type].flat
			if mat.get_shader_parameter("wood") == null or mat.get_shader_parameter("relief") == null:
				push_error("Scanned material lost its embedded textures: " + type)
				errors += 1
		else:
			errors += 1
	var focus := Vector3(200, 3, 180)
	await _drain(cover, focus, 1.0)
	if cover.chunks.size() != 9:
		push_error("Expected a bounded 3x3 detail neighbourhood, got " + str(cover.chunks.size()))
		errors += 1
	var rows := _instances(cover)
	if rows.is_empty():
		push_error("No scanned detail was placed")
		errors += 1
	var original := _buffers(cover)
	var plants := rows.size()
	var positions := {}
	for row in rows:
		var key: Vector2i = row[0]
		var node: MultiMeshInstance3D = row[1]
		var xf: Transform3D = row[2]
		var p: Vector3 = xf.origin
		positions[p] = node.multimesh.mesh
		if Vector2i((Vector2(p.x,p.z) / Detail.CELL).floor()) != key:
			push_error("Detail escaped its streaming cell at " + str(p))
			errors += 1
		var support: float = world._cover_surface_y(p)
		if absf(p.y - support) > .0181:
			push_error("Detail does not follow the ground at " + str(p) + " support=" + str(support))
			errors += 1
		if absf(p.x - 180.0) <= 1.0:
			push_error("Detail entered the artificial obstacle at " + str(p))
			errors += 1
		var size := node.multimesh.mesh.get_aabb().size
		var radius := maxf(size.x, size.z) * xf.basis.x.length() * .5
		for site: Vector3 in [mushroom, regrowing, pickup]:
			if Vector2(p.x - site.x, p.z - site.z).length() < .42 + radius:
				push_error("Detail at %s overlaps the pickup site at %s" % [p,site])
				errors += 1
	# The trunk is on a cell boundary, so its roots can be in different batches.
	var tree := Vector3(192,0,180)
	tree.y = world._get_ground_height(tree)
	var roots := _roots_at(cover,tree)
	world._remove_felled_tree_collision(tree)
	if _buffers(cover) != original:
		push_error("Cutting a tree cleared its cell before a replacement was ready")
		errors += 1
	await _drain(cover,focus,1.0)
	if roots < 2 or _roots_at(cover,tree) != 0 or _instances(cover).size() != plants - roots:
		push_error("Cutting a pine must remove only its own roots")
		errors += 1
	world._restore_felled_tree_collision(tree)
	await _drain(cover,focus,1.0)
	if _buffers(cover) != original:
		push_error("Regrowing a pine must restore the same roots")
		errors += 1
	# Rebuild after streaming away: the same focus must restore byte-identical transforms.
	await _drain(cover, Vector3(-160, 0, 230), 1.0)
	await _drain(cover, focus, 1.0)
	if _buffers(cover) != original:
		push_error("Detail transforms changed after a streaming rebuild")
		errors += 1
	# Lower quality must reduce density without consuming the gameplay stream.
	cover.update_focus(focus, .55)
	if cover.chunks.size() != original.size():
		push_error("Changing quality removed resident cells during streaming")
		errors += 1
	await _drain(cover, focus, .55)
	var low := 0
	for row in _instances(cover):
		if positions.get(row[2].origin) != row[1].multimesh.mesh:
			push_error("Low detail must retain a subset of the original plants")
			errors += 1
		low += 1
	if low == 0 or low >= plants:
		push_error("Detail quality does not reduce density: normal=%d low=%d" % [plants, low])
		errors += 1
	if world._world_rng.state != rng_state:
		push_error("Floor detail consumed the gameplay RNG")
		errors += 1
	var previous_children: Array = cover.get_children()
	var cells := cover.chunks.size()
	# _drain resumes after drawing, past this frame's deletion pass.
	world.queue_free()
	await RenderingServer.frame_post_draw
	for node in previous_children:
		if is_instance_valid(node):
			push_error("A pooled detail batch outlived its world")
			errors += 1
			break
	print("FOREST_FLOOR_DETAIL instances=", plants, " low=", low, " chunks=", cells, " roots=", roots, " errors=", errors)
	quit(0 if errors == 0 else 1)
