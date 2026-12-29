extends "res://tools/debug/GelliswickNetworkRegression.gd"
## One dedicated skipper and a real observer. Run --net-server first, then
## --net-client, with --websocket on both for the second transport.
const Trip = preload("res://tools/debug/BotTrawlerRegression.gd")
const BOT := 901

func run() -> void:
	await session(OS.get_cmdline_user_args(),false)
	print("BOT_TRAWLER_NETWORK_ERRORS=",errors)
	quit(int(errors > 0))

func serve(world: PersistentWorld) -> void:
	ship.set_physics_process(false)
	ship.rods_taken = 1 # A previous visitor already took the port rod.
	print("BOT_TRAWLER_READY")
	if not await wait_for(func(): return not net.fishing_boat_peers.is_empty(), 35, "Observer subscribed"):
		return
	var manager := Trip.create_angler(world,ship.find_exit_position().position)
	var b: Dictionary = manager.bots[BOT]
	check(manager._bot_try_fish(b,Trip.DT) and b.get("_boat_journey",{}).get("boat_id") == "eastfish",
		"Bot without gear selects the remaining rack")
	# Advance the long crossing faster, but give the observer real time to
	# play the cast, idle and catch clips at the production snapshot rate.
	for frame in 3600:
		if not b.has("_boat_journey"):
			break
		var dt := .05 if not b.get("_fish_state",{}).is_empty() else Trip.DT
		if float(b.get("_fish_state",{}).get("t",0)) >= manager.BOT_FISH_WAIT_SEC - dt:
			seed(1)
		var before: Vector3 = b.proxy.position
		manager._tick_bot(b,dt)
		manager._finish_bot_motion_tick(b,before,dt)
		ship._physics_process(dt)
		manager._broadcast_bots()
		if dt == .05:
			await create_timer(dt).timeout
		else:
			await physics_frame
	check(not b.has("_boat_journey") and not ship.reserved_by and ship.anchored and ship.occupant == 0
		and ship.rods_taken == 3 and rod_count(b.proxy) == 1 and manager._bot_item_count(b.proxy,"Pez crudo") == 1,
		"Authority keeps one rod and catch and frees the ship")
	check(not ship.visual and world.remote_players.is_empty(), "No server puppet or ship graphics")
	await create_timer(.7).timeout

func voyage(_mate: bool, _rejoin: bool) -> void:
	if not await wait_for(func(): return net.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, 6,
			"Connection established"):
		return
	net.is_connected = true
	var world: PersistentWorld = current_scene
	net.request_rowboat.rpc_id(1,"east:hello")
	if not await wait_for(func(): return net.east_boat_states.has("east"),6,"Coastal fleet"):
		return
	check(not net.east_boat_states.has("eastfish"), "No trawler before capability negotiation")
	var camera: Camera3D
	if DisplayServer.get_name() != "headless":
		world._create_environment()
		world._create_day_night()
		world.day_cycle.set_process(false)
		world.day_cycle.time_of_day = 11.0
		world.day_cycle._update_lighting()
		camera = Camera3D.new()
		world.add_child(camera)
		camera.make_current()
	net.connection_succeeded.emit()
	if not await wait_for(func(): return net.players.has(BOT) and ship.carries(BOT),10,"Subscribed rider"):
		return
	world._spawn_remote_player(BOT)
	var avatar: PlayerController = world.remote_players[BOT]
	avatar.setup_as_puppet()
	var clips := {}
	var piloted := false
	var deadline := Time.get_ticks_msec()+60000
	while Time.get_ticks_msec() < deadline:
		world._update_remote_players()
		await process_frame
		piloted = piloted or (ship.is_at_helm(BOT) and ship.position.x > ship.mooring.x+30)
		var key := avatar._active_rod_visual_key
		if not key.is_empty() and not clips.has(key) and avatar._active_rod_visual_player.current_animation_position > .16:
			var normal := avatar.third_person_hand_item_root.get_node_or_null("ThirdPersonFishingRod") as Node3D
			check(ship.anchored and ship.standing_offset(BOT).z < -14 and ship.rods_taken == 3
				and not ship.visual.get_node("RodStarboard").visible and avatar._active_rod_visual_root.is_visible_in_tree()
				and normal != null and not normal.visible and net.players[BOT].anim == "rod/"+key,
				"One animated rod on the observer: "+key)
			clips[key] = true
			if camera != null:
				camera.position = ship.to_global(Vector3(3.6,4.3,-14.8))
				camera.look_at(ship.to_global(Vector3(-1.32,3.12,-16.7)))
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://build/tmp/trawler-"+key+".png")
		if not ship.occupant and not ship.reserved_by and not avatar.rowing_boat:
			break
	check(piloted and clips.has_all(["RodFishStartExternal","RodIdleExternal","RodFishEndExternal"]),
		"Observer sees the voyage, cast, wait and catch")
	check(not ship.carries(BOT) and not ship.reserved_by and ship.anchored and ship.position.distance_to(ship.mooring) < .5
		and avatar._active_rod_visual_root == null and not avatar._has_fishing_rod and ship.can_board_from(avatar.position),
		"Observer sees the rod stowed and survivor back on the pier")
