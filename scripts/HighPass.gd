extends RefCounted
## The raised coast, lake, Lince and western saddle meet the same high trail.
## Branches share exact control points so the walking graph has real junctions.
const Grade = preload("res://scripts/RouteGrade.gd")
const Sites = preload("res://scripts/FrontierSites.gd")
const OBSERVATORY := Vector3(-5500,108,-2200)
const LANDING := Vector3(-5460,108,-2224)
const LAKE_FORK := Vector3(-668,95,-1700)
const LINCE_FORK := Vector3(-2440,91,-1840)
const WEST_FORK := Vector3(-3968,82,-1872)
const BENCHES := [Vector3(-1260,112,-1880),Vector3(-3056,105,-2016),Vector3(-4740,94,-1956)]
const RIDGE := [
	Vector3(500,123.7,-1200), Vector3(460,128,-1300), Vector3(456,124,-1436),
	Vector3(384,116,-1536), Vector3(228,109,-1580), Vector3(88,91,-1664),
	Vector3(-48,82,-1688), Vector3(-192,76,-1772), Vector3(-320,83,-1784),
	Vector3(-484,92,-1732), LAKE_FORK, Vector3(-824,102,-1736),
	Vector3(-944,117,-1824), Vector3(-1084,120,-1916), BENCHES[0],
	Vector3(-1424,99,-1812), Vector3(-1596,87,-1800), Vector3(-1716,86,-1720),
	Vector3(-1840,94,-1680), Vector3(-2000,105,-1728), Vector3(-2168,111,-1844),
	Vector3(-2280,102,-1884), LINCE_FORK, Vector3(-2592,82,-1872),
	Vector3(-2724,88,-1960), Vector3(-2864,100,-2036), BENCHES[1],
	Vector3(-3180,98,-1956), Vector3(-3360,81,-1920), Vector3(-3512,74,-1984),
	Vector3(-3656,68,-1996), Vector3(-3824,74,-1948), WEST_FORK,
	Vector3(-4112,88,-1856), Vector3(-4280,101,-1920), Vector3(-4428,112,-2004),
	Vector3(-4552,104,-2012), BENCHES[2], Vector3(-4864,87,-1976),
	Vector3(-4984,90,-2080), Vector3(-5128,99,-2116), Vector3(-5260,107,-2208),
	# Finish the turn outside the observatory; cross the narrow doorway square on.
	Vector3(-5360,108,-2248), LANDING, Vector3(-5500,108,-2224), Vector3(-5500,108,-2215), OBSERVATORY,
]
const LAKE := [
	Vector3(-610,54,-1242), Vector3(-616,62,-1308), Vector3(-580,72,-1392),
	Vector3(-588,80,-1500), Vector3(-652,89,-1592), LAKE_FORK,
]
const LINCE := [
	Vector3(-2680,105,-1128), Vector3(-2672,109,-1232), Vector3(-2584,101,-1348),
	Vector3(-2556,89,-1496), Vector3(-2476,81,-1604), Vector3(-2472,83,-1728), LINCE_FORK,
]
const WEST := [
	Vector3(-3204,72,-952), Vector3(-3260,78,-1076), Vector3(-3376,91,-1136),
	Vector3(-3456,95,-1264), Vector3(-3468,90,-1392), Vector3(-3596,82,-1492),
	Vector3(-3760,73,-1552), Vector3(-3844,76,-1660), Vector3(-3864,80,-1760), WEST_FORK,
]
const LOOKOUT := [
	BENCHES[1],Vector3(-3020,116,-2100),Vector3(-3076,131,-2184),
	Vector3(-3180,147,-2228),Vector3(-3232,159,-2300),
]
const HUT_OFFSET := Vector3(0,0,14)
const PUMP_OFFSET := Vector3(-8,0,5)
const STATION_PUMP := OBSERVATORY+Vector3(10,0,-10)
static var _grade: Grade

static func guide() -> Grade:
	if _grade == null:
		var lines := [RIDGE,LAKE,LINCE,WEST,LOOKOUT].map(Grade.curve)
		for stop: Vector3 in BENCHES:
			lines.append([stop,stop+HUT_OFFSET])
		_grade = Grade.new(lines,98)
	return _grade

static func trail_distance(x: float, z: float) -> float:
	return guide().section(x,z).x if z < -900 else INF

static func clearing(x: float, z: float, margin := 0.0) -> bool:
	if z > -1770:
		return false
	var p := Vector2(x,z)
	for stop: Vector3 in BENCHES:
		if p.distance_squared_to(Vector2(stop.x,stop.z+9)) < (14+margin)*(14+margin):
			return true
	return p.distance_to(Vector2(OBSERVATORY.x,OBSERVATORY.z)) < 16+margin \
		or p.distance_to(Vector2(LANDING.x,LANDING.z)) < 19+margin

static func sheltered(p: Vector3) -> bool:
	if p.z > -1800:
		return false
	for stop: Vector3 in BENCHES:
		if Sites.inside_cabin(p,stop+HUT_OFFSET):
			return true
	var q := p-OBSERVATORY
	return q.y >= -.3 and q.y < 5.7 and q.x*q.x+q.z*q.z < 7.85*7.85

static func grade(x: float, z: float, h: float) -> float:
	if z > -906:
		return h
	var section := guide().section(x,z)
	if section.x >= 98:
		return h
	# A flat tread, open shoulders for the rotor and a gradual return to the
	# natural massif. Fade the cut into the original track at each fork.
	var blend := 1.0-smoothstep(7,98,section.x)
	if z > -1290:
		for branch: Array in [WEST,LINCE,LAKE,RIDGE]:
			var end: Vector3 = branch[0]
			if absf(x-end.x)<110:
				blend *= smoothstep(-10,44,end.z-z)
	var result := lerpf(h,section.y,blend)
	if z < -1770:
		var p := Vector2(x,z)
		for stop: Vector3 in BENCHES:
			var distance := p.distance_to(Vector2(stop.x,stop.z+9))
			result = lerpf(stop.y,result,smoothstep(17,42,distance))
		var pad := p.distance_to(Vector2(LANDING.x,LANDING.z))
		var dome := p.distance_to(Vector2(OBSERVATORY.x,OBSERVATORY.z))
		result = lerpf(LANDING.y,result,smoothstep(23,54,minf(pad,dome)))
	return result
