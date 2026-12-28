extends Node3D
## The lens stays visible offshore. Only the short-range work lights illuminate
## the planks, and they never need a shadow map.
const PORT := Color(1.0, .035, .015)
const STARBOARD := Color(.035, 1.0, .29)

static func halo(at: Vector3, color: Color, radius: float, directional := false) -> MeshInstance3D:
	var flare := ShaderMaterial.new()
	flare.shader = load("res://shaders/aurora_lantern.gdshader")
	flare.set_shader_parameter("tint", color)
	flare.set_shader_parameter("lens_radius", radius)
	if directional:
		flare.set_shader_parameter("mount", Vector2(at.x, at.z))
	var lens := MeshInstance3D.new()
	lens.mesh = QuadMesh.new()
	lens.material_override = flare
	lens.position = at
	lens.extra_cull_margin = 6.0
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	lens.visibility_range_end = 420.0
	return lens

static func flood(at: Vector3, aim: Vector3, reach: float, power: float) -> SpotLight3D:
	var light := SpotLight3D.new()
	light.transform = Transform3D(Basis.looking_at(aim-at, Vector3.RIGHT), at)
	light.light_color = Color(1.0, .79, .53)
	light.light_energy = power
	light.spot_range = reach
	light.spot_angle = 65
	light.spot_attenuation = .55
	light.distance_fade_enabled = true
	light.distance_fade_begin = 85
	light.distance_fade_length = 35
	return light

func mount_pier(pier: Node3D, clock: DayNightCycle) -> void:
	name = "SalinasLights"
	pier.add_child(self)
	var entrance: Vector3 = pier.get_node("PierEntrance").position
	add_child(flood(entrance, entrance+Vector3.DOWN, 7, 3.0))
	for beacon: Node3D in pier.find_children("PierBeacon*", "Node3D", false, false):
		var p := beacon.position
		add_child(halo(p, PORT if p.z > 0 else STARBOARD, .27))
		add_child(flood(p+Vector3.DOWN*.26, Vector3(p.x,1.38,0), 11, 4.6))
	clock.time_changed.connect(_refresh.bind(clock))
	_refresh(clock)

func _refresh(clock: DayNightCycle) -> void:
	visible = clock.is_dark()
