extends RefCounted
## Water surfaces exclude the dry volume inside each rendered hull. The mask
## follows presentation heave/roll, without changing collision or network state.
const MAX_BOATS := 11

static func apply(material: ShaderMaterial, boats: Array[Node], include_wakes := false) -> void:
	# A distant mooring must not consume a per-pixel mask slot, or the
	# player's own bilge can flood when the full fleet is present.
	if boats.size() > MAX_BOATS:
		var camera := boats[0].get_viewport().get_camera_3d()
		if camera != null:
			var eye := camera.global_position
			boats = boats.filter(func(b): return b.global_position.distance_squared_to(eye) < 220.0*220.0)
			if boats.size() > MAX_BOATS:
				boats.sort_custom(func(a,b): return a.global_position.distance_squared_to(eye) < b.global_position.distance_squared_to(eye))
	var rows := PackedVector4Array()
	var kinds := PackedFloat32Array()
	rows.resize(MAX_BOATS * 3)
	kinds.resize(MAX_BOATS)
	var count := 0
	for boat in boats:
		var visual := boat.get("visual") as Node3D
		if not is_instance_valid(visual) or not visual.is_visible_in_tree():
			continue
		var inverse := visual.global_transform.affine_inverse()
		for axis in 3:
			rows[count*3+axis] = Vector4(inverse.basis.x[axis], inverse.basis.y[axis],
				inverse.basis.z[axis], inverse.origin[axis])
		# Aurora now has its own shell and raised sole, not a scaled sloop.
		match boat.get("boat_id"):
			"eastfish": kinds[count] = 4.0
			"eastlarge": kinds[count] = 3.0
			"eastsail": kinds[count] = 2.0
			"east": kinds[count] = 1.0
			_: kinds[count] = 0.0
		count += 1
		if count == MAX_BOATS:
			break
	_upload(material, count, rows, kinds)
	if include_wakes:
		# Foam is a separate transparent mesh. Reuse the waterline transforms
		# after all hulls have moved, even when a skiff has just cast off.
		for boat in boats:
			var wake: MeshInstance3D = boat.get("_surface_wake")
			if is_instance_valid(wake) and wake.mesh.get_surface_count() > 0:
				_upload(wake.material_override, count, rows, kinds)

static func _upload(material: ShaderMaterial, count: int, rows: PackedVector4Array, kinds: PackedFloat32Array) -> void:
	material.set_shader_parameter("boat_count", count)
	material.set_shader_parameter("boat_rows", rows)
	material.set_shader_parameter("boat_kinds", kinds)
