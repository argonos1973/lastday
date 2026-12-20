extends SceneTree
## Offline: hollow a series of overlapping limestone buttresses, then extract
## one continuous surface net. No separate tunnel caps at forks or doorways.
const Caves = preload("res://scripts/SouthCaves.gd")
const N := Caves.SAMPLES
const NX := int(Caves.HALF.x * 2) * N + 1
const NZ := int(Caves.HALF.y * 2) * N + 1
const NY := 23 * N + 1
const AXES := [1, NX, NX * NY]
const BASE := Vector3(-Caves.HALF.x, -1, -Caves.HALF.y)
const SPURS := [
	Vector4(8,-21,10.6,13.5), Vector4(-2,-23,7,9), Vector4(16,-26,5,10),
	Vector4(-1,-10,20,17), Vector4(-10,4,17,22), Vector4(8,6,16,19),
	Vector4(-4,18,18,16), Vector4(-14,24,8,12), Vector4(1,25,6,12),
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
	shape.set_faces(faces)
	shape.backface_collision = true
	shape.set_meta("section", plan)
	_floor()
	var mesh := _mesh()
	var err := ResourceSaver.save(shape, Caves.COLLISION, ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		err = ResourceSaver.save(mesh, Caves.SURFACE, ResourceSaver.FLAG_COMPRESS)
	print("CAVE rock triangles=", faces.size()/3, " vertices=", verts.size(), " bake=", error_string(err))
	quit(int(err != OK))

func _round_union(a: float, b: float, width: float) -> float:
	var blend := maxf(0.0, width - absf(a - b))
	return maxf(a, b) + .25 * blend * blend / width

func _column(x: int, z: int) -> void:
	var p := Vector2(x, z) / N - Caves.HALF
	var ridge := -INF
	for spur: Vector4 in SPURS:
		var d := (p - Vector2(spur.x, spur.y)) / Vector2(spur.z, spur.w)
		ridge = _round_union(ridge, (1.0 - d.length()) * minf(spur.z, spur.w), 3.0)
	ridge += noise.get_noise_2dv(p * .17) * 2.3 + noise.get_noise_2dv(p * .58) * .62
	var room := -INF
	for i in Caves.CHAMBERS.size():
		var centre: Vector3 = Caves.CHAMBERS[i]
		room = maxf(room, Caves.RADII[i] - p.distance_to(Vector2(centre.x, centre.z)))
	var tunnel := -INF
	for line: Array in Caves.PASSAGES:
		for i in range(1, line.size()):
			var q := Geometry2D.get_closest_point_to_segment(p, line[i-1], line[i])
			tunnel = maxf(tunnel, 3.1 - p.distance_to(q))
	var hollow := _round_union(tunnel, room, 2.2)
	hollow += noise.get_noise_2dv(p * .26) * .82 - smoothstep(25, 33, absf(p.y)) * .85
	var vault := 2.54 + sqrt(maxf(hollow, 0)) * .93 + maxf(room, 0) * .36
	vault += noise.get_noise_2dv(p * .34) * .93 - pow(absf(noise.get_noise_2dv(p * .97)), 3) * 2.4
	var summit := 7.1 + ridge * .52 + noise.get_noise_2dv(p * .094) * 4.3
	plan.set_pixel(x, z, Color(0, 0, ridge, 0))
	for y in NY:
		var h := float(y) / N - 1
		var k := x + y * NX + z * NX * NY
		var crease := noise.get_noise_3d(p.x * .46, h * 1.24, p.y * .46)
		var bluff := ridge - maxf(h - 1.3, 0) * .24 - pow(maxf(h - 4.2, 0), 1.4) * .22
		bluff += noise.get_noise_3d(p.x * .22, h * .32, p.y * .22) * 1.52 + crease * .55
		var passage := hollow + crease * .43 - .38 * maxf(0, 1.0 - h) - maxf(0, h - 2.2) * .54
		field[k] = minf(minf(bluff, summit - h + crease), maxf(-passage, h - vault + crease))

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
			var p := Vector2(x,z) / N - Caves.HALF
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

func _mesh() -> ArrayMesh:
	var normals := PackedVector3Array()
	normals.resize(verts.size())
	for i in range(0, triangles.size(), 3):
		var a := triangles[i]
		var b := triangles[i+1]
		var c := triangles[i+2]
		var n := (verts[c] - verts[a]).cross(verts[b] - verts[a])
		normals[a] += n
		normals[b] += n
		normals[c] += n
	for i in normals.size():
		normals[i] = normals[i].normalized() if normals[i] != Vector3.ZERO else Vector3.UP
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colours
	arrays[Mesh.ARRAY_INDEX] = triangles
	var lod := ImporterMesh.new()
	lod.add_surface(Mesh.PRIMITIVE_TRIANGLES, arrays)
	lod.generate_lods(60, 25, [])
	return lod.get_mesh()
