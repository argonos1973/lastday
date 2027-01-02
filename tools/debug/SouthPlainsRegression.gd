extends "res://tools/debug/LinceRegression.gd"
## Full world, isolated network. Measure the road actually supporting the
## wheels (not the distance between a grade control point and the survey).
const South = preload("res://scripts/SouthTerrain.gd")
const Roads = South.Roads
const Sites = preload("res://scripts/SouthSites.gd")
const Valley = preload("res://scripts/SouthValley.gd")
const City = preload("res://scripts/CityExpansion.gd")

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var render := "--render" in args
	if render and DisplayServer.get_name()=="headless":
		push_error("The client walk needs an active renderer")
		quit(1)
		return
	var world := await generate_world(World.new(),not render,render)
	world.survivor_bot_mgr = null
	if not render:
		check_presentation(world,"southern plains")
	for vehicle in world.helicopters.values()+world.ground_vehicles.values():
		vehicle.set_physics_process(false)
	if not "--only-travel" in args:
		_seam(world)
		_roads(world)
		_buildings(world)
		_ranges(world)
	if "--drive" in args:
		await _drive(world)
	if "--marsh" in args:
		await _landings(world)
	if "--bots" in args:
		await _travel(world)
	if "--walk" in args:
		for i in Roads.guide().paths.size():
			await _hike(world,Roads.guide().paths[i].duplicate(),"south_%d"%i)
	if "--village" in args:
		await _village(world)
	print("SOUTH_PLAINS failures=",failures)
	quit(int(failures>0))

func _seam(world: World) -> void:
	var space := world.get_world_3d().direct_space_state
	var missing := 0
	var gap := 0.0
	var worst := {}
	for x in range(int(South.ORIGIN.x)+1,int(South.END.x)):
		var pos := Vector3(x,0,South.ORIGIN.y+.01)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos+Vector3.UP*350,pos-Vector3.UP*5,1))
		if hit.is_empty():
			missing += 1
		elif absf(hit.position.y-world._get_ground_height(pos))>gap:
			gap = absf(hit.position.y-world._get_ground_height(pos))
			worst = {"point":hit.position,"sample":world._get_ground_height(pos),"collider":hit.collider.name}
		var old := world.west_terrain.height(x,South.ORIGIN.y) if x<=GameConst.WEST_SEAM else .1
		gap = maxf(gap,absf(old-world.south_terrain.height(x,South.ORIGIN.y)))
	print("SOUTH_SEAM missing=",missing," max=",gap," at=",worst)
	check(missing==0 and gap<.005,"The entire old southern rim meets the new survey")
	var roots := 0
	var suspended := 0
	var intrusions := 0
	for sector: Dictionary in world.south_terrain.trees.values():
		for trees: PackedVector4Array in sector.values():
			for tree in trees:
				roots += 1
				if Roads.terrace(tree.x,tree.z,Roads.TEJERAS,Roads.GREEN) <= 0:
					intrusions += 1
				if absf(tree.y-world.south_terrain.height(tree.x,tree.z)) > .005:
					suspended += 1
	print("SOUTH_FOREST roots=",roots," off_ground=",suspended)
	check(roots > 0 and suspended == 0,"Tree roots follow the final grade, including the western foothills")
	check(not intrusions and not world.is_wildlife_allowed_at(Roads.TEJERAS)
		and not world.is_wolf_allowed_at(Roads.TEJERAS),"The surveyed forest and wildlife leave the village clear")

func _roads(world: World) -> void:
	check(Valley.on_road(Roads.FARM,0) and world.west_terrain.on_road(Roads.RESERVOIR,0),"Both old roads meet the new junctions")
	for spec: Array in Sites.SIGNS:
		check(Roads.shoulder(spec[0])>2.8,"Signpost intrudes on the driving line: "+str(spec[0]))
	for x in [9,73]:
		var exit := Vector3(x,0,819.5)
		var path: Array = world.bot_nav.find_path(exit,Roads.FARM)
		check(City.on_road(exit) and not path.is_empty() and path.back().distance_to(Roads.FARM)<3,"City to the farm spur: "+str(x))
	var space := world.get_world_3d().direct_space_state
	var query := PhysicsRayQueryParameters3D.new()
	query.collision_mask = 1
	for line: Array in Roads.guide().paths:
		var samples := 0
		var bend := 0.0
		var blocked := []
		var grade := 0.0
		var crossfall := 0.0
		var wet := 0.0
		var gap := 0.0
		var worst := {}
		for i in range(1,line.size()):
			var a: Vector2 = line[i-1]
			var b: Vector2 = line[i]
			if i > 1:
				bend = maxf(bend,absf((a-line[i-2]).angle_to(b-a)))
			var count := ceili(a.distance_to(b))
			var across := a.direction_to(b).orthogonal()
			var last := Vector3.ZERO
			for j in count+1:
				var center := a.lerp(b,float(j)/count)
				var heights := Vector3.ZERO
				for k in 3:
					var p := center+across*(k-1)*Roads.WIDTH
					var v := Vector3(p.x,0,p.y)
					v.y = world._get_ground_height(v)
					query.from = v+Vector3.UP*2.3
					query.to = v-Vector3.UP
					var hit := space.intersect_ray(query)
					if hit.is_empty() or world.is_bot_blocked_at(v,.42):
						if blocked.size()<4:
							blocked.append([v,hit.is_empty(),world.bot_blocker_indices_at(v),
								world.west_terrain.tree_blocked(world,v,.42,Vector2.INF)])
					elif absf(hit.position.y-v.y)>gap:
						gap = absf(hit.position.y-v.y)
						worst = {"expected":v,"hit":hit.position,"body":hit.collider.name}
					wet = maxf(wet,world.get_river_depth_at(v))
					heights[k] = v.y
					samples += 1
				if j:
					grade = maxf(grade,(heights-last).abs()[(heights-last).abs().max_axis_index()]*count/a.distance_to(b))
				crossfall = maxf(crossfall,maxf(absf(heights.x-heights.y),absf(heights.z-heights.y))/Roads.WIDTH)
				last = heights
		print("SOUTH_ROAD ",line[0]," -> ",line[-1]," samples=",samples," grade=",grade,
			" bend=",rad_to_deg(bend)," crossfall=",crossfall," physical=",gap," wet=",wet," blocked=",blocked)
		check(bend<deg_to_rad(8),"Abrupt change in heading on "+str(line[0]))
		check(grade<.18 and crossfall<.1 and gap<.015 and wet==0 and blocked.is_empty(),"Road and both verges "+str(line[0])+" "+str(worst))
	for i in Roads.STOPS.size():
		var step := 0.0
		var stop: Vector3 = Roads.STOPS[i]
		for p: Vector3 in [Sites.hut(i),Sites.tap(i),Sites.depot(i)]:
			step = maxf(step,absf(world._get_ground_height(p)-stop.y))
		print("SOUTH_STOP ",Sites.KEYS[i]," grade error=",step)
		check(step<.03,"No floating roadside services "+str(i))

func _buildings(world: World) -> void:
	var space := world.get_world_3d().direct_space_state
	var rooms := 0
	for building in world.get_children():
		if not building.is_in_group("prop_collision") or not building is StaticBody3D \
				or not South.contains(building.position) or not world._is_player_in_house(building.position):
			continue
		var p: Vector3 = building.position+Vector3.UP
		var axis: Vector3 = building.basis.z
		var depth := 14
		if building.has_meta(&"war_bounds"):
			depth = ceili(-building.get_meta(&"war_bounds").position.z+.3)
		elif building.has_node("CotLeft"):
			depth = 4
		elif str(building.name).begins_with("FerreraBlock"):
			depth = 8
		elif str(building.name).begins_with("FerreraMill"):
			depth = 10
		elif building.name=="VegaTerminal":
			depth = 12
		elif building.is_in_group("airfield_tower"):
			if not building.has_node("Floors"):
				continue # The consoles are furniture inside the cabin.
			p -= axis*3.1 # Ground landing, before the central stair wall.
			depth = 3
		elif str(building.name).begins_with("VegaSupply"):
			axis = -axis
			depth = 6
		var outside := p-axis*(depth+2)
		check(space.intersect_ray(PhysicsRayQueryParameters3D.create(outside,p,1)).is_empty() \
			and not world._is_player_in_house(outside) and not world.is_bot_blocked_at(p,.45),"Open doorway "+str(building.name))
		check(not space.intersect_ray(PhysicsRayQueryParameters3D.create(p,p+Vector3.UP*12,1)).is_empty(),"Solid roof "+str(building.name))
		if building.has_node("CotLeft"):
			for side in ["Left","Right"]:
				var bed: BedInteractable = building.get_node("Cot"+side)
				check(bed.is_in_group("interactable") and world._is_player_in_house(bed.bed_position),"Bed "+str(building.name)+side)
		rooms += 1
	check(rooms==35,"Roadhouses, flats, mills, hangars, crew cabin, terminal, tower, tents and village: "+str(rooms))
	var supplies := 0
	for key: String in world.world_actions_by_id:
		if not key.begins_with("ferrera_") and not key.begins_with("vega_") and not key.begins_with("south_") and not key.begins_with("tejeras_"):
			continue
		var action: WorldAction = world.world_actions_by_id[key]
		if not South.contains(action.position) or not key.get_slice("_",key.count("_")) in ["matches","ration","bottle"]:
			continue
		var p := action.position
		var aisle: Vector3 = action.get_meta(&"bot_approach",p)
		check(world._is_player_in_house(p) and not world.is_bot_blocked_at(aisle,.42)
			and absf(world._get_ground_height(aisle)-aisle.y)<.1 and aisle.distance_to(p)<=2.0,
			"Sheltered, reachable pickup "+key)
		supplies += 1
	check(supplies==66,"Independent supplies at all 22 stops and buildings: "+str(supplies))
	var pumps := 0
	for key: String in world.world_actions_by_id:
		if not key.begins_with("south_pump_"):
			continue
		var pump: WorldAction = world.world_actions_by_id[key]
		check(not world.is_bot_blocked_at(pump.position+Vector3.BACK*1.3,.42),"Water approach "+key)
		pumps += 1
	check(pumps==11,"Working fresh water taps")
	var heli = world.helicopters.summit_helicopter
	for center: Vector3 in [Roads.TOWN,Roads.FIELD]:
		var pad := Roads.landing_for(center)
		var landing: Vector3 = heli.scan_landing(pad,6,0,true)
		check(landing.is_finite() and landing.distance_to(pad)<1,"Landing at "+str(pad)+": "+str(landing))
	for x in range(-600,601,4):
		for z in [-20,0,20]:
			var p := Roads.RUNWAY+Vector3(x,0,z)
			check(absf(world._get_ground_height(p)-p.y)<.01 and not world.is_bot_blocked_at(p,1),"Runway surface "+str(p))

func _ranges(world: World) -> void:
	var herd := {"deer":0,"fox":0,"bird":0,"wolf":0,"bear":0}
	for animal in get_nodes_in_group("wildlife"):
		if not South.contains(animal.position):
			continue
		herd[animal.animal_type] += 1
		if animal is BirdController:
			check(animal.patrol_points.all(func(p):return South.WETLAND.has_point(Vector2(p.x,p.z))),"Flock over the reed beds")
		else:
			var points: Array = animal.patrol_points
			check(points.size()>12 and points.all(world.south_wildlife.allows),"Dry patrol without crossing roads "+str(animal.name))
			check(animal._clamp_movement_position(animal.position)==animal.position
				and not world.find_path_wildlife(animal.position,points[6]).is_empty(),"Southern grove is navigable "+str(animal.name))
	print("SOUTH_WILDLIFE ",herd)
	check(herd=={"deer":2,"fox":2,"bird":2,"wolf":3,"bear":1},"Pasture, foothills, pine pack, bear and wetland flock")

func _drive(world: World) -> void:
	var driver := Walker.new()
	world.add_child(driver)
	world.player = driver
	driver.stats.set_process(false)
	var pickup: Truck = world.ground_vehicles.vega_1
	var initial := pickup.save_state()
	var streets := Roads.streets()
	var farms := (streets[3] as Array).duplicate()
	farms.reverse()
	var east := (streets[2] as Array).duplicate()
	east.reverse()
	var west := (streets[0] as Array).duplicate()
	west.reverse()
	for route: Array in [streets[0]+streets[1].slice(1),streets[4]+farms.slice(1),
			streets[3]+east.slice(1)+west.slice(1)]+Roads.BACKROADS.slice(0,5).map(Roads.Grade.curve):
		var p: Vector3 = route[0]
		var heading: Vector3 = p-route[1]
		pickup.restore_state({"pos":[p.x,p.y+.02,p.z],"yaw":atan2(heading.x,heading.z)})
		driver.position = pickup.to_global(Truck.DOORS[0])
		await physics_frame
		driver._interact()
		check(driver.rowing_boat==pickup,"Board pickup at "+str(p))
		if pickup.occupant!=1:
			break
		var points: Array[Vector3] = []
		points.assign(route.slice(1))
		print("SOUTH_DRIVE depart=",p," to=",points.back())
		await _drive_route(pickup,points,.05,.5)
		check(pickup.fuel < pickup.fuel_capacity and pickup.try_exit(1),"Use fuel and exit after "+str(p))
		var parked := pickup.position
		var state: Dictionary = JSON.parse_string(JSON.stringify(pickup.save_state()))
		pickup.position = p
		pickup.restore_state(state)
		check(pickup.position.distance_to(parked)<.1,"Restore on the southern surface "+str(parked))
	# The last stop otherwise leaves the tailgate across the east bank footpath.
	pickup.restore_state(initial)
	world.player = null
	driver.free()

func _landings(world: World) -> void:
	var mgr := TestManager.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.set_process(false)
	mgr._spawn_bot(mgr.BOT_CONFIGS[0])
	var bot: Dictionary = mgr.bots[901]
	mgr._set_bot_faction(bot,"friendly")
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	actor.hands = Hands.new()
	actor.add_child(actor.hands)
	await physics_frame
	for i in Roads.FISHING.size():
		var bank := Roads.bank(i)
		var dir: Vector3 = Roads.INTO_WATER[i]
		var pool := bank+dir*9
		pool.y = world._get_ground_height(pool)
		check(world.get_river_depth_at(pool)>1.25 and world.is_bot_blocked_at(pool),"Do not wade into pool "+str(i))
		check(world.world_actions_by_id.has("coast_beach_rod_marsh_%d"%i) and world.get_nearest_fishing_water_point(bank).valid,"Fishing from bank "+str(i))
		check(not world.is_bot_blocked_at(bank,.45) and absf(world._get_ground_height(bank)-bank.y)<.01,"Dry bank "+str(i))
		for p: Vector3 in [Sites.hut(3),Sites.hut(4)]:
			for pair in [[p,bank],[bank,p]]:
				var path: Array = world.south_nav.find_path(pair[0],pair[1])
				check(not path.is_empty() and path.back()==pair[1] and path.all(func(q):return not world.is_bot_blocked_at(q,.42)),
					"Dry walk between shelter and bank "+str(pair))
		actor.position = pool+Vector3.UP*.03
		actor.velocity = Vector3.ZERO
		actor.rotation.y = atan2(dir.x,dir.z)
		actor._sample_wading_depth(1)
		check(actor.is_in_water,"Player starts in water")
		Input.action_press("move_forward")
		for j in 470:
			actor._physics_process_impl(1.0/60)
			if actor.is_on_floor() and not actor.is_in_water and world.get_river_depth_at(actor.position)<=.005:
				break
		Input.action_release("move_forward")
		check(actor.is_on_floor() and not actor.is_in_water and actor.position.distance_to(bank)<3,"Exit the water "+str(actor.position))
		actor.rotation.y += PI
		actor._update_walk_motion(.1,0)
		actor.camera.look_at(Vector3(bank.x,South.WATER,bank.z)+dir*3.5)
		var action := actor._get_interaction_target() as WorldAction
		check(action != null and action == world._west_drink and world._water_action_error(action,actor).is_empty(),"Reach marsh water from land "+str(actor.position))
		if action != null and action == world._west_drink:
			var bottle = Fixtures.ItemScript.create("Botella de plastico","resource",.05)
			actor.inventory.items = [bottle]
			actor._select_held_item(0)
			await world.handle_world_action(action,actor)
			check(bottle.item_name=="Botella de agua llena" and bottle.durability==100,"Fill the held bottle "+str(i))
			actor.clear_hands()
		bot.pos = pool
		bot.proxy.global_position = pool
		bot.path = []
		bot.path_timer = 0.0
		bot.erase("_mdir")
		bot.erase("_water_escape")
		for j in 200:
			mgr._tick_bot(bot,.05)
			if world.get_river_depth_at(bot.proxy.global_position) <= .02:
				break
		check(world.get_river_depth_at(bot.proxy.global_position)<=.02,"Bot exits at "+str(i)+" "+str(bot.proxy.global_position))
		actor.position = bank
		await physics_frame
		bot.pos = bank-dir*6
		bot.proxy.global_position = bot.pos
		bot.proxy.set_meta("saved_inventory",[Fixtures.ItemScript.create("Botella de plastico","misc",.1).to_dict()])
		bot.thirst = 12
		bot.vstats.thirst = 12
		bot.vstats.body_temperature = 36.6
		bot.drink_at = Vector3.INF
		bot.drink_scan = 0.0
		bot.drinking_timer = 0.0
		bot.path = []
		bot.path_timer = 0.0
		bot.erase("_bad_water")
		bot.erase("_mdir")
		var clear := true
		for j in 180:
			mgr._tick_bot(bot,.05)
			var pos: Vector3 = bot.proxy.global_position
			clear = clear and pos.distance_to(bank)>.7 and world.get_river_depth_at(pos)<=.02
			if bot.thirst>60:
				break
		var full: bool = bot.thirst>60 and mgr._bot_has_drink(bot.proxy) and world.bot_reaches_marsh_water(bot.proxy,i)
		print("MARSH_BANK ",i," bot=",bot.proxy.global_position," filled=",full," clear=",clear)
		check(full and clear,"Bot refills beside player on dry ground "+str(i))
	world.player = null
	actor.free()
	world.survivor_bot_mgr = null
	mgr.free()

func _village(world: World) -> void:
	var space := world.get_world_3d().direct_space_state
	var damage := world.war_damage
	var center := Roads.TEJERAS
	var water: Vector3 = center+Sites.Village.LAYOUT.get_meta("lots").Plaza.pump+Vector3.BACK*1.9
	var quay: Vector3 = world.east_boats.eastfish.find_exit_position().position
	var fruit := 0
	for action: WorldAction in world.world_actions_by_id.values():
		if action.action_type == "pick_fruit" and action.position.distance_to(center)<40:
			fruit += 1
	check(fruit==3 and not world.is_bot_blocked_at(water,.45),"Three fruit trees and a clear approach to the pump")
	await _check_bot_travel(world,quay,water,"salinas_tejeras_fountain",21000)
	for key: String in ["Botica","Ermita","Horno","Olmo","Venta"]:
		var id := "tejeras_"+key.to_lower()
		var house: StaticBody3D = world.get_node("Tejeras"+key)
		var loot: Vector3 = world.world_actions_by_id[id+"_ration"].position
		await _check_bot_travel(world,center,loot,id+"_enter",450)
		await _check_bot_travel(world,loot,center,id+"_leave",450)
		var origin := house.position+Vector3.UP*2.9
		var ceiling := PhysicsRayQueryParameters3D.create(origin,origin+Vector3.UP*10,1)
		var ray := PhysicsRayQueryParameters3D.create(origin+house.basis.z*14,origin,1)
		var hit := space.intersect_ray(ray)
		check(hit.get("collider")==house and space.intersect_ray(ceiling).get("collider")==house,
			"Solid back wall and roof: "+id)
		if hit.get("collider")!=house:
			continue
		damage.strike(house,hit.position,hit.normal)
		check(damage.marks.size()==1 and not damage.is_ruined(id),"First impact scars "+id)
		for i in 16:
			damage.strike(house,hit.position,hit.normal)
		check(not damage.is_ruined(id),"Concentrated fire only ruins one support: "+id)
		for side in [Vector3.RIGHT,Vector3.LEFT]:
			var flank := space.intersect_ray(PhysicsRayQueryParameters3D.create(house.to_global(
				Vector3(0,1.4,0)+side*13),house.to_global(Vector3(0,1.4,0)),1))
			if flank.get("collider")!=house:
				continue
			for i in 6:
				damage.strike(house,flank.position,flank.normal)
				if damage.is_ruined(id):
					break
			if damage.is_ruined(id): break
		await physics_frame
		await physics_frame
		check(damage.is_ruined(id) and damage.marks.is_empty() and not world._is_player_in_house(house.position)
			and not house.has_node("CotLeft") and space.intersect_ray(ceiling).is_empty()
			and space.intersect_ray(ray).is_empty(),"Ruin has no old wall, roof, bed or shelter: "+id)
		for kind in ["ration","bottle","matches"]:
			var item: WorldAction = world.world_actions_by_id[id+"_"+kind]
			check(not world.is_bot_blocked_at(item.position,.42),"Supplies clear of debris: "+str(item.name)+" "+id)
		await _check_bot_travel(world,center,world.world_actions_by_id[id+"_ration"].position,id+"_ruin",450)
		if key=="Botica":
			damage.wear("tejeras_olmo",500.)
			check(not damage.is_ruined("tejeras_olmo") and damage.ruined.size()==1,"No second simultaneous Tejeras ruin")
		damage.recover(damage._now()+86401.)
		await physics_frame
		await physics_frame
		check(not damage.is_ruined(id) and space.intersect_ray(ceiling).get("collider")==house
			and space.intersect_ray(ray).get("collider")==house and world._is_player_in_house(house.position)
			and world.world_actions_by_id[id+"_ration"].position.distance_to(loot)<.01,"Restored lot: "+id)
		await _check_bot_travel(world,center,loot,id+"_restored",450)
	await _check_bot_travel(world,water,quay,"tejeras_return_salinas",21000)
	check(damage.ruined.is_empty() and damage.buildings.repairs.is_empty(),"Five independent cycles")

func _travel(world: World) -> void:
	var farm := Vector3(73,0,819)
	var lake := world.west_terrain.road_at(-4168)
	var quay: Vector3 = world.east_boats.eastfish.find_exit_position().position
	# Walk both ways between the van's drop-off and the southern beach.
	# A path via the farm also ends at the right place, over a kilometre later.
	var road := Vector3(476.35,0,1142.27)
	var beach := Vector3(495+world.Coast.shore_shift(1140),0,1140)
	for leg in [[road,beach,"road_beach"],[beach,road,"beach_road"]]:
		var path := world.find_path_tamed_wolf(leg[0],leg[1])
		check(not path.is_empty() and path.back().distance_to(leg[1])<3 and
			path.all(func(p: Vector3): return p.distance_to(road)<50),"Local companion route "+leg[2])
		await _check_bot_travel(world,leg[0],leg[1],leg[2],300)
	var tests := [
		[Roads.POINT,quay,"salinas_out",1600],
		[quay,Roads.POINT,"salinas_back",1600],
		[farm,Sites.hut(7),"farm_encinar",15000],
		[Sites.hut(7),farm,"encinar_farm",15000],
		[lake,Sites.MILL,"reservoir_mill",15000],
		[Sites.MILL,Sites.TERMINAL,"mill_terminal",11000],
		[Sites.TERMINAL,lake,"terminal_reservoir",24000],
		[Sites.hut(2),Sites.hut(3),"plains_marsh",8500],
		[Sites.hut(3),Sites.hut(2),"marsh_plains",8500],
	]
	for trial: Array in tests:
		var path := world.find_path_tamed_wolf(trial[0],trial[1])
		check(not path.is_empty() and path.back().distance_to(trial[1])<3,"Companion route "+trial[2])
		await _check_bot_travel(world,trial[0],trial[1],trial[2],trial[3])
