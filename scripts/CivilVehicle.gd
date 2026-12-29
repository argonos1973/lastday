extends "res://scripts/Humvee.gd"
## Vega is a four-seat crew pickup. Senda has two front seats and a
## folding camper kit, independent of the cargo in the rear locker.
const BED := Vector3(-.701,1.484,1.257)*UNIT
const BUNK_EYE := Vector3(.816,2.094,1.21)*UNIT
const BUNK_FOCUS := Vector3(-.39,1.54,1.36)*UNIT
var _kit: Node3D
var _door: Node3D
var _reading_light: SpotLight3D
var _speedometer: Node3D
var _tachometer: Node3D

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
		# Look back from between the front seats to see the bed and the sink together.
		view_seats.append_array([Vector3(0,2.054,-.297),Vector3(.71,2.064,1.91),Vector3(0,1.365,-1.94)])
		view_angles[2] = Vector3(180,-24,84)
		view_angles[3] = Vector3(62,-27,80)
	else:
		_passenger_seats.append_array([Vector3(-.489,.98,.597),Vector3(.489,.98,.597)])
		view_seats.append_array([Vector3(-.489,1.65,.48),Vector3(.489,1.65,.48),Vector3(0,1.46,-1.59)])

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

func request_service(action: String) -> void:
	if vehicle_kind=="van" and local_peer()==occupant and is_instance_valid(passenger):
		if action in ["convert","fold","sleep"] and not landed:
			passenger.notice.emit(Lang.t("Detente para usar la camper.", "Park to use the camper."))
			return
		# A remote driver can press B before the reply to C arrives.
		if _authority and action=="sleep" and not camper:
			passenger.notice.emit(Lang.t("Pulsa C para desplegar la cama.", "Press C to unfold the bed."))
			return
	super(action)

func _cabin_action(action: String) -> bool:
	if vehicle_kind!="van" or not landed:
		return super(action)
	if action=="convert" and not camper:
		camper = true
	elif action=="fold" and camper and not bunk:
		camper = false
	elif action=="sleep" and camper and not bunk:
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
	return bunk and id!=0 and occupant==id and landed and not destroyed

func _return_to_parking() -> void:
	# A sleeping survivor occupies a berth, not the controls. Keep the parked
	# camper through a dropped link and the reconnect handshake, but not death.
	if is_sleeping_aboard(occupant) and _keep_disconnected_rider(occupant):
		_controls = Vector4.ZERO
		return
	super()

func pilot_position() -> Vector3:
	return to_global(BED) if bunk else super()

func rider_pose(actor: Node) -> Dictionary:
	if bunk and actor==passenger:
		return {"bunk":true,"seat":Transform3D(Basis.IDENTITY,BED),"bunk_eye":BUNK_EYE,"bunk_focus":BUNK_FOCUS}
	return super(actor)

func _detach_pilot() -> void:
	if is_instance_valid(passenger) and passenger.is_sleeping:
		passenger.stop_sleep()
	super()

func _update_cabin() -> void:
	if _kit:
		_kit.visible = camper
		var open := camper and landed and not destroyed and not camo
		_door.position = Vector3(.228,0,1.29)*UNIT if open else Vector3.ZERO
		_reading_light.visible = open
	if occupant and is_instance_valid(passenger) and passenger==world.get("player"):
		if bunk and not passenger.is_sleeping:
			passenger.start_sleep()
		elif not bunk and passenger.is_sleeping:
			passenger.stop_sleep()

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
