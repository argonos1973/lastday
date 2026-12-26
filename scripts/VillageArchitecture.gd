extends RefCounted
## Three structural batches, plus a single close-range Blender joinery mesh.

const TEXTURE_DIR := "res://assets/textures/overgrowth/village_"
const JOINERY_PATH := "res://assets/models/environment/village/village_joinery.glb"
static var _parts: Dictionary[StringName, Mesh] = {}
static var _patina: StandardMaterial3D
const MOSS_MAX_HEIGHT := 0.85
const STYLES := [
	["lime", Color(1.0,0.99,0.94), "slate", 2.65, Color(0.38,0.49,0.37), 2, 5, false, -1.0],
	["ochre", Color(0.95,0.89,0.78), "slate", 1.55, Color(0.36,0.44,0.49), 3, 3, false, 1.0],
	["clay", Color(0.92,0.80,0.72), "slate", 2.10, Color(0.45,0.35,0.26), 0, 4, false, -1.0],
	["brick", Color(0.90,0.76,0.68), "slate", 2.85, Color(0.42,0.25,0.22), 1, 6, true, 1.0],
	["stone", Color(0.88,0.89,0.86), "slate", 1.30, Color(0.27,0.38,0.43), 4, 3, false, 1.0],
	["lime", Color(0.94,0.95,0.90), "slate", 2.35, Color(0.34,0.41,0.30), 2, 4, true, -1.0],
	["ochre", Color(0.92,0.84,0.72), "slate", 1.80, Color(0.46,0.34,0.23), 3, 6, true, -1.0],
	["clay", Color(0.90,0.82,0.74), "slate", 2.50, Color(0.46,0.43,0.37), 1, 5, false, 1.0],
	["stone", Color(0.86,0.87,0.84), "slate", 3.05, Color(0.28,0.36,0.29), 4, 4, true, -1.0],
	["lime", Color(0.98,0.96,0.90), "slate", 1.65, Color(0.49,0.43,0.32), 0, 2, false, 1.0],
]

static func profile(key: String) -> Dictionary:
	var suffix := key.get_slice("_", key.get_slice_count("_") - 1)
	if not suffix.is_valid_int():
		suffix = key.get_slice(" ", key.get_slice_count(" ") - 1)
	var index := posmod(int(suffix) - 1, STYLES.size()) if suffix.is_valid_int() else 0
	var row: Array = STYLES[index]
	return {"index": index, "wall": row[0], "tint": row[1], "roof": row[2], "rise": row[3], "wood": row[4], "porch": row[5], "slats": row[6], "timber": row[7], "chimney_side": row[8], "window_ratio": 0.85 + (index % 4) * 0.15}

static func material(kind: String, tint: Color = Color.WHITE, scale_value: float = 0.32) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = load(TEXTURE_DIR + kind + "_albedo.png")
	mat.normal_enabled = true
	mat.normal_texture = load(TEXTURE_DIR + kind + "_normal.png")
	mat.normal_scale = 1.15
	mat.roughness_texture = load(TEXTURE_DIR + kind + "_roughness.png")
	mat.roughness = 1.0
	mat.albedo_color = tint
	mat.uv1_triplanar = true
	mat.uv1_world_triplanar = true
	mat.uv1_scale = Vector3.ONE * scale_value
	mat.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return mat

static func decorate(world: Node3D, origin: Vector3, label: String, width: float, depth: float, height: float, window_x: float, window_w: float, style: Dictionary = {}) -> void:
	if style.is_empty():
		style = profile(label)
	var root := Node3D.new()
	root.name = label + " Architecture"
	root.position = origin
	root.set_meta("house_style", style["index"])
	world.add_child(root)
	var stone: Array[Transform3D] = []
	var wood: Array[Transform3D] = []
	var metal: Array[Transform3D] = []
	var hw := width * 0.5
	var hd := depth * 0.5
	var rise: float = style["rise"]
	var course_h := 0.32 + int(style["index"]) % 3 * 0.08
	# Dressed corner stones and a continuous cornice give the walls depth.
	for x in [-hw, hw]:
		for z in [-hd, hd]:
			for course in range(int(height / course_h)):
				box(stone, Vector3(x, course_h * (course + 0.5), z), Vector3(0.43 if course % 2 == 0 else 0.36, course_h - 0.03, 0.43 if course % 2 == 1 else 0.36))
	for z in [-hd, hd]:
		box(stone, Vector3(0,height-0.22,z), Vector3(width+0.3,0.18,0.48))
	for x in [-hw, hw]:
		var side := signf(x)
		box(stone, Vector3(x,height-0.22,0), Vector3(0.48,0.18,depth))
		box(metal, Vector3(x+side*0.6,height-0.1,0), Vector3(0.16,0.14,depth+0.9))
		var pipe_x: float = x + side*0.25
		box(metal, Vector3(pipe_x,height*0.5-0.12,-hd+0.35), Vector3(0.10,height-0.64,0.10))
		box(metal, Vector3(x+side*0.425,height-0.285,-hd+0.35), Vector3(0.49,0.10,0.10),side*0.76)
		for y in [0.43, height-0.67]:
			box(metal, Vector3(pipe_x-side*0.026,y,-hd+0.35), Vector3(0.178,0.054,0.13))
		var tails := ceili(depth / 0.85)
		for i in tails + 1:
			box(wood, Vector3(x+side*0.36,height-0.21,depth*i/tails-hd), Vector3(0.44,0.14,0.12))
	# Roof edge boards follow the actual gable slope, with a ridge cap.
	var roof_half := hw + 0.6
	var slope := atan2(rise,roof_half)
	var length := Vector2(roof_half,rise).length()
	for z in [-hd-0.42,hd+0.42]:
		for side in [-1.0,1.0]:
			box(wood, Vector3(side*roof_half*0.5,height-0.1+rise*0.5,z), Vector3(length,0.14,0.14), -side*slope)
	box(metal, Vector3(0,height+rise-0.07,0), Vector3(0.20,0.12,depth+0.95))
	# Main's static box is anchored at the base, not its centre. Seat the
	# visible shaft in the slope and end the clay flue at the smoke socket.
	var chimney := world.get_node(label + " Chimney") as StaticBody3D
	var seat := 1.58 - 0.562
	var pot_base := chimney.position - origin + Vector3.UP * seat
	box(stone,pot_base-Vector3.UP*0.07,Vector3(0.84,0.14,0.84))
	for part in chimney.get_children():
		if part is MeshInstance3D:
			part.scale.y = 1.42
			part.position.y = seat - 0.14 - part.scale.y * 0.5
			part.material_override = material("brick", Color(0.78,0.73,0.67))
	_joinery(root, stone, hw, hd, height, window_x, window_w, style, pot_base)
	var works = preload("res://scripts/FrontierWorks.gd")
	var variant := int(style.index)
	if variant in [1,3,6,8]:
		works.place(root,"Receiver",Vector3(hw+.18,2.01,-hd*.31),PI/2,95)
	if variant in [0,2,5,7,9]:
		var sill := height*.60-window_w*float(style.window_ratio)*.5
		works.place(root,"Balconette",Vector3(-window_x,sill-.16,hd+.34),0,85)
	if variant in [2,4,8]:
		works.place(root,"Arcade",Vector3(-hw-.18,height-.48,depth*.28),-PI/2,90)
	if style["timber"]:
		var truss_h := rise * (1.0 - hw*0.55/roof_half) - 0.14
		for x in [-hw * 0.55, hw * 0.55]:
			box(wood,Vector3(x,height+0.04+truss_h*0.5,hd+0.46),Vector3(0.12,truss_h,0.10))
			var brace := Vector2(absf(x)*0.74,truss_h-0.08)
			box(wood,Vector3(x*0.63,height+truss_h*0.5,hd+0.46),Vector3(brace.length(),0.11,0.10),signf(x)*brace.angle())
		box(wood,Vector3(0,height+0.04,hd+0.46),Vector3(width,0.15,0.10))
	porch(world, root, origin, label, width, hd, style, wood, stone)
	batch(root,"StoneTrim",stone,Color(0.70,0.68,0.63),0.95,material("stone",Color(0.90,0.88,0.82),0.42))
	batch(root,"Woodwork",wood,style["wood"],0.88,material("wood",style["wood"],0.55))
	batch(root,"RainwaterMetal",metal,Color(0.16,0.18,0.18),0.82)
	# World-aligned weathered plaster keeps texel scale continuous across
	# window cutouts; grime and ivy decals add the damp, overgrown decay.
	# The clay map has eight full stretchers per tile, unlike the plaster maps.
	var wall := material(style["wall"], style["tint"], 0.47 if style["wall"] == "clay" else 0.18)
	var roof_mat := material(style["roof"], Color.WHITE, 0.42)
	var roof := world.get_node(label + " Roof") as MeshInstance3D
	finish_roof(roof, roof_mat, wall)
	for child in world.get_children():
		if child is StaticBody3D and str(child.name).begins_with(label+" "):
			for part in child.get_children():
				if part is MeshInstance3D and (" S" in str(child.name) or "Return" in str(child.name) or "DoorLintel" in str(child.name)):
					part.material_override = wall
		if child is MeshInstance3D and str(child.name).begins_with(label + " Foundation"):
			child.material_override = material("stone", Color(0.63,0.62,0.56))
	var door := world.get_node_or_null(label + " Door")
	if door != null:
		var door_mat := material("wood", style["wood"], 0.65)
		door_mat.uv1_world_triplanar = false
		var panel := door_mat.duplicate() as StandardMaterial3D
		panel.albedo_color = door_mat.albedo_color.darkened(0.30)
		var stile := door_mat.duplicate() as StandardMaterial3D
		stile.albedo_color = door_mat.albedo_color.lightened(0.10)
		for part in door.get_children():
			if not part is MeshInstance3D:
				continue
			# Preserve the panel relief on both sides and keep the lock dark.
			if part.name.begins_with("Panel"):
				part.material_override = panel
			elif part.name.begins_with("Stile"):
				part.material_override = stile
			elif part.mesh is SphereMesh and part.name.begins_with("Handle"):
				# Knobs meet their escutcheons. Stock sphere tessellation was
				# larger than the entire facade kit for these 9 cm handles.
				part.position.z = signf(part.position.z) * 0.108
				part.mesh.radial_segments = 12
				part.mesh.rings = 6
			elif part.mesh is CylinderMesh:
				part.mesh.radial_segments = 12
			elif part.material_override is StandardMaterial3D and part.material_override.metallic < 0.4:
				part.material_override = door_mat

static func _joinery(root: Node3D, stone: Array[Transform3D], hw: float, hd: float, height: float, window_x: float, window_w: float, style: Dictionary, chimney: Vector3) -> void:
	# Only reached on the visual client. Keep the eight source meshes, never
	# instantiate a scene per hinge/window or add colliders to the doorway.
	if _parts.is_empty():
		var scene := load(JOINERY_PATH) as PackedScene
		if scene == null:
			return
		var kit := scene.instantiate()
		for part: MeshInstance3D in kit.find_children("*", "MeshInstance3D", true, false):
			_parts[part.name] = part.mesh
		kit.free()
		_patina = material("lime", Color(1.35,1.35,1.35), 0.93)
		_patina.normal_scale = 0.52
		_patina.vertex_color_use_as_albedo = true
		_patina.roughness = 0.84
	var fittings := SurfaceTool.new()
	fittings.begin(Mesh.PRIMITIVE_TRIANGLES)
	var rise: float = style["rise"]
	var vent := &"Arch" if rise > 2.2 else &"Oculus"
	var radius_scale := minf(1.38, rise * 0.68)
	var window_h: float = window_w * style["window_ratio"]
	var leaf := "Louvre" if style["slats"] >= 5 or style["timber"] else "Plank"
	var y := height * 0.6
	for sign_x: float in [-1.0, 1.0]:
		var gable := Basis(Vector3.UP, PI if sign_x < 0 else 0.0).scaled(Vector3.ONE * radius_scale)
		fittings.append_from(_parts[vent], 0, Transform3D(gable, Vector3(0, height-0.10+rise*0.49, sign_x*(hd+0.40))))
		# Keep the rear and side openings in sync with Main._create_house_windows.
		# Narrow facades only have space for a single leaf by the corner stones.
		for aperture: Transform3D in [
			Transform3D(Basis.IDENTITY, Vector3(sign_x*window_x, y, hd)),
			Transform3D(Basis(Vector3.UP, PI), Vector3(sign_x*hw*0.44, y, -hd)),
			Transform3D(Basis(Vector3.UP, sign_x*PI/2), Vector3(sign_x*hw, y, hd*0.56)),
		]:
			stone.append(aperture * Transform3D(Basis.from_scale(Vector3(window_w+0.28, 0.16, 0.40)), Vector3(0, -window_h*0.5-0.15, 0.24)))
			stone.append(aperture * Transform3D(Basis.from_scale(Vector3(window_w+0.20, 0.14, 0.26)), Vector3(0, window_h*0.5+0.08, 0.12)))
			for side: float in [-1.0, 1.0]:
				var outside := aperture * Vector3(side*(window_w*0.5+0.50), 0, 0)
				var corner_gap := hd-absf(outside.z) if absf(aperture.basis.z.x)>0.5 else hw-absf(outside.x)
				if corner_gap < 0.22:
					continue
				var panel := Transform3D(Basis.from_scale(Vector3(1, (window_h+0.12)/1.60, 1)), Vector3(side*(window_w*0.5+0.27), 0, 0.178))
				fittings.append_from(_parts[StringName(leaf + ("Left" if side < 0 else "Right"))], 0, aperture * panel)
	fittings.append_from(_parts[&"Pot"], 0, Transform3D(Basis.IDENTITY, chimney))
	fittings.append_from(_parts[&"Lantern"], 0, Transform3D(Basis.IDENTITY, Vector3(1.28, 2.65, hd+0.175)))
	var detail := MeshInstance3D.new()
	detail.name = "Joinery"
	detail.mesh = fittings.commit()
	detail.material_override = _patina
	detail.visibility_range_end = 100.0
	detail.visibility_range_end_margin = 8.0
	root.add_child(detail)

static func finish_roof(roof: MeshInstance3D, roof_mat: Material, wall_mat: Material) -> void:
	var arrays := roof.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var count := indices.size() if not indices.is_empty() else vertices.size()
	var center := roof.mesh.get_aabb().get_center()
	center.y = roof.mesh.get_aabb().position.y + roof.mesh.get_aabb().size.y / 3.0
	var mesh := ArrayMesh.new()
	for is_roof in [true, false]:
		var surface := SurfaceTool.new()
		surface.begin(Mesh.PRIMITIVE_TRIANGLES)
		for triangle in range(0, count, 3):
			var a := vertices[indices[triangle] if not indices.is_empty() else triangle]
			var b := vertices[indices[triangle+1] if not indices.is_empty() else triangle+1]
			var c := vertices[indices[triangle+2] if not indices.is_empty() else triangle+2]
			var normal := (c-a).cross(b-a).normalized()
			if normal.dot((a+b+c)/3.0-center) < 0.0:
				var swap := b
				b = c
				c = swap
				normal = -normal
			if (normal.y > 0.1) != is_roof:
				continue
			for vertex in [a, b, c]:
				surface.set_normal(normal)
				surface.set_uv(Vector2(vertex.x, -vertex.y) if absf(normal.z) > 0.9 else Vector2(vertex.z, vertex.x))
				surface.add_vertex(vertex)
		surface.generate_tangents()
		surface.set_material(roof_mat if is_roof else wall_mat)
		surface.commit(mesh)
	roof.mesh = mesh
	roof.material_override = null

static func porch(world: Node3D, root: Node3D, origin: Vector3, label: String, width: float, hd: float, style: Dictionary, wood: Array[Transform3D], stone: Array[Transform3D]) -> void:
	var kind: int = style["porch"]
	if kind == 0:
		return
	var span := minf(width - 0.7, 7.0) if kind == 3 else 3.3
	var depth := 1.65 if kind in [2, 3] else 1.2
	var top := 3.48
	for side in [-1.0, 1.0]:
		box(wood,Vector3(side*span*0.5,top*0.5,hd+depth),Vector3(0.15,top,0.15))
		box(wood,Vector3(side*(span*0.5-0.31),top-0.46,hd+depth),Vector3(0.85,0.115,0.13),-side*PI/4)
		box(wood,Vector3(side*span*0.5,top-0.23,hd+depth),Vector3(0.23,0.11,0.23))
		box(stone,Vector3(side*span*0.5,0.12,hd+depth),Vector3(0.28,0.24,0.28))
	box(wood,Vector3(0,top-0.10,hd+depth),Vector3(span+0.2,0.17,0.16))
	if kind == 2:
		world._create_visual_gable_roof(label + " PorchRoof", origin + Vector3(0,top,hd+depth*0.5),span+0.4,depth+0.5,0.85,Color(0.2,0.2,0.2))
		var porch_roof := world.get_node(label + " PorchRoof") as MeshInstance3D
		finish_roof(porch_roof,material(style["roof"]),material("wood",style["wood"]))
	else:
		var rafters: Array[Transform3D] = []
		var slope := 0.18
		for i in range(5 + int(style["index"]) % 4):
			var x := -span*0.5 + span*i/float(4 + int(style["index"]) % 4)
			if kind == 4 and i % 3 == 1:
				continue
			var basis := Basis(Vector3.RIGHT,slope).scaled_local(Vector3(0.10,0.12,depth+0.4))
			rafters.append(Transform3D(basis,Vector3(x,top+0.12,hd+depth*0.5)))
		if kind != 4:
			var basis := Basis(Vector3.RIGHT,slope).scaled_local(Vector3(span+0.4,0.09,depth+0.5))
			rafters.append(Transform3D(basis,Vector3(0,top+0.21,hd+depth*0.5)))
		batch(root,"PorchCanopy",rafters,Color.WHITE,0.95,material("wood" if kind == 4 else style["roof"],Color(0.8,0.8,0.76)))
	if kind == 3:
		for side in [-1.0,1.0]:
			for i in range(4):
				box(wood,Vector3(side*(1.25+i*0.55),0.60,hd+depth),Vector3(0.07,1.0,0.08))
			box(wood,Vector3(side*(span*0.25+0.55),1.1,hd+depth),Vector3(span*0.5-1.1,0.08,0.10))

static func box(list: Array[Transform3D], pos: Vector3, size: Vector3, roll: float = 0.0) -> void:
	list.append(Transform3D(Basis(Vector3.FORWARD, -roll).scaled_local(size),pos))

static func _finish_repairs(world: Node3D, label: String) -> void:
	# Main adds these two placeholders after decorate(). Reuse their nodes,
	# keeping both effects on the surfaces instead of floating above them.
	var chip := world.get_node_or_null(label + " BrokenGlassA") as MeshInstance3D
	var pane := world.get_node_or_null(label + " FrontWindowLeft Glass") as MeshInstance3D
	if chip and pane:
		var glass := SurfaceTool.new()
		glass.begin(Mesh.PRIMITIVE_TRIANGLES)
		for p in [Vector3.ZERO, Vector3(0,0.24,0), Vector3(0.06,0,0),
					Vector3(0.06,0,0), Vector3(0.09,0.11,0), Vector3(0.22,0,0)]:
			glass.set_normal(Vector3.BACK)
			glass.add_vertex(p)
		chip.mesh = glass.commit()
		chip.transform = Transform3D(Basis.IDENTITY, pane.position + pane.scale * Vector3(-0.5,-0.5,0.5) + Vector3.BACK*0.004)
	var patch := world.get_node_or_null(label + " BigRustRoofPatch") as MeshInstance3D
	if patch:
		var sheet := SurfaceTool.new()
		sheet.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in 25:
			var z := i/24.0 - 0.5
			var y := 0.006 + 0.022 * (i % 2)
			sheet.add_vertex(Vector3(-0.78, y, z))
			sheet.add_vertex(Vector3(0.78 + 0.019*sin(i*2.7), y, z))
			if i > 0:
				var j := 2*i
				for index in [j-2, j-1, j, j, j-1, j+1]:
					sheet.add_index(index)
		sheet.generate_normals()
		patch.mesh = sheet.commit()
		patch.scale = Vector3.ONE
		patch.position.y -= 0.045
		patch.material_override = material("lime", Color(0.33,0.19,0.12), 0.8)
		patch.material_override.cull_mode = BaseMaterial3D.CULL_DISABLED

static func interior(world: Node3D, origin: Vector3, label: String, width: float, depth: float, height: float) -> void:
	_finish_repairs(world, label)
	var root := Node3D.new()
	root.name = label + " InteriorFinish"
	root.position = origin
	world.add_child(root)
	var trim: Array[Transform3D] = []
	var plaster: Array[Transform3D] = []
	var hw := width * 0.5 - 0.22
	var hd := depth * 0.5 - 0.22
	# Low wainscoting sits below the windows; the entrance remains clear.
	for x in [-hw, hw]:
		box(plaster, Vector3(x,0.65,0),Vector3(0.04,1.1,depth-0.44))
		for y in [0.18,1.22]:
			box(trim,Vector3(x,y,0),Vector3(0.09,0.1,depth-0.44))
	box(plaster,Vector3(0,0.65,-hd),Vector3(width-0.44,1.1,0.04))
	for y in [0.18,1.22]:
		box(trim,Vector3(0,y,-hd),Vector3(width-0.44,0.1,0.09))
	# Ceiling and beams close off the underside of the roof.
	box(plaster,Vector3(0,height-0.12,0),Vector3(width-0.4,0.08,depth-0.4))
	for z in [-hd*0.65,0.0,hd*0.65]:
		box(trim,Vector3(0,height-0.23,z),Vector3(width-0.4,0.18,0.16))
	batch(root,"InteriorWood",trim,Color(0.30,0.21,0.14),0.9)
	batch(root,"WarmPlaster",plaster,Color(0.66,0.60,0.50),0.95)
	# Furnishings cannot be resolved from the opposite end of the village.
	# Only geometry is culled; sleep interactions and save nodes remain active.
	for suffix in [" Bed"," Furniture"," Fridge"," Toilet"," Sink"," Stove"," SinkCabinet"]:
		var furniture := world.get_node_or_null(NodePath(label + suffix))
		if furniture != null:
			limit_detail(furniture)

static func limit_detail(node: Node) -> void:
	if node is GeometryInstance3D:
		node.visibility_range_end = 65.0
		node.visibility_range_end_margin = 8.0
	for child in node.get_children():
		limit_detail(child)

static func batch(root: Node3D, title: String, transforms: Array[Transform3D], color: Color, roughness: float, surface: Material = null) -> void:
	var mesh := BoxMesh.new()
	mesh.size = Vector3.ONE
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = roughness
	mesh.material = surface if surface != null else mat
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = transforms.size()
	for i in transforms.size(): mm.set_instance_transform(i,transforms[i])
	var instance := MultiMeshInstance3D.new()
	instance.name = title
	instance.multimesh = mm
	instance.visibility_range_end = 180.0
	root.add_child(instance)
