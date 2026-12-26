extends SceneTree
## Bake the cloud release's actual MultiMesh buffers offline, without a player
## connection or save. Run with a real renderer and a new --bake-output= path.
const Cache := preload("res://scripts/CloudLitterCache.gd")
const Graphics := preload("res://scripts/GraphicsSettings.gd")
const Litter := preload("res://scripts/ForestLeafLitter.gd")
const Profile := preload("res://tools/debug/CombatProfileRunner.gd")

class BakeWorld extends Profile.ProbeWorld:
	signal litter_ready
	var litter_key := PackedByteArray()
	var window := Rect2()

	func _prepare_leaf_litter(trees: Array) -> void:
		var clusters := LeafLitter._cluster_count()
		litter_key = Cache.layout_key(self, trees, clusters)
		# Budget uncompressed instances plus space for the four possible
		# cell headers per tree. Keep the entry area centred on the village.
		var limit := Cache.MAX_BYTES / (clusters * Cache.FLOATS_PER_INSTANCE * 4 + 256)
		if trees.size() > limit:
			window = entry_window(trees, limit)
			if not window.has_area():
				push_error("No complete entry cells fit the litter cache")
				get_tree().quit(1)
				return
			var apron := window.grow(LeafLitter.CROWN)
			trees = trees.filter(func(p: Vector3): return apron.has_point(Vector2(p.x,p.z)))
			print("[LITTER_BAKE] entry=", window, " sources=", trees.size(), " limit=", limit)
		await LeafLitter.build(self, trees)
		litter_ready.emit()

	static func entry_window(trees: Array, limit: int) -> Rect2:
		var distances := PackedFloat32Array()
		for tree: Vector3 in trees:
			distances.append(maxf(absf(tree.x), absf(tree.z)))
		distances.sort()
		# Stay strictly inside the first excluded crown, including distance ties.
		var ring := ceilf((distances[limit] - LeafLitter.CROWN) / LeafLitter.CELL)
		var radius := (ring - 1) * LeafLitter.CELL
		return Rect2(-radius, -radius, radius * 2, radius * 2)

static func buffers_from(world: Node, window := Rect2()) -> Dictionary:
	var cells := {}
	for child in world.get_children():
		if child is MultiMeshInstance3D and str(child.name).begins_with("ForestLeafLitter_"):
			# The padded trees contribute to the edge, but cells outside it
			# may be incomplete and must be generated from all their trees.
			if window.has_area() and not window.has_point(Vector2(child.position.x,child.position.z)):
				continue
			var mm: MultiMesh = child.multimesh
			var buffer := mm.buffer
			if buffer.size() != mm.instance_count * Cache.FLOATS_PER_INSTANCE or buffer.is_empty():
				return {}
			cells[Litter._cell(child.position.x,child.position.z)] = buffer
	return cells

func _initialize() -> void: call_deferred("run")

func run() -> void:
	var path := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--bake-output="):
			path = arg.trim_prefix("--bake-output=")
	if not Graphics.cloud_mode() or DisplayServer.get_name() == "headless" or not path.is_absolute_path() or FileAccess.file_exists(path):
		push_error("Bake with --cloud-mode, a real renderer and a new absolute --bake-output= path")
		quit(1)
		return
	root.get_node("SaveGameManager").free()
	var stub := Profile.NoSave.new()
	stub.name = "SaveGameManager"
	root.add_child(stub)
	var world := BakeWorld.new()
	root.add_child(world)
	current_scene = world
	# Don't load the player, HUD and combat warm-up on top of every litter cell.
	await world.litter_ready
	var cells := buffers_from(world, world.window)
	var err := Cache.write_cells(path, world.litter_key, cells)
	print("[LITTER_BAKE] cells=", cells.size(), " key=", world.litter_key.hex_encode(), " result=", error_string(err))
	quit(0 if err == OK else 1)
