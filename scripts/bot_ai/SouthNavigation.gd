extends RefCounted
## The long legs use actual road junctions. Only the level service areas need
## metre-scale cells for the last few metres through doors and around machinery.
const Roads = preload("res://scripts/SouthRoutes.gd")
const SPACING := 8.0
var _world: Node
var _roads := AStar2D.new()
var _points := PackedVector3Array()
var _yards: Array[AStarGrid2D] = []

static func gateway(other: Vector3, entering := false) -> Vector3:
	# Aim beyond the handoff when arriving from the old grid. On return
	# the first waypoint is already back on the old, survey-backed road.
	if other.x < GameConst.WEST_SEAM:
		return Roads.RESERVOIR+Vector3.BACK*(14 if entering else 0)
	return Roads.FARM+Vector3.RIGHT*(12 if entering else 0)

func _init(world: Node) -> void:
	_world = world
	var ids := {}
	for line: Array in Roads.guide().paths:
		var prev := -1
		for i in range(1,line.size()):
			var a: Vector2 = line[i-1]
			var b: Vector2 = line[i]
			var n := ceili(a.distance_to(b)/SPACING)
			for j in range(0 if i==1 else 1,n+1):
				var p := b if j==n else a.lerp(b,float(j)/n)
				if not ids.has(p):
					ids[p] = _points.size()
					_roads.add_point(ids[p],p)
					_points.append(Vector3(p.x,world._get_ground_height(Vector3(p.x,0,p.y)),p.y))
				var id: int = ids[p]
				if prev >= 0:
					_roads.connect_points(prev,id)
				prev = id
	_yard(Roads.TOWN,Vector2i(184,136))
	_yard(Roads.FIELD,Vector2i(268,112))
	for stop: Vector3 in Roads.STOPS:
		_yard(stop,Vector2i(29,29))

func _yard(at: Vector3, half: Vector2i) -> void:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(_cell(at)-half,half*2+Vector2i.ONE)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for blocker: Dictionary in _world.wildlife_blockers:
		var p: Vector3 = blocker.pos
		if absf(p.x-at.x)>half.x+12 or absf(p.z-at.z)>half.y+12:
			continue
		var radius: float = blocker.radius+.79
		var c := _cell(p)
		var reach := ceili(radius)
		for x in range(c.x-reach,c.x+reach+1):
			for z in range(c.y-reach,c.y+reach+1):
				var key := Vector2i(x,z)
				if grid.region.has_point(key) and Vector2(x-p.x,z-p.z).length_squared() < radius*radius:
					grid.set_point_solid(key)
	_yards.append(grid)

static func _cell(p: Vector3) -> Vector2i:
	return Vector2i(roundi(p.x),roundi(p.z))

func _at(p: Vector3) -> AStarGrid2D:
	var cell := _cell(p)
	for grid in _yards:
		if grid.region.has_point(cell):
			return grid
	return null

func _approach(grid: AStarGrid2D, p: Vector3) -> Vector2i:
	var center := _cell(p)
	if not grid.is_point_solid(center):
		return center
	var best := center
	var distance := INF
	for x in range(center.x-2,center.x+3):
		for z in range(center.y-2,center.y+3):
			var key := Vector2i(x,z)
			var d := Vector2(x-p.x,z-p.z).length_squared()
			if d < distance and grid.region.has_point(key) and not grid.is_point_solid(key):
				best = key
				distance = d
	return best

func _local(grid: AStarGrid2D, a: Vector3, b: Vector3) -> Array:
	if grid == null or not grid.region.has_point(_cell(a)) or not grid.region.has_point(_cell(b)):
		return [b]
	var cells := grid.get_id_path(_approach(grid,a),_approach(grid,b))
	var route := []
	for k in range(1,cells.size()):
		var cell := cells[k]
		if k+1 < cells.size() and cell-cells[k-1] == cells[k+1]-cell:
			continue
		var p := Vector3(cell.x,0,cell.y)
		p.y = _world._get_ground_height(p)
		route.append(p)
	if not cells.is_empty():
		route.append(b)
	return route

func find_path(start: Vector3, goal: Vector3) -> Array:
	var first := _at(start)
	var last := _at(goal)
	if first != null and first == last:
		return _local(first,start,goal)
	if first == null and last == null and start.distance_squared_to(goal) < 24*24:
		return [goal]
	var a := _roads.get_closest_point(Vector2(start.x,start.z))
	var b := _roads.get_closest_point(Vector2(goal.x,goal.z))
	var ids := _roads.get_id_path(a,b)
	if ids.is_empty():
		return []
	var route := []
	# Replans every 1.8 s must not pull a walker back to a passed sample.
	var delta := start-_points[a]
	if ids.size()==1 or delta.length_squared()>SPACING*SPACING or delta.dot(_points[ids[1]]-_points[a]) < 0:
		route = _local(first,start,_points[a])
		if route.is_empty():
			return []
	for i in range(1,ids.size()):
		route.append(_points[ids[i]])
	var approach := _local(last,_points[b],goal)
	if approach.is_empty():
		return []
	route.append_array(approach)
	return route
