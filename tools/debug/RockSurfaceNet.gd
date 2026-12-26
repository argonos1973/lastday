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
