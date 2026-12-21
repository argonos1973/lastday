extends "res://tools/debug/ServerWorldRegression.gd"
## Three loopback processes: --listen, rower, then --observer during the
## stroke. Pass --websocket to all three to exercise the public transport.
const West = preload("res://scripts/WestTerrain.gd")
const Sites = preload("res://scripts/WestSites.gd")
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const START := Vector3(West.LOWER_GATE + 8, West.TAILWATER - .2, West.LOCK_Z)
const PORT := 19085

class TestNet extends "res://scripts/NetworkManager.gd":
	func _ready() -> void:
		set_process(false)
		multiplayer.peer_disconnected.connect(_on_peer_disconnected)

var world: World
var net: TestNet
var boat: Sites.Skiff
var lock: Sites.Lock

func _wait(condition: Callable, seconds := 6.0) -> bool:
	var until := Time.get_ticks_msec() + int(1000*seconds)
	while not condition.call() and Time.get_ticks_msec() < until:
		await physics_frame
	return condition.call()

func _connect_local(host: bool, ws: bool) -> Error:
	var err: Error
	if ws:
		var socket := WebSocketMultiplayerPeer.new()
		err = socket.create_server(PORT,"127.0.0.1") if host else socket.create_client("ws://127.0.0.1:%d" % PORT)
		net.peer = socket
	else:
		var enet := ENetMultiplayerPeer.new()
		if host:
			enet.set_bind_ip("127.0.0.1")
		err = enet.create_server(PORT,2) if host else enet.create_client("127.0.0.1",PORT)
		net.peer = enet
	if err == OK:
		net.multiplayer.multiplayer_peer = net.peer
	return err

func run() -> void:
	var args := OS.get_cmdline_user_args()
	var host := "--listen" in args
	world = World.new()
	world.name = "RiverTest"
	root.add_child(world)
	current_scene = world
	set_multiplayer(MultiplayerAPI.create_default_interface(),world.get_path())
	net = TestNet.new()
	net.name = "Network"
	world.add_child(net)
	world.net = net
	net.is_host = host
	net.is_connected = host
	net.is_dedicated_server = host
	if host:
		net.multiplayer.peer_connected.connect(func(id: int):
			var proxy := Node3D.new()
			world.add_child(proxy)
			proxy.position = START
			world.server_proxies[id] = proxy
			net.players[id] = {"pos":START,"anim":"idle","last_seen":Time.get_ticks_msec()}
		)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
	else:
		world._mp_session = true
		world.player = Fixtures.TestPlayer.new()
		world.add_child(world.player)
		world.player.position = START
	world.west_terrain = load(West.FILE)
	world.west_terrain.install_floor(world)
	Sites.populate(world,true)
	boat = world.east_boats.west_hall
	lock = world.west_lock
	if host:
		boat.position = START
		boat.rotation.y = -PI/2
	else:
		boat.set_physics_process(false)
	var err := _connect_local(host,"--websocket" in args)
	check(err == OK,"Isolated transport: "+error_string(err))
	if err == OK:
		if host:
			await _listen()
		elif await _wait(func(): return net.get_my_id() > 1):
			net.is_connected = true
			net.players[net.get_my_id()] = {"pos":START}
			net.connection_succeeded.emit()
			await _visit("--observer" in args)
		else:
			check(false,"No loopback connection")
	world._scene_quitting = true
	net.close_connection()
	world.free()
	await process_frame
	print("WEST_LOCK_NET_ERRORS=",failures)
	quit(int(failures != 0))

func _listen() -> void:
	print("LOCK LISTENING")
	if not await _wait(func(): return lock.moving() and boat.occupant > 1,24):
		check(false,"Client did not row into the lock")
		return
	print("LOCK LIFTING")
	var pilot := boat.occupant
	check(await _wait(func(): return net.west_boat_peers.size() == 2,10),"Late subscription")
	check(await _wait(func(): return boat.occupant == 0,12) and lock.moving()
		and not net.west_boat_peers.has(pilot),"Disconnect frees the seat but not the gates")
	check(await _wait(func(): return lock.level == West.RESERVOIR and not lock.moving(),15)
		and absf(boat.position.y+boat.FLOAT_OFFSET-lock.level) < .01,"Abandoned skiff stays afloat")
	await _wait(func(): return net.west_boat_peers.is_empty())

func _visit(observer: bool) -> void:
	check(await _wait(func(): return net.east_boat_states.size() == West.PORTS.size()),
		"Client must get all three berth identities")
	if not observer:
		check(await _wait(func(): return boat.position.distance_to(START) < .2),"Initial dock snapshot")
		boat.interact(world.player)
		if not await _wait(func(): return world.player.rowing_boat == boat):
			check(false,"Rower did not board through RPC")
			return
		var deadline := Time.get_ticks_msec()+22000
		while lock.phase < 11 and Time.get_ticks_msec() < deadline:
			net.rowboat_input.rpc_id(1,Vector2.UP)
			await create_timer(.08).timeout
		check(West.in_lock(boat.position) and lock.moving() and boat.occupant == net.get_my_id(),
			"Authority steers and raises the occupied hull")
		return
	check(await _wait(func(): return lock.moving() and West.in_lock(boat.position) and boat.occupant > 1),
		"Arrival mid-cycle sees the current rower and stroke")
	var worst := 0.0
	var deadline := Time.get_ticks_msec()+22000
	while lock.moving() and Time.get_ticks_msec() < deadline:
		if boat.occupant == 0:
			worst = maxf(worst,absf(boat.position.y+boat.FLOAT_OFFSET-lock.level))
		await process_frame
	print("WEST observer maximum waterline error=",worst)
	check(worst < .16 and boat.occupant == 0 and lock.phase == lock.STROKE
		and West.in_lock(boat.position),"Observer sees the empty boat rise to the open upper gate")
