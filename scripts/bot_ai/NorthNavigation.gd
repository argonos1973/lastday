extends RefCounted
## Route authority for the first northern valley and its coastal mountain
## footpath network. The mainland grid ends at Z=-500 and Valdebruma follows
## its road; this guide follows surveyed foot routes instead of allocating
## another world-sized grid.

const North = preload("res://scripts/NorthTerrain.gd")
const CoastTerrain = preload("res://scripts/NorthCoastTerrain.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")
const ENTRY := Vector3(-127,0,-493)   # last overlap inside the mainland nav grid
const EXIT := Vector3(-127,0,-465)    # far enough south to hand back without oscillation
const MAX_LATERAL := 55.0
const STEP := 6.0

var _world: Node
var _terrain: North
var _nodes: Array[Vector2] = []
var _edges: Array = []

func _init(world: Node) -> void:
	_world = world
	_terrain = world.north_terrain
	_build_graph()

static func in_corridor(p: Vector3) -> bool:
	if North.in_passage(p):
		return true
	# The coast is a footpath network, not open navigation authority over the
	# whole mountainside. Within one replanning radius of the signed line the
	# guide owns the bot; beyond it ordinary local steering/coastal navigation
	# must not mistake steep forest for a grid cell.
	return p.z >= GameConst.NORTH_FAR and p.z <= GameConst.MOUNTAIN_NORTH+4.0 		and p.x <= CoastTerrain.inland_edge(p.z)+32.0 and CoastTrail.distance(p.x,p.z) <= MAX_LATERAL

static func in_network(p: Vector3) -> bool:
	return in_corridor(p) or p.distance_to(ENTRY) < 7.0 or p.distance_to(EXIT) < 7.0

func _ground(p: Vector3) -> float:
	return _world._get_ground_height(p) if _world != null else p.y

func _node_position(index: int) -> Vector3:
	var xz: Vector2 = _nodes[index]
	return Vector3(xz.x,_ground(Vector3(xz.x,0,xz.y)),xz.y)

func _add_node(p: Vector2) -> int:
	for i in _nodes.size():
		if _nodes[i].distance_squared_to(p) < .42*.42:
			return i
	_nodes.append(p)
	_edges.append([])
	return _nodes.size()-1

func _connect(a: int, b: int) -> void:
	if a == b:
		return
	var cost := _nodes[a].distance_to(_nodes[b])
	for edge: Array in _edges[a]:
		if edge[0] == b:
			return
	_edges[a].append([b,cost])
	_edges[b].append([a,cost])

func _add_line(points: Array) -> void:
	var previous := -1
	for p: Vector2 in points:
		var id := _add_node(p)
		if previous >= 0:
			_connect(previous,id)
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
	for line: Array in CoastTrail.LINES:
		_add_line(_dense_line(line))

func _nearest_node(p: Vector3) -> int:
	var point := Vector2(p.x,p.z)
	var best := -1
	var best_distance := INF
	for i in _nodes.size():
		var d := _nodes[i].distance_squared_to(point)
		if d < best_distance:
			best_distance = d
			best = i
	if best_distance > MAX_LATERAL*MAX_LATERAL:
		return -1
	return best

func _graph_path(start_node: int, goal_node: int) -> Array:
	if start_node < 0 or goal_node < 0:
		return []
	var open := [start_node]
	var cost := {start_node:0.0}
	var parent := {}
	var closed := {}
	while not open.is_empty():
		var best_index := 0
		var best_score := INF
		for i in open.size():
			var node: int = open[i]
			var score := float(cost[node])+_nodes[node].distance_to(_nodes[goal_node])
			if score < best_score:
				best_score = score
				best_index = i
		var current: int = open[best_index]
		open.remove_at(best_index)
		if current == goal_node:
			var nodes := []
			var p := current
			while true:
				nodes.push_front(p)
				if p == start_node:
					break
				p = parent[p]
			return nodes
		if closed.has(current):
			continue
		closed[current] = true
		for edge: Array in _edges[current]:
			var next: int = edge[0]
			if closed.has(next):
				continue
			var next_cost := float(cost[current])+float(edge[1])
			if cost.has(next) and float(cost[next]) <= next_cost:
				continue
			cost[next] = next_cost
			parent[next] = current
			open.append(next)
	return []

## Both endpoints must belong to the surveyed network. Off-trail starts and
## goals are joined through their nearest node; the valley and coastal benches
## supply the long, collision-free middle leg.
func find_path(start: Vector3, goal: Vector3) -> Array:
	if not in_network(start) or not in_network(goal):
		return []
	if start.distance_squared_to(goal) < 42.0*42.0:
		return [goal]
	var start_node := _nearest_node(start)
	var goal_node := _nearest_node(goal)
	if start_node < 0 or goal_node < 0:
		return []
	var route_nodes := _graph_path(start_node,goal_node)
	if route_nodes.is_empty():
		return []
	var path := []
	for node: int in route_nodes:
		var p := _node_position(node)
		if path.is_empty() or (path.back() as Vector3).distance_squared_to(p) > .01:
			path.append(p)
	# A nearest node may sit a couple of metres behind an already-moving bot.
	# Drop it when the following graph node is closer from the bot's actual
	# position; the six-metre graph remains dense enough for the 1.8 s replans.
	if path.size() > 1 and start.distance_to(path[1]) < start.distance_to(path[0]):
		path.remove_at(0)
	path.append(goal)
	return path
