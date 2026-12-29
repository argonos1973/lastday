extends "res://tools/debug/ServerWorldRegression.gd"
## Two loopback connections compete for actual stock and mineral deposits. Restart in a
## private profile with the full static map, not an in-memory pickup fixture.
const Miner = preload("res://scripts/RowboatRegression.gd").TestPlayer
const Pass = preload("res://scripts/NorthPass.gd")
const RIFLE := "airfield_lince_arms_loot_m4"
const OTHER := "airfield_vega_arms_loot_m4"
const GALLERY := "frontier_gallery_1"
const PANTRY := "ferrera_0_preserve"
const MEDICAL := "ferrera_1_firstaid"
const STONE := "north_mine_stone"
const PICK := "north_mine_pick"
const VEIN := "north_mine_vein_3"
const PILE := "north_mine_pile_3"
const LAST_VEIN := "north_mine_vein_4"
const LAST_PILE := "north_mine_pile_4"
const WS_PORT := 19087

class Probe extends "res://tools/debug/MultiplayerPickupRegression.gd".ProbeNet:
	@rpc("authority", "reliable")
	func sync_world_state(ids: Array, drops: Array, fires: Array, lit: Array, doors: Array, shelters: Array, crops: Array = [], growth: Dictionary = {}) -> void:
		if not is_instance_valid(client_world):
			return
		var previous := get_tree().current_scene
		get_tree().current_scene = client_world
		super(ids,drops,fires,lit,doors,shelters,crops,growth)
		get_tree().current_scene = previous

class Restart extends World:
	func _create_map() -> void:
		SaveGameHooks.preload_saved_world_state(self)
		await super()
		_load_server_world_state()

class Replica extends World:
	# current_scene must be a root child for the RPCs. Keep each client's
	# bodies in a private space so sight rays never hit another copy of the mine.
	var space := SubViewport.new()
	func _ready() -> void:
		super()
		space.own_world_3d = true
		add_child(space)
	func _create_world_action(id: String, type: String, label: String, pos: Vector3, size: Vector3, color: Color, repeatable: bool, marker_visible := true):
		var action: WorldAction = super(id,type,label,pos,size,color,repeatable,marker_visible)
		action.reparent(space)
		return action

func _client(label: String, ws: bool) -> Probe:
	var scope := Node.new()
	scope.name = label
	root.add_child(scope)
	var api := MultiplayerAPI.create_default_interface()
	api.root_path = scope.get_path()
	set_multiplayer(api,scope.get_path())
	var peer := Probe.new()
	peer.name = "NetworkManager"
	scope.add_child(peer)
	peer.client_id = label
	peer.join_game("ws://127.0.0.1:%d"%WS_PORT if ws else "127.0.0.1")
	return peer

func _wait(done: Callable) -> bool:
	var deadline := Time.get_ticks_msec()+5000
	while not done.call() and Time.get_ticks_msec()<deadline:
		await process_frame
	return done.call()

func _miner(world: World, peer: Probe) -> World:
	var view := Replica.new()
	root.add_child(view)
	peer.client_world = view
	view._world_resources_ready = true
	view.net = peer
	view.north_terrain = world.north_terrain
	var actor := Miner.new()
	view.player = actor
	view.space.add_child(actor)
	actor.stats.set_process(false)
	var proxy: Node3D = world.server_proxies[peer.get_my_id()]
	actor.inventory.from_array(proxy.get_meta("saved_inventory"))
	actor.equip_item_by_name("Pico")
	for id in [VEIN,LAST_VEIN]:
		var face: WorldAction = world.world_actions_by_id[id]
		var local: WorldAction = view._create_world_action(id,face.action_type,face.display_name,face.position,
			face._marker_size,Color.TRANSPARENT,false,false)
		local.basis = face.basis
		local.collision_layer = face.collision_layer
	return view

func _stand_at(world: World, view: World, id: String) -> void:
	var face: WorldAction = view.world_actions_by_id[id]
	view.player.transform = face.transform.translated_local(Vector3(0,-.02,1.5))
	var pid: int = view.net.get_my_id()
	world.server_proxies[pid].position = view.player.position
	world.net.players[pid].rot = view.player.rotation.y

func _mine(world: World, miner: Probe, rival: Probe) -> void:
	var pid := miner.get_my_id()
	var proxy: Node3D = world.server_proxies[pid]
	proxy.position = world.world_actions_by_id[PICK].position+Vector3.BACK*1.28
	proxy.position.y = world._get_ground_height(proxy.position)
	miner.request_pickup_claim.rpc_id(1,PICK)
	check(await _wait(func(): return miner.replies.has(PICK)) and miner.replies[PICK],"Reserve the level 1 pickaxe")
	miner.item_picked_up.rpc_id(1,PICK)
	check(await _wait(func(): return world.is_action_depleted(PICK)),"The pickaxe comes from the bench")
	# Only one pick lies on the bench. The second miner brings their own.
	var other: Node3D = world.server_proxies[rival.get_my_id()]
	other.get_meta("saved_inventory").append(Item.create("Pico","tool_pickaxe",1.35).to_dict())
	var client := _miner(world,miner)
	var observer := _miner(world,rival)
	var actor: Miner = client.player
	var pick: Item = actor.get_held_item()
	var local: WorldAction = client.world_actions_by_id[VEIN]
	_stand_at(world,client,VEIN)
	_stand_at(world,observer,VEIN)
	await physics_frame
	check(not world._claim_world_pickup(VEIN,pid),"An unequipped pick does not reserve a face")
	check(not world._net_item_dropped(PILE,"Piedra","resource",.45,4,0,actor.position,Color.WHITE,pid),
		"Only the server can create a mined pile")
	client.handle_world_action(local,actor)
	check(await _wait(func(): return client._local_pickup_claim==VEIN or not actor._interact_busy)
		and client._local_pickup_claim==VEIN,"Server granted a timed pickaxe action")
	check(not world._request_tool_harvest(pid,VEIN) and not world._net_item_picked_up(VEIN,pid)
		and not world._net_world_action_completed(VEIN,[],"",Vector3.ZERO,pid)
		and not world._apply_ground_craft_state(VEIN,0,0,pid),"No early harvest or substitute completion")
	actor.cancel_active_action(false)
	check(await _wait(func(): return not world._pickup_claims.has(VEIN)) and not local.depleted
		and not world.world_actions_by_id.has(PILE) and pick.durability==100,"Cancelled reservation released without wear or stone")
	actor.inventory.max_weight = actor.inventory.get_total_weight()
	client.handle_world_action(local,actor)
	check(await _wait(func(): return client._local_pickup_claim==VEIN),"Retry the cancelled face with a full pack")
	await observer.handle_world_action(observer.world_actions_by_id[VEIN],observer.player)
	check(not rival.replies.get(VEIN,true) and not world._request_tool_harvest(rival.get_my_id(),VEIN)
		and observer.player.get_held_item().durability==100,"A second miner cannot take the claim")
	observer._world_resources_ready = false
	await create_timer(WorldAction.MINING_SECONDS).timeout
	check(await _wait(func(): return not actor._interact_busy and not world._pickup_claims.has(VEIN) \
		and not rival._buffered_regrowth_events.is_empty()),"Observer buffers the server harvest while loading")
	observer._world_resources_ready = true
	rival.flush_regrowth_events(observer)
	for replica in [world,client,observer]:
		check(replica.is_action_depleted(VEIN) and replica.world_actions_by_id.has(PILE)
			and replica.world_actions_by_id[PILE].get_meta("item_quantity")==4,"One pile per replica")
	var wear := pick.durability
	check(wear<100 and proxy.get_meta("saved_inventory")[actor.held_index].durability==wear
		and not world._request_tool_harvest(pid,VEIN) and not world._request_tool_harvest(rival.get_my_id(),VEIN)
		and not world._claim_world_pickup(VEIN,rival.get_my_id()),"Neither player can work the spent face again")
	if not client.world_actions_by_id.has(PILE):
		return
	var pile: WorldAction = client.world_actions_by_id[PILE]
	await client.handle_world_action_collect(pile,actor)
	check(await _wait(func(): return not world._pickup_claims.has(PILE))
		and not pile.depleted and not world.is_action_depleted(PILE)
		and actor.inventory.get_item_count("Piedra")==4,"Overweight stack stays in the gallery")
	# A player crafting at the face competes for the same stones as a picker.
	var flake: Dictionary = CraftingSystem.RECIPES.filter(func(r): return r.output.name=="Piedra afilada").front()
	check(await observer._acquire_world_pickup(observer.world_actions_by_id[PILE],observer.player),"Bystander reserves the pile")
	check(not await client.craft_ground_recipe(actor,flake) and pile.get_meta("item_quantity")==4,
		"Crafting cannot spend another player's reserved stones")
	observer._release_world_pickup(null,PILE)
	check(await _wait(func(): return not world._pickup_claims.has(PILE)),"Released stones become available")
	check(await client.craft_ground_recipe(actor,flake),"Use two stones on the ground")
	check(await _wait(func(): return observer.world_actions_by_id[PILE].get_meta("item_quantity")==2)
		and pile.get_interaction_text(actor).contains("x2")
		and world._dropped_items.filter(func(d): return d.name=="Piedra afilada").size()==1,
		"The remaining count reaches both players and only one flake is made")
	client.craft_ground_recipe(actor,flake)
	var working := await _wait(func(): return actor._local_action_pending and world._pickup_claims.get(PILE)==pid)
	check(working,"Reserve the two remaining stones during the crafting gesture")
	if working:
		await observer.handle_world_action_collect(observer.world_actions_by_id[PILE],observer.player)
		check(not rival.replies.get(PILE,true) and actor._local_action_pending,
			"Another pickup cannot interrupt a recipe that owns the stones")
		actor.cancel_active_action(false)
		check(await _wait(func(): return not world._pickup_claims.has(PILE))
			and pile.get_meta("item_quantity")==2 and not pile.depleted
			and world._dropped_items.filter(func(d): return d.name=="Piedra afilada").size()==1,
			"Cancelling a recipe returns the reservation, not another flake")
	actor.inventory.max_weight = 18
	await client.handle_world_action_collect(pile,actor)
	check(await _wait(func(): return observer.is_action_depleted(PILE)) and world.is_action_depleted(PILE)
		and actor.inventory.get_item_count("Piedra")==6,"Only the remaining stones enter the pack")
	_stand_at(world,client,LAST_VEIN)
	_stand_at(world,observer,LAST_VEIN)
	actor.inventory.max_weight = actor.inventory.get_total_weight()
	await client.handle_world_action(client.world_actions_by_id[LAST_VEIN],actor)
	check(pick.durability<wear and await _wait(func(): return observer.world_actions_by_id.has(LAST_PILE)),
		"Live observer sees the second harvest")
	if client.world_actions_by_id.has(LAST_PILE):
		await client.handle_world_action_collect(client.world_actions_by_id[LAST_PILE],actor)
		check(await _wait(func(): return not world._pickup_claims.has(LAST_PILE))
			and not world.is_action_depleted(LAST_PILE) and actor.inventory.get_item_count("Piedra")==6,
			"A full pack leaves four stones at the last face")
	# Simulate a second miner still seeing the old count while a
	# reliable update is buffered. Both requests refer to the same four stones.
	observer._world_resources_ready = false
	check(await client.craft_ground_recipe(actor,flake) and await _wait(func():
		return world.world_actions_by_id[LAST_PILE].get_meta("item_quantity")==2),
		"Half of the last pile is used before shutdown")
	check(observer.world_actions_by_id[LAST_PILE].get_meta("item_quantity")==4 \
		and not await observer.craft_ground_recipe(observer.player,flake),
		"An outdated count cannot be spent a second time")
	await observer.handle_world_action_collect(observer.world_actions_by_id[LAST_PILE],observer.player)
	check(await _wait(func(): return not world._pickup_claims.has(LAST_PILE))
		and not world.is_action_depleted(LAST_PILE) and observer.player.inventory.get_item_count("Piedra")==0,
		"An outdated pickup cannot turn two remaining stones back into four")
	observer._world_resources_ready = true
	rival.flush_regrowth_events(observer)
	check(observer.world_actions_by_id.has(LAST_PILE) and observer.world_actions_by_id[LAST_PILE].get_meta("item_quantity")==2 \
		and world._dropped_items.filter(func(d): return d.name=="Piedra afilada").size()==2,
		"Only the two paid-for flakes exist after catching up")
	if not world.world_actions_by_id.has(LAST_PILE):
		return
	print("MINE_NET collected=",actor.inventory.get_item_count("Piedra")," pick=",pick.durability,
		" remaining=",world.world_actions_by_id[LAST_PILE].get_meta("item_quantity"))
	# Discard all live events and build a fresh replica solely from the join RPC.
	observer.free()
	var late := Replica.new()
	root.add_child(late)
	late.net = rival
	late.north_terrain = world.north_terrain
	late._world_resources_ready = true
	rival.client_world = late
	world._send_world_state_to_client(rival.get_my_id())
	check(await _wait(func(): return late.is_action_depleted(LAST_VEIN)) and late.is_action_depleted(PILE)
		and not late.world_actions_by_id.has(PILE) and late.world_actions_by_id.has(LAST_PILE)
		and late.world_actions_by_id[LAST_PILE].get_meta("item_quantity")==2,"Late join sees only the two unspent stones")
	var resumed: WorldAction = late.world_actions_by_id.get(LAST_PILE)
	late._net_sync_world_state(world._depleted_action_ids,world._world_state_drops(),[],[],[])
	check(resumed!=null and late.world_actions_by_id.get(LAST_PILE)==resumed and resumed.get_interaction_text().contains("x2"),
		"Replaying the join snapshot does not replace or refill the stack")
	for peer: Probe in [miner,rival]:
		peer.client_world.free()
		peer.client_world = null

func run() -> void:
	var profile := "AirfieldTest-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
	for suffix in ["",".linuxbsd",".windows"]:
		ProjectSettings.set_setting("application/config/custom_user_dir_name"+suffix,profile)
	var path := OS.get_user_data_dir()
	if path.get_file()!=profile or DirAccess.make_dir_absolute(path)!=OK:
		push_error("Cannot create an isolated save directory")
		quit(1)
		return
	var world := await generate_world()
	var net = world.net
	var ws := "--websocket" in OS.get_cmdline_user_args()
	var err: Error
	if ws:
		var socket := WebSocketMultiplayerPeer.new()
		err = socket.create_server(WS_PORT,"127.0.0.1")
		net.peer = socket
	else:
		var udp := ENetMultiplayerPeer.new()
		udp.set_bind_ip("127.0.0.1")
		err = udp.create_server(GameConst.GAME_PORT,2)
		net.peer = udp
	if err != OK:
		push_error("No loopback listener")
		quit(1)
		return
	net.multiplayer.multiplayer_peer = net.peer
	net.is_connected = true
	net.world_ready = true
	world._world_resources_ready = true
	var a := _client("Pilot",ws)
	var b := _client("Crew",ws)
	if not await _wait(func(): return world.server_proxies.size()==2):
		push_error("Two local connections required")
		quit(1)
		return
	# The server ignores inventory packets until it has sent both actual spawns.
	check(await _wait(func(): return world.server_proxies.values().all(func(p): return not p.get_meta("reconnecting"))),
		"Both characters have entered the world")
	var item: WorldAction = world.world_actions_by_id[RIFLE]
	var name: String = item.get_meta("item_name")
	var tent: Vector3 = Pass.Airbase.TENTS[0]
	var requester := a.multiplayer.get_unique_id()
	check(not world._net_item_dropped(OTHER,"Fusil de asalto","weapon_rifle",3.1,1,0,
		world.server_proxies[requester].position,Color.WHITE,requester),"A client cannot author a stock slot")
	for player: Node3D in world.server_proxies.values():
		player.set_meta("saved_inventory",[])
		player.position = tent+Vector3(-1.25,0,-3.32)
	check(not world._net_world_action_completed(RIFLE,[],"",item.position,requester),
		"Generic completion cannot consume a weapon")
	for peer: Probe in [a,b]:
		var pid := peer.multiplayer.get_unique_id()
		check(not world._net_item_picked_up(RIFLE,pid),"No commit without a reservation")
		peer.request_pickup_claim.rpc_id(1,RIFLE)
	check(await _wait(func(): return a.replies.has(RIFLE) and b.replies.has(RIFLE))
		and a.replies[RIFLE]!=b.replies[RIFLE],"Only one reservation")
	var winner := a if a.replies.get(RIFLE,false) else b
	var loser := b if winner==a else a
	var cid: String = winner.client_id
	check(not world._net_item_picked_up(RIFLE,loser.multiplayer.get_unique_id()),"Reservation is exclusive")
	var picker: Node3D = world.server_proxies[winner.multiplayer.get_unique_id()]
	var aisle := picker.position
	picker.position = tent+Vector3.FORWARD*7
	check(not world._net_item_picked_up(RIFLE,winner.multiplayer.get_unique_id()),"Revalidate after leaving the tent")
	picker.position = aisle
	winner.item_picked_up.rpc_id(1,RIFLE)
	check(await _wait(func(): return world.is_action_depleted(RIFLE)),"Server commits the winning pickup")
	var duplicate: Node3D = world.server_proxies[loser.multiplayer.get_unique_id()]
	check(duplicate.get_meta("saved_inventory").is_empty(),"No second rifle")
	check(not world._claim_world_pickup(OTHER,loser.multiplayer.get_unique_id()),"No remote pickup at La Vega")
	# Same XZ, different floors: nobody on the ridge can take the stack below.
	var face: Vector3 = world.world_actions_by_id[STONE].position+Vector3.BACK*1.28
	face.y = world._get_ground_height(face)
	duplicate.position = Vector3(face.x,world.north_terrain.height(face.x,face.z),face.z)
	check(not world._claim_world_pickup(STONE,loser.multiplayer.get_unique_id()),"No pickup through the mountain")
	duplicate.position = face
	loser.request_pickup_claim.rpc_id(1,STONE)
	check(await _wait(func(): return loser.replies.has(STONE)) and loser.replies[STONE],"Claim at the deepest face")
	loser.item_picked_up.rpc_id(1,STONE)
	check(await _wait(func(): return world.is_action_depleted(STONE)),"Commit the underground stack")
	await _mine(world,loser,winner)
	var bandage: WorldAction = world.world_actions_by_id[GALLERY]
	duplicate.position = bandage.position+Vector3.DOWN*4
	check(not world._claim_world_pickup(GALLERY,loser.get_my_id()),"No pickup through the gallery floor")
	duplicate.position = bandage.position+Vector3.BACK
	loser.request_pickup_claim.rpc_id(1,GALLERY)
	check(await _wait(func(): return loser.replies.has(GALLERY)) and loser.replies[GALLERY],
		"Reserve the bandage upstairs")
	loser.item_picked_up.rpc_id(1,GALLERY)
	check(await _wait(func(): return world.is_action_depleted(GALLERY)),"Collect the gallery bandage")
	var cans: WorldAction = world.world_actions_by_id[PANTRY]
	check(cans.get_meta("item_quantity")==3 and not world._claim_world_pickup(PANTRY,loser.get_my_id()),
		"No remote claim from the dispensary")
	for client: Probe in [a,b]:
		world.server_proxies[client.get_my_id()].position = cans.get_meta(&"bot_approach")
		client.request_pickup_claim.rpc_id(1,PANTRY)
	check(await _wait(func(): return a.replies.has(PANTRY) and b.replies.has(PANTRY))
		and a.replies[PANTRY] != b.replies[PANTRY],"One reservation for the entire shelf pack")
	var shopper := a if a.replies.get(PANTRY,false) else b
	var pilot_shopped := shopper==winner
	shopper.item_picked_up.rpc_id(1,PANTRY)
	check(await _wait(func(): return world.is_action_depleted(PANTRY)),"Shelf pack taken")
	var firstaid: Vector3 = world.world_actions_by_id[MEDICAL].position
	var cabin := Pass.Airbase.CONTROL+Vector3(0,Pass.Airbase.Field.LEVEL,-3.5)
	picker.position = cabin
	picker.set_meta("saved_pos",picker.position)
	duplicate.position = face
	duplicate.set_meta("saved_pos",duplicate.position)
	world._save_server_world()
	world._wait_pending_server_save()
	for client: Probe in [a,b]:
		client.close_connection()
	net.close_connection()
	world.free()
	await process_frame
	net.is_connected = true
	var restored := await generate_world(Restart.new())
	for id in [RIFLE,STONE,PICK,VEIN,PILE,LAST_VEIN,GALLERY,PANTRY]:
		check(restored.is_action_depleted(id) and not restored.world_actions_by_id.has(id),"Empty after restart: "+id)
	var stock := restored._dropped_items.filter(func(d): return World._is_site_supply(d.id) and d.get("static_loot",false))
	var frontier := stock.filter(func(d): return d.id.begins_with("frontier_"))
	var field_mine := stock.filter(func(d): return d.id.begins_with("airfield_") or d.id.begins_with("north_mine_"))
	check(field_mine.size()==28 and restored.world_actions_by_id.has(OTHER)
		and stock.all(func(d): return restored.world_actions_by_id.has(d.id) and d.static_loot),
		"23 airfield and five mine supplies remain after restart")
	check(frontier.size()==26+HighMountainZone.TOWER_ROOMS.size()
		and restored.world_actions_by_id.frontier_lince_store_0.has_meta(&"bot_approach")
		and HighMountainZone.TOWER_ROOMS.all(func(room): return restored.world_actions_by_id.has("frontier_"+room.stock)),
		"The remaining frontier supplies and shelf approaches survive restart: %d"%frontier.size())
	var aid := stock.filter(func(d): return d.id==MEDICAL)
	check(aid.size()==1 and aid[0].type=="medical" and aid[0].name=="Vendaje"
		and restored.world_actions_by_id[MEDICAL].position.is_equal_approx(firstaid)
		and restored.world_actions_by_id[MEDICAL].has_meta(&"bot_approach"),"Unclaimed kit stays on its shelf")
	var unclaimed := restored._world_state_drops().filter(func(d): return d.id==LAST_PILE)
	check(unclaimed.size()==1 and unclaimed[0].qty==2 and restored.world_actions_by_id.has(LAST_PILE)
		and restored.world_actions_by_id[LAST_PILE].get_meta("item_quantity")==2
		and absf(restored.world_actions_by_id[LAST_PILE].position.y-16)<.1,"The half-used pile survives at -60 m")
	var flakes := restored._dropped_items.filter(func(d): return d.get("name")=="Piedra afilada")
	check(flakes.size()==2 and flakes.all(func(d): return d.qty==1 and d.durability==45 and d.max_durability==45),
		"Each pair of stones yields one sharp stone with its own condition")
	check(restored._match_proxy_to_client(42,cid),"Reclaim the saved character on a new peer")
	var inventory: Array = restored.server_proxies[42].get_meta("saved_inventory",[])
	check(inventory.size()==2+int(pilot_shopped) and inventory[0].name==name and inventory[0].quantity==1
		and inventory[1].name=="Pico" and inventory[1].durability==100
		and restored.server_proxies[42].position.distance_to(cabin)<.01,"Exactly one rifle in the control cabin on reconnect")
	check(restored._match_proxy_to_client(43,loser.client_id),"Reclaim the miner on a new peer")
	var stones: Array = restored.server_proxies[43].get_meta("saved_inventory",[])
	check(stones.size()==3+int(not pilot_shopped) and stones[0].name=="Piedra" and stones[0].quantity==6
		and stones[1].name=="Pico" and stones[1].durability==91
		and stones[2].name=="Venda" and stones[2].quantity==1
		and restored.server_proxies[43].position.distance_to(face)<.01,"Merged stack and twice-used pick on reconnect")
	var bag: Array = inventory if pilot_shopped else stones
	check(bag.back().name=="Lata de comida" and bag.back().quantity==3,"One complete pack after reconnect")
	print("AIRFIELD_NET ws=",ws," winner=",cid," item=",name," remaining=",stock.size()," failures=",failures)
	quit(int(failures>0))
