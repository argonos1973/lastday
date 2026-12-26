extends "res://scripts/RescueHelicopter.gd"
## Reuse the authoritative vehicle seats, snapshots and recovery protocol.
## For a truck, "landed" means stopped. No aircraft thrust, rotor or autopilot.
const TOP_SPEED := 19.0
const REVERSE := 7.0
const UNIT := 1.4 # 2.70 m standing Mixamo rig; see create_lince_fleet.py
const WHEELS := [Vector3(-.965,0,-1.622),Vector3(.965,0,-1.622),
	Vector3(-.965,0,1.59),Vector3(.965,0,1.59)]
const DOORS := [Vector3(-2.56,0,-.84),Vector3(2.56,0,-.84),
	Vector3(-2.56,0,.87),Vector3(2.56,0,.87)]
const MAX_GRADE := .54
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
	_model_unit = UNIT
	road_vehicle = true
	fuel_capacity = 95
	reserve_capacity = 16
	_rotor_radius = 0.0
	_model_path = "res://assets/models/props/humvee.glb"
	_engine_path = "res://assets/audio/humvee_engine.wav"
	_pilot_seat = Vector3(-.75,1.015,-.218)
	_passenger_seats = [Vector3(.75,1.015,-.218),Vector3(-.75,1.015,.657),Vector3(.75,1.015,.657)]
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

func hull_center() -> Vector3:
	return to_global(Vector3(0,1.03,-.08)*UNIT)

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	return Vector3(absf(p.x)-1.09*UNIT,p.y,maxf(0,absf(p.z)-.6*UNIT)).length()

func get_interaction_text(_actor = null) -> String:
	if destroyed:
		return Lang.t("Vehículo destruido","Vehicle destroyed")
	var title := _model_name if not camper else "Senda Camper"
	if occupant == 0:
		return Lang.t("[F] Conducir %s","[F] Drive %s") % title + _service_hint()
	if _crew_count() < _passenger_seats.size():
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

func rider_pose(actor: Node) -> Dictionary:
	var index := _rider_index(actor)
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

func _restore_payload(_state: Dictionary) -> void:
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
	_turn = move_toward(_turn,_controls.y*.56,delta*2.6)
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
	_sync_crew()
	if not occupant and crew_actors.is_empty() and rpm==0 and not _engine.playing:
		return
	_spin = wrapf(_spin+velocity.dot(global_basis.z)*delta/_wheel_radius,-PI,PI)
	var angle := _turn if _authority else _controls.y*.56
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
