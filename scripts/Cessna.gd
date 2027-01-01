extends "res://scripts/RescueHelicopter.gd"
## The fleet owns authority, seats and recovery. Unlike a rotorcraft, the
## 172 needs airspeed for lift, whether on its wheels or on the step.
const Roads = preload("res://scripts/SouthRoutes.gd")
const Field = preload("res://scripts/Airfield.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const HullContact = preload("res://scripts/BoatCollision.gd")
const West = preload("res://scripts/WestTerrain.gd")
const Lights = preload("res://scripts/MarineLights.gd")
const ID := "cessna_1"
const STAND := Roads.FIELD+Field.FREIGHT
const UNIT := 1.17
const RISE := .70 * UNIT # Extra height of the cabin above the amphibious gear.
const TRACK := HullContact.FLOAT_TRACK
const BOW := -3.24
const MAIN := .14
const GEAR_TRAVEL := .44
const MIN_DEPTH := .60 # Keel, water rudders and clearance over the bed.
const AFLOAT_FLAG := 1 << 2
const GEAR_UP_FLAG := 1 << 3
const ROTATE := 23.0
const CRUISE := 45.0
const POWER := 3.45
const BRAKE := 6.2
const CLIMB := 7.5
const SINK := 5.8
const DOORS := [Vector3(-2.4,0,-.38),Vector3(2.4,0,-.38),Vector3(-2.4,0,1.18),Vector3(2.4,0,1.18)]
var on_wheels := true
var afloat := false
var parked_afloat := false
var _tyres: Array[CollisionShape3D] = []
var gear_down := true:
	set(down):
		if gear_down == down:
			return
		gear_down = down
		for tyre in _tyres:
			tyre.position.y += -GEAR_TRAVEL if down else GEAR_TRAVEL
var _prop: Node3D
var _blades: MeshInstance3D
var _shutter: MeshInstance3D
var _yokes: Array[Node3D] = []
var _gear: RefCounted
var _navigation_lights: Node3D
var _throttle := 0.0
var _deflection := Vector3.ZERO

func _init() -> void:
	vehicle_kind = "cessna"
	_model_path = "res://assets/models/props/cessna_172.glb"
	_model_unit = UNIT
	_engine_path = "res://assets/audio/cessna_engine.wav"
	_rotor_radius = 0
	_max_speed = 57
	fuel_capacity = 159
	reserve_capacity = 18
	_pilot_seat = Vector3(-.319,1.927,-.245)
	_passenger_seats = [Vector3(.315,1.927,-.245),Vector3(-.26,1.904,.838),Vector3(.26,1.904,.838)]
	view_seats = [Vector3(-.305,2.723,-.365),Vector3(.307,2.723,-.39),
		Vector3(-.33,2.672,.62),Vector3(.33,2.672,.62),Vector3(0,2.69,.54)]
	view_angles = [Vector3(0,-12,80),Vector3(-12,-13,80),Vector3(78,-19,78),
		Vector3(-78,-19,78),Vector3(0,-10,73)]
	_exit_spots = DOORS
	_landing_points = [Vector3(-TRACK,0,BOW)/UNIT,Vector3(TRACK,0,BOW)/UNIT,
		Vector3(-TRACK,0,MAIN)/UNIT,Vector3(TRACK,0,MAIN)/UNIT]

func hull_center() -> Vector3:
	return to_global(HULL_CENTER*UNIT+Vector3.UP*RISE)

static func waterline(speed: float) -> float:
	# The chines rise onto the step as the floats start planing.
	return lerpf(.56,.37,smoothstep(6,19,speed))

func _build_hull() -> void:
	_box(Vector3(0,2.18,.18),Vector3(1.23,1.48,3.4))
	_box(Vector3(0,2.21,-2.33),Vector3(1.04,.94,1.77))
	_box(Vector3(0,2.18,3.57),Vector3(.54,.65,3.63))
	_box(Vector3(0,2.96,-.16),Vector3(13.49,.19,1.88))
	_box(Vector3(0,2.07,5.33),Vector3(4.19,.13,1.15))
	_box(Vector3(0,2.83,5.49),Vector3(.18,1.85,1.62))
	for x: float in [-TRACK,TRACK]:
		_box(Vector3(x,.77,-3.73)/UNIT,Vector3(.58,.56,.94)/UNIT)
		_box(Vector3(x,.66,-1.44)/UNIT,Vector3(.89,.74,3.65)/UNIT)
		_box(Vector3(x,.73,1.55)/UNIT,Vector3(.65,.52,2.37)/UNIT)
	for point: Vector3 in _landing_points:
		var radius := .202 if point.z < 0 else .269
		var tyre := _disc(point+Vector3.UP*(radius+.03),radius,.19)
		tyre.rotation.z = PI*.5
		_tyres.append(tyre)
	var disc := _disc(Vector3(0,2.464,-3.35)*UNIT,1.42*UNIT,.1)
	disc.rotation.x = PI*.5
	_prepare_clearance()

func _setup_model() -> void:
	_visual.name = "Cessna172"
	_prop = _visual.get_node("Propeller")
	_blades = _prop.get_node("Blades")
	_shutter = _prop.get_node("Shutter")
	_shutter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_shutter.hide()
	_yokes.assign([_visual.get_node("PilotYoke"),_visual.get_node("RightYoke")])
	_gear = load("res://scripts/CessnaGear.gd").new(self)
	_engine.name = "Piston"
	_engine.position = Vector3(0,2.3,-2.7)*UNIT
	_damage_fx.vent = _engine.position
	_navigation_lights = Node3D.new()
	_visual.add_child(_navigation_lights)
	_navigation_lights.add_child(Lights.halo(Vector3(-8,2.944+RISE,-.36),Lights.PORT,.092))
	_navigation_lights.add_child(Lights.halo(Vector3(8,2.944+RISE,-.36),Lights.STARBOARD,.092))
	_navigation_lights.add_child(Lights.halo(Vector3(0,3.64+RISE,7.36),Color.WHITE,.076))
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
		# The leather sleeves are already in metres. Use the flight finger
		# solver on both upright grips, not the relaxed rowing pose.
		pose.cyclic = true
		pose.left = yoke.transform*Vector3(-.155,.025,.016)
		pose.right = yoke.transform*Vector3(.155,.025,.016)
		pose.left_axis = yoke.basis.y
		pose.right_axis = yoke.basis.y
		pose.left_palm = yoke.basis.x
		pose.right_palm = -yoke.basis.x
	return pose

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	return Vector3(absf(p.x)-TRACK,p.y,p.z-clampf(p.z,DOORS[0].z,DOORS[2].z)).length()

func can_cover() -> bool:
	return not afloat and super()

func _depth(p: Vector3) -> float:
	if Sea.BOUNDS.has_point(Vector2(p.x,p.z)):
		return world.get_sea_walk_depth_at(p)
	return world.get_river_depth_at(p)

func _floats_clear(p: Vector3, facing: Basis, level: float) -> bool:
	if not is_finite(level) or _depth(p)<MIN_DEPTH:
		return false
	# Buoys have no physics bodies on the server. A circle is a capsule
	# whose half-length equals its radius.
	var xz := Vector2(p.x,p.z)
	if Sea.BOUNDS.has_point(xz):
		for marker: Vector2 in Coast.Supplies.BUOYS:
			if xz.distance_squared_to(marker)<36.0 and not HullContact.float_contact(Transform3D(facing,p),
					Vector3(marker.x,level,marker.y),0,HullContact.BUOY_RADIUS,HullContact.BUOY_RADIUS).is_empty():
				return false
	# Do not let one float run up a bank, a jetty or a lock gate while
	# the centre of the fuselage is still above navigable water.
	for x: float in [-TRACK,TRACK]:
		for z: float in [BOW,MAIN,2.16]:
			var point := p+facing*Vector3(x,0,z)
			if _depth(point)<MIN_DEPTH or Coast.pier_hull_blocked(point) \
					or absf(world.get_river_surface_y_at(point)-level)>.16:
				return false
			if West.contains(point) and world.west_terrain!=null \
					and (West.in_lock(point) or world.west_terrain.hull_blocked(point)):
				return false
	return true

func _exit_support(p: Vector3, reach: float) -> Vector3:
	if not afloat:
		return super(p,reach)
	var depth := _depth(p)
	if depth<=.02:
		return _ground(p,1.35)
	p.y = world.get_river_surface_y_at(p)-minf(PlayerController.SWIM_SUBMERGED,maxf(0,depth-.06))
	return p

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
		return Lang.t("Sin combustible","Out of fuel") if on_wheels or afloat else Lang.t("Planeo","Gliding")
	if landed:
		return Lang.t("A flote","Afloat") if afloat else Lang.t("En tierra","Parked")
	var speed := Vector2(velocity.x,velocity.z).length()
	if (on_wheels or afloat) and speed >= ROTATE:
		return Lang.t("Espacio: despegar","Space: take off")
	if afloat:
		return Lang.t("Agua  ·  %d km/h","Water  ·  %d km/h")%roundi(speed*3.6)
	return "%d m  ·  %d km/h"%[roundi(global_position.y),roundi(speed*3.6)]

func _append_payload(state: Array) -> void:
	state.append(on_wheels)

func _read_payload(state: Array) -> void:
	on_wheels = state[14] if state.size()>=16 and state[14] is bool else landed
	if state.size()<16:
		afloat = false
		gear_down = true

# Keep the rolling bit at 14 and the tank vector at 15, even for late joins.
func _vehicle_flags() -> int:
	return super() | (AFLOAT_FLAG if afloat else 0) | (0 if gear_down else GEAR_UP_FLAG)

func _read_vehicle_flags(flags: int, occupied: bool) -> void:
	super(flags,occupied)
	afloat = (flags & AFLOAT_FLAG)!=0
	gear_down = (flags & GEAR_UP_FLAG)==0

func save_state() -> Dictionary:
	var data := super()
	if parked_afloat and not destroyed:
		data["afloat"] = true
	return data

func _valid_saved_height(p: Vector3, yaw: float, state: Dictionary) -> bool:
	# The axle datum is below zero at sea. Never relax the dry-pad guard
	# for a live aeroplane without checking both keels against the map.
	if float(state.get("health",MAX_HEALTH))<=0:
		return p.y>=-.1 or (p.y>=-waterline(0) and is_finite(_water_level(p)))
	if state.get("afloat",false)!=true:
		return super(p,yaw,state)
	var level := _water_level(p)
	return state.get("camo",false)!=true and absf(p.y+waterline(0)-level)<.03 \
		and _floats_clear(p,Basis(Vector3.UP,yaw),level)

func _park(outside: Vector3) -> void:
	parked_afloat = afloat
	super(outside)

func _reset_controls() -> void:
	afloat = parked_afloat
	on_wheels = not afloat and landed
	gear_down = on_wheels
	_yaw_rate = 0.0
	_throttle = 0.0
	_deflection = Vector3.ZERO

func _restore_payload(state: Dictionary) -> void:
	parked_afloat = not destroyed and state.get("afloat",false)==true
	_reset_controls()

func _return_to_parking() -> void:
	if landed and afloat and not destroyed and _keep_disconnected_rider(occupant):
		# The offline body may remain here for many authority ticks.
		_controls = Vector4.ZERO
		_throttle = 0
		return
	super()

func _park_disconnected_pilot() -> void:
	landed = true
	_reset_controls()
	if not afloat or not _keep_disconnected_rider(occupant):
		super()
		return
	# Losing the link after taking off from water must not eject the pilot
	# at the swimmer's return point. Keep both seats on the recovered hull.
	_controls = Vector4.ZERO
	velocity = Vector3.ZERO
	_trees.clear()
	_broadcast(true)

func flight_controls() -> Vector4:
	if is_instance_valid(passenger) and passenger._is_chat_open():
		return Vector4.ZERO
	var axes := super()
	# Keep full stick travel, with finer corrections near the centre.
	axes.y *= .55+.45*absf(axes.y)
	axes.w *= .55+.45*absf(axes.w)
	return axes

static func _response(current: float, target: float, press: float, release: float, delta: float) -> float:
	# Stop the old turn before building up the opposite one. A short tap
	# should not add another whole tap's worth of travel after key-up.
	if current*target<0:
		var remaining := delta-absf(current)/release
		if remaining>0:
			return move_toward(0,target,press*remaining)
	return move_toward(current,target,delta*(release if absf(target)<absf(current) or current*target<0 else press))

func simulate(delta: float) -> void:
	if not _authority:
		return
	if destroyed:
		if not landed:
			_fall(delta)
		return
	_impact_wait = maxf(0,_impact_wait-delta)
	var speed := Vector2(velocity.x,velocity.z).length()
	if (on_wheels or afloat) and velocity.dot(global_basis.z)>0:
		speed = 0.0 # A manual push is not forward airspeed.
	var piloting := occupant!=0 and not (landed and afloat and _networked and not _alive(occupant))
	var demand := maxf(0,_controls.x) if piloting and fuel>0 else 0.0
	_throttle = minf(demand,_throttle+delta*1.8)
	var power := _throttle
	var steer := clampf(_controls.y-_controls.z*.33,-1,1)
	# From rest only: push the wheels back by hand or fend off a quay.
	# S on its own never reverses. On water the paddles can pivot in place.
	var handling := speed==0 and absf(steer)>.12 and ((afloat and _controls.x<=0) \
		or (on_wheels and _controls.x<-.12))
	if piloting:
		fuel = maxf(0,fuel-delta*(.016+.078*power+(.0 if on_wheels or afloat else .048)))
	rpm = move_toward(rpm,.32+.68*maxf(power,speed/_max_speed) if piloting and fuel>0 else 0.0,delta*.87)
	if not piloting or (landed and power == 0 and not handling):
		return
	landed = false # No boarding, exits or service while rolling.
	_trees.refresh(world,global_position)
	if handling:
		speed = .80*_controls.x
	elif afloat:
		if power>0:
			var drag := speed*(.056+.0011*speed)
			speed = maxf(0,speed+(POWER*power-drag)*delta)
		else:
			speed = move_toward(speed,0,delta*(.9+speed*.075+3.5*maxf(0,-_controls.x)))
	elif power>0:
		speed = minf(_max_speed,speed+POWER*power*delta)
	elif on_wheels:
		speed = move_toward(speed,0,delta*lerpf(1.3,BRAKE,maxf(0,-_controls.x)))
	else:
		var trim := 32.0 if fuel>0 else 24.0
		speed = move_toward(speed,lerpf(trim,16,maxf(0,-_controls.x)),delta*(2.8 if _controls.x<0 else .5))
	if (on_wheels or afloat) and speed>=ROTATE and _controls.w>.05 and fuel>0:
		on_wheels = false
		afloat = false
		gear_down = false
	var rate := minf(speed/5.6,1.04)/(1+speed*speed*.006) if on_wheels else minf(.31,9.0/maxf(speed,1))
	if handling:
		# Back clear before swinging the 16 m wing over the obstruction.
		rate = .32 if speed==0 else (.10 if afloat else -.09)
	elif afloat:
		rate = (.52*minf(speed/3,1)+.23*power)/(1+speed*speed*.009)
	_yaw_rate = _response(_yaw_rate,steer*rate,.94 if on_wheels else .31,2.8 if on_wheels else .85,delta)
	var next := global_transform.rotated_local(Vector3.UP,_yaw_rate*delta)
	if absf(_yaw_rate)>.0001 and ((not _clear_flight(next,Vector3.ZERO) and test_move(next,Vector3.ZERO,null,.001,true)) \
			or (afloat and not _floats_clear(next.origin,next.basis,_water_level(next.origin)))):
		_collision_damage(absf(_yaw_rate)*7.9)
		_yaw_rate = 0
	else:
		global_transform = next
	if destroyed:
		return
	var climb := _controls.w*(CLIMB if _controls.w>0 else SINK)
	if fuel<=0 or speed<ROTATE-2:
		climb = minf(climb,-2.6-(maxf(0,ROTATE-2-speed)*.85))
	var vertical := 0.0 if on_wheels or afloat else _response(velocity.y,climb,3.8,6.8,delta)
	var v := -global_basis.z*speed+Vector3.UP*vertical
	var end := _bounded(global_position+v*delta)
	var touchdown := false
	if afloat:
		var level := _water_level(end)
		if absf(level-global_position.y)>.85 or not _floats_clear(end,global_basis,level):
			_collision_damage(speed)
			if destroyed:
				return
			end = global_position
			level = _water_level(end)
			speed = 0.0
			v = Vector3.ZERO
		end.y = level-waterline(speed)
	elif vertical<=0:
		# Probe down, not up through hangar roofs. Extend automatically on
		# a dry final; a submerged bottom is never a runway.
		var floor_point := _ground(end,.6) if on_wheels else _ground(end-Vector3.UP*4,4.4)
		gear_down = floor_point.is_finite()
		if floor_point.is_finite() and (on_wheels or end.y<=floor_point.y+.021):
			if not on_wheels:
				_collision_damage(maxf(-vertical,(speed-39)*1.8))
			on_wheels = true
			end.y = floor_point.y+.02
			v.y = 0
		elif not gear_down:
			on_wheels = false
			var level := _water_level(end)
			if end.y<=level-waterline(speed):
				if not _floats_clear(end,global_basis,level):
					_damage(MAX_HEALTH,0,"shallow water")
					return
				end.y = level-waterline(speed)
				touchdown = true
			elif end.y<-.1 and not is_finite(level):
				_damage(MAX_HEALTH,0,"below terrain")
				return
	else:
		gear_down = false
	if destroyed:
		return
	var contact := _move_in_flight(end-global_position)
	if contact:
		var impact := maxf(0,-contact.get_normal().dot(v))
		if contact.get_collider() is Trees:
			impact = contact.get_collider().strike_speed(contact,impact)
		_collision_damage(impact,contact.get_collider())
		if destroyed:
			return
		v = Vector3.ZERO
	elif touchdown:
		# A flat approach at 24-30 m/s is safe. Diving or hitting the
		# water at cruise speed still loads (and can destroy) the hull.
		_collision_damage(maxf((-vertical-2.4)*4.5,(speed-32)*1.8))
		if destroyed:
			return
		afloat = true
		v.y = 0
	velocity = v
	if touchdown and afloat:
		_broadcast(true)
	if not velocity.is_zero_approx() or handling:
		return
	if on_wheels and _land():
		_broadcast(true)
	elif afloat and absf(global_position.y+waterline(0)-_water_level(global_position))<.01:
		var outside := _exit_point()
		if outside.is_finite():
			_park(outside)
			_broadcast(true)

func _process(delta: float) -> void:
	_sync_crew()
	if landed and not afloat and not occupant and crew_actors.is_empty() and not rpm and not _engine.playing:
		return
	var speed := Vector2(velocity.x,velocity.z).length()
	var pitch := atan2(velocity.y,maxf(speed,8))
	var roll := 0.0 if on_wheels else clampf(_yaw_rate*speed*.045,-.4,.4)
	var pose := Transform3D(Basis.from_euler(Vector3(pitch,0,roll)),Vector3.ZERO)
	if afloat:
		pose = _gear.swell(self,Sea.seconds())
		pose.basis *= Basis(Vector3.RIGHT,.036*smoothstep(2,12,speed))
	hull_swell = hull_swell.interpolate_with(pose,1-exp(-delta*5))
	_visual.transform = hull_swell
	# Below half a blade pitch per frame even at low cloud frame rates.
	_prop.rotate_z(minf(delta*rpm*TAU*38,PI*.38))
	_blades.visible = rpm<.28
	_shutter.visible = not _blades.visible
	var command := Vector3(_controls.y,_controls.z,_controls.w)
	_deflection = _deflection.lerp(command,1-exp(-delta*7.0))
	var steer := _deflection.x
	_visual.get_node("PortAileron").rotation.x = .26*steer
	_visual.get_node("StarboardAileron").rotation.x = -.26*steer
	_visual.get_node("Elevator").rotation.x = -.29*_deflection.z
	_visual.get_node("Flaps").rotation.x = .24*smoothstep(9,20,speed)*(1-smoothstep(27,35,speed))
	var rudder := clampf(_deflection.y-steer,-1,1)
	_visual.get_node("Rudder").rotation.y = .35*rudder
	_gear.advance(self,speed,rudder,delta)
	for yoke in _yokes:
		yoke.rotation.z = steer*.63
		yoke.position.z = (-.87+.066*_deflection.z)*UNIT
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
