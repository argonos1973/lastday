extends Node3D
# Surf along the mainland beach, client-only (created from EastCoast.create):
#  - swell patches: the baked morph plane (shore_waves.glb) instanced over the
#    breaker zone, each copy crossfading two neighbouring shape keys so the
#    chop evolves without paying for the 500 authored keys;
#  - wash ribbon: a strip conformed to the real bed whose shader rolls foam
#    fronts in and runs a film of water up the sand (shore_wash.gdshader).

const Coast = preload("res://scripts/EastCoast.gd")
const STRIP: PackedScene = preload("res://assets/models/environment/east_coast/shore_waves.glb")
const KEYS := 16
const SPACING := 8.0
const RATE := 0.55   # keys per second — matches the authored swell tempo
const RANGE_END := 100.0
const Z_MIN := -470.0
const Z_MAX := 880.0
const PIER_Z := 690.0
# Wash ribbon columns: signed metres from the waterline (negative = sand).
const WASH_COLUMNS := [-2.4, -2.0, -1.6, -1.2, -.8, -.45, -.15, .15, .5, 1.0, 1.8, 3.0, 4.8, 7.5, 11.0]
const WASH_ROW_STEP := 3.0
const WASH_CHUNK_ROWS := 40

var _mesh: ArrayMesh = null
var _strips: Array = []
var _acc := 0.0
var _wash_built := false

# The harbour keeps its quay: no beach surf where the pier pins the shoreline.
static func beach_mask(z: float) -> float:
	return smoothstep(20.0, 48.0, absf(z - PIER_Z))

func _ready() -> void:
	var holder: Node3D = STRIP.instantiate()
	_mesh = holder.find_children("*","MeshInstance3D",true,false)[0].mesh
	holder.free()
	var foam_tex = _foam_texture()
	var swell := ShaderMaterial.new()
	swell.shader = load("res://shaders/shore_swell.gdshader")
	swell.set_shader_parameter("foam_texture", foam_tex)
	swell.render_priority = 1
	var z := Z_MIN
	var idx := 0
	while z <= Z_MAX:
		if beach_mask(z) > 0.5:
			var mi := MeshInstance3D.new()
			mi.mesh = _mesh
			mi.material_override = swell
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = RANGE_END
			mi.visibility_range_end_margin = 12.0
			mi.visibility_range_fade_mode = GeometryInstance3D.VISIBILITY_RANGE_FADE_SELF
			# Alternating offshore rows, stretched along the beach: together
			# with the edge fade the patches read as one band of breaking chop.
			var row := idx % 2
			mi.scale = Vector3(1.5, 0.85, 2.3)
			mi.rotation.y = 0.0 if row == 0 else PI
			mi.position = Vector3(Coast.shore_x(z) + (4.6 if row == 0 else 8.4), Coast.WATER_Y + 0.01, z)
			add_child(mi)
			_strips.append({"mi": mi, "phase": fposmod(idx*4.7, KEYS), "prev_k": -1, "prev_h": -1})
		z += SPACING
		idx += 1
	_build_wash.call_deferred()

func _foam_texture():
	var sea: Material = MaterialFactory.make_river_water_material()
	return sea.get_shader_parameter("foam_texture") if sea is ShaderMaterial else null

func _bed_y(world, x: float, z: float) -> float:
	# The baked collision mesh is the visible sand; the analytic profile only
	# covers worlds (tests) that never loaded it.
	if world != null and world.has_method("east_ground_hit"):
		var hit: Dictionary = world.east_ground_hit(Vector3(x, 0, z))
		if not hit.is_empty():
			return hit.position.y
	return Coast.EastCoastDepth.ground_height(Vector3(x, 0, z))

func _build_wash() -> void:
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
	mat.render_priority = 2
	var cols := WASH_COLUMNS.size()
	var z := Z_MIN
	while z < Z_MAX:
		var verts := PackedVector3Array()
		var uvs := PackedVector2Array()
		var colors := PackedColorArray()
		var normals := PackedVector3Array()
		var indices := PackedInt32Array()
		var rows := 0
		var z0 := z
		while rows <= WASH_CHUNK_ROWS and z <= Z_MAX:
			var shore: float = Coast.shore_x(z)
			var mask := beach_mask(z)
			for c in cols:
				var s: float = WASH_COLUMNS[c]
				var x := shore + s
				var bed := _bed_y(world, x, z)
				# Anything standing well above the swash zone is a structure.
				var m := mask if bed < Coast.WATER_Y + 0.9 else 0.0
				verts.append(Vector3(x, maxf(bed + 0.035, Coast.WATER_Y + 0.02), z))
				uvs.append(Vector2(s, z))
				colors.append(Color(1, 1, 1, m))
				normals.append(Vector3.UP)
			if rows > 0:
				var a := rows * cols
				for c in cols - 1:
					indices.append_array([a-cols+c, a-cols+c+1, a+c, a-cols+c+1, a+c+1, a+c])
			rows += 1
			if rows <= WASH_CHUNK_ROWS:
				z += WASH_ROW_STEP
		var arrays := []
		arrays.resize(Mesh.ARRAY_MAX)
		arrays[Mesh.ARRAY_VERTEX] = verts
		arrays[Mesh.ARRAY_NORMAL] = normals
		arrays[Mesh.ARRAY_TEX_UV] = uvs
		arrays[Mesh.ARRAY_COLOR] = colors
		arrays[Mesh.ARRAY_INDEX] = indices
		var band := ArrayMesh.new()
		band.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
		var mi := MeshInstance3D.new()
		mi.name = "ShoreWash_%d" % int(z0)
		mi.mesh = band
		mi.material_override = mat
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = 260.0
		add_child(mi)

func _process(delta: float) -> void:
	# Blend-shape values are per MeshInstance3D, so each patch gets its own
	# phase; only the ones the camera can see are advanced.
	_acc += delta
	if _acc < 0.08:
		return
	var dt := _acc
	_acc = 0.0
	var cam := get_viewport().get_camera_3d() if is_inside_tree() else null
	var cam_z := cam.global_position.z if cam != null else 0.0
	var near_shore := cam == null or cam.global_position.x > Coast.BOUNDS.position.x - RANGE_END - 40.0
	for s in _strips:
		s.phase = fposmod(s.phase + dt*RATE, KEYS)
		var mi: MeshInstance3D = s.mi
		if cam != null and (not near_shore or absf(mi.position.z - cam_z) > RANGE_END + 30.0):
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
