extends "res://tools/debug/SouthCavesPreview.gd"
## Graphical. Look for a bright target inside each tunnel, first with the
## plants hidden (positive control), then through the real imported foliage.
const GraphicsSettings = preload("res://scripts/GraphicsSettings.gd")
const VIEWS := [Vector2(0,3), Vector2(-2,4), Vector2(2,4), Vector2(0,7), Vector2(-4,7),
	Vector2(4,7), Vector2(0,17), Vector2(0,51), Vector2(0,86)]

func _pixels() -> int:
	for i in 4:
		await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	var bytes := image.get_data()
	var result := 0
	for i in range(0, bytes.size(), 3):
		if bytes[i] > 128 and bytes[i+1] < 48 and bytes[i+2] > 128:
			result += 1
	return result

func run() -> void:
	_fast_world()
	GraphicsSettings.apply_detail(root)
	GraphicsSettings.apply_render_scale(root)
	camera = Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	camera.fov = 66
	var marker := MeshInstance3D.new()
	var face := QuadMesh.new()
	face.size = Vector2(8, 5)
	var dye := StandardMaterial3D.new()
	dye.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	dye.cull_mode = BaseMaterial3D.CULL_DISABLED
	dye.albedo_color = Color(1, 0, 1)
	face.material = dye
	marker.mesh = face
	var cave: Node3D = world.south_caves
	cave.add_child(marker)
	var growth := cave.find_child("NorthIvy", true, false)
	if not growth or growth.get_parent().find_children("*", "CollisionObject3D", true, false):
		push_error("Missing or non-traversable cave vegetation")
		quit(1)
		return
	var cover := growth.get_parent() as Node3D
	var errors := 0
	for lip: Vector2 in Caves.MOUTHS:
		var side := signf(lip.y)
		marker.position = Vector3(lip.x, 2, lip.y - side * 6)
		for offset: Vector2 in VIEWS:
			camera.position = Caves.ORIGIN + Vector3(lip.x + offset.x, 1.67, lip.y + side * offset.y)
			camera.look_at(Caves.ORIGIN + Vector3(lip.x, 1.76, lip.y - side * 3))
			cover.hide()
			var exposed := await _pixels()
			cover.show()
			var visible := await _pixels()
			print("CAVE cover ", lip, " from ", offset, ": ", visible, "/", exposed)
			if exposed == 0 or visible > 0:
				errors += 1
	print("SOUTH_CAVES_COVER_ERRORS=", errors)
	quit(int(errors > 0))
