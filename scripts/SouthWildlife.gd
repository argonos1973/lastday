extends RefCounted
## Small connected ranges on the pasture and the dry side of the reed beds.
## The mainland animal grid stops at the old farms.
const South = preload("res://scripts/SouthTerrain.gd")
const Grove = preload("res://scripts/NorthWildlife.gd").Grove
const HOMES := {"deer":Vector3(-1564,0,2628),"fox":Vector3(-1160,0,3320)}
const ROOST := Vector3(-1770,0,4088)
var _world: Node
var _terrain: South
var _groves := {}

func _init(world: Node) -> void:
	_world = world
	_terrain = world.south_terrain
	for kind: String in HOMES:
		_groves[kind] = Grove.new(HOMES[kind],false,allows)

func allows(p: Vector3, margin := .25) -> bool:
	return South.contains(p) and _terrain.allows_cover(p,margin) and not _world.is_bot_blocked_at(p,margin)

func connected_point(kind: String, p: Vector3) -> Vector3:
	return _groves[kind].waypoint(p) if _groves.has(kind) else Vector3.INF

func patrol(kind: String) -> Array:
	var home: Vector3 = HOMES[kind]
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ hash(home)
	var path := []
	for i in 24:
		var offset := Vector3.RIGHT.rotated(Vector3.UP,TAU*i/23)*rng.randf_range(32,63)
		var p := connected_point(kind, home if i == 0 else home+offset)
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
