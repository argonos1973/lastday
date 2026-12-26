extends SceneTree

const Course = preload("res://scripts/RiverCourse.gd")
const Mountain = preload("res://scripts/HighMountainZone.gd")
var failures := 0

func check(condition: bool, message: String) -> void:
	if not condition:
		failures += 1
		push_error(message)

func _initialize() -> void:
	var reaches := {}
	var springs := 0
	var length := 0.0
	var old := Course.segments()
	var pass_reaches := Course.west_pass(old)
	for s: Dictionary in old + pass_reaches:
		if not s.has("axis"): continue
		if not reaches.has(s.reach): reaches[s.reach] = []
		reaches[s.reach].append(s)
		if s.spring: springs += 1
		length += Vector2(s.axis).length()
		check(s.a.y >= s.b.y, "Water rises on reach %s" % s.reach)
		check(s.a != s.b, "Collapsed section")
		if s.a.x >= Course.Mouth.SURFACE_SEAM_X-.01:
			check(not s.potable, "Sea section offers drinking water")
	for name_ in reaches:
		var channel: Array = reaches[name_]
		for i in range(1,channel.size()):
			var upstream: Dictionary = channel[i-1]
			var downstream: Dictionary = channel[i]
			check(upstream.b == downstream.a, "Break in centreline")
			check(upstream.wb == downstream.wa and upstream.normal_b == downstream.normal_a, "Gap between visual banks")
		var first: Dictionary = channel.front()
		var last: Dictionary = channel.back()
		check(first.a != last.b, "Closed loop on %s" % name_)
	check(springs == 2, "Missing a spring")
	check(not pass_reaches.is_empty(), "Western reach does not meet the summit river")
	if not pass_reaches.is_empty():
		var seam: Vector3 = pass_reaches.front().a
		check(Vector2(seam.x,seam.z) == Course.PASS_MOUTH and is_equal_approx(seam.y,Course.PASS_LEVEL)
				and pass_reaches.front().normal_a == Vector2.DOWN, "Misaligned western apron")
		check(reaches.headwater.any(func(s): return s.a == pass_reaches.back().b),
				"Western tributary must meet an existing upstream cross section")
	var head: Vector3 = reaches.headwater.front().a
	check(Mountain.ground_height_at(head+Vector3(0,0,-2)) > head.y, "Water must emerge from the mountain face")
	check(Mountain.ground_height_at(head+Vector3(0,0,5)) < head.y-.7, "Water begins under the mountainside")
	check(reaches.south_fork.back().b == reaches.inlet.front().a, "Southern fork has no confluence")
	check(reaches.headwater.back().b == reaches.inlet.front().a, "Mountain fork has no confluence")
	for p: Vector3 in [reaches.inlet.back().b,reaches.outlet.front().a]:
		var lake_r := (Vector2(p.x-Course.LAKE.x,p.z-Course.LAKE.z)/(Course.LAKE_SIZE*.425)).length()
		check(lake_r < .8 and is_equal_approx(p.y,Course.LAKE.y), "Tributary or outlet misses lake")
	for prop: Vector2 in [Vector2(14,-50),Vector2(58,-52),Vector2(56,38)]:
		for name_ in ["headwater","south_fork"]:
			for s: Dictionary in reaches[name_]:
				check(Course.sample(s,prop).z > 2.0, "Container in the stream at %s" % prop)
	var chunks := _check_water_chunks(reaches)
	print("RiverCourseRegression: %d springs, %d reaches, %.0f m of channels, %d surface chunks, %d failures" % [springs,reaches.size(),length,chunks,failures])
	quit(1 if failures else 0)

func _area(mesh: Mesh) -> float:
	var arrays := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var area := 0.0
	for i in range(0, indices.size(), 3):
		var a := vertices[indices[i]]
		var b := vertices[indices[i+1]]
		var c := vertices[indices[i+2]]
		area += absf((b-a).cross(c-a).y) * .5
	return area

func _check_water_chunks(reaches: Dictionary) -> int:
	var original := Course.segments()
	var chunks := Course.water_chunks(Course.water_segments())
	check(chunks.size() <= 38, "River surfaces must remain spatially batched, including the northern outflow")
	var pass_chunks := Course.water_chunks(Course.west_pass(original))
	check(not pass_chunks.is_empty() and pass_chunks.size() <= 5, "Keep the western approach batched")
	chunks.append_array(pass_chunks)
	var mainland_north := 0
	for section: Dictionary in Course.mainland_water_segments():
		if section.get("reach") == "north_river":
			mainland_north += 1
			check(section.center.z > GameConst.MOUNTAIN_NORTH,
				"Mainland water rendering must not duplicate a northern-heightfield section")
	check(mainland_north > 0 and mainland_north < preload("res://scripts/NorthRiver.gd").segments().size(),
		"Northern water rendering is split exactly once across the heightfield seam")
	var areas := {}
	var endpoints := {}
	for chunk: Dictionary in chunks:
		var mesh: Mesh = chunk.mesh
		check(mesh.get_surface_count() == 1, "Each water chunk should use one draw")
		check(mesh.get_aabb().size.length() < 150.0, "Water chunks must remain small enough to cull")
		areas[chunk.reach] = float(areas.get(chunk.reach, 0.0)) + _area(mesh)
		var arrays := mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var uv: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var across: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var flow: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		var start := INF
		var end := -INF
		for u in uv:
			start = minf(start, u.x)
			end = maxf(end, u.x)
		var by_reach: Dictionary = endpoints.get(chunk.reach, {})
		for i in vertices.size():
			check(is_zero_approx(flow[i].a), "Running water must carry its mesh flag")
			if chunk.reach == "outlet":
				var p: Vector3 = vertices[i] + chunk.origin
				check(p.x <= Course.Mouth.SURFACE_SEAM_X + .001, "River surface overlaps the sea")
				if p.x > Course.Mouth.FLARE_START_X and (uv[i].y < .001 or uv[i].y > .999):
					check(absf(absf(p.z-Course.Mouth.Z)-Course.Mouth.half_width_at(p.x)) < .002,
							"Water edge leaves the carved estuary bank")
			if not (is_equal_approx(uv[i].x, start) or is_equal_approx(uv[i].x, end)):
				continue
			var key := Vector2(snappedf(uv[i].x,.001), uv[i].y)
			var position: Vector3 = vertices[i] + chunk.origin
			if by_reach.has(key):
				var previous: Dictionary = by_reach[key]
				check(position.distance_to(previous.position) < .001, "Gap between batched surface rows")
				check(across[i].is_equal_approx(previous.across) and flow[i].is_equal_approx(previous.flow),
						"Flow jumps at a chunk boundary")
			by_reach[key] = {"position": position, "across": across[i], "flow": flow[i]}
		endpoints[chunk.reach] = by_reach
	# Outside the newly curved mouth, batching must preserve the full old
	# surface area, including both spring caps and every section after them.
	for reach in ["headwater", "south_fork", "inlet", "west_pass", "north_river"]:
		var original_area := 0.0
		var source: Array = preload("res://scripts/NorthRiver.gd").segments() if reach == "north_river" else reaches[reach]
		for segment: Dictionary in source:
			original_area += _area(Course.water_mesh(segment))
		check(absf(float(areas.get(reach,0.0))-original_area) < .02,
				"Batching changed water coverage on %s" % reach)
	return chunks.size()
