extends "res://tools/debug/NorthValleyRegression.gd"
## The centreline can be wet even when one edge hangs over an empty cut.
## Test the actual water mesh rows against the first physical surface below.
const Course = preload("res://scripts/RiverCourse.gd")
const TestManager = preload("res://tools/debug/HelicopterBasesRegression.gd").LocalManager
const Hands = preload("res://scripts/PlayerHands.gd")

var refills := 0
var farthest_sip := 0.0
var closest_pass := INF

func run() -> void:
	var world := await generate_world()
	check_presentation(world,"riverbanks")
	_contact(world)
	_shrubs(world)
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	var standing_radius: float = actor._collision_shape.shape.radius
	actor.is_prone = true
	actor._update_crouch_collision()
	actor.is_prone = false
	actor._update_crouch_collision()
	check(is_equal_approx(actor._collision_shape.shape.radius,standing_radius),"Standing restores the full body width")
	actor.stats.set_process(false)
	actor.hands = Hands.new()
	actor.add_child(actor.hands)
	var manager := TestManager.new()
	world.add_child(manager)
	manager.set_process(false)
	manager.world = world
	world.survivor_bot_mgr = manager
	manager._spawn_bot(manager.BOT_CONFIGS[0])
	var bot: Dictionary = manager.bots[901]
	# Test water access, not the unarmed bot's retreat from an enemy.
	manager._set_bot_faction(bot,"friendly")
	await physics_frame
	var accesses := []
	var bot_refills := 0
	for station in NorthRiver.BANK_OPENINGS+[1252,1392]:
		for s: Dictionary in NorthRiver.segments():
			if station > s.along_b:
				continue
			var t := inverse_lerp(s.along_a,s.along_b,station)
			var p: Vector3 = s.a.lerp(s.b,t)
			var wing: Vector2 = (s.normal_a*s.wa).lerp(s.normal_b*s.wb,t)
			for side: int in [-1,1]:
				var edge := Vector3(wing.x,0,wing.y)*side
				var dir := edge.normalized()
				var start := p+dir*1.35
				start.y = world._get_ground_height(start)+.03
				var label := str(station)+"/"+str(side)
				await _exit(world,actor,bot,start,dir,label)
				# Keep the player's capsule on the bank for the second user.
				bot_refills += int(_bot_sip(world,bot,p+edge,dir,label,actor))
				accesses.append({"edge":p+edge,"dir":dir,"label":label})
			break
	check(refills == 2*(NorthRiver.BANK_OPENINGS.size()+2),"Full bottles on both sides of each reach")
	check(bot_refills == refills,"Thirsty bots can use the same banks as the player")
	world.player = null
	actor.free()
	await physics_frame
	_shared_bank(world,bot,accesses)
	world.free()
	await process_frame
	print("NORTH_BANKS refills=",refills," bot_refills=",bot_refills," max_bank_m=",farthest_sip," min_gap_m=",closest_pass," failures=",failures)
	quit(int(failures != 0))

func _shared_bank(world: World, bot: Dictionary, accesses: Array) -> void:
	var solo := 0
	for access: Dictionary in accesses:
		solo += int(_bot_sip(world,bot,access.edge,access.dir,"solo "+access.label))
	print("NORTH_SHARED solo refills=",solo," total=",accesses.size())
	check(solo == accesses.size(),"Autonomous refills without a player")
	# Dedicated players and bots are plain Node3Ds, not CharacterBody3Ds.
	var proxy: Node3D = bot.proxy
	var banks := NorthRiver.drinking_banks()
	var stand := banks[-2]
	var inward := stand.direction_to(banks[-1])
	var feet := stand-inward*1.7
	feet.y = world._get_ground_height(feet)-GameConst.CHARACTER_FOOT_CLEARANCE
	proxy.global_position = feet
	stand.y = world._get_ground_height(stand)-GameConst.CHARACTER_FOOT_CLEARANCE
	var direct := feet+inward*3.4
	direct.y = world.get_river_surface_y_at(direct)
	check(world._can_draw_north_water(proxy,direct),"Clear water in front of a lone survivor")
	world._spawn_server_proxy(71,stand)
	var other: Node3D = world.server_proxies[71]
	other.set_meta("client_id","bank_test")
	world.net.players[71] = {"pos":stand+Vector3.RIGHT*6}
	world._update_server_proxies(.05)
	check(world._can_draw_north_water(proxy,direct),"Loading players do not reserve a bank")
	other.set_meta("client_live",true)
	other.set_meta("reconnecting",false)
	world._update_server_proxies(.05)
	check(other.global_position == world.net.players[71].pos and world._can_draw_north_water(proxy,direct),
		"A player away from the bank does not block it")
	world.net.players[71].pos = stand
	world._update_server_proxies(.05)
	check(not world._can_draw_north_water(proxy,direct),"Cannot reach through a remote player")
	check(world.bot_reaches_north_water(proxy),"Use the free water next to the remote player")
	_occupied_accesses(world,bot,accesses,other,"remote")
	proxy.global_position = feet
	world.net.players[71].pos = stand
	world._update_server_proxies(.05)
	world._on_remote_player_disconnected(71)
	check(world.proxy_by_client_id.get("bank_test") == other and world._can_draw_north_water(proxy,direct),
		"The parked body of a disconnected player no longer reserves the bank")
	world.net.players.erase(71)
	var mgr: SurvivorBotManager = world.survivor_bot_mgr
	mgr._spawn_bot(mgr.BOT_CONFIGS[1])
	var ally: Dictionary = mgr.bots[902]
	mgr._set_bot_faction(ally,"friendly")
	ally.proxy.global_position = stand
	check(not world._can_draw_north_water(proxy,direct),"Cannot reach through another survivor bot")
	check(world.bot_reaches_north_water(proxy),"Use the free water next to the other bot")
	_occupied_accesses(world,bot,accesses,ally.proxy,"ally")

func _occupied_accesses(world: World, bot: Dictionary, accesses: Array, other: Node3D, role: String) -> void:
	var filled := 0
	# Occupy the stand itself, then stand in the middle of the approach.
	for setback: float in [NorthRiver.DRINK_SETBACK,1.25]:
		for access: Dictionary in accesses:
			var p: Vector3 = access.edge + access.dir*setback
			p.y = world._get_ground_height(p)-GameConst.CHARACTER_FOOT_CLEARANCE
			if other.get_meta("is_ai_bot",false):
				other.global_position = p
			else:
				world.net.players[71].pos = p
				world._update_server_proxies(.05)
			var label := "%s %s %.2f" % [role,access.label,setback]
			filled += int(_bot_sip(world,bot,access.edge,access.dir,label,other))
	print("NORTH_SHARED ",role," refills=",filled," total=",accesses.size()*2)
	check(filled == accesses.size()*2,"Autonomous refills beside "+role)

func _contact(world: World) -> void:
	var space := world.get_world_3d().direct_space_state
	var outlets := Course.segments().filter(func(s): return s.reach == "outlet")
	var rays := 0
	var errors := []
	var worst := 0.0
	var gap := -INF
	var exposed := Vector3.INF
	for s: Dictionary in NorthRiver.segments():
		# The smallest uncovered triangle at a fork can be < 10 cm long.
		var count := ceili(Vector2(s.axis).length()*(20.0 if s.b.z > -270 else 2.0))
		for i in count:
			var f := float(i)/count
			var center: Vector3 = s.a.lerp(s.b,f)
			var wing: Vector2 = (s.normal_a*s.wa).lerp(s.normal_b*s.wb,f)
			for side: int in [-1,1]:
				var outer := Vector3(wing.x,0,wing.y)*side
				var previous := NAN
				for offset: float in [-2.0,-1.0,0.0,1.0,2.0,3.0,6.0]:
					var p: Vector3 = center+outer+outer.normalized()*offset
					var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*5,p-Vector3.UP*8,1)
					var hit := space.intersect_ray(ray)
					# A fruit pickup has its own trunk, not another ground slab.
					if hit and hit.collider is WorldAction and hit.collider.action_type == "pick_fruit":
						ray.exclude = [hit.rid]
						hit = space.intersect_ray(ray)
					rays += 1
					if hit.is_empty():
						errors.append([p,"missing"])
						continue
					var floor_y: float = hit.position.y
					var error := absf(floor_y-world._get_ground_height(p))
					worst = maxf(worst,error)
					if error > .015 and errors.size() < 6:
						errors.append([p,"floor",error,hit.collider.name])
					if offset < 0.0:
						var depth := world.get_river_depth_at(p)
						if depth > .02 and absf(world.get_river_surface_y_at(p)-depth-floor_y) > .035 and errors.size() < 6:
							errors.append([p,"unsupported water",depth,floor_y])
					if p.z < -270 and offset <= 3 and not is_nan(previous) and absf(floor_y-previous) > .85 and errors.size() < 6:
						errors.append([p,"step",previous,floor_y])
					previous = floor_y
					if offset != 0.0:
						continue
					# At the two junctions the edge lies inside the other water
					# body. Raising that floor would dam the lake or the outlet.
					if North.in_lake(p.x,p.z):
						continue
					if p.z > -270 and outlets.any(func(other): return Course.sample(other,Vector2(p.x,p.z)).z < 0):
						continue
					if p.y-floor_y > gap:
						gap = p.y-floor_y
						exposed = p
	print("NORTH_CONTACT rays=",rays," exposed_gap=",maxf(0.0,gap)," at=",exposed," support_error=",worst," details=",errors.slice(0,6))
	check(errors.is_empty() and gap <= .001,"Both river edges meet the collision survey")

func _shrubs(world: World) -> void:
	var bad := []
	for site in world.north_terrain.willows:
		var id := "fell_bush_river_%d_%d" % [roundi(site.x*10),roundi(site.z*10)]
		var action: WorldAction = world.world_actions_by_id.get(id)
		if action == null or world.get_river_depth_at(action.position) > 0.0 \
				or absf(action.position.y-world._get_ground_height(action.position)) > .025:
			bad.append([id,site])
	print("NORTH_WILLOWS count=",world.north_terrain.willows.size()," misplaced=",bad.size())
	check(not world.north_terrain.willows.is_empty() and bad.is_empty(),"Dry harvestable willows: "+str(bad.slice(0,3)))

func _exit(world: World, actor: Walker, bot: Dictionary, start: Vector3, dir: Vector3, label: String) -> void:
	await physics_frame
	actor.position = start
	actor.velocity = Vector3.ZERO
	actor.rotation.y = atan2(-dir.x,-dir.z)
	actor._sample_wading_depth(1)
	var wet: bool = actor.is_in_water
	Input.action_press("move_forward")
	for i in 280:
		actor._physics_process_impl(1.0/60)
		if actor.is_on_floor() and not actor.is_in_water and world.get_river_depth_at(actor.position) <= .005:
			break
	Input.action_release("move_forward")
	var bank := actor.position
	var dry := wet and actor.is_on_floor() and not actor.is_in_water and world.get_river_depth_at(bank) <= .005 \
		and (bank-start).dot(dir) > .8
	check(dry,"Cannot walk out "+label+" at "+str(bank))
	actor.rotation.y = atan2(dir.x,dir.z)
	var sip := bank-dir*1.9
	sip.y = world.get_river_surface_y_at(sip)
	actor._update_walk_motion(.1,0)
	actor.camera.look_at(sip)
	var action := actor._get_interaction_target() as WorldAction
	var drink := action != null and action.action_type == "drink_water" and action.water_interaction_error(actor).is_empty()
	check(drink,"No reachable drink "+label+" at "+str(bank))
	if drink:
		check(action == world._west_drink and action.position.distance_to(sip) < .2 \
			and world.get_river_depth_at(action.position) > .02 and (bank-action.position).dot(dir) > 0,
			"Use the actual surface under the reticle "+label+" at "+str(sip)+" got "+str(action.position))
		actor.rotation.y += PI
		check(not world._water_action_error(action,actor).is_empty(),"Looking away interrupts the sip "+label)
		actor.rotation.y -= PI
		actor.stats.thirst = 20
		action.interact(actor)
		world._tick_drink_hold(1)
		check(actor.stats.thirst > 20,"Drink must restore thirst "+label)
		actor.cancel_active_action()
		var bottle = Fixtures.ItemScript.create("Botella de plastico","resource",.05)
		actor.inventory.items = [bottle]
		actor._select_held_item(0)
		await world.handle_world_action(action,actor)
		var filled: bool = actor.get_held_item() == bottle and bottle.item_name == "Botella de agua llena" and bottle.durability == 100
		check(filled,"Refill the held bottle at "+label)
		refills += int(filled)
		actor.clear_hands()
		await physics_frame
	var mgr: SurvivorBotManager = world.survivor_bot_mgr
	bot.proxy.global_position = start
	bot.pos = start
	bot.path = []
	bot.path_timer = 0.0
	bot.erase("_water_escape")
	bot.erase("_mdir")
	bot.erase("_last_step_block")
	var goal := bank+dir*1.8
	goal.y = world._get_ground_height(goal)
	check(not world.bot_reaches_north_water(bot.proxy),"Leave the water before refilling "+label)
	var trapped := North.in_passage(start) and not North.ford_at(start)
	if trapped:
		check(world.is_bot_blocked_at(start),"Normal navigation cannot enter this reach "+label)
		var source := mgr._nearest_water_pos(goal)
		check(source.distance_to(goal) < 4.0 and world.get_river_depth_at(source) <= .02,
			"Drinking spot on the same bank "+label+" instead of "+str(source))
	for tick in 160:
		var pos: Vector3 = bot.proxy.global_position
		if world.get_river_depth_at(pos) <= .02:
			break
		if trapped:
			mgr._tick_bot(bot,.05)
		else:
			bot._act = "explore"
			mgr._move_bot_towards(bot,goal,3.8,.05,"walk")
	var end: Vector3 = bot.proxy.global_position
	var out := (end-start).dot(dir) > .5 and world.get_river_depth_at(end) <= .02
	print("NORTH_EXIT ",label," player=",dry," drink=",drink," bot=",out," depth=",world.get_river_depth_at(start))
	check(out,"Bot trapped "+label+" at "+str(end)+" "+str(bot.get("_last_step_block",{})))

func _bot_sip(world: World, bot: Dictionary, edge: Vector3, dir: Vector3, label: String, other: Node3D = null) -> bool:
	var mgr: SurvivorBotManager = world.survivor_bot_mgr
	var start := edge+dir*5
	start.y = world._get_ground_height(start)
	bot.pos = start
	bot.proxy.global_position = start
	bot.proxy.set_meta("saved_inventory",[Fixtures.ItemScript.create("Botella de plastico","misc",.1).to_dict()])
	bot.thirst = 12
	bot.vstats.thirst = 12
	bot.vstats.body_temperature = 36.6
	bot.path = []
	bot.path_timer = 0.0
	bot.drink_at = Vector3.INF
	bot.drink_scan = 0.0
	bot.drinking_timer = 0.0
	bot.erase("_mdir")
	bot.erase("_bad_water")
	bot.erase("_water_escape")
	check(not world.bot_reaches_north_water(bot.proxy),"Cannot refill from five metres away "+label)
	var kept_dry := true
	var occupied := Vector2(other.global_position.x,other.global_position.z) if other != null else Vector2.INF
	var previous := Vector2(start.x,start.z)
	var gap := INF
	for tick in 200:
		mgr._tick_bot(bot,.05)
		if other != null:
			var now := Vector2(bot.proxy.global_position.x,bot.proxy.global_position.z)
			var closest := Geometry2D.get_closest_point_to_segment(occupied,previous,now)
			gap = minf(gap,closest.distance_to(occupied))
			previous = now
		if tick == 0:
			var goal: Vector3 = bot.drink_at
			check(goal.is_finite() and goal.distance_to(edge) < GameConst.INTERACTION_DISTANCE \
				and (goal-edge).dot(dir) >= 0 and world.get_river_depth_at(goal) <= .02,
				"Select a dry stand on this bank "+label+" goal="+str(goal))
		if bot.drinking_timer > 0:
			kept_dry = kept_dry and world.get_river_depth_at(bot.proxy.global_position) <= .02
		if bot.thirst > 60:
			break
	# Measure against the rendered bank, not the bot's chosen waypoint.
	var feet: Vector3 = bot.proxy.global_position
	var flat := Vector2(feet.x,feet.z)
	var section := NorthRiver.sample(flat)
	if section.is_empty():
		check(false,"Bot left the river "+label+" feet="+str(feet))
		return false
	var actual := NorthRiver.nearest_bank(section.section,flat)
	var distance := flat.distance_to(Vector2(actual.x,actual.z))
	farthest_sip = maxf(farthest_sip,distance)
	closest_pass = minf(closest_pass,gap)
	check(gap >= GameConst.CHARACTER_RADIUS*2,"Walk around the occupant "+label+" gap="+str(gap))
	var inventory: Array = bot.proxy.get_meta("saved_inventory",[])
	var filled: bool = bot.thirst > 60 and mgr._bot_has_drink(bot.proxy) and inventory.size() == 1 \
		and inventory[0].name == "Botella de agua llena" and inventory[0].quantity == 1
	var close: bool = kept_dry and (feet-edge).dot(dir) >= 0 and distance <= GameConst.INTERACTION_DISTANCE \
		and absf(world._get_ground_height(feet)-actual.y) <= GameConst.WATERLINE_CLEARANCE and world.get_river_depth_at(feet) <= .02
	check(filled and close,"Dry bot refill "+label+" feet="+str(feet)+" edge="+str(edge)+" filled="+str(filled))
	return filled and close
