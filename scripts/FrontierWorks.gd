extends RefCounted
## Instantiated on clients only. Keep a mesh reference, not a second copy of
## every building or an off-tree node hierarchy per streaming sector.
const FILE := "res://assets/models/environment/frontier_works.glb"
const TEXTURE := "res://assets/models/environment/east_coast/"
static var _meshes := {}

static func place(parent: Node3D, key: String, at: Vector3, yaw := 0.0, distance := 900.0) -> MeshInstance3D:
	if _meshes.is_empty():
		var kit: Node = load(FILE).instantiate()
		for part: MeshInstance3D in kit.find_children("*","MeshInstance3D",true,false):
			_meshes[str(part.name)] = part.mesh
			for surface in part.mesh.get_surface_count():
				var mat := part.get_active_material(surface) as StandardMaterial3D
				if not mat or mat.uv1_triplanar:
					continue
				mat.vertex_color_use_as_albedo = true
				if mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED:
					# The terminal curtain wall transmits daylight, not concrete.
					mat.albedo_color = Color(.83,.93,1,.32)
					mat.roughness = .19
					continue
				mat.uv1_triplanar = true
				mat.uv1_world_triplanar = true
				mat.uv1_scale = Vector3.ONE*.27
				var steel := mat.metallic > .4
				mat.albedo_texture = load(TEXTURE+("rusty_metal_03_diff_4k.webp" if steel else "concrete_floor_02_diff_4k.webp"))
				mat.albedo_color = Color(1.5,1.55,1.6) if steel else Color(1.34,1.36,1.36)
		kit.free()
	var node := MeshInstance3D.new()
	node.mesh = _meshes[key]
	node.name = key
	node.position = at
	node.rotation.y = yaw
	node.visibility_range_end = distance
	node.visibility_range_end_margin = minf(28,distance*.09)
	parent.add_child(node)
	return node

static func street(building: Node3D, lot: int) -> void:
	var side := -1 if lot%3 == 0 else 1
	if lot%4 != 1:
		place(building,"Balconette",Vector3(3.5*side,4.91,6.17),0,100)
	if lot%3 != 1:
		place(building,"Arcade",Vector3(-3.5*side,2.98,6.17),0,100)
	if lot%4 in [1,2]:
		place(building,"Receiver",Vector3(1.93*side,3.78,6.17),0,85)
	if lot%5 in [0,2]:
		place(building,"Balconette",Vector3(-3.5,4.91,-6.17),PI,100)
