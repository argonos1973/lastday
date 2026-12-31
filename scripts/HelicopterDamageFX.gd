extends Node3D
## Client-only, driven by authoritative condition changes rather than polling.
var vent := Vector3(0, 2.67, 1.94)
const IMPACT := "res://assets/audio/helicopter_impact.wav"
const BLAST := "res://assets/audio/vehicle_blast.wav"
const SHIP_BLAST := "res://assets/audio/ship_blast.wav"
const SHELL := "res://assets/audio/shell_burst.wav"
const ARMOUR := "res://assets/audio/shell_impact.wav"
const TREE := "res://assets/audio/tree_fall.wav"
const SMALL_TREE := "res://assets/audio/tree_fall_small.wav"
const BREACH := "res://assets/audio/wall_break.wav"
const COLLAPSE := "res://assets/audio/building_collapse.wav"
const STRIKE_BUS := &"Destruction"
const WATER := "res://assets/audio/shell_water.wav"
const WASH := "res://assets/audio/sailing/wave_slap_1.wav"
const CLOUD := "res://assets/textures/blast_cloud.png"
const FUEL := "res://assets/textures/fuel_burst.png"
const Wind = preload("res://scripts/SeaWind.gd")
const WRECK_DURATION := 2.8
static var _quads := {}
static var _reports := {}
static var _fuel: ShaderMaterial
static var _metal: StandardMaterial3D
static var _fire: QuadMesh

enum Stage { INTACT, DAMAGED, CRITICAL, WRECK }

var _visual: Node3D
var _stage := Stage.INTACT
var _smoke: CPUParticles3D
var _burst: Node3D
var _wreck: Node3D
var _wreck_path: String
var _glow: OmniLight3D

func setup(visual: Node3D, kind: String) -> void:
	set_process(false)
	_visual = visual
	_wreck_path = "res://assets/models/props/wreck_%s.glb" % kind
	_prepare_fuel()

static func _prepare_fuel() -> void:
	if _fuel == null:
		_fuel = ShaderMaterial.new()
		_fuel.shader = load("res://shaders/fuel_burst.gdshader")
		_fuel.set_shader_parameter("atlas",load(FUEL))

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
		set_process(false)
		_wreck.hide()
		_wreck.queue_free()
		_wreck = null
		_glow = null
		_visual.show()
		# Restoring a damaged but driveable hull must not inherit the wreck's
		# tall, wind-driven plume.
		_smoke.queue_free()
		_smoke = null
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
		_smoke = _cloud(false)
		_smoke.position = vent
		add_child(_smoke)
	_smoke.scale_amount_min = [.0, .72, 1.18, 1.65][stage]
	_smoke.scale_amount_max = _smoke.scale_amount_min * 1.9
	_smoke.color = [Color.WHITE, Color(.58,.58,.56,.27), Color(.22,.21,.2,.56), Color(.13,.12,.11,.73)][stage]
	if destroyed:
		_show_wreck()
		if play_burst:
			_burst = burst(self,to_global(vent*.72))

func _show_wreck() -> void:
	# Share the finish and the loop, not the one-shot blast. The authored
	# salvage has its own silhouette and sockets in the original hull frame.
	if _metal == null:
		_metal = StandardMaterial3D.new()
		_metal.vertex_color_use_as_albedo = true
		_metal.albedo_texture = load("res://assets/textures/wreck_steel.webp")
		_metal.cull_mode = BaseMaterial3D.CULL_DISABLED
		_metal.metallic = .17
		_metal.roughness = .84
	_visual.hide()
	_wreck = load(_wreck_path).instantiate()
	add_child(_wreck)
	var shell: MeshInstance3D = _wreck.find_child("Shell_*",true,false)
	shell.material_override = _metal
	var vents := _wreck.find_children("Fire_*","Node3D",true,false)
	for socket: Node3D in vents:
		socket.add_child(flames())
	var source: Node3D = vents[0]
	_smoke.position = to_local(source.global_position)+Vector3.UP*source.scale.x*.46
	_smoke.lifetime = 5.8
	_smoke.amount = 49
	_smoke.initial_velocity_min = 3.6
	_smoke.initial_velocity_max = 4.7
	_smoke.scale_amount_max = 5.6
	_smoke.gravity = Wind.velocity(get_parent().world,Wind.seconds())*.14 + Vector3.UP*.38
	_glow = OmniLight3D.new()
	_glow.position = _smoke.position
	_glow.light_color = Color("#ff8631")
	_glow.omni_range = source.scale.x*3.5
	_glow.distance_fade_enabled = true
	_glow.distance_fade_begin = 65
	_glow.distance_fade_length = 35
	_wreck.add_child(_glow)
	set_process(true)

static func flames() -> MeshInstance3D:
	if _fire == null:
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/wreck_fire.gdshader")
		mat.set_shader_parameter("atlas",load("res://assets/textures/wreck_fire.png"))
		_fire = QuadMesh.new()
		_fire.material = mat
	var fire := MeshInstance3D.new()
	fire.name = "Flames"
	fire.mesh = _fire
	fire.extra_cull_margin = 1.3
	fire.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	fire.visibility_range_end = 300
	return fire

func _process(_delta: float) -> void:
	var t := Wind.seconds()+_glow.global_position.z
	_glow.light_energy = 3.4+.64*sin(t*13.0)+.43*sin(t*22.7)

static func _quad(flash: bool) -> QuadMesh:
	if _quads.has(flash):
		return _quads[flash]
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(CLOUD)
	mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mat.vertex_color_use_as_albedo = true
	mat.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mat.billboard_keep_scale = true
	mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED if flash else BaseMaterial3D.SHADING_MODE_PER_PIXEL
	if flash:
		mat.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
	var quad := QuadMesh.new()
	quad.material = mat
	_quads[flash] = quad
	return quad

static func _cloud(flash: bool) -> CPUParticles3D:
	var p := CPUParticles3D.new()
	p.name = "Flash" if flash else "Smoke"
	p.mesh = _quad(flash)
	p.angle_min = -180
	p.angle_max = 180
	p.angular_velocity_min = -60
	p.angular_velocity_max = 60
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
		ramp.colors = PackedColorArray([Color(1,.98,.79), Color(1,.61,.09), Color(.98,.12,.012,.82), Color(.24,.04,.01,0)])
	else:
		ramp.colors = PackedColorArray([Color(1,1,1,0), Color.WHITE, Color(1,1,1,.6), Color(1,1,1,0)])
	p.color_ramp = ramp
	p.emitting = true
	return p

static func _puff(parent: Node, at: Vector3, label: String) -> Node3D:
	var root := Node3D.new()
	root.name = label
	# The explosion must not travel with a falling helicopter.
	root.top_level = true
	parent.add_child(root,true)
	root.global_position = at
	var cloud := _cloud(false)
	cloud.one_shot = true
	cloud.explosiveness = .91
	cloud.lifetime = 1.16
	cloud.amount = 17
	cloud.draw_order = CPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	root.add_child(cloud)
	return root

static func _recording(path: String) -> AudioStream:
	if not _reports.has(path):
		_reports[path] = load(path)
	return _reports[path]

## Several trunks can fall on one shell. Limit the combined burst, not Master
## (chat, footsteps and other weapons must not duck with the debris).
static func strike_bus() -> StringName:
	if AudioServer.get_bus_index(STRIKE_BUS) < 0:
		AudioServer.add_bus()
		var index := AudioServer.bus_count-1
		AudioServer.set_bus_name(index,STRIKE_BUS)
		var limiter := AudioEffectHardLimiter.new()
		limiter.ceiling_db = -3.
		AudioServer.add_bus_effect(index,limiter)
	return STRIKE_BUS

## Exercise the actual particle passes during loading, without a live strike,
## positional audio, light tween or network event.
static func warm_impact(holder: Node3D) -> void:
	for path in [SHELL,ARMOUR,TREE,SMALL_TREE,BREACH,COLLAPSE]:
		_recording(path)
	for hot in [false,true]:
		var cloud := _cloud(hot)
		cloud.preprocess = .04
		holder.add_child(cloud)
		_fragments(holder,Vector3.UP,hot,false)

static func _report(root: Node3D, path: String, pitch: float, volume: float, range_m: float, duration: float, age := 0.) -> void:
	var listener := root.get_viewport().get_camera_3d()
	var distance := root.global_position.distance_to(listener.global_position) if listener else 0.0
	var lifetime := duration
	if distance < range_m:
		var sound := AudioStreamPlayer3D.new()
		sound.name = "Report"
		sound.stream = _recording(path)
		sound.pitch_scale = pitch
		sound.volume_db = volume
		sound.unit_size = 38 if path in [BLAST, SHIP_BLAST] else 21
		if path in [BREACH,COLLAPSE]:
			sound.bus = strike_bus()
			sound.max_db = volume
		sound.max_distance = range_m
		root.add_child(sound)
		# The network may already have consumed part of the sound's travel.
		var delay := distance/343.0-age
		lifetime = maxf(lifetime,delay+sound.stream.get_length()/pitch+.1)
		root.create_tween().tween_callback(sound.play.bind(maxf(0.,-delay*pitch))).set_delay(maxf(0.,delay))
	root.create_tween().tween_callback(root.queue_free).set_delay(lifetime)

static func _fragments(root: Node3D, direction: Vector3, hot: bool, wreck: bool) -> void:
	var p := CPUParticles3D.new()
	p.name = "Sparks" if hot else "Fragments"
	p.one_shot = true
	p.amount = (54 if wreck else 26) if hot else (26 if wreck else 11)
	p.lifetime = (.84 if wreck else .44) if hot else (1.64 if wreck else .81)
	p.lifetime_randomness = .46
	p.explosiveness = .97
	p.direction = direction
	p.spread = 84 if wreck else 68
	p.gravity = Vector3.DOWN*13
	p.initial_velocity_min = 7.0 if hot else 2.2
	p.initial_velocity_max = (26 if wreck else 18) if hot else (13 if wreck else 8)
	p.damping_min = 4 if hot else 1
	p.damping_max = 12 if hot else 3
	p.scale_amount_min = .28
	p.scale_amount_max = 1.0
	p.particle_flag_align_y = hot
	p.angular_velocity_max = 0 if hot else 880
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var ramp := Gradient.new()
	if hot:
		ramp.colors = PackedColorArray([Color(1,.94,.67),Color(1,.44,.05),Color(.76,.13,.012,0)])
		ramp.offsets = PackedFloat32Array([0,.45,1])
	else:
		ramp.colors = PackedColorArray([Color(.31,.25,.16),Color(.075,.065,.05),Color(.07,.06,.05,0)])
		ramp.offsets = PackedFloat32Array([0,.7,1])
	p.color_ramp = ramp
	var material := StandardMaterial3D.new()
	material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	material.vertex_color_use_as_albedo = true
	if hot:
		material.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		material.blend_mode = BaseMaterial3D.BLEND_MODE_ADD
		material.render_priority = 2
	var piece := BoxMesh.new()
	piece.material = material
	piece.size = Vector3(.025,.38,.025) if hot else Vector3(.15,.048,.26)*(1.0 if wreck else .48)
	p.mesh = piece
	root.add_child(p)

static func fireball(size: float) -> MeshInstance3D:
	_prepare_fuel()
	var flame := MeshInstance3D.new()
	flame.name = "Fuel"
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mesh := QuadMesh.new()
	mesh.size = Vector2.ONE*size
	flame.mesh = mesh
	flame.material_override = _fuel
	flame.extra_cull_margin = size*.55
	return flame

static func _fireball(root: Node3D, wind: Vector3) -> void:
	var flame := fireball(9.4)
	root.add_child(flame)
	var lift := root.create_tween().set_parallel()
	lift.tween_method(func(t: float): flame.set_instance_shader_parameter("progress",t),0.0,1.0,1.57)
	lift.tween_property(flame,"position",wind*.27+Vector3.UP*4.9,1.57)
	lift.chain().tween_callback(flame.queue_free)

static func _dust_ring(root: Node3D, ground: Vector3, wreck: bool) -> void:
	var dust := _cloud(false)
	dust.name = "Dust"
	dust.one_shot = true
	dust.explosiveness = .95
	dust.lifetime = 1.32 if wreck else .78
	dust.amount = 32 if wreck else 16
	dust.emission_sphere_radius = .14
	dust.direction = Vector3.UP
	dust.spread = 180
	dust.flatness = .98
	dust.initial_velocity_min = 5.0 if wreck else 2.0
	dust.initial_velocity_max = 10.0 if wreck else 5.0
	dust.damping_min = 4
	dust.damping_max = 8
	dust.gravity = Vector3.UP*.42
	dust.color = Color(.61,.52,.4,.61)
	dust.scale_amount_min = .74
	dust.scale_amount_max = 2.56 if wreck else 1.3
	dust.position = root.to_local(ground)+Vector3.UP*.09
	root.add_child(dust)

static func spray(world: Node, point: Vector3, direction := Vector3.DOWN, sinking := false) -> void:
	const Contact = preload("res://scripts/WaterContact.gd")
	if world.get("net") != null and world.net.is_dedicated_server:
		return
	var camera := world.get_viewport().get_camera_3d()
	if camera and camera.global_position.distance_squared_to(point) > 340.*340.:
		return
	var travel := direction.slide(Vector3.UP)
	Contact.splash(world,point,1.,travel * 2.,Contact.Source.CANNON)
	var plume := _puff(world,point,"WaterPlume")
	var jet: CPUParticles3D = plume.get_node("Smoke")
	jet.name = "Jet"
	jet.mesh = Contact.mist_mesh()
	jet.particle_flag_align_y = true
	jet.direction = (Vector3.UP + travel * .32).normalized()
	jet.color = Color(.93,.98,1,.94)
	jet.amount = 59
	jet.spread = 15
	jet.emission_sphere_radius = .12
	jet.initial_velocity_min = 2.1
	jet.initial_velocity_max = 16
	jet.scale_amount_min = .42
	jet.scale_amount_max = 1.31
	jet.gravity = Vector3.DOWN*24
	var mist := jet.duplicate() as CPUParticles3D
	mist.name = "Crown"
	mist.color = Color(.73,.84,.9,.71)
	mist.spread = 80
	mist.amount = 68
	mist.initial_velocity_min = 2
	mist.initial_velocity_max = 8
	mist.scale_amount_min = .46
	mist.scale_amount_max = .96
	mist.gravity = Vector3.DOWN*13
	plume.add_child(mist)
	if sinking:
		_report(plume,WASH,.64,-5,340,2.45)
	else:
		_report(plume,WATER,.96,-5,340,2.45)

## Dust and debris rolling out of a building as its roof comes down.
static func collapse(world: Node, at: Vector3, reach: float, section: bool, wind: Vector3, age := 0.) -> Node3D:
	var root := _puff(world,at+Vector3.UP*(1.2 if section else 2.2),"Collapse")
	var cloud: CPUParticles3D = root.get_node("Smoke")
	cloud.color = Color(.78,.74,.67,.92)
	cloud.amount = 32 if section else 68
	cloud.lifetime = 2.3 if section else 5.1
	cloud.explosiveness = .93 if section else .91
	cloud.emission_shape = CPUParticles3D.EMISSION_SHAPE_BOX
	cloud.emission_box_extents = Vector3(reach*.86,reach*.24,reach*.86)
	cloud.direction = Vector3.UP
	cloud.spread = 78
	cloud.initial_velocity_min = 1.2
	cloud.initial_velocity_max = 3.4 if section else 5.4
	cloud.damping_min = .7
	cloud.damping_max = 1.6
	cloud.scale_amount_min = 1.15 if section else 4.1
	cloud.scale_amount_max = 3.25 if section else 8.6
	cloud.gravity = wind*.15+Vector3.UP*.24
	_dust_ring(root,at,not section)
	if not section:
		var surge := _cloud(false)
		surge.name = "Pressure"
		surge.color = Color(.67,.59,.49,.87)
		surge.one_shot = true
		surge.emission_sphere_radius = .5
		surge.explosiveness = .94
		surge.lifetime = 3.2
		surge.scale_amount_min = 2.5
		surge.scale_amount_max = 5.8
		surge.spread = 180
		surge.flatness = .89
		surge.initial_velocity_min = reach*1.35
		surge.initial_velocity_max = reach*2.4
		surge.damping_min = 6.
		surge.damping_max = 10.
		surge.position = Vector3.DOWN
		root.add_child(surge)
	_report(root,BREACH if section else COLLAPSE,1.,-5 if section else -2.,320 if section else 620,6.5,age)
	return root

static func burst(parent: Node, point: Vector3, afloat := false) -> Node3D:
	var root := _puff(parent,point,"HullExplosion")
	var wind := Wind.velocity(root.get_tree().current_scene,Wind.seconds())
	var cloud: CPUParticles3D = root.get_node("Smoke")
	cloud.color = Color(.14,.13,.12,.94)
	cloud.spread = 52
	cloud.lifetime = 2.33
	cloud.initial_velocity_min = 1.88
	cloud.initial_velocity_max = 4.23
	cloud.scale_amount_min = 2.53
	cloud.scale_amount_max = 4.75
	cloud.gravity = wind*.32+Vector3.UP*.41
	cloud.damping_min = .66
	cloud.damping_max = 1.4
	var flame := _cloud(true)
	flame.spread = 72
	flame.emission_sphere_radius = .88
	flame.initial_velocity_min = 4
	flame.initial_velocity_max = 11
	flame.lifetime = .18
	root.add_child(flame)
	_fragments(root,Vector3.UP,false,true)
	_fragments(root,Vector3.UP,true,true)
	_fireball(root,wind)
	if not afloat:
		# Don't project a ground shock onto open water or below an airborne wreck.
		var vehicle = parent.get_parent()
		var query := PhysicsRayQueryParameters3D.create(point,point+Vector3.DOWN*3.2,1,[vehicle.get_rid()])
		var hit := root.get_world_3d().direct_space_state.intersect_ray(query)
		if not hit.is_empty() and hit.normal.y > .82 and hit.position.y > vehicle._water_level(hit.position):
			_dust_ring(root,hit.position,true)
	var light := OmniLight3D.new()
	light.name = "Ignition"
	light.position = Vector3.UP
	light.light_color = Color(1,.45,.11)
	light.light_energy = 32
	light.omni_range = 16
	root.add_child(light)
	var fade := root.create_tween()
	fade.tween_property(light,"light_energy",10.0,.1)
	fade.tween_property(light,"light_energy",0.0,.79)
	fade.tween_callback(light.queue_free)
	_report(root,SHIP_BLAST if afloat else BLAST,.97,-1,580,WRECK_DURATION)
	return root
