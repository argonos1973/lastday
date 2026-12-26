extends "res://tools/debug/NorthValleyClientRegression.gd"
## Inspect both old approaches and the streaming handoff to the southern
## survey with a real renderer. No network listener or saved game.
const Roads = South.Roads
const Sites = preload("res://scripts/SouthSites.gd")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("SouthPlainsClientRegression requires a renderer")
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
	var camera := Camera3D.new()
	camera.far = 3600
	world.add_child(camera)
	camera.make_current()
	world.player = camera
	for part in ["VegaTerminal/Terminal","VegaControl/TowerCab","FerreraBlock0/WorksFlats",
			"FerreraBlock1/Dispensary","FerreraBlock2/Exchange","VegaTerminal/ConcourseSeats",
			"Hangar1/AircraftBay","Kilns0/Kilns","Roadhouse_junquera/TimberLodge",
			"SouthernPlains/Runway09","SouthernPlains/Runway27","SouthernPlains/MarshWater","FerreraPad","VegaPad"]:
		check(world.has_node(part),"Missing artwork "+part)
	var valley := world.get_node("Valdebruma")
	var far_north := world.get_node("NorthValley/Relief_-1_%d" % (North.ROWS-1))
	var far_south := world.get_node("SouthernPlains/Relief_-1_0")
	_check_join(far_north,valley.get_node("Relief_-1_0"),GameConst.MOUNTAIN_NORTH)
	_check_join(valley.get_node("Relief_-1_%d" % (West.ROWS-1)),far_south,GameConst.MOUNTAIN_SOUTH)
	var lines := Roads.guide().paths
	for i in lines.size():
		var mesh: ArrayMesh = world.get_node("SouthernPlains/SouthernRoad%d"%i).mesh
		var vertices: PackedVector3Array = mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
		var gap := 0.0
		for v: Vector3 in vertices:
			gap = maxf(gap,absf(v.y-world._cover_surface_y(v,world._get_ground_height(v))))
		check(gap < .07 and vertices.size() > 10,"Missing or floating road %d: gap %.3f"%[i,gap])
	var marsh := Roads.CAUSEWAY[-1] as Vector3
	var views := [
		["embalse",Roads.RESERVOIR+Vector3(-37,44,-55),Roads.RESERVOIR+Vector3(0,0,54)],
		["puerto",Roads.SADDLE+Vector3(145,72,214),Roads.SADDLE],
		["contrapuerto",West.LANDING+Vector3(182,125,-175),Roads.SADDLE+Vector3.LEFT*875],
		["granjas",Vector3(394,39,854),Vector3(467,3,965)],
		["ferrera",Roads.TOWN+Vector3(230,149,-178),Roads.TOWN],
		["plaza",Roads.TOWN+Vector3(45,4,3),Roads.TOWN+Vector3(77,7,-34)],
		["economato",Roads.TOWN+Vector3(38.5,4.5,-54),Roads.TOWN+Vector3(38,7.7,-65)],
		["escaparate",Roads.TOWN+Vector3(26,2,-60),Roads.TOWN+Vector3(35,2,-66)],
		["fundicion",Roads.TOWN+Vector3(-36,2.2,1.5),Sites.MILL+Vector3(0,5,0)],
		["vega",Roads.FIELD+Vector3(-532,154,344),Roads.FIELD+Vector3(78,0,92)],
		["hangares",Roads.FIELD+Vector3(-109,3.5,-10),Roads.FIELD+Vector3(-137,4,-52)],
		["terminal",Sites.TERMINAL+Vector3(-36,3,-46),Sites.TERMINAL+Vector3(0,4,0)],
		["salidas",Sites.TERMINAL+Vector3(4,1.72,-7),Sites.TERMINAL+Vector3(-13,2,4)],
		["pista",Roads.RUNWAY+Vector3(-620,7,0),Roads.RUNWAY],
		["llanos",Roads.PRAIRIE+Vector3(-65,43,-41),Roads.PRAIRIE],
		["junquera",Sites.hut(3)+Vector3(-12,2.2,-16),Sites.hut(3)+Vector3(0,2,0)],
		["marisma",marsh+Vector3(145,152,-145),marsh+Vector3(0,0,295)],
		["carrizal",Roads.bank(1)+Vector3(-8,1.9,1),Roads.bank(1)+Vector3(28,1,4)],
		["esteros",Roads.bank(3)+Vector3(13,7,17),Roads.bank(3)+Vector3(-24,0,-12)],
		["salinas",Roads.POINT+Vector3(215,84,-60),Roads.POINT],
	]
	for spec in views:
		camera.position = spec[1]
		camera.look_at(spec[2])
		world._north_landscape.follow(camera.position,Vector3.ZERO)
		world._west_landscape.follow(camera.position,Vector3.ZERO)
		world._update_forest_visibility()
		await _drain_sectors(world._north_landscape._sectors)
		if camera.position.y-world._get_ground_height(camera.position) < 12:
			for i in 45:
				world._update_near_ground_cover()
		if not out.is_empty():
			await _capture(world,camera,out,spec[0],spec[1],spec[2],12)
	var key := world.world_streaming_mgr.world_to_chunk_coords(Roads.MARSH)
	var sector: Dictionary = world.south_terrain.trees[key]
	var species: int = sector.keys().front()
	var tree := South.Grid.tree_transform(sector[species][0],species).origin
	for focus: Vector3 in [tree,Vector3.ZERO,tree]:
		camera.position = focus
		world._north_landscape.follow(focus,Vector3.ZERO)
		await _drain_sectors(world._north_landscape._sectors)
		check(world._tree_mm_slots.has(world._tree_mm_slot_key(tree)) == (focus == tree),
			"Southern tree renders, unloads and returns at "+str(focus))
	var actor := Hiker.new()
	world.add_child(actor)
	world.player = actor
	actor.set_process(false)
	actor.set_physics_process(false)
	actor.set_process_input(false)
	actor.stats.set_process(false)
	actor.third_person_model.show()
	await _check_orchards(world,actor)
	await _lodge(world,actor,camera,out)
	world.player = camera
	actor.free()
	print("SOUTH_CLIENT failures=",failures)
	quit(int(failures>0))

func _check_orchards(world: World, actor: Hiker) -> void:
	var count := 0
	var intrusions := 0
	var max_gap := 0.0
	var apache: World.Helicopter = world.helicopters.apache_1
	# Refresh on a physics tick as in flight, so the next tick follows a solver step.
	await physics_frame
	for tree: Node3D in world.find_children("FruitTree_*","Node3D",false,false):
		var stop := Roads.stop_near(tree.position.x,tree.position.z)
		if not stop.is_finite():
			continue
		var hut := Sites.hut(Roads.STOPS.find(stop))
		var room := AABB(hut-Vector3(5.2,0,4.2),Vector3(10.4,3.4,8.4))
		var action: WorldAction = world.world_actions_by_id.get("pick_fruit_%d"%world._tree_slot_id(tree.position))
		actor.position = tree.global_position+Vector3.BACK*1.6
		actor.camera.position = Vector3.UP*1.6
		actor.camera.look_at(tree.global_position+Vector3.UP*1.6)
		# A rotated crown's bounding box includes empty space near the corners.
		var tip := tree.global_position
		for part: MeshInstance3D in tree.find_children("*","MeshInstance3D",true,false):
			var xf := part.global_transform
			for surface in part.mesh.get_surface_count():
				for vertex: Vector3 in part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
					var point := xf*vertex
					tip.y = maxf(tip.y,point.y)
					if room.has_point(point):
						intrusions += 1
		# Include the solid pick_fruit action in the same query as the streamed crown.
		var ray := PhysicsRayQueryParameters3D.create(tip+Vector3.UP,tip-Vector3.UP*.15,apache.FLIGHT_MASK)
		for focus: Vector3 in [tip,Vector3.ZERO,tip]:
			apache._trees.refresh(world,focus)
			await physics_frame
			check(action != null and actor._get_aimed_interaction_target()==action and world._can_reach_forage(actor,action),
				"Cannot reach fruit at %s with aircraft at %s"%[tree.position,focus])
			var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
			if focus == Vector3.ZERO:
				check(hit.is_empty(),"Unexpected solid above unloaded crown at %s: %s"%[tip,hit.get("collider")])
			elif hit.get("collider") == apache._trees:
				max_gap = maxf(max_gap,absf(hit.position.y-tip.y))
			else:
				check(false,"Expected streamed crown at %s, got %s"%[tip,hit.get("collider")])
		count += 1
	apache._trees.clear()
	print("SOUTH_ORCHARDS trees=",count," intrusions=",intrusions," max_tip_gap=",max_gap)
	check(count==15 and intrusions==0,"Roadside fruit is outside the lodges")
	check(max_gap<.05,"Orchard flight collisions follow the visible crowns within 5 cm")

func _lodge(world: World, actor: Hiker, camera: Camera3D, out: String) -> void:
	var skel := actor._find_skeleton(actor.third_person_model)
	var head := skel.find_bone(actor._resolve_mixamo_bone_name(skel,"mixamorig_Head"))
	var anim := actor.third_person_animation_player
	var lodge := world.get_node("Roadhouse_junquera")
	for side in ["Left","Right"]:
		var bed: BedInteractable = lodge.get_node("Cot"+side)
		var sign_x := signf(bed.position.x)
		actor.position = lodge.position+Vector3(sign_x*1.9,.02,1.52)
		actor.camera.make_current()
		actor.camera.position = Vector3.UP*1.6
		actor.camera.look_at(bed.global_position)
		actor.stats.sleep = 11
		actor._interact()
		if not actor.is_sleeping_on_bed:
			check(false,"Bed not reachable: "+side)
			continue
		anim.advance(.55)
		var fits := true
		for sample in 12:
			anim.seek(anim.current_animation_length*sample/12.0,true)
			actor._physics_process_impl(.1)
			for i in skel.get_bone_count():
				var p := skel.to_global(skel.get_bone_global_pose(i).origin)-bed.global_position
				fits = fits and absf(p.x)<.8 and absf(p.z)<1.67
				if i==head:
					fits = fits and absf(p.z-sign_x*1.076)<.25 and p.y>.07 and p.y<.36
		check(head>=0 and fits and world._is_player_in_house(actor.camera.global_position),
			"Sleep inside the mattress with head on pillow and camera in the aisle: "+side)
		if not out.is_empty():
			camera.make_current()
			camera.fov = 44
			camera.position = bed.global_position+Vector3(-sign_x*3.8,1.78,-1.12)
			camera.look_at(bed.global_position)
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(out.path_join("cama_"+side+".png"))==OK,"Save bed preview")
		var state: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_player_data(actor)))
		actor.stop_sleep()
		if side=="Left":
			var old := bed.global_position
			state.pos = [old.x,old.y,old.z]
			state.rot = 0
		SaveGameHooks.apply_saved_player_data(actor,state)
		check(actor.is_sleeping_on_bed and actor.position.distance_to(bed.bed_position)<.01
			and is_equal_approx(actor.rotation.y,bed.sleep_yaw),"Restore fixed bed: "+side)
		actor.stop_sleep()

func _check_join(first: MeshInstance3D, second: MeshInstance3D, z: float) -> void:
	var rows := []
	for tile: MeshInstance3D in [first,second]:
		var points := PackedFloat32Array()
		for vertex: Vector3 in tile.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var p := tile.to_global(vertex)
			if absf(p.z-z)<.001:
				points.append(p.x)
		rows.append(points)
	print("HORIZON z=",z," vertices=",rows[0].size(),"/",rows[1].size())
	check(rows[0].size()>1 and rows[0]==rows[1],"No open or mismatched rim edges at z="+str(z))
