extends "res://scripts/Humvee.gd"
## Vega is a four-seat crew pickup. Senda keeps the cargo bay clear of
## passenger seats so its conversion never displaces another player.
const BED := Vector3(-.481,1.466,1.33)
var _kit: Node3D
var _door: Node3D

func _init(van := false) -> void:
	super()
	vehicle_kind = "van" if van else "pickup"
	_model_name = "Senda" if van else "Vega"
	_model_path = "res://assets/models/props/senda.glb" if van else "res://assets/models/props/vega.glb"
	_speed_limit = 21 if van else 25
	_wheel_radius = .39
	fuel_capacity = 74 if van else 68
	reserve_capacity = 12
	if van:
		_passenger_seats = [_passenger_seats[0]]
		view_seats = view_seats.duplicate()
		view_seats[2] = Vector3(-.28,2.16,2.12)
		view_seats[3] = Vector3(.52,2.13,1.22)
		view_angles = view_angles.duplicate()
		view_angles[2] = Vector3(0,-23,82)
		view_angles[3] = Vector3(66,-22,78)

func _build_hull() -> void:
	_box(Vector3(0,.82,0),Vector3(2.21,.895,5.28))
	if vehicle_kind=="van":
		_box(Vector3(0,1.893,.81),Vector3(2.13,1.353,3.56))
	else:
		_box(Vector3(0,1.604,.054),Vector3(2.06,.918,2.21))
	for p: Vector3 in WHEELS:
		_box(p+Vector3.UP*.41,Vector3(.31,.52,.703))

func _setup_model() -> void:
	super()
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
		return {"bunk":true,"seat":Transform3D(Basis.IDENTITY,BED)}
	return super(actor)

func _detach_pilot() -> void:
	if is_instance_valid(passenger) and passenger.is_sleeping:
		passenger.stop_sleep()
	super()

func _update_cabin() -> void:
	if _kit:
		_kit.visible = camper
		_door.position = Vector3(.143,0,1.214) if camper and landed and not destroyed else Vector3.ZERO
	if occupant and is_instance_valid(passenger) and passenger==world.get("player"):
		if bunk and not passenger.is_sleeping:
			passenger.start_sleep()
		elif not bunk and passenger.is_sleeping:
			passenger.stop_sleep()

func _restore_payload(state: Dictionary) -> void:
	super(state)
	_update_cabin()

func _process(delta: float) -> void:
	if _kit:
		_update_cabin()
	super(delta)
