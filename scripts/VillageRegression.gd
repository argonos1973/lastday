extends SceneTree

const MainScript = preload("res://scripts/Main.gd")
const Architecture = preload("res://scripts/VillageArchitecture.gd")

class TestWorld extends MainScript:
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
	func _save_world_change_silent() -> void:
		pass

var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1

func count_named(world: Node, needle: String) -> int:
	var n := 0
	for child in world.get_children():
		if child.name.contains(needle):
			n += 1
	return n

func first_named(world: Node, needle: String) -> Node:
	for child in world.get_children():
		if child.name.contains(needle):
			return child
	return null

func run() -> void:
	check_decal_batch()
	await check_house_grass()
	var world := TestWorld.new()
	root.add_child(world)
	current_scene = world
	world._world_rng.seed = GameConst.WORLD_SEED
	var grass_before := 0
	for t in world.grass_batch_transforms:
		grass_before += (t as Array).size()
	world._create_house(Vector3.ZERO, "TestHouse", "house_5", 8.0, 7.0, 3.7)
	var grass_queued := 0
	for t in world.grass_batch_transforms:
		grass_queued += (t as Array).size()
	await world._flush_grass_batches()
	# Overgrowth decals
	var ivy_count := count_named(world, "TestHouse Ivy")
	var drape_count := count_named(world, "TestHouse Drape")
	var grime_count := count_named(world, "TestHouse Grime")
	var moss_count := count_named(world, "TestHouse Moss") + count_named(world, "TestHouse RidgeMoss")
	check(ivy_count >= 4, "Climbing ivy sheets on walls")
	check(drape_count >= 2, "Hanging ivy drapes under eaves")
	check(grime_count >= 4, "Damp grime strips at wall bases")
	check(moss_count == 0, "No moss above the house base or on the roof")
	check(count_named(world, "TestHouse BaseMoss") >= 4, "Moss is a separate layer at the base")
	var ivy := first_named(world, "TestHouse Ivy") as MeshInstance3D
	if ivy != null:
		var mat := ivy.material_override as StandardMaterial3D
		check(mat != null and mat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR, "Ivy uses alpha-scissor material")
		check(mat != null and mat.albedo_texture != null and mat.albedo_texture.resource_path == world.TEX_IVY_SHEET, "Ivy uses the Blender ivy texture")
		check(mat != null and mat.cull_mode == BaseMaterial3D.CULL_DISABLED, "Ivy renders double-sided")
	var grime := first_named(world, "TestHouse Grime") as MeshInstance3D
	if grime != null:
		var gmat := grime.material_override as StandardMaterial3D
		check(gmat != null and gmat.transparency == BaseMaterial3D.TRANSPARENCY_ALPHA, "Grime blends smoothly onto plaster")
	check_overgrowth_geometry(world, Vector3.ZERO, "TestHouse", 8.0, 7.0, 3.7)
	# Dense weeds around the foundations actually got queued
	check(grass_queued - grass_before >= 120, "Wall-hugging weeds queued around the house")
	if OS.get_cmdline_user_args().has("--preview"):
		await preview(world)
	world.queue_free()
	await process_frame
	await check_house_variety()
	print("VILLAGE_ERRORS=", errors)
	quit(1 if errors > 0 else 0)

func check_overgrowth_geometry(world: Node3D, origin: Vector3, label: String, width: float, depth: float, height: float) -> void:
	var walls_vertical := true
	var doorway_clear := true
	var wall_bounded := true
	var wall_count := 0
	var moss_count := 0
	var moss_low := true
	for child in world.get_children():
		if not child is MeshInstance3D or not str(child.name).begins_with(label + " "):
			continue
		var mi := child as MeshInstance3D
		if not (" Ivy" in str(mi.name) or " Grime" in str(mi.name) or " Drape" in str(mi.name) or " BaseMoss" in str(mi.name)):
			continue
		var arrays := mi.mesh.surface_get_arrays(0)
		var normal: Vector3 = mi.basis * arrays[Mesh.ARRAY_NORMAL][0]
		if " Ivy" in str(mi.name) or " Grime" in str(mi.name) or " Drape" in str(mi.name) or " BaseMoss" in str(mi.name):
			wall_count += 1
			walls_vertical = walls_vertical and absf(normal.normalized().y) < 0.001
			for triangle: PackedVector3Array in decal_triangles(mi):
				if triangle[0].z - origin.z > depth * 0.5 and absf(normal.z) > 0.9:
					var left := minf(triangle[0].x, minf(triangle[1].x, triangle[2].x)) - origin.x
					var right := maxf(triangle[0].x, maxf(triangle[1].x, triangle[2].x)) - origin.x
					doorway_clear = doorway_clear and (right <= -0.9 or left >= 0.9)
			for vertex in arrays[Mesh.ARRAY_VERTEX]:
				var p: Vector3 = mi.transform * vertex - origin
				var along_wall := p.x if absf(normal.z) > 0.9 else p.z
				var extent := width * 0.5 if absf(normal.z) > 0.9 else depth * 0.5
				wall_bounded = wall_bounded and absf(along_wall) <= extent + 0.201
		if "Moss" in str(mi.name) or " Grime" in str(mi.name):
			moss_count += 1
			for vertex in arrays[Mesh.ARRAY_VERTEX]:
				var p: Vector3 = mi.transform * vertex - origin
				moss_low = moss_low and p.y <= minf(0.85, height * 0.24) + 0.001 and p.y >= -0.051
	check(wall_count > 0 and walls_vertical, label + ": wall vegetation is vertical, not a floating shelf")
	check(doorway_clear, label + ": vegetation leaves the full doorway clear")
	check(wall_bounded, label + ": wall vegetation stays within the facade")
	check(moss_count > 0 and moss_low, label + ": all moss and damp remain below 0.85 metres")
	check(wall_count <= 16, label + ": facade vegetation fits four materials per wall")

func decal_triangles(mi: MeshInstance3D) -> Array:
	var arrays := mi.mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
	var count := indices.size() if not indices.is_empty() else vertices.size()
	var out := []
	for t in range(0, count, 3):
		var triangle := PackedVector3Array()
		for corner in range(3):
			triangle.append(mi.transform * vertices[indices[t + corner] if not indices.is_empty() else t + corner])
		out.append(triangle)
	return out

func decal_vertex_signature(world: Node3D) -> Dictionary:
	var signature := {}
	for mi: MeshInstance3D in world.get_children():
		var arrays := mi.mesh.surface_get_arrays(0)
		var mat := mi.material_override as StandardMaterial3D
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var uvs: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX] if arrays[Mesh.ARRAY_INDEX] != null else PackedInt32Array()
		for i in range(indices.size() if not indices.is_empty() else vertices.size()):
			var index := indices[i] if not indices.is_empty() else i
			var p := mi.transform * vertices[index]
			var n := (mi.basis.inverse().transposed() * normals[index]).normalized()
			var uv := uvs[index] * Vector2(mat.uv1_scale.x, mat.uv1_scale.y) + Vector2(mat.uv1_offset.x, mat.uv1_offset.y)
			var key := "%d,%d,%d|%d,%d|%d,%d,%d" % [roundi(p.x * 10000), roundi(p.y * 10000), roundi(p.z * 10000), roundi(uv.x * 10000), roundi(uv.y * 10000), roundi(n.x * 10000), roundi(n.y * 10000), roundi(n.z * 10000)]
			signature[key] = int(signature.get(key, 0)) + 1
	return signature

func check_decal_batch() -> void:
	var world := TestWorld.new()
	root.add_child(world)
	var mat := StandardMaterial3D.new()
	mat.uv1_scale = Vector3(.4, .7, 1)
	mat.uv1_offset = Vector3(.2, .1, 0)
	var origin := Vector3(21, 2, -17)
	for side in [-1.0, 1.0]:
		for mirror in [false, true]:
			world._create_wall_decal(origin, "Batch Ivy", "x", side, 4.0, -2.0 if mirror else 2.0, .4, 1.5, 2.3, mat, mirror)
	var before := decal_vertex_signature(world)
	world._batch_house_decals(world.get_children())
	check(world.get_child_count() == 2, "Repeated decals batch separately on each wall")
	check(decal_vertex_signature(world) == before, "Batching preserves every vertex, normal, clipped UV and mirror")
	check(mat.uv1_scale == Vector3(.4, .7, 1) and mat.uv1_offset == Vector3(.2, .1, 0), "Batching does not mutate shared materials")
	for mi: MeshInstance3D in world.get_children():
		var normal: Vector3 = mi.mesh.surface_get_arrays(0)[Mesh.ARRAY_NORMAL][0]
		for triangle: PackedVector3Array in decal_triangles(mi):
			check((triangle[2] - triangle[0]).cross(triangle[1] - triangle[0]).normalized().dot(normal) > .999, "Baked mirrored triangles keep front-face winding")
	world.free()

func check_window_clearance(world: Node3D, label: String, windows: Array[AABB]) -> void:
	var clear := true
	var ivy_count := 0
	for child in world.get_children():
		if child is MeshInstance3D and str(child.name).begins_with(label + " ") and (" Ivy" in str(child.name) or " Drape" in str(child.name)):
			ivy_count += 1
			for triangle: PackedVector3Array in decal_triangles(child):
				var bounds := AABB(triangle[0], Vector3.ZERO)
				bounds = bounds.expand(triangle[1]).expand(triangle[2])
				for window in windows:
					clear = clear and not bounds.grow(0.121).intersects(window)
	check(windows.size() == 6 and ivy_count > 0 and clear, label + ": ivy redistributes around all six windows with clearance")

func check_house_grass() -> void:
	var sample := TestWorld.new()
	root.add_child(sample)
	sample._world_rng.seed = 152
	# A previously generated wall crosses both the edge weeds and wider
	# fill ring. Its top is visible to the normal drop-placement ray.
	sample._create_static_box("Prior wall", Vector3(4,0,0), Vector3(0.35,4.5,23), Color.WHITE)
	await physics_frame
	check(sample._get_exact_ground_y(4,0) > 4, "Fixture exposes the neighbouring wall to sky probes")
	sample._create_house_overgrowth(Vector3.ZERO, "TestHouse", 4, 4)
	var count := 0
	var elevated := 0
	for batch in sample.grass_batch_transforms:
		for tuft: Transform3D in batch:
			count += 1
			if absf(tuft.origin.y - sample._get_ground_height(tuft.origin) - 0.02) > 0.001:
				elevated += 1
	check(count >= 120 and elevated == 0, "Village weeds follow terrain, %d tufts on prior structures" % elevated)
	sample.free()

func intersects(faces: PackedVector3Array, start: Vector3, end: Vector3) -> bool:
	for i in range(0, faces.size(), 3):
		if Geometry3D.segment_intersects_triangle(start, end, faces[i], faces[i+1], faces[i+2]) != null:
			return true
	return false

func check_house_variety() -> void:
	var plans := MainScript._HOUSE_SHELL_LAYOUT.duplicate()
	for farm in MainScript.SouthValley.HOMES:
		plans.append([farm.label, farm.id, farm.pos.x, farm.pos.z, farm.w, farm.d, farm.h])
	var finishes := {}
	var roof_heights := {}
	var silhouettes := {}
	for i in plans.size():
		var sample := TestWorld.new()
		root.add_child(sample)
		sample._world_rng.seed = 150 + i
		var h: Array = plans[i]
		var label: String = h[0]
		sample._create_house(Vector3.ZERO, label, h[1], h[4], h[5], h[6])
		var wall := sample.get_node(label + " Shell") as MeshInstance3D
		var trim := sample.get_node(label + " Joinery") as MeshInstance3D
		var roof := sample.get_node(label + " Roof") as MeshInstance3D
		var room := sample.get_node(label + " InteriorFinish") as MeshInstance3D
		var door := sample.get_node(label + " Door") as Door
		var exterior := wall.get_active_material(0) as StandardMaterial3D
		check(exterior.albedo_texture != null and exterior.normal_enabled and exterior.normal_texture != null,
			label + ": original masonry and normal maps")
		finishes[exterior.albedo_texture] = true
		var faces := wall.mesh.get_faces()
		var joinery := trim.mesh.get_faces()
		var roof_faces := roof.mesh.get_faces()
		var half_w: float = h[4] * .5
		var half_d: float = h[5] * .5
		var height: float = h[6]
		var clear := true
		var windows: Array[AABB] = []
		for marker: Array in Architecture.plan(h[1]):
			if marker[0].begins_with("Fit_"):
				var kind: String = marker[0].trim_prefix("Fit_")
				if Architecture.FITTINGS.has(kind):
					var placed := NodeUtils.compute_node_world_aabb(sample.get_node(label + " " + kind))
					check(placed.get_center().distance_to(marker[1]) < .01 and placed.size.distance_to(marker[2]) < .01
						and absf(placed.get_center().x) + placed.size.x * .5 < half_w - .17
						and absf(placed.get_center().z) + placed.size.z * .5 < half_d - .17 and placed.position.y > .07,
						label + ": " + kind + " on the floor and within its loot exclusion")
			if not marker[0].begins_with("Window"):
				continue
			var at: Vector3 = marker[1]
			var size: Vector3 = marker[2]
			var axis := (Vector3.RIGHT if size.x < size.z else Vector3.BACK) * .4
			windows.append(AABB(at - size * .5, size))
			# Measure the imported triangles, not just the marker positions.
			clear = clear and not intersects(faces, at - axis, at + axis)
			clear = clear and intersects(joinery, at - axis, at + axis)
			var sill := Vector3(at.x, .75, at.z)
			clear = clear and intersects(faces, sill - axis, sill + axis)
		check(clear, label + ": six real window openings, panes and solid walls below")
		check_window_clearance(sample, label, windows)
		check_overgrowth_geometry(sample, Vector3.ZERO, label, h[4], h[5], h[6])
		var entry_ok := door.has_node("Porton") and door.position.is_equal_approx(Vector3(-.9, 0, half_d))
		for x in [-.72, .0, .72]:
			for y in [.4, 1.7, 2.9]:
				var p := Vector3(x, y, half_d)
				entry_ok = entry_ok and not intersects(faces, p - Vector3.BACK, p + Vector3.BACK)
				entry_ok = entry_ok and not intersects(joinery, p - Vector3.BACK, p + Vector3.BACK * 2)
		check(entry_ok, label + ": hinge, opening and door sweep clear")
		var covered := true
		for x in [-.94, -.45, .02, .45, .94]:
			for z in [-.94, .02, .94]:
				var p := Vector3(half_w * x, height - .4, half_d * z)
				covered = covered and intersects(roof_faces, p, p + Vector3.UP * 6)
		for z in [-half_d, half_d]:
			var p := Vector3(.12, height + .6, z)
			covered = covered and intersects(roof_faces, p - Vector3.BACK, p + Vector3.BACK)
		check(covered, label + ": both slopes and gables close the house")
		# A clipped gable can pass a roof ray and still leave the sky visible
		# above a window. Check each wall just below the interior ceiling.
		var lintels := true
		for side in [-1.0, 1.0]:
			for u in [-.9, -.67, -.4, -.16, .04, .23, .54, .72, .94]:
				var p := Vector3(half_w * u, height - .42, half_d * side)
				lintels = lintels and intersects(faces, p - .35 * Vector3.BACK, p + .35 * Vector3.BACK)
				p = Vector3(half_w * side, height - .42, half_d * u)
				lintels = lintels and intersects(faces, p - .35 * Vector3.RIGHT, p + .35 * Vector3.RIGHT)
		check(lintels, label + ": no gaps between reveals and ceiling")
		var top: Vector3 = sample._chimney_top_for(Vector3.ZERO)
		var chimney := false
		for v in roof_faces:
			if absf(v.y - top.y) < .015 and v.distance_to(top) < .4:
				chimney = true
				break
		check(chimney, label + ": smoke exits the imported chimney")
		check(trim.visibility_range_end == 100 and room.visibility_range_end == 65
			and joinery.size() < 20000*3 and room.mesh.get_faces().size() < 6500*3,
			label + ": bounded detail and interior batches")
		check(sample.get_node(label + " BedInteractable") is BedInteractable and sample.has_node(label + " Furniture"),
			label + ": furnished with sleep interaction")
		roof_heights[snappedf(roof.get_aabb().size.y, .01)] = true
		silhouettes[joinery.size()] = true
		if OS.get_cmdline_user_args().has("--gallery"):
			await sample._flush_grass_batches()
			await preview(sample, "build/tmp/lastday_house_%02d.png" % (i + 1))
		sample.queue_free()
		await process_frame
	check(finishes.size() >= 5, "Five or more masonry finishes")
	check(roof_heights.size() >= 6 and silhouettes.size() >= 6, "Roof and joinery silhouettes vary")

func preview(world: Node3D, path: String = "build/tmp/lastday_village_preview.png") -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			path = arg.trim_prefix("--preview-output=").path_join(path.get_file())
	root.size = Vector2i(1280, 800)
	var environment := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_COLOR
	env.background_color = Color(0.62, 0.71, 0.78)
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.65, 0.73, 0.84)
	env.ambient_light_energy = 0.48
	env.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.environment = env
	world.add_child(environment)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-42, -32, 0)
	sun.light_color = Color(1.0, 0.91, 0.76)
	sun.light_energy = 1.15
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 85
	world.add_child(sun)
	var ground := MeshInstance3D.new()
	var ground_mesh := PlaneMesh.new()
	ground_mesh.size = Vector2(60, 60)
	ground.mesh = ground_mesh
	var ground_mat := StandardMaterial3D.new()
	ground_mat.albedo_color = Color(0.24, 0.30, 0.14)
	ground_mat.roughness = 0.95
	ground.material_override = ground_mat
	world.add_child(ground)
	var camera := Camera3D.new()
	world.add_child(camera)
	var distance := 13.0
	for child in world.get_children():
		if child is MeshInstance3D and str(child.name).ends_with(" Roof"):
			distance = maxf(distance, child.get_aabb().size.x * 1.2)
	camera.position = Vector3(distance * 0.85, 4.6, distance)
	camera.look_at(Vector3(0, 2.6, 0))
	camera.fov = 62
	camera.current = true
	for i in range(12):
		await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(path) == OK, "Village preview saved: " + path)
	if OS.get_cmdline_user_args().has("--inside"):
		camera.position = Vector3(-.35, 1.74, 2.74)
		camera.look_at(Vector3(.6, 1.39, -2.8))
		camera.fov = 78
		for i in 4:
			await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(path.get_basename() + "_inside.png") == OK, "Interior captured")
		camera.fov = 62
	if OS.get_cmdline_user_args().has("--views"):
		var views := [Vector3(0, 1.8, distance * 1.35), Vector3(distance * 1.35, 2.2, 0), Vector3(0, 1.8, -distance * 1.35), Vector3(-distance * 1.35, 2.2, 0)]
		var sheet := Image.create(1600, 900, false, Image.FORMAT_RGB8)
		for i in range(views.size()):
			camera.position = views[i]
			camera.look_at(Vector3(0, 2.8, 0))
			for frame in range(4):
				await process_frame
			await RenderingServer.frame_post_draw
			var capture := root.get_texture().get_image()
			capture.convert(Image.FORMAT_RGB8)
			capture.resize(800, 450, Image.INTERPOLATE_LANCZOS)
			sheet.blit_rect(capture, Rect2i(0, 0, 800, 450), Vector2i((i % 2) * 800, (i / 2) * 450))
		check(sheet.save_png(path.get_basename() + "_views.png") == OK, "Four-sided roof/window capture saved")
	print("VILLAGE_DRAW_CALLS=", Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME))
	print("VILLAGE_PRIMITIVES=", Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
