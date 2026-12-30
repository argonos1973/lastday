extends "res://tools/debug/ShipwreckRegression.gd"
## Loopback: --net-server, --net-client (Apache), --net-client --crew (sleeper).
## Repeat with --websocket on all three. The swimmer reconnects during descent.
var net
var fleet: Array = []
var rider := 0
var returned := 0
var bursts := 0
var exit_point := Vector3.INF

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := "--net-server" in args
	var crew := "--crew" in args
	node_added.connect(func(node):
		if node.name == &"HullExplosion":
			bursts += 1)
	await _session(host,crew,false)
	if crew and not errors:
		await _session(false,true,true)
	print("SHIPWRECK_NETWORK_ERRORS=",errors)
	quit(int(errors > 0))

func _session(host: bool, crew: bool, reconnect: bool) -> void:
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
	world._mp_session = true
	net.is_host = host
	net.is_connected = host
	net.is_dedicated_server = host
	net.world_ready = host
	C.create(world,host)
	world.lake_rowboat = Fixtures.BoatScript.new()
	world.add_child(world.lake_rowboat)
	fleet = [world.lake_rowboat,world.east_boats.eastsail,world.east_boats.eastlarge,world.east_boats.eastfish]
	for i in fleet.size():
		var hull = fleet[i]
		hull.position = OPEN_WATER + Vector3.RIGHT * [-42,-24,-5,30][i]
		hull.rotation.y = PI/2
		hull.set_physics_process(false)
		if hull.has_method("tow_boat") and host:
			hull.towed_boat.position = hull.tender_abeam_position()
	fleet[1].hoist = 1.0
	world._spawn_helicopter("apache_1",OPEN_WATER+Vector3(0,45,91),0)
	gun = world.helicopters.apache_1
	# Hold a fixed hover. Only trigger edges arrive from the pilot, through
	# the real gun RPC; the listener steps fire control and Godot flies the shell.
	gun.set_physics_process(false)
	gun.set_process(false)
	var ladder: Vector3 = fleet[3].to_global(Vector3(7.9,-.42,-10.05))
	if host:
		api.peer_connected.connect(_arrive.bind(ladder))
		api.peer_disconnected.connect(net._on_peer_disconnected)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
	else:
		world.player = Fixtures.TestPlayer.new()
		world.add_child(world.player)
		world.player.position = ladder
	var opened := _open_connection(net,host)
	check(opened == OK,"ENet loopback transport")
	if opened == OK:
		api.multiplayer_peer = net.peer
		if host:
			await _serve()
		else:
			await _watch(crew,reconnect)
	world._scene_quitting = true
	world._quit_final_sent = true
	net.close_connection()
	world.queue_free()
	await create_timer(.6).timeout

func _arrive(id: int, ladder: Vector3) -> void:
	var again := exit_point.is_finite()
	var cid := "sailor-" + str(rider if again else id)
	net.players[id] = {"pos":ladder,"anim":"idle","client_id":cid,"last_seen":Time.get_ticks_msec()}
	if again:
		net.players.erase(rider)
		check(world._match_proxy_to_client(id,cid),"Rebind the same survivor to a new connection")
		returned = id
		world._send_world_state_to_client.call_deferred(id)
	else:
		world._spawn_server_proxy(id,ladder)
		var proxy: Node3D = world.server_proxies[id]
		proxy.set_meta("client_id",cid)
		proxy.set_meta("reconnecting",false)
		proxy.set_meta("saved_inventory",[Item.create("Trapos","resource",.05,3).to_dict()])
		world.lake_rowboat.send_snapshot(id)

func _serve() -> void:
	print("SHIPWRECK_READY")
	var ship = fleet[3]
	if not await wait_for(func(): return gun._subscribers.size()==2 and ship.is_sleeping_aboard(ship.occupant) \
			and net.fishing_boat_peers.size()==2,45,"Two observers, one asleep aboard"): return
	rider = ship.occupant
	for id in gun._subscribers:
		if id != rider:
			gun.occupant = id
	gun.rpm = 1.0
	gun.landed = false
	gun._broadcast(true)
	var rounds := gun.ammo
	var deadline := Time.get_ticks_msec()+12000
	while not ship.destroyed and Time.get_ticks_msec() < deadline:
		await physics_frame
		gun._fire_control(DT)
	check(fleet.all(func(hull): return hull.destroyed and hull.visual==null and not hull._wreck_fx)
		and rounds-gun.ammo == 4 and bursts==0,"Four rounds, four losses, no dedicated presentation")
	if not ship.destroyed: return
	exit_point = world.server_proxies[rider].global_position
	check(world.occupied_boat(rider)==null and not ship.is_towing() and ship.sleepers.is_empty()
		and absf(exit_point.y-C.WATER_Y)<.01, "No berth, bunk or painter after impact")
	if not await wait_for(func(): return world.restored_positions.has(returned),45,"Restored swimmer"): return
	check(world.restored_positions[returned].distance_to(exit_point)<.01 and world.restored_inventory[returned][0].quantity==3
		and world.occupied_boat(returned)==null, "Server restores position and inventory off the vessel")
	await wait_for(func(): return gun._subscribers.is_empty(),30,"Both clients departed")

func _watch(crew: bool, reconnect: bool) -> void:
	if not await wait_for(func(): return net.peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED,8,"Connected"): return
	net.is_connected = true
	net.connection_succeeded.emit()
	if not await wait_for(func(): return gun.visible and fleet.all(func(hull): return hull._last_sequence>=0),10,"Fleet subscribed"): return
	var ship = fleet[3]
	var actor: PlayerController = world.player
	if reconnect:
		check(fleet.all(func(hull): return hull.destroyed and hull.sink_progress>0 and not hull.collision_layer)
			and actor.rowing_boat==null and not ship.is_towing(), "Fresh coast receives all four losses, including the lake")
	else:
		check(not ship.sink_from_cannon(ship.position),"Client cannot destroy a boat")
		if crew:
			ship.interact(actor)
			if not await wait_for(func(): return actor.rowing_boat==ship,6,"Aboard via the ladder"): return
			await create_timer(.35).timeout
			ship.deck_command("deck_sleep")
			if not await wait_for(func(): return actor.is_sleeping,5,"Rest on the deck"): return
		if not await wait_for(func(): return gun.occupant!=0,30,"Pilot in the hover"): return
		for i in fleet.size():
			var hull = fleet[i]
			if not crew:
				var angles := gun._bearing(gun.to_local(hull.to_global(AIM[i])))
				gun._command_gun.rpc_id(1,angles,true)
				gun._command_gun.rpc_id(1,angles,false)
			if not await wait_for(func(): return hull.destroyed,5,TARGETS[i]+": replicated impact"): return
			check(not hull.collision_layer and hull.find_children("HullExplosion","",true,false).size()==1,
				TARGETS[i]+": exactly one blast and no collision")
			await create_timer(.3).timeout
		check(not ship.is_towing() and not world.east_boats.eastfishtender.has_meta("towed_by_large"),
			"The tender is free on both clients")
		if crew:
			actor._sample_wading_depth(.25)
			check(actor.rowing_boat==null and not actor.is_sleeping and actor._is_swimming,
				"The sleeper wakes up swimming")
			return
	if not await wait_for(func(): return ship.sink_progress==1.0,24,"End of descent"): return
	check(bursts==4 and fleet.all(func(hull): return not hull.visible and not hull._wreck_fx),
		"No repeated detonation, boarding or residual fire")
