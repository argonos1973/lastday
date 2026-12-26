extends RefCounted
## The first point is the refuge junction. The last is the surveyed north
## bank of Valdebruma. Only the new mountain grades are authored here: south
## of the joint the path follows the existing forest and dam deck.
const Airbase = preload("res://scripts/NorthAirbase.gd")
const High = preload("res://scripts/HighPass.gd")
const MINE := Vector3(-2176,76,-1032)
const LANDING := Vector3(-2176,76,-964)
const PORTAL := 24.0
const DEEP := 40.0
const FRAMES := [1,-5,-11,-17,-23,-29,-35]
const POST := Vector3(.26,3.12,.26)
const HEADER := Vector3(4.7,.30,.32)
const CART := Vector3(19,.69,11)
const CART_SIZE := Vector3(1.55,1.38,2.12)
const SPINE := [
	Vector3(-520,50,-1234), Vector3(-538,50,-1229), Vector3(-570,50,-1234),
	Vector3(-610,54,-1242), Vector3(-652,61,-1222), Vector3(-708,71,-1196),
	Vector3(-784,84,-1168), Vector3(-840,91,-1116), Vector3(-896,96,-1088),
	Vector3(-968,101,-1072), Vector3(-1040,96,-1108), Vector3(-1152,84,-1084),
	Vector3(-1236,79,-1036), Vector3(-1312,75,-1024), Vector3(-1376,69,-976),
	Vector3(-1456,66,-966), Vector3(-1536,70,-916), Vector3(-1612,77,-924),
	Vector3(-1704,87,-984), Vector3(-1792,94,-1016), Vector3(-1876,98,-1072),
	Vector3(-1952,92,-1060), Vector3(-2024,84,-1012), Vector3(-2096,76,-1000),
	MINE + Vector3(PORTAL,0,32), MINE + Vector3(0,0,32), MINE + Vector3(-PORTAL,0,32),
	Vector3(-2256,76,-1000), Vector3(-2328,78,-1040), Airbase.EAST,
	Airbase.WEST, Vector3(-2592,100,-1156), Vector3(-2680,105,-1128),
	Vector3(-2756,108,-1148), Vector3(-2856,99,-1112), Vector3(-2948,88,-1020),
	Vector3(-3020,84,-992), Vector3(-3108,77,-1000), Vector3(-3204,72,-952),
	Vector3(-3260,71,-892), Vector3(-3352,78,-844), Vector3(-3440,83,-852),
	Vector3(-3504,80,-808), Vector3(-3592,73,-784), Vector3(-3656,67,-736),
	Vector3(-3681,65,-688), Vector3(-3681,65,GameConst.MOUNTAIN_NORTH),
]
const DAM_PATH := [
	Vector2(-3681,GameConst.MOUNTAIN_NORTH), Vector2(-3681,-603), Vector2(-3688,-560),
	Vector2(-3675,-494), Vector2(-3681,-449), Vector2(-3685,-400), Vector2(-3680,-358),
	Vector2(-3684,-307), Vector2(-3692,-269), Vector2(-3685,-222), Vector2(-3670,-192),
	Vector2(-3672,-145), Vector2(-3684,-103), Vector2(-3680,-66), Vector2(-3681,4),
	Vector2(-3681,420),
]
const ROAD := Vector3(-3681,53,420)
# The two approaches share these low saddles. The last gate is directly
# over the north end of the dam trail, not the old Cima entrance.
const AIR_GATES := [SPINE[4],SPINE[9],SPINE[15],SPINE[20],LANDING,
	SPINE[31],SPINE[38],SPINE[43],SPINE[-1]]
const PUMPS := {
	"pinar":Vector2(-1376,-980), "mina":Vector2(MINE.x-8,MINE.z+28),
	"collado":Vector2(-3020,-996), "presa":Vector2(-3685,-688),
}
const YARD := Rect2(MINE.x-54,MINE.z-61,108,68)
const ADITS := [
	Vector2(PORTAL,32), Vector2(PORTAL,0), Vector2(PORTAL,-DEEP),
	Vector2(0,-DEEP), Vector2(-PORTAL,-DEEP), Vector2(-PORTAL,0), Vector2(-PORTAL,32),
]
const CELL := 48.0
static var _nearby := {}

static func spine() -> Array:
	var points := []
	for p: Vector3 in SPINE:
		points.append(Vector2(p.x,p.z))
	return points

static func galleries() -> Array:
	var points := []
	for p: Vector2 in ADITS:
		points.append(Vector2(MINE.x,MINE.z)+p)
	return points

static func paths() -> Array:
	return [spine(), DAM_PATH, galleries(), [Vector2(MINE.x,MINE.z+32),Vector2(LANDING.x,LANDING.z)]] \
		+ Airbase.paths() + High.guide().paths

static func _index_paths() -> void:
	for line: Array in paths():
		for i in range(1,line.size()):
			var a: Vector2 = line[i-1]
			var b: Vector2 = line[i]
			var bounds := Rect2(a,Vector2.ZERO).expand(b).grow(18.0)
			for x in range(floori(bounds.position.x/CELL),floori(bounds.end.x/CELL)+1):
				for z in range(floori(bounds.position.y/CELL),floori(bounds.end.y/CELL)+1):
					_nearby.get_or_add(Vector2i(x,z),[]).append([a,b])

## Local clearance only. Do not scan the entire mountain route for every
## grass tuft, camp site and forest-floor placement.
static func distance_to_trail(x: float, z: float) -> float:
	if z > 440 or (z > -900 and (x > -500 or x < -3720)):
		return INF
	if _nearby.is_empty():
		_index_paths()
	var p := Vector2(x,z)
	var best := INF
	for edge: Array in _nearby.get(Vector2i((p/CELL).floor()),[]):
		best = minf(best,p.distance_squared_to(Geometry2D.get_closest_point_to_segment(p,edge[0],edge[1])))
	return sqrt(best)

static func on_dam_approach(p: Vector3) -> bool:
	return p.z >= GameConst.MOUNTAIN_NORTH and p.z < ROAD.z-12.0 and absf(p.x-ROAD.x) < 30.0 \
		and distance_to_trail(p.x,p.z) < (16.0 if p.z < 4 else 5.5)

static func mine_apron(x: float, z: float, margin := 0.0) -> bool:
	return absf(x-MINE.x) < 70.0+margin and (YARD.grow(margin).has_point(Vector2(x,z)) \
		or Vector2(x-LANDING.x,z-LANDING.z).length_squared() < pow(21.0+margin,2.0))

static func inside_gallery(p: Vector3) -> bool:
	var q := p-MINE
	return q.y >= -.5 and q.y < 3.4 and q.z < -.5 and gallery_distance(Vector2(q.x,q.z)) < 2.6

static func under_rock(p: Vector3, margin := 0.0) -> bool:
	# Animals plan in XZ before their feet are snapped to the survey.
	return p.z <= MINE.z+margin and YARD.grow(margin).has_point(Vector2(p.x,p.z))

static func gallery_distance(local: Vector2) -> float:
	var along := Vector2(absf(local.x)-PORTAL,local.y-clampf(local.y,-DEEP,0))
	var across := Vector2(maxf(0,absf(local.x)-PORTAL),local.y+DEEP)
	return sqrt(minf(along.length_squared(),across.length_squared()))

static func blocked(p: Vector3, margin: float) -> bool:
	var q := p-MINE
	if q.z > margin or absf(q.x) > 56.0+margin or q.z < -60.0-margin:
		return false
	return gallery_distance(Vector2(q.x,minf(q.z,0))) > 1.92-margin
