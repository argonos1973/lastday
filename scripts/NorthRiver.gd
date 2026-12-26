extends RefCounted
## Shared centreline of the northern lake outflow, in downstream order.
## The same sections carve the regional terrain, feed depth/current queries and
## build the rendered water mesh. Elevations are water-surface metres.
const POINTS := [
	Vector3(-476.0, 36.50, -1122.0),
	Vector3(-445.0, 35.50, -1090.0),
	Vector3(-410.0, 34.10, -1035.0),
	Vector3(-375.0, 32.30, -980.0),
	Vector3(-335.0, 28.60, -930.0),
	Vector3(-290.0, 24.00, -880.0),
	Vector3(-245.0, 15.90, -835.0),
	Vector3(-205.0, 10.60, -790.0),
	Vector3(-175.0, 4.90, -740.0),
	Vector3(-150.0, 1.25, -695.0),
	Vector3(-125.0, 0.55, -655.0),
	Vector3(-115.0, 0.42, -640.0),
	Vector3(-60.0, 0.40, -630.0),
	Vector3(20.0, 0.38, -620.0),
	Vector3(100.0, 0.36, -610.0),
	Vector3(180.0, 0.34, -600.0),
	Vector3(260.0, 0.325, -590.0),
	Vector3(340.0, 0.31, -580.0),
	Vector3(410.0, 0.30, -560.0),
	Vector3(450.0, 0.29, -520.0),
	Vector3(458.0, 0.285, -500.0),
	Vector3(458.0, 0.282, -460.0),
	Vector3(452.0, 0.2815, -420.0),
	Vector3(446.0, 0.2808, -360.0),
	Vector3(440.0, 0.2802, -300.0),
	Vector3(437.0, 0.2795, -239.0),
]
const BANK := 6.0
const FORD_START := 592.0
const FORD_END := 632.0
const FORD_DEPTH := 0.34

static var _segments := []
static var _spatial := {}
static var _length := -1.0

const LOOKUP_CELL := 16.0
# Wet edges never reach six metres from the centreline. Placement queries use
# up to a 30 m bank margin; the extra 8 m covers half-width and segment caps.
const MAX_NEAR_MARGIN := 30.0
const LOOKUP_MARGIN := MAX_NEAR_MARGIN+8.0

static func width_at(along: float) -> float:
	return lerpf(8.4,10.6,smoothstep(470.0,1420.0,along))

static func centre_depth_at(along: float) -> float:
	# Mountain bedrock, then a shallow coastal-plain distributary which only
	# deepens as it approaches the navigable mainland outlet.
	var depth := .72
	if along > 560.0:
		depth = lerpf(.72,.38,smoothstep(560.0,660.0,along))
	if along > 1215.0:
		depth = lerpf(.38,1.12,smoothstep(1215.0,1475.0,along))
	# The Cima path crosses the young river at a stony, knee-deep ford.
	var ford := smoothstep(FORD_START-12.0,FORD_START,along)*(1.0-smoothstep(FORD_END,FORD_END+12.0,along))
	return lerpf(depth,FORD_DEPTH,ford)

static func length() -> float:
	if _length < 0.0:
		_build_segments()
	return _length

static func segments() -> Array:
	if _segments.is_empty():
		_build_segments()
	return _segments

static func _build_segments() -> Array:
	if not _segments.is_empty():
		return _segments
	var points := PackedVector3Array([POINTS[0]])
	for i in range(POINTS.size()-1):
		var a: Vector3 = POINTS[i]
		var b: Vector3 = POINTS[i+1]
		var count := maxi(1,ceili(Vector2(a.x-b.x,a.z-b.z).length()/12.0))
		for j in range(1,count+1):
			var p := a.cubic_interpolate(b,POINTS[maxi(0,i-1)],POINTS[mini(i+2,POINTS.size()-1)],float(j)/count)
			# Never let the smoothing of a bend make water flow uphill.
			p.y = minf(p.y,points[points.size()-1].y)
			points.append(p)
	var distance := PackedFloat32Array([0.0])
	for i in range(1,points.size()):
		distance.append(distance[-1]+Vector2(points[i].x-points[i-1].x,points[i].z-points[i-1].z).length())
	_length = distance[-1]
	var normals := PackedVector2Array()
	for i in range(points.size()):
		var direction := (Vector2(points[mini(i+1,points.size()-1)].x,points[mini(i+1,points.size()-1)].z) \
			- Vector2(points[maxi(i-1,0)].x,points[maxi(i-1,0)].z)).normalized()
		normals.append(Vector2(-direction.y,direction.x))
	for i in range(points.size()-1):
		var p := points[i]
		var q := points[i+1]
		var axis := Vector2(q.x-p.x,q.z-p.z)
		var width_a := width_at(distance[i])
		var width_b := width_at(distance[i+1])
		var depth_a := centre_depth_at(distance[i])
		var depth_b := centre_depth_at(distance[i+1])
		var width_max := maxf(width_a,width_b)
		_segments.append({"reach":"north_river","a":p,"b":q,"axis":axis,"inv_len2":1.0/axis.length_squared(),
			"normal_a":normals[i],"normal_b":normals[i+1],"wa":width_a*.5,"wb":width_b*.5,
			"center":(p+q)*.5,"size":Vector2(axis.length()+1.4,width_max),"yaw":rad_to_deg(atan2(-axis.y,axis.x)),
			"spring":false,"potable":true,"depth_a":depth_a,"depth_b":depth_b,
			"along_a":distance[i],"along_b":distance[i+1]})
	_spatial.clear()
	for index in range(_segments.size()):
		var section: Dictionary = _segments[index]
		var a: Vector3 = section.a
		var b: Vector3 = section.b
		var min_x := minf(a.x,b.x)-LOOKUP_MARGIN
		var max_x := maxf(a.x,b.x)+LOOKUP_MARGIN
		var min_z := minf(a.z,b.z)-LOOKUP_MARGIN
		var max_z := maxf(a.z,b.z)+LOOKUP_MARGIN
		for cx in range(floori(min_x/LOOKUP_CELL),floori(max_x/LOOKUP_CELL)+1):
			for cz in range(floori(min_z/LOOKUP_CELL),floori(max_z/LOOKUP_CELL)+1):
				var cell := Vector2i(cx,cz)
				if not _spatial.has(cell):
					_spatial[cell] = []
				_spatial[cell].append(index)
	return _segments


static func _sample_section(s: Dictionary, p: Vector2) -> Vector3:
	var axis: Vector2 = s.axis
	var delta := p-Vector2(s.center.x,s.center.z)+.5*axis
	var t := clampf(delta.dot(axis)*float(s.inv_len2),0.0,1.0)
	var width := lerpf(float(s.wa),float(s.wb),t)
	var lateral := (delta-t*axis).length()
	var depth := lerpf(float(s.depth_a),float(s.depth_b),t)*(1.0-smoothstep(.5,1.0,lateral/width))
	return Vector3(s.center.y+(t-.5)*(s.b.y-s.a.y),depth,lateral-width)

## Returns the closest section in the same elevation/depth/edge convention as
## RiverCourse.sample, plus metres downstream and the local width and axis.
static func sample(point: Vector2) -> Dictionary:
	var best := {}
	var best_edge := INF
	segments()
	var cell := Vector2i(floori(point.x/LOOKUP_CELL),floori(point.y/LOOKUP_CELL))
	for index: int in _spatial.get(cell,[]):
		var s: Dictionary = _segments[index]
		var v := _sample_section(s,point)
		# Interior projections compete by how far inside the water they are.
		# At chord joints a clamped neighbour can otherwise win with a nearly-dry
		# edge sample and erase the centre depth. Dry projections still compete
		# by their ordinary positive distance from the wet edge.
		var better := false
		if v.z < 0.0:
			better = best_edge >= 0.0 or v.z < best_edge
		elif best_edge >= 0.0:
			better = v.z < best_edge
		if better:
			var axis: Vector2 = s.axis
			var t := clampf(((point-Vector2(s.center.x,s.center.z)+.5*axis).dot(axis))*float(s.inv_len2),0.0,1.0)
			best = {"surface":v.x,"depth":v.y,"edge":v.z,
				"along":lerpf(float(s.along_a),float(s.along_b),t),
				"width":lerpf(float(s.wa),float(s.wb),t),"axis":axis.normalized()}
			best_edge = v.z
	return best

static func depth_at(p: Vector3) -> float:
	var section := sample(Vector2(p.x,p.z))
	if section.is_empty() or float(section.edge) >= 0.0:
		return 0.0
	return maxf(0.0,float(section.depth))

static func water_at(point: Vector2) -> bool:
	var s := sample(point)
	return not s.is_empty() and s.edge < 0.0

static func ford_at(point: Vector2) -> bool:
	var s := sample(point)
	return not s.is_empty() and s.edge < float(s.width)+1.2 \
		and float(s.along) >= FORD_START-4.0 and float(s.along) <= FORD_END+4.0


## The Z=-640…-500 apron belongs to the ordinary mainland riverbed. These
## regional helpers expose the same carved channel where the older flat ground
## query would otherwise know nothing about the distributary.
static func in_outflow_plain(p: Vector3) -> bool:
	return p.z >= -640.5 and p.z <= -499.5 and p.x >= -140.0 and p.x <= 485.0

static func outflow_depth(p: Vector3, _ground := .1) -> float:
	return depth_at(p) if in_outflow_plain(p) else 0.0

static func outflow_surface(p: Vector3) -> float:
	if not in_outflow_plain(p):
		return -INF
	var section := sample(Vector2(p.x,p.z))
	if section.is_empty() or float(section.edge) >= 0.0:
		return -INF
	return float(section.surface)

static func outflow_current(p: Vector3) -> Vector3:
	var depth := outflow_depth(p)
	if depth <= .02:
		return Vector3.ZERO
	var section := sample(Vector2(p.x,p.z))
	var axis: Vector2 = section.axis
	return Vector3(axis.x,0.0,axis.y)*(.20+.30*clampf(depth/.55,0.0,1.0))

static func vegetation_clearance(point: Vector2, margin := 0.0) -> bool:
	var s := sample(point)
	return not s.is_empty() and s.edge < BANK*.55+margin
