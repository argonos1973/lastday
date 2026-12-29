extends SceneTree
const WorldTest = preload("res://tools/debug/NaturalGroundCoverRegression.gd")
const Understory = preload("res://scripts/ForestUnderstory.gd")
const Deadwood = preload("res://scripts/ForestDeadwood.gd")
func _initialize() -> void: call_deferred("run")

func check_grass(tall: bool) -> int:
	var material := Understory.grass_material(tall)
	var atlas := material.get_shader_parameter("shoots") as Texture2D
	var pixels := atlas.get_image() if atlas else null
	if not pixels:
		push_error("Missing meadow photograph")
		return 1
	if pixels.is_compressed():
		pixels.decompress()
	# A saturated 16-bit mask exposes the black background around each shoot.
	var visible := 0
	var black := 0
	for y in range(0, pixels.get_height(), 8):
		for x in range(0, pixels.get_width(), 8):
			var sample := pixels.get_pixel(x, y)
			if sample.a > .4:
				visible += 1
				if sample.v < .07:
					black += 1
	if visible == 0 or black > visible * .02 or pixels.detect_alpha() == Image.ALPHA_NONE:
		push_error("Bad grass cutout: %d black samples of %d visible" % [black, visible])
		return 1
	var names := Understory.SEED_HEADS if tall else Understory.GRASSES
	for i in names.size():
		var near_mesh := Understory.grass(i, tall)
		var far_mesh := Understory.grass(i, tall, true)
		for mesh: Mesh in [near_mesh, far_mesh]:
			var photo := mesh.surface_get_material(0) as BaseMaterial3D
			if mesh.get_surface_count() != 1 or not photo or photo.albedo_texture != atlas \
					or mesh.get_aabb().position.y >= 0 or mesh.get_aabb().end.y < .5:
				push_error("Grass loses its roots or shared atlas: " + names[i])
				return 1
		if far_mesh.get_faces().is_empty() or far_mesh.get_faces().size() >= near_mesh.get_faces().size():
			push_error("Missing lightweight grass for " + names[i])
			return 1
	return 0

func run() -> void:
	var errors := check_grass(false) + check_grass(true)
	var sources := [Deadwood.mesh()]
	for part in Understory.SPECIMENS + ["HelechoAlto", "HelechoBajo", "Mata", "Lentisco", "Espino", "Matorral"]:
		var plant := Understory.mesh(part)
		var mat := Understory.foliage(plant)
		var photo := mat.get_shader_parameter("pigment") as Texture2D
		# PortableCompressedTexture2D.has_alpha() can be false for a BC3
		# cutout. Inspect the pixels that actually reached the renderer.
		var pixels := photo.get_image() if photo else null
		if pixels and pixels.is_compressed():
			pixels.decompress()
		if not pixels or pixels.detect_alpha() == Image.ALPHA_NONE \
				or not mat.get_shader_parameter("relief") or not mat.get_shader_parameter("surface"):
			push_error("Missing foliage cutout or surface maps: " + part)
			errors += 1
		sources.append(plant)
	for mesh in sources:
		for surface in range(mesh.get_surface_count()):
			var arrays: Array = mesh.surface_get_arrays(surface)
			for vertex: Vector3 in arrays[Mesh.ARRAY_VERTEX]:
				if not vertex.is_finite(): errors += 1
	var world := WorldTest.TestWorld.new()
	root.add_child(world)
	world._world_rng.seed = 173
	var state := world._world_rng.state
	var trees: Array = []
	for x in range(100,250,3):
		for z in range(100,200,3): trees.append(Vector3(x,world._get_exact_ground_y(x,z),z))
	Deadwood.build(world,trees)
	var count := 0
	for node in world.get_children():
		if not str(node.name).begins_with("ForestDeadwood_"): continue
		count += node.multimesh.instance_count
		for i in range(node.multimesh.instance_count):
			var transform: Transform3D = node.multimesh.get_instance_transform(i)
			var pos: Vector3 = node.position+transform.origin
			for t in [-1.2,0.0,1.2]:
				var point: Vector3 = pos+transform.basis.x*t
				if not world._can_place_ground_vegetation(point) or world._road_verge_growth(point)<.9: errors += 1
				if absf(point.y-world._get_exact_ground_y(point.x,point.z))>.09: errors += 1
	if count == 0 or world._world_rng.state != state: errors += 1
	print("FOREST_DETAILS errors=",errors," deadwood=",count)
	world.queue_free()
	await process_frame
	quit(0 if errors==0 else 1)
