extends "res://scripts/RescueHelicopter.gd"
## The pilot transmits only local turret angles and trigger pressure. The host
## owns the muzzle, rate, ammunition, trajectory and first physical contact.
const Base = preload("res://scripts/NorthAirbase.gd")
const Round = preload("res://scripts/RifleProjectile.gd")
const UNIT := 1.34
const PIVOT := Vector3(0,.811,-2.365)*UNIT
const BARREL := 1.404*UNIT
const TAIL_ROTOR := Vector3(-.694,3.11778,9.19804)
const TAIL_RADIUS := 1.43
const CAPACITY := 120
const SHOT_INTERVAL := .15
const REARM_SECONDS := 5.0
const REST := Vector2(0,-.07)
const MIN_AIM := Vector2(-1.12,-1.23)
const MAX_AIM := Vector2(1.12,.09)
const MAX_RANGE := 480.0
const SPEED := 650.0
const DRAG := .035
const GLOW_RANGE := 80.0
const CANNON_SOUND := "res://assets/audio/apache_cannon.wav"
enum Effect { MUZZLE, BLAST, METAL, WATER }

var ammo := CAPACITY
var aim := REST
var sight := false
var rearming := 0.0
var _trigger := false
var _press_aim := Vector2.INF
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
var _exterior_pitch := -.14
var _aim_range := MAX_RANGE
var _shell: MeshInstance3D
var _shell_origin := Vector3.ZERO
var _shell_direction := Vector3.ZERO
var _shell_age := 0.0
var _shell_end := 0.0

func _init() -> void:
	vehicle_kind = "apache"
	_model_unit = UNIT
	_model_path = "res://assets/models/props/apache.glb"
	# Tandem cockpit: pilot aft, copilot forward. The other views are cameras.
	_pilot_seat = Vector3(0,2.28,-1.26)
	_passenger_seats = [Vector3(0,1.88,-2.83)]
	view_seats = [Vector3(0,2.96,-1.43),Vector3(0,2.55,-3.01),
		Vector3(-.36,2.81,-1.68),Vector3(.36,2.81,-1.68),Vector3(0,3.56,2.8)]
	view_angles = [Vector3(0,-15,82),Vector3(0,-12,78),Vector3(90,-15,76),Vector3(-90,-15,76),Vector3(180,-18,78)]
	_rotor_radius = 7.30
	_rotor_height = 4.02254
	_landing_points = [Vector3(-1.054,0,-1.081),Vector3(1.054,0,-1.081),Vector3(0,0,9.51)]
	_exit_spots = [Base.APACHE_DOOR,Base.APACHE_DOOR*Vector3(-1,1,1),
		Vector3(2.15,0,-4.05),Vector3(-2.15,0,-4.05)]

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	return Vector3(absf(p.x)-1.24,p.y,p.z-clampf(p.z,-4.16,-1.94)).length()

func hull_center() -> Vector3:
	return to_global(Vector3(0,2.12,-.15)*UNIT)

func _build_hull() -> void:
	_box(Vector3(0,2.12,-.15),Vector3(1.79,2.26,5.93))
	_box(Vector3(0,2.05,-3.49),Vector3(1.56,1.53,1.47))
	_box(Vector3(0,1.87,-4.54),Vector3(.72,.79,.92))
	_box(Vector3(0,1.71,3.51),Vector3(1.1,1.52,1.52))
	_box(Vector3(0,1.37,6.69),Vector3(.63,.77,5.11))
	_box(Vector3(0,2.61,9.41),Vector3(.39,2.09,1.08))
	_box(Vector3(0,1.44,9.05),Vector3(3.18,.12,1.04))
	_box(Vector3(0,.62,9.51),Vector3(.19,1.22,.34))
	_box(Vector3(0,3.84,0),Vector3(.52,1.52,.52))
	_box(Vector3(0,4.86,0),Vector3(1.31,.47,1.31))
	_box(Vector3(0,2.67,1.71),Vector3(2.66,1.03,2.91))
	for s in [-1,1]:
		_box(Vector3(s*1.98,1.37,-.21),Vector3(1.32,.53,1.6))
		_box(Vector3(s*1.72,1.88,.42),Vector3(1.93,.35,1.23))
		_box(Vector3(s*1.054,.33,-1.081),Vector3(.2,.64,.65))
	_tail_disc = _disc(TAIL_ROTOR*UNIT,TAIL_RADIUS*UNIT,.23*UNIT)
	_tail_disc.rotation.z = PI*.5

func _setup_model() -> void:
	super()
	_damage_fx.vent = Vector3(0,3.1,1.54)*UNIT
	_engine.position.y = _rotor_height-.65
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
	# The incandescent base is visible for less than a shot interval. Reuse
	# one independent, compact projectile, never a muzzle-to-target line.
	_shell = MeshInstance3D.new()
	_shell.name = "CannonShell"
	_shell.top_level = true
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shell := CapsuleMesh.new()
	shell.radius = .083
	shell.height = .29
	shell.radial_segments = 8
	shell.rings = 3
	shell.material = flare
	_shell.mesh = shell
	_shell.hide()
	add_child(_shell)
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
	if event is InputEventMouseMotion:
		if sight:
			aim = (aim-event.relative*actor.mouse_sensitivity*.54).clamp(MIN_AIM,MAX_AIM)
			return true
		if actor._flight_view.mode == Cockpit.EXTERIOR:
			actor._rowing_view_yaw -= event.relative.x*actor.mouse_sensitivity
			_exterior_pitch = clampf(_exterior_pitch-event.relative.y*actor.mouse_sensitivity,-1.32,.24)
			return true
	return false

func _exterior_view(actor: Node) -> Transform3D:
	# Put the aircraft below the crosshair. The same ray drives the view
	# and the local turret, including a click in the same tick as mouse look.
	var axis := global_basis*Basis.from_euler(Vector3(_exterior_pitch,actor._rowing_view_yaw,0))
	return Transform3D(axis,global_position+(Vector3.UP*2.0+axis.y*4.6)*UNIT)

func _track_exterior(actor: Node) -> void:
	var view := _exterior_view(actor)
	var target := view.origin-view.basis.z*MAX_RANGE
	var ray := PhysicsRayQueryParameters3D.create(view.origin,target,FLIGHT_MASK,_exclude_rids())
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		target = hit.position
	# Correct the parallax between the chase camera and the chin turret.
	# Only angles travel to the server; the barrel cannot shoot through cover.
	var offset := to_local(target)-PIVOT
	_aim_range = offset.length()
	aim = Vector2(atan2(-offset.x,-offset.z),atan2(offset.y,Vector2(offset.x,offset.z).length())).clamp(MIN_AIM,MAX_AIM)

func _gun_basis(angles: Vector2 = aim) -> Basis:
	var pitch := maxf(angles.y,.0) if landed else angles.y
	return global_basis*Basis.from_euler(Vector3(pitch,angles.x,0))

func sight_camera(actor: Node) -> bool:
	if actor != passenger or destroyed:
		return false
	if not sight:
		if actor._flight_view.mode != Cockpit.EXTERIOR:
			return false
		var view := _exterior_view(actor)
		var desired: Vector3 = view.origin+view.basis.z*(actor._rowing_view_dist+11.0)
		var ray := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*2.0,desired,1,_exclude_rids())
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		view.origin = desired if hit.is_empty() else hit.position+hit.normal*.2
		actor.camera.global_transform = view
		return true
	var basis := _gun_basis()
	actor.camera.near = .04
	actor.camera.fov = 42
	actor.camera.global_transform = Transform3D(basis,to_global(PIVOT)-basis.z*(BARREL+.2))
	return true

func reticle_position(camera: Camera3D) -> Vector2:
	var target := to_global(PIVOT)-_gun_basis().z*maxf(3,_aim_range)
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
	_press_aim = Vector2.INF
	aim = REST
	_exterior_pitch = -.14
	_aim_range = MAX_RANGE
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
			if passenger._flight_view != null and passenger._flight_view.mode == Cockpit.EXTERIOR:
				_track_exterior(passenger)
			else:
				aim = REST
				_aim_range = MAX_RANGE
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
	# A network poll can deliver both edges before physics runs. Keep the
	# press and its aim for one step, never a backlog of shots during cooldown.
	if firing and not _trigger:
		_press_aim = aim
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
		_press_aim = Vector2.INF
	var shot_aim := aim if _trigger else _press_aim
	_press_aim = Vector2.INF
	if not destroyed and occupant and not shot_aim.is_finite() and ammo < CAPACITY and _at_service_pad():
		rearming += delta
		if rearming >= REARM_SECONDS:
			ammo = CAPACITY
			rearming = 0.0
			_broadcast(true)
	else:
		rearming = 0.0
	if shot_aim.is_finite() and rpm >= .95 and ammo > 0 and _cooldown <= .00001:
		_cooldown = SHOT_INTERVAL
		ammo -= 1
		_shoot(occupant,shot_aim)

func _shoot(id: int, angles: Vector2 = aim) -> void:
	# Sweep from the breech, not the barrel tip: a wall touching the nose
	# must intercept the round even when the animated barrel pokes through.
	var origin := to_global(PIVOT)
	var direction := -_gun_basis(angles).z
	var shot := Round.new()
	shot.name = "ApacheRound"
	shot.collision_mask = FLIGHT_MASK
	shot.excluded = _exclude_rids()
	shot.shooter = _rider_proxy(id)
	if not is_instance_valid(shot.shooter):
		shot.shooter = _actor(id)
	shot.drag_coeff = DRAG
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
	# FlightTrees belongs to the streaming vehicle, not to its armour.
	var target: Node = null if collider is Trees else collider as Node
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
		_shell_origin = point
		_shell_direction = axis
		_shell_age = 0.0
		var ray := PhysicsRayQueryParameters3D.create(point,point+axis*GLOW_RANGE,FLIGHT_MASK,_exclude_rids())
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		_shell_end = GLOW_RANGE if hit.is_empty() else point.distance_to(hit.position)
		_shell.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,axis)),point+axis*BARREL)
		_shell.visible = _shell_end > BARREL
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
	if _shell.visible:
		_shell_age += delta
		var d := SPEED*_shell_age*(1.0-.5*DRAG*_shell_age)
		_shell.visible = d < _shell_end
		_shell.global_position = _shell_origin+_shell_direction*d+Vector3.DOWN*4.905*_shell_age*_shell_age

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
