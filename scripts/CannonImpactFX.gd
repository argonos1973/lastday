extends Node3D
## Apache and Humvee share a bounded pool in each observer's world. A slot
## owns its flash and delayed report, not a projectile or a physics body.
const FX = preload("res://scripts/HelicopterDamageFX.gd")
const LIMIT := 16
const REACH := 580.
const POOL := &"cannon_impacts"
var _cloud: CPUParticles3D
var _flash: CPUParticles3D
var _sparks: CPUParticles3D
var _chips: CPUParticles3D
var _dust: CPUParticles3D
var _flame: MeshInstance3D
var _light: OmniLight3D
var _sound: AudioStreamPlayer3D
var _normal: Vector3
var _metal: bool
var _delay: float
var _age: float
var _end: float

static func _slot(world: Node):
	var slot := new()
	slot.name = "ShellBurst"
	slot.hide()
	world.add_child(slot,true)
	return slot

static func prepare(world: Node) -> void:
	# Keep the actual emitters, not just their materials. Allocating the first
	# particle buffers from a contact callback stalls a busy render thread.
	var pool: Array = world.get_meta(POOL,[])
	while pool.size()<LIMIT:
		pool.append(_slot(world))
	world.set_meta(POOL,pool)

static func strike(world: Node, point: Vector3, normal: Vector3, metal: bool, age := 0.) -> void:
	var eye := world.get_viewport().get_camera_3d()
	var distance := eye.global_position.distance_to(point) if eye else 0.
	if distance>REACH or age>.75:
		return
	var pool: Array = world.get_meta(POOL,[])
	for slot in pool:
		if not slot.is_processing():
			slot._ignite(point,normal,metal,distance,age)
			return
	var slot = pool.pop_front() if pool.size()==LIMIT else _slot(world)
	pool.append(slot)
	world.set_meta(POOL,pool)
	slot._ignite(point,normal,metal,distance,age)

func _ready() -> void:
	set_process(false)
	_cloud = FX._cloud(false)
	_cloud.amount = 18
	_cloud.one_shot = true
	_cloud.explosiveness = .93
	_cloud.emission_sphere_radius = .2
	_cloud.spread = 75
	_cloud.damping_min = 1.9
	_cloud.damping_max = 3.1
	_cloud.draw_order = CPUParticles3D.DRAW_ORDER_VIEW_DEPTH
	add_child(_cloud)
	_flash = FX._cloud(true)
	_flash.amount = 11
	_flash.emission_sphere_radius = .14
	_flash.spread = 68
	_flash.initial_velocity_min = 3.8
	_flash.initial_velocity_max = 7.6
	add_child(_flash)
	FX._fragments(self,Vector3.UP,true,false)
	FX._fragments(self,Vector3.UP,false,false)
	FX._dust_ring(self,global_position,false)
	_dust = get_node("Dust")
	_dust.name = "Pressure"
	_sparks = get_node("Sparks")
	_chips = get_node("Fragments")
	for emitter in [_cloud,_flash,_sparks,_chips,_dust]:
		emitter.emitting = false
	_flame = FX.fireball(4.8)
	_flame.name = "Detonation"
	add_child(_flame)
	_light = OmniLight3D.new()
	_light.light_energy = 0
	add_child(_light)
	_sound = AudioStreamPlayer3D.new()
	_sound.bus = FX.strike_bus()
	_sound.max_db = -3.
	_sound.unit_size = 21.
	_sound.max_distance = REACH
	add_child(_sound)

func _ignite(point: Vector3, normal: Vector3, metal: bool, distance: float, age: float) -> void:
	_normal = normal
	_metal = metal
	global_position = point+normal*.065
	show()
	_cloud.color = Color(.41,.4,.39,.52) if metal else Color(.65,.6,.53,.97)
	_cloud.lifetime = .93 if metal else 1.65
	_cloud.initial_velocity_min = 1.1
	_cloud.initial_velocity_max = 2.7 if metal else 5.1
	_cloud.scale_amount_min = .47 if metal else 1.32
	_cloud.scale_amount_max = 1.2 if metal else 3.
	_flash.lifetime = .085 if metal else .19
	_flash.scale_amount_min = .46 if metal else 1.65
	_flash.scale_amount_max = .88 if metal else 2.75
	_flash.visible = age<_flash.lifetime
	_dust.visible = not metal and normal.y>.85
	_chips.visible = not metal
	for emitter in [_cloud,_flash,_sparks,_chips,_dust]:
		if emitter.visible:
			emitter.direction = (normal+Vector3.UP*.36).normalized()
			emitter.restart()
			emitter.emitting = true
	_light.position = normal*.96
	_light.light_color = Color(1.,.75,.43)
	_light.omni_range = 4. if metal else 10.
	_age = age
	_delay = distance/343.
	_sound.stop()
	_sound.stream = FX._recording(FX.ARMOUR if metal else FX.SHELL)
	_sound.volume_db = -6. if metal else -7.
	_sound.pitch_scale = (.99 if metal else .83)+.15*fposmod(point.z*.721,1.)
	_end = maxf(_cloud.lifetime+.18,_delay+_sound.stream.get_length()/_sound.pitch_scale+.1)
	set_process(true)
	_process(0.)

func _process(delta: float) -> void:
	_age += delta
	if _age>=_delay:
		_sound.play()
		_delay = INF
	_light.light_energy = (10. if _metal else 44.)*pow(maxf(0.,1.-_age/.25),3.)
	_light.visible = _age<.25
	_flame.visible = not _metal and _age<.74
	if _flame.visible:
		_flame.set_instance_shader_parameter("progress",.04+_age*1.28)
		_flame.position = _normal*(.47+_age*.86)+Vector3.UP*(_age*1.46)
	if _age>=_end:
		hide()
		set_process(false)
