extends SceneTree
## Run on the actual imported coastal art and collider, independently of world generation.
const Mouth := preload("res://scripts/RiverMouth.gd")
const DIR := "res://assets/models/environment/east_coast/"
var errors := 0

func _initialize() -> void:
	_run.call_deferred()

func check(ok: bool, message: String) -> void:
	if not ok:
		errors += 1
		push_error(message)

func _run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var physics: Node3D = load(DIR+"estuary_mainland_physics.glb").instantiate()
	world.add_child(physics)
	physics.position.x = Mouth.COAST_ORIGIN_X
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var shallowest := INF
	for x in range(488, 524):
		for side in range(-4, 5):
			var p := Vector3(x, 0, Mouth.Z + side)
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*6, p+Vector3.DOWN*10))
			check(not hit.is_empty(), "Missing imported shelf at %s" % p)
			if not hit.is_empty():
				shallowest = minf(shallowest, Mouth.WATER_Y-float(hit.position.y))
	check(shallowest >= 2.2, "Beach rises across the navigable mouth: minimum depth %.3f m" % shallowest)
	var dry_berm := Vector3(498.5, 0, Mouth.Z+20)
	var dry_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(dry_berm+Vector3.UP*6, dry_berm+Vector3.DOWN*10))
	check(not dry_hit.is_empty() and dry_hit.position.y > Mouth.WATER_Y, "Beach berm beyond the cut must remain dry")
	var art: Node3D = load(DIR+"estuary_mainland.glb").instantiate()
	var mesh: Mesh = art.find_child("PlayaTramo_02", true, false).mesh
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var compared := 0
	for v in vertices:
		if absf(v.z-Mouth.Z) > 8 or v.x < -8 or v.x > 8:
			continue
		var p := v + Vector3.RIGHT * Mouth.COAST_ORIGIN_X
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*6, p+Vector3.DOWN*10))
		check(not hit.is_empty() and absf(hit.position.y-p.y) < 0.03, "Beach art and collision differ at %s" % p)
		compared += 1
	check(compared > 30, "No visible beach vertices tested")
	art.free()
	var water: Node3D = load(DIR+"estuary_sea.glb").instantiate()
	var surface: Mesh = water.find_child("MarCostero", true, false).mesh
	var arrays := surface.surface_get_arrays(0)
	var first_column := INF
	var seam_uv := Vector2.ONE
	for i in arrays[Mesh.ARRAY_VERTEX].size():
		var p: Vector3 = arrays[Mesh.ARRAY_VERTEX][i]
		if absf(p.z-Mouth.Z) < 2 and p.x < first_column:
			first_column = p.x
			seam_uv = arrays[Mesh.ARRAY_TEX_UV][i]
	check(absf(first_column + Mouth.COAST_ORIGIN_X - Mouth.SURFACE_SEAM_X) < 0.05 and seam_uv.x < 0.6,
			"First visible seawater row must match the river endpoint at full channel depth")
	water.free()
	world.free()
	print("RiverMouthRegression: ", compared, " mesh/collision samples; minimum navigable depth ", shallowest, " m; errors=", errors)
	quit(1 if errors else 0)
