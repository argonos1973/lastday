extends RefCounted
## Route authority for the first northern valley. The mainland grid ends at
## Z=-500 and Valdebruma follows its road; this small guide follows the
## surveyed foot route instead of allocating another world-sized grid.

const North = preload("res://scripts/NorthTerrain.gd")
const ENTRY := Vector3(-127,0,-493)   # last overlap inside the mainland nav grid
const EXIT := Vector3(-127,0,-465)    # far enough south to hand back without oscillation
const MAX_LATERAL := 55.0

var _world: Node
var _terrain: North

func _init(world: Node) -> void:
	_world = world
	_terrain = world.north_terrain

static func in_corridor(p: Vector3) -> bool:
	return North.in_passage(p)

static func in_network(p: Vector3) -> bool:
	return in_corridor(p) or p.distance_to(ENTRY) < 7.0 or p.distance_to(EXIT) < 7.0

func _ground(p: Vector3) -> float:
	return _world._get_ground_height(p) if _world != null else p.y

func _route_point(distance: float) -> Vector3:
	var xz := North.sample_route(distance)
	var p := Vector3(xz.x,0,xz.y)
	p.y = _ground(p)
	return p

## Both endpoints must belong to the surveyed corridor. Off-trail starts and
## goals are joined through their nearest point; the valley itself supplies
## the long, collision-free middle leg.
func find_path(start: Vector3, goal: Vector3) -> Array:
	if not in_network(start) or not in_network(goal):
		return []
	if start.distance_squared_to(goal) < 42.0*42.0:
		return [goal]
	var a := North.route_info(start.x,start.z)
	var b := North.route_info(goal.x,goal.z)
	if a.x > MAX_LATERAL or b.x > MAX_LATERAL:
		return []
	var da := a.y
	var db := b.y
	var path := []
	var direction := signf(db-da)
	if direction == 0.0:
		direction = 1.0
	# The movement controller replans every 1.8 s (about 7 m at walking
	# speed). Dense six-metre points prevent the oldest point from falling
	# behind the bot, and an off-centre start rejoins slightly ahead in the
	# direction of travel instead of turning back to its exact projection.
	const STEP := 6.0
	const JOIN_AHEAD := 4.0
	var distance := da
	if a.x > 2.2:
		distance = clampf(da+direction*minf(JOIN_AHEAD,absf(db-da)*.5),0.0,North.route_length())
		path.append(_route_point(distance))
	while absf(db-distance) > STEP+1.0:
		distance += direction*STEP
		if (direction > 0.0 and distance >= db) or (direction < 0.0 and distance <= db):
			break
		path.append(_route_point(distance))
	if b.x > 2.2 or path.is_empty():
		path.append(_route_point(db))
	path.append(goal)
	return path
