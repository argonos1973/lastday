extends Resource
## Immutable survey of the mountainous northern coast. The west column joins
## the first valley's eastern rim; the south row joins the flat northern apron;
## the irregular eastern edge hands swimmers and boats to the imported beach.
const FILE := "res://assets/models/environment/north_coast_terrain.res"
const Trees = preload("res://scripts/FlightTrees.gd")
const Coastland = preload("res://scripts/CoastLandscape.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")

const TILE := 256
const STEP := 4
const ROOT_SPACING := 3.45
# Same bit as EastCoast.BED_LAYER. It is repeated here because EastCoast's
# depth sampler already depends on this survey, so importing it back would cycle.
const BED_LAYER := 1 << 20
const ORIGIN := Vector2(GameConst.NORTH_EAST, GameConst.NORTH_FAR)
const END := Vector2(840.0, GameConst.MOUNTAIN_NORTH)
const NX := int((END.x - ORIGIN.x) / STEP) + 1
const NZ := int((END.y - ORIGIN.y) / STEP) + 1

@export var heights := PackedFloat32Array()
## Sector -> FlightTrees variant -> packed (root x, y, z, model scale).
@export var trees: Dictionary[Vector2i, Dictionary] = {}

static func inland_edge(z: float) -> float:
	return 488.0 + Coastland.shore_shift(z)

static func contains(p: Vector3) -> bool:
	return p.x >= ORIGIN.x and p.x <= END.x and p.z >= ORIGIN.y and p.z <= END.y \
		and p.x <= inland_edge(p.z)

static func survey_contains(p: Vector3) -> bool:
	return p.x >= ORIGIN.x and p.x <= END.x and p.z >= ORIGIN.y and p.z <= END.y

static func bounds() -> Rect2:
	return Rect2(ORIGIN, END - ORIGIN)

static func sector_key(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / TILE + .5), floori(z / TILE + .5))

static func tree_transform(site: Vector4, variant: int) -> Transform3D:
	var rotation := fposmod(site.x*12.31+site.z*5.71,TAU)
	var basis := Basis(Vector3.UP,rotation)
	if variant < Trees.PINE:
		basis *= Basis(Vector3.RIGHT,-PI*.5)
	return Transform3D(basis.scaled(Vector3.ONE*site.w),Vector3(site.x,site.y,site.z))

func height(x: float, z: float) -> float:
	var u := clampf((x-ORIGIN.x)/STEP,0,NX-1)
	var v := clampf((z-ORIGIN.y)/STEP,0,NZ-1)
	var ix := mini(floori(u),NX-2)
	var iz := mini(floori(v),NZ-2)
	var i := iz*NX+ix
	u -= ix
	v -= iz
	if u+v <= 1.0:
		return heights[i]+u*(heights[i+1]-heights[i])+v*(heights[i+NX]-heights[i])
	i += NX+1
	return heights[i]+(1.0-u)*(heights[i-1]-heights[i])+(1.0-v)*(heights[i-NX]-heights[i])

func depth(_p: Vector3) -> float:
	return 0.0

func current(_p: Vector3) -> Vector3:
	return Vector3.ZERO

func near_water(_p: Vector3, _margin: float) -> bool:
	return false

func slope_at(x: float, z: float, span := 2.0) -> float:
	var dx := height(x+span,z)-height(x-span,z)
	var dz := height(x,z+span)-height(x,z-span)
	return Vector2(dx,dz).length()/(2.0*span)

func allows_cover(p: Vector3) -> bool:
	return contains(p) and slope_at(p.x,p.z) < .88 and p.x < inland_edge(p.z)-4.0 		and CoastTrail.distance(p.x,p.z) >= 1.27

func allows_meadow_cover(p: Vector3) -> bool:
	return allows_cover(p)

func install_floor(world: Node3D) -> void:
	assert(heights.size() == NX*NZ)
	var body := StaticBody3D.new()
	body.name = "NorthCoastFloor"
	# Ordinary actors use layer 1; depth rays use the same heightfield instead
	# of the containment seabed below it.
	body.collision_layer = 1 | BED_LAYER
	body.collision_mask = 3
	var surface := HeightMapShape3D.new()
	surface.map_width = NX
	surface.map_depth = NZ
	surface.map_data = heights
	var shape := CollisionShape3D.new()
	shape.shape = surface
	shape.scale = Vector3(STEP,1,STEP)
	shape.position = Vector3(ORIGIN.x+(NX-1)*STEP*.5,0,ORIGIN.y+(NZ-1)*STEP*.5)
	body.add_child(shape)
	world.add_child(body)

func tree_positions() -> Array:
	var result := []
	for sector: Dictionary in trees.values():
		for sites: PackedVector4Array in sector.values():
			for site: Vector4 in sites:
				result.append(Vector3(site.x,site.y,site.z))
	return result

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
