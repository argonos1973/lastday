extends SceneTree
## Run on the actual imported coastal art and collider, independently of world generation.
const Mouth := preload("res://scripts/RiverMouth.gd")
const Swell := preload("res://scripts/SeaSwell.gd")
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
	var beach: MeshInstance3D = null
	for candidate: MeshInstance3D in art.find_children("PlayaTramo_*","MeshInstance3D",true,false):
		var extent: AABB = candidate.transform * candidate.mesh.get_aabb()
		if extent.position.z <= Mouth.Z and extent.end.z >= Mouth.Z:
			beach = candidate
			break
	check(beach != null, "Beach piece containing the river mouth exists")
	if beach == null:
		print("RiverMouthRegression errors=",errors)
		quit(1)
		return
	var mesh: Mesh = beach.mesh
	var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var colors: PackedColorArray = mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var compared := 0
	var submerged_floor := 0
	var floor_is_wet_sand := true
	for i in vertices.size():
		var v := vertices[i]
		var p := beach.transform * v + Vector3.RIGHT * Mouth.COAST_ORIGIN_X
		if absf(p.z-Mouth.Z) > Mouth.BANK_WIDTH or p.x < 488 or p.x > 526:
			continue
		# The uncut deep shelf ends on the separate seabed collider; compare
		# the channel and banks carved into this imported beach instead.
		if p.y < Mouth.WATER_Y-Mouth.DEPTH-.1:
			continue
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*6, p+Vector3.DOWN*10))
		check(not hit.is_empty() and absf(hit.position.y-p.y) < 0.03, "Beach art and collision differ at %s (hit %s)" % [p, hit.get("position", "none")])
		compared += 1
		if p.x < 498 and absf(p.z-Mouth.Z) < 3 and p.y < -2.0:
			submerged_floor += 1
			floor_is_wet_sand = floor_is_wet_sand and colors[i].a < .01 and colors[i].b > .99
	check(compared > 30, "No visible beach vertices tested")
	check(submerged_floor > 0 and floor_is_wet_sand,
		"Carved estuary floor must remain wet sand inland of the beach waterline")
	# The navigable opening widens through the beach; its exposed banks must
	# still have real collision at the same height as the visible sand.
	check(Mouth.half_width_at(500.0) > Mouth.half_width_at(475.0) + 3.0, "Mouth did not open towards the sea")
	var bank_checks := 0
	for x in [494.0, 496.5, 499.0]:
		for direction in [-1.0, 1.0]:
			var edge := Mouth.half_width_at(x)
			for offset in [1.5, 3.0, 5.0]:
				var p := Vector3(x, 0, Mouth.Z+direction*(edge+offset))
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*6, p+Vector3.DOWN*10))
				check(not hit.is_empty() and hit.position.y >= Mouth.WATER_Y-.12, "Missing dry bank at %s" % p)
				bank_checks += 1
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
	var sampler := Swell.SurfaceSampler.new(surface, Transform3D(Basis.IDENTITY, Vector3(Mouth.COAST_ORIGIN_X,Mouth.WATER_Y,0)))
	for time in [0.0, 1.7, 13.0, 41.0]:
		for side in [-8.0, 0.0, 8.0]:
			var at := Vector3(Mouth.SURFACE_SEAM_X, Mouth.WATER_Y, Mouth.Z+side)
			check(absf(sampler.height_at(at, time)-Mouth.WATER_Y) < .001, "Swell opens a gap at the river seam")
	var offshore := Vector3(540, Mouth.WATER_Y, Mouth.Z)
	check(absf(sampler.height_at(offshore, 1.7)-sampler.height_at(offshore,13.0)) > .01, "Seam pin suppressed open-sea swell")
	water.free()
	world.free()
	print("RiverMouthRegression: ", compared, " mesh/collision samples, ", bank_checks, " bank checks; minimum navigable depth ", shallowest, " m; errors=", errors)
	quit(1 if errors else 0)
