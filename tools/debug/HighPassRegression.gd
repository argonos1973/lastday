extends "res://tools/debug/NorthPassRegression.gd"
## Keep the old range, coastal fork and shelters connected to the same graph.
const High = Pass.High

func run() -> void:
	var render := "--render" in OS.get_cmdline_user_args()
	if render and DisplayServer.get_name() == "headless":
		push_error("The client walk needs an active renderer")
		quit(1)
		return
	var world := await generate_world(World.new(),not render,render)
	if render:
		world.survivor_bot_mgr = null
		world.day_cycle.fixed_time = true
		world.day_cycle.time_of_day = 12
		world.day_cycle._update_lighting()
		check(world.has_node("NorthCoast/NorthCoastRelief/HeadlandWoods"),"Coastal return is installed")
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--preview-output="):
				var output := arg.trim_prefix("--preview-output=")
				DirAccess.make_dir_recursive_absolute(output)
				var camera := Camera3D.new()
				camera.far = 3600
				world.add_child(camera)
				camera.make_current()
				world.player = camera
				for view in [["costa-agua",Vector3(963,3,-2178),Vector3(590,77,-2510)],
						["costa-aire",Vector3(912,154,-2240),Vector3(534,84,-2415)],
						["observatorio",High.OBSERVATORY+Vector3(42,31,-52),High.OBSERVATORY]]:
					camera.position = view[1]
					camera.look_at(view[2])
					world._north_landscape.follow(view[2],Vector3.ZERO)
					world._north_coast_landscape.follow(view[2],Vector3.ZERO)
					for i in 20:
						await process_frame
					await RenderingServer.frame_post_draw
					check(root.get_texture().get_image().save_png(output.path_join(view[0]+".png"))==OK,view[0])
				world.player = null
				camera.free()
	else:
		check_presentation(world,"upper pass")
	var trail := High.guide().paths
	for i in trail.size():
		var a: Vector2 = trail[i].front()
		var b: Vector2 = trail[i].back()
		var start := Vector3(a.x,world._get_ground_height(Vector3(a.x,0,a.y)),a.y)
		var goal := Vector3(b.x,world._get_ground_height(Vector3(b.x,0,b.y)),b.y)
		var path: Array = world.north_nav.find_path(start,goal)
		var blocked := []
		var worst := 0.0
		var point := Vector3.ZERO
		var prev := start
		for p: Vector3 in path:
			if world.is_bot_blocked_at(p,.42) or world.get_river_depth_at(p) > .02:
				blocked.append(p)
			var d := Vector2(p.x-prev.x,p.z-prev.z).length()
			var grade := absf(p.y-prev.y)/maxf(.01,d)
			if grade>worst:
				worst = grade
				point = p
			prev = p
		print("RANGE upper ",i," nodes=",path.size()," grade=",worst," at ",point," blocked=",blocked.slice(0,4))
		check(path.size()>1 and path.back()==goal and blocked.is_empty() and worst < .48,"Connected graded footpath "+str(i))
		if "--bots" not in OS.get_cmdline_user_args():
			await _hike(world,trail[i].duplicate(),"upper_%d"%i)
	var foot: Array = world.north_nav.find_path(Pass.ROAD,High.OBSERVATORY)
	check(foot.size()>500 and foot.back()==High.OBSERVATORY,"Continuous return route to the dam")
	var deer := 0
	for animal in get_nodes_in_group("wildlife"):
		if animal is WildlifeController and animal.position.z < -1408 and animal.animal_type == "deer":
			deer += 1
			check(animal.patrol_points.size()>12 and animal.patrol_points.all(world.north_wildlife.allows),"Safe high deer patrol")
	check(deer==4,"Two high groves, four deer")
	for i in High.BENCHES.size():
		var center: Vector3 = High.BENCHES[i]+High.HUT_OFFSET
		var lodge := world.get_node("ForestLodge%d"%(i+1))
		for side in ["Left","Right"]:
			var bed := lodge.get_node("Cot"+side) as BedInteractable
			check(bed.is_in_group("interactable") and world._is_player_in_house(bed.bed_position),"Dry, usable cot "+str(i)+side)
		check(world._is_player_in_house(center) and not world._is_player_in_house(High.BENCHES[i]),"Dry lodge only inside")
	for key in ["sierra_1","sierra_2","sierra_3","observatory"]:
		var pump: WorldAction = world.world_actions_by_id["north_pump_"+key]
		check(not world.is_bot_blocked_at(pump.position+Vector3.BACK*1.4,.42),"Open approach to "+key)
		for item in ["ration","bottle","matches"]:
			var supply: WorldAction = world.world_actions_by_id[key+"_"+item]
			check(world._is_player_in_house(supply.position) and not world.is_bot_blocked_at(supply.position,.42),
				"Resupply on sheltered, accessible ground: "+key+" "+item)
	if "--walk" not in OS.get_cmdline_user_args():
		var summit: Vector3 = High.RIDGE[0]
		await _check_bot_travel(world,summit,High.OBSERVATORY,"coast_observatory",43000)
		await _check_bot_travel(world,High.OBSERVATORY,Pass.SPINE[0],"observatory_lake",43000)
	print("NORTH_HIGH failures=",failures)
	quit(int(failures>0))
