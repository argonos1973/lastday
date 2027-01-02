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
	world.day_cycle.skip_to_morning()
	var camera := Camera3D.new()
	camera.far = 3600
	world.add_child(camera)
	camera.make_current()
	world.player = camera
	await _tejeras(world,camera,out)
	for part in ["VegaTerminal/Terminal","VegaControl/ControlHouse","VegaControl/Switchback",
			"VegaTerminal/VegaGates","Cessna1/Cessna172/Airframe","FerreraBlock0/WorksFlats",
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
		var verge := INF
		for v: Vector3 in vertices:
			gap = maxf(gap,absf(v.y-world._cover_surface_y(v,world._get_ground_height(v))))
			if i >= lines.size()-Roads.TRACKS.size():
				verge = minf(verge,Roads.pavement_gap(Vector2(v.x,v.z)))
		check(verge >= -.20,"Gravel laid across the pavement on branch %d: %.2f m"%[i,-verge])
		check(gap < .07 and vertices.size() > 10,"Missing or floating road %d: gap %.3f"%[i,gap])
	var marsh := Roads.CAUSEWAY[-1] as Vector3
	var views := [
		["desvio",Roads.TURN+Vector3(-6,19,14),Roads.TURN],
		["curva",Vector3(-4220,143,3150),Vector3(-4325,31,3016)],
		["enlace",Roads.TOWN+Vector3(-190,79,137),Roads.TOWN+Vector3(-101,0,74)],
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
		["aerodromo",Roads.GRASS_RUNWAY+Vector3(-345,46,43),Roads.GRASS_RUNWAY],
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
	await _canal_forest(world,actor)
	await _check_orchards(world,actor)
	for house in ["Roadhouse_junquera","TejerasOlmo","TejerasBotica"]:
		await _lodge(world,actor,camera,out,house)
	world.player = camera
	actor.free()
	print("SOUTH_CLIENT failures=",failures)
	quit(int(failures>0))

func _canal_forest(world: World, actor: Hiker) -> void:
	var origin := Roads.STOPS[4]+Vector3(-15,0,11)
	var sectors: WorldStreamingManager = world._north_landscape._sectors
	var home := sectors.world_to_chunk_coords(origin)
	var lens := actor.camera
	actor.position = origin
	lens.make_current()
	# Change zoom without crossing a sector boundary, then let the normal
	# walking camera settle instead of resetting its transform in the test.
	for height in [0,600,1500,200,0]:
		if height == 600:
			actor.press(KEY_9)
			actor._aerial_pos.z -= 1300
		elif height == 0 and actor._aerial_camera:
			actor.press(KEY_9)
			for frame in 30:
				actor._update_walk_motion(1.0/30.0,0.0)
		if height > 0:
			actor._aerial_height = height
		actor._process(0.0)
		if height > 0:
			check(is_equal_approx(lens.global_position.y,float(height)), "Camera reached the requested height")
		else:
			check(lens.global_position.distance_to(origin) < 8.0, "Camera returned to the walker")
		world._update_render_sectors()
		world._update_forest_visibility()
		await _drain_sectors(sectors)
		check(actor.position == origin and sectors.get_sector_state(home) == WorldStreamingManager.SectorState.ACTIVE,
			"Moving the overhead camera keeps the walker's sector active")
		var expected := 0
		var missing := 0
		for stand: Dictionary in world.south_terrain.trees.values():
			for sites: PackedVector4Array in stand.values():
				for site in sites:
					var p := Vector3(site.x,site.y,site.z)
					if height > 0:
						if not lens.is_position_in_frustum(p+Vector3.UP*5):
							continue
					elif Vector2(p.x-origin.x,p.z-origin.z).length() > 1240:
						continue
					expected += 1
					var slots: Array = world._tree_mm_slots.get(world._tree_mm_slot_key(p),[])
					if slots.is_empty() or not slots[0][0].get_instance_transform(slots[0][1]).is_equal_approx(slots[0][2]):
						missing += 1
		print("SOUTH_CANOPY height=",height," expected=",expected," missing=",missing)
		check(expected > 0 and missing == 0,"Every surveyed tree in the El Canal view has its full transform")

func _tejeras(world: World, camera: Camera3D, out: String) -> void:
	var village := world.get_node("LasTejeras")
	var center := Roads.TEJERAS
	var kiln: StaticBody3D = world.get_node("TejerasHorno")
	var lights := village.get_node("Plaza/Lanterns")
	# Probe the imported triangles independently of the server's box shapes.
	var art := StaticBody3D.new()
	art.collision_layer = 1 << 26
	art.collision_mask = 0
	world.add_child(art)
	art.position = center
	for part: MeshInstance3D in village.find_children("*","MeshInstance3D",true,false):
		if not part.is_visible_in_tree() or not part.mesh is ArrayMesh or str(part.name).begins_with("Mueble_"):
			continue
		var col := CollisionShape3D.new()
		col.shape = part.mesh.create_trimesh_shape()
		art.add_child(col)
		col.global_transform = part.global_transform
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	for offset: Vector3 in [Vector3(7,0,-2),Vector3(-7,0,0),Vector3(0,0,8)]:
		var p := center+offset
		var floor_hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP,p,art.collision_layer))
		check(not floor_hit.is_empty() and floor_hit.normal.y>.99 and floor_hit.position.y-p.y<.1,
			"Upward-facing paving on the walking surface at "+str(p))
	for key: String in ["Olmo","Ermita","Botica","Horno","Venta"]:
		var lot: Node3D = village.get_node(key)
		var body: StaticBody3D = world.get_node("Tejeras"+key)
		check(lot.global_transform.is_equal_approx(body.global_transform)
			and lot.get_node(key+"House").is_visible_in_tree() and not lot.get_node(key+"Ruin").visible,
			"Physics and intact artwork share the same lot: "+key)
		# Sample the pitched tiles clear of the flue's iron hoops. Check
		# the chimney itself at the centre of its cap, not a tapered edge.
		var probes := [Vector3(-2,0,-2),Vector3(2,0,2),Vector3(-3.5,0,2.4),Vector3(3.5,0,-3.5)]
		if key == "Horno":
			probes.append(Vector3(-4.77,0,3.716))
		for corner: Vector3 in probes:
			var p := body.to_global(corner)
			var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*16,p,art.collision_layer)
			var surface := space.intersect_ray(ray)
			ray.collision_mask = 1
			var roof := space.intersect_ray(ray)
			check(not surface.is_empty() and roof.get("collider")==body and roof.normal.dot(surface.normal)>.99
				and absf(surface.position.y-roof.position.y)<.1,
				"Roof or chimney alignment: %s %s art=%s solid=%s"%[key,corner,surface,roof])
	art.free()
	check(not lights.visible,"No lamplight at midday")
	var original := camera.fov
	camera.fov = 54
	if not out.is_empty():
		var views := [
			["claro",Vector3(-51,51,-29),Vector3(0,1,0)],
			["entrada",Vector3(-47,2.6,-1),Vector3(-30,2,-6.2)],
			["tejeras",Vector3(-26,4.25,1),Vector3(3,3.22,-.4)],
			["venta",Vector3(-6,2.23,3),Vector3(5.4,4,-19)],
			["ermita",Vector3(-2,2.46,8),Vector3(22,5,-1.68)],
			["botica",Vector3(-4,2.05,2),Vector3(9,3,19)],
			["olmo",Vector3(-10.55,2.56,-3.46),Vector3(-21,2.54,-18)],
			["horno",Vector3(-7,3.27,1.6),Vector3(-21,5,21)],
			["barra",Vector3(.55,1.75,-19.19),Vector3(5.9,1.5,-24.6)],
			["camas",Vector3(9,1.85,17.7),Vector3(12.4,1.31,24.2)],
		]
		for spec in views:
			camera.position = center+spec[1]
			world._north_landscape.follow(camera.position,Vector3.ZERO)
			await _drain_sectors(world._north_landscape._sectors)
			for i in 45:
				world._update_near_ground_cover()
			await _capture(world,camera,out,spec[0],camera.position,center+spec[2],9)
	world.day_cycle.time_of_day = 23
	world.day_cycle._update_lighting()
	world.day_cycle.time_changed.emit()
	check(lights.is_visible_in_tree(),"Lamplight reaches the square at night")
	if not out.is_empty():
		await _capture(world,camera,out,"faroles",center+Vector3(-20,2.83,-2),center+Vector3(8,3,0),12)
	world.day_cycle.skip_to_morning()
	var from := kiln.to_global(Vector3(3.4,2.8,-18))
	var to := kiln.to_global(Vector3(4.5,2.28,-6))
	for point: Vector3 in [to-Vector3.RIGHT*.83,to+Vector3.UP,to+Vector3.RIGHT*.78]:
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(from,point,1))
		check(hit.get("collider")==kiln,"A round reaches the face of the kiln")
		if hit.get("collider")==kiln:
			world.war_damage.strike(kiln,hit.position,hit.normal)
	check(world.war_damage._canvas.multimesh.visible_instance_count==3,"Three visible scars")
	if not out.is_empty():
		await _capture(world,camera,out,"marcas",from,to,9)
	for side in [-1,1]:
		world.war_damage.wear("tejeras_horno",3*world.war_damage.ROUND_DAMAGE,kiln.to_global(Vector3(7*side,2,0)))
	check(village.get_node("Horno/HornoRuin").is_visible_in_tree()
		and not village.get_node("Horno/HornoHouse").is_visible_in_tree()
		and world.war_damage._canvas.multimesh.visible_instance_count==0,"The scars leave with the facade")
	if not out.is_empty():
		await _capture(world,camera,out,"derrumbe",center+Vector3(-7,3.27,1.6),center+Vector3(-21,5,21),12)
		await create_timer(5.4).timeout
		await _capture(world,camera,out,"ruinas",center+Vector3(-7,3.27,1.6),center+Vector3(-21,5,21))
	camera.fov = original

func _check_orchards(world: World, actor: Hiker) -> void:
	var trees := {}
	var farm_radii := {}
	var aisle := INF
	var intrusions := 0
	var max_gap := 0.0
	var apache: World.Helicopter = world.helicopters.apache_1
	# Refresh on a physics tick as in flight, so the next tick follows a solver step.
	await physics_frame
	for tree: Node3D in world.find_children("FruitTree_*","Node3D",false,false):
		var stop := Roads.stop_near(tree.position.x,tree.position.z)
		var farm := world.SouthValley.farm_clearing(tree.position)
		if not farm and not stop.is_finite():
			continue
		var room := AABB()
		var id := world._tree_slot_id(tree.position)
		if farm:
			# The original valley predates surveyed tree IDs.
			id = int(str(tree.name).trim_prefix("FruitTree_"))
		else:
			var index := Roads.STOPS.find(stop)
			var hut := Sites.hut(index)
			var location := Vector2i(index,int(signf(tree.position.x-hut.x)))
			check(location.y != 0 and not trees.has(location) and Roads.shoulder(tree.position)>2.75,
				"Distinct fruit trees clear of the carriageway: "+str(tree.position))
			trees[location] = true
			room = AABB(hut-Vector3(5.2,0,4.2),Vector3(10.4,3.4,8.4))
		var action: WorldAction = world.world_actions_by_id.get("pick_fruit_%d"%id)
		actor.position = tree.global_position+Vector3.BACK*1.6
		actor.camera.position = Vector3.UP*1.6
		actor.camera.look_at(tree.global_position+Vector3.UP*1.6)
		# A rotated crown's bounding box includes empty space near the corners.
		var tip := tree.global_position
		var radius_sq := 0.0
		for part: MeshInstance3D in tree.find_children("*","MeshInstance3D",true,false):
			var xf := part.global_transform
			for surface in part.mesh.get_surface_count():
				for vertex: Vector3 in part.mesh.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
					var point := xf*vertex
					tip.y = maxf(tip.y,point.y)
					if farm:
						radius_sq = maxf(radius_sq, Vector2(point.x-tip.x,point.z-tip.z).length_squared())
					elif room.has_point(point):
						intrusions += 1
		if farm:
			var at := Vector2(tip.x,tip.z)
			for other: Vector2 in farm_radii:
				aisle = minf(aisle, at.distance_to(other)-sqrt(radius_sq)-farm_radii[other])
			farm_radii[at] = sqrt(radius_sq)
			check(action != null and action.position.distance_to(tree.position)<.01,"Fruit at trunk "+str(at))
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
	apache._trees.clear()
	print("SOUTH_ORCHARDS trees=",trees.size()," intrusions=",intrusions," max_tip_gap=",max_gap)
	print("VALLEY_ORCHARDS trees=",farm_radii.size()," minimum_clearance=",aisle)
	check(farm_radii.size()==30 and aisle>.9,"Both farms keep open paths between the mature crowns")
	for i in Roads.STOPS.size():
		check(trees.has(Vector2i(i,-1)) and trees.has(Vector2i(i,1)), "Fruit on each side of "+Sites.KEYS[i])
	check(intrusions==0,"Roadside fruit is outside the lodges")
	check(max_gap<.05,"Orchard flight collisions follow the visible crowns within 5 cm")

func _lodge(world: World, actor: Hiker, camera: Camera3D, out: String, house: String) -> void:
	var skel := actor._find_skeleton(actor.third_person_model)
	var head := skel.find_bone(actor._resolve_mixamo_bone_name(skel,"mixamorig_Head"))
	var anim := actor.third_person_animation_player
	var lodge := world.get_node(house)
	for side in ["Left","Right"]:
		var bed: BedInteractable = lodge.get_node("Cot"+side)
		var sign_x := signf(bed.position.x)
		actor.position = bed.to_global(Vector3(-sign_x*2.1,-1.01,-.56))
		actor.camera.make_current()
		actor.camera.position = Vector3.UP*1.6
		actor.camera.look_at(bed.global_position)
		actor.stats.sleep = 11
		actor._interact()
		if not actor.is_sleeping_on_bed:
			check(false,"Bed not reachable: "+house+side)
			continue
		anim.advance(.55)
		var fits := true
		for sample in 12:
			anim.seek(anim.current_animation_length*sample/12.0,true)
			actor._physics_process_impl(.1)
			for i in skel.get_bone_count():
				var p := bed.to_local(skel.to_global(skel.get_bone_global_pose(i).origin))
				fits = fits and absf(p.x)<.8 and absf(p.z)<1.67
				if i==head:
					fits = fits and absf(p.z-sign_x*1.076)<.25 and p.y>.07 and p.y<.36
		check(head>=0 and fits and world._is_player_in_house(actor.camera.global_position),
			"Sleep inside the mattress with head on pillow and camera in the aisle: "+house+side)
		if not out.is_empty():
			camera.make_current()
			camera.fov = 44
			camera.position = bed.to_global(Vector3(-sign_x*3.8,1.78,-1.12))
			camera.look_at(bed.global_position)
			await RenderingServer.frame_post_draw
			var prefix := "cama_" if house=="Roadhouse_junquera" else house+"_"
			check(root.get_texture().get_image().save_png(out.path_join(prefix+side+".png"))==OK,"Save bed preview")
		var state: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_player_data(actor)))
		actor.stop_sleep()
		if side=="Left":
			var old := bed.global_position
			state.pos = [old.x,old.y,old.z]
			state.rot = 0
		SaveGameHooks.apply_saved_player_data(actor,state)
		check(actor.is_sleeping_on_bed and actor.position.distance_to(bed.bed_position)<.01
			and is_zero_approx(angle_difference(actor.rotation.y,bed.sleep_yaw)),"Restore fixed bed: "+house+side)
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
