extends SceneTree
# One process, three isolated physics worlds, real ENet over loopback.
# Godot --headless --path . --script res://tools/debug/HelicopterNetworkRegression.gd

const Fixtures = preload("res://scripts/RowboatRegression.gd")
const PAD := Vector3(15, .02, 12)
const DOOR := PAD + Vector3(2.12, .03, -1.23)

class TestNet extends "res://scripts/NetworkManager.gd":
	func _ready() -> void:
		# Register fixture proxies instead of joining an external game.
		set_process(false)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)

class Aircraft extends "res://scripts/RescueHelicopter.gd":
	var axes := Vector4.ZERO
	func flight_controls() -> Vector4:
		return axes

var errors := 0
var worlds: Array[Node] = []

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> bool:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1
	return ok

func until(test: Callable, label: String, timeout_ms := 4000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_ms
	while not test.call() and Time.get_ticks_msec() < deadline:
		await physics_frame
	return check(test.call(), label)

func _world(label: String, host: bool, main_view: bool = host) -> Fixtures.TestWorld:
	var view: Viewport = root
	if not main_view:
		var client_view := SubViewport.new()
		client_view.name = label + "Viewport"
		client_view.own_world_3d = true
		root.add_child(client_view)
		view = client_view
	var world := Fixtures.TestWorld.new()
	world.name = label
	view.add_child(world)
	var api := MultiplayerAPI.create_default_interface()
	set_multiplayer(api, world.get_path())
	worlds.append(world)
	var net := TestNet.new()
	net.name = "NetworkManager"
	world.add_child(net)
	world.net = net
	net.is_host = host
	net.is_dedicated_server = host
	net.is_connected = host
	net.peer = ENetMultiplayerPeer.new()
	if host:
		api.peer_connected.connect(func(id: int):
			var proxy := CharacterBody3D.new()
			proxy.position = DOOR
			proxy.set_meta("peer_id", id)
			proxy.set_meta("client_id", "helicopter-test-" + str(id))
			world.add_child(proxy)
			world.server_proxies[id] = proxy
			net.players[id] = {"pos": DOOR, "anim": "idle", "last_seen": Time.get_ticks_msec()}
		)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
		world._create_invisible_collision_box("Ground", Vector3(0, -1, 0), Vector3(200, 1, 200))
	else:
		world.player = _avatar(world, false)
	return world

func _avatar(world: Node, remote: bool) -> Fixtures.TestPlayer:
	var actor := Fixtures.TestPlayer.new()
	actor.position = DOOR
	actor.is_puppet = remote
	world.add_child(actor)
	return actor

func _spawn(world: Node, aircraft_id := Aircraft.BOAT_ID, pad := PAD) -> Aircraft:
	var craft := Aircraft.new()
	craft.boat_id = aircraft_id
	craft.name = aircraft_id.to_pascal_case()
	craft.position = pad
	world.helicopters[aircraft_id] = craft
	world.add_child(craft)
	return craft

func _connect_peer(world: Node, host: Node, port: int) -> bool:
	var net = world.net
	if host.net.peer is WebSocketMultiplayerPeer:
		if not check(net.join_game("ws://127.0.0.1:%d" % port), "WebSocket client opened"):
			return false
	else:
		if not check(net.peer.create_client("127.0.0.1", port) == OK, "ENet client opened"):
			return false
		world.multiplayer.multiplayer_peer = net.peer
	if not await until(func(): return net.get_my_id() > 1 and host.net.players.has(net.get_my_id()), "Client registered on the server"):
		return false
	net.is_connected = true
	net.players[net.get_my_id()] = {"pos": DOOR}
	net.connection_succeeded.emit()
	return true

func _run() -> void:
	await _exercise()
	for world in worlds:
		world._scene_quitting = true
		world.net.close_connection()
		if world.get_parent() == root:
			world.queue_free()
		else:
			world.get_parent().queue_free()
	# Give the audio mixer time to release the last rotor playback after queue_free.
	await create_timer(.15).timeout
	print("HELICOPTER_NETWORK_ERRORS=", errors)
	quit(1 if errors else 0)

func _exercise() -> void:
	var server := _world("Server", true)
	current_scene = server
	var port := 19088
	if "--websocket" in OS.get_cmdline_user_args():
		var ws := WebSocketMultiplayerPeer.new()
		if not check(ws.create_server(port,"127.0.0.1")==OK,"Dedicated WebSocket listener"): return
		server.net.peer = ws
	else:
		var peer: ENetMultiplayerPeer = server.net.peer
		peer.set_bind_ip("127.0.0.1")
		if not check(peer.create_server(0, 2) == OK, "Dedicated loopback listener"): return
		port = peer.host.get_local_port()
	server.multiplayer.multiplayer_peer = server.net.peer
	var host := _spawn(server)
	check(host._visual == null and host._linkage == null and host._readout == null, "Dedicated host has no flight deck")
	var pilot := _world("Pilot", false)
	var local := _spawn(pilot)
	local._motion([1, host.global_transform, Vector3.ZERO, 0.0, 1.0, true, 99, DOOR, 0.0, host.MAX_HEALTH, Vector4.ONE])
	check(not local._authority and not local.visible and not local.can_board_from(DOOR)
		and local.occupant == 0 and local._controls == Vector4.ZERO,
		"A joining client neither owns the aircraft nor accepts motion before the handshake")
	if not await _connect_peer(pilot, server, port):
		return
	var id: int = pilot.net.get_my_id()
	var proxy: Node3D = server.server_proxies[id]
	if not await until(func(): return local.visible and local.collision_layer == 1, "Initial subscription shows parked helicopter"):
		return
	local.interact(pilot.player)
	if not await until(func(): return host.occupant == id and local.occupant == id and pilot.player.rowing_boat == local, "Boarding seats the local character through RPC"):
		return
	check(server.piloted_aircraft(id) == host and proxy.position.is_equal_approx(host.pilot_position()), "Host seats registered proxy")
	local.request_service("beam_on")
	if not await until(func(): return host.searchlight and local.searchlight, "Pilot switches the landing light"): return
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	var pan := InputEventMouseMotion.new()
	pan.relative = Vector2(390,-241)
	pilot.player._flight_input(click)
	pilot.player._flight_input(pan)
	click.pressed = false
	pilot.player._flight_input(click)
	var pointed := local.beam_aim
	check(pointed.x < -.25 and pointed.y > Aircraft.BEAM_REST.y and not local.beam_sight,
		"Right drag aims, release leaves the beam in place")
	if not await until(func(): return host.beam_aim.distance_to(pointed)<.001,"Dedicated host receives the gimbal angles"): return
	var observer := _world("Observer", false)
	if not await _connect_peer(observer, server, port):
		return
	var observer_id: int = observer.net.get_my_id()
	check(not local.apply_hull_damage(100, observer_id) and not host.apply_hull_damage(100, id)
		and host.health == host.MAX_HEALTH, "Neither client changes nor a pilot's own hit damage the aircraft")
	check(host.apply_hull_damage(230, observer_id), "Host accepts another player's resolved impact")
	await until(func(): return local.health == host.MAX_HEALTH - 230, "Pilot receives hull damage")
	var remote := _avatar(observer, true)
	observer.remote_players[id] = remote
	var other := _spawn(observer)
	if not await until(func(): return other.occupant == id and remote.rowing_boat == other, "Late observer receives existing pilot"):
		return
	check(other.health == host.health and other._damage_fx._stage == 1
		and not is_instance_valid(host._damage_fx), "Late observer sees smoke, dedicated host creates no effects")
	check(other._searchlight_mount.is_visible_in_tree() and host._searchlight_mount==null and host.save_state().searchlight,
		"Late observer also sees the pilot's light; server keeps logical state only")
	# The late joiner did not experience the preceding hit's momentary pitch.
	check(other.beam_aim.distance_to(pointed)<.001 and other._beam_head.basis.z.dot(local._beam_head.basis.z)>.99999,
		"Late observer sees the same angles relative to the airframe")
	await until(func(): return other._searchlight_mount.global_basis.z.dot(local._searchlight_mount.global_basis.z)>.99999,
		"World axes agree as soon as the impact settles")
	var select_view := InputEventKey.new()
	select_view.physical_keycode = KEY_1
	select_view.pressed = true
	pilot.player._flight_input(select_view)
	await process_frame
	check(pilot.player._flight_view.mode == 1 and remote._flight_view == null and observer.player._flight_view == null
			and not is_instance_valid(other._readout), "Cockpit camera and display remain local to the pilot")
	# Bypass local UX guards to exercise the server's authorization checks.
	var previous_seen: int = server.net.players[observer_id].last_seen
	local.set_physics_process(false) # Prevent the pilot from masking a forged control.
	other._request_seat.rpc_id(1, true)
	other._request_service.rpc_id(1,"beam_off")
	other._steer.rpc_id(1,Vector4.ONE,1)
	other._request_seat.rpc_id(1, false)
	await until(func(): return server.net.players[observer_id].last_seen > previous_seen, "Host processed requests from second peer")
	await create_timer(.12).timeout
	local.set_physics_process(true)
	check(host.occupant == id and other.occupant == id and observer.player.rowing_boat == null and host._controls == Vector4.ZERO,
		"Second peer cannot take the seat, steer or eject its owner")
	check(host.beam_aim.distance_to(pointed)<.001,"Nor can an observer pan the other pilot's beam")
	local.axes = Vector4(0, 0, 0, 1)
	if not await until(func(): return host.position.y > 1.5 and local.position.y > 1 and other.position.y > 1, "Takeoff replicated to both clients", 6000):
		return
	check(host.searchlight and other.searchlight,"A passenger cannot switch off the pilot's light")
	click.pressed = true
	pilot.player._flight_input(click)
	pan.relative = Vector2(-650,-190)
	pilot.player._flight_input(pan)
	click.pressed = false
	pilot.player._flight_input(click)
	await until(func(): return other.beam_aim.distance_to(local.beam_aim)<.001 and \
		other._beam_head.basis.z.dot(local._beam_head.basis.z)>.99999,
		"The observer's reflector follows a sweep in flight")
	click.pressed = true
	pilot.player._flight_input(click)
	pan.relative = Vector2(-5000,5000)
	pilot.player._flight_input(pan)
	var limit := Vector2(Aircraft.BEAM_MAX.x,Aircraft.BEAM_MIN.y)
	local.request_service("beam_off")
	await until(func(): return not host.searchlight and not other._searchlight_mount.visible,"Pilot can turn it off in flight")
	check(other.beam_aim.distance_to(limit)<.001 and host.beam_aim.distance_to(limit)<.001,
		"Aim reaches the stop and survives switching off before the next steering sample")
	var hover_pose := local.rider_pose(pilot.player)
	check(other.rider_pose(remote).left.distance_to(hover_pose.left) < .002, "Observer follows the collective on takeoff")
	await process_frame
	var main := other._main_rotor.basis
	var tail := other._tail_rotor.basis
	await process_frame
	check(not main.is_equal_approx(other._main_rotor.basis) and not tail.is_equal_approx(other._tail_rotor.basis)
		and other._main_rotor.get_node("Shutter").is_visible_in_tree(), "Observer sees both rotors turn between snapshots")
	local.axes = Vector4(.6, .35, 0, 0)
	local._request_seat.rpc_id(1, false)
	if not await until(func(): return host.position.z < PAD.z - 1 and absf(host.rotation.y) > .05, "Pilot controls translation and yaw"):
		return
	await until(func():
		var observed := other.rider_pose(remote)
		return observed.right.z < hover_pose.right.z-.04 and observed.left_foot.z < hover_pose.left_foot.z-.01 \
			and observed.right.distance_to(local.rider_pose(pilot.player).right) < .003,
		"Observer sees the same forward stick and left pedal as the pilot")
	# A brief input interruption should brake the aircraft, not unseat the pilot.
	local.set_physics_process(false)
	await until(func(): return host._controls == Vector4.ZERO, "Stale controls are neutralized", 1500)
	local.axes = Vector4.ZERO
	local.set_physics_process(true)
	if not await until(func():
		return host.velocity.is_zero_approx() and local.position.distance_to(host.position) < .1 \
			and other.position.distance_to(host.position) < .1,
		"Local and observer snapshots converge in hover"):
		return
	check(host.occupant == id and not host.landed and local.occupant == id and other.occupant == id, "Mid-air exit rejected")
	await until(func(): return other.rider_pose(remote).right.distance_to(hover_pose.right) < .001,
		"Observer sees the stick centred after input expires")
	var heading := posmod(roundi(-rad_to_deg(local.global_rotation.y)), 360)
	await until(func(): return is_instance_valid(local._readout) and local._readout.visible \
		and local._readout.heading == heading and local._readout._condition == host.health / host.MAX_HEALTH,
		"Cockpit follows the replicated heading and condition", 1200)
	check(remote.position.distance_to(other.pilot_position()) < .02
		and pilot.player.position.distance_to(local.pilot_position()) < .02
		and proxy.position.distance_to(host.pilot_position()) < .02,
		"Pilot, puppet and proxy stay seated")
	local.axes = Vector4(0, 0, 0, -1)
	if not await until(func(): return host.landed and local.landed and other.landed, "Landing replicated on solid ground"):
		return
	# Passenger phase: a second survivor boards through the cabin door while
	# the pilot holds the seat, rides a short hop and exits on the far side.
	var door_spot: Vector3 = host.to_global(Vector3(1.5, 0, -1.3))
	door_spot.y = host.global_position.y
	observer.player.position = door_spot
	server.server_proxies[observer_id].position = door_spot
	server.net.players[observer_id].pos = door_spot
	other.interact(observer.player)
	if not await until(func(): return host.has_crew(observer_id) and other.has_crew(observer_id) \
			and local.has_crew(observer_id) and observer.player.rowing_boat == other, "Passenger boards beside the pilot through RPC"):
		return
	check(host.crew[0] == observer_id and host.occupant == id, "First passenger takes the copilot seat")
	var copilot_spot := host.rider_position(observer_id)
	check(server.server_proxies[observer_id].position.distance_to(copilot_spot) < .02
		and observer.player.position.distance_to(copilot_spot) < .05,
		"Passenger proxy and avatar sit at the copilot seat")
	local.axes = Vector4(0, 0, 0, 1)
	if not await until(func(): return host.position.y > 3.0, "Short hop with a passenger aboard", 6000):
		return
	check(not host.try_exit(observer_id) and not host.can_board_from(host.pilot_position()),
		"Passengers cannot leave or board an airborne helicopter")
	check(pilot._player_aboard_weather_cover() and observer._player_aboard_weather_cover(),
		"Both clients have weather cover while airborne")
	check(server.server_proxies[observer_id].position.distance_to(host.rider_position(observer_id)) < .02
		and host.carries(observer_id), "Passenger proxy rides the airframe in flight")
	local.axes = Vector4(0, 0, 0, -1)
	if not await until(func(): return host.landed and other.landed, "Hop lands with the passenger aboard"):
		return
	local.axes = Vector4.ZERO
	other.request_exit()
	if not await until(func(): return not host.has_crew(observer_id) and not other.has_crew(observer_id) \
			and not local.has_crew(observer_id), "Passenger exit replicates to every peer"):
		return
	check(host.occupant == id and observer.player.rowing_boat == null
		and server.server_proxies[observer_id].position.distance_to(host.rider_position(id)) > 1.0,
		"Passenger steps out beside the airframe while the pilot keeps the seat")
	check(pilot._player_aboard_weather_cover() and not observer._player_aboard_weather_cover(),
		"Only the pilot remains sheltered after the passenger steps out")
	var passenger_outside: Vector3 = server.server_proxies[observer_id].position
	check(observer.player.position.distance_to(passenger_outside) < .05, "Observer avatar lands at the authoritative exit")
	other.interact(observer.player)
	if not await until(func(): return host.has_crew(observer_id) and observer.player.rowing_boat == other,
			"Passenger reboards before the pilot leaves"):
		return
	local.request_exit()
	if not await until(func(): return not host.occupant and not local.occupant and not other.occupant, "Pilot exits after landing"):
		return
	var parked := host.global_transform
	var outside := proxy.position
	check(pilot.player._flight_view == null and not local._readout.visible, "Landing exit clears the local cockpit")
	check(pilot.player.rowing_boat == null and remote.rowing_boat == null
		and remote.position.distance_to(outside) < .01 and pilot.player.position.distance_to(outside) < .01
		and host.can_board_from(outside), "Exit places both avatars at the authoritative door")
	check(other.rider_pose(observer.player).seat.origin == other.PASSENGER_SEATS[0],
		"An empty pilot seat does not move the copilot onto the controls")
	other.request_exit()
	if not await until(func(): return not host.carries(observer_id) and observer.player.rowing_boat == null,
			"Last passenger can leave without a pilot"):
		return
	passenger_outside = server.server_proxies[observer_id].position
	check(passenger_outside.distance_to(outside) > .8 and observer.player.position.distance_to(passenger_outside) < .05,
		"The last passenger receives their own exit, not the pilot's")
	local.interact(pilot.player)
	local.axes = Vector4(0, 0, 0, 1)
	if not await until(func(): return host.occupant == id and other.position.y > 1.5, "Pilot boards again and takes off"):
		return
	# Only the server knows about this wall. Both clients must still receive
	# the impact once, with the same intensity and the corrected pose.
	var impacts := {}
	host.impacted.connect(func(value): impacts["host"] = value)
	local.impacted.connect(func(value): impacts["pilot"] = value)
	other.impacted.connect(func(value): impacts["observer"] = value)
	var wall := server._create_invisible_collision_box("Wall", parked*Vector3(0,0,-14), Vector3(20,15,.3))
	wall.rotation.y = host.rotation.y
	local.axes = Vector4(1,0,0,0)
	if not await until(func(): return impacts.size() == 3, "Server impact reaches pilot and observer"):
		return
	var post_collision := host.health
	check(post_collision<host.MAX_HEALTH-230 and local.health==post_collision and other.health==post_collision,
		"Impact loss replicates on top of projectile damage")
	local.axes = Vector4.ZERO
	check(impacts.host > .3 and is_equal_approx(impacts.host, impacts.pilot) and is_equal_approx(impacts.host, impacts.observer)
		and (parked.affine_inverse()*host.position).z > -10.0, "Synchronized impact magnitude and rotor clearance")
	pilot.net.close_connection()
	if not await until(func(): return not host.occupant and not other.occupant and server.net.players[id].get("offline", false), "Transport disconnect frees the seat"):
		return
	check(host.landed and host.global_transform.is_equal_approx(parked)
		and other.position.distance_to(parked.origin) < .01 and remote.rowing_boat == null,
		"Observer sees aircraft return to its last landing")
	check(other.rider_pose(remote).right.distance_to(hover_pose.right) < .001,
		"Disconnect resets the stick even when the rotor stops")
	check(proxy.position.distance_to(outside) < .01 and server.net.players[id].pos.distance_to(outside) < .01,
		"Offline character retained safely on land")
	observer.player.position = outside
	server.server_proxies[observer_id].position = outside
	other.interact(observer.player)
	if not await until(func(): return host.occupant == observer_id and observer.player.rowing_boat == other,
		"Second pilot can use the seat after disconnect"):
		return
	# A stale heartbeat can release the seat before the transport disconnects.
	# The same connected player must still receive the authoritative correction.
	other.set_physics_process(false)
	server.net.players[observer_id].last_seen = Time.get_ticks_msec() - host.PEER_TIMEOUT - 1
	await until(func(): return host.occupant == 0, "Expired heartbeat releases the seat")
	if not await until(func(): return other.occupant == 0 and observer.player.rowing_boat == null,
		"Still-connected pilot receives the release", 1500):
		return
	other.set_physics_process(true)
	other.interact(observer.player)
	if not await until(func(): return host.occupant == observer_id and observer.player.rowing_boat == other,
		"Recovered connection can board again without reloading the scene"):
		return
	other.request_exit()
	await until(func(): return not other.occupant and other.rpm == 0.0 and host.rpm == 0.0,
		"Final parked state reaches the client with rotor stopped")
	check(host.health == post_collision and other.health == host.health,
		"Disconnect and reboarding do not repair the aircraft")
	other.interact(observer.player)
	other.axes = Vector4(0,0,0,1)
	if not await until(func(): return host.occupant == observer_id and other.position.y > 4,
			"Take off with a damaged aircraft", 5500):
		return
	other.request_service("beam_on")
	await until(func(): return other.searchlight,"New pilot can switch it on in flight")
	var old_packet := [host._serial, host.global_transform, host.velocity, 0.0, 1.0, false,
		observer_id, Vector3.ZERO, 0.0, host.health]
	check(host.apply_hull_damage(999, 901) and not host.apply_hull_damage(999, 902),
		"Bot finishes existing damage only once")
	await until(func(): return other.destroyed and not other.landed, "Pilot sees loss of control in flight")
	other._motion(old_packet)
	check(other.destroyed and not other.searchlight and not host.searchlight, "Delayed snapshots cannot repair or relight a wreck")
	if not await until(func(): return host.landed and other.landed and not other.occupant,
			"Host resolves the fall with client controls still held"):
		return
	check(other.destroyed and other.rpm == 0.0 and observer.player.rowing_boat == null
		and observer.player._flight_view == null and other._damage_fx._stage == 3
		and observer.player.position.distance_to(server.server_proxies[observer_id].position) < .02,
		"Pilot and proxy leave the wreck together and the cockpit closes")
	other._request_seat.rpc_id(1, true)
	await create_timer(.15).timeout
	check(not host.occupant and not other.occupant, "A new seat request cannot reuse a wreck")
	var late := _world("Late", false)
	if not await _connect_peer(late, server, port):
		return
	var late_view := _spawn(late)
	await until(func(): return late_view.visible and late_view.destroyed, "Wreck reaches a late joiner")
	check(not is_instance_valid(late_view._damage_fx._burst) and late_view.position.distance_to(host.position) < .02
		and not late_view._visual.is_visible_in_tree() and late_view._damage_fx._wreck.is_visible_in_tree()
		and late_view._damage_fx._glow.is_visible_in_tree() and host._damage_fx==null,
		"A late joiner gets the crash site without replaying the destruction")
	await _exercise_fleet(server, observer, late)
	var legacy_axes := Vector4(.4, -.3, .2, .1)
	late_view._motion([late_view._serial + 1, parked, Vector3.ZERO, 0.0, 1.0, true,
		id, outside, 0.0, host.MAX_HEALTH, legacy_axes])
	check(late_view._controls == legacy_axes and late_view._crew_count() == 0,
		"Pre-cabin motion packets still drive a remote pilot's controls")
	# When several clients leave together, a second transport can already be
	# closing while the server still has its aircraft subscription.
	var departing: int = late.net.get_my_id()
	if server.net.peer is WebSocketMultiplayerPeer:
		server.net.peer.get_peer(departing).close()
	else:
		server.net.peer.get_peer(departing).peer_disconnect()
	check(not server.net.peer_alive(departing), "A closing peer cannot receive an aircraft or player snapshot")
	await until(func(): return not host._subscribers.has(departing), "Final disconnect removes the subscription")

func _exercise_fleet(server: Node, first: Node, second: Node) -> void:
	var summit := _spawn(server, Aircraft.SUMMIT_ID, Vector3(-45, .02, 35))
	var city := _spawn(server, Aircraft.CITY_ID, Vector3(55, .02, -40))
	var first_id: int = first.net.get_my_id()
	var second_id: int = second.net.get_my_id()
	# Different creation order on the two clients; the snapshots must use
	# stable node paths, not the spawn order or a shared serial number.
	var remote_city := _spawn(first, city.boat_id, Vector3.ZERO)
	var local_summit := _spawn(first, summit.boat_id, Vector3.ZERO)
	var remote_summit := _spawn(second, summit.boat_id, Vector3.ZERO)
	var local_city := _spawn(second, city.boat_id, Vector3.ZERO)
	if not await until(func(): return remote_city.position == city.position and local_city.position == city.position \
			and local_summit.position == summit.position and remote_summit.position == summit.position,
			"Both clients receive each parked aircraft through its own subscription"):
		return
	first.player.position = summit.to_global(Aircraft.EXIT_DOORS[0])
	second.player.position = city.to_global(Aircraft.EXIT_DOORS[1])
	server.server_proxies[first_id].position = first.player.position
	server.server_proxies[second_id].position = second.player.position
	local_summit.interact(first.player)
	local_city.interact(second.player)
	if not await until(func(): return local_summit.occupant == first_id and remote_summit.occupant == first_id \
			and remote_city.occupant == second_id and local_city.occupant == second_id \
			and first.player.rowing_boat == local_summit and second.player.rowing_boat == local_city,
			"Two simultaneous pilots each take the intended aircraft"):
		return
	server.server_proxies[first_id].position = city.to_global(Aircraft.EXIT_DOORS[0])
	check(not city.try_board(first_id) and server.piloted_aircraft(first_id) == summit,
		"Even a proxy at another door cannot occupy two aircraft")
	remote_city._steer.rpc_id(1, Vector4.ONE)
	local_summit.axes = Vector4(0, 0, 0, 1)
	if not await until(func(): return summit.position.y > 2.0 and remote_summit.position.y > 1.0,
			"The summit aircraft takes off and replicates to the city pilot", 6000):
		return
	local_summit.axes = Vector4.ZERO
	check(city.landed and city._controls == Vector4.ZERO and server.rescue_helicopter.destroyed,
		"Controls do not move the other pilot's aircraft or revive the Cayo wreck")
	local_city.axes = Vector4(0, 0, 0, 1)
	await until(func(): return city.position.y > 2.0 and remote_city.position.y > 1.0, "Both aircraft can fly together")
	local_city.axes = Vector4.ZERO
	city.apply_hull_damage(85, first_id)
	await until(func(): return remote_city.health == city.MAX_HEALTH - 85 and local_city.health == remote_city.health \
			and local_summit.health == summit.MAX_HEALTH,
		"Damage replicates only to the struck aircraft")
	first.net.close_connection()
	await until(func(): return summit.landed and not remote_summit.occupant and not city.landed and city.occupant == second_id \
			and not city._subscribers.has(first_id) and not summit._subscribers.has(first_id),
		"A disconnect parks only the departed pilot and releases every subscription")
	local_city.axes = Vector4(0, 0, 0, -1)
	await until(func(): return city.landed and local_city.landed, "The city pilot can still land")
	local_city.request_exit()
	await until(func(): return not city.occupant and second.player.rowing_boat == null, "The remaining pilot exits independently")
