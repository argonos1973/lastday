extends RefCounted
## Client soil, not the walking colliders. The dry slab, cut banks and sloping
## shoulders have different elevations even where they share the same X/Z.
const Bed = preload("res://scripts/RiverTerrain.gd")
const Mountain = preload("res://scripts/HighMountainZone.gd")
const West = preload("res://scripts/WestLandscape.gd")
const Streets = preload("res://scripts/CityStreetscape.gd")
const City = preload("res://scripts/CityExpansion.gd")
const CELL := 8.0
const ROCK_CELL := .3
const ROOT_LIFT := .003
const MAX_SLOPE := .72
const PLOT_HALF := 1.05 # 1.9 m frame plus 10 cm for blades leaning over each edge

var banks := {}
var _obstacles := {}
var _shoulders := {}
var _clearances := {}
var _ridge_paint: Dictionary[Vector2i, PackedByteArray] = {}
var _massif_paint := PackedByteArray()
var _outcrop_tops := {}
var _outcrop_ray := PhysicsRayQueryParameters3D.create(Vector3.ZERO, Vector3.DOWN, Mountain.OUTCROP_LAYER)

static func _cell(p: Vector2) -> Vector2i:
	return Vector2i((p / CELL).floor())

static func _index(grid: Dictionary, rect: Rect2, value: Variant) -> void:
	var start := _cell(rect.position)
	var end := _cell(rect.end)
	for z in range(start.y, end.y + 1):
		for x in range(start.x, end.x + 1):
			grid.get_or_add(Vector2i(x, z), []).append(value)

## Record the actual triangles before uploading the strip. Segment bounds
## overlap in bends and a whole row can dip below the soil near a ford.
func shoulder(a: Vector3, b: Vector3, c: Vector3) -> void:
	var corner := Vector2(a.x, a.z)
	var u := Vector2(b.x, b.z)
	var v := Vector2(c.x, c.z)
	var frame := Transform2D(u - corner, v - corner, corner)
	if absf(frame.determinant()) < .00001:
		return
	var bounds := Rect2(corner, Vector2.ZERO).expand(u).expand(v)
	_index(_shoulders, bounds, [frame.affine_inverse(), Vector3(b.y - a.y, c.y - a.y, a.y)])

func reserve(world) -> void:
	# The lake is already built at the first pass. The city and summit
	# add tents and helipads before we fit the final grass batches.
	if _obstacles.is_empty():
		_obstacles = world._lake_granite_surface_grid()
	if _ridge_paint.is_empty():
		for hill: Dictionary in world._generated_hills:
			if hill.height >= 9.5:
				_ridge_paint[hill.key] = _paint(Mountain.Ridge.mesh_for(hill.key), hill.cells,
					hill.step, -hill.step * (hill.cells * .5))
	if world._high_mountain_ready and _massif_paint.is_empty():
		_massif_paint = _paint(Mountain.Sierra.mesh(), Mountain.MASSIF_STEPS,
			Vector2.ONE * Mountain.GRID_STEP, Vector2.ONE * Mountain.MASSIF_MIN)
	world.MilitaryCamp.mask_grass(_obstacles, ROCK_CELL, world._camp_tents, world._camp_helipads)
	_clearances.clear()
	for area in world.NO_GRASS_AREAS:
		var half: Vector2 = area.half
		_reserve(Rect2(Vector2(area.center.x, area.center.z) - half, half * 2).grow(.24))
	# Leave grass in the paths between the four worked orchard rows.
	for start: Vector2 in world.SouthValley.GROVES:
		for column in 4:
			_reserve(Rect2(start + Vector2(column * world.SouthValley.ROW_SPACING - 1.3, -2.1), Vector2(2.6, 23.7)))
	for footprint: Dictionary in world.HOUSE_FOOTPRINTS:
		var size := Vector2(footprint.w, footprint.d)
		var p: Vector3 = footprint.origin
		_reserve(Rect2(Vector2(p.x, p.z) - size * .5, size).grow(.28))
	for blocker: Dictionary in world.wildlife_blockers:
		if not blocker.has("house_bounds"):
			continue
		var bounds: Rect2 = blocker.house_bounds
		_reserve(bounds.grow(.24))
		if blocker.has("door_center"):
			var door: Vector3 = blocker.door_center
			_reserve(Rect2(Vector2(door.x, door.z), Vector2.ZERO).grow(1.65))
		for bay: Dictionary in blocker.get("barn_gaps", []):
			var z := bounds.position.y if bay.edge == 0 else bounds.end.y
			_reserve(Rect2(bay.at - bay.half - .4, z - 2.0, bay.half * 2.0 + .8, 4.0))
	for bay in Streets.PARKING:
		var pos: Vector3 = Streets.ORIGIN + bay[1]
		_reserve(Rect2(pos.x - 1.8, pos.z - 3.8, 3.6, 7.6))
		_reserve(Rect2(pos.x - 3.8, pos.z - 1.8, 7.6, 3.6))
	var plaza := Streets.ORIGIN + Streets.PLAZA
	_reserve(Rect2(Vector2(plaza.x, plaza.z) - Streets.PLAZA_SIZE * .5, Streets.PLAZA_SIZE).grow(.25))

func _reserve(rect: Rect2) -> void:
	_index(_clearances, rect, rect)

static func in_plot(plots: Array[Rect2], pos: Vector3) -> bool:
	var point := Vector2(pos.x, pos.z)
	for plot in plots:
		if plot.has_point(point):
			return true
	return false

func reserved(pos: Vector3) -> bool:
	var point := Vector2(pos.x, pos.z)
	for rect: Rect2 in _clearances.get(_cell(point), []):
		if rect.has_point(point):
			return true
	return City.reserves_terrain(pos) and Streets.on_pavement(pos, .15)

func obstruction(pos: Vector3) -> float:
	var key := Vector2i((Vector2(pos.x, pos.z) / ROCK_CELL).floor())
	return _obstacles.get(key, -INF)

## The bake drops buried vertices and reorders the rest for LOD. Recover the
## survey indices by X/Z once, not by reading the mesh on every camera move.
static func _paint(mesh: Mesh, cells: int, step: Vector2, origin: Vector2) -> PackedByteArray:
	var arrays := mesh.surface_get_arrays(0)
	var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
	var result := PackedByteArray()
	result.resize((cells + 1) * (cells + 1))
	for i in points.size():
		var p := points[i]
		var at := Vector2i(((Vector2(p.x, p.z) - origin) / step).round())
		# mountain_rock.gdshader: exposed stone in G, loose scree in B.
		result[at.y * (cells + 1) + at.x] = maxi(colors[i].g8, colors[i].b8)
	return result

static func _exposed(paint: PackedByteArray, heights: PackedFloat32Array, cells: int, step: Vector2, uv: Vector2) -> bool:
	if uv.x < 0 or uv.y < 0 or uv.x >= cells or uv.y >= cells:
		return false
	var i := floori(uv.y) * (cells + 1) + floori(uv.x)
	var f := uv - uv.floor()
	# The footprint can straddle a crest and understate the slope of the
	# actual root triangle. Use its two edges for both paint and gradient.
	var direction := 1
	if f.x + f.y > 1.0:
		i += cells + 2
		direction = -1
		f = Vector2.ONE - f
	var a := i + direction
	var b := i + direction * (cells + 1)
	var rise := Vector2(heights[a] - heights[i], heights[b] - heights[i]) / step
	if rise.length_squared() > MAX_SLOPE * MAX_SLOPE:
		return true
	var weight := paint[a] * f.x + paint[b] * f.y + paint[i] * (1.0 - f.x - f.y)
	return weight >= .4 * 255

## Only the cells touched by a separate granite block need a physics probe.
## Its box is a broad phase, never a rectangular clearing in the meadow.
func outcrop(bounds: AABB) -> void:
	var start := _cell(Vector2(bounds.position.x, bounds.position.z))
	var end := _cell(Vector2(bounds.end.x, bounds.end.z))
	for z in range(start.y, end.y + 1):
		for x in range(start.x, end.x + 1):
			var key := Vector2i(x, z)
			_outcrop_tops[key] = maxf(bounds.end.y, _outcrop_tops.get(key, -INF))

func bare_rock(world, p: Vector3) -> bool:
	if not mainland(p):
		return false
	var point := Vector2(p.x, p.z)
	if p.y > Bed.DRY_HEIGHT:
		var hill: Dictionary = world._alpine_ridge_at(p)
		if not hill.is_empty() and _ridge_paint.has(hill.key):
			var local := (point - Vector2(hill.pos.x, hill.pos.z)).rotated(hill.yaw_rad)
			var uv: Vector2 = local / hill.step + Vector2.ONE * (hill.cells * .5)
			if _exposed(_ridge_paint[hill.key], hill.heights, hill.cells, hill.step, uv):
				return true
		elif not _massif_paint.is_empty() and Mountain.in_bounds_xz(p.x, p.z):
			var uv := (point - Vector2.ONE * Mountain.MASSIF_MIN) / Mountain.GRID_STEP
			if _exposed(_massif_paint, Mountain._heights, Mountain.MASSIF_STEPS, Vector2.ONE * Mountain.GRID_STEP, uv):
				return true
	var top: float = _outcrop_tops.get(_cell(point), -INF)
	if top <= p.y:
		return false
	_outcrop_ray.from = Vector3(p.x, top + .1, p.z)
	_outcrop_ray.to = p
	return not world.get_world_3d().direct_space_state.intersect_ray(_outcrop_ray).is_empty()

static func mainland(p: Vector3) -> bool:
	return p.x > GameConst.WEST_SEAM and p.x < 500.0 \
		and p.z > GameConst.MOUNTAIN_NORTH and p.z < GameConst.MOUNTAIN_SOUTH

func height(world, pos: Vector3) -> float:
	var p := Vector2(pos.x, pos.z)
	var soil := Bed.dry_surface(p, world.MAP_EXTENT)
	if pos.x >= 480.0:
		var beach: Dictionary = world.east_ground_hit(pos)
		if not beach.is_empty():
			soil = maxf(soil, beach.position.y)
	soil = maxf(soil, Bed.surface_height(banks, p, world.MAP_EXTENT))
	for triangle: Array in _shoulders.get(_cell(p), []):
		var uv: Vector2 = triangle[0] * p
		if uv.x >= 0 and uv.y >= 0 and uv.x + uv.y <= 1:
			soil = maxf(soil, triangle[1].dot(Vector3(uv.x, uv.y, 1)))
	# Forest dressing is also built before the summit is installed.
	if not world._high_mountain_ready and Mountain.in_bounds_xz(pos.x, pos.z):
		soil = maxf(soil, Mountain.ground_height_at(pos))
	return world._relief_height(pos, soil)

## The driftwood scans touch the ground at both tips, not at their raised
## centre. Fit the contact plane after the roads and lake outcrops exist.
func shore(world, t: Transform3D, half: Vector3) -> Transform3D:
	var p := t.origin
	var y := height(world, p)
	var dx := t.basis.x * half.x
	var dz := t.basis.z * half.z
	for site: Vector3 in [p, p - dx, p + dx, p - dz, p + dz]:
		if not mainland(site) or reserved(site) or obstruction(site) > -INF \
				or world._is_on_road(site) or world._is_inside_river_band(site, .04):
			return Transform3D()
	var a := height(world, p - dx)
	var b := height(world, p + dx)
	var c := height(world, p - dz)
	var d := height(world, p + dz)
	if absf(a - b) > dx.length() * .8 or absf(c - d) > dz.length() * .8 \
			or absf((a + b) * .5 - y) > .018 or absf((c + d) * .5 - y) > .012:
		return Transform3D()
	t.origin.y = (a + b) * .5
	t.basis.x.y = (b - a) / (2.0 * half.x)
	t.basis.z.y = (d - c) / (2.0 * half.z)
	return t

## Preserve upright shoots but pitch their root plane with the hillside.
## Return a missing transform on exposed cliffs and protected ground.
func grass(world, t: Transform3D) -> Transform3D:
	var p := t.origin
	if reserved(p):
		return Transform3D()
	var wall := obstruction(p)
	if not mainland(p):
		# Survey meadows and islands already sample their own triangles.
		return t if wall < p.y else Transform3D()
	if world._inside_city_base(p, .3) or West.on_summit_trail(p, .18) \
			or world._is_near_road(p, .03) or world.SouthRoutes.farm_spur(p, .12):
		return Transform3D()
	if Mountain.in_bounds_xz(p.x, p.z) and Mountain.blocks_vegetation(p, 0.0):
		return Transform3D()
	if world.SouthCaves.clearing(p, .24) or world._is_inside_river_band(p, .7):
		return Transform3D()
	var y := height(world, p)
	p.y = y
	if wall > y + .02 or bare_rock(world, p):
		return Transform3D()
	if y > world.FOREST_PLANE_Y:
		# A ledge can be level on one side and vertical on the other.
		var r := clampf(t.basis.x.length() * .55, .18, .48)
		var left := height(world, p + Vector3.LEFT * r) - y
		var right := height(world, p + Vector3.RIGHT * r) - y
		var front := height(world, p + Vector3.FORWARD * r) - y
		var back := height(world, p + Vector3.BACK * r) - y
		var rise := Vector2(maxf(absf(left), absf(right)), maxf(absf(front), absf(back)))
		if rise.length_squared() > MAX_SLOPE * MAX_SLOPE * r * r or maxf(absf(left + right), absf(front + back)) > .07:
			return Transform3D()
		var dx := (right - left) / (2.0 * r)
		var dz := (back - front) / (2.0 * r)
		t.basis.x.y = t.basis.x.x * dx + t.basis.x.z * dz
		t.basis.z.y = t.basis.z.x * dx + t.basis.z.z * dz
	t.origin.y = maxf(wall, y) + minf(ROOT_LIFT, t.basis.y.y * .04)
	return t
