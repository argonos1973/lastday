extends RefCounted
## Read-only cloud release sidecar. Only the offline baker writes it; no
## scene, player data or executable objects are deserialized into a session.

const FILE_NAME := "forest-litter.cache"
const FLOATS_PER_INSTANCE := 16 # 3D MultiMesh: three transform rows plus RGBA.
const MAX_BYTES := 128 * 1024 * 1024

static func digest(data: PackedByteArray) -> PackedByteArray:
	var ctx := HashingContext.new()
	ctx.start(HashingContext.HASH_SHA256)
	ctx.update(data)
	return ctx.finish()

static func layout_key(world: Node3D, trees: Array, clusters_per_tree: int) -> PackedByteArray:
	if not FileAccess.file_exists("res://version.txt"):
		return PackedByteArray()
	var version := FileAccess.get_file_as_string("res://version.txt").strip_edges()
	if version.is_empty():
		return PackedByteArray()
	return digest(var_to_bytes(["litter-v1", version, GameConst.WORLD_SEED, clusters_per_tree,
		world._generated_hills, world._high_mountain_ready, world.HOUSE_FOOTPRINTS,
		world.river_segments_data, world._road_segments, PackedVector3Array(trees)]))

static func read_cells(path: String, key: PackedByteArray) -> Dictionary:
	if key.size() != 32 or not FileAccess.file_exists(path):
		return {}
	var file := FileAccess.open(path, FileAccess.READ)
	if file == null or file.get_length() <= 64 or file.get_length() > MAX_BYTES or file.get_buffer(32) != key:
		return {}
	var checksum := file.get_buffer(32)
	var payload := file.get_buffer(file.get_length() - 64)
	if digest(payload) != checksum:
		return {}
	var cells: Variant = bytes_to_var(payload)
	if not cells is Dictionary:
		return {}
	for cell in cells:
		var buffer: Variant = cells[cell]
		if not cell is Vector2i or not buffer is PackedFloat32Array or buffer.is_empty() or buffer.size() % FLOATS_PER_INSTANCE != 0:
			return {}
	return cells

static func write_cells(path: String, key: PackedByteArray, cells: Dictionary) -> Error:
	if key.size() != 32 or cells.is_empty():
		return ERR_INVALID_DATA
	if FileAccess.file_exists(path):
		return ERR_ALREADY_EXISTS
	var payload := var_to_bytes(cells)
	if payload.size() + 64 > MAX_BYTES:
		return ERR_OUT_OF_MEMORY
	var file := FileAccess.open(path, FileAccess.WRITE)
	if file == null:
		return FileAccess.get_open_error()
	return OK if file.store_buffer(key) and file.store_buffer(digest(payload)) and file.store_buffer(payload) else ERR_FILE_CANT_WRITE
