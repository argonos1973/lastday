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
		["fundicion",Roads.TOWN+Vector3(-36,2.2,1.5),Sites.MILL+Vector3(0,5,0)],
		["vega",Roads.FIELD+Vector3(-532,154,344),Roads.FIELD+Vector3(78,0,92)],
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
	print("SOUTH_CLIENT failures=",failures)
	quit(int(failures>0))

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
