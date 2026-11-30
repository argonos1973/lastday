extends Node3D
# Rolling swell along the waterline: the baked morph strip is instanced every
# few meters of shore and each copy crossfades two neighbouring shape keys, so
# the crest pattern travels without paying for 500 authored keys per patch.
# Client-only — the server never builds it (created from EastCoast.create).

const Coast = preload("res://scripts/EastCoast.gd")
const STRIP: PackedScene = preload("res://assets/models/environment/east_coast/shore_waves.glb")
const KEYS := 16
const SPACING := 9.0
const RATE := 0.55   # keys per second — matches the authored swell tempo
const RANGE_END := 135.0

var _mesh: ArrayMesh = null
var _material: Material = null
var _strips: Array = []
var _acc := 0.0

func _ready() -> void:
	var holder: Node3D = STRIP.instantiate()
	_mesh = holder.find_children("*","MeshInstance3D",true,false)[0].mesh
	# Translucent foam-white: the water shader paints the rounded patch
	# silhouette as a saturated cyan disc; whitecap bumps under the wash band
	# read as churning surf instead.
	var foam := StandardMaterial3D.new()
	foam.albedo_color = Color(0.78, 0.80, 0.76, 0.5)
	foam.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	foam.roughness = 0.85
	foam.specular_mode = BaseMaterial3D.SPECULAR_SCHLICK_GGX
	foam.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
	_material = foam
	holder.free()
	var z := -460.0
	var idx := 0
	while z <= 870.0:
		var mi := MeshInstance3D.new()
		mi.mesh = _mesh
		mi.material_override = _material
		mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mi.visibility_range_end = RANGE_END
		# Stretched along the shore and sunk: the smeared chop reads as
		# elongated swells parallel to the beach instead of separate mounds.
		mi.scale = Vector3(1.15, 0.5, 2.8)
		mi.position = Vector3(509.0 + Coast.shore_shift(z), Coast.WATER_Y - 0.16, z)
		add_child(mi)
		_strips.append({"mi": mi, "phase": fposmod(idx*4.7, KEYS), "prev_k": -1, "prev_h": -1})
		z += SPACING
		idx += 1
	_build_wash_band(498.6, 505.6)
	_build_wash_band(507.5, 511.5, 0.35)

# Surf wash: one long ribbon conformed to the wet berm (inner verts follow
# the analytic berm height, outer verts sit on the surface) carrying a foam
# shader whose pattern crawls shoreward.
func _build_wash_band(inner_u: float, outer_u: float, strength := 0.8) -> void:
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var z := -460.0
	var seg := 0
	while z <= 870.0:
		var shift: float = Coast.shore_shift(z)
		var xi := inner_u + shift   # wet sand just above the waterline
		var xo := outer_u + shift   # out over the water
		var gi: float = Coast.EastCoastDepth.ground_height(Vector3(xi,0,z))
		verts.append(Vector3(xi, maxf(Coast.WATER_Y+.02, gi+.05), z))
		uvs.append(Vector2(0, z))
		verts.append(Vector3(xo, Coast.WATER_Y+.015, z))
		uvs.append(Vector2(1, z))
		if seg > 0:
			var a := seg*2
			indices.append_array([a-2, a-1, a, a-1, a+1, a])
		seg += 1
		z += 5.0
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var band := ArrayMesh.new()
	band.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var mi := MeshInstance3D.new()
	mi.mesh = band
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/shore_wash.gdshader")
	var sea: Material = MaterialFactory.make_river_water_material()
	if sea is ShaderMaterial:
		mat.set_shader_parameter("foam_texture", sea.get_shader_parameter("foam_texture"))
	mat.set_shader_parameter("wash_strength", strength)
	mi.material_override = mat
	add_child(mi)

func _process(delta: float) -> void:
	# Blend-shape values are per MeshInstance3D, so each strip gets its own
	# phase: staggered starts read as waves arriving in succession.
	_acc += delta
	if _acc < 0.08:
		return
	var dt := _acc
	_acc = 0.0
	for s in _strips:
		s.phase = fposmod(s.phase + dt*RATE, KEYS)
		var k := int(s.phase)
		var hi: int = (k+1) % KEYS
		var frac: float = s.phase - k
		var mi: MeshInstance3D = s.mi
		if s.prev_k >= 0 and s.prev_k != k and s.prev_k != hi:
			mi.set_blend_shape_value(s.prev_k, 0.0)
		if s.prev_h >= 0 and s.prev_h != k and s.prev_h != hi:
			mi.set_blend_shape_value(s.prev_h, 0.0)
		mi.set_blend_shape_value(k, 1.0-frac)
		mi.set_blend_shape_value(hi, frac)
		s.prev_k = k
		s.prev_h = hi
