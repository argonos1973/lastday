@tool
extends EditorScenePostImport
## Cut the existing coast at import, before it is packed for client or server.
## The artist's beach lattice, basement faces and water UV depth share one section.
const Mouth = preload("res://scripts/RiverMouth.gd")
const ORIGIN := Vector3(Mouth.COAST_ORIGIN_X, 0.0, 0.0)
# EastCoast.SALINAS_RAMP plus the reach of a leaning blade. Loading EastCoast
# here would make this import depend on the scenes it is importing.
const RAMP := Rect2(495.6, 4705.6, 24.8, 4.8)

func _post_import(scene: Node) -> Object:
	for shape: CollisionShape3D in scene.find_children("*", "CollisionShape3D", true, false):
		if shape.shape is ConcavePolygonShape3D:
			var placement := _placement(shape, scene)
			var inverse := placement.affine_inverse()
			var faces: PackedVector3Array = shape.shape.get_faces()
			for i in faces.size():
				var world := placement * faces[i]
				world.y = Mouth.cut_height(world.x, world.z, world.y)
				faces[i] = inverse * world
			shape.shape.set_faces(faces)
	for node: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var bounds := node.transform * node.get_aabb()
		var at_mouth := bounds.position.z <= Mouth.Z + Mouth.BANK_WIDTH + 4.0 and bounds.end.z >= Mouth.Z - Mouth.BANK_WIDTH - 4.0
		var at_ramp := node.name.begins_with("PlayaDressing") and bounds.position.z <= RAMP.end.y and bounds.end.z >= RAMP.position.y
		if not (at_mouth or at_ramp):
			continue
		if node.name == &"MarCostero" or node.name.begins_with("Playa"):
			_cut_mesh(node, _placement(node, scene))
	return scene

# Mesh-local to world: the coast GLB is installed at x = COAST_ORIGIN_X.
func _placement(node: Node3D, scene: Node) -> Transform3D:
	var xf := Transform3D.IDENTITY
	var cursor: Node = node
	while cursor != null and cursor != scene:
		if cursor is Node3D:
			xf = (cursor as Node3D).transform * xf
		cursor = cursor.get_parent()
	return Transform3D(Basis.IDENTITY, ORIGIN) * xf

func _cut_mesh(node: MeshInstance3D, placement: Transform3D) -> void:
	var original := node.mesh as ArrayMesh
	var rebuilt := ImporterMesh.new()
	for surface in original.get_surface_count():
		var arrays := original.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		if node.name == &"MarCostero":
			_join_water(vertices, arrays, placement)
		elif node.name.begins_with("PlayaTramo"):
			_carve_beach(vertices, arrays, placement)
		else:
			# Beach litter and the occasional decorative rock would float over the cut
			# or grow through the boards of the Salinas ramp.
			var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
			var retained := PackedInt32Array()
			for i in range(0, indices.size(), 3):
				var c := placement * ((vertices[indices[i]] + vertices[indices[i+1]] + vertices[indices[i+2]]) / 3.0)
				if absf(c.z - Mouth.Z) > Mouth.cut_extent(c.x) and not RAMP.has_point(Vector2(c.x, c.z)):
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

func _carve_beach(vertices: PackedVector3Array, arrays: Array, placement: Transform3D) -> void:
	var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var inverse := placement.affine_inverse()
	var carved := {}
	for i in vertices.size():
		var p := placement * vertices[i]
		var h := Mouth.cut_height(p.x, p.z, p.y)
		if h >= p.y:
			continue
		# Alpha marks carved ground separately from the low, dry inland
		# beach. The mainland shader must keep this submerged channel sandy
		# and wet even where its ordinary beach-side wetness mask is zero.
		var wet := Mouth.bank_wetness(absf(p.z-Mouth.Z)-Mouth.half_width_at(p.x))
		colors[i] = colors[i].lerp(Color(0, 0, wet, 0), clampf((p.y-h)*2.0, 0.0, 1.0))
		vertices[i] = inverse * Vector3(p.x, h, p.z)
		carved[i] = Vector3.ZERO
	# The cut surface defines its own shading: rebuild those vertex normals from
	# the carved triangles (funnel walls slope in both x and z).
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	for t in range(0, indices.size(), 3):
		var a := indices[t]
		var b := indices[t+1]
		var c := indices[t+2]
		if not (carved.has(a) or carved.has(b) or carved.has(c)):
			continue
		var face := (vertices[b] - vertices[a]).cross(vertices[c] - vertices[a])
		if face.y < 0.0:
			face = -face
		for v in [a, b, c]:
			if carved.has(v):
				carved[v] += face
	for v: int in carved:
		var n: Vector3 = carved[v]
		if n.length_squared() > 1e-10:
			normals[v] = n.normalized()
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors

func _join_water(vertices: PackedVector3Array, arrays: Array, placement: Transform3D) -> void:
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var inverse := placement.affine_inverse()
	var left_edge := {}
	var feather_end := Mouth.WAVE_SEAM.z + 4.0
	for v in vertices:
		var p := placement * v
		if absf(p.z - Mouth.Z) < feather_end:
			left_edge[p.z] = minf(left_edge.get(p.z, INF), p.x)
	for i in vertices.size():
		var p := placement * vertices[i]
		if not left_edge.has(p.z):
			continue
		if is_equal_approx(p.x, left_edge[p.z]):
			# The old first column is within 20 cm of this seam at the mouth.
			var weight := 1.0 - smoothstep(Mouth.WAVE_SEAM.z, feather_end, absf(p.z-Mouth.Z))
			p.x = lerpf(p.x, Mouth.SURFACE_SEAM_X, weight)
			vertices[i] = inverse * p
		# Original UV.x is 1 at dry sand, .5 at depths >= 2.6 m.
		uv[i].x = minf(uv[i].x, 1.0 - 0.5 * Mouth.channel_depth(p.x, p.z) / 2.6)
	arrays[Mesh.ARRAY_TEX_UV] = uv
