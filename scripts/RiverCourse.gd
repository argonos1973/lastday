extends RefCounted
## World-space drainage, in downstream order. Adjacent sections share the exact
## same endpoints and transverse normals, including bends and the sea hand-off.
const LAKE := Vector3(250.0, .42, -307.0)
const LAKE_SIZE := Vector2(150, 90)
const Mouth = preload("res://scripts/RiverMouth.gd")
const SEA_Y := Mouth.WATER_Y
const SEA_JOIN_X := Mouth.COAST_ORIGIN_X
const HEADWATER := [
	Vector2(-347,-246.3), Vector2(-321,-180), Vector2(-285,-171), Vector2(-255,-144),
	Vector2(-209,-135), Vector2(-172,-111), Vector2(-135,-115), Vector2(-106,-89),
	Vector2(-84,-65), Vector2(-65,-61), Vector2(-50,-68), Vector2(-28,-52),
	Vector2(-8,-66), Vector2(12,-65), Vector2(32,-71), Vector2(56,-68), Vector2(73,-57), Vector2(68,-42)]
const SOUTH_FORK := [
	Vector2(-154,403), Vector2(-118,394), Vector2(-77,399), Vector2(-36,391),
	Vector2(9,385), Vector2(35,369), Vector2(27,326), Vector2(15,300),
	Vector2(20,240), Vector2(10,180), Vector2(15,120), Vector2(8,70),
	Vector2(28,56), Vector2(50,68), Vector2(72,50), Vector2(70,32),
	Vector2(72,12), Vector2(60,-5), Vector2(72,-22), Vector2(68,-42)]
const INLET := [
	Vector2(68,-42), Vector2(95,-65), Vector2(105,-95), Vector2(130,-110),
	Vector2(145,-140), Vector2(170,-155), Vector2(180,-185), Vector2(205,-205),
	Vector2(210,-235), Vector2(230,-265), Vector2(241,-291)]
const OUTLET := [
	Vector2(284,-307), Vector2(310,-307), Vector2(325,-305), Vector2(347,-295),
	Vector2(366,-277), Vector2(388,-273), Vector2(413,-255), Vector2(437,-239),
	Vector2(465,-235), Vector2(483,-235), Vector2(Mouth.SURFACE_SEAM_X, Mouth.Z), Vector2(505,-235), Vector2(526,-235)]
const BANK := 3.0

static func segments() -> Array:
	var result := []
	_add_reach(result, HEADWATER, "headwater", 8.0, 1.65, .64)
	_add_reach(result, SOUTH_FORK, "south_fork", 7.0, 1.30, .64)
	_add_reach(result, INLET, "inlet", 10.0, .64, LAKE.y)
	_add_reach(result, OUTLET, "outlet", 16.0, LAKE.y, SEA_Y)
	result.append({"center": LAKE, "size": LAKE_SIZE, "yaw": 0.0, "reach": "lake"})
	return result

static func _add_reach(result: Array, controls: Array, reach: String, width: float, start_y: float, end_y: float) -> void:
	var full_depth := Mouth.DEPTH if reach == "outlet" else (1.7 if reach == "inlet" else 1.25)
	var points := PackedVector2Array([controls[0]])
	for i in range(controls.size()-1):
		var a: Vector2 = controls[i]
		var b: Vector2 = controls[i+1]
		var count := maxi(1, ceili(a.distance_to(b)/12.0))
		for j in range(1, count+1):
			var p := a.cubic_interpolate(b, controls[maxi(0,i-1)], controls[mini(i+2,controls.size()-1)], float(j)/count)
			# Hold the entire last reach on the coastal shelf's axis.
			if reach == "outlet" and a.x >= 465.0: p.y = -235.0
			points.append(p)
	var distance := PackedFloat32Array([0.0])
	for i in range(1, points.size()):
		distance.append(distance[-1] + points[i-1].distance_to(points[i]))
	var normals := PackedVector2Array()
	var heights := PackedFloat32Array()
	var widths := PackedFloat32Array()
	var spring := reach == "headwater" or reach == "south_fork"
	for i in range(points.size()):
		var direction := (points[mini(i+1,points.size()-1)] - points[maxi(i-1,0)]).normalized()
		normals.append(Vector2(-direction.y, direction.x))
		var t := distance[i]/distance[-1]
		if reach == "outlet": t = smoothstep(317.0, 465.0, points[i].x)
		elif reach == "inlet": t = minf(1.0, distance[i]/(distance[-1]-36.0))
		elif spring: t = .76*minf(1.0, distance[i]/120.0)+.24*t
		heights.append(lerpf(start_y, end_y, t))
		widths.append(width * (lerpf(.55,1.0,smoothstep(0,65,distance[i])) if spring else 1.0))
	for i in range(points.size()-1):
		var p := points[i]
		var q := points[i+1]
		var a := Vector3(p.x,heights[i],p.y)
		var b := Vector3(q.x,heights[i+1],q.y)
		var axis := q - p
		var width_max := maxf(widths[i],widths[i+1])
		result.append({"reach": reach, "a": a, "b": b, "axis": axis, "inv_len2": 1.0/axis.length_squared(),
			"normal_a": normals[i], "normal_b": normals[i+1], "wa": widths[i]*.5, "wb": widths[i+1]*.5,
			"center": (a+b)*.5, "size": Vector2(axis.length()+1.4,width_max), "yaw": rad_to_deg(atan2(-axis.y,axis.x)),
			"spring": spring and i == 0, "potable": reach != "outlet" or b.x < Mouth.SURFACE_SEAM_X-1.0,
			"depth_a": lerpf(.27,full_depth,smoothstep(0,12,distance[i])) if spring else full_depth,
			"depth_b": lerpf(.27,full_depth,smoothstep(0,12,distance[i+1])) if spring else full_depth})

## Surface elevation, cross-section depth and signed distance from the wet edge.
## Rounded caps unite adjacent reaches. Positive distance is dry land.
static func sample(s: Dictionary, p: Vector2) -> Vector3:
	if s.reach == "lake":
		var disp := p - Vector2(s.center.x,s.center.z)
		var radii: Vector2 = s.size * .425
		var norm := (disp / radii).length()
		var edge := (norm-1.0)*radii.y
		return Vector3(s.center.y, clampf((1.0-norm)*5.5, .18,4.0) if norm <= 1.0 else 0.0, edge)
	var axis: Vector2 = s.axis
	var delta := p-Vector2(s.center.x,s.center.z)+.5*axis
	var t := clampf(delta.dot(axis)*float(s.inv_len2), 0.0, 1.0)
	var width := lerpf(s.wa,s.wb,t)
	var lateral := (delta - t*axis).length()
	var depth := lerpf(s.depth_a,s.depth_b,t)*(1.0-smoothstep(.5,1.0,lateral/width))
	return Vector3(s.center.y+(t-.5)*(s.b.y-s.a.y),depth,lateral-width)

## Rotate the shared end rows back into each segment's local frame. Bent
## sections meet edge-to-edge instead of drawing overlapping rounded planes.
static func water_mesh(s: Dictionary) -> ArrayMesh:
	var mesh := ArrayMesh.new()
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var yaw := deg_to_rad(float(s.yaw))
	var columns := 6
	for i in range(2):
		var endpoint: Vector3 = s.a if i == 0 else s.b
		var normal: Vector2 = s.normal_a if i == 0 else s.normal_b
		var radius: float = s.wa if i == 0 else s.wb
		for j in range(columns+1):
			var side := 2.0*float(j)/columns-1.0
			var v := endpoint+Vector3(normal.x,0,normal.y)*side*radius
			verts.append((v-Vector3(s.center)).rotated(Vector3.UP,-yaw))
			uv.append(Vector2(i, float(j)/columns))
			normals.append(Vector3.UP)
	for j in range(columns):
		var b := j+columns+1
		idx.append_array([j,b,j+1,j+1,b,b+1])
	if s.spring:
		# Spring pool's semicircular upstream lip exactly meets the first row.
		var start: Vector3 = verts[columns/2]
		var origin := verts.size()
		verts.append(start)
		uv.append(Vector2(0,.5))
		normals.append(Vector3.UP)
		for j in range(13):
			var phi := PI * j / 12.0
			var radial := Vector3(-sin(phi),0,cos(phi))*float(s.wa)
			verts.append(start + radial)
			normals.append(Vector3.UP)
			uv.append(Vector2(0,.5+.5*cos(phi)))
			if j > 0: idx.append_array([origin,origin+j,origin+j+1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_INDEX] = idx
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
