extends "res://scripts/ArmedVehicle.gd"
## Reuse the authoritative vehicle seats, snapshots and recovery protocol.
## For a truck, "landed" means stopped. No aircraft thrust, rotor or autopilot.
const TOP_SPEED := 19.0
const REVERSE := 7.0
const STEER_LIMIT := .56
const UNIT := 1.4 # 2.70 m standing Mixamo rig; see create_lince_fleet.py
const WHEELS := [Vector3(-.965,0,-1.622),Vector3(.965,0,-1.622),
	Vector3(-.965,0,1.59),Vector3(.965,0,1.59)]
const DOORS := [Vector3(-2.56,0,-.84),Vector3(2.56,0,-.84),
	Vector3(-2.56,0,.87),Vector3(2.56,0,.87)]
const MAX_GRADE := .54
# Roof ring: the gunner stands in the open hatch and turns with the gun.
const RING := Vector3(.0265,2.21,.615)
const TRUNNION := Vector3(0,.394,-.407)
const BARREL := 1.24*UNIT
const EYE := Vector3(.004,.10,.33)
const GRIP := Vector3(-.0145,-.134,.262)
const STOCK := Vector3(-.0145,-.072,.40)
const FEET := Vector3(0,-1.21,.135)
const GUNNER := 3
const WHEEL := -1
const HOLD_SLOTS := 24
const HOLD_MAX_WEIGHT := 180.0 # kg
const TAILGATE := Vector3(0,1.1,2.52)
const ItemScript = preload("res://scripts/Item.gd")
var action_type := "vehicle_trunk"
var hold_items: Array = []
var _ring: Node3D
var _shown := Vector2.ZERO
var action_id: String:
	get: return boat_id + "_trunk"
var display_name: String:
	get: return Lang.t("Maletero del %s","%s trunk") % _model_name
var _wheels: Array[Node3D] = []
var _contacts: Array
var _wheelbase: float
var _track: float
var _half_size := Vector2(1.15,2.46)
var _steering: Node3D
var _spin := 0.0
var _turn := 0.0
var _road := PhysicsRayQueryParameters3D.new()
var _obstacle := KinematicCollision3D.new()
var _wheel_radius := .455*UNIT
var _speed_limit := TOP_SPEED
var _model_name := "Humvee"

func _init(contacts := WHEELS) -> void:
	_contacts = contacts
	_wheelbase = (contacts[2].z-contacts[0].z)*UNIT
	_track = (contacts[1].x-contacts[0].x)*UNIT
	vehicle_kind = "humvee"
	armed = true
	_min_aim.y = -.26
	_max_aim.y = .78
	_barrel = BARREL
	_model_unit = UNIT
	road_vehicle = true
	fuel_capacity = 95
	reserve_capacity = 16
	_rotor_radius = 0.0
	_model_path = "res://assets/models/props/humvee.glb"
	_engine_path = "res://assets/audio/humvee_engine.wav"
	_pilot_seat = Vector3(-.75,1.015,-.218)
	# The last station is logical: chest height, clear of the armoured roof.
	_passenger_seats = [Vector3(.75,1.015,-.218),Vector3(-.75,1.015,.657),Vector3(.75,1.015,.657),
		Vector3(RING.x,1.68,RING.z+FEET.z)]
	_exit_spots = DOORS
	view_seats = [Vector3(-.75,1.69,-.34),Vector3(.75,1.69,-.34),
		Vector3(-.75,1.67,.53),Vector3(.75,1.67,.53),Vector3(0,1.56,-1.32)]
	view_angles = [Vector3(0,-8,80),Vector3(0,-8,80),Vector3(65,-9,78),Vector3(-65,-9,78),Vector3(0,-7,76)]
	_road.collision_mask = FLIGHT_MASK

func _build_hull() -> void:
	_box(Vector3(0,.86,.15),Vector3(2.24,.95,4.66))
	_box(Vector3(0,1.64,.11),Vector3(2.13,.74,1.93))
	_box(Vector3(0,1.77,1.36),Vector3(1.96,.77,.75))
	_box(Vector3(.27,1.31,2.55),Vector3(.87,.88,.30))
	_box(Vector3(0,2.33,-.22),Vector3(.53,.59,.94))
	for p: Vector3 in WHEELS:
		_box(p+Vector3.UP*.48,Vector3(.40,.62,.78))

func _setup_model() -> void:
	_engine.name = "Diesel"
	_engine.position = Vector3(0,.87,-1.55)*UNIT
	_engine.unit_size = 8.0
	_engine.max_distance = 135.0
	_damage_fx.vent = Vector3(0,1.33,-1.62)*UNIT
	for part in ["FrontLeft","FrontRight","RearLeft","RearRight"]:
		_wheels.append(_visual.get_node(part))
	_steering = _visual.get_node("Steering")
	if armed:
		_ring = _visual.get_node("TurretRing")
		_setup_gun(_ring.get_node("CannonMount"))

func hull_center() -> Vector3:
	return to_global(Vector3(0,1.03,-.08)*UNIT)

func get_interaction_text(_actor = null) -> String:
	if destroyed:
		return Lang.t("Vehículo destruido","Vehicle destroyed")
	var title := _model_name if not camper else "Senda Camper"
	if camo:
		return _camo_hint(_actor)
	if trunk_reaches(_actor):
		return Lang.t("[K] Abrir maletero  (%d/%d)","[K] Open trunk  (%d/%d)") % [hold_items.size(),HOLD_SLOTS]+_camo_hint(_actor)
	if occupant == 0:
		return Lang.t("[F] Conducir %s","[F] Drive %s") % title + _service_hint()+_camo_hint(_actor)
	if _crew_count() < _passenger_seats.size():
		if armed and crew[GUNNER] == 0 and not crew.slice(0,GUNNER).has(0):
			return Lang.t("[F] Subir de artillero al %s","[F] Man the gun on the %s") % title
		return Lang.t("[F] Subir a %s","[F] Ride in %s") % title
	return Lang.t("Sin plazas libres","No free seats")

func passenger_prompt() -> String:
	if bunk:
		return Lang.t("B  /  Despertar","B  /  Wake up")
	if fuel <= 0:
		return Lang.t("Sin combustible","Out of fuel")
	if landed and vehicle_kind == "van":
		if camper:
			return Lang.t("B  /  Dormir","B  /  Sleep")
		if at_depot():
			return Lang.t("C  /  Camperizar","C  /  Convert")
	if landed:
		return Lang.t("Parado  /  F salir","Stopped  /  F exit")
	var gear := "R" if velocity.dot(global_basis.z)>0 else "D"
	return "%s   %d km/h" % [gear,roundi(velocity.length()*3.6)]

## Hands and feet follow the ring, whatever the hull is doing underneath.
func _gunner_pose() -> Dictionary:
	var ring := Transform3D(Basis(Vector3.UP,_shown.x),RING*UNIT)
	var gun := ring*Transform3D(Basis(Vector3.RIGHT,_shown.y),TRUNNION*UNIT)
	var feet := ring*(FEET*UNIT)
	return {"seat":Transform3D(ring.basis*Basis(Vector3.UP,PI),feet),"standing_helm":true,"helm":true,
		"t":0.0,"clip":"StandingHelm",
		"right":gun*(GRIP*UNIT),"right_axis":gun.basis*Vector3(0,.96,-.28),"right_palm":-gun.basis.x,
		"left":gun*(STOCK*UNIT),"left_axis":gun.basis*Vector3(0,.2,-.98),"left_palm":gun.basis*Vector3(.8,.6,0),
		"right_foot":feet+ring.basis*Vector3(.19,0,.05),"left_foot":feet+ring.basis*Vector3(-.19,0,-.12)}

func gunner_id() -> int:
	return int(crew[GUNNER]) if armed and crew.size() > GUNNER else 0

func gunner_actor() -> Node3D:
	return crew_actors.get(gunner_id()) if gunner_id() else null

func _manned() -> bool:
	return gunner_id() != 0

func _breech(angles: Vector2) -> Vector3:
	return (RING+Basis(Vector3.UP,angles.x)*TRUNNION)*UNIT

func _limit_aim(angles: Vector2) -> Vector2:
	return Vector2(wrapf(angles.x,-PI,PI),clampf(angles.y,_min_aim.y,_max_aim.y))

func _bearing(local: Vector3) -> Vector2:
	# The bore passes through the ring's axis, so its yaw has no parallax.
	var from_axis := local-RING*UNIT
	var yaw := atan2(-from_axis.x,-from_axis.z)
	var offset := local-_breech(Vector2(yaw,0))
	return Vector2(yaw,atan2(offset.y,maxf(.5,Vector2(offset.x,offset.z).length())))

func _bore_view(actor: Node) -> bool:
	return actor == gunner_actor() and actor._flight_view != null and (sight or actor._flight_view.mode == 1)

func _idle_aim() -> Vector2:
	return aim

func _reset_gun() -> void:
	# Leave the ring where the last gunner pointed it.
	var last := aim
	super()
	aim = last

func _release_crew(peer_id: int, point: Vector3) -> void:
	if peer_id == gunner_id():
		_reset_gun()
	super(peer_id,point)

func _exterior_view(actor: Node) -> Transform3D:
	var axis := global_basis*Basis.from_euler(Vector3(_exterior_pitch,actor._rowing_view_yaw,0))
	return Transform3D(axis,to_global(RING*UNIT)+global_basis.y*1.1+axis.y*.75)

func _chase_distance(actor: Node) -> float:
	return maxf(3.4,actor._rowing_view_dist-2.6)

func sight_camera(actor: Node) -> bool:
	if not super(actor):
		return false
	if _bore_view(actor) and not sight:
		var basis := _gun_basis()
		actor.camera.near = .045
		actor.camera.fov = 72
		actor.camera.global_transform = Transform3D(basis,to_global(_breech(aim))+basis*(EYE*UNIT))
	return true

func _orient_turret() -> void:
	# Snapshots reach observers at 15 Hz. The local gunner must not see any lag.
	var weight := 1.0 if gunner_id() == local_peer() else 1.0-exp(-get_process_delta_time()*16.0)
	_shown = Vector2(lerp_angle(_shown.x,aim.x,weight),lerpf(_shown.y,aim.y,weight))
	_ring.rotation.y = _shown.x
	_turret.rotation.x = _shown.y

func _show_camo() -> void:
	super()
	if camo and armed and _ring != null:
		# Fold the barrel into the pocket sewn into the front of the net.
		_shown = Vector2.ZERO
		_ring.rotation.y = 0.0
		_turret.rotation.x = 0.0

#region Stations
## G moves a rider between the wheel or a cabin seat and the roof gun.
func request_station() -> void:
	var id := local_peer()
	if not armed or destroyed or not carries(id):
		return
	var actor := _actor(id)
	if id == occupant and not landed:
		actor.notice.emit(Lang.t("Frena antes de dejar el volante.","Stop before leaving the wheel."))
	elif id != gunner_id() and gunner_id() != 0:
		actor.notice.emit(Lang.t("El puesto de artillero está ocupado.","The gunner's station is taken."))
	elif _authority:
		try_station(id)
	else:
		_request_station.rpc_id(1)

@rpc("any_peer","reliable")
func _request_station() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _authority and _subscribers.has(sender) and world.net._accepts_client_request(sender):
		try_station(sender)

func try_station(id: int) -> bool:
	if not _authority or not armed or destroyed or not carries(id) or not _alive(id):
		return false
	var from := WHEEL if id == occupant else crew.find(id)
	var to := GUNNER
	if from == GUNNER:
		to = WHEEL if occupant == 0 and reserved_by in [0,id] else crew.slice(0,GUNNER).find(0)
		if to == WHEEL and occupant != 0:
			return false
	elif crew[GUNNER] != 0 or (from == WHEEL and not landed):
		return false
	var back: Vector3 = return_position_for(id)
	var actor = passenger if from == WHEEL else crew_actors.get(id)
	var body = _proxy_collision if from == WHEEL else _crew_collision.get(id)
	if from == WHEEL:
		back = _return_point
		occupant = 0
		passenger = null
		_proxy_collision = null
		_controls = Vector4.ZERO
	else:
		crew[from] = 0
		crew_return.erase(id)
		crew_actors.erase(id)
		_crew_collision.erase(id)
	if to == WHEEL:
		occupant = id
		_return_point = back
		_input_age = 0.0
		passenger = actor if is_instance_valid(actor) else null
		_proxy_collision = body if is_instance_valid(body) else null
	else:
		crew[to] = id
		crew_return[id] = back
		if is_instance_valid(actor):
			crew_actors[id] = actor
		if is_instance_valid(body):
			_crew_collision[id] = body
	if GUNNER in [from,to]:
		_reset_gun()
	_sync_riders()
	_sync_crew()
	_broadcast(true)
	return true

func _sync_crew() -> void:
	super()
	var actor := gunner_actor() if armed else null
	if is_instance_valid(actor) and actor == world.get("player") and actor.get("_flight_view") != null and actor.get_meta(&"gun_help","") != boat_id:
		actor.set_meta(&"gun_help",boat_id)
		actor._boat_prompt_timer = Cockpit.HELP_SECONDS
		actor._rowing_view_yaw = aim.x
	elif is_instance_valid(world.get("player")) and actor != world.player and world.player.get_meta(&"gun_help","") == boat_id:
		world.player.remove_meta(&"gun_help")
		_reset_gun()
		if world.player.rowing_boat == self:
			world.player._boat_prompt_timer = Cockpit.HELP_SECONDS
			world.player._rowing_view_yaw = 0.0
			world.player._flight_view.select(world.player.camera,world.player._flight_view.mode)
#endregion

#region Trunk
## Same contract as the Aurora's hold: Main validates every unit it moves.
func has_trunk() -> bool:
	return vehicle_kind == "humvee"

func hold_weight() -> float:
	var total := 0.0
	for item in hold_items:
		total += float(item.weight)*maxi(1,int(item.quantity))
	return total

func hold_free_weight() -> float:
	return maxf(0.0,HOLD_MAX_WEIGHT-hold_weight())

func hold_to_dict() -> Dictionary:
	return {"slots":HOLD_SLOTS,"max_weight":HOLD_MAX_WEIGHT,"items":hold_items.map(func(item): return item.to_dict())}

func hold_from_dict(data: Dictionary) -> void:
	hold_items.clear()
	var stored = data.get("items",[])
	if stored is Array:
		for entry in stored:
			var item = ItemScript.from_dict(entry) if entry is Dictionary else null
			if item != null and hold_items.size() < HOLD_SLOTS:
				hold_items.append(item)
	set_meta("contents",hold_to_dict().items)

## Behind the tailgate, or from inside with the truck stopped.
func trunk_reaches(actor, peer_id := 0) -> bool:
	if not has_trunk() or not landed or camo:
		return false
	if peer_id and carries(peer_id) or (is_instance_valid(actor) and actor.get("rowing_boat") == self):
		return true
	if not actor is Node3D:
		return false
	var p := to_local(actor.global_position)
	return absf(p.x) < 1.25*UNIT and absf(p.y) < 1.9 and p.z > 1.72*UNIT and p.z < TAILGATE.z*UNIT+1.75

func interact(actor: Node) -> void:
	if trunk_reaches(actor) and actor == world.get("player") and world.has_method("_toggle_backpack_ui"):
		open_trunk()
		world._toggle_backpack_ui(self)
	else:
		super(actor)

func open_trunk() -> void:
	if not _authority:
		_request_trunk.rpc_id(1)

@rpc("any_peer","reliable")
func _request_trunk() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _authority and _subscribers.has(sender) and world.net._accepts_client_request(sender) \
			and trunk_reaches(_rider_proxy(sender),sender):
		world.net.backpack_contents_synced.rpc_id(sender,action_id,hold_to_dict().items)
#endregion

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	if has_trunk() and p.z > 1.72*UNIT:
		# The tailgate also raises the prompt, for its own action.
		return Vector3(maxf(0,absf(p.x)-1.0*UNIT),p.y,maxf(0,p.z-TAILGATE.z*UNIT)).length()
	return Vector3(absf(p.x)-1.09*UNIT,p.y,maxf(0,absf(p.z)-.6*UNIT)).length()

func rider_pose(actor: Node) -> Dictionary:
	var index := _rider_index(actor)
	if armed and index == GUNNER:
		return _gunner_pose()
	var seat: Vector3 = _pilot_seat if index < 0 else _passenger_seats[index]
	var pose := _seated_pose(seat)
	pose.left_foot = seat + Vector3(-.14,-.30,-.57)*UNIT
	pose.right_foot = seat + Vector3(.14,-.30,-.57)*UNIT
	if index < 0 and _steering != null:
		pose.helm = true
		pose.left = _steering.transform * (Vector3(-.181,.05,0)*UNIT)
		pose.right = _steering.transform * (Vector3(.181,.05,0)*UNIT)
		pose.left_axis = _steering.basis.y
		pose.right_axis = _steering.basis.y
		pose.left_palm = Vector3.RIGHT
		pose.right_palm = Vector3.LEFT
	return pose

func flight_controls() -> Vector4:
	if is_instance_valid(passenger) and passenger._is_chat_open():
		return Vector4.ZERO
	var move := super()
	# Keyboard and the left gamepad stick both steer; no lateral sliding.
	return Vector4(move.x,clampf(move.y-move.z,-1,1),0,maxf(0,move.w))

func _bounded(p: Vector3, origin := Vector3.ZERO) -> Vector3:
	var q := super(p,origin)
	q.y = minf(p.y,300.0)
	return q

func _support(pose: Transform3D) -> Transform3D:
	# Probe the footprints independently. Never follow a roof from a sky
	# ray or average across a cliff, missing wheel or submerged riverbed.
	var h := Vector4.ZERO
	_road.exclude = _exclude_rids()
	var space := get_world_3d().direct_space_state
	for i in _contacts.size():
		var at: Vector3 = pose*(_contacts[i]*UNIT)
		_road.from = at+Vector3.UP*.49*UNIT
		_road.to = at-Vector3.UP*.67*UNIT
		var hit := space.intersect_ray(_road)
		if hit.is_empty() or not hit.collider is StaticBody3D or hit.collider is Trees \
				or hit.collider.is_in_group("water_boats") or hit.normal.y < .80:
			return Transform3D()
		h[i] = hit.position.y
		if _water_level(hit.position) > h[i]+.22:
			return Transform3D()
	var up := (h.x+h.y-h.z-h.w)*.5/_wheelbase
	var across := (h.y+h.w-h.x-h.z)*.5/_track
	if up*up+across*across > MAX_GRADE*MAX_GRADE or absf(h.x+h.w-h.y-h.z) > .52:
		return Transform3D()
	pose.origin.y = (h.x+h.y+h.z+h.w)*.25+.02
	pose.basis = Basis.from_euler(Vector3(atan(up),pose.basis.get_euler().y,atan(across)))
	return pose

func _pedestrian_blocked(next: Transform3D) -> bool:
	# Headless human and bot proxies have no PhysicsBody. Leave space around
	# them, but always let a driver reverse away from an existing contact.
	for group in [world.get("server_proxies"),world.get("proxy_by_client_id")]:
		if not group is Dictionary:
			continue
		for actor in group.values():
			if not is_instance_valid(actor) or actor.get_meta("proxy_dead",false) \
				or next.origin.distance_squared_to(actor.global_position)>36.0:
				continue
			if carries(int(actor.get_meta("peer_id",0))):
				continue
			var p: Vector3 = next.inverse()*actor.global_position
			if p.y > 2.2*UNIT or p.y < -1.5:
				continue
			var old := to_local(actor.global_position)
			var extents := _half_size*UNIT+Vector2.ONE*.4
			var margin := maxf(absf(p.x)-extents.x,absf(p.z)-extents.y)
			if margin < 0 and margin < maxf(absf(old.x)-extents.x,absf(old.z)-extents.y):
				return true
	return false

func _drive(speed: float, delta: float) -> bool:
	var pose := global_transform
	_yaw_rate = clampf(speed*_turn/_wheelbase,-1.24,1.24)
	pose.basis = Basis(Vector3.UP,_yaw_rate*delta)*pose.basis
	pose.origin -= pose.basis.z*speed*delta
	if _bounded(pose.origin,global_position) != pose.origin:
		return false
	_trees.refresh(world,global_position)
	pose = _support(pose)
	if pose == Transform3D() or _pedestrian_blocked(pose):
		return false
	if test_move(global_transform,pose.origin-global_position,_obstacle,.002,true) \
			or test_move(pose,Vector3.ZERO,_obstacle,.002,true):
		# A clipped mirror is not a head-on collision. Reject unsafe grades,
		# map limits and pedestrian proximity without inventing a solid hit.
		var normal := _obstacle.get_normal()
		_collision_damage(maxf(0,speed*pose.basis.z.dot(normal)),_obstacle.get_collider())
		return false
	global_transform = pose
	return true

func _park_here() -> void:
	var outside := _exit_point()
	if outside.is_finite():
		_parked = global_transform
		_return_point = outside
		for id in crew_return:
			crew_return[id] = outside

func _return_to_parking() -> void:
	_park_here()
	super()

func save_state() -> Dictionary:
	var data := super()
	if has_trunk():
		data["trunk"] = hold_to_dict().items
	return data

func _restore_payload(state: Dictionary) -> void:
	super(state)
	if has_trunk():
		hold_from_dict({"items":state.get("trunk",[])})
	# A save stores yaw, not pitch or roll. Seat the wheels again on the
	# survey on load, before any remote rider sees the parking snapshot.
	var pose := _support(global_transform)
	if pose != Transform3D():
		global_transform = pose
		_target = pose
		_parked = pose
	landed = true
	_turn = 0.0

func simulate(delta: float) -> void:
	if not _authority:
		return
	_roll(delta)
	if armed:
		_fire_control(delta)

func _roll(delta: float) -> void:
	if destroyed:
		if not landed:
			_finish_crash()
		return
	_impact_wait = maxf(0.0,_impact_wait-delta)
	var speed := -velocity.dot(global_basis.z)
	var was_moving := not landed
	var running := occupant != 0 and not bunk and fuel>0
	if running:
		var effort := maxf(absf(_controls.x),absf(speed)/_speed_limit)
		fuel = maxf(0,fuel-delta*(.005+.056*effort)*fuel_capacity/95.0)
		running = fuel>0
	var throttle := _controls.x if running and _controls.w<=0 else 0.0
	var target := throttle*(_speed_limit if throttle>=0 else REVERSE)
	var rate := 13.5 if _controls.w>0 or speed*throttle<0 else (4.5 if throttle==0 else 6.2)
	speed = move_toward(speed,target,rate*delta)
	_turn = move_toward(_turn,_controls.y*STEER_LIMIT,delta*2.6)
	rpm = move_toward(rpm,.33+.67*absf(speed)/_speed_limit if running else 0.0,delta*1.8)
	if not is_zero_approx(speed) and not _drive(speed,delta):
		speed = 0.0
		if destroyed:
			return
	landed = is_zero_approx(speed)
	velocity = -global_basis.z*speed
	if landed:
		_yaw_rate = 0
	if was_moving and landed or global_position.distance_squared_to(_parked.origin)>9.0:
		_park_here()
	if was_moving and landed:
		_broadcast(true)

func _process(delta: float) -> void:
	if armed:
		_present_gun(delta)
	_sync_crew()
	if not occupant and crew_actors.is_empty() and rpm==0 and not _engine.playing:
		return
	_spin = wrapf(_spin+velocity.dot(global_basis.z)*delta/_wheel_radius,-PI,PI)
	var angle := _turn if _authority else _controls.y*STEER_LIMIT
	for i in _wheels.size():
		_wheels[i].basis = Basis(Vector3.UP,angle if i<2 else 0)*Basis(Vector3.RIGHT,_spin)
	_steering.rotation.z = angle*1.3
	if is_instance_valid(passenger) and not passenger.is_dead:
		passenger.update_rowing_pose(0.0)
	for actor in crew_actors.values():
		if is_instance_valid(actor) and not actor.is_dead:
			actor.update_rowing_pose(0.0)
	if rpm>0 and not destroyed:
		_engine.pitch_scale = .63+rpm*1.14
		_engine.volume_db = lerpf(-26,-8,rpm)
		if not _engine.playing:
			_engine.play()
	elif _engine.playing:
		_engine.stop()
