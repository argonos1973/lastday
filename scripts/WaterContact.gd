extends GPUParticles3D
## One reusable spray and one expanding sheet per contact, including tyres.
## The sheet follows the sea surface; airborne drops stay in world space.
const Swell = preload("res://scripts/SeaSwell.gd")
const LIMIT := 28
const TYRE_INTERVAL := .2
enum Source { STEP, ROUND, CANNON, TYRE, WAKE }

static var _patch: PlaneMesh
static var _mist: QuadMesh
static var _spindrift: QuadMesh
static var _fade: GradientTexture1D
var _sheet: MeshInstance3D
var _sea: Swell.SurfaceSampler
var _duration: float
var _age: float
var _vehicle: Node3D
var _wheel: Vector3

static func mist_mesh() -> QuadMesh:
	if _mist == null:
		var foam := ShaderMaterial.new()
		foam.shader = load("res://shaders/water_mist.gdshader")
		foam.set_shader_parameter("field",load("res://shaders/wave_field.png"))
		foam.render_priority = 4
		_mist = QuadMesh.new()
		_mist.size = Vector2(.62,1.56)
		_mist.material = foam
		_spindrift = QuadMesh.new()
		_spindrift.size = Vector2(.126,.205)
		_spindrift.material = foam.duplicate()
		_spindrift.material.set_shader_parameter("droplets",true)
	return _mist

static func splash(world: Node, point: Vector3, force := 1., motion := Vector3.ZERO, kind := Source.STEP, vehicle: Node3D = null) -> void:
	if world == null or (world.get("net") != null and world.net.is_dedicated_server):
		return
	var camera := world.get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_squared_to(point) > (340.*340. if kind == Source.CANNON else 125.*125.):
		return
	var pool: Array = world.get_meta(&"water_contacts", [])
	for slot in pool:
		if not slot.is_processing():
			slot._start(point, force, motion, kind, vehicle)
			return
	if pool.size() >= LIMIT:
		return
	var effect := new()
	effect.name = "WaterSplash"
	world.add_child(effect)
	pool.append(effect)
	world.set_meta(&"water_contacts", pool)
	effect._start(point, force, motion, kind, vehicle)

func _ready() -> void:
	top_level = true
	emitting = false
	one_shot = true
	amount = 64
	fixed_fps = 0
	local_coords = false
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	visibility_aabb = AABB(Vector3(-4,-3,-4),Vector3(8,10,8))
	if _patch == null:
		mist_mesh()
		_fade = GradientTexture1D.new()
		_fade.gradient = Gradient.new()
		_fade.gradient.set_color(0, Color.WHITE)
		_fade.gradient.add_point(.34, Color.WHITE)
		_fade.gradient.set_color(2, Color(1,1,1,0))
		_patch = PlaneMesh.new()
		_patch.subdivide_width = 31
		_patch.subdivide_depth = 31
	draw_pass_1 = _spindrift
	var spray := ParticleProcessMaterial.new()
	spray.particle_flag_align_y = true
	spray.color_ramp = _fade
	spray.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_SPHERE
	process_material = spray
	_sheet = MeshInstance3D.new()
	_sheet.mesh = _patch
	_sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sheet.extra_cull_margin = 1.0
	var film := ShaderMaterial.new()
	film.shader = load("res://shaders/water_contact.gdshader")
	film.set_shader_parameter("field",load("res://shaders/wave_field.png"))
	film.set_shader_parameter("cells",load("res://shaders/water_foam.tres"))
	film.render_priority = 3
	_sheet.material_override = film
	add_child(_sheet)

func _start(point: Vector3, force: float, motion: Vector3, kind: Source, vehicle: Node3D) -> void:
	var bullet := kind == Source.ROUND
	var shell := kind == Source.CANNON
	var tyre := kind == Source.TYRE
	var wake := kind == Source.WAKE
	var scale_factor := clampf(force,.1,1.)
	var spray := process_material as ParticleProcessMaterial
	var horizontal := Vector3(motion.x,0,motion.z)
	spray.direction = (Vector3.UP + horizontal.limit_length(5.) * .19).normalized()
	spray.spread = 23 if bullet else (47 if shell else 53)
	spray.emission_sphere_radius = .035 if bullet else (.31 if shell else .08 * scale_factor)
	spray.initial_velocity_min = 1.9 if bullet else .7 + 1.15 * scale_factor
	spray.initial_velocity_max = 5.6 if bullet else (11.0 if shell else 1.45 + 2.6 * scale_factor)
	spray.gravity = Vector3.DOWN * (18. if bullet or shell else 9.8)
	spray.scale_min = .32
	spray.scale_max = 3.2 if shell else (1.8 if bullet else 1.18 + scale_factor)
	amount_ratio = .74 if bullet else lerpf(.32,1.,scale_factor)
	lifetime = 1.2 if shell else (.73 if bullet else .34 + .49 * scale_factor)
	_duration = 2.4 if shell else (1.15 if bullet else .88 + .97 * scale_factor)
	_vehicle = vehicle
	explosiveness = .94 if bullet or shell else .81
	if tyre:
		# A wheel feeds a continuous fan until the next ripple. The nozzle
		# travels with it, while drops already in flight stay in world space.
		if is_instance_valid(vehicle):
			_wheel = vehicle.to_local(point)
		explosiveness = 1. - (TYRE_INTERVAL + .045) / lifetime
		_duration = lifetime + TYRE_INTERVAL + .045
		spray.direction = (Vector3.UP + horizontal * .32).normalized()
		spray.spread = 32
		spray.emission_sphere_radius = .12
		spray.initial_velocity_min = 1. + 2.4 * scale_factor
		spray.initial_velocity_max = 1.6 + 5.7 * scale_factor
		spray.scale_max = 1.3 + scale_factor * 2.6
	_age = 0.
	var sea := get_parent().get_node_or_null("CoastalWater") as RiverWater
	_sea = sea.sea_surface if sea and Swell.BOUNDS.has_point(Vector2(point.x,point.z)) else null
	global_position = point + Vector3.UP * .028
	var radius := 4.6 if shell else (.94 if bullet else .66 + scale_factor * 1.15)
	if wake:
		radius = 1.44
	_sheet.rotation.y = atan2(horizontal.x, horizontal.z)
	_sheet.scale = Vector3(radius, 1., radius * (.74 if wake else 1. + minf(.34,horizontal.length() * .064)))
	var rise := .84 if shell else (.37 if bullet else .32 * scale_factor)
	_sheet.material_override.set_shader_parameter("height", 0. if wake else rise)
	_sheet.material_override.set_shader_parameter("seed_offset", Vector2(point.x,point.z).posmod(7.))
	_process(0.)
	show()
	# The body displaces the surface; only the hands kick water into the air.
	if not wake:
		restart()
		emitting = true
	set_process(true)

func _process(delta: float) -> void:
	_age += delta
	if _age >= _duration:
		hide()
		set_process(false)
		return
	if _age < TYRE_INTERVAL and is_instance_valid(_vehicle):
		var pos := _vehicle.to_global(_wheel)
		global_position = Vector3(pos.x,global_position.y,pos.z)
	if _sea:
		var waterline := _sea.height_at(global_position, Swell.seconds())
		if is_finite(waterline):
			global_position.y = waterline + .028
	_sheet.material_override.set_shader_parameter("age", _age / _duration)
