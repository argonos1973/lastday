extends RefCounted
## Territorial wildlife for the northern valley and passes. Like Valdebruma, small
## connected groves are cheaper and safer than another map-wide grid on the
## steep surveyed terrain.
const North = preload("res://scripts/NorthTerrain.gd")

# Move three existing territories, keeping the animal IDs, pack sizes and
# number of patrol rolls unchanged. Both sides of the mine have feeding grounds.
const DEER := [Vector3(-240, 0, -820), Vector3(-2756, 0, -1148)]
const HIGH_DEER := [Vector3(-1596,0,-1800),Vector3(-4984,0,-2080)]
const FOXES := [Vector3(-180, 0, -760), Vector3(-1876, 0, -1072), Vector3(-500, 0, -1260)]
const PACKS := [Vector3(-420, 0, -1010)]
const BEARS := [Vector3(-982, 0, -1100)]
const FLOCKS := [Vector3(-552, 0, -1135)]
const HOMES := {
	"deer": DEER + FOXES + HIGH_DEER,
	"fox": FOXES + DEER,
	"wolf": PACKS,
	"bear": BEARS,
}

var _world: Node
var _terrain: North
var _groves: Dictionary[Vector3, Grove] = {}

class Grove extends NavPathfinding:
	var origin: Vector3
	var center: Vector2i

	func _init(home: Vector3, wide: bool, ground: Callable) -> void:
		origin = home
		# X/Z halves are in grid cells (2 m each). Predators need enough
		# north-south reach to rejoin the valley route after a long chase.
		_grid_size = 220 if wide else 90
		_grid_size_z = 240 if wide else 110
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
		return absf(p.x-origin.x) < _grid_size * _cell_size * .5 - 2.0 \
			and absf(p.z-origin.z) < _grid_size_z * _cell_size * .5 - 2.0

func _init(world: Node) -> void:
	_world = world
	_terrain = world.north_terrain
	for home: Vector3 in DEER + FOXES + PACKS + BEARS + HIGH_DEER:
		_groves[home] = Grove.new(home,home in PACKS,allows)

func allows(p: Vector3, margin := .25, companion := false) -> bool:
	if not North.contains(p) or North.Pass.under_rock(p,margin):
		return false
	var h := _terrain.height(p.x,p.z)
	if _terrain.depth(p) > .02 and not North.ford_at(p):
		return false
	var dx := _terrain.height(p.x+1.5,p.z)-_terrain.height(p.x-1.5,p.z)
	var dz := _terrain.height(p.x,p.z+1.5)-_terrain.height(p.x,p.z-1.5)
	if dx*dx+dz*dz > 1.8*1.8:
		return false
	p.y = h
	if not companion:
		if North.Pass.Airbase.inside(p.x,p.z,margin) or North.Pass.High.clearing(p.x,p.z,margin):
			return false
		var point := Vector2(p.x,p.z)
		if point.distance_to(North.REFUGE) < 9.0+margin or point.distance_to(North.LANDING) < 10.0+margin \
				or point.distance_to(Vector2(North.Pass.LANDING.x,North.Pass.LANDING.z)) < 12.0+margin:
			return false
	return not _world.is_bot_blocked_at(p,margin)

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
		var radius := rng.randf_range(26,46) if kind == "bear" else rng.randf_range(38,58)
		var reach := 210.0 if kind == "wolf" else radius
		var p := start if i == 0 else home + Vector3(cos(angle)*reach,0,sin(angle)*radius)
		p = grove.waypoint(p)
		if not p.is_finite():
			continue
		p.y = _terrain.height(p.x,p.z)
		if points.is_empty() or p.distance_squared_to(points.back()) > 4.0:
			points.append(p)
	return points

func find_path(start: Vector3, goal: Vector3) -> Array:
	if not North.contains(start) or not North.contains(goal) or North.Pass.under_rock(goal):
		return []
	for grove: Grove in _groves.values():
		if not grove.contains(start) or not grove.contains(goal):
			continue
		var path := grove.find_path(start,goal)
		for i in path.size():
			var p: Vector3 = path[i]
			path[i] = Vector3(p.x,_terrain.height(p.x,p.z),p.z)
		return path
	# Within a small local leg, ordinary steering still checks water, slope,
	# trees and structures at every step.
	if start.distance_squared_to(goal) < 80*80 and allows(goal):
		return [goal]
	if _world.north_nav != null and allows(goal) and North.on_trail(start,8) and North.on_trail(goal,8):
		return _world.north_nav.find_path(start,goal)
	return []
