extends Node3D
# Surf along the mainland beach, client-only (created from EastCoast.create):
#  - swell patches: the baked morph plane (shore_waves.glb) instanced over the
#    breaker zone, each copy crossfading two neighbouring shape keys so the
#    chop evolves without paying for the 500 authored keys;
#  - wash ribbon: a strip conformed to the real bed whose shader rolls foam
#    fronts in and runs a film of water up the sand (shore_wash.gdshader).

const Coast = preload("res://scripts/EastCoast.gd")
const STRIP: PackedScene = preload("res://assets/models/environment/east_coast/shore_waves.glb")
const FOAM_DETAIL: Texture2D = preload("res://shaders/water_foam.tres")
const KEYS := 16
const SPACING := 8.0
const RATE := 0.55   # keys per second — matches the authored swell tempo
const RANGE_END := 100.0
const Z_MIN := Coast.BOUNDS.position.y + 30.0
const Z_MAX := Coast.BOUNDS.end.y - 5.0
const PIER_Z := 690.0
# Wash ribbon columns: signed metres from the waterline (negative = sand).
const WASH_COLUMNS := [-2.4, -2.0, -1.6, -1.2, -.8, -.45, -.15, .15, .5, 1.0, 1.8, 3.0, 4.8, 7.5, 11.0]
const WASH_ROW_STEP := 3.0
const WASH_CHUNK_ROWS := 40

var _mesh: ArrayMesh = null
var _strips: Array = []
var _acc := 0.0
var _wash_built := false
var _water_materials: Array[ShaderMaterial] = []

# The harbour keeps its quay: no beach surf where the pier pins the shoreline.
static func beach_mask(z: float) -> float:
	# The surf wraps around the river mouth's banks instead of crossing the channel.
	var mouth := Coast.Mouth.half_width_at(Coast.shore_x(z))
	return smoothstep(20.0, 48.0, absf(z - PIER_Z)) * smoothstep(mouth, mouth + 8.0, absf(z - Coast.Mouth.Z))

func _ready() -> void:
	process_priority = 110
	var holder: Node3D = STRIP.instantiate()
	_mesh = holder.find_children("*","MeshInstance3D",true,false)[0].mesh
	holder.free()
	var foam_tex = _foam_texture()
	var swell := ShaderMaterial.new()
	swell.shader = load("res://shaders/shore_swell.gdshader")
	swell.set_shader_parameter("foam_texture", foam_tex)
	swell.set_shader_parameter("foam_detail_texture", FOAM_DETAIL)
	swell.render_priority = 1
	_water_materials.append(swell)
	var z := Z_MIN
	var idx := 0
	while z <= Z_MAX:
		if beach_mask(z) > 0.5:
			var row := idx % 2
			_add_breaker(swell, Vector3(Coast.shore_x(z) + (4.6 if row == 0 else 8.4), Coast.WATER_Y + 0.01, z), PI*row, idx)
		z += SPACING
		idx += 1
	_build_wash.call_deferred(swell)

func _add_breaker(mat: Material, pos: Vector3, yaw: float, idx: int) -> void:
	var mi := MeshInstance3D.new()
	mi.mesh = _mesh
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end = RANGE_END
	mi.visibility_range_end_margin = 12.0
	mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
	mi.scale = Vector3(1.5, .85, 2.3)
	mi.rotation.y = yaw
	mi.position = pos
	add_child(mi)
	_strips.append({"mi":mi,"phase":fposmod(idx*4.7,KEYS),"prev_k":-1,"prev_h":-1})

func _foam_texture():
	var sea: Material = MaterialFactory.make_river_water_material()
	return sea.get_shader_parameter("foam_texture") if sea is ShaderMaterial else null

func _bed_y(world, x: float, z: float) -> float:
	# The baked collision mesh is the visible sand; the analytic profile only
	# covers worlds (tests) that never loaded it.
	if world != null and world.has_method("east_ground_hit"):
		var hit: Dictionary = world.east_ground_hit(Vector3(x, 0, z))
		# Surf runs up the beach under a pier, never over its boards.
		if not hit.is_empty() and not hit.collider.is_in_group("pier_walkway"):
			return hit.position.y
	return Coast.EastCoastDepth.ground_height(Vector3(x, 0, z))

func _build_wash(swell: Material) -> void:
	# Bed colliders answer rays only after their first physics step.
	for i in 3:
		if not is_inside_tree():
			return
		await get_tree().physics_frame
	if not is_inside_tree() or _wash_built:
		return
	_wash_built = true
	var world = get_parent()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/shore_wash.gdshader")
	mat.set_shader_parameter("foam_texture", _foam_texture())
	mat.set_shader_parameter("foam_detail_texture", FOAM_DETAIL)
	mat.render_priority = 2
	_water_materials.append(mat)
	var z := Z_MIN
	while z < Z_MAX:
		var points := PackedVector3Array()
		var directions := PackedVector3Array()
		var z0 := z
		while points.size() <= WASH_CHUNK_ROWS and z <= Z_MAX:
			points.append(Vector3(Coast.shore_x(z),0,z))
			directions.append(Vector3.RIGHT)
			if points.size() <= WASH_CHUNK_ROWS:
				z += WASH_ROW_STEP
		_wash_chunk(world,mat,"ShoreWash_%d"%int(z0),points,directions,false)
	for id in Coast.ISLANDS.size():
		var center: Vector3 = Coast.ISLANDS[id]
		var points := PackedVector3Array()
		var directions := PackedVector3Array()
		var last_breaker := Vector3.INF
		for i in 161:
			var dir := Vector3.RIGHT.rotated(Vector3.UP,-TAU*(i%160)/160.0)
			# Stop at the FIRST wet sample; a longer ray can reach the next island.
			var hi := 4.0
			var reach: float = Coast.ISLAND_REACH[id]+5.0
			while hi < reach and Coast.Landscape.height_at(center+dir*hi,Coast.LANDSCAPE_OFFSET)>Coast.WATER_Y:
				hi += 4.0
			var lo := hi-4
			for step in 8:
				var mid := (hi+lo)*.5
				if Coast.Landscape.height_at(center+dir*mid,Coast.LANDSCAPE_OFFSET)>Coast.WATER_Y:
					lo=mid
				else:
					hi=mid
			var p := center+dir*hi
			points.append(p)
			directions.append(dir)
			if i < 158 and last_breaker.distance_squared_to(p)>14*14:
				var crest := p+dir*6
				crest.y=Coast.WATER_Y+.01
				var tangent := p-points[maxi(0,points.size()-2)]
				_add_breaker(swell,crest,atan2(tangent.x,tangent.z) if tangent.length_squared()>.01 else atan2(-dir.z,dir.x),i)
				last_breaker=p
			if i>0 and i%20==0:
				_wash_chunk(world,mat,"IslandWash_%d_%d"%[id,i],points,directions,true)
				points=PackedVector3Array([p])
				directions=PackedVector3Array([dir])

func _wash_chunk(world, mat: Material, label_: String, points: PackedVector3Array, directions: PackedVector3Array, island: bool) -> void:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var waterline := PackedVector2Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var cols := WASH_COLUMNS.size()
	for r in points.size():
		var mask := 1.0 if island else beach_mask(points[r].z)
		for c in cols:
			var s: float = WASH_COLUMNS[c]
			var p := points[r]+directions[r]*s
			var bed := Coast.Landscape.height_at(p,Coast.LANDSCAPE_OFFSET) if island else _bed_y(world,p.x,p.z)
			p.y=maxf(bed+.035,Coast.WATER_Y+.02)
			verts.append(p)
			uvs.append(Vector2(s,p.z))
			# One phase anchor across each entire row, including shared chunk edges.
			waterline.append(Vector2(points[r].x, points[r].z))
			colors.append(Color(1,1,1,mask*(1.0-smoothstep(.65,.9,bed-Coast.WATER_Y))))
			normals.append(Vector3.UP)
			if r>0 and c<cols-1:
				var a := r*cols+c
				indices.append_array([a-cols,a-cols+1,a,a-cols+1,a+1,a])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=verts
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_TEX_UV]=uvs
	arrays[Mesh.ARRAY_TEX_UV2]=waterline
	arrays[Mesh.ARRAY_COLOR]=colors
	arrays[Mesh.ARRAY_INDEX]=indices
	var band:=ArrayMesh.new()
	band.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var mi:=MeshInstance3D.new()
	mi.name=label_
	mi.mesh=band
	mi.material_override=mat
	mi.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.visibility_range_end=260
	add_child(mi)

func _process(delta: float) -> void:
	var boats := get_tree().get_nodes_in_group("water_boats")
	for material in _water_materials:
		preload("res://scripts/BoatWaterMask.gd").apply(material, boats)
	# Blend-shape values are per MeshInstance3D, so each patch gets its own
	# phase; only the ones the camera can see are advanced.
	_acc += delta
	if _acc < 0.08:
		return
	var dt := _acc
	_acc = 0.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	for s in _strips:
		s.phase = fposmod(s.phase + dt*RATE, KEYS)
		var mi: MeshInstance3D = s.mi
		if cam != null and mi.global_position.distance_squared_to(cam.global_position)>pow(RANGE_END+30.0,2):
			continue
		var k := int(s.phase)
		var hi: int = (k+1) % KEYS
		var frac: float = s.phase - k
		if s.prev_k >= 0 and s.prev_k != k and s.prev_k != hi:
			mi.set_blend_shape_value(s.prev_k, 0.0)
		if s.prev_h >= 0 and s.prev_h != k and s.prev_h != hi:
			mi.set_blend_shape_value(s.prev_h, 0.0)
		mi.set_blend_shape_value(k, 1.0-frac)
		mi.set_blend_shape_value(hi, frac)
		s.prev_k = k
		s.prev_h = hi
