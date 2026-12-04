extends RefCounted
## Dominant-weight bind centroids are geometry data, shared by both hands and
## every instance of a character. Skin/bone transforms remain actor-specific.

const CACHE := &"_hand_bind_centroids"

static func centroids(mesh: Mesh) -> Dictionary:
	var cached: Dictionary = mesh.get_meta(CACHE, {})
	if int(cached.get("owner", 0)) == mesh.get_instance_id():
		return cached.centroids
	var sums := {}
	var counts := {}
	for surface in mesh.get_surface_count():
		var arrays := mesh.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		if vertices.is_empty() or weights.is_empty():
			continue
		var stride := int(weights.size() / vertices.size())
		for v in vertices.size():
			var best := 0
			for k in range(1, stride):
				if weights[v * stride + k] > weights[v * stride + best]:
					best = k
			var bind := bones[v * stride + best]
			sums[bind] = (sums.get(bind, Vector3.ZERO) as Vector3) + vertices[v]
			counts[bind] = int(counts.get(bind, 0)) + 1
	var result := {}
	for bind in sums:
		result[bind] = [sums[bind] / counts[bind], counts[bind]]
	mesh.set_meta(CACHE, {"owner": mesh.get_instance_id(), "centroids": result})
	mesh.changed.connect(_invalidate.bind(weakref(mesh)), CONNECT_ONE_SHOT)
	return result

static func _invalidate(reference: WeakRef) -> void:
	var mesh := reference.get_ref() as Mesh
	if mesh != null:
		mesh.remove_meta(CACHE)
