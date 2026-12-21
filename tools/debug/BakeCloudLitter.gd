extends SceneTree
## Bake the cloud release's actual MultiMesh buffers offline, without a player
## connection or save. Run with a real renderer and a new --bake-output= path.
const Cache := preload("res://scripts/CloudLitterCache.gd")
const Graphics := preload("res://scripts/GraphicsSettings.gd")
const Profile := preload("res://tools/debug/CombatProfileRunner.gd")

class BakeWorld extends Profile.ProbeWorld:
	signal litter_ready
	var litter_key := PackedByteArray()
	func _prepare_leaf_litter(trees: Array) -> void:
		litter_key = Cache.layout_key(self, trees, LeafLitter._cluster_count())
		await LeafLitter.build(self, trees)
		litter_ready.emit()

static func buffers_from(world: Node) -> Dictionary:
	var cells := {}
	for child in world.get_children():
		if child is MultiMeshInstance3D and str(child.name).begins_with("ForestLeafLitter_"):
			var mm: MultiMesh = child.multimesh
			var buffer := mm.buffer
			if buffer.size() != mm.instance_count * Cache.FLOATS_PER_INSTANCE or buffer.is_empty():
				return {}
			cells[Vector2i(floori(child.position.x / 16), floori(child.position.z / 16))] = buffer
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
	var cells := buffers_from(world)
	var err := Cache.write_cells(path, world.litter_key, cells)
	print("[LITTER_BAKE] cells=", cells.size(), " key=", world.litter_key.hex_encode(), " result=", error_string(err))
	quit(0 if err == OK else 1)
