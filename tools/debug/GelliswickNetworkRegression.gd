extends "res://tools/debug/SailboatRegression.gd"
## Three processes: --net-server, --net-client and --net-client --crew.
## Use --websocket on all three for the second transport. Loopback only.
const Vessel = preload("res://scripts/Gelliswick.gd")
const PORT := 15688
# A reconnect constructs a new coast and imports all the client models
# before it opens the socket. This is not the transport handshake timeout.
const RELOAD_SECONDS := 45
var ship: Vessel
var net
var sailor: PlayerController
var departed := 0
var returning := 0

func run() -> void:
	var args := OS.get_cmdline_user_args()
	await session(args, false)
	if "--net-client" in args and "--crew" not in args and not errors:
		# A new scene and transport, not a local reassignment of the peer ID.
		await session(args, true)
	print("GELLISWICK_NETWORK_ERRORS=",errors)
	quit(int(errors > 0))

func session(args: PackedStringArray, rejoin: bool) -> void:
	var host := "--net-server" in args
	var ws := "--websocket" in args
	var world := PersistentWorld.new()
	root.add_child(world)
	current_scene = world
	net = root.get_node("NetworkManager")
	var api := world.multiplayer
	for signal_name in ["peer_connected", "peer_disconnected", "connected_to_server", "server_disconnected", "connection_failed"]:
		for connection in api.get_signal_connection_list(signal_name):
			api.disconnect(signal_name, connection.callable)
	world.net = net
	net.is_host = host
	net.is_connected = host
	net.is_dedicated_server = host
	net.peer = WebSocketMultiplayerPeer.new() if ws else ENetMultiplayerPeer.new()
	C.create(world, host)
	ship = world.east_boats.eastfish
	await physics_frame
	await physics_frame
	var landing := ship.find_exit_position()
	if landing.is_empty():
		check(false, "No physical Salinas landing")
	elif host:
		api.peer_connected.connect(func(id: int):
			if departed > 0:
				returning = id
				net.players[id] = {"pos":landing.position, "anim":"idle"}
				return
			var cid := "sailor-"+str(id)
			net.players[id] = {"client_id":cid, "pos":landing.position, "anim":"idle"}
			world._spawn_server_proxy(id, landing.position)
			world.server_proxies[id].set_meta("client_id",cid)
			world.server_proxies[id].set_meta("saved_inventory",[])
			# The isolated listener skips the initial character restore. Finish
			# that handshake before allowing any inventory transactions.
			world.server_proxies[id].set_meta("reconnecting",false)
		)
		api.peer_disconnected.connect(func(id: int):
			net._on_peer_disconnected(id)
			departed += 1
		)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
		if not ws:
			net.peer.set_bind_ip("127.0.0.1")
		var result: int = net.peer.create_server(PORT, "127.0.0.1") if ws else net.peer.create_server(PORT, 2)
		check(result == OK, "Isolated listener")
		if result == OK:
			api.multiplayer_peer = net.peer
			await serve(world)
	else:
		sailor = Fixtures.TestPlayer.new()
		world.player = sailor
		world.add_child(sailor)
		sailor.position = landing.position
		var result: int = net.peer.create_client("ws://127.0.0.1:%d" % PORT) if ws else net.peer.create_client("127.0.0.1",PORT)
		check(result == OK, "Loopback client")
		if result == OK:
			api.multiplayer_peer = net.peer
			await voyage("--crew" in args, rejoin)
	world._scene_quitting = true
	world._quit_final_sent = true
	net.close_connection()
	world.queue_free()
	await create_timer(.45).timeout

func serve(world: PersistentWorld) -> void:
	print("GELLISWICK_NETWORK_READY")
	if not await wait_for(func(): return ship.occupant != 0 and ship._crew_count() == 1, 30, "Two sailors aboard"): return
	var first := ship.occupant
	var second: int = ship.crew.filter(func(id): return id != 0).front()
	var tender = world.east_boats[Vessel.TENDER_ID]
	check(ship.towed_boat == tender and ship._tow_rope == null and tender.visual == null,
		"Dedicated tow has no rope mesh or rendered skiff")
	if not await wait_for(func(): return tender.occupant == second and not ship.carries(second), 9,
			"Passenger transfers without taking the wheel"): return
	check(not ship.is_towing() and world.server_proxies[second].position.distance_to(tender.position) < .1,
		"No occupied tow or duplicate proxy")
	if not await wait_for(func(): return ship.has_crew(second) and ship.is_sleeping_aboard(second), 8,
			"Passenger returns to the ladder and rests on deck"): return
	check(ship.occupant == first and ship.free_bunk() == 0 and ship.sleepers[second].bunk == -1,
		"Skipper and berths undisturbed")
	if not await wait_for(func(): return ship.rods_taken == 1, 22, "A single port rod is gone"): return
	var a: Node3D = world.server_proxies[first]
	var b: Node3D = world.server_proxies[second]
	check(rod_count(a) + rod_count(b) == 1, "Server commits one rod before acknowledging the race")
	if not await wait_for(func(): return ship._station_peer==second and ship._pan_fish, 23, "Crew is cooking at the validated cabin offset"): return
	check(ship.glasses_taken==2 and count_supply(a,Vessel.Optics.ITEM)+count_supply(b,Vessel.Optics.ITEM)==1,
		"One pair of binoculars across the two inventories")
	if not await wait_for(func(): return count_supply(b,GameConst.COOKED_FISH[0])==1, 14, "Timed recipe reaches the saved inventory"): return
	check(not count_supply(b,"Pez crudo") and ship._station_peer==0,"One ingredient spent and stove released")
	if not await wait_for(func(): return not ship.anchored and ship.speed > 1 and ship.sleepers.has(second),
			44, "Engine under way with a sleeping passenger"): return
	check(ship.rods_taken == 1 and rod_count(a) + rod_count(b) == 1, "Inventory sync cannot duplicate the contested rod")
	check(ship.is_at_helm(first) and ship.position.x > ship.mooring.x
		and world.server_proxies[second].position.distance_to(ship.rider_position(second)) < .25,
		"Authority keeps the other proxy in its moving bunk")
	if not await wait_for(func(): return departed > 0, 30, "Skipper disconnected"): return
	check(ship.is_at_helm(first) and ship.bridge_lights and not ship.cabin_lights,
		"Independent switches and no takeover while the original skipper was online")
	if not await wait_for(func(): return ship.is_at_helm(second) and ship.has_crew(first), 6,
		"Crew can take the wheel from the disconnected skipper"): return
	if not await wait_for(func(): return returning > 0, RELOAD_SECONDS, "Original skipper reconnected"): return
	var client_id: String = net.players[first].client_id
	var proxy = world.proxy_by_client_id[client_id]
	net.players.erase(first)
	net.players[returning] = {"client_id":client_id, "pos":ship.position, "anim":"idle"}
	check(world._match_proxy_to_client(returning,client_id) and world.server_proxies[returning] == proxy
		and returning != first and not ship.carries(first) and ship.has_crew(returning) and ship.is_at_helm(second),
		"One body per identity; a returning skipper does not displace their relief")
	check(rod_count(proxy) + rod_count(b) == 1, "One owner across a disconnect and peer ID change")
	check(count_supply(proxy,Vessel.Optics.ITEM)+count_supply(b,Vessel.Optics.ITEM)==1,
		"Neither the item nor its empty table is lost on rejoin")
	await wait_for(func(): return departed == 3, 12, "Both sailors disconnected")
	check(ship.deck.supported(ship.standing_offset(returning)) and world.proxy_by_client_id.size() == 2
		and net.fishing_boat_peers.is_empty(), "Two persistent sailors and no stale subscriptions")

func count_supply(proxy: Node3D, label: String) -> int:
	var count := 0
	for item: Dictionary in proxy.get_meta("saved_inventory", []):
		if item.get("name") == label:
			count += int(item.get("quantity", 1))
	return count

func rod_count(proxy: Node3D) -> int:
	var extra: Dictionary = proxy.get_meta("saved_extra", {})
	var items: Array = proxy.get_meta("saved_inventory", []).duplicate()
	items.append_array(extra.get("back_items", []))
	items.append(extra.get("held_item_data", {}))
	var count := 0
	for it in items:
		if it is Dictionary and it.get("type") == "tool_fishing":
			count += int(it.get("quantity", 1))
	return count

func at_rack() -> bool:
	if ship.rods_taken != 0:
		return true
	if ship.rod_in_reach(ship.standing_offset(ship.occupant)) != 0:
		return false
	for id in ship.crew:
		if id != 0 and ship.rod_in_reach(ship.standing_offset(id)) == 0:
			return true
	return false

func voyage(mate: bool, rejoin: bool) -> void:
	if not await wait_for(func(): return net.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED, 6,
			"Connection established"): return
	net.is_connected = true
	net.request_rowboat.rpc_id(1, "east:hello")
	if not await wait_for(func(): return net.east_boat_states.has("east"), 6, "Coastal fleet"): return
	check(not net.east_boat_states.has("eastfish") and not net.east_boat_states.has(Vessel.TENDER_ID),
		"No fishing boat or auxiliary sent to a legacy subscriber")
	net.connection_succeeded.emit()
	if not await wait_for(func(): return ship._last_sequence >= 0 and (not mate or ship.occupant != 0), 10,
			"Initial Gelliswick snapshot"): return
	var id := ship.local_peer()
	var tender = current_scene.east_boats[Vessel.TENDER_ID]
	check(ship.towed_boat == tender and tender._last_sequence >= 0, "Joined both fishing hulls with one subscription")
	if rejoin:
		if not await wait_for(func(): return ship.has_crew(id) and sailor.rowing_boat == ship and sailor._boat_standing, 6,
				"Rejoined on foot as crew"): return
		var feet := ship.to_local(sailor.position)
		check(ship.bridge_lights and not ship.cabin_lights, "Rejoining sailor receives both switches")
		check(ship.rods_taken == 1 and not ship.visual.get_node("RodPort").visible and ship.visual.get_node("RodStarboard").visible,
			"Joining late does not refill an empty rack")
		check(ship.glasses_taken == 2 and not ship.visual.get_node("CabinGlasses").visible,
			"Joining late does not refill the cabin table")
		check(ship.deck.supported(feet) and absf(feet.y - Vessel.Deck.BRIDGE) < .02
			and feet.distance_to(Vessel.Deck.HELM) > 1.2 and ship.is_at_helm(ship.occupant),
			"Rejoined beside the wheel, not inside the new skipper or back on the pier")
		return
	# At takeoff the last position received by the server is still on the pier.
	sailor.is_jumping = true
	ship.interact(sailor)
	await create_timer(.45).timeout
	check(not ship.carries(id), "No boarding on the first frame of a jump")
	sailor.is_jumping = false
	ship.interact(sailor)
	if not await wait_for(func(): return sailor.rowing_boat == ship and sailor._boat_standing, 5, "Board via ladder"): return
	check(not sailor._deck_first_person, "Network boarding starts in third person")
	if mate:
		ship._remote_action("take_helm")
		ship._remote_action("anchor_up")
		await create_timer(.35).timeout
		ship.deck_command("tender")
		if not await wait_for(func(): return sailor.rowing_boat == tender and not ship.is_towing(), 4,
				"Board the loose tender"): return
		await create_timer(.4).timeout
		ship.deck_command("tender")
		if not await wait_for(func(): return ship.has_crew(id) and sailor.rowing_boat == ship and sailor._boat_standing, 4,
				"Return to the crew, not the helm"): return
		var gate := ship.standing_offset(id)
		await create_timer(.35).timeout
		ship.deck_command("deck_sleep")
		if not await wait_for(func(): return sailor.is_sleeping and ship.is_towing(), 5,
				"Skipper reattaches while crew rests on deck"): return
		await create_timer(.4).timeout
		ship.deck_command("wake")
		if not await wait_for(func(): return sailor._boat_standing and not sailor.is_sleeping, 3, "Wake on deck"): return
		check(gate.distance_to(ship.standing_offset(id)) < .03 and not sailor._deck_first_person, "Same footprint on wake")
	else:
		if not await wait_for(func(): return tender.occupant != 0 and not ship.is_towing(), 20,
				"Skipper sees passenger board the auxiliary"): return
		if not await wait_for(func(): return tender.occupant == 0 and not ship.sleepers.is_empty(), 6,
				"Skipper sees the deck sleeper"): return
		ship.deck_command("tow_attach")
		if not await wait_for(func(): return ship.is_towing(), 4, "Skipper reattaches the same boat"): return
	ship._remote_action("bridge_on")
	await ship._request_rod(sailor, 1)
	check(not ship.bridge_lights,"Host rejects a bridge command from the ladder")
	check(sailor.get_held_item() == null and ship.rod_available(1), "Server refuses a rod request from the ladder")
	var mark := ship.deck.rod_racks[0]+Vector3.BACK*1.04
	var turn := Vector3(mark.x,mark.y,Vessel.Deck.GATE_Z)
	if not await follow([turn,mark]): return
	if not await wait_for(at_rack, 12, "Two requests for the same port rack"): return
	await ship._request_rod(sailor, 0)
	var won := sailor._has_fishing_rod_in_hand()
	await ship._request_rod(sailor, 0)
	check(ship.rods_taken == 1 and not ship.visual.get_node("RodPort").visible and ship.visual.get_node("RodStarboard").visible
		and sailor._has_fishing_rod_in_hand() == won and sailor.inventory.get_item_count("Caña de pescar") == 0,
		"Only the winner equips the rod; rejected retries add nothing (won=%s)" % won)
	if won:
		sailor._store_held_item()
		ship.commit_provisions()
	if not await follow([turn]): return
	if not await follow([Vector3(2.91,2.1,-10.05), Vector3(2.91,5.6,-3.15)]): return
	check(ship.anchored and not ship.is_at_helm(id), "Both sailors walk, neither controls the engine from the stairs")
	var corridor := Vector3(-2.51,5.6,-3.15)
	if not await follow([corridor,Vector3(-2.51,5.6,3.92)]): return
	var glasses := await ship._request_supply(sailor, Vessel.GLASSES[1], true)
	check(sailor.can_raise_glasses()==glasses and not await ship._request_supply(sailor, Vessel.GLASSES[1], true),
		"Only the winner holds the cabin glasses; a retry cannot award a second pair")
	if not await follow([Vector3(-2.51,5.6,-1.50)]): return
	if mate:
		sailor.inventory.add_item(Item.create("Pez crudo","food",.55,1,24))
		ship.deck_command("galley")
	if not await wait_for(func(): return ship._station_peer!=0 and ship._fish_prop.visible, 6, "Both peers see the fish on the pan"): return
	check((ship._station_peer==id)==mate and not ship.use_galley(id),"No second meal during the same cooking interval")
	if not await wait_for(func(): return ship._station_peer==0 and ship._pending_station.is_empty(), 14, "Cooking complete on both peers"): return
	check(sailor.inventory.get_item_count(GameConst.COOKED_FISH[0])==int(mate),"Only the cook receives a meal")
	if not await follow([corridor]): return
	if mate:
		if not await follow([Vector3(2.51,5.6,-3.15), Vector3(2.51,5.6,3.92),
				Vector3(2.12,5.6,3.92), Vector3(2.12,5.6,7.72)]): return
		ship.deck_command("cabin")
		# Keep the passenger asleep beyond the server's 1 m/s sample. On
		# loopback a wake request can otherwise win the very next poll.
		if not await wait_for(func(): return sailor.is_sleeping and ship.velocity.length() > 1.5, 15, "Asleep as the other sailor casts off"): return
		ship.deck_command("wake")
		if not await wait_for(func(): return sailor._boat_standing and not sailor.is_sleeping, 3, "Wake up under way"): return
		if not await follow([Vector3(2.12,5.6,3.92), Vector3(2.51,5.6,3.92), Vector3(2.51,5.6,-3.15)]): return
	if not await follow([Vector3(0,5.6,-3.15), Vector3(0,9.1,4.6), Vessel.Deck.HELM]): return
	if mate:
		var original := ship.occupant
		ship._remote_action("take_helm")
		await create_timer(.4).timeout
		check(ship.has_crew(id) and not ship.is_at_helm(id) and not ship._wheel_free(), "Cannot take an occupied wheel")
		ship.deck_command("lights_off")
		if not await wait_for(func(): return not ship.cabin_lights, 3, "Replicated cabin switch"): return
		check(ship.bridge_lights,"Crew sees the pilot's bridge light with cabins dark")
		await create_timer(.3).timeout
		if not await wait_for(ship._wheel_free, 6, "Wheel becomes available on the remaining client"): return
		ship.request_toggle_stand()
		if not await wait_for(func(): return ship.is_at_helm(id) and not sailor._boat_standing, 4,
				"Take over after disconnect with the normal E command"): return
		await wait_for(func(): return not ship.carries(original) and ship._crew_count() == 1 and ship.is_at_helm(id),
			RELOAD_SECONDS, "Still steering after the skipper rejoins")
		return
	ship.request_toggle_stand()
	if not await wait_for(func(): return ship.is_at_helm(id) and not ship.sleepers.is_empty(), 13, "Skipper at helm, crew in cabin"): return
	var port := ship.GameLang.t("babor", "port ladder")
	check(port in ship.passenger_prompt(), "The bridge reports the server's port landing")
	for command in ["bridge_on","bridge_off","bridge_on"]:
		await create_timer(.35).timeout
		ship.deck_command(command)
		if not await wait_for(func(): return ship.bridge_lights == (command == "bridge_on"), 3, "Skipper: "+command): return
	await create_timer(.35).timeout
	ship.deck_command("anchor_up")
	if not await wait_for(func(): return not ship.anchored, 4, "Weigh anchor"): return
	ship.set_physics_process(false)
	for frame in 48:
		net.rowboat_input.rpc_id(1,Vector2.UP)
		await create_timer(.08).timeout
	check(ship.position.x > ship.mooring.x + 3 and port not in ship.passenger_prompt(),
		"Skipper sees movement and the landing hint clears under way")
	ship.set_physics_process(true)
	await wait_for(func(): return not ship.cabin_lights, 30, "Other sailor reaches the bridge and switches off lights")

func follow(points: Array) -> bool:
	sailor.is_moving = true
	sailor.is_sprinting = true
	for target: Vector3 in points:
		var deadline := Time.get_ticks_msec()+11000
		while Time.get_ticks_msec() < deadline:
			await physics_frame
			var feet := ship.to_local(sailor.position)
			var step := Vector2(feet.x,feet.z).move_toward(Vector2(target.x,target.z),sailor.sprint_speed/60.0)
			var p := ship.step_on_deck(feet,step)
			sailor._boat_local_offset = Vector2(p.x,p.z)
			sailor._boat_local_height = p.y
			if p.distance_to(target) < .035 and ship.standing_offset(ship.local_peer()).distance_to(target) < .055:
				break
		var accepted := ship.standing_offset(ship.local_peer())
		if accepted.distance_to(target) > .06:
			check(false,"Server stopped at %s going to %s" % [accepted,target])
			return false
	sailor.is_moving = false
	sailor.is_sprinting = false
	return true
