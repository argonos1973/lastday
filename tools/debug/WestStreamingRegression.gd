extends "res://tools/debug/WestValleyPreview.gd"
## Use a renderer: the dummy MultiMesh backend returns identity transforms.
const Growth = preload("res://scripts/TreeRegrowth.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Streaming = WorldStreamingManager.SectorState
var failures := 0
var sectors: WorldStreamingManager

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func _drain() -> void:
	for i in 150:
		var stats := sectors.get_debug_info()
		if stats.queued_loads + stats.queued_unloads == 0:
			await process_frame
			return
		sectors._process(0.016)
	check(false, "Sector queues failed to drain")

func run() -> void:
	await _fast_world()
	sectors = world.world_streaming_mgr
	await _river_join()
	await _apron_flight()
	_mushroom_cycle()
	await _dam()
	var key := sectors.world_to_chunk_coords(West.MILL)
	var next := key + Vector2i.LEFT * (sectors.preload_radius+1)
	var stands: Dictionary = world.west_terrain.trees[key]
	var root_pos := West.tree_transform(stands[Trees.FOREST][0],Trees.FOREST).origin
	var slot: Vector2i = world._tree_mm_slot_key(root_pos)
	var air := sectors.chunk_coords_to_world_center(key) + Vector3.UP * 130
	var ground: StaticBody3D = world.get_node("WestValleyFloor")
	var speed := Vector3.LEFT * preload("res://scripts/RescueHelicopter.gd").MAX_SPEED
	world.player.position = air
	world._update_forest_collision()
	check(world._forest_collision_active_cells.is_empty(), "A high flight must not stream walking colliders below it")
	world._west_landscape.follow(air, speed)
	await _drain()
	check(sectors.get_sector_state(next) == Streaming.PRELOADED, "Load the leading edge before crossing")
	# Cross a real sector boundary at the player's maximum flight speed.
	# Neither the camera nor the collision survey should wait for a visual batch.
	for i in range(1, 241):
		var p := air + speed * (i / 30.0)
		var cell := sectors.world_to_chunk_coords(p)
		check(sectors.get_sector_state(cell) == Streaming.ACTIVE, "Missing forest at flight position " + str(p))
		world._west_landscape.follow(p, speed)
		sectors._process(1.0 / 30.0)
		if i % 20 == 0:
			await process_frame
	world._west_landscape.follow(air, -speed)
	await _drain()
	check(world._tree_mm_slots.has(slot), "Active sectors must actually render the indexed trees")
	check(not world.find_children("MillTrim*", "MeshInstance3D", true, false).is_empty(), "Load the sawmill fittings")
	if world._tree_mm_slots.has(slot):
		await _mixed_lod(stands,root_pos)
		await _tree_cycle(root_pos, slot)
		var pine := West.tree_transform(stands[Trees.PINE][0],Trees.PINE).origin
		await _tree_cycle(pine, world._tree_mm_slot_key(pine))
	sectors.update_player_positions([air, West.LANDING])
	await _drain()
	check(sectors.get_sector_state(key) == Streaming.ACTIVE and sectors.get_sector_state(
		sectors.world_to_chunk_coords(West.LANDING)) == Streaming.ACTIVE, "Disjoint centres must coexist")
	# Queue an eviction, reverse course before it runs, then leave entirely.
	sectors.update_player_positions([West.LANDING])
	sectors.update_player_positions([air])
	await _drain()
	check(world._tree_mm_slots.has(slot), "Stale unload removed an occupied sector")
	sectors.update_player_positions([])
	await _drain()
	check(world._tree_mm_slots.is_empty() and sectors.get_debug_info().total_registered == 0,
		"Released batches must not retain GPU slots")
	check(is_instance_valid(ground) and world.has_node("WestStructures/Dam"), "Eviction removed the physical map")
	check(world.find_children("MillTrim*", "MeshInstance3D", true, false).is_empty(), "Fittings leaked out of the pool")
	await _rowing_approach(key, next)
	await _apron_detail()
	world.free()
	await process_frame
	print("WEST_STREAM_ERRORS=", failures)
	quit(int(failures != 0))

func _dam() -> void:
	sectors.update_player_positions([West.DAM])
	await _drain()
	var trim: Array = world.find_children("DamTrim*", "MeshInstance3D", true, false)
	check(trim.size() == 1 and trim[0].global_position.is_equal_approx(West.DAM), "Dam fittings lost their crest origin")
	var spill := world.get_node("Valdebruma/Dam/Spillway") as MeshInstance3D
	var chamber: Sites.Lock = world.west_lock
	var state := chamber.save_state()
	# Leave while the chamber is filling. Only the close fittings may unload.
	chamber.restore_state({"phase":chamber.STROKE*.5,"high":true})
	sectors.update_player_positions([])
	await _drain()
	check(world.find_children("DamTrim*", "MeshInstance3D", true, false).is_empty(), "Dam fittings survived eviction")
	check(is_instance_valid(spill) and spill.is_visible_in_tree() and spill.global_position.is_equal_approx(West.DAM),
		"Spillway missing from the distant dam")
	for phase in [chamber.STROKE*.5, chamber.STROKE, 0.0]:
		chamber.restore_state({"phase":phase})
		check(is_equal_approx(chamber.surface.global_position.y, chamber.level), "Chamber surface left its waterline")
		for gate: StaticBody3D in [chamber.lower, chamber.upper]:
			var panel := gate.get_node_or_null("Sluice") as MeshInstance3D
			check(panel != null and panel.is_visible_in_tree() and panel.global_transform.is_equal_approx(gate.global_transform)
				and absf(panel.get_aabb().end.y) < .01, "Visible lock gate must follow the moving collision: " + str(gate.name))
	chamber.restore_state(state)

func _apron_detail() -> void:
	var state: int = world._world_rng.state
	var roots: Array = world._alpine_forest.scatter_pass(world,false)
	var tree := {}
	for p: Vector3 in roots:
		var entry: Dictionary = world._tree_entries_by_id.get(world._tree_slot_id(p),{})
		if entry.get("variant_idx") == Trees.FOREST and p.z > 500 and p.x < -530:
			tree = entry
			break
	check(not tree.is_empty(), "No mature mainland tree beyond the old southern planting limit")
	if tree.is_empty():
		return
	# The apron is permanent, unlike the sector batches. Both the original
	# trunk and its separate leaves must survive the second planting pass.
	var id := "fell_tree_%d" % tree.id
	var key: Vector2i = world._tree_mm_slot_key(tree.pos)
	var slots: Array = world._tree_mm_slots.get(key,[])
	check(slots.size() == 2, "Missing trunk or branch batch on the apron")
	var now: float = world._regrowth_now()
	world._net_resource_regrowth_started(id,tree.pos,now,now+Growth.GROW_SECONDS,now)
	Growth.show_growth(world,id,.5)
	for slot: Array in slots:
		check(slot[0].get_instance_transform(slot[1]).is_equal_approx(tree.mm_transform.scaled_local(Vector3.ONE*.5)),
			"Half-grown tree lost its root or one of its meshes")
	world._net_world_action_respawned(id,tree.pos)
	for slot: Array in slots:
		check(slot[0].get_instance_transform(slot[1]).is_equal_approx(tree.mm_transform)
			and not world._felled_tree_positions.has(key), "Apron tree did not regrow at full size")
	preload("res://scripts/ForestFloorCover.gd").extend_apron(world.west_terrain,roots)
	await world._build_forest_understory_multimeshes(roots,true)
	for label in ["ForestUnderstory_", "ForestDeadwood_", "ForestMossRocksMM_"]:
		var counts := [0,0]
		for node: MultiMeshInstance3D in world.find_children(label+"*", "MultiMeshInstance3D", true, false):
			for i in node.multimesh.instance_count:
				var pos := node.to_global(node.multimesh.get_instance_transform(i).origin)
				if pos.x < -world.MAP_EXTENT and pos.z > 500:
					counts[int(pos.x > GameConst.WEST_SEAM)] += 1
		check(counts.min() > 0, "Missing ground detail across the join: %s %s" % [label,counts])
	check(world._world_rng.state == state, "The extra planting pass moved the gameplay RNG")

func _apron_flight() -> void:
	var edge := Vector3(GameConst.WEST_SEAM,145,390)
	var key := sectors.world_to_chunk_coords(edge + Vector3.LEFT)
	var stand: PackedVector4Array = world.west_terrain.trees[key][Trees.FOREST]
	var slot: Vector2i = world._tree_mm_slot_key(West.tree_transform(stand[0],Trees.FOREST).origin)
	var speed := preload("res://scripts/RescueHelicopter.gd").MAX_SPEED
	var landscape = world._west_landscape
	# The old 500 m cut-off unloaded the whole slope in this stationary view.
	landscape.follow(edge + Vector3.RIGHT*780,Vector3.ZERO)
	await _drain()
	check(sectors.get_sector_state(key) == Streaming.PRELOADED and world._tree_mm_slots.has(slot),
		"Missing distant western crowns above the mainland")
	for direction: Vector3 in [Vector3.LEFT,Vector3.RIGHT]:
		var start := 780.0 if direction == Vector3.LEFT else -256.0
		var missed := 0
		for i in ceili(1036*30/speed):
			var p := edge + Vector3.RIGHT*start + direction*speed*(i/30.0)
			if i % 11 == 0:
				landscape.follow(p,direction*speed)
			sectors._process(1.0/30)
			if not world._tree_mm_slots.has(slot) or (absf(p.x-edge.x) < 100 and sectors.get_sector_state(key) != Streaming.ACTIVE):
				missed += 1
		check(missed == 0, "Lost the first western grove in flight: %s, %d frames" % [direction,missed])

func _mushroom_cycle() -> void:
	var p: Vector3 = world.west_terrain.mushrooms[West.forage_cell(West.MILL)][0]
	var id := West.mushroom_id(p)
	var visual := NodePath("Pickup_" + id)
	world.player.position = p
	world._update_west_mushrooms()
	check(world.has_node(visual) and world.world_actions_by_id.has(id), "Load the local mushroom patch")
	var bounds := NodeUtils.compute_node_world_aabb(world.get_node(visual))
	check((bounds.get_center() * Vector3(1,0,1)).distance_to(p * Vector3(1,0,1)) < .01
		and absf(bounds.position.y-p.y) < .01, "Mushroom mesh must sit over its interaction point")
	var now := Time.get_unix_time_from_system()
	world._net_resource_regrowth_started(id, p, now, now+86400, now)
	world.player.position = West.LANDING
	world._update_west_mushrooms()
	world.player.position = p
	world._update_west_mushrooms()
	check(not world.has_node(visual) and not world.world_actions_by_id.has(id) and world._mushroom_regrow[id].until == now+86400,
		"Returning to a consumed patch must not reset its deadline")
	world.player.position.y += 100
	world._update_west_mushrooms()
	world._net_world_action_respawned(id,p)
	check(not world.has_node(visual) and world._west_mushroom_cells.is_empty() and not world.is_action_depleted(id),
		"Offscreen regrowth clears depletion without streaming ground items into the cockpit")
	world.player.position = p
	world._update_west_mushrooms()
	world._net_world_action_respawned(id,p)
	check(world.has_node(visual) and world.world_actions_by_id.has(id)
		and WorldAction.get_nearby_interactables(p).count(world.world_actions_by_id[id]) == 1,
		"Only one ripe mushroom should be interactable after landing")

func _rowing_approach(key: Vector2i, next: Vector2i) -> void:
	# The seated character has no velocity of its own. A networked boat
	# moves by interpolating transforms, without receiving a throttle speed.
	var rider := Fixtures.TestPlayer.new()
	world.add_child(rider)
	world.player = rider
	var skiff: Sites.Skiff = world.east_boats.west_mill
	rider.rowing_boat = skiff
	var x := sectors.chunk_coords_to_world_center(key).x - West.TILE * .5 + 8
	var channel: Vector4 = world.west_terrain.section_at(x)
	skiff.position = Vector3(x, channel.y - skiff.FLOAT_OFFSET, channel.z)
	skiff._sample_water_velocity(.1)
	skiff.position.x -= .3
	skiff._sample_water_velocity(.1)
	# The render tick can run before the next passenger sync.
	rider.position = West.PASS
	world._update_render_sectors()
	await _drain()
	var rear := sectors.world_to_chunk_coords(skiff.position) + Vector2i.RIGHT
	check(sectors.get_sector_state(next) == Streaming.PRELOADED, "Preload upriver before the rower crosses the sector edge")
	check(sectors.get_sector_state(rear) == Streaming.ACTIVE, "Keep the near bank behind the stern")
	rider.position = skiff.position
	for i in 90:
		skiff.position.x -= .3
		skiff._sample_water_velocity(.1)
		rider.position = skiff.position
		if i % 4 == 0:
			world._update_render_sectors()
		sectors._process(.1)
		check(sectors.get_sector_state(sectors.world_to_chunk_coords(skiff.position)) == Streaming.ACTIVE,
			"Keep the current river sector active throughout the crossing")
		if i == 32:
			check(sectors.get_sector_state(rear) == Streaming.ACTIVE, "A turn at the edge must not rebuild the bank")
	await _drain()
	check(sectors.get_sector_state(rear) == Streaming.PRELOADED, "Release bank detail after clearing the hysteresis margin")

func _river_join() -> void:
	var mouth := West.Course.PASS_MOUTH
	var eye := Vector3(mouth.x, West.Course.PASS_LEVEL, mouth.y)
	world._west_landscape.follow(eye,Vector3.ZERO)
	await _drain()
	var join := {}
	var matched := 0
	# Compare the meshes as uploaded, including depth and both flow axes.
	for water: RiverWater in get_nodes_in_group("river_water"):
		if water.mesh == null or not (water.global_transform * water.mesh.get_aabb()).grow(.01).has_point(eye):
			continue
		var arrays := water.mesh.surface_get_arrays(0)
		var verts: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		for i in verts.size():
			var p := water.to_global(verts[i])
			if absf(p.x - mouth.x) > .001:
				continue
			var z := roundi(p.z * 1000)
			var flow: Color = arrays[Mesh.ARRAY_COLOR][i]
			var uv: Vector2 = arrays[Mesh.ARRAY_TEX_UV][i]
			var lateral: Vector2 = arrays[Mesh.ARRAY_TEX_UV2][i]
			if join.has(z):
				var other: Dictionary = join[z]
				matched += 1
				check(p.distance_to(other.pos) < .001 and uv.distance_to(other.uv) < .001
					and lateral.distance_to(other.lateral) < .001 and flow.is_equal_approx(other.flow),
					"Water discontinuity at %s: %s %s %s vs %s" % [p,uv,lateral,flow,other])
			join[z] = {"pos":p,"uv":uv,"lateral":lateral,"flow":flow}
	check(matched == 7 and join.size() == matched, "Every vertex of the channel edge must meet the western survey")
	var gap := 0.0
	for i in range(-60,61):
		var p := eye + Vector3.BACK * i * .2
		var west: float = world.west_terrain.height(p.x,p.z)
		var east := preload("res://scripts/RiverTerrain.gd").surface_height(world._river_ground_tiles,Vector2(p.x,p.z),world.MAP_EXTENT)
		gap = maxf(gap,absf(east-west))
	check(gap < .01, "Ground discontinuity of %.3f m at the apron" % gap)
	var rim_gap := 0.0
	for i in range(1, 4 * West.STEP):
		for side in [-1, 1]:
			var p := eye + Vector3(i * .5, 0, side * (West.Course.PASS_RADIUS + West.Course.BANK + .1))
			var y := preload("res://scripts/RiverTerrain.gd").surface_height(world._river_ground_tiles, Vector2(p.x,p.z), world.MAP_EXTENT)
			if y > .1:
				rim_gap = maxf(rim_gap, absf(world._get_ground_height(p) - y))
	check(rim_gap < .001, "Walking support matches the surveyed bank beyond the channel: %.4f" % rim_gap)
	var banks := [0,0]
	var bad := 0
	for batch: MultiMeshInstance3D in world.find_children("BankVariant0_*","MultiMeshInstance3D",true,false):
		for i in batch.multimesh.instance_count:
			var p := batch.to_global(batch.multimesh.get_instance_transform(i).origin)
			if absf(p.x-mouth.x) > 32:
				continue
			banks[int(p.x > mouth.x)] += 1
			# East of the seam the rendered bank tapers below the walking surface.
			var ground: float = world._cover_surface_y(p) if p.x > mouth.x else world._get_ground_height(p)
			if absf(p.y - ground) > .02 or world.get_river_depth_at(p) > .02:
				bad += 1
	print("WEST join vertices=",matched," bed_gap=",gap," bank_roots=",banks," misplaced=",bad)
	check(banks.min() > 0 and bad == 0, "Dry, grounded plants on both sides of the survey edge")

func _mixed_lod(stands: Dictionary, focus: Vector3) -> void:
	var far := focus + Vector3.LEFT*West.TILE*3 + Vector3.UP*120
	world._west_landscape.follow(far,Vector3.ZERO)
	await _drain()
	var distant := {}
	for variant: int in stands:
		var xf := West.tree_transform(stands[variant][0],variant)
		var slot: Array = world._tree_mm_slots[world._tree_mm_slot_key(xf.origin)][0]
		var batch: MultiMesh = slot[0]
		distant[variant] = batch.mesh
		check(batch.get_instance_transform(slot[1]).is_equal_approx(xf), "Preloaded tree lost its original transform")
	check(distant.size() == 5 and distant.values().count(distant[Trees.FOREST]) == 1,
		"Missing original forest crown in flight")
	if world.GraphicsSettings.cloud_mode():
		check(distant[Trees.FOREST] == world._forest_tree_meshes[Trees.FOREST].multimesh_mesh,
			"Opposite sides of the pass must show the same crown in flight")
	world._west_landscape.follow(focus,Vector3.ZERO)
	await _drain()
	for variant: int in stands:
		var xf := West.tree_transform(stands[variant][0],variant)
		world._west_landscape.follow(xf.origin,Vector3.ZERO)
		var slots: Array = world._tree_mm_slots[world._tree_mm_slot_key(xf.origin)]
		var mesh: MultiMesh = slots[0][0]
		var drawn := mesh.get_instance_transform(slots[0][1])
		var height := (drawn * mesh.mesh.get_aabb()).end.y - drawn.origin.y
		check(slots.size() == 1 and drawn.is_equal_approx(xf) and absf(height-world._alpine_forest.heights[xf.origin]) < .025,
			"Incorrect root, axis or collision height in the near forest")
		if variant == Trees.FOREST:
			check(mesh.mesh != distant[variant] and mesh.mesh.get_surface_count() == 2
				and mesh.mesh.surface_get_material(1) == world._forest_tree_meshes[variant].branch_mesh.surface_get_material(0),
				"Close tree needs both the original bark and leaves")
		elif variant == Trees.BIRCH:
			check(mesh.mesh == world._forest_tree_meshes[variant].mesh, "Do not graft branches onto the bare birch")

func _tree_cycle(p: Vector3, key: Vector2i) -> void:
	var id := ""
	var original: Transform3D = world._tree_mm_slots[key][0][2]
	for tree: Dictionary in world._tree_grid[world._tree_grid_key(p)]:
		if tree.pos == p:
			id = "fell_tree_%d" % tree.id
	check(not id.is_empty(), "Missing tree action")
	var flight := Trees.new()
	world.add_child(flight)
	var tip := p + Vector3.UP * float(world._alpine_forest.heights[p])
	flight.refresh(world,tip)
	check(flight._active.has(p), "Missing flight collision at the crown")
	world.player.position = p + Vector3.UP * 100
	world._update_tree_interactions(true)
	check(world._active_tree_entries.is_empty(), "Flying overhead must not spawn logging actions on the ground")
	world.player.position = p
	world._update_forest_collision()
	var cell := Vector2i(p.x / world._forest_collision_grid_size, p.z / world._forest_collision_grid_size)
	var body: StaticBody3D = world._forest_collision_active_cells.get(cell)
	check(is_instance_valid(body) and body.get_child_count() > 0, "Load the landing cell before distant trunks")
	world._update_tree_interactions(true)
	check(world.world_actions_by_id.has(id), "Harvesting must work after landing")
	world.player.position.y += 100
	world._update_tree_interactions()
	check(not world.world_actions_by_id.has(id), "A vertical takeoff must return the tree to its batch")
	await process_frame
	var now: float = world._regrowth_now()
	world._world_resources_ready = true
	world._net_resource_regrowth_started(id, p, now, now+Growth.GROW_SECONDS, now)
	check(world._felled_tree_positions.has(key), "Harvest did not clear the trunk")
	flight.refresh(world,tip)
	check(not flight._active.has(p), "Cut tree still blocks the rotor")
	sectors.update_player_positions([West.LANDING])
	await _drain()
	check(not world._tree_mm_slots.has(key), "Eviction should release the cut tree's slot")
	world._tree_regrow[id].started = now - Growth.GROW_SECONDS
	Growth.show_growth(world,id,.5)
	sectors.update_player_positions([p])
	await _drain()
	var slots: Array = world._tree_mm_slots[key]
	var mesh: MultiMesh = slots[0][0]
	check(slots.size() == 1 and absf(mesh.get_instance_transform(slots[0][1]).basis.x.length()/original.basis.x.length()-.5) < .005,
		"Reload must preserve the sapling, not respawn a mature tree")
	check(not world.has_node("Regrowth_"+id), "Offscreen growth created a duplicate tree")
	sectors.update_player_positions([West.LANDING])
	await _drain()
	world._net_world_action_respawned(id,p)
	sectors.update_player_positions([p])
	await _drain()
	slots = world._tree_mm_slots[key]
	mesh = slots[0][0]
	check(not world._felled_tree_positions.has(key) and not world.has_node("Tree_"+id.trim_prefix("fell_tree_"))
		and mesh.get_instance_transform(slots[0][1]).is_equal_approx(original),
		"Unloaded regrowth must restore the trunk and exactly one full-size tree")
	flight.refresh(world,tip)
	check(flight._active.has(p), "Mature tree did not recover its crown collision")
	flight.free()
