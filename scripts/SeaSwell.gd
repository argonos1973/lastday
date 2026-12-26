extends RefCounted
## Broad crests resolved by the 8 m coastal grid. Shader and hull share the
## wave vectors (radians/metre), frequencies (radians/second) and amplitudes.
const WAVE_A := Vector4(.166, .07, 1.03, .38)
const WAVE_B := Vector4(.064, -.18, .83, .17)
## Playable salt water in world X/Z metres. The coast, the boats, this sampler
## and water.gdshader fade the swell to the flat horizon skirt along its edges.
## Literal survey read by Blender and the map generator. Keep the original
## South Valley limit separate from the new coast beyond the farms.
const BOUNDS := Rect2(500, -2432, 5740, 8000)
const Wind = preload("res://scripts/SeaWind.gd")

## Samples the triangles actually displaced by water.gdshader. Evaluating
## the sine at the boat alone misses interpolation across the 8 m sea grid.
class SurfaceSampler extends RefCounted:
	# One bin for 4x4 open-water quads. The mesh still resolves 8 m crests;
	# a separate Dictionary and allocation per quad costs more than the sea.
	const CELL_SIZE := 32.0
	# The shader pins the swell along the river seam; so does the hull sampler.
	const Mouth = preload("res://scripts/RiverMouth.gd")
	var points := PackedVector3Array()
	var strengths := PackedFloat32Array()
	var indices := PackedInt32Array()
	var cells: Dictionary = {}
	var wave_scale := 1.0

	func _init(mesh: Mesh, placement: Transform3D) -> void:
		var arrays := mesh.surface_get_arrays(0)
		points = arrays[Mesh.ARRAY_VERTEX].duplicate()
		indices = arrays[Mesh.ARRAY_INDEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		strengths.resize(points.size())
		for i in points.size():
			points[i] = placement * points[i]
			var p := points[i]
			# Same shore-depth and horizon-edge fades as water.gdshader.
			var edge := minf(minf(p.x-BOUNDS.position.x,BOUNDS.end.x-p.x),
				minf(p.z-BOUNDS.position.y,BOUNDS.end.y-p.z))
			var seam := Vector2(absf(p.x-Mouth.WAVE_SEAM.x),absf(p.z-Mouth.WAVE_SEAM.y))
			strengths[i] = smoothstep(.02,.85,1.0-uv[i].distance_to(Vector2(.5,.5))*2.0) \
				* smoothstep(0,24,edge) * smoothstep(.05,4.0,maxf(seam.x,seam.y-Mouth.WAVE_SEAM.z))
		for offset in range(0,indices.size(),3):
			var a := points[indices[offset]]
			var b := points[indices[offset+1]]
			var c := points[indices[offset+2]]
			var lo := Vector2(minf(a.x,minf(b.x,c.x)),minf(a.z,minf(b.z,c.z)))
			var hi := Vector2(maxf(a.x,maxf(b.x,c.x)),maxf(a.z,maxf(b.z,c.z)))
			for x in range(floori(lo.x/CELL_SIZE),floori(hi.x/CELL_SIZE)+1):
				for z in range(floori(lo.y/CELL_SIZE),floori(hi.y/CELL_SIZE)+1):
					var key := Vector2i(x,z)
					if not cells.has(key):
						cells[key] = PackedInt32Array()
					cells[key].append(offset)

	func height_at(position: Vector3, t: float) -> float:
		var key := Vector2i(floori(position.x/CELL_SIZE),floori(position.z/CELL_SIZE))
		var p := Vector2(position.x,position.z)
		for offset: int in cells.get(key,PackedInt32Array()):
			var ia := indices[offset]
			var ib := indices[offset+1]
			var ic := indices[offset+2]
			var a := Vector2(points[ia].x,points[ia].z)
			var b := Vector2(points[ib].x,points[ib].z)
			var c := Vector2(points[ic].x,points[ic].z)
			var area := (b-a).cross(c-a)
			if absf(area)<.000001:
				continue
			var wa := (b-p).cross(c-p)/area
			var wb := (c-p).cross(a-p)/area
			var wc := 1.0-wa-wb
			if minf(wa,minf(wb,wc)) >= -.00001:
				return _vertex_height(ia,t)*wa + _vertex_height(ib,t)*wb + _vertex_height(ic,t)*wc
		return NAN

	func _vertex_height(i: int, t: float) -> float:
		var p := points[i]
		return p.y + (sin(p.x*WAVE_A.x+p.z*WAVE_A.y+t*WAVE_A.z)*WAVE_A.w \
			+ sin(p.x*WAVE_B.x+p.z*WAVE_B.y+t*WAVE_B.z)*WAVE_B.w)*strengths[i]*wave_scale

static func seconds() -> float:
	return Time.get_ticks_msec() * .001

static func wind_scale(world, t: float) -> float:
	return lerpf(.55, 1.7, Wind.sea_state(world, t)) if world != null else 1.0

## Long swell keeps its phase as the weather veers; wind controls its height
## and the shader's shorter chop. Return the exact scale used by the sampler.
static func configure(mat: ShaderMaterial, world = null) -> float:
	var t := seconds()
	var scale := wind_scale(world, t)
	var air := Wind.velocity(world, t).normalized()
	mat.set_shader_parameter("sea_wave_a", Vector4(WAVE_A.x, WAVE_A.y, WAVE_A.z, WAVE_A.w * scale))
	mat.set_shader_parameter("sea_wave_b", Vector4(WAVE_B.x, WAVE_B.y, WAVE_B.z, WAVE_B.w * scale))
	mat.set_shader_parameter("sea_seconds", t)
	mat.set_shader_parameter("sea_state", Wind.sea_state(world, t))
	mat.set_shader_parameter("sea_wind", Vector2(air.x, air.z))
	mat.set_shader_parameter("sea_bounds", Vector4(BOUNDS.position.x, BOUNDS.position.y, BOUNDS.end.x, BOUNDS.end.y))
	return scale

static func height(pos: Vector3, t: float, strength: float, scale := 1.0) -> float:
	var a := pos.x * WAVE_A.x + pos.z * WAVE_A.y + t * WAVE_A.z
	var b := pos.x * WAVE_B.x + pos.z * WAVE_B.y + t * WAVE_B.z
	return (sin(a)*WAVE_A.w + sin(b)*WAVE_B.w)*strength*scale

static func pose(pos: Vector3, yaw_basis: Basis, t: float, strength: float, scale := 1.0) -> Transform3D:
	var a := pos.x * WAVE_A.x + pos.z * WAVE_A.y + t * WAVE_A.z
	var b := pos.x * WAVE_B.x + pos.z * WAVE_B.y + t * WAVE_B.z
	var da := cos(a) * WAVE_A.w * strength * scale
	var db := cos(b) * WAVE_B.w * strength * scale
	var up := Vector3(-WAVE_A.x * da - WAVE_B.x * db, 1, -WAVE_A.y * da - WAVE_B.y * db)
	var local_up := yaw_basis.inverse() * up.normalized()
	return Transform3D(Basis(Quaternion(Vector3.UP, local_up)),
		Vector3.UP * (sin(a) * WAVE_A.w + sin(b) * WAVE_B.w) * strength * scale)
