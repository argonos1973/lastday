extends RefCounted
## Client only. Everything below is in the same local frame as the rock.
const Caves = preload("res://scripts/SouthCaves.gd")
const COAST := "res://assets/models/environment/east_coast/"
var rng := RandomNumberGenerator.new()
var cave: Caves

func build(site: Caves, world) -> void:
	cave = site
	rng.seed = 71489
	var bed := load(world.BED_MODEL_PATH) as PackedScene
	var locker := _locker()
	for camp: Dictionary in Caves.CAMPS.values():
		var facing := PI if camp.rest.x > 0 else 0.0
		for p: Vector3 in camp.beds:
			var cot: Node3D = bed.instantiate()
			cot.position = p
			cot.rotation.y = facing
			cot.scale = Caves.COT_SCALE
			cave.add_child(cot)
			for mesh: MeshInstance3D in cot.find_children("*", "MeshInstance3D", true, false):
				mesh.visibility_range_end = 54
		var chest := MeshInstance3D.new()
		chest.mesh = locker
		chest.position = camp.chest
		chest.rotation.y = facing
		chest.visibility_range_end = 54
		cave.add_child(chest)
	_hearths(world)
	# Cool, low light bounced from the mouths gives the bends a silhouette
	# without revealing the beds from outside or adding a source of heat.
	for p in [Vector3(9,2.85,-25), Vector3(-7,3.05,26)]:
		_light(p, Color("a2c7e9"), 1.35, 12)
	_light(Vector3(13.8,3.8,4.8), Color("88cae0"), 2.3, 12)
	_light(Vector3(-14,3.5,7), Color("9dc5cc"), 1.9, 12)
	# Pick out the two bends under the summits; leave the long runs dark.
	_light(Vector3(-86,4.8,13), Color("a6bebf"), .87, 11)
	_light(Vector3(-41,4.1,105), Color("99b6cf"), .95, 12)
	_entrances()
	var kit := (load("res://assets/models/environment/field_camp/field_camp.glb") as PackedScene).instantiate()
	# Separate batches keep the far chambers out of the entrance draws.
	for area in [Rect2(-22,-37,44,74), Rect2(-99,-4,77,41), Rect2(-84,37,73,79)]:
		_flowstone(kit.get_node("Scree").mesh, area)
	kit.free()

func _hearths(world) -> void:
	# Keep the ash and stones in the cave mesh group, not under the
	# temporary firewood model that disappears when its fuel runs out.
	var stones := []
	var ash := SurfaceTool.new()
	ash.begin(Mesh.PRIMITIVE_TRIANGLES)
	for camp: Dictionary in Caves.CAMPS.values():
		_cylinder(ash, camp.pit, .038, .77, .69)
		for i in 14:
			var angle := TAU * i / 14
			var centre: Vector3 = camp.pit + Vector3(sin(angle) * .73, .045, cos(angle) * .73)
			var size := Vector3(.21, .1 + .035 * sin(i * 4.8), .155)
			stones.append(Transform3D(Basis(Vector3.UP, angle).scaled_local(size), centre))
	_batch("Hearths", world._get_forest_rock_mesh(Caves.ORIGIN), MaterialFactory.make_forest_rock_material(Vector3(.52,.49,.43)), stones)
	var bed := MeshInstance3D.new()
	bed.mesh = ash.commit()
	bed.material_override = MaterialFactory.make_forest_rock_material(Vector3(.17,.15,.14))
	bed.visibility_range_end = 54
	cave.add_child(bed)

func _light(p: Vector3, tint: Color, energy: float, radius: float) -> void:
	var light := OmniLight3D.new()
	light.position = p
	light.light_color = tint
	light.light_energy = energy
	light.omni_range = radius
	light.omni_attenuation = .85
	light.light_specular = .35
	light.distance_fade_enabled = true
	light.distance_fade_begin = 42
	light.distance_fade_length = 12
	cave.add_child(light)

# One mesh shared by both field lockers, including straps and hasp.
func _locker() -> ArrayMesh:
	var boards := SurfaceTool.new()
	var iron := SurfaceTool.new()
	for tool in [boards, iron]:
		tool.begin(Mesh.PRIMITIVE_TRIANGLES)
	var wood := StandardMaterial3D.new()
	wood.albedo_texture = load(COAST + "cay_wood_floor_deck_diff_4k.webp")
	wood.uv1_triplanar = true
	wood.uv1_scale = Vector3(.7, 1.6, .7)
	wood.albedo_color = Color("ac8960")
	boards.set_material(wood)
	var metal := StandardMaterial3D.new()
	metal.albedo_texture = load(COAST + "cay_rusty_metal_03_diff_4k.webp")
	metal.albedo_color = Color("7f8479")
	metal.uv1_triplanar = true
	metal.metallic = .65
	metal.roughness = .46
	iron.set_material(metal)
	var box := BoxMesh.new()
	_box(iron, box, Vector3(0,.32,0), Vector3(.68,.61,1.18))
	for i in 5:
		_box(boards, box, Vector3(0,.08 + i*.12,0), Vector3(.715,.114,1.21))
	for i in 4:
		_box(boards, box, Vector3((i-1.5)*.185,.63,0), Vector3(.18,.05,1.23))
	for z in [-.54, -.31, .31, .54]:
		_box(iron, box, Vector3(0,.335,z), Vector3(.739,.669,.046))
	for y in [.057,.49,.598]:
		_box(iron, box, Vector3(0,y,0), Vector3(.743,.037,1.24))
	_box(iron, box, Vector3(.38,.49,0), Vector3(.026,.22,.115))
	_box(iron, box, Vector3(.405,.46,0), Vector3(.06,.05,.065))
	var mesh := boards.commit()
	iron.commit(mesh)
	return mesh

func _box(tool: SurfaceTool, box: BoxMesh, p: Vector3, size: Vector3) -> void:
	tool.append_from(box, 0, Transform3D(Basis.from_scale(size), p))

func _cylinder(tool: SurfaceTool, foot: Vector3, height: float, bottom: float, top: float) -> void:
	var shape := CylinderMesh.new()
	shape.radial_segments = 12
	shape.rings = 1
	shape.bottom_radius = bottom
	shape.top_radius = top
	shape.height = height
	tool.append_from(shape, 0, Transform3D(Basis.IDENTITY, foot + Vector3.UP * height * .5))

func _batch(label: String, mesh: Mesh, material: Material, placements: Array) -> void:
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = MultiMesh.new()
	node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
	node.multimesh.mesh = mesh
	node.multimesh.instance_count = placements.size()
	for i in placements.size():
		node.multimesh.set_instance_transform(i, placements[i])
	node.material_override = material
	node.visibility_range_end = 78
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cave.add_child(node)

func _entrances() -> void:
	var cover := (load(Caves.DIR + "cave_growth.glb") as PackedScene).instantiate()
	var leaves := ShaderMaterial.new()
	leaves.shader = load("res://shaders/south_cave_ivy.gdshader")
	leaves.set_shader_parameter("atlas", load(Caves.DIR + "cave_leaves.png"))
	for plant: MeshInstance3D in cover.get_children():
		plant.material_override = leaves
		# Automatic LOD prunes disconnected leaves. Only the small inner
		# thicket needs to keep its silhouette as far away as the rock.
		if plant.name.ends_with("Thicket"):
			plant.lod_bias = 128
			plant.visibility_range_end = 820
		else:
			plant.visibility_range_end = 150 if plant.name.ends_with("Ivy") else 82
		plant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cave.add_child(cover)

func _flowstone(scree: Mesh, area: Rect2) -> void:
	var gravel := []
	var teeth := SurfaceTool.new()
	teeth.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in 2500:
		var xz := Vector2(rng.randf_range(area.position.x, area.end.x), rng.randf_range(area.position.y, area.end.y))
		var cut := Caves.section(xz + Vector2(Caves.ORIGIN.x, Caves.ORIGIN.z))
		if cut.r < -.3 or cut.r > 1.55 or cut.b < -1:
			continue
		var p := Vector3(xz.x,0,xz.y)
		var size := rng.randf_range(.22, .89) * clampf(1.6 - cut.r, .24, 1.5)
		gravel.append(Transform3D(Basis(Vector3.UP, rng.randf_range(0,TAU)).scaled(Vector3.ONE * size), p))
		# The roots extend into the irregular overhead rock. Leave at least
		# three metres clear everywhere, including across the side galleries.
		if cut.g < 4.35 or rng.randf() > .34:
			continue
		for j in rng.randi_range(3,7):
			var tip := p + Vector3(rng.randf_range(-.45,.45), maxf(3.1, cut.g - rng.randf_range(.5,2.0)), rng.randf_range(-.45,.45))
			var radius := rng.randf_range(.09,.29)
			var stem := cut.g - tip.y + 1.1
			_cylinder(teeth, tip, stem * .65, .014, radius)
			_cylinder(teeth, tip + Vector3.UP * stem * .65, stem * .35, radius, radius * 2.3)
	var rock := MaterialFactory.make_forest_rock_material(Vector3(.66,.65,.60))
	_batch("Scree", scree, rock, gravel)
	var stalactites := MeshInstance3D.new()
	stalactites.mesh = teeth.commit()
	stalactites.material_override = MaterialFactory.make_forest_rock_material(Vector3(.97,.88,.73))
	stalactites.visibility_range_end = 54
	cave.add_child(stalactites)
