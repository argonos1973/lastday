extends SceneTree
## Offline survey of the mountainous coast east of the first northern valley.
## It is deliberately independent of world generation: the west edge is read
## from the immutable north survey, so rebaking cannot move mainland objects.
const North = preload("res://scripts/NorthTerrain.gd")
const Coast = preload("res://scripts/NorthCoastTerrain.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Surface := "res://assets/models/environment/north_coast_surface.res"

var data := Coast.new()
var west_edge := PackedFloat32Array()
var masks := Image.create_empty(Coast.NX,Coast.NZ,false,Image.FORMAT_RGB8)
var noise := FastNoiseLite.new()
var woodland := FastNoiseLite.new()
var occupied := {}
var planted := 0

func _init() -> void:
	noise.seed = GameConst.WORLD_SEED + 0xC0A571
	noise.frequency = 1.0
	noise.fractal_octaves = 5
	woodland.seed = GameConst.WORLD_SEED + 0xC0A57E
	woodland.frequency = .006
	woodland.fractal_octaves = 4
	var north: North = load(North.FILE)
	assert(north != null and north.heights.size() == North.NX*North.NZ)
	# The two immutable forests share one walking seam. Coastal candidates use
	# their own deterministic sequence, but trunks already baked into the first
	# valley also reserve their physical spacing on this side of the boundary.
	for tree_pos: Vector3 in north.tree_positions():
		if tree_pos.x > 350.0:
			_mark_root(tree_pos)
	west_edge.resize(Coast.NZ)
	for iz in Coast.NZ:
		var z := Coast.ORIGIN.y+iz*Coast.STEP
		west_edge[iz] = north.height(North.END.x,z)
	_grade()
	plant_woods()
	var surface := Resource.new()
	surface.set_meta("cover",masks)
	var err := ResourceSaver.save(data,Coast.FILE,ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		err = ResourceSaver.save(surface,Surface,ResourceSaver.FLAG_COMPRESS)
	var low := INF
	var high := -INF
	for h in data.heights:
		low = minf(low,h)
		high = maxf(high,h)
	print("NORTH_COAST survey=",Coast.NX,"x",Coast.NZ," heights=",snappedf(low,.01),"/",snappedf(high,.01),
		" trees=",planted," sectors=",data.trees.size()," ",error_string(err))
	quit(int(err != OK))

func _n(x: float, z: float, span: float) -> float:
	return noise.get_noise_2d(x/span,z/span)

const PROFILE_XS := [-12.0, -8.0, -3.0, 0.0, 4.0, 12.0, 26.0]
const PROFILE_HS := [-0.04, 0.11, 0.44, 0.56, -0.35, -2.0, -6.0]

func _shore_profile(u: float) -> float:
	var xl := u-500.0
	if xl <= PROFILE_XS[0]:
		return PROFILE_HS[0]
	for i in range(PROFILE_XS.size()-1):
		if xl <= PROFILE_XS[i+1]:
			var t: float = (xl-PROFILE_XS[i])/(PROFILE_XS[i+1]-PROFILE_XS[i])
			return lerpf(PROFILE_HS[i],PROFILE_HS[i+1],t)
	return PROFILE_HS[-1]

func _raw_height(x: float, z: float) -> float:
	var iz := clampi(roundi((z-Coast.ORIGIN.y)/Coast.STEP),0,Coast.NZ-1)
	var west := west_edge[iz]
	var edge := Coast.inland_edge(z)
	var width := maxf(60.0,edge-Coast.ORIGIN.x)
	var t := (x-Coast.ORIGIN.x)/width
	var land := clampf(t,0.0,1.0)
	# A long forested slope: high at the valley rim, then a convex descent to
	# the first inland column of the imported beach profile.
	var base := lerpf(west,-.04,pow(land,.76))
	var interior := sin(PI*land)
	var rough := _n(x,z,170)*(3.2+west*.035)+_n(x+510,z-260,52)*1.5
	var ridge := absf(_n(x-180,z+430,260))*(2.0+west*.022)
	var relief := smoothstep(0.0,28.0,GameConst.MOUNTAIN_NORTH-z)
	var h := base+(rough+ridge)*interior*relief
	# The imported beach owns the waterline. The rectangular survey follows
	# the same cross-shore profile below it, so swimming depth, collision and
	# the visible seabed never diverge inside the overlap.
	if t > 1.0:
		h = _shore_profile(x-(edge-488.0))
	elif z == GameConst.MOUNTAIN_NORTH:
		h = lerpf(west,-.04,clampf((x-500.0)/(edge-500.0),0,1))
	elif x > Coast.ORIGIN.x:
		var weight := smoothstep(0.0,9.0,edge-x)*smoothstep(0.0,12.0,x-Coast.ORIGIN.x)
		h = lerpf(h,CoastTrail.bench(x,z,h),weight)
		h = CoastTrail.High.grade(x,z,h)
	return h

func _grade() -> void:
	data.heights.resize(Coast.NX*Coast.NZ)
	for iz in Coast.NZ:
		var z := Coast.ORIGIN.y+iz*Coast.STEP
		for ix in Coast.NX:
			var x := Coast.ORIGIN.x+ix*Coast.STEP
			data.heights[iz*Coast.NX+ix] = snappedf(_raw_height(x,z),.01)
	for iz in Coast.NZ:
		var z := Coast.ORIGIN.y+iz*Coast.STEP
		for ix in Coast.NX:
			var x := Coast.ORIGIN.x+ix*Coast.STEP
			var h := data.heights[iz*Coast.NX+ix]
			var shore := clampf((x-Coast.inland_edge(z)+16.0)/16.0,0.0,1.0)
			masks.set_pixel(ix,iz,Color(_canopy(x,z,h),CoastTrail.trail_factor(x,z),shore*.35))

func _canopy(x: float, z: float, h: float) -> float:
	if x > Coast.inland_edge(z)-7.0 or h < .25 or CoastTrail.distance(x,z) < 2.0:
		return 0.0
	var patch := woodland.get_noise_2d(x,z)+.32*_n(x+300,z-180,390)
	return clampf(.08+.92*smoothstep(-.30,.28,patch),0.0,1.0)

func _root_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x/4.0),floori(p.z/4.0))

func _mark_root(p: Vector3) -> void:
	var key := _root_cell(p)
	if not occupied.has(key):
		occupied[key] = []
	occupied[key].append(Vector2(p.x,p.z))

func _room_for_root(p: Vector3, spacing := Coast.ROOT_SPACING) -> bool:
	var key := _root_cell(p)
	for x in range(key.x-1,key.x+2):
		for z in range(key.y-1,key.y+2):
			for other: Vector2 in occupied.get(Vector2i(x,z),[]):
				if other.distance_squared_to(Vector2(p.x,p.z)) < spacing*spacing:
					return false
	return true

func _tree_rng(xi: int, zi: int, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector2i(xi,zi))) ^ (GameConst.WORLD_SEED+salt)
	return rng

func _species(rng: RandomNumberGenerator, z: float, h: float, slope: float) -> int:
	var northness := smoothstep(-680.0,-1220.0,z)
	var broadleaf := lerpf(.36,.05,northness)*(1.0-smoothstep(48.0,86.0,h))
	if rng.randf() < broadleaf:
		return Trees.BIRCH if rng.randf() < .16 else Trees.FOREST
	var exposure := clampf(smoothstep(48.0,100.0,h)+slope*.55,0.0,1.0)
	if rng.randf() < exposure*.45:
		return Trees.WIND_PINE
	return Trees.FIR if rng.randf() < .58 else Trees.PINE

func _tree_scale(variant: int, rng: RandomNumberGenerator) -> float:
	match variant:
		Trees.FOREST:
			return rng.randf_range(.82,1.42)
		Trees.BIRCH:
			return rng.randf_range(.86,1.32)
		Trees.PINE:
			return rng.randf_range(5.2,11.6)
		Trees.WIND_PINE:
			return rng.randf_range(5.0,10.8)
		_:
			return rng.randf_range(5.6,12.4)

func _add_tree(variant: int, site: Vector4) -> void:
	var key := Coast.sector_key(site.x,site.z)
	if not data.trees.has(key):
		data.trees[key] = {}
	var sector: Dictionary = data.trees[key]
	if not sector.has(variant):
		sector[variant] = PackedVector4Array()
	sector[variant].append(site)
	_mark_root(Vector3(site.x,site.y,site.z))
	planted += 1

func plant_woods() -> void:
	var old_start := int((-1408.0-Coast.ORIGIN.y)/Coast.STEP)
	for zi: int in range(old_start,Coast.NZ)+range(0,old_start):
		for xi in range(int((Coast.END.x-Coast.ORIGIN.x)/4.0)+1):
			var rng := _tree_rng(xi,zi-old_start,619)
			var x := Coast.ORIGIN.x+xi*4.0+rng.randf()*4.0
			var z := Coast.ORIGIN.y+zi*4.0+rng.randf()*4.0
			var p := Vector3(x,0,z)
			if not Coast.contains(p) or x > Coast.inland_edge(z)-8.0:
				continue
			p.y = data.height(x,z)
			if p.y < .32 or data.slope_at(x,z) > 1.04 or CoastTrail.clears_vegetation(x,z) or not _room_for_root(p):
				continue
			var patch := woodland.get_noise_2d(x,z)+.34*_n(x+300,z-180,390)
			var density := .08+.40*smoothstep(-.34,.30,patch)
			# The southern coastal plain is more open; the high forest remains dense.
			density *= lerpf(.72,1.12,smoothstep(-660.0,-920.0,z))
			if rng.randf() >= density:
				continue
			var variant := _species(rng,z,p.y,data.slope_at(x,z))
			_add_tree(variant,Vector4(x,p.y,z,_tree_scale(variant,rng)))
