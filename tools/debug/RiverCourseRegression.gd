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
	for s: Dictionary in Course.segments():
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
	print("RiverCourseRegression: %d springs, %d reaches, %.0f m of channels, %d failures" % [springs,reaches.size(),length,failures])
	quit(1 if failures else 0)
