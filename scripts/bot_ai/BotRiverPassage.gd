extends RefCounted
## Two dry exploration destinations on the connected lake and coastal shore.
const Course = preload("res://scripts/RiverCourse.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const LAKE := 1
const BEACH := 2
const BEACH_Z := -292.0
const ACCESS_RADIUS := 75.0
var _channel: Array[Vector3] = []
var _segments: Array = []
var _length := 0.0

static func exists_in(world) -> bool:
	if world == null or not world.has_method("get_river_depth_at"):
		return false
	var bend: Vector2 = Course.OUTLET[Course.OUTLET.size() / 2]
	return world.get_river_depth_at(Vector3(bend.x, 0, bend.y)) > 1.0

static func shore(port: int) -> Vector3:
	if port == LAKE:
		return Course.LAKE + Vector3(0, 0, Course.LAKE_SIZE.y * .425 + 4)
	return Vector3(Coast.shore_x(BEACH_Z) - 7.0, Coast.WATER_Y, BEACH_Z)

static func port_near(pos: Vector3, radius: float) -> int:
	for port in [LAKE, BEACH]:
		var p := shore(port)
		if Vector2(pos.x - p.x, pos.z - p.z).length() <= radius:
			return port
	return 0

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
