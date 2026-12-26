extends SceneTree
## Offline survey. Joining the original apron does not consume any world RNG.
const West = preload("res://scripts/WestTerrain.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const Roads = preload("res://scripts/SouthRoutes.gd")
const Sites = preload("res://scripts/WestSites.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Surface := "res://assets/models/environment/west_surface.res"
const CLIFF_SURVEY := "res://outputs/Valle-Oeste/escarpes.json"
const ROOT_SPACING := West.ROOT_SPACING
const SPINE := [
	Vector3(-640,.1,-16), Vector3(-728,3,-16), Vector3(-872,17,35),
	Vector3(-1056,34,-42), Vector3(-1220,44,51), Vector3(-1332,41,145),
	Vector3(-1500,30,128), Vector3(-1692,24,228), Vector3(-1800,23,184),
	West.MILL, Vector3(-1896,23,184), Vector3(-2040,31,136),
	Vector3(-2180,39,246), Vector3(-2392,27,292), Vector3(-2512,19,370),
	Vector3(-2672,24,312), Vector3(-2932,27,470), West.JUNCTION,
	Vector3(-3204,42,454), Vector3(-3424,54,502), Vector3(-3540,53,420),
	West.POWER, Vector3(-3680,53,420), Vector3(-3840,61,482),
	Vector3(-3984,58,461), Vector3(-4212,68,574), Vector3(-4416,53,548),
	West.LANDING, Vector3(-4532,53,548), Vector3(-4736,62,635),
	Vector3(-4856,65,563), Vector3(-5056,56,498),
]
const HALL := West.HALL
# Eastward survey, x / half width / z. Leave a wide stilling basin below
# the dam, then narrow the course between the timber road and the north rim.
const CHANNEL := [
	Vector3(-3680,78,184), Vector3(-3568,60,176), Vector3(-3460,46,158),
	Vector3(-3310,44,99), Vector3(-3184,39,17), Vector3(-3056,35,33),
	Vector3(-2880,38,148), Vector3(-2740,41,205), Vector3(-2550,29,105),
	Vector3(-2420,21,41), Vector3(-2304,17,59), Vector3(-2220,22,83),
	Vector3(-2104,18,34), Vector3(-2012,12,16), Vector3(-1940,17,49),
	Vector3(-1872,20,84), Vector3(-1808,20,83), Vector3(-1708,16,51),
	Vector3(-1572,19,13), Vector3(-1416,13,52), Vector3(-1304,12,27),
	Vector3(-1232,11,-46), Vector3(-1096,15,-145), Vector3(-988,11,-134),
	Vector3(-884,13,-82), Vector3(-816,10,-96), Vector3(-732,9,-68),
	Vector3(-684,7,-34), Vector3(-660,5,-28), Vector3(-648,4,-28),
	Vector3(GameConst.WEST_SEAM,West.Course.PASS_RADIUS,West.Course.PASS_MOUTH.y),
]
# X, head over the main channel, Z, half width. The closely spaced pairs
# carve rock steps. Each final pool spills onto the original river grade.
const SPRINGS := [
	[Vector4(-1092,33,-320,5),Vector4(-1088,32.8,-308,7),Vector4(-1072,32,-284,3.5),
	 Vector4(-1064,31.4,-268,4),Vector4(-1084,29,-236,5),Vector4(-1080,28.8,-220,7),
	 Vector4(-1068,28.4,-200,4),Vector4(-1068,28,-192,5),Vector4(-1068,2,-188,5.8),
	 Vector4(-1072,1.7,-184,8),Vector4(-1076,.4,-176,5),Vector4(-1072,0,-168,6),
	 Vector4(-1072,0,-156,8)],
	[Vector4(-1400,55,-164,5),Vector4(-1396,53,-152,4),Vector4(-1376,51,-136,4),
	 Vector4(-1376,39,-132,4.5),Vector4(-1380,38.8,-124,6),Vector4(-1396,35,-104,3.4),
	 Vector4(-1404,33,-76,4),Vector4(-1392,32,-52,6),Vector4(-1384,31,-32,4),
	 Vector4(-1384,17,-28,4),Vector4(-1380,16.8,-16,7),Vector4(-1392,16,4,4),
	 Vector4(-1392,15.6,12,4.4),Vector4(-1392,3,16,5),Vector4(-1388,2.7,24,7),
	 Vector4(-1380,0,36,4),Vector4(-1380,0,44,6)],
	[Vector4(-2300,36,-152,4),Vector4(-2296,35.4,-140,6),Vector4(-2276,28,-120,3.5),
	 Vector4(-2280,26,-96,4),Vector4(-2296,25,-72,6),Vector4(-2292,24.8,-60,5),
	 Vector4(-2268,24,-32,4),Vector4(-2256,23.8,-8,6),Vector4(-2260,23.5,8,4.5),
	 Vector4(-2264,22,24,6),Vector4(-2264,3,28,6.4),Vector4(-2260,2.8,36,9),
	 Vector4(-2252,.8,48,4),Vector4(-2256,0,56,6),Vector4(-2256,0,64,9)],
]
var data := West.new()
var pines: Dictionary[Vector2i, PackedVector4Array] = {}
var noise := FastNoiseLite.new()
var foliage := West.woodland_noise()
var masks := Image.create_empty(West.NX, West.NZ, false, Image.FORMAT_RGB8)

func _initialize() -> void:
	call_deferred("_bake")

func _bake() -> void:
	noise.seed = GameConst.WORLD_SEED + 408
	noise.frequency = 1.0
	noise.fractal_octaves = 5
	data.heights.resize(West.NX * West.NZ)
	_grade_road()
	_grade_river()
	for iz in West.NZ:
		var z := West.ORIGIN.y + iz * West.STEP
		for ix in West.NX:
			var x := West.ORIGIN.x + ix * West.STEP
			var h := _terrain(x, z)
			data.heights[iz*West.NX+ix] = h
			var margin := data.track_distance(x, z)
			var wet := clampf(.5+(West.water_level(x,z)-h)*.20,0,1) if data.water_band(x,z) else 0.0
			masks.set_pixel(ix, iz, Color(_canopy(x,z,h,margin), clampf(margin / 14, 0, 1), wet))
	var count := _plant()
	count += _carve_tributaries()
	if "--scarp-survey" in OS.get_cmdline_user_args():
		_export_scarps()
		return
	await _survey_yards()
	var surface := Resource.new()
	surface.set_meta("cover", masks)
	surface.set_meta("water", _water())
	surface.set_meta("sedges", _riverbanks())
	count += _mixed_woods()
	count -= _clear_dam_trail()
	count -= _southern_pass()
	var err := ResourceSaver.save(data, West.FILE, ResourceSaver.FLAG_COMPRESS)
	if err == OK:
		err = ResourceSaver.save(surface, Surface, ResourceSaver.FLAG_COMPRESS)
	print("WEST survey=", West.NX, "x", West.NZ, " trees=", count, " tiles=", data.trees.size(), " ", error_string(err))
	quit(int(err != OK))

func _southern_pass() -> int:
	# Finish planting before grading the new branch. An extra clearing during
	# _plant would reroll every subsequent tree in the original world.
	var route := Roads.guide()
	for z in range(int(Roads.RESERVOIR.z)-2,int(GameConst.MOUNTAIN_SOUTH)+West.STEP,West.STEP):
		for x in range(-4412,-4120,West.STEP):
			var section := route.section(x,z)
			if section.x >= 64:
				continue
			var pixel := Vector2i((Vector2(x,z)-West.ORIGIN)/West.STEP)
			var i := pixel.y*West.NX+pixel.x
			var grade := smoothstep(Roads.RESERVOIR.z,Roads.RESERVOIR.z+25,z)*(1-smoothstep(9,64,section.x))
			data.heights[i] = lerpf(data.heights[i],section.y,grade)
			var mask := masks.get_pixelv(pixel)
			mask.g = minf(mask.g,section.x/18)
			mask.r *= smoothstep(6,18,section.x)
			masks.set_pixelv(pixel,mask)
	var removed := 0
	for key: Vector2i in data.trees:
		if key.y < 2 or absf(key.x*West.TILE+4268)>West.TILE:
			continue
		for variant: int in data.trees[key]:
			var sites: PackedVector4Array = data.trees[key][variant]
			for i in range(sites.size()-1,-1,-1):
				var site := sites[i]
				var d := route.section(site.x,site.z).x
				if d < 7:
					sites.remove_at(i)
					removed += 1
				elif d < 72:
					site.y = data.height(site.x,site.z)
					sites[i] = site
	for i in range(data.fruit_trees.size()-1,-1,-1):
		var site := data.fruit_trees[i]
		var d := route.section(site.x,site.z).x
		if d < 7:
			data.fruit_trees.remove_at(i)
		elif d < 72:
			site.y = data.height(site.x,site.z)
			data.fruit_trees[i] = site
	for patch: PackedVector3Array in data.mushrooms.values():
		for i in range(patch.size()-1,-1,-1):
			var d := route.section(patch[i].x,patch[i].z).x
			if d < 5:
				patch.remove_at(i)
			elif d < 72:
				patch[i].y = data.height(patch[i].x,patch[i].z)
	print("WEST reservoir pass cleared=",removed)
	return removed

func _clear_dam_trail() -> int:
	# Filter after all RNG draws, including forage: no old stand changes its
	# sequence or harvest identity when the trail is cut through this strip.
	var removed := 0
	for key: Vector2i in data.trees:
		if absf(key.x*West.TILE-Pass.ROAD.x) > West.TILE or key.y > 0:
			continue
		var sector: Dictionary = data.trees[key]
		for variant: int in sector:
			var kept := PackedVector4Array()
			for tree: Vector4 in sector[variant]:
				if tree.z < 8 and Pass.distance_to_trail(tree.x,tree.z) < 3.3:
					removed += 1
				else:
					kept.append(tree)
			sector[variant] = kept
	for i in range(data.fruit_trees.size()-1,-1,-1):
		var site := data.fruit_trees[i]
		if site.z < 8 and Pass.distance_to_trail(site.x,site.z) < 3.3:
			data.fruit_trees.remove_at(i)
	for cell in data.mushrooms:
		var patch := data.mushrooms[cell]
		for i in range(patch.size()-1,-1,-1):
			if patch[i].z < 8 and Pass.distance_to_trail(patch[i].x,patch[i].z) < 1.45:
				patch.remove_at(i)
	for z in range(int(GameConst.MOUNTAIN_NORTH),12,West.STEP):
		for x in range(int(Pass.ROAD.x)-31,int(Pass.ROAD.x)+32,West.STEP):
			var distance := Pass.distance_to_trail(x,z)
			if distance >= 8.0:
				continue
			var pixel := Vector2i((Vector2(x,z)-West.ORIGIN)/West.STEP)
			var mask := masks.get_pixelv(pixel)
			mask.g = minf(mask.g,distance/8.0)
			masks.set_pixelv(pixel,mask)
	print("WEST dam trail cleared=",removed)
	return removed

# The real Blender solids determine which cells are walkable, including the
# gaps between machines and the open doors. No physics scan at join time.
func _survey_yards() -> void:
	var stage := Node3D.new()
	root.add_child(stage)
	Sites.solids(stage, Sites.structures())
	await physics_frame
	await physics_frame
	var space := stage.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = .55
	capsule.height = 1.7
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = capsule
	probe.collision_mask = 1
	var half := West.YARD_RADIUS * West.YARD_SCALE
	for site: Vector3 in West.SITES + [West.HALL]:
		var map := Image.create_empty(half*2+1, half*2+1, false, Image.FORMAT_L8)
		for y in map.get_height():
			for x in map.get_width():
				var p := site + Vector3(x-half,0,y-half)/West.YARD_SCALE
				var h := data.height(p.x,p.z)
				probe.transform = Transform3D(Basis.IDENTITY, Vector3(p.x,h+1.04,p.z))
				if h < West.water_level(p.x)+.1 or not space.intersect_shape(probe,1).is_empty():
					map.set_pixel(x,y,Color.WHITE)
		data.yards[site] = map
	# The hull is kinematic. Sample only the built-up shore, not every
	# square metre of the reservoir. A roof under the keel remains passable.
	capsule.height = 2.95
	for area: Rect2i in [Rect2i(-3690,76,86,198),Rect2i(-4560,272,170,196),
			Rect2i(-1884,84,24,28),Rect2i(-3580,216,24,28)]:
		var origin := Vector3(area.position.x,0,area.position.y)
		var map := Image.create_empty(area.size.x*West.YARD_SCALE,area.size.y*West.YARD_SCALE,false,Image.FORMAT_L8)
		for y in map.get_height():
			for x in map.get_width():
				var p := origin + Vector3(x,0,y)/West.YARD_SCALE
				p.y = West.water_level(p.x,p.z) + 1.08
				probe.transform = Transform3D(Basis.IDENTITY, p)
				if not space.intersect_shape(probe,1).is_empty():
					map.set_pixel(x,y,Color.WHITE)
		data.hull_masks[origin] = map
	stage.free()

func _grade_river() -> void:
	var i := 0
	for x in range(int(West.DAM.x),int(GameConst.WEST_SEAM)+1,West.STEP):
		while x > CHANNEL[i+1].x:
			i += 1
		var a: Vector3 = CHANNEL[i]
		var b: Vector3 = CHANNEL[i+1]
		var point := a.cubic_interpolate(b,CHANNEL[maxi(i-1,0)],CHANNEL[mini(i+2,CHANNEL.size()-1)],
			inverse_lerp(a.x,b.x,x))
		data.river.append(Vector4(x,West.water_level(x+0.01),point.z,point.y))

func _grade_road() -> void:
	var segment := 0
	for i in range(int((GameConst.WEST_SEAM - West.ROAD_END) / West.STEP) + 1):
		var x := GameConst.WEST_SEAM - i * West.STEP
		while x < SPINE[segment+1].x:
			segment += 1
		var a: Vector3 = SPINE[segment]
		var b: Vector3 = SPINE[segment+1]
		var p := a.cubic_interpolate(b, SPINE[maxi(0,segment-1)], SPINE[mini(segment+2,SPINE.size()-1)],
			inverse_lerp(a.x, b.x, x))
		p.x = x
		data.road.append(p)

func _carve_tributaries() -> int:
	for path: Array in SPRINGS:
		var rows := PackedVector4Array()
		var segment := 0
		for z in range(int(path[0].z),int(path[-1].z)+West.STEP,West.STEP):
			while z > path[segment+1].z:
				segment += 1
			var a: Vector4 = path[segment]
			var b: Vector4 = path[segment+1]
			var section := a.lerp(b,inverse_lerp(a.z,b.z,z))
			# Width is measured across the stream. An oblique bend needs a
			# wider X cut or the survey diagonal can close the bed entirely.
			section.w *= Vector2(b.x-a.x,b.z-a.z).length() / (b.z-a.z)
			rows.append(section)
		data.tributaries.append(rows)
		for i in range(-3,rows.size()):
			var row := rows[maxi(i,0)]
			var z := row.z + mini(i,0)*West.STEP
			var iz := roundi((z-West.ORIGIN.y)/West.STEP)
			var cx := roundi((row.x-West.ORIGIN.x)/West.STEP)
			var blend := smoothstep(-4,-1,i)*smoothstep(0,10,rows[-1].z-z)
			var pool := smoothstep(4,8,row.w)
			for ix in range(cx-11,cx+12):
				var x := West.ORIGIN.x + ix*West.STEP
				var d := absf(x-row.x)-row.w
				var level := West.water_level(x) + row.y
				var grain := _n(x,z,13)
				var floor_y := level + maxf(-.72-pool*.91, d*.43+grain*.58)
				floor_y += smoothstep(1,9,d) * (1.7+grain*3.5)
				if i < 0:
					floor_y = maxf(floor_y,level+1.5)
				var index := iz*West.NX+ix
				# Let the old hillside interrupt the ledge outside the wet cut.
				var y := lerpf(data.heights[index],floor_y,blend*(1-smoothstep(2,23+9*grain,d)))
				if d > 1 and row.y > 0:
					var bank := level+minf(d,3)+grain
					y = lerpf(y,maxf(y,bank),1-smoothstep(10,27+9*grain,d))
				data.heights[index] = snappedf(y,.01)
				var mask := masks.get_pixel(ix,iz)
				mask.r *= smoothstep(.55,2.5,y-level)
				mask.b = clampf(.5+(level-y)*.2,0,1)
				masks.set_pixel(ix,iz,mask)
		for i in range(1,rows.size()):
			if rows[i-1].y-rows[i].y > 8:
				var foot := rows[i]
				foot.y += West.water_level(foot.x)
				data.cascades.append(foot)
	# Cut into the existing woodland, rather than shifting its seeded RNG
	# sequence (and every subsequent tree) when a bank moves by one metre.
	var removed := 0
	for key in pines:
		var sites := pines[key]
		for i in range(sites.size()-1,-1,-1):
			var site := sites[i]
			var h := data.height(site.x,site.z)
			if h <= data.surface_y(site.x,site.z)+1.1 or _on_rock(site.x,site.z) or absf(data.height(site.x+2,site.z)-h)>1.7 \
					or absf(data.height(site.x,site.z+2)-h)>1.7:
				sites.remove_at(i)
				removed += 1
			else:
				site.y = h
				sites[i] = site
	return _groves() - removed

func _export_scarps() -> void:
	# Supply Blender with the same local triangle grid as the physics server.
	var cliffs := []
	for pool in data.cascades:
		var grid := []
		for z in range(-12,13,West.STEP):
			var row := []
			for x in range(-32,33,West.STEP):
				row.append(data.height(pool.x+x,pool.z+z)-pool.y)
			grid.append(row)
		var top := data.surface_y(pool.x,pool.z-West.STEP)
		cliffs.append({"origin":[pool.x,pool.y,pool.z],"half_width":pool.w,"drop":top-pool.y,"grid":grid})
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(CLIFF_SURVEY.get_base_dir()))
	var file := FileAccess.open(CLIFF_SURVEY,FileAccess.WRITE)
	if file == null:
		push_error("Cannot write "+CLIFF_SURVEY)
		quit(1)
		return
	file.store_string(JSON.stringify(cliffs))
	print("WEST scarps=",cliffs.size()," ",CLIFF_SURVEY)
	quit()

func _on_rock(x: float, z: float) -> bool:
	for pool in data.cascades:
		if absf(x-pool.x) < 25 and absf(z-pool.z+1.5) < 5.5:
			return true
	return false

func _groves() -> int:
	var rng := RandomNumberGenerator.new()
	var planted := 0
	for pool in data.cascades:
		rng.seed = hash(pool)
		for side: float in [-1,1]:
			for j in 36:
				var x := pool.x+side*rng.randf_range(pool.w+2,26)
				var z := pool.z+rng.randf_range(-21,14)
				var h := data.height(x,z)
				if _on_rock(x,z) or h < data.surface_y(x,z)+1.2 or absf(data.height(x+1,z)-h) > .73 \
						or absf(data.height(x,z+1)-h) > .76:
					continue
				var key := Vector2i(floori(x/West.TILE+.5),floori(z/West.TILE+.5))
				var clear := true
				for tree in pines[key]:
					if Vector2(tree.x-x,tree.z-z).length_squared() < 14:
						clear = false
						break
				if clear:
					var scale := rng.randf_range(3.7,10.1)
					pines[key].append(Vector4(x,h,z,scale if rng.randf() < .53 else -scale))
					planted += 1
	return planted

func _n(x: float, z: float, span: float) -> float:
	return noise.get_noise_2d(x / span, z / span)

func _height_distance(p: Vector3, x: float, z: float) -> float:
	return Vector2(p.x - x, p.z - z).length()

func _terrain(x: float, z: float) -> float:
	var west := GameConst.WEST_SEAM - x
	var broad := _n(x,z,530)
	var folds := _n(x,z,182)
	var detail := _n(x,z,43)
	var ledges := _n(x,z,22) * .66
	var spine := 1.0 - absf(_n(x+140, z+260, 340))
	var rim := maxf(1.0-smoothstep(20,422,minf(z-West.ORIGIN.y,GameConst.MOUNTAIN_SOUTH-z)),
			1.0-smoothstep(40,360,x-West.ORIGIN.x))
	var hills := 20.0 + rim * 45.0 + 29.0 * broad + 15.0 * folds + spine * spine * 18
	hills += (smoothstep(.03,.76,folds) + rim * .4) * (spine * 35.0 + 8.0 * detail)
	var h := hills + detail * 2.5 + ledges
	# Raised headpond and a separate, much lower reach below the spillway.
	# The two planes meet only inside the masonry, not across a flat lake bed.
	var u := West.DAM.x - x
	var delta := absf(z - West.DAM.z)
	if u >= 0:
		var spread := smoothstep(0, 430, u)
		var middle := West.DAM.z + spread * (96*sin(u*.0054) - 59*sin(u*.0094))
		var width := 123 + spread * (160 + 44*sin(u*.0058) + 47*sin(u*.012))
		var off := absf(z-middle) + spread*(broad*66 + folds*35 + detail*12)
		var d := maxf(off-width, (u-1870)*.54 + pow(off/290.0,2)*150) + maxf(u-1930,0)*.42
		var bank := 49.0 + d * .29 + detail * 1.25 + ledges
		h = lerpf(maxf(15.0+folds*8+detail*2,bank), 55 + hills*.80 + 3*detail, smoothstep(4,140,d))
		# A granite spur breaks the long sight line down the flooded valley.
		h = maxf(h, 75.0 - Vector2((x+4864)*.49,z-52).length() * .55 + folds*6)
		var plaza := _height_distance(West.BELFRY,x,z)
		h = lerpf(h, 43.0 + (z-West.BELFRY.z)*.066, 1.0-smoothstep(84,190,plaza))
		if absf(x-West.LANDING.x) < 90 and z > 380 and z < West.LANDING.z:
			var ramp := lerpf(44.8, 53.0, smoothstep(380,525,z))
			h = lerpf(h, ramp, 1.0-smoothstep(8,68,absf(x-West.LANDING.x)))
	else:
		var section := data.section_at(x)
		var d := absf(z-section.z) - section.w
		var bank := d + (folds*.29 + detail*.13) * section.w * smoothstep(0,95,west)
		var bed := section.y + maxf(-minf(6.3, section.w*.21), bank*.29 + ledges*.6)
		var scarp := lerpf(38.0,108.0,smoothstep(14,51,section.w))
		h = lerpf(bed, maxf(h,section.y+6), smoothstep(3,scarp,d))
	# Both abutments meet dry land at deck height. The valley narrows
	# between them; the upper and lower basins have no dry bypass.
	if absf(u) < 230:
		var bank := lerpf(5,53,smoothstep(75,163,delta))
		bank += smoothstep(186,254,delta) * (11 + 17*folds)
		h = lerpf(h, bank, 1-smoothstep(18,196,absf(u)))
	if x <= West.JUNCTION.x and x >= HALL.x:
		var service := West.service_road(x)
		h = lerpf(h, service.y, 1-smoothstep(7,50,absf(z-service.z)))
	h = lerpf(h, HALL.y, 1-smoothstep(30,75,_height_distance(HALL,x,z)))
	var route := data.road_at(x)
	var dist := _height_distance(route,x,z)
	h = lerpf(h, route.y, 1-smoothstep(9,86,dist))
	for site: Vector3 in West.SITES:
		var d := _height_distance(site,x,z)
		h = lerpf(h, site.y, 1-smoothstep(46,92,d))
	if absf(u) < 84 and delta > 150:
		var landing := maxf(absf(u), maxf(168-delta, delta-209))
		h = lerpf(h, West.DAM.y, 1-smoothstep(12,56,landing))
	h = lerpf(.1,clampf(h,1,132),smoothstep(0,228,west))
	# Low ground at the mountain pass would flood the road if treated as
	# an infinite plane. Keep the banks above water until the dry apron.
	if x > -970:
		var section := data.section_at(x)
		var d := absf(z-section.z)-section.w
		var bottom := section.y + clampf(d*.39,-2.2,1.0)
		h = lerpf(h,bottom,(1-smoothstep(2,10,d))*smoothstep(-970,-850,x))
		if west < 20:
			h = lerpf(West.pass_height(z),h,smoothstep(0,20,west))
	# A clear throat on either side of the chamber. The adjacent bays
	# retain the full dam profile and the service road above.
	if x > West.DAM.x-64 and x < West.DAM.x+146:
		var d := absf(z-West.LOCK_Z)
		var cut := 1-smoothstep(10,42,d)
		h = lerpf(h,5.0,cut*smoothstep(-64,-16,-u)*(1-smoothstep(68,146,-u)))
	for pier: Vector3 in West.QUAYS:
		var upland := West.MILL if pier == West.MILL_QUAY else HALL
		if absf(x-pier.x) > 31 or z > upland.z:
			continue
		var dy := pier.y-.08
		var bank := lerpf(dy,upland.y,smoothstep(pier.z+2,upland.z-22,z))
		bank -= 3.2*(1-smoothstep(pier.z-12,pier.z,z))
		h = lerpf(h,bank,(1-smoothstep(5,31,absf(x-pier.x)))*smoothstep(pier.z-21,pier.z-9,z))
	return snappedf(h, .01)

func _clearing(x: float, z: float, h: float, dist: float) -> bool:
	if dist < 5.5 or (data.water_band(x,z) and h < West.water_level(x,z) + 1.1):
		return true
	if absf(x-West.DAM.x) < 69 and absf(z-West.DAM.z) < 225:
		return true
	if _height_distance(HALL,x,z) < 34 or _height_distance(West.BELFRY,x,z) < 122:
		return true
	for p: Vector3 in West.SITES:
		if _height_distance(p,x,z) < 42:
			return true
	return false

func _canopy(x: float, z: float, h: float, dist: float) -> float:
	if _clearing(x,z,h,dist):
		return 0.0
	var woodland := smoothstep(-.18,.35,foliage.get_noise_2d(x,z) + .36*_n(x+340,z-180,400))
	return (.05 + .95*woodland) * (1.0-smoothstep(75,112,h)) * smoothstep(5.5,18,dist)

func _plant() -> int:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED + 119
	var total := 0
	for row in West.ROWS:
		for column in West.COLUMNS:
			var corner := West.ORIGIN + Vector2(column, row) * West.TILE
			var key := Vector2i((corner+Vector2.ONE*128)/West.TILE)
			var sites := PackedVector4Array()
			for i in 32 * 32:
				var x := corner.x + (i%32)*8 + rng.randf_range(.95,7.05)
				var z := corner.y + (i/32)*8 + rng.randf_range(.95,7.05)
				if z > GameConst.MOUNTAIN_SOUTH-5:
					continue
				var h := data.height(x,z)
				var forest := _canopy(x,z,h,data.track_distance(x,z))
				if rng.randf() >= forest*.83 or absf(data.height(x+2,z)-h) > 1.7 or absf(data.height(x,z+2)-h) > 1.7:
					continue
				var scale := rng.randf_range(4.4,11.4) * lerpf(.77,1.25,forest)
				sites.append(Vector4(x,h,z,scale if rng.randf() < .64 else -scale))
			pines[key] = sites
			total += sites.size()
	return total

func _mixed_woods() -> int:
	# Keep the first survey's RNG and roots intact, including the trees
	# beside the falls. Check spacing across sector boundaries as well.
	var occupied := {}
	for key in pines:
		var sector := {}
		for tree in pines[key]:
			var variant := Trees.PINE if tree.w > 0 else Trees.FIR
			tree.w = absf(tree.w)
			sector.get_or_add(variant,PackedVector4Array()).append(tree)
			_reserve(occupied,Vector2(tree.x,tree.z))
		data.trees[key] = sector
	for bush in data.willows:
		_reserve(occupied,Vector2(bush.x,bush.z))
	var rng := RandomNumberGenerator.new()
	var planted := 0
	for key in pines:
		rng.seed = hash(key) ^ GameConst.WORLD_SEED
		var corner := (Vector2(key) - Vector2.ONE*.5) * West.TILE
		var sector := data.trees[key]
		const SIDE := West.TILE / West.STEP
		for i in SIDE*SIDE:
			var x := corner.x + (i%SIDE + rng.randf())*West.STEP
			var z := corner.y + (i/SIDE + rng.randf())*West.STEP
			if z > GameConst.MOUNTAIN_SOUTH-5 or x > GameConst.WEST_SEAM-ROOT_SPACING:
				continue
			var h := data.height(x,z)
			var dist := data.track_distance(x,z)
			if _clearing(x,z,h,dist) or _on_rock(x,z) or h < data.surface_y(x,z)+1.5:
				continue
			# The footpath turns off the graded ramp to meet the pier, eight
			# metres to the west of the road centre.
			if absf(x-West.PIER.x) < 6 and z >= West.PIER.z-6 and z <= West.LANDING.z:
				continue
			# Broad stands with irregular clearings and a broken treeline.
			var patch := foliage.get_noise_2d(x,z) + .38*_n(x-200,z+190,35)
			var cover := smoothstep(-.54,.16,patch)
			var density := (.09+.64*cover) * (1.0-smoothstep(85,125,h)) * smoothstep(5.5,10,dist)
			if rng.randf() >= density:
				continue
			var rise := Vector2(data.height(x+2,z)-h,data.height(x,z+2)-h).length()
			if rise > 1.85 or not _room_for_root(occupied,Vector2(x,z)):
				continue
			var exposure := smoothstep(54,111,h+rise*9)
			var variant := Trees.FOREST
			var scale := lerpf(.78,1.45,pow(rng.randf(),.65))
			if rng.randf() < lerpf(.05,.78,exposure):
				variant = Trees.WIND_PINE
				scale = rng.randf_range(7.2,13.8)*lerpf(1,.64,exposure)
			elif rng.randf() < Trees.BIRCH_WEIGHT:
				variant = Trees.BIRCH
			sector.get_or_add(variant,PackedVector4Array()).append(Vector4(x,h,z,scale))
			_reserve(occupied,Vector2(x,z))
			if variant == Trees.FOREST:
				_litter(Vector2(x,z),scale)
			planted += 1
	_forage(occupied)
	return planted

func _litter(root_xz: Vector2, scale: float) -> void:
	# Extend the floor's leaf mask beneath mature crowns. Green and blue
	# still describe the surveyed road and shore.
	var centre := (root_xz-West.ORIGIN)/West.STEP
	var radius := 8.0*scale/West.STEP
	for z in range(maxi(0,ceili(centre.y-radius)),mini(West.NZ,ceili(centre.y+radius))):
		for x in range(maxi(0,ceili(centre.x-radius)),mini(West.NX,ceili(centre.x+radius))):
			var mask := masks.get_pixel(x,z)
			var weight := 1.0-smoothstep(.5,radius,centre.distance_to(Vector2(x,z)))
			mask.r = maxf(mask.r,weight*smoothstep(.25,.53,mask.g))
			masks.set_pixel(x,z,mask)

func _reserve(occupied: Dictionary, root_xz: Vector2) -> void:
	occupied.get_or_add(Vector2i((root_xz/ROOT_SPACING).floor()),[]).append(root_xz)

func _room_for_root(occupied: Dictionary, root_xz: Vector2, spacing := ROOT_SPACING) -> bool:
	var cell := Vector2i((root_xz/ROOT_SPACING).floor())
	for x in range(cell.x-1,cell.x+2):
		for z in range(cell.y-1,cell.y+2):
			for other: Vector2 in occupied.get(Vector2i(x,z),[]):
				if other.distance_squared_to(root_xz) < spacing*spacing:
					return false
	return true

func _forage(occupied: Dictionary) -> void:
	# Survey food last. Neither a rejected mushroom nor a new orchard can
	# move a trunk, change a bank or advance the mainland loot stream.
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED + 612
	var orchards := [data.road_at(-709)+Vector3(0,0,12), West.MILL+Vector3(-18,0,16),
		West.HALL+Vector3(-17,0,25), West.POWER+Vector3(-19,0,17),
		West.LANDING+Vector3(-23,0,14), West.PIER+Vector3(19,0,32)]
	for plot: Vector3 in orchards:
		for i in 6:
			var x := plot.x + (i%3-1)*6.8 + rng.randf_range(-.85,.85)
			var z := plot.z + (i/3-.5)*7.0 + rng.randf_range(-.85,.85)
			_plant_fruit(occupied,x,z,i%2,true)
	# Escaped fruit trees in sunny gaps on the timber road and lower slopes.
	for x in range(int(GameConst.WEST_SEAM)-46,int(West.ROAD_END),-128):
		for side in [-1,1]:
			for i in 12:
				var p := data.road_at(x+rng.randf_range(-39,39))
				if _plant_fruit(occupied,p.x,p.z+side*rng.randf_range(8,19),rng.randi_range(0,1)):
					break
	for key in data.trees:
		rng.seed = hash(key) ^ (GameConst.WORLD_SEED + 612)
		var centre := Vector2(key)*West.TILE
		var placed := 0
		for i in 52:
			var p := centre + Vector2(rng.randf_range(-124,124),rng.randf_range(-124,124))
			if _plant_fruit(occupied,p.x,p.y,rng.randi_range(0,1)):
				placed += 1
				if placed == 2:
					break
	# Let walkers discover patches from the verge as well as under the canopy.
	for x in range(int(GameConst.WEST_SEAM)-18,int(West.ROAD_END),-22):
		var p := data.road_at(x+rng.randf_range(-8,8))
		_mushroom_patch(occupied,rng,p+Vector3.BACK*rng.randf_range(5,10)*(-1 if rng.randf()<.5 else 1))
	for tree in data.fruit_trees:
		_mushroom_patch(occupied,rng,Vector3(tree.x,tree.y,tree.z)+Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)*3.8)
	for key in data.trees:
		rng.seed = hash(key) ^ (GameConst.WORLD_SEED + 613)
		for sites: PackedVector4Array in data.trees[key].values():
			for tree in sites:
				if rng.randf() < .056:
					var offset := Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)*rng.randf_range(1.5,3.4)
					_mushroom_patch(occupied,rng,Vector3(tree.x,tree.y,tree.z)+offset)
	var count := 0
	for patch in data.mushrooms.values():
		count += patch.size()
	print("WEST fruit=",data.fruit_trees.size()," mushrooms=",count," cells=",data.mushrooms.size())

func _forage_clear(p: Vector3, margin: float) -> bool:
	if not West.contains(p) or p.z > GameConst.MOUNTAIN_SOUTH-10 or p.x < West.ORIGIN.x+12 \
			or p.z < West.ORIGIN.y+12 or p.x > GameConst.WEST_SEAM-6:
		return false
	if not data.allows_cover(p) or data.on_road(p,margin) or _on_rock(p.x,p.z) or West.in_lock(p):
		return false
	if absf(p.x-West.PIER.x)<5 and p.z >= West.PIER.z-6 and p.z <= West.LANDING.z:
		return false
	for site: Vector3 in West.SITES:
		if _height_distance(site+West.PAD,p.x,p.z) < 12+margin or _height_distance(site+Sites.PUMP,p.x,p.z) < 2+margin:
			return false
	for post in Sites.SIGNS:
		if Vector2(p.x,p.z).distance_to(post[1]) < 1.5+margin:
			return false
	for dir in [Vector3.RIGHT,Vector3.LEFT,Vector3.BACK,Vector3.FORWARD]:
		var q: Vector3 = p+dir*margin
		var h := data.height(q.x,q.z)
		if absf(h-p.y) > .44*margin or h < data.surface_y(q.x,q.z)+.2:
			return false
	return true

func _plant_fruit(occupied: Dictionary, x: float, z: float, kind: int, orchard := false) -> bool:
	var p := Vector3(x,data.height(x,z),z)
	if p.y > 80 or not _forage_clear(p,3.0) or not _room_for_root(occupied,Vector2(x,z)):
		return false
	if not orchard and _clearing(x,z,p.y,data.track_distance(x,z)):
		return false
	data.fruit_trees.append(Vector4(p.x,p.y,p.z,kind))
	_reserve(occupied,Vector2(x,z))
	return true

func _mushroom_patch(occupied: Dictionary, rng: RandomNumberGenerator, centre: Vector3) -> void:
	for i in rng.randi_range(1,3):
		var p := centre
		if i > 0:
			p += Vector3.RIGHT.rotated(Vector3.UP,rng.randf()*TAU)*rng.randf_range(1.3,2.4)
		p.y = data.height(p.x,p.z)
		if not _forage_clear(p,1.1) or not _room_for_root(occupied,Vector2(p.x,p.z),1.2):
			continue
		data.mushrooms.get_or_add(West.forage_cell(p),PackedVector3Array()).append(p)
		_reserve(occupied,Vector2(p.x,p.z))

func _riverbanks() -> Dictionary:
	# Follow the actual wet/dry contour, not a fixed offset from the channel.
	# Only the willow bushes are gameplay objects. Sedges belong to the client.
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED + 581
	var patches := {}
	for ix in West.NX:
		var x := West.ORIGIN.x + ix * West.STEP
		if absf(x-West.DAM.x) < 80:
			continue
		var line := West.water_level(x)
		for iz in West.NZ-1:
			var i := iz*West.NX + ix
			var a := data.heights[i]-line
			var b := data.heights[i+West.NX]-line
			var apron := x >= GameConst.WEST_SEAM - 4*West.STEP
			if (a > 0) == (b > 0) or absf(b-a) > 4.5:
				continue
			var z := West.ORIGIN.y + (iz+inverse_lerp(a,b,0))*West.STEP
			if not data.water_band(x,z) or z >= GameConst.MOUNTAIN_SOUTH-6:
				continue
			var patch := foliage.get_noise_2d(x*3,z*3)
			if patch < -.46 or rng.randf() < .10:
				continue
			for j in roundi(14+patch*12):
				var px := x+rng.randf_range(-2.35,2.35)
				var pz := z+signf(b-a)*rng.randf_range(.12,4.8)
				var p := Vector3(px,data.height(px,pz),pz)
				var rise := p.y-West.water_level(px)-data.tributary_at(px,pz).y
				# The bank drops again on the dry side of the narrow apron.
				if (rise < .025 and (not apron or data.water_band(px,pz))) or rise > 2.2 or not West.contains(p) or data.on_road(p,1.3) \
						or data.yard_blocked(p) or data.hull_blocked(p) or West.deck_height(p) != -INF:
					continue
				var height := rng.randf_range(.48,1.18)*lerpf(1,.6,smoothstep(.5,2,rise))
				if j == 0 and rise > .28 and rng.randf() < .48:
					data.willows.append(Vector4(px,p.y,pz,rng.randf_range(.7,1.28)))
				else:
					_sedge(patches,p,height)
	for rows in data.tributaries:
		for row in rows:
			if row.y <= 0 or absf(data.stream_tangent(row).y) > .65:
				continue
			for side: float in [-1,1]:
				for j in 16:
					var x := row.x + side*(row.w+rng.randf_range(-.35,4.2))
					var z := row.z + rng.randf_range(-2.1,2.1)
					var p := Vector3(x,data.height(x,z),z)
					var rise := p.y-data.surface_y(x,z)
					if rise < .06 or rise > 1.7 or _on_rock(x,z) or absf(data.height(x,z+1)-p.y) > .8:
						continue
					if j == 0 and rise > .35:
						data.willows.append(Vector4(x,p.y,z,rng.randf_range(.72,1.17)))
					else:
						_sedge(patches,p,rng.randf_range(.39,.95))
	print("WEST banks: ",data.willows.size()," willows, ",patches.size()," sedge sectors")
	return patches

func _sedge(patches: Dictionary, p: Vector3, height: float) -> void:
	var key := Vector2i(floori(p.x/West.TILE+.5),floori(p.z/West.TILE+.5))
	patches.get_or_add(key,PackedVector4Array()).append(Vector4(p.x,p.y,p.z,height))

func _stream_uvs(metres: PackedFloat32Array) -> Dictionary:
	var coords := {}
	for rows in data.tributaries:
		var mouth := rows[-1]
		for row in rows:
			if row.y <= 0:
				mouth = row
				break
		var along := metres[roundi((mouth.x-West.DAM.x)/West.STEP)]
		var across := mouth.z-data.section_at(mouth.x).z
		for i in range(rows.size()-1,-1,-1):
			var row := rows[i]
			if row.z > mouth.z:
				continue
			if i < rows.size()-1:
				var step := rows[i+1]-row
				along -= Vector3(step.x,step.y,step.z).length()
			coords[row] = Vector2(along,across)
	return coords

func _water() -> Array[ArrayMesh]:
	var surfaces: Array[ArrayMesh] = []
	# The first apron row starts at metre zero. Carry the same flow UVs
	# backward through the gorge, rather than restarting at every bend.
	var metres := PackedFloat32Array()
	metres.resize(data.river.size())
	for k in range(data.river.size()-2,-1,-1):
		var dz := data.river[k+1].z-data.river[k].z
		metres[k] = metres[k+1] - Vector2(West.STEP,dz).length()
	var stream_uvs := _stream_uvs(metres)
	for upper in [true,false]:
		var vertices := PackedVector3Array()
		var colors := PackedColorArray()
		var uv := PackedVector2Array()
		var across := PackedVector2Array()
		var indices := PackedInt32Array()
		var lookup := {}
		for z in West.NZ-1:
			for x in West.NX-1:
				var wx := West.ORIGIN.x + (x+.5)*West.STEP
				var wz := West.ORIGIN.y + (z+.5)*West.STEP
				if (West.water_level(wx,wz) == West.RESERVOIR) != upper:
					continue
				if wx >= West.UPPER_GATE and wx < West.LOWER_GATE and absf(wz-West.LOCK_Z) < 8:
					continue
				var tributary := data.tributary_at(wx,wz)
				if tributary.w == 0 and not data.water_band(wx,wz):
					continue
				var i := z*West.NX+x
				var j := i+West.NX
				var level := West.water_level(wx,wz)
				if tributary.w == 0 and minf(minf(data.heights[i],data.heights[i+1]),minf(data.heights[j],data.heights[j+1])) > level+.12:
					continue
				for k: int in [i,i+1,j,j,i+1,j+1]:
					if not lookup.has(k):
						lookup[k] = vertices.size()
						var vx := West.ORIGIN.x + (k%West.NX)*West.STEP
						var vz := West.ORIGIN.y + (k/West.NX)*West.STEP
						var row := data.tributary_at(vx,vz)
						var line := West.RESERVOIR if upper else West.water_level(maxf(vx,West.DAM.x+1))+row.y
						vertices.append(Vector3(vx,line,vz))
						var flow := Vector2.ZERO
						if not upper:
							flow = data.flow_axis(row,vx)
							var section := data.section_at(vx)
							var side := vz-section.z
							var coord := Vector2(metres[roundi((vx-West.DAM.x)/West.STEP)],side)
							var edge := side/section.w
							var rapids := 0.0
							if row.y > 0:
								var weight := smoothstep(0,1,row.y)
								var origin: Vector2 = stream_uvs[row]
								coord = coord.lerp(origin+Vector2(0,row.x-vx),weight)
								edge = lerpf(edge,(row.x-vx)/row.w,weight)
								rapids = weight*smoothstep(.12,.86,-data.stream_tangent(row).y)
							uv.append(Vector2(coord.x,clampf(.5+.5*edge,0,1)))
							across.append(Vector2(coord.y,rapids))
						colors.append(Color(.5+flow.x*.5,.5+flow.y*.5,clampf((line-data.heights[k])*.25,0,1),.5 if upper else 0))
					indices.append(lookup[k])
				if x == West.NX-2:
					# The downstream mesh has six intervals across this 8 m
					# section. Split the two survey edges so vertex waves and
					# interpolated draft agree, even when seen from the boat.
					indices.resize(indices.size()-3)
					var first: int = lookup[i+1]
					var last: int = lookup[j+1]
					var prev := first
					for n in range(1,4):
						var next := last
						if n < 3:
							next = vertices.size()
							var f := n/3.0
							vertices.append(vertices[first].lerp(vertices[last],f))
							# Land rises above the edge. Interpolating clamped
							# depth instead of height makes the shallows too deep.
							var flow := colors[first].lerp(colors[last],f)
							flow.b = data.depth(vertices[-1])*.25
							colors.append(flow)
							uv.append(uv[first].lerp(uv[last],f))
							across.append(across[first].lerp(across[last],f))
						indices.append_array([lookup[j],prev,next])
						prev = next
		var mesh := ArrayMesh.new()
		var a := []
		a.resize(Mesh.ARRAY_MAX)
		a[Mesh.ARRAY_VERTEX] = vertices
		a[Mesh.ARRAY_INDEX] = indices
		a[Mesh.ARRAY_COLOR] = colors
		if not upper:
			a[Mesh.ARRAY_TEX_UV] = uv
			a[Mesh.ARRAY_TEX_UV2] = across
		var normals := PackedVector3Array()
		normals.resize(vertices.size())
		normals.fill(Vector3.UP)
		a[Mesh.ARRAY_NORMAL] = normals
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, a)
		surfaces.append(mesh)
	return surfaces
