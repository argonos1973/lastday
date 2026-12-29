extends "res://tools/debug/SouthCavesPlayRegression.gd"
## Two processes on loopback. Start --listen first; pass --websocket to
## both processes for WS, and --dedicated to the listener for proxy ticks.
const CLIENT := "cave_camper_test"
const WS_PORT := 19082

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var ws := "--websocket" in args
	if "--listen" in args:
		await _listen(ws, "--dedicated" in args)
	else:
		await _visit(ws, false)
		await create_timer(.5).timeout
		if not failures:
			await _visit(ws, true)
	print("SOUTH_CAVES_NET_ERRORS=", failures)
	quit(int(failures > 0))

func _wait(predicate: Callable, ms := 5000) -> bool:
	var deadline := Time.get_ticks_msec() + ms
	while not predicate.call() and Time.get_ticks_msec() < deadline:
		await process_frame
	return predicate.call()

func _listen(ws: bool, dedicated: bool) -> void:
	var world := make_world(dedicated)
	var net = world.net
	var peer: MultiplayerPeer
	var err: Error
	if ws:
		var socket := WebSocketMultiplayerPeer.new()
		err = socket.create_server(WS_PORT, "127.0.0.1")
		peer = socket
	else:
		var enet := ENetMultiplayerPeer.new()
		enet.set_bind_ip("127.0.0.1")
		err = enet.create_server(GameConst.GAME_PORT, 2)
		peer = enet
	check(err == OK, "Isolated listener started")
	if err != OK:
		return
	net.peer = peer
	net.multiplayer.multiplayer_peer = peer
	net.is_host = true
	net.is_connected = true
	net.player_connected.connect(world._on_remote_player_connected)
	net.player_disconnected.connect(world._on_remote_player_disconnected)
	if dedicated:
		process_frame.connect(world._update_server_proxies.bind(0.0))
	else:
		net.client_id = "cave_host_test"
		var bed: BedInteractable = world.south_caves.beds[1]
		world.player.start_sleep(bed.bed_position, true)
		world._refresh_server_saved_players()
		world.player.stop_sleep()
		world.player.position = REST
		check(world._server_saved_players[net.client_id].sleeping and world.south_caves.allow_use(str(bed.name), world.player),
			"The host can reuse a vacated cot before the next save")
	# A first-time visitor must see an already inhabited world, not the
	# pristine generative template. Reconnect must not refill either stash.
	var chest: WorldAction = world.world_actions_by_id[HOME]
	chest.get_meta("contents")[0].quantity = 1
	var pit: WorldAction = world.world_actions_by_id[PIT]
	check(world._net_campfire_lit(PIT, "inhabited", pit.position), "Resident fire lit before first join")
	world.campfire_fire_timers.inhabited = Time.get_ticks_msec() + 90000
	world._publish_world_ready()
	print("CAVE LISTENING")
	check(await _wait(func(): return world.proxy_by_client_id.has(CLIENT), 18000), "First visit leaves a parked body")
	if world.proxy_by_client_id.has(CLIENT):
		var camper: Node3D = world.proxy_by_client_id[CLIENT]
		var first := int(camper.get_meta("peer_id"))
		var parked := func() -> bool:
			var boxes: Array = camper.get_meta("saved_inventory", []).filter(func(i): return i.name == "Cerillas")
			return camper.get_meta("saved_sleeping", false) and Caves.on_cot(camper.global_position) \
				and boxes.size() == 1 and boxes[0].quantity == 1
		check(parked.call(), "Logout keeps cot and inventory together")
		check(await _wait(func(): return int(camper.get_meta("peer_id")) != first, 7000), "A different peer reclaims the same body")
		check(await _wait(func(): return world.proxy_by_client_id.has(CLIENT), 9000)
			and world.proxy_by_client_id[CLIENT] == camper and parked.call()
			and chest.get_meta("contents").size() == 4, "Second logout keeps the same sleeper and just one withdrawal")
	if dedicated:
		check_presentation(world, "cave reconnect")
	net.close_connection()
	world.free()

func _visit(ws: bool, returning: bool) -> void:
	var world := make_world()
	world._mp_session = true
	world._world_resources_ready = false
	var net = world.net
	net.client_id = CLIENT
	check(net.join_game("ws://127.0.0.1:%d" % WS_PORT if ws else "127.0.0.1"), "Client opens a local connection")
	check(await _wait(func(): return net._has_buffered_world_state and world._has_received_spawn_pos, 7000),
		"Spawn and world snapshot arrive while the client is loading")
	world._apply_pending_restore()
	world._world_resources_ready = true
	net.flush_regrowth_events(world)
	var chest: WorldAction = world.world_actions_by_id[HOME]
	var contents: Array = chest.get_meta("contents")
	check(contents[0].quantity == 1 and contents.size() == (4 if returning else 5),
		"Late join receives the real chest contents")
	var remaining := int(world.campfire_fire_timers.get("inhabited", 0)) - Time.get_ticks_msec()
	check(remaining > 0 and remaining <= 90000 and world.campfire_positions.size() == 1,
		"Late join receives exactly one flame with its remaining burn time")
	var actor: PlayerController = world.player
	if returning:
		# The dedicated world snapshot can precede the separate inventory
		# and sleep RPC. Do not log out with the loading placeholder.
		var resumed := await _wait(func(): return actor.is_sleeping_on_bed)
		check(resumed and actor.global_position.is_equal_approx(world.south_caves.beds[0].bed_position)
			and actor.inventory.get_item_count("Cerillas") == 1, "Reconnecting returns to the same cot with the matches")
	elif not failures:
		actor.position = REST
		actor.stats.sleep = 35
		world._sync_local_player_state()
		world._sync_local_player_inventory()
		await create_timer(.2).timeout
		world._backpack_action = chest
		world._backpack_take(3)
		check(await _wait(func(): return actor.inventory.has_item_name("Cerillas")), "Visitor takes the last box")
		world.south_caves.beds[0].interact(actor)
		check(await _wait(func(): return actor.is_sleeping_on_bed), "Visitor goes to bed before disconnecting")
	world._sync_local_player_state()
	world._send_final_state()
	await create_timer(.3).timeout
	net.close_connection()
	world.free()
