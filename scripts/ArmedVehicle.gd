extends "res://scripts/RescueHelicopter.gd"
## The Apache's chin turret and the Humvee's roof ring fire the same round.
## The gunner transmits only local turret angles and trigger pressure. The host
## owns the muzzle, rate, ammunition, trajectory and first physical contact.
const Round = preload("res://scripts/RifleProjectile.gd")
const Strike = preload("res://scripts/CannonStrike.gd")
const Stores = preload("res://scripts/CannonStores.gd")
const CAPACITY := Stores.BELT
const SHOT_INTERVAL := .15
const REARM_SECONDS := 5.0
const MAX_RANGE := 480.0
const SPEED := 650.0
const DRAG := .035
const GLOW_RANGE := 80.0
const CANNON_SOUND := "res://assets/audio/apache_cannon.wav"
enum Effect { MUZZLE, BLAST, METAL, WATER }

var ammo := CAPACITY
var aim := Vector2.ZERO
var sight := false
var rearming := 0.0
var _magazine := ""
var _rest_aim := Vector2.ZERO
var _min_aim := Vector2(-1,-1)
var _max_aim := Vector2(1,1)
var _barrel := 1.0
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
var _impact_fx: Script

func gunner_id() -> int:
	return occupant if armed else 0

func gunner_actor() -> Node3D:
	return passenger if armed else null

func can_fire() -> bool:
	return not destroyed and gunner_id() != 0

## Breech in the hull's frame. It moves with the ring on the Humvee.
func _breech(_angles: Vector2) -> Vector3:
	return Vector3.ZERO

func _at_service_pad() -> bool:
	return at_depot()

func _service_depot() -> String:
	if destroyed or not _at_service_pad() or not is_instance_valid(world.get("war_damage")):
		return ""
	return Stores.depot(world,global_position,road_vehicle)

func service_stock() -> int:
	var depot := _service_depot()
	return -1 if depot.is_empty() else world.war_damage.stock(depot)

func _limit_aim(angles: Vector2) -> Vector2:
	return angles.clamp(_min_aim,_max_aim)

func _setup_gun(mount: Node3D) -> void:
	_impact_fx = load("res://scripts/CannonImpactFX.gd")
	_turret = mount
	_flash = MeshInstance3D.new()
	_flash.mesh = preload("res://scripts/CombatMuzzleFlash.gd").jet_mesh()
	_flash.scale = Vector3(2.1,2.1,2.7)
	_flash.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var flare := StandardMaterial3D.new()
	flare.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	flare.albedo_color = Color(1,.81,.36)
	flare.emission_enabled = true
	flare.emission = Color(1,.51,.13)
	flare.emission_energy_multiplier = 4.0
	_flash.hide()
	_turret.get_node("Muzzle").add_child(_flash)
	# The incandescent base is visible for less than a shot interval. Reuse
	# one independent, compact projectile, never a muzzle-to-target line.
	_shell = MeshInstance3D.new()
	_shell.name = "CannonShell"
	_shell.top_level = true
	_shell.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var shell := CapsuleMesh.new()
	shell.radius = .043
	shell.height = .42
	shell.radial_segments = 8
	shell.rings = 3
	shell.material = flare
	_shell.mesh = shell
	_shell.hide()
	add_child(_shell)
	_sound = AudioStreamPlayer3D.new()
	_sound.bus = DamageFX.strike_bus()
	_sound.stream = load(CANNON_SOUND)
	_sound.max_polyphony = 4
	_sound.unit_size = 24.0
	_sound.max_distance = 460.0
	_sound.position = _breech(_rest_aim)
	add_child(_sound)
	aim = _rest_aim
	_orient_turret()

func _idle_aim() -> Vector2:
	return _rest_aim

## The muzzle view follows the bore line directly, without the parallax ray.
func _bore_view(actor: Node) -> bool:
	return sight and actor == gunner_actor()

func weapon_input(actor: Node, event: InputEvent) -> bool:
	if not armed or destroyed or actor != gunner_actor() or gunner_id() != local_peer():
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
		if _bore_view(actor):
			aim = _limit_aim(aim-event.relative*actor.mouse_sensitivity*(.54 if sight else 1.0))
			return true
		if actor._flight_view.mode == Cockpit.EXTERIOR:
			actor._rowing_view_yaw -= event.relative.x*actor.mouse_sensitivity
			_exterior_pitch = clampf(_exterior_pitch-event.relative.y*actor.mouse_sensitivity,-1.32,maxf(.24,_max_aim.y))
			return true
	return false

func _exterior_view(actor: Node) -> Transform3D:
	# Put the vehicle below the crosshair. The same ray drives the view
	# and the local turret, including a click in the same tick as mouse look.
	var axis := global_basis*Basis.from_euler(Vector3(_exterior_pitch,actor._rowing_view_yaw,0))
	return Transform3D(axis,global_position+(Vector3.UP*2.0+axis.y*4.6)*_model_unit)

func _chase_distance(actor: Node) -> float:
	return actor._rowing_view_dist+11.0

func _track_exterior(actor: Node) -> void:
	var view := _exterior_view(actor)
	var target := view.origin-view.basis.z*MAX_RANGE
	var ray := PhysicsRayQueryParameters3D.create(view.origin,target,FLIGHT_MASK,_exclude_rids())
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		target = hit.position
	target = Strike.rig_contact(view.origin,target,world)
	# Correct the parallax between the chase camera and the gun. Only angles
	# travel to the server; the barrel cannot shoot through cover.
	var local := to_local(target)
	var bearing := local-_breech(aim)
	aim = _limit_aim(_bearing(local))
	_aim_range = bearing.length()

func _bearing(local: Vector3) -> Vector2:
	var offset := local-_breech(aim)
	return Vector2(atan2(-offset.x,-offset.z),atan2(offset.y,Vector2(offset.x,offset.z).length()))

func _gun_basis(angles: Vector2 = aim) -> Basis:
	return global_basis*Basis.from_euler(Vector3(angles.y,angles.x,0))

func sight_camera(actor: Node) -> bool:
	if not armed or destroyed or actor != gunner_actor():
		return false
	if not _bore_view(actor):
		if actor._flight_view.mode != Cockpit.EXTERIOR:
			return false
		var view := _exterior_view(actor)
		var desired: Vector3 = view.origin+view.basis.z*_chase_distance(actor)
		var ray := PhysicsRayQueryParameters3D.create(global_position+Vector3.UP*2.0,desired,1,_exclude_rids())
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		view.origin = desired if hit.is_empty() else hit.position+hit.normal*.2
		actor.camera.global_transform = view
		return true
	var basis := _gun_basis()
	actor.camera.near = .04
	actor.camera.fov = 42
	actor.camera.global_transform = Transform3D(basis,to_global(_breech(aim))-basis.z*(_barrel+.2))
	return true

func reticle_position(camera: Camera3D) -> Vector2:
	var target := to_global(_breech(aim))-_gun_basis().z*maxf(3,_aim_range)
	return Vector2.INF if camera.is_position_behind(target) else camera.unproject_position(target)

func _reset_gun() -> void:
	_pressed = false
	_tap = false
	_last_trigger = false
	sight = false
	_command_age = INF
	_send_gun_age = INF
	_trigger = false
	_press_aim = Vector2.INF
	aim = _rest_aim
	_exterior_pitch = -.14
	_aim_range = MAX_RANGE
	rearming = 0.0
	_magazine = ""

func _physics_process(delta: float) -> void:
	if armed:
		_aim_locally(delta)
	super(delta)

func _aim_locally(delta: float) -> void:
	var actor := gunner_actor()
	if gunner_id() == local_peer() and is_instance_valid(actor) and not destroyed:
		if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused or actor._is_chat_open():
			if sight:
				actor._flight_view.select(actor.camera,actor._flight_view.mode)
			sight = false
			_pressed = false
			_tap = false
		if not _bore_view(actor):
			if actor._flight_view != null and actor._flight_view.mode == Cockpit.EXTERIOR:
				_track_exterior(actor)
			else:
				aim = _idle_aim()
				_aim_range = MAX_RANGE
		var firing := _pressed or _tap
		_send_gun_age += delta
		if _authority:
			accept_gunner(gunner_id(),aim,firing)
		elif world.net.is_connected and (_send_gun_age >= SEND_INTERVAL or _last_trigger != firing):
			_send_gun_age = 0.0
			_command_gun.rpc_id(1,aim,firing)
		_last_trigger = firing
		_tap = false
	elif sight:
		sight = false
		if is_instance_valid(actor) and actor._flight_view != null:
			actor._flight_view.select(actor.camera,actor._flight_view.mode)

@rpc("any_peer","unreliable_ordered")
func _command_gun(angles: Vector2, firing: bool) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _authority and sender == gunner_id() and _subscribers.has(sender) and world.net._accepts_client_request(sender):
		accept_gunner(sender,angles,firing)

func accept_gunner(id: int, angles: Vector2, firing: bool) -> bool:
	if not _authority or id <= 0 or id != gunner_id() or destroyed or not angles.is_finite() or not _alive(id):
		return false
	aim = _limit_aim(angles)
	_command_age = 0.0
	# A network poll can deliver both edges before physics runs. Keep the
	# press and its aim for one step, never a backlog of shots during cooldown.
	if firing and not _trigger:
		_press_aim = aim
	_trigger = firing
	return true

func simulate(delta: float) -> void:
	super(delta)
	if armed and _authority:
		_fire_control(delta)

func _fire_control(delta: float) -> void:
	_cooldown = maxf(_cooldown-delta,0.0)
	_command_age += delta
	var gunner := gunner_id()
	# A held trigger refreshes at 15 Hz. The driving timeout spans several
	# rounds; one press must not repeat if the release packet is lost.
	if _command_age > SHOT_INTERVAL or destroyed or not gunner or (gunner == occupant and fuel <= 0):
		_trigger = false
		_press_aim = Vector2.INF
	var shot_aim := aim if _trigger else _press_aim
	_press_aim = Vector2.INF
	var depot := ""
	if _authority and gunner and not shot_aim.is_finite() and ammo < CAPACITY:
		depot = _service_depot()
	if _magazine != depot:
		_magazine = depot
		rearming = 0.
	if not depot.is_empty() and world.war_damage.stock(depot)>0:
		rearming += delta
		if rearming >= REARM_SECONDS:
			ammo += world.war_damage.rearm(depot,CAPACITY-ammo)
			rearming = 0.0
			_broadcast(true)
	else:
		rearming = 0.0
	if shot_aim.is_finite() and can_fire() and ammo > 0 and _cooldown <= .00001:
		_cooldown = SHOT_INTERVAL
		ammo -= 1
		_shoot(gunner,shot_aim)

func _shoot(id: int, angles: Vector2 = aim) -> void:
	# Sweep from the breech, not the barrel tip: a wall touching the nose
	# must intercept the round even when the animated barrel pokes through.
	var origin := to_global(_breech(angles))
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.combat_at(origin)
	var direction := -_gun_basis(angles).z
	var shot := Round.new()
	shot.name = "ApacheRound"
	shot.collision_mask = FLIGHT_MASK
	shot.excluded = _exclude_rids()
	shot.break_glass = true
	for glass: WindowGlass in get_meta(WindowGlass.LINKS,[]):
		shot.excluded.append(glass.get_rid())
	shot.shooter = _rider_proxy(id)
	if not is_instance_valid(shot.shooter):
		shot.shooter = _actor(id)
	shot.drag_coeff = DRAG
	shot.max_distance = MAX_RANGE
	shot.launch_speed = SPEED
	shot.velocity = direction*SPEED
	shot.crown_sweep = Strike.overhead_on_path.bind(world)
	shot.impact.connect(_contact.bind(id,shot.shooter,direction))
	shot.water_impact.connect(_splash.bind(direction))
	world.add_child(shot)
	shot.global_position = origin
	_send_effect(origin,direction,Effect.MUZZLE)

func _splash(point: Vector3, direction := Vector3.DOWN) -> void:
	if _authority:
		_send_effect(point,direction,Effect.WATER)

func _contact(collider, point: Vector3, distance: float, normal: Vector3, id: int, source, direction := Vector3.ZERO) -> void:
	if not _authority:
		return
	# FlightTrees belongs to the streaming vehicle, not to its armour.
	var target: Node = null if collider is Trees else collider as Node
	while target != null and target != world and not (target.has_method("apply_hull_damage") or target.has_method("sink_from_cannon") \
			or target.is_in_group("wildlife") or target.is_in_group("net_player_proxy") \
			or target.is_in_group("remote_player") or target.is_in_group("ai_survivor_bot") \
			or target == world.get("player") or target.is_in_group("npc")):
		target = target.get_parent()
	if normal.is_zero_approx():
		normal = Vector3.UP
	Blast.resolve(self,point+normal*.045,id,false,target)
	if target != null and target.has_method("sink_from_cannon"):
		# The vessel's reliable transition carries the one explosion. Never
		# leave a terrain decal or a second shell report at the old waterline.
		if target.sink_from_cannon(point):
			Strike.save_soon(world)
		return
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
	else:
		Strike.resolve(self,collider,point,normal,direction,distance)
	_send_effect(point,normal,Effect.METAL if metal else Effect.BLAST)

func _send_effect(point: Vector3, axis: Vector3, effect: Effect) -> void:
	if _visual != null:
		_cannon_fx(point,axis,effect)
	if _networked and world.net.is_connected:
		for peer in _subscribers:
			if not world.net.can_send_snapshot(peer):
				continue
			if effect in [Effect.BLAST,Effect.METAL]:
				_cannon_contact.rpc_id(peer,point,axis,effect,Time.get_unix_time_from_system())
			else:
				_cannon_fx.rpc_id(peer,point,axis,effect)

# Order actual contacts with the structural changes on the reliable channel.
# Neither a late join nor a stalled connection should replay a firefight.
@rpc("authority","reliable")
func _cannon_contact(point: Vector3, axis: Vector3, effect: Effect, stamp: float) -> void:
	var age := maxf(0.,world.net.world_unix_time()-stamp)
	if age<=.75:
		_cannon_fx(point,axis,effect,age)

@rpc("authority","unreliable")
func _cannon_fx(point: Vector3, axis: Vector3, effect: Effect, age := 0.) -> void:
	if _visual == null or _turret == null:
		return
	var actor = world.get("player")
	if effect == Effect.MUZZLE:
		_sound.play()
		_flash.rotation.z = Time.get_ticks_msec() * .027
		_flash.show()
		_flash_time = .055
		_shell_origin = point
		_shell_direction = axis
		_shell_age = 0.0
		var ray := PhysicsRayQueryParameters3D.create(point,point+axis*GLOW_RANGE,FLIGHT_MASK,_exclude_rids())
		var hit := get_world_3d().direct_space_state.intersect_ray(ray)
		_shell_end = GLOW_RANGE if hit.is_empty() else point.distance_to(hit.position)
		_shell.global_transform = Transform3D(Basis(Quaternion(Vector3.UP,axis)),point+axis*_barrel)
		_shell.visible = _shell_end > _barrel
	elif effect == Effect.WATER:
		DamageFX.spray(world,point,axis)
	else:
		_impact_fx.strike(world,point,axis,effect==Effect.METAL,age)
		if is_instance_valid(actor) and actor.has_method("_spawn_impact_chips"):
			actor._spawn_impact_chips(point,axis,Color(.62,.55,.4),effect==Effect.METAL)

## Reliable and sent before the stump: observers see the trunk go over.
func send_fall(at: Vector3, direction: Vector3) -> void:
	if _visual != null:
		Strike.animate_fall(world,at,direction)
	if _networked and world.net.is_connected:
		for peer in _subscribers:
			if world.net.peer_alive(peer):
				_tree_falls.rpc_id(peer,at,direction)

@rpc("authority","reliable")
func _tree_falls(at: Vector3, direction: Vector3) -> void:
	if at.is_finite() and direction.is_finite():
		Strike.animate_fall(world,at,direction)

func _orient_turret() -> void:
	_turret.global_basis = _gun_basis()

func _process(delta: float) -> void:
	super(delta)
	if armed:
		_present_gun(delta)

func _present_gun(delta: float) -> void:
	if occupant or gunner_id() or rpm > 0.0:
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
	if armed:
		state.append(Vector4(aim.x,aim.y,ammo,rearming))

func _read_payload(state: Array) -> void:
	if not armed or state.size() <= 14 or not state[14] is Vector4:
		return
	var data: Vector4 = state[14]
	if gunner_id() != local_peer():
		aim = Vector2(data.x,data.y)
	ammo = roundi(data.z)
	rearming = data.w

func save_state() -> Dictionary:
	var data := super()
	if armed:
		data["ammo"] = ammo
		if rearming>0. and not _magazine.is_empty():
			data["rearming"] = rearming
			data["armoury"] = _magazine
	return data

func _restore_payload(state: Dictionary) -> void:
	if armed:
		ammo = clampi(int(state.get("ammo",CAPACITY)),0,CAPACITY)
		_magazine = ""
		rearming = 0.
		# Only time spent manning this gun at the same depot counts. The
		# first physics tick rechecks the restored rider and remaining stock.
		var elapsed = state.get("rearming",0.)
		var depot = state.get("armoury","")
		if (elapsed is float or elapsed is int) and elapsed>0. and elapsed<REARM_SECONDS \
				and depot is String and not depot.is_empty() and depot==_service_depot():
			_magazine = depot
			rearming = elapsed
