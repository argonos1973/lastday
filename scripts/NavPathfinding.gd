class_name NavPathfinding
extends RefCounted

var _grid: Dictionary = {}
var _weights: Dictionary = {}
var _grid_size := 484 # X span: the wildlife world limits (-480 to +480 m).
var _grid_size_z := int((GameConst.SOUTH_TERRAIN_END + 500.0) / 2.0) # Keep in sync with LastDayNav.
var _z_offset := 250 # world z = -500 maps to grid row 0.
var _cell_size := 2.0
var _built := false
var _unbuilt_warned := false
var _door_open_cache: Dictionary = {}
var _search := AStarGrid2D.new()
var _regions := PackedInt32Array()
var _region_edges: Array = []
var _region_groups := PackedInt32Array()
var _door_regions: Dictionary = {}

# Nearby animals and moving agents often need the same long river detour.
# Key by the reachable cell (which can be a bank, not the requested target).
const MAX_DETOURS := 32
var _detours: Dictionary = {}

func world_to_grid(pos: Vector3) -> Vector2i:
	return Vector2i(int(round(pos.x / _cell_size)) + _grid_size / 2, int(round(pos.z / _cell_size)) + _z_offset)

func grid_to_world(cell: Vector2i) -> Vector3:
	return Vector3(float(cell.x - _grid_size / 2) * _cell_size, 0.0, float(cell.y - _z_offset) * _cell_size)

func build(blockers: Array, river_segments: Array, road_test: Callable = Callable()) -> void:
	_grid.clear()
	_weights.clear()
	_door_open_cache.clear()
	for blocker in blockers:
		var blocker_pos: Vector3 = blocker.get("pos", Vector3.ZERO)
		var radius: float = float(blocker.get("radius", 1.8))
		if blocker.has("house_bounds"):
			var bounds: Rect2 = blocker["house_bounds"]
			var expanded := bounds.grow(3.5)
			var min_cell := world_to_grid(Vector3(expanded.position.x, 0.0, expanded.position.y))
			var max_cell := world_to_grid(Vector3(expanded.position.x + expanded.size.x, 0.0, expanded.position.y + expanded.size.y))
			for gx in range(min_cell.x, max_cell.x + 1):
				for gy in range(min_cell.y, max_cell.y + 1):
					if gx >= 0 and gx < _grid_size and gy >= 0 and gy < _grid_size_z:
						_grid[Vector2i(gx, gy)] = true
			continue
		var center_cell := world_to_grid(blocker_pos)
		var cell_radius := int(ceil(radius / _cell_size)) + 1
		for dx in range(-cell_radius, cell_radius + 1):
			for dy in range(-cell_radius, cell_radius + 1):
				var cell := Vector2i(center_cell.x + dx, center_cell.y + dy)
				if cell.x < 0 or cell.x >= _grid_size or cell.y < 0 or cell.y >= _grid_size_z:
					continue
				var world_pos := grid_to_world(cell)
				if Vector2(world_pos.x - blocker_pos.x, world_pos.z - blocker_pos.z).length() <= radius:
					_grid[cell] = true
	_block_river_cells(river_segments, road_test)
	_search.region = Rect2i(0, 0, _grid_size, _grid_size_z)
	_search.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES

	_search.update()
	_regions.resize(_grid_size * _grid_size_z)
	_regions.fill(0)
	for x in range(_grid_size):
		for z in range(_grid_size_z):
			var cell := Vector2i(x, z)
			var blocked := is_cell_blocked(cell)
			_search.set_point_solid(cell, blocked)
			_search.set_point_weight_scale(cell, float(_weights.get(cell, 1.0)))
			_regions[z * _grid_size + x] = -1 if blocked else 0
	_build_regions()
	_built = true

func _build_regions() -> void:
	_region_edges = [[]]
	var queue := PackedInt32Array()
	queue.resize(_regions.size())
	for origin in range(_regions.size()):
		if _regions[origin] != 0:
			continue
		var region := _region_edges.size()
		var edges: Array[Vector2i] = []
		var head := 0
		var tail := 1
		queue[0] = origin
		_regions[origin] = region
		while head < tail:
			var index := queue[head]
			head += 1
			var boundary := false
			for neighbor in [index - 1, index + 1, index - _grid_size, index + _grid_size]:
				if _regions[neighbor] < 0:
					boundary = true
				elif _regions[neighbor] == 0:
					_regions[neighbor] = region
					queue[tail] = neighbor
					tail += 1
			if boundary:
				edges.append(Vector2i(index % _grid_size, index / _grid_size))
		_region_edges.append(edges)
	_update_region_groups()

func _region_root(region: int) -> int:
	while _region_groups[region] != region:
		region = _region_groups[region]
	return region

func _update_region_groups() -> void:
	# Both a rebuild and a door change can invalidate the middle of a route,
	# or open a shortcut even if the old route is still traversable.
	_detours.clear()
	_region_groups = PackedInt32Array(range(_region_edges.size()))
	_door_regions.clear()
	for origin: Vector2i in _door_open_cache:
		if is_cell_blocked(origin) or _door_regions.has(origin):
			continue
		var cells: Array[Vector2i] = [origin]
		var adjacent: Dictionary = {}
		_door_regions[origin] = 0
		var head := 0
		while head < cells.size():
			var cell := cells[head]
			head += 1
			for direction in [Vector2i.LEFT, Vector2i.RIGHT, Vector2i.UP, Vector2i.DOWN]:
				var neighbor: Vector2i = cell + direction
				if neighbor.x < 1 or neighbor.y < 1 or neighbor.x >= _grid_size - 1 or neighbor.y >= _grid_size_z - 1:
					continue
				if _door_open_cache.has(neighbor):
					if not _door_regions.has(neighbor):
						_door_regions[neighbor] = 0
						cells.append(neighbor)
				else:
					var region := _regions[neighbor.y * _grid_size + neighbor.x]
					if region > 0:
						adjacent[region] = true
		var group := _region_groups.size()
		_region_groups.append(group)
		for region: int in adjacent:
			_region_groups[_region_root(region)] = group
		for cell in cells:
			_door_regions[cell] = group
	for region in range(_region_groups.size()):
		_region_groups[region] = _region_root(region)

func _cell_region(cell: Vector2i) -> int:
	return _door_regions.get(cell, _regions[cell.y * _grid_size + cell.x])

func _reachable_goal(start: Vector2i, goal: Vector2i) -> Vector2i:
	var group := _region_groups[_cell_region(start)]
	if group == _region_groups[_cell_region(goal)]:
		return goal
	var nearest := start
	var distance := Vector2(start).distance_squared_to(Vector2(goal))
	for region in range(1, _region_edges.size()):
		if _region_groups[region] != group:
			continue
		for cell: Vector2i in _region_edges[region]:
			var candidate_distance := Vector2(cell).distance_squared_to(Vector2(goal))
			if candidate_distance < distance:
				nearest = cell
				distance = candidate_distance
	for cell: Vector2i in _door_regions:
		if _region_groups[_cell_region(cell)] == group:
			var candidate_distance := Vector2(cell).distance_squared_to(Vector2(goal))
			if candidate_distance < distance:
				nearest = cell
				distance = candidate_distance
	return nearest

func _nav_cost_value(v) -> float:
	if v is bool:
		return 1.0 if v else 0.0
	if v is int or v is float:
		return float(v)
	return 0.0

func _block_river_cells(river_segments: Array, road_test: Callable = Callable()) -> void:
	for segment in river_segments:
		var size: Vector2 = segment["size"]
		var center: Vector3 = segment["center"]
		var yaw: float = deg_to_rad(float(segment["yaw"]))
		var along := Vector3(cos(yaw), 0.0, -sin(yaw))
		var across := Vector3(sin(yaw), 0.0, cos(yaw))
		# Match the movement water boundary, with room for a grid cell's corners.
		var margin := 1.2 + _cell_size * 0.71
		var half_length := size.x * (0.425 if size.x >= 60.0 else 0.5) + margin
		var half_width := size.y * (0.425 if size.x >= 60.0 else 0.5) + margin
		var steps_l := int(ceil(half_length * 4.0 / _cell_size)) + 1
		var steps_w := int(ceil(half_width * 4.0 / _cell_size)) + 1
		for i in range(steps_l + 1):
			var local_along: float = lerp(-half_length, half_length, float(i) / float(steps_l))
			for j in range(steps_w + 1):
				var local_across: float = lerp(-half_width, half_width, float(j) / float(steps_w))
				if size.x >= 60.0 and pow(local_along / half_length, 2) + pow(local_across / half_width, 2) > 1.0:
					continue
				var world_pos: Vector3 = center + along * local_along + across * local_across
				var cell := world_to_grid(world_pos)
				if cell.x < 0 or cell.x >= _grid_size or cell.y < 0 or cell.y >= _grid_size_z:
					continue
				# Evaluar road_test sobre el centro de la celda para que una
				# sub-muestra en la esquina fuera de la calzada no re-bloquee
				# una celda cuyo centro si pisa el vado. La callable puede ser bool
				# (contrato antiguo) o devolver un coste numerico: 0 bloquea, 1 es
				# vado/tierra y valores mayores hacen el agua preferiblemente evitable.
				if road_test.is_valid():
					var c0 := _nav_cost_value(road_test.call(world_pos))
					var c1 := _nav_cost_value(road_test.call(grid_to_world(cell)))
					var cost := 0.0
					if c0 > 0.0:
						cost = c0
					if c1 > 0.0 and (cost <= 0.0 or c1 < cost):
						cost = c1
					if cost > 0.0:
						if not _weights.has(cell) or cost < float(_weights[cell]):
							_weights[cell] = cost
						continue
				_grid[cell] = true

func is_cell_blocked(cell: Vector2i) -> bool:
	if cell.x < 1 or cell.x >= _grid_size - 1 or cell.y < 1 or cell.y >= _grid_size_z - 1:
		return true
	if not _grid.has(cell):
		return false
	if _door_open_cache.has(cell):
		return false
	return true

func is_built() -> bool:
	return _built

func find_path(start: Vector3, goal: Vector3) -> Array:
	if not _built:
		if not _unbuilt_warned:
			_unbuilt_warned = true
			print("[NAV] find_path solicitado antes de build(); devolviendo camino vacio")
		return []
	var start_cell := world_to_grid(start)
	var goal_cell := world_to_grid(goal)
	if is_cell_blocked(goal_cell):
		goal_cell = _nearest_free_cell(goal_cell)
	if is_cell_blocked(start_cell):
		start_cell = _nearest_free_cell(start_cell)
	if is_cell_blocked(start_cell) or is_cell_blocked(goal_cell):
		return []
	if start_cell == goal_cell:
		return [grid_to_world(goal_cell)]
	return _astar(start_cell, goal_cell, start)

func _nearest_free_cell(cell: Vector2i) -> Vector2i:
	for radius in range(1, 10):
		for dx in range(-radius, radius + 1):
			for dy in range(-radius, radius + 1):
				if abs(dx) != radius and abs(dy) != radius:
					continue
				var candidate := Vector2i(cell.x + dx, cell.y + dy)
				if not is_cell_blocked(candidate):
					return candidate
	return cell

func _astar(start_cell: Vector2i, goal_cell: Vector2i, start_world: Vector3) -> Array:
	# A partial path leads to the reachable shore when the target is in water
	# or on a disconnected bank. Never fall back to walking straight through it.
	goal_cell = _reachable_goal(start_cell, goal_cell)
	var goal_world := grid_to_world(goal_cell)
	if _is_path_clear(start_world, goal_world):
		return [goal_world]
	if _detours.has(goal_cell):
		var saved: Dictionary = _detours[goal_cell]
		var origin: Vector3 = saved.origin
		var previous: Array = saved.route
		origin.y = start_world.y
		if origin == start_world:
			return previous.duplicate()
		# Never join from across a wall or a costly ford. Skip the old first
		# step only when the new approach to the next waypoint is itself clear.
		if start_world.distance_squared_to(origin) <= saved.radius_sq \
				and _is_path_clear(start_world, origin) and _is_path_clear(start_world, previous[1]):
			return previous.slice(1)
	var cells := _search.get_id_path(start_cell, goal_cell, false)
	var path: Array = []
	for cell in cells:
		path.append(grid_to_world(cell))
	if path.size() > 1 and _is_path_clear(start_world, path[1]):
		path.pop_front()
	var route := _smooth_path(path)
	if cells.size() >= 64 and route.size() > 2:
		# Keep the join ahead of the agent, even when the path bends early.
		# A fresh A* is required beyond 4% of the route or half the first leg.
		# Never cache a join; repeated repairs cannot accumulate drift.
		var leg: Vector3 = route[1] - start_world
		leg.y = 0.0
		var radius := minf(leg.length() * .5, (cells.size() - 1) * _cell_size * .04)
		if _detours.size() >= MAX_DETOURS and not _detours.has(goal_cell):
			_detours.erase(_detours.keys()[0])
		_detours[goal_cell] = {"origin": start_world, "route": route.duplicate(), "radius_sq": radius * radius}
	return route

func _get_neighbors(cell: Vector2i) -> Array:
	return [
		Vector2i(cell.x + 1, cell.y),
		Vector2i(cell.x - 1, cell.y),
		Vector2i(cell.x, cell.y + 1),
		Vector2i(cell.x, cell.y - 1),
		Vector2i(cell.x + 1, cell.y + 1),
		Vector2i(cell.x + 1, cell.y - 1),
		Vector2i(cell.x - 1, cell.y + 1),
		Vector2i(cell.x - 1, cell.y - 1)
	]

func _reconstruct_path(came_from: Dictionary, current: Vector2i, start_world: Vector3) -> Array:
	var cells: Array = [current]
	while came_from.has(current):
		current = came_from[current]
		cells.push_front(current)
	var path: Array = []
	for i in range(cells.size()):
		if i == 0:
			continue
		path.append(grid_to_world(cells[i]))
	if path.is_empty():
		path.append(grid_to_world(cells[0]))
	return _smooth_path(path)

func _smooth_path(path: Array) -> Array:
	if path.size() <= 2:
		return path
	var smoothed: Array = [path[0]]
	var current_idx := 0
	while current_idx < path.size() - 1:
		var farthest := current_idx + 1
		var stride := 2
		while farthest < path.size() - 1:
			var candidate := mini(current_idx + stride, path.size() - 1)
			if not _is_path_clear(path[current_idx], path[candidate]):
				break
			farthest = candidate
			if stride >= 32:
				break
			stride *= 2
		smoothed.append(path[farthest])
		current_idx = farthest
	return smoothed

func _is_path_clear(a: Vector3, b: Vector3) -> bool:
	var diff := b - a
	diff.y = 0.0
	var dist := diff.length()
	if dist < 0.01:
		return true
	var dir := diff.normalized()
	var steps := int(ceil(dist / (_cell_size * 0.5)))
	var previous := world_to_grid(a)
	for i in range(steps + 1):
		var pos := a + dir * (dist * float(i) / float(steps))
		var cell := world_to_grid(pos)
		if is_cell_blocked(cell) or float(_weights.get(cell, 1.0)) > 1.05:
			return false
		if cell.x != previous.x and cell.y != previous.y:
			if is_cell_blocked(Vector2i(cell.x, previous.y)) or is_cell_blocked(Vector2i(previous.x, cell.y)):
				return false
		previous = cell
	return true

func update_door_cache(blockers: Array, is_in_doorway: Callable, is_in_barn_doorway: Callable, house_ok: Callable) -> void:
	var previous := _door_open_cache.duplicate()
	_door_open_cache.clear()
	for blocker in blockers:
		var blocker_pos: Vector3 = blocker.get("pos", Vector3.ZERO)
		var is_barn_always_open: bool = blocker.get("barn_door_always_open", false) == true
		var door = blocker.get("door", null)
		var door_open := is_barn_always_open
		if not is_barn_always_open:
			door_open = blocker.get("door_open", false) == true
			if not door_open and door != null and is_instance_valid(door):
				door_open = door.get("is_open") == true
			if not door_open and not house_ok.is_valid():
				continue
		if blocker.has("house_bounds"):
			var bounds: Rect2 = blocker["house_bounds"]
			var expanded := bounds.grow(3.5)
			var min_cell := world_to_grid(Vector3(expanded.position.x, 0.0, expanded.position.y))
			var max_cell := world_to_grid(Vector3(expanded.position.x + expanded.size.x, 0.0, expanded.position.y + expanded.size.y))
			for gx in range(min_cell.x, max_cell.x + 1):
				for gy in range(min_cell.y, max_cell.y + 1):
					if gx < 0 or gx >= _grid_size or gy < 0 or gy >= _grid_size_z:
						continue
					var cell := Vector2i(gx, gy)
					if not _grid.has(cell):
						continue
					var world_pos := grid_to_world(cell)
					if is_barn_always_open:
						if is_in_barn_doorway.call(world_pos, blocker) or (house_ok.is_valid() and bool(house_ok.call(world_pos, blocker))):
							_door_open_cache[cell] = true
					elif house_ok.is_valid():
						if bool(house_ok.call(world_pos, blocker)):
							_door_open_cache[cell] = true
					elif door_open and is_in_doorway.call(world_pos, blocker_pos):
						_door_open_cache[cell] = true
			continue
		var radius: float = float(blocker.get("radius", 1.8))
		var center_cell := world_to_grid(blocker_pos)
		var cell_radius := int(ceil(radius / _cell_size)) + 1
		for dx in range(-cell_radius, cell_radius + 1):
			for dy in range(-cell_radius, cell_radius + 1):
				var cell := Vector2i(center_cell.x + dx, center_cell.y + dy)
				if cell.x < 0 or cell.x >= _grid_size or cell.y < 0 or cell.y >= _grid_size_z:
					continue
				if not _grid.has(cell):
					continue
				var world_pos := grid_to_world(cell)
				var local_x := world_pos.x - blocker_pos.x
				var local_z := world_pos.z - blocker_pos.z
				if abs(local_x) <= 1.5 and local_z >= -5.2 and local_z <= 10.0:
					_door_open_cache[cell] = true
	if _built and previous != _door_open_cache:
		for cell in previous:
			_search.set_point_solid(cell, is_cell_blocked(cell))
		for cell in _door_open_cache:
			_search.set_point_solid(cell, is_cell_blocked(cell))
		_update_region_groups()
