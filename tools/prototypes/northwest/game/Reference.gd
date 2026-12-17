extends SceneTree
## Only for taking a new source from a procedural game. Never feed the
## finished bake back into the sculpt or the erosion will be applied twice.
## RGB float = source height, editable weight, initial protected height.

const Mountain = preload("res://scripts/HighMountainZone.gd")
const Course = preload("res://scripts/RiverCourse.gd")

func _initialize() -> void:
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--reference="):
			out = arg.trim_prefix("--reference=")
	if out.is_empty() or FileAccess.file_exists(out):
		push_error("Pass a new --reference= path, not the original source.")
		quit(1)
		return
	var side := int(Mountain.MASSIF_SPAN) + 1
	var source := Image.create(side, side, false, Image.FORMAT_RGBF)
	var bounds := Rect2(Vector2.ONE * Mountain.MASSIF_MIN, Vector2.ONE * side).grow(35)
	var water := Course.segments().filter(func(segment):
		return bounds.has_point(Vector2(segment.center.x, segment.center.z)))
	for z in side:
		for x in side:
			var p := Vector2(x, z) + Vector2.ONE * Mountain.MASSIF_MIN
			var h := Mountain.ground_height_at(Vector3(p.x, 0, p.y))
			var road := Mountain._terrain_road_info(p)
			var radius := p.distance_to(Mountain.SUMMIT_CENTER)
			# Keep every triangle under the asphalt fixed, including off-axis bends.
			var mask := smoothstep(Mountain.ASPHALT_HALF_W + 2.0, 17, road.x) * smoothstep(40, 55, radius)
			# The last column touches the dry ground tile, not a zero-height void.
			var base := maxf(Mountain.DRY_HEIGHT, h) if road.x <= Mountain.ASPHALT_HALF_W + 2.0 else h
			for segment: Dictionary in water:
				var bank := Course.sample(segment, p).z
				mask *= smoothstep(15, 25, bank)
			source.set_pixel(x, z, Color(h, mask, base))
	var err := ResourceSaver.save(source, out, ResourceSaver.FLAG_COMPRESS)
	print("REFERENCE ", source.get_size(), " ", error_string(err))
	quit(0 if err == OK else 1)
