extends SceneTree
## Run after BakeWestValley. The unused edge of its last tile continues the ridge.
const South = preload("res://scripts/SouthTerrain.gd")
const West = preload("res://scripts/WestTerrain.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Roads = South.Roads
const STEP := South.STEP
const BASIS := South.ORIGIN
const DESCENT := 534
const POOLS := [
	Vector4(-1280,3900,486,370),Vector4(-1736,3764,311,207),
	Vector4(-1868,4172,371,300),Vector4(-1340,4408,340,257),
	Vector4(-732,4236,410,271),Vector4(-604,3744,247,199),
	Vector4(-1040,3464,161,129),Vector4(-1968,3508,136,115),
]
var data := South.new()
var relief := FastNoiseLite.new()
var forest := FastNoiseLite.new()
var route := Roads.Grade.new(Roads.streets()+Roads.BACKROADS.map(Roads.Grade.curve),80)
var sedges := {}
var survey := Image.create_empty(South.NX,South.NZ,false,Image.FORMAT_RGBAF)

func _initialize() -> void:
	relief.seed = GameConst.WORLD_SEED+971
	relief.frequency = 1
	relief.fractal_octaves = 4
	forest.seed = GameConst.WORLD_SEED+1483
	forest.frequency = .008
	forest.fractal_octaves = 3
	var west: West = load(West.FILE)
	var edge: Image = load("res://assets/models/environment/west_surface.res").get_meta("cover")
	data.heights.resize(South.NX*South.NZ)
	# Placement consumes one continuous RNG stream. Plant on the original
	# survey, then cut the bends and refit only roots affected by the cut.
	var original := Roads.Grade.new(Roads.streets(false)+Roads.BACKROADS,80)
	_survey(west,edge,original)
	_plant()
	_survey(west,edge,route)
	_fold_foothills(west)
	_grass_strip()
	_fit_roots()
	_clear_tejeras()
	var surface := Resource.new()
	surface.set_meta("survey",survey)
	surface.set_meta("sedges",sedges)
	surface.set_meta("water",_water())
	var err := ResourceSaver.save(data,South.FILE,ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		err = ResourceSaver.save(surface,South.SURFACE,ResourceSaver.FLAG_COMPRESS)
	print("PLAINS bake=",error_string(err))
	quit(int(err != OK))

func _survey(west: West, edge: Image, layout: Roads.Grade) -> void:
	for ix in South.NX:
		var x := BASIS.x+ix*STEP
		var seam := west.height(x,BASIS.y) if x <= GameConst.WEST_SEAM else .1
		for iz in South.NZ:
			var z := BASIS.y+iz*STEP
			var section := layout.section(x,z)
			var h := _height(x,z,seam,section)
			data.heights[iz*South.NX+ix] = h
			var wet := clampf(.5+(South.WATER-h)*.20,0,1) if South.WETLAND.has_point(Vector2(x,z)) else 0.0
			var trees := _cover(x,z)
			if iz < 8 and ix < West.NX:
				trees = lerpf(edge.get_pixel(ix,West.LIVE_NZ-1).r,trees,smoothstep(0,8,iz))
			survey.set_pixel(ix,iz,Color(h,trees,minf(1,section.x/18.0),wet))
	print("PLAINS survey=",South.NX,"x",South.NZ)

func _grass_strip() -> void:
	# Grade the landing field after planting to keep the harvest IDs outside it.
	var centre := Roads.GRASS_RUNWAY
	var cell := Vector2i(((Vector2(centre.x,centre.z)-BASIS)/STEP).round())
	for x in range(cell.x-112,cell.x+113):
		for z in range(cell.y-18,cell.y+29):
			var point := BASIS+Vector2(x,z)*STEP
			var d := Roads.grass_clearance(point.x,point.y)
			if d >= 46:
				continue
			var weight := (1-smoothstep(2,46,d))*smoothstep(9,23,route.section(point.x,point.y).x)
			var mask := survey.get_pixel(x,z)
			mask.r = lerpf(mask.r,centre.y,weight)
			mask.g *= 1-weight
			data.heights[z*South.NX+x] = mask.r
			survey.set_pixel(x,z,mask)

func _fit_roots() -> void:
	for sector: Dictionary in data.trees.values():
		for trees: PackedVector4Array in sector.values():
			for i in range(trees.size()-1,-1,-1):
				var tree := trees[i]
				tree.y = data.height(tree.x,tree.z)
				if Roads.shoulder(Vector3(tree.x,tree.y,tree.z)) < 4 or Roads.grass_clearance(tree.x,tree.z) < 2 \
						or data.slope_at(tree.x,tree.z) > .84 \
						or (South.WETLAND.has_point(Vector2(tree.x,tree.z)) and tree.y < South.WATER+.86):
					trees.remove_at(i)
				else:
					trees[i] = tree
	_fit_bank(data.willows,.16,.86)
	for stand: PackedVector4Array in sedges.values():
		_fit_bank(stand,-.18,.62)

func _fit_bank(stand: PackedVector4Array, low: float, high: float) -> void:
	for i in range(stand.size()-1,-1,-1):
		var p := stand[i]
		var h := data.height(p.x,p.z)
		if h < South.WATER+low or h >= South.WATER+high or Roads.distance_to_road(Vector3(p.x,h,p.z)) < 7:
			stand.remove_at(i)
		else:
			p.y = h+.008
			stand[i] = p

func _height(x: float, z: float, seam: float, road: Vector2) -> float:
	if z == BASIS.y:
		return seam
	var s := z-BASIS.y
	var upland := 1.0-smoothstep(-4940,-2440,x)
	var broad := relief.get_noise_2d(x/640,z/640)
	var folds := relief.get_noise_2d(x/172,z/172)
	var fine := relief.get_noise_2d(x/46,z/46)
	var ridge := (1-absf(broad))*(1-absf(broad))
	var h := 12+upland*27+(8+upland*31)*broad+(6+upland*15)*folds+fine*(1.1+upland*3)
	h += (1-smoothstep(45,680,x-BASIS.x))*(44+72*ridge+28*folds)
	h += (1-smoothstep(10,520,South.END.y-z))*(21+43*ridge+22*folds)
	h = maxf(7,h)
	if South.WETLAND.grow(180).has_point(Vector2(x,z)):
		# Joined, scalloped basins and hummocks. Water is clipped by these
		# exact triangles, including along islands in the middle of the marsh.
		var d := INF
		for pool: Vector4 in POOLS:
			var oval := Vector2((x-pool.x)/pool.z,(z-pool.y)/pool.w)
			d = minf(d,(oval.length()-1)*pool.w)
		var lip := d+folds*91+fine*22
		var mud := clampf(.045*lip+fine*.64,-3.4,2.5)+South.WATER
		# Long, broken reed bars separate the lagoons. Preserve the shallows
		# around the outside and keep deeper winding channels between bars.
		if lip < -12:
			var bar := relief.get_noise_2d((x+.38*z)/128,z/342)
			var crest := South.WATER+.38+folds*1.37+fine*.72
			var drift := smoothstep(-.06,.32,bar+fine*.24)
			mud = lerpf(mud,crest,drift*smoothstep(12,62,-lip))
		h = lerpf(mud,h,smoothstep(36,164,lip))
	var yard := Roads.yard_distance(x,z)
	if yard < 138:
		var t := smoothstep(4,138,yard)
		h = lerpf(Roads.TOWN.y if z<3000 else Roads.FIELD.y,h,t)
	h = lerpf(h,.14+.27*folds, smoothstep(284,488,x))
	h = lerpf(seam,h,smoothstep(0,lerpf(145,DESCENT,1-smoothstep(-1300,-640,x)),s))
	if road.x < 72:
		# Fade back to the existing graded cut over the first few rows.
		var falloff := 1-smoothstep(9,64,road.x)
		h = lerpf(h,road.y,falloff*smoothstep(0,96,s))
	# Road interpolation can put the corners of a hut below the roadbed.
	# Level the service stops last, including the short drive to each porch.
	var stop := Roads.stop_near(x,z)
	if stop.is_finite():
		h = lerpf(stop.y,h,smoothstep(30,59,Vector2(x-stop.x,z-stop.z).length()))
	if South.WETLAND.has_point(Vector2(x,z)) and road.x < 72:
		for i in Roads.FISHING.size():
			var delta: Vector3 = Vector3(x,0,z)-Roads.FISHING[i]
			var along := delta.dot(Roads.INTO_WATER[i])
			if along <= 0 or along >= 68:
				continue
			var across := absf(delta.cross(Roads.INTO_WATER[i]).y)
			var bank := 5.5-.1*smoothstep(8,20,along)-clampf((along-20)*.2,0,2.1)
			var weight := (1-smoothstep(6,25+folds*9,across))*(1-smoothstep(36,68,along))
			h = lerpf(h,bank,weight*smoothstep(0,8,along))
	h = lerpf(h,.10,smoothstep(470,484,x))
	return snappedf(h,.01)

func _fold_foothills(west: West) -> void:
	# Continue the actual 2D folds past the join, then keep just the regional
	# rise. Extruding each 4 m sample down the whole descent creates parallel ribs.
	var apron := (West.NZ-West.LIVE_NZ)*STEP
	for ix in West.NX:
		var x := BASIS.x+ix*STEP
		var seam := west.height(x,BASIS.y)
		var ridge := 0.0
		for dx in range(-96,97,16):
			ridge += west.height(x+dx,BASIS.y)/13.0
		for iz in range(1,ceili(float(DESCENT)/STEP)):
			var z := BASIS.y+iz*STEP
			var section := route.section(x,z)
			if section.x <= 12:
				continue
			var folds := 16*relief.get_noise_2d(x/172,z/172)+4*relief.get_noise_2d(x/46,z/46)
			var shoulder := lerpf(west.height(x,z),ridge+folds,smoothstep(0,apron,z-BASIS.y))
			var weight := smoothstep(12,64,section.x)*(1-smoothstep(-940,GameConst.WEST_SEAM,x))
			var h := _height(x,z,lerpf(seam,shoulder,weight),section)
			data.heights[iz*South.NX+ix] = h
			var mask := survey.get_pixel(ix,iz)
			mask.r = h
			survey.set_pixel(ix,iz,mask)
	# Grade after planting so a steeper patch here never rerolls the rest of
	# the forest or the reed beds. Only the affected roots change elevation.
	var removed := 0
	for sector: Dictionary in data.trees.values():
		for trees: PackedVector4Array in sector.values():
			for i in range(trees.size()-1,-1,-1):
				var tree := trees[i]
				if tree.z > BASIS.y+DESCENT+STEP or tree.x > GameConst.WEST_SEAM:
					continue
				if data.slope_at(tree.x,tree.z) > .84:
					trees.remove_at(i)
					removed += 1
				else:
					tree.y = data.height(tree.x,tree.z)
					trees[i] = tree
	print("PLAINS steep roots removed=",removed)

func _clear_tejeras() -> void:
	# Grade the surveyed parcel AFTER planting. Skipping even one random
	# draw in _plant would relocate unrelated trees and saved harvests.
	var village := Roads.TEJERAS
	var lane := Roads.Grade.new([Roads.VILLAGE_LANE],32)
	for x in range(160,304,STEP):
		for z in range(1916,2032,STEP):
			var cell := Vector2i((Vector2(x,z)-BASIS)/STEP)
			var edge := Roads.terrace(x,z,village,Roads.GREEN)
			var shoulder := lane.section(x,z).x
			var apron := 1.0-smoothstep(0,18,edge)
			var drive := 1.0-smoothstep(7,20,shoulder)
			var influence := maxf(apron,drive)*smoothstep(7,15,route.section(x,z).x)
			if influence <= 0:
				continue
			var pixel := survey.get_pixelv(cell)
			var ramp := lerpf(Roads.TURN.y,village.y,smoothstep(174,199,x))
			pixel.r = snappedf(lerpf(pixel.r,ramp,influence),.01)
			pixel.g *= 1-influence
			pixel.b = minf(pixel.b,shoulder/18.0)
			data.heights[cell.y*South.NX+cell.x] = pixel.r
			survey.set_pixelv(cell,pixel)
	var removed := 0
	for key: Vector2i in data.trees:
		if (Vector2(key)*South.TILE-Vector2(village.x,village.z)).length() > 300:
			continue
		for stand: PackedVector4Array in data.trees[key].values():
			for i in range(stand.size()-1,-1,-1):
				var tree := stand[i]
				if absf(tree.x-village.x)>80 or absf(tree.z-village.z)>60:
					continue
				if Roads.terrace(tree.x,tree.z,village,Roads.GREEN) < 4 or lane.section(tree.x,tree.z).x < 10:
					stand.remove_at(i)
					removed += 1
				elif absf(tree.y-data.height(tree.x,tree.z))>.0001:
					tree.y = data.height(tree.x,tree.z)
					stand[i] = tree
	print("TEJERAS clearing=",removed)

func _cover(x: float, z: float) -> float:
	var cover := forest.get_noise_2d(x,z)+relief.get_noise_2d(x/414,z/414)*.39
	var thicket := smoothstep(-.21,.26,cover)
	var open := smoothstep(-3400,-2600,x)*smoothstep(1480,2150,z)
	return lerpf(.13+.87*thicket,.026+.91*thicket*thicket,open)

func _plant() -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED+8402
	var count := 0
	var reeds := 0
	var regions := [0,0,0,0]
	var bands := [0,0,0]
	# One jittered root per cell with a protected edge on both sides. No
	# all-world spacing dictionary and no close pairs across tile boundaries.
	for iz in range(int(BASIS.y)+4,int(South.END.y)-6,7):
		for ix in range(int(BASIS.x)+4,464,7):
			var x := ix+rng.randf_range(-1.74,1.74)
			var z := iz+rng.randf_range(-1.74,1.74)
			var mask := survey.get_pixel(roundi((x-BASIS.x)/STEP),roundi((z-BASIS.y)/STEP))
			if mask.b < .60 or Roads.yard_distance(x,z) < 10:
				continue
			var stop := Roads.stop_near(x,z)
			if stop.is_finite() and Vector2(x-stop.x,z-stop.z).length() < 33:
				continue
			var h := data.height(x,z)
			var key := Vector2i(roundi(x/South.TILE),roundi(z/South.TILE))
			if South.WETLAND.has_point(Vector2(x,z)) and _at_landing(x,z):
				continue
			if South.WETLAND.has_point(Vector2(x,z)) and h < South.WATER+.86:
				if h < South.WATER-.19:
					continue
				if h>South.WATER+.16 and rng.randf()<.065:
					data.willows.append(Vector4(x,h+.008,z,rng.randf_range(.72,1.25)))
					continue
				for j in rng.randi_range(3,9):
					var px := x+rng.randf_range(-2.8,2.8)
					var pz := z+rng.randf_range(-2.8,2.8)
					var py := data.height(px,pz)
					if py >= South.WATER-.18 and py < South.WATER+.62:
						sedges.get_or_add(key,PackedVector4Array()).append(Vector4(px,py+.008,pz,rng.randf_range(.58,1.38)))
						reeds += 1
				continue
			if rng.randf() >= mask.g*.55 or data.slope_at(x,z)>.84:
				continue
			var species := Trees.BIRCH if rng.randf()<.23 else Trees.FOREST
			var size := rng.randf_range(.81,1.35)
			if rng.randf() < .21+.62*smoothstep(22,83,h):
				species = Trees.PINE if rng.randf()<.62 else Trees.FIR
				size = rng.randf_range(6.8,14.8)
			data.trees.get_or_add(key,{}).get_or_add(species,PackedVector4Array()).append(Vector4(x,h,z,size))
			count += 1
			bands[int(h >= 25)+int(h >= 60)] += 1
			regions[int(x < -2600)+2*int(z > 3360)] += 1
	print("PLAINS stands=",data.trees.size()," roots=",count," NE/NW/SE/SW=",regions,
		" below25/25-60/above60=",bands," willow=",data.willows.size()," reeds=",reeds)

func _at_landing(x: float, z: float) -> bool:
	for i in Roads.FISHING.size():
		var delta := Vector3(x,0,z)-Roads.bank(i)
		if absf(delta.dot(Roads.INTO_WATER[i])) < 16 and absf(delta.cross(Roads.INTO_WATER[i]).y) < 8:
			return true
	return false

func _water() -> ArrayMesh:
	var vertices := PackedVector3Array()
	var indices := PackedInt32Array()
	var colors := PackedColorArray()
	var used := {}
	var first := Vector2i((South.WETLAND.position-BASIS)/STEP)
	var end := Vector2i((South.WETLAND.end-BASIS)/STEP)
	for iz in range(first.y,end.y):
		for ix in range(first.x,end.x):
			var a := iz*South.NX+ix
			var b := a+South.NX
			if minf(minf(data.heights[a],data.heights[a+1]),minf(data.heights[b],data.heights[b+1])) > South.WATER+.12:
				continue
			for k: int in [a,a+1,b,b,a+1,b+1]:
				if not used.has(k):
					used[k] = vertices.size()
					vertices.append(Vector3(BASIS.x+(k%South.NX)*STEP,South.WATER,BASIS.y+(k/South.NX)*STEP))
					colors.append(Color(.5,.5,clampf((South.WATER-data.heights[k])*.25,0,1),.5))
				indices.append(used[k])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var normals := PackedVector3Array()
	normals.resize(vertices.size())
	normals.fill(Vector3.UP)
	arrays[Mesh.ARRAY_NORMAL] = normals
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	print("PLAINS flooded triangles=",indices.size()/3)
	return mesh
