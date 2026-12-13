extends RefCounted
## Water surfaces exclude the dry volume inside each rendered hull. The mask
## follows presentation heave/roll, without changing collision or network state.
const MAX_BOATS := 9

static func apply(material: ShaderMaterial, boats: Array[Node]) -> void:
	var rows := PackedVector4Array()
	var kinds := PackedFloat32Array()
	rows.resize(MAX_BOATS * 3)
	kinds.resize(MAX_BOATS)
	var count := 0
	for boat in boats:
		var visual := boat.get("visual") as Node3D
		if not is_instance_valid(visual) or not visual.is_visible_in_tree():
			continue
		var transform: Transform3D = boat.water_mask_transform() if boat.has_method("water_mask_transform") else visual.global_transform
		var inverse := transform.affine_inverse()
		for axis in 3:
			rows[count*3+axis] = Vector4(inverse.basis.x[axis], inverse.basis.y[axis],
				inverse.basis.z[axis], inverse.origin[axis])
		kinds[count] = 2.0 if boat.has_method("rider_pose") else (1.0 if boat.get("boat_id") == "east" else 0.0)
		count += 1
		if count == MAX_BOATS:
			break
	material.set_shader_parameter("boat_count", count)
	material.set_shader_parameter("boat_rows", rows)
	material.set_shader_parameter("boat_kinds", kinds)
