@tool
extends EditorScenePostImport
## Cut the existing coast at import, before it is packed for client or server.
## The artist's beach lattice, basement faces and water UV depth share one section.
const Mouth = preload("res://scripts/RiverMouth.gd")

func _post_import(scene: Node) -> Object:
	for shape: CollisionShape3D in scene.find_children("*", "CollisionShape3D", true, false):
		if shape.shape is ConcavePolygonShape3D:
			var faces: PackedVector3Array = shape.shape.get_faces()
			for i in faces.size():
				faces[i].y = Mouth.cut_height(faces[i].z, faces[i].y)
			shape.shape.set_faces(faces)
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var bounds := node.transform * node.get_aabb()
		if bounds.position.z > Mouth.Z + 20.0 or bounds.end.z < Mouth.Z - 20.0:
			continue
		if node.name == &"MarCostero" or node.name.begins_with("Playa"):
			_cut_mesh(node)
	return scene

func _cut_mesh(node: MeshInstance3D) -> void:
	var original := node.mesh as ArrayMesh
	var rebuilt := ImporterMesh.new()
	for surface in original.get_surface_count():
		var arrays := original.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if node.name == &"MarCostero":
			_join_water(vertices, arrays)
		elif node.name.begins_with("PlayaTramo"):
			_carve_beach(vertices, arrays)
		else:
			# Beach litter and the occasional decorative rock would float over the cut.
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var retained := PackedInt32Array()
			for i in range(0, indices.size(), 3):
				var z := (vertices[indices[i]].z + vertices[indices[i+1]].z + vertices[indices[i+2]].z) / 3.0 + node.position.z
				if absf(z - Mouth.Z) > Mouth.BANK_WIDTH:
					retained.append(indices[i])
					retained.append(indices[i+1])
					retained.append(indices[i+2])
			if retained.is_empty():
				continue
			arrays[Mesh.ARRAY_INDEX] = retained
		arrays[Mesh.ARRAY_VERTEX] = vertices
		rebuilt.add_surface(original.surface_get_primitive_type(surface), arrays, [], {},
				original.surface_get_material(surface), original.surface_get_name(surface))
	# Regenerate the affected beach chunk's LOD after carving. Never simplify
	# the sea grid: its vertices carry wave displacement and hull sample data.
	if node.name != &"MarCostero":
		rebuilt.generate_lods(60, 25, [])
	node.mesh = rebuilt.get_mesh()

func _carve_beach(vertices: PackedVector3Array, arrays: Array) -> void:
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	for i in vertices.size():
		var p := vertices[i]
		var h := Mouth.cut_height(p.z, p.y)
		if h >= p.y:
			continue
		# On this part of the beach the channel cut defines the entire new normal.
		var gradient := (Mouth.cut_height(p.z + 0.05, p.y) - Mouth.cut_height(p.z - 0.05, p.y)) / 0.1
		normals[i] = Vector3(0, 1, -gradient).normalized()
		colors[i] = colors[i].lerp(Color(0, 0, 1), clampf((p.y-h)*2.0, 0.0, 1.0))
		vertices[i].y = h
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors

func _join_water(vertices: PackedVector3Array, arrays: Array) -> void:
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var left_edge := {}
	for p in vertices:
		if absf(p.z - Mouth.Z) < 20.0:
			left_edge[p.z] = minf(left_edge.get(p.z, INF), p.x)
	for i in vertices.size():
		var p := vertices[i]
		if not left_edge.has(p.z):
			continue
		if is_equal_approx(p.x, left_edge[p.z]):
			# The old first column is within 20 cm of this seam at the mouth.
			var weight := 1.0 - smoothstep(Mouth.WAVE_SEAM.z, 20.0, absf(p.z-Mouth.Z))
			vertices[i].x = lerpf(p.x, Mouth.SURFACE_SEAM_X-Mouth.COAST_ORIGIN_X, weight)
		# Original UV.x is 1 at dry sand, .5 at depths >= 2.6 m.
		uv[i].x = minf(uv[i].x, 1.0 - 0.5 * Mouth.channel_depth(p.z) / 2.6)
	arrays[Mesh.ARRAY_TEX_UV] = uv
