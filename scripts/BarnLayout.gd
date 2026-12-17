extends Resource
## Geometry in metres relative to the legacy barn origin, not the GLB pivot.
## BakeBarn keeps the visible footprint, the two entrances and the loft
## independent of which host has loaded the model.
const MODEL := "res://assets/external/buildings/old_wooden_barn_house_4.glb"
# Local X and clear width measured between the jambs, not the roof edges.
const FRONT := Vector2(1.414, 2.003)
const LEFT_BAY := Vector2(-.738, 2.005)
const BACK := Vector2(1.876, 1.181)

@export var visual := Transform3D.IDENTITY
@export var walls: ConcavePolygonShape3D
@export var roof: ConcavePolygonShape3D
@export var floor_shape: ConcavePolygonShape3D
@export var bounds := Rect2()
@export var obstacles: Array[Rect2] = []

var _aisles := AStar2D.new()
var _solids: Array[AABB] = []

func register(world, origin: Vector3) -> void:
	var footprint := Rect2(Vector2(origin.x, origin.z) + bounds.position, bounds.size)
	var center := footprint.get_center()
	var idx: int = world._register_wildlife_blocker(Vector3(center.x, 0, center.y), bounds.size.y * .5 + 2.0)
	# The front has two bays split by a post. Route through the right one,
	# which has a clear aisle all the way to the narrower rear door.
	world.wildlife_blockers[idx].merge({
		"house_bounds": footprint, "barn_door_always_open": true,
		"front_door_x": origin.x + FRONT.x, "front_door_w": FRONT.y,
		"back_door_x": origin.x + BACK.x, "back_door_w": BACK.y,
		"barn_gaps": [
			{"edge": 0, "at": origin.x + FRONT.x, "half": FRONT.y * .5},
			{"edge": 0, "at": origin.x + LEFT_BAY.x, "half": LEFT_BAY.y * .5},
			{"edge": 2, "at": origin.x + BACK.x, "half": BACK.y * .5},
		],
	})

func loot_obstacles() -> Array[Rect2]:
	# Leave the sloping threshold and a continuous passage between doors
	# clear. Room placement adds the same clearance as for furniture.
	var reserved := obstacles.duplicate()
	reserved.append(Rect2(-1.75, -9.06, 4.17, 2.68))
	reserved.append(Rect2(FRONT.x, bounds.position.y, BACK.x - FRONT.x, bounds.size.y))
	return reserved

func _clear(a: Vector2, b: Vector2) -> bool:
	for box in _solids:
		if box.intersects_segment(Vector3(a.x, 0, a.y), Vector3(b.x, 0, b.y)) != null:
			return false
	return true

func _connect(id: int, p: Vector2) -> void:
	_aisles.add_point(id, p)
	for other in _aisles.get_point_ids():
		if other != id and _clear(p, _aisles.get_point_position(other)):
			_aisles.connect_points(id, other)

func _build_aisles() -> void:
	# One local visibility graph for all four barns. Keep the player's
	# radius clear of the stall, ladder and posts, even between nav cells.
	var corners: Array[Vector2] = []
	for footprint in obstacles:
		if not bounds.grow(-.25).intersects(footprint):
			continue # perimeter walls are handled by the doorway approach
		var pad := footprint.grow(.36)
		_solids.append(AABB(Vector3(pad.position.x, -1, pad.position.y), Vector3(pad.size.x, 2, pad.size.y)))
		var turn := footprint.grow(.56)
		corners.append_array([turn.position, Vector2(turn.end.x, turn.position.y),
			turn.end, Vector2(turn.position.x, turn.end.y)])
	for p in corners:
		if bounds.grow(-.55).has_point(p) and _clear(p, p):
			_connect(_aisles.get_point_count() + 2, p)

func inside_waypoint(cur: Vector3, goal: Vector3, footprint: Rect2) -> Vector3:
	if _solids.is_empty():
		_build_aisles()
	var base := footprint.position - bounds.position
	var a := Vector2(cur.x, cur.z) - base
	var b := Vector2(goal.x, goal.z) - base
	if _clear(a, b):
		return goal
	_connect(0, a)
	_connect(1, b)
	var path := _aisles.get_point_path(0, 1)
	_aisles.remove_point(0)
	_aisles.remove_point(1)
	for p in path:
		if a.distance_to(p) > .08:
			return Vector3(base.x + p.x, cur.y, base.y + p.y)
	return goal

func add_solids(world: Node3D, origin: Vector3, suffix: String) -> void:
	for part in [["BarnWalls", walls], ["BarnRoof", roof], ["BarnFloor", floor_shape]]:
		var body := StaticBody3D.new()
		body.name = part[0] + suffix
		body.position = origin
		if part[1] == roof:
			body.collision_layer = 4
		elif part[1] == walls:
			body.add_to_group("prop_collision")
		var collider := CollisionShape3D.new()
		collider.shape = part[1]
		body.add_child(collider)
		world.add_child(body)
