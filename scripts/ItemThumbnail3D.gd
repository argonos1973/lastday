extends SubViewportContainer
class_name ItemThumbnail3D

var _viewport: SubViewport
var _cam: Camera3D
var _model_root: Node3D
var detailed_still := false

func _ready() -> void:
	stretch = true
	mouse_filter = Control.MOUSE_FILTER_IGNORE

	_viewport = SubViewport.new()
	_viewport.size = Vector2i(96, 96)
	_viewport.transparent_bg = true
	_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_viewport.own_world_3d = true
	if detailed_still:
		# A direct child of a stretching SubViewportContainer is restricted to
		# the logical card size. Keep the higher-resolution texture until draw.
		var image := TextureRect.new()
		image.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		image.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		add_child(image)
		image.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		image.add_child(_viewport)
		image.texture = _viewport.get_texture()
		resized.connect(_resize_still)
		_resize_still()
	else:
		add_child(_viewport)

	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-50, 35, 0)
	light.light_energy = 1.3
	_viewport.add_child(light)

	var light2 := DirectionalLight3D.new()
	light2.rotation_degrees = Vector3(-25, -150, 0)
	light2.light_energy = 0.55
	_viewport.add_child(light2)

	_cam = Camera3D.new()
	if detailed_still:
		var studio := Environment.new()
		studio.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
		studio.ambient_light_color = Color(0.92, 0.94, 1.0)
		studio.ambient_light_energy = 0.38
		_cam.environment = studio
	_cam.projection = Camera3D.PROJECTION_ORTHOGONAL
	_cam.size = 1.0
	_viewport.add_child(_cam)

	_model_root = Node3D.new()
	_viewport.add_child(_model_root)

func _resize_still() -> void:
	var target := size * minf(2.0, 1024.0 / maxf(1.0, maxf(size.x, size.y)))
	_viewport.size = Vector2i(target.ceil()).max(Vector2i(2, 2))
	_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func set_model(paths: Array, scale_value: float = 1.0, extra_rotation_deg: Vector3 = Vector3.ZERO, frame_zoom: float = 1.0, only_mesh_name: String = "", tint: Color = Color(0, 0, 0, 0), camo: Color = Color(0, 0, 0, 0), pelt_species: String = "", proc_kind: String = "") -> void:
	if _model_root == null:
		return
	for child in _model_root.get_children():
		child.queue_free()
	var inst: Node3D = null
	var is_log_model := false
	var is_olive_field_jacket := false
	var is_camo_net_pickup := false
	for path in paths:
		if typeof(path) != TYPE_STRING or path.is_empty():
			continue
		if "tree-log" in str(path) or "resource-wood" in str(path) or "wood_stick" in str(path):
			is_log_model = true
		if "pickup_jacket_olive.glb" in str(path) or "military_jacket_olive.glb" in str(path):
			is_olive_field_jacket = true
		if "camo_net_pickup.glb" in str(path):
			is_camo_net_pickup = true
		if not ResourceLoader.exists(path):
			continue
		var scene: PackedScene = load(path)
		if scene == null:
			continue
		var node = scene.instantiate()
		if node is Node3D:
			inst = node
			break
		elif node != null:
			node.queue_free()
	if inst == null:
		if not pelt_species.is_empty():
			inst = MaterialFactory.build_pelt_hide_mesh(pelt_species)
			_model_root.add_child(inst)
			inst.rotation_degrees = Vector3(52.0, -18.0, 0.0)
			_frame_camera(inst, 0.85)
		elif proc_kind == "rag":
			var rag := MaterialFactory.build_rag_mesh()
			_model_root.add_child(rag)
			_frame_camera(rag, 0.85)
		elif MaterialFactory.CRAFTED_PARTS.has(proc_kind):
			var prim := MaterialFactory.build_crafted_item(proc_kind)
			_model_root.add_child(prim)
			if proc_kind == "Piedra afilada":
				prim.rotation_degrees = Vector3(-15.0, 38.0, -22.0)
				_frame_camera(prim, 0.78)
			else:
				prim.rotation_degrees = Vector3(24.0, -32.0, 0.0)
				_frame_camera(prim, 0.85)
		return
	_model_root.add_child(inst)
	if is_log_model:
		MaterialFactory.apply_realistic_log_materials(inst)
	if is_olive_field_jacket and pelt_species.is_empty():
		preload("res://scripts/MilitaryJackets.gd").apply_woodland_camo_recursive(inst)
	if is_camo_net_pickup:
		var base_tex := load("res://assets/models/props/camo_net_camo_net_basecolor.png") as Texture2D
		if base_tex != null:
			var nmat := StandardMaterial3D.new()
			nmat.albedo_texture = base_tex
			nmat.roughness = 0.88
			var n_meshes: Array = []
			_collect_meshes(inst, n_meshes)
			for mi in n_meshes:
				if mi is MeshInstance3D:
					(mi as MeshInstance3D).material_override = nmat
	# Animated models (dead animals, gear pickups) keep their mesh bound to a
	# skeleton: the skinned instance renders at the bone pose while its
	# node-space AABB sits elsewhere, so the viewport culls it to a blank
	# icon. Flatten them to static copies that render the bind pose.
	_flatten_skinned_meshes(inst)
	var pelt_mat := MaterialFactory.pelt_fur_material(pelt_species) if not pelt_species.is_empty() else null
	if proc_kind == "Lobo negro muerto" or (proc_kind == "Tocado de piel animal" and pelt_species == "lobo negro"):
		MaterialFactory.apply_black_wolf_coat(inst)
		pelt_mat = null
	if not only_mesh_name.is_empty():
		var all_meshes: Array = []
		_collect_meshes(inst, all_meshes)
		for mi in all_meshes:
			var m := mi as MeshInstance3D
			if m == null:
				continue
			if m.name.to_lower() == only_mesh_name.to_lower():
				if pelt_mat != null:
					m.material_override = pelt_mat
				elif tint.a > 0.0:
					var mat := StandardMaterial3D.new()
					mat.albedo_color = tint
					mat.roughness = 0.9
					m.material_override = mat
			else:
				m.visible = false
	elif pelt_mat != null:
		var pelt_meshes: Array = []
		_collect_meshes(inst, pelt_meshes)
		for mi in pelt_meshes:
			var m := mi as MeshInstance3D
			if m != null:
				m.material_override = pelt_mat
	elif camo.a > 0.0:
		# Camouflage garments show the same generated camo cloth the character
		# wears when no loot color overrides it.
		var camo_meshes: Array = []
		_collect_meshes(inst, camo_meshes)
		for mi in camo_meshes:
			var m := mi as MeshInstance3D
			if m == null:
				continue
			var cmat := StandardMaterial3D.new()
			cmat.albedo_texture = MaterialFactory.make_camo_texture(camo)
			cmat.albedo_color = Color.WHITE
			MaterialFactory.cloth_detail(cmat, "soldier", 0.01)
			m.material_override = cmat
	elif tint.a > 0.0:
		# Clothing thumbnails tint every mesh with the same cloth material the
		# character wears so the inventory color matches the equipped garment.
		var all_meshes2: Array = []
		_collect_meshes(inst, all_meshes2)
		for mi in all_meshes2:
			var m := mi as MeshInstance3D
			if m == null:
				continue
			var kind := MaterialFactory.clothing_kind_for_mesh(m.name, inst.scene_file_path)
			if kind.is_empty():
				var mat := StandardMaterial3D.new()
				mat.albedo_color = tint
				mat.roughness = 0.9
				m.material_override = mat
			else:
				# Pickup models are meter-space: unit_scale 0.01 keeps the
				# garment grow offsets in the centimeter range.
				m.material_override = MaterialFactory.make_clothing_material(kind, tint, -999.0, 0.01)
	inst.scale = Vector3.ONE * scale_value
	inst.rotation_degrees = extra_rotation_deg
	_frame_camera(inst, frame_zoom)

func _frame_camera(inst: Node3D, frame_zoom: float = 1.0) -> void:
	var meshes: Array = []
	_collect_meshes(inst, meshes)
	if meshes.is_empty():
		return
	var box := AABB()
	var first := true
	for mi in meshes:
		var mesh_inst := mi as MeshInstance3D
		if mesh_inst.mesh == null or not mesh_inst.visible:
			continue
		var local_box: AABB = mesh_inst.mesh.get_aabb()
		var world_box: AABB = mesh_inst.global_transform * local_box
		if first:
			box = world_box
			first = false
		else:
			box = box.merge(world_box)
	if first:
		return
	var center: Vector3 = box.get_center()
	var radius: float = box.size.length() * 0.5
	if radius < 0.001:
		radius = 0.5
	# frame_zoom < 1.0 zooms in (smaller cam.size = more zoom)
	_cam.size = radius * 2.05 * frame_zoom
	var dir := Vector3(1.0, 0.85, 1.0).normalized()
	_cam.global_position = center + dir * (radius * 4.0 + 2.0)
	_cam.look_at(center, Vector3.UP)
	_cam.near = 0.01
	_cam.far = radius * 12.0 + 10.0

func _collect_meshes(node: Node, out: Array) -> void:
	if node is MeshInstance3D:
		out.append(node)
	for child in node.get_children():
		_collect_meshes(child, out)

# Replaces skinned meshes with static copies showing the bind pose so the
# thumbnail never depends on a skeleton being posed. The flat copy takes the
# original name so only_mesh_name filtering still matches it.
func _flatten_skinned_meshes(inst: Node3D) -> void:
	var skinned: Array = []
	_collect_skinned(inst, skinned)
	for sm in skinned:
		var orig_name := String(sm.name)
		sm.name = orig_name + "_skinned"
		sm.visible = false
		var flat := MeshInstance3D.new()
		flat.mesh = sm.mesh
		flat.name = orig_name
		inst.add_child(flat)

func _collect_skinned(node: Node, out: Array) -> void:
	if node is MeshInstance3D and node.skin != null:
		out.append(node)
	for child in node.get_children():
		_collect_skinned(child, out)
