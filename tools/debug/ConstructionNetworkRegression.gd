extends "res://tools/debug/HelicopterNetworkRegression.gd"
## Two human peers, three physics worlds and a new connection ID. Only the
## host advances long jobs. Repeat with -- --websocket and with a renderer.
## For separate Linux packs start --net-server, then --net-client after
## CONSTRUCTION_READY. Keep real timers for the lock and the galley, then
## reconnect the sleeping cook with a fresh connection and inventory.
const Site = preload("res://scripts/construction/Site.gd")
const Building = preload("res://tools/debug/ConstructionRegression.gd")
const Vega = preload("res://scripts/CivilVehicle.gd")
const POINT := Vector3(66,0,74)
const PARKING := POINT+Vector3.LEFT*13
const CABIN := POINT+Vector3.RIGHT*13
const CLOTH := "Tela de camuflaje"
var host
var ledger: Site
var port := 19168
var replies := {}

class Builder extends Fixtures.TestPlayer:
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
		inventory = Inventory.new()
		inventory.name = "Inventory"
		add_child(inventory)
		stats = SurvivalStats.new()
		add_child(stats)
		stats.set_process(false)

func _avatar(world: Node, remote: bool) -> Fixtures.TestPlayer:
	var actor := Builder.new()
	actor.is_puppet = remote
	world.add_child(actor)
	return actor

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	if OS.has_feature("dedicated_server"):
		root.get_node("NetworkManager").close_connection()
	if "--net-server" in args:
		await _serve_gate()
	elif "--net-client" in args:
		await _visit_gate()
		if not errors:
			await create_timer(.3).timeout
			await _visit_gate(true)
	else:
		await _exercise()
	for world in worlds:
		world._scene_quitting = true
		world.net.close_connection()
		if world.get_parent() == root:
			world.queue_free()
		else:
			world.get_parent().queue_free()
	await create_timer(.15).timeout
	print("CONSTRUCTION_NETWORK_ERRORS=",errors)
	quit(int(errors>0))

func _install(world: Node) -> Site:
	var site := Site.new()
	site.name = "Construction"
	world.construction = site
	world.add_child(site)
	return site

func _place(client: Node, p: Vector3) -> void:
	var peer: int = client.net.get_my_id()
	host.server_proxies[peer].position = p
	client.player.position = p
	host.net.players[peer].pos = p

func _join(label: String, identity: String, at: Vector3):
	var client := _world(label,false)
	if not await _connect_peer(client,host,port):
		return null
	var peer: int = client.net.get_my_id()
	client.net.client_id = identity
	var proxy: Node3D = host.server_proxies[peer]
	proxy.set_meta("client_live",true)
	proxy.set_meta("has_real_pos",true)
	proxy.set_meta("client_id",identity)
	proxy.set_meta("proxy_health",100.)
	proxy.set_meta("saved_inventory",[])
	_place(client,at)
	var site := _install(client)
	site.completed.connect(func(error): replies[peer] = error)
	if not await until(func(): return site.synced and site.rows.size()==ledger.rows.size(),"Personal snapshot: "+label):
		return null
	return client

func _issue(client: Node, req: Dictionary) -> void:
	replies.erase(client.net.get_my_id())
	client.construction.request(req)

func _hears(client: Node, clip := "", point := Vector3.INF) -> bool:
	var voices: Array = client.construction.view.get_children().filter(func(n): return n is AudioStreamPlayer3D and n.playing)
	if clip.is_empty():
		return voices.is_empty()
	return voices.size()==1 and voices[0].stream.resource_path.ends_with("/"+clip+".wav") \
		and (not point.is_finite() or voices[0].global_position.is_equal_approx(point))

func _fell_and_cancel(worker: Node, observer: Node) -> bool:
	var origin: Vector3 = worker.player.position
	var trunk := origin+Vector3.BACK*10.
	host._register_batched_tree(0,Transform3D(Basis.IDENTITY,trunk),true)
	_place(worker,trunk+Vector3.BACK*1.5)
	var peer: int = worker.net.get_my_id()
	var tree := ledger.supplies.tree_near(host.server_proxies[peer])
	var axe := Item.create("Hacha","tool_axe",1.2) as Item
	worker.player.inventory.items.append(axe)
	worker.player._held_item_reference = axe
	_issue(worker,{"op":"Fell","target":tree})
	if not await until(func(): return worker.construction._working,"Begin felling with the equipped axe"): return false
	if worker.construction.rendered and not await until(func(): return _hears(worker,"axe",trunk+Vector3.UP) \
			and _hears(observer,"axe",trunk+Vector3.UP),"Both listeners hear one axe at the tree, not a pickaxe"): return false
	worker.construction.cancel()
	if not await until(func(): return replies.has(peer) and not replies[peer].is_empty() and ledger.work.reserved.is_empty(),
			"Cancel the cut and release the tree"): return false
	if worker.construction.rendered and not await until(func(): return _hears(worker) and _hears(observer),
			"The axe stops for both listeners"): return false
	worker.player._held_item_reference = null
	worker.player.inventory.items.erase(axe)
	worker._sync_local_player_inventory()
	_place(worker,origin)
	return check(ledger.supplies.mature(tree) and axe.durability==100.,"Interrupted felling preserves the tree and axe")

func _finish(client: Node, accepted: bool, label: String) -> bool:
	var peer: int = client.net.get_my_id()
	var end := Time.get_ticks_msec()+(4000 if ledger!=null else 16000)
	while not replies.has(peer) and Time.get_ticks_msec()<end:
		if ledger!=null and ledger.work.jobs.has(peer) and client.construction._working:
			ledger.work.jobs[peer].due = 0
		await physics_frame
	var message: String = replies.get(peer,"no reply")
	return check(replies.has(peer) and accepted==message.is_empty() and not client._inventory_change_pending,
		label+(" / "+message if not message.is_empty() else ""))

func _order(client: Node, req: Dictionary, label: String, accepted := true) -> bool:
	_issue(client,req)
	return await _finish(client,accepted,label)

func _act(client: Node, target: Dictionary, op: String, label: String, accepted := true, pin := "") -> bool:
	return await _order(client,{"target":target.id,"rev":target.rev,"op":op,"pin":pin},label,accepted)

func _cross(client: Node, opened: bool) -> bool:
	var peer: int = client.net.get_my_id()
	var from: Vector3 = client.player.position
	var to := from+Vector3.FORWARD*4.6
	var yaw := .65 if opened else .32
	client.net.sync_player_state.rpc_id(1,peer,to,yaw,"walk","","","")
	if not await until(func(): return is_equal_approx(host.net.players[peer].get("rot",0.),yaw),"Position packet received"): return false
	var accepted: Vector3 = host.net.players[peer].pos
	if not check(accepted.is_equal_approx(to if opened else from),"Server crossing follows gate, open=%s"%opened): return false
	_place(client,from)
	client.net.final_player_state.rpc_id(1,to,yaw+.1,"idle","","","")
	if not await until(func(): return is_equal_approx(host.net.players[peer].get("rot",0.),yaw+.1),"Reliable final position received"): return false
	var saved: Vector3 = host.server_proxies[peer].get_meta("saved_pos")
	_place(client,from)
	return check(saved.is_equal_approx(accepted),"The final saved pose respects the same gate, open=%s"%opened)

func _house(client: Node) -> String:
	var outside := CABIN+Vector3.BACK*2.8
	_place(client,outside)
	ledger.supplies.load_at(outside,Site.Book.STOCK,0)
	for i in 4: ledger.supplies.load_at(outside,{"M":4,"P":4},0)
	for i in 8: ledger.supplies.load_at(outside,{"V":2,"T":4},0)
	ledger.supplies.load_at(outside,{"T":16},0)
	ledger.commit()
	if not await _order(client,{"op":"Foot","point":CABIN},"Lay cabin footings"): return ""
	var base: Dictionary = ledger.bases.values().back()
	for op in ["Floor","Frame","Jamb","Leaf"]:
		if not await _order(client,{"op":op,"base":base.id},"Fit "+op): return ""
	var door := ledger.rules.find(base.id,"Leaf")
	if not await _act(client,door,"Dial","Fit cabin lock",true,"0148"): return ""
	if not await _act(client,door,"Toggle","Unlock cabin",true,"0148"): return ""
	var inside: Vector3 = base.pos
	_place(client,inside)
	if not await _act(client,door,"Toggle","Close from inside"): return ""
	ledger.supplies.load_at(inside,Site.Book.STOCK,0)
	for i in 3: ledger.supplies.load_at(inside,{"V":2},0)
	ledger.supplies.load_at(inside,{"V":1},0)
	for i in 6: ledger.supplies.load_at(inside,{"T":15},0)
	for i in 2: ledger.supplies.load_at(inside,{"J":2},0)
	ledger.commit()
	for side in [1,2,3]:
		if not await _order(client,{"op":"Wall","side":side,"base":base.id},"Enclose cabin side %d"%side): return ""
	if not await _order(client,{"op":"Crate","side":1,"base":base.id},"Build a chest by the door"): return ""
	if not await _order(client,{"op":"Roof","base":base.id},"Finish the cabin over the chest"): return ""
	if not check(client.construction.rules.has(base.id,"Bed",0,2) and client.construction.rules.has(base.id,"Stove",0,3),
			"Both fittings arrive with the roof, before the completion receipt"): return ""
	var chest := ledger.rules.find(base.id,"Crate",0,1)
	var peer: int = client.net.get_my_id()
	var stone: Dictionary = Item.create("Piedra","resource",.45).to_dict()
	host.server_proxies[peer].set_meta("saved_inventory",[stone])
	if not check(host._net_backpack_store(peer,"work_"+chest.id,stone,0,[]),"Store a stone before reconnect"): return ""
	return chest.id

func _access_chest(builder: Node, visitor: Node, id: String) -> bool:
	var chest: Dictionary = ledger.rows[id]
	var door := ledger.rules.find(chest.base,"Leaf")
	var stash := "work_"+id
	var sealed: Vector3 = ledger.bases[chest.base].pos+Vector3.BACK*2.14
	_place(visitor,sealed)
	var peer: int = visitor.net.get_my_id()
	if not check(chest.contents.size()==1 and sealed.distance_to(chest.pos)<2.6 \
			and not host._net_backpack_take(peer,stash,0,chest.contents),"Closed leaf blocks a withdrawal even in reach"): return false
	if not check(visitor.construction.chests[stash].get_meta("contents").is_empty(),"A late joiner cannot read a private chest"): return false
	if not await _act(visitor,chest,"Inspect","No chest inspection through the door",false): return false
	var owner: int = builder.net.get_my_id()
	var second: Dictionary = Item.create("Cerillas","tool_matches",.05).to_dict()
	host.server_proxies[owner].set_meta("saved_inventory",[second])
	if not check(host._net_backpack_store(owner,stash,second,0,chest.contents),"Deposit while the door is locked"): return false
	if not await _act(visitor,door,"Toggle","Open the restored cabin",true,"0148"): return false
	visitor.net.flush_regrowth_events(visitor)
	if not check(visitor.construction.chests[stash].get_meta("contents").is_empty(),"Private changes stayed inside the closed cabin"): return false
	if not await _act(visitor,chest,"Inspect","Look into the chest through the open doorway"): return false
	visitor.net.flush_regrowth_events(visitor)
	var seen: Array = visitor.construction.chests[stash].get_meta("contents")
	return check(seen==chest.contents and seen.size()==2 and host._net_backpack_take(peer,stash,0,seen) \
		and not host._net_backpack_take(peer,stash,0,seen) and chest.contents==[second],"One authorised withdrawal, no replay")

func _share_room(a: Node, b: Node, id: String) -> bool:
	var at: Vector3 = ledger.bases[id].pos
	var bed := ledger.rules.find(id,"Bed",0,2)
	var stove := ledger.rules.find(id,"Stove",0,3)
	for client in [a,b]:
		client._world_resources_ready = true
		client._has_received_spawn_pos = true
		var site: Site = client.construction
		if not check(site.bodies.has_all([bed.id,stove.id]) and site.rows.values().filter(
				func(row): return row.kind in Site.Book.FITTED).size()==2 and site.bodies[bed.id].has_node("BedInteractable"),
				"Exactly one bed and one galley after replay or reconnect"): return false
	_place(b,at+Vector3.FORWARD*1.82)
	if not await _act(b,bed,"Rest","No remote sleep through the rear wall",false): return false
	_place(a,at+Vector3.RIGHT*.22)
	_place(b,at+Vector3.LEFT*.22)
	var aid: int = a.net.get_my_id()
	var bid: int = b.net.get_my_id()
	for client in [a,b]:
		_issue(client,{"op":"Rest","target":bed.id,"rev":bed.rev})
	if not await until(func(): return replies.has_all([aid,bid]) and ledger.work.settling.is_empty(),
			"Resolve simultaneous attempts to use a single bed"): return false
	var sleeper: Node = a if a.player.is_sleeping else b
	var observer: Node = b if sleeper==a else a
	var peer: int = sleeper.net.get_my_id()
	var pillow := Site.Book.anchor(bed)
	if not check(sleeper.player.is_sleeping_on_bed and not observer.player.is_sleeping and replies[peer].is_empty()
			and not replies[observer.net.get_my_id()].is_empty() and ledger.rules.bed_busy(bed)
			and host.server_proxies[peer].position.is_equal_approx(pillow),
			"One sleeper on the mattress and one refusal"): return false
	sleeper._sync_local_player_state()
	if not await until(func(): return observer.net.players.get(peer,{}).get("anim")==PlayerController.HOUSE_SLEEP \
			and observer.net.players[peer].pos.is_equal_approx(pillow),"The spectator receives the curled pose on the bed"): return false
	# Neither kind of position packet grants a bed. The reliable order that
	# follows also makes sure the host has processed the final snapshot.
	var visitor: int = observer.net.get_my_id()
	observer.net.sync_player_state.rpc_id(1,visitor,pillow,.3,PlayerController.HOUSE_SLEEP,"","","",false,false,true)
	observer.net.final_player_state.rpc_id(1,pillow,.3,PlayerController.HOUSE_SLEEP,"","","",true)
	if not await _act(observer,bed,"Rest","A settled sleeper keeps the bed",false): return false
	if not check(host.server_proxies[visitor].position.is_equal_approx(observer.player.position)
			and not host.net.players[visitor].get("sleeping",false) and not host.server_proxies[visitor].get_meta("saved_sleeping",false),
			"Position updates cannot claim the other player's mattress"): return false
	observer.net.final_player_state.rpc_id(1,pillow,.3,"idle","","","",false)
	if not await _act(observer,bed,"Rest","Reject a second sleeper after an idle update",false): return false
	if not check(host.server_proxies[visitor].position.is_equal_approx(observer.player.position),
			"An awake position cannot overlap an occupied bed"): return false
	sleeper.player.stop_sleep()
	if not await until(func(): return not ledger.rules.bed_busy(bed) and not host.server_proxies[peer].get_meta("saved_sleeping") \
			and host.server_proxies[peer].position.distance_to(at)<.1,"Wake in the aisle on the server"): return false
	return await _share_stove(a,b,stove,at)

func _share_stove(a: Node, b: Node, stove: Dictionary, at: Vector3) -> bool:
	var req := {"op":"Cook","target":stove.id,"rev":stove.rev,"slot":0}
	for client in [a,b]:
		client.player.inventory.add_item(Item.create("Pez crudo","food",.55,2,24.))
	_place(b,at+Vector3.LEFT*1.8)
	if not await _order(b,req,"No cooking from outside even in reach of the pan",false): return false
	_place(b,at+Vector3.LEFT*.2)
	_issue(a,req)
	var aid: int = a.net.get_my_id()
	if not await until(func(): return replies.has(aid) or (a.construction._working and b.construction.pans.has(stove.id)),
			"Receive the cooking decision"): return false
	if not check(not replies.has(aid),"A visitor sees the pan light up from the open doorway"): return false
	if not await _order(b,req,"A second cook cannot take the pan",false): return false
	ledger.work.jobs[aid].due = Time.get_ticks_msec()+4500
	var c = await _join("Diner","diner",at+Vector3.BACK*.5)
	if c==null: return false
	if not await until(func(): return c.construction.pans.get(stove.id,{}).get("fish",false),
			"Join a hot kitchen without receiving anyone's food"): return false
	var left := int(c.construction.pans[stove.id].get("due",0))-Time.get_ticks_msec()
	if not check(left>0 and left<=4500,"A late arrival sees only the remaining cooking time"): return false
	if a.construction.rendered:
		for client in [a,b,c]:
			if not check(client.construction.bodies[stove.id].visual.has_node("Meal") and _hears(client),
					"All clients see food without hearing a construction tool"): return false
	if not await _finish(a,true,"Finish a single fish from a stack of two"): return false
	var cook: Node3D = host.server_proxies[a.net.get_my_id()]
	if not await until(func(): return c.construction.pans.is_empty() and b.construction.pans.is_empty() \
			and cook.get_meta("saved_inventory")==a.player.inventory.to_array(),
			"Server, cook and both observers agree after serving"): return false
	if not check(a.player.inventory.get_item_count("Pez crudo")==1 and a.player.inventory.get_item_count("Pez cocinado")==1
			and a.player.stats.hot_food_charges==2 and cook.get_meta("saved_extra").stats_extra.hot_food_charges==2
			and b.player.inventory.get_item_count("Pez crudo")==2 and c.player.inventory.items.is_empty(),
			"One hot meal only in the cook's saved inventory"): return false
	c.player.inventory.add_item(Item.create("Carne cruda de ciervo","food",.34,1,10.))
	if not await _order(c,req,"The open leaf still blocks use from directly behind it",false): return false
	_place(c,at+Vector3.FORWARD*.18)
	_issue(c,req)
	if not await until(func(): return c.construction._working and not a.construction.pans.get(stove.id,{}).get("fish",true),
			"Next cook puts meat on the same pan"): return false
	var diner: Node3D = host.server_proxies[c.net.get_my_id()]
	c.net.close_connection()
	return await until(func(): return ledger.pans.is_empty() and ledger.work.reserved.is_empty() \
		and a.construction.pans.is_empty() and b.construction.pans.is_empty() \
		and diner.get_meta("saved_inventory")==c.player.inventory.to_array(),
		"Disconnect turns off the galley and keeps the raw meat")

func _second_gate(a: Node, b: Node, base: Dictionary, near: Vector3) -> String:
	var at := near+Vector3.RIGHT*2.84
	_place(a,at+Vector3.LEFT*.42)
	_place(b,at+Vector3.RIGHT*.42)
	for stock in [{"V":1,"P":4},{"T":14}]:
		ledger.supplies.load_at(at,stock,0.)
	ledger.commit()
	if not await _order(a,{"op":"Stretch","base":base.id},"Share the existing fence post"): return ""
	var posts: Dictionary = ledger.bases.values().back()
	if not await _order(a,{"op":"Fence","base":posts.id},"Second panel"): return ""
	var gate := ledger.rules.find(posts.id,"Fence")
	if not await _act(a,gate,"Gate","Second double gate"): return ""
	_issue(a,{"op":"Dial","target":gate.id,"rev":gate.rev,"pin":"0084"})
	if not await until(func(): return a.construction._working,"Time the installation on the host"): return ""
	if a.construction.rendered and not await until(func(): return _hears(a,"fittings") and _hears(b,"fittings"),
			"One metallic cue per listener for the lock"): return ""
	var job: Dictionary = ledger.work.jobs[a.net.get_my_id()]
	check(not job.req.has("pin") and not job.lock.has("pin") and gate.mode.is_empty(),
		"No digits retained by the work queue or premature lock")
	if not await _finish(a,true,"Install a sealed four-digit code"): return ""
	if not await until(func(): return b.construction.rows[gate.id].mode=="Dial","Visitor sees the combination lock"): return ""
	var remote: Dictionary = b.construction.rows[gate.id]
	check(not remote.has("salt") and not remote.has("check") and not remote.has("pin") and not gate.open,
		"The closed gate replicates without code or verifier")
	if not await _act(a,gate,"Toggle","Wrong code rejected for the owner",false,"0000"): return ""
	if not await _act(b,gate,"Toggle","A key to another gate grants no access",false): return ""
	var neighbour := ledger.rules.find(base.id,"Gate")
	_place(a,near+Vector3.LEFT*.42)
	if not await _act(a,neighbour,"Toggle","Open the keyed gate beside the dial"): return ""
	if not await _act(b,gate,"Toggle","Guest can open with both initial zeroes",true,"0084"): return ""
	check(neighbour.open and gate.open,"Adjacent gates swing independently on their shared post")
	if not await _act(a,neighbour,"Toggle","Close the keyed gate with the other one open"): return ""
	_place(a,at+Vector3.LEFT*.42)
	if not await _act(a,gate,"Toggle","Closing resets the combination",true): return ""
	if not await _act(b,gate,"Toggle","The code is required again",false): return ""
	_place(a,near+Vector3.LEFT*.42)
	_place(b,near+Vector3.RIGHT*.42)
	return gate.id

func _listen(fixed_port: bool) -> bool:
	host = _world("Host",true)
	current_scene = host
	if "--websocket" in OS.get_cmdline_user_args():
		host.net.peer = WebSocketMultiplayerPeer.new()
		if not check(host.net.peer.create_server(port,"127.0.0.1")==OK,"WebSocket loopback"): return false
	else:
		host.net.peer.set_bind_ip("127.0.0.1")
		if not check(host.net.peer.create_server(port if fixed_port else 0,3)==OK,"ENet loopback"): return false
		port = host.net.peer.host.get_local_port()
	host.multiplayer.multiplayer_peer = host.net.peer
	ledger = _install(host)
	return true

func _serve_gate() -> void:
	if not _listen(true): return
	var near := POINT+Vector3.BACK*2.3
	host.multiplayer.peer_connected.connect(func(id: int):
		if host.proxy_by_client_id.has("builder"):
			check(host._match_proxy_to_client(id,"builder"),"Reclaim the sleeping cook")
			return
		var proxy: Node3D = host.server_proxies[id]
		proxy.position = near
		host.net.players[id].pos = near
		proxy.set_meta("client_id","builder")
		proxy.set_meta("client_live",true)
		proxy.set_meta("proxy_health",100.))
	var base := ledger.create("Stakes",POINT,0.)
	base.merge({"mask":3,"owner":"builder","crew":[]},true)
	ledger.put(base)
	var gate := ledger.create("Gate",POINT,0.)
	gate.base = base.id
	ledger.put(gate)
	ledger.supplies.load_at(near,Site.Book.STOCK,0)
	ledger.commit()
	ledger.publish()
	print("CONSTRUCTION_READY")
	if not await until(func(): return gate.mode=="Dial","Received a completed lock order",45000): return
	check(not ResourceLoader.has_cached("res://assets/audio/construction/fittings.wav"),
		"Dedicated lock installation does not load its audio")
	var fitted: int = gate.rev
	check(ledger.rows.values().back().stock.L==1 and not gate.open,"One lock spent without opening")
	if not await until(func(): return gate.rev>=fitted+2 and not gate.open,"Visitor opened and relocked",18000): return
	for i in 3:
		ledger.impact(gate.id,"cannon")
	check(gate.hp==0 and gate.mode.is_empty() and ledger.view==null,"No residual lock or server presentation")
	var first: int = ledger._listeners.keys().front()
	var cook: Node3D = host.server_proxies[first]
	var house := Building.furnished_cabin(ledger,CABIN+Vector3.UP*.3)
	var bed := ledger.rules.find(house.id,"Bed",0,2)
	var stove := ledger.rules.find(house.id,"Stove",0,3)
	cook.position = house.pos
	host.net.players[first].pos = house.pos
	host.net.set_client_spawn_pos.rpc_id(first,house.pos)
	ledger.commit()
	if not await until(func(): return ledger.pans.has(stove.id),"The host receives the kitchen order",10000): return
	check(not ledger.pans[stove.id].fish and cook.get_meta("saved_inventory")[1].name=="Carne cruda de ciervo",
		"The selected meat stays raw until serving")
	if not await until(func(): return cook.get_meta("saved_sleeping",false) and ledger.work.settling.is_empty(),
			"The cook goes to bed after supper",19000): return
	ledger.publish()
	if not await until(func(): return host.proxy_by_client_id.has("builder"),"Park the sleeper",12000): return
	check(ledger.rules.bed_busy(bed) and cook.position.is_equal_approx(Site.Book.anchor(bed))
		and not ResourceLoader.has_cached("res://assets/models/environment/heritage/hogar.glb"),
		"The disconnected resident keeps the bunk on a graphics-free host")
	if not await until(func(): return cook.get_meta("peer_id")!=first \
			and host.net.players.get(cook.get_meta("peer_id"),{}).get("anim")==PlayerController.HOUSE_SLEEP,
			"The saved sleeper can sync the occupied bed on a fresh connection",12000): return
	if not await until(func(): return cook.get_meta("peer_id")!=first and not cook.get_meta("saved_sleeping") \
			and cook.position.distance_to(house.pos)<.1 and not ledger.rules.bed_busy(bed),
			"New peer wakes the same character in the aisle",15000): return
	await until(func(): return ledger._listeners.is_empty(),"Visitor left after waking",12000)

func _visit_gate(returning := false) -> void:
	var client := _world("Returning" if returning else "Host",false,true)
	current_scene = client
	client._world_resources_ready = true
	var net = client.net
	var ws := "--websocket" in OS.get_cmdline_user_args()
	if ws:
		net.peer = WebSocketMultiplayerPeer.new()
	var err: int = net.peer.create_client("ws://127.0.0.1:%d"%port) if ws else net.peer.create_client("127.0.0.1",port)
	if not check(err==OK,"Connect to private host"): return
	client.multiplayer.multiplayer_peer = net.peer
	if not await until(func(): return net.get_my_id()>1,"Independent client connected",10000): return
	var peer: int = net.get_my_id()
	net.client_id = "builder"
	net.is_connected = true
	client.player.position = POINT+Vector3.BACK*2.3
	net.players[peer] = {"pos":client.player.position}
	if returning:
		# Slow map load: the player's saved pose arrives before the room.
		if not await until(func(): return client.player.is_sleeping and client._restored_player_id==peer,
				"Recover the sleeping owner before the bed arrives",10000): return
	var site := _install(client)
	if returning:
		if not await until(func(): return site.synced and client.player._get_current_anim()==PlayerController.HOUSE_SLEEP,
				"The restored bed fits the sleeper",10000): return
		var bag = client.player.inventory
		check(bag.get_item_count("Carne asada de ciervo")==1 and bag.get_item_count("Pez crudo")==2
			and bag.items.size()==2 and client.player.stats.hot_food_charges==2 and site.pans.is_empty(),
			"Rejoin with one cooked steak and the untouched fish")
		client._sync_local_player_state()
		await create_timer(.35).timeout
		client.player.stop_sleep()
		await create_timer(.35).timeout
		return
	site.completed.connect(func(error): replies[peer] = error)
	if not await until(func(): return site.synced and site.rows.size()==3,"Received supplies and gate",10000): return
	var gate := site.rules.find(site.bases.keys()[0],"Gate")
	var start := Time.get_ticks_msec()
	if not await _act(client,gate,"Dial","Fit a lock in real time",true,"0214"): return
	var id: String = gate.id
	gate = site.rows[id]
	check(Time.get_ticks_msec()-start>=Site.Book.RECIPES.Dial[2]*1000 and gate.mode=="Dial" \
		and not gate.has("check") and not gate.has("salt"),"Server timer and private lock state")
	if not await _act(client,gate,"Toggle","Even the owner needs the code",false): return
	if not await _act(client,gate,"Toggle","Open with a leading zero",true,"0214"): return
	if not check(site.rows[id].open,"Open state arrived before the receipt"): return
	if not await _act(client,site.rows[id],"Toggle","Relock the double gate"): return
	if not await until(func(): return site.rows[id].hp==0 and site.rows[id].mode.is_empty() \
		and site.bodies[id].shapes.is_empty(),"Breach removes the lock and collider in the client pack",10000): return
	var house: Dictionary = site.bases.values().back()
	var stove := site.rules.find(house.id,"Stove",0,3)
	var bed := site.rules.find(house.id,"Bed",0,2)
	var actor = client.player
	actor.stats.sleep = 45.
	actor.inventory.add_item(Item.create("Pez crudo","food",.55,2,24.))
	actor._held_item_reference = actor.inventory.store_item(Item.create("Carne cruda de ciervo","food",.34,1,10.))
	start = Time.get_ticks_msec()
	replies.erase(peer)
	site.interact(stove)
	while not replies.has(peer) and Time.get_ticks_msec()-start<16000:
		client._sync_local_player_state()
		await create_timer(.1).timeout
	if not check(replies.get(peer,"missing").is_empty() and Time.get_ticks_msec()-start>=10000
			and actor.inventory.get_item_count("Carne asada de ciervo")==1 and actor.inventory.get_item_count("Pez crudo")==2,
			"Ten real seconds cook only the meat in hand"): return
	if not await _act(client,bed,"Rest","Sleep before disconnect"): return
	if not await until(func(): return site.synced and not is_same(site.rows[bed.id],bed) and actor.is_sleeping_on_bed,
			"Repeated snapshot keeps the occupied bed"): return
	client._scene_quitting = true
	net.close_connection()

func _exercise() -> void:
	if not _listen(false): return
	ledger.publish()
	var near := POINT+Vector3.BACK*2.3
	var a = await _join("Builder","owner",near+Vector3.LEFT*.42)
	if not a: return
	var aid: int = a.net.get_my_id()
	for stock in [Site.Book.STOCK,{"X":1},{"V":2,"P":8},{"T":14}]:
		ledger.supplies.load_at(near,stock,0)
	ledger.commit()
	if not await until(func(): return a.construction.rows.size()==4,"Builder sees one log"): return
	_issue(a,{"op":"SawBoards"})
	a.construction.cancel()
	if not await _finish(a,false,"Cancel even before the start acknowledgement"): return
	check(ledger.work.reserved.is_empty() and not a.player._building_busy(),"Early cancellation releases the tool and controls")
	_issue(a,{"op":"SawBoards"})
	if not await until(func(): return ledger.work.jobs.has(aid) and a.construction._working,"Timer starts on host"): return
	var b = await _join("Visitor","guest",near+Vector3.RIGHT*60.)
	if not b: return
	var bid: int = b.net.get_my_id()
	var sound: bool = a.construction.rendered
	var log_at := near+Vector3.UP*.35
	if sound and not await until(func(): return _hears(a,"handsaw",log_at) and _hears(b),
			"No voice allocated for the distant late joiner"): return
	_place(b,near+Vector3.RIGHT*.42)
	if sound and not await until(func(): return _hears(b,"handsaw",log_at),"Approaching the log reveals the ongoing cut"): return
	if not await _order(b,{"op":"SawBoards"},"Contested log is reserved",false): return
	if sound:
		check(_hears(a,"handsaw") and _hears(b,"handsaw"),"Rejected order adds no second saw on either client")
	a.construction.cancel()
	if not await until(func(): return replies.has(aid) and not replies[aid].is_empty() and ledger.work.reserved.is_empty(),
			"Stop the accepted cut without spending the log"): return
	if sound and not await until(func(): return _hears(a) and _hears(b),"Both hear the saw stop on cancellation"): return
	if not await _fell_and_cancel(b,a): return
	_issue(a,{"op":"SawBoards"})
	if not await until(func(): return a.construction._working and (not sound or (_hears(a,"handsaw") and _hears(b,"handsaw"))),
			"Same log can be sawn after cancellation"): return
	ledger.work.jobs[aid].due = 0
	if not await _finish(a,true,"Only the first player spends the log"): return
	if sound and not await until(func(): return _hears(a) and _hears(b),"Both hear the saw stop on completion"): return
	a.construction._request.rpc_id(1,{"op":"SawBoards"},a.construction._local_ticket)
	var stakes := {"op":"Stakes","point":POINT}
	_issue(a,stakes)
	if not await until(func(): return a.construction._working,"Begin fence"): return
	if sound and not await until(func(): return _hears(a,"hammer") and _hears(b,"hammer"),
			"The posts use a hammer instead of a saw"): return
	host.server_proxies[aid].set_meta("proxy_health",78.)
	if not await _finish(a,false,"A hit releases stock without spending"): return
	if sound and not await until(func(): return _hears(a) and _hears(b),"Damage interrupts both hammer loops"): return
	_issue(a,stakes)
	if not await until(func(): return a.construction._working,"Resume work on foot"): return
	a.net.sync_player_state.rpc_id(1,aid,a.player.position,0.,"idle","","","",false,false,false,true)
	if not await until(func(): return host.net.players[aid].get("sitting",false),"Receive sitting pose during work"): return
	if not await _finish(a,false,"Sitting cancels the remote work order"): return
	for clip in ["motion/walk_f","external/RunExternal","motion/swim","motion/jump_air","ladder/climbing","idle"]:
		a.net.sync_player_state.rpc_id(1,aid,a.player.position,0.,clip,"","","")
		if not await until(func(): return host.net.players[aid].get("anim")==clip and not host.net.players[aid].sitting,"Pose: "+clip): return
		if clip!="idle" and not await _order(a,stakes,"No construction during "+clip,false): return
	_issue(a,stakes)
	if not await until(func(): return a.construction._working,"Stand still to resume"): return
	a.net.sync_player_state.rpc_id(1,aid,a.player.position,0.,"motion/crouch_idle","","","",false,false,false,false,false,true)
	if not await until(func(): return host.net.players[aid].crouching,"Crouched in the same spot"): return
	if not await _finish(a,false,"Posture change releases the order"): return
	a.net.sync_player_state.rpc_id(1,aid,a.player.position,0.,"idle","","","")
	if not await until(func(): return not host.net.players[aid].crouching,"Standing again"): return
	_issue(a,stakes)
	if not await until(func(): return a.construction._working,"Order active before heartbeat lapse"): return
	host.net.players[aid].last_seen = Time.get_ticks_msec()-GameConst.PEER_TIMEOUT_MS-1
	if not await _finish(a,false,"A silent connection cannot finish work or keep reservations"): return
	check(ledger.work.reserved.is_empty() and ledger.bases.is_empty() and ledger.rows.size()==4,"No duplicate completion, no lost loads")
	_issue(a,stakes)
	if sound and not await until(func(): return _hears(a,"hammer") and _hears(b,"hammer"),"Hammer resumes on retry"): return
	if not await _finish(a,true,"Plant both posts"): return
	if sound and not await until(func(): return _hears(a) and _hears(b),"No hammer after placing the posts"): return
	var base: Dictionary = ledger.bases.values()[0]
	var req := {"op":"Fence","base":base.id}
	if not await _order(b,req,"Visitor cannot build on a private plot",false): return
	if not await _order(a,{"op":"Crew","target":base.id,"rev":base.rev,"peer":bid},"Delegate work, not keys"): return
	_issue(b,req)
	if not await until(func(): return b.construction._working,"Crew starts work"): return
	for label in ["Withdraw the permit","Issue a new permit"]:
		if not await _order(a,{"op":"Crew","target":base.id,"rev":base.rev,"peer":bid},label): return
	if not await _finish(b,false,"A reissued permit cannot finish a previous order"): return
	_issue(b,req)
	if not await until(func(): return b.construction._working,"New order under the new permit"): return
	# A third party entering the assembly area must invalidate completion.
	_place(a,POINT)
	if not await _finish(b,false,"Recheck clearance at the end"): return
	_place(a,near+Vector3.LEFT*.42)
	if not await _order(b,req,"Crew can spend materials on this site"): return
	var gate := ledger.rules.find(base.id,"Fence")
	if gate.is_empty() or not await _act(a,gate,"Gate","Convert fence to gate"): return
	if not await _act(a,gate,"Lock","Issue exactly two real keys"): return
	if not await until(func(): return b.construction.rows[gate.id].mode=="Lock","Visitor sees lock"): return
	var remote: Dictionary = b.construction.rows[gate.id]
	check(remote.keys==0 and not remote.has("holders") and not remote.has("owner") and a.construction.rows[gate.id].keys==2,
		"Snapshots only contain the recipient's copy count")
	if not await _act(b,gate,"Toggle","Crew member locked out",false): return
	if not await _cross(b,false): return
	if not await _act(a,gate,"DropKey","Leave one key on ground"): return
	var item: Dictionary = ledger.rows.values().back()
	if not await until(func(): return b.construction.rows.has(item.id),"Dropped key arrives on the ground"): return
	check(not b.construction.rows[item.id].has("copy"),"Only the server knows which physical copy it is")
	if not await _act(b,item,"TakeKey","Transfer through ground pickup"): return
	if not await _act(a,item,"TakeKey","Spent pickup cannot be replayed",false): return
	_place(b,POINT+Vector3.BACK*15)
	if not await _act(b,gate,"Toggle","Even a holder must be close",false): return
	_place(b,near+Vector3.RIGHT*.42)
	if not await _act(b,gate,"Toggle","Visitor's key opens gate"): return
	if not await _cross(b,true): return
	if not await _act(a,gate,"Toggle","Builder closes gate"): return
	var second := await _second_gate(a,b,base,near)
	if second.is_empty(): return
	a.player.inventory.items.append(Item.create(CLOTH,"material",.8))
	if not await _order(a,{"op":"Screen","base":base.id},"Net charged from server inventory"): return
	var cloth := ledger.rules.find(base.id,"Screen")
	if not await until(func(): return b.construction.rows.has(cloth.id) and not a.player.inventory.has_item_name(CLOTH) \
		and host.server_proxies[aid].get_meta("saved_inventory").is_empty(),"Cloth, hands and proxy agree"): return
	b.player.inventory.items.append(Item.create("Piedra","resource",.45,11))
	if not await _act(b,cloth,"Recover","Fold net with only 50 g of free capacity"): return
	if not check(not ledger.rows.has(cloth.id) and not b.player.inventory.has_item_name(CLOTH) \
		and host._dropped_items.filter(func(d): return d.name==CLOTH and d.qty==1).size()==1,
		"A full bag leaves one recoverable net on the ground"): return
	if not await _order(a,{"op":"Screen","base":base.id},"Fit the same ground net again"): return
	cloth = ledger.rules.find(base.id,"Screen")
	if not check(host._dropped_items.all(func(d): return d.name!=CLOTH),"Reusing the net consumes the ground copy"): return
	b.player.inventory.items.clear()
	if not await _act(b,cloth,"Recover","Recover into free space"): return
	var proxy_b: Node3D = host.server_proxies[bid]
	if not check(b.player.inventory.items.size()==1 and b.player.inventory.items[0].item_name==CLOTH \
			and b.player.inventory.items[0].quantity==1 and proxy_b.get_meta("saved_inventory")==b.player.inventory.to_array() \
			and host._dropped_items.all(func(d): return d.name!=CLOTH),"One folded net in the pack and the save, none on the ground"): return
	if not await _act(b,cloth,"Recover","Cannot recover the same net twice",false): return
	if not await _order(b,{"op":"Screen","base":base.id},"Fit the recovered net from the other player's pack"): return
	cloth = ledger.rules.find(base.id,"Screen")
	if not check(b.player.inventory.items.is_empty() and proxy_b.get_meta("saved_inventory").is_empty(),
			"Both inventories debit the same net"): return
	_issue(b,{"op":"Recover","target":cloth.id,"rev":cloth.rev})
	if not await until(func(): return b.construction._working,"Begin recovering the net"): return
	if sound: check(_hears(a) and _hears(b),"Folding netting does not make hammer blows")
	b.construction.cancel()
	if not await until(func(): return replies.has(bid) and not replies[bid].is_empty(),"Keep the net in place"): return
	var city: Vector3 = Site.Supplies.YARDS.Ciudad
	var from: Vector3 = b.player.position
	var other_from: Vector3 = a.player.position
	_place(b,city+Vector3.RIGHT*2.63)
	_place(a,city)
	b._has_received_spawn_pos = true
	b._world_resources_ready = true
	var key := InputEventKey.new()
	key.pressed = true
	key.keycode = KEY_PERIOD
	b._unhandled_input(key)
	b._send_final_state()
	if not await until(func(): return b._quit_final_sent and proxy_b.get_meta("saved_sitting",false),
			"Last second of logout parks the worker on the server"): return
	key.keycode = KEY_ESCAPE
	b._input(key)
	if not await until(func(): return not b._quit_active and b._quit_countdown==0 and not b._quit_final_sent \
			and not b.player.is_sitting and not proxy_b.get_meta("saved_sitting",true) and ledger.fit(proxy_b),
			"Escape also restores the server pose before collecting a toolbox"): return
	var count := ledger.rows.size()
	replies.erase(bid)
	b.construction.collect_box()
	if not await until(func(): return b.construction._working and ledger.work.reserved.get("Ciudad")==bid,
			"Collection reserves the depot until the work completes"): return
	if not await _order(a,{"op":"Tools"},"A second worker cannot claim a reserved toolbox",false): return
	if not await _finish(b,true,"Collect the city toolbox once"): return
	var lot: Dictionary = ledger.rows.values().back()
	if not check(ledger.rows.size()==count+1 and lot.stock==Site.Book.STOCK and lot.pos.is_equal_approx(b.player.position),
			"Exactly one complete toolbox appears at the winner's feet"): return
	_place(a,other_from)
	if not check(b.construction.supplies.next_box(city).id=="Aserradero","The worker gets the next depot before the receipt"): return
	if not await until(func(): return a.construction.supplies.next_box(city).id=="Aserradero",
			"The other driver's guide skips the same depot"): return
	if not await _order(b,{"op":"Tools"},"Directions to the next box do not allow remote collection",false): return
	_place(b,from)
	ledger.supplies.load_at(near,{"X":1},0.)
	var spare: Dictionary = ledger.rows.values().back()
	ledger.commit()
	_issue(b,{"op":"SawBeam"})
	if not await until(func(): return b.construction._working and (not sound or (_hears(a,"handsaw") and _hears(b,"handsaw"))),
			"Disconnect during a live saw cut"): return
	b.net.close_connection()
	if not await until(func(): return not ledger.work.jobs.has(bid) and not ledger._listeners.has(bid) \
		and ledger.rows.has(cloth.id) and ledger.rows.has(spare.id) and ledger.work.reserved.is_empty(),
		"Disconnect keeps the net and log and releases reservations"): return
	if sound and not await until(func(): return _hears(a) and _hears(b),"Disconnected worker and observer both fall silent"): return
	host._register_vehicle(Vega.new(),host.ground_vehicles,"vega_1",PARKING,0.)
	var truck: Vega = host.ground_vehicles.vega_1
	truck.set_physics_process(false)
	if a.construction.rendered:
		a._register_vehicle(Vega.new(),a.ground_vehicles,truck.boat_id,PARKING,0.)
	_place(a,PARKING+Vector3.BACK*4.8)
	ledger.supplies.load_at(a.player.position,{"X":1},0.)
	var parcel: Dictionary = ledger.rows.values().back()
	ledger.commit()
	if not await _act(a,parcel,"Load","Secure one log at the authority's tailgate"): return
	var chest := await _house(a)
	if chest.is_empty(): return
	var saved: Dictionary = JSON.parse_string(JSON.stringify(ledger.save_state()))
	ledger.restore_state(saved)
	ledger.publish()
	truck.position.x -= 8.
	gate = ledger.rules.find(base.id,"Gate")
	var c = await _join("Returning","guest",near+Vector3.RIGHT*.42)
	if not c: return
	check(c.construction.supplies.next_box(city).id=="Aserradero" and c.construction.supplies.banks.Ciudad==ledger.supplies.banks.Ciudad,
		"JSON reload and a fresh connection preserve the original toolbox deadline")
	if not await _access_chest(a,c,chest): return
	if not await _share_room(a,c,ledger.rows[chest].base): return
	_place(a,near+Vector3.LEFT*.42)
	_place(c,near+Vector3.RIGHT*.42)
	parcel = ledger.rows[parcel.id]
	check(c.construction.rows[parcel.id].get("cargo")==truck.boat_id and truck.hold_free_weight()==280. \
			and truck.timber_slots.has(parcel.id) and truck._rack==null,
		"Restored load is still tied to the moved Vega")
	if c.construction.rendered:
		c._register_vehicle(Vega.new(),c.ground_vehicles,truck.boat_id,PARKING,0.)
		for observer in [a,c]:
			var view: Vega = observer.ground_vehicles.vega_1
			if not await until(func(): return view.timber_slots.size()==1 and view._rack!=null \
				and view.timber_slots[parcel.id].has_node("LogStraps"),"Rack follows either snapshot order"): return
	if not await _act(c,parcel,"Unload","No remote unloading",false): return
	_place(c,truck.position+Vector3.BACK*4.8)
	if not await _act(c,parcel,"Unload","Unload at new tailgate after reconnect"): return
	if not await _act(c,parcel,"Unload","Cannot unload a second time",false): return
	if not await until(func(): return a.construction.rows[parcel.id].pos.is_equal_approx(c.player.position) \
			and not a.construction.rows[parcel.id].has("cargo") and truck.hold_free_weight()==400.,
			"Other client sees the single unloaded log"): return
	if c.construction.rendered:
		for observer in [a,c]:
			var view: Vega = observer.ground_vehicles.vega_1
			check(view.timber_slots.is_empty() and view._rack==null,"Unload clears the rack on both clients")
	_place(c,near+Vector3.RIGHT*.42)
	var cid: int = c.net.get_my_id()
	check(cid!=bid and c.construction.rows[gate.id].keys==1 and c.construction.rows.has(cloth.id),
		"New connection ID gets only the saved holder's key and intact net")
	if not await _act(c,gate,"Toggle","Reconnected holder can open gate"): return
	if c.construction.rendered:
		await create_timer(.35).timeout
		for observer in [a,c]:
			var wing: Node3D = observer.construction.bodies[gate.id].visual.get_node("Wing")
			var net: Node3D = observer.construction.bodies[cloth.id].visual.get_node("LeftNet")
			check(wing.global_transform.is_equal_approx(net.global_transform) and absf(wing.basis.x.z)>.99,
				"Both clients see the net turn with the opening gate")
	if not await _act(c,gate,"Toggle","Lock engages again"): return
	_place(c,near+Vector3.RIGHT*2.84)
	if not await _act(c,ledger.rows[second],"Toggle","New peer can use the saved PIN",true,"0084"): return
	if not await _act(c,ledger.rows[second],"Toggle","Second gate locked after reconnect"): return
	_place(c,near+Vector3.RIGHT*.42)
	var proxy: Node3D = host.server_proxies[cid]
	_issue(c,{"op":"SawShingles"})
	if not await until(func(): return c.construction._working and (not sound or (_hears(a,"handsaw") and _hears(c,"handsaw"))),
			"Reconnected worker can use the preserved log"): return
	proxy.set_meta("proxy_dead",true)
	host._drop_player_loot(cid,proxy)
	host._drop_player_loot(cid,proxy)
	if not await _finish(c,false,"Death releases the order"): return
	if sound and not await until(func(): return _hears(a) and _hears(c),"Death stops both saw loops"): return
	check(ledger.access.key_count(gate,"guest")==0 and ledger.rows.values().filter(func(row): return row.kind=="Key").size()==1,
		"Duplicate death notification drops only the carried copy")
	var shooter: Node3D = host.server_proxies[aid]
	var gun := PlayerController.M4_NAME
	host.net.players[aid].held_item = gun
	var start := near+Vector3.UP*1.4+Vector3.LEFT*.42
	a.net.player_shot_rifle.rpc_id(1,aid,start,Vector3.FORWARD)
	await create_timer(.18).timeout
	check(gate.hp==540,"No gun in the proxy inventory: no damage")
	shooter.set_meta("saved_inventory",[Item.create(gun,"weapon_rifle",3.5).to_dict()])
	shooter.set_meta("saved_held_item",gun)
	shooter.set_meta("saved_held_idx",0)
	shooter.set_meta("saved_extra",{"rifle_ammo":{"m4_magazine":4}})
	a.net.player_shot_rifle.rpc_id(1,aid,start,Vector3.FORWARD)
	if not await until(func(): return gate.hp==528 and a.construction.rows[gate.id].hp==528,
		"Server M4 contact through net replicates once"): return
	for i in 3:
		ledger.impact(gate.id,"cannon")
	if not await until(func(): return a.construction.rows[gate.id].hp==0 and not a.construction.rows.has(cloth.id),
		"No intact gate or suspended net after destruction"): return
	check(ledger.view==null and host.find_children("*","VisualInstance3D",true,false).is_empty()
		and host.find_children("*","AudioStreamPlayer3D",true,false).is_empty(),"No visual or sound node on the dedicated host")
	if not a.construction.rendered:
		check(not ResourceLoader.has_cached("res://assets/models/environment/heritage/construccion.glb")
			and not ResourceLoader.has_cached("res://assets/models/environment/heritage/hogar.glb"),
			"Headless peers load no construction artwork")
		for clip in ["axe","handsaw","hammer","fittings"]:
			check(not ResourceLoader.has_cached("res://assets/audio/construction/"+clip+".wav"),"No headless audio: "+clip)
	else:
		for observer in [a,c]:
			var client: Site = observer.construction
			if not await until(func(): return client.rows[gate.id].hp==0 and not client.bodies.has(cloth.id),
					"Observer sees a breach without a hanging net"): return
			var wreck: Site.Assembly = client.bodies[gate.id]
			check(wreck.shapes.is_empty() and wreck.visual.has_node("Splinters") and not wreck.visual.has_node("Wing"),
				"Only the broken wood remains at the doorway")
			check(observer.has_node("CombatImpactEffects"),"Each observer gets chips in their own world")
