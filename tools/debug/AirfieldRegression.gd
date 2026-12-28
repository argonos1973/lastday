extends "res://tools/debug/FrontierAccessRegression.gd"
## Exercise the return stairs in both orientations with actual player input.
const Vega = preload("res://scripts/SouthSites.gd")
const Field = Site.Field

func run() -> void:
	var world := await generate_world()
	world.survivor_bot_mgr = null
	check_presentation(world,"airfields")
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	actor.walk_speed = 4.5
	actor.collision_mask = 5
	actor.camera.make_current()
	await physics_frame
	for label in ["LinceControl","VegaControl"]:
		_climb(world,actor,world.get_node(label))
	for label in ["LinceSupply0","LinceSupply1","VegaSupply0","VegaSupply1"]:
		var tent: StaticBody3D = world.get_node(label)
		await physics_frame
		_visit_tent(world,actor,tent)
		var approach := Site.EAST if label.begins_with("Lince") else Vega.FIELD
		await _check_bot_travel(world,approach,tent.position,label,2300)
		await _check_bot_travel(world,tent.position,approach,label+"_return",2300)
	_bot_climb(world,world.get_node("LinceControl"),Site.ORIGIN+Vector3(-36,0,18))
	_bot_climb(world,world.get_node("VegaControl"),Vega.FIELD)
	_bot_stock(world)
	print("AIRFIELD failures=",failures)
	quit(int(failures>0))

func _bot_climb(world: World, tower: StaticBody3D, apron: Vector3) -> void:
	var mgr := TestManager.new()
	world.add_child(mgr)
	mgr.world = world
	mgr.set_process(false)
	var proxy := Node3D.new()
	world.add_child(proxy)
	proxy.position = apron
	var bot := {"bot_id":902,"proxy":proxy,"pos":apron,"rot":0.0,"health":100.0,
		"hunger":90.0,"thirst":90.0,"path":[],"path_idx":0,"path_timer":0.0,
		"stuck_timer":0.0,"_stuck_count":0,"avoid_t":0.0,"avoid_sign":1.0}
	var cabin := tower.to_global(Vector3(0,Field.LEVEL,-3.3))
	check(mgr._explore_pois().any(func(p): return p.kind=="tower" and p.pos.distance_to(cabin)<.1),
		"Control cabin is an exploration destination: "+str(tower.name))
	var space := world.get_world_3d().direct_space_state
	for goal: Vector3 in [cabin,apron]:
		var flights := {}
		var gap := 0.0
		var arrived := Vector3.INF
		for tick in 1600:
			var before := proxy.global_position
			var flat := Vector2(goal.x-before.x,goal.z-before.z).length()
			if flat<4 and arrived==Vector3.INF and mgr._at_exploration_level(before,goal):
				arrived = before
			mgr._move_bot_travel(bot,goal,flat,3.5,6.2,.05)
			var p := proxy.global_position
			var q := tower.to_local(p)
			if q.length_squared()<22*22 and p!=before:
				for height in [.9,1.65]:
					var ray := PhysicsRayQueryParameters3D.create(before+Vector3.UP*height,p+Vector3.UP*height,5)
					check(space.intersect_ray(ray).is_empty(),"No wall or ceiling crossing at "+str(p))
			if q.y>.08 and q.y<Field.LEVEL-.08:
				var surface := world._get_exact_ground_y(p.x,p.z,p.y+.3)
				if absf(p.y-surface)>maxf(.12,gap):
					print("TOWER_GAP ",tower.name," ",p," local=",q," floor=",surface," from=",before)
				gap = maxf(gap,absf(p.y-surface))
				if absf(q.z)<.5:
					flights[floori(q.y/1.9)] = true
			if p.distance_to(goal)<.32:
				break
		print("TOWER_BOT ",tower.name," goal=",goal," at=",proxy.position," flights=",flights.size()," gap=",gap)
		if goal==cabin:
			check(absf(arrived.y-cabin.y)<.12,"The bot reaches the cabin floor before ending its visit: "+str(arrived))
		check(proxy.position.distance_to(goal)<.32 and flights.size()==8 and gap<.12,
			"Bot uses all eight flights without leaving the floor: "+str(tower.name)+" to "+str(goal))
		if proxy.position.distance_to(goal)>=.32:
			print("TOWER_STOP waypoint=",bot.get("_interior_last_waypoint")," block=",bot.get("_last_step_block"))
			break
	proxy.free()
	mgr.free()

func _bot_stock(world: World) -> void:
	var mgr := TestManager.new()
	world.add_child(mgr)
	mgr.world = world
	mgr.set_process(false)
	world.survivor_bot_mgr = mgr
	for i in 2:
		mgr._spawn_bot(mgr.BOT_CONFIGS[i])
		var bot: Dictionary = mgr.bots[901+i]
		var tent: StaticBody3D = world.get_node("LinceSupply0" if i==0 else "VegaSupply0")
		var id := "airfield_lince_arms_loot_m4" if i==0 else "airfield_vega_arms_loot_rifle"
		var item: WorldAction = world.world_actions_by_id[id]
		var target := item.position
		bot.proxy.position = tent.to_global(Vector3.BACK*10)
		bot.pos = bot.proxy.position
		bot.proxy.set_meta("saved_inventory",[])
		mgr._find_nearby_valuable_loot(bot,18.0)
		check(bot._firearm_scan.any(func(gun): return gun.id==id),"Bot can discover "+id)
		var entry: Dictionary = world._dropped_items.filter(func(d): return d.id==id).front()
		bot._s_loot = entry
		mgr._loot_commit_claim(bot)
		for tick in 360:
			if world.is_action_depleted(id):
				break
			if mgr._bot_can_reach_loot(bot.proxy.position,target):
				mgr._tick_loot_pickup(bot,entry,.05)
			else:
				mgr._move_bot_towards(bot,target,3.8,.05,"walk")
		var first: int = mgr._bot_item_count(bot.proxy,entry.name)
		mgr._collect_loot_entry(bot,entry)
		print("ARMOURY ",id," at=",bot.proxy.position," first=",first," target=",target)
		check(first==1 and world.is_action_depleted(id) and mgr._bot_item_count(bot.proxy,entry.name)==1,
			"Bot collects once: "+id)
	world.survivor_bot_mgr = null
	mgr.free()

func _visit_tent(world: World, actor: Walker, tent: StaticBody3D) -> void:
	var entrance := tent.to_global(Vector3.BACK*10)
	actor.position = entrance+Vector3.UP*.04
	actor.velocity = Vector3.ZERO
	_walk(actor,tent.position,tent.name)
	check(world._is_player_in_house(actor.position),"Canvas shelters the aisle")
	var count := 0
	for id: String in world.world_actions_by_id:
		if not id.begins_with("airfield_"):
			continue
		var item: WorldAction = world.world_actions_by_id[id]
		var local := tent.to_local(item.position)
		if local.length()>6:
			continue
		count += 1
		_walk(actor,tent.to_global(Vector3(signf(local.x)*1.26,0,local.z)),id)
		actor.look_at(Vector3(item.position.x,actor.position.y,item.position.z))
		actor.camera.position = Vector3.UP*1.62
		actor.camera.look_at(item.position)
		check(actor._get_interaction_target()==item and InteractionRaycast.has_line_of_sight(actor,item),
			"Pick up "+id+" from the aisle at "+str(actor.position))
		check(world._dropped_items.filter(func(d): return d.id==id and d.get("static_loot",false)).size()==1,
			"Unique persistent slot "+id)
	check(count==6,"Six supplies in "+tent.name+": "+str(count))
	_walk(actor,tent.position,tent.name)
	_walk(actor,entrance,tent.name)

func _climb(world: World, actor: Walker, tower: StaticBody3D) -> void:
	var line := [Vector3(0,0,-9),Vector3(0,0,-3.1)]
	for i in 8:
		var sign := 1 if i%2 == 0 else -1
		# A centre-of-tread probe misses hairline gaps at the landing,
		# especially at Vega's large world coordinates and reversed yaw.
		for end in 2:
			var edge := tower.to_global(Vector3(-1.65*sign,1.9*(i+end),sign*(end*3.7-1.85)))
			for dz in [-.0002,0,.0002]:
				var floor_y := world._get_exact_ground_y(edge.x,edge.z+dz,edge.y+.3)
				check(absf(floor_y-edge.y)<.01,"Continuous stair support at "+str(edge))
		line.append(Vector3(-1.65*sign,1.9*i,-3.06*sign))
		line.append(Vector3(-1.65*sign,1.9*(i+1),3.06*sign))
	var at := Vector3.UP*Field.LEVEL
	line.append_array([at+Vector3(4.54,0,-3.3),at+Vector3(4.54,0,5.2),
		at+Vector3(-4.13,0,5.2),at+Vector3(-4.13,0,-3.52),at+Vector3(0,0,-3.52)])
	actor.position = tower.to_global(line[0])+Vector3.UP*.04
	for returning in [false,true]:
		for point: Vector3 in line.slice(1):
			var before := failures
			_walk(actor,tower.to_global(point),str(tower.name))
			if failures != before:
				print("TOWER obstructor ",actor.get_last_slide_collision().get_collider() if actor.get_slide_collision_count() else null)
				return
			if point.y > 0:
				check(world._is_player_in_house(actor.position),"Indoor stairs and observation room")
				var h := world._get_exact_ground_y(actor.position.x,actor.position.z,actor.position.y+.55)
				check(absf(h-actor.position.y)<.06,"Drops land on the correct landing: "+str(point))
		print("TOWER ",tower.name," return=",returning," actual=",actor.position)
		if not returning:
			var near := tower.to_global(at+Vector3(4.56,0,-5))
			var far := tower.to_global(at+Vector3(4.56,1.65,-10))
			check(world.constrain_shelter_camera(near,far).distance_to(near)<2.5,"Camera stays inside the glass")
			check(not world._is_player_in_house(far),"Apron is not a control room")
		line.reverse()
