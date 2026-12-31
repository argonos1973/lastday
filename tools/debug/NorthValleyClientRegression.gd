extends "res://tools/debug/ServerWorldRegression.gd"
## Rendered host-side generation of the northern valley. This catches shader,
## mesh, streaming and client-only site errors that a dedicated world cannot see.

const North = preload("res://scripts/NorthTerrain.gd")
const NorthCoast = preload("res://scripts/NorthCoastTerrain.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const West = preload("res://scripts/WestTerrain.gd")
const South = preload("res://scripts/SouthTerrain.gd")

class Hiker extends PlayerController:
	func _capture_mouse() -> void: pass

	func press(code: Key) -> void:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		_input(event)
		get_parent()._input(event)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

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
	check(relief.size() == (North.COLUMNS+North.RANGE_COLUMNS+1)*(North.ROWS+1),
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
	for column in range(West.COLUMNS-1-North.RANGE_COLUMNS,West.COLUMNS):
		check(west_valley != null and west_valley.get_node_or_null("Relief_%d_-1" % column) == null,
			"Valdebruma's old northern apron does not overlap column "+str(column))
	check(world.has_node("NorthMine/Tejo") and world.has_node("NorthMineApron"),"Mine shell and landing marker are visible")
	var mine := world.get_node("NorthMine")
	check(mine.find_children("*","Light3D",true,false).is_empty(),"No powered lights at La Veta")
	for model in ["PitHead","PitTrack","PitSet","PitLines","VentStation","PitWinch","PitChest","OreTub","OreChute"]:
		check(mine.has_node(model),"Mine model: "+model)
	if mine.has_node("PitTrack") and mine.has_node("OreTub") and mine.has_node("PitSet"):
		_check_mine_track(mine)
	for item: String in ["lamp","helmet","boots","pick","ration","bottle","stone"]:
		var id := "north_mine_"+item
		var node := world.get_node_or_null("Pickup_"+id)
		check(node != null,"Visible mine pickup: "+item)
		if node:
			var box := NodeUtils.compute_node_world_aabb(node)
			var p: Vector3 = world.world_actions_by_id[id].position
			check(absf(box.position.y-p.y+.05)<.02 and Vector2(box.get_center().x-p.x,box.get_center().z-p.z).length()<.04,
				"Mine pickup over its own support: "+item+" at "+str(box))
	if "--mine" in OS.get_cmdline_user_args():
		var lens := Camera3D.new()
		world.add_child(lens)
		world.player = lens
		lens.make_current()
		await _mine_previews(world,lens,_preview_output())
		await _mine_action(world,lens,_preview_output())
		print("MINE_CLIENT failures=",failures)
		quit(int(failures>0))
		return
	_check_banks(world,valley._sedges,west_valley._sedges)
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
	await _bank_interactions(world,valley,out)
	print("NORTH_CLIENT failures=",failures)
	quit(1 if failures else 0)

func _bank_interactions(world: World, valley, out: String) -> void:
	var banks := North.River.drinking_banks()
	var site := world.north_terrain.willows[0]
	var id := "fell_bush_river_%d_%d" % [roundi(site.x*10),roundi(site.z*10)]
	var willow: WorldAction = world.world_actions_by_id.get(id)
	if willow == null:
		check(false,"Northern willow missing on the observer")
		return
	var entry: Dictionary = world._bush_mm_entries[world._bush_pos_key(willow.position)]
	var batch: MultiMesh = entry.mmis[0].multimesh
	var before := batch.get_instance_transform(entry.inst)
	check(before.basis.get_scale().length() > .01 and (entry.mmis[0].global_transform*before).origin.distance_to(willow.position) < .01,
		"Willow action and rendered root coincide")
	world._net_world_action_completed(id,[],"",Vector3.ZERO)
	valley.follow(Pass.LANDING,Vector3.ZERO)
	for i in 24:
		await process_frame
	valley.follow(willow.position,Vector3.ZERO)
	for i in 24:
		await process_frame
	check(world.is_action_depleted(id) and batch.get_instance_transform(entry.inst).basis.get_scale().length() < .001,
		"A replicated cut stays hidden after leaving and returning to the northern bank")
	# Use the production body, camera boom, right hand and E handler. Only
	# input capture and automatic walking are disabled during the shot.
	var previous = world.player
	var actor := Hiker.new()
	world.player = actor
	world.add_child(actor)
	actor.set_physics_process(false)
	actor.set_process_input(false)
	actor.stats.set_process(false)
	actor.camera.make_current()
	actor.notice.connect(func(text): print("NORTH_PLAYER ",text))
	# Both sides above, across and below the survey seam at the ford.
	for i in [4,5,10,11,16,17]:
		var p := banks[i]
		var sip := p.move_toward(banks[i^1],2.25)
		p.y = world._get_ground_height(p)
		actor.position = p
		actor.rotation.y = atan2(p.x-sip.x,p.z-sip.z)
		valley.follow(p,Vector3.ZERO)
		var bottle = preload("res://scripts/Item.gd").create("Botella de plastico","misc",.1)
		actor.inventory.items = [bottle]
		actor._select_held_item(0)
		await physics_frame
		actor._update_walk_motion(.1,0)
		actor.camera.look_at(sip)
		await RenderingServer.frame_post_draw
		var action := actor._get_interaction_target() as WorldAction
		if not action or action != world._west_drink or action.position.distance_to(sip) > .2 \
				or not world._water_action_error(action,actor).is_empty():
			check(false,"No refill prompt for the rendered player at "+str(p))
			continue
		actor._interact()
		var timeout := create_timer(9.0)
		var captured := false
		while actor._interact_busy and timeout.time_left > 0:
			await process_frame
			if not out.is_empty() and not captured and timeout.time_left < 7.5:
				captured = true
				await RenderingServer.frame_post_draw
				check(root.get_texture().get_image().save_png(out.path_join("llenado-%d.png"%i)) == OK,"Save rendered refill")
		var filled: bool = actor.get_held_item() == bottle and bottle.item_name == "Botella de agua llena" and bottle.durability == 100
		print("NORTH_CLIENT_REFILL bank=",i," source=",action.action_id," full=",filled)
		check(filled and not actor._interact_busy,"Rendered third-person refill on the dry bank "+str(p))
		actor.clear_hands()
	world.player = previous
	actor.free()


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
		check(marker.get_node("Fingerpost").mesh is ArrayMesh and "LAGO  ←" in labels and "→  CIMA" in labels,
			"Imported wooden boards with reversed arrows on the way back")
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
	var range_floor := 0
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
				if pos.x < North.ORIGIN.x:
					range_floor += 1
				elif pos.x > -490.0:
					east += 1
				else:
					west += 1
	print("NORTH_UNDERSTORY east=",east," west=",west," range=",range_floor," coast=",coastal)
	check(east >= 250 and west >= 250,
		"Northern forest floor plants reach both halves of the valley (east=%d west=%d)" % [east,west])
	check(range_floor >= 250,"Forest floor continues west towards the mine and dam")
	check(coastal >= 250,
		"Northern forest floor plants climb the vegetated coastal mountains (coast=%d)" % coastal)

func _check_banks(world: World, shared: Dictionary, west: Dictionary) -> void:
	var reeds := 0
	var marsh := 0
	var flooded := 0
	var deepest := 0.0
	var creeks := 0
	var bad := []
	var bad_marsh := []
	for sector: PackedVector4Array in shared.values():
		for site in sector:
			var p := Vector3(site.x,site.y,site.z)
			var ground := world._get_ground_height(p)
			var depth := world.get_river_depth_at(p)
			# The same streamer carries dry riverbanks and shallow marsh beds.
			if South.contains(p):
				marsh += 1
				flooded += int(depth > 0.0)
				deepest = maxf(deepest,depth)
				if not South.WETLAND.has_point(Vector2(p.x,p.z)) or absf(p.y-ground) > .02 \
						or depth > .1801 or ground > South.WATER+.62 or South.Roads.distance_to_road(p) <= South.Roads.WIDTH:
					bad_marsh.append(p)
			elif depth > 0.0 or absf(p.y-ground) > .02 or North.on_trail(p,1.3) or North.route_clears_vegetation(p):
				bad.append(p)
			else:
				reeds += 1
	for sector: PackedVector4Array in west.values():
		for site in sector:
			if world.west_terrain.tributary_at(site.x,site.z).w <= 0.0:
				continue
			var p := Vector3(site.x,site.y,site.z)
			if world.get_river_depth_at(p) > 0.0 or absf(p.y-world.west_terrain.height(p.x,p.z)) > .02:
				bad.append(p)
			creeks += 1
	for site in world.north_terrain.willows + world.south_terrain.willows:
		var id := "fell_bush_river_%d_%d" % [roundi(site.x*10),roundi(site.z*10)]
		var action: WorldAction = world.world_actions_by_id.get(id)
		var southern := South.contains(Vector3(site.x,site.y,site.z))
		if not action or not world._bush_mm_entries.has(world._bush_pos_key(action.position)) \
				or world.get_river_depth_at(action.position) > 0.0 \
				or absf(action.position.y-world._get_ground_height(action.position)) > .025 \
				or (southern and South.Roads.distance_to_road(action.position) <= South.Roads.WIDTH):
			if southern:
				bad_marsh.append(id)
			else:
				bad.append(id)
	print("NORTH_BANK_COVER reeds=",reeds," tributaries=",creeks," invalid=",bad.size())
	print("MARSH_COVER reeds=",marsh," flooded=",flooded," deepest=",deepest,
		" willows=",world.south_terrain.willows.size()," invalid=",bad_marsh.size())
	check(flooded > 0 and marsh > flooded and not world.south_terrain.willows.is_empty() and bad_marsh.is_empty(),
		"Shallow marsh reeds and dry harvestable willows clear of roads "+str(bad_marsh.slice(0,4)))
	check(reeds > 0 and creeks > 0 and bad.is_empty(),"Grounded bank foliage and harvestable willows "+str(bad.slice(0,4)))

func _preview_output() -> String:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			return arg.get_slice("=",1)
	return ""

func _capture(world, camera: Camera3D, dir: String, label: String, pos: Vector3, target: Vector3, wait := 5) -> void:
	camera.global_position = pos
	camera.look_at(target,Vector3.UP)
	world.player.global_position = pos
	world._update_forest_visibility()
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
	var views := [
		["costa-agua",Vector3(963,3,-2178),Vector3(590,77,-2510)],
		["costa-aire",Vector3(912,154,-2240),Vector3(534,84,-2415)],
		["estacion",Pass.High.OBSERVATORY+Vector3(13,3,-29),Pass.High.OBSERVATORY+Vector3.UP*7],
		["sierra",Pass.High.LANDING+Vector3(66,51,95),Pass.High.OBSERVATORY],
		["refugio-sierra",Pass.High.BENCHES[1]+Vector3(-6,2,-3),Pass.High.BENCHES[1]+Vector3(0,2,13)],
		["ribera-boca",Vector3(-485,42,-1130),Vector3(-452,35,-1098)],
		["ribera-ladera",Vector3(-415,43,-1033),Vector3(-381,33,-989)],
		["ribera-alta",Vector3(-333,35,-930),Vector3(-290,24,-880)],
		["ribera-rapidos",Vector3(-241,19,-824),Vector3(-205,10,-790)],
		["ribera-valle",Vector3(-202,16,-790),Vector3(-171,5,-735)],
		["ribera-vado",Vector3(-123,4,-654),Vector3(-105,.4,-638)],
		["ribera-union",Vector3(-104,15,-616),Vector3(-114,.4,-641)],
		["ribera-llano",Vector3(-53,3,-630),Vector3(30,.38,-619)],
		["ribera-costa",Vector3(186,3,-606),Vector3(220,.3,-598)],
		["ribera-curva",Vector3(418,18,-551),Vector3(449,.3,-520)],
		["ribera-mar",Vector3(462,6,-510),Vector3(458,.2,-475)],
		["ribera-salida",Vector3(442,11,-288),Vector3(437,.3,-239)],
		["ribera-oeste",Vector3(-1081,6.4,-169),Vector3(-1068,14,-189)],
		["ribera-cascada",Vector3(-1369,6.85,53),Vector3(-1389,13,14)],
		["ribera-poza",Vector3(-2234,11.1,77),Vector3(-2263,20,27)],
	]
	var banks := North.River.drinking_banks()
	for i in [4,5,10,11,16,17]:
		var bank := banks[i]
		var across := banks[i ^ 1]-bank
		var along := Vector3(-across.z,0,across.x).normalized()
		var eye := Vector3(bank.x,world._get_ground_height(bank)+1.65,bank.z)
		views.append(["orilla-%d"%i,eye,bank+across*.72+along*5])
	if not "--riberas" in OS.get_cmdline_user_args():
		views.append_array([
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
		["collado-costa",Vector3(500,126,-1200),Vector3(520,110,-1148)],
		["paso-lago",Vector3(-595,76,-1202),Vector3(-708,71,-1196)],
		["collado-oeste",Vector3(-820,127,-1090),Vector3(-1076,93,-1100)],
		["paso-presa",Vector3(-3691,99,-590),Vector3(-3675,69,-728)],
		["presa",Vector3(-3681,54.8,18),Vector3(-3681,53,0)],
		])
	for view in views:
		var focus: Vector3 = view[3] if view.size()>3 else view[1]
		world._north_landscape.follow(focus,Vector3.ZERO)
		world._west_landscape.follow(focus,Vector3.ZERO)
		if world._north_coast_landscape != null:
			world._north_coast_landscape.follow(focus,Vector3.ZERO)
		for i in 12:
			await process_frame
		await _capture(world,camera,out,view[0],view[1],view[2],4)
	await _mine_previews(world,camera,out)

func _check_mine_track(mine: Node3D) -> void:
	var sleeper: MultiMesh = mine.get_node("PitTrack").multimesh
	var tub: Mesh = mine.get_node("OreTub").mesh
	var rail_faces := sleeper.mesh.get_faces()
	var wheel_faces := tub.get_faces()
	# Visible rails are batched, not physics bodies. Probe each wheel against
	# the actual instance under it, including the two oblique sidings.
	var rails: Array[Transform3D] = []
	for batch: MultiMeshInstance3D in mine.find_children("*","MultiMeshInstance3D",false,false):
		if batch.multimesh.mesh == sleeper.mesh:
			for i in batch.multimesh.instance_count:
				rails.append((batch.transform*batch.multimesh.get_instance_transform(i)).affine_inverse())
	var wheels := 0
	for wagon: MeshInstance3D in mine.find_children("*","MeshInstance3D",false,false):
		if wagon.mesh != tub:
			continue
		for side in [-1,1]:
			for z in [-.38,.35]:
				var tread := Vector3(.49*side,0,z)
				var flange := Vector3(.43*side,0,z)
				var supported := false
				for inverse in rails:
					var local := inverse*wagon.transform
					var p: Vector3 = local*tread
					if absf(p.z) > .5 or absf(absf(p.x)-.49) > .01 or absf(p.y) > .1:
						continue
					var contact := _mesh_height(rail_faces,p,true)
					var bottom := (local*(tread+Vector3.UP*_mesh_height(wheel_faces,tread,false))).y
					var rim := (local*(flange+Vector3.UP*_mesh_height(wheel_faces,flange,false))).y
					if absf(contact-bottom) < .003 and rim > _mesh_height(rail_faces,local*flange,true):
						supported = true
						break
				check(supported,"Wheel on rail with clear flange: %s at %s" % [tread,wagon.position])
				wheels += int(supported)
	check(wheels == Pass.SIDINGS.size()*4,"All mine carts rest on both rails")
	var timber: Mesh = mine.get_node("PitSet").mesh
	var opening := AABB(Vector3(-2.25,0,-.4),Vector3(4.5,2.7,.8))
	var faces := timber.get_faces()
	for i in range(0,faces.size(),3):
		var triangle := AABB(faces[i],Vector3.ZERO).expand(faces[i+1]).expand(faces[i+2])
		if opening.intersects(triangle):
			check(false,"Visible support in the walking clearance: "+str(triangle))
			break
	print("MINE_TRACK wheels=",wheels," rails=",rails.size())

func _mesh_height(faces: PackedVector3Array, p: Vector3, from_above: bool) -> float:
	var height := -INF if from_above else INF
	for i in range(0,faces.size(),3):
		var hit = Geometry3D.segment_intersects_triangle(p+Vector3.UP*.16,p-Vector3.UP*.02,
			faces[i],faces[i+1],faces[i+2])
		if hit != null:
			height = maxf(height,hit.y) if from_above else minf(height,hit.y)
	return height

func _mine_previews(world, camera: Camera3D, out: String) -> void:
	if out.is_empty():
		return
	DirAccess.make_dir_recursive_absolute(out)
	var views := [
		["minas",Vector3(58,39,71),Vector3(7,3,5)],
		["castillete",Vector3(26,3.6,23),Vector3(13,6,6)],
		["maquinaria",Vector3(13.6,1.8,14.4),Pass.HEADFRAME+Vector3(0,2.2,0)],
		["vagoneta",Vector3(21,.94,12.37),Pass.SIDINGS[0][1]+Vector3(0,.67,0)],
		["ruedas",Vector3(20.23,.24,10.6),Pass.SIDINGS[0][1]+Vector3(.48,.23,0)],
		["bocamina",Vector3(21.4,2.2,14.6),Vector3(24,2,0)],
		["equipo",Vector3(26.9,2,7.9),Vector3(28.3,1.02,6.27)],
		["galeria",Vector3(24.65,1.85,-4),Vector3(24,1.7,-14)],
		["rampa",Vector3(23.05,-1.37,-28),Vector3(24,-5.05,-45)],
		["nivel-1",Vector3(24.8,-18.3,-105),Vector3(24,-17.9,-117)],
		["crucero",Pass.LEVELS[0]+Vector3(-1.6,2.1,5.9),Pass.LEVELS[0]+Vector3(0,1.74,0)],
		["herramientas",Pass.BENCHES[1]+Vector3(-1.4,2,2.2),Pass.BENCHES[1]+Vector3(0,1,0)],
		["taller",Pass.FACES[0]+Vector3(-4,1.81,.4),Pass.FACES[0]+Vector3(2,1.8,-.84)],
		["nivel-2",Pass.LEVELS[1]+Vector3(6.7,2.13,-1.2),Pass.LEVELS[1]+Vector3(0,1.9,1.11)],
		["carga",Pass.LEVELS[1]+Vector3(2.15,1.86,-2.2),Pass.LEVELS[1]+Vector3(-2.65,2.3,3.71)],
		["nivel-3",Pass.LEVELS[2]+Vector3(.4,1.81,5.83),Pass.LEVELS[2]+Vector3(-.63,1.82,0)],
		["torno",Pass.FACES[2]+Vector3(-1.1,1.86,2.5),Pass.FACES[2]+Vector3(1.2,1.54,-3)],
		["frente",Pass.FACES[3]+Vector3(2.12,2.43,4.91),Pass.FACES[3]+Vector3(0,2,-1.6)],
		["regreso",Pass.LEVELS[1]+Vector3(3.4,1.9,-.45),Pass.LEVELS[1]+Vector3(15,2.5,0)],
		["salida",Vector3(24,1.75,-9),Vector3(24,1.9,2)],
	]
	for night in [false,true]:
		world.day_cycle.time_of_day = 23 if night else 12
		world.day_cycle._update_lighting()
		for view in views:
			if night and not view[0] in ["bocamina","rampa","frente","castillete","nivel-2"]:
				continue
			var focus: Vector3 = Pass.MINE+view[1]
			world._north_landscape.follow(focus,Vector3.ZERO)
			await _drain_sectors(world._north_landscape._sectors)
			await _capture(world,camera,out,view[0]+("-noche" if night else ""),focus,Pass.MINE+view[2],6)
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()

func _mine_brightness(out: String, label: String) -> float:
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	if not out.is_empty():
		image.save_png(out.path_join(label+".png"))
	image.resize(128,72,Image.INTERPOLATE_BILINEAR)
	var total := 0.0
	for y in image.get_height():
		for x in image.get_width():
			total += image.get_pixel(x,y).get_luminance()
	var mean := total/(image.get_width()*image.get_height())
	print("MINE_LIGHT ",label," mean=",mean)
	return mean

func _mine_lighting(world: World, actor: Hiker, out: String) -> void:
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()
	actor.camera.make_current()
	actor.inventory.items = [world._item_from_pickup(world.world_actions_by_id.north_mine_lamp)]
	actor.equip_clothing(GameConst.HEADLAMP_ITEM_NAME)
	# Follow the actual camera boom. Leave the HUD out of the pixel samples.
	var yard := Pass.MOUTH+Vector3.BACK*6
	var daylight := 0.0
	for view in [["patio",yard],["umbral",Pass.MOUTH+Vector3(0,-1,-17)],
			["nivel1",Pass.MINE+Pass.LEVELS[0]],["nivel3",Pass.MINE+Pass.LEVELS[2]],["regreso",yard]]:
		actor.global_position = view[1]
		world._north_landscape.follow(view[1],Vector3.ZERO)
		await _drain_sectors(world._north_landscape._sectors)
		await physics_frame
		actor._update_walk_motion(.1,0)
		var light := await _mine_brightness(out,"luz-"+view[0])
		match view[0]:
			"patio":
				daylight = light
				check(daylight>.08,"Natural light reaches the mine yard")
			"umbral": check(light>.005 and light<daylight,"Daylight fades on the entrance ramp")
			"regreso": check(absf(light-daylight)<.02,"Daylight returns on leaving the mine")
			_: check(light<.005,"No daylight at "+view[0])
	actor.global_position = Pass.MINE+Pass.LEVELS[1]+Vector3(0,0,-.8)
	actor.rotation.y = PI*.5
	await physics_frame
	actor._update_walk_motion(.1,0)
	actor._update_head_worn_items()
	for period in ["dia","noche"]:
		world.day_cycle.time_of_day = 12 if period=="dia" else 23
		world.day_cycle._update_lighting()
		var dark := await _mine_brightness(out,"sin-frontal-"+period)
		actor.press(KEY_L)
		var lit := await _mine_brightness(out,"frontal-"+period)
		check(dark<.005 and lit>dark+.015 and actor.flashlight.visible,"L lights the second level: "+period)
		actor.press(KEY_L)
	actor.unequip_clothing(GameConst.HEADLAMP_ITEM_NAME)
	actor.inventory.items = [Item.create("Antorcha","tool_torch",.3),Item.create("Cerillas","tool_matches",.05)]
	actor._select_held_item(0)
	actor.press(KEY_L)
	check(await _mine_brightness(out,"antorcha")>.02 and actor.torch_light.visible,"Torch lights the gallery")
	actor.press(KEY_L)
	world.day_cycle.time_of_day = 12
	world.day_cycle.lightning_intensity = 1
	world.day_cycle.weather_fog_density = .02
	world.day_cycle._update_lighting()
	check(await _mine_brightness(out,"tormenta")<.005,"No lightning or sky fog under rock after extinguishing the torch")
	world.day_cycle.lightning_intensity = 0
	world.day_cycle.weather_fog_density = 0
	world.day_cycle._update_lighting()

func _mine_action(world: World, lens: Camera3D, out: String) -> void:
	for i in Pass.FACES.size():
		var vein: WorldAction = world.world_actions_by_id.get("north_mine_vein_%d"%(i+1))
		check(vein != null and vein._mesh_instance != null and vein._mesh_instance.is_visible_in_tree(),
			"Visible working face %d"%(i+1))
		if vein and not out.is_empty():
			await _capture(world,lens,out,"veta-%d"%(i+1),vein.to_global(Vector3(0,1.86,5.6)),
				vein.to_global(Vector3(0,1.5,0)))
	var face: WorldAction = world.world_actions_by_id.north_mine_vein_1
	var frame := face.global_transform
	var actor := Hiker.new()
	world.player = actor
	world.add_child(actor)
	actor.set_physics_process(false)
	actor.set_process_input(false)
	actor.stats.set_process(false)
	await _mine_lighting(world,actor,out)
	actor.global_transform = frame.translated_local(Vector3(0,-.02,1.56))
	actor.inventory.items = [world._item_from_pickup(world.world_actions_by_id.north_mine_pick)]
	actor._select_held_item(0)
	actor.equip_clothing(GameConst.HEADLAMP_ITEM_NAME)
	actor.press(KEY_L)
	world._create_audio()
	world._create_hud()
	actor.camera.make_current()
	await physics_frame
	actor._update_walk_motion(.1,0)
	actor.camera.look_at(frame*Vector3(0,1.1,0))
	actor._update_interaction_prompt()
	check(actor._get_interaction_target()==face and world.hud.prompt_label.text.contains("[F]"),
		"Reach the vein with the gameplay camera")
	actor.press(KEY_F)
	await process_frame
	check(actor._get_current_anim()==PlayerController.MINING_CLIP and world.audio_system.action_player.playing
		and world.audio_system.action_player.stream.resource_path==AudioSystem.PICKAXE_STRIKES,
		"The miner swings to the dedicated strike recording")
	var started := Time.get_ticks_msec()
	var captured := false
	world.hud.hide()
	lens.global_position = frame*Vector3(2.45,1.8,2.58)
	lens.look_at(frame*Vector3(0,1.5,.85))
	lens.make_current()
	while actor._interact_busy and Time.get_ticks_msec()-started<9000:
		await process_frame
		actor._update_walk_motion(root.get_process_delta_time(),0)
		if not out.is_empty() and not captured and actor.third_person_animation_player.current_animation_position >= .55:
			captured = true
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png(out.path_join("picando.png"))
	var pile: WorldAction = world.world_actions_by_id.get("north_mine_pile_1")
	check(pile != null and face.depleted and not face._mesh_instance.is_visible_in_tree(),
		"The slab disappears, leaving a single actionable pile")
	if not pile:
		return
	actor.camera.make_current()
	world.hud.show()
	for count in [4,2]:
		if count == 2:
			actor.press(KEY_K)
			await process_frame
			await RenderingServer.frame_post_draw
			var make: Button
			for button: Button in world.hud.craft_panel_items.find_children("*","Button",true,false):
				if button.get_meta("recipe",{}).get("output",{}).get("name")=="Piedra afilada":
					make = button
			var ready := make != null and make.is_visible_in_tree() and not make.disabled
			check(ready,"K offers a sharp stone with four stones on the ground")
			if not ready:
				return
			if not out.is_empty():
				root.get_texture().get_image().save_png(out.path_join("fabricar.png"))
			make.pressed.emit()
			await process_frame
			check(not world.hud.craft_panel_visible and actor._local_action_pending,"Start work from the recipe card")
			var wait := create_timer(4)
			while actor.is_performing_interruptible_action() and wait.time_left>0:
				await process_frame
				actor._update_walk_motion(root.get_process_delta_time(),0)
			check(world._dropped_items.filter(func(d): return d.name=="Piedra afilada").size()==1,
				"Make one sharp stone beside the vein")
		await physics_frame
		actor.camera.look_at(pile.position)
		actor._update_interaction_prompt()
		await RenderingServer.frame_post_draw
		var rocks := []
		NodeUtils.collect_mesh_instances(world.get_node("Pickup_"+pile.action_id),rocks)
		var visible := rocks.filter(func(rock): return rock.is_visible_in_tree()).size()
		var text: String = world.hud.prompt_label.text
		print("MINE_HUD stones=",visible," text=",text)
		check(visible==count and text.contains("x%d"%count) and text.contains("[C]"),
			"The visible pile and HUD agree before and after crafting")
		if not out.is_empty():
			root.get_texture().get_image().save_png(out.path_join("piedras-%d.png"%count))
	actor.press(KEY_C)
	var deadline := create_timer(4)
	while actor._interact_busy and deadline.time_left>0:
		await process_frame
	check(actor.inventory.get_item_count("Piedra")==2 and world.is_action_depleted("north_mine_pile_1"),
		"Collect only the remaining stones with C")


func _flight_streaming(world: World, valley) -> void:
	# Follow the surveyed pass at maximum helicopter speed. The current cell
	# must already be active whenever it contains trees; preload alone is too
	# late at 69 m/s.
	var line := North.APPROACH + North.TRAIL.slice(1) + Pass.spine().slice(1)
	var previous := Vector3(line[0].x,150.0,line[0].y)
	var dt := 1.0/30.0
	var checked := {}
	var step := 0
	for target: Vector2 in line.slice(1):
		var end := Vector3(target.x,previous.y,target.y)
		while previous != end:
			var pos := previous.move_toward(end,dt*preload("res://scripts/RescueHelicopter.gd").MAX_SPEED)
			valley.follow(pos,(pos-previous)/dt)
			valley._sectors._process(dt)
			var key: Vector2i = valley._sectors.world_to_chunk_coords(pos)
			if world.north_terrain.trees.has(key):
				checked[key] = true
				if valley._sectors.get_sector_state(key) != WorldStreamingManager.SectorState.ACTIVE:
					check(false,"Unloaded northern flight sector %s at %s" % [key,pos])
					return
			previous = pos
			step += 1
			if step % 20 == 0:
				await process_frame
	print("NORTH_FLIGHT_SECTORS count=",checked.size()," steps=",step)
	check(checked.size() >= North.RANGE_COLUMNS and checked.has(North.sector_key(Pass.MINE.x,Pass.MINE.z)),
		"Northern flight streaming reaches the western pass via the mine")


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
