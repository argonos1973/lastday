extends Resource
## One immutable survey for feet, projectiles, flight, bot routes and rendering.
## Only the client creates textures or meshes. Distances are world metres.

const FILE := "res://assets/models/environment/west_terrain.res"
const Course = preload("res://scripts/RiverCourse.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const ORIGIN := Vector2(GameConst.MOUNTAIN_WEST, GameConst.MOUNTAIN_NORTH)
const TILE := 256
const STEP := 4
const ROOT_SPACING := 3.45
const FORAGE_CELL := 64.0
const MUSHROOM_PREFIX := "mushroom_west_"
const COLUMNS := int((GameConst.WEST_SEAM - ORIGIN.x) / TILE)
const ROWS := ceili((GameConst.MOUNTAIN_SOUTH - ORIGIN.y) / TILE)
const NX := COLUMNS * TILE / STEP + 1
const NZ := ROWS * TILE / STEP + 1
const PASS := Vector3(-474, .1, -10)
const STEPS := Vector3(-407, 18.45, -264)
const TRAIL := [
	Vector2(-379,-240), Vector2(-381,-227), Vector2(-381,-214), Vector2(-387,-192),
	Vector2(-444,-133), Vector2(-445,-122), Vector2(-452,-115), Vector2(-452,-101),
	Vector2(-458,-95), Vector2(-458,-85), Vector2(-465,-78), Vector2(-466,-32),
	Vector2(-472,-26), Vector2(-474,-10), Vector2(-508,-12), Vector2(-537,-16), Vector2(-640,-16),
]
const DAM := Vector3(-3680, 53, 184)
const RESERVOIR := 49.0
const TAILWATER := 10.5
const GRADE_START := -2480.0
const LOCK_Z := 112.0
const UPPER_GATE := DAM.x + 8.0
const LOWER_GATE := DAM.x + 40.0
const LOCK_WIDTH := 12.0
const MILL_QUAY := Vector3(-1872, 8.24, 108)
const HALL_QUAY := Vector3(-3568, 11.2, 240)
const QUAYS := [MILL_QUAY, HALL_QUAY]
const MILL := Vector3(-1840, 23, 184)
const HALL := Vector3(-3604, 14, 288)
const POWER := Vector3(-3600, 53, 420)
const LANDING := Vector3(-4480, 53, 548)
const PIER := Vector3(-4488, 49.68, 461)
const PORTS := {"west_mill": MILL_QUAY, "west_hall": HALL_QUAY, "west_village": PIER}
const SITES := [MILL, POWER, LANDING]
const BELFRY := Vector3(-4476, 43, 354)
const ROAD_END := -5056.0
const ROAD_WIDTH := 3.5
const JUNCTION := Vector3(-3100, 35, 419)
const PAD := Vector3(14, 0, 15)
const YARD_RADIUS := 46
const YARD_SCALE := 2

# X along the forest road and signed offset to an open verge. These clearings
# have food nearby and a walking route back to the pass, mill or reservoir.
const STARTS := [
	Vector2(-744,8), Vector2(-889,15), Vector2(-1197,-15), Vector2(-1328,-15),
	Vector2(-1464,7), Vector2(-1660,7), Vector2(-1846,15), Vector2(-2084,8),
	Vector2(-2392,11), Vector2(-2638,7), Vector2(-2927,11), Vector2(-3238,11),
	Vector2(-3436,11), Vector2(-3584,-15), Vector2(-3858,8), Vector2(-4050,7),
	Vector2(-4188,15), Vector2(-4378,8), Vector2(-4488,15), Vector2(-4764,8),
]
# Dry feet on the south bank, between the three hand pumps.
const DRINK_BANKS := [Vector2(-684,-26.18), Vector2(-1448,54.3), Vector2(-2736,244.56)]

@export var heights := PackedFloat32Array()
@export var road := PackedVector3Array()
## One downstream cross section per survey column: x, waterline, z, half width.
@export var river := PackedVector4Array()
## North-bank tributaries: centre X, head above the river, Z, half width.
## Rows are one survey step apart and run downhill towards positive Z.
@export var tributaries: Array[PackedVector4Array] = []
## Plunge pool (x, y, z, half width) and local origin of its rock face.
@export var cascades := PackedVector4Array()
## Sector -> FlightTrees variant -> packed (root x, y, z, model scale).
@export var trees: Dictionary[Vector2i, Dictionary] = {}
## Fruit roots include the species index. Mushrooms use smaller walking cells.
@export var fruit_trees := PackedVector4Array()
@export var mushrooms: Dictionary[Vector2i, PackedVector3Array] = {}
@export var willows := PackedVector4Array()
@export var yards: Dictionary[Vector3, Image] = {}
@export var hull_masks: Dictionary[Vector3, Image] = {}

static func contains(p: Vector3) -> bool:
	return p.x <= GameConst.WEST_SEAM and p.x >= ORIGIN.x and p.z >= ORIGIN.y and p.z <= GameConst.MOUNTAIN_SOUTH

static func woodland_noise() -> FastNoiseLite:
	var noise := FastNoiseLite.new()
	noise.seed = GameConst.WORLD_SEED + 590
	noise.frequency = .008
	noise.fractal_octaves = 3
	return noise

static func forage_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x/FORAGE_CELL), floori(p.z/FORAGE_CELL))

static func mushroom_id(p: Vector3) -> String:
	# Never renumber harvested patches when a different sector is rebaked.
	return MUSHROOM_PREFIX + "%d_%d" % [roundi(p.x*10),roundi(p.z*10)]

static func helipad_near(goal: Vector3) -> Vector3:
	for site: Vector3 in SITES:
		if goal.distance_squared_to(site) <= YARD_RADIUS * YARD_RADIUS:
			return site + PAD
	return Vector3.INF

static func water_level(x: float, z := INF) -> float:
	if x <= DAM.x or (x < UPPER_GATE and absf(z-LOCK_Z) < 8):
		return RESERVOIR
	return lerpf(TAILWATER, Course.PASS_LEVEL, clampf(inverse_lerp(GRADE_START, GameConst.WEST_SEAM, x),0,1))

## The metre grid on the old side and the 4 m survey share this section.
## Interpolate the rounded survey samples, not the continuous bank profile.
static func pass_height(z: float) -> float:
	var offset := absf(z-Course.PASS_MOUTH.y) / STEP
	var i := floori(offset)
	return lerpf(_pass_sample(i),_pass_sample(i+1),offset-i)

static func _pass_sample(i: int) -> float:
	if i == 0:
		return Course.PASS_LEVEL - Course.PASS_DEPTH
	var weight := 1.0-smoothstep(Course.PASS_RADIUS,Course.PASS_RADIUS+Course.BANK,i*STEP)
	return snappedf(lerpf(.1,(Course.PASS_LEVEL+.08)*weight,weight),.01)

func section_at(x: float) -> Vector4:
	var t := clampf((x-DAM.x)/STEP,0,river.size()-1)
	var i := mini(floori(t),river.size()-2)
	return river[i].lerp(river[i+1],t-i)

func water_band(x: float, z: float) -> bool:
	if x <= DAM.x + 112:
		return true
	if x >= GameConst.WEST_SEAM - 4*STEP:
		return absf(z-Course.PASS_MOUTH.y) <= Course.PASS_RADIUS
	var section := section_at(x)
	return absf(z-section.z) <= section.w + lerpf(12.0,2.0,smoothstep(-965,-870,x))

func tributary_at(x: float, z: float) -> Vector4:
	for rows in tributaries:
		if z < rows[0].z-STEP or z > rows[-1].z:
			continue
		# Extend to the first dry row so the source ends inside the bank.
		var t := maxf(0,(z-rows[0].z)/STEP)
		var i := mini(floori(t),rows.size()-2)
		var section := rows[i].lerp(rows[i+1],t-i)
		if absf(x-section.x) <= section.w + 3*STEP:
			return section
	return Vector4.ZERO

func surface_y(x: float, z: float) -> float:
	var stream := tributary_at(x,z)
	if stream.w == 0 and not water_band(x,z):
		return -INF
	# Each row adds a constant head to the main river's linear grade. This
	# matches both triangles of the surface exactly, even at a waterfall.
	return water_level(x,z) + stream.y

func stream_tangent(row: Vector4) -> Vector3:
	var a := tributary_at(row.x,row.z-STEP)
	var b := tributary_at(row.x,row.z+STEP)
	if a.w == 0: a = row
	if b.w == 0: b = row
	return Vector3(b.x-a.x,b.y-a.y,b.z-a.z).normalized()

func channel_axis(x: float) -> Vector2:
	return Vector2(STEP,section_at(x+STEP*.5).z-section_at(x-STEP*.5).z).normalized()

func flow_axis(row: Vector4, x: float) -> Vector2:
	var axis := channel_axis(x)
	if row.y <= 0:
		return axis
	var tangent := stream_tangent(row)
	return axis.lerp(Vector2(tangent.x,tangent.z).normalized(),smoothstep(0,1,row.y)).normalized()

static func in_lock(p: Vector3) -> bool:
	return p.x >= UPPER_GATE and p.x < LOWER_GATE and absf(p.z-LOCK_Z) < LOCK_WIDTH*.5

func depth(p: Vector3, chamber := TAILWATER) -> float:
	if not contains(p):
		return 0.0
	if on_dam(p.x,p.z) and absf(p.z-LOCK_Z) >= LOCK_WIDTH*.5:
		return 0.0
	var line := chamber if in_lock(p) else surface_y(p.x,p.z)
	if line == -INF:
		return 0.0
	return maxf(0, line - height(p.x, p.z))

## Each fall occupies the survey interval immediately upstream of its pool.
## The inclined sheet supports flow, but is not a bank even at the lip.
func on_fall(p: Vector3) -> bool:
	for foot in cascades:
		if p.z >= foot.z-STEP and p.z < foot.z and absf(p.x-foot.x) <= foot.w+3*STEP:
			return true
	return false

## Short camera trace. The grade is linear within each survey row, including
## the tributaries. Reject apparent crossings at the dam or a dry edge.
func water_hit(origin: Vector3, end: Vector3) -> Vector3:
	var steps := maxi(1,ceili(origin.distance_to(end)/(STEP*.25)))
	var a := origin
	var above := a.y-surface_y(a.x,a.z)
	for i in range(1,steps+1):
		var b := origin.lerp(end,float(i)/steps)
		var next := b.y-surface_y(b.x,b.z)
		if is_finite(above) and above > 0 and next <= 0:
			var p := a.lerp(b,above/(above-next))
			if not in_lock(p) and absf(p.y-surface_y(p.x,p.z)) < .08 and depth(p) > .02:
				return Vector3.INF if on_fall(p) else p
		a = b
		above = next
	return Vector3.INF

static func berth(dock: Vector3, side := 1.0) -> Vector3:
	var p := dock + (Vector3(side*3.2,0,-37.4) if dock == PIER else Vector3(side*3.9,0,-13.5))
	p.y = water_level(p.x,p.z)
	return p

static func deck_height(p: Vector3) -> float:
	for dock: Vector3 in [MILL_QUAY,HALL_QUAY,PIER]:
		var offset := p - dock
		if absf(offset.x) < 1.5 and offset.z <= 0 and offset.z >= (-30.0 if dock == PIER else -16.2):
			return dock.y
		if dock == PIER and absf(offset.x) < 6 and offset.z >= -34 and offset.z <= -30:
			return dock.y
	return -INF

func current(p: Vector3) -> Vector3:
	if p.x <= LOWER_GATE or depth(p) <= .02:
		return Vector3.ZERO
	var row := tributary_at(p.x,p.z)
	var flow := flow_axis(row,p.x)
	var speed := .25*smoothstep(LOWER_GATE,LOWER_GATE+80,p.x)
	if row.y > 0:
		speed = lerpf(speed,.38-stream_tangent(row).y,smoothstep(0,1,row.y))
	return Vector3(flow.x,0,flow.y) * speed

func river_audio_point(p: Vector3) -> Dictionary:
	var reach := section_at(p.x)
	var nearest := Vector3(reach.x,reach.y,clampf(p.z,reach.z-reach.w,reach.z+reach.w))
	for rows in tributaries:
		var i := clampi(roundi((p.z-rows[0].z)/STEP),0,rows.size()-1)
		var row := rows[i]
		var point := Vector3(row.x,water_level(row.x)+row.y,row.z)
		if point.distance_squared_to(p) < nearest.distance_squared_to(p):
			nearest = point
	return {"position":nearest, "distance":nearest.distance_to(p)}

func hull_blocked(p: Vector3) -> bool:
	# Pools above the lip have depth but no navigable connection uphill.
	if tributary_at(p.x,p.z).y > .15:
		return true
	if p.x > MILL_QUAY.x + 12 or p.x < PIER.x - 72:
		return false
	for origin in hull_masks:
		var mask := hull_masks[origin]
		var pixel := Vector2i(roundi((p.x-origin.x)*YARD_SCALE), roundi((p.z-origin.z)*YARD_SCALE))
		if pixel.x >= 0 and pixel.y >= 0 and pixel.x < mask.get_width() and pixel.y < mask.get_height():
			return mask.get_pixelv(pixel).r > .5
	return false

static func on_dam(x: float, z: float) -> bool:
	# The crown continues over the upstream mouth of the lock.
	return absf(x-DAM.x) < 5.8 and absf(z-DAM.z) <= 176

static func service_road(x: float) -> Vector3:
	var t := clampf(inverse_lerp(JUNCTION.x, HALL.x, x), 0.0, 1.0)
	return Vector3(x, lerpf(JUNCTION.y,HALL.y,smoothstep(0,1,t)),
		lerpf(JUNCTION.z,HALL.z,t) - 36.0*sin(t*PI))

static func yard_pixel(site: Vector3, p: Vector3) -> Vector2i:
	return Vector2i(roundi((p.x-site.x)*YARD_SCALE), roundi((p.z-site.z)*YARD_SCALE)) \
		+ Vector2i.ONE * (YARD_RADIUS*YARD_SCALE)

func yard_blocked(p: Vector3) -> bool:
	for site in yards:
		if absf(p.x-site.x) <= YARD_RADIUS and absf(p.z-site.z) <= YARD_RADIUS:
			return yards[site].get_pixelv(yard_pixel(site,p)).r > .5
	return false

func allows_cover(p: Vector3) -> bool:
	if on_dam(p.x,p.z) or on_road(p, -.22) or height(p.x,p.z) < surface_y(p.x,p.z)+.18:
		return false
	for site in yards:
		var local := Vector2(p.x-site.x,p.z-site.z)
		if maxf(absf(local.x),absf(local.y)) > YARD_RADIUS:
			continue
		if site != HALL and local.distance_to(Vector2(PAD.x,PAD.z)) < 9.0:
			return false
		if local.y < -8 and absf(local.x) < 24 or site == HALL and local.length() < 27.0:
			return false
		return not yard_blocked(p)
	return true

func near_water(p: Vector3, margin: float) -> bool:
	var wet := depth(p) > 0
	if is_zero_approx(margin) or wet != (margin < 0):
		return wet
	for i in 12:
		if (depth(p + Vector3.RIGHT.rotated(Vector3.UP, i*TAU/12) * margin) > 0) != wet:
			return not wet
	return wet

func height(x: float, z: float) -> float:
	var u := clampf((x - ORIGIN.x) / STEP, 0, NX - 1)
	var v := clampf((z - ORIGIN.y) / STEP, 0, NZ - 1)
	var ix := mini(floori(u), NX - 2)
	var iz := mini(floori(v), NZ - 2)
	var i := iz * NX + ix
	u -= ix
	v -= iz
	# HeightMapShape3D splits on the NE-SW diagonal, not a bilinear patch.
	if u + v <= 1:
		return heights[i] + u * (heights[i+1] - heights[i]) + v * (heights[i+NX] - heights[i])
	i += NX + 1
	return heights[i] + (1-u) * (heights[i-1] - heights[i]) + (1-v) * (heights[i-NX] - heights[i])

func install_floor(world: Node3D) -> void:
	assert(heights.size() == NX * NZ)
	var body := StaticBody3D.new()
	body.name = "WestValleyFloor"
	body.collision_mask = 3
	var surface := HeightMapShape3D.new()
	surface.map_width = NX
	surface.map_depth = NZ
	surface.map_data = heights
	var shape := CollisionShape3D.new()
	shape.shape = surface
	shape.scale = Vector3(STEP, 1, STEP)
	shape.position = Vector3(ORIGIN.x + (NX-1)*STEP*.5, 0, ORIGIN.y + (NZ-1)*STEP*.5)
	body.add_child(shape)
	world.add_child(body)

func road_at(x: float) -> Vector3:
	var t := clampf((GameConst.WEST_SEAM - x) / STEP, 0, road.size()-1)
	var i := mini(floori(t), road.size()-2)
	return road[i].lerp(road[i+1], t-i)

func survivor_starts() -> Array[Vector3]:
	var starts: Array[Vector3] = []
	for clearing: Vector2 in STARTS:
		var p := road_at(clearing.x) + Vector3.BACK * clearing.y
		p.y = height(p.x,p.z) + .4
		starts.append(p)
	return starts

func on_road(p: Vector3, margin: float) -> bool:
	if p.x < ROAD_END - margin or p.x > PASS.x + margin:
		return false
	if on_dam(p.x, p.z):
		return true
	if p.x > GameConst.WEST_SEAM:
		return absf(p.z - lerpf(PASS.z, road[0].z, clampf((PASS.x-p.x)/63.0,0,1))) < 1.45 + margin
	return track_distance(p.x,p.z) < ROAD_WIDTH + margin

func track_distance(x: float, z: float) -> float:
	var centre := road_at(x)
	var d := Vector2(centre.x-x,centre.z-z).length()
	if x <= JUNCTION.x and x >= HALL.x:
		d = minf(d, absf(z-service_road(x).z)*1.23)
	if z >= DAM.z-176 and z <= POWER.z:
		d = minf(d, absf(x-DAM.x))
	if z > 385 and z <= LANDING.z:
		d = minf(d, absf(x-LANDING.x)*1.4)
	for quay: Vector3 in QUAYS:
		if z >= quay.z and z <= (MILL.z if quay == MILL_QUAY else HALL.z):
			d = minf(d, absf(x-quay.x)*1.7)
	return d

static func tree_transform(site: Vector4, variant: int) -> Transform3D:
	var rotation := fposmod(site.x * 12.31 + site.z * 5.71, TAU)
	var basis := Basis(Vector3.UP, rotation)
	if variant < Trees.PINE:
		# The mainland pack is Z-up, unlike the normalised mountain meshes.
		basis *= Basis(Vector3.RIGHT, -PI*.5)
	return Transform3D(basis.scaled(Vector3.ONE * site.w), Vector3(site.x,site.y,site.z))

func index_trees(world, server: bool) -> void:
	# Compact positions are always available for an unattended bot flight.
	# World actions and regrowth keep their IDs even after a visual unload.
	var trunks := []
	for sector: Dictionary in trees.values():
		for variant: int in sector:
			# Infill must not claim an existing tree's rounded harvest ID.
			var infill := variant != Trees.PINE and variant != Trees.FIR
			for site: Vector4 in sector[variant]:
				var xf := tree_transform(site,variant)
				world._register_batched_tree(variant, xf, infill)
				world._alpine_forest.heights[xf.origin] = site.w * Trees.TOP[variant]
				if not server:
					trunks.append(xf.origin)
	world._alpine_forest.index_harvest(world)
	if not server:
		world._create_forest_collision(trunks)

func tree_blocked(world, p: Vector3, margin: float, origin: Vector2) -> bool:
	var first: Vector2i = world._tree_grid_key(p - Vector3.ONE * (1 + absf(margin)))
	var last: Vector2i = world._tree_grid_key(p + Vector3.ONE * (1 + absf(margin)))
	for x in range(first.x,last.x+1):
		for z in range(first.y,last.y+1):
			for tree in world._tree_grid.get(Vector2i(x,z), []):
				var root: Vector3 = tree.pos
				var d := Vector2(root.x-p.x,root.z-p.z)
				if d.length() > maxf(.28,.56 + margin) or world._felled_tree_positions.has(world._tree_mm_slot_key(root)):
					continue
				if not origin.is_finite() or d.length_squared() < origin.distance_squared_to(Vector2(root.x,root.z)):
					return true
	return false
