extends RefCounted
## One hollow rock spur, on top of the surveyed quarry floor. Both doors,
## the return drift and the crosscut are cut out of this same solid.
const Pass = preload("res://scripts/NorthPass.gd")
const Net = preload("res://tools/debug/RockSurfaceNet.gd")
const SAMPLES := 2
const BASE := Vector3(-58,-1,-62)
const SIZE := Vector3i(233,57,137)

static func bake(terrain, surface: Resource) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = GameConst.WORLD_SEED+605
	noise.frequency = 1.0
	noise.fractal_octaves = 3
	var field := PackedFloat32Array()
	field.resize(SIZE.x*SIZE.y*SIZE.z)
	var paint := PackedColorArray()
	for k in SIZE.z:
		for i in SIZE.x:
			var p := Vector2(BASE.x,BASE.z)+Vector2(i,k)/SAMPLES
			var edge := Vector2(absf(p.x)-37,absf(p.y+29)-17)
			var rock := 12.0-edge.max(Vector2.ZERO).length()-minf(0,maxf(edge.x,edge.y))
			rock += noise.get_noise_2dv(p*.071)*4.4+noise.get_noise_2dv(p*.39)*.7
			var depth := Pass.gallery_distance(Vector2(p.x,minf(0,p.y)))
			var hall := maxf(0,1.0-Vector2(p.x,p.y+Pass.DEEP).length()/12)
			var arch := 2.74+hall*2.7+.18*noise.get_noise_2dv(p*.37)-depth
			var summit := 9.0+rock*.53+noise.get_noise_2dv(p*.068)*5
			for j in SIZE.y:
				var h := BASE.y+float(j)/SAMPLES
				var crease := noise.get_noise_3d(p.x*.43,h*.86,p.y*.43)
				var scarp := rock-maxf(0,h-2)*.36-pow(maxf(0,h-5),1.35)*.25+crease*.52
				var tunnel := minf(arch-maxf(0,h-2.45)*.55,4.1+hall*1.6-h)+crease*.26
				field[i+(j+k*SIZE.y)*SIZE.x] = minf(minf(summit-h,scarp),-tunnel)
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	Net.extract(field,SIZE,BASE,SAMPLES,vertices,indices)
	var faces := PackedVector3Array()
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	for i in range(0,indices.size(),3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		var n := (c-a).cross(b-a)
		if n.length_squared() < 1e-11:
			continue
		for j in 3:
			var idx := indices[i+j]
			faces.append(vertices[idx])
			normals[idx] += n
	for i in vertices.size():
		normals[i] = normals[i].normalized()
		var v := vertices[i]
		var interior := smoothstep(0,8,-v.z)*(1.0-smoothstep(4,7,v.y))
		paint.append(Color(interior,smoothstep(0,2,v.y),0,1))
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	terrain.mine_collision = shape
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = paint
	arrays[Mesh.ARRAY_INDEX] = indices
	var lod := ImporterMesh.new()
	lod.add_surface(Mesh.PRIMITIVE_TRIANGLES,arrays)
	lod.generate_lods(60,25,[])
	surface.set_meta("mine",lod.get_mesh())
	print("MINE triangles=",faces.size()/3," vertices=",vertices.size())
