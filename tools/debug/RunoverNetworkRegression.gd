extends "res://tools/debug/SailboatRegression.gd"
## --net-server, then --net-client and --net-client --walker. Repeat all
## three with --websocket. The pedestrian reconnects after each hit.
const Truck = preload("res://scripts/Humvee.gd")
const Manager = preload("res://tools/debug/HelicopterBasesRegression.gd").LocalManager
const BOT := 901
const PAD := Vector3(34,.02,43)
const DOOR := PAD+Vector3(-2.56,.02,-.84)
const FOOT := PAD+Vector3.FORWARD*5.5

class RoadWorld extends Fixtures.TestWorld:
	var hits: Array = []
	var injuries: Array = []
	var deaths: Array = []
	var notice := ""
	func _net_player_hit_event(id: int, kind: String, pos: Vector3) -> void:
		hits.append([id,kind,pos])
		super(id,kind,pos)
	func _net_apply_damage(amount: float, weapon: String = "") -> void:
		# Cross an in-flight, pre-impact inventory and exit position with the
		# server hit. Disconnect before the next periodic update can repair it.
		var inv := [Item.create("Trapos","resource",.05,4).to_dict()]
		net.sync_player_inventory.rpc_id(1,inv,player.stats.health,90,95,"","","",-1,false,true,0,
			false,false,{"stats_extra":{"bleeding":0.0,"sleep":67.0}})
		net.final_player_state.rpc_id(1,player.position,0.0,"idle","","","",false,true)
		injuries.append([weapon,amount])
		super(amount,weapon)
	func _net_player_death_broadcast(id: int, pos: Vector3, rot: float, cause: String = "") -> void:
		deaths.append([id,cause])
		super(id,pos,rot,cause)
	func _on_player_died() -> void:
		game_over = true
		notice = _death_notice_text()
		net.notify_death.rpc_id(1)
	func _send_character_appearance() -> void: pass
	func _delayed_send_saved_appearance(_peer_id: int, _cid: String) -> void: pass

var world: RoadWorld
var net
var truck: Truck
var walker := 0
var returning := 0
var respawned := 0
var landing := Vector3.INF
var health := 0.0
var wound := 0.0
var impacts := 0

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := "--net-server" in args
	var pedestrian := "--walker" in args
	net = root.get_node("NetworkManager")
	net.close_connection()
	net.set_process(false)
	for visit in (3 if pedestrian else 1):
		await _session(host,pedestrian,visit)
		if errors: break
	print("RUNOVER_NETWORK_ERRORS=",errors)
	quit(int(errors>0))

func _session(host: bool, pedestrian: bool, visit: int) -> void:
	world = RoadWorld.new()
	world.name = "Main"
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	world.net = net
	world._mp_session = true
	var api := world.multiplayer
	for event in ["peer_connected","peer_disconnected","connected_to_server","server_disconnected","connection_failed"]:
		for connection in api.get_signal_connection_list(event):
			api.disconnect(event,connection.callable)
	net.is_host = host
	net.is_connected = host
	net.is_dedicated_server = host
	net.world_ready = host
	world._create_invisible_collision_box("Road",PAD+Vector3.DOWN,Vector3(90,1,90))
	world._register_vehicle(Truck.new(),world.ground_vehicles,"humvee_1",PAD,0)
	truck = world.ground_vehicles.humvee_1
	truck.set_physics_process(false)
	truck.impacted.connect(func(_strength): impacts+=1)
	if host:
		api.peer_connected.connect(_arrive)
		api.peer_disconnected.connect(net._on_peer_disconnected)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
	else:
		world.player = Fixtures.TestPlayer.new()
		world.add_child(world.player)
		world.player.position = FOOT if pedestrian else DOOR
		world.player.inventory.name = "Inventory"
	var err := _open_connection(net,host)
	check(err==OK,"ENet loopback transport")
	if err==OK:
		api.multiplayer_peer = net.peer
		if host:
			await _serve()
		else:
			await _visit(pedestrian,visit)
	world._scene_quitting = true
	world._quit_final_sent = true
	net.close_connection()
	world.queue_free()
	await create_timer(.6).timeout

func _arrive(id: int) -> void:
	var cid := "road-%d"%(walker if landing.is_finite() else id)
	net.players[id] = {"pos":PAD,"anim":"idle","name":"Conductor","client_id":cid,"last_seen":Time.get_ticks_msec()}
	if returning:
		var saved: Dictionary = world._collect_server_players()[cid]
		check(saved.dead and saved.health==0 and saved.inventory.is_empty() and net.players[returning].anim=="dead_runover",
			"Death and empty inventory persist after the pedestrian leaves")
		net.players.erase(returning)
		check(not world._match_proxy_to_client(id,cid),"The next connection cannot reclaim the corpse")
		respawned = id
	elif landing.is_finite():
		net.players.erase(walker)
		check(world._match_proxy_to_client(id,cid),"Reclaim the same wounded character")
		returning = id
	else:
		world._spawn_server_proxy(id,PAD)
		var proxy: Node3D = world.server_proxies[id]
		proxy.set_meta("client_id",cid)
		proxy.set_meta("reconnecting",false)
		proxy.set_meta("saved_inventory",[Item.create("Trapos","resource",.05,3).to_dict()])

func _pass(speed: float) -> void:
	truck.velocity = Vector3.FORWARD*speed
	truck.landed = false
	for i in 45:
		truck.simulate(DT)
		truck._sync_riders()
	truck._broadcast(true)

func _serve() -> void:
	print("RUNOVER_READY")
	if not await wait_for(func(): return truck._subscribers.size()==2 and world.server_proxies.values().all(
			func(p): return p.get_meta("client_live")),45,"Two subscribers on foot"): return
	world._update_server_proxies(0)
	var driver := 0
	for id in truck._subscribers:
		if world.server_proxies[id].position.distance_to(DOOR)<.05:
			driver = id
		else:
			walker = id
	if not driver or not walker or not truck.try_board(driver):
		check(false,"Driver at the door and pedestrian in front")
		return
	var target: Node3D = world.server_proxies[walker]
	net.sync_player_state.rpc_id(driver,walker,FOOT,0.0,"idle","","","")
	if not await wait_for(func(): return truck._controls.x>.5,10,"Driver submits steering, not damage"): return
	await create_timer(.2).timeout
	check(target.get_meta("proxy_health")==100.0 and impacts==0,"Reject client-supplied run-over")
	var mgr := Manager.new()
	world.add_child(mgr)
	world.survivor_bot_mgr = mgr
	mgr.world = world
	mgr.set_process(false)
	mgr._spawn_bot(mgr.BOT_CONFIGS[0])
	var bot: Dictionary = mgr.bots[BOT]
	bot.pos = FOOT+Vector3.LEFT*.95
	bot.proxy.position = bot.pos
	mgr._broadcast_bots()
	_pass(8.0)
	landing = target.position
	health = target.get_meta("proxy_health")
	wound = target.get_meta("saved_extra",{}).get("stats_extra",{}).get("bleeding",0)
	check(health>0 and health<80 and wound>0 and absf(landing.x-FOOT.x)>2 and impacts==1,
		"One nonfatal contact, saved bleeding and clear landing")
	check(bot.health==health and bot.pos.x<FOOT.x-2 and bot.vstats.bleeding>0,
		"Both survivors hit by the same bumper, deflected to opposite sides")
	mgr._broadcast_bots()
	if not await wait_for(func(): return not net._awaiting_road_hit(walker) and target.get_meta("saved_inventory")[0].quantity==4,
			2,"Accept the last inventory change but not the stale health or position"): return
	if not await wait_for(func(): return returning!=0 and truck._subscribers.has(returning) \
			and target.get_meta("client_live"),45,"Restored pedestrian is back in the world"): return
	world._update_server_proxies(0)
	check(world.server_proxies[returning]==target and target.position.distance_to(landing)<.01 \
		and target.get_meta("saved_health")==health and target.get_meta("saved_inventory")[0].quantity==4 \
		and target.get_meta("saved_extra").stats_extra.sleep==67.0,
		"New connection, same body, position, health and load")
	truck.position = landing+Vector3.BACK*5.5
	bot.pos = landing+Vector3.LEFT*.95
	bot.proxy.position = bot.pos
	mgr._broadcast_bots()
	_pass(17.0)
	if not await wait_for(func(): return respawned!=0 and net.players[respawned].get("offline",false) \
			and truck._subscribers.is_empty(),30,"Both clients finished after respawn"): return
	check(world._dropped_items.size()==1+bot.cfg.starting_clothing.size() \
		and world._dropped_items.any(func(drop): return drop.name=="Trapos" and drop.qty==4) and impacts==2,
		"One permanent death, one stack, no duplicated notify_death")
	check(bot.proxy.get_meta("proxy_dead") and mgr._memory[BOT].last_death_weapon=="runover" \
		and net.players[BOT].anim=="dead_runover",
		"The fatal bot impact also reached persistent combat memory")
	check(not truck._visual and not truck._impact_sound and truck.health==truck.MAX_HEALTH,
		"Dedicated car needs no graphics or impact sound")

func _visit(pedestrian: bool, visit: int) -> void:
	if not await wait_for(func(): return net.peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED,10,"Connected"): return
	net.is_connected = true
	net.connection_succeeded.emit()
	if not await wait_for(func(): return truck.visible,10,"Subscribed"): return
	var id: int = net.get_my_id()
	var actor: PlayerController = world.player
	if visit==2:
		if not await wait_for(func(): return world._has_received_spawn_pos,15,"Fresh spawn after death"): return
		check(world._offline_death_notice_pending and world._restored_player_id!=id and actor.stats.health==100 \
			and actor.inventory.items.is_empty() and actor.position.distance_to(landing)>=220 \
			and world.hits.is_empty() and world.deaths.is_empty() and impacts==2,
			"New life away from the road, no recovered loot or replayed impact")
		return
	if visit==1:
		if not await wait_for(func(): return world._restored_player_id==id,15,"Restore packet arrived"): return
		check(actor.position.distance_to(landing)<.01 and actor.stats.health==health and is_equal_approx(actor.stats.bleeding,wound) \
			and not actor.is_sitting and actor.inventory.to_array()[0].quantity==4 and world.hits.is_empty() and impacts==1,
			"Fresh scene restores the wound and inventory without replaying contact")
	net.sync_player_state.rpc_id(1,id,actor.position,0.0,"idle","","","")
	if not pedestrian:
		if not await wait_for(func(): return truck.occupant==id and not net.players.is_empty(),30,"At the wheel"): return
		for pid in net.players:
			if pid!=id:
				net.damage_player.rpc_id(1,pid,100.0,"runover")
		truck._steer.rpc_id(1,Vector4(1,0,0,0))
	if pedestrian and visit==0:
		if not await wait_for(func(): return world.hits.size()==2 and impacts>0,25,"Both injuries received"): return
		landing = actor.position
		health = actor.stats.health
		wound = actor.stats.bleeding
		check(world.injuries.size()==1 and world.injuries[0][0]=="runover" and health==100-world.injuries[0][1] \
			and [id,"runover",landing] in world.hits and absf(landing.x-FOOT.x)>2 and wound>0 and impacts==1,
			"Pedestrian hurt and displaced exactly once")
		check(world.hits.any(func(hit): return hit[0]==BOT and hit[1]=="runover" and hit[2].x<FOOT.x-2),
			"The other victim is an injured bot, not a second hit on this client")
		await create_timer(.2).timeout
		return
	if not await wait_for(func(): return world.deaths.size()>=2 and impacts==2,45,"Lethal impact replicated"): return
	await create_timer(.25).timeout
	check(world.deaths.size()==2 and [BOT,"runover"] in world.deaths and world.deaths.all(
			func(event): return event[1]=="runover") and world.deaths[0][0]!=world.deaths[1][0] and world.injuries.is_empty(),
		"Reliable kills of a player and a bot carry the cause without a second damage RPC")
	if pedestrian:
		net.sync_player_inventory.rpc_id(1,actor.inventory.to_array(),100,90,95,"","","",-1,false,false,0)
		check(world.game_over and actor.is_dead and actor._get_current_anim()=="dead_runover" and world.notice.contains("Conductor") \
			and world.notice.contains(world._weapon_death_label("runover")) and world.hits.size()==2,
			"Death screen identifies the driver and vehicle impact")
	else:
		check(world.hits.size()==4 and world.hits.all(func(hit): return hit[1]=="runover") \
			and world.hits.filter(func(hit): return hit[0]==BOT).size()==2 \
			and actor.stats.health==100 and not actor.is_dead,"Driver sees both impacts, takes neither")
