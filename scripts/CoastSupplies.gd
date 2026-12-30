extends RefCounted

const Landscape = preload("res://scripts/CoastLandscape.gd")
const GameLang = preload("res://scripts/GameLang.gd")
const OFFSET := Vector3(510, 0, 684)
const DIR := "res://assets/models/environment/east_coast/"
const Lighthouse = preload("res://scripts/CoastLighthouse.gd")
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Sites = preload("res://scripts/FrontierSites.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const HOUSE := Vector2(703, -269.5)
# Outer IDs follow the five historical islands. Each Blender field has a
# 16 m level clearing west of its ridge. Keep the approach opposite the hut.
const OUTER := [Vector3(2580,0,-860),Vector3(2850,0,600),Vector3(3360,0,80),
	Vector3(2450,0,3440),Vector3(4370,0,2820),Vector3(5720,0,1560)]
const KEYS := ["brezo","alisos","vigia","junco","arco","horizonte"]
const TERRACE := Vector2(-42,16)
static var PUMPS := _with_stations({
	"cay": Vector2(781,695), "salt": Vector2(937,506.5), "north": Vector2(696,-263),
	"faro": Vector2(1448,172),
	"aguja": Vector2(2002,-138),
},Vector2(11,-6))
# A mainland pump beside the pier gives expeditions a practical place to fill
# bottles before boarding; the island pumps remain the return-side supplies.
const MAINLAND_PUMPS := {"pier": Vector2(498.8,684.5)}
static var ISLAND_RODS := _with_stations({"cay": Vector2(722, 706.5), "salt": Vector2(898, 551.5), "north": Vector2(697.2, -259.5),
	"faro": Vector2(1414, 201), "aguja": Vector2(1975, -122)},Vector2(4,-4))
const SEA_Y := .265
# Floating marker buoys off each island's west shore (seabed sampled ~1-3 m).
const BUOYS := [
	Vector2(687,648.6), Vector2(688,700), Vector2(696,731.4),
	Vector2(872,510), Vector2(884,545), Vector2(893,565),
	Vector2(659,-338.8), Vector2(667,-301), Vector2(671,-263.2),
	# Lighthouse island: the cove's two flanks and its fairway, then the
	# channel from Bajo de Sal, set 12 m north of the direct course.
	Vector2(1375.4,172), Vector2(1365.2,215.8), Vector2(1398.6,241.3),
	Vector2(1089.4,419), Vector2(1181.1,347.5), Vector2(1272.9,276),
	# West headlands and inner approach of the needle's cove.
	Vector2(1925,-163), Vector2(1964,-131), Vector2(1946,-107),
	Vector2(2450,-900), Vector2(2469,-854), Vector2(2490,-826),
	Vector2(2701,554), Vector2(2735,606), Vector2(2713,653),
	Vector2(3238,43), Vector2(3256,85), Vector2(3262,118),
	Vector2(2312,3398), Vector2(2349,3445), Vector2(2342,3482),
	Vector2(4207,2770), Vector2(4241,2827), Vector2(4264,2861),
	Vector2(5589,1520), Vector2(5630,1565), Vector2(5634,1593),
]
const SHRUBS := [
	Vector2(773,655.5), Vector2(746,667.5), Vector2(740,691.5), Vector2(746,721.5), Vector2(806,727.5), Vector2(839,736.5),
	Vector2(943,494.5), Vector2(901,506.5), Vector2(898,515.5), Vector2(907,527.5), Vector2(967,542.5), Vector2(916,551.5),
	Vector2(694,-329.5), Vector2(709,-320.5), Vector2(727,-308.5), Vector2(712,-287.5), Vector2(787,-275.5), Vector2(724,-248.5),
	Vector2(1476,179.5), Vector2(1503,131.5), Vector2(1517,218.5), Vector2(1383,130.5), Vector2(1445,133.5), Vector2(1561,181.5),
	Vector2(1991,-158), Vector2(1996,-185), Vector2(2081,-135), Vector2(2018,-128), Vector2(2001,-108), Vector2(2053,-116),
	Vector2(2498,-919),Vector2(2513,-794),Vector2(2564,-781),Vector2(2632,-824),Vector2(2628,-895),Vector2(2559,-915),
	Vector2(2770,542),Vector2(2763,684),Vector2(2831,690),Vector2(2917,646),Vector2(2951,527),Vector2(2825,534),
	Vector2(3277,20),Vector2(3298,141),Vector2(3345,153),Vector2(3400,107),Vector2(3430,29),Vector2(3345,40),
	Vector2(2360,3375),Vector2(2376,3512),Vector2(2432,3527),Vector2(2514,3483),Vector2(2523,3387),Vector2(2427,3380),
	Vector2(4265,2744),Vector2(4281,2906),Vector2(4348,2923),Vector2(4450,2874),Vector2(4475,2744),Vector2(4342,2747),
	Vector2(5643,1504),Vector2(5652,1626),Vector2(5704,1639),Vector2(5773,1596),Vector2(5796,1505),Vector2(5705,1520),
]

static func _station(i: int, local: Vector2) -> Vector2:
	var center: Vector3 = OUTER[i]
	return Vector2(center.x,center.z)+TERRACE+Vector2(local.x if i%2==0 else -local.x,local.y)

static func _with_stations(points: Dictionary, local: Vector2) -> Dictionary:
	for i in OUTER.size():
		points[KEYS[i]] = _station(i,local)
	return points

static func hut(i: int) -> Vector3:
	return on_island(_station(i,Vector2(8,4)))

static func pad(i: int) -> Vector3:
	return on_island(_station(i,Vector2(-6,-2)))

static func on_island(xz: Vector2) -> Vector3:
	var p := Vector3(xz.x, 0, xz.y)
	p.y = Landscape.height_at(p, OFFSET)
	return p

static func inside_house(pos: Vector3) -> bool:
	if pos.x > 2200:
		for i in OUTER.size():
			var center: Vector3 = OUTER[i]
			if absf(pos.x-center.x)<60 and absf(pos.z-center.z)<30:
				return Sites.inside_cabin(pos,hut(i))
		return false
	if Lighthouse.inside_shelter(pos):
		return true
	var local := Vector2(pos.x,pos.z)-HOUSE
	if local.x <= -3.63 or local.x >= 3.5 or absf(local.y) >= 3.63:
		return false
	var height := pos.y-on_island(HOUSE).y+.06
	return height > .2 and height < 4.2

static var _clearances: Array[Rect2] = []
static func clearances() -> Array[Rect2]:
	if _clearances.is_empty():
		_clearances.append(Rect2(HOUSE - Vector2(5.7,7.4), Vector2(11.4,15.9)))
		_clearances.append(Lighthouse.clearance())
		for p: Vector2 in PUMPS.values():
			_clearances.append(Rect2(p - Vector2.ONE * 1.1, Vector2.ONE * 2.2))
		for i in OUTER.size():
			_clearances.append(Rect2(_station(i,Vector2(8,4))-Vector2(5.6,5),Vector2(11.2,10)))
			_clearances.append(Rect2(_station(i,Vector2(-6,-2))-Vector2(7,7),Vector2(14,14)))
	return _clearances

static func create(world, server: bool) -> void:
	Lighthouse.create(world, server)
	var first: int = world.get_child_count()
	var p := on_island(HOUSE)
	# Sink the sill slightly into the rise. The original flat diorama ground
	# is absent; the same authored porch and walls collide in both builds.
	p.y -= .06
	var shell: Node3D = load(DIR+"north_house_physics.glb").instantiate()
	shell.name = "NorthHouseCollision"
	shell.position = p
	world.add_child(shell)
	for shape: CollisionShape3D in shell.find_children("*","CollisionShape3D",true,false):
		if shape.shape is ConcavePolygonShape3D:
			# The authored wall sheets also stop movement from inside the room.
			shape.shape.backface_collision = true
	var idx: int = world._register_wildlife_blocker(p, 6.0)
	world.wildlife_blockers[idx].tent_open = true
	world._hut_portals.append({"id":"NorthIslandHouse","pos":p+Vector3.UP*.613,"yaw":0.0,
		"half_w":3.7,"half_d":3.7,"door_x":-1.95,"gap_half":.9,"porch":4.55})
	var room := Heritage.add_fittings(shell,"litoral","IslandRoom")
	var bed := room.get_node("Bed") as CollisionShape3D
	Sites.bed_at(room,bed.position+Vector3.UP*.52)
	if not server:
		_visual(world, "north_house", "NorthIslandHouse", p, 190.0)
		Heritage.place(shell,"litoral","IslandRoom",Vector3.ZERO,85)
		Heritage.place(shell,"litoral","IslandPorch",Vector3.ZERO,125)
		world.refuge_map.hang(shell,Vector3(-.14,2.27,-3.65),0,1.32)
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.building("NorthIslandHouse",Transform3D(Basis.IDENTITY,p+Vector3(-.45,0,1.4)),
			Vector3(10,7,13.8),6,"Olmo",world.war_damage.parts_since(world,first),[idx])
	for key: String in PUMPS:
		hand_pump(world, server, key, on_island(PUMPS[key]))
	for key: String in MAINLAND_PUMPS:
		var xz: Vector2 = MAINLAND_PUMPS[key]
		var pump_pos := Vector3(xz.x, 0, xz.y)
		pump_pos.y = world._get_ground_height(pump_pos)
		if pump_pos.y < -2.0:
			pump_pos.y = .52
		hand_pump(world, server, key, pump_pos)
	var rng := RandomNumberGenerator.new()
	rng.seed = 0xC0A573
	for point: Vector2 in SHRUBS:
		world._create_harvestable_bush(on_island(point), rng, server)
	for i in OUTER.size():
		_outpost(world,server,i)
	if not server:
		_buoys(world)

static func _outpost(world, server: bool, i: int) -> void:
	var key: String = KEYS[i]
	var at := hut(i)
	Sites.cabin(world,server,"IslandLodge_"+key,at)
	Sites.provisions(world,"coast_"+key,at+Vector3(2,0,-1))
	for j in 3:
		var log_pos := on_island(_station(i,Vector2(5,-1.6-j*.42)))
		world._create_pickup_item({"id":"coast_%s_log_%d"%[key,j],"name":"Tronco","type":"resource",
			"weight":1.2,"qty":1,"use":0.0,"pos":log_pos+Vector3.UP*.04,"fixed_floor":true,
			"floor_y":log_pos.y+.01,"rot":Vector3(0,90+j*3,0),"scale":.65,
			"paths":[GameConst.LOG_MODEL]})
	if server:
		return
	Camp.add_helipad(world,"IslandPad_"+key,pad(i),0)
	var placard := Label3D.new()
	placard.text = "%02d   %s"%[i+1,key.to_upper()]
	placard.position = Vector3(0,3.24,-4.28)
	placard.rotation.y = PI
	placard.font_size = 64
	placard.pixel_size = .004
	placard.modulate = Color("f1e2b6")
	placard.visibility_range_end = 100
	world.get_node("IslandLodge_"+key).add_child(placard)

static func _visual(world, asset: String, label: String, p: Vector3, distance: float) -> void:
	var model: Node3D = load(DIR+asset+".glb").instantiate()
	model.name = label
	model.position = p
	world.add_child(model)
	for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
		mesh.visibility_range_end = distance
		mesh.visibility_range_end_margin = 12.0

static func hand_pump(world, server: bool, key: String, p: Vector3, prefix := "coast_pump_") -> void:
	var body := StaticBody3D.new()
	body.name = "CoastPumpBody_" + key
	body.position = p
	var ring := CylinderShape3D.new()
	ring.height = .82
	ring.radius = .69
	var collision := CollisionShape3D.new()
	collision.shape = ring
	collision.position.y = .33
	body.add_child(collision)
	world.add_child(body)
	world._register_wildlife_blocker(p, .75)
	var action = world._create_world_action(prefix+key, "drink_water", "Fuente de mano",
		p+Vector3(0,.85,.35), Vector3(1.55,1.65,1.55), Color.TRANSPARENT, true, false)
	action.set_meta("water_reach", 2.4)
	action.set_meta("water_requires_facing", true)
	action.set_meta("drink_source", GameLang.t("de la fuente", "from the pump"))
	if not server:
		_visual(world, "hand_pump", "CoastPump_"+key, p, 85.0)

static func spawn_rods(world) -> void:
	# New IDs, not extra rolls in the existing beach pool: no reroll on load.
	for z in [-315, 105, 452, 678, 821]:
		var p := Vector3(498 + Landscape.shore_shift(z), 0, z)
		p.y = world._get_ground_height(p)
		_rod(world, "mainland_%d" % z, p)
	for key: String in ISLAND_RODS:
		_rod(world, key, on_island(ISLAND_RODS[key]))

static func _rod(world, key: String, p: Vector3) -> void:
	world._create_pickup_item({"id":"coast_beach_rod_"+key, "name":"Caña de pescar",
		"type":"tool_fishing", "weight":.6, "qty":1, "use":0.0, "pos":p+Vector3.UP*.06,
		"floor_y":p.y+.06, "paths":["res://assets/models/props/cana_de_pescar.glb"],
		"scale":1.0, "rot":Vector3(82, float(absi(key.hash()) % 180), 0)})

static func _buoys(world) -> void:
	var i := 0
	for xz: Vector2 in BUOYS:
		i += 1
		var buoy: Node3D = load("res://scripts/CoastBuoy.gd").new()
		buoy.name = "CoastBuoy_%d" % i
		buoy.anchor = Vector3(xz.x, SEA_Y-.35, xz.y)
		buoy.position = buoy.anchor
		buoy.rotation.y = deg_to_rad(float((i*137) % 360))
		var model: Node3D = load(DIR+"wooden_buoy.glb").instantiate()
		buoy.visual = model
		buoy.add_child(model)
		for mesh: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
			mesh.visibility_range_end = 150.0
			mesh.visibility_range_end_margin = 12.0
		world.add_child(buoy)
