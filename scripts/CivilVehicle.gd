extends "res://scripts/Humvee.gd"
## Vega is a four-seat crew pickup. Senda has a rear-facing camper seat
## beside the sliding door. Neither the seat nor the berth costs cargo space.
const Stove = preload("res://scripts/CamperStove.gd")
const REAR := 1 # crew[0] remains the original front passenger.
const REAR_CHAIR := Vector3(.784,1.484,.322)
const REAR_SLEEP := 1 << 21 # Above suspension travel, inside the float32 flag word.
const BED := Vector3(-.701,1.484,1.257)*UNIT
const BUNK_EYE := Vector3(.816,2.094,1.21)*UNIT
const BUNK_FOCUS := Vector3(-.39,1.54,1.36)*UNIT
var _kit: Node3D
var _galley: Node3D
var _stove: Stove
var _door: Node3D
var _reading_light: SpotLight3D
var _speedometer: Node3D
var _tachometer: Node3D
var _rear_sleep := false
var _rear_view := false
var timber_slots := {}
var _rack: Node3D

func _init(van := false) -> void:
	super(WHEELS,21.0 if van else 25.0,1.96 if van else 2.4)
	vehicle_kind = "van" if van else "pickup"
	camper = van
	armed = false
	_model_name = "Senda" if van else "Vega"
	_model_path = "res://assets/models/props/senda.glb" if van else "res://assets/models/props/vega.glb"
	_half_size.y = 2.68
	_wheel_radius = (.377 if van else .414)*UNIT
	fuel_capacity = 74 if van else 68
	reserve_capacity = 12
	_pilot_seat = Vector3(-.489,1.032,-.681) if van else Vector3(-.489,.98,-.396)
	var mirror := Vector3(-1,1,1)
	_passenger_seats = [_pilot_seat*mirror]
	var eyes := _pilot_seat+Vector3(0,.684,-.044)
	view_seats = [eyes,eyes*mirror]
	view_angles[0] = Vector3(0,-12,80)
	if van:
		_passenger_seats.append(REAR_CHAIR/UNIT)
		view_seats.append_array([Vector3(.57,2.62,.55)/UNIT,Vector3(.13,2.99,1.23)/UNIT,Vector3(0,1.365,-1.94)])
		view_angles[2] = Vector3(163,-24,81)
		view_angles[3] = Vector3(-127,-43,64)
	else:
		_passenger_seats.append_array([Vector3(-.489,.98,.597),Vector3(.489,.98,.597)])
		view_seats.append_array([Vector3(-.489,1.65,.48),Vector3(.489,1.65,.48),Vector3(0,1.46,-1.59)])

func _ready() -> void:
	if vehicle_kind=="van":
		_stove = Stove.new()
		_stove.name = "CamperStove"
		add_child(_stove)
	super()
	# On join the settlement snapshot can precede registration of the fleet.
	if is_instance_valid(world.get("construction")):
		for lot in world.construction.supplies.cargo(boat_id):
			if lot.has("rack"):
				tie_timber(lot)

func tie_timber(lot: Dictionary) -> void:
	var site = world.construction
	var slots: Array = site.Book.rack_slots(vehicle_kind)
	if lot.rack>=slots.size() or timber_slots.has(lot.id):
		return
	var log_: bool = lot.stock.has("X")
	var center: Vector3 = slots[lot.rack][1]
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(.34,.34,3.11) if log_ else Vector3(.49,.26,3.)
	col.position = center if log_ else center+Vector3(-.032,-.05,0)
	col.shape = shape
	add_child(col)
	timber_slots[lot.id] = col
	if site.rendered and _visual != null:
		if _rack==null:
			_rack = site.view.rack(_visual,vehicle_kind)
		site.view.secure(col,center-col.position,log_)

func untie_timber(id: String) -> void:
	if not timber_slots.has(id):
		return
	var col: CollisionShape3D = timber_slots[id]
	timber_slots.erase(id)
	remove_child(col)
	col.queue_free()
	if timber_slots.is_empty() and _rack!=null:
		_rack.hide()
		_rack.queue_free()
		_rack = null

func can_cover() -> bool:
	return timber_slots.is_empty() and super()

func _build_hull() -> void:
	_box(Vector3(0,.82,0),Vector3(2.15,.895,5.31))
	if vehicle_kind=="van":
		_box(Vector3(0,1.76,.76),Vector3(2.09,1.27,3.65))
		_box(Vector3(0,1.46,-1.324),Vector3(2.03,.478,.534))
	else:
		_box(Vector3(0,1.589,.035),Vector3(2.06,.874,2.17))
	for p: Vector3 in WHEELS:
		_box(p+Vector3.UP*.41,Vector3(.31,.52,.703))

func _setup_model() -> void:
	super()
	_speedometer = _visual.get_node("Speedometer")
	_tachometer = _visual.get_node("Tachometer")
	_update_gauges()
	if vehicle_kind=="van":
		_kit = _visual.get_node("Camper")
		_galley = _visual.get_node("Galley")
		_stove.setup(_visual)
		_door = _visual.get_node("SlidingDoor")
		_reading_light = SpotLight3D.new()
		_reading_light.name = "ReadingLight"
		_reading_light.position = Vector3(.13,3.13,1.69)
		_reading_light.rotation.x = -PI*.54
		_reading_light.spot_angle = 62
		_reading_light.spot_range = 2.45
		_reading_light.light_color = Color("#ffdcaf")
		_reading_light.light_energy = 1.65
		_reading_light.distance_fade_enabled = true
		_reading_light.distance_fade_begin = 16
		_reading_light.distance_fade_length = 9
		_kit.add_child(_reading_light)
		_update_cabin()

func in_camper(id: int) -> bool:
	return vehicle_kind=="van" and id!=0 and crew[REAR]==id

func use_galley(id: int) -> bool:
	return _stove != null and _stove.use(id)

func galley_heat_at(world_pos: Vector3) -> float:
	return _stove.warmth(to_local(world_pos)) if _stove else 0.0

func _at_slider(pos: Vector3) -> bool:
	var p := to_local(pos)
	return p.x>1.2 and p.z>=-.38 and p.z<1.75

func get_interaction_text(actor = null) -> String:
	if vehicle_kind=="van" and not destroyed and not camo and not reserved_by and actor is Node3D and _at_slider(actor.global_position):
		if crew[REAR]:
			return Lang.t("Plaza camper ocupada","Camper seat taken")
		return Lang.t("[F] Entrar en la camper","[F] Enter camper") if camper else \
			Lang.t("[F] Desplegar y entrar en la camper","[F] Set up and enter camper")
	return super(actor)

func _boarding_seat(pos: Vector3, bot: bool) -> int:
	if vehicle_kind!="van" or bot:
		return super(pos,bot)
	var seat := REAR if _at_slider(pos) else super(pos,bot)
	if seat==REAR and not crew[REAR]:
		camper = true
	return seat

func try_exit(id: int, towards := Vector3.INF) -> bool:
	# Prefer the sliding door, retaining the shared capsule, water and
	# recent-exit tests if it is against a wall or another rider just left.
	return super(id,to_global(DOORS[3]) if in_camper(id) else towards)

func passenger_prompt() -> String:
	if vehicle_kind=="van" and landed and not destroyed:
		if is_sleeping_aboard(local_peer()):
			return Lang.t("B  /  Despertar","B  /  Wake up")
		if _rear_sleep:
			return Lang.t("Cama ocupada","Bed occupied")
		if _stove.flags:
			return Lang.t("Cocinando","Cooking")
		if in_camper(local_peer()):
			return Lang.t("G Cabina  C Cocina  B Cama  F Salir","G Cab  C Cook  B Bed  F Exit")
		if occupant==local_peer() and fuel<=0:
			return super()
		if not crew[REAR]:
			return Lang.t("G  /  Camper","G  /  Camper")
		return Lang.t("Camper ocupada","Camper occupied")
	return super()

func _front_seat() -> int:
	if not occupant and landed:
		return WHEEL
	return REAR if crew[0] else 0

func request_service(action: String) -> void:
	var id := local_peer()
	if vehicle_kind!="van" or action not in ["rear","front","convert","fold","sleep","wake"]:
		super(action)
		return
	if not carries(id) or destroyed:
		return
	var actor := _actor(id)
	if not landed and (action not in ["rear","front"] or id==occupant or not camper):
		actor.notice.emit(Lang.t("Detente para usar la camper.", "Park to use the camper."))
	elif action=="front" and _front_seat()==REAR:
		actor.notice.emit(Lang.t("No hay sitio en la cabina.", "No free front seats."))
	elif crew[REAR] and (action in ["rear","fold"] or (action=="sleep" and id==occupant)):
		actor.notice.emit(Lang.t("La camper está ocupada.", "The camper is occupied."))
	elif action=="sleep" and bunk:
		actor.notice.emit(Lang.t("La cama está ocupada.", "The bed is occupied."))
	# B can follow C before the client has received the unfolded bed.
	elif _authority and action=="sleep" and not camper:
		actor.notice.emit(Lang.t("Pulsa C para desplegar la cama.", "Press C to unfold the bed."))
	elif _authority:
		service(id,action)
	else:
		_request_service.rpc_id(1,action)

func service(id: int, action: String) -> bool:
	if vehicle_kind!="van" or (action not in ["rear","front"] and not in_camper(id)):
		return super(id,action)
	if not _authority or not carries(id) or not _alive(id) or destroyed or camo or _bot_proxy(id)!=null:
		return false
	if action=="rear":
		if crew[REAR] or is_sleeping_aboard(id) or (not landed and (id==occupant or not camper)):
			return false
		camper = true
		_move_station(id,WHEEL if id==occupant else 0,REAR)
	elif action=="front":
		var seat := _front_seat()
		if not in_camper(id) or seat==REAR or _rear_sleep:
			return false
		_stove.cancel()
		_move_station(id,REAR,seat)
	elif landed and camper and not bunk and action==("wake" if _rear_sleep else "sleep"):
		_stove.cancel()
		_rear_sleep = not _rear_sleep
		_sync_riders()
		_broadcast(true)
	else:
		return false
	_update_cabin()
	world.call_deferred("_save_world_change_silent")
	return true

func _cabin_action(action: String) -> bool:
	if vehicle_kind!="van" or not landed:
		return super(action)
	if action=="convert" and not camper:
		camper = true
	elif action=="fold" and camper and not bunk and not crew[REAR]:
		camper = false
	elif action=="sleep" and camper and not bunk and not crew[REAR]:
		bunk = true
		_controls = Vector4.ZERO
	elif action=="wake" and bunk:
		bunk = false
	else:
		return super(action)
	_sync_riders()
	_update_cabin()
	return true

func is_sleeping_aboard(id: int) -> bool:
	return id!=0 and landed and not destroyed and ((bunk and occupant==id) or (_rear_sleep and in_camper(id)))

func trunk_reaches(actor, peer_id := 0) -> bool:
	return not is_sleeping_aboard(peer_id) and super(actor,peer_id)

func _vehicle_flags() -> int:
	return super() | (REAR_SLEEP if _rear_sleep else 0) | (_stove.flags if _stove else 0)

func _read_vehicle_flags(flags: int, occupied: bool) -> void:
	super(flags,occupied)
	_rear_sleep = camper and landed and not destroyed and not bunk and (flags & REAR_SLEEP)!=0
	if _stove:
		_stove.display(flags if camper and landed and not destroyed else 0)

func rider_save_state(peer_id: int) -> Dictionary:
	var data := super(peer_id)
	if _rear_sleep and in_camper(peer_id):
		data["bunk"] = true
	return data

func restore_rider(peer_id: int, state: Dictionary) -> bool:
	if vehicle_kind!="van" or int(state.get("seat",-2))!=REAR:
		return super(peer_id,state)
	if not camper or not super(peer_id,state):
		return false
	if state.get("bunk",false)==true and landed and not bunk:
		_rear_sleep = true
		_sync_riders()
		_broadcast(true)
	return true

func _release_crew(peer_id: int, point: Vector3) -> void:
	if in_camper(peer_id):
		_stove.cancel()
		_rear_sleep = false
	super(peer_id,point)

func release_disconnected_peer(id: int) -> void:
	if in_camper(id):
		_stove.cancel()
	super(id)

func simulate(delta: float) -> void:
	# Keep the brake on until the guest wakes or leaves the berth.
	if _authority and _rear_sleep:
		_controls = Vector4(0,0,0,1)
	super(delta)
	if _authority and _stove and not landed:
		_stove.cancel()

func _return_to_parking() -> void:
	# A sleeping survivor occupies a berth, not the controls. Keep the parked
	# camper through a dropped link and the reconnect handshake, but not death.
	if is_sleeping_aboard(occupant) and _keep_disconnected_rider(occupant):
		_controls = Vector4.ZERO
		return
	super()

func pilot_position() -> Vector3:
	return to_global(BED) if bunk else super()

func seat_position(seat: int) -> Vector3:
	return to_global(BED) if seat==REAR and _rear_sleep else super(seat)

func rider_pose(actor: Node) -> Dictionary:
	var rear := vehicle_kind=="van" and _rider_index(actor)==REAR
	if (bunk and actor==passenger) or (_rear_sleep and rear):
		return {"bunk":true,"seat":Transform3D(Basis.IDENTITY,BED),"bunk_eye":BUNK_EYE,"bunk_focus":BUNK_FOCUS}
	if rear:
		var pose := _seated_pose(Vector3.ZERO)
		pose.seat = Transform3D(Basis(Vector3.UP,PI),REAR_CHAIR)*pose.seat
		pose.left_foot = REAR_CHAIR+Vector3(.19,-.43,.78)
		pose.right_foot = REAR_CHAIR+Vector3(-.19,-.43,.78)
		pose.left = REAR_CHAIR+Vector3(.19,.22,.39)
		pose.right = REAR_CHAIR+Vector3(-.19,.22,.39)
		pose.left_axis = Vector3.RIGHT
		pose.right_axis = Vector3.LEFT
		return pose
	return super(actor)

func door_offset() -> Vector3:
	return Vector3(.228,0,1.29)*UNIT if camper and landed and not destroyed and not camo else Vector3.ZERO

func _update_cabin() -> void:
	if _kit:
		_kit.visible = camper
		_galley.visible = camper
		_door.position = door_offset()
		_reading_light.visible = not _door.position.is_zero_approx()
	var id := local_peer()
	var actor := _actor(id)
	if not carries(id) or not is_instance_valid(actor) or actor.get("rowing_boat")!=self:
		_rear_view = false
		return
	if _rear_view!=in_camper(id) and actor._flight_view!=null:
		_rear_view = in_camper(id)
		actor._flight_view.select(actor.camera,3 if _rear_view else (1 if id==occupant else 2))
		actor._boat_prompt_timer = Cockpit.HELP_SECONDS
	if is_sleeping_aboard(id) and not actor.is_sleeping:
		actor.start_sleep()
	elif not is_sleeping_aboard(id) and actor.is_sleeping:
		actor.stop_sleep()

func _restore_payload(state: Dictionary) -> void:
	super(state)
	_update_cabin()

func _update_gauges() -> void:
	_speedometer.rotation.z = lerpf(2.2,-2.2,clampf(velocity.length()*3.6/160,0,1))
	_tachometer.rotation.z = lerpf(2.2,-2.2,rpm)

func _process(delta: float) -> void:
	if _kit:
		_update_cabin()
	if occupant or _engine.playing or not landed:
		_update_gauges()
	super(delta)
