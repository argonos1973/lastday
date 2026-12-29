extends Node3D
## Positions are in the imported Airframe's metres, not chassis units.
const Lights = preload("res://scripts/MarineLights.gd")
const WARM := Color("#fff0cd")
# Right-hand lamp, material slot, bounds of the actual reflector(s).
const FIT := {
	"humvee": [Vector3(.737,1.49,-3.022),2,AABB(Vector3(.59,1.35,-3.04),Vector3(.30,.28,.07))],
	"jeep": [Vector3(.507,1.35,-1.77),0,AABB(Vector3(.405,1.247,-1.775),Vector3(.205,.206,.064))],
	"pickup": [Vector3(.956,1.45,-3.437),3,AABB(Vector3(.75,1.30,-3.46),Vector3(.42,.31,.18))],
	"van": [Vector3(1.09,1.41,-3.626),5,AABB(Vector3(.83,1.32,-3.66),Vector3(.53,.18,.14))],
}
static var _lenses := {}

func setup(model: Node3D, kind: String) -> void:
	name = "Headlights"
	hide()
	model.add_child(self)
	var fit: Array = FIT[kind]
	if not _lenses.has(kind):
		_lenses[kind] = _extract(model.get_node("Airframe"),fit[1],fit[2])
	var glass := MeshInstance3D.new()
	glass.mesh = _lenses[kind]
	glass.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	glass.visibility_range_end = 140
	add_child(glass)
	for side in [-1,1]:
		var at: Vector3 = fit[0] * Vector3(side,1,1)
		add_child(Lights.halo(at,WARM,.072,true))
		var origin := at+Vector3.FORWARD*.18
		var beam := Lights.flood(origin,origin+Vector3(side*.05,-.105,-1),48,7.5)
		beam.light_color = WARM
		beam.spot_angle = 23
		beam.spot_angle_attenuation = 1.6
		beam.light_specular = .38
		add_child(beam)

## The same texture also covers indicators, rear lights and even the entire
## Willys. Copy just the lens triangles once at load, never on a switch.
static func _extract(body: MeshInstance3D, surface: int, box: AABB) -> ArrayMesh:
	var arrays := body.mesh.surface_get_arrays(surface)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var mask := PackedByteArray()
	mask.resize(points.size())
	for i in points.size():
		var p := points[i]
		p.x = absf(p.x)
		mask[i] = int(box.has_point(p))
	for i in range(0,indices.size(),3):
		if not mask[indices[i]] or not mask[indices[i+1]] or not mask[indices[i+2]]:
			continue
		for j in 3:
			var k := indices[i+j]
			st.set_uv(uv[k])
			st.add_vertex(points[k]+Vector3.FORWARD*.004)
	var lit := StandardMaterial3D.new()
	lit.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	lit.cull_mode = BaseMaterial3D.CULL_DISABLED
	lit.albedo_texture = body.get_active_material(surface).albedo_texture
	lit.emission_enabled = true
	lit.emission = WARM
	lit.emission_energy_multiplier = 1.65
	st.set_material(lit)
	return st.commit()
