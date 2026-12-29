extends "res://tools/debug/FrontierAccessRegression.gd"
## Full-world round trips from the street. A target inside the plan is not
## sufficient: approach it on foot, pick it up once, then leave by the door.
const Plains = preload("res://scripts/SouthSites.gd")
const WesternSites = preload("res://scripts/WestSites.gd")
const Islands = EastCoast.Supplies
const Keeper = Islands.Lighthouse
var trips := 0

func run() -> void:
	var world := await generate_world()
	check_presentation(world,"building stock")
	for vehicle in world.helicopters.values()+world.ground_vehicles.values():
		vehicle.set_physics_process(false)
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	actor.walk_speed = 5.0
	actor.collision_mask = 5
	actor.camera.make_current()
	var mgr := TestManager.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.set_process(false)
	mgr._spawn_bot(mgr.BOT_CONFIGS[0])
	await physics_frame
	if "--shops" in OS.get_cmdline_user_args():
		_shops(world)
		print("SHOP_TRIPS=",trips," failures=",failures)
		quit(int(failures>0))
		return
	for house in world._HOUSE_SHELL_LAYOUT:
		await _residence(world,house[0],house[1],Vector3(house[2],0,house[3]),house[4],house[5],"house_loot_")
	for i in world.SouthValley.HOMES.size():
		var farm: Dictionary = world.SouthValley.HOMES[i]
		await _residence(world,farm.label,farm.id,farm.pos,farm.w,farm.d,"valley_%d_house_" % i)
	for i in Plains.BLOCKS.size():
		var frame: Transform3D = world.get_node("FerreraBlock%d"%i).global_transform
		var start := frame*Vector3(0,0,-13)
		_trip(world,"ferrera_%d_bottle"%i,start)
		var route := [start,frame*Vector3(0,0,0),frame*Vector3(1.65,0,5.5),
			frame*Vector3(13.4,4,5.5),frame*Vector3(13.4,4,2),frame*Vector3(1,4,2),frame*Vector3(1,4,-.35)]
		_trip(world,"frontier_gallery_%d"%i,start,route)
	for i in Plains.BAYS.size():
		var frame: Transform3D = world.get_node("FerreraMill%d"%(i+1)).global_transform
		var start := frame*Vector3(0,0,-15)
		if Plains.BAYS[i]==Plains.MILL:
			_trip(world,"ferrera_forge_bottle",start)
		else:
			_trip(world,"frontier_mill_%d"%i,start,[start,frame.origin,frame*Vector3(-8.15,0,-1.7)])
	for i in Site.DEPOTS.size():
		var bay: Vector2 = Site.DEPOTS[i]
		var store := Site.ORIGIN+Vector3(bay.x,0,bay.y)
		var guard := Site.ORIGIN+Site.guard(Site.JUNCTIONS[i])
		_trip(world,"frontier_lince_guard_%d"%i,guard+Vector3(4,0,7),[guard+Vector3.BACK*7,guard])
		_trip(world,"frontier_lince_store_%d"%i,store+Vector3(-4,0,7),
			[store+Vector3.BACK*7,store,store+Vector3(3.42,0,.4)])
	for i in Site.PADS.size():
		var p := Site.pad(i)+Vector3.BACK*Site.HANGAR_Z
		_trip(world,"frontier_lince_bay_%d"%i,p+Vector3(7,0,-21),
			[p+Vector3.FORWARD*19,p,p+Vector3(10.79,0,4.26)])
	for i in Plains.HANGARS.size():
		var p := Plains.hangar_at(i)
		_trip(world,"frontier_vega_bay_%d"%i,p+Vector3(9,0,21),
			[p+Vector3.BACK*19,p,p+Vector3(-10.79,0,-4.26)])
	_trip(world,"frontier_lince_control",Site.CONTROL+Vector3.FORWARD*10)
	_trip(world,"frontier_vega_control",Plains.TOWER+Vector3.BACK*10)
	_trip(world,"lince_bottle",Site.ORIGIN+Vector3(Site.GARAGE.x,0,20))
	_trip(world,"vega_terminal_bottle",Plains.TERMINAL+Vector3.FORWARD*18)
	_trip(world,"vega_crew_bottle",Plains.BARRACKS+Vector3.FORWARD*11)
	for i in Plains.KEYS.size():
		_trip(world,"south_"+Plains.KEYS[i]+"_bottle",Plains.hut(i)+Vector3(5,0,-9))
	for i in Pass.High.BENCHES.size():
		_trip(world,"sierra_%d_bottle"%(i+1),Pass.High.BENCHES[i])
	_trip(world,"observatory_bottle",Pass.High.OBSERVATORY+Vector3(6,0,-15))
	var tower := world.get_node("HighMountainZone/GreenMountainCommsTower") as Node3D
	# This fixture runs on the dedicated map. Its identical height grid is
	# on the aircraft layer: ordinary server walkers sample it analytically.
	actor.collision_mask |= HighMountainZone.Ridge.AIRCRAFT_LAYER
	for spec: Dictionary in HighMountainZone.TOWER_ROOMS:
		var room := tower.get_node(spec.id+"Fittings") as StaticBody3D
		var start := room.to_global(Vector3(0,0,5))
		check(not world._is_player_in_house(start) and not world._is_player_in_house(room.to_global(Vector3.UP*3.48)),
			"Outside and roof are exposed: "+spec.id)
		_trip(world,"frontier_"+spec.stock,start,[start,room.to_global(Vector3(0,0,.35))])
	actor.collision_mask &= ~HighMountainZone.Ridge.AIRCRAFT_LAYER
	for i in Islands.OUTER.size():
		_trip(world,"coast_"+Islands.KEYS[i]+"_bottle",Islands.hut(i)+Vector3(4,0,-9))
	for key: String in ["Botica","Ermita","Horno","Olmo","Venta"]:
		_trip(world,"tejeras_"+key.to_lower()+"_bottle",Plains.Roads.TEJERAS)
	_trip(world,"coast_lighthouse_loot_0",Keeper.origin()+Keeper.HUT_SHIFT+Vector3(-7,0,10))
	var climb: Array = [Keeper.origin()+Vector3(-4.5,0,6.3)]+Keeper.stair_route().points
	_trip(world,"frontier_lighthouse",climb[0],climb)
	var house: Vector3 = world.get_node("NorthHouseCollision").position
	var porch := house+Vector3(-1.95,0,8.25)
	porch.y = world._get_ground_height(porch)
	_trip(world,"frontier_north_house",porch,[porch,house+Vector3(-1.95,.5,5.38),
		house+Vector3(-1.95,.61,2.9),house+Vector3(0,.61,1.1)])
	for lake in [[NorthSites.HUT_POS,NorthSites.HUT_YAW,"north_refuge_axe"],[world.HIKING_HUT_POS,270,"hut_food"]]:
		var center: Vector3 = lake[0]
		var start := center+Vector3.LEFT.rotated(Vector3.UP,deg_to_rad(lake[1]))*6
		center.y = world._get_ground_height(center)
		start.y = world._get_ground_height(start)
		_trip(world,lake[2],start,[start,center])
	for key: String in ["Mill","Power","Landing","Hall"]:
		var site: Vector3 = WesternSites.PLACES[key]
		var approach := site+Vector3.LEFT*15 if key=="Landing" else site
		var goal := world.world_actions_by_id["west_"+key+"_food"].position as Vector3
		var aisle := Vector3(goal.x,site.y+.04,goal.z+1.15)
		var route := [approach,aisle]
		if key=="Hall":
			route = [site+Vector3.RIGHT*25,site+Vector3.RIGHT*8,aisle]
		_trip(world,"west_"+key+"_food",route[0],route)
	print("FRONTIER_LOOT trips=",trips," failures=",failures)
	quit(int(failures>0))

func _shops(world: World) -> void:
	var actor: Walker = world.player
	var stock := []
	var profiles := {}
	for i in Plains.BLOCKS.size():
		var frame: Transform3D = world.get_node("FerreraBlock%d"%i).global_transform
		var keys := []
		var labels := {}
		for id: String in world.world_actions_by_id:
			if not (id.begins_with("ferrera_%d_"%i) or id=="frontier_gallery_%d"%i):
				continue
			var item: WorldAction = world.world_actions_by_id[id]
			var p: Vector3 = item.get_meta(&"bot_approach")
			actor.position = p+Vector3.UP*.03
			actor.look_at(Vector3(item.position.x,actor.position.y,item.position.z))
			actor.camera.position = Vector3.UP*1.62
			actor.camera.look_at(item.position)
			# Exercise the reticle before looting neighbouring items on stacked shelves.
			var target = actor._get_interaction_target()
			check(world._can_reach_supply(actor,item) and target==item,
				"Aisle: %s aimed at %s"%[id,target.name if target else "nothing"])
			check(world._is_site_supply(id),"Authoritative claim: "+id)
			labels[item.get_meta("item_name")] = true
			keys.append(id)
			stock.append([id,frame*Vector3(0,0,-13)])
		var unique := labels.keys()
		unique.sort()
		check(not profiles.has(unique),"Duplicate shop contents: "+str(unique))
		profiles[unique] = true
		if i == 0:
			check(keys.size()>=20 and labels.has("Botella de agua llena") and labels.has("Lata de atun")
				and labels.has("Lata de guiso"),"Economato pantry")
		elif i == 1:
			check(keys.size()>=10 and labels.has("Vendaje") and labels.has("Venda"),"Dispensary treatment stations")
		else:
			check(keys.size()>=4,"Empty block %d"%i)
	for entry in stock:
		_trip(world,entry[0],entry[1])

func _residence(world: World, label: String, key: String, center: Vector3, w: float, d: float, prefix: String) -> void:
	var room := Rect2(-w*.5,-d*.5,w,d)
	var fittings := world.VillageArchitecture.loot_obstacles(key)
	var target := ""
	var farthest := INF
	for item: Dictionary in world._dropped_items:
		if not str(item.id).begins_with(prefix):
			continue
		var local: Vector3 = world.world_actions_by_id[item.id].position-center
		if not room.has_point(Vector2(local.x,local.z)):
			continue
		check(not world._house_furniture_blocks(local,fittings),"%s under furniture in %s" % [item.id,key])
		if local.z < farthest:
			target = item.id
			farthest = local.z
	check(not target.is_empty(),"No supplies in "+key)
	if not target.is_empty():
		var door: Door = world.get_node(label+" Door")
		await _trip(world,target,center+Vector3.BACK*(d*.5+3.7),[],door)
		check(door.is_open,"Bot used the front door of "+key)

func _trip(world: World, id: String, start: Vector3, route := [], door: Door = null) -> void:
	var action: WorldAction = world.world_actions_by_id.get(id)
	check(is_instance_valid(action),"Missing "+id)
	if not is_instance_valid(action):
		return
	var target := action.position
	var entries := world._dropped_items.filter(func(d): return d.id==id and d.get("static_loot",false))
	check(entries.size()==1 and world._is_player_in_house(target),"Unique indoor supply "+id)
	if entries.size()!=1:
		return
	if not route.is_empty():
		_player_visit(world,action,route)
	var actor: Walker = world.player
	actor.position = Vector3.UP*500
	var mgr: SurvivorBotManager = world.survivor_bot_mgr
	var bot: Dictionary = mgr.bots[901].duplicate(true)
	var proxy: Node3D = bot.proxy
	start.y = world._get_ground_height(start)
	proxy.position = start
	proxy.set_meta("saved_pos",start)
	proxy.set_meta("saved_inventory",[])
	bot.pos = start
	bot._s_loot = entries[0]
	var name: String = entries[0].name
	var initial := _owned(mgr,bot,name)
	mgr._loot_commit_claim(bot)
	var space := world.get_world_3d().direct_space_state
	for returning in [false,true]:
		var goal := start if returning else mgr._loot_approach(id,target)
		for tick in (1150 if id.ends_with("_control") else 500):
			var before := proxy.position
			if returning:
				if before.distance_to(start)<.7:
					break
			elif mgr._bot_can_reach_loot(before,target):
				check(world._is_player_in_house(before) and world._can_reach_supply(proxy,action),
					"Bot in reach inside "+id+" at "+str(before))
				for frame in 36:
					mgr._tick_loot_pickup(bot,entries[0],.05)
					if world.is_action_depleted(id):
						break
				var quantity := _owned(mgr,bot,name)
				if world.is_action_depleted(id):
					mgr._collect_loot_entry(bot,entries[0])
				check(world.is_action_depleted(id) and quantity-initial==entries[0].qty
					and _owned(mgr,bot,name)==quantity,"Single pickup %s (%s x%d) at %s"%[id,name,quantity,before])
				break
			mgr._move_bot_towards(bot,goal,3.8,.05,"walk")
			# Picking up by the sill can reverse a crossing. The normal
			# hesitation uses the real clock, not the simulated movement delta.
			if door and bot.has("_door_portal_hold"):
				await physics_frame
			if door and door._tween and door._tween.is_running():
				door._tween.custom_step(.05)
				# The entire return trip is simulated within one physics frame.
				door.force_update_transform()
			if before==proxy.position:
				continue
			var top := Vector3.UP*1.25
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(before+top,proxy.position+top,5))
			if not hit.is_empty() or absf(before.y-proxy.position.y)>.4:
				check(false,"Bot crossed geometry %s: %s -> %s %s"%[id,before,proxy.position,hit.get("collider")])
				return
		if (returning and proxy.position.distance_to(start)>=.7) or (not returning and not world.is_action_depleted(id)):
			check(false,"%s %s at %s goal=%s step=%s block=%s"%[id,"out" if returning else "in",
				proxy.position,goal,bot.get("_interior_last_waypoint"),bot.get("_last_step_block",{})])
			return
	trips += 1

func _owned(mgr: SurvivorBotManager, bot: Dictionary, item: String) -> int:
	# Equipping the headlamp moves it out of the backpack.
	return mgr._bot_item_count(bot.proxy,item)+str(bot.clothing).split(",").count(item)

func _player_visit(world: World, action: WorldAction, route: Array) -> void:
	var actor: Walker = world.player
	var id := action.action_id
	actor.position = route[0]+Vector3.UP*.05
	actor.velocity = Vector3.ZERO
	var before := failures
	for p: Vector3 in route.slice(1):
		_walk(actor,p,id)
		if before!=failures:
			return
	actor.look_at(Vector3(action.position.x,actor.position.y,action.position.z))
	actor.camera.position = Vector3.UP*1.62
	actor.camera.look_at(action.position)
	check(world._is_player_in_house(actor.position) and world._can_reach_supply(actor,action)
		and actor._get_interaction_target()==action,"Player can pick up "+id+" at "+str(actor.position))
	for i in range(route.size()-2,-1,-1):
		_walk(actor,route[i],id)
		if before!=failures:
			return
