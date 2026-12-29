extends "res://scripts/Humvee.gd"
## Vega is a four-seat crew pickup. Senda keeps the cargo bay clear of
## passenger seats so its conversion never displaces another player.
const BED := Vector3(-.701,1.484,1.257)*UNIT
const BUNK_EYE := Vector3(.816,2.094,1.21)*UNIT
const BUNK_FOCUS := Vector3(-.39,1.54,1.36)*UNIT
var _kit: Node3D
var _door: Node3D
var _speedometer: Node3D
var _tachometer: Node3D

func _init(van := false) -> void:
	super(WHEELS,21.0 if van else 25.0,1.96 if van else 2.4)
	vehicle_kind = "van" if van else "pickup"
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
		view_seats.append_array([Vector3(.235,2.103,1.978),Vector3(.71,2.064,1.91),Vector3(0,1.365,-1.94)])
		view_angles[2] = Vector3(7,-23,83)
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
		_kit.hide()

func _cabin_action(action: String) -> bool:
	if vehicle_kind!="van":
		return false
	if action=="convert" and not camper and at_depot():
		camper = true
	elif action=="sleep" and camper and not bunk:
		bunk = true
		_controls = Vector4.ZERO
	elif action=="wake" and bunk:
		bunk = false
	else:
		return false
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
		_door.position = Vector3(.228,0,1.29)*UNIT if camper and landed and not destroyed and not camo else Vector3.ZERO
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
