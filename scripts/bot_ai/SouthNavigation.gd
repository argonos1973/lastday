extends RefCounted
## The long legs use actual road junctions. Only the level service areas need
## metre-scale cells for the last few metres through doors and around machinery.
const Roads = preload("res://scripts/SouthRoutes.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const SPACING := 8.0
var _world: Node
var _roads := AStar2D.new()
var _points := PackedVector3Array()
var _yards: Array[AStarGrid2D] = []

static func _on_pier(p: Vector3) -> bool:
	var point := Vector2(p.x,p.z)
	return Coast.SALINAS_HEAD.has_point(point) or Coast.SALINAS_RAMP.has_point(point)

static func in_corridor(p: Vector3) -> bool:
	return Roads.in_corridor(p) or _on_pier(p)

static func shares_valley_coast(a: Vector3, b: Vector3) -> bool:
	# The eastern arm of the farm road overlaps the valley and shore grids.
	# A walk between them needs neither a detour to FARM nor a new road node.
	return minf(a.x,b.x) >= Roads.DUNES.x and maxf(a.z,b.z) <= GameConst.WORLD_LIMIT_Z

static func gateway(other: Vector3, entering := false) -> Vector3:
	# Aim beyond the handoff when arriving from the old grid. On return
	# the first waypoint is already back on the old, survey-backed road.
	if other.x < GameConst.WEST_SEAM:
		return Roads.RESERVOIR+Vector3.BACK*(14 if entering else 0)
	return Roads.FARM+Vector3.RIGHT*(12 if entering else 0)

func _init(world: Node) -> void:
	_world = world
	var ids := {}
	# Keep the footway off the terrain-cutting road network. Turn onto the
	# centreline before the railings and stay there until the landing.
	var paths: Array = Roads.guide().paths.duplicate()
	paths.append([Vector2(Roads.PRAIRIE.x,Roads.PRAIRIE.z),Vector2(Roads.GRASS_STAND.x,Roads.GRASS_STAND.z)])
	var beach: Vector3 = Roads.BEACH[-1]
	var z := Coast.SALINAS_PIER.z
	paths.append([Vector2(beach.x,beach.z), Vector2(Coast.SALINAS_RAMP.position.x-3,z),
		Vector2(Coast.SALINAS_HEAD.position.x,z), Vector2(Coast.SALINAS_HEAD.end.x-2,z)])
	for line: Array in paths:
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
					var pos := Vector3(p.x,0,p.y)
					pos.y = world._get_exact_ground_y(p.x,p.y) if _on_pier(pos) else world._get_ground_height(pos)
					_points.append(pos)
				var id: int = ids[p]
				if prev >= 0:
					_roads.connect_points(prev,id)
				prev = id
	_yard(Roads.TOWN,Vector2i(184,136))
	_yard(Roads.FIELD,Vector2i(268,112))
	refresh_tejeras()
	for stop: Vector3 in Roads.STOPS:
		_yard(stop,Vector2i(29,29))

func refresh_tejeras() -> void:
	_yards.erase(_at(Roads.TEJERAS))
	# The chapel's open doors leave a clear aisle between metre grid lines.
	_yard(Roads.TEJERAS,Vector2i(46,40),.5)

func refresh_yard(footprint: AABB) -> void:
	var point := footprint.get_center()
	var grid := _at(point)
	if grid == null:
		return
	# Only redraw the affected parcel, not the entire town or runway.
	var start := _cell(footprint.position,grid)
	var area := Rect2i(start,_cell(footprint.end,grid)-start+Vector2i.ONE).grow(4).intersection(grid.region)
	grid.fill_solid_region(area,false)
	for index in _world.bot_blocker_indices_at(point):
		_paint(grid,area,_world.wildlife_blockers[index])

func _yard(at: Vector3, half: Vector2i, step := 1.0) -> void:
	var grid := AStarGrid2D.new()
	grid.cell_size = Vector2.ONE*step
	var extent := Vector2i(Vector2(half)/step)
	grid.region = Rect2i(_cell(at,grid)-extent,extent*2+Vector2i.ONE)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for blocker: Dictionary in _world.wildlife_blockers:
		var p: Vector3 = blocker.pos
		if absf(p.x-at.x)>half.x+12 or absf(p.z-at.z)>half.y+12 or blocker.get("retired",false):
			continue
		_paint(grid,grid.region,blocker)
	_yards.append(grid)

static func _paint(grid: AStarGrid2D, area: Rect2i, blocker: Dictionary) -> void:
	var p: Vector3 = blocker.pos
	var step := grid.cell_size.x
	var radius: float = blocker.radius+.79
	var c := _cell(p,grid)
	var reach := ceili(radius/step)
	for x in range(maxi(c.x-reach,area.position.x),mini(c.x+reach+1,area.end.x)):
		for z in range(maxi(c.y-reach,area.position.y),mini(c.y+reach+1,area.end.y)):
			if Vector2(x*step-p.x,z*step-p.z).length_squared() < radius*radius:
				grid.set_point_solid(Vector2i(x,z))

static func _cell(p: Vector3, grid: AStarGrid2D) -> Vector2i:
	return Vector2i((Vector2(p.x,p.z)/grid.cell_size).round())

func _at(p: Vector3) -> AStarGrid2D:
	for grid in _yards:
		if grid.region.has_point(_cell(p,grid)):
			return grid
	return null

func _approach(grid: AStarGrid2D, p: Vector3) -> Vector2i:
	var center := _cell(p,grid)
	if not grid.is_point_solid(center):
		return center
	var best := center
	var distance := INF
	var reach := ceili(2.0/grid.cell_size.x)
	for x in range(center.x-reach,center.x+reach+1):
		for z in range(center.y-reach,center.y+reach+1):
			var key := Vector2i(x,z)
			if not grid.region.has_point(key) or grid.is_point_solid(key):
				continue
			var d := grid.get_point_position(key).distance_squared_to(Vector2(p.x,p.z))
			if d < distance:
				best = key
				distance = d
	return best

func _local(grid: AStarGrid2D, a: Vector3, b: Vector3) -> Array:
	if grid == null or not grid.region.has_point(_cell(a,grid)) or not grid.region.has_point(_cell(b,grid)):
		return [b]
	var cells := grid.get_point_path(_approach(grid,a),_approach(grid,b))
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
	if first == null and last == null and start.distance_squared_to(goal) < 24*24 and not (_on_pier(start) or _on_pier(goal)):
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
