extends "res://tools/debug/HelicopterNetworkRegression.gd"
## Two clients and a bot on the real river. Run again with --websocket.
## The observer owns the main viewport, including the real puppet process.
const Bots = preload("res://tools/debug/BotFlightRegression.gd").TestManager
const FORD := Vector3(9.5, 0, 383)
const CHANNEL := Vector3(14, 0, 113)
const CLOTHES := "Camiseta,Pantalones,Zapatillas"
var observer: Fixtures.TestWorld
var walker: Fixtures.TestWorld
var manager: Bots
var output := ""

func _exercise() -> void:
	var host := _world("Host", true, false)
	var port := 19087
	if "--websocket" in OS.get_cmdline_user_args():
		var ws := WebSocketMultiplayerPeer.new()
		if not check(ws.create_server(port, "127.0.0.1") == OK, "WebSocket listener"):
			return
		host.net.peer = ws
	else:
		var enet: ENetMultiplayerPeer = host.net.peer
		enet.set_bind_ip("127.0.0.1")
		if not check(enet.create_server(0, 2) == OK, "ENet listener"):
			return
		port = enet.host.get_local_port()
	host.multiplayer.multiplayer_peer = host.net.peer
	walker = _world("Walker", false)
	observer = _world("Observer", false, true)
	current_scene = observer
	for client in [observer, walker]:
		if not await _connect_peer(client, host, port):
			return
	manager = Bots.new()
	host.add_child(manager)
	manager.set_process(false)
	manager.world = host
	manager._spawn_bot(manager.BOT_CONFIGS[0])
	observer._road_segments = observer._generate_road_segments()
	observer.river_segments_data = observer._default_river_segments()
	observer.player.hide()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output=") and DisplayServer.get_name() != "headless":
			output = arg.get_slice("=", 1)
			DirAccess.make_dir_recursive_absolute(output)
	if not output.is_empty():
		observer._create_environment()
		observer._create_day_night()
		observer.day_cycle.fixed_time = true
		observer.day_cycle.time_of_day = 12
		observer.day_cycle._update_lighting()
	observer._create_river_ground(not output.is_empty())
	if not output.is_empty():
		observer._create_leafy_floor_ground()
		observer._draw_channels(observer.RiverCourse.mainland_water_segments())
		observer._cover_ground.reserve(observer)
		preload("res://scripts/RiverbankDetails.gd").create_course(observer)
		await observer._flush_prop_batches()
	var human: int = walker.net.get_my_id()
	_send(FORD, "walk")
	if not await until(func(): return observer.net.players.has_all([human, 901]), "Both poses received"):
		return
	observer._update_remote_players()
	while not observer._pending_puppets.is_empty():
		observer._process_pending_puppets()
		await process_frame
	await _leg(FORD, "walk", 1.8, true)
	var stop := await _leg(CHANNEL, "swim", 3.8, true)
	await _leg(stop, "swim", 1.8, false, 0.)
	await _leg(FORD + Vector3.UP * 2., "walk", 1.6, false)
	for pose in ["external/JumpDownExternal", "sitting", "sleeping", "prone"]:
		await _leg(FORD, pose, 1.1, false)
	await _leg(Vector3(60,0,30), "walk", 1.6, false)
	await _leg(FORD, "dead", 1.1, false)
	check(not host.has_meta("water_contacts") and not walker.has_meta("water_contacts"),
		"Only the observing viewport draws contacts")
	print("WATER_CONTACT_NETWORK errors=", errors)

func _send(center: Vector3, gait: String) -> void:
	var bot: Dictionary = manager.bots[901]
	for side: float in [-1., 1.]:
		var p := center + Vector3.RIGHT * side * 1.25
		var depth := observer.get_river_depth_at(p)
		p.y += observer.get_river_surface_y_at(p) - minf(depth, PlayerController.SWIM_SUBMERGED)
		if side < 0.:
			walker.net.sync_player_state.rpc_id(1, walker.net.get_my_id(), p, PI,
				"motion/swim" if gait == "swim" else gait, CLOTHES, "", "", false, false,
				gait == "sleeping", gait == "sitting", gait == "prone")
		else:
			bot.proxy.position = p
			bot.pos = p
			bot.rot = PI
			bot.anim = gait
			bot.sleeping = gait == "sleeping"
			bot.sitting = gait == "sitting"
			bot.prone = gait == "prone"
	manager._broadcast_bots()

func _leg(start: Vector3, gait: String, seconds: float, wet: bool, speed := 1.8) -> Vector3:
	var contacts := {}
	var wrists := {}
	var camera: Camera3D = observer.player.camera
	camera.make_current()
	camera.fov = 51
	var elapsed := 0.
	var captured := false
	var p := start
	while elapsed < seconds:
		await process_frame
		var dt := observer.get_process_delta_time()
		elapsed += dt
		p = start + Vector3.BACK * speed * elapsed
		var due := observer._player_sync_due(dt)
		if due:
			_send(p, gait)
		observer._update_remote_players(dt, due)
		observer.player.position = p + Vector3(2.3, 3.25, 3.3)
		camera.look_at(p + Vector3.UP * (.65 if gait == "swim" else .91))
		# Let the last moving snapshots reach their final pose. Old waves
		# continue to expand; only count fresh spray after settling.
		if speed == 0. and elapsed < .55:
			continue
		for slot in observer.get_meta("water_contacts", []):
			if not slot.is_processing() or slot._age < .14 or slot._age > minf(elapsed, .26):
				continue
			var offset: float = slot.global_position.x - start.x
			var side := signf(offset)
			if gait == "swim" and absf(offset - side * 1.25) > .30:
				wrists[side] = true
			else:
				contacts[side] = true
		if wet and not captured and not output.is_empty() and contacts.size() == 2 \
				and (gait == "walk" or wrists.size() == 2):
			await RenderingServer.frame_post_draw
			check(root.get_texture().get_image().save_png(output.path_join(gait + ".png")) == OK, "Capture " + gait)
			captured = true
	var label := " at %s (%s, speed=%s)" % [start, gait, speed]
	check(contacts.size() == (2 if wet else 0), "Human and bot water contacts" + label)
	if gait == "swim":
		check(wrists.size() == (2 if wet else 0), "Wrist contacts" + label)
	return p
