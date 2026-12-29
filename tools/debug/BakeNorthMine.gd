extends RefCounted
## The rock above the entrance, arched drives, level turnouts and blind
## working faces share one surface. Only the outside of the spur is exposed.
const Pass = preload("res://scripts/NorthPass.gd")
const Net = preload("res://tools/debug/RockSurfaceNet.gd")
const SAMPLES := 2
# Leave solid cells beyond both end walls. The surface net cannot close
# the west side of face 02 if the last sign change is in column zero.
const BASE := Vector3(-158,-61.25,-306)
const SIZE := Vector3i(477,181,625)
# Rect2 excludes its far edge. Sample air all the way through the last
# slice (z=6), or the solid default closes the yard in front of the portal.
const SPUR := Rect2(-54,-59,108,66)

static func bake(terrain, surface: Resource) -> void:
	var noise := FastNoiseLite.new()
	noise.seed = GameConst.WORLD_SEED+605
	noise.frequency = 1.0
	noise.fractal_octaves = 3
	var field := PackedFloat32Array()
	field.resize(SIZE.x*SIZE.y*SIZE.z)
	field.fill(1.0)
	var paint := PackedColorArray()
	for k in SIZE.z:
		for i in SIZE.x:
			var p := Vector2(BASE.x,BASE.z)+Vector2(i,k)/SAMPLES
			var section := Pass.section(Vector2(p.x,minf(0,p.y)))
			var index := i+k*SIZE.y*SIZE.x
			if SPUR.has_point(p):
				var edge := Vector2(absf(p.x)-36,absf(p.y+28)-16)
				var rock := 12.0-edge.max(Vector2.ZERO).length()-minf(0,maxf(edge.x,edge.y))
				var jamb := 1.0-smoothstep(3.5,10,absf(p.x-Pass.PORTAL))
				rock += (.46+noise.get_noise_2dv(p*.073)*3.5+noise.get_noise_2dv(p*.41)*.92)*(1.-jamb)
				var summit := 9.2+rock*.45+noise.get_noise_2dv(p*.068)*5
				for j in range(int((-1.25-BASE.y)*SAMPLES),SIZE.y):
					var h := BASE.y+float(j)/SAMPLES
					var crease := noise.get_noise_3d(p.x*.41,h*.76,p.y*.43)
					var scarp := rock-maxf(0,h-2)*(.36-.31*jamb)-pow(maxf(0,h-5),1.35)*.25+crease*.6
					field[index+j*SIZE.x] = minf(summit-h,scarp)
			if section.x < -1.5:
				continue
			var seam := noise.get_noise_2dv(p*.37)
			var bed := section.y-BASE.y
			for j in range(floori((bed-.8)*SAMPLES),ceili((bed+section.z+1.0)*SAMPLES)):
				var h := float(j)/SAMPLES-bed
				var split := noise.get_noise_3d(p.x*.51,h*.69,p.y*.53)
				var ripple := noise.get_noise_3d(p.x*1.19,h*1.92,p.y*1.27)
				var arch := section.x-.48*pow(maxf(0,h-section.z*.57),1.52)
				var wall := arch+.24*seam+.48*split+.18*ripple
				var roof := section.z-h+.48*split+.31*seam
				var tunnel := minf(h,minf(wall,roof))
				var idx := index+j*SIZE.x
				field[idx] = minf(field[idx],-tunnel)
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	Net.extract(field,SIZE,BASE,SAMPLES,vertices,indices)
	field.clear()
	# The survey owns the flat threshold. Surface-net vertices lie half a
	# cell off its edge; pin the last floor row to it before trimming.
	var seam := Pass.CUT.end.y-Pass.MINE.z
	for i in vertices.size():
		var v := vertices[i]
		if is_zero_approx(v.y) and v.z>seam and v.z<seam+1.0/SAMPLES:
			v.z = seam
			vertices[i] = v
	var faces := PackedVector3Array()
	var used := 0
	for i in range(0,indices.size(),3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		if minf(a.z,minf(b.z,c.z))>=seam and is_zero_approx(a.y) and is_zero_approx(b.y) and is_zero_approx(c.y):
			continue
		# Omit the sampling box around the outside of the spur. Where it
		# ends, the decline is already entirely below the quarry bench.
		if a.y >= -2 and (absf(a.x)>52 or a.z < -57 or (a.y < -.7 and absf(a.x-Pass.PORTAL)>4)):
			continue
		var n := (c-a).cross(b-a)
		if n.length_squared() < 1e-11:
			continue
		for j in 3:
			var idx := indices[i+j]
			indices[used] = idx
			used += 1
			faces.append(vertices[idx])
	indices.resize(used)
	var normals := Net.normals_for(vertices,indices)
	for i in vertices.size():
		var v := vertices[i]
		var section := Pass.section(Vector2(v.x,v.z))
		var h := v.y-section.y
		var interior := smoothstep(0,9,-v.z)*(1.0-smoothstep(section.z+.9,section.z+2,h))
		var gravel := float(h<.35 and section.x>-.35 and normals[i].y>.6)
		paint.append(Color(interior,smoothstep(-.25,1.2,h) if not gravel else .79,gravel,1))
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	terrain.mine_collision = shape
	var tiles := Net.tiles(vertices,indices,normals,paint,18.0)
	surface.set_meta("mine",tiles)
	print("MINE triangles=",faces.size()/3," vertices=",vertices.size()," tiles=",tiles.size())
