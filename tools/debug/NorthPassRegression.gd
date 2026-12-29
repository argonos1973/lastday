extends "res://tools/debug/NorthValleyRegression.gd"
## Exercise both survey joints, not just the old trail to the lake.
const Pass = preload("res://scripts/NorthPass.gd")
const West = preload("res://scripts/WestTerrain.gd")
const TestManager = preload("res://tools/debug/HelicopterBasesRegression.gd").LocalManager
const Hands = preload("res://scripts/PlayerHands.gd")
const MOUTH := Pass.MOUTH+Vector3.BACK*9
const CROSSCUT := Pass.MINE+Pass.LEVELS[2]

func run() -> void:
	var world := await generate_world()
	check_presentation(world,"north range")
	_survey_range(world)
	var refuge: Vector3 = Pass.SPINE[0]
	var road := world.west_terrain.road_at(-3780)
	_check_territories(world,road)
	_check_rock(world)
	await _check_supplies(world)
	var mine_only := "--mine" in OS.get_cmdline_user_args()
	if not "--bots" in OS.get_cmdline_user_args():
		if not mine_only:
			await _hike(world,Pass.spine()+Pass.DAM_PATH.slice(1),"refuge_dam")
		var tour := [Vector2(MOUTH.x,MOUTH.z)]
		for p: Vector3 in Pass.DECLINE:
			tour.append(Vector2(Pass.MINE.x+p.x,Pass.MINE.z+p.z))
			for leg: Array in Pass.HEADINGS:
				if p == leg[0]:
					var side := Pass.galleries(leg)
					tour.append_array(side.slice(1))
					side.reverse()
					tour.append_array(side.slice(1))
		await _hike(world,tour,"galleries")
	if not "--walk" in OS.get_cmdline_user_args():
		if not mine_only:
			await _check_bot_travel(world,refuge,road,"refuge_west",35000)
			await _check_bot_travel(world,road,refuge,"west_refuge",35000)
		await _check_bot_travel(world,MOUTH,Pass.MINE+Pass.FACES[3],"enter_mine",3600)
		await _check_bot_travel(world,Pass.MINE+Pass.FACES[2],Pass.LANDING,"leave_mine",4200)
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
	for p: Vector3 in [CROSSCUT,Pass.MINE+Pass.LEVELS[0],Pass.MINE+Pass.FACES[1]]:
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
	var near := Pass.MINE+Vector3(Pass.PORTAL,-1.6,-20)
	var other := Pass.MINE+Vector3(-Pass.PORTAL,2,-20)
	var clipped := world.constrain_shelter_camera(near,other)
	check(clipped.x < near.x and near.x-clipped.x < 3.8,"Third-person camera cannot pass through the central rock")
	check(world._is_player_in_house(CROSSCUT) and not world._is_player_in_house(CROSSCUT+Vector3.UP*16) \
		and not world._is_player_in_house(MOUTH),"Only the covered gallery shelters the player")

func _check_rock(world: World) -> void:
	var rock := world.get_node("NorthMine")
	var space := world.get_world_3d().direct_space_state
	# Shoot across the former sampling boundary, both beside the track
	# and above it. The first face must be the actual outcrop, not a curtain.
	for local: Vector3 in [Vector3(-24,2.8,9),Vector3(0,1.65,9),Vector3(19,1.6,9),Vector3(Pass.PORTAL,7,9)]:
		var start := Pass.MINE+local
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(start,start+Vector3.FORWARD*22,1))
		check(hit.get("collider")==rock and hit.position.z<Pass.MINE.z+3.0,
			"Single exposed face behind the clear mine yard: "+str(local))
	var old := Pass.MINE+Vector3(-Pass.PORTAL,1.55,9)
	check(space.intersect_ray(PhysicsRayQueryParameters3D.create(old,old+Vector3.FORWARD*18,1)).get("collider")==rock,
		"No second exit at the old western portal")
	var survey := world.get_node("NorthRangeFloor")
	for x in [-1.5,0,1.5]:
		for z in [-.05,.05,2.7,6.8]:
			var at := Vector3(Pass.MOUTH.x+x,Pass.MOUTH.y,Pass.CUT.end.y+z)
			var ray := PhysicsRayQueryParameters3D.create(at+Vector3.UP*.35,at-Vector3.UP*.35,1)
			var owner := rock if z<0 else survey
			var bed := space.intersect_ray(ray)
			ray.exclude = [owner.get_rid()]
			check(bed.get("collider")==owner and absf(bed.position.y-at.y)<.01 and space.intersect_ray(ray).is_empty(),
				"One floor at the rail bed / survey joint: "+str(at))
	var bad := []
	var checked := 0
	for drive: Array in Pass.DRIVES:
		for i in range(1,drive.size()):
			var a: Vector3 = Pass.MINE+drive[i-1]
			var b: Vector3 = Pass.MINE+drive[i]
			var samples := ceili(a.distance_to(b)*2)
			for j in range(1,samples+1):
				var p := a.lerp(b,float(j)/samples)
				var floor := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP,p+Vector3.DOWN,1))
				var roof := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*1.6,p+Vector3.UP*10,1))
				var gy := world._get_exact_ground_y(p.x,p.z,p.y+.6)
				if absf(floor.get("position",Vector3.INF).y-p.y)>.075 or absf(gy-p.y)>.075 \
						or (p.z < Pass.MOUTH.z-1.5 and (roof.get("collider")!=rock or roof.position.y-p.y<3.4)):
					bad.append([p,gy,floor.get("position"),roof.get("position")])
				checked += 1
	print("MINE sections=",checked," bad=",bad.size()," levels=",Pass.LEVELS)
	check(bad.is_empty(),"Continuous floor and roof over the inclines and all faces: "+str(bad.slice(0,4)))
	# A centreline walk misses holes in the walls of the blind headings.
	var leaks := []
	for face: Vector3 in Pass.FACES:
		for i in 72:
			var dir := Vector3.BACK.rotated(Vector3.UP,TAU*i/72)
			var end := face+dir*8.5
			if Pass.section(Vector2(end.x,end.z)).x>-.6:
				continue # The arriving gallery is the only open arc.
			for h: float in [.5,1.6,2.6,3.7]:
				var p := Pass.MINE+face+Vector3.UP*h
				if space.intersect_ray(PhysicsRayQueryParameters3D.create(p+dir*4.7,p+dir*8.5,1)).is_empty():
					leaks.append([face,h,i*5])
	print("MINE perimeter leaks=",leaks.size())
	check(leaks.is_empty(),"Unsealed walls (face, height, degrees): "+str(leaks.slice(0,5)))
	for local: Vector3 in Pass.ROOMS:
		var p := Pass.MINE+local
		var top := world._get_exact_ground_y(p.x,p.z)
		var peak := Vector3(p.x,top,p.z)
		var surface := space.intersect_ray(PhysicsRayQueryParameters3D.create(peak+Vector3.UP,peak+Vector3.DOWN,1))
		check(top>p.y+18 and absf(surface.get("position",Vector3.INF).y-top)<.04 and not world._is_player_in_house(peak),
			"Intact and walkable mountain over "+str(p))
		check(world._settle_drop_pos(p+Vector3.UP*.4).distance_to(p)<.06 and world._is_player_in_house(p),
			"Underground drops stay sheltered at "+str(p))
		var down := world.constrain_shelter_camera(p,p+Vector3.UP*14)
		check(down.y < p.y+9 and down.y > p.y+2,"Camera stays below the roof at "+str(p))
		var shot := preload("res://scripts/RifleProjectile.gd").new()
		shot.position = p+Vector3.UP
		shot.velocity = Vector3.UP*120
		var impacts := []
		shot.impact.connect(func(body,at,_distance,_normal): impacts.append([body,at]))
		world.add_child(shot)
		shot._physics_process(.11)
		check(impacts.size()==1 and impacts[0][0]==rock and impacts[0][1].y<p.y+9,"Projectile stops inside "+str(p))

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
		actor.position = action.position+Vector3.BACK*1.28
		actor.position.y = world._get_ground_height(actor.position)
		actor.camera.position = Vector3.UP*1.62
		actor.camera.look_at(action.position)
		var surface := world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
			action.position+Vector3.UP*.1,action.position+Vector3.DOWN*.2,1))
		check(not world.is_bot_blocked_at(actor.position,.25) and actor._get_interaction_target()==action \
			and world._can_reach_supply(actor,action) and absf(action.position.y-surface.get("position",Vector3.INF).y)<.13,
			"Mine supply on a real support and reachable from the aisle: "+key)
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
	await _work_faces(world,actor)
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
	for tick in 2300:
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

func _work_faces(world: World, actor: Walker) -> void:
	var idx: int = actor.inventory.items.find_custom(func(it): return it.item_name=="Pico")
	check(idx>=0,"A pickaxe is available before the first face")
	if idx<0:
		return
	var pick: Item = actor.inventory.items[idx]
	var start: int = actor.inventory.get_item_count("Piedra")
	for i in Pass.FACES.size():
		var id := "north_mine_vein_%d"%(i+1)
		var vein: WorldAction = world.world_actions_by_id.get(id)
		check(vein!=null,"Workable face "+id)
		if not vein:
			continue
		actor.position = vein.to_global(Vector3(0,.04,1.56))
		actor.look_at(vein.position+Vector3.UP*.04)
		actor.camera.look_at(vein.position+Vector3.UP*1.1)
		var target: Vector3 = Pass.MINE+Pass.FACES[i]
		check(actor.position.distance_to(target)<5 and actor._get_interaction_target()==vein \
			and world._can_reach_supply(actor,vein),"Reach the marked vein from the gallery: "+id)
		var before := pick.durability
		if i==0:
			actor.clear_hands()
			await world.handle_world_action(vein,actor)
			check(not vein.depleted and not world.is_action_depleted(id),"Cannot mine bare-handed")
			actor._select_held_item(idx)
			pick.durability = 0
			await world.handle_world_action(vein,actor)
			check(not vein.depleted and not vein.get_interaction_text(actor).contains("[F]"),
				"A broken pick cannot start an extraction")
			pick.durability = before
			var stand := actor.position
			for reason in ["cancel","walk","stow","death"]:
				actor._select_held_item(idx)
				actor._interact()
				await create_timer(.15).timeout
				check(actor._interact_busy,"Mining is not an instant pickup")
				match reason:
					"cancel": actor.cancel_active_action(false)
					"walk": actor.position += vein.basis.x*.6 # Still within pickup range.
					"stow": actor.clear_hands()
					"death": actor.is_dead = true
				await create_timer(.3).timeout
				check(not actor._interact_busy and not vein.depleted and pick.durability==before \
					and not world.world_actions_by_id.has("north_mine_pile_1"),"Interrupt mining: "+reason)
				actor.position = stand
				actor.is_dead = false
				if actor._interact_busy:
					actor.cancel_active_action(false)
					await process_frame
		actor._select_held_item(idx)
		check(vein.get_interaction_text(actor).contains("[F]"),"Mining prompt with a pick")
		await world.handle_world_action(vein,actor)
		var stack_id := "north_mine_pile_%d"%(i+1)
		var chips: WorldAction = world.world_actions_by_id.get(stack_id)
		check(vein.depleted and world.is_action_depleted(id) and pick.durability<before \
			and chips!=null and world._dropped_items.filter(func(d): return d.id==stack_id).size()==1,
			"Exactly one harvest at "+id)
		if chips:
			actor.camera.look_at(chips.position)
			check(absf(chips.position.y-target.y)<.12 and actor._get_interaction_target()==chips \
				and chips.get_interaction_text(actor).contains("x4") and chips.get_interaction_text(actor).contains("[C]"),
				"Stones land at the miner's feet, not on the ridge")
			await world.handle_world_action_collect(chips,actor)
			check(actor.inventory.get_item_count("Piedra")==start+4*(i+1),"Collect the entire pile: "+id)
	print("MINE faces=",Pass.FACES.size()," stone=",actor.inventory.get_item_count("Piedra")-start," pick=",pick.durability)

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
		var lowest := INF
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
				lowest = minf(lowest,actor.position.y)
				step = maxf(step,absf(p.y-actor.position.y))
				if i==limit-1 or actor.is_dead or actor._is_swimming or step>.4:
					check(false,"%s return=%s stalled at %s -> %s step=%.2f"%[label,returning,p,xz,step])
					Input.action_release("move_forward")
					world.player = previous
					actor.free()
					return
		print("RANGE WALK ",label," return=",returning," m=",total," low=",lowest," high=",highest," step=",step," end=",actor.position)
		if label=="galleries":
			check(absf(lowest-(Pass.MOUTH.y-60))<.11 and absf(highest-Pass.MOUTH.y)<.11 \
				and actor.position.distance_to(MOUTH if returning else Pass.MINE+Pass.DECLINE[-1])<.68,
				"The player descends 60 m and can only return by the entry ramp")
		line.reverse()
	Input.action_release("move_forward")
	world.player = previous
	actor.free()
	await physics_frame
