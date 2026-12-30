extends SceneTree
const WorldTest = preload("res://tools/debug/NaturalGroundCoverRegression.gd")
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var world := WorldTest.TestWorld.new()
	root.add_child(world)
	world.river_segments_data = world._default_river_segments()
	world._road_segments = world._generate_road_segments()
	world._world_rng.seed = 173
	var state := world._world_rng.state
	# The first grass pass runs before the rotated outpost exists. Later
	# streaming must keep the same canvas and approach clear after a revisit.
	var tent := Node3D.new()
	tent.position = Vector3(190, 0, 170)
	tent.position.y = world._get_ground_height(tent.position)
	tent.rotation_degrees.y = 120
	world.add_child(tent)
	world._ensure_grass_batches()
	for point in [Vector3(3,0,-6), Vector3(0,0,9), Vector3(6,0,9)]:
		world.grass_batch_transforms[0].append(tent.transform.translated_local(point))
		world.grass_batch_colors[0].append(Color.GREEN)
	preload("res://scripts/MilitaryCamp.gd").outpost(world, "remote", tent, tent.position.y)
	world._clear_lake_granite_grass()
	var cover := preload("res://scripts/NearGroundCover.gd").new()
	world.add_child(cover)
	cover.setup(world)
	world._near_ground_cover = cover
	var errors := 0
	var kept: Array = world.grass_batch_transforms[0]
	if kept.size() != 1 or not kept[0].origin.is_equal_approx(tent.to_global(Vector3(6,0,9))):
		push_error("The rotated tent must clear queued grass but keep its verge")
		errors += 1
	var max_usec := 0
	for step in range(500):
		var started := Time.get_ticks_usec()
		cover.update_focus(Vector3(190,3,170),1.0)
		max_usec = maxi(max_usec,Time.get_ticks_usec()-started)
		if cover.chunks.size() > 49: errors += 1
		if cover.pending.is_empty(): break
	var original: Dictionary = {}
	var plants := 0
	var occupied := Vector3.INF
	for key in cover.chunks:
		original[key] = cover.chunks[key].multimesh.buffer
		plants += cover.chunks[key].multimesh.instance_count
		if DisplayServer.get_name() != "headless":
			var node = cover.chunks[key]
			for i in range(node.multimesh.instance_count):
				var pos: Vector3 = node.position + node.multimesh.get_instance_transform(i).origin
				if not occupied.is_finite():
					occupied = pos
				if not world._can_place_ground_vegetation(pos, .8, true) or world._road_verge_growth(pos)<=0: errors += 1
				var p := tent.to_local(pos)
				if (absf(p.x) < 4.36 and p.z > -6.45 and p.z < 4.0) or (absf(p.x) < 1.5 and p.z >= 4.0 and p.z < 11.0):
					push_error("Streamed grass on the canvas or the path at " + str(p))
					errors += 1
	# Sow over a real blade, not a patch which might already be bare.
	var crop := ""
	if occupied.is_finite():
		crop = world._plant_crop(occupied)
		errors += await check_bed(cover, occupied)
	for step in range(500):
		cover.update_focus(Vector3(-160,0,230),1.0)
		await process_frame
		if cover.chunks.size() > 49 or cover.get_child_count() > 49: errors += 1
		if cover.pending.is_empty(): break
	for step in range(500):
		cover.update_focus(Vector3(190,3,170),1.0)
		await process_frame
		if cover.pending.is_empty(): break
	if not crop.is_empty():
		errors += await check_bed(cover, occupied)
		world._remove_crop(crop)
		for step in range(500):
			cover.update_focus(Vector3(190,3,170),1.0)
			if cover.pending.is_empty(): break
			await process_frame
	for key in original:
		if not cover.chunks.has(key) or original[key] != cover.chunks[key].multimesh.buffer: errors += 1
	for step in range(500):
		cover.update_focus(Vector3(190,3,170),.6)
		await process_frame
		if cover.pending.is_empty(): break
	var low_plants := 0
	for node in cover.chunks.values(): low_plants += node.multimesh.instance_count
	if plants == 0 or low_plants >= plants or world._world_rng.state != state: errors += 1
	# Leave while the previous neighbourhood is still waiting to be reused.
	var previous := cover.chunks.values()
	cover.update_focus(Vector3(-160,0,230),.6)
	world.queue_free()
	await process_frame
	for node in previous:
		if is_instance_valid(node):
			push_error("A pooled grass batch outlived its world")
			errors += 1
			break
	print("NEAR_GROUND_COVER errors=",errors," normal=",plants," low=",low_plants," chunks=",previous.size()," max_build_usec=",max_usec)
	quit(0 if errors==0 else 1)

func check_bed(cover, center: Vector3) -> int:
	for step in range(500):
		cover.update_focus(Vector3(190,3,170),1.0)
		if cover.pending.is_empty(): break
		await process_frame
	var outside := 0
	for node in cover.chunks.values():
		for i in node.multimesh.instance_count:
			var offset: Vector3 = node.position + node.multimesh.get_instance_transform(i).origin - center
			if maxf(absf(offset.x), absf(offset.z)) <= .95:
				push_error("Grass through the bed at " + str(offset))
				return 1
			outside += 1
	print("PLOT_CLEAR surrounding blades=", outside)
	return int(outside == 0 or not cover.pending.is_empty())
