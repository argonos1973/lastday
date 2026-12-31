extends "res://tools/debug/SailboatRegression.gd"
## Loopback: --net-server, then --net-client with --driver, --cook and
## --shooter in three processes. Repeat with --websocket on all four.
const Van = preload("res://scripts/CivilVehicle.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const PAD := Vector3(34,.02,43)
const RAW := "Pez crudo"
const RIFLE := PlayerController.M4_NAME
const HELD := "Trapos"

class RoadWorld extends Fixtures.TestWorld:
	var changes := 0
	var hits := 0
	var committed: Dictionary
	func _save_world_change_silent() -> void:
		changes += 1
		committed = JSON.parse_string(JSON.stringify(_collect_server_players()))
	func _net_apply_damage(amount: float, weapon := "") -> void:
		hits += 1
		super(amount,weapon)
	func _on_player_died() -> void:
		game_over = true
		net.notify_death.rpc_id(1)
	func _send_character_appearance() -> void: pass
	func _delayed_send_saved_appearance(_id: int, _cid: String) -> void: pass
	func _send_world_state_to_client(_id: int) -> void: pass

var world: RoadWorld
var net
var van: Van
var actor: PlayerController
var role := ""
var driver := 0
var cook := 0
var shooter := 0
var returning := 0

func run() -> void:
	await _session(false)
	if role=="cook" and not errors:
		await _session(true)
	print("CAMPER_NETWORK_ERRORS=",errors)
	quit(int(errors>0))

func _session(rejoin: bool) -> void:
	var args := OS.get_cmdline_user_args()
	var host := "--net-server" in args
	net = root.get_node("NetworkManager")
	net.close_connection()
	net.set_process(false)
	world = RoadWorld.new()
	world.name = "Main"
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	world.net = net
	world._mp_session = true
	var api := world.multiplayer
	for event in ["peer_connected","peer_disconnected","connected_to_server","server_disconnected","connection_failed"]:
		for connection in api.get_signal_connection_list(event):
			api.disconnect(event,connection.callable)
	net.is_host = host
	net.is_connected = host
	net.is_dedicated_server = host
	net.world_ready = host
	world.war_damage = Damage.new()
	world.war_damage.name = "WarDamage"
	world.add_child(world.war_damage)
	world._create_invisible_collision_box("Road",PAD+Vector3.DOWN,Vector3(90,1,90))
	van = Van.new(true)
	world._register_vehicle(van,world.ground_vehicles,"senda_1",PAD,0)
	if host:
		api.peer_connected.connect(_arrive)
		api.peer_disconnected.connect(net._on_peer_disconnected)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
	else:
		role = "driver" if "--driver" in args else ("cook" if "--cook" in args else "shooter")
		actor = Fixtures.TestPlayer.new()
		world.player = actor
		world.add_child(actor)
		actor.inventory.name = "Inventory"
		actor.stats.set_process(false)
		actor.position = van.to_global(Van.DOORS[3 if role=="cook" else 0])
		if role=="shooter":
			actor.position = _muzzle(false)-Vector3.UP*1.4
		if not rejoin:
			actor.inventory.add_item(Item.create(RAW,"food",.35,2,15) if role=="cook" else Item.create(HELD,"resource",.05,3))
	var error := _open_connection(net,host)
	check(error==OK,"ENet loopback")
	if error==OK:
		api.multiplayer_peer = net.peer
		if host:
			await _serve()
		else:
			await _visit(rejoin)
	world._scene_quitting = true
	world._quit_final_sent = true
	net.close_connection()
	world.queue_free()
	await create_timer(.25).timeout

func _arrive(id: int) -> void:
	if cook:
		returning = id
		net.players[id] = {"pos":PAD,"anim":"idle","name":"Test","last_seen":Time.get_ticks_msec()}
		return
	var cid := "camper-%d"%id
	net.players[id] = {"pos":PAD,"anim":"idle","name":"Test","client_id":cid,"last_seen":Time.get_ticks_msec()}
	world._spawn_server_proxy(id,PAD)
	world.server_proxies[id].set_meta("client_id",cid)
	world.server_proxies[id].set_meta("reconnecting",false)

func _serve() -> void:
	print("CAMPER_READY")
	if not await wait_for(func(): return van._subscribers.size()==3 and world.server_proxies.values().all(
			func(p): return p.get_meta("client_live") and not p.get_meta("saved_inventory",[]).is_empty()),45,"All three inventories"): return
	world._update_server_proxies(0)
	for id in van._subscribers:
		var p: Vector3 = world.server_proxies[id].position
		if p.distance_to(van.to_global(Van.DOORS[0]))<.1:
			driver = id
		elif p.distance_to(van.to_global(Van.DOORS[3]))<.1:
			cook = id
		else:
			shooter = id
	if not driver or not cook or not shooter or not van.try_board(driver) or not van.try_board(cook):
		check(false,"Board wheel and slider")
		return
	var guest: Node3D = world.server_proxies[cook]
	var pilot: Node3D = world.server_proxies[driver]
	var changes := world.changes
	if not await wait_for(func(): return van._stove.flags!=0,6,"Rear cook started"): return
	check(van._stove._cook==cook and van._stove._seconds>9 and not van._stove._fish and not van._stove._heat,
		"Only the guest can light the stove; dedicated host uses no visuals")
	await create_timer(.4).timeout
	check(guest.get_meta("saved_inventory")[0].quantity==2 and not pilot.get_meta("proxy_dead") \
		and pilot.get_meta("proxy_health")==100 and van._stove.flags!=0,"No early claim or client-supplied damage")
	if not await wait_for(func(): return not van._stove.flags,15,"Authority switched off"): return
	var cid: String = guest.get_meta("client_id")
	# The last server save before the receipt must stand on its own if the
	# connection dies before the cook can send the next inventory snapshot.
	var saved: Dictionary = world.committed.get(cid,{})
	var stats: Dictionary = saved.get("extra",{}).get("stats_extra",{})
	check(stats.get("hot_food_charges")==2 and stats.get("hot_food_temp_bonus")==SurvivalStats.HOT_FOOD_BONUS,
		"Save hot food bonus before acknowledging the meal")
	check(world.changes>changes and saved.sailboat.seat==Van.REAR and saved.inventory.size()==2 \
		and saved.inventory[0].name==RAW and saved.inventory[0].quantity==1 \
		and saved.inventory[1].name==GameConst.COOKED_FISH[0] and saved.inventory[1].quantity==1,
		"Save one raw fish and one hot meal in the rear passenger record before dismount")
	if not await wait_for(func(): return pilot.get_meta("proxy_dead"),8,"Driver killed through windscreen"): return
	check(not van.occupant and van._controls==Vector4.ZERO and van.in_camper(cook) and van._glazing.broken.size()==1 \
		and guest.get_meta("proxy_health")==100 and world._dropped_items.size()==1,"Keep camper occupied, release wheel and one drop")
	if not await wait_for(func(): return returning and world.proxy_by_client_id.has(cid),15,"Cook reconnects after the meal"): return
	net.players.erase(cook)
	net.players[returning].client_id = cid
	check(world._match_proxy_to_client(returning,cid) and world.server_proxies[returning]==guest and not van.carries(cook) \
		and van.in_camper(returning) and not van.occupant and not van._stove.flags,"One returning cook, no second meal or driver")
	cook = returning
	if not await wait_for(func(): return net.players[shooter].pos.distance_to(_muzzle(true)-Vector3.UP*1.4)<.1,
			8,"Shooter beside the open slider"): return
	world._update_server_proxies(0)
	if not await wait_for(func(): return van._stove._cook==cook,10,"Guest starts a second portion without a driver"): return
	if not await wait_for(func(): return guest.get_meta("proxy_dead"),8,"Rear passenger killed through slider"): return
	if not await wait_for(func(): return van._subscribers.is_empty(),12,"All clients left"): return
	check(van._crew_count()==0 and not van.occupant and not van._stove.flags and world._dropped_items.size()==3 \
		and world._dropped_items.any(func(d): return d.name==GameConst.COOKED_FISH[0] and d.qty==1) \
		and world._dropped_items.any(func(d): return d.name==RAW and d.qty==1),
		"Death cancels cooking and drops the meal and remaining raw fish once, no reserved camper")

func _heartbeat() -> void:
	if net.is_connected and not actor.is_dead:
		net.sync_player_state.rpc_id(1,net.get_my_id(),actor.position,0.0,"idle","",RIFLE if role=="shooter" else "","")

func _visit(rejoin: bool) -> void:
	if not await wait_for(func(): return net.peer.get_connection_status()==MultiplayerPeer.CONNECTION_CONNECTED,10,"Connected"): return
	net.is_connected = true
	net.connection_succeeded.emit()
	if not await wait_for(func(): return van.visible,10,"Subscribed"): return
	var id: int = net.get_my_id()
	var timer := Timer.new()
	world.add_child(timer)
	timer.timeout.connect(_heartbeat)
	timer.start(.2)
	if rejoin:
		if not await wait_for(func(): return actor.rowing_boat==van and actor.inventory.has_item_name(GameConst.COOKED_FISH[0]),
				10,"Restore the rear seat and meal on a fresh connection"): return
		check(id!=cook and van.in_camper(id) and not van.carries(cook) and not van.occupant and van._glazing.broken.size()==1 \
			and actor.inventory.get_item_count(RAW)==1 and actor.inventory.get_item_count(GameConst.COOKED_FISH[0])==1 \
			and actor.stats.hot_food_charges==2 and actor.stats.hot_food_temp_bonus==SurvivalStats.HOT_FOOD_BONUS,
			"Reconnect with the cracked glass, hot food bonus, exactly one raw fish and one cooked fish")
		_heartbeat()
		check(van.use_galley(id),"Use the saved raw fish again")
	else:
		await _first_meal(id)
		if errors or role=="cook": return
		if not await wait_for(func(): return van.crew[Van.REAR] not in [0,cook],15,"See the same cook return"): return
	cook = van.crew[Van.REAR]
	if role=="shooter":
		actor.position = _muzzle(true)-Vector3.UP*1.4
		_heartbeat()
		if not await wait_for(func(): return van._stove._fish.visible,10,"See second fish before firing"): return
		await create_timer(.65).timeout
		await _shoot(true)
	if not await wait_for(func(): return not van.in_camper(cook),12,"See rear released"): return
	if role!="shooter":
		# Seat release precedes the reliable death notification. The two
		# messages need not arrive in the same poll, especially over TCP.
		if not await wait_for(func(): return actor.is_dead,4,"Receive confirmed death"): return
		check(world.hits==1 and actor.rowing_boat==null,"One wound and one lethal hit")
	else:
		check(not actor.is_dead and world.hits==0,"Shooter not damaged")

func _first_meal(id: int) -> void:
	_heartbeat()
	if role=="shooter":
		net.sync_player_inventory.rpc_id(1,[Item.create(RIFLE,"weapon_rifle",3.1,1).to_dict()],100,90,95,"","",RIFLE,0,
			false,false,0,false,false,{"rifle_ammo":{"m4_magazine":6}})
	else:
		world._sync_local_player_inventory()
	if not await wait_for(func(): return van.occupant!=0 and van.crew[Van.REAR]!=0,15,"Wheel and rear replicated"): return
	driver = van.occupant
	cook = van.crew[Van.REAR]
	if role=="cook":
		await create_timer(.4).timeout
		check(id==cook and van.use_galley(id),"Can cook with a different driver")
	else:
		van._stove._light.rpc_id(1,0)
		net.damage_player.rpc_id(1,driver,100.0,"m4")
	if not await wait_for(func(): return van._stove._heat.visible and van._stove._fish.visible,6,"See pan and fish"): return
	van._stove._claim.rpc_id(1,129)
	if not await wait_for(func(): return not van._stove._heat.visible,15,"See stove go dark"): return
	if role=="cook":
		if not await wait_for(func(): return actor.inventory.has_item_name(GameConst.COOKED_FISH[0]),3,"Reliable meal receipt"): return
		check(actor.inventory.get_item_count(RAW)==1 and actor.stats.hot_food_charges==2,"Consume one unit, receive hot food")
	elif role=="shooter":
		await create_timer(.5).timeout
		await _shoot(false)
	await wait_for(func(): return not van.occupant and van.in_camper(cook),7,"Only wheel released")

func _target(rear: bool) -> Vector3:
	return (Van.REAR_CHAIR+Vector3(0,.98,-.1)) if rear else (van._pilot_seat+Vector3(0,.98,.07))

func _muzzle(rear: bool) -> Vector3:
	var from := _target(rear)+(Vector3.RIGHT*12 if rear else Vector3.FORWARD*14)
	if not rear:
		from.y = 1.6
	return van.to_global(from)

func _shoot(rear: bool) -> void:
	var from := _muzzle(rear)
	for i in 2:
		net.player_shot_rifle.rpc_id(1,net.get_my_id(),from,from.direction_to(van.to_global(_target(rear))))
		await create_timer(.18).timeout
