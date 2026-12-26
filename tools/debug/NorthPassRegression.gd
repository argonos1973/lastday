extends "res://tools/debug/NorthValleyRegression.gd"
## Exercise both survey joints, not just the old trail to the lake.
const Pass = preload("res://scripts/NorthPass.gd")
const West = preload("res://scripts/WestTerrain.gd")
const TestManager = preload("res://tools/debug/HelicopterBasesRegression.gd").LocalManager
const Hands = preload("res://scripts/PlayerHands.gd")
const MOUTH := Pass.MINE+Vector3(Pass.PORTAL,0,9)
const CROSSCUT := Pass.MINE+Vector3(0,0,-Pass.DEEP)

func run() -> void:
	var world := await generate_world()
	check_presentation(world,"north range")
	_survey_range(world)
	var refuge: Vector3 = Pass.SPINE[0]
	var road := world.west_terrain.road_at(-3780)
	_check_territories(world,road)
	await _check_supplies(world)
	var route := Pass.spine()
	route.append_array(Pass.DAM_PATH.slice(1))
	if not "--bots" in OS.get_cmdline_user_args():
		await _hike(world,route,"refuge_dam")
		await _hike(world,Pass.galleries(),"galleries")
	if not "--walk" in OS.get_cmdline_user_args():
		await _check_bot_travel(world,refuge,road,"refuge_west",35000)
		await _check_bot_travel(world,road,refuge,"west_refuge",35000)
		await _check_bot_travel(world,MOUTH,CROSSCUT,"enter_mine",1400)
		await _check_bot_travel(world,CROSSCUT,Pass.LANDING,"leave_mine",1800)
	print("NORTH_PASS failures=",failures)
	quit(int(failures>0))

func _check_territories(world: World, road: Vector3) -> void:
	var counts := {"deer":0,"fox":0,"bear":0}
	var unsafe := []
	for animal in get_nodes_in_group("wildlife"):
		if not animal is WildlifeController or not North.contains(animal.position) \
				or animal.position.x >= North.ORIGIN.x or animal.position.z < -1408:
			continue
		var p: Vector3 = animal.position
		var kind: String = animal.animal_type
		counts[kind] = counts.get(kind,0)+1
		var goal: Vector3 = animal._clamp_flee_goal(p,Vector3.RIGHT,25)
		if not North.contains(goal) or absf(goal.distance_to(p)-25) > .1:
			unsafe.append([kind,"flee",p,goal])
		for stop: Vector3 in animal.patrol_points:
			if not world.north_wildlife.allows(stop):
				unsafe.append([kind,stop])
	print("RANGE wildlife=",counts," unsafe=",unsafe.slice(0,3))
	check(counts.deer==2 and counts.fox==1 and counts.bear==1 and unsafe.is_empty(),"Dry, connected feeding grounds on both sides of the mine")
	for p: Vector3 in [CROSSCUT,Pass.MINE+Vector3(-Pass.PORTAL,0,-10)]:
		check(not world.is_wolf_allowed_at(p) and not world.is_wildlife_allowed_at(p) \
			and not world.can_tamed_wolf_catch_up(MOUTH,p) and world.find_path_tamed_wolf(MOUTH,p).is_empty(),
			"No hunting or companion catch-up inside "+str(p))
	for endpoints in [[Pass.SPINE[30],Pass.SPINE[36]],[Pass.SPINE[36],Pass.SPINE[30]]]:
		var path: Array = world.find_path_wildlife(endpoints[0],endpoints[1])
		check(path.size()>10 and path.back()==endpoints[1] and path.all(world.is_wildlife_allowed_at),
			"Animals cross the western saddle in both directions")
	for endpoints in [[Pass.LANDING,road],[road,Pass.LANDING]]:
		var path: Array = world.find_path_tamed_wolf(endpoints[0],endpoints[1])
		var blocked := path.filter(func(p): return not world.is_tamed_wolf_allowed_at(p))
		check(path.size()>100 and path.back()==endpoints[1] and blocked.is_empty(),
			"Companion follows the signed dam crossing "+str(endpoints)+" blocked="+str(blocked.slice(0,3)))
	var near := Pass.MINE+Vector3(Pass.PORTAL,0,-20)
	var other := Pass.MINE+Vector3(-Pass.PORTAL,2,-20)
	var clipped := world.constrain_shelter_camera(near,other)
	check(clipped.x < near.x and near.x-clipped.x < 3,"Third-person camera cannot pass through the central rock")
	check(world._is_player_in_house(CROSSCUT) and not world._is_player_in_house(CROSSCUT+Vector3.UP*16) \
		and not world._is_player_in_house(MOUTH),"Only the covered gallery shelters the player")

func _check_supplies(world: World) -> void:
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	actor.hands = Hands.new()
	actor.add_child(actor.hands)
	await physics_frame
	var picked := 0
	for key in ["lamp","helmet","boots","pick","ration","stone","bottle"]:
		var id: String = "north_mine_"+key
		var action: WorldAction = world.world_actions_by_id.get(id)
		check(action != null,"Mine pickup "+key)
		if not action:
			continue
		actor.position = action.position
		check(not world.is_bot_blocked_at(actor.position,.25) and absf(actor.position.y-world._get_ground_height(actor.position))<.1,
			"Mine supply reachable on the gallery floor: "+key)
		await world._execute_world_action(action,actor)
		picked += int(world.is_action_depleted(id))
	var manager := TestManager.new()
	var previous = world.survivor_bot_mgr
	world.add_child(manager)
	manager.world = world
	manager.set_process(false)
	world.survivor_bot_mgr = manager
	var taps := 0
	for key: String in Pass.PUMPS:
		var pump: WorldAction = world.world_actions_by_id.get("north_pump_"+key)
		if not pump:
			continue
		var stand := pump.position+Vector3.BACK*1.3
		stand.y = world._get_ground_height(stand)
		actor.position = stand
		actor.rotation.y = 0
		actor._update_walk_motion(.1,0)
		actor.camera.look_at(pump.position)
		var source := manager._nearest_water_pos(stand)
		check(source.distance_to(stand) < .1 and not world.is_bot_blocked_at(source,.45),
			"Bot can approach "+key+" at "+str(stand)+" target="+str(source))
		if actor._get_interaction_target() != pump or not pump.water_interaction_error(actor).is_empty():
			continue
		taps += 1
		if key == "mina":
			var index: int = actor.inventory.items.find_custom(func(item): return item.item_name=="Botella de plastico")
			check(index>=0,"Mine bottle enters the inventory")
			if index>=0:
				actor._select_held_item(index)
				await world.handle_world_action(pump,actor)
				var held = actor.get_held_item()
				check(held and held.item_name=="Botella de agua llena" and held.durability==100,"Mine bottle refills at the portal")
				actor.clear_hands()
	print("MINE pickups=",picked," taps=",taps)
	check(picked==7 and taps==Pass.PUMPS.size(),"Seven independent pickups and every pump reachable")
	actor.free()
	manager._spawn_bot(manager.BOT_CONFIGS[0])
	var bot: Dictionary = manager.bots[901]
	bot.proxy.position = CROSSCUT
	bot.pos = CROSSCUT
	bot.camp_spot = Pass.LANDING
	bot.proxy.set_meta("saved_inventory",[Fixtures.ItemScript.create("Botella de plastico","misc",.1).to_dict()])
	bot.thirst = 12
	bot.vstats.thirst = 12
	bot.vstats.body_temperature = 36.6
	for tick in 900:
		manager._tick_bot(bot,.1)
		if bot.thirst>60:
			break
		if tick%100==0:
			await physics_frame
	var tap: WorldAction = world.world_actions_by_id.north_pump_mina
	var offset: Vector3 = tap.position-bot.pos
	print("MINE water=",bot.pos," thirst=",bot.thirst," reach=",Vector2(offset.x,offset.z).length()," act=",bot._act," goal=",bot.drink_at)
	check(bot.thirst>60 and manager._bot_has_drink(bot.proxy) and tap.water_interaction_error(bot.proxy,offset).is_empty(),
		"A thirsty bot leaves the crosscut, drinks and refills at the mine pump")
	world.survivor_bot_mgr = previous
	manager.free()

func _survey_range(world: World) -> void:
	var terrain: North = world.north_terrain
	check(terrain.range_heights.size() == North.RANGE_NX*North.NZ and world.has_node("NorthRangeFloor"),"Western range collision installed")
	var worst := 0.0
	for i in North.NZ:
		worst = maxf(worst,absf(terrain.range_heights[(i+1)*North.RANGE_NX-1]-terrain.heights[i*North.NX]))
	for x in range(int(North.RANGE_ORIGIN.x),int(North.ORIGIN.x)):
		worst = maxf(worst,absf(terrain.height(x,North.END.y)-world.west_terrain.height(x,North.END.y)))
	check(worst < .006,"Western and southern survey joints match within rounding")
	var counts := []
	var fringe := [0,0,0,0,0,0,0]
	var trees := 0
	var intrusions := 0
	var unregistered := 0
	for key: Vector2i in terrain.trees:
		if key.x >= North.sector_key(North.ORIGIN.x,0).x:
			continue
		var count := 0
		for sites: PackedVector4Array in terrain.trees[key].values():
			for p in sites:
				count += 1
				if p.z > North.END.y-140:
					fringe[floori((North.END.y-p.z)/20)] += 1
				if Pass.distance_to_trail(p.x,p.z) < 3.0 or Pass.mine_apron(p.x,p.z):
					intrusions += 1
				var pos := Vector3(p.x,p.y,p.z)
				var cell: Array = world._tree_grid.get(world._tree_grid_key(pos),[])
				if not cell.any(func(tree):return tree.pos == pos):
					unregistered += 1
		counts.append(count)
		trees += count
	print("RANGE trees=",trees," sectors=",counts.size()," least=",counts.min()," fringe=",fringe,
		" intrusions=",intrusions," unregistered=",unregistered," seam=",worst)
	check(counts.size()==North.RANGE_COLUMNS*North.ROWS and counts.min()>250 and fringe.min()>200,
		"Every western sector and each 20 m of the join have real forest")
	check(intrusions==0 and unregistered==0,"Trail clearance and harvest registration")
	var start: Vector3 = Pass.SPINE[0]
	for pair in [[start,Pass.ROAD],[Pass.ROAD,start],[MOUTH,CROSSCUT],[CROSSCUT,Pass.LANDING]]:
		var route: Array = world.north_nav.find_path(pair[0],pair[1])
		check(not route.is_empty() and route.back()==pair[1],"Connected graph to "+str(pair[1]))
		var prev: Vector3 = pair[0]
		for p: Vector3 in route:
			if prev.distance_to(p) > 8.0 or world.is_bot_blocked_at(p,.42) or world.get_river_depth_at(p)>.02:
				check(false,"Unsafe signed leg %s to %s blocked=%s depth=%s"%[prev,p,world.is_bot_blocked_at(p,.42),world.get_river_depth_at(p)])
				break
			prev = p

func _hike(world: World, line: Array, label: String) -> void:
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	actor.walk_speed = 6.0
	actor.position = Vector3(line[0].x,world._get_exact_ground_y(line[0].x,line[0].y)+.04,line[0].y)
	var render: bool = not world.net.is_dedicated_server
	var previous = world.player
	if render:
		world.player = actor
		actor.camera.position = Vector3.UP*1.65
		actor.camera.make_current()
	await physics_frame
	Input.action_press("move_forward")
	for returning in [false,true]:
		var total := 0.0
		var highest := 0.0
		var step := 0.0
		var next_refresh := 0.0
		var next_draw := 0.0
		for xz: Vector2 in line.slice(1):
			var limit := 160+ceili(Vector2(actor.position.x,actor.position.z).distance_to(xz)*30)
			for i in limit:
				var p := actor.position
				if Vector2(p.x,p.z).distance_to(xz)<.48:
					break
				actor.rotation.y = atan2(p.x-xz.x,p.z-xz.y)
				if render and total >= next_refresh:
					next_refresh = total+10
					world._update_forest_collision(true)
					if total >= next_draw:
						next_draw = total+50
						world._north_landscape.follow(p,actor.velocity)
						world._north_coast_landscape.follow(p,actor.velocity)
						world._west_landscape.follow(p,actor.velocity)
						await process_frame
				actor._physics_process_impl(1.0/60.0)
				total += p.distance_to(actor.position)
				highest = maxf(highest,actor.position.y)
				step = maxf(step,absf(p.y-actor.position.y))
				if i==limit-1 or actor.is_dead or actor._is_swimming or step>.4:
					check(false,"%s return=%s stalled at %s -> %s step=%.2f"%[label,returning,p,xz,step])
					Input.action_release("move_forward")
					world.player = previous
					actor.free()
					return
		print("RANGE WALK ",label," return=",returning," m=",total," high=",highest," step=",step," end=",actor.position)
		line.reverse()
	Input.action_release("move_forward")
	world.player = previous
	actor.free()
	await physics_frame
