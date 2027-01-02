extends "res://tools/debug/NorthValleyClientRegression.gd"
## A solid physics shell can hide a window in the artwork. Check both, then
## use the client's actual camera trace from a standing position on the floor.

var _hulls := {}

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("RefugeMapRegression needs the rendered camp instance transforms")
		quit(1)
		return
	var out := _preview_output()
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
	var world := await generate_world(World.new(),false,true)
	world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()
	var actor := Hiker.new()
	world.player = actor
	world.add_child(actor)
	actor.set_physics_process(false)
	actor.stats.set_process(false)
	actor.camera.make_current()
	actor.third_person_model.hide()
	var map := world.refuge_map
	var boards := get_nodes_in_group("refuge_maps")
	print("REFUGE_MAP checking ",boards.size()," boards")
	check(boards.size()>=71,"Missing wall maps")
	check(map.paper_uv(Vector2(-5760,-2432))*map.PAGE == Vector2(96,120),"Northwest sheet corner")
	check(map.paper_uv(Vector2(6240,5568))*map.PAGE == Vector2(3096,2120),"Southeast sheet corner")
	check(map.paper_uv(Vector2(240,1972))*map.PAGE == Vector2(1596,1221),"Las Tejeras position on print")
	var seen := {}
	var lodges := 0
	var reachable := 0
	var supported := 0
	var space := world.get_world_3d().direct_space_state
	for board: Area3D in boards:
		var house := str(board.get_parent().name)
		if house.begins_with("ForestLodge") or house.begins_with("Roadhouse_") or house.begins_with("IslandLodge_") or house=="FlightCrew":
			lodges += 1
		var point := board.global_position
		var label := "%s_%d_%d"%[house if board.get_parent()!=world else "Map",roundi(point.x),roundi(point.z)]
		if _supported(board,space,label):
			supported += 1
		var eye := board.to_global(Vector3(0,0,1.85))
		var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			eye,eye+Vector3.DOWN*2.1,5,[actor.get_rid()]))
		if floor_hit.is_empty() or floor_hit.normal.y<.8 or eye.y-floor_hit.position.y<1.25:
			check(false,"No standing room at "+label)
			continue
		actor.global_position = floor_hit.position+Vector3.UP*.02
		check(not actor.test_move(actor.global_transform,Vector3.ZERO,null,.001,true),"Blocked reader at "+label)
		actor.camera.global_position = actor.global_position+Vector3.UP*1.6
		actor.camera.look_at(point)
		var target = actor._get_aimed_interaction_target()
		if target != board:
			check(false,"Map obscured: %s at %s by %s"%[house,point,str(target)])
			continue
		_press(KEY_F)
		check(map.visible and map._anchor==board,"Map opens with F at "+label)
		if map.visible and map._anchor==board:
			reachable += 1
		_press(KEY_F)
		check(not map.visible,"F closes without reopening at "+label)
		seen[house] = true
		if not out.is_empty() and not "--conditions" in OS.get_cmdline_user_args():
			await _photo(out,label)
			print("REFUGE_VIEW ",label)
	check(lodges==18 and seen.has("Lighthouse") and seen.has("NorthHouseCollision"),"Mainland and island refuges")
	check(seen.has("TejerasOlmo") and seen.has("TejerasBotica") and seen.has("Roadhouse_encinar"),"Windowed refuges")
	var sample := world.get_node("Roadhouse_junquera/WallMap") as Area3D
	actor.global_position = sample.to_global(Vector3(0,-1.6,2.4))
	actor.camera.global_position = actor.global_position+Vector3.UP*1.64
	actor.camera.look_at(sample.global_position)
	var remote := Node3D.new()
	world.add_child(remote)
	sample.interact(remote)
	check(not map.visible,"Remote cannot take over local map")
	_press(KEY_F)
	check(map.visible,"Reopen the chart for reading")
	var before: Vector2 = map._ink.get_shader_parameter("here")
	if not out.is_empty():
		await _photo(out,"sheet")
	actor.position.x += 1.0
	await process_frame
	await process_frame
	var after: Vector2 = map._ink.get_shader_parameter("here")
	check(absf((after.x-before.x)*3840-.25)<.001 and after.y==before.y,"Only local motion changes marker")
	var zoom := InputEventMouseButton.new()
	zoom.button_index = MOUSE_BUTTON_WHEEL_UP
	zoom.pressed = true
	for i in 3:
		root.push_input(zoom)
	check(map._zoom>3.0,"Zoom detail")
	if not out.is_empty():
		await _photo(out,"detail")
	actor.position.x += 12
	await process_frame
	await process_frame
	check(not map.visible,"Cannot take the wall chart away")
	world._spawn_player_shelter_with_id("map_probe",Vector3(8,0,16),.74)
	var shelter: Node3D = world.world_actions_by_id.map_probe
	var lean_to := world.get_node("PlayerShelter_map_probe") as Node3D
	var chart := lean_to.get_node("WallMap") as Area3D
	await physics_frame
	_supported(chart,space,"Personal shelter",false)
	_hulls.clear()
	actor.global_position = lean_to.to_global(Vector3(0,.02,.63))
	actor.camera.global_position = actor.global_position+Vector3.UP*1.57
	actor.camera.look_at(chart.global_position)
	_press(KEY_F)
	check(map.visible and map._anchor==chart,"Read from inside the woven shelter")
	_press(KEY_ESCAPE)
	check(not map.visible,"Esc puts the chart away")
	if not out.is_empty():
		await _photo(out,"shelter")
	map.read(actor,shelter)
	check(map.visible and map._anchor==shelter,"Personal shelter shortcut")
	world._remove_local_shelter("map_probe")
	for i in 3:
		await process_frame
	check(not map.visible and get_nodes_in_group("refuge_maps").size()==boards.size(),"Dismantling removes the map")
	for lot in ["Botica","Olmo"]:
		var board := world.get_node("Tejeras"+lot+"/WallMap") as Area3D
		actor.position = board.to_global(Vector3(0,-1.6,2.4))
		board.interact(actor)
		world.war_damage.wear("tejeras_"+lot.to_lower(),500.)
		await process_frame
		check(not map.visible and get_nodes_in_group("refuge_maps").size()==boards.size()-1,"No wall map left in "+lot)
		actor.position = Vector3(8,0,16)
		world.war_damage.recover(world.war_damage._now()+86401.)
		await physics_frame
		check(board.is_inside_tree() and get_nodes_in_group("refuge_maps").size()==boards.size(),"Rehang one map in "+lot)
	await _conditions(world,actor,out)
	print("REFUGE_SUPPORT ",supported,"/",boards.size())
	print("REFUGE_MAP reachable=",reachable,"/",boards.size()," lodges=",lodges," failures=",failures)
	quit(int(failures>0))

func _conditions(world: World, actor: Hiker, out: String) -> void:
	var damage := world.war_damage
	var map := world.refuge_map
	damage.wear("city_06",336.)
	damage.recover(damage._now()+43201.)
	damage.wear("city_04",336.)
	damage.wear("city_05_breach",168.)
	var board := world.get_node("SouthernCity/city_01/WallMap") as Area3D
	actor.position = board.to_global(Vector3(0,-1.6,2.4))
	board.interact(actor)
	check(map.visible,"Read a city chart during reconstruction")
	await process_frame
	damage.shatter("city_03_door",0,damage.glazing.city_03_door.global_position)
	var states := {}
	for entry in damage.map_lots():
		states[entry[0]] = entry[3]
	check(states.size()==107 and states.city_01==0 and states.city_03==1 and states.city_05==2 and
		states.city_04==3 and states.city_06==4,"All five conditions on the same survey")
	var monitor := preload("res://tools/debug/BotHouseTraversalRegression.gd").Manager.new()
	world.add_child(monitor)
	monitor.set_process(false)
	monitor.world = world
	var data := monitor.get_full_web_status()
	check(data.buildings==damage.map_lots(),"Web and wall maps agree")
	monitor.free()
	if not out.is_empty():
		var snapshot := FileAccess.open(out.path_join("status.json"),FileAccess.WRITE)
		snapshot.store_string(JSON.stringify(data))
		await _photo(out,"estados")
	var zoom := InputEventMouseButton.new()
	zoom.button_index = MOUSE_BUTTON_WHEEL_UP
	zoom.pressed = true
	for i in 7:
		root.push_input(zoom)
	check(map._zoom>10.,"Separate adjoining city properties")
	if not out.is_empty():
		await _photo(out,"ciudad")
	_press(KEY_F)

func _press(code: Key) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = true
	var saved := Input.mouse_mode
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	root.push_input(key)
	Input.mouse_mode = saved

func _supported(board: Area3D, space: PhysicsDirectSpaceState3D, label: String, solid := true) -> bool:
	var parts := board.find_children("*","MeshInstance3D",false,false)
	var first := parts.front() as MeshInstance3D
	var rim := first.transform*first.get_aabb()
	for part: MeshInstance3D in parts.slice(1):
		rim = rim.merge(part.transform*part.get_aabb())
	# Project the whole frame through the wall, including recessed panes.
	var box := BoxShape3D.new()
	box.size = Vector3(rim.size.x,rim.size.y,.65)
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = box
	probe.transform = board.global_transform.translated_local(Vector3(rim.get_center().x,rim.get_center().y,-.26))
	probe.collision_mask = WindowGlass.LAYER
	if not space.intersect_shape(probe,1).is_empty():
		check(false,"Frame covers glazing: "+label)
		return false
	var samples := PackedVector3Array()
	for v in [-.49,0,.49]:
		for u in [-.49,0,.49]:
			var offset := rim.get_center()+Vector3(rim.size.x*u,rim.size.y*v,0)
			var p := board.to_global(Vector3(offset.x,offset.y,.07))
			# The portable windbreak has a woven backing but no solid wall.
			if solid:
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p,p-board.global_basis.z*.39,5))
				if hit.is_empty() or hit.collider is Door:
					check(false,"Unsupported frame at %s: %s"%[label,p])
					return false
			samples.append(p)
	var bounds := board.global_transform*rim.grow(.25)
	var gap := INF
	for id in RenderingServer.instances_cull_aabb(bounds,board.get_world_3d().scenario):
		var node := instance_from_id(id)
		if not node is VisualInstance3D or not node.is_visible_in_tree():
			continue
		if node is MeshInstance3D and node.mesh is ArrayMesh and not board.is_ancestor_of(node):
			gap = minf(gap,_back_gap(node.mesh,node.global_transform,board,samples,rim.position.z))
		elif node is MultiMeshInstance3D and str(node.name).begins_with("CampBadge_"):
			var batch: MultiMesh = node.multimesh
			for i in batch.instance_count:
				var pose: Transform3D = node.global_transform*batch.get_instance_transform(i)
				gap = minf(gap,_back_gap(batch.mesh,pose,board,samples,rim.position.z))
	var fitted := gap>=-.015 and gap<=.03
	check(fitted,"Frame to model gap %s: %.3f m"%[label,gap])
	return fitted

func _back_gap(mesh: Mesh, pose: Transform3D, board: Area3D, samples: PackedVector3Array, back: float) -> float:
	# Do not build triangle trees for the entire landscape under a house.
	var bounds := pose*mesh.get_aabb()
	if bounds.get_longest_axis_size()>50 or bounds.size.y<.35 or not bounds.grow(.25).has_point(board.global_position):
		return INF
	if not _hulls.has(mesh):
		_hulls[mesh] = mesh.generate_triangle_mesh()
	var hull: TriangleMesh = _hulls[mesh]
	var inverse := pose.affine_inverse()
	var nearest := INF
	for p in samples:
		# Allow the hollows in a log wall, but at least one ridge must touch the frame.
		var hit := hull.intersect_segment(inverse*p,inverse*(p-board.global_basis.z*.32))
		if hit.is_empty():
			return INF
		nearest = minf(nearest,back-board.to_local(pose*hit.position).z)
	return nearest

func _photo(out: String, label: String) -> void:
	for i in 3:
		await process_frame
	RenderingServer.force_draw(false)
	check(root.get_texture().get_image().save_png(out.path_join(label+".png"))==OK,"Save "+label)
