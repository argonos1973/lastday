extends "res://tools/debug/ServerWorldRegression.gd"
## Rendered host-side generation of the northern valley. This catches shader,
## mesh, streaming and client-only site errors that a dedicated world cannot see.

const North = preload("res://scripts/NorthTerrain.gd")
const NorthCoast = preload("res://scripts/NorthCoastTerrain.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const West = preload("res://scripts/WestTerrain.gd")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("NorthValleyClientRegression requires a renderer")
		quit(1)
		return
	var world: World = await generate_world(World.new(),false,true)
	if world.day_cycle != null and not _preview_output().is_empty():
		world.day_cycle.fixed_time = true
		world.day_cycle.time_of_day = 12.0
	await physics_frame
	await physics_frame
	var errors_before := failures
	var valley := world.get_node_or_null("NorthValley")
	check(valley != null,"Client installs the northern landscape")
	if valley == null:
		print("NORTH_CLIENT failures=",failures)
		quit(1)
		return
	var relief := valley.find_children("Relief_*","MeshInstance3D",false,false)
	check(relief.size() == (North.COLUMNS+1)*(North.ROWS+1),
		"Northern relief tiles cover the survey and outer rims without overlapping the coast")
	check(valley.get_node_or_null("NorthLake") is MeshInstance3D,
		"Northern lake mesh exists")
	check(valley.ground_material != null and valley.ground_material.shader != null,
		"Northern ground material compiled")
	var coast := world.get_node_or_null("NorthCoast")
	check(coast != null and coast.get_node_or_null("NorthCoastRelief") is MeshInstance3D,
		"Client installs the surveyed northern coastal mountains")
	var northern_sheets := 0
	var mainland_below_seam := []
	for water in world.get_tree().get_nodes_in_group("river_water"):
		if str(water.name).begins_with("NorthRiver"):
			northern_sheets += 1
		elif str(water.name) == "MountainRiverWater" and water.position.z <= GameConst.MOUNTAIN_NORTH:
			mainland_below_seam.append(water.position)
	check(northern_sheets > 0 and mainland_below_seam.is_empty(),
		"Northern river water is rendered once by its regional landscape, never duplicated by the mainland "+str(mainland_below_seam))
	var west_valley := world.get_node_or_null("Valdebruma")
	check(west_valley != null and west_valley.get_node_or_null("Relief_%d_-1" % [West.COLUMNS-1]) == null,
		"Valdebruma's old northern apron does not overlap the first valley")
	_check_understory(world)
	_check_meadow_cover(world)
	_check_trailhead_and_refuge_props(world)
	var refuge := world.get_node_or_null("NorthRefugeHut")
	check(refuge is Node3D,"Client draws the refuge scan")
	if refuge is Node3D:
		var refuge_box := NodeUtils.compute_node_world_aabb(refuge)
		var refuge_ground := world._get_ground_height(refuge.global_position)
		print("NORTH_PLACEMENT refuge_bottom=",refuge_box.position.y," ground=",refuge_ground)
		check(absf(refuge_box.position.y-refuge_ground) < .45,
			"Northern refuge scan rests on its surveyed ground")
	var fruit_visuals := 0
	for site: Vector4 in world.north_terrain.fruit_trees:
		var fruit_pos := Vector3(site.x,site.y,site.z)
		var fruit_node := world.get_node_or_null("FruitTree_%d" % world._tree_slot_id(fruit_pos))
		if not fruit_node is Node3D:
			continue
		var fruit_box := NodeUtils.compute_node_world_aabb(fruit_node)
		print("NORTH_PLACEMENT fruit=",fruit_pos," bottom=",fruit_box.position.y)
		check(absf(fruit_box.position.y-fruit_pos.y) < .45,
			"Northern fruit tree visual rests at its baked root")
		fruit_visuals += 1
	check(fruit_visuals == world.north_terrain.fruit_trees.size(),
		"Every northern fruit tree has a client visual (%d/%d)" % [fruit_visuals,world.north_terrain.fruit_trees.size()])
	# Stream the refuge sector and its neighbours as the local player would.
	var focus := Vector3(North.REFUGE.x,52.0,North.REFUGE.y)
	valley.follow(focus,Vector3.ZERO)
	for i in 24:
		await process_frame
	var key: Vector2i = valley._sectors.world_to_chunk_coords(focus)
	check(valley._sectors.get_sector_state(key) == WorldStreamingManager.SectorState.ACTIVE,
		"Refuge streaming sector activates")
	check(valley._groves.has(key) and not valley._groves[key].is_empty(),
		"Refuge sector has active tree batches")
	if valley._groves.has(key):
		var detailed := false
		var distant := false
		for cell: Array in valley._groves[key]:
			var mm: MultiMesh = (cell[0] as MultiMeshInstance3D).multimesh
			detailed = detailed or mm.mesh == valley._detailed[int(cell[2])]
			distant = distant or mm.mesh == valley._distant[int(cell[2])]
		check(detailed,"Near refuge trees use detailed meshes")
	if world.player == null:
		world.player = Node3D.new()
		world.add_child(world.player)
	await _tree_cycle(world,valley,key)
	_check_coastal_harvest_action(world)
	await _flight_streaming(world,valley)
	# A camera far south still needs the northern crowns when the slope is visible.
	valley.follow(Vector3(-110,8,-610),Vector3.ZERO)
	for i in 12:
		await process_frame
	var mouth: Vector2i = valley._sectors.world_to_chunk_coords(Vector3(-110,0,-700))
	check(valley._sectors.get_sector_state(mouth) != WorldStreamingManager.SectorState.UNLOADED,
		"Approach crowns preload before the player crosses the seam")
	# Draw one frame so shader compilation/resource errors occur inside the test.
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.global_position = Vector3(-486,86,-1196)
	camera.look_at(Vector3(-528,45,-1238),Vector3.UP)
	camera.make_current()
	await process_frame
	await RenderingServer.frame_post_draw
	check(failures == errors_before,"No runtime errors while rendering the northern valley")
	var out := _preview_output()
	if not out.is_empty():
		await _capture_previews(world,camera,out)
	print("NORTH_CLIENT failures=",failures)
	quit(1 if failures else 0)


func _check_meadow_cover(world: World) -> void:
	var meadow := 0
	var clearing := 0
	var junction_grass := 0
	var batches := 0
	for source in world._grass_sources.values():
		if not ("transforms" in source):
			continue
		var counted := false
		for xf: Transform3D in source.transforms:
			if xf.origin.z <= -230.0 and xf.origin.z >= GameConst.MOUNTAIN_NORTH-12.0:
				if North.route_grass_scale(xf.origin) <= 0.0:
					junction_grass += 1
			if North.contains(xf.origin):
				meadow += 1
				if Vector2(xf.origin.x,xf.origin.z).distance_to(North.REFUGE) < 24.0:
					clearing += 1
				counted = true
		if counted:
			batches += 1
	for node: MultiMeshInstance3D in world.find_children("*GrassBatch_*","MultiMeshInstance3D",true,false):
		var mm := node.multimesh
		if mm == null:
			continue
		var counted := false
		for i in mm.instance_count:
			var pos := node.to_global(mm.get_instance_transform(i).origin)
			if pos.z <= -230.0 and pos.z >= GameConst.MOUNTAIN_NORTH-12.0:
				if North.route_grass_scale(pos) <= 0.0:
					junction_grass += 1
			if North.contains(pos):
				meadow += 1
				if Vector2(pos.x,pos.z).distance_to(North.REFUGE) < 24.0:
					clearing += 1
				counted = true
		if counted:
			batches += 1
	print("NORTH_MEADOW tufts=",meadow," clearing=",clearing," junction_grass=",junction_grass," batches=",batches)
	check(meadow >= 5000 and batches >= 12,
		"Northern open ground carries real grass vegetation instead of a huge bare meadow (%d tufts)" % meadow)
	check(clearing >= 20,
		"Refuge clearing is a living meadow rather than a bare lawn (%d tufts)" % clearing)
	check(junction_grass == 0,
		"Cima junction corridor is clear of obscuring grass clumps (%d)" % junction_grass)

func _check_trailhead_and_refuge_props(world: World) -> void:
	var marker := world.get_node_or_null("NorthTrailMarker")
	check(marker is Node3D,"Northern trailhead has a visible Cima junction marker")
	if marker is Node3D:
		var labels := []
		for child in marker.get_children():
			if child is Label3D:
				labels.append(child.text)
		check("LAGO  →" in labels and "←  CIMA" in labels,
			"Northern junction marker points to the lake and back to Cima: "+str(labels))
	var coast_marker := world.get_node_or_null("NorthCoastTrailMarker")
	check(coast_marker is Node3D,"Coastal pass junction has a visible marker")
	if coast_marker is Node3D:
		var coast_labels := []
		for child in coast_marker.get_children():
			if child is Label3D:
				coast_labels.append(child.text)
		check("COSTA  →" in coast_labels and "←  LAGO" in coast_labels,
			"Coastal junction marker points to the pass and back to the lake: "+str(coast_labels))
	for i in 3:
		var stick := world.get_node_or_null("Pickup_north_refuge_stick_%d" % i)
		check(stick is Node3D,"Refuge stick pickup visual exists: %d" % i)
		if stick is Node3D:
			var box := NodeUtils.compute_node_world_aabb(stick)
			var longest := maxf(box.size.x,maxf(box.size.y,box.size.z))
			print("NORTH_PLACEMENT stick",i," size=",box.size)
			check(longest > .8 and longest < 1.7,
				"Refuge stick keeps hand-carried scale instead of becoming a huge pole (%.2f m)" % longest)

func _check_understory(world: World) -> void:
	var east := 0
	var west := 0
	var coastal := 0
	for node: MultiMeshInstance3D in world.find_children("ForestUnderstory_*","MultiMeshInstance3D",true,false):
		var mm := node.multimesh
		if mm == null:
			continue
		for i in mm.instance_count:
			var pos := node.to_global(mm.get_instance_transform(i).origin)
			if NorthCoast.contains(pos):
				coastal += 1
			elif North.contains(pos):
				if pos.x > -490.0:
					east += 1
				else:
					west += 1
	print("NORTH_UNDERSTORY east=",east," west=",west," coast=",coastal)
	check(east >= 250 and west >= 250,
		"Northern forest floor plants reach both halves of the valley (east=%d west=%d)" % [east,west])
	check(coastal >= 250,
		"Northern forest floor plants climb the vegetated coastal mountains (coast=%d)" % coastal)

func _preview_output() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			return arg.get_slice("=",1)
	return ""

func _capture(world, camera: Camera3D, dir: String, label: String, pos: Vector3, target: Vector3, wait := 5) -> void:
	camera.global_position = pos
	camera.look_at(target,Vector3.UP)
	for i in wait:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	image.save_png(dir.path_join(label+".png"))
	print("NORTH_CAPTURE ",label," ",image.get_size())

func _capture_previews(world, camera: Camera3D, out: String) -> void:
	DirAccess.make_dir_recursive_absolute(out)
	# Activate the sectors visible in each view before capturing, exactly as
	# the follow logic would during a walking or flying approach.
	for view in [
		["paso-cima-norte",Vector3(-126,4,-492),Vector3(-150,6,-710),Vector3(-150,0,-710)],
		["paso-cima-sur",Vector3(-134,5,-570),Vector3(-140,3,-420),Vector3(-134,0,-570)],
		["cruce-cima",Vector3(-126,2.1,-242.4),Vector3(-154,1.0,-252.5),Vector3(-151,0,-257)],
		["valle-inferior",Vector3(-202,16,-800),Vector3(-330,25,-990),Vector3(-260,0,-900)],
		["lago-refugio",Vector3(-482,62,-1088),Vector3(-535,42,-1210),Vector3(-520,0,-1160)],
		["refugio-suelo",Vector3(-515,52.2,-1226),Vector3(-528,50.6,-1238),Vector3(-520,0,-1230)],
		["refugio-puerta",Vector3(-520.4,51.8,-1227.4),Vector3(-526,51.0,-1238),Vector3(-520,0,-1230)],
		["aerea-valle",Vector3(-220,150,-760),Vector3(-470,42,-1190),Vector3(-350,0,-1000)],
		["vado-desague",Vector3(-125,4.5,-615),Vector3(-104,.6,-644),Vector3(-112,0,-640)],
		["union-rio",Vector3(382,20,-310),Vector3(455,2,-245),Vector3(430,0,-270)],
		["paso-costero",Vector3(330,32,-640),Vector3(455,10,-672),Vector3(430,0,-665)],
		["sotobosque-costero",Vector3(508,35.3,-760),Vector3(508,24.0,-728),Vector3(508,0,-744)],
		["costa-montana",Vector3(690,72,-900),Vector3(500,65,-1010),Vector3(540,0,-950)],
		["playa-norte",Vector3(552,5,-710),Vector3(505,8,-675),Vector3(510,0,-690)],
	]:
		world._north_landscape.follow(view[3],Vector3.ZERO)
		if world._north_coast_landscape != null:
			world._north_coast_landscape.follow(view[3],Vector3.ZERO)
		for i in 12:
			await process_frame
		await _capture(world,camera,out,view[0],view[1],view[2],4)


func _flight_streaming(world: World, valley) -> void:
	# Follow the surveyed pass at maximum helicopter speed. The current cell
	# must already be active whenever it contains trees; preload alone is too
	# late at 69 m/s.
	var start_xz := North.sample_route(0.0)
	var previous := Vector3(start_xz.x,110.0,start_xz.y)
	var dt := 1.0/30.0
	var checked := 0
	for step in range(1,501):
		var distance := minf(North.route_length(),step*dt*preload("res://scripts/RescueHelicopter.gd").MAX_SPEED)
		var xz := North.sample_route(distance)
		var pos := Vector3(xz.x,110.0,xz.y)
		var velocity := (pos-previous)/dt
		valley.follow(pos,velocity)
		valley._sectors._process(dt)
		var key: Vector2i = valley._sectors.world_to_chunk_coords(pos)
		if world.north_terrain.trees.has(key):
			checked += 1
			check(valley._sectors.get_sector_state(key) == WorldStreamingManager.SectorState.ACTIVE,
				"Northern flight stream active at %.1f m sector %s state %s" % [distance,key,valley._sectors.get_sector_state(key)])
		previous = pos
		if step % 20 == 0:
			await process_frame
	check(checked >= 20,"Northern flight streaming crossed enough populated sectors (%d)" % checked)


func _focus_positions(p: Vector3) -> Array[Vector3]:
	return [p]

func _drain_sectors(sectors: WorldStreamingManager) -> void:
	for i in 150:
		var stats := sectors.get_debug_info()
		if stats.queued_loads + stats.queued_unloads == 0:
			await process_frame
			return
		sectors._process(0.016)
	check(false,"Northern sector queues failed to drain")


func _check_coastal_harvest_action(world: World) -> void:
	var best := Vector3.INF
	var best_distance := INF
	for tree_pos: Vector3 in world.north_coast_terrain.tree_positions():
		var d := Vector2(tree_pos.x-508.0,tree_pos.z+800.0).length_squared()
		if d < best_distance:
			best_distance = d
			best = tree_pos
	check(best.is_finite(),"Coastal mountain forest has a harvestable tree near the footpath")
	if not best.is_finite():
		return
	world.player.position = best
	world._update_tree_interactions(true)
	var id := ""
	for entry: Dictionary in world._tree_grid.get(world._tree_grid_key(best),[]):
		if entry.pos == best:
			id = "fell_tree_%d" % int(entry.id)
	check(not id.is_empty() and world.world_actions_by_id.has(id),
		"Coastal mountain tree becomes harvestable beside the player")

func _tree_cycle(world: World, valley, sector_key: Vector2i) -> void:
	var stands: Dictionary = world.north_terrain.trees.get(sector_key,{})
	check(not stands.is_empty(),"Refuge sector has surveyed trees for the streaming cycle")
	if stands.is_empty():
		return
	var variant: int = stands.keys()[0]
	var p := North.tree_transform((stands[variant] as PackedVector4Array)[0],variant).origin
	var slot := world._tree_mm_slot_key(p)
	valley.follow(p,Vector3.ZERO)
	await _drain_sectors(valley._sectors)
	check(world._tree_mm_slots.has(slot),"Active northern sector renders the indexed tree")
	if not world._tree_mm_slots.has(slot):
		return
	var original: Transform3D = world._tree_mm_slots[slot][0][2]
	var id := ""
	for tree: Dictionary in world._tree_grid.get(world._tree_grid_key(p),[]):
		if tree.pos == p:
			id = "fell_tree_%d" % tree.id
	check(not id.is_empty(),"Northern streamed tree keeps its persistent harvest id")
	if id.is_empty():
		return
	var flight := Trees.new()
	world.add_child(flight)
	var tip := p + Vector3.UP * float(world._alpine_forest.heights[p])
	flight.refresh(world,tip)
	check(flight._active.has(p),"Northern crown has rotor collision before cutting")
	world.player.position = p
	world._update_forest_collision()
	world._update_tree_interactions(true)
	check(world.world_actions_by_id.has(id),"Northern tree becomes harvestable beside the player")
	var now := world._regrowth_now()
	world._world_resources_ready = true
	world._net_resource_regrowth_started(id,p,now,now+Growth.GROW_SECONDS,now)
	check(world._felled_tree_positions.has(slot),"Cutting hides the northern batch instance")
	flight.refresh(world,tip)
	check(not flight._active.has(p),"Cut northern tree releases its rotor crown")
	valley._sectors.update_player_positions(_focus_positions(Vector3(0,0,300)))
	await _drain_sectors(valley._sectors)
	check(not world._tree_mm_slots.has(slot),"Northern eviction releases the cut tree slot")
	world._tree_regrow[id].started = now-Growth.GROW_SECONDS
	Growth.show_growth(world,id,.5)
	valley._sectors.update_player_positions(_focus_positions(p))
	await _drain_sectors(valley._sectors)
	check(world._tree_mm_slots.has(slot),"Northern reload restores a slot for the sapling")
	if world._tree_mm_slots.has(slot):
		var mesh: MultiMesh = world._tree_mm_slots[slot][0][0]
		var idx: int = world._tree_mm_slots[slot][0][1]
		var ratio := mesh.get_instance_transform(idx).basis.x.length()/original.basis.x.length()
		check(absf(ratio-.5)<.01,"Reloaded northern regrowth preserves sapling scale")
	check(not world.has_node("Regrowth_"+id),"Streamed northern growth must not duplicate an individual tree")
	valley._sectors.update_player_positions(_focus_positions(Vector3(0,0,300)))
	await _drain_sectors(valley._sectors)
	world._net_world_action_respawned(id,p)
	valley._sectors.update_player_positions(_focus_positions(p))
	await _drain_sectors(valley._sectors)
	check(world._tree_mm_slots.has(slot),"Mature northern tree regrows into the streamed batch")
	if world._tree_mm_slots.has(slot):
		var mesh2: MultiMesh = world._tree_mm_slots[slot][0][0]
		var idx2: int = world._tree_mm_slots[slot][0][1]
		check(mesh2.get_instance_transform(idx2).is_equal_approx(original),
			"Mature northern tree restores its exact original transform")
	flight.refresh(world,tip)
	check(flight._active.has(p),"Mature northern crown restores rotor collision")
	flight.free()
