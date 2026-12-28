extends RefCounted
## Offline isosurface shared by the southern caves and the mine. Each
## sign-changing edge joins its four adjacent cells, facing the air side.

static func extract(field: PackedFloat32Array, size: Vector3i, base: Vector3, samples: int,
		verts: PackedVector3Array, triangles: PackedInt32Array, paint := Callable()) -> void:
	var row := size.x
	var layer := size.x*size.y
	var axes := [1,row,layer]
	var corners := [0,1,row,1+row,layer,layer+1,layer+row,layer+row+1]
	var cells := PackedInt32Array()
	cells.resize(field.size())
	for z in size.z-1:
		for y in size.y-1:
			for x in size.x-1:
				var k := x+y*row+z*layer
				var solid := field[k] > 0
				var mixed := false
				for offset in corners:
					if (field[k+offset] > 0) != solid:
						mixed = true
						break
				if not mixed:
					continue
				var total := Vector3.ZERO
				var count := 0
				for j in 7:
					var a: int = k+corners[j]
					for axis in 3:
						if j & (1 << axis):
							continue
						var b: int = a+axes[axis]
						if (field[a] > 0) == (field[b] > 0):
							continue
						var offset := Vector3(j & 1,(j >> 1) & 1,j >> 2)
						offset[axis] = field[a]/(field[a]-field[b])
						total += offset
						count += 1
				var pos := base+(Vector3(x,y,z)+total/count)/samples
				var idx := verts.size()
				cells[k] = idx
				verts.append(pos)
				if paint.is_valid():
					paint.call(pos,x,z)
				if x == 0 or y == 0 or z == 0:
					continue
				for axis in 3:
					if (field[k+axes[axis]] > 0) == solid:
						continue
					var u: int = axes[(axis+(2 if solid else 1))%3]
					var v: int = axes[(axis+(1 if solid else 2))%3]
					triangles.append_array(PackedInt32Array([idx,cells[k-u],cells[k-u-v],idx,cells[k-u-v],cells[k-v]]))

static func normals_for(verts: PackedVector3Array, triangles: PackedInt32Array) -> PackedVector3Array:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for i in range(0,triangles.size(),3):
		var a := triangles[i]
		var b := triangles[i+1]
		var c := triangles[i+2]
		var n := (verts[c]-verts[a]).cross(verts[b]-verts[a])
		normals[a] += n
		normals[b] += n
		normals[c] += n
	for i in normals.size():
		normals[i] = normals[i].normalized() if normals[i] != Vector3.ZERO else Vector3.UP
	return normals

# Compatibility assigns nearby lights and LOD per mesh. Keep one continuous
# collision surface, then split the art after sharing normals across seams.
static func tiles(verts: PackedVector3Array, triangles: PackedInt32Array, normals: PackedVector3Array,
		colours: PackedColorArray, span: float) -> Array[ArrayMesh]:
	var groups := {}
	for i in range(0,triangles.size(),3):
		# Both triangles of each surface-net quad have the same first vertex.
		var p := verts[triangles[i]]
		var key := Vector2i((Vector2(p.x,p.z)/span).round())
		var group: PackedInt32Array = groups.get_or_add(key,PackedInt32Array())
		for j in 3:
			group.append(triangles[i+j])
	var result: Array[ArrayMesh] = []
	for indices: PackedInt32Array in groups.values():
		var local := {}
		var points := PackedVector3Array()
		var shading := PackedVector3Array()
		var paint := PackedColorArray()
		for i in indices.size():
			var source := indices[i]
			if not local.has(source):
				local[source] = points.size()
				points.append(verts[source])
				shading.append(normals[source])
				paint.append(colours[source])
			indices[i] = local[source]
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = points
		arrays[Mesh.ARRAY_NORMAL] = shading
		arrays[Mesh.ARRAY_COLOR] = paint
		arrays[Mesh.ARRAY_INDEX] = indices
		var lod := ImporterMesh.new()
		lod.add_surface(Mesh.PRIMITIVE_TRIANGLES,arrays)
		lod.generate_lods(60,25,[])
		result.append(lod.get_mesh())
	return result
