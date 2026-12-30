extends RefCounted
## Valle del Sur. All positions are in world X/Z. Both ends of the loop meet
## existing junctions on the south side of the city. The beach continues east.
const OLD_LIMIT := 900.0
# Open ground along the loop, between the original farm and meadow starts.
const STARTS := [
	Vector3(-41,.4,911), Vector3(57,.4,939), Vector3(118,.4,992),
	Vector3(-83,.4,1025), Vector3(-38,.4,1092), Vector3(107,.4,1074),
]
const ROAD := [
	Vector2(9,819.5), Vector2(8,852), Vector2(-26,898), Vector2(-98,927),
	Vector2(-120,987), Vector2(-77,1041), Vector2(-54,1090), Vector2(16,1110),
	Vector2(83,1088), Vector2(109,1041), Vector2(74,980), Vector2(65,912),
	Vector2(73,849), Vector2(73,819.5)
]
const HOMES := [
	{"pos":Vector3(-94,0,958), "w":11.4, "d":9.4, "h":4.35, "label":"Casa abandonada 11", "id":"house_11"},
	{"pos":Vector3(65,0,1031), "w":9.0, "d":7.5, "h":3.9, "label":"Casa abandonada 12", "id":"house_12"},
]
const HOLLOW_PEAKS := [Vector2i(-260,966), Vector2i(-216,1062)]
const BARNS := [Vector3(-68,0,950), Vector3(87,0,1024)]
const GROVES := [Vector2(-53,960), Vector2(33,1045)]
const ROW_SPACING := 6.2
const ORCHARD_RANGE := 320.0
const HALF_WIDTH := 3.5
const Heritage = preload("res://scripts/Heritage.gd")
const Grade = preload("res://scripts/RouteGrade.gd")
const DRIVES := [
	[Vector2(-119,975), Vector2(-105,974), Vector2(-89,976), Vector2(-76,975), Vector2(-71,973), Vector2(-68,968), Vector2(-68,959)],
	[Vector2(109,1046), Vector2(96,1047), Vector2(86,1045), Vector2(73,1046), Vector2(68,1044), Vector2(65,1041), Vector2(65,1035)],
	[Vector2(86,1045), Vector2(87,1040), Vector2(87,1033)],
	[Vector2(-94,975.4), Vector2(-95,969), Vector2(-94,963)]
]
# An open farming basin and two irregular spurs flanking the road. Only the
# distant rim uses the taller backdrop profile. No slope crosses a building.
const RIDGES := [
	[-434,981,76,58,22,17],[-348,1014,89,55,34,-32],[-260,966,66,43,19,32],
	[-216,1062,70,62,27,64],[-351,1121,103,54,30,18],[-464,1141,89,51,31,9],
	[-183,1159,89,49,20,-7],[-97,1178,66,44,21,4],[-44,1176,53,32,14,-14],
	[22,1179,56,40,25,0],[86,1171,57,38,19,12],[144,1168,63,41,22,-12],[214,1128,78,50,31,-31],[330,1152,77,54,28,8],
	[400,1150,62,54,30,22],[380,1049,73,54,25,48],[270,986,99,51,18,-12],
	[201,1060,61,44,12,-32],[430,949,40,31,18,8],[-9,992,32,28,5,20],
	[23,953,22,25,3,14],[-30,1034,23,17,3,34],
]
static var _paths: Array[PackedVector2Array] = []
static var _segments := {}
static var _canopy_material: ShaderMaterial
const CELL := 24

static func paths() -> Array[PackedVector2Array]:
	if not _paths.is_empty():
		return _paths
	var ring := PackedVector2Array()
	for i in range(ROAD.size()-1):
		var a: Vector2 = ROAD[i]
		var b: Vector2 = ROAD[i+1]
		var count := ceili(a.distance_to(b)/3.0)
		for j in count:
			ring.append(a.cubic_interpolate(b,ROAD[maxi(0,i-1)],ROAD[mini(ROAD.size()-1,i+2)],float(j)/count))
	ring.append(ROAD.back())
	_paths.append(ring)
	for drive: Array in DRIVES:
		_paths.append(PackedVector2Array(Grade.fillets(drive,3.4)))
	# Short, pre-indexed segments for the vegetation and route queries.
	for i in _paths.size():
		var line := _paths[i]
		for j in range(line.size()-1):
			var a := line[j]
			var b := line[j+1]
			var lo := Vector2i((a.min(b)/CELL).floor())
			var hi := Vector2i((a.max(b)/CELL).floor())
			for x in range(lo.x,hi.x+1):
				for z in range(lo.y,hi.y+1):
					var key := Vector2i(x,z)
					if not _segments.has(key):
						_segments[key] = []
					_segments[key].append([a,b,HALF_WIDTH if i==0 else 1.65])
	return _paths

static func on_road(pos: Vector3, margin: float) -> bool:
	if pos.z < 815.0-margin or pos.z>1120.0+margin or absf(pos.x)>135.0+margin:
		return false
	if _paths.is_empty():
		paths()
	var p := Vector2(pos.x,pos.z)
	var pad := Vector2.ONE * (HALF_WIDTH + margin)
	var lo := Vector2i(((p-pad)/CELL).floor())
	var hi := Vector2i(((p+pad)/CELL).floor())
	for x in range(lo.x,hi.x+1):
		for z in range(lo.y,hi.y+1):
			for seg in _segments.get(Vector2i(x,z),[]):
				var r: float = seg[2] + margin
				if r > 0 and p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,seg[0],seg[1])) <= r*r:
					return true
	return false

static func farm_clearing(p: Vector3) -> bool:
	return (p.x > -110 and p.x < -24 and p.z > 932 and p.z < 993) or (p.x > 23 and p.x < 99 and p.z > 1003 and p.z < 1078)

static func build_relief(world, with_caves := false) -> void:
	var state: int = world._world_rng.state
	for peak in RIDGES:
		world._create_mountain_peak("MountainPeak" if peak[1]>=1120 else "RollingHill",
			Vector3(peak[0],0,peak[1]),peak[2],peak[3],peak[4],peak[5],Color.WHITE,
			with_caves and Vector2i(peak[0],peak[1]) in HOLLOW_PEAKS)
	# _create_mountain_peak advances the legacy visual generator for old peaks.
	world._world_rng.state = state

static func plant_groves(world) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED + 202612
	for i in GROVES.size():
		var start: Vector2 = GROVES[i]
		for row in 4:
			for col in 4:
				if row*4+col == 5+i*4:
					continue
				var p := Vector3(start.x + col*ROW_SPACING + rng.randf_range(-.55,.55), 0,
					start.y + row*6.5 + rng.randf_range(-.55,.55))
				world._create_fruit_tree(p, (i + (row >> 1)) % 2, false, true)

static func fit_canopy(tree: Node3D, kind: String) -> void:
	# Mesh simplification strips individual leaves long before the tree is
	# out of view. Switch the entire specimen together, including its top.
	var parts := tree.find_children("*", "MeshInstance3D", true, false)
	var far := Heritage.place(tree, "huerta", "Naranjo" if kind == "Naranja" else "Higuera", Vector3.ZERO, ORCHARD_RANGE)
	if _canopy_material == null:
		_canopy_material = ShaderMaterial.new()
		_canopy_material.shader = load("res://shaders/orchard_crown.gdshader")
		_canopy_material.set_shader_parameter("foliage", far.get_active_material(0).albedo_texture)
	far.material_override = _canopy_material
	far.visibility_range_begin = 20
	far.visibility_range_begin_margin = 2
	for part: MeshInstance3D in parts:
		part.visibility_parent = part.get_path_to(far)

static func build_farms(world) -> void:
	# Keep all decorative draws local so existing pickup IDs and layouts survive.
	var original: RandomNumberGenerator = world._world_rng
	world._world_rng = RandomNumberGenerator.new()
	world._world_rng.seed = GameConst.WORLD_SEED + 29475
	for i in HOMES.size():
		var h: Dictionary = HOMES[i]
		world._create_house(h.pos, h.label, h.id, h.w, h.d, h.h)
		await world.get_tree().process_frame
		world._create_barn(BARNS[i], "_Valley%d" % i)
		# The Blender rows share the first tree's survey datum, not its jitter.
		var origin := Vector3(GROVES[i].x, world.FOREST_PLANE_Y, GROVES[i].y)
		Heritage.place(world, "huerta", "Caballones", origin, ORCHARD_RANGE, "OrchardRows%d" % i)
		var tools := Vector3(-2.6, 0, 19.4) if i == 0 else Vector3(21.1, 0, 19.5)
		Heritage.place(world, "huerta", "Recoleccion", origin + tools, 55.0, "OrchardTools%d" % i)
	world._world_rng = original

static func supplies(world, food: Array, gear: Array) -> void:
	var old_state: int = world._world_rng.state
	food = food.filter(func(t): return t.type in ["food", "drink"] or t.name == "Botella de plastico")
	gear = gear.filter(func(t): return t.type in ["tool_hoe", "tool_shovel", "clothing"] or t.name == "Botella de plastico")
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED + 47321
	for i in HOMES.size():
		for barn in [false,true]:
			var center: Vector3 = BARNS[i] if barn else HOMES[i].pos
			var pool := gear if barn else food
			var obstacles: Array = world.BARN_LAYOUT.loot_obstacles() if barn else world.VillageArchitecture.loot_obstacles(HOMES[i].id)
			for n in 4:
				var item: Dictionary = pool[rng.randi_range(0,pool.size()-1)].duplicate()
				item.id = "valley_%d_%s_%d" % [i, "barn" if barn else "house",n]
				# Keep the central aisle and the door swing empty.
				var x := 2.35 if barn else (1.45 if n>1 else .94)
				var z := 4.3 if barn else (1.25 if n>1 else .54)
				item.pos = center + Vector3(x if n%2 else -x, .06, z if n>1 else -z)
				if barn and n == 2:
					item.pos.z = center.z + .5 # in front of the timber stall
				if barn:
					world._reserve_barn_spot(item, center, obstacles)
				else:
					world._reserve_room_spot(item, center, HOMES[i].w * .5, HOMES[i].d * .5, obstacles)
				world._create_pickup_item(item)
	world._world_rng.state = old_state

# Broken hedgerows at the field boundaries share the nearby forest batches.
# Keep gaps on the lane side for access to the houses and orchards.
static func field_edges(batches: Dictionary, cell_size: float, quality: float) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED + 7428
	for line in [
		[Vector2(-106,969),Vector2(-105,943)], [Vector2(-105,942),Vector2(-75,941)],
		[Vector2(-103,981),Vector2(-74,982)], [Vector2(-59,958),Vector2(-58,984)],
		[Vector2(-57,984),Vector2(-31,982)], [Vector2(31,1040),Vector2(56,1041)],
		[Vector2(56,1042),Vector2(57,1066)], [Vector2(31,1070),Vector2(48,1069)],
		[Vector2(55,1021),Vector2(77,1020)], [Vector2(60,1052),Vector2(88,1051)],
		[Vector2(95,1016),Vector2(94,1039)]
	]:
		var steps := ceili(line[0].distance_to(line[1])/.52)
		for j in steps:
			var p: Vector2 = line[0].lerp(line[1],float(j)/steps) + Vector2(rng.randf(),rng.randf()) - Vector2(.5,.5)
			var pos := Vector3(p.x,.01,p.y)
			var yaw := rng.randf()*TAU
			var size := rng.randf_range(.85,1.9)
			var kind := 2 if rng.randf() < .72 else 1
			if rng.randf() > .52 + .42*quality or on_road(pos,.6):
				continue
			var key := Vector3i(floori(p.x/cell_size),floori(p.y/cell_size),kind)
			if not batches.has(key):
				batches[key] = []
			batches[key].append(Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*size),pos))

static func ring_gap(p: Vector2) -> float:
	var line := paths()[0]
	var d := INF
	for j in range(1,line.size()):
		d = minf(d,p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,line[j-1],line[j])))
	return sqrt(d)-HALF_WIDTH

static func build_road(world) -> void:
	var material := MaterialFactory.road_surface()
	var tracks := material.duplicate()
	tracks.set_shader_parameter("farm_track",true)
	var routes := paths()
	for i in routes.size():
		var line := routes[i]
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		var along := 0.0
		var width := HALF_WIDTH if i==0 else 1.65
		var cuts := Grade.mouth(line[0],line[1],width,ring_gap) if i else PackedFloat32Array()
		for j in line.size():
			var a := line[maxi(0,j-1)]
			var b := line[mini(j+1,line.size()-1)]
			var dir := (b-a).normalized()
			if j:
				along += a.distance_to(line[j])
			for col in 5:
				var across := float(col)*.5 - 1.0
				var p := line[j] + Vector2(dir.y,-dir.x)*width*across
				if i and not j:
					p += dir*cuts[col]
				var y := .040 if i == 0 else .024 + i*.002
				if col == 0 or col == 4:
					y = .008
				st.set_color(Color(0,0,0,1))
				st.set_uv(p*.5)
				st.set_uv2(Vector2(across,along))
				st.set_normal(Vector3.UP)
				st.add_vertex(Vector3(p.x,y,p.y))
				if j and col:
					var v := j*5+col
					for idx in [v-6,v-5,v,v-6,v,v-1]:
						st.add_index(idx)
		var road := MeshInstance3D.new()
		road.name = "ValleyRoad%d" % i
		road.mesh = st.commit()
		road.material_override = material if i == 0 else tracks
		road.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(road)
