extends RefCounted
## Shared foot route from the first valley's trail, through the low eastern
## pass, down to the northern beach and up the vegetated coastal flank. The
## line is deliberately explicit: it starts on an existing path and every new
## expansion can validate the same coordinates on foot, by bot and on the map.

const High = preload("res://scripts/HighPass.gd")

# First line: junction on the Cima-lake trail -> low pass -> dry beach.
# Second line: the beach junction at (448,-660) -> high green collado.
const LINES := [
	[
		Vector2(-114.5,-661.0), Vector2(-70.0,-658.0), Vector2(-20.0,-662.0),
		Vector2(40.0,-658.0), Vector2(100.0,-662.0), Vector2(160.0,-658.0),
		Vector2(220.0,-662.0), Vector2(280.0,-658.0), Vector2(340.0,-661.0),
		Vector2(384.0,-660.0), Vector2(416.0,-660.0), Vector2(448.0,-660.0),
		Vector2(470.0,-662.0), Vector2(490.0,-666.0), Vector2(508.0,-672.0),
		Vector2(522.0,-674.0), Vector2(532.0,-676.0), Vector2(532.0,-680.0),
	],
	[
		Vector2(448.0,-660.0), Vector2(476.0,-676.0), Vector2(500.0,-700.0),
		Vector2(508.0,-728.0), Vector2(508.0,-760.0),
		Vector2(504.0,-784.0), Vector2(504.0,-816.0), Vector2(508.0,-848.0),
		Vector2(524.0,-876.0), Vector2(528.0,-908.0), Vector2(516.0,-936.0),
		Vector2(516.0,-968.0), Vector2(516.0,-1000.0), Vector2(520.0,-1032.0),
		Vector2(524.0,-1064.0), Vector2(520.0,-1092.0), Vector2(516.0,-1120.0),
		Vector2(520.0,-1148.0), Vector2(508.0,-1172.0), Vector2(500.0,-1200.0),
	],
]

# Heights at the two lines' control points. The shared junction has one
# grade on both branches. Bake a level tread instead of painting a path on
# the original cliff (up to 1.93 m of crossfall per metre).
const GRADES := [
	[.14,.4,1.0,3.2,5.8,6.8,9.8,12.5,16.6,16.0,12.8,8.6,7.0,5.4,3.2,.28,.5,.44],
	[8.6,12.2,17.5,23.4,31.8,39.5,46.7,51.4,54.0,59.0,65.6,69.8,74.4,79.0,84.0,89.8,98.0,106.5,115.0,123.7],
]

static func info(x: float, z: float) -> Vector3:
	if x < -140.0 or z > -630.0 or (x < 380.0 and z < -720.0):
		return Vector3(INF,0,0)
	var point := Vector2(x,z)
	var best := INF
	var best_along := 0.0
	var grade := 0.0
	var travelled := 0.0
	for branch in LINES.size():
		var line: Array = LINES[branch]
		for i in range(1,line.size()):
			var a: Vector2 = line[i-1]
			var b: Vector2 = line[i]
			var ab := b-a
			var length := ab.length()
			if length <= .001:
				continue
			var t := clampf((point-a).dot(ab)/(length*length),0.0,1.0)
			var closest := a+ab*t
			var d := point.distance_to(closest)
			if d < best:
				best = d
				best_along = travelled+length*t
				grade = lerpf(GRADES[branch][i-1],GRADES[branch][i],t)
			travelled += length
	return Vector3(best,best_along,grade)

static func bench(x: float, z: float, natural: float) -> float:
	var path := info(x,z)
	var weight := (1.0-smoothstep(5.0,19.0,path.x))*smoothstep(45.0,130.0,path.y)
	weight *= smoothstep(0.0,11.0,GameConst.MOUNTAIN_NORTH-z)
	return lerpf(natural,path.z,weight)

static func distance(x: float, z: float) -> float:
	return minf(info(x,z).x,High.trail_distance(x,z))

static func clearance_width(along: float) -> float:
	# The junction and beach are a little wider; the mountain flank remains a
	# footpath rather than a bulldozed road.
	return lerpf(3.6,2.65,smoothstep(60.0,180.0,along))

static func clears_vegetation(x: float, z: float) -> bool:
	if z > GameConst.MOUNTAIN_NORTH+8.0 or z < GameConst.NORTH_FAR:
		return false
	var inf := info(x,z)
	return inf.x < clearance_width(inf.y) or High.trail_distance(x,z) < 4.25

static func trail_factor(x: float, z: float) -> float:
	return clampf(distance(x,z)/13.0,0.0,1.0)

static func points() -> Array:
	var result := []
	for line: Array in LINES:
		result.append_array(line)
	return result
