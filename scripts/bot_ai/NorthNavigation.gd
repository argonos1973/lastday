extends RefCounted
## A sparse network from the Cima grid to the coast and the Valdebruma road.

const North = preload("res://scripts/NorthTerrain.gd")
const CoastTerrain = preload("res://scripts/NorthCoastTerrain.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const ENTRY := Vector3(-127,0,-493)   # last overlap inside the mainland nav grid
const EXIT := Vector3(-127,0,-465)    # far enough south to hand back without oscillation
const DAM_ENTRY := Pass.ROAD+Vector3(0,0,-24)
const MAX_LATERAL := 55.0
const STEP := 6.0

var _world: Node
var _graph := AStar2D.new()
var _points := PackedVector3Array()

func _init(world: Node) -> void:
	_world = world
	_build_graph()

static func in_corridor(p: Vector3) -> bool:
	return North.in_passage(p) or on_coast(p) or Pass.on_dam_approach(p)

static func on_coast(p: Vector3) -> bool:
	# The coast is a footpath network, not open navigation authority over the
	# whole mountainside. Within one replanning radius of the signed line the
	# guide owns the bot; beyond it ordinary local steering/coastal navigation
	# must not mistake steep forest for a grid cell.
	return p.x >= GameConst.NORTH_EAST and p.z >= GameConst.NORTH_FAR and p.z <= GameConst.MOUNTAIN_NORTH \
		and p.x <= CoastTerrain.inland_edge(p.z)+32.0 and CoastTrail.distance(p.x,p.z) <= MAX_LATERAL

static func in_network(p: Vector3) -> bool:
	return in_corridor(p) or p.distance_to(ENTRY) < 7.0 or p.distance_to(EXIT) < 7.0 or p.distance_to(Pass.ROAD) < 7.0

func _add_node(p: Vector2) -> int:
	var other := _graph.get_closest_point(p)
	if other >= 0 and _graph.get_point_position(other).distance_squared_to(p) < .42*.42:
		return other
	var index := _points.size()
	_graph.add_point(index,p)
	_points.append(Vector3(p.x,_world._get_ground_height(Vector3(p.x,0,p.y)),p.y))
	return index

func _add_line(points: Array) -> void:
	var previous := -1
	for p: Vector2 in points:
		var id := _add_node(p)
		if previous >= 0 and id != previous:
			_graph.connect_points(previous,id)
		previous = id

func _dense_line(line: Array) -> Array:
	var result := []
	for i in range(1,line.size()):
		var a: Vector2 = line[i-1]
		var b: Vector2 = line[i]
		var pieces := maxi(1,ceili(a.distance_to(b)/STEP))
		if result.is_empty():
			result.append(a)
		for j in range(1,pieces+1):
			result.append(a.lerp(b,float(j)/pieces))
	return result

func _build_graph() -> void:
	# The junction is inserted exactly into the main Cima-refuge line. Without
	# that node a uniform six-metre sampling can phase past it and turn the
	# coastal branch into a disconnected graph.
	var junction: Vector2 = CoastTrail.LINES[0][0]
	var junction_distance := North.route_info(junction.x,junction.y).y
	var distances := [0.0,junction_distance,North.route_length()]
	var d := STEP
	while d < North.route_length():
		distances.append(d)
		d += STEP
	distances.sort()
	var main := []
	var last := -1.0
	for distance in distances:
		if absf(distance-last) < .05:
			continue
		main.append(North.sample_route(distance))
		last = distance
	_add_line(main)
	for line: Array in CoastTrail.LINES+Pass.paths():
		_add_line(_dense_line(line))

func _nearest_node(p: Vector3) -> int:
	var point := Vector2(p.x,p.z)
	var best := _graph.get_closest_point(point)
	if best < 0 or _graph.get_point_position(best).distance_squared_to(point) > MAX_LATERAL*MAX_LATERAL:
		return -1
	return best

## Both endpoints must belong to the surveyed network. Off-trail starts and
## goals are joined through their nearest node; the valley and coastal benches
## supply the long, collision-free middle leg.
func find_path(start: Vector3, goal: Vector3) -> Array:
	if not in_network(start) or not in_network(goal):
		return []
	# Two points a few metres apart can be separated by the wall at the
	# crosscut. Keep the mine bends and the dam switchbacks even on short legs.
	if start.x > North.ORIGIN.x and start.distance_squared_to(goal) < 42.0*42.0:
		return [goal]
	if Pass.blocked(start,0) or Pass.blocked(goal,0) or Pass.Airbase.blocked(start,0) or Pass.Airbase.blocked(goal,0):
		return []
	var start_node := _nearest_node(start)
	var goal_node := _nearest_node(goal)
	if start_node < 0 or goal_node < 0:
		return []
	var route_nodes := _graph.get_id_path(start_node,goal_node)
	if route_nodes.is_empty():
		return []
	var path := []
	for node: int in route_nodes:
		var p := _points[node]
		if path.is_empty() or (path.back() as Vector3).distance_squared_to(p) > .01:
			path.append(p)
	# A nearest node may sit a couple of metres behind an already-moving bot.
	# Drop it when the following graph node is closer from the bot's actual
	# position; the six-metre graph remains dense enough for the 1.8 s replans.
	if path.size() > 1 and start.distance_to(path[1]) < start.distance_to(path[0]):
		path.remove_at(0)
	path.append(goal)
	return path
