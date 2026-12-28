extends "res://tools/debug/ServerWorldRegression.gd"
## Offline surveys of the northern valley and the Valdebruma link. Terrain and vegetation are
## immutable: gameplay only loads the resource, so adding huts or actions
## never moves a saved tree or mushroom.

const North = preload("res://scripts/NorthTerrain.gd")
const NorthRiver = preload("res://scripts/NorthRiver.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const BakeMine = preload("res://tools/debug/BakeNorthMine.gd")
const RiverCourse = preload("res://scripts/RiverCourse.gd")
const RiverTerrain = preload("res://scripts/RiverTerrain.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Surface := "res://assets/models/environment/north_surface.res"

const APPROACH := North.APPROACH

var data := North.new()
var edge_heights := PackedFloat32Array()
var masks := Image.create_empty(North.TOTAL_NX,North.NZ,false,Image.FORMAT_RGB8)
var noise := FastNoiseLite.new()
var woodland := FastNoiseLite.new()
var occupied := {}
var planted := 0

class Mainland extends World:
	func _create_map() -> void:
		Coast.EastCoastDepth._north_coast = null
		await _create_mainland(true)
		_alpine_forest.scatter_pass(self,true)

func run() -> void:
	noise.seed = GameConst.WORLD_SEED + 907
	noise.frequency = 1.0
	noise.fractal_octaves = 5
	woodland.seed = GameConst.WORLD_SEED + 0xB01E
	woodland.frequency = .0065
	woodland.fractal_octaves = 4
	var world: World = await generate_world(Mainland.new())
	# The south row is a physical join with the live map, not a decorative
	# backdrop. Sample it before any future north resource can answer itself.
	edge_heights.resize(North.NX)
	for ix in North.NX:
		var x := North.ORIGIN.x+ix*North.STEP
		edge_heights[ix] = RiverTerrain.north_joint(x) if NorthRiver.in_outflow_plain(Vector3(x,0,GameConst.MOUNTAIN_NORTH)) \
			else world._get_ground_height(Vector3(x,0,GameConst.MOUNTAIN_NORTH+0.02))
	_seed_existing_wood(world)
	_grade_heights()
	_grade_range(world.west_terrain)
	_grade_trail()
	plant_woods()
	plant_approach_woods(world)
	plant_fruit()
	plant_mushrooms()
	var surface := Resource.new()
	surface.set_meta("cover",masks)
	surface.set_meta("water",_water_specs())
	surface.set_meta("sedges",_riverbanks(world))
	BakeMine.bake(data,surface)
	var err := ResourceSaver.save(data,North.FILE,ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		err = ResourceSaver.save(surface,Surface,ResourceSaver.FLAG_COMPRESS)
	var low := INF
	var high := -INF
	for grid: PackedFloat32Array in [data.heights,data.range_heights]:
		for h in grid:
			low = minf(low,h)
			high = maxf(high,h)
	print("NORTH survey=",North.TOTAL_NX,"x",North.NZ," heights=",snappedf(low,.01),"/",snappedf(high,.01),
		" trees=",planted," sectors=",data.trees.size()," mushrooms=",_mushroom_count()," fruit=",data.fruit_trees.size()," ",error_string(err))
	quit(int(err != OK))

func _n(x: float, z: float, span: float) -> float:
	return noise.get_noise_2d(x/span,z/span)

func _rim(x: float, z: float) -> float:
	var margin := minf(minf(x-North.ORIGIN.x,North.END.x-x),z-North.ORIGIN.y)
	var weight := 1.0-smoothstep(0.0,170.0,margin)
	return weight*(65.0+18.0*_n(x+420,z-170,96))

func _raw_height(x: float, z: float) -> float:
	var info := North.trail_info(x,z)
	var distance := info.x
	var along := info.y
	var floor_y := North.trail_height(along)
	var inward := GameConst.MOUNTAIN_NORTH-z
	var width := 84.0+22.0*_n(x-90,z+140,210)
	var outside := maxf(distance-width,0.0)
	# The valley cross-section is deliberately asymmetric: small noise can
	# make a spur, but it cannot close the walkable floor with a vertical wall.
	var valley := 4.8*(1.0-exp(-pow(distance/maxf(width,1.0),2.0)))
	# Saturating massif: the first slice has serious valley walls without
	# turning its outer corners into kilometre-high noise spikes.
	var walls := 115.0*pow(1.0-exp(-outside/265.0),1.25)
	var northness := smoothstep(80.0,620.0,inward)
	var crest := 1.0-absf(_n(x+330,z+180,360))
	walls += crest*crest*(4.0+18.0*northness)*smoothstep(8.0,120.0,outside)
	walls += _rim(x,z)
	var exposure := clampf(smoothstep(15.0,95.0,distance)+_rim(x,z)/130.0,0.0,1.0)
	var rough := _n(x,z,190)*5.0+_n(x+600,z-270,54)*2.3+_n(x-240,z+510,22)*.75
	var h := floor_y+valley+walls+rough*(.18+.82*exposure)

	# Irregular mountain lake. The bed meets the waterline just inside the
	# analytic shore, while the outer blend leaves a narrow beach shelf.
	var q := North.lake_factor(x,z)
	if q < 1.52:
		var bed := North.LAKE_LEVEL-4.2+4.36*pow(minf(q,1.15),2.65)
		h = lerpf(bed,h,smoothstep(1.08,1.52,q))

	# The foot route is a narrow bench cut into the slope, not a flat stripe.
	var route := 1.0-smoothstep(2.1,19.0,distance)
	h = lerpf(h,floor_y,route)

	# Refuge meadow and helicopter clearing share one gently sloped shelf.
	var clearing := minf(Vector2(x,z).distance_to(North.REFUGE),Vector2(x,z).distance_to(North.LANDING))
	var shelf := 1.0-smoothstep(18.0,48.0,clearing)
	h = lerpf(h,50.0+(z+1234.0)*.012,shelf*.94)

	if x < North.REFUGE.x:
		var pass_info := _pass_section(x,z)
		var opening := maxf(smoothstep(648,888,-x),1.0-smoothstep(7,82,pass_info.x))
		opening *= smoothstep(520,555,-x)*smoothstep(1.2,1.48,q)
		h = lerpf(h,_range_height(x,z,pass_info),opening)
	return h

# Closest point of the graded route, not the infinite line through its two
# ends. Crossfall is added outside the tread, so the pass can wind around
# spurs without introducing steps at the corners.
func _pass_section(x: float, z: float) -> Vector2:
	var best := INF
	var grade := 0.0
	var point := Vector2(x,z)
	for i in range(1,Pass.SPINE.size()):
		var a: Vector3 = Pass.SPINE[i-1]
		var b: Vector3 = Pass.SPINE[i]
		if x < b.x-320 or x > a.x+320:
			continue
		var axis := Vector2(b.x-a.x,b.z-a.z)
		var offset := point-Vector2(a.x,a.z)
		var t := clampf(offset.dot(axis)/axis.length_squared(),0,1)
		var d := (offset-t*axis).length_squared()
		if d < best:
			best = d
			grade = lerpf(a.y,b.y,t)
	return Vector2(sqrt(best),grade)

func _range_height(x: float, z: float, section: Vector2) -> float:
	var distance := section.x
	var rim := minf(x-North.RANGE_ORIGIN.x,z-North.RANGE_ORIGIN.y)
	var ridge := 1.0-absf(_n(x+220,z-67,295))
	var rough := _n(x,z,180)*7.0+_n(x+300,z,63)*2.8+_n(x-700,z,20)*.68
	var summit := 104.0+ridge*ridge*48+38.0*_n(x+45,z,580)+rough
	summit += (1.0-smoothstep(0.0,190.0,rim))*(54.0+_n(x,z,220)*14)
	var width := 55.0+_n(x+50,z,290)*23
	var meadow := section.y+(5.5+rough*.65)*smoothstep(5,width,distance)
	var h := lerpf(meadow,summit,smoothstep(width*.55,206.0+width*.6,distance))
	# The quarry bench ends under the back and sides of the portal spur.
	# Below this point there is a separate rail bed, not a graded surface road.
	var q := Vector2(x-Pass.MINE.x,z-Pass.MINE.z)
	if absf(q.x) < 112 and absf(q.y) < 144:
		var cut := maxf(absf(q.x)-Pass.PORTAL-8.0,Pass.CUT.position.y+North.STEP-z)
		var pit := maxf(cut,q.y-12.0)
		var pad := Vector2(x-Pass.LANDING.x,z-Pass.LANDING.z).length()
		h = lerpf(Pass.MINE.y,h,smoothstep(0,24,pit)*smoothstep(16,43,pad))
		var shoulder := (q+Vector2(0,54))/Vector2(106,86)
		var blend := (1.0-smoothstep(.53,1.0,shoulder.length()))*(1.0-smoothstep(-18,14,q.y))
		var crown := 24.0+rough+6.0*_n(x,z,24)
		h = lerpf(h,maxf(h,Pass.MINE.y+crown),blend*smoothstep(0,17,cut))
	return minf(h,232.0)

func _grade_range(west) -> void:
	data.range_heights.resize(North.RANGE_NX*North.NZ)
	for ix in North.RANGE_NX:
		var x := North.RANGE_ORIGIN.x+ix*North.STEP
		var edge: float = west.height(x,GameConst.MOUNTAIN_NORTH)
		for iz in North.NZ:
			var z := North.RANGE_ORIGIN.y+iz*North.STEP
			var section := _pass_section(x,z)
			var d := GameConst.MOUNTAIN_NORTH-z
			var seam := smoothstep(0,88,d)
			# Keep the whole first row exact. Blend out of the old survey
			# earlier on the dam track than on the adjacent forest slopes.
			var approach := 1.0-smoothstep(6,28,section.x)
			seam = lerpf(seam,smoothstep(0,18,d),approach)
			var h := lerpf(edge,_range_height(x,z,section),seam)
			if absf(x-Pass.Airbase.ORIGIN.x) < 140:
				h = Pass.Airbase.grade(x,z,h,section.x)
			h = Pass.High.grade(x,z,h)
			if ix == North.RANGE_NX-1:
				h = data.heights[iz*North.NX]
			data.range_heights[iz*North.RANGE_NX+ix] = snappedf(h,.01)
			var trail := minf(1.0,Pass.distance_to_trail(x,z)/11.0)
			if Pass.Airbase.cleared(x,z,5):
				trail *= .62
			masks.set_pixel(ix,iz,Color(_canopy(x,z,h),trail,0))

func _carve_outlet(x: float, z: float, h: float) -> float:
	# Cut after the approach blend: interpolating the bank across the mouth
	# used to fill the last bend and leave a dry sill in the middle of the ford.
	var river := NorthRiver.sample(Vector2(x,z))
	if river.is_empty() or river.edge > 38.0:
		return h
	var grade := NorthRiver.survey_height(river,h,_n(x,z,23))
	# A triangle straddling both contours otherwise cuts diagonally through
	# the two little spits at the mouth. Lift the tips, not the channel.
	var lake := North.lake_factor(x,z)
	if lake < 1.12:
		var tip := (1.0-smoothstep(.03,.11,absf(lake-1.0)))*(1.0-smoothstep(1,4,absf(river.edge)))
		return lerpf(minf(h,grade),grade,smoothstep(1.04,1.12,lake))+.42*tip
	if river.edge > NorthRiver.BANK:
		grade = lerpf(h,grade,smoothstep(2.0,7.0,North.trail_distance(x,z)))
	return grade

func _grade_heights() -> void:
	data.heights.resize(North.NX*North.NZ)
	for iz in North.NZ:
		var z := North.ORIGIN.y+iz*North.STEP
		var inward := GameConst.MOUNTAIN_NORTH-z
		var seam := smoothstep(0.0,88.0,inward)
		for ix in North.NX:
			var x := North.ORIGIN.x+ix*North.STEP
			var h := lerpf(edge_heights[ix],_raw_height(x,z),seam)
			if inward > 0.0:
				h = CoastTrail.bench(x,z,h)
				h = Pass.High.grade(x,z,h)
				h = _carve_outlet(x,z,h)
			data.heights[iz*North.NX+ix] = snappedf(h,.01)
	# Cover is visual only; gameplay reads the terrain and tree survey.
	for iz in North.NZ:
		var z := North.ORIGIN.y+iz*North.STEP
		for ix in North.NX:
			var x := North.ORIGIN.x+ix*North.STEP
			var h := data.heights[iz*North.NX+ix]
			var trail := minf(clampf(North.trail_distance(x,z)/13.0,0.0,1.0),CoastTrail.trail_factor(x,z))
			var wet := clampf(.5+(North.LAKE_LEVEL-h)*.22,0.0,1.0) if North.lake_factor(x,z) < 1.35 else 0.0
			var river_info := NorthRiver.sample(Vector2(x,z))
			if not river_info.is_empty() and float(river_info.edge) < NorthRiver.BANK:
				wet = maxf(wet,clampf(.5+(float(river_info.surface)-h)*.46,0,1))
			trail = minf(trail,Pass.distance_to_trail(x,z)/11.0)
			masks.set_pixel(ix+North.RANGE_NX-1,iz,Color(_canopy(x,z,h),trail,wet))

func _grade_trail() -> void:
	data.trail.clear()
	var steps := ceili(North.TRAIL_LENGTH/North.STEP)
	for i in range(steps+1):
		var d := minf(i*North.STEP,North.TRAIL_LENGTH)
		var xz := North.sample_trail(d)
		data.trail.append(Vector3(xz.x,data.height(xz.x,xz.y),xz.y))

func _lake_shore(x: float, z: float) -> bool:
	return North.lake_factor(x,z) < 1.35

func _canopy(x: float, z: float, h: float) -> float:
	if North.clearing_at(x,z,2.0) or North.on_trail(Vector3(x,h,z),1.4) or CoastTrail.distance(x,z) < 2.0 or (_lake_shore(x,z) and h < North.LAKE_LEVEL+.3):
		return 0.0
	var patch := woodland.get_noise_2d(x,z)+.36*_n(x+340,z-180,400)
	var wood := smoothstep(-.30,.28,patch)
	return clampf(.08+.92*wood,0.0,1.0)

func _seed_existing_wood(world: World) -> void:
	occupied.clear()
	for cell: Array in world._tree_grid.values():
		for entry: Dictionary in cell:
			var p: Vector3 = entry.pos
			if p.x > North.RANGE_ORIGIN.x-8 and p.x < world.MAP_EXTENT and p.z > GameConst.MOUNTAIN_NORTH and p.z < -470.0:
				_mark_root(p)
	for pump: Vector2 in Pass.PUMPS.values():
		_mark_root(Vector3(pump.x,0,pump.y))

func _root_cell(p: Vector3) -> Vector2i:
	return Vector2i(floori(p.x/4.0),floori(p.z/4.0))

func _mark_root(p: Vector3) -> void:
	var key := _root_cell(p)
	if not occupied.has(key):
		occupied[key] = []
	occupied[key].append(Vector2(p.x,p.z))

func _room_for_root(p: Vector3, spacing := North.ROOT_SPACING) -> bool:
	var key := _root_cell(p)
	for x in range(key.x-1,key.x+2):
		for z in range(key.y-1,key.y+2):
			for other: Vector2 in occupied.get(Vector2i(x,z),[]):
				if other.distance_squared_to(Vector2(p.x,p.z)) < spacing*spacing:
					return false
	return true

func _add_tree(key: Vector2i, variant: int, site: Vector4) -> void:
	if not data.trees.has(key):
		data.trees[key] = {}
	var sector: Dictionary = data.trees[key]
	if not sector.has(variant):
		sector[variant] = PackedVector4Array()
	sector[variant].append(site)
	_mark_root(Vector3(site.x,site.y,site.z))
	planted += 1

func _tree_rng(key: Vector2i, index: int, salt: int) -> RandomNumberGenerator:
	var rng := RandomNumberGenerator.new()
	rng.seed = int(hash(Vector3i(key.x,key.y,index))) ^ (GameConst.WORLD_SEED+salt)
	return rng

func _species(rng: RandomNumberGenerator, x: float, z: float, h: float, slope: float) -> int:
	var northness := smoothstep(-680.0,-1080.0,z)
	var broadleaf := lerpf(.42,.07,northness)*(1.0-smoothstep(52.0,82.0,h))
	if rng.randf() < broadleaf:
		return Trees.BIRCH if rng.randf() < .14 else Trees.FOREST
	var exposure := clampf(smoothstep(48.0,92.0,h)+slope*.55,0.0,1.0)
	if rng.randf() < exposure*.42:
		return Trees.WIND_PINE
	return Trees.FIR if rng.randf() < .57 else Trees.PINE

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

func plant_woods() -> void:
	# Exact 256 m sector ownership. The first tree has the same root on a
	# client, on the HP and after adding a building because this loop is baked.
	var first := North.sector_key(North.ORIGIN.x,North.ORIGIN.y)
	var end := North.sector_key(North.END.x,North.END.y)
	var keys := range(first.x,end.x)
	keys.append_array(range(first.x-North.RANGE_COLUMNS,first.x))
	# Keep the three original rows first so new sectors cannot reserve their roots.
	var rows := range(end.y-3,end.y) + range(first.y,end.y-3)
	var census := {}
	for keyx in keys:
		for keyz in rows:
			var key := Vector2i(keyx,keyz)
			var corner := Vector2(keyx*North.TILE,keyz*North.TILE)-Vector2.ONE*(North.TILE*.5)
			for i in 64*64:
				var rng := _tree_rng(key,i,31)
				var x := corner.x+(i%64+rng.randf())*4.0
				var z := corner.y+(i/64+rng.randf())*4.0
				if not North.contains(Vector3(x,0,z)):
					continue
				var h := data.height(x,z)
				if (_lake_shore(x,z) and h < North.LAKE_LEVEL+.42) or North.in_lake(x,z) or North.clearing_at(x,z,7.5) \
						or NorthRiver.vegetation_clearance(Vector2(x,z),2.5):
					continue
				if North.on_trail(Vector3(x,h,z),2.7) or CoastTrail.clears_vegetation(x,z) or not _room_for_root(Vector3(x,h,z)):
					continue
				var slope := data.slope_at(x,z)
				if slope > 1.05:
					continue
				var patch := woodland.get_noise_2d(x,z)+.34*_n(x+340,z-180,400)
				var grove := smoothstep(-.34,.30,patch)
				var density := .08+.42*grove
				if z < -1408 or x < -3968:
					density *= lerpf(.82,.41,smoothstep(98,184,h))
				if x >= North.ORIGIN.x and North.trail_distance(x,z) < 70.0 and h < 68.0:
					density += .10
				if rng.randf() >= density:
					continue
				var variant := _species(rng,x,z,h,slope)
				_add_tree(key,variant,Vector4(x,h,z,_tree_scale(variant,rng)))
				var band := Vector3i(int(x < -3968),int(z < -1408),floori(h/75))
				census[band] = census.get(band,0)+1
	print("NORTH FOREST (far west, high trail, 75m band) ",census)

func _approach_distance(x: float, z: float) -> float:
	var point := Vector2(x,z)
	var best := INF
	for i in range(APPROACH.size()-1):
		var a: Vector2 = APPROACH[i]
		var b: Vector2 = APPROACH[i+1]
		var ab := b-a
		var t := clampf((point-a).dot(ab)/maxf(ab.length_squared(),.001),0.0,1.0)
		best = minf(best,point.distance_to(a+ab*t))
	return best

func plant_approach_woods(world: World) -> void:
	# Fill only the verified empty apron. The western join already belongs to
	# Valdebruma's apron and the mainland forest resumes south of Z=-500.
	for keyx in range(-2,3):
		var key := Vector2i(keyx,-2)
		var corner := Vector2(keyx*North.TILE,-512)-Vector2.ONE*(North.TILE*.5)
		for i in 64*35:
			var rng := _tree_rng(key,i,177)
			var x := corner.x+(i%64+rng.randf())*4.0
			var z := -640.0+(i/64+rng.randf())*4.0
			if x < -world.MAP_EXTENT or x > 480.0 or z > -world.MAP_EXTENT:
				continue
			if NorthRiver.vegetation_clearance(Vector2(x,z)):
				continue
			if _approach_distance(x,z) < 4.1 or not _room_for_root(Vector3(x,0,z)):
				continue
			var pos := Vector3(x,0,z)
			pos.y = world._get_ground_height(pos)
			if world.get_river_depth_at(pos) > 0.0 or world._is_near_road(pos,2.8) or world._is_near_house(pos,4.0):
				continue
			var patch := woodland.get_noise_2d(x,z)+.25*_n(x+120,z-70,180)
			var density := .10+.24*smoothstep(-.30,.34,patch)
			if rng.randf() >= density:
				continue
			# Broadleaf first, conifers increasingly close to the threshold.
			var variant := Trees.FOREST
			var conifer := smoothstep(-515.0,-630.0,z)
			if rng.randf() < conifer*.58:
				variant = Trees.FIR if rng.randf() < .55 else Trees.PINE
			elif rng.randf() < .11:
				variant = Trees.BIRCH
			_add_tree(key,variant,Vector4(pos.x,pos.y,pos.z,_tree_scale(variant,rng)))

func plant_fruit() -> void:
	# A tiny abandoned orchard near the refuge plus escaped lower-valley trees.
	# These are food landmarks, not a second orchard system.
	var fixed := [
		Vector4(-548,-1218,0,1), Vector4(-492,-1206,0,0),
		Vector4(-550,-1258,0,0), Vector4(-464,-1224,0,1),
	]
	for item: Vector4 in fixed:
		var x: float = item.x
		var z: float = item.y
		if _room_for_root(Vector3(x,0,z),2.2):
			data.fruit_trees.append(Vector4(x,data.height(x,z),z,item.w))
			_mark_root(Vector3(x,0,z))
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED+0xF017
	var attempts := 0
	while data.fruit_trees.size() < 14 and attempts < 900:
		attempts += 1
		var x := rng.randf_range(-430.0,-80.0)
		var z := rng.randf_range(-1120.0,-700.0)
		var p := Vector3(x,0,z)
		var h := data.height(x,z)
		if h > 48.0 or (_lake_shore(x,z) and h < North.LAKE_LEVEL+1.1) or North.in_lake(x,z) or North.clearing_at(x,z,4.0) \
				or NorthRiver.vegetation_clearance(Vector2(x,z),1.6) \
				or North.on_trail(Vector3(x,h,z),2.7) or data.slope_at(x,z) > .65 or not _room_for_root(p,2.4):
			continue
		data.fruit_trees.append(Vector4(x,h,z,rng.randi()%2))
		_mark_root(p)
	# Remnants of the miners' orchards within reach of each water stop.
	for pump: Vector2 in Pass.PUMPS.values():
		var count := 0
		for i in 32:
			var spot := pump+Vector2.from_angle(i*2.4)*(8.0+.5*i)
			var p := Vector3(spot.x,data.height(spot.x,spot.y),spot.y)
			if North.clearing_at(p.x,p.z,3) or North.on_trail(p,3) or not _room_for_root(p) or data.slope_at(p.x,p.z) > .35:
				continue
			data.fruit_trees.append(Vector4(p.x,p.y,p.z,count%2))
			_mark_root(p)
			count += 1
			if count == 4:
				break

func plant_mushrooms() -> void:
	var used := {}
	for sector: Dictionary in data.trees.values():
		for variant: int in sector.keys():
			for tree: Vector4 in sector[variant]:
				var code := int(abs(hash(Vector2i(roundi(tree.x*10),roundi(tree.z*10)))))
				if code % 53 != 0:
					continue
				var rng := RandomNumberGenerator.new()
				rng.seed = code ^ GameConst.WORLD_SEED
				for j in rng.randi_range(1,2):
					var angle := rng.randf()*TAU
					var p := Vector3(tree.x+cos(angle)*rng.randf_range(.8,2.6),0,tree.z+sin(angle)*rng.randf_range(.8,2.6))
					if not North.contains(p) or North.in_lake(p.x,p.z) or North.clearing_at(p.x,p.z,1.0) or North.on_trail(p,.25) \
							or NorthRiver.vegetation_clearance(Vector2(p.x,p.z),.4):
						continue
					p.y = data.height(p.x,p.z)+.02
					if (_lake_shore(p.x,p.z) and p.y < North.LAKE_LEVEL+.3) or data.slope_at(p.x,p.z) > .8:
						continue
					var cell := North.forage_cell(p)
					var duplicate := false
					for q: Vector3 in used.get(cell,[]):
						if q.distance_squared_to(p) < 64.0:
							duplicate = true
							break
					if duplicate or (used.has(cell) and used[cell].size() >= 3):
						continue
					if not used.has(cell):
						used[cell] = []
					used[cell].append(p)
					if not data.mushrooms.has(cell):
						data.mushrooms[cell] = PackedVector3Array()
					data.mushrooms[cell].append(p)

func _mushroom_count() -> int:
	var total := 0
	for sites: PackedVector3Array in data.mushrooms.values():
		total += sites.size()
	return total

func _riverbanks(world: World) -> Dictionary:
	# The legacy scatter stops at Z=-490. Survey the missing banks only, and
	# do it after forage so a change in grass density never moves a tree.
	var sedges := {}
	for section: Dictionary in NorthRiver.segments():
		if section.a.z > -480:
			break
		var stations := ceili(Vector2(section.axis).length()/1.15)
		for i in stations:
			var f := (i+.5)/stations
			var metre := lerpf(section.along_a,section.along_b,f)
			if NorthRiver.BANK_OPENINGS.any(func(d): return absf(metre-d) < 3.5):
				continue
			var mid: Vector3 = section.a.lerp(section.b,f)
			var wing: Vector2 = (section.normal_a*section.wa).lerp(section.normal_b*section.wb,f)
			for side: int in [-1,1]:
				var edge := Vector2(mid.x,mid.z)+wing*side
				_plant_bank(world,sedges,edge,wing.normalized()*side)
	for i in 340:
		var angle := TAU*i/340
		var axis := North.lake_rim(angle+.01)-North.lake_rim(angle-.01)
		_plant_bank(world,sedges,North.lake_rim(angle),axis.orthogonal().normalized())
	var count := 0
	for sites: PackedVector4Array in sedges.values():
		count += sites.size()
	print("NORTH banks: ",data.willows.size()," willows, ",count," sedges in ",sedges.size()," sectors")
	return sedges

func _plant_bank(world: World, sedges: Dictionary, edge: Vector2, outward: Vector2) -> void:
	var grove := _n(edge.x+57,edge.y,17)
	if grove < -.22:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(edge) ^ (GameConst.WORLD_SEED+581)
	for i in roundi(6+5*grove):
		var willow := i == 0
		if willow and rng.randf() > .13:
			continue
		var offset := rng.randf_range(1.0,3.1) if willow else rng.randf_range(.36,4.5+grove*2)
		var q := edge+outward*offset+outward.orthogonal()*rng.randf_range(-.78,.78)
		var p := Vector3(q.x,0,q.y)
		if p.z >= -world.MAP_EXTENT*.98 or North.in_lake(p.x,p.z) or North.on_trail(p,1.35) \
				or North.route_clears_vegetation(p) or CoastTrail.clears_vegetation(p.x,p.z):
			continue
		var river := NorthRiver.sample(q)
		if not river.is_empty() and river.edge < (.85 if willow else .32):
			continue
		if not _room_for_root(p,1.4 if willow else .55):
			continue
		if North.contains(p):
			p.y = data.height(p.x,p.z)
			if data.depth(p) > 0 or data.slope_at(p.x,p.z) > .63:
				continue
		else:
			p.y = world._get_ground_height(p)
			if world.get_river_depth_at(p) > 0 or world._is_on_road(p):
				continue
		var scale := rng.randf_range(.71,1.18) if willow else rng.randf_range(.36,1.04)
		var site := Vector4(p.x,p.y+.008,p.z,scale)
		if willow:
			data.willows.append(site)
			_mark_root(p)
		else:
			sedges.get_or_add(North.sector_key(p.x,p.z),PackedVector4Array()).append(site)

func _water_specs() -> Array:
	var specs := [{"mesh":_water_mesh(),"origin":Vector3.ZERO,"lake":true,"name":"NorthLake"}]
	var northern := []
	for section: Dictionary in NorthRiver.segments():
		if section.center.z <= GameConst.MOUNTAIN_NORTH:
			northern.append(section)
	var index := 0
	for chunk: Dictionary in RiverCourse.water_chunks(northern,110.0,INF,data.depth):
		specs.append({"mesh":chunk.mesh,"origin":chunk.origin,"lake":false,"name":"NorthRiver%02d" % index})
		index += 1
	return specs

func _water_mesh() -> ArrayMesh:
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	const SEGMENTS := 128
	const RINGS := 18
	for ring in range(RINGS+1):
		var fraction := float(ring)/RINGS
		for segment in range(SEGMENTS+1):
			var angle := TAU*segment/SEGMENTS
			var point := North.LAKE_CENTER.lerp(North.lake_rim(angle),fraction)
			var x := point.x
			var z := point.y
			var depth := maxf(0.0,North.LAKE_LEVEL-data.height(x,z))
			vertices.append(Vector3(x,North.LAKE_LEVEL,z))
			normals.append(Vector3.UP)
			colors.append(Color(0,clampf(depth/4.0,0.0,1.0),clampf(depth/4.0,0.0,1.0),.5))
			uvs.append(Vector2(.5+cos(angle)*fraction*.5,.5+sin(angle)*fraction*.5))
	for ring in range(RINGS):
		for segment in range(SEGMENTS):
			var a := ring*(SEGMENTS+1)+segment
			var b := a+SEGMENTS+1
			indices.append_array([a,b,a+1,b,b+1,a+1])
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_TEX_UV] = uvs
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh
