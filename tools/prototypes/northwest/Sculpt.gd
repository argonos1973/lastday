extends SceneTree
## Standalone authoring project. No Terrain3D classes or files enter the game.
const SOURCE: Image = preload("res://Reference.res")
const FIRST := -510
const ORIGIN := -512
const SIDE := 291
const BRUSHES := "res://addons/terrain_3d/brushes/"

# Two watersheds and their broken spurs, in world metres (x, elevation, z).
const RIDGES := [
	[Vector3(-484,66,-430), Vector3(-478,78,-443), Vector3(-466,91,-450),
	 Vector3(-457,93,-457), Vector3(-453,86,-464), Vector3(-442,87,-470),
	 Vector3(-419,63,-478), Vector3(-404,67,-471), Vector3(-394,60,-475),
	 Vector3(-373,80,-475), Vector3(-365,81,-474), Vector3(-358,75,-469),
	 Vector3(-349,70,-477), Vector3(-327,49,-481), Vector3(-313,54,-471),
	 Vector3(-303,53,-465), Vector3(-291,75,-457), Vector3(-285,74,-460),
	 Vector3(-275,63,-466), Vector3(-268,65,-465), Vector3(-239,19,-446)],
	[Vector3(-458,54,-253), Vector3(-454,62,-263), Vector3(-472,44,-279),
	 Vector3(-478,47,-286), Vector3(-487,32,-302), Vector3(-487,56,-331),
	 Vector3(-482,69,-351), Vector3(-486,74,-369), Vector3(-481,46,-400),
	 Vector3(-486,62,-413), Vector3(-484,66,-430)],
	[Vector3(-291,75,-457), Vector3(-284,56,-447), Vector3(-267,47,-433),
	 Vector3(-262,35,-419), Vector3(-240,9,-411)],
	[Vector3(-453,86,-464), Vector3(-435,65,-450), Vector3(-416,53,-456)],
	[Vector3(-459,60,-262), Vector3(-437,42,-252), Vector3(-417,17,-238)],
	# Lower spurs below the road. Leave open gullies between them.
	[Vector3(-293,50,-408), Vector3(-282,39,-398), Vector3(-265,29,-395),
	 Vector3(-251,12,-377)],
	[Vector3(-298,49,-374), Vector3(-284,39,-368), Vector3(-277,37,-359),
	 Vector3(-257,14,-347), Vector3(-250,5,-337)],
	[Vector3(-318,46,-332), Vector3(-298,33,-325), Vector3(-283,22,-311),
	 Vector3(-269,10,-313)],
]

var erosion := Image.load_from_file(BRUSHES + "terrain4.exr")
var flutes := Image.load_from_file(BRUSHES + "terrain3.exr")
var folds := FastNoiseLite.new()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var sculpt := "--sculpt" in OS.get_cmdline_user_args()
	if SOURCE.get_size() != Vector2i(SIDE, SIDE) or SOURCE.get_format() != Image.FORMAT_RGBF:
		push_error("Regenerate Reference.res from the game before sculpting.")
		quit(1)
		return
	if sculpt:
		for folder in ["res://data", "res://original"]:
			DirAccess.make_dir_recursive_absolute(folder)
			if not DirAccess.get_files_at(folder).is_empty():
				push_error("Use empty data/ and original/ directories or --bake to keep hand edits.")
				quit(1)
				return
		for original in [true, false]:
			var editor := _terrain()
			_import_reference(editor.data)
			if not original:
				_sculpt(editor.data)
			_paint(editor.data)
			editor.data.calc_height_range(true)
			editor.data.update_maps()
			editor.data.save_directory("res://original" if original else "res://data")
			editor.free()
	# Reopen the saved regions so initial and hand-edited bakes use the same path.
	var terrain := _terrain()
	terrain.data.load_directory("res://data")
	if terrain.data.get_region_count() != 4 or not _bake(terrain.data):
		push_error("Incomplete Terrain3D regions or invalid paint/height data")
		quit(1)
		return
	print("SIERRA Terrain3D ", terrain.data.get_region_count(), " regions, height range ", terrain.data.get_height_range())
	terrain.free()
	quit()

func _terrain() -> Terrain3D:
	var terrain := Terrain3D.new()
	terrain.free_editor_textures = false
	terrain.collision_mode = Terrain3DCollision.DISABLED
	root.add_child(terrain)
	folds.seed = 43129
	folds.frequency = 0.047
	folds.fractal_octaves = 3
	return terrain

func _import_reference(data: Terrain3DData) -> void:
	var image := Image.create(512, 512, false, Image.FORMAT_RF)
	var heights := SOURCE.duplicate() as Image
	heights.convert(Image.FORMAT_RF)
	image.blit_rect(heights, Rect2i(0, 0, SIDE, SIDE), Vector2i.ONE * (FIRST - ORIGIN))
	var maps: Array[Image] = [image, null, null]
	data.import_images(maps, Vector3(ORIGIN, 0, ORIGIN))

func _brush(im: Image, uv: Vector2) -> float:
	var pos := uv.clamp(Vector2.ZERO, Vector2.ONE) * Vector2(im.get_size() - Vector2i.ONE)
	var p := Vector2i(pos.floor()).min(im.get_size() - Vector2i(2, 2))
	var t := pos - Vector2(p)
	return lerpf(lerpf(im.get_pixelv(p).r, im.get_pixel(p.x+1, p.y).r, t.x),
			lerpf(im.get_pixel(p.x, p.y+1).r, im.get_pixel(p.x+1, p.y+1).r, t.x), t.y)

func _sculpt(data: Terrain3DData) -> void:
	for z in SIDE:
		for x in SIDE:
			var ref := SOURCE.get_pixel(x, z)
			var guard := ref.g
			var pos := Vector3(x+FIRST, 0, z+FIRST)
			var initial := ref.b
			if guard == 0.0:
				data.set_height(pos, initial)
				continue
			var p := Vector2(pos.x, pos.z)
			var warp := Vector2(folds.get_noise_2dv(p), folds.get_noise_2d(p.y+47, -p.x))
			var q := p + warp * 2.8
			var spine := 0.0
			for line: Array in RIDGES:
				for i in line.size()-1:
					var a: Vector3 = line[i]
					var b: Vector3 = line[i+1]
					var v := Vector2(b.x-a.x, b.z-a.z)
					var rel := q - Vector2(a.x, a.z)
					var t := clampf(rel.dot(v) / v.length_squared(), 0.0, 1.0)
					# Round the top of the arete, not the whole slope.
					var d := sqrt((rel - v*t).length_squared() + 4.0) - 2.0
					spine = maxf(spine, lerpf(a.y, b.y, t) - d * (1.24 + 0.25 * smoothstep(1, 15, d)))
			var ridge := smoothstep(0, 25, spine)
			var h := maxf(initial * (1.0 - 0.18*ridge), spine)
			var basins := _brush(erosion, (q - Vector2(FIRST, FIRST)) / (SIDE-1))
			var north := _brush(flutes, Vector2((q.x+515)/310, (q.y+555)/145))
			var west := _brush(flutes, Vector2((q.y+494)/275, (q.x+554)/137))
			var relief := ((basins - 0.4) * 18.0 + warp.x * 3.6) * lerpf(0.41, 1.0, ridge)
			relief += (maxf(north, west) - 0.43) * 10.0 * ridge
			var channel := absf(folds.get_noise_2d(q.x - 0.64*q.y, q.y * 0.38))
			relief -= (1.0 - smoothstep(0, 0.29, channel)) * 3.1 * ridge
			h += relief * smoothstep(2.0, 34.0, h)
			# Return to the forest floor before the mesh ends, not at a vertical seam.
			var edge := mini(mini(x, z), SIDE - 1 - maxi(x, z))
			h = maxf(0.0, h) * smoothstep(0.0, 18.0, edge)
			data.set_height(pos, lerpf(initial, h, guard))

func _paint(data: Terrain3DData) -> void:
	for z in SIDE:
		for x in SIDE:
			var p := Vector3(x+FIRST, 0, z+FIRST)
			var h := data.get_height(p)
			var dx := data.get_height(p + Vector3.RIGHT) - data.get_height(p + Vector3.LEFT)
			var dz := data.get_height(p + Vector3.BACK) - data.get_height(p + Vector3.FORWARD)
			var slope := 0.5 * Vector2(dx, dz).length()
			var veins := folds.get_noise_2d(p.x + p.z*0.4, h*2.8)
			var stone := smoothstep(0.40, 1.03, slope + 0.25*veins)
			stone = maxf(stone, smoothstep(56.5, 66.0, h + 4.0*veins))
			data.set_control_auto(p, false)
			data.set_control_base_id(p, 0)
			data.set_control_overlay_id(p, 1)
			data.set_control_blend(p, stone * smoothstep(0, 3, h))

func _bake(data: Terrain3DData) -> bool:
	var raw := data.layered_to_image(Terrain3DRegion.TYPE_HEIGHT).get_region(
		Rect2i(FIRST-ORIGIN, FIRST-ORIGIN, SIDE, SIDE))
	var heights := Image.create(SIDE, SIDE, false, Image.FORMAT_RF)
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for z in SIDE:
		for x in SIDE:
			var p := Vector3(x+FIRST, 0, z+FIRST)
			var h := raw.get_pixel(x,z).r
			var ref := SOURCE.get_pixel(x,z)
			if not is_finite(h) or h < 0 or h > 120 or not is_equal_approx(data.get_height(p), h):
				return false
			if ref.g == 0 and not is_equal_approx(h, ref.b):
				push_error("Protected road, summit or spring modified at " + str(p))
				return false
			var base := data.get_control_base_id(p)
			var top := data.get_control_overlay_id(p)
			if maxi(base, top) > 1 or data.get_control_auto(p) or data.get_control_hole(p):
				return false
			var rock := lerpf(base, top, data.get_control_blend(p))
			var curvature := 0.0
			for offset in [2, 6, 16]:
				var d := mini(offset, mini(mini(x,z), SIDE-1-maxi(x,z)))
				if d > 0:
					var around := raw.get_pixel(x-d,z).r + raw.get_pixel(x+d,z).r \
						+ raw.get_pixel(x,z-d).r + raw.get_pixel(x,z+d).r
					curvature += (around - 4.0*h) / d
			var shade := clampf(0.78 - curvature * 0.095, 0, 1)
			var scree := smoothstep(0.2, 3.6, curvature) * smoothstep(4, 21, h)
			# Sink the skirt, not the whole mountain. The road and plateau meet
			# the same triangles walked by the AI and the player.
			p.y = h - 0.15 * (1.0 - smoothstep(0.0, 0.1, h))
			heights.set_pixel(x, z, Color(p.y, 0, 0))
			surface.set_color(Color(shade, rock, scree, 0))
			surface.add_vertex(p)
			if x == 0 or z == 0:
				continue
			if p.y <= 0 and heights.get_pixel(x-1,z).r <= 0 and heights.get_pixel(x,z-1).r <= 0 \
					and heights.get_pixel(x-1,z-1).r <= 0:
				continue
			var i := z*SIDE + x
			for j in [i-SIDE-1, i-SIDE, i-1, i-SIDE, i, i-1]:
				surface.add_index(j)

	surface.generate_normals()
	var lod := ImporterMesh.new()
	lod.add_surface(Mesh.PRIMITIVE_TRIANGLES, surface.commit_to_arrays())
	lod.generate_lods(60, 25, [])
	var mesh := lod.get_mesh()
	print("SIERRA triangles=", mesh.surface_get_array_index_len(0)/3, " lods=", lod.get_surface_lod_count(0))
	DirAccess.make_dir_recursive_absolute("res://output")
	return ResourceSaver.save(heights, "res://output/heights.res", ResourceSaver.FLAG_COMPRESS) == OK \
		and ResourceSaver.save(mesh, "res://output/massif.res", ResourceSaver.FLAG_COMPRESS) == OK
