extends Node3D
## Fixed buffers for surface impacts; individual materials preserve concurrent
## surface colors/directions while meshes and gradient textures are shared.
const CAPACITY := 8
const Damage = preload("res://scripts/WarDamage.gd")
const TINT := [Color(.68,.64,.54),Color(.52,.37,.22),Color(.62,.64,.65),Color(.45,.34,.21)]
var groups: Dictionary = {}
var _stone: PrismMesh
var _wood: PrismMesh

func configure(factory: Node) -> void:
	if not groups.is_empty(): return
	var templates := {"dust":_create_dust(factory)}
	for kind in ["chips","sparks"]:
		templates[kind] = [_create_chips(factory,kind)]
	_stone = templates.chips[0].draw_pass_1
	_wood = _stone.duplicate()
	_wood.size = Vector3(.013,.092,.009)
	for kind in templates:
		groups[kind] = []
		for i in range(CAPACITY):
			var pair: Array[GPUParticles3D] = []
			for template: GPUParticles3D in templates[kind]:
				var particles := template.duplicate() as GPUParticles3D
				particles.process_material = template.process_material.duplicate()
				particles.emitting = false
				particles.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
				add_child(particles)
				pair.append(particles)
			groups[kind].append({"pair":pair,"available_at":0})
		for template: GPUParticles3D in templates[kind]: template.free()

func warm_up() -> void:
	for kind in groups:
		for slot in groups[kind]:
			slot.available_at = Time.get_ticks_msec() + (2300 if kind=="dust" else 700)
			for particles: GPUParticles3D in slot.pair:
				particles.amount_ratio = 0.0
				particles.restart()
				particles.emitting = true

func impact(at: Vector3, normal: Vector3, surface: Damage.Kind) -> void:
	var tint: Color = TINT[surface]
	if surface == Damage.Kind.METAL:
		burst("sparks",at,normal,tint)
		return
	burst("dust",at,normal,tint,.42 if surface == Damage.Kind.TIMBER else 1.)
	burst("chips",at,normal,tint,.45 if surface == Damage.Kind.GROUND else 1.,surface == Damage.Kind.TIMBER)

func burst(kind: String, at: Vector3, normal: Vector3, color: Color, density := 1., wood := false) -> bool:
	var now := Time.get_ticks_msec()
	for slot in groups[kind]:
		if now < int(slot.available_at): continue
		slot.available_at = now + (2300 if kind=="dust" else 700)
		for i in range(slot.pair.size()):
			var particles: GPUParticles3D = slot.pair[i]
			var mat := particles.process_material as ParticleProcessMaterial
			mat.direction = (normal+Vector3(0,.35,0)).normalized() if i==1 else normal
			if kind=="dust":
				var tint := Vector3(.16,.15,.12) if i==1 else Vector3.ONE*.08
				mat.color = Color(minf(1,color.r+tint.x),minf(1,color.g+tint.y),minf(1,color.b+tint.z),.95 if i==1 else .92)
			else:
				mat.color = Color(1,.65,.18,1) if kind=="sparks" else Color(color.r+.08,color.g+.08,color.b+.08,.95)
				if kind == "chips":
					particles.draw_pass_1 = _wood if wood else _stone
			particles.global_position = at+normal*(.025 if kind!="dust" else (.04 if i==1 else .05))
			particles.amount_ratio = density
			particles.restart()
			particles.emitting = true
		return true
	return false

func _create_dust(factory: Node) -> Array:
	var hit_normal := Vector3.UP
	var color := Color.WHITE
	var particles := GPUParticles3D.new()
	particles.name = "BulletDust"
	particles.amount = 19
	particles.lifetime = 1.23
	particles.explosiveness = .97
	particles.randomness = .57
	particles.one_shot = true
	var mat := ParticleProcessMaterial.new()
	mat.direction = hit_normal
	mat.spread = 57.
	mat.initial_velocity_min = .42
	mat.initial_velocity_max = 2.6
	mat.gravity = Vector3(0, .26, 0)
	mat.damping_min = 2.2
	mat.damping_max = 4.8
	mat.scale_min = 0.32
	mat.scale_max = 0.88
	mat.color = Color(minf(1.0, color.r + 0.08), minf(1.0, color.g + 0.08), minf(1.0, color.b + 0.08), 0.92)
	mat.hue_variation_min = -0.02
	mat.hue_variation_max = 0.02
	mat.color_ramp = factory._make_fade_ramp(.012, .21)
	mat.angle_min = -180.
	mat.angle_max = 180.
	mat.angular_velocity_min = -48.
	mat.angular_velocity_max = 48.
	var scale_tex := CurveTexture.new()
	var scale_curve := Curve.new()
	scale_curve.max_value = 2.
	scale_curve.add_point(Vector2(0.0, 0.4))
	scale_curve.add_point(Vector2(0.35, 1.0))
	scale_curve.add_point(Vector2(1.0, 1.85))
	scale_tex.curve = scale_curve
	mat.scale_curve = scale_tex
	particles.process_material = mat
	var cloud := QuadMesh.new()
	cloud.size = Vector2(.45,.37)
	var material := StandardMaterial3D.new()
	material.albedo_texture = load("res://assets/textures/blast_cloud.png")
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	material.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	material.billboard_keep_scale = true
	material.roughness = 1.
	material.backlight_enabled = true
	material.backlight = Color(.28,.27,.24)
	cloud.material = material
	particles.draw_pass_1 = cloud
	# Motas finas de polvo en suspensión alrededor del punto de impacto
	var motes := GPUParticles3D.new()
	motes.name = "BulletDustMotes"
	motes.amount = 28
	motes.lifetime = 2.1
	motes.explosiveness = 0.92
	motes.randomness = 0.95
	motes.one_shot = true
	var mmat := ParticleProcessMaterial.new()
	mmat.direction = (hit_normal + Vector3(0, 0.35, 0)).normalized()
	mmat.spread = 78.0
	mmat.initial_velocity_min = 0.45
	mmat.initial_velocity_max = 2.4
	mmat.gravity = Vector3(0, -0.65, 0)
	mmat.damping_min = 1.2
	mmat.damping_max = 2.6
	mmat.scale_min = 0.35
	mmat.scale_max = 0.95
	mmat.color = Color(minf(1.0, color.r + 0.16), minf(1.0, color.g + 0.15), minf(1.0, color.b + 0.12), 0.95)
	mmat.color_ramp = factory._make_fade_ramp(0.04, 0.65)
	motes.process_material = mmat
	motes.draw_pass_1 = factory._make_soft_mesh(Vector2(0.032, 0.032), Color.WHITE)

	return [particles,motes]

func _create_chips(factory: Node, kind: String) -> GPUParticles3D:
	var sparks := kind == "sparks"
	var particles := GPUParticles3D.new()
	particles.name = "Bullet"+kind.capitalize()
	particles.amount = 17 if sparks else 12
	particles.lifetime = .31 if sparks else .62
	particles.explosiveness = 1.0
	particles.randomness = 0.75
	particles.one_shot = true
	var mat := ParticleProcessMaterial.new()
	mat.spread = 74.
	mat.initial_velocity_min = 3.1 if sparks else .95
	mat.initial_velocity_max = 13. if sparks else 5.8
	mat.gravity = Vector3.DOWN * 12.
	mat.damping_min = 1.
	mat.damping_max = 5.
	mat.scale_min = .31
	mat.scale_max = 1.24
	mat.color_ramp = factory._make_fade_ramp(.01, .24 if sparks else .68)
	particles.process_material = mat
	var flake := PrismMesh.new()
	flake.size = Vector3(.034,.026,.018)
	var paint := StandardMaterial3D.new()
	paint.vertex_color_use_as_albedo = true
	paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	if sparks:
		flake.size = Vector3(.008,.13,.008)
		mat.particle_flag_align_y = true
		paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		paint.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		paint.emission_enabled = true
		paint.emission = Color(1,.47,.08)
		paint.emission_energy_multiplier = 3.2
	else:
		mat.angle_min = -180.
		mat.angle_max = 180.
		mat.angular_velocity_min = -960.
		mat.angular_velocity_max = 960.
		paint.roughness = .92
	flake.material = paint
	particles.draw_pass_1 = flake
	return particles
