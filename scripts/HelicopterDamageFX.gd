extends Node3D
## Client-only, driven by authoritative condition changes rather than polling.
const VENT := Vector3(0, 2.67, 1.94)
const IMPACT := preload("res://assets/audio/helicopter_impact.wav")

enum Stage { INTACT, DAMAGED, CRITICAL, WRECK }

var _visual: Node3D
var _stage := Stage.INTACT
var _smoke: CPUParticles3D
var _burst: Node3D
var _originals := {}

func setup(visual: Node3D) -> void:
	_visual = visual

func set_condition(fraction: float, destroyed: bool, play_burst: bool) -> void:
	var stage := Stage.INTACT
	if destroyed:
		stage = Stage.WRECK
	elif fraction <= .35:
		stage = Stage.CRITICAL
	elif fraction <= .7:
		stage = Stage.DAMAGED
	if stage == _stage:
		return
	if _stage == Stage.WRECK:
		_restore_paint()
		if is_instance_valid(_burst):
			_burst.hide()
			_burst.queue_free()
			_burst = null
	_stage = stage
	if stage == Stage.INTACT:
		if is_instance_valid(_smoke):
			_smoke.queue_free()
			_smoke = null
		return
	if not is_instance_valid(_smoke):
		_smoke = _particles(false)
		add_child(_smoke)
	_smoke.scale_amount_min = [.0, .72, 1.18, 1.65][stage]
	_smoke.scale_amount_max = _smoke.scale_amount_min * 1.9
	_smoke.color = [Color.WHITE, Color(.58,.58,.56,.27), Color(.22,.21,.2,.56), Color(.13,.12,.11,.73)][stage]
	if destroyed:
		_scorch()
		if play_burst:
			_flash()

func _scorch() -> void:
	# The GLB uses shared vertex-painted materials. Preserve their detail and
	# transparency, and keep overrides local to this instance of the vehicle.
	for part: MeshInstance3D in _visual.find_children("*", "MeshInstance3D", true, false):
		if not part.mesh:
			continue
		var previous := {}
		for i in part.mesh.get_surface_count():
			var paint := part.get_active_material(i) as BaseMaterial3D
			if paint == null:
				continue
			previous[i] = part.get_surface_override_material(i)
			var soot := paint.duplicate() as BaseMaterial3D
			soot.albedo_color *= Color(.22,.27,.25)
			soot.metallic = .1
			soot.roughness = .93
			part.set_surface_override_material(i, soot)
		_originals[part] = previous

func _restore_paint() -> void:
	for part in _originals:
		if is_instance_valid(part):
			for i in _originals[part]:
				part.set_surface_override_material(i, _originals[part][i])
	_originals.clear()

func _particles(flash: bool) -> CPUParticles3D:
	var texture := GradientTexture2D.new()
	texture.fill = GradientTexture2D.FILL_RADIAL
	texture.fill_from = Vector2(.5,.5)
	texture.fill_to = Vector2(1,.5)
	texture.gradient = Gradient.new()
	texture.gradient.colors = PackedColorArray([Color.WHITE, Color(1,1,1,0)])
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = texture
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if flash else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	var quad := QuadMesh.new()
	quad.material = mat
	var p := CPUParticles3D.new()
	p.name = "Flash" if flash else "Smoke"
	p.position = Vector3(0,1.8,.25) if flash else VENT
	p.mesh = quad
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.one_shot = flash
	p.local_coords = false
	p.amount = 18 if flash else 38
	p.lifetime = .56 if flash else 2.65
	p.explosiveness = .94 if flash else .0
	p.emission_shape = CPUParticles3D.EMISSION_SHAPE_SPHERE
	p.emission_sphere_radius = 1.56 if flash else .37
	p.direction = Vector3.UP
	p.spread = 108 if flash else 21
	p.gravity = Vector3(.35,.76,.11)
	p.initial_velocity_min = 3.4 if flash else 1.15
	p.initial_velocity_max = 6.9 if flash else 1.94
	p.scale_amount_min = 1.9
	p.scale_amount_max = 3.4
	p.scale_amount_curve = Curve.new()
	p.scale_amount_curve.max_value = 2
	p.scale_amount_curve.add_point(Vector2(0, .43))
	p.scale_amount_curve.add_point(Vector2(1, 1.8))
	var ramp := Gradient.new()
	ramp.offsets = PackedFloat32Array([0,.12,.57,1])
	if flash:
		ramp.colors = PackedColorArray([Color(1,.98,.79), Color(1,.77,.24), Color(.94,.24,.02,.68), Color(.27,.12,.04,0)])
	else:
		ramp.colors = PackedColorArray([Color(1,1,1,0), Color.WHITE, Color(1,1,1,.6), Color(1,1,1,0)])
	p.color_ramp = ramp
	p.emitting = true
	return p

func _flash() -> void:
	_burst = Node3D.new()
	add_child(_burst)
	_burst.add_child(_particles(true))
	var light := OmniLight3D.new()
	light.position.y = 2.85
	light.light_color = Color(1,.56,.19)
	light.light_energy = 12
	light.omni_range = 10
	_burst.add_child(light)
	var sound := AudioStreamPlayer3D.new()
	sound.stream = IMPACT
	sound.position.y = 1.8
	sound.pitch_scale = .65
	sound.unit_size = 23.0
	sound.max_distance = 230.0
	_burst.add_child(sound)
	sound.play()
	var fade := _burst.create_tween()
	fade.tween_property(light, "light_energy", .0, .36)
	fade.tween_interval(.85)
	fade.tween_callback(_burst.queue_free)
