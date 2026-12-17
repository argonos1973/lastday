extends RefCounted
## A toe joint is inside the shoe. Keep a few weighted points on the actual
## sole instead of baking the animated mesh or reading it from the GPU per step.
const MeshCache = preload("res://scripts/HeadwearFit.gd")
const Mountain = preload("res://scripts/HighMountainZone.gd")
const SLICE_WIDTH := 0.032
const OUTLINE := &"_sole_outline"

var shoe: MeshInstance3D
var bones := PackedInt32Array()
var poses: Array[Transform3D] = []
var samples: Array = []

static func _outline(source: Mesh) -> Array:
	var cached: Dictionary = source.get_meta(OUTLINE, {})
	if cached.get("owner") == source.get_instance_id():
		return cached.indices
	var result := []
	var floor_y := source.get_aabb().position.y
	for arrays: Array in MeshCache._surface_arrays(source):
		var selected := PackedInt32Array()
		if arrays[Mesh.ARRAY_BONES] != null:
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
			var binds: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
			var stride := binds.size() / vertices.size()
			var sections := {}
			for i in vertices.size():
				var p := vertices[i]
				if p.y > floor_y + .12:
					continue
				# A point inside the resting toe outline can become the tip
				# during push-off if it follows the foot rather than the toe.
				var best := i * stride
				for k in range(best + 1, best + stride):
					if weights[k] > weights[best]:
						best = k
				var key := Vector2i(floori(p.x / SLICE_WIDTH), binds[best])
				sections.get_or_add(key, {})[Vector2(p.z, p.y)] = i
			for section: Dictionary in sections.values():
				var hull := Geometry2D.convex_hull(PackedVector2Array(section.keys()))
				for j in maxi(1, hull.size() - 1):
					selected.append(section[hull[j]])
		result.append(selected)
	source.set_meta(OUTLINE, {"owner": source.get_instance_id(), "indices": result})
	source.changed.connect(_invalidate.bind(weakref(source)), CONNECT_ONE_SHOT)
	return result

static func _invalidate(reference: WeakRef) -> void:
	var source := reference.get_ref() as Mesh
	if source != null:
		source.remove_meta(OUTLINE)

func _fit(mesh: MeshInstance3D, skeleton: Skeleton3D) -> void:
	shoe = mesh
	bones.clear()
	poses.clear()
	samples.clear()
	if mesh == null or mesh.mesh == null or mesh.skin == null:
		return
	var outline := _outline(mesh.mesh)
	var surfaces := MeshCache._surface_arrays(mesh.mesh)
	for surface in surfaces.size():
		if outline[surface].is_empty():
			continue
		var arrays: Array = surfaces[surface]
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var binds: PackedInt32Array = arrays[Mesh.ARRAY_BONES]
		var weights: PackedFloat32Array = arrays[Mesh.ARRAY_WEIGHTS]
		var stride := binds.size() / vertices.size()
		for i: int in outline[surface]:
			var point := []
			for j in stride:
				var k := i * stride + j
				if weights[k] <= 0.0:
					continue
				var bind := binds[k]
				var bone := mesh.skin.get_bind_bone(bind)
				if bone < 0:
					bone = skeleton.find_bone(mesh.skin.get_bind_name(bind))
				if bone < 0:
					continue
				var slot := bones.find(bone)
				if slot < 0:
					slot = bones.size()
					bones.append(bone)
					poses.append(Transform3D.IDENTITY)
				point.append([slot, mesh.skin.get_bind_pose(bind) * vertices[i], weights[k]])
			if not point.is_empty():
				samples.append(point)

func align(actor, skeleton: Skeleton3D, surface: Vector4) -> void:
	if not is_instance_valid(shoe) or not shoe.visible:
		var footwear := actor._survival_body_nodes.get("Shoes") as MeshInstance3D
		for name in ["cloth_feet", "military_boots", "autumn_boots"]:
			var item := actor._survival_cloth_nodes.get(name) as MeshInstance3D
			if is_instance_valid(item) and item.visible:
				footwear = item
				break
		if not is_instance_valid(footwear) or not footwear.visible:
			footwear = actor._find_mesh_in_third_person("Desnudo_feet")
		_fit(footwear, skeleton)
	if samples.is_empty() or not shoe.visible:
		return
	var relative := shoe.global_transform
	relative.origin -= Vector3(actor.global_position.x, surface.y, actor.global_position.z)
	for i in bones.size():
		poses[i] = relative * skeleton.get_bone_global_pose(bones[i])
	var origin: Vector3 = actor.global_position
	var mountain := Mountain.in_bounds_xz(origin.x, origin.z)
	var gap := INF
	for point: Array in samples:
		var pos := Vector3.ZERO
		for influence: Array in point:
			pos += (poses[influence[0]] * influence[1]) * influence[2]
		# Across a bend the feet can be on different triangles. Compare
		# clearances, not elevations relative to the capsule's tangent plane.
		var height := maxf(Mountain.DRY_HEIGHT, Mountain.ground_height_at(origin + pos)) if mountain else surface.y
		gap = minf(gap, pos.y + surface.y - height)
	# Running has an airborne phase. Only plant a foot through the whole
	# stride when walking. The capsule and the network transform never move.
	var running: bool = actor._puppet_anim.to_lower().contains("run") if actor.is_puppet else actor.is_sprinting
	var clearance := Mountain.ROAD_SKIN + 0.0035
	actor.third_person_model.position.y += clampf(clearance - gap, 0.0 if running else -0.12, 0.12) * surface.w
