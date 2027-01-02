extends "res://tools/debug/SailboatRegression.gd"
## Run --net-server then --net-client; repeat with --websocket on both.
## Separate trees exercise the real inventory receipts and world snapshot.
const Truck = preload("res://scripts/Humvee.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const Sites = preload("res://scripts/SouthSites.gd")
const Grid = preload("res://scripts/SurveyGrid.gd")
const PORT := 15689
# Face the masonry to the left of the pharmacy's rear window. A broken
# pane intentionally leaves no scar for the returning gunner to find.
const PAD := Sites.Roads.TEJERAS+Vector3(6,0,137)
const DOOR := PAD+Vector3(-2.56,.02,-.84)
const TREE := PAD+Vector3.FORWARD*75
const CLOTH := "Tela de camuflaje"
var world: PersistentWorld
var truck: Truck
var net
var cut: String
var departures := 0

func run() -> void:
	var host := "--net-server" in OS.get_cmdline_user_args()
	await _session(host,false)
	if not host and not errors:
		await _session(false,true)
	print("CONVOY_NETWORK_ERRORS=",errors)
	quit(int(errors>0))

func _session(host: bool, returning: bool) -> void:
	var ws := "--websocket" in OS.get_cmdline_user_args()
	world = PersistentWorld.new()
	world.name = "Main"
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	net = root.get_node("NetworkManager")
	var api := world.multiplayer
	for event in ["peer_connected","peer_disconnected","connected_to_server","server_disconnected","connection_failed"]:
		for connection in api.get_signal_connection_list(event):
			api.disconnect(event,connection.callable)
	world.net = net
	net.is_host = host
	net.is_connected = host
	net.is_dedicated_server = host
	net.world_ready = host
	net.peer = WebSocketMultiplayerPeer.new() if ws else ENetMultiplayerPeer.new()
	world._create_invisible_collision_box("Ground",PAD+Vector3(0,-1,-67),Vector3(200,1,220))
	world._register_vehicle(Truck.new(),world.ground_vehicles,"humvee_1",PAD,0)
	truck = world.ground_vehicles.humvee_1
	world.war_damage = Damage.new()
	world.war_damage.name = "WarDamage"
	world.add_child(world.war_damage)
	# The village uses the shared western tree grid to land supplies.
	world.west_terrain = load(world.WestTerrain.FILE)
	world.south_terrain = load(world.SouthTerrain.FILE)
	world.south_sites = Sites.new()
	world.south_sites._village.install(world,host)
	if host:
		# Two rounds on the visible wall remain after an earlier assault
		# from across the square. The opposite pier is already exhausted.
		var facade := world.get_node("TejerasBotica") as StaticBody3D
		world.war_damage.wear("tejeras_botica",4*Damage.ROUND_DAMAGE,facade.to_global(Vector3(0,2,-5)))
		world.war_damage.wear("tejeras_botica",2*Damage.ROUND_DAMAGE,facade.to_global(Vector3(0,2,5)))
	world._register_batched_tree(0,Grid.tree_transform(Vector4(TREE.x,TREE.y,TREE.z,1),0),true)
	cut = "fell_tree_%d"%world._tree_slot_id(TREE)
	world._world_resources_ready = true
	await physics_frame
	if host:
		api.peer_connected.connect(func(id: int):
			net.players[id] = {"pos":DOOR,"anim":"idle","client_id":"convoy","last_seen":Time.get_ticks_msec()}
			world._spawn_server_proxy(id,DOOR)
			world.server_proxies[id].set_meta("reconnecting",false)
			world.server_proxies[id].set_meta("client_id","convoy")
			world.server_proxies[id].set_meta("saved_inventory",[])
			world._send_world_state_to_client.call_deferred(id))
		api.peer_disconnected.connect(func(id: int):
			net._on_peer_disconnected(id)
			departures += 1)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
		if not ws:
			net.peer.set_bind_ip("127.0.0.1")
		var err: int = net.peer.create_server(PORT,"127.0.0.1") if ws else net.peer.create_server(PORT,2)
		check(err==OK,"Loopback authority")
		if err==OK:
			api.multiplayer_peer = net.peer
			await _serve()
	else:
		world.player = Fixtures.TestPlayer.new()
		world.add_child(world.player)
		world.player.position = DOOR
		var err: int = net.peer.create_client("ws://127.0.0.1:%d"%PORT) if ws else net.peer.create_client("127.0.0.1",PORT)
		check(err==OK,"Local client")
		if err==OK:
			api.multiplayer_peer = net.peer
			await _visit(returning)
	world._scene_quitting = true
	world._quit_final_sent = true
	net.close_connection()
	world.queue_free()
	await create_timer(.45).timeout

func _serve() -> void:
	print("CONVOY_READY")
	if not await wait_for(func(): return departures>0,40,"First connection closed"): return
	var state: Dictionary = JSON.parse_string(JSON.stringify(truck.save_state()))
	check(state.get("camo",false) and state.get("trunk",[]).size()==1 and state.ammo==118
		and world.war_damage.shattered.is_empty() and world.war_damage.marks.size()==1
		and world.war_damage.marks[0][5]=="tejeras_botica"
		and world._tree_regrow.has(cut) and world._world_state_drops().size()==2,
		"One stored item, one net, one wall hit and one cut with two logs")
	check(truck._visual==null and world.war_damage._canvas==null and not world.has_node("ShellBurst"),
		"No visual effects on dedicated")
	truck.restore_state(state)
	world.war_damage.wear("tejeras_olmo",500)
	check(truck.camo and is_equal_approx(truck.hold_weight(),1.2),"JSON vehicle reload")
	if not await wait_for(func(): return not truck.camo,25,"Gunner has seen the original ruin"): return
	# Advance just this building's clock, not the newer damage to the pharmacy.
	world.war_damage.buildings.repairs.tejeras_olmo -= 43201.
	check(world.war_damage.recover(world.war_damage._now()) and not world.war_damage.is_ruined("tejeras_olmo"),
		"Finishing the other house releases the village's only collapse slot")
	if not await wait_for(func(): return departures==2,35,"Reconnected client finished"): return
	check(not truck.camo and truck.hold_items.is_empty(),"No stale net or cargo")
	check(truck.ammo==117,"Exactly three rounds spent, remaining: "+str(truck.ammo))
	check(world.war_damage.is_ruined("tejeras_botica") and world.war_damage.marks.is_empty(),
		"No floating scars: "+str(world.war_damage.marks))
	check(world.war_damage._subscribers.is_empty() and truck._subscribers.is_empty(),
		"No stale subscriptions: %s / %s"%[world.war_damage._subscribers,truck._subscribers])

func _fall_sounds() -> Array[AudioStreamPlayer3D]:
	var voices: Array[AudioStreamPlayer3D] = []
	for voice: AudioStreamPlayer3D in world.find_children("*","AudioStreamPlayer3D",true,false):
		if voice.stream:
			var clip := voice.stream.resource_path.get_file()
			if clip in ["tree_fall.wav","tree_fall_small.wav","wall_break.wav","building_collapse.wav"]:
				voices.append(voice)
	return voices

func _hears_one(clip: String) -> bool:
	var voices := _fall_sounds()
	return voices.size()==1 and voices[0].playing and voices[0].stream.resource_path.get_file()==clip

func _visit(returning: bool) -> void:
	if not await wait_for(func(): return net.peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED,7,"Connected"): return
	net.is_connected = true
	net.connection_succeeded.emit()
	var actor: PlayerController = world.player
	var id: int = net.get_my_id()
	if not await wait_for(func(): return truck.visible,6,"Subscribed to truck"): return
	if not await wait_for(func(): return net._server_utc_origin>0,5,"Receive authoritative UTC after each join"): return
	check(absf(net.world_unix_time()-Time.get_unix_time_from_system())<1.0,"Server clock retains subsecond precision")
	if returning:
		if not await wait_for(func(): return truck.camo and world._tree_regrow.has(cut) and world.war_damage.marks.size()==1 \
				and world.war_damage.is_ruined("tejeras_olmo"),5,"New scene restores net, felled tree, scar and ruined house"): return
		check(world.get_node("LasTejeras/Olmo/OlmoRuin").is_visible_in_tree()
			and world.get_node("LasTejeras/Botica/BoticaHouse").is_visible_in_tree(),
			"The late joiner sees a ruin beside an intact pharmacy")
		check(not truck.trunk_reaches(actor) and get_nodes_in_group("fallen_trees").is_empty()
			and not world.has_node("ShellBurst") and _fall_sounds().is_empty(),"Covered cargo locked; no replay of the blast")
		truck._request_seat.rpc_id(1,true)
		net.backpack_store.rpc_id(1,truck.action_id,Item.create("Tronco","resource",1.2).to_dict())
		await create_timer(.22).timeout
		check(not truck.carries(id),"Authority refuses boarding under a net")
		check(actor.inventory.items.is_empty(),"Refusal cannot refund a unit the sender never owned")
		await world.toggle_vehicle_camo(truck)
		check(not truck.camo and world._player_has_camo_net(actor),"Take back a single net on the new connection")
		if not await wait_for(func(): return world.get_node("LasTejeras/Olmo/OlmoHouse").is_visible_in_tree() \
				and world.has_node("TejerasOlmo/CotLeft"),5,"Olmo shelter and beds return before the next assault"): return
	else:
		var ticket := world._begin_inventory_change()
		truck.request_camo(true,ticket)
		check(not await world._finish_inventory_change(ticket) and not truck.camo,"No net without cloth")
		actor.inventory.add_item(Item.create(CLOTH,"material",.8))
		actor.inventory.add_item(Item.create("Tronco","resource",1.2))
	truck.interact(actor)
	if not await wait_for(func(): return actor.rowing_boat==truck and truck.occupant==id,5,"At the wheel"): return
	world._backpack_action = truck
	truck.open_trunk()
	if not returning:
		world._backpack_store(1)
	if not await wait_for(func(): return is_equal_approx(truck.hold_weight(),1.2),5,"The host returns the real trunk contents"): return
	if returning:
		world._backpack_take(0)
		world._backpack_take(0)
		if not await wait_for(func(): return truck.hold_items.is_empty() and actor.inventory.items.size()==2,4,"Withdrawal delivered"): return
		await create_timer(.2).timeout
		check(actor.inventory.get_item_count("Tronco")==1,"A second stale withdrawal cannot duplicate a log")
	world._backpack_action = null
	truck.request_station()
	if not await wait_for(func(): return truck.gunner_actor()==actor and not truck.occupant,4,"Wheel to ring over RPC"): return
	truck.set_physics_process(false)
	if not returning:
		_fire()
		if not await wait_for(func(): return world.is_action_depleted(cut) and world._tree_regrow.has(cut) and truck.ammo==119,5,"Replicated tree fall"): return
		check(get_nodes_in_group("fallen_trees").size()==1,"Only one falling trunk")
		await create_timer(.3).timeout
		check(_hears_one("tree_fall.wav"),"One tree recording, not a second crash on stump replication")
	# Lose the last unreliable release packet. The client has stopped sending
	# input; one click must not fire on through the ruin into the next house.
	_fire(not returning)
	if returning:
		if not await wait_for(func(): return world.get_node("LasTejeras/Botica/BoticaRuin").is_visible_in_tree() \
				and world.war_damage.marks.is_empty(),5,"The pharmacy comes down on the next shot"): return
		await create_timer(truck.INPUT_TIMEOUT+.15).timeout
		check(_hears_one("building_collapse.wav"),"Only the new pharmacy collapse is audible")
		check(truck.ammo==117,"A lost release does not spend a fourth round")
	else:
		if not await wait_for(func(): return world.war_damage.marks.size()==1 and truck.ammo==118,5,"Wall stopped the second shot"): return
	truck.request_exit()
	if not await wait_for(func(): return not truck.carries(id) and actor.rowing_boat==null,5,"Safe dismount from the ring"): return
	if not returning:
		if not await wait_for(func(): return truck.can_cover(),4,"Motor stopped"): return
		await world.toggle_vehicle_camo(truck)
		check(truck.camo and is_instance_valid(truck._net_cover) and actor.inventory.items.is_empty(),"Stored log and consumed net")
	await create_timer(.2).timeout

func _fire(release := true) -> void:
	truck._command_gun.rpc_id(1,Vector2.ZERO,true)
	if release:
		truck._command_gun.rpc_id(1,Vector2(.85,0),false)
