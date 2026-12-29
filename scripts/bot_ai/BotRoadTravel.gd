extends RefCounted
## Ground transport shares the pilot/visit/save contract with flights.
## Only the centreline and steering are road-specific. No footpath through a
## building, mine gallery or jetty is a valid shortcut for four wheels.
const Pass = preload("res://scripts/NorthPass.gd")
const Base = Pass.Airbase
const South = preload("res://scripts/SouthRoutes.gd")
const Valley = preload("res://scripts/SouthValley.gd")
const City = preload("res://scripts/CityStreetscape.gd")
const West = preload("res://scripts/WestTerrain.gd")
const Transmission = preload("res://scripts/RoadTransmission.gd")
const BOARD_RANGE := 115.0
const MIN_TRIP := 155.0
const MAX_SECONDS := 230.0
const FUEL_PER_SECOND := .062
const CRUISE := 9.5
const BRAKE := Vector4(0,0,0,1)
const TURN_ARCS := 5
const TURN_SPEED := 2.4
var _roads := AStar2D.new()
var _stops := {}
var _bay_exits := {}

static func _flat(p: Vector3) -> Vector2:
	return Vector2(p.x,p.z)

func _district(world, lines: Array) -> void:
	var center := _flat(City.ORIGIN)
	for x: float in City.NS_LANES:
		var junctions := City.EW_LANES.duplicate()
		for bay in City.PARKING:
			var spot := _flat(bay[1])
			if absf(spot.x-x) > 11:
				continue
			_bay_exits[center+spot] = center+Vector2(x,spot.y)
			lines.append([center+spot,_bay_exits[center+spot]])
			if spot.y not in junctions:
				junctions.append(spot.y)
		junctions.sort()
		lines.append(junctions.map(func(z): return center + Vector2(x,z)))
	for z: float in City.EW_LANES:
		lines.append(City.NS_LANES.map(func(x): return center + Vector2(x,z)))
	# Use the actual curved road and both ends of the loop. The farm junction
	# in the loop is also the first point of South.FARMS.
	var ring := Array(Valley.paths()[0])
	ring.push_front(Vector2(ring.front().x,center.y+City.EW_LANES.back()))
	ring.append(Vector2(ring.back().x,center.y+City.EW_LANES.back()))
	lines.append(ring)
	var segments = world.get("_road_segments")
	if segments is Array and not segments.is_empty():
		var road := []
		for segment in segments:
			road.append(_flat(segment.center))
		road.append(Vector2(center.x,center.y+City.EW_LANES.front()))
		lines.append(road)

func _build(world) -> void:
	var lines := [Pass.spine()]
	# Centre each gate before going through it. The maintenance paths for
	# pedestrians run under stationary rotors and are deliberately excluded.
	var cross := Base.ORIGIN.z+Base.CROSSING
	var east := _flat(Base.EAST)
	var west := _flat(Base.WEST)
	var lane := [west,Vector2(west.x,cross),Vector2(east.x,cross)]
	lines.append([east,lane.back()])
	for i in Base.PARKING.size():
		var bay := _flat(Base.parking(i))
		lane.append(Vector2(bay.x,cross))
		_bay_exits[bay] = lane.back()
		lines.append([bay,lane.back()])
	lines.append(lane)
	_district(world,lines)
	lines.append_array(South.guide().paths)
	if world.get("west_terrain") != null:
		var road := []
		for x in range(int(West.ROAD_END),int(GameConst.WEST_SEAM),16):
			road.append(_flat(world.west_terrain.road_at(x)))
		lines.append(road)
	var ids := {}
	for line: Array in lines:
		var previous := -1
		for i in range(1,line.size()):
			var a: Vector2 = line[i-1]
			var b: Vector2 = line[i]
			var steps := maxi(1,floori(a.distance_to(b)/14))
			for j in range(0 if i==1 else 1,steps+1):
				var p := b if j==steps else a.lerp(b,float(j)/steps)
				if not ids.has(p):
					ids[p] = ids.size()
					_roads.add_point(ids[p],p)
				var id: int = ids[p]
				if previous >= 0 and previous != id:
					_roads.connect_points(previous,id)
				previous = id

func _stop(point: Vector2) -> int:
	# Only the graph is fixed. Never cache the car, its fuel or a survival check.
	if not _stops.has(point):
		if _stops.size() >= 1024:
			_stops.clear()
		_stops[point] = _roads.get_closest_point(point)
	return _stops[point]

func plan(truck, start: Vector3, goal: Vector3, report: Dictionary = {}) -> Dictionary:
	var at := _flat(truck.global_position)
	# Aim for the original bay, not the previous braking point. Otherwise the
	# parked car drifts towards the nearest wall on each successive trip.
	var bay := _flat(truck.parking_bay)
	if at.distance_squared_to(bay) < 9.0:
		at = bay
	var end := _flat(goal)
	var walk := start.distance_to(truck.global_position)
	var direct := at.distance_to(end)
	if walk > BOARD_RANGE or direct < MIN_TRIP or direct > MAX_SECONDS * CRUISE:
		return {}
	if _roads.get_point_count() == 0:
		_build(truck.world)
	var from := _stop(at)
	var to := _stop(end)
	# A bay is a valid origin, not a drop-off. Another car can be parked there.
	var spot := _roads.get_point_position(to)
	if _bay_exits.has(spot):
		to = _stop(_bay_exits[spot])
	var approach := at.distance_to(_roads.get_point_position(from))
	if approach > 18 or end.distance_to(_roads.get_point_position(to)) > 72:
		return {}
	var path := _roads.get_point_path(from,to)
	if path.size() < 3:
		return {}
	if approach > 8:
		# Leave the bay before turning along the road, not across a tree row.
		path.insert(0,at)
	elif approach > 3.0 or not _bay_exits.has(path[0]):
		path[0] = at
	# Stop a turning radius past the mine junction. That leaves the tail
	# room to swing into the clear access lane, not into the trees beside it.
	var portal := path[-1] == _flat(Pass.MOUTH)+Vector2(0,32)
	if portal:
		path[-1] += (path[-1]-path[-2]).normalized()*(truck._wheelbase/truck.STEER_LIMIT+1.0)
	var distance := 0.0
	for i in range(1,path.size()):
		distance += path[i-1].distance_to(path[i])
	walk += end.distance_to(path[-1])
	var time := 6.0 + walk/3.5 + distance/CRUISE
	var on_foot := start.distance_to(goal)
	if Base.inside(start.x,start.z) and not Base.inside(goal.x,goal.z):
		# A pedestrian also needs a gate; comparing with a straight line
		# through the perimeter makes the nearest mine look like a short walk.
		on_foot = minf(start.distance_to(Base.EAST)+Base.EAST.distance_to(goal),
			start.distance_to(Base.WEST)+Base.WEST.distance_to(goal))
	# Budget a low-gear return, including time spent manoeuvring on the apron.
	var cost: float = time + distance/truck.REVERSE + walk/3.5 + 12.0
	var saving := on_foot/4.0 - time
	if not report.is_empty():
		report.merge({"road_m":roundi(distance),"walk_m":roundi(walk),"drive_s":roundi(time),
			"foot_s":roundi(on_foot/4.0),"fuel_needed":snappedf(cost*FUEL_PER_SECOND,.1)})
	if saving <= 0.0 or time > MAX_SECONDS:
		if not report.is_empty():
			report.reason = "walk_faster" if saving <= 0.0 else "too_long"
		return {}
	if truck.fuel < cost*FUEL_PER_SECOND and not truck.at_depot():
		if not report.is_empty():
			report.reason = "fuel"
		return {}
	return {"road":path,"cost":cost,"time":time,"saving":saving,"portal":portal}

static func begin(truck, trip: Dictionary) -> bool:
	var path: PackedVector2Array = trip.road
	var step := -1 if trip.returning else 1
	var index := path.size()-2 if trip.returning else 1
	if _flat(truck.global_position).distance_to(path[index-step]) > 9.0:
		return false
	var heading := _flat(-truck.global_basis.z)
	var course := (path[index]-path[index-step]).normalized()
	trip.erase("turn_from")
	trip.reverse = heading.dot(course) < 0
	# The mine and the garage have their own reversing manoeuvres.
	if trip.reverse and trip.returning and trip.get("portal",false):
		trip.shunt = course
	elif trip.reverse and not Base.inside(truck.global_position.x,truck.global_position.z):
		_start_turn(truck,trip)
	trip.next = index
	trip.stage = "drive"
	trip.stage_age = 0.0
	trip.stopped = 0.0
	return true

# Alternating equal arcs reverse the heading at the same point. Check both
# sides first; the actual turn still uses the gearbox, brakes and wheel contacts.
static func _start_turn(truck, trip: Dictionary) -> void:
	truck._trees.refresh(truck.world,truck.global_position)
	# At a dead end the clear half of the road is often behind us.
	for first in [1.0,-1.0]:
		for side in [1.0,-1.0]:
			if _turn_clear(truck,side,first):
				trip.erase("turn_from")
				trip.turn = {"yaw":truck.rotation.y,"side":side,"gear":first,"arc":1}
				return
	# A return can leave the nose against a wall or between the bay trees.
	# Reverse out, then check for turning space again on the carriageway.
	trip.turn_from = _flat(truck.global_position)

static func _turn_clear(truck, side: float, first: float) -> bool:
	var pose: Transform3D = truck.global_transform
	var step := PI / (TURN_ARCS * 6)
	var chord: float = first * 2.0 * truck._wheelbase / truck.STEER_LIMIT * sin(step*.5)
	var rot := Basis(Vector3.UP,side*step)
	for arc in TURN_ARCS:
		for i in 6:
			var old := pose.basis.z
			pose.basis = rot * pose.basis
			pose.origin -= (old+pose.basis.z).normalized() * chord
			pose = truck._support(pose,true)
			if pose == Transform3D() or truck.road_blocked(pose,Vector3.ZERO) or truck._pedestrian_blocked(pose):
				return false
		chord = -chord
	return true

static func _turn(truck, trip: Dictionary, speed: float, delta: float) -> void:
	var turn: Dictionary = trip.turn
	var yaw: float = turn.yaw + turn.side * turn.arc * PI / TURN_ARCS
	var gap: float = turn.side * angle_difference(truck.rotation.y,yaw) * truck._wheelbase / truck.STEER_LIMIT
	var gear: float = turn.gear
	var lock: float = turn.side * gear
	var brake := gap <= .04 + speed*speed/(2.0*Transmission.BRAKE) + speed*delta*.5
	if truck.landed:
		if brake:
			turn.arc += 1
			turn.gear = -gear
			if turn.arc > TURN_ARCS:
				trip.erase("turn")
				trip.reverse = false
		elif absf(truck._turn-lock*truck.STEER_LIMIT) > .01:
			brake = true
	var limit: float = truck.gearbox.top_speed if gear > 0 else truck.REVERSE
	var pedal := clampf(TURN_SPEED-speed,TURN_SPEED/limit,1.0)
	truck.accept_input(truck.occupant,Vector4(gear*pedal,lock,0,float(brake)))

static func drive(truck, trip: Dictionary, delta: float) -> void:
	var path: PackedVector2Array = trip.road
	var step := -1 if trip.returning else 1
	var end := 0 if trip.returning else path.size()-1
	var at := _flat(truck.global_position)
	var i := int(trip.next)
	var speed: float = truck.velocity.length()
	if trip.has("turn"):
		_turn(truck,trip,speed,delta)
		trip.stopped = float(trip.stopped)+delta if speed < .3 else 0.0
		return
	if trip.has("turn_from") and at.distance_to(path[end]) > 2.0*truck._wheelbase:
		# If the whole apron is blocked, use the normal obstruction timeout.
		# Never follow the entire highway backwards looking for an opening.
		if at.distance_to(path[-1 if trip.returning else 0]) > 3.0*truck._wheelbase:
			truck.accept_input(truck.occupant,BRAKE)
			trip.stopped = float(trip.stopped)+delta if truck.landed else 0.0
			return
		if not truck._wading and at.distance_to(trip.turn_from) >= truck._wheelbase:
			truck.accept_input(truck.occupant,BRAKE)
			if truck.landed:
				_start_turn(truck,trip)
			return
	if trip.has("shunt"):
		var facing := _flat(-truck.global_basis.z)
		var direction: Vector2 = trip.shunt
		var limit := -.08 if trip.returning else .995
		if facing.dot(direction) < limit:
			truck.accept_input(truck.occupant,Vector4(-.55,-signf(direction.x),0,0))
		elif not truck.landed:
			truck.accept_input(truck.occupant,BRAKE)
		else:
			trip.erase("shunt")
			trip.reverse = false
		trip.stopped = float(trip.stopped)+delta if speed < .3 else 0.0
		return
	while i != end:
		# Tangent of the turning circle. A fixed lookahead starts too late
		# at Lince's acute east junction and sends the bonnet into the pines.
		var angle := absf((path[i]-path[i-step]).angle_to(path[i+step]-path[i]))
		var lead: float = truck._wheelbase/truck.STEER_LIMIT*tan(angle*.5)+speed*.15
		# The first avenue has a tree row just beyond the junction. Start
		# steering earlier here, not at the tighter corners with signals.
		if angle > 1.4 and path[i].y == City.ORIGIN.z+City.EW_LANES[0]:
			lead += speed*.15
		if at.distance_to(path[i]) > clampf(lead,5,16):
			break
		# A returned truck faces the garage. Reverse up its own bay and
		# straighten on the cross lane before driving out through the gate.
		if trip.reverse and not trip.returning and angle > 1.5 and Base.inside(at.x,at.y):
			trip.shunt = (path[i+step]-path[i]).normalized()
			trip.next = i+step
			return
		i += step
	trip.next = i
	var distance := at.distance_to(path[i])
	var stopping := speed*speed/(2.0*Transmission.BRAKE) + speed*delta
	if i == end and distance <= maxf(1.25,.6 + stopping):
		truck.accept_input(truck.occupant,BRAKE)
		if truck.landed:
			trip.site = truck.global_position
			trip.stage = "park"
			trip.stage_age = 0.0
		return
	var dir := -1.0 if trip.reverse else 1.0
	var target: Vector3 = truck.to_local(Vector3(path[i].x,truck.global_position.y,path[i].y))
	var steer := clampf(atan2(-target.x,-target.z*dir)*2.8,-1,1)
	var limit: float = truck.REVERSE if trip.reverse else truck.gearbox.top_speed
	var cruise := minf(CRUISE,limit)*(1.0-.37*absf(steer))
	if i == end:
		cruise = minf(cruise,maxf(1.4,distance*1.2))
	# The braking probe looks straight ahead. Keep steering while slowing:
	# centring the wheels here sends the nose outside an acute bend at Lince.
	if truck.road_blocked(truck.global_transform,-truck.global_basis.z*dir*(1.2+stopping),false):
		truck.accept_input(truck.occupant,Vector4(0,steer,0,1))
	else:
		truck.accept_input(truck.occupant,Vector4(dir*cruise/limit,steer,0,0))
	trip.stopped = float(trip.stopped)+delta if speed < .3 else 0.0
