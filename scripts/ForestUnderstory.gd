extends RefCounted
## Client-only, deterministic understory. Shared meshes and spatial batches.
const Art = preload("res://scripts/Heritage.gd")
const BATCH_CELL := 48.0
const SPECIMENS := ["Fronda", "Roseta", "Ribazo"]
const GRASSES := ["Grama", "Barranco", "Ladera", "Laston", "Rastrojo", "Solana"]
const SEED_HEADS := ["Avena", "Espiga"]

static func grass(variant: int, tall := false, distant := false) -> Mesh:
	var name: String = (SEED_HEADS if tall else GRASSES)[variant]
	return Art.mesh("prado", name + ("Lejos" if distant else ""))

## All variants and both detail levels of one species use the same UV atlas.
static func grass_material(tall := false) -> ShaderMaterial:
	var source := grass(0, tall).surface_get_material(0) as BaseMaterial3D
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/field_grass.gdshader")
	material.set_shader_parameter("shoots", source.albedo_texture)
	return material

static func mesh(part: String) -> Mesh:
	return Art.mesh("sotobosque", part)

static func foliage(source: Mesh, fade := Vector2(45, 65)) -> ShaderMaterial:
	var leaf := source.surface_get_material(0) as BaseMaterial3D
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/forest_understory.gdshader")
	material.set_shader_parameter("pigment", leaf.albedo_texture)
	material.set_shader_parameter("relief", leaf.normal_texture)
	material.set_shader_parameter("surface", leaf.roughness_texture)
	material.set_shader_parameter("fade_range", fade)
	return material

static func build(world: Node3D, tree_positions: Array, include_fields := true) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ 0xFE471
	var batches: Dictionary = {}
	var graphics := preload("res://scripts/GraphicsSettings.gd")
	var quality := clampf(graphics.detail_factor()/1.35,.3,1.0)
	var analytic_ground := graphics.cloud_mode()
	var slice_start := Time.get_ticks_usec()
	for tree: Vector3 in tree_positions:
		# Stable per-tree samples keep quality settings from rearranging plants.
		if Time.get_ticks_usec() - slice_start >= 30000:
			await world.get_tree().process_frame
			slice_start = Time.get_ticks_usec()
		rng.seed = hash(tree) ^ 0xFE471
		if rng.randf() > .56: continue
		for i in range(4):
			var angle := rng.randf_range(0,TAU)
			var pos := tree + Vector3(cos(angle),0,sin(angle))*rng.randf_range(.8,5.5)
			var variant := rng.randi_range(0,2)
			var scale_value := rng.randf_range(.65,1.25)
			var yaw := rng.randf_range(0,TAU)
			var visible_sample := rng.randf()
			if visible_sample > quality: continue
			if not world._can_place_forest_floor(pos): continue
			if world._road_verge_growth(pos) < .45: continue
			if preload("res://scripts/HighMountainZone.gd").blocks_vegetation(pos) or preload("res://scripts/HighMountainZone.gd").on_road(pos,1.0): continue
			var ground: float = world._get_ground_height(pos) if analytic_ground else world._get_exact_ground_y(pos.x,pos.z)
			pos.y = world._cover_surface_y(pos,ground)
			if world._cover_ground != null and world._cover_ground.bare_rock(world, pos): continue
			pos.y += .005
			var key := Vector3i(floori(pos.x/BATCH_CELL),floori(pos.z/BATCH_CELL),variant)
			if not batches.has(key): batches[key] = []
			batches[key].append(Transform3D(Basis(Vector3.UP,yaw).scaled(Vector3.ONE*scale_value),pos))
	if include_fields and world.has_node("SouthernTerrain"):
		preload("res://scripts/SouthValley.gd").field_edges(batches, BATCH_CELL, quality)
	var meshes: Array[Mesh] = []
	var materials: Array[ShaderMaterial] = []
	for part: String in SPECIMENS:
		var source := mesh(part)
		meshes.append(source)
		materials.append(foliage(source))
	for key: Vector3i in batches:
		if Time.get_ticks_usec() - slice_start >= 30000:
			await world.get_tree().process_frame
			slice_start = Time.get_ticks_usec()
		var transforms: Array = batches[key]
		var node := MultiMeshInstance3D.new()
		node.name = "ForestUnderstory_%s_%s_%s" % [key.x,key.y,key.z]
		var origin := Vector3((key.x+.5)*BATCH_CELL,0,(key.y+.5)*BATCH_CELL)
		node.position = origin
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.mesh = meshes[key.z]
		node.multimesh.instance_count = transforms.size()
		for i in range(transforms.size()):
			var t: Transform3D = transforms[i]
			t.origin -= origin
			node.multimesh.set_instance_transform(i,t)
		node.material_override = materials[key.z]
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = 80
		world.add_child(node)
