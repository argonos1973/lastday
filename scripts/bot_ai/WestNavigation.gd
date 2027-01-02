extends RefCounted
## Follow the surveyed grade between clearings. Only the yards need metre-scale
## routing; allocating another world-sized 2 m search grid per actor is wasteful.
const West = preload("res://scripts/WestTerrain.gd")
const YARD := West.YARD_RADIUS
var _terrain: West
var _yards := {}
var _cleared := {}

class Yard extends NavPathfinding:
	var center: Vector3
	var mask: Image

	func _init(site: Vector3, solids: Image) -> void:
		center = site
		mask = solids
		_grid_size = West.YARD_RADIUS * 2 + 2
		_grid_size_z = _grid_size
		_z_offset = _grid_size / 2
		_cell_size = 1.0

	func world_to_grid(p: Vector3) -> Vector2i:
		return super(p - center)

	func grid_to_world(cell: Vector2i) -> Vector3:
		return super(cell) + center

	func is_cell_blocked(cell: Vector2i) -> bool:
		# Route around the same walls and machines as the physical step test.
		return super(cell) or mask.get_pixelv(West.yard_pixel(center,grid_to_world(cell))).r > .5

func _init(terrain: West, blockers: Array) -> void:
	_terrain = terrain
	for site: Vector3 in terrain.yards:
		var grid := Yard.new(site,terrain.yards[site])
		_build(grid,blockers)
		_yards[site] = grid

func _build(grid: Yard, blockers: Array) -> void:
	var local := []
	for blocker: Dictionary in blockers:
		var pos: Vector3 = blocker.pos
		if absf(pos.x-grid.center.x) < YARD and absf(pos.z-grid.center.z) < YARD and not blocker.get("retired",false):
			local.append(blocker)
	grid.build(local, [])

func update_building(bounds: AABB, blockers: Array, fallen: bool) -> void:
	if fallen:
		_cleared[bounds] = true
	else:
		_cleared.erase(bounds)
	for grid: Yard in _yards.values():
		var start := West.yard_pixel(grid.center,bounds.position)
		var area := Rect2i(start,West.yard_pixel(grid.center,bounds.end)-start+Vector2i.ONE)
		if not area.intersects(Rect2i(Vector2i.ZERO,grid.mask.get_size())):
			continue
		# Never edit the imported terrain mask; other worlds reuse the resource.
		grid.mask = _terrain.yards[grid.center].duplicate()
		for footprint: AABB in _cleared:
			var low := West.yard_pixel(grid.center,footprint.position)
			grid.mask.fill_rect(Rect2i(low,West.yard_pixel(grid.center,footprint.end)-low+Vector2i.ONE),Color.BLACK)
		_build(grid,blockers)

func find_path(start: Vector3, goal: Vector3) -> Array:
	for site: Vector3 in _yards:
		if start.distance_to(site) < YARD and goal.distance_to(site) < YARD:
			return _yards[site].find_path(start, goal)
	for dock: Vector3 in West.PORTS.values():
		if start.distance_to(dock) < 100.0 and goal.distance_to(dock) < 100.0:
			var local := _quay_path(dock,start,goal)
			if not local.is_empty():
				return local
	if start.distance_to(goal) < 48.0:
		return [goal]
	var path := []
	var direction := signf(goal.x - start.x)
	var x := clampf(start.x, West.ROAD_END, West.PASS.x)
	var end := clampf(goal.x, West.ROAD_END, West.PASS.x)
	while absf(x-end) > 8.0:
		x += direction*8
		var p := _terrain.road_at(x)
		p.x = x
		path.append(p)
	path.append(goal)
	return path

## The public road runs behind the buildings. Follow the short spur to
## the water instead, turning across the head of the T-shaped jetty.
func _quay_path(dock: Vector3, start: Vector3, goal: Vector3) -> Array:
	var inland := West.MILL if dock == West.MILL_QUAY else West.HALL
	if dock == West.PIER:
		inland = West.LANDING + Vector3.FORWARD*26
	if maxf(absf(goal.x-dock.x),absf(start.x-dock.x)) > 36.0 \
			or minf(start.z,goal.z) > inland.z + 1.0:
		return []
	var path := []
	var toward_land := goal.z > start.z
	var junction := Vector3(dock.x,inland.y,inland.z)
	if dock == West.PIER:
		var head := dock + Vector3.FORWARD*32
		if minf(start.z,goal.z) < head.z+3.0 and maxf(start.z,goal.z) > head.z+1.0:
			path.append(head)
	if minf(start.z,goal.z) < junction.z and maxf(start.z,goal.z) >= junction.z-1.0:
		path.append(junction)
	if not toward_land:
		path.reverse()
	path.append(goal)
	return path
