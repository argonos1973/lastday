@tool
extends EditorScenePostImport
## The valley pack is Z-up. Remove buried foliage cards and the detached
## spikes under the living crown once, not on every tree in every frame.

func _post_import(scene: Node) -> Object:
	var selected := {}
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := part.mesh as ArrayMesh
		if not mesh or mesh.get_surface_count() != 1:
			continue
		var surface := mesh.surface_get_name(0)
		if surface not in ["Tree_Branches_01", "Tree_Trunk_01"] or selected.has(surface):
			continue
		selected[surface] = true
		var arrays := mesh.surface_get_arrays(0)
		arrays[Mesh.ARRAY_INDEX] = _prune(arrays[Mesh.ARRAY_VERTEX], arrays[Mesh.ARRAY_INDEX], surface == "Tree_Branches_01")
		# Keep the source vertices/bounds: tree scale and cloud LOD use the
		# original height, including the underground part of the scan.
		var rebuilt := ImporterMesh.new()
		rebuilt.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays, [], {}, mesh.surface_get_material(0),
			surface, mesh.surface_get_format(0))
		rebuilt.generate_lods(60, 25, [])
		part.mesh = rebuilt.get_mesh()
	if selected.size() != 2:
		push_error("Forest pack is missing a trunk or canopy: " + str(selected.keys()))
	return scene

func _prune(points: PackedVector3Array, indices: PackedInt32Array, leaves: bool) -> PackedInt32Array:
	# Follow whole connected pieces across UV seams. Keep any card reaching
	# daylight and every piece of wood meeting the root collar.
	var adjacent := {}
	var stack: Array[Vector3] = []
	for i in indices.size():
		var point := points[indices[i]]
		var faces: Array = adjacent.get_or_add(point, [])
		if faces.is_empty() and (point.z > 0.0 if leaves else point.z < .1):
			stack.append(point)
		faces.append(i - i % 3)
	var kept := {}
	while not stack.is_empty():
		var point: Vector3 = stack.pop_back()
		for first in adjacent.get(point, []):
			if kept.has(first):
				continue
			kept[first] = true
			for i in range(first, first + 3):
				stack.append(points[indices[i]])
		adjacent.erase(point)
	var result := PackedInt32Array()
	for i in range(0, indices.size(), 3):
		if kept.has(i):
			result.append_array(indices.slice(i, i + 3))
	return result
