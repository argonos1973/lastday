extends SceneTree
## --headless --script tools/debug/BakeCharacterFaces.gd
## Rebuild after replacing inicio.glb or changing the profile parameters.
const Faces = preload("res://scripts/CharacterFaces.gd")
# Jaw width, chin length, cheek, bridge, nose width, brow, lip projection.
const SHAPES := [
	[.003, .001, .004, .003, -.002, .003, .002],
	[-.010, .013, .005, .012, -.003, .005, .002],
	[.014, -.006, .002, -.006, .005, .007, -.001],
	[-.008, -.007, .007, -.004, .003, -.002, .005],
	[.016, .009, -.002, .009, .004, .008, .002],
	[.006, -.003, .007, -.009, .008, .004, .009]
]
const IRIS := [
	Color(.56,.59,.56), Color(.74,.48,.30), Color(.52,.61,.52),
	Color(.74,.69,.36), Color(.62,.54,.42), Color(.57,.4,.29)
]

var bone_transforms: Array[Transform3D]

func _initialize() -> void:
	var model := (load("res://assets/animations/inicio.glb") as PackedScene).instantiate()
	var body := model.find_child("Body", true, false) as MeshInstance3D
	var eyes := model.find_child("Eyes", true, false) as MeshInstance3D
	var data := Faces.Bank.new()
	assert(body.transform == Transform3D.IDENTITY and eyes.transform == Transform3D.IDENTITY)
	assert(eyes.skin.get_bind_count() == body.skin.get_bind_count())
	for i in body.skin.get_bind_count():
		assert(eyes.skin.get_bind_name(i) == body.skin.get_bind_name(i))
	data.skin = body.skin.duplicate()
	var skel := body.get_node(body.skeleton) as Skeleton3D
	for i in body.skin.get_bind_count():
		var bone := skel.find_bone(body.skin.get_bind_name(i))
		bone_transforms.append(skel.get_bone_global_rest(bone)*body.skin.get_bind_pose(i))
	var base := body.mesh.surface_get_arrays(0)
	var mat := body.mesh.surface_get_material(0)
	var head_indices := PackedInt32Array()
	var rest := PackedInt32Array()
	var arms := PackedInt32Array()
	var hands := PackedInt32Array()
	var points: PackedVector3Array = base[Mesh.ARRAY_VERTEX]
	var tris: PackedInt32Array = base[Mesh.ARRAY_INDEX]
	for i in range(0, tris.size(), 3):
		var mid := (points[tris[i]] + points[tris[i+1]] + points[tris[i+2]])/3.0
		var dst := head_indices if mid.y >= 3.0 and absf(mid.x) < 0.4 else rest
		dst.append(tris[i])
		dst.append(tris[i+1])
		dst.append(tris[i+2])
		if absf(mid.x) > .59:
			var limb := hands if absf(mid.x) > 1.455 else arms
			limb.append(tris[i])
			limb.append(tris[i+1])
			limb.append(tris[i+2])
	assert(not rest.is_empty() and not head_indices.is_empty())
	data.body_without_head = mesh(subset(base, rest), mat)
	data.forearms = mesh(subset(base, arms), mat)
	data.hands = mesh(subset(base, hands), mat)
	# Use the in-game clothing rig so its cloth atlas and skin match the limbs.
	var dressed := (load(GameConst.PLAYER_MODEL) as PackedScene).instantiate()
	var shirt := dressed.find_child("Tops", true, false) as MeshInstance3D
	data.shirt = mesh(shade_shirt(shirt.mesh.surface_get_arrays(0)), shirt.mesh.surface_get_material(0))
	dressed.free()
	for i in Faces.PRESETS.size():
		var a := sculpt(base, i)
		data.bodies.append(mesh(a, mat))
		data.heads.append(mesh(subset(a, head_indices), mat))
		data.eyes.append(mesh(shade_eyes(eyes.mesh.surface_get_arrays(0), i), eyes.mesh.surface_get_material(0)))
	model.free()
	var err := ResourceSaver.save(data, Faces.PATH, ResourceSaver.FLAG_COMPRESS)
	print("FACE_BANK profiles=", data.heads.size(), " triangles=", head_indices.size()/3, " save=", error_string(err))
	quit(err)

func mesh(a: Array, mat: Material) -> ArrayMesh:
	var lod := ImporterMesh.new()
	lod.add_surface(Mesh.PRIMITIVE_TRIANGLES, a, [], {}, mat)
	lod.generate_lods(60,25,bone_transforms)
	# Keep the original buffers and seams at close range. Limit decimation
	# of small animated surfaces (fingers, irises) even at the last LOD.
	var levels := {}
	var minimum := maxi(48, a[Mesh.ARRAY_INDEX].size()/96)
	for i in lod.get_surface_lod_count(0):
		var indices := lod.get_surface_lod_indices(0,i)
		if indices.size() < minimum*3:
			break
		levels[lod.get_surface_lod_size(0,i)] = indices
	var result := ArrayMesh.new()
	result.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a, [], levels)
	result.surface_set_material(0,mat)
	return result

# Compact both halves, keeping the source UV seams, tangent sign, weights and normals.
func subset(a: Array, triangles: PackedInt32Array) -> Array:
	var dest := a.duplicate()
	var vertices := PackedInt32Array()
	var lookup := {}
	var idx := PackedInt32Array()
	for old in triangles:
		if not lookup.has(old):
			lookup[old] = vertices.size()
			vertices.append(old)
		idx.append(lookup[old])
	for channel in Mesh.ARRAY_INDEX:
		if a[channel] == null: continue
		var stride: int = a[channel].size() / a[Mesh.ARRAY_VERTEX].size()
		var packed = a[channel].duplicate()
		packed.resize(vertices.size()*stride)
		for j in vertices.size():
			for k in stride:
				packed[j*stride+k] = a[channel][vertices[j]*stride+k]
		dest[channel] = packed
	dest[Mesh.ARRAY_INDEX] = idx
	return dest

func bell(x: float, y: float) -> float:
	return exp(-x*x-y*y)

# Occlusion in the folds of the loose jersey. The material still owns its
# inventory colour. These weights also work on the original camouflage variant.
func shade_shirt(a: Array) -> Array:
	var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var colors := PackedColorArray()
	for p in points:
		var x := absf(p.x)
		var y := p.y
		var side := smoothstep(.18,.365,x) * (1.-smoothstep(.39,.55,x))
		var underarm := bell((x-.407)/.13, (y-2.807)/.17)
		var collar := bell(x/.22,(y-3.092)/.155)
		var seam := bell((x-.65)/.041, (y-2.973)/.191)
		var drape := sin(y*39.0 + p.x*5.0 + sin(p.z*11.0) + p.x*p.x*21.0)
		var folds := (.5+.5*drape)*bell((x-.22)/.16,(y-2.23)/.33)
		var shade := .79-.065*side-.17*underarm-.11*collar-.08*seam-.113*folds
		colors.append(Color(shade,shade,shade))
	a[Mesh.ARRAY_COLOR] = colors
	return a

# Remy bind units. Fade to zero at the eyelid seam, hairline, ears and neck.
func warp(p: Vector3, s: Array) -> Vector3:
	var x := p.x - .010
	var u := absf(x)
	var y := p.y
	var front := smoothstep(.01,.159,p.z)
	var mask := smoothstep(3.185,3.250,y) * (1.-smoothstep(3.56,3.634,y))
	var lid := 1. - smoothstep(.018,.038,absf(y-3.495))
	lid *= smoothstep(.014,.028,u) * (1.-smoothstep(.102,.132,u))
	var jaw := bell((u-.125)/.089, (y-3.321)/.096) * smoothstep(.005,.096,p.z)
	var chin := bell(u/.111,(y-3.276)/.062)*front
	var cheek := bell((u-.107)/.069,(y-3.426)/.068)*front
	var nose := bell(u/.043,(y-3.419)/.066)*smoothstep(.217,.268,p.z)
	var brow := bell((u-.062)/.067,(y-3.548)/.033)*front
	var mouth := bell(u/.074,(y-3.344)/.040)*front
	var dx: float = s[0]*jaw + s[2]*cheek*.63 + s[4]*nose*1.25*smoothstep(.0,.027,u)
	var dz: float = s[2]*cheek + s[3]*nose + s[5]*brow + s[6]*mouth + s[1]*chin*.45
	return p + Vector3(signf(x)*dx, -s[1]*chin, dz)*mask*(1.-lid)

func complexion(p: Vector3) -> Color:
	var u := absf(p.x-.010)
	var y := p.y
	var f := smoothstep(.088,.197,p.z)
	var socket := bell((u-.063)/.048,(y-3.497)/.034)
	var under_eye := bell((u-.065)/.043,(y-3.465)/.018)
	var fold := bell((u-.043+(y-3.38)*.45)/.012,(y-3.366)/.038)
	var under_lip := bell(u/.039,(y-3.317)/.012)
	var stubble := bell(u/.149,(y-3.279)/.067) * (1.-smoothstep(3.316,3.34,y))
	var cheek := bell((u-.098)/.049,(y-3.421)/.053)
	var shade := 1. - f*(.22*socket+.065*under_eye+.095*fold+.18*under_lip+.1*stubble)
	shade -= .18*bell(u/.138,(y-3.228)/.044)*smoothstep(.035,.145,p.z)
	var tint := Color(.845-.04*stubble, .92-.055*cheek, .96-.045*cheek)
	var c := Color.WHITE.lerp(tint, smoothstep(3.04,3.31,y))*shade
	return Color(c.r,c.g,c.b)

func sculpt(base: Array, idx: int) -> Array:
	var a := base.duplicate()
	var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var normals: PackedVector3Array = a[Mesh.ARRAY_NORMAL]
	var tangents: PackedFloat32Array = a[Mesh.ARRAY_TANGENT]
	var colors := PackedColorArray()
	colors.resize(points.size())
	colors.fill(Color.WHITE)
	for j in points.size():
		var p := points[j]
		if p.y < 3.0 or absf(p.x) >= .31: continue
		colors[j] = complexion(p)
		if p.y < 3.185 or p.y > 3.64 or p.z < .005: continue
		var shape: Array = SHAPES[idx]
		points[j] = warp(p,shape)
		# Transport the normal map basis through the deformation.
		var t := Vector3(tangents[4*j], tangents[4*j+1], tangents[4*j+2])*.0003
		var b := normals[j].cross(t)
		var wt := (warp(p+t,shape)-warp(p-t,shape)).normalized()
		var wb := warp(p+b,shape)-warp(p-b,shape)
		normals[j] = wt.cross(wb).normalized()
		for k in 3: tangents[4*j+k] = wt[k]
	a[Mesh.ARRAY_VERTEX] = points
	a[Mesh.ARRAY_NORMAL] = normals
	a[Mesh.ARRAY_TANGENT] = tangents
	a[Mesh.ARRAY_COLOR] = colors
	return a

func shade_eyes(a: Array, idx: int) -> Array:
	var points: PackedVector3Array = a[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = a[Mesh.ARRAY_TEX_UV]
	var colors := PackedColorArray()
	for i in points.size():
		var p := points[i]
		var side := absf(absf(p.x-.010)-.061)
		var lid := 1.-.34*smoothstep(3.489,3.508,p.y)-.23*smoothstep(.012,.036,side)
		if uv[i].y < .2: uv[i].y -= .0075
		var r := Vector2(uv[i].x-.55, fposmod(uv[i].y,.1)-.05).length()
		var c := Color(.77,.74,.72).lerp(IRIS[idx], 1.-smoothstep(.016,.026,r))*lid
		colors.append(Color(c.r,c.g,c.b))
	a[Mesh.ARRAY_TEX_UV] = uv
	a[Mesh.ARRAY_COLOR] = colors
	return a
