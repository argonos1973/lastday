extends RefCounted
## Landings on the original outlet and the navigable western tributary.
const Course = preload("res://scripts/RiverCourse.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const West = preload("res://scripts/WestTerrain.gd")
const LAKE := 1
const BEACH := 2
const MILL := 3
const HALL := 4
const VILLAGE := 5
const CIMA_BANK := 6
const GORGE := 7
const MEANDER := 8
const PORTS := [VILLAGE,HALL,MILL,LAKE,BEACH]
const DOCKS := {MILL:West.MILL_QUAY,HALL:West.HALL_QUAY,VILLAGE:West.PIER}
# Clear gravel beaches on the same bank as the footpath, beyond the pilings.
const OVERFLOW := {MILL:Vector2(12,-7),HALL:Vector2(12,-5),VILLAGE:Vector2(24,-13)}
const CALLS := [VILLAGE,HALL,MEANDER,MILL,GORGE,CIMA_BANK,LAKE,BEACH]
# Surveyed cross sections, not arbitrary time intervals. The skiff pulls
# aside to find a real dry exit on the bank at each intermediate call.
const BANK_X := {MEANDER:-2704.0,GORGE:-1048.0,CIMA_BANK:-352.0}
const ROWING_AVERAGE := 2.7 # m/s allowing for turns and upstream current
const MOORING_SECONDS := 18.0
const BEACH_Z := -292.0
const ACCESS_RADIUS := 75.0
var _channel: Array[Vector3] = []
var _segments: Array = []
var _length := 0.0
var _course: Array[Vector3] = []
var _stations: Dictionary[int,int] = {}
var _metres := PackedFloat32Array()

## From the flooded village to the old lake, in downstream order. Keep clear
## of the drowned roofs and the spillway ribs before joining the survey.
static func western_channel(terrain: West) -> Array[Vector3]:
	var points: Array[Vector3] = [
		Vector3(-4488,49,419), Vector3(-4464,49,426), Vector3(-4432,49,425),
		Vector3(-4404,49,404), Vector3(-4392,49,375), Vector3(-4370,49,303),
		Vector3(-4100,49,190), Vector3(-3860,49,121), Vector3(-3720,49,West.LOCK_Z),
		Vector3(West.UPPER_GATE-10,West.RESERVOIR,West.LOCK_Z),
		Vector3(West.LOWER_GATE+10,West.TAILWATER,West.LOCK_Z),
		Vector3(-3606,10.5,116), Vector3(-3585,10.5,145),
	]
	for i in range(roundi((West.HALL_QUAY.x-West.DAM.x)/West.STEP),terrain.river.size()-1,3):
		var section := terrain.river[i]
		points.append(Vector3(section.x,section.y,section.z))
	var original := Course.segments()
	var pass_reaches := Course.west_pass(original)
	for segment: Dictionary in pass_reaches:
		points.append(segment.a)
	var joined := false
	for segment: Dictionary in original:
		if segment.reach not in ["headwater","inlet"]:
			continue
		if segment.a == pass_reaches.back().b:
			joined = true
		if joined:
			points.append(segment.a)
	points.append(Vector3(Course.INLET[-1].x, Course.LAKE.y, Course.INLET[-1].y))
	points.append(Course.LAKE)
	return points

static func exists_in(world) -> bool:
	if world == null or not world.has_method("get_river_depth_at"):
		return false
	var bend: Vector2 = Course.OUTLET[Course.OUTLET.size() / 2]
	return world.get_river_depth_at(Vector3(bend.x, 0, bend.y)) > 1.0

static func shore(port: int) -> Vector3:
	if port == VILLAGE:
		return West.LANDING
	if port == HALL:
		return West.HALL + Vector3.RIGHT * 17
	if port == MILL:
		return West.MILL
	if port == LAKE:
		return Course.LAKE + Vector3(0, 0, Course.LAKE_SIZE.y * .425 + 4)
	return Vector3(Coast.shore_x(BEACH_Z) - 7.0, Coast.WATER_Y, BEACH_Z)

static func port_near(pos: Vector3, radius: float) -> int:
	for port: int in PORTS:
		var p := shore(port)
		if Vector2(pos.x - p.x, pos.z - p.z).length() <= radius:
			return port
		if DOCKS.has(port) and pos.distance_to(DOCKS[port]) <= radius:
			return port
	return 0

func prepare(terrain: West) -> void:
	if not _course.is_empty():
		return
	_course = western_channel(terrain)
	_stations[LAKE] = _course.size()-1
	_course.append_array(channel().slice(1))
	var offshore: Vector3 = _course.back()+Vector3.RIGHT*24
	_course.append(offshore)
	_course.append(Vector3(offshore.x,offshore.y,BEACH_Z))
	_stations[BEACH] = _course.size()-1
	_stations[VILLAGE] = 0
	_metres.append(0.0)
	for i in range(1,_course.size()):
		_metres.append(_metres[i-1]+_course[i-1].distance_to(_course[i]))
	for port: int in [HALL,MEANDER,MILL,GORGE,CIMA_BANK]:
		var x: float = BANK_X[port] if BANK_X.has(port) else DOCKS[port].x
		var best := INF
		for i in _stations[LAKE]:
			var d := absf(_course[i].x-x)
			if d < best:
				_stations[port] = i
				best = d

static func next_call(port: int, destination: int) -> int:
	var index := CALLS.find(port)
	return CALLS[index+signi(CALLS.find(destination)-index)]

func leg_seconds(a: int, b: int) -> float:
	var length := absf(_metres[_stations[a]]-_metres[_stations[b]])
	for port: int in [a,b]:
		if DOCKS.has(port):
			length += _course[_stations[port]].distance_to(West.berth(DOCKS[port]))
		elif port == LAKE or port == BEACH:
			length += _course[_stations[port]].distance_to(shore(port))
		elif port == MEANDER:
			length += 35.0
	var lock_time := 2.0 * preload("res://scripts/WestLock.gd").STROKE if a == VILLAGE or b == VILLAGE else 0.0
	return length / ROWING_AVERAGE + MOORING_SECONDS + lock_time

func _bank(boat, port: int) -> Dictionary:
	var i := _stations[port]
	var centre := _course[i]
	var across := (_course[i+1]-_course[i-1]).cross(Vector3.UP).normalized()
	var width := Course.PASS_RADIUS
	if centre.x < GameConst.WEST_SEAM:
		width = boat.world.west_terrain.section_at(centre.x).w
	for side: float in [-1.0,1.0]:
		var outward := across * side
		var yaw := atan2(outward.x,outward.z)
		for step in range(ceili((width+10.0)*2),0,-1):
			var berth := centre+outward*(step*.5)
			if not boat.contains_hull_at(berth,yaw):
				continue
			var exit: Dictionary = boat.find_exit_at(berth)
			if exit.is_empty() or boat.world.is_bot_blocked_at(exit.position,.45):
				continue
			if boat.world._is_near_river(exit.position,3.2):
				return {"boat":berth,"shore":exit.position}
	return {}

func _port(boat, port: int) -> Dictionary:
	if BANK_X.has(port):
		return _bank(boat,port)
	if not DOCKS.has(port):
		return landing(boat,port)
	# The other side of each jetty is normally occupied by its public skiff.
	var dock: Vector3 = DOCKS[port]
	var beach: Vector2 = OVERFLOW[port]
	var clearance := Vector3.ZERO if port == VILLAGE else Vector3.RIGHT*.35
	for berth: Vector3 in [West.berth(dock,-1)-clearance, West.berth(dock)+clearance,
			dock+Vector3(beach.x,0,beach.y)]:
		berth.y = West.water_level(berth.x,berth.z)
		if not boat.contains_hull_at(berth,PI):
			continue
		var exit: Dictionary = boat.find_exit_at(berth)
		if not exit.is_empty() and boat.world._is_near_river(exit.position,3.2):
			return {"boat":berth,"shore":exit.position}
	return {}

## Another crew may have arrived during a several-minute leg. Change only
## the last turn, never replan back through the lock from the previous port.
func confirm_berth(boat, trip: Dictionary) -> bool:
	if boat.contains_hull_at(trip.landing.boat,PI):
		return true
	var berth := _port(boat,trip.bound)
	if not berth.is_empty():
		trip.landing = berth
		trip.path[-2] = _alignment(trip.bound,berth.boat)
		trip.path[-1] = berth.boat
	return false

func plan_leg(boat, trip: Dictionary) -> Array:
	prepare(boat.world.west_terrain)
	var a: int = trip.at_port
	var b := next_call(a,trip.river_origin if trip.returning else trip.river_port)
	var berth: Dictionary
	if b == trip.river_origin:
		berth = {"boat":trip.home_boat,"shore":trip.home}
	else:
		berth = _port(boat,b)
	if berth.is_empty():
		return []
	var path: Array = []
	var first := _stations[a]
	var last := _stations[b]
	if DOCKS.has(a) or a == BEACH:
		path.append(_alignment(a,boat.global_position))
	var step := signi(last-first)
	# Replace the nearest channel sample at the two fingers. Keeping it
	# would introduce a tiny U-turn just before the 90-degree docking turn.
	if a == MILL or a == HALL:
		first += step
	if b == MILL or b == HALL:
		last -= step
	for i in range(first,last+step,step):
		path.append(_course[i])
	if DOCKS.has(b) or b == BEACH:
		path.append(_alignment(b,berth.boat))
	path.append(berth.boat)
	trip.bound = b
	trip.landing = berth
	return path

func _alignment(port: int, berth: Vector3) -> Vector3:
	var p := _course[_stations[port]]
	if port == BEACH:
		p.z = berth.z
	else:
		p.x = berth.x
		if port != VILLAGE:
			var dock: Vector3 = DOCKS[port]
			p.x = dock.x + signf(berth.x-dock.x)*maxf(5.5,absf(berth.x-dock.x))
	return p

func channel() -> Array[Vector3]:
	if _channel.is_empty():
		_channel.append(Course.LAKE)
		for s: Dictionary in Course.segments():
			if s.reach == "lake" or s.reach == "outlet":
				_segments.append(s)
			if s.reach == "outlet":
				if _channel.size() == 1:
					_channel.append(s.a)
				_channel.append(s.b)
		var previous := shore(LAKE)
		for point in _channel:
			_length += previous.distance_to(point)
			previous = point
		_length += absf(previous.z - BEACH_Z) + absf(previous.x - shore(BEACH).x)
	return _channel

func crossing_distance() -> float:
	channel()
	return _length

## Map a wet point to its station on the authored outlet. The lake is open
## water; approaching/leaving its centre clears the shallow shoreline.
func station(p: Vector3) -> int:
	var points := channel()
	var wet := false
	for s: Dictionary in _segments:
		if Course.sample(s, Vector2(p.x, p.z)).y > .1:
			wet = true
			break
	if not wet:
		return -1
	var best := 0
	var distance := INF
	for i in points.size():
		var d := points[i].distance_squared_to(p)
		if d < distance:
			best = i
			distance = d
	return best

## Locate a usable arrival berth using the same footprint and dry-exit checks
## as the player. Keep the public moorings free of visiting boats.
static func landing(boat, destination: int) -> Dictionary:
	for offset: float in [0.0, 6.0, -6.0, 12.0, -12.0]:
		var outward := Vector3.BACK if destination == LAKE else Vector3.LEFT
		var shore_pos := shore(destination)
		if destination == LAKE:
			shore_pos.x += offset
		else:
			shore_pos.z += offset
		# Move from dry ground toward deep water until both the hull floats
		# in its docking orientation and the actor can actually disembark.
		for k in range(1, 45):
			var berth := shore_pos - outward * (.5 * k)
			var yaw := atan2(outward.x, outward.z)
			if not boat.contains_hull_at(berth, yaw):
				continue
			var exit: Dictionary = boat.find_exit_at(berth)
			if exit.is_empty():
				continue
			return {"boat":berth, "shore":exit.position, "approach":berth - outward * 14.0}
	return {}
