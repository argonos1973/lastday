extends "res://scripts/RescueHelicopter.gd"
## The pilot transmits only local turret angles and trigger pressure. The host
## owns the muzzle, rate, ammunition, trajectory and first physical contact.
const Base = preload("res://scripts/NorthAirbase.gd")
const Round = preload("res://scripts/RifleProjectile.gd")
const PIVOT := Vector3(0,.504,-3.68)
const CAPACITY := 120
const SHOT_INTERVAL := .15
const REARM_SECONDS := 5.0
const REST := Vector2(0,-.07)
const MIN_AIM := Vector2(-1.12,-1.23)
const MAX_AIM := Vector2(1.12,.09)
const MAX_RANGE := 480.0
const SPEED := 650.0
const CANNON_SOUND := "res://assets/audio/apache_cannon.wav"
enum Effect { MUZZLE, BLAST, METAL, WATER }

var ammo := CAPACITY
var aim := REST
var sight := false
var rearming := 0.0
var _trigger := false
var _pressed := false
var _tap := false
var _last_trigger := false
var _command_age := INF
var _send_gun_age := INF
var _cooldown := 0.0
var _turret: Node3D
var _flash: MeshInstance3D
var _sound: AudioStreamPlayer3D
var _flash_time := 0.0

func _init() -> void:
	vehicle_kind = "apache"
	_model_path = "res://assets/models/props/apache.glb"
	_pilot_seat = Vector3(0,1.48,-1.10)
	_passenger_seats = [Vector3(0,1.10,-2.50),Vector3(-.49,1.04,.10),Vector3(.49,1.04,.10),Vector3(0,1.04,1.03)]
	view_seats = [Vector3(0,2.46,-1.23),Vector3(0,2.07,-2.61),
		Vector3(-.51,1.9,.10),Vector3(.51,1.9,.10),Vector3(0,1.94,.97)]
	view_angles = [Vector3(0,-15,82),Vector3(0,-12,78),Vector3(90,-12,74),Vector3(-90,-12,74),Vector3(0,-8,78)]
	_rotor_radius = 6.72
	_rotor_height = 3.56
	_landing_points = [Vector3(-1.275,0,-1.46),Vector3(1.275,0,-1.46),Vector3(0,0,6.4)]
	# Avoid the wing racks and aft seats when disembarking.
	_exit_spots = COCKPIT_DOORS + [Vector3(2.12,0,-2.72),Vector3(-2.12,0,-2.72),
		Vector3(1.86,0,-4.1),Vector3(-1.86,0,-4.1)]

func _build_hull() -> void:
	_box(Vector3(0,1.38,-.55),Vector3(2.04,2.64,5.23))
	_box(Vector3(0,1.18,-3.65),Vector3(1.21,1.60,1.56))
	_box(Vector3(0,1.52,4.54),Vector3(.68,.87,5.49))
	_box(Vector3(.12,2.46,7.65),Vector3(.65,2.42,1.83))
	_box(Vector3(0,1.35,6.78),Vector3(3.76,.16,.84))
	_box(Vector3(0,.67,6.4),Vector3(.23,1.3,.47))
	_box(Vector3(0,3.54,0),Vector3(1.51,1.46,1.51))
	_box(Vector3(0,2.14,.98),Vector3(3.02,.9,2.92))
	for s in [-1,1]:
		_box(Vector3(s*2.23,1.08,.95),Vector3(2.32,.89,2.48))
		_box(Vector3(s*1.22,.38,-1.46),Vector3(.39,.72,.73))

func _setup_model() -> void:
	super()
	_turret = _visual.get_node("CannonMount")
	_flash = MeshInstance3D.new()
	_flash.mesh = SphereMesh.new()
	_flash.scale = Vector3(.24,.11,.32)
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flare := StandardMaterial3D.new()
	flare.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flare.albedo_color = Color(1,.81,.36)
	flare.emission_enabled = true
	flare.emission = Color(1,.51,.13)
	flare.emission_energy_multiplier = 4.0
	_flash.material_override = flare
	_flash.hide()
	_turret.get_node("Muzzle").add_child(_flash)
	_sound = AudioStreamPlayer3D.new()
	_sound.stream = load(CANNON_SOUND)
	_sound.max_polyphony = 4
	_sound.unit_size = 24.0
	_sound.max_distance = 460.0
	_sound.position = PIVOT
	add_child(_sound)
	_orient_turret()

func weapon_input(actor: Node, event: InputEvent) -> bool:
	if actor != passenger or occupant != local_peer() or destroyed:
		return false
	if event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_RIGHT:
			sight = event.pressed
			if not sight:
				actor._flight_view.select(actor.camera,actor._flight_view.mode)
			return true
		if event.button_index == MOUSE_BUTTON_LEFT:
			_pressed = event.pressed
			_tap = _tap or _pressed
			return true
	if sight and event is InputEventMouseMotion:
		aim = (aim-event.relative*actor.mouse_sensitivity*.54).clamp(MIN_AIM,MAX_AIM)
		return true
	return false

func _gun_basis() -> Basis:
	var pitch := maxf(aim.y,.0) if landed else aim.y
	return global_basis*Basis.from_euler(Vector3(pitch,aim.x,0))

func sight_camera(actor: Node) -> bool:
	if not sight or actor != passenger or destroyed:
		return false
	var basis := _gun_basis()
	actor.camera.near = .04
	actor.camera.fov = 42
	actor.camera.global_transform = Transform3D(basis,to_global(PIVOT)-basis.z*1.51)
	return true

func reticle_position(camera: Camera3D) -> Vector2:
	var target := to_global(PIVOT)-_gun_basis().z*140.0
	return Vector2.INF if camera.is_position_behind(target) else camera.unproject_position(target)

func _detach_pilot() -> void:
	super()
	_pressed = false
	_tap = false
	_last_trigger = false
	sight = false
	_command_age = INF
	_send_gun_age = INF
	_trigger = false
	aim = REST
	rearming = 0.0

func _physics_process(delta: float) -> void:
	if occupant == local_peer() and is_instance_valid(passenger) and not destroyed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused or passenger._is_chat_open():
			if sight:
				passenger._flight_view.select(passenger.camera,passenger._flight_view.mode)
			sight = false
			_pressed = false
			_tap = false
		if not sight:
			aim = REST
		var firing := _pressed or _tap
		_send_gun_age += delta
		if _authority:
			accept_gunner(occupant,aim,firing)
		elif world.net.is_connected and (_send_gun_age >= SEND_INTERVAL or _last_trigger != firing):
			_send_gun_age = 0.0
			_command_gun.rpc_id(1,aim,firing)
		_last_trigger = firing
		_tap = false
	elif sight:
		sight = false
		if is_instance_valid(passenger) and passenger._flight_view != null:
			passenger._flight_view.select(passenger.camera,passenger._flight_view.mode)
	super(delta)

@rpc("any_peer","unreliable_ordered")
func _command_gun(angles: Vector2, firing: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _authority and sender == occupant and _subscribers.has(sender) and world.net._accepts_client_request(sender):
		accept_gunner(sender,angles,firing)

func accept_gunner(id: int, angles: Vector2, firing: bool) -> bool:
	if not _authority or id <= 0 or id != occupant or destroyed or not angles.is_finite() or not _alive(id):
		return false
	aim = angles.clamp(MIN_AIM,MAX_AIM)
	_command_age = 0.0
	_trigger = firing
	return true

func _at_service_pad() -> bool:
	if not landed or not Base.inside(global_position.x,global_position.z) or absf(global_position.y-Base.ORIGIN.y) > .4:
		return false
	if global_position.distance_squared_to(Base.VISITOR) < 25.0:
		return true
	for i in Base.PADS.size():
		if global_position.distance_squared_to(Base.pad(i)) < 25.0:
			return true
	return false

func simulate(delta: float) -> void:
	super(delta)
	if not _authority:
		return
	_cooldown = maxf(_cooldown-delta,0.0)
	_command_age += delta
	if _command_age > INPUT_TIMEOUT or destroyed or not occupant or fuel<=0:
		_trigger = false
	if not destroyed and occupant and not _trigger and ammo < CAPACITY and _at_service_pad():
		rearming += delta
		if rearming >= REARM_SECONDS:
			ammo = CAPACITY
			rearming = 0.0
			_broadcast(true)
	else:
		rearming = 0.0
	if _trigger and rpm >= .95 and ammo > 0 and _cooldown <= .00001:
		_cooldown = SHOT_INTERVAL
		ammo -= 1
		_shoot(occupant)

func _shoot(id: int) -> void:
	# Sweep from the breech, not the barrel tip: a wall touching the nose
	# must intercept the round even when the animated barrel pokes through.
	var origin := to_global(PIVOT)
	var direction := -_gun_basis().z
	var shot := Round.new()
	shot.name = "ApacheRound"
	shot.collision_mask = FLIGHT_MASK
	shot.excluded = _exclude_rids()
	shot.shooter = _rider_proxy(id)
	if not is_instance_valid(shot.shooter):
		shot.shooter = _actor(id)
	shot.drag_coeff = .035
	shot.max_distance = MAX_RANGE
	shot.launch_speed = SPEED
	shot.velocity = direction*SPEED
	shot.impact.connect(_contact.bind(id,shot.shooter))
	shot.water_impact.connect(_splash)
	world.add_child(shot)
	shot.global_position = origin
	_send_effect(origin,direction,Effect.MUZZLE)

func _splash(point: Vector3) -> void:
	if _authority:
		_send_effect(point,Vector3.UP,Effect.WATER)

func _contact(collider, point: Vector3, distance: float, normal: Vector3, id: int, source) -> void:
	if not _authority:
		return
	var target := collider as Node
	while target != null and target != world and not (target.has_method("apply_hull_damage") \
			or target.is_in_group("wildlife") or target.is_in_group("net_player_proxy") \
			or target.is_in_group("remote_player") or target.is_in_group("ai_survivor_bot") \
			or target == world.get("player") or target.is_in_group("npc")):
		target = target.get_parent()
	if normal.is_zero_approx():
		normal = Vector3.UP
	Blast.resolve(self,point+normal*.045,id,false,target)
	var metal := target != null and target.has_method("apply_hull_damage")
	var damage := 72.0*lerpf(1.0,.8,clampf(distance/MAX_RANGE,0,1))
	if target != null and target != world:
		if metal:
			target.apply_hull_damage(120.0,id)
		elif target.is_in_group("wildlife"):
			target.take_damage(damage,false,source if is_instance_valid(source) else null)
		elif target == world.get("player"):
			if local_peer() != id and not carries(local_peer()):
				world._net_apply_damage(damage,"apache")
		elif target.is_in_group("npc") and target.has_method("take_damage"):
			target.take_damage(damage,false)
		else:
			var victim := int(target.get_meta("peer_id",0))
			if victim > 0 and victim != id and not carries(victim):
				world._net_damage_player(victim,damage,id,"apache")
	_send_effect(point,normal,Effect.METAL if metal else Effect.BLAST)

func _send_effect(point: Vector3, axis: Vector3, effect: Effect) -> void:
	if _visual != null:
		_cannon_fx(point,axis,effect)
	if _networked and world.net.is_connected:
		for peer in _subscribers:
			if world.net.peer_alive(peer) and world.net.can_send_snapshot(peer):
				_cannon_fx.rpc_id(peer,point,axis,effect)

@rpc("authority","unreliable")
func _cannon_fx(point: Vector3, axis: Vector3, effect: Effect) -> void:
	if _visual == null:
		return
	var actor = world.get("player")
	if effect == Effect.MUZZLE:
		_sound.play()
		_flash.show()
		_flash_time = .055
		if is_instance_valid(actor) and actor.has_method("_spawn_bullet_tracer"):
			actor._spawn_bullet_tracer(point+axis*1.5,axis)
	elif effect == Effect.WATER:
		DamageFX.spray(world,point)
	else:
		DamageFX.burst(world,point,axis,false,effect==Effect.METAL)
		if is_instance_valid(actor) and actor.has_method("_spawn_impact_chips"):
			actor._spawn_impact_chips(point,axis,Color(.62,.55,.4),effect==Effect.METAL)

func _orient_turret() -> void:
	_turret.global_basis = _gun_basis()

func _process(delta: float) -> void:
	super(delta)
	if occupant or rpm > 0.0:
		_orient_turret()
	if _flash_time > 0.0:
		_flash_time -= delta
		if _flash_time <= 0.0:
			_flash.hide()

func _append_payload(state: Array) -> void:
	state.append(Vector4(aim.x,aim.y,ammo,rearming))

func _read_payload(state: Array) -> void:
	if state.size() <= 14 or not state[14] is Vector4:
		return
	var data: Vector4 = state[14]
	if state[6] != local_peer():
		aim = Vector2(data.x,data.y)
	ammo = roundi(data.z)
	rearming = data.w

func save_state() -> Dictionary:
	var data := super()
	data["ammo"] = ammo
	return data

func _restore_payload(state: Dictionary) -> void:
	ammo = clampi(int(state.get("ammo",CAPACITY)),0,CAPACITY)
