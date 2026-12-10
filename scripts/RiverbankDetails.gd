extends RefCounted
## Individually grounded riparian plants, batched across adjacent reaches.
const Mouth = preload("res://scripts/RiverMouth.gd")
const ASSETS := ["riparian_sedge", "riparian_willow"]
static var _meshes: Array = []
static var _meshes_loaded := false

static func _load_meshes() -> void:
	if _meshes_loaded:
		return
	_meshes_loaded = true
	_meshes.resize(ASSETS.size())
	for variant in ASSETS.size():
		var scene: PackedScene = load(GameConst.RIVERBANK_DIR + ASSETS[variant] + ".glb")
		if scene == null:
			continue
		var source := scene.instantiate()
		var parts := source.find_children("*", "MeshInstance3D", true, false)
		if not parts.is_empty():
			_meshes[variant] = (parts[0] as MeshInstance3D).mesh
			var foliage := ShaderMaterial.new()
			foliage.shader = preload("res://shaders/riparian_foliage.gdshader")
			foliage.set_shader_parameter("leaf_color", Color(.055,.13,.035) if variant == 1 else Color(.12,.19,.055))
			_meshes[variant].surface_set_material(0, foliage)
		source.free()

static func placements(world: Node3D, center: Vector3, size: Vector2, yaw: float) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([center, size, yaw])
	var along := Vector3(cos(deg_to_rad(yaw)), 0, -sin(deg_to_rad(yaw)))
	var across := Vector3(sin(deg_to_rad(yaw)), 0, cos(deg_to_rad(yaw)))
	var batches: Array = [[], []]
	var lake := size.x >= 60.0
	var rx := size.x * .43
	var rz := size.y * .43
	var perimeter := PI * (3.0 * (rx + rz) - sqrt((3.0 * rx + rz) * (rx + 3.0 * rz)))
	var count := ceili(perimeter / 5.7) if lake else maxi(1, ceili(size.x / 5.8))
	for side in ([1.0] if lake else [-1.0, 1.0]):
		for i in range(count):
			var pos: Vector3
			var outward: Vector3
			if lake:
				var theta := TAU * float(i) / float(count)
				outward = (along * (cos(theta) / rx) + across * (sin(theta) / rz)).normalized()
				pos = center + along * (cos(theta) * rx) + across * (sin(theta) * rz)
			else:
				outward = across * float(side)
				pos = center + along * (float(i + .5) * size.x / count - size.x * .5) + outward * (size.y * .5 + .12)
			# Leave open muddy reaches between clumps. Six-metre flat modules
			# floated above the bank's slope and formed rectangular grassy ledges.
			var plant_count := rng.randi_range(3,8) if rng.randf() < .8 else 0
			for plant in range(plant_count):
				var root_pos := pos + Vector3.UP.cross(outward) * rng.randf_range(-2.8,2.8) + outward * rng.randf_range(1.0,5.8)
				if Mouth.sand_weight(root_pos.x,root_pos.z) > .35 \
						or float(world.call("get_river_depth_at",root_pos)) > .02 \
						or not bool(world.call("_can_place_ground_vegetation",root_pos,-1.0)):
					continue
				root_pos.y = float(world.call("_get_ground_height",root_pos)) + .008
				var shrub := plant == 0 and rng.randf() < .7
				var scale := rng.randf_range(.75,1.20) if shrub else rng.randf_range(.55,1.05)
				var plant_basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale)
				batches[1 if shrub else 0].append(Transform3D(plant_basis,root_pos))
	return batches

static func create(world: Node3D, center: Vector3, size: Vector2, yaw: float) -> Node3D:
	return _build_batches(world, placements(world,center,size,yaw))

static func create_course(world) -> Node3D:
	var batches: Array = [[], []]
	for segment: Dictionary in world.river_segments_data:
		if segment.reach == "outlet" and segment.a.x >= Mouth.SURFACE_SEAM_X-.01:
			continue
		var placed := placements(world,segment.center,segment.size,segment.yaw)
		for variant in ASSETS.size():
			batches[variant].append_array(placed[variant])
	return _build_batches(world,batches)

static func _build_batches(world: Node3D, batches: Array) -> Node3D:
	_load_meshes()
	var root := Node3D.new()
	root.name = "ReferenceRiverbanks"
	world.add_child(root)
	for variant in ASSETS.size():
		if batches[variant].is_empty() or _meshes[variant] == null:
			continue
		var cells := {}
		for transform: Transform3D in batches[variant]:
			var cell := Vector2i(floori(transform.origin.x/48.0),floori(transform.origin.z/48.0))
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(transform)
		for cell: Vector2i in cells:
			var origin := Vector3((cell.x+.5)*48.0,0,(cell.y+.5)*48.0)
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.mesh = _meshes[variant]
			multi.instance_count = cells[cell].size()
			for i in range(multi.instance_count):
				var local: Transform3D = cells[cell][i]
				local.origin -= origin
				multi.set_instance_transform(i,local)
			var node := MultiMeshInstance3D.new()
			node.name = "BankVariant%d_%d_%d" % [variant,cell.x,cell.y]
			node.position = origin
			node.multimesh = multi
			node.visibility_range_end = 110.0
			node.visibility_range_end_margin = 15.0
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(node)
	return root
