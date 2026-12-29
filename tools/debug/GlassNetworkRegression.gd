extends "res://tools/debug/HelicopterNetworkRegression.gd"
## One authoritative rifle shot, two subscribers and a late join. Run again
## with --websocket. No aircraft nearby to trigger the vehicle broad phase.
const Field = preload("res://scripts/Airfield.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const TARGET := Vector3(.8,17.45,-6.56)
const FROM := TARGET+Vector3.FORWARD*5

func _damage(world: Node) -> void:
	world.war_damage = Damage.new()
	world.war_damage.name = "WarDamage"
	world.add_child(world.war_damage)

func _exercise() -> void:
	var server := _world("Host",true)
	current_scene = server
	var port := 19088
	if "--websocket" in OS.get_cmdline_user_args():
		var ws := WebSocketMultiplayerPeer.new()
		if not check(ws.create_server(port,"127.0.0.1")==OK,"WebSocket loopback"):
			return
		server.net.peer = ws
	else:
		var peer: ENetMultiplayerPeer = server.net.peer
		peer.set_bind_ip("127.0.0.1")
		if not check(peer.create_server(0,3)==OK,"ENet loopback"):
			return
		port = peer.host.get_local_port()
	server.multiplayer.multiplayer_peer = server.net.peer
	_damage(server)
	Field.control(server,true,Vector3.ZERO,true)
	var shooter := _world("Shooter",false)
	var witness := _world("Observer",false)
	for client in [shooter,witness]:
		if not await _connect_peer(client,server,port):
			return
		_damage(client)
		Field.control(client,false,Vector3.ZERO,true)
	var host: Damage = server.war_damage
	if not await until(func(): return host._subscribers.size()==2,"Both subscribed"):
		return
	var id: int = shooter.net.get_my_id()
	var proxy: Node3D = server.server_proxies[id]
	proxy.global_position = FROM-Vector3.UP*1.4
	var weapon := PlayerController.RIFLE_NAME
	var inv := [{"name":weapon,"type":"weapon_rifle","quantity":1}]
	var ammo := {"magazine":1}
	var net = shooter.net
	net.sync_player_state.rpc_id(1,id,proxy.position,0.0,"idle","",weapon,"",false,true)
	net.sync_player_inventory.rpc_id(1,inv,100.0,100.0,100.0,"","",weapon,0,false,false,0.0,false,false,{"rifle_ammo":ammo})
	if not await until(func(): return server.net.players[id].get("held_item")==weapon and proxy.has_meta("saved_inventory"),"Regular pose and weapon received"):
		return
	net.player_shot_rifle.rpc_id(1,id,FROM+Vector3.FORWARD*7,Vector3.BACK)
	shooter.war_damage.shatter("LinceControl",2,FROM)
	await create_timer(.14).timeout
	check(host.shattered.is_empty() and shooter.war_damage.shattered.is_empty(),"No arbitrary client damage or remote muzzle")
	net.player_shot_rifle.rpc_id(1,id,FROM,Vector3.BACK)
	if not await until(func(): return witness.war_damage.shattered.has("LinceControl") and shooter.war_damage.shattered.has("LinceControl"),"Validated shot reached both clients"):
		return
	check(not server.has_node("ShatteringGlass") and server.find_children("*","MeshInstance3D",true,false).is_empty(),
		"No effects on dedicated")
	for client in [shooter,witness]:
		check(client.war_damage.shattered==host.shattered and client.has_node("ShatteringGlass")
			and client.war_damage.glazing.LinceControl.broken.size()==1,"One local shatter on "+client.name)
	var late := _world("Late",false)
	if not await _connect_peer(late,server,port):
		return
	_damage(late)
	if not await until(func(): return late.war_damage.shattered==host.shattered,"Damage arrives while scene is loading"):
		return
	Field.control(late,false,Vector3.ZERO,true)
	await physics_frame
	await physics_frame
	var ray := PhysicsRayQueryParameters3D.create(FROM,TARGET+Vector3.BACK*.8,5)
	var glass: WindowGlass = late.war_damage.glazing.LinceControl
	check(not late.has_node("ShatteringGlass") and glass._remaining!=null
		and late.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"Silent open pane for a late arrival")
