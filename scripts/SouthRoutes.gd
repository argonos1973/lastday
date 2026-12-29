extends RefCounted
## Road junctions, laid out in metres. The elevation is used when cutting
## the roadbed; travel, wheels and markers use the resulting triangles.
const Grade = preload("res://scripts/RouteGrade.gd")
const WIDTH := 4.25
const TRACK_WIDTH := 2.45
const RESERVOIR := Vector3(-4212,68,574)
const SADDLE := Vector3(-4304,106,GameConst.MOUNTAIN_SOUTH)
const FARM := Vector3(65,0,912)
const DUNES := Vector3(446,.1,GameConst.MOUNTAIN_SOUTH)
const TOWN := Vector3(-4200,38,2456)
const FIELD := Vector3(-4020,24,3704)
const RUNWAY := FIELD+Vector3(0,0,200)
const AIRPAD := FIELD+Vector3(-40,0,52)
const STRIP := Vector2(600,20)
const PRAIRIE := Vector3(-1440,13,2472)
# The relief flight uses a short mown strip north of the Los Llanos inn.
const GRASS_RUNWAY := PRAIRIE+Vector3(0,0,-96)
const GRASS_STRIP := Vector2(310,15)
const GRASS_STAND := GRASS_RUNWAY+Vector3(0,0,28)
const MARSH := Vector3(-1264,6.4,3400)
const POINT := Vector3(324,4,4696)
const TEJERAS := Vector3(240,9,1972)
const GREEN := Vector2(40,35)
const TURN := Vector3(167.5,7.875,1972)
const VILLAGE_LANE := [TURN,TEJERAS+Vector3.LEFT*40,TEJERAS+Vector3.LEFT*15]
const STOPS := [Vector3(-4232,66,1968),Vector3(-2856,18,2320),PRAIRIE,MARSH,
	Vector3(-2640,10,4096),Vector3(-1224,8,5080),POINT,Vector3(188,7,2440)]
const WEST := [
	RESERVOIR,Vector3(-4212,68,610),Vector3(-4196,75,680),Vector3(-4196,80,744),
	Vector3(-4244,79,840),Vector3(-4272,84,960),Vector3(-4340,95,1060),
	Vector3(-4340,101,1136),Vector3(-4304,106,1220),SADDLE,
	Vector3(-4304,104,1320),Vector3(-4216,94,1472),Vector3(-4176,84,1584),
	Vector3(-4192,75,1700),Vector3(-4232,68,1832),STOPS[0],
	Vector3(-4220,66,2010),Vector3(-4176,50,2160),Vector3(-4200,38,2296),TOWN+Vector3(0,0,-104),TOWN,
]
const AIRPORT := [
	TOWN,TOWN+Vector3(0,0,104),Vector3(-4200,38,2620),Vector3(-4216,35,2776),
	Vector3(-4344,37,2960),Vector3(-4348,30,3104),Vector3(-4228,27,3288),
	Vector3(-4068,24,3480),Vector3(-4020,24,3592),FIELD,
]
const EAST := [
	TOWN,TOWN+Vector3(144,0,0),Vector3(-3984,38,2456),Vector3(-3776,29,2504),
	Vector3(-3560,26,2404),Vector3(-3376,21,2356),Vector3(-3112,21,2368),
	STOPS[1],Vector3(-2640,15,2356),Vector3(-2408,18,2476),Vector3(-2176,16,2504),
	Vector3(-1896,14,2448),Vector3(-1692,13,2456),PRAIRIE,Vector3(-1192,11,2556),
	Vector3(-956,12,2584),Vector3(-700,9,2568),Vector3(-376,11,2444),
	Vector3(-128,9,2420),STOPS[7],
]
# The southern hills close the valley at z=1170. The eastern saddle is
# already flat, so this spur leaves the old hills and both caves intact.
const FARMS := [
	FARM,Vector3(118,0,912),Vector3(208,0,886),Vector3(332,0,884),
	Vector3(404,0,890),Vector3(446,0,901),Vector3(474,0,926),Vector3(476,0,964),
	Vector3(461,0,1016),Vector3(462,0,1060),Vector3(473,0,1128),Vector3(474,0,1160),
	Vector3(474,.1,1200),DUNES,Vector3(422,2,1340),Vector3(324,6,1456),
	Vector3(168,9,1580),Vector3(96,8,1744),Vector3(112,9,1888),
	TURN,Vector3(260,6,2112),Vector3(268,6,2272),STOPS[7],
]
const RING := [
	FIELD,FIELD+Vector3(240,0,0),Vector3(-3440,21,3632),Vector3(-3240,19,3672),
	Vector3(-3000,17,3812),Vector3(-2808,14,3984),STOPS[4],
	Vector3(-2512,9,4344),Vector3(-2376,8,4664),Vector3(-2112,8,4888),
	Vector3(-1904,8,4936),Vector3(-1600,7,5056),STOPS[5],
	Vector3(-896,7,5184),Vector3(-548,11,5152),Vector3(-292,7,5000),
	Vector3(40,5,4956),Vector3(260,4,4840),POINT,
	Vector3(340,5,4432),Vector3(236,5,4208),Vector3(196,7,3908),
	Vector3(268,8,3684),Vector3(240,5,3464),Vector3(128,6,3224),
	Vector3(132,8,2936),Vector3(232,7,2720),STOPS[7],
]
const CAUSEWAY := [
	PRAIRIE,Vector3(-1440,12,2632),Vector3(-1332,10,2824),Vector3(-1328,8,3024),
	Vector3(-1264,7,3200),MARSH,Vector3(-1264,5.5,3520),
]
const LEVEE := [
	RING[5],Vector3(-2592,9,3912),Vector3(-2384,8,3952),Vector3(-2312,8,3680),
	Vector3(-2348,9,3496),Vector3(-2212,8,3356),Vector3(-1932,7,3256),
	Vector3(-1652,8,3304),Vector3(-1488,8,3184),CAUSEWAY[4],
]
const REED_BED := [LEVEE[2],Vector3(-2256,7,4032),Vector3(-2096,5.5,4032)]
const SOUTH_BANK := [RING[10],Vector3(-1680,7,4852),Vector3(-1460,6,4760),Vector3(-1460,5.5,4576)]
const EAST_BANK := [RING[21],Vector3(0,6,3940),Vector3(-168,6,4128),Vector3(-456,5.5,4128)]
# The fishing tracks end above four sloping landings, not in the water.
const FISHING := [CAUSEWAY[-1],REED_BED[-1],SOUTH_BANK[-1],EAST_BANK[-1]]
const INTO_WATER := [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]
const BEACH := [POINT,Vector3(424,2,4696),Vector3(478,.18,4696)]
const BACKROADS := [CAUSEWAY,LEVEE,REED_BED,SOUTH_BANK,EAST_BANK,BEACH]
const TRACKS := BACKROADS+[VILLAGE_LANE]
static var _road: Grade
static var _paved: Grade

static func bank(i: int) -> Vector3:
	return FISHING[i]+INTO_WATER[i]*20.0-Vector3.UP*.1

static func bank_at(p: Vector3) -> int:
	for i in FISHING.size():
		if bank(i).distance_squared_to(p) < 7*7:
			return i
	return -1

static func guide() -> Grade:
	if _road == null:
		var highways := streets()
		_paved = Grade.new(highways,28)
		_road = Grade.new(highways+TRACKS.map(Grade.curve),80)
	return _road

static func streets(bends := true) -> Array:
	var lines := [WEST,AIRPORT,EAST,FARMS,RING]
	if bends:
		# Keep a straight apron past the hangar forecourts and floodlights.
		lines[4] = RING.duplicate()
		lines[4].insert(1,FIELD+Vector3.RIGHT*190)
		for i in lines.size():
			# Farms and the east side of the ring are a through road at El
			# Encinar. The spur from Ferrera ends at that same junction.
			var end := Vector2.DOWN if i == 3 else (Vector2.UP if i == 4 else Vector2.ZERO)
			lines[i] = Grade.curve(lines[i],end)
	for side in [-1,1]:
		var edge := TOWN+Vector3(side*144,0,0)
		var offset := Vector3(0,0,104)
		var loop := [TOWN-offset,edge-offset,edge,edge+offset,TOWN+offset]
		if bends:
			var points := Grade.fillets(loop.map(func(p: Vector3): return Vector2(p.x,p.z)),22)
			loop = points.map(func(p: Vector2): return Vector3(p.x,TOWN.y,p.y))
		lines.append(loop)
	lines.append([TOWN-Vector3(144,0,0),TOWN])
	lines.append([FIELD-Vector3(240,0,0),FIELD])
	return lines

static func pavement_gap(p: Vector2) -> float:
	if _paved == null:
		guide()
	return _paved.section(p.x,p.y).x-WIDTH

static func shoulder(p: Vector3) -> float:
	var d := distance_to_road(p)
	if d > 28:
		return d-WIDTH
	return minf(d-TRACK_WIDTH,pavement_gap(Vector2(p.x,p.z)))

static func distance_to_road(p: Vector3) -> float:
	if p.z < RESERVOIR.z-24 or (p.z < SADDLE.z and p.x < 0 and absf(p.x+4268) > 164):
		return INF
	return guide().section(p.x,p.z).x

static func in_corridor(p: Vector3) -> bool:
	if not p.is_finite():
		return false
	if p.z >= GameConst.MOUNTAIN_SOUTH:
		return p.x >= GameConst.MOUNTAIN_WEST and p.x <= 500 and p.z <= GameConst.SOUTH_FAR
	if p.x > FARM.x+6 and p.z > 850:
		return distance_to_road(p) < 15
	return p.x < -4000 and p.z > RESERVOIR.z+8 and distance_to_road(p) < 26

static func farm_spur(p: Vector3, margin := 0.0) -> bool:
	return p.z >= 860 and p.z <= DUNES.z and p.x >= FARM.x-WIDTH-margin \
		and distance_to_road(p) <= WIDTH+margin

static func terrace(x: float, z: float, at: Vector3, half: Vector2) -> float:
	var d := Vector2(absf(x-at.x),absf(z-at.z))-half
	return maxf(d.x,d.y)

static func grass_clearance(x: float, z: float) -> float:
	var strip := terrace(x,z,GRASS_RUNWAY,GRASS_STRIP+Vector2(86,6))
	var stand := terrace(x,z,GRASS_STAND,Vector2(58,14))
	var approach := terrace(x,z,PRAIRIE+Vector3.FORWARD*36,Vector2(5,36))
	return minf(strip,minf(stand,approach))

static func yard_distance(x: float, z: float) -> float:
	if z < 3000:
		return terrace(x,z,TOWN,Vector2(189,143))
	return minf(terrace(x,z,FIELD,Vector2(274,120)),terrace(x,z,RUNWAY,STRIP+Vector2(97,82)))

static func stop_near(x: float, z: float) -> Vector3:
	for stop: Vector3 in STOPS:
		if absf(x-stop.x) < 60 and absf(z-stop.z) < 60:
			return stop
	return Vector3.INF

static func landing_for(p: Vector3) -> Vector3:
	if absf(p.x-FIELD.x) < 285 and absf(p.z-FIELD.z) < 125:
		return AIRPAD
	if absf(p.x-TOWN.x) < 195 and absf(p.z-TOWN.z) < 152:
		return TOWN+Vector3(84,0,48)
	return Vector3.INF
