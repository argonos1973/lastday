extends CharacterBody3D
## Single-pilot, server-simulated military transport. The airframe owns flight;
## PlayerController supplies the existing seated rig, orbit camera and IK.
signal impacted(strength: float)

const Lang = preload("res://scripts/GameLang.gd")
const Cockpit = preload("res://scripts/HelicopterCockpit.gd")
const FlightDisplay = preload("res://scripts/HelicopterDisplay.gd")
const DamageFX = preload("res://scripts/HelicopterDamageFX.gd")
const Sea = preload("res://scripts/SeaSwell.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
# World solids, roof-only surfaces and the dedicated flight collision layer.
const FLIGHT_MASK := 1 | 4 | preload("res://scripts/MountainRidge.gd").AIRCRAFT_LAYER
const MODEL := "res://assets/models/props/rescue_helicopter.glb"
const SEAT := Vector3(.43, 1.10, -1.10)
const ALTITUDE_LIMIT := 180.0
const MAX_SPEED := 32.0
const SEND_INTERVAL := 1.0 / 15.0
const INPUT_TIMEOUT := .4
const PEER_TIMEOUT := 8000
const MAX_HEALTH := 600.0
const HULL_CENTER := Vector3(0, 1.38, -.46)

var world: Node
var health := MAX_HEALTH
var destroyed: bool:
	get: return health <= 0.0
var occupant := 0
var passenger: Node3D
var occupant_standing := false
var rowing := false
var hull_swell := Transform3D.IDENTITY
var landed := true
var rpm := 0.0
var _parked := Transform3D.IDENTITY
var _return_point := Vector3.ZERO
var _controls := Vector4.ZERO # forward, yaw left, right, vertical
var _yaw_rate := 0.0
var _input_age := 0.0
var _send_age := 0.0
var _subscribers := {}
var _serial := 0
var _networked := false
var _authority := true
var _target := Transform3D.IDENTITY
var _arrival_age := 0.0
var _trees := Trees.new()
var _impact_wait := 0.0
var _impact_kick := 0.0
var _visual: Node3D
var _damage_fx: DamageFX
var _rotor_disc: CollisionShape3D
var _main_rotor: Node3D
var _tail_rotor: Node3D
var _linkage: Cockpit.Linkage
var _engine: AudioStreamPlayer3D
var _impact_sound: AudioStreamPlayer3D
var _engine_load := 0.0
var _readout: FlightDisplay
var _readout_timer := 0.0
var _exit := Vector3.ZERO
var _proxy_collision: PhysicsBody3D
# client_id del piloto cuya desconexion devolvio la aeronave al aparcamiento.
# Al reconectar recibe el aviso de por que el helicoptero no esta donde lo dejo,
# y se limpia. Viaja en el savegame porque el caso tipico es el reinicio del
# servidor con alguien a los mandos.
var _return_notice_cid := ""
var _return_notice_pos := Vector3.ZERO
var _notice_poll := 0.0

func _ready() -> void:
	world = get_parent()
	_networked = world.get("net") != null and world.net.is_connected
	_authority = not _networked or world.net.is_host
	_parked = global_transform
	_target = _parked
	process_priority = 100
	collision_layer = 1
	collision_mask = FLIGHT_MASK
	add_to_group("interactable")
	add_child(_trees)
	_box(HULL_CENTER, Vector3(2.12, 2.64, 4.93))
	_box(Vector3(0, 1.89, 4.45), Vector3(.53, .69, 5.94))
	_box(Vector3(.16, 2.27, 7.24), Vector3(.58, 1.88, 1.99))
	_rotor_disc = CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = 5.35
	shape.height = .12
	_rotor_disc.shape = shape
	_rotor_disc.position.y = 3.40
	add_child(_rotor_disc)
	if world.get("net") == null or not world.net.is_dedicated_server:
		_visual = load(MODEL).instantiate()
		add_child(_visual)
		_linkage = Cockpit.Linkage.new(_visual)
		_damage_fx = DamageFX.new()
		add_child(_damage_fx)
		_damage_fx.setup(_visual)
		_main_rotor = _visual.find_child("MainRotor", true, false)
		_tail_rotor = _visual.find_child("TailRotor", true, false)
		_engine = AudioStreamPlayer3D.new()
		_engine.name = "Rotor"
		_engine.position.y = 2.45
		_engine.stream = load("res://assets/audio/helicopter_rotor.wav")
		_engine.max_distance = 325.0
		_engine.unit_size = 17.0
		_engine.max_db = -3.0
		_engine.volume_db = -50.0
		add_child(_engine)
		_impact_sound = AudioStreamPlayer3D.new()
		_impact_sound.name = "CabinImpact"
		_impact_sound.stream = load(DamageFX.IMPACT)
		_impact_sound.unit_size = 14.0
		_impact_sound.max_distance = 145.0
		add_child(_impact_sound)
		connect(&"impacted", _play_impact)
	else:
		set_process(false)
	if not _authority:
		# Do not display a duplicate at the pad while waiting for the real position.
		visible = false
		collision_layer = 0
		_subscribe.rpc_id(1)

func _box(center: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = center
	add_child(col)

func local_peer() -> int:
	return world.net.get_my_id() if _networked else 1

func hull_center() -> Vector3:
	return to_global(HULL_CENTER)

# Only a resolved collision in the local simulation or on the host can
# change durability. This is deliberately not a client-callable RPC.
func apply_hull_damage(amount: float, source_id: int) -> bool:
	if not _authority or destroyed or not is_finite(amount) or amount <= 0.0:
		return false
	if source_id == occupant or source_id <= 0:
		return false
	_set_health(maxf(0.0, health - amount), true)
	if destroyed:
		_controls = Vector4.ZERO
		_yaw_rate = 0.0
		if landed:
			_finish_crash()
			return true
	_broadcast(true)
	return true

func _set_health(value: float, live: bool) -> void:
	if health == value:
		return
	var old := health
	health = value
	if destroyed != (old <= 0.0):
		# The swept rotor disc only exists while the aircraft can fly.
		_rotor_disc.set_deferred("disabled", destroyed)
		_trees.clear()
	if is_instance_valid(_damage_fx):
		_damage_fx.set_condition(health / MAX_HEALTH, destroyed, live)
	_readout_timer = 0
	if not live or health >= old:
		return
	if not destroyed:
		_impact(clampf((old-health) / MAX_HEALTH * 3.0, .13, .55))
		if not occupant:
			_impact_kick = 0.0
	if is_instance_valid(passenger) and passenger == world.get("player"):
		if destroyed:
			passenger.notice.emit(Lang.t("Helicóptero destruido", "Helicopter destroyed"))
		elif old > MAX_HEALTH * .35 and health <= MAX_HEALTH * .35:
			passenger.notice.emit(Lang.t("Daños críticos en el helicóptero", "Critical helicopter damage"))

func pilot_position() -> Vector3:
	return to_global(SEAT - Vector3.UP * .52)

func rider_pose(_actor: Node) -> Dictionary:
	return _linkage.rider_pose(SEAT) if _linkage != null else {}

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	return Vector3(absf(p.x) - 1.16, p.y, p.z + 1.24).length()

func can_board_from(pos: Vector3) -> bool:
	return not destroyed and landed and boarding_distance(pos) < 1.85 and absf(pos.y - global_position.y) < 1.0

func get_interaction_text(_actor = null) -> String:
	if destroyed:
		return Lang.t("Helicóptero destruido", "Helicopter destroyed")
	if occupant:
		return Lang.t("Helicóptero ocupado", "Helicopter occupied")
	return Lang.t("[F] Pilotar helicóptero militar", "[F] Fly military helicopter")

func passenger_prompt() -> String:
	if destroyed:
		return Lang.t("Sin control", "Out of control")
	if landed and rpm < .95:
		return Lang.t("Arrancando rotor", "Starting rotor")
	return Lang.t("En tierra", "Landed") if landed else "%d m  ·  %d km/h" % [
		roundi(global_position.y), roundi(Vector2(velocity.x, velocity.z).length() * 3.6)]

func interact(actor: Node) -> void:
	if occupant or actor != world.get("player") or not can_board_from(actor.global_position):
		return
	if actor.is_dead or actor.is_sleeping or actor._interact_busy or actor._consumption_pending or is_instance_valid(actor.rowing_boat):
		return
	if actor.get_held_item() != null:
		actor._store_held_item()
		if actor.get_held_item() != null:
			actor.notice.emit(Lang.t("Guarda el objeto para pilotar.", "Free your hands to fly."))
			return
	if _authority:
		try_board(local_peer())
	else:
		_request_seat.rpc_id(1, true)

func request_exit() -> void:
	if occupant != local_peer():
		return
	if not landed:
		if is_instance_valid(passenger):
			passenger.notice.emit(Lang.t("Aterriza en suelo llano antes de salir.", "Land on level ground before exiting."))
		return
	if _authority:
		try_exit(occupant)
	else:
		_request_seat.rpc_id(1, false)

func _actor(id: int) -> Node3D:
	if id == local_peer():
		return world.get("player")
	return world.remote_players.get(id) if world.get("remote_players") is Dictionary else null

func _proxy(id: int) -> Node3D:
	return world.server_proxies.get(id) if world.get("server_proxies") is Dictionary else null

func _alive(id: int) -> bool:
	if id <= 0:
		return false
	var actor := _actor(id)
	if is_instance_valid(actor) and actor.get("is_dead") == true:
		return false
	if not _networked:
		return id == 1 and is_instance_valid(actor)
	var data: Dictionary = world.net.players.get(id, {})
	if data.is_empty() or data.get("offline", false) or str(data.get("anim", "")).begins_with("dead"):
		return false
	if id != local_peer() and Time.get_ticks_msec() - int(data.get("last_seen", 0)) > PEER_TIMEOUT:
		return false
	var proxy := _proxy(id)
	return not is_instance_valid(proxy) or not (proxy.get_meta("proxy_dead",false) or proxy.get_meta("reconnecting",false))

func try_board(id: int) -> bool:
	if not _authority or destroyed or occupant != 0 or not landed or not _alive(id):
		return false
	if world.has_method("occupied_boat") and world.occupied_boat(id) != null:
		return false
	var actor := _actor(id)
	var proxy := _proxy(id)
	var pos: Vector3
	if is_instance_valid(proxy):
		pos = proxy.global_position
	elif is_instance_valid(actor):
		if actor.get("is_sleeping") == true or is_instance_valid(actor.get("rowing_boat")):
			return false
		pos = actor.global_position
	else:
		return false
	if not can_board_from(pos):
		return false
	occupant = id
	_return_point = pos
	_controls = Vector4.ZERO
	_input_age = 0.0
	if proxy is PhysicsBody3D:
		_proxy_collision = proxy
		add_collision_exception_with(proxy)
	_attach_pilot()
	_sync_pilot()
	_broadcast(true)
	return true

func try_exit(id: int) -> bool:
	if not _authority or not landed or id <= 0 or id != occupant:
		return false
	var point := _exit_point()
	if not point.is_finite():
		return false
	_release(point)
	return true

func release_disconnected_peer(id: int) -> void:
	_subscribers.erase(id)
	if _authority and id == occupant and id > 0:
		_return_to_parking()

# El aviso espera a que el piloto reconecte y este dentro del mundo: sin pos
# todavia no hay personaje que lo lea. Se entrega una vez y se limpia guardando,
# para que no vuelva a salir en el siguiente arranque.
func _poll_return_notice(delta: float) -> void:
	if _return_notice_cid.is_empty() or not _networked:
		return
	_notice_poll -= delta
	if _notice_poll > 0.0:
		return
	_notice_poll = 1.0
	for pid in world.net.players:
		var pl: Dictionary = world.net.players[pid]
		if str(pl.get("client_id", "")) != _return_notice_cid or pl.get("offline", false):
			continue
		if not pl.has("pos") or not world.net.peer_alive(pid):
			return
		_return_notice_cid = ""
		_deliver_return_notice(pid, Lang.t(
			"El helicóptero regresó a su aparcamiento cuando te desconectaste en vuelo.",
			"The helicopter returned to its parking spot when you disconnected mid-flight."))
		if world.has_method("_save_world_change_silent"):
			world.call_deferred("_save_world_change_silent")
		return

func _deliver_return_notice(pid: int, text: String) -> void:
	world.net.notice_to_client.rpc_id(pid, text)

func _return_to_parking() -> void:
	# A dead or silent pilot can still be connected. Keep sending them the
	# authoritative seat change until their transport actually disconnects.
	if destroyed:
		# Losing the pilot must not teleport a falling wreck back to the pad.
		_release(_return_point, false)
		return
	if _networked and world.net.players.has(occupant):
		var cid := str(world.net.players[occupant].get("client_id", ""))
		if not cid.is_empty() and global_transform.origin.distance_squared_to(_parked.origin) > 4.0:
			_return_notice_cid = cid
			_return_notice_pos = _parked.origin
	global_transform = _parked
	_release(_return_point)
	if not _return_notice_cid.is_empty() and world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")

func _release(point: Vector3, stopped := true) -> void:
	var old_id := occupant
	occupant = 0
	landed = stopped
	_exit = point
	if stopped:
		velocity = Vector3.ZERO
	_yaw_rate = 0.0
	_controls = Vector4.ZERO
	_trees.clear()
	_impact_wait = 0.0
	_impact_kick = 0.0
	if is_instance_valid(_proxy_collision):
		remove_collision_exception_with(_proxy_collision)
	_proxy_collision = null
	_detach_pilot()
	var proxy := _proxy(old_id)
	if is_instance_valid(proxy):
		proxy.global_position = point
		proxy.set_meta("saved_pos", point)
	if _networked and world.net.players.has(old_id):
		world.net.players[old_id]["pos"] = point
	_broadcast(true)

func _attach_pilot() -> void:
	var actor := _actor(occupant)
	if not is_instance_valid(actor) or actor.get("is_dead") == true or actor.get("third_person_model") == null:
		return
	if not is_instance_valid(passenger):
		actor.begin_rowing(self)
		if actor.rowing_boat != self:
			return
		passenger = actor
		if actor is PhysicsBody3D:
			add_collision_exception_with(actor)
	passenger.global_position = pilot_position()
	passenger.rotation.y = rotation.y

func _detach_pilot() -> void:
	_controls = Vector4.ZERO
	if _linkage != null:
		_linkage.drive(Vector4.ZERO, 0)
	if is_instance_valid(_readout):
		_readout.hide()
	if is_instance_valid(passenger):
		if passenger is PhysicsBody3D:
			remove_collision_exception_with(passenger)
		if passenger.get("rowing_boat") == self:
			passenger.end_rowing(_exit)
	passenger = null

func _sync_pilot() -> void:
	var pos := pilot_position()
	var proxy := _proxy(occupant)
	if is_instance_valid(proxy):
		proxy.global_position = pos
	if _networked and world.net.players.has(occupant):
		world.net.players[occupant]["pos"] = pos
		world.net.players[occupant]["rot"] = rotation.y

func return_position_for(_id: int) -> Vector3:
	return _return_point

func save_state() -> Dictionary:
	# Live flights resume at the last landing. Wrecks stay at the crash site,
	# including if the game was saved during the descent.
	var pose := global_transform if destroyed else _parked
	var p := pose.origin
	var data := {"pos":[p.x,p.y,p.z], "yaw":pose.basis.get_euler().y,
		"health":health, "falling":destroyed and not landed}
	var cid := _return_notice_cid
	if cid.is_empty() and not destroyed and not landed and occupant > 0 and _networked and world.net.players.has(occupant):
		# Un reinicio ahora reanuda la aeronave en el aparcamiento, no donde vuela:
		# el piloto merece saber por que.
		cid = str(world.net.players[occupant].get("client_id", ""))
	if not cid.is_empty():
		data["return_notice"] = cid
		data["return_pos"] = [_parked.origin.x, _parked.origin.y, _parked.origin.z]
	return data

func restore_state(state: Dictionary) -> void:
	var coords = state.get("pos")
	if not _authority or occupant or not coords is Array or coords.size()!=3:
		return
	var p := Vector3(float(coords[0]), float(coords[1]), float(coords[2]))
	var yaw := float(state.get("yaw", 0.0))
	if not p.is_finite() or not is_finite(yaw) or _bounded(p) != p or p.y < -.1:
		return
	var hp := float(state.get("health", MAX_HEALTH))
	if not is_finite(hp):
		return
	_set_health(clampf(hp, 0.0, MAX_HEALTH), false)
	landed = not (destroyed and state.get("falling", false) == true)
	rpm = 0
	velocity = Vector3.ZERO
	_parked = Transform3D(Basis(Vector3.UP,yaw),p)
	global_transform = _parked
	_target = _parked
	_return_notice_cid = str(state.get("return_notice", ""))
	var rp = state.get("return_pos")
	if rp is Array and rp.size() == 3:
		_return_notice_pos = Vector3(float(rp[0]), float(rp[1]), float(rp[2]))
	_broadcast(true)

func _bounded(p: Vector3, origin := Vector3.ZERO) -> Vector3:
	# At the two inside corners, stop on the edge we crossed. A craft flying
	# east along the new rim cannot be snapped south/north onto the sea.
	var inland := Sea.BOUNDS.position.x - 16.0
	var north := Sea.BOUNDS.position.y + 16.0
	var south := Sea.BOUNDS.end.y - 16.0
	p.x = clampf(p.x, GameConst.MOUNTAIN_WEST + 16.0, Sea.BOUNDS.end.x - 9.0)
	p.y = minf(p.y, ALTITUDE_LIMIT)
	p.z = clampf(p.z, GameConst.MOUNTAIN_NORTH + 16.0, GameConst.MOUNTAIN_SOUTH - 16.0)
	if p.x > inland and (p.z < north or p.z > south):
		if origin.z < north or origin.z > south:
			p.x = inland
		else:
			p.z = clampf(p.z, north, south)
	return p

func _water_level(p: Vector3) -> float:
	if Sea.BOUNDS.has_point(Vector2(p.x,p.z)):
		return .265
	if world.has_method("get_river_depth_at") and world.get_river_depth_at(p) > .0:
		return world.get_river_surface_y_at(p)
	return -INF

func _exclude_rids() -> Array[RID]:
	var ids: Array[RID] = [get_rid()]
	if passenger is CollisionObject3D:
		ids.append(passenger.get_rid())
	if is_instance_valid(_proxy_collision):
		ids.append(_proxy_collision.get_rid())
	return ids

func _ground(p: Vector3, reach: float) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p+Vector3.UP*reach,p-Vector3.UP*reach,FLIGHT_MASK,_exclude_rids())
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or hit.normal.y < .94 or not hit.collider is StaticBody3D or hit.collider == _trees or hit.collider.is_in_group("water_boats"):
		return Vector3.INF
	if hit.position.y < _water_level(hit.position) + .04:
		return Vector3.INF
	return hit.position

func _exit_point() -> Vector3:
	var q := PhysicsShapeQueryParameters3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .41
	shape.height = 1.94
	q.shape = shape
	q.exclude = _exclude_rids()
	q.collision_mask = FLIGHT_MASK
	for side in [1.0, -1.0]:
		var p := _ground(to_global(Vector3(2.12*side,0,-1.23)), .78)
		if not p.is_finite():
			continue
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP*1.03)
		if get_world_3d().direct_space_state.intersect_shape(q,1).is_empty():
			return p + Vector3.UP * .05
	return Vector3.INF

func _land() -> bool:
	# Both skids must rest on solid, nearly level terrain and a door must be usable.
	var top := -INF
	var bottom := INF
	for x in [-1.12,1.12]:
		for z in [-1.45,1.45]:
			var p := _ground(to_global(Vector3(x,0,z)),.42)
			if not p.is_finite():
				return false
			top = maxf(top,p.y)
			bottom = minf(bottom,p.y)
	if top-bottom > .26 or top > global_position.y + .12:
		return false
	var outside := _exit_point()
	if not outside.is_finite():
		return false
	global_position.y = top+.02
	landed = true
	velocity = Vector3.ZERO
	_yaw_rate = 0.0
	_return_point = outside
	_parked = global_transform
	_return_notice_cid = ""
	if world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")
	return true

static func _stick(raw: Vector2) -> Vector2:
	const DEAD_ZONE := .18
	var strength := clampf((raw.length()-DEAD_ZONE) / (1.0-DEAD_ZONE), 0, 1)
	return raw.normalized() * strength

static func pad_controls(pad: int) -> Vector4:
	var stick := _stick(Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)))
	var lift := _stick(Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y)))
	return Vector4(-stick.y, -lift.x, stick.x, -lift.y)

func flight_controls() -> Vector4:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused:
		return Vector4.ZERO
	var move := Input.get_vector("move_left","move_right","move_forward","move_back")
	var axes := Vector4(-move.y+int(Input.is_key_pressed(KEY_W))-int(Input.is_key_pressed(KEY_S)),
		-move.x+int(Input.is_key_pressed(KEY_A))-int(Input.is_key_pressed(KEY_D)),
		int(Input.is_key_pressed(KEY_E))-int(Input.is_key_pressed(KEY_Q)),
		int(Input.is_key_pressed(KEY_SPACE))-int(Input.is_key_pressed(KEY_CTRL)))
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		axes += pad_controls(pads[0])
	return axes.clampf(-1.0,1.0)

func _impact(strength: float) -> void:
	_impact_kick = strength
	impacted.emit(strength)

func _crash_exit() -> Vector3:
	var door := _exit_point()
	if door.is_finite():
		return door
	# An ordinary landing requires dry, level ground. After a crash allow
	# swimming and sloped terrain, while still checking space for the actor.
	var clearance := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = .41
	capsule.height = 1.94
	clearance.shape = capsule
	clearance.exclude = _exclude_rids()
	clearance.collision_mask = FLIGHT_MASK
	var space := get_world_3d().direct_space_state
	for offset in [Vector3(2.4,0,-1), Vector3(-2.4,0,-1), Vector3(0,0,-4),
			Vector3(3.5,0,1.5), Vector3(-3.5,0,1.5)]:
		var p := to_global(offset)
		var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*2.0, p-Vector3.UP*15.0,
			FLIGHT_MASK, clearance.exclude)
		var surface := space.intersect_ray(ray)
		var water := _water_level(p)
		if not surface.is_empty() and surface.position.y >= water:
			if surface.normal.y < .6 or not surface.collider is StaticBody3D:
				continue
			p = surface.position
		elif is_finite(water):
			p.y = water
		else:
			continue
		clearance.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP*1.07)
		if space.intersect_shape(clearance,1).is_empty():
			return p + Vector3.UP*.09
	# A completely enclosed wreck has no safe exit.
	return _return_point

func _finish_crash() -> void:
	landed = true
	rpm = 0.0
	velocity = Vector3.ZERO
	_parked = global_transform
	if occupant:
		_release(_crash_exit())
	else:
		_broadcast(true)
	if world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")

func _fall(delta: float) -> void:
	rpm = move_toward(rpm, 0.0, delta * .74)
	var drift := Vector3(velocity.x, 0, velocity.z).move_toward(Vector3.ZERO, delta * 6.0)
	if not drift.is_zero_approx():
		var travel := _bounded(global_position + drift * delta, global_position) - global_position
		if move_and_collide(travel, false, .001):
			drift = Vector3.ZERO
	velocity = Vector3(drift.x, maxf(-40.0, minf(0.0, velocity.y) - 9.8 * delta), drift.z)
	var bottom := maxf(-.08, _water_level(global_position) - .25)
	var descent := maxf(velocity.y * delta, bottom - global_position.y)
	if move_and_collide(Vector3.UP * minf(descent, 0.0), false, .001) or global_position.y <= bottom + .001:
		_finish_crash()

func simulate(delta: float) -> void:
	if destroyed:
		if not landed:
			_fall(delta)
		return
	_impact_wait = maxf(0.0, _impact_wait-delta)
	rpm = move_toward(rpm, 1.0 if occupant else 0.0, delta * .46)
	if not occupant or rpm < .95:
		return
	if landed:
		if _controls.w <= 0.0:
			return
		landed = false
	_trees.refresh(world, global_position)
	var hit_speed := 0.0
	# Yaw is applied to the collision body. Tilt only the model and its rider.
	_yaw_rate = move_toward(_yaw_rate, _controls.y*1.22, delta*2.7)
	if absf(_yaw_rate) > .001:
		var next := global_transform.rotated_local(Vector3.UP, _yaw_rate*delta)
		if not test_move(next,Vector3.ZERO,null,.001,true):
			global_transform = next
		else:
			hit_speed = absf(_yaw_rate) * 7.3
			_yaw_rate = 0
	var target := global_basis * Vector3(_controls.z * 11.0, 0,
		-_controls.x * (MAX_SPEED if _controls.x > 0 else 12.0))
	var v := Vector3(velocity.x,0,velocity.z).move_toward(target,delta*10.0)
	var up := move_toward(velocity.y, _controls.w * (8.5 if _controls.w > 0 else 5.2), delta*9.5)
	var horizontal := _bounded(global_position + v*delta, global_position) - global_position
	if horizontal.length_squared() > 0:
		var hit := move_and_collide(horizontal, false, .001)
		if hit:
			# Dissipate speed into the wall, retain some tangent and kick back
			# from hard contacts. Never move the craft again without a sweep.
			var normal := hit.get_normal()
			normal.y = 0
			normal = normal.normalized()
			if normal.is_zero_approx():
				normal = -v.normalized()
			var inward := maxf(-normal.dot(v), 0.0)
			hit_speed = maxf(hit_speed, inward)
			v = v.slide(normal) * .45 + normal * clampf((inward-1.0)*.18, 0, 3)
		else:
			# A correction at a world boundary must never add kinetic energy.
			v = (horizontal / delta).limit_length(v.length())
	else:
		v = Vector3.ZERO
	var dy := minf(ALTITUDE_LIMIT-global_position.y,up*delta)
	if global_position.y < 60.0 and (dy < 0 or horizontal.length_squared() > 0 or global_position.y < 1.1):
		# A level departure from a low beach can also put the skids in water.
		# Recover clearance gradually and keep dry shoreline landings possible.
		var water := _water_level(global_position)
		if global_position.y + dy < water+.8 and not _ground(global_position,1.0).is_finite():
			dy = maxf(dy, minf(2.0*delta,water+.8-global_position.y))
	if global_position.y+dy < -.1:
		dy = -.1-global_position.y
	velocity = Vector3(v.x,dy/delta,v.z)
	if not is_zero_approx(dy):
		var contact := move_and_collide(Vector3.UP*dy, false, .001)
		if contact:
			velocity.y = 0.0
			if dy < 0 and contact.get_collider() != _trees and contact.get_normal().y > .94 and v.length() < 2.5 and _land():
				_broadcast(true)
				return
			hit_speed = maxf(hit_speed, absf(dy)/delta)
			velocity.y = -signf(dy)*clampf((absf(dy)/delta-1.0)*.25, 0, 2)
	if hit_speed > 1.8 and _impact_wait <= 0.0:
		# Suppress the small second tap when the stick stays pushed into
		# the obstacle after a bounce (up to 2 × 3 m/s / 10 m/s²).
		_impact_wait = .72
		var force := clampf(hit_speed/18.0, .15, 1.0)
		_impact(force)
		_broadcast(true, 0, force)

func _physics_process(delta: float) -> void:
	if _networked and not world.net.is_connected:
		return
	if _authority:
		_poll_return_notice(delta)
		if occupant and not _alive(occupant):
			_return_to_parking()
		if not occupant and rpm <= 0.0 and landed:
			return
		if destroyed:
			_controls = Vector4.ZERO
		elif occupant == local_peer():
			_controls = flight_controls()
		else:
			_input_age += delta
			if _input_age > INPUT_TIMEOUT:
				_controls = Vector4.ZERO
		simulate(delta)
		if destroyed and landed:
			return # _finish_crash already sent the final reliable snapshot.
		if occupant:
			_sync_pilot()
		_send_age += delta
		if _send_age >= SEND_INTERVAL or (rpm == 0 and landed):
			_send_age = 0
			_broadcast(rpm == 0.0 and landed)
	else:
		if not occupant and rpm <= 0.0 and landed:
			return
		_arrival_age += delta
		if not destroyed and occupant == local_peer():
			# The pilot sees an immediate response, independent of the network tick.
			_controls = flight_controls()
			_send_age += delta
			if _send_age >= SEND_INTERVAL:
				_send_age = 0
				_steer.rpc_id(1, _controls)
		elif _arrival_age > INPUT_TIMEOUT:
			_controls = Vector4.ZERO
		# Predict at most a fraction of a second. Late packets cannot keep it flying.
		var lead := minf(_arrival_age,.12) if not landed else .0
		var goal := _target.rotated_local(Vector3.UP,_yaw_rate*lead)
		if lead > 0.0:
			# Prediction is visual only. Don't extrapolate the nose or rotor
			# through a wall while the authoritative impact is in transit.
			if not destroyed:
				_trees.refresh(world, _target.origin)
			var travel := _bounded(_target.origin + velocity * lead, _target.origin) - _target.origin
			if test_move(goal, travel, null, .001, true):
				goal = _target
			else:
				goal.origin += travel
		global_transform = global_transform.interpolate_with(goal,1.0-exp(-delta*20.0))
	if occupant:
		_attach_pilot()

# A client subscribes only after creating this node. Older clients do not
# receive RPCs for a vehicle absent from their scene. Inputs never carry poses.
@rpc("any_peer", "reliable")
func _subscribe() -> void:
	var id := multiplayer.get_remote_sender_id()
	if _authority and _networked and id > 1 and world.net.players.has(id):
		_subscribers[id] = true
		_broadcast(true,id)

@rpc("any_peer", "reliable")
func _request_seat(enter: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not _authority or not _subscribers.has(id) or not world.net._accepts_client_request(id):
		return
	if enter:
		try_board(id)
	else:
		try_exit(id)

@rpc("any_peer", "unreliable_ordered")
func _steer(axes: Vector4) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _authority and not destroyed and id == occupant and _subscribers.has(id) and axes.is_finite() and world.net._accepts_client_request(id):
		_controls = axes.clampf(-1.0,1.0)
		_input_age = 0

func _broadcast(reliable: bool, only := 0, impact := 0.0) -> void:
	if not _networked or not _authority or _subscribers.is_empty() or not world.net.is_connected:
		return
	_serial += 1
	# Durability travels with motion too, so a newer motion packet overtaking
	# a reliable damage event cannot discard the condition change.
	var state := [_serial, global_transform, velocity, _yaw_rate, rpm, landed, occupant, _exit, impact, health]
	if occupant:
		state.append(_controls)
	for id in _subscribers:
		if (only != 0 and only != id) or not world.net.peer_alive(id):
			continue
		if reliable:
			_event.rpc_id(id,state)
		elif world.net.can_send_snapshot(id):
			_motion.rpc_id(id,state)

@rpc("authority", "reliable")
func _event(state: Array) -> void:
	_motion(state)
	if state.size() > 8 and state[8] > 0.0 and not destroyed and occupant and occupant == state[6]:
		_impact(state[8])

@rpc("authority", "unreliable_ordered")
func _motion(state: Array) -> void:
	if _authority or state.size() < 8 or state[0] <= _serial:
		return
	var live := _serial > 0
	_serial = state[0]
	_target = state[1]
	velocity = state[2]
	_yaw_rate = state[3]
	rpm = state[4]
	landed = state[5]
	_exit = state[7]
	if occupant != state[6] or not visible or landed or global_position.distance_squared_to(_target.origin)>100.0:
		global_transform = _target
	if state.size() >= 10:
		_set_health(state[9], live)
	visible = true
	collision_layer = 1
	_arrival_age = 0.0
	if occupant != state[6]:
		_trees.clear()
		_impact_kick = 0
		_detach_pilot()
		occupant = state[6]
		if occupant:
			_attach_pilot()
	if occupant and occupant != local_peer():
		_controls = state[10] if state.size() > 10 else Vector4.ZERO

func _update_instruments(delta: float) -> void:
	if passenger != world.player or passenger._flight_view == null or passenger._flight_view.mode == Cockpit.EXTERIOR:
		if is_instance_valid(_readout):
			_readout.hide()
		return
	if not is_instance_valid(_readout):
		_readout = FlightDisplay.new()
		_readout.name = "FlightDisplay"
		_visual.get_node("DisplayMount").add_child(_readout)
	_readout_timer -= delta
	if _readout.visible and _readout_timer > 0.0:
		return
	_readout_timer = .10
	_readout.show()
	_readout.refresh(self)

func _process(delta: float) -> void:
	if not occupant and rpm == 0 and not _engine.playing:
		return
	var local_speed := global_basis.inverse() * velocity
	var lean := Vector3(local_speed.z*.006,0,_yaw_rate*.13-local_speed.x*.013) if not landed else Vector3.ZERO
	lean.x += _impact_kick * .27
	_impact_kick = move_toward(_impact_kick, 0.0, delta*3.0)
	hull_swell.basis = hull_swell.basis.slerp(Basis.from_euler(lean),1.0-exp(-delta*5.0))
	_visual.transform = hull_swell
	_main_rotor.rotate_y(rpm*delta*32.0)
	_tail_rotor.rotate_x(rpm*delta*102.0)
	if occupant:
		_linkage.drive(Vector4.ZERO if destroyed else _controls, delta)
	if is_instance_valid(passenger) and not passenger.is_dead:
		passenger.update_rowing_pose(0.0)
		_update_instruments(delta)
	if rpm > .0 and not destroyed:
		# The governed rotor changes little at full speed. Increase load on
		# climb and at cruise, smoothing the transitions between snapshots.
		var load_factor := clampf(velocity.length() / MAX_SPEED + maxf(velocity.y, 0.0) * .085, 0.0, 1.0)
		_engine_load = lerpf(_engine_load, load_factor, 1.0-exp(-delta*3.0))
		_engine.pitch_scale = lerpf(.36, 1.0, rpm) + .038*_engine_load
		_engine.volume_db = lerpf(-48.0, -7.0, smoothstep(.02, .99, rpm)) + _engine_load*3.0
		if not _engine.playing:
			_engine.play()
	elif _engine.playing:
		_engine.stop()

func _play_impact(strength: float) -> void:
	if not is_instance_valid(_impact_sound):
		return
	_impact_sound.volume_db = lerpf(-12.0, -1.0, strength)
	_impact_sound.pitch_scale = lerpf(1.09, .76, strength)
	_impact_sound.play()
