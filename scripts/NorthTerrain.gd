extends Resource
## Joined immutable surveys of the northern range. The same samples support
## walking, projectiles, flight scans, bot routes and the client-only relief.
## Distances are world metres; the south row joins the existing Z=-640 apron.

const FILE := "res://assets/models/environment/north_terrain.res"
const Trees = preload("res://scripts/FlightTrees.gd")
const River = preload("res://scripts/NorthRiver.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")
const Pass = preload("res://scripts/NorthPass.gd")

const TILE := 256
const STEP := 4
const ROOT_SPACING := 3.45
const FORAGE_CELL := 64.0
const MUSHROOM_PREFIX := "mushroom_north_"
const RANGE_ORIGIN := Vector2(GameConst.NORTH_WEST, GameConst.NORTH_FAR)
const ORIGIN := Vector2(GameConst.NORTH_VALLEY_WEST, GameConst.NORTH_FAR)
const END := Vector2(GameConst.NORTH_EAST, GameConst.MOUNTAIN_NORTH)
const COLUMNS := int((END.x - ORIGIN.x) / TILE)
const ROWS := int((END.y - ORIGIN.y) / TILE)
const NX := COLUMNS * TILE / STEP + 1
const NZ := ROWS * TILE / STEP + 1
const RANGE_COLUMNS := int((ORIGIN.x - RANGE_ORIGIN.x) / TILE)
const RANGE_NX := RANGE_COLUMNS * TILE / STEP + 1
const TOTAL_NX := RANGE_NX + NX - 1

# The first pass is the continuation of the verified walking line behind
# Cima. It then follows the valley floor northwest to the refuge meadow.
static var TRAIL := Pass.High.Grade.fillets([
	Vector2(-110,-636), Vector2(-118,-680), Vector2(-142,-724), Vector2(-178,-780),
	Vector2(-205,-840), Vector2(-248,-900), Vector2(-310,-956), Vector2(-360,-1015),
	Vector2(-398,-1075), Vector2(-442,-1138), Vector2(-486,-1194), Vector2(-520,-1234),
],14)
static var TRAIL_LENGTH := _length(TRAIL)
const TRAIL_HALF_WIDTH := 1.45
# Verified walking line through the old Z=-640…-500 apron. The final point
# is also the first point of TRAIL; keep both in walking order.
static var APPROACH := Pass.High.Grade.fillets([
	Vector2(-155,-248), Vector2(-156,-332), Vector2(-150,-338), Vector2(-148,-378),
	Vector2(-144,-382), Vector2(-144,-386), Vector2(-141,-390), Vector2(-140,-401),
	Vector2(-130,-411), Vector2(-130,-417), Vector2(-132,-419), Vector2(-132,-432),
	Vector2(-125,-439), Vector2(-125,-451), Vector2(-129,-455), Vector2(-129,-463),
	Vector2(-127,-465), Vector2(-127,-493), Vector2(-110,-636),
],3)

const LAKE_CENTER := Vector2(-552,-1135)
const LAKE_RADII := Vector2(72,54)
const LAKE_LEVEL := 36.5
const REFUGE := Vector2(-520,-1234)
const LANDING := Vector2(-486,-1246)
const CLEARING_RADIUS := 28.0

@export var heights := PackedFloat32Array()
@export var range_heights := PackedFloat32Array()
@export var mine_collision: ConcavePolygonShape3D
## Baked centreline as (x, surveyed y, z), including the refuge end.
@export var trail := PackedVector3Array()
## Sector -> FlightTrees variant -> packed (root x, y, z, model scale). The
## southern approach rows are included so the existing forest crosses Z=-640.
@export var trees: Dictionary[Vector2i, Dictionary] = {}
## Fruit roots include the species index. Mushrooms use independent 64 m cells.
@export var fruit_trees := PackedVector4Array()
@export var mushrooms: Dictionary[Vector2i, PackedVector3Array] = {}
@export var willows := PackedVector4Array()

static func contains(p: Vector3) -> bool:
	return p.x >= RANGE_ORIGIN.x and p.x <= END.x and p.z >= ORIGIN.y and p.z <= END.y

static func bounds() -> Rect2:
	return Rect2(RANGE_ORIGIN, END - RANGE_ORIGIN)

static func sector_key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / TILE + .5), floori(z / TILE + .5))

static func forage_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x / FORAGE_CELL), floori(p.z / FORAGE_CELL))

static func mushroom_id(p: Vector3) -> String:
	return MUSHROOM_PREFIX + "%d_%d" % [roundi(p.x * 10), roundi(p.z * 10)]

static func _length(path: Array) -> float:
	var total := 0.0
	for i in range(1,path.size()):
		total += path[i-1].distance_to(path[i])
	return total

static func trail_info(x: float, z: float) -> Vector3:
	var point := Vector2(x,z)
	var best := INF
	var best_distance := 0.0
	var best_side := 0.0
	var travelled := 0.0
	for i in range(TRAIL.size()-1):
		var a: Vector2 = TRAIL[i]
		var b: Vector2 = TRAIL[i+1]
		var ab := b-a
		var length := ab.length()
		var t := clampf((point-a).dot(ab)/maxf(length*length,.001),0.0,1.0)
		var closest := a+ab*t
		var d := point.distance_to(closest)
		if d < best:
			best = d
			best_distance = travelled+length*t
			best_side = signf(ab.x*(point.y-closest.y)-ab.y*(point.x-closest.x))
		travelled += length
	return Vector3(best,best_distance,best_side)

static func trail_height(distance: float) -> float:
	var t := clampf(distance/TRAIL_LENGTH,0.0,1.0)
	# A long steady climb with shallow shelves; never a sudden step at the join.
	return .1 + 49.9*pow(smoothstep(0.0,1.0,t),.86) \
		+ 1.35*sin(distance*.041)*smoothstep(90.0,260.0,distance)*(1.0-smoothstep(610.0,TRAIL_LENGTH,distance))

static func sample_trail(distance: float) -> Vector2:
	var travelled := 0.0
	for i in range(TRAIL.size()-1):
		var a: Vector2 = TRAIL[i]
		var b: Vector2 = TRAIL[i+1]
		var length := a.distance_to(b)
		if distance <= travelled+length or i == TRAIL.size()-2:
			return a.lerp(b,clampf((distance-travelled)/maxf(length,.001),0.0,1.0))
		travelled += length
	return TRAIL.back()

static func trail_distance(x: float, z: float) -> float:
	return trail_info(x,z).x

# Combined walking route: the verified old-map approach followed by the
# valley trail. Along distance is continuous through the shared seam point.
static func route_info(x: float, z: float) -> Vector3:
	var point := Vector2(x,z)
	var best := INF
	var best_distance := 0.0
	var best_side := 0.0
	var travelled := 0.0
	var lines: Array = [APPROACH,TRAIL]
	for line_index in lines.size():
		var line: Array = lines[line_index]
		var first := 1 # only the shared endpoint repeats; its first leg does not
		for i in range(first,line.size()):
			var a: Vector2 = line[i-1]
			var b: Vector2 = line[i]
			var ab := b-a
			var length := ab.length()
			if length <= .001:
				continue
			var t := clampf((point-a).dot(ab)/(length*length),0.0,1.0)
			var closest := a+ab*t
			var d := point.distance_to(closest)
			if d < best:
				best = d
				best_distance = travelled+length*t
				best_side = signf(ab.x*(point.y-closest.y)-ab.y*(point.x-closest.x))
			travelled += length
	return Vector3(best,best_distance,best_side)

static func sample_route(distance: float) -> Vector2:
	var travelled := 0.0
	var lines: Array = [APPROACH,TRAIL]
	for line_index in lines.size():
		var line: Array = lines[line_index]
		var first := 1
		for i in range(first,line.size()):
			var a: Vector2 = line[i-1]
			var b: Vector2 = line[i]
			var length := a.distance_to(b)
			if length <= .001:
				continue
			if distance <= travelled+length:
				return a.lerp(b,clampf((distance-travelled)/length,0.0,1.0))
			travelled += length
	return TRAIL.back()

static func route_length() -> float:
	return _length(APPROACH)+TRAIL_LENGTH

static func in_passage(p: Vector3) -> bool:
	if contains(p):
		return true
	if p.z > -480.0 or p.z < GameConst.MOUNTAIN_NORTH:
		return false
	return route_info(p.x,p.z).x < 42.0

static func on_trail(p: Vector3, margin: float) -> bool:
	var width := TRAIL_HALF_WIDTH + margin
	return Pass.distance_to_trail(p.x,p.z) < width or (p.x > REFUGE.x-width and trail_distance(p.x,p.z) < width)

# Vegetation clearance for the visible walking corridor in the old map. The
# mouth opens like a small forest junction, then narrows into the ordinary
# footpath instead of looking like a cleared straight line.
static func route_clearance_width(distance: float) -> float:
	return lerpf(7.2,3.25,smoothstep(28.0,92.0,distance))

static func route_clears_vegetation(pos: Vector3) -> bool:
	if pos.z > -230.0 or pos.z < GameConst.MOUNTAIN_NORTH - 12.0:
		return false
	var info := route_info(pos.x,pos.z)
	return info.x < route_clearance_width(info.y)

# Grass belongs on the widened shoulder of the junction; only the dirt ribbon
# itself stays bare. Returning a scale rather than a boolean lets the mouth be
# a living forest clearing instead of a bulldozed yellow patch.
static func route_grass_scale(pos: Vector3) -> float:
	if pos.x < -500.0:
		if Pass.mine_apron(pos.x,pos.z) or Pass.Airbase.cleared(pos.x,pos.z):
			return 0.0
		return smoothstep(1.25,3.25,Pass.distance_to_trail(pos.x,pos.z))
	if pos.z > -230.0 or pos.z < GameConst.NORTH_FAR:
		return 1.0
	var best_scale := smoothstep(1.25,3.25,Pass.High.trail_distance(pos.x,pos.z))
	if pos.z >= GameConst.MOUNTAIN_NORTH - 12.0:
		var info := route_info(pos.x,pos.z)
		var clearance := route_clearance_width(info.y)
		if info.x < clearance:
			var dirt_half := lerpf(3.15,1.20,smoothstep(0.0,42.0,info.y))
			if info.x < dirt_half+.20:
				best_scale = 0.0
			else:
				best_scale = lerpf(.38,.78,smoothstep(dirt_half+.20,clearance,info.x))
	var access := CoastTrail.info(pos.x,pos.z)
	var access_clearance := CoastTrail.clearance_width(access.y)
	if access.x < access_clearance:
		if access.x < 1.35:
			return 0.0
		best_scale = minf(best_scale,lerpf(.42,.82,smoothstep(1.35,access_clearance,access.x)))
	return best_scale

static func _lake_radius(angle: float) -> float:
	return 1.0+.11*sin(angle*3.0+1.7)+.065*sin(angle*7.0-.4)+.04*cos(angle*5.0+2.1)

static func lake_factor(x: float, z: float) -> float:
	var offset := (Vector2(x,z)-LAKE_CENTER)/LAKE_RADII
	return offset.length()/_lake_radius(offset.angle())

static func in_lake(x: float, z: float) -> bool:
	return lake_factor(x,z) < 1.0

static func lake_rim(angle: float) -> Vector2:
	return LAKE_CENTER+Vector2.from_angle(angle)*LAKE_RADII*_lake_radius(angle)

static func surface_y(x: float, z: float) -> float:
	var radius := lake_factor(x,z)
	if radius < 1.0:
		return LAKE_LEVEL
	var river := River.sample(Vector2(x,z))
	if not river.is_empty() and float(river.edge) < 0.0:
		return river.surface
	return LAKE_LEVEL if radius < 1.12 else -INF

static func ford_at(p: Vector3) -> bool:
	return River.ford_at(Vector2(p.x,p.z))

static func tree_transform(site: Vector4, variant: int) -> Transform3D:
	var rotation := fposmod(site.x*12.31+site.z*5.71,TAU)
	var basis := Basis(Vector3.UP,rotation)
	if variant < Trees.PINE:
		basis *= Basis(Vector3.RIGHT,-PI*.5)
	return Transform3D(basis.scaled(Vector3.ONE*site.w),Vector3(site.x,site.y,site.z))

static func helipad_near(goal: Vector3) -> Vector3:
	if Vector2(goal.x-Pass.High.OBSERVATORY.x,goal.z-Pass.High.OBSERVATORY.z).length_squared() < 86*86:
		return Pass.High.LANDING
	if Pass.Airbase.inside(goal.x,goal.z):
		return Pass.Airbase.VISITOR
	if Vector2(goal.x-Pass.MINE.x,goal.z-Pass.MINE.z).length() <= 78.0 or Pass.inside_gallery(goal):
		return Pass.LANDING
	var pad := Vector3(LANDING.x,0,LANDING.y)
	if contains(goal) and Vector2(goal.x-pad.x,goal.z-pad.z).length() <= 46.0:
		return pad
	return Vector3.INF

static func clearing_at(x: float, z: float, margin := 0.0) -> bool:
	var point := Vector2(x,z)
	return point.distance_to(REFUGE) < CLEARING_RADIUS+margin \
		or point.distance_to(LANDING) < CLEARING_RADIUS+margin or Pass.mine_apron(x,z,margin) \
		or Pass.Airbase.cleared(x,z,margin) or Pass.High.clearing(x,z,margin)

func height(x: float, z: float) -> float:
	if x < ORIGIN.x and not range_heights.is_empty():
		return _sample(range_heights,RANGE_NX,(x-RANGE_ORIGIN.x)/STEP,z)
	return _sample(heights,NX,(x-ORIGIN.x)/STEP,z)

static func _sample(grid: PackedFloat32Array, width: int, column: float, z: float) -> float:
	var u := clampf(column,0,width-1)
	var v := clampf((z-ORIGIN.y)/STEP,0,NZ-1)
	var ix := mini(floori(u),width-2)
	var iz := mini(floori(v),NZ-2)
	var i := iz*width+ix
	u -= ix
	v -= iz
	# HeightMapShape3D uses this diagonal; interpolation elsewhere would step
	# through the collision surface at sharp valley edges.
	if u+v <= 1.0:
		return grid[i]+u*(grid[i+1]-grid[i])+v*(grid[i+width]-grid[i])
	i += width+1
	return grid[i]+(1.0-u)*(grid[i-1]-grid[i])+(1.0-v)*(grid[i-width]-grid[i])

func depth(p: Vector3) -> float:
	if not contains(p) or p.x < ORIGIN.x:
		return 0.0
	var result := 0.0
	if in_lake(p.x,p.z):
		result = maxf(0.0,LAKE_LEVEL-height(p.x,p.z))
	var river := River.sample(Vector2(p.x,p.z))
	if not river.is_empty() and float(river.edge) < 0.0:
		result = maxf(result,maxf(0.0,float(river.surface)-height(p.x,p.z)))
	return result

func near_water(p: Vector3, margin: float) -> bool:
	if not contains(p):
		return false
	if depth(p) > 0.0:
		return true
	var river := River.sample(Vector2(p.x,p.z))
	if not river.is_empty() and float(river.edge) < margin:
		return true
	if margin <= 0.0:
		return false
	for i in 12:
		var q := p+Vector3.RIGHT.rotated(Vector3.UP,i*TAU/12.0)*margin
		if depth(q) > 0.0:
			return true
	return false

func current(p: Vector3) -> Vector3:
	if depth(p) <= .02:
		return Vector3.ZERO
	var river := River.sample(Vector2(p.x,p.z))
	if river.is_empty() or float(river.edge) >= 0.0:
		return Vector3.ZERO
	var axis: Vector2 = river.axis
	return Vector3(axis.x,0.0,axis.y)*(.22+.38*clampf(depth(p)/1.2,0.0,1.0))

func slope_at(x: float, z: float, span := 2.0) -> float:
	var dx := height(x+span,z)-height(x-span,z)
	var dz := height(x,z+span)-height(x,z-span)
	return Vector2(dx,dz).length()/(2.0*span)

func allows_cover(p: Vector3) -> bool:
	if not contains(p) or depth(p) > 0.0 or in_lake(p.x,p.z):
		return false
	if on_trail(p,-.18) or clearing_at(p.x,p.z,2.0) or CoastTrail.distance(p.x,p.z) < 1.27:
		return false
	return slope_at(p.x,p.z) < .82

# Trees stay out of the refuge and landing clearings, but those clearings are
# meadows rather than shaved clay. Only the hut pad and helicopter pad itself
# remain bare enough to read as maintained ground.
func allows_meadow_cover(p: Vector3) -> bool:
	if not contains(p) or depth(p) > 0.0 or in_lake(p.x,p.z) or Pass.mine_apron(p.x,p.z) or Pass.Airbase.cleared(p.x,p.z) or Pass.High.clearing(p.x,p.z):
		return false
	if on_trail(p,-.18) or CoastTrail.distance(p.x,p.z) < 1.27:
		return false
	var point := Vector2(p.x,p.z)
	if point.distance_to(REFUGE) < 10.5 or point.distance_to(LANDING) < 9.5:
		return false
	return slope_at(p.x,p.z) < .82

func install_floor(world: Node3D) -> void:
	_install_grid(world,"NorthValleyFloor",ORIGIN,NX,heights)
	if not range_heights.is_empty():
		_install_grid(world,"NorthRangeFloor",RANGE_ORIGIN,RANGE_NX,range_heights,Pass.CUT)
		var body := StaticBody3D.new()
		body.name = "NorthMine"
		body.position = Pass.MINE
		body.collision_mask = 0
		body.add_to_group("prop_collision")
		var shape := CollisionShape3D.new()
		shape.shape = mine_collision
		body.add_child(shape)
		world.add_child(body)

static func _install_grid(world: Node3D, label: String, origin: Vector2, width: int,
		grid: PackedFloat32Array, cut := Rect2()) -> void:
	assert(grid.size() == width*NZ)
	var body := StaticBody3D.new()
	body.name = label
	body.collision_mask = 3
	if cut.has_area():
		# Four patches sharing boundary samples. Godot Physics can hit NaN
		# hole vertices when computing normals even on a horizontal ray.
		var a := Vector2i((cut.position-origin)/STEP)
		var b := Vector2i((cut.end-origin)/STEP)
		_grid_patch(body,origin,width,grid.slice(0,(a.y+1)*width))
		_grid_patch(body,Vector2(origin.x,cut.end.y),width,grid.slice(b.y*width))
		for span in [Vector2i(0,a.x),Vector2i(b.x,width-1)]:
			var strip := PackedFloat32Array()
			for row in range(a.y,b.y+1):
				strip.append_array(grid.slice(row*width+span.x,row*width+span.y+1))
			_grid_patch(body,Vector2(origin.x+span.x*STEP,cut.position.y),span.y-span.x+1,strip)
	else:
		_grid_patch(body,origin,width,grid)
	world.add_child(body)

static func _grid_patch(body: StaticBody3D, origin: Vector2, width: int, grid: PackedFloat32Array) -> void:
	var surface := HeightMapShape3D.new()
	surface.map_width = width
	surface.map_depth = grid.size()/width
	surface.map_data = grid
	var shape := CollisionShape3D.new()
	shape.shape = surface
	shape.scale = Vector3(STEP,1,STEP)
	shape.position = Vector3(origin.x+(width-1)*STEP*.5,0,origin.y+(surface.map_depth-1)*STEP*.5)
	body.add_child(shape)

func tree_positions() -> Array:
	var result := []
	for sector: Dictionary in trees.values():
		for sites: PackedVector4Array in sector.values():
			for site: Vector4 in sites:
				result.append(Vector3(site.x,site.y,site.z))
	return result

# The outflow crosses the survey boundary at the ford and continues over
# RiverTerrain. Use one water line on both sides, not a box per section.
static func near_watercourse(p: Vector3, reach: float) -> bool:
	if p.x < ORIGIN.x or p.z < ORIGIN.y or p.z > River.POINTS[-1].z + River.BANK + reach:
		return false
	if lake_factor(p.x,p.z) < 1.12:
		return true
	var river := River.sample(Vector2(p.x,p.z))
	return not river.is_empty() and river.edge <= reach + .1

static func water_hit(origin: Vector3, end: Vector3) -> Vector3:
	if origin.y <= end.y:
		return Vector3.INF
	var steps := maxi(1,ceili(origin.distance_to(end)/(STEP*.25)))
	for i in range(1,steps+1):
		var p := origin.lerp(end,float(i)/steps)
		var level := surface_y(p.x,p.z)
		if not is_finite(level) or p.y > level+.001:
			continue
		# Refine the first submerged metre of the ray. Using its endpoint
		# instead can anchor a refill below the bed or past arm's reach.
		var a := origin.lerp(end,float(i-1)/steps)
		for j in 6:
			var mid := a.lerp(p,.5)
			if mid.y > surface_y(mid.x,mid.z):
				a = mid
			else:
				p = mid
		if absf(p.y-surface_y(p.x,p.z)) < .025:
			return p
	return Vector3.INF

func index_trees(world, server: bool) -> void:
	var trunks := []
	for sector: Dictionary in trees.values():
		for variant: int in sector:
			for site: Vector4 in sector[variant]:
				var xf := tree_transform(site,variant)
				world._register_batched_tree(variant,xf,true)
				world._alpine_forest.heights[xf.origin] = site.w*Trees.TOP[variant]
				if not server:
					trunks.append(xf.origin)
	world._alpine_forest.index_harvest(world)
	if not server:
		world._create_forest_collision(trunks)

func tree_blocked(world, p: Vector3, margin: float, origin: Vector2) -> bool:
	var first: Vector2i = world._tree_grid_key(p-Vector3.ONE*(1+absf(margin)))
	var last: Vector2i = world._tree_grid_key(p+Vector3.ONE*(1+absf(margin)))
	for x in range(first.x,last.x+1):
		for z in range(first.y,last.y+1):
			for tree in world._tree_grid.get(Vector2i(x,z),[]):
				var root: Vector3 = tree.pos
				var d := Vector2(root.x-p.x,root.z-p.z)
				if d.length() > maxf(.28,.56+margin) or world._felled_tree_positions.has(world._tree_mm_slot_key(root)):
					continue
				if not origin.is_finite() or d.length_squared() < origin.distance_squared_to(Vector2(root.x,root.z)):
					return true
	return false
