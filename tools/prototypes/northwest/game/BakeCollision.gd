extends SceneTree
## Run in the imported game after replacing a granite variant or the summit tower.
const Data = preload("res://scripts/MountainData.gd")

func _initialize() -> void:
	call_deferred("_bake")

func _bake() -> void:
	var path := Data.COLLISION_PATH
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--output="):
			path = arg.trim_prefix("--output=")
	var data := Data.new()
	for i in Data.SHORE_ROCKS.size():
		var rock := Data.rock_mesh(i)
		if i < Data.ROCKS.size():
			var bounds := rock.get_aabb()
			data.radii.append(bounds.position.abs().max(bounds.end.abs()).length())
		data.rock_faces.append(rock.get_faces())
	var tower := (load(Data.TOWER_PATH) as PackedScene).instantiate() as Node3D
	root.add_child(tower)
	var faces := PackedVector3Array()
	for part: MeshInstance3D in tower.find_children("*", "MeshInstance3D", true, false):
		if part.name.begins_with("Solid_") or part.name.begins_with("Collision_"):
			var local := tower.global_transform.affine_inverse() * part.global_transform
			faces.append_array(local * part.mesh.get_faces())
	tower.free()
	if faces.is_empty() or data.radii.size() != Data.ROCKS.size() or data.radii.has(0.0):
		push_error("Missing mountain collision source geometry")
		quit(1)
		return
	data.tower = ConcavePolygonShape3D.new()
	data.tower.set_faces(faces)
	var err := ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)
	print("COLLISION_BAKE rocks=", data.radii, " tower_triangles=", faces.size()/3, " result=", error_string(err))
	quit(0 if err == OK else 1)
