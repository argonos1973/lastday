extends StaticBody3D
## Flight needs the canopy as well as trunks, including in cells outside
## pedestrian streaming. Only nearby trees get a physics shape.
const EXTRA := &"flight_tree_cells"
const STEP := 3.0
const REACH := 23.0 # tail + scaled crown + movement between refreshes
const FOREST := 0
const BIRCH := 1
const BIRCH_WEIGHT := .08
const PINE := 3
const WIND_PINE := 4
const FIR := 5
# The alpine meshes are normalized above the root; their scale is in metres.
const TOP := [12.48, 5.86, 4.0, 1.0, 1.0, 1.0]
var _profiles: Array[ConvexPolygonShape3D] = []
var _active := {}
var _center := Vector3.INF
var _cut_count := -1

# Non-interactive trees must not acquire harvest actions or alter the litter map.
static func register_extra(world: Node3D, pos: Vector3, variant: int, tree_scale: float) -> void:
	if not world.has_meta(EXTRA):
		world.set_meta(EXTRA, {})
	var cells: Dictionary = world.get_meta(EXTRA)
	var cell: Vector2i = world._tree_grid_key(pos)
	if not cells.has(cell):
		cells[cell] = []
	cells[cell].append({"pos": pos, "variant_idx": variant, "tree_scale": tree_scale})

func _init() -> void:
	top_level = true
	collision_layer = preload("res://scripts/MountainRidge.gd").AIRCRAFT_LAYER
	collision_mask = 0
	# Z-up GLB bounds include underground roots. Use the actual above-ground
	# tips and the solid inner branches, not the transparent edges of cards.
	_profiles = [
		_hull([Vector2(.33,0), Vector2(2.55,3.0), Vector2(1.6,8.0), Vector2(.16,TOP[0])]),
		_hull([Vector2(.25,0), Vector2(.76,3.2), Vector2(.65,5.1), Vector2(.1,TOP[1])]),
		_hull([Vector2(.25,0), Vector2(1.9,2.3), Vector2(1.4,3.4), Vector2(.32,TOP[2])]),
		_hull([Vector2(.025,0), Vector2(.28,.18), Vector2(.27,.68), Vector2(.13,TOP[PINE])]),
		_hull([Vector2(.024,0), Vector2(.33,.24), Vector2(.30,.65), Vector2(.19,TOP[WIND_PINE])]),
		_hull([Vector2(.022,0), Vector2(.33,.17), Vector2(.21,.58), Vector2(.06,TOP[FIR])]),
	]

static func _hull(rings: Array[Vector2]) -> ConvexPolygonShape3D:
	var points := PackedVector3Array()
	for ring in rings:
		for i in 8:
			var angle := TAU * i / 8.0
			points.append(Vector3(cos(angle)*ring.x, ring.y, sin(angle)*ring.x))
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	return hull

func clear() -> void:
	for owner_id: int in _active.values():
		remove_shape_owner(owner_id)
	_active.clear()
	_center = Vector3.INF

func refresh(world: Node3D, pos: Vector3) -> void:
	if not world.has_method("_tree_grid_key"):
		return
	var felled: Dictionary = world._felled_tree_positions
	if _center.distance_squared_to(pos) < STEP*STEP and _cut_count == felled.size():
		return
	_center = pos
	_cut_count = felled.size()
	var near := {}
	var first: Vector2i = world._tree_grid_key(pos - Vector3(REACH, 0, REACH))
	var last: Vector2i = world._tree_grid_key(pos + Vector3(REACH, 0, REACH))
	for cells: Dictionary in [world._tree_grid, world.get_meta(EXTRA, {})]:
		for x in range(first.x, last.x+1):
			for z in range(first.y, last.y+1):
				for entry: Dictionary in cells.get(Vector2i(x,z), []):
					var tree: Vector3 = entry.pos
					if tree.y > pos.y+10 or tree.y < pos.y-40:
						continue
					if Vector2(pos.x-tree.x,pos.z-tree.z).length_squared() > REACH*REACH:
						continue
					if felled.has(world._tree_mm_slot_key(tree)):
						continue
					var variant := clampi(int(entry.get("variant_idx",0)),0,TOP.size()-1)
					var s := float(entry.get("tree_scale",1.0))
					if entry.has("mm_transform"):
						s = (entry.mm_transform as Transform3D).basis.x.length()
					if tree.y + TOP[variant]*s < pos.y-7:
						continue
					if not _active.has(tree):
						var owner_id := create_shape_owner(self)
						shape_owner_add_shape(owner_id, _profiles[variant])
						shape_owner_set_transform(owner_id, Transform3D(Basis.IDENTITY.scaled(Vector3.ONE*s),tree))
						_active[tree] = owner_id
					near[tree] = _active[tree]
	for tree: Vector3 in _active:
		if not near.has(tree):
			remove_shape_owner(_active[tree])
	_active = near
