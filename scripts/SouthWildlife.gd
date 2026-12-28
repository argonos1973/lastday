extends RefCounted
## Small connected ranges on the pasture and the dry side of the reed beds.
## The mainland animal grid stops at the old farms.
const South = preload("res://scripts/SouthTerrain.gd")
const Grove = preload("res://scripts/NorthWildlife.gd").Grove
const PASTURE := Vector3(-1564,0,2628)
const REEDS := Vector3(-1160,0,3320)
const FOOTHILLS := Vector3(-3672,0,2240)
const PINES := Vector3(-3488,0,2776)
const BEARS := [Vector3(-2856,0,3600),Vector3(-356,0,4640)]
const HOMES := {
	"deer":[PASTURE,FOOTHILLS,REEDS], "fox":[REEDS,FOOTHILLS,PASTURE],
	"wolf":[PINES], "bear":BEARS,
}
const ROOST := Vector3(-1770,0,4088)
var _world: Node
var _terrain: South
var _groves := {}

func _init(world: Node) -> void:
	_world = world
	_terrain = world.south_terrain
	for home: Vector3 in [PASTURE,REEDS,FOOTHILLS,PINES]+BEARS:
		_groves[home] = Grove.new(home,home == PINES,allows)

func allows(p: Vector3, margin := .25) -> bool:
	return South.contains(p) and _terrain.allows_cover(p,margin) and not _world.is_bot_blocked_at(p,margin)

func _home(kind: String, p: Vector3) -> Vector3:
	var best: Vector3 = HOMES[kind][0]
	for home: Vector3 in HOMES[kind]:
		if p.distance_squared_to(home) < p.distance_squared_to(best):
			best = home
	return best

func connected_point(kind: String, p: Vector3) -> Vector3:
	return _groves[_home(kind,p)].waypoint(p)

func patrol(kind: String, start: Vector3) -> Array:
	var home := _home(kind,start)
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ hash(home)
	var path := []
	# A replacement wolf must be able to rejoin the pack from outside
	# the 200 m kill exclusion, on the same connected patch of forest.
	var count := 29 if kind == "wolf" else 24
	for i in count:
		var offset := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/(count-1))*rng.randf_range(32,63)
		if kind == "wolf":
			offset.x = 210*cos(TAU*i/(count-1))
		var p := connected_point(kind, start if i == 0 else home+offset)
		if p.is_finite() and (path.is_empty() or p.distance_squared_to(path.back())>4):
			p.y = _terrain.height(p.x,p.z)
			path.append(p)
	return path

func find_path(start: Vector3, goal: Vector3) -> Array:
	for grove: Grove in _groves.values():
		if grove.contains(start) and grove.contains(goal):
			var path := grove.find_path(start,goal)
			for i in path.size():
				var p: Vector3 = path[i]
				path[i] = Vector3(p.x,_terrain.height(p.x,p.z),p.z)
			return path
	return [goal] if start.distance_squared_to(goal)<80*80 and allows(goal) else []
