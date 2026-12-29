extends "res://scripts/RescueHelicopter.gd"
## The fleet owns authority, seats and recovery. Unlike a rotorcraft, the
## 172 rolls on its wheels, needs airspeed for lift and cannot hover.
const Roads = preload("res://scripts/SouthRoutes.gd")
const Field = preload("res://scripts/Airfield.gd")
const Lights = preload("res://scripts/MarineLights.gd")
const ID := "cessna_1"
const STAND := Roads.FIELD+Field.FREIGHT
const UNIT := 1.17
const ROTATE := 23.0
const CRUISE := 45.0
const POWER := 3.45
const BRAKE := 6.2
const CLIMB := 7.5
const SINK := 5.8
const DOORS := [Vector3(-2.3,0,-.38),Vector3(2.3,0,-.38),Vector3(-2,0,1.18),Vector3(2,0,1.18)]
var on_wheels := true
var _prop: Node3D
var _yokes: Array[Node3D] = []
var _wheels: Array[Node3D] = []
var _navigation_lights: Node3D

func _init() -> void:
	vehicle_kind = "cessna"
	_model_path = "res://assets/models/props/cessna_172.glb"
	_model_unit = UNIT
	_engine_path = "res://assets/audio/cessna_engine.wav"
	_rotor_radius = 0
	_max_speed = 57
	fuel_capacity = 159
	reserve_capacity = 18
	_pilot_seat = Vector3(-.319,1.227,-.245)
	_passenger_seats = [Vector3(.315,1.227,-.245),Vector3(-.26,1.204,.838),Vector3(.26,1.204,.838)]
	view_seats = [Vector3(-.305,2.023,-.365),Vector3(.307,2.023,-.39),
		Vector3(-.33,1.972,.62),Vector3(.33,1.972,.62),Vector3(0,1.99,.54)]
	view_angles = [Vector3(0,-12,80),Vector3(-12,-13,80),Vector3(78,-19,78),
		Vector3(-78,-19,78),Vector3(0,-10,73)]
	_exit_spots = DOORS
	_landing_points = [Vector3(0,0,-2.379),Vector3(-1.11,0,-.422),Vector3(1.11,0,-.422)]

func _build_hull() -> void:
	_box(Vector3(0,1.48,.18),Vector3(1.23,1.48,3.4))
	_box(Vector3(0,1.51,-2.33),Vector3(1.04,.94,1.77))
	_box(Vector3(0,1.48,3.57),Vector3(.54,.65,3.63))
	_box(Vector3(0,2.26,-.16),Vector3(13.49,.19,1.88))
	_box(Vector3(0,1.37,5.33),Vector3(4.19,.13,1.15))
	_box(Vector3(0,2.13,5.49),Vector3(.18,1.85,1.62))
	for p: Vector3 in _landing_points:
		_box(p+Vector3.UP*.35,Vector3(.29,.64,.66))
	var disc := _disc(Vector3(0,1.764,-3.35)*UNIT,1.42*UNIT,.1)
	disc.rotation.x = PI*.5

func _setup_model() -> void:
	_visual.name = "Cessna172"
	_prop = _visual.get_node("Propeller")
	_yokes.assign([_visual.get_node("PilotYoke"),_visual.get_node("RightYoke")])
	_wheels.assign([_visual.get_node("MainWheels"),_visual.get_node("NoseWheel")])
	_engine.name = "Piston"
	_engine.position = Vector3(0,1.6,-2.7)*UNIT
	_damage_fx.vent = _engine.position
	_navigation_lights = Node3D.new()
	_visual.add_child(_navigation_lights)
	_navigation_lights.add_child(Lights.halo(Vector3(-7.9,2.81,-.38),Lights.PORT,.092))
	_navigation_lights.add_child(Lights.halo(Vector3(7.9,2.81,-.38),Lights.STARBOARD,.092))
	_navigation_lights.add_child(Lights.halo(Vector3(0,3.64,7.36),Color.WHITE,.076))
	_navigation_lights.hide()

func rider_pose(actor: Node) -> Dictionary:
	var seat := _rider_index(actor)
	var origin: Vector3 = _pilot_seat if seat < 0 else _passenger_seats[seat]
	var pose := _seated_pose(origin)
	pose.left_foot = origin+Vector3(-.131,-.34,-.66)*UNIT
	pose.right_foot = origin+Vector3(.131,-.34,-.66)*UNIT
	if seat <= 0 and not _yokes.is_empty():
		var yoke := _yokes[seat+1]
		pose.helm = true
		pose.left = yoke.transform*(Vector3(-.13,.06,.01)*UNIT)
		pose.right = yoke.transform*(Vector3(.13,.06,.01)*UNIT)
		pose.left_axis = yoke.basis.y
		pose.right_axis = yoke.basis.y
		pose.left_palm = yoke.basis.x
		pose.right_palm = -yoke.basis.x
	return pose

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	return Vector3(absf(p.x)-1.1,p.y,p.z+.21).length()

func get_interaction_text(actor = null) -> String:
	if destroyed:
		return Lang.t("Cessna destruida","Cessna destroyed")
	if camo:
		return _camo_hint(actor)
	if reserved_by != 0:
		return Lang.t("Cessna reservada","Cessna reserved")
	if not occupant:
		return Lang.t("[F] Pilotar Cessna 172","[F] Fly Cessna 172")+_service_hint()+_camo_hint(actor)
	return Lang.t("[F] Subir a la Cessna","[F] Board Cessna") if _crew_count()<crew.size() else Lang.t("Cessna completa","Cessna full")

func passenger_prompt() -> String:
	if destroyed:
		return Lang.t("Sin control","Out of control")
	if not fuel:
		return Lang.t("Sin combustible","Out of fuel") if landed else Lang.t("Planeo","Gliding")
	if landed:
		return Lang.t("En tierra","Parked")
	var speed := Vector2(velocity.x,velocity.z).length()
	if on_wheels and speed >= ROTATE:
		return Lang.t("Espacio: despegar","Space: take off")
	return "%d m  ·  %d km/h"%[roundi(global_position.y),roundi(speed*3.6)]

func _append_payload(state: Array) -> void:
	state.append(on_wheels)

func _read_payload(state: Array) -> void:
	on_wheels = state[14] if state.size()>=16 and state[14] is bool else landed

func _restore_payload(_state: Dictionary) -> void:
	on_wheels = landed
	_yaw_rate = 0.0

func _return_to_parking() -> void:
	super()
	on_wheels = landed

func flight_controls() -> Vector4:
	if is_instance_valid(passenger) and passenger._is_chat_open():
		return Vector4.ZERO
	return super()

func simulate(delta: float) -> void:
	if not _authority:
		return
	if destroyed:
		if not landed:
			_fall(delta)
		return
	_impact_wait = maxf(0,_impact_wait-delta)
	var speed := Vector2(velocity.x,velocity.z).length()
	var power := maxf(0,_controls.x) if occupant and fuel>0 else 0.0
	if occupant:
		fuel = maxf(0,fuel-delta*(.016+.078*power+(.0 if on_wheels else .048)))
	rpm = move_toward(rpm,.32+.68*maxf(power,speed/_max_speed) if occupant and fuel>0 else 0.0,delta*.87)
	if not occupant or (landed and power == 0):
		return
	landed = false # No boarding, exits or service while rolling.
	_trees.refresh(world,global_position)
	if power>0:
		speed = minf(_max_speed,speed+POWER*power*delta)
	elif on_wheels:
		speed = move_toward(speed,0,delta*lerpf(1.3,BRAKE,maxf(0,-_controls.x)))
	else:
		var trim := 32.0 if fuel>0 else 24.0
		speed = move_toward(speed,lerpf(trim,16,maxf(0,-_controls.x)),delta*(2.8 if _controls.x<0 else .5))
	if on_wheels and speed >= ROTATE and _controls.w > .05 and fuel>0:
		on_wheels = false
	var steer := clampf(_controls.y-_controls.z*.33,-1,1)
	var rate := minf(speed/5.6,1.04)/(1+speed*speed*.003) if on_wheels else minf(.39,11.5/maxf(speed,1))
	_yaw_rate = move_toward(_yaw_rate,steer*rate,delta*(2.6 if on_wheels else .68))
	var next := global_transform.rotated_local(Vector3.UP,_yaw_rate*delta)
	if absf(_yaw_rate)>.0001 and test_move(next,Vector3.ZERO,null,.001,true):
		_collision_damage(absf(_yaw_rate)*7.9)
		_yaw_rate = 0
	else:
		global_transform = next
	if destroyed:
		return
	var climb := _controls.w*(CLIMB if _controls.w>0 else SINK)
	if fuel<=0 or speed<ROTATE-2:
		climb = minf(climb,-2.6-(maxf(0,ROTATE-2-speed)*.85))
	var vertical := 0.0 if on_wheels else move_toward(velocity.y,climb,delta*6.4)
	var v := -global_basis.z*speed+Vector3.UP*vertical
	var end := _bounded(global_position+v*delta)
	if on_wheels or vertical<=0:
		var floor_point := _ground(end,.6)
		if floor_point.is_finite() and (on_wheels or end.y<=floor_point.y+.021):
			if not on_wheels:
				_collision_damage(maxf(-vertical,(speed-39)*1.8))
			on_wheels = true
			end.y = floor_point.y+.02
			v.y = 0
		elif on_wheels:
			on_wheels = false
	if destroyed:
		return
	if end.y < _water_level(end) or end.y < -.1:
		_damage(MAX_HEALTH,0,"water")
		return
	var contact := move_and_collide(end-global_position,false,.001)
	if contact:
		var impact := maxf(0,-contact.get_normal().dot(v))
		if contact.get_collider() is Trees:
			impact = contact.get_collider().strike_speed(contact,impact)
		_collision_damage(impact,contact.get_collider())
		if destroyed:
			return
		v = Vector3.ZERO
	velocity = v
	if on_wheels and velocity.is_zero_approx() and _land():
		_broadcast(true)

func _process(delta: float) -> void:
	_sync_crew()
	if landed and not occupant and crew_actors.is_empty() and not rpm and not _engine.playing:
		return
	var speed := Vector2(velocity.x,velocity.z).length()
	var pitch := atan2(velocity.y,maxf(speed,8))
	var roll := 0.0 if on_wheels else clampf(_yaw_rate*speed*.052,-.52,.52)
	hull_swell.basis = hull_swell.basis.slerp(Basis.from_euler(Vector3(pitch,0,roll)),1-exp(-delta*5))
	_visual.transform = hull_swell
	_prop.rotate_z(delta*rpm*TAU*38)
	if on_wheels:
		for wheel in _wheels:
			wheel.rotate_x(-speed*delta/.269)
	var steer := _controls.y
	_visual.get_node("PortAileron").rotation.x = .26*steer
	_visual.get_node("StarboardAileron").rotation.x = -.26*steer
	_visual.get_node("Elevator").rotation.x = -.29*_controls.w
	_visual.get_node("Flaps").rotation.x = .24*smoothstep(9,20,speed)*(1-smoothstep(27,35,speed))
	_visual.get_node("Rudder").rotation.y = .35*(_controls.z-steer)
	for yoke in _yokes:
		yoke.rotation.z = steer*.63
		yoke.position.z = (-.87+.066*_controls.w)*UNIT
	for rider in [passenger]+crew_actors.values():
		if is_instance_valid(rider) and not rider.is_dead:
			rider.update_rowing_pose(0.0)
	if is_instance_valid(passenger):
		_update_instruments(delta)
	_navigation_lights.visible = not destroyed and rpm>0
	if rpm>0 and not destroyed:
		_engine.pitch_scale = lerpf(.46,1.08,rpm)
		_engine.volume_db = lerpf(-33,-5,rpm)
		if not _engine.playing:
			_engine.play()
	elif _engine.playing:
		_engine.stop()
		_prop.rotation.z = 0
