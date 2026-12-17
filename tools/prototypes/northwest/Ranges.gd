extends "res://TerrainBake.gd"
## Rotated and overlapping ridges cannot share one world-space heightfield.
## Pack their local grids into editable Terrain3D regions, with a gutter
## between stamps. Neither the atlas coordinates nor the plugin ship.
const SURVEY := preload("res://RidgeReference.res")
const WIDTH := 1024
const GUTTER := 3
const REGION := 256
const RIDGE_CELLS := 38
const SUBDIVISIONS := 3
const COAST := "../../../assets/models/environment/east_coast/islands.tres"
const COAST_OFFSET := Vector2(510, 684)

var patches: Array[Dictionary] = []
var output := "res://output/mountains"

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	for arg in args:
		if arg.begins_with("--output="):
			output = arg.trim_prefix("--output=")
	var folder := output.path_join("regions")
	var sculpt := "--sculpt" in args
	if sculpt == ("--bake" in args) or output.is_empty():
		push_error("Use --sculpt with a new output directory, or --bake to keep hand edits")
		quit(1)
		return
	if sculpt and (DirAccess.make_dir_recursive_absolute(folder) != OK or not DirAccess.get_files_at(folder).is_empty()):
		push_error("Refusing to replace Terrain3D regions: " + folder)
		quit(1)
		return
	var source := _layout()
	if source == null:
		quit(1)
		return
	if sculpt:
		# Look up a world position or an island name before painting the
		# atlas in Ranges.tscn. One atlas metre is one local grid sample.
		var index := FileAccess.open(output.path_join("atlas.tsv"), FileAccess.WRITE)
		if not index:
			push_error("Cannot write the Terrain3D patch index")
			quit(1)
			return
		index.store_line("site\tx\tz\twidth\tdepth")
		for patch in patches:
			var rect: Rect2i = patch.rect
			index.store_line("%s\t%d\t%d\t%d\t%d" % [patch.key, rect.position.x, rect.position.y, rect.size.x, rect.size.y])
		index.close()
		var editor := _terrain()
		var maps: Array[Image] = [source, null, null]
		editor.data.import_images(maps, Vector3.ZERO)
		for patch in patches:
			_sculpt(editor.data, patch)
			_paint(editor.data, patch)
		editor.data.calc_height_range(true)
		editor.data.update_maps()
		editor.data.save_directory(folder)
		editor.free()
	var terrain := _terrain()
	terrain.data.load_directory(folder)
	var count := terrain.data.get_region_count()
	var bounds := terrain.data.get_height_range()
	var ok := count == source.get_width() * source.get_height() / (REGION * REGION) \
		and bounds.is_finite() and bounds.x >= -6.0 and bounds.y > 0 and _bake(terrain.data)
	print("REGIONS Terrain3D ", count, " atlas=", source.get_size(), " patches=", patches.size(), " range=", bounds, " ok=", ok)
	terrain.free()
	quit(0 if ok else 1)

func _layout() -> Image:
	for hill: Dictionary in SURVEY.get_meta("hills"):
		patches.append(_mainland(hill))
	var coast := load(ProjectSettings.globalize_path("res://").path_join(COAST).simplify_path())
	if coast == null:
		push_error("Missing Blender coast survey")
		return null
	var islands: Dictionary = JSON.parse_string(coast.get_meta("json"))
	for field: Dictionary in islands.fields:
		if field.name == "Faro del Oeste": # Study only; not part of the game.
			continue
		# The landing shelves, trails, forest roots, camps and lighthouse are
		# surveyed. Paint the relief but lock the entire Blender lattice.
		var heights := PackedFloat32Array(field.heights)
		var image := Image.create_from_data(field.nx, field.nz, false, Image.FORMAT_RF, heights.to_byte_array())
		patches.append({"key": field.name, "raw": image, "step": Vector2.ONE * field.step,
			"origin": Vector2(field.x, field.z), "wear": field.wear, "peak": field.heights.max()})
	# Equal-size stamps must retain their atlas locations after a rebake.
	patches.sort_custom(func(a, b):
		if a.raw.get_height() == b.raw.get_height():
			return str(a.key) < str(b.key)
		return a.raw.get_height() > b.raw.get_height())
	var cursor := Vector2i.ONE * GUTTER
	var bottom := 0
	for patch in patches:
		var size: Vector2i = patch.raw.get_size()
		if cursor.x + size.x + GUTTER > WIDTH:
			cursor = Vector2i(GUTTER, bottom + GUTTER)
		patch.rect = Rect2i(cursor, size)
		cursor.x += size.x + GUTTER * 2
		bottom = maxi(bottom, cursor.y + size.y + GUTTER)
	var image := Image.create(WIDTH, ceili(float(bottom) / REGION) * REGION, false, Image.FORMAT_RF)
	for patch in patches:
		image.blit_rect(patch.raw, Rect2i(Vector2i.ZERO, patch.rect.size), patch.rect.position)
	return image

func _mainland(hill: Dictionary) -> Dictionary:
	var center := Vector2(hill.pos.x, hill.pos.z)
	var cells: int = hill.cells
	var factor := SUBDIVISIONS if cells == RIDGE_CELLS else 1
	var step: Vector2 = hill.step / factor
	var side := cells * factor + 1
	var heights: PackedFloat32Array = hill.heights
	var peak := float(Array(heights).max())
	var raw := Image.create(side, side, false, Image.FORMAT_RF)
	var mask := Image.create(side, side, false, Image.FORMAT_RF)
	for z in side:
		for x in side:
			# Subdivide the two survey triangles, not a bilinear quad. This
			# preserves the exact ground under every locked footstep.
			var ix := mini(x / factor, cells-1)
			var iz := mini(z / factor, cells-1)
			var i := iz * (cells+1) + ix
			var j := i + cells + 1
			var u := float(x - ix * factor) / factor
			var v := float(z - iz * factor) / factor
			var h := heights[i] + u * (heights[i+1]-heights[i]) + v * (heights[j]-heights[i])
			if u + v > 1:
				h = heights[j+1] + (1-u) * (heights[j]-heights[j+1]) + (1-v) * (heights[i+1]-heights[j+1])
			raw.set_pixel(x, z, Color(h, 0, 0))
			# Leave the walkable knolls, road aprons and summit elevations intact.
			if factor > 1:
				var guard := smoothstep(1.8, 6.0, h) * (1.0 - smoothstep(.86, .98, h / peak))
				mask.set_pixel(x, z, Color(guard, 0, 0))
	var radius := 1.0 + step.length()
	var reach := Vector2.ONE * (radius + 3.0) / step
	for site: Vector2 in hill.sites:
		var p := (site - center).rotated(hill.yaw_rad) / step + Vector2.ONE * (side-1) * .5
		var lo := Vector2i((p - reach).floor()).max(Vector2i.ZERO)
		var hi := Vector2i((p + reach).ceil()).min(Vector2i.ONE * side)
		for z in range(lo.y, hi.y):
			for x in range(lo.x, hi.x):
				var d := ((Vector2(x,z) - p) * step).length()
				var weight := minf(mask.get_pixel(x,z).r, smoothstep(radius, radius+3, d))
				mask.set_pixel(x, z, Color(weight, 0, 0))
	return {"key": Vector2i(center.round()), "raw": raw, "mask": mask, "peak": peak, "step": step,
		"center": center, "yaw": hill.yaw_rad, "size": Vector3(hill.radius_x, hill.height, hill.radius_z)}

func _sculpt(data: Terrain3DData, patch: Dictionary) -> void:
	if not patch.has("mask") or patch.raw.get_width() <= RIDGE_CELLS + 1:
		return
	var raw: Image = patch.raw
	var mask: Image = patch.mask
	var size := raw.get_size()
	var center := Vector2(size-Vector2i.ONE) * .5
	var start: Vector2i = patch.rect.position
	var seed_angle := folds.get_noise_2dv(patch.center)
	var peak: float = patch.peak
	for z in size.y:
		for x in size.x:
			var weight := mask.get_pixel(x,z).r
			if weight == 0:
				continue
			var delta := Vector2(x,z) - center
			var world: Vector2 = patch.center + (delta * patch.step).rotated(-patch.yaw)
			var warp := Vector2(folds.get_noise_2dv(world), folds.get_noise_2d(world.y + 47, -world.x))
			var q := (delta / center).rotated(seed_angle * .55) + warp * .065
			var uv := q * Vector2(.48, .57) + Vector2(.5, .59 + .18 * seed_angle)
			var spurs := _brush(flutes, uv)
			var basins := _brush(erosion, q.rotated(patch.yaw) * .42 + Vector2(.49, .51))
			var channel := absf(folds.get_noise_2d(world.x - .64 * world.y, world.y * .45))
			var relief := (spurs - .43) * .18 + (basins - .40) * .27 + warp.x * .062
			relief -= (1.0 - smoothstep(0, .29, channel)) * .065
			var h := raw.get_pixel(x,z).r
			# Round the old coarse facets before cutting the branching gullies.
			var d := mini(3, mini(mini(x,z), size.x-1-maxi(x,z)))
			var around := raw.get_pixel(x-d,z).r + raw.get_pixel(x+d,z).r \
				+ raw.get_pixel(x,z-d).r + raw.get_pixel(x,z+d).r
			var lift := (around * .25 - h) * .5 + relief * minf(peak, 1.6 * h)
			# Roll off raised spurs before the surveyed summit. A hard cap
			# shears off several neighbouring peaks at exactly the same level.
			if lift > 0:
				lift *= (peak - h) / (peak - h + lift)
			data.set_height(Vector3(start.x+x, 0, start.y+z), h + lift * weight)

func _paint(data: Terrain3DData, patch: Dictionary) -> void:
	var rect: Rect2i = patch.rect
	var step: Vector2 = patch.step
	var island := patch.has("wear")
	for z in rect.size.y:
		for x in rect.size.x:
			var p := Vector3(rect.position.x+x, 0, rect.position.y+z)
			var h := data.get_height(p)
			var dx := data.get_height(p+Vector3.RIGHT) - data.get_height(p+Vector3.LEFT)
			var dz := data.get_height(p+Vector3.BACK) - data.get_height(p+Vector3.FORWARD)
			var slope := .5 * (Vector2(dx,dz) / step).length()
			var local := Vector2(x,z) * step
			var world: Vector2
			if island:
				world = patch.origin + local + COAST_OFFSET
			else:
				world = patch.center + (local - Vector2(rect.size-Vector2i.ONE) * step * .5).rotated(-patch.yaw)
			var crown := smoothstep(.52, .94, h / patch.peak) * smoothstep(7, 21, patch.peak)
			if island:
				crown *= smoothstep(.19, .51, slope)
			_paint_sample(data, p, Vector3(world.x, h, world.y), slope, crown)

func _bake(data: Terrain3DData) -> bool:
	var atlas := data.layered_to_image(Terrain3DRegion.TYPE_HEIGHT)
	var grids := {}
	var sizes := {}
	var meshes := {}
	var island_floors := {}
	var triangles := 0
	for patch in patches:
		var raw := atlas.get_region(patch.rect)
		var mesh := _bake_patch(data, patch, raw)
		if not mesh or grids.has(patch.key):
			push_error("Invalid or duplicate Terrain3D patch " + str(patch.key))
			return false
		triangles += mesh.surface_get_array_index_len(0) / 3
		grids[patch.key] = raw
		meshes[patch.key] = mesh
		if patch.has("wear"):
			# The island diagonal is mirrored. A rotated HeightMapShape3D
			# misses exact grid points at longitudes over a kilometre away.
			var shape := ConcavePolygonShape3D.new()
			shape.set_faces(mesh.get_faces())
			island_floors[patch.key] = shape
		else:
			sizes[patch.key] = patch.size
	print("BAKE triangles=", triangles, " grids=", grids.size())
	var heights := Resource.new()
	heights.set_meta("grids", grids)
	heights.set_meta("sizes", sizes)
	heights.set_meta("island_floors", island_floors)
	var visuals := Resource.new()
	visuals.set_meta("meshes", meshes)
	return ResourceSaver.save(heights, output.path_join("heights.res"), ResourceSaver.FLAG_COMPRESS) == OK \
		and ResourceSaver.save(visuals, output.path_join("meshes.res"), ResourceSaver.FLAG_COMPRESS) == OK

func _bake_patch(data: Terrain3DData, patch: Dictionary, raw: Image) -> ArrayMesh:
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var island := patch.has("wear")
	var size := raw.get_size()
	var start: Vector2i = patch.rect.position
	var step: Vector2 = patch.step
	var origin: Vector2 = patch.origin if island else -Vector2(size-Vector2i.ONE) * step * .5
	for z in size.y:
		for x in size.x:
			var p := Vector3(start.x+x, 0, start.y+z)
			var h := raw.get_pixel(x,z).r
			var rock := _rock(data,p)
			var fixed: bool = island or patch.mask.get_pixel(x,z).r == 0
			if not is_finite(h) or h < -6 or h > patch.peak + .001 or h != data.get_height(p) or rock < 0 \
					or (fixed and h != patch.raw.get_pixel(x,z).r):
				push_error("Invalid paint/height or edited protected point at " + str(p))
				return null
			var i := z * size.x + x
			var local := origin + Vector2(x,z) * step
			if island:
				# Blender's +Y points north. Retain the beach fringe, wet
				# sand and UV2.x path/compound wear alongside the rock paint.
				var drift := .35*sin(local.x*.13 - sin(local.y*.09)) + .18*cos(local.y*.23)
				surface.set_uv(Vector2(smoothstep(.65, 3.85, h+drift), clampf((.65-h)/.8, 0, 1)))
				surface.set_uv2(Vector2(patch.wear[i] / 255.0, 0))
			surface.set_color(_paint_color(raw, x, z, rock, step))
			surface.add_vertex(Vector3(local.x, h, local.y))
			if not x or not z:
				continue
			var a := i - size.x - 1
			if island:
				# The Blender survey reverses Z, hence the other diagonal.
				for index in [a,a+1,i, a,i,i-1]:
					surface.add_index(index)
			elif h > 0 or raw.get_pixel(x-1,z).r > 0 or raw.get_pixel(x,z-1).r > 0 or raw.get_pixel(x-1,z-1).r > 0:
				for index in [a,a+1,i-1, a+1,i,i-1]:
					surface.add_index(index)
	return _mesh(surface)
