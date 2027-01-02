extends "res://scripts/ArmedVehicle.gd"
## Reuse the authoritative vehicle seats, snapshots and recovery protocol.
## For a truck, "landed" means stopped. No aircraft thrust, rotor or autopilot.
const Transmission = preload("res://scripts/RoadTransmission.gd")
const TyreEffects = preload("res://scripts/TyreEffects.gd")
const RoadImpact = preload("res://scripts/RoadImpact.gd")
const LIGHTS_FLAG := 1 << 9
const TOP_SPEED := 19.0
const REVERSE := Transmission.REVERSE
const STEER_LIMIT := .56
const MAX_SLIP := .75 # radians between the chassis and the direction of travel
const UNIT := 1.4 # 2.70 m standing Mixamo rig; see create_lince_fleet.py
const WHEELS := [Vector3(-.965,0,-1.622),Vector3(.965,0,-1.622),
	Vector3(-.965,0,1.59),Vector3(.965,0,1.59)]
const DOORS := [Vector3(-2.56,0,-.84),Vector3(2.56,0,-.84),
	Vector3(-2.56,0,.87),Vector3(2.56,0,.87)]
const MAX_GRADE := .54
const MAX_TRAVEL := .32
const DIAGONAL := Vector4(1,-1,-1,1)
const WADING_DEPTH := .5
const WADING_SPEED := 4.5
const BANK_REACH := 12.0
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
const ItemScript = preload("res://scripts/Item.gd")
var action_type := "vehicle_trunk"
var hold_items: Array = []
var trunk_limits: Vector2i:
	get: return GameConst.TRUNK_LIMITS[vehicle_kind]
var _ring: Node3D
var _shown := Vector2.ZERO
var action_id: String:
	get: return boat_id + "_trunk"
var display_name: String:
	get:
		if vehicle_kind == "van":
			return Lang.t("Maletero de la Senda","Senda trunk")
		if vehicle_kind == "pickup":
			return Lang.t("Maletero de la Vega","Vega trunk")
		return Lang.t("Maletero del %s","%s trunk") % _model_name
var _wheels: Array[Node3D] = []
var _wheel_shapes: Array[CollisionShape3D] = []
var _wheel_panel := 0
var _wheel_center_y := 0.0
var _contacts: Array
var _wheelbase: float
var _track: float
var _half_size := Vector2(1.15,2.46)
var _steering: Node3D
var _spin := 0.0
var _rear_spin := 0.0
var _turn := 0.0
var handbrake := false
var _lamps: VehicleLights
var headlights := false:
	set(on):
		headlights = on and not camo and not destroyed
		if _lamps != null:
			_lamps.visible = headlights
var _slip := 0.0
var _road := PhysicsRayQueryParameters3D.new()
var _wading := false
var _too_deep := false
var _articulation := 0.0
var _next_travel := 0.0
var _next_grip := Vector4.ONE
var _next_wet := false
var _tyres: TyreEffects
var _sweep := PhysicsTestMotionParameters3D.new()
var _obstacle := PhysicsTestMotionResult3D.new()
var _pedestrians := RoadImpact.new()
var _wheel_radius := .455*UNIT
var gearbox: Transmission
var _model_name := "Humvee"
@onready var parking_bay := global_position

func _init(contacts := WHEELS, limit := TOP_SPEED, acceleration := 2.1) -> void:
	gearbox = Transmission.new(limit,acceleration)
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
	_road.collision_mask = ROAD_MASK
	_sweep.margin = .002

func _box(center: Vector3, size: Vector3) -> CollisionShape3D:
	_pedestrians.panels.append(AABB((center-size*.5)*UNIT,size*UNIT))
	return super(center,size)

func _build_wheels(center_y: float, size: Vector3) -> void:
	_wheel_panel = _pedestrians.panels.size()
	_wheel_center_y = center_y*UNIT
	for p: Vector3 in _contacts:
		_wheel_shapes.append(_box(p+Vector3.UP*center_y,size))

func _build_hull() -> void:
	_box(Vector3(0,.86,.15),Vector3(2.24,.95,4.66))
	_box(Vector3(0,1.64,.11),Vector3(2.13,.74,1.93))
	_box(Vector3(0,1.77,1.36),Vector3(1.96,.77,.75))
	_box(Vector3(.27,1.31,2.55),Vector3(.87,.88,.30))
	_box(Vector3(0,2.33,-.22),Vector3(.53,.59,.94))
	_build_wheels(.48,Vector3(.40,.62,.78))

func _setup_model() -> void:
	_engine.name = "Diesel"
	_engine.position = Vector3(0,.87,-1.55)*UNIT
	_engine.unit_size = 8.0
	_engine.max_distance = 135.0
	_damage_fx.vent = Vector3(0,1.33,-1.62)*UNIT
	for part in ["FrontLeft","FrontRight","RearLeft","RearRight"]:
		_wheels.append(_visual.get_node(part))
	_steering = _visual.get_node("Steering")
	_lamps = VehicleLights.new()
	_lamps.setup(_visual,vehicle_kind)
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
		var cargo := "" if is_instance_valid(_actor.get("rowing_boat")) else Lang.t("  ·  [Q] Carga de obra","  ·  [Q] Building supplies")
		return Lang.t("[K] Maletero  (%d huecos / %d kg)","[K] Trunk  (%d slots / %d kg)") % [trunk_limits.x,trunk_limits.y]+cargo+_camo_hint(_actor)
	if occupant == 0:
		var gun := Lang.t("  ·  [G] Torreta en parado","  ·  [G] Gun when stopped") if armed and not gunner_id() else ""
		return Lang.t("[F] Conducir %s","[F] Drive %s") % title + gun + _service_hint()+_camo_hint(_actor)
	if _crew_count() < _passenger_seats.size():
		if armed and crew[GUNNER] == 0 and not crew.slice(0,GUNNER).has(0):
			return Lang.t("[F] Subir de artillero al %s","[F] Man the gun on the %s") % title
		var gun := Lang.t("  ·  [G] Torreta","  ·  [G] Roof gun") if armed and not gunner_id() else ""
		return Lang.t("[F] Subir a %s","[F] Ride in %s") % title + gun
	return Lang.t("Sin plazas libres","No free seats")

func passenger_prompt() -> String:
	if bunk:
		return Lang.t("B  /  Despertar","B  /  Wake up")
	if fuel <= 0:
		return Lang.t("Sin combustible","Out of fuel")
	if landed and _too_deep:
		return Lang.t("Agua profunda","Too deep")
	if handbrake:
		return Lang.t("Freno de mano","Handbrake") + ("  /  %d km/h" % roundi(velocity.length()*3.6) if not landed else "")
	if _wading:
		return Lang.t("Vadeando","Fording") + ("  /  %d km/h" % roundi(velocity.length()*3.6) if not landed else "")
	if landed:
		return Lang.t("Parado  /  F salir","Stopped  /  F exit")
	return "%d km/h" % roundi(velocity.length()*3.6)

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
	if camo:
		headlights = false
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
	elif id == gunner_id() and _cabin_seat(id) == GUNNER:
		actor.notice.emit(Lang.t("No queda sitio en la cabina.","No free cabin seats."))
	elif _authority:
		try_station(id)
	else:
		_request_station.rpc_id(1)

@rpc("any_peer","reliable")
func _request_station() -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _authority and _subscribers.has(sender) and world.net._accepts_client_request(sender):
		try_station(sender)

func _cabin_seat(id: int) -> int:
	if occupant == 0 and reserved_by in [0,id]:
		return WHEEL
	var seat := crew.slice(0,GUNNER).find(0)
	return seat if seat >= 0 else GUNNER

func try_station(id: int) -> bool:
	if not _authority or not armed or destroyed or not carries(id) or not _alive(id):
		return false
	var from := WHEEL if id == occupant else crew.find(id)
	var to := GUNNER
	if from == GUNNER:
		to = _cabin_seat(id)
		if to == GUNNER:
			return false
	elif crew[GUNNER] != 0 or (from == WHEEL and not landed):
		return false
	_move_station(id,from,to)
	return true

## Transfer the same actor and collision exception without a dismount frame.
func _move_station(id: int, from: int, to: int) -> void:
	var back: Vector3 = return_position_for(id)
	var actor = passenger if from == WHEEL else crew_actors.get(id)
	var body = _proxy_collision if from == WHEEL else _crew_collision.get(id)
	if from == WHEEL:
		back = _return_point
		_reset_drive()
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
	return GameConst.TRUNK_LIMITS.has(vehicle_kind)

## Each tied load occupies a slot, but is saved in the construction ledger.
func trunk_item_slots() -> int:
	if is_instance_valid(world) and is_instance_valid(world.get("construction")):
		return maxi(0,trunk_limits.x-world.construction.supplies.cargo(boat_id).size())
	return trunk_limits.x

func hold_weight() -> float:
	var total := 0.0
	if is_instance_valid(world) and is_instance_valid(world.get("construction")):
		total += world.construction.supplies.cargo_weight(boat_id)
	for item in hold_items:
		total += float(item.weight)*maxi(1,int(item.quantity))
	return total

func hold_free_weight() -> float:
	return maxf(0.0,trunk_limits.y-hold_weight())

func hold_to_dict() -> Dictionary:
	return {"slots":trunk_limits.x,"max_weight":trunk_limits.y,"items":hold_items.map(func(item): return item.to_dict())}

func hold_from_dict(data: Dictionary) -> void:
	hold_items.clear()
	var stored = data.get("items",[])
	if stored is Array:
		for entry in stored:
			var item = ItemScript.from_dict(entry) if entry is Dictionary else null
			if item != null and hold_items.size() < trunk_limits.x:
				hold_items.append(item)
	set_meta("contents",hold_to_dict().items)

func _behind_tailgate(p: Vector3) -> bool:
	# The Willys ends more than a metre short of the other three vehicles.
	return p.z > _half_size.y*UNIT-.55 and absf(p.x) < _half_size.x*UNIT+.16

## Behind the tailgate, or from inside with the truck stopped.
func trunk_reaches(actor, peer_id := 0) -> bool:
	if not has_trunk() or not landed or destroyed or camo or (not _authority and _serial == 0):
		return false
	if peer_id and _authority and not _alive(peer_id):
		return false
	if carries(peer_id):
		return not (bunk and peer_id == occupant)
	if not actor is Node3D or actor.get("is_dead") == true or actor.get("is_sleeping") == true:
		return false
	if is_instance_valid(actor.get("rowing_boat")):
		return actor.rowing_boat == self
	if peer_id and _authority and _claimed_elsewhere(peer_id):
		return false
	var p := to_local(actor.global_position)
	return _behind_tailgate(p) and absf(p.y) < 1.9 and p.z < _half_size.y*UNIT+1.75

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
	if _behind_tailgate(p):
		# The tailgate also raises the prompt, for its own action.
		return Vector2(p.y,maxf(0,p.z-_half_size.y*UNIT)).length()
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
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused \
			or (is_instance_valid(passenger) and passenger._is_chat_open()):
		return Vector4(0,0,0,1)
	# Independent axes: turning with an arrow key must not cut the throttle.
	var drive := Input.get_axis("move_back","move_forward") + int(Input.is_key_pressed(KEY_W)) - int(Input.is_key_pressed(KEY_S))
	var steer := Input.get_axis("move_right","move_left") + int(Input.is_key_pressed(KEY_A)) - int(Input.is_key_pressed(KEY_D))
	var brake := float(Input.is_key_pressed(KEY_SPACE))
	var rear := Input.is_action_pressed("sprint")
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		var stick := pad_controls(pads[0])
		drive += stick.x
		steer -= stick.z
		brake = maxf(brake,stick.w)
		rear = rear or Input.is_joy_button_pressed(pads[0],JOY_BUTTON_A)
	# Only road vehicles use the third axis for the handbrake. Bots keep
	# their existing fourth-axis service brake, as do timeouts and UI stops.
	return Vector4(drive,steer,float(rear),brake).clampf(-1,1)

func request_shift(step: int) -> void:
	if occupant != local_peer() or destroyed or bunk:
		return
	if _authority:
		shift(occupant,step)
	else:
		_request_shift.rpc_id(1,step)

@rpc("any_peer","reliable")
func _request_shift(step: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _authority and _subscribers.has(id) and world.net._accepts_client_request(id):
		shift(id,step)

func shift(id: int, step: int) -> bool:
	if not _authority or id <= 0 or id != occupant or destroyed or bunk or step not in [-1,0,1]:
		return false
	if not gearbox.select(step,-velocity.dot(global_basis.z)):
		return false
	_broadcast(true)
	return true

func _service_available(action: String) -> bool:
	return super(action) or action in ["lights_on","lights_off"]

func _cabin_action(action: String) -> bool:
	if action not in ["lights_on","lights_off"]:
		return super(action)
	if bunk or camo or headlights == (action=="lights_on"):
		return false
	headlights = action=="lights_on"
	return true

func _set_health(value: float, live: bool) -> void:
	super(value,live)
	if destroyed:
		headlights = false

func _vehicle_flags() -> int:
	# Bits 0-1 remain bunk/net. A zero gear field denotes a legacy snapshot.
	# Signed millimetres in bits 11..20 fit exactly in the float32 tank slot.
	return super() | ((gearbox.gear+2) << 2) | (int(gearbox.manual) << 5) \
		| (int(_wading) << 6) | (int(_too_deep) << 7) | (int(handbrake) << 8) \
		| (LIGHTS_FLAG if headlights else 0) | ((roundi(_articulation*1000) & 1023) << 11)

func _read_vehicle_flags(flags: int, occupied: bool) -> void:
	super(flags,occupied)
	var code := (flags >> 2) & 7
	gearbox.gear = code-2 if code else (-1 if velocity.dot(global_basis.z)>0 else 1)
	gearbox.manual = (flags & 32) != 0
	_wading = (flags & 64) != 0
	_too_deep = (flags & 128) != 0
	handbrake = occupied and not destroyed and not bunk and (flags & 256) != 0
	headlights = (flags & LIGHTS_FLAG) != 0
	var mm := (flags >> 11) & 1023
	_set_articulation((mm if mm < 512 else mm-1024)*.001)

func _steering_angle(speed: float, delta: float) -> float:
	# Keep full parking lock, then limit lateral acceleration at road speed.
	var lock := minf(STEER_LIMIT,9.5*_wheelbase/maxf(1.0,speed*speed))
	var steer := _controls.y if occupant and not bunk else 0.0
	var rate := 4.8 if absf(steer)<absf(_turn/lock) else 2.55
	return move_toward(_turn,steer*lock,delta*lock*rate)

func _bounded(p: Vector3, origin := Vector3.ZERO) -> Vector3:
	var q := super(p,origin)
	q.y = minf(p.y,300.0)
	return q

func _set_articulation(travel: float) -> void:
	if _articulation == travel:
		return
	_articulation = travel
	# A rigid wheel box can dig into a rise even when all four tyre rays
	# have support. Follow the same suspension on the host and observers.
	for i in _wheel_shapes.size():
		var lift := travel*DIAGONAL[i]
		var y := _wheel_center_y + lift
		_wheel_shapes[i].position.y = y
		var panel := _pedestrians.panels[_wheel_panel+i]
		panel.position.y = y - panel.size.y*.5
		_pedestrians.panels[_wheel_panel+i] = panel
		if i < _wheels.size():
			_wheels[i].position.y = _wheel_radius + lift

func _accept_support() -> void:
	gearbox.wheel_grip = _next_grip
	_set_articulation(_next_travel)
	_wading = _next_wet
	_too_deep = false

func _tyre_hit(space: PhysicsDirectSpaceState3D, at: Vector3) -> Dictionary:
	_road.from = at+Vector3.UP*.49*UNIT
	_road.to = at-Vector3.UP*.67*UNIT
	var hit := space.intersect_ray(_road)
	if hit.is_empty():
		# A heightmap seam can round a ray onto the wrong triangle.
		const TREAD_OFFSET := Vector3(.008,0,.004)
		_road.from += TREAD_OFFSET
		_road.to += TREAD_OFFSET
		hit = space.intersect_ray(_road)
	return hit

func _support(pose: Transform3D, dry_probe := false, restoring := false) -> Transform3D:
	# Probe the footprints independently. Never follow a roof from a sky
	# ray or average across a cliff, missing wheel or submerged riverbed.
	var h := Vector4.ZERO
	var grip := Vector4.ONE
	var wet := false
	var slipping := false
	# A pedestrian is neither road support nor a solid obstacle. Resolve
	# people once, after testing this step against the actual scenery.
	_road.exclude = _exclude_rids()+RoadImpact.bodies(world)
	var space := get_world_3d().direct_space_state
	for i in _contacts.size():
		var at: Vector3 = pose*(_contacts[i]*UNIT)
		var hit := _tyre_hit(space,at)
		if hit.is_empty() or not hit.collider is StaticBody3D or hit.collider is Trees \
				or hit.collider.is_in_group("water_boats"):
			return Transform3D()
		h[i] = hit.position.y
		var depth := _water_level(hit.position)-h[i]
		if dry_probe and depth > .02:
			return Transform3D()
		var sea := Sea.BOUNDS.has_point(Vector2(at.x,at.z))
		if depth > (.22 if sea else WADING_DEPTH):
			# Body roll or loading a yaw-only save can leave a tyre just over
			# the limit. Only let that tyre climb back out, never go deeper.
			var prior := _tyre_hit(space,to_global(_contacts[i]*UNIT))
			if sea or prior.is_empty() or prior.collider != hit.collider \
					or depth >= _water_level(prior.position)-float(prior.position.y):
				_too_deep = true
				return Transform3D()
		grip[i] = hit.normal.y*lerpf(1.0,.42,smoothstep(.02,WADING_DEPTH,depth))
		if hit.normal.y < (.70 if depth > .0 else .80):
			# One tyre can slip on a steep triangle of the bank. It must
			# still have support, and the chassis grade/travel limits apply.
			if slipping or hit.normal.y < .55 or not _bank_contact(hit.collider,hit.shape,at):
				return Transform3D()
			slipping = true
			grip[i] = 0.0
		wet = wet or depth > .02
	var up := (h.x+h.y-h.z-h.w)*.5/_wheelbase
	var across := (h.y+h.w-h.x-h.z)*.5/_track
	# Residual travel of one suspension corner from the fitted plane. The
	# slanting ford lip loads diagonally opposite wheels at different times.
	var travel := h.dot(DIAGONAL)*.25
	if up*up+across*across > MAX_GRADE*MAX_GRADE or absf(travel) > MAX_TRAVEL:
		return Transform3D()
	pose.origin.y = (h.x+h.y+h.z+h.w)*.25+.02
	pose.basis = Basis.from_euler(Vector3(atan(up),pose.basis.get_euler().y,atan(across)))
	if absf(travel) > .13 and not wet and not world._is_near_river(pose.origin,BANK_REACH):
		# Yaw-only saves shift the tyre footprints on a slope. Recheck once
		# with pitch and roll restored, without relaxing the driving limit.
		return _support(pose) if restoring else Transform3D()
	if not dry_probe:
		# As one diagonal compresses, its opposite loses load at full droop.
		var load := (Vector4.ONE+DIAGONAL*(travel/MAX_TRAVEL)).min(Vector4.ONE)
		_next_grip = grip*load
		_next_travel = travel
		_next_wet = wet
	return pose

func _pedestrian_blocked(next: Transform3D) -> bool:
	# Read-only clearance for a bot's proposed turn, not a simulated step.
	for actor in RoadImpact.people_near(self):
		if not is_instance_valid(actor) or actor.get_meta("proxy_dead",false) or actor.get("is_dead")==true \
				or next.origin.distance_squared_to(actor.global_position)>36.0:
			continue
		if carries(local_peer() if actor == world.player else int(actor.get_meta("peer_id",0))):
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

func _bank_contact(body: StaticBody3D, shape_index: int, at: Vector3) -> bool:
	var owner_id := body.shape_find_owner(shape_index)
	var contact := body.shape_owner_get_owner(owner_id) as CollisionShape3D
	return contact and contact.shape is HeightMapShape3D and world._is_near_river(at,BANK_REACH)

func road_blocked(pose: Transform3D, motion: Vector3, recovery := true) -> bool:
	# Four tyre rays follow the bank. The rigid chassis (and the bot's
	# straight braking probe) would otherwise ram the same rising ground.
	# Repeat this sweep without the supporting heightmap, not its obstacles.
	_sweep.from = pose
	_sweep.motion = motion
	_sweep.recovery_as_collision = recovery
	_sweep.exclude_bodies = RoadImpact.bodies(world)
	while PhysicsServer3D.body_test_motion(get_rid(),_sweep,_obstacle):
		var body := _obstacle.get_collider() as StaticBody3D
		# The bank can crest between the axles. A horizontal edge normal
		# is only acceptable low down, where the wheel boxes graze the bed.
		if not body or (_obstacle.get_collision_normal().y < .80 \
				and (pose.inverse()*_obstacle.get_collision_point()).y > _wheel_radius+.15):
			return true
		if not _bank_contact(body,_obstacle.get_collider_shape(),_obstacle.get_collision_point()):
			return true
		var excluded := _sweep.exclude_bodies
		excluded.append(body.get_rid())
		_sweep.exclude_bodies = excluded
	return false

func _travel(basis: Basis, speed: float) -> Vector3:
	if _slip == 0.0:
		return -basis.z*speed
	return (basis.x*sin(_slip) - basis.z*cos(_slip))*speed

func _same_trunk(body: StaticBody3D, owner_id: int) -> bool:
	return _obstacle.get_collider()==body and body.shape_find_owner(_obstacle.get_collider_shape())==owner_id

func _ease_off_tree(speed: float, delta: float) -> Transform3D:
	# Recovery contacts can block both gears when a trunk is caught between
	# wheel arches. Use the cylinder axis, not the normal of the hooked lip.
	if absf(speed)>RoadImpact.PARKING_SPEED or gearbox.pedal<=0:
		return Transform3D()
	var body := _obstacle.get_collider() as StaticBody3D
	if not body or not (body is Trees or body.is_in_group(&"tree_trunks")):
		return Transform3D()
	var owner_id := body.shape_find_owner(_obstacle.get_collider_shape())
	var trunk := body.shape_owner_get_shape(owner_id,0) as CylinderShape3D
	if not trunk:
		return Transform3D()
	var center := (body.global_transform*body.shape_owner_get_transform(owner_id)).origin
	center.y = _obstacle.get_collision_point().y
	var p := to_local(center)
	var bounds := _pedestrians.panels[0]
	for panel in _pedestrians.panels:
		bounds = bounds.merge(panel)
	var away: Vector3
	var gap: float
	if absf(p.x)>=bounds.end.x-.03 and p.z>=bounds.position.z and p.z<=bounds.end.z:
		away = -global_basis.x*signf(p.x)
		gap = absf(p.x)-bounds.end.x
	elif p.z*speed>0:
		# A bumper against a trunk can only move back out, never through it.
		away = -global_basis.z*signf(p.z)
		gap = absf(p.z)-(bounds.end.z if p.z>0 else -bounds.position.z)
	else:
		return Transform3D()
	var release := trunk.radius+.009-gap
	if release<=0 or release>.24:
		return Transform3D()
	var shift := away*release
	var clear := _support(global_transform.translated(shift))
	if clear==Transform3D() or _bounded(clear.origin)!=clear.origin or road_blocked(clear,Vector3.ZERO):
		return Transform3D()
	# Clear the full shoulder first, then move at most a walking pace. Never
	# exclude a tree body: the same body may own the next trunk as well.
	var step := shift.limit_length(.9*delta)
	if road_blocked(global_transform,step,false) and not _same_trunk(body,owner_id):
		return Transform3D()
	var next := _support(global_transform.translated(step))
	if next==Transform3D() or (road_blocked(next,Vector3.ZERO) and not _same_trunk(body,owner_id)):
		return Transform3D()
	return next

func _drive(speed: float, delta: float) -> bool:
	if not _authority or destroyed or delta <= 0:
		return false
	var pose := global_transform
	# Locked rear wheels let the chassis turn under its momentum. Front
	# steering still works; counter-steering or releasing restores grip.
	var grip_loss := smoothstep(3.5,9.0,speed) if handbrake and not _wading else 0.0
	_yaw_rate = clampf(speed*_turn/_wheelbase*(1.0+grip_loss),-1.24,1.24)
	if grip_loss > 0.0 or _slip != 0.0:
		var limit := MAX_SLIP*smoothstep(2.0,7.0,speed)
		_slip = clampf(_slip+_yaw_rate*delta*grip_loss,-limit,limit)
		_slip = move_toward(_slip,0.0,lerpf(1.6,.14,grip_loss)*delta)
	pose.basis = Basis(Vector3.UP,_yaw_rate*delta)*pose.basis
	var motion := _travel(pose.basis,speed)
	pose.origin += motion*delta
	if _bounded(pose.origin,global_position) != pose.origin:
		return false
	_trees.refresh(world,global_position)
	pose = _support(pose)
	if pose == Transform3D():
		return false
	if road_blocked(global_transform,pose.origin-global_position) or road_blocked(pose,Vector3.ZERO):
		# A clipped mirror is not a head-on collision.
		var normal := _obstacle.get_collision_normal()
		_collision_damage(maxf(0,-motion.dot(normal)),_obstacle.get_collider())
		if destroyed:
			return false
		pose = _ease_off_tree(speed,delta)
		if pose == Transform3D():
			return false
		_yaw_rate = 0.0
	if not _pedestrians.advance(self,pose,delta):
		return false
	_accept_support()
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

func _finish_crash() -> void:
	if _authority and is_instance_valid(world.get("construction")):
		world.construction.supplies.spill(self)
		world.construction.commit()
	super()

func _reset_drive() -> void:
	gearbox.reset()
	_pedestrians.reset()
	_turn = 0.0
	_slip = 0.0
	handbrake = false

func _release(point: Vector3, stopped := true) -> void:
	_reset_drive()
	_too_deep = false
	super(point,stopped)

func rider_save_state(peer_id: int) -> Dictionary:
	var data := super(peer_id)
	if not data.is_empty() and peer_id == occupant and gearbox.manual:
		data["manual_gear"] = gearbox.gear
	return data

func restore_rider(peer_id: int, state: Dictionary) -> bool:
	var seated := carries(peer_id)
	if not super(peer_id,state):
		return false
	# Restore the selector with its driver, not as a surprise for the next
	# person (or bot) to get into an empty parked car.
	var gear = state.get("manual_gear")
	if not seated and peer_id == occupant and landed and _bot_proxy(peer_id) == null \
			and (gear is int or gear is float) and gear >= -1 and gear <= Transmission.REDLINE.size():
		gearbox.manual = true
		gearbox.gear = int(gear)
		_broadcast(true)
	return true

func save_state() -> Dictionary:
	var data := super()
	data["headlights"] = headlights
	if has_trunk():
		data["trunk"] = hold_to_dict().items
	return data

func _restore_payload(state: Dictionary) -> void:
	super(state)
	headlights = state.get("headlights",false) == true
	if has_trunk():
		hold_from_dict({"items":state.get("trunk",[])})
	# A save stores yaw, not pitch or roll. Seat the wheels again on the
	# survey on load, before any remote rider sees the parking snapshot.
	var pose := _support(global_transform,false,true)
	if pose != Transform3D():
		_accept_support()
		global_transform = pose
		_target = pose
		_parked = pose
	landed = true
	_reset_drive()

func simulate(delta: float) -> void:
	if not _authority:
		return
	_roll(delta)
	if armed:
		_fire_control(delta)

func _roll(delta: float) -> void:
	if destroyed:
		handbrake = false
		_slip = 0.0
		if not landed:
			_finish_crash()
		return
	_impact_wait = maxf(0.0,_impact_wait-delta)
	var speed := velocity.length() if _slip != 0.0 else -velocity.dot(global_basis.z)
	var was_moving := not landed
	var running := occupant != 0 and not bunk and fuel>0
	if running:
		var effort := maxf(gearbox.pedal,absf(speed)/gearbox.top_speed)
		fuel = maxf(0,fuel-delta*(.005+.056*effort)*fuel_capacity/95.0)
		running = fuel>0
	var brake := _controls.w>0 or _input_age > INPUT_TIMEOUT or not occupant or bunk
	handbrake = _controls.z > .5 and not brake
	speed = gearbox.advance(speed,_controls.x,brake,running,delta,WADING_SPEED if _wading else INF,handbrake)
	_turn = _steering_angle(speed,delta)
	_pedestrians.strength = 0.0
	if not is_zero_approx(speed) and not _drive(speed,delta):
		speed = 0.0
		gearbox.pedal = 0.0
		if destroyed:
			return
	if _pedestrians.strength>0:
		speed *= .9
		_impact(_pedestrians.strength)
	rpm = move_toward(rpm,gearbox.revs(speed) if running else 0.0,delta*1.8)
	landed = is_zero_approx(speed)
	if landed or _wading:
		_slip = 0.0
	velocity = _travel(global_basis,speed)
	if landed:
		_yaw_rate = 0
	if was_moving and landed or global_position.distance_squared_to(_parked.origin)>9.0:
		_park_here()
	if (was_moving and landed) or _pedestrians.strength>0:
		_broadcast(true,0,_pedestrians.strength)

func _tyre_effects(delta: float) -> void:
	if not landed and not destroyed and velocity.length_squared()>.16 and (_authority or _arrival_age<INPUT_TIMEOUT):
		var camera := get_viewport().get_camera_3d()
		if camera and camera.global_position.distance_squared_to(global_position)<TyreEffects.RANGE*TyreEffects.RANGE:
			if _tyres == null:
				_tyres = TyreEffects.new()
				_tyres.setup(self)
			_tyres.roll(self,delta)
			return
	if _tyres != null:
		_tyres.stop()

func _process(delta: float) -> void:
	if armed:
		_present_gun(delta)
	_sync_crew()
	_tyre_effects(delta)
	if not occupant and crew_actors.is_empty() and rpm==0 and not _engine.playing:
		return
	var roll := velocity.dot(global_basis.z)*delta/_wheel_radius
	_spin = wrapf(_spin+roll,-PI,PI)
	if not handbrake:
		_rear_spin = wrapf(_rear_spin+roll,-PI,PI)
	if not _authority:
		_turn = _steering_angle(velocity.length(),delta)
	for i in _wheels.size():
		_wheels[i].basis = Basis(Vector3.UP,_turn if i<2 else 0)*Basis(Vector3.RIGHT,_spin if i<2 else _rear_spin)
	_steering.rotation.z = _turn*1.3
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
