extends RefCounted
## The first point is the refuge junction. The last is the surveyed north
## bank of Valdebruma. Only the new mountain grades are authored here: south
## of the joint the path follows the existing forest and dam deck.
const Airbase = preload("res://scripts/NorthAirbase.gd")
const High = preload("res://scripts/HighPass.gd")
const MINE := Vector3(-2176,76,-1032)
const LANDING := Vector3(-2176,76,-964)
const PORTAL := 24.0
const MOUTH := MINE+Vector3(PORTAL,0,0)
# Fixed survey relative to the mouth bench. Each 1:5 incline finishes on a
# level turnout. Only the first point intersects the outdoor walking guide.
const LEVELS := [Vector3(24,-20,-126),Vector3(-102,-40,-126),Vector3(-102,-60,-254)]
const DECLINE := [
	Vector3(PORTAL,0,0),Vector3(24,0,-12),Vector3(24,-20,-112),LEVELS[0],
	Vector3(12,-20,-126),Vector3(-88,-40,-126),LEVELS[1],
	Vector3(-102,-40,-140),Vector3(-102,-60,-240),LEVELS[2],
	Vector3(-124,-60,-254),Vector3(-146,-60,-270),
]
const HEADINGS := [
	[LEVELS[0],Vector3(47,-20,-126),Vector3(71,-20,-120)],
	[LEVELS[1],Vector3(-129,-40,-126),Vector3(-149,-40,-138)],
	[LEVELS[2],Vector3(-102,-60,-282),Vector3(-90,-60,-296)],
]
const DRIVES := [DECLINE]+HEADINGS
const FACES := [HEADINGS[0][-1],HEADINGS[1][-1],HEADINGS[2][-1],DECLINE[-1]]
const ROOMS := LEVELS+FACES
# Surveyed wall normals, clear of the machinery and the arriving tracks.
const VEIN_YAWS := [-158.0,116.0,0.0,67.0]
const WORKINGS := Rect2(MINE.x-162,MINE.z-306,244,308)
# Only the first 40 m of the decline intersect the outdoor survey. Beyond
# the cut the complete height map remains in place over the underground roof.
const CUT := Rect2(MOUTH.x-8,MOUTH.z-48,16,40)
const HALF_WIDTH := 3.2
const HEADFRAME := Vector3(9,0,8.5)
# Turnout on the main line, wagon centre and straight track beyond its axles.
const SIDINGS := [
	[Vector3(PORTAL,0,21),Vector3(18.8,0,10.5),Vector3(0,0,-6)],
	[LEVELS[1]+Vector3(0,0,-9),LEVELS[1]+Vector3(-2.55,0,1.96),Vector3(0,0,2.45)],
	[FACES[0]+Vector3(-10.4,0,-2.6),FACES[0]+Vector3(-1,0,-3.2),Vector3(2.8,0,.7)],
	[FACES[3]+Vector3(8.8,0,6.4),FACES[3]+Vector3(-2.82,0,1.82),Vector3(-2.2,0,-1.6)],
]
const BENCHES := [Vector3(28.3,0,6.3),LEVELS[0]+Vector3(3.1,0,3.35),LEVELS[1]+Vector3(2.8,0,3.35)]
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
static var DAM_PATH := High.Grade.fillets([
	Vector2(-3681,GameConst.MOUNTAIN_NORTH), Vector2(-3681,-603), Vector2(-3688,-560),
	Vector2(-3675,-494), Vector2(-3681,-449), Vector2(-3685,-400), Vector2(-3680,-358),
	Vector2(-3684,-307), Vector2(-3692,-269), Vector2(-3685,-222), Vector2(-3670,-192),
	Vector2(-3672,-145), Vector2(-3684,-103), Vector2(-3680,-66), Vector2(-3681,4),
	Vector2(-3681,420),
],13)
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
const CELL := 48.0
static var _nearby := {}
static var _pass: Array

static func graded() -> Array:
	if _pass.is_empty():
		_pass = High.Grade.curve(SPINE)
	return _pass

static func spine() -> Array:
	var points := []
	for p: Vector3 in graded():
		points.append(Vector2(p.x,p.z))
	return points

static func galleries(line: Array = DECLINE) -> Array:
	var points := []
	for p: Vector3 in line:
		points.append(Vector2(MINE.x+p.x,MINE.z+p.z))
	return points

static func vein_frame(i: int) -> Transform3D:
	var facing := Basis(Vector3.UP,deg_to_rad(VEIN_YAWS[i]))
	return Transform3D(facing,FACES[i]-facing.z*6.16)

## Vertical sets, including on the inclines. Keep the full bell of every
## junction open for the cross tracks and the side routes to the faces.
static func sets(drive: Array) -> Array[Transform3D]:
	var frames: Array[Transform3D] = []
	for i in range(1,drive.size()):
		var a: Vector3 = drive[i-1]
		var b: Vector3 = drive[i]
		var along := Vector3(b.x-a.x,0,b.z-a.z)
		var facing := Basis.looking_at(along)
		var count := ceili(along.length()/6.0)
		for step in count:
			var p := a.lerp(b,float(step)/count)
			if p == DECLINE[0]:
				p.z = .86
			if not ROOMS.any(func(room: Vector3): return room.distance_squared_to(p)<9*9):
				frames.append(Transform3D(facing,p))
	return frames

static func paths() -> Array:
	# Keep underground track out of the surface masks, tree spacing and roads.
	return [spine(), DAM_PATH, [Vector2(MOUTH.x,MOUTH.z+32),Vector2(MOUTH.x,MOUTH.z)],
		[Vector2(MINE.x,MINE.z+32),Vector2(LANDING.x,LANDING.z)]] \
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

# Signed lateral clearance, surveyed rail bed and crown above that bed.
# All three dimensions are shared by the offline rock cut and both peers.
static func section(q: Vector2) -> Vector3:
	var nearest := INF
	var grade := 0.0
	for drive: Array in DRIVES:
		for i in range(1,drive.size()):
			var a: Vector3 = drive[i-1]
			var b: Vector3 = drive[i]
			var along := Vector2(b.x-a.x,b.z-a.z)
			var offset := q-Vector2(a.x,a.z)
			var t := clampf(offset.dot(along)/along.length_squared(),0,1)
			var d := (offset-along*t).length_squared()
			if d < nearest:
				nearest = d
				grade = lerpf(a.y,b.y,t)
	var clearance := HALF_WIDTH-sqrt(nearest)
	var crown := 4.85
	for room: Vector3 in ROOMS:
		var radius := 8.2 if room in LEVELS else 6.6
		var distance := q.distance_to(Vector2(room.x,room.z))
		clearance = maxf(clearance,radius-distance)
		crown = maxf(crown,4.85+3.15*(1.0-smoothstep(1,radius+3,distance)))
	return Vector3(clearance,grade,crown)

static func floor_y(p: Vector3) -> float:
	if p.z > MOUTH.z or not WORKINGS.has_point(Vector2(p.x,p.z)):
		return -INF
	var cut := section(Vector2(p.x-MINE.x,p.z-MINE.z))
	var floor := MINE.y+cut.y
	if cut.x < -.36 or p.y < floor-.6 or p.y > floor+cut.z+.42:
		return -INF
	return floor

static func inside_gallery(p: Vector3) -> bool:
	return p.z < MOUTH.z-.5 and floor_y(p) > -INF

static func under_rock(p: Vector3, margin := 0.0) -> bool:
	# Animals plan in XZ before their feet are snapped to the survey.
	var xz := Vector2(p.x,p.z)
	return p.z <= MINE.z+margin and (YARD.grow(margin).has_point(xz) \
		or (WORKINGS.grow(margin).has_point(xz) and section(xz-Vector2(MINE.x,MINE.z)).x >= -1.0-margin))

static func blocked(p: Vector3, margin: float) -> bool:
	if p.z > MINE.z+margin or not WORKINGS.has_point(Vector2(p.x,p.z)):
		return false
	var q := p-MINE
	var cut := section(Vector2(q.x,minf(q.z,0)))
	if cut.x < -1.5 and not YARD.has_point(Vector2(p.x,p.z)):
		return q.y < -.6
	return cut.x < 1.0+margin or absf(q.y-cut.y)>3.0
