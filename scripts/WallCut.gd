extends RefCounted
## The same cut is used for solid triangles, cladding and the ivy on top.
## Large meshes are cut offline. Only the local, seed-dependent ivy batches
## need clipping on the client when a wall actually gives way.

static func _outside(triangle: PackedVector3Array, hole: AABB) -> PackedVector3Array:
	var kept := PackedVector3Array()
	var inside := triangle
	for axis: Vector3 in [Vector3.UP,Vector3.DOWN,Vector3.RIGHT,Vector3.LEFT,Vector3.BACK,Vector3.FORWARD]:
		if inside.size()<3:
			break
		var plane := Plane(axis,hole.get_center()+axis*hole.size*.5)
		var outside := Geometry3D.clip_polygon(inside,-plane)
		for i in range(2,outside.size()):
			kept.append_array(PackedVector3Array([outside[0],outside[i-1],outside[i]]))
		inside = Geometry3D.clip_polygon(inside,plane)
	return kept

static func faces(points: PackedVector3Array, hole: AABB) -> PackedVector3Array:
	var kept := PackedVector3Array()
	for j in range(0,points.size(),3):
		var bounds := AABB(points[j],Vector3.ZERO).expand(points[j+1]).expand(points[j+2])
		var tri := points.slice(j,j+3)
		kept.append_array(_outside(tri,hole) if bounds.intersects(hole) else tri)
	return kept

## Do not retain the source materials in the bake: embedded GLB textures
## and room-specific floor overrides are assigned by the owning instance.
static func mesh(original: Mesh, hole: AABB) -> ArrayMesh:
	var result := ArrayMesh.new()
	var slots := PackedInt32Array()
	for surface in original.get_surface_count():
		var arrays := original.surface_get_arrays(surface)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX]!=null else PackedInt32Array(range(vertices.size()))
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var changed := false
		var emitted := 0
		for j in range(0,indices.size(),3):
			var a := indices[j]
			var b := indices[j+1]
			var c := indices[j+2]
			var bounds := AABB(vertices[a],Vector3.ZERO).expand(vertices[b]).expand(vertices[c])
			if not bounds.intersects(hole):
				for i in [a,b,c]:
					st.set_normal(normals[i])
					st.set_uv(uvs[i])
					st.add_vertex(vertices[i])
				emitted += 3
				continue
			changed = true
			var clipped := _outside(PackedVector3Array([vertices[a],vertices[b],vertices[c]]),hole)
			for p in clipped:
				var weight := Geometry3D.get_triangle_barycentric_coords(p,vertices[a],vertices[b],vertices[c])
				st.set_normal((normals[a]*weight.x+normals[b]*weight.y+normals[c]*weight.z).normalized())
				st.set_uv(uvs[a]*weight.x+uvs[b]*weight.y+uvs[c]*weight.z)
				st.add_vertex(p)
			emitted += clipped.size()
		if emitted == 0:
			continue
		if changed:
			st.index()
			if arrays[Mesh.ARRAY_TANGENT]!=null:
				st.generate_tangents()
			st.commit(result)
		else:
			result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		slots.append(surface)
	result.set_meta(&"slots",slots)
	return result
