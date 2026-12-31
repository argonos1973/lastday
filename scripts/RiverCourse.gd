extends RefCounted
## World-space drainage, in downstream order. Adjacent sections share the exact
## same endpoints and transverse normals, including bends and the sea hand-off.
const LAKE := Vector3(250.0, .42, -307.0)
const LAKE_SIZE := Vector2(150, 90)
const Mouth = preload("res://scripts/RiverMouth.gd")
const NorthRiver = preload("res://scripts/NorthRiver.gd")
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
const BANK := 6.0
const PASS_LEVEL := 1.60
const PASS_MOUTH := Vector2(GameConst.WEST_SEAM, -28)
const PASS_RADIUS := 4.0
const PASS_DEPTH := 1.25
const PASS_FORD := Vector2(-466, -39)
# The shallow gravel fan west of the village bend runs across the meander,
# not along the tangent of the last road segment.
const VILLAGE_FORD := [Vector2(-20,-50), Vector2(-42,-54.5)]
const WEST_PASS := [
	PASS_MOUTH, Vector2(-630,-28), Vector2(-607,-34), Vector2(-588,-36),
	Vector2(-557,-28), Vector2(-534,-26),
	Vector2(-499,-35), PASS_FORD, Vector2(-448,-36), Vector2(-417,-39),
	Vector2(-393,-56), Vector2(-375,-53), Vector2(-372,-78), Vector2(-369,-99),
	Vector2(-352,-122), Vector2(-329,-130), Vector2(-308,-142), Vector2(-300,-159),
]

## Join the existing fork BELOW the spring. Do not resample its bends: the
## original chords also key drinking actions, fish and shore harvestables.
static func west_pass(course: Array) -> Array:
	var result := []
	for s: Dictionary in course:
		# Meet the nearest surveyed section transversely instead of drawing
		# two nearly parallel surfaces over the same last ten metres.
		if s.get("reach") == "headwater" and s.a.x < -295 and s.b.x >= -295:
			var join: Vector3 = s.b
			_add_reach(result, WEST_PASS + [Vector2(join.x,join.z)], "west_pass", 2*PASS_RADIUS, PASS_LEVEL, join.y)
			# Canonical point, including the final bit of the float elevation.
			result.back().b = join
			break
	return result

static func at_pass_ford(p: Vector3) -> bool:
	return absf(p.x - PASS_FORD.x) <= 4.0 and absf(p.z - PASS_FORD.y) <= 9.0

## The pass links the two surveys but belongs to neither set of drink
## triggers. Trace the sloping ribbon between its actual bank vertices.
static func pass_water_hit(sections: Array, origin: Vector3, end: Vector3) -> Vector3:
	if origin.y <= end.y:
		return Vector3.INF
	var closest := Vector3.INF
	for s: Dictionary in sections:
		if not s.potable or origin.y < s.b.y or end.y > s.a.y:
			continue
		var side_a := Vector3(s.normal_a.x,0,s.normal_a.y)*float(s.wa)
		var side_b := Vector3(s.normal_b.x,0,s.normal_b.y)*float(s.wb)
		var a: Vector3 = s.a
		var b: Vector3 = s.b
		var hit = Geometry3D.segment_intersects_triangle(origin,end,a-side_a,b-side_b,a+side_a)
		if hit == null:
			hit = Geometry3D.segment_intersects_triangle(origin,end,a+side_a,b-side_b,b+side_b)
		if hit != null:
			closest = hit
			end = closest
	return closest

static func ford_edge(p: Vector2) -> float:
	var pass_edge := (p-PASS_FORD).abs()-Vector2(4,9)
	var axis := Geometry2D.get_closest_point_to_segment(p,VILLAGE_FORD[0],VILLAGE_FORD[1])
	return minf(maxf(pass_edge.x,pass_edge.y),p.distance_to(axis)-4.0)

static func segments() -> Array:
	var result := []
	_add_reach(result, HEADWATER, "headwater", 8.0, 1.65, .64)
	_add_reach(result, SOUTH_FORK, "south_fork", 7.0, 1.30, .64)
	_add_reach(result, INLET, "inlet", 10.0, .64, LAKE.y)
	_add_reach(result, OUTLET, "outlet", 16.0, LAKE.y, SEA_Y)
	# The northern lake joins this same outlet upstream of the estuary. The
	# regional heightfield owns the centreline north of its surveyed seam; the
	# ordinary mainland riverbed owns everything south of it. Assigning whole
	# sections by their centres keeps one owner per section with no water gap.
	for section: Dictionary in NorthRiver.segments():
		if section.center.z > GameConst.MOUNTAIN_NORTH:
			result.append(section)
	result.append({"center": LAKE, "size": LAKE_SIZE, "yaw": 0.0, "reach": "lake"})
	return result


## Rendering follows the complete northern watercourse, including the part
## whose bed belongs to the regional heightfield. `segments()` remains the
## collision/navigation authority for the mainland-owned southern sections.
static func water_segments() -> Array:
	var result := []
	var inserted := false
	for section: Dictionary in segments():
		if section.get("reach") == "north_river":
			if not inserted:
				result.append_array(NorthRiver.segments())
				inserted = true
			continue
		result.append(section)
	if not inserted:
		result.append_array(NorthRiver.segments())
	return result

## The regional NorthLandscape node renders the watercourse sections owned by
## the northern heightfield. Mainland rendering uses the complementary set;
## both sides assign whole sections at the same centre rule, with no overlap or gap.
static func mainland_water_segments() -> Array:
	var result := []
	for section: Dictionary in water_segments():
		if section.get("reach") == "north_river" and section.center.z <= GameConst.MOUNTAIN_NORTH:
			continue
		result.append(section)
	return result

static func _add_reach(result: Array, controls: Array, reach: String, width: float, start_y: float, end_y: float) -> void:
	var full_depth := Mouth.DEPTH if reach == "outlet" else (1.7 if reach == "inlet" else PASS_DEPTH)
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
		if reach == "outlet":
			widths.append(2.0*Mouth.half_width_at(points[i].x))
		elif reach == "west_pass" and points[i].x < -500:
			var pool := 1.0-smoothstep(0,32,absf(points[i].x+598))
			widths.append(width + 5.0*pool)
		else:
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
	# The mouth's bell is curved; the beach cut uses the same exact width.
	if s.reach == "outlet" and p.x > Mouth.FLARE_START_X:
		width = Mouth.half_width_at(p.x)
	var lateral := (delta - t*axis).length()
	var depth := lerpf(s.depth_a,s.depth_b,t)*(1.0-smoothstep(.5,1.0,lateral/width))
	return Vector3(s.center.y+(t-.5)*(s.b.y-s.a.y),depth,lateral-width)

## Consecutive sections of a reach merged into one mesh per ~chunk_length m:
## one draw call instead of one per chord. Rows at the joints are shared, so
## UV.x (metres along the reach), UV2.x (metres across) and the per-vertex
## downstream direction (COLOR.rg, alpha 0 marks running water, B = depth/4) stay
## continuous through bends. Sections past `seam_x` belong to the sea mesh.
static func water_chunks(segments: Array, chunk_length := 110.0, seam_x := Mouth.SURFACE_SEAM_X, depth_at: Callable = Callable()) -> Array:
	var chunks := []
	var reach := ""
	var along := 0.0
	var current: Dictionary = {}
	for s: Dictionary in segments:
		if not s.has("axis"):
			continue
		if s.reach != reach:
			reach = s.reach
			along = 0.0
			current = {}
		var length := Vector2(s.axis).length()
		if s.reach == "outlet" and s.a.x >= seam_x - .01:
			along += length
			continue
		if current.is_empty() or float(current.length) >= chunk_length:
			current = {"reach": reach, "length": 0.0, "parts": []}
			chunks.append(current)
		current.parts.append({"s": s, "along": along})
		current.length = float(current.length) + length
		along += length
	var result := []
	for chunk: Dictionary in chunks:
		result.append(_chunk_mesh(chunk.parts, depth_at))
	return result

static func _chunk_mesh(parts: Array, depth_at: Callable) -> Dictionary:
	const COLUMNS := 6
	var origin := Vector3.ZERO
	for part: Dictionary in parts:
		origin += Vector3(part.s.a) + Vector3(part.s.b)
	origin /= 2.0 * parts.size()
	origin.y = 0.0
	var verts := PackedVector3Array()
	var uv := PackedVector2Array()
	var uv2 := PackedVector2Array()
	var colors := PackedColorArray()
	var normals := PackedVector3Array()
	var idx := PackedInt32Array()
	var add_row := func(endpoint: Vector3, normal: Vector2, radius: float, along_m: float, centre_depth: float) -> void:
		var flow := Color(normal.y*.5+.5, -normal.x*.5+.5, 0.0, 0.0)
		for j in range(COLUMNS+1):
			var side := 2.0*float(j)/COLUMNS-1.0
			var point := endpoint+Vector3(normal.x,0,normal.y)*side*radius
			verts.append(point-origin)
			uv.append(Vector2(along_m, float(j)/COLUMNS))
			uv2.append(Vector2(side*radius, 0.0))
			var depth: float = depth_at.call(point) if depth_at.is_valid() else centre_depth*(1.0-smoothstep(.5,1.0,absf(side)))
			flow.b = clampf(depth/4.0, 0.0, 1.0)
			colors.append(flow)
			normals.append(Vector3.UP)
	for k in range(parts.size()):
		var s: Dictionary = parts[k].s
		var start_along: float = parts[k].along
		var length := Vector2(s.axis).length()
		if k == 0:
			add_row.call(Vector3(s.a), Vector2(s.normal_a), float(s.wa), start_along, float(s.depth_a))
		# Straight estuary sections get extra rows so the water edge follows
		# the mouth's curved bell instead of chords between sections.
		var steps := 1
		if s.reach == "outlet" and maxf(s.a.x, s.b.x) > Mouth.FLARE_START_X:
			steps = maxi(1, ceili(length/1.5))
		for step in range(1, steps+1):
			var f := float(step)/steps
			var row := verts.size() / (COLUMNS+1) - 1
			var at := Vector3(s.a).lerp(Vector3(s.b), f)
			var radius := float(s.wb) if step == steps else Mouth.half_width_at(at.x)
			add_row.call(at, Vector2(s.normal_a).lerp(Vector2(s.normal_b), f).normalized(), radius, start_along+length*f, lerpf(s.depth_a,s.depth_b,f))
			for j in range(COLUMNS):
				var a := row*(COLUMNS+1)+j
				var b := a+COLUMNS+1
				idx.append_array([a,b,a+1,a+1,b,b+1])
	# Append the spring cap after all channel rows: inserting it between rows
	# would make the next section connect to the cap instead of its shared bank.
	var first: Dictionary = parts[0].s
	if first.spring:
		var forward := Vector3(first.axis.x,0,first.axis.y).normalized()
		var lateral := Vector3(first.normal_a.x,0,first.normal_a.y)
		var head := Vector3(first.a)
		var flow := colors[0]
		flow.b = clampf(float(depth_at.call(head) if depth_at.is_valid() else first.depth_a)/4.0, 0.0, 1.0)
		var centre := verts.size()
		verts.append(head-origin)
		uv.append(Vector2(parts[0].along,.5))
		uv2.append(Vector2.ZERO)
		colors.append(flow)
		normals.append(Vector3.UP)
		for j in range(13):
			var phi := PI * j / 12.0
			var point := head+(-forward*sin(phi)+lateral*cos(phi))*float(first.wa)
			verts.append(point-origin)
			uv.append(Vector2(parts[0].along-sin(phi)*float(first.wa),.5+.5*cos(phi)))
			uv2.append(Vector2(cos(phi)*float(first.wa),0.0))
			flow.b = clampf(float(depth_at.call(point))/4.0, 0.0, 1.0) if depth_at.is_valid() else 0.0
			colors.append(flow)
			normals.append(Vector3.UP)
			if j > 0: idx.append_array([centre,centre+j,centre+j+1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TEX_UV] = uv
	arrays[Mesh.ARRAY_TEX_UV2] = uv2
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = idx
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return {"origin": origin, "mesh": mesh, "reach": parts[0].s.reach}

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
