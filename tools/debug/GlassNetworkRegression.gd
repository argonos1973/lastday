extends "res://tools/debug/HelicopterNetworkRegression.gd"
## Authoritative glass and wall hits, two subscribers and a late join. Run again
## with --websocket. No aircraft nearby to trigger the vehicle broad phase.
const Field = preload("res://scripts/Airfield.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const Stock = preload("res://scripts/SiteStock.gd")
const District = preload("res://scripts/CityBlock.gd")
const TARGET := Vector3(.8,17.45,-6.56)
const FROM := TARGET+Vector3.FORWARD*5
const BAY := "house_1_breach"
const ROOF := "Casa abandonada 1 RoofCollision"

func _damage(world: Node) -> void:
	world.war_damage = Damage.new()
	world.war_damage.name = "WarDamage"
	world.add_child(world.war_damage)
	if not world.net.is_dedicated_server:
		# Las Tejeras normally caches the ruins during loading. A cold GLB
		# read on the shooter can age out the observer's RPC in this shared tree.
		world.war_damage.rubble_mesh("Olmo")

func _house(world: Node) -> void:
	var h: Array = world._HOUSE_SHELL_LAYOUT[0]
	if not world.net.is_dedicated_server:
		world._cover_ground = world.CoverSurface.new()
	world._create_house(Vector3(h[2],0,h[3]),h[0],h[1],h[4],h[5],h[6],world.net.is_dedicated_server)
	# Two supplies from the same vertical stack must land separately.
	Stock.place(world,"shelf","knife",Vector3(h[2],1.6,h[3]))
	Stock.place(world,"floor","ration",Vector3(h[2],.1,h[3]))

func _open_bay(world: Node, live: bool) -> void:
	var bay := world.get_node(BAY) as Node3D
	var point := bay.global_position+Vector3.UP
	var ray := PhysicsRayQueryParameters3D.create(point+Vector3.LEFT,point+Vector3.RIGHT,5)
	check(world.war_damage.marks.is_empty() and world.has_node("Collapse")==live and bay.has_node("Mamposteria")
		and world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),
		"Replicated breach without stale scars or replay on "+world.name)
	var report := world.get_node_or_null("Collapse/Report") as AudioStreamPlayer3D
	check((report and report.stream.resource_path.ends_with("/wall_break.wav")) if live else not report,
		"Loose bricks only for a live breach on "+world.name)

func _block(world: Node) -> void:
	var district := District.new()
	var dedicated: bool = world.net.is_dedicated_server
	if dedicated:
		district.physics = load(District.StructurePhysics.PATH)
	world.add_child(district)
	district.set_process(false)
	var building := district.load_building(1)
	Damage.WallSection.city(world,building,1,{},dedicated)
	world.war_damage.building("city_02",building.global_transform,Vector3(12.8,11,12.8),8,"Venta",[building])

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
	_house(server)
	Field.control(server,true,Vector3.ZERO,true)
	var shooter := _world("Shooter",false)
	var witness := _world("Observer",false)
	for client in [shooter,witness]:
		if not await _connect_peer(client,server,port):
			return
		_damage(client)
		# The observer is still building this district when the wall falls.
		if client == shooter:
			_house(client)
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
	shooter.war_damage.wear(BAY,500.)
	await create_timer(.14).timeout
	check(host.shattered.is_empty() and shooter.war_damage.shattered.is_empty()
		and not shooter.war_damage.is_ruined(BAY) and not host.is_ruined(BAY),"No arbitrary client damage or remote muzzle")
	var source: WindowGlass = host.glazing.LinceControl
	var probe := PhysicsRayQueryParameters3D.create(FROM,TARGET+Vector3.BACK,WindowGlass.LAYER)
	var entry := server.get_world_3d().direct_space_state.intersect_ray(probe)
	if not check(entry.get("collider")==source,"Measured point on raked glass"):
		return
	# As on a moving windscreen, one observer has a more recent transform.
	var moved: WindowGlass = witness.war_damage.glazing.LinceControl
	moved.get_parent().rotate_y(.4)
	moved.get_parent().position.x += .7
	net.player_shot_rifle.rpc_id(1,id,FROM,Vector3.BACK)
	if not await until(func(): return witness.war_damage.shattered.has("LinceControl") and shooter.war_damage.shattered.has("LinceControl"),"Validated shot reached both clients"):
		return
	check(not server.has_node("ShatteringGlass") and server.find_children("*","MeshInstance3D",true,false).is_empty(),
		"No effects on dedicated")
	for client in [shooter,witness]:
		check(client.war_damage.shattered==host.shattered and client.has_node("ShatteringGlass")
			and client.war_damage.glazing.LinceControl.broken.size()==1,"One local shatter on "+client.name)
		var pane: WindowGlass = client.war_damage.glazing.LinceControl
		var spray := client.get_node_or_null("ShatteringGlass/GlassSpray") as CPUParticles3D
		check(spray!=null and pane.to_local(spray.global_position).distance_to(source.to_local(entry.position))<.005
			and spray.direction.dot(pane.global_basis*source.global_basis.inverse()*Vector3.BACK)>.94,
			"Shards follow the entry point and shot in pane coordinates on "+client.name)
	var wall := server.get_node("Casa abandonada 1 Left S0") as StaticBody3D
	var hit: Vector3 = server.get_node(BAY).global_position+Vector3.UP+Vector3.LEFT*.175
	for i in 2:
		host.strike(wall,hit,Vector3.LEFT)
	if not await until(func(): return witness.war_damage.marks.size()==1 and shooter.war_damage.marks.size()==1,
			"Repeated hits share one scar before breakthrough"):
		return
	host.strike(wall,hit,Vector3.LEFT)
	if not await until(func(): return witness.war_damage.is_ruined(BAY) and shooter.war_damage.is_ruined(BAY),
			"Both clients get the breach"):
		return
	_house(witness)
	await physics_frame
	_open_bay(shooter,true)
	_open_bay(witness,false)
	var first: PackedInt32Array = host.debris[BAY].duplicate()
	check(not first.is_empty() and shooter.war_damage.debris==host.debris and witness.war_damage.debris==host.debris,
		"Identical scattered wall pieces during and after assembly")
	check(not server.has_node("Collapse") and not server.get_node(BAY).get_child_count(),"No debris or sound on the authority")
	var late := _world("Late",false)
	if not await _connect_peer(late,server,port):
		return
	_damage(late)
	if not await until(func(): return late.war_damage.shattered==host.shattered and late.war_damage.is_ruined(BAY),"Damage arrives while scene is loading"):
		return
	_house(late)
	Field.control(late,false,Vector3.ZERO,true)
	await physics_frame
	await physics_frame
	_open_bay(late,false)
	check(late.war_damage.debris==host.debris and late.war_damage._ignitions.has(BAY)
		and late.war_damage._dust.is_empty(),"Late observer gets settled fragments and residual fire, not old collapse dust")
	var ray := PhysicsRayQueryParameters3D.create(FROM,TARGET+Vector3.BACK*.8,5)
	var glass: WindowGlass = late.war_damage.glazing.LinceControl
	check(not late.has_node("ShatteringGlass") and glass._remaining!=null
		and late.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"Silent open pane for a late arrival")
	var old_peer: int = late.net.get_my_id()
	late.net.close_connection()
	if not await until(func(): return not host._subscribers.has(old_peer),"Retire the disconnected subscriber"):
		return
	# The two floors and roof no longer funnel all shots into one counter.
	# Fire the final three shells into a second, solid bearing wall.
	var line := PhysicsRayQueryParameters3D.create(Vector3(-23.68,1.4,-25),Vector3(-23.68,1.4,-18),5)
	var flank := server.get_world_3d().direct_space_state.intersect_ray(line)
	if not check(not flank.is_empty() and host._site_of(flank.collider,flank.position,flank.normal)=="house_1","Second support"):
		return
	for i in 2:
		host.strike(flank.collider,flank.position,flank.normal)
	if not await until(func(): return witness.war_damage._wear.get("house_1")==5*Damage.ROUND_DAMAGE,
			"Two real supports carry five rounds"):
		return
	shooter.war_damage.strike(shooter.get_node(str(flank.collider.name)),flank.position,flank.normal)
	check(not shooter.war_damage.is_ruined("house_1") and not host.is_ruined("house_1")
		and witness.war_damage.buildings.supports==host.buildings.supports,"Only the host can finish the house")
	check(shooter.war_damage.rearm("lince",120)==0 and host.rearm("lince",39)==39,"Only the host can draw ammunition")
	host.strike(flank.collider,flank.position,flank.normal)
	if not await until(func(): return witness.has_node("Ruin_house_1") and shooter.has_node("Ruin_house_1"),
			"Both clients receive the collapse"):
		return
	for client in [shooter,witness]:
		var reports: Array[Node] = client.find_children("Report","AudioStreamPlayer3D",true,false)
		check(reports.filter(func(voice): return voice.stream.resource_path.ends_with("/building_collapse.wav")).size()==1,
			"One roof crash, independent of the earlier breach on "+client.name)
	check(host.debris.size()==2 and host.debris.get(BAY)==first and host.debris.has("house_1")
		and not host.is_ruined(BAY),"Retiring a breached wall keeps its original scatter")
	# The roof can come down before the first bricks have landed.
	for peer in [server,shooter,witness]:
		_block(peer)
	host.wear("city_02_upper",3*Damage.ROUND_DAMAGE)
	host.wear("city_02_breach",4*Damage.ROUND_DAMAGE)
	host.wear("city_02",8*Damage.ROUND_DAMAGE)
	if not await until(func(): return witness.has_node("Ruin_city_02") and shooter.has_node("Ruin_city_02"),
			"Both clients receive the two-storey collapse"):
		return
	var pieces := 0
	for key in ["city_02_upper","city_02_breach","city_02"]:
		pieces += host.debris[key].size()/Damage.Scatter.STRIDE
	check(pieces==87,"87 pieces from two floors and the roof")
	var returning := _world("Returning",false)
	if not await _connect_peer(returning,server,port):
		return
	_damage(returning)
	returning.war_damage.assembling = true
	if not await until(func(): return returning.war_damage.is_ruined("house_1"),"Ruin snapshot before map assembly"):
		return
	_house(returning)
	_block(returning)
	Field.control(returning,false,Vector3.ZERO,true)
	returning.war_damage.finish_map()
	await physics_frame
	await physics_frame
	check(not returning.has_node("Collapse") and not server.has_node("Collapse"),"No replay or dedicated effects")
	var landed: Vector3 = server.world_actions_by_id.shelf.global_position
	check(landed.y<.2 and landed.distance_to(server.world_actions_by_id.floor.global_position)>.5,"Separate ground pickups")
	for client in [shooter,witness,returning]:
		check(client.war_damage.debris==host.debris and client.war_damage._ignitions.has("house_1")
			and client.war_damage._demolition.has_node("Debris_"+BAY)
			and client.war_damage._demolition.has_node("Debris_house_1")
			and client.war_damage._demolition.has_node("Debris_city_02_breach")
			and client.war_damage._demolition.has_node("Debris_city_02_upper")
			and client.war_damage._demolition.has_node("Debris_city_02"),
			"Same facade and roof debris on "+client.name)
		check(not client.has_node(BAY) and not client.has_node(ROOF)
			and client.has_node("Ruin_house_1/Debris") and client.war_damage.marks.is_empty()
			and client.war_damage.landings==host.landings
			and client.world_actions_by_id.shelf.global_position.distance_to(landed)<.001,
			"No ghost roof, stale scar or moved supplies on "+client.name)
		check(client.war_damage.stock("lince")==81 and client.war_damage.map_lots()==host.map_lots(),
			"Same base stock and map on "+client.name)
	var now := host._now()
	check(not host.recover(now+86401.),"The connected survivors hold the entire district")
	for actor in server.server_proxies.values():
		actor.position = Vector3(430,0,60)
	host.recover(now+10801.)
	if not await until(func(): return witness.war_damage.buildings.stages.get("house_1")==1 and \
			shooter.war_damage.shattered.is_empty() and returning.war_damage.shattered.is_empty(),"Glass and clearance"):
		return
	var field: Node = witness.war_damage._demolition.get_node("Debris_house_1")
	var batch: MultiMesh = field.get_child(0).multimesh
	check(batch.visible_instance_count>0 and batch.visible_instance_count<batch.instance_count
		and not server.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"New pane and partial debris removal")
	var previous: int = returning.net.get_my_id()
	returning.net.close_connection()
	if not await until(func(): return not host._subscribers.has(previous),"Free a subscriber for a mid-repair join"):
		return
	host.recover(now+21601.)
	if not await until(func(): return shooter.has_node("Patio_house_1") and witness.has_node("Patio_house_1"),
			"Shared scaffold",12000):
		return
	var builder := _world("Worksite",false)
	if not await _connect_peer(builder,server,port):
		return
	server.server_proxies[builder.net.get_my_id()].position = Vector3(430,0,60)
	_damage(builder)
	builder.war_damage.assembling = true
	if not await until(func(): return builder.war_damage.buildings.stages.get("house_1")==2,"Restore active works before assembly"):
		return
	host.recover(now+32401.)
	if not await until(func(): return builder.war_damage.buildings.stages.get("house_1")==3,"New roof during loading"):
		return
	_house(builder)
	_block(builder)
	Field.control(builder,false,Vector3.ZERO,true)
	builder.war_damage.finish_map()
	await physics_frame
	check(not builder.has_node("Collapse") and not builder.has_node("ShatteringGlass"),"Silent worksite join")
	for client in [shooter,witness,builder]:
		check(client.has_node("PatioCubierta_house_1") and not client.has_node("Ruin_house_1")
			and not client.war_damage._demolition.has_node("Debris_house_1") and client.war_damage.map_lots()==host.map_lots()
			and client.world_actions_by_id.shelf.global_position.distance_to(server.world_actions_by_id.shelf.global_position)<.001,
			"Same roof, map and displaced supply on "+client.name)
	host.recover(now+43201.)
	if not await until(func(): return builder.has_node(ROOF) and shooter.has_node(ROOF) and witness.has_node(ROOF) \
			and builder.has_node("Patio_city_02"),"Only the house is finished after 12 hours"):
		return
	host.recover(now+86401.)
	if not await until(func(): return builder.war_damage.ruined.is_empty() and shooter.war_damage.ruined.is_empty() \
			and witness.war_damage.ruined.is_empty(),"City restoration after 24 hours"):
		return
	for client in [server,shooter,witness,builder]:
		check(client.has_node(BAY) and not client.has_node("Patio_city_02") and client.war_damage.map_lots()==host.map_lots()
			and client.war_damage.debris.is_empty() and client.war_damage.landings.is_empty()
			and absf(client.world_actions_by_id.shelf.global_position.y-1.645)<.01,"Clean and stocked once on "+client.name)
	check(not server.war_damage._demolition and server.find_children("*","VisualInstance3D",true,false).is_empty(),
		"No server reconstruction graphics")
	# A late client can be generating terrain while the owner of a damaged
	# section falls and then reopens. No wall exists there yet to clear it.
	var joined: int = builder.net.get_my_id()
	builder.net.close_connection()
	if not await until(func(): return not host._subscribers.has(joined),"Retire the worksite subscriber"):
		return
	host.shatter("house_1_door",0,host.glazing.house_1_door.global_position)
	host.wear("house_1_roof",Damage.ROUND_DAMAGE)
	host.wear(BAY,3*Damage.ROUND_DAMAGE)
	server._track_dropped_item({"id":"late_seeds","name":"Semillas","type":"resource","qty":3,
		"pos":Vector3(-25,1.5,-18),"wetness":.38})
	var buffered: Array = server._world_state_drops().duplicate(true)
	var slow := _world("Slow",false)
	if not await _connect_peer(slow,server,port):
		return
	server.server_proxies[slow.net.get_my_id()].position = Vector3(430,0,60)
	_damage(slow)
	slow.war_damage.assembling = true
	if not await until(func(): return slow.war_damage.is_ruined(BAY) and slow.war_damage.shattered.has("house_1_door"),
			"Receive the damaged doorway before installing its house"):
		return
	host.wear("house_1",6*Damage.ROUND_DAMAGE)
	if not await until(func(): return slow.war_damage.is_ruined("house_1"),"Full collapse while still loading"):
		return
	host.recover(host._now()+21601.)
	if not await until(func(): return slow.war_damage.buildings.stages.get("house_1")==2,
			"Move the dropped seeds before installing the scaffold"):
		return
	host.recover(host._now()+43201.)
	if not await until(func(): return not slow.war_damage.is_ruined("house_1"),"Repair before the terrain is ready"):
		return
	_house(slow)
	slow.war_damage.finish_map()
	# Main applies the older world snapshot only after generating the map.
	slow._net_sync_world_state([],buffered,[],[],[])
	slow._world_resources_ready = true
	slow.war_damage.finish_pickups()
	await physics_frame
	check(slow.war_damage.ruined.is_empty() and slow.war_damage.shattered.is_empty() and slow.war_damage._wear.is_empty()
		and slow.war_damage.debris.is_empty() and not slow.get_node(BAY).has_node("Mamposteria")
		and not slow.has_node("Collapse"),"Do not resurrect the earlier broken bay, roof or glass when assembly finishes")
	var seeds: WorldAction = slow.world_actions_by_id.late_seeds
	check(seeds.global_position.distance_to(server.world_actions_by_id.late_seeds.global_position)<.01
		and not host._sites.house_1.root.contains(seeds.global_position) and seeds.get_meta("item_quantity")==3
		and is_equal_approx(seeds.get_meta("item_wetness"),.38),"Delayed drops keep their condition and latest safe position")
