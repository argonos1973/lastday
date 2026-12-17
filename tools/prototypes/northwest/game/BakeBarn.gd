extends SceneTree
## Pass a new absolute .res output path in an imported preview.
const Barn = preload("res://scripts/BarnLayout.gd")

func _initialize() -> void:
	call_deferred("_run")

func _shape(faces: PackedVector3Array) -> ConcavePolygonShape3D:
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(faces)
	shape.backface_collision = true
	return shape

func _run() -> void:
	var path := OS.get_cmdline_user_args()[-1]
	if not path.is_absolute_path() or FileAccess.file_exists(path):
		push_error("Pass a new absolute .res output path")
		quit(1)
		return
	var model := (load(Barn.MODEL) as PackedScene).instantiate() as Node3D
	root.add_child(model)
	var meshes := model.find_children("*", "MeshInstance3D", true, false)
	var bottoms := []
	var combined := AABB()
	for part: MeshInstance3D in meshes:
		var box := part.global_transform * part.get_aabb()
		combined = box if bottoms.is_empty() else combined.merge(box)
		bottoms.append(box.position.y)
	bottoms.sort()
	# Preserve the exact scale, pivot and lower-quartile ground reference
	# used by the original client, including its buried foundation.
	var scale := 8.0 / combined.size.x
	var pivot := combined.get_center()
	pivot.y = bottoms[bottoms.size()/4]
	var data := Barn.new()
	data.visual = Transform3D(Basis.IDENTITY.scaled(Vector3.ONE * scale), -pivot * scale)
	var walls := PackedVector3Array()
	var roof := PackedVector3Array()
	var floor_faces := PackedVector3Array()
	for part: MeshInstance3D in meshes:
		var faces: PackedVector3Array = data.visual * part.global_transform * part.mesh.get_faces()
		match str(part.name):
			"Object_4":
				var box := AABB(faces[0], Vector3.ZERO)
				for v in faces:
					box = box.expand(v)
				data.bounds = Rect2(box.position.x, box.position.z, box.size.x, box.size.z)
				walls.append_array(faces)
			"Object_6", "Object_16", "Object_26", "Object_36", "Object_40":
				roof.append_array(faces)
			"Object_8", "Object_34", "Object_38":
				floor_faces.append_array(faces)
			"Object_24", "Object_32", "Object_42":
				continue # loose straw cards and fabric
			_:
				walls.append_array(faces)
	model.free()
	assert(data.bounds.size.is_equal_approx(Vector2(7.26042, 17.09942)))
	data.walls = _shape(walls)
	data.roof = _shape(roof)
	data.floor_shape = _shape(floor_faces)
	# Stall, ladder, inner wall faces and the eight individual timber posts.
	# A single AABB of the post mesh would exclude the entire central aisle.
	data.obstacles = [Rect2(-3.1, 1.5, 3.6, 6.4), Rect2(-1.33, -2.78, 1.36, 1.16),
		Rect2(-3.26, -9.05, .21, 17.1), Rect2(-3.26, 7.89, 7.26, .16)]
	for z in [-6.51, -3.47, -.43, 2.62, 5.66]:
		data.obstacles.append(Rect2(2.36, z - .11, .26, .22))
		if z < 0:
			data.obstacles.append(Rect2(-1.96 if z < -5 else -1.89, z - .11, .25, .22))
	var result := ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)
	print("BARN bounds=", data.bounds, " triangles=", (walls.size()+roof.size()+floor_faces.size())/3,
		" obstacles=", data.obstacles.size(), " ", error_string(result))
	quit(0 if result == OK else 1)
