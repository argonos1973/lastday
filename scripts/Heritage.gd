extends RefCounted
## One Blender collection per mesh, in metres relative to its building or hinge.
## Keep the imported surfaces intact. The dedicated server reads only the plans.

const DIR := "res://assets/models/environment/heritage/"
static var _kits := {}
static var _pending := {}
static var _maps := {}

## Use the import-time keys across kits. Do not keep an unloaded lot alive
## or share the mutable material (different surfaces have different tints).
static func share_maps(mesh: Mesh) -> void:
	for surface in mesh.get_surface_count():
		var material := mesh.surface_get_material(surface) as BaseMaterial3D
		if not material or not material.has_meta(&"map_keys"):
			continue
		var slots: Dictionary = material.get_meta(&"map_keys")
		for slot: int in slots:
			var key: String = slots[slot]
			var existing: WeakRef = _maps.get(key)
			var map: Texture2D = existing.get_ref() if existing else null
			if map == null:
				_maps[key] = weakref(material.get_texture(slot))
			elif map != material.get_texture(slot):
				material.set_texture(slot,map)

static func request(kit: String) -> void:
	# Concurrent material creation can deadlock a cold RenderingDevice on
	# macOS and lose RIDs with the dummy renderer. mesh() loads on demand.
	if DisplayServer.get_name() == "headless" or (OS.has_feature("macos") and RenderingServer.get_current_rendering_method() != "gl_compatibility"):
		return
	if not _kits.has(kit) and not _pending.has(kit):
		var path := DIR + kit + ".glb"
		if ResourceLoader.load_threaded_request(path) == OK:
			_pending[kit] = path

static func loading(kit: String) -> bool:
	return _pending.has(kit) and ResourceLoader.load_threaded_get_status(_pending[kit]) == ResourceLoader.THREAD_LOAD_IN_PROGRESS

## Furniture footprints share a local origin with the Blender collection.
## Reading the markers never loads the kit's render meshes on the server.
static func add_fittings(parent: Node3D, kit: String, part: String) -> StaticBody3D:
	var layout: Resource = load(DIR + kit + "_layout.tres")
	var body := StaticBody3D.new()
	body.name = part + "Fittings"
	body.collision_mask = 0
	body.add_to_group("prop_collision")
	parent.add_child(body)
	for marker: Array in layout.get_meta("lots")[part]:
		var hit := CollisionShape3D.new()
		var box := BoxShape3D.new()
		hit.name = marker[0]
		hit.position = marker[1]
		box.size = marker[2]
		hit.shape = box
		body.add_child(hit)
	return body

static func mesh(kit: String, part: String) -> Mesh:
	if not _kits.has(kit):
		var packed: PackedScene
		if _pending.has(kit):
			packed = ResourceLoader.load_threaded_get(_pending[kit])
			_pending.erase(kit)
		if packed == null:
			packed = load(DIR + kit + ".glb")
		var source: Node3D = packed.instantiate()
		var meshes := {}
		for node: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
			share_maps(node.mesh)
			meshes[str(node.name)] = node.mesh
		_kits[kit] = meshes
		source.free()
	return _kits[kit][part]

static func place(parent: Node3D, kit: String, part: String, position := Vector3.ZERO,
		distance := 0.0, label := "") -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.name = part if label.is_empty() else label
	node.mesh = mesh(kit, part)
	node.position = position
	node.visibility_range_end = distance
	node.visibility_range_end_margin = minf(15.0, distance * .1)
	parent.add_child(node)
	return node
