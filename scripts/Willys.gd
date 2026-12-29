extends "res://scripts/Humvee.gd"
## Open civilian Jeep. The origin is halfway between the two axles.
const AXLES := [Vector3(-.6263,0,-1.03321),Vector3(.6263,0,-1.03321),
	Vector3(-.6263,0,1.03321),Vector3(.6263,0,1.03321)]

func _init() -> void:
	super(AXLES,20.0,2.26)
	vehicle_kind = "jeep"
	armed = false
	_model_name = "Jeep Willys"
	_model_path = "res://assets/models/props/jeep.glb"
	_half_size = Vector2(.78,1.78)
	_wheel_radius = .37525*UNIT
	fuel_capacity = 57
	reserve_capacity = 10
	_pilot_seat = Vector3(-.316,.792,.26)
	# The 74 cm rear cushion fits one rig between the wheel housings.
	_passenger_seats = [Vector3(.445,.792,.26),Vector3(0,.965,1.354)]
	_exit_spots = [Vector3(-1.94,0,.13),Vector3(1.94,0,.13),Vector3(-1.94,0,1.56),Vector3(1.94,0,1.56)]
	view_seats = [Vector3(-.316,1.442,.207),Vector3(.445,1.442,.123),
		Vector3(-.52,1.585,1.22),Vector3(.52,1.585,1.22),Vector3(0,1.225,-1.12)]
	view_angles[0] = Vector3(0,-11,80)

func _build_hull() -> void:
	_box(Vector3(0,.49,.018),Vector3(1.21,.32,3.14))
	_box(Vector3(0,.83,-.84),Vector3(1.07,.52,.97))
	_box(Vector3(0,1.27,-.17),Vector3(1.19,.67,.082))
	_box(Vector3(0,.78,1.47),Vector3(1.43,.61,.19))
	_box(Vector3(.236,1,1.685),Vector3(.746,.746,.185))
	for side in [-1,1]:
		_box(Vector3(side*.522,.766,1.035),Vector3(.414,.466,.851))
		_box(Vector3(side*.58,.749,-.831),Vector3(.31,.263,.99))
	for p: Vector3 in AXLES:
		_box(p+Vector3.UP*.41,Vector3(.182,.51,.652))

func _setup_model() -> void:
	super()
	_engine.position = Vector3(0,.72,-.94)*UNIT
	_damage_fx.vent = Vector3(0,1.09,-.98)*UNIT

func hull_center() -> Vector3:
	return to_global(Vector3(0,.775,0)*UNIT)

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	if _behind_tailgate(p):
		return super(pos)
	return Vector3(absf(p.x)-.74*UNIT,p.y,p.z-clampf(p.z,0,1.32*UNIT)).length()
