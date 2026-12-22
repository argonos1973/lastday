extends RefCounted
## The mainland grids end before the mountain pass. Share small, connected
## patches of forest instead of allocating another grid over the entire valley.
const West = preload("res://scripts/WestTerrain.gd")
const Sites = preload("res://scripts/WestSites.gd")
const DEER := [Vector3(-920,0,104), Vector3(-2020,0,218), Vector3(-4260,0,658)]
const FOXES := [Vector3(-1180,0,102), Vector3(-1730,0,282), Vector3(-2910,0,338), Vector3(-4690,0,710)]
const PACKS := [Vector3(-1520,0,306), Vector3(-3790,0,654)]
# The third range stays empty until a kill rules out the original territory.
const BEARS := [Vector3(-2340,0,462), Vector3(-4430,0,746), Vector3(-3250,0,665)]
const FLOCKS := [Vector3(-1100,0,45), Vector3(-2730,0,320), Vector3(-4470,0,370)]
# A hunt can exclude every original clearing. Share the connected feeding
# grounds for replacements, without building any extra navigation grids.
const HOMES := {
	"deer": DEER + FOXES, "fox": FOXES + DEER, "wolf": PACKS, "bear": BEARS,
}

var _world: Node
var _terrain: West
var _groves: Dictionary[Vector3, Grove] = {}

class Grove extends NavPathfinding:
	var origin: Vector3
	var center: Vector2i

	func _init(home: Vector3, wide: bool, ground: Callable) -> void:
		origin = home
		# A replacement wolf must be able to rejoin its pack from >200 m
		# beyond a kill. The other species only need a local circuit.
		_grid_size = 266 if wide else 90
		_grid_size_z = 90
		_z_offset = _grid_size_z / 2
		build([], [], ground)
		center = _open_cell(home)

	func world_to_grid(p: Vector3) -> Vector2i:
		return super(p-origin)

	func grid_to_world(cell: Vector2i) -> Vector3:
		return super(cell)+origin

	func _block_river_cells(_segments: Array, ground := Callable()) -> void:
		for x in range(1,_grid_size-1):
			for z in range(1,_grid_size_z-1):
				var cell := Vector2i(x,z)
				if not ground.call(grid_to_world(cell),.55):
					_grid[cell] = true

	func _open_cell(p: Vector3) -> Vector2i:
		var cell := world_to_grid(p)
		return _nearest_free_cell(cell) if is_cell_blocked(cell) else cell

	func waypoint(p: Vector3) -> Vector3:
		var cell := _open_cell(p)
		if is_cell_blocked(cell) or is_cell_blocked(center):
			return Vector3.INF
		return grid_to_world(_reachable_goal(center,cell))

	func contains(p: Vector3) -> bool:
		return absf(p.x-origin.x) < _grid_size-2 and absf(p.z-origin.z) < _grid_size_z-2

func _init(world: Node) -> void:
	_world = world
	_terrain = world.west_terrain
	for home: Vector3 in DEER + FOXES + PACKS + BEARS:
		_groves[home] = Grove.new(home,home in PACKS,allows)

func allows(p: Vector3, margin := .25) -> bool:
	if not West.contains(p) or West.on_dam(p.x,p.z) or West.in_lock(p):
		return false
	var h := _terrain.height(p.x,p.z)
	if h < _terrain.surface_y(p.x,p.z)+.85 or _terrain.on_fall(p):
		return false
	var dx := _terrain.height(p.x+1.5,p.z)-_terrain.height(p.x-1.5,p.z)
	var dz := _terrain.height(p.x,p.z+1.5)-_terrain.height(p.x,p.z-1.5)
	if dx*dx+dz*dz > 2.1*2.1:
		return false
	p.y = h
	return not _world.is_bot_blocked_at(p,margin) and not Sites.inside(p)

func _nearest(kind: String, p: Vector3) -> Vector3:
	var best := Vector3.INF
	var nearest := INF
	for home: Vector3 in HOMES[kind]:
		var d := Vector2(home.x-p.x,home.z-p.z).length_squared()
		if d < nearest:
			best = home
			nearest = d
	return best

func connected_point(kind: String, p: Vector3) -> Vector3:
	return _groves[_nearest(kind,p)].waypoint(p)

func patrol(kind: String, start: Vector3, rng: RandomNumberGenerator) -> Array:
	var home := _nearest(kind,start)
	var grove: Grove = _groves[home]
	var points := []
	var phase := rng.randf_range(0,TAU)
	var count := 29 if kind == "wolf" else 24
	for i in count:
		var angle := phase + TAU*i/(count-1)
		var radius := rng.randf_range(28,54) if kind == "bear" else rng.randf_range(45,66)
		var reach := 238.0 if kind == "wolf" else radius
		var p := start if i == 0 else home + Vector3(cos(angle)*reach,0,sin(angle)*radius)
		p = grove.waypoint(p)
		if not p.is_finite():
			continue
		p.y = _terrain.height(p.x,p.z)
		if points.is_empty() or p.distance_squared_to(points.back()) > 4.0:
			points.append(p)
	return points

func find_path(start: Vector3, goal: Vector3) -> Array:
	if not West.contains(start) or not West.contains(goal):
		return []
	for grove: Grove in _groves.values():
		if not grove.contains(start) or not grove.contains(goal):
			continue
		var path := grove.find_path(start,goal)
		for i in path.size():
			var p: Vector3 = path[i]
			path[i] = Vector3(p.x,_terrain.height(p.x,p.z),p.z)
		return path
	# Pursuit or flight can carry an animal beyond its patch. Local steering
	# still checks each step; never send it to the road or the old grid edge.
	if start.distance_squared_to(goal) < 80*80 and allows(goal):
		return [goal]
	return []
