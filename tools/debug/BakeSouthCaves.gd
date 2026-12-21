extends SceneTree
## Offline: hollow a series of overlapping limestone buttresses, then extract
## one continuous surface net. No separate tunnel caps at forks or doorways.
const Caves = preload("res://scripts/SouthCaves.gd")
const Ridge = preload("res://scripts/MountainRidge.gd")
const Valley = preload("res://scripts/SouthValley.gd")
const N := Caves.SAMPLES
const NX := int(Caves.BOUNDS.size.x) * N + 1
const NZ := int(Caves.BOUNDS.size.y) * N + 1
const NY := 23 * N + 1
const AXES := [1, NX, NX * NY]
const BASE := Vector3(Caves.OFFSET.x, -1, Caves.OFFSET.y)
const SPURS := [
	Vector4(8,-21,10.6,13.5), Vector4(-2,-23,7,9), Vector4(16,-26,5,10),
	Vector4(-1,-10,20,17), Vector4(-10,4,17,22), Vector4(8,6,16,19),
	Vector4(-4,18,18,16), Vector4(-14,24,8,12), Vector4(1,25,6,12),
	Vector4(4,-31,5.4,7.4), Vector4(15.9,-31,5.1,5.4),
	Vector4(-14,31,5.6,6.6), Vector4(-2.4,32,5.1,7.4),
	Vector4(-32,4,13,14), Vector4(-52,11,18,13), Vector4(-87,11,14,15),
	Vector4(-62,45,15,17), Vector4(-38,62,14,16), Vector4(-44,105,16,15),
	Vector4(-27,39,10,13),
]

var noise := FastNoiseLite.new()
var field := PackedFloat32Array()
var plan := Image.create_empty(NX, NZ, false, Image.FORMAT_RGBAH)
var verts := PackedVector3Array()
var colours := PackedColorArray()
var triangles := PackedInt32Array()
var cells := PackedInt32Array()

func _initialize() -> void:
	noise.seed = 71488
	noise.frequency = 1
	noise.fractal_octaves = 3
	field.resize(NX * NY * NZ)
	cells.resize(field.size())
	for z in NZ:
		for x in NX:
			_column(x, z)
	_remove_loose_stone()
	_sections()
	_surface_net()
	var shape := ConcavePolygonShape3D.new()
	var faces := PackedVector3Array()
	faces.resize(triangles.size())
	for i in triangles.size():
		faces[i] = verts[triangles[i]]
	var slopes := _pierce_slopes()
	for slope in slopes:
		faces.append_array(slope.get_faces())
	# Blender's climbers and roots follow the same surface as the player.
	if "--blender" in OS.get_cmdline_user_args():
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path("res://build/tmp"))
		var file := FileAccess.open("res://build/tmp/south_caves.f32", FileAccess.WRITE)
		if file == null:
			push_error("Cannot write cliff reference: " + error_string(FileAccess.get_open_error()))
			quit(1)
			return
		for lip: Vector2 in Caves.MOUTHS:
			file.store_float(lip.x)
			file.store_float(lip.y)
		file.store_buffer(faces.to_byte_array())
		file.close()
	shape.set_faces(faces)
	shape.backface_collision = true
	shape.set_meta("section", plan)
	_floor()
	var surface := Resource.new()
	surface.set_meta("tiles", _tiles())
	surface.set_meta("slopes", slopes)
	var err := ResourceSaver.save(shape, Caves.COLLISION, ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		err = ResourceSaver.save(surface, Caves.SURFACE, ResourceSaver.FLAG_COMPRESS)
	print("CAVE rock triangles=", faces.size()/3, " vertices=", verts.size(), " bake=", error_string(err))
	quit(int(err != OK))

func _round_union(a: float, b: float, width: float) -> float:
	var blend := maxf(0.0, width - absf(a - b))
	return maxf(a, b) + .25 * blend * blend / width

func _column(x: int, z: int) -> void:
	var p := Vector2(x, z) / N + Caves.OFFSET
	var ridge := -INF
	for spur: Vector4 in SPURS:
		var d := (p - Vector2(spur.x, spur.y)) / Vector2(spur.z, spur.w)
		ridge = _round_union(ridge, (1.0 - d.length()) * minf(spur.z, spur.w), 3.0)
	var room := -INF
	for i in Caves.CHAMBERS.size():
		var centre: Vector3 = Caves.CHAMBERS[i]
		room = maxf(room, Caves.RADII[i] - p.distance_to(Vector2(centre.x, centre.z)))
	var tunnel := -INF
	var deep := 3.35 - _distance(p, Caves.DEEP_ROUTE)
	for line: Array in Caves.SHALLOW_ROUTES:
		tunnel = maxf(tunnel, 3.1 - _distance(p, line))
	ridge = _round_union(ridge, deep + 6.25, 3.5)
	ridge += noise.get_noise_2dv(p * .17) * 2.3 + noise.get_noise_2dv(p * .58) * .62
	var mouth: Vector2 = Caves.MOUTHS[0 if p.y < 0 else 1]
	var lip := smoothstep(25, 33, absf(p.y)) * (1.0 - smoothstep(3, 7, absf(p.x - mouth.x)))
	tunnel = maxf(deep, tunnel - lip * .85)
	var hollow := _round_union(tunnel, room, 2.2)
	hollow += noise.get_noise_2dv(p * .26) * .82
	var vault := 2.54 + sqrt(maxf(hollow, 0)) * .93 + maxf(room, 0) * .36
	vault += noise.get_noise_2dv(p * .34) * .93 - pow(absf(noise.get_noise_2dv(p * .97)), 3) * 2.4
	# Leave headroom for the navigation margin beneath a low, irregular brow.
	vault = lerpf(vault, 3.61 + noise.get_noise_2dv(p * .34) * .40, lip)
	var summit := 7.1 + ridge * .52 + noise.get_noise_2dv(p * .094) * 4.3
	plan.set_pixel(x, z, Color(0, 0, ridge, 0))
	if ridge < -3:
		for y in NY:
			field[x + y * NX + z * NX * NY] = ridge
		return
	for y in NY:
		var h := float(y) / N - 1
		var k := x + y * NX + z * NX * NY
		var crease := noise.get_noise_3d(p.x * .46, h * 1.24, p.y * .46)
		var bluff := ridge - maxf(h - 1.3, 0) * .24 - pow(maxf(h - 4.2, 0), 1.4) * .22
		bluff += noise.get_noise_3d(p.x * .22, h * .32, p.y * .22) * 1.52 + crease * .55
		var passage := hollow + crease * .43 - .38 * maxf(0, 1.0 - h) - maxf(0, h - 2.2) * .54
		field[k] = minf(minf(bluff, summit - h + crease), maxf(-passage, h - vault + crease))

func _distance(p: Vector2, line: Array) -> float:
	var nearest := INF
	for i in range(1, line.size()):
		nearest = minf(nearest, p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p, line[i-1], line[i])))
	return sqrt(nearest)

# Thin peaks in the noise sometimes leave isolated floating pieces. Keep
# only rock connected to the buried base before making collision or art.
func _remove_loose_stone() -> void:
	var rooted := PackedByteArray()
	rooted.resize(field.size())
	var stack := PackedInt32Array()
	for z in NZ:
		for x in NX:
			var i := x + z * NX * NY
			if field[i] > 0:
				stack.append(i)
				rooted[i] = 1
	var offsets := [-1, 1, -NX, NX, -NX*NY, NX*NY]
	var first := 0
	while first < stack.size():
		var i := stack[first]
		first += 1
		for d: int in offsets:
			var j := i + d
			if j >= 0 and j < field.size() and field[j] > 0 and not rooted[j]:
				stack.append(j)
				rooted[j] = 1
	for i in field.size():
		if field[i] > 0 and not rooted[i]:
			field[i] = -.15

func _sections() -> void:
	for z in NZ:
		for x in NX:
			var cut := plan.get_pixel(x,z)
			cut.r = INF
			for y in range(N, NY):
				var value := field[x + y * NX + z * NX * NY]
				var h := float(y) / N - 1
				if h < 2.0:
					cut.r = minf(cut.r, -value)
				elif value > 0:
					if cut.g == 0:
						cut.g = h - .25
					cut.a = h
			# A thin, exposed edge at a mouth isn't weather cover. Leave
			# room for the interpolation of the actual overhanging lip.
			if cut.r < -.1 or cut.a - cut.g < 1.6 or cut.b < 2:
				cut.g = 0
			plan.set_pixel(x,z,cut)

# Remove only the buried triangles that cross the tunnel at the foot of a
# slope. Keep the surveyed exterior, including its paint and summit, intact.
func _pierce_slopes() -> Array[ArrayMesh]:
	var slopes: Array[ArrayMesh] = []
	for peak: Array in Valley.RIDGES:
		var key := Vector2i(peak[0],peak[1])
		if key not in Valley.HOLLOW_PEAKS:
			continue
		var frame := Transform3D(Basis(Vector3.UP, deg_to_rad(peak[5])), Vector3(key.x,0,key.y) - Caves.ORIGIN)
		var data := Ridge.mesh_for(key).surface_get_arrays(0)
		var positions: PackedVector3Array = frame * data[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = data[Mesh.ARRAY_NORMAL]
		for i in normals.size():
			normals[i] = frame.basis * normals[i]
		var original: PackedInt32Array = data[Mesh.ARRAY_INDEX]
		var kept := PackedInt32Array()
		for i in range(0, original.size(), 3):
			var centre := (positions[original[i]] + positions[original[i+1]] + positions[original[i+2]]) / 3
			var pixel := Vector2i(((Vector2(centre.x,centre.z) - Caves.OFFSET) * N).round())
			if centre.y < 7 and Rect2i(0,0,NX,NZ).has_point(pixel) and plan.get_pixelv(pixel).b > 3.75:
				continue
			kept.append_array(original.slice(i,i+3))
		data[Mesh.ARRAY_VERTEX] = positions
		data[Mesh.ARRAY_NORMAL] = normals
		data[Mesh.ARRAY_INDEX] = kept
		var slope := ArrayMesh.new()
		slope.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, data)
		slopes.append(slope)
		print("CAVE slope ", key, " removed=", (original.size() - kept.size()) / 3)
	return slopes

# Every cell straddling the rock face contributes one vertex. Each changing
# grid edge joins the four adjacent cells, wound towards the air side.
func _surface_net() -> void:
	var corners := [0, 1, NX, 1+NX, NX*NY, NX*NY+1, NX*NY+NX, NX*NY+NX+1]
	for z in NZ-1:
		for y in NY-1:
			for x in NX-1:
				var k := x + y * NX + z * NX * NY
				var solid := field[k] > 0
				var mixed := false
				for offset in corners:
					if (field[k + offset] > 0) != solid:
						mixed = true
						break
				if not mixed:
					continue
				var total := Vector3.ZERO
				var count := 0
				for j in 7:
					var a: int = k + corners[j]
					for axis in 3:
						if j & (1 << axis):
							continue
						var b: int = a + AXES[axis]
						if (field[a] > 0) == (field[b] > 0):
							continue
						var offset := Vector3(j & 1, (j >> 1) & 1, j >> 2)
						offset[axis] = field[a] / (field[a] - field[b])
						total += offset
						count += 1
				var pos := BASE + (Vector3(x,y,z) + total / count) / N
				var cut := plan.get_pixel(x,z)
				var depth := smoothstep(.1, 5.5, cut.b) * smoothstep(.5, 3.0, cut.a - pos.y)
				var idx := verts.size()
				cells[k] = idx
				verts.append(pos)
				colours.append(Color(depth, smoothstep(-.2, 1.55, pos.y), 0, 1))
				if x == 0 or y == 0 or z == 0:
					continue
				for axis in 3:
					if (field[k + AXES[axis]] > 0) == solid:
						continue
					var u: int = AXES[(axis + (2 if solid else 1)) % 3]
					var v: int = AXES[(axis + (1 if solid else 2)) % 3]
					_quad(idx, cells[k-u], cells[k-u-v], cells[k-v])

func _quad(a: int, b: int, c: int, d: int) -> void:
	triangles.append_array(PackedInt32Array([a,b,c, a,c,d]))

# A thin layer of scree meets the forest without adding a second collider.
func _floor() -> void:
	var floor_id := PackedInt32Array()
	floor_id.resize(NX * NZ)
	for z in NZ:
		for x in NX:
			var cut := plan.get_pixel(x,z)
			if cut.b < -5.5 or cut.r < -2:
				continue
			var p := Vector2(x,z) / N + Caves.OFFSET
			var edge := cut.b - noise.get_noise_2dv(p * .86)
			# Keep the entire interior above the valley's grass plane. Only
			# blend back through it in the daylight around the mouths.
			var h := .016 + .009 * noise.get_noise_2dv(p * .65) - .13 * (1 - smoothstep(-2.4, .4, edge))
			var i := verts.size()
			var k := z * NX + x
			floor_id[k] = i
			verts.append(Vector3(p.x, h, p.y))
			colours.append(Color(smoothstep(0,5.0,cut.b), smoothstep(-.1,1.6,cut.r), 1, 1))
			if x and z and floor_id[k-1] and floor_id[k-1-NX] and floor_id[k-NX]:
				_quad(i, floor_id[k-1], floor_id[k-1-NX], floor_id[k-NX])

# One AABB over both mountains forces the entire range to LOD0 at either
# entrance. Split only the render mesh, after sharing normals across seams.
func _tiles() -> Array[ArrayMesh]:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	var groups := {}
	for i in range(0, triangles.size(), 3):
		var a := triangles[i]
		var b := triangles[i+1]
		var c := triangles[i+2]
		# Both triangles of each surface-net quad have the same first vertex.
		var key := Vector2i((Vector2(verts[a].x, verts[a].z) / 26.0).round())
		if not groups.has(key):
			groups[key] = PackedInt32Array()
		var group: PackedInt32Array = groups[key]
		group.append(a)
		group.append(b)
		group.append(c)
		var n := (verts[c] - verts[a]).cross(verts[b] - verts[a])
		normals[a] += n
		normals[b] += n
		normals[c] += n
	for i in normals.size():
		normals[i] = normals[i].normalized() if normals[i] != Vector3.ZERO else Vector3.UP
	var tiles: Array[ArrayMesh] = []
	for indices: PackedInt32Array in groups.values():
		tiles.append(_tile(indices, normals))
	print("CAVE render tiles=", tiles.size(), " triangles=", triangles.size()/3)
	return tiles

func _tile(indices: PackedInt32Array, normals: PackedVector3Array) -> ArrayMesh:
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
	lod.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	lod.generate_lods(60, 25, [])
	return lod.get_mesh()
