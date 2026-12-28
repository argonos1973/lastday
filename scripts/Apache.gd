extends "res://scripts/ArmedVehicle.gd"
## Tandem attack helicopter: the pilot flies and fires the chin turret.
const Base = preload("res://scripts/NorthAirbase.gd")
const UNIT := 1.34
const PIVOT := Vector3(0,.811,-2.365)*UNIT
const BARREL := 1.404*UNIT
const TAIL_ROTOR := Vector3(-.694,3.11778,9.19804)
const TAIL_RADIUS := 1.43
const REST := Vector2(0,-.07)
const MIN_AIM := Vector2(-1.12,-1.23)
const MAX_AIM := Vector2(1.12,.09)
# An attack helicopter outruns the ET-071 by almost half as much again.
const TOP_SPEED := 47.0

func _init() -> void:
	vehicle_kind = "apache"
	armed = true
	_rest_aim = REST
	_min_aim = MIN_AIM
	_max_aim = MAX_AIM
	_barrel = BARREL
	aim = REST
	_max_speed = TOP_SPEED
	_back_speed = 16.0
	_side_speed = 16.0
	_climb_speed = 11.5
	_agility = 14.0
	_model_unit = UNIT
	_model_path = "res://assets/models/props/apache.glb"
	# Tandem cockpit: pilot aft, copilot forward. The other views are cameras.
	_pilot_seat = Vector3(0,2.28,-1.26)
	_passenger_seats = [Vector3(0,1.88,-2.83)]
	view_seats = [Vector3(0,2.96,-1.43),Vector3(0,2.55,-3.01),
		Vector3(-.36,2.81,-1.68),Vector3(.36,2.81,-1.68),Vector3(0,3.56,2.8)]
	view_angles = [Vector3(0,-15,82),Vector3(0,-12,78),Vector3(90,-15,76),Vector3(-90,-15,76),Vector3(180,-18,78)]
	_rotor_radius = 7.30
	_rotor_height = 4.02254
	_landing_points = [Vector3(-1.054,0,-1.081),Vector3(1.054,0,-1.081),Vector3(0,0,9.51)]
	_exit_spots = [Base.APACHE_DOOR,Base.APACHE_DOOR*Vector3(-1,1,1),
		Vector3(2.15,0,-4.05),Vector3(-2.15,0,-4.05)]

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	return Vector3(absf(p.x)-1.24,p.y,p.z-clampf(p.z,-4.16,-1.94)).length()

func hull_center() -> Vector3:
	return to_global(Vector3(0,2.12,-.15)*UNIT)

func _build_hull() -> void:
	_box(Vector3(0,2.12,-.15),Vector3(1.79,2.26,5.93))
	_box(Vector3(0,2.05,-3.49),Vector3(1.56,1.53,1.47))
	_box(Vector3(0,1.87,-4.54),Vector3(.72,.79,.92))
	_box(Vector3(0,1.71,3.51),Vector3(1.1,1.52,1.52))
	_box(Vector3(0,1.37,6.69),Vector3(.63,.77,5.11))
	_box(Vector3(0,2.61,9.41),Vector3(.39,2.09,1.08))
	_box(Vector3(0,1.44,9.05),Vector3(3.18,.12,1.04))
	_box(Vector3(0,.62,9.51),Vector3(.19,1.22,.34))
	_box(Vector3(0,3.84,0),Vector3(.52,1.52,.52))
	_box(Vector3(0,4.86,0),Vector3(1.31,.47,1.31))
	_box(Vector3(0,2.67,1.71),Vector3(2.66,1.03,2.91))
	for s in [-1,1]:
		_box(Vector3(s*1.98,1.37,-.21),Vector3(1.32,.53,1.6))
		_box(Vector3(s*1.72,1.88,.42),Vector3(1.93,.35,1.23))
		_box(Vector3(s*1.054,.33,-1.081),Vector3(.2,.64,.65))
	_tail_disc = _disc(TAIL_ROTOR*UNIT,TAIL_RADIUS*UNIT,.23*UNIT)
	_tail_disc.rotation.z = PI*.5

func _setup_model() -> void:
	super()
	_damage_fx.vent = Vector3(0,3.1,1.54)*UNIT
	_engine.position.y = _rotor_height-.65
	_setup_gun(_visual.get_node("CannonMount"))

func can_fire() -> bool:
	return super() and rpm >= .95

func _breech(_angles: Vector2) -> Vector3:
	return PIVOT

func _gun_basis(angles: Vector2 = aim) -> Basis:
	return super(Vector2(angles.x,maxf(angles.y,.0) if landed else angles.y))

func _detach_pilot() -> void:
	super()
	_reset_gun()

func _at_service_pad() -> bool:
	if not landed or not Base.inside(global_position.x,global_position.z) or absf(global_position.y-Base.ORIGIN.y) > .4:
		return false
	if global_position.distance_squared_to(Base.VISITOR) < 25.0:
		return true
	for i in Base.PADS.size():
		if global_position.distance_squared_to(Base.pad(i)) < 25.0:
			return true
	return false
