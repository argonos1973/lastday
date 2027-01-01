extends RefCounted
## Cut trees retain their original IDs and geometry while a real-time growth
## cycle runs. Young trees stay depleted; only authority restores harvesting.
## Existing MultiMesh slots carry growth without allocating nodes per sapling.

const West = preload("res://scripts/WestTerrain.gd")
const North = preload("res://scripts/NorthTerrain.gd")
const Coast = preload("res://scripts/NorthCoastTerrain.gd")
const South = preload("res://scripts/SouthTerrain.gd")
const GROW_SECONDS := 72.0 * 3600.0

# The stump only tells "this tree was just felled". Once the sapling starts
# showing the two visuals would overlap, so remove the stump early. Broken
# branches stay until maturity; real logs belong to the pickup system.
const STUMP_CLEAR_PROGRESS := 0.03

static func streamed(pos: Vector3) -> bool:
	return West.contains(pos) or North.contains(pos) or Coast.contains(pos) or South.contains(pos)

static func start(world: Node, id: String, pos: Vector3, now: float) -> bool:
	if world._tree_regrow.has(id):
		return false
	world._tree_regrow[id] = {"pos": pos, "started": now, "until": now + GROW_SECONDS}
	return true

static func fraction(entry: Dictionary, now: float) -> float:
	if entry.get("covered",false):
		return 0.0
	var until := float(entry.until)
	var started := float(entry.get("started", until - GROW_SECONDS))
	return clampf((now - started) / maxf(until - started, 1.0), 0.0, 1.0)

## Keep the same fruit action and visual, including its pruned crown and Y offset.
static func set_fruit_cut(world: Node, tree: Dictionary, cut: bool) -> void:
	var action: WorldAction = tree.fruit
	action.depleted = cut
	action.collision_layer = 0 if cut else 1
	if cut:
		action.remove_from_group("interactable")
	else:
		action.add_to_group("interactable")
	var visual := world.get_node_or_null(action.get_meta("visual_name")) as Node3D
	if visual != null:
		visual.transform = tree.fruit_transform.scaled_local(Vector3.ONE * (.0001 if cut else 1.0))

static func tick(world: Node, now: float, authority: bool) -> bool:
	var changed := false
	for id: String in world._tree_regrow.keys():
		var entry: Dictionary = world._tree_regrow[id]
		var progress := fraction(entry, now)
		if progress >= 1.0 and authority and not (is_instance_valid(world.get("construction")) \
				and world.construction.obstacles.on_plot(entry.pos)):
			if finish(world, id):
				changed = true
				if world.net != null and world.net.is_connected and world.net.is_host:
					world.net.world_action_respawned.rpc(id, entry.pos)
		else:
			show_growth(world, id, progress)
	return changed

## Scaling preserves each authored transform's origin, species, and orientation.
static func show_growth(world: Node, id: String, progress: float) -> void:
	if world.net != null and world.net.is_dedicated_server:
		return
	var tree: Dictionary = world._tree_entry_for_action(id)
	if tree.is_empty():
		return
	var pos: Vector3 = tree.pos
	var covered: bool = is_instance_valid(world.get("construction")) and world.construction.obstacles.on_plot(pos)
	if covered:
		progress = 0.0
	if progress >= STUMP_CLEAR_PROGRESS:
		_clear_stump_remains(world, pos)
	var scale_value := maxf(.0001, smoothstep(0.0, 1.0, progress))
	if tree.has("fruit"):
		var fruit := world.get_node_or_null(tree.fruit.get_meta("visual_name")) as Node3D
		if fruit != null:
			fruit.transform = tree.fruit_transform.scaled_local(Vector3.ONE * scale_value)
		return
	if streamed(pos):
		# Index only changed slots. The authoritative clock still lives in
		# the normal world save, not in a second copy of the forest.
		if world.sector_persistence_mgr != null and world._tree_regrow.has(id):
			var coords: Vector2i = world.world_streaming_mgr.world_to_chunk_coords(pos)
			# Only the streaming cache is masked. Keep the original deadline in
			# the save so dismantling the foundation releases a mature tree.
			world.sector_persistence_mgr.save_sector_changes(coords, {pos:{"covered":true} if covered else world._tree_regrow[id]})
		_scale_batch(world, pos, scale_value)
		return
	if _scale_batch(world, pos, scale_value):
		return
	var name_ := "Regrowth_" + id
	var visual := world.get_node_or_null(NodePath(name_)) as Node3D
	if visual == null:
		world._create_individual_tree_visual(name_, pos, int(tree.get("variant_idx", -1)),
			tree.get("mm_transform", Transform3D.IDENTITY))
		visual = world.get_node_or_null(NodePath(name_)) as Node3D
		if visual == null:
			return
		visual.set_meta("mature_transform", visual.transform)
	visual.transform = (visual.get_meta("mature_transform") as Transform3D).scaled_local(Vector3.ONE * scale_value)

static func _scale_batch(world: Node, pos: Vector3, scale_value: float) -> bool:
	var slots: Array = world._tree_mm_slots.get(world._tree_mm_slot_key(pos), [])
	var batched := false
	for slot in slots:
		var original: Transform3D = slot[2]
		if original.origin.distance_squared_to(pos) >= .01:
			continue
		var mesh: MultiMesh = slot[0]
		if is_instance_valid(mesh):
			mesh.set_instance_transform(int(slot[1]), original.scaled_local(Vector3.ONE * scale_value))
			batched = true
	return batched

## Restore interaction, sight lines, streamed collision, and the original visual
## together. Decorative remains are removed; collectable logs keep their IDs.
static func finish(world: Node, id: String) -> bool:
	if not world._tree_regrow.has(id) and not world.is_action_depleted(id):
		return false
	var tree: Dictionary = world._tree_entry_for_action(id)
	if tree.is_empty():
		return false
	var pos: Vector3 = tree.pos
	world._tree_regrow.erase(id)
	world._depleted_action_ids.erase(id)
	world._depleted_id_set_size = -1
	world._legit_cut_trees.erase(id)
	world._restore_felled_tree_collision(pos, not tree.has("fruit"))
	var action = world.world_actions_by_id.get(id)
	if is_instance_valid(action):
		action.queue_free()
	world.world_actions_by_id.erase(id)
	var key := remains_key(pos)
	for node in world._cut_remains_nodes.get(key, []):
		if is_instance_valid(node):
			world.remove_child(node)
			node.queue_free()
	world._cut_remains_nodes.erase(key)
	world._cut_remains_positions.erase(key)
	if tree.has("fruit"):
		set_fruit_cut(world, tree, false)
		return true
	tree["active"] = false
	world._active_tree_entries.erase(tree)
	if world.net != null and world.net.is_dedicated_server:
		return true
	var growing := world.get_node_or_null(NodePath("Regrowth_" + id))
	if growing != null:
		world.remove_child(growing)
		growing.queue_free()
	# Keep the final size exact even when a save loaded a hidden slot.
	if streamed(pos):
		if world.sector_persistence_mgr != null:
			world.sector_persistence_mgr.forget_change(world.world_streaming_mgr.world_to_chunk_coords(pos),pos)
		_scale_batch(world, pos, 1.0)
		world._hidden_tree_transforms.erase(pos)
	elif _scale_batch(world, pos, 1.0):
		world._show_multimesh_tree_at(pos)
	else:
		var visual_name: String = tree.get("visual_name", "")
		if not visual_name.is_empty() and world.get_node_or_null(NodePath(visual_name)) == null:
			world._create_individual_tree_visual(visual_name, pos, int(tree.get("variant_idx", -1)),
				tree.get("mm_transform", Transform3D.IDENTITY))
	return true

static func _clear_stump_remains(world: Node, pos: Vector3) -> void:
	var key := remains_key(pos)
	var nodes: Array = world._cut_remains_nodes.get(key, [])
	if nodes.is_empty():
		return
	var kept: Array = []
	var changed := false
	for node in nodes:
		if not is_instance_valid(node):
			changed = true
			continue
		if node.get_meta("tree_stump", false):
			world.remove_child(node)
			node.queue_free()
			changed = true
		else:
			kept.append(node)
	if changed:
		if kept.is_empty():
			world._cut_remains_nodes.erase(key)
		else:
			world._cut_remains_nodes[key] = kept

static func remains_key(pos: Vector3) -> Vector3:
	return Vector3(round(pos.x*10.0)*.1, round(pos.y*10.0)*.1, round(pos.z*10.0)*.1)
