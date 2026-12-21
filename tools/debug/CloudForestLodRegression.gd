extends SceneTree
## Run with a real renderer and the launcher's cloud flags (full visibility, 180/260 m).

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass

func _initialize() -> void: call_deferred("run")

func run() -> void:
	var world := World.new()
	root.add_child(world)
	world._load_forest_tree_pack()
	var batches: Array = []
	var errors := 0
	var variants := 0
	for entry: Dictionary in world._forest_tree_meshes:
		batches.append([Transform3D(Basis(Vector3.RIGHT, -PI/2), Vector3.ZERO)])
		if entry.get("branch_mesh") == null:
			continue
		variants += 1
		var mesh := entry.get("multimesh_mesh") as ArrayMesh
		if mesh == null or mesh.get_surface_count() == 0:
			push_error("Leafy tree has no distant geometry")
			errors += 1
			continue
		var atlas := false
		for i in mesh.get_surface_count():
			var mat := mesh.surface_get_material(i)
			if mat is StandardMaterial3D:
				atlas = atlas or mat.albedo_texture != null
			elif mat is ShaderMaterial:
				atlas = atlas or mat.get_shader_parameter("albedo_texture") != null
		if not atlas or absf(mesh.get_aabb().size.z - float(entry.height)) > .05:
			push_error("Distant tree lost its authored atlas or fitted height")
			errors += 1
	world._flush_forest_multimeshes(batches)
	var focus := Node3D.new()
	world.add_child(focus)
	world.player = focus
	var changes := [0]
	for batch: Dictionary in world._forest_lod_batches:
		batch.leaves.visibility_changed.connect(func(): changes[0] += 1)
	world._update_forest_visibility()
	focus.position = world.WestTerrain.BELFRY
	world._update_forest_visibility()
	for batch: Dictionary in world._forest_lod_batches:
		if batch.detailed or batch.trunk.visible or batch.leaves.visible:
			push_error("Leaving the mainland must retire the entire tree")
			errors += 1
	# Return high above the mainland. The tree must reappear before its
	# detailed branches do, even on a long flight through empty sectors.
	var approach := {2000.0: false, 1150.0: true, 820.0: true, 390.0: true}
	for distance: float in approach:
		focus.position = Vector3(-distance,150,0)
		world._update_forest_visibility()
		for batch: Dictionary in world._forest_lod_batches:
			if batch.detailed or batch.trunk.visible != approach[distance] or batch.leaves.visible:
				push_error("Wrong distant crown on approach at %s" % distance)
				errors += 1
	focus.position = Vector3.ZERO
	for distance: float in [0.0, 270.0, 280.0, 200.0, 160.0]:
		var previous: int = changes[0]
		focus.position.z = distance
		world._update_forest_visibility()
		if distance in [280.0, 200.0] and changes[0] != previous:
			push_error("Distant leaves were reinserted despite remaining at the same LOD")
			errors += 1
		for batch: Dictionary in world._forest_lod_batches:
			var entry: Dictionary = world._forest_tree_meshes[batch.variant]
			var near := distance < 180.0
			if not batch.trunk.visible or batch.detailed != near or batch.leaves.visible != near or batch.leaves.cast_shadow != batch.trunk.cast_shadow or batch.trunk.multimesh.mesh != (entry.mesh if near else entry.multimesh_mesh):
				push_error("Tree batch did not switch between detailed branches and distant atlas")
				errors += 1
	if variants == 0 or world._forest_lod_batches.size() != variants: errors += 1
	print("CLOUD_FOREST_LOD variants=", variants, " errors=", errors)
	quit(1 if errors else 0)
