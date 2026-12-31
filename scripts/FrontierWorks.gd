extends RefCounted
## Instantiated on clients only. Keep a mesh reference, not a second copy of
## every building or an off-tree node hierarchy per streaming sector.
const Heritage = preload("res://scripts/Heritage.gd")
const FILE := "res://assets/models/environment/frontier_works.glb"
const AIRFIELDS := "res://assets/models/environment/airfields.glb"
const MINE := "res://assets/models/environment/la_veta.glb"
const TEXTURE := "res://assets/models/environment/east_coast/"
static var _meshes := {}

static func _load_kit() -> void:
	var finish := ShaderMaterial.new()
	finish.shader = load("res://shaders/frontier_works.gdshader")
	finish.set_shader_parameter("concrete",load(TEXTURE+"concrete_floor_02_diff_4k.webp"))
	finish.set_shader_parameter("oxidation",load(TEXTURE+"rusty_metal_03_diff_4k.webp"))
	finish.set_shader_parameter("masonry",load(TEXTURE+"red_brick_03_diff_4k.webp"))
	finish.set_shader_parameter("timber",load("res://assets/textures/overgrowth/village_wood_albedo.png"))
	var glass := StandardMaterial3D.new()
	glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	glass.cull_mode = BaseMaterial3D.CULL_DISABLED
	glass.albedo_color = Color(.35,.59,.67,.28)
	glass.roughness = .16
	# The fitted terminal, control house and tents share the apron kit's sockets.
	for file: String in [AIRFIELDS,FILE]:
		_read_kit(file,finish,glass)

static func _read_kit(file: String, finish: Material = null, glass: Material = null) -> void:
	var kit: Node = load(file).instantiate()
	for part: MeshInstance3D in kit.find_children("*","MeshInstance3D",true,false):
		Heritage.share_maps(part.mesh)
		_meshes[str(part.name)] = part.mesh
		for surface in part.mesh.get_surface_count():
			var mat := part.get_active_material(surface) as StandardMaterial3D
			if not finish:
				# The mine GLB has luminous bulbs and unlit vein and winch scans.
				if mat and (mat.emission_enabled or mat.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED):
					mat = mat.duplicate()
					mat.emission_enabled = false
					mat.shading_mode = BaseMaterial3D.SHADING_MODE_PER_PIXEL
					part.mesh.surface_set_material(surface,mat)
				continue
			# UV2 and vertex paint encode finishes on kit parts only. Never
			# overwrite the photographed albedo, normals or glazing of a scan.
			if mat.albedo_texture != null:
				mat.vertex_color_use_as_albedo = false
				continue
			var clear := mat.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED
			part.mesh.surface_set_material(surface,glass if clear else finish)
	kit.free()

static func mesh(key: String) -> Mesh:
	if key in ["AirFreight", "ApronFlood", "WindCone"]:
		return Heritage.mesh("lince", key)
	if not _meshes.has(key):
		# The mine keeps its own materials instead of the apron finishes.
		if key.begins_with("Pit") or key in ["OreTub", "OreChute", "VentStation"]:
			_read_kit(MINE)
		else:
			_load_kit()
	return _meshes[key]

static func place(parent: Node3D, key: String, at: Vector3, yaw := 0.0, distance := 900.0) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh(key)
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
