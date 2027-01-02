extends Node3D
## The building ledger belongs to the world. Peer numbers only live in
## active jobs, subscriptions and skid ropes, never in permanent permissions.
const Book = preload("res://scripts/construction/Catalog.gd")
const Assembly = preload("res://scripts/construction/Assembly.gd")
const Access = preload("res://scripts/construction/Access.gd")
const Records = preload("res://scripts/construction/Records.gd")
const Rules = preload("res://scripts/construction/Rules.gd")
const Supplies = preload("res://scripts/construction/Supplies.gd")
const Work = preload("res://scripts/construction/Work.gd")
const Obstacles = preload("res://scripts/construction/Obstacles.gd")
const Galley = preload("res://scripts/Galley.gd")
const Lang = preload("res://scripts/GameLang.gd")
var world
var networked := false
var authority := true
var rendered := false
var serial := 0
var revision := 0
var rows := {}
var bodies := {}
var slots := {}
var bases := {}
var chests := {}
var pans := {}
var _ingredient: Item
var rules: Rules
var supplies: Supplies
var work: Work
var access: Access
var obstacles := Obstacles.new()
var view
var ui
var _changes := {}
var _listeners := {}
var _tickets := {}
var _local_ticket := 0
var _pending := 0
var _working := false
var _cancelling := false
var _inventory_locked := false
var _preserved := {}
var _last_revision := -1
var _ready_for_peers := false
signal completed(error: String)

func _ready() -> void:
	world = get_parent()
	networked = SaveGameHooks.is_multiplayer_world(world)
	authority = not networked or world.net.is_host
	rendered = not OS.has_feature("dedicated_server") and DisplayServer.get_name()!="headless" \
		and not (world.net != null and world.net.is_dedicated_server)
	rules = Rules.new(self)
	supplies = Supplies.new(self)
	work = Work.new(self)
	access = Access.new(self)
	if rendered:
		view = load("res://scripts/construction/View.gd").new()
		add_child(view)
	set_physics_process(authority)
	if not authority:
		if not world.net.is_connected:
			await world.net.connection_succeeded
		_subscribe.rpc_id(1)

func enable_ui() -> void:
	if rendered and not is_instance_valid(ui):
		ui = load("res://scripts/construction/Placement.gd").new()
		add_child(ui)

func publish() -> void:
	_ready_for_peers = true
	for peer in _listeners:
		_send_full(peer)

func local_peer() -> int:
	return world.net.get_my_id() if networked else 1

func peer_of(actor: Node3D) -> int:
	return local_peer() if actor==world.player else int(actor.get_meta("peer_id",-1))

func actor_for(peer: int) -> Node3D:
	if peer == local_peer():
		return world.player
	if peer <= 1 or not authority or not networked or not world.net.players.has(peer) or world.net.players[peer].get("offline",false):
		return null
	return world.server_proxies.get(peer)

func identity(actor: Node3D) -> String:
	if not is_instance_valid(actor) or actor.get_meta("is_ai_bot",false) or actor.is_in_group("ai_survivor_bot"):
		return ""
	if actor==world.player:
		return str(world.net.client_id) if networked else "local"
	return str(actor.get_meta("client_id",""))

func fit(actor: Node3D) -> bool:
	if not is_instance_valid(actor) or not actor.global_position.is_finite() or identity(actor).is_empty():
		return false
	if actor == world.player:
		return not (actor.is_dead or actor.is_sleeping or actor.is_sitting or actor.is_jumping or actor.is_in_water \
			or actor.is_climbing_ladder or is_instance_valid(actor.rowing_boat))
	var peer := peer_of(actor)
	if not networked or not world.net.players.has(peer):
		return false
	# Poses keep arriving while an order holds inventory synchronisation.
	var pose: Dictionary = world.net.players[peer]
	if pose.has("last_seen") and Time.get_ticks_msec()-int(pose.last_seen)>GameConst.PEER_TIMEOUT_MS:
		return false
	var clip := str(pose.get("anim","")).to_lower()
	if pose.get("sitting",false) or pose.get("sleeping",false) or actor.get_meta("saved_sitting",false) \
			or clip.contains("jump") or clip.contains("swim") or clip.begins_with("ladder/"):
		return false
	var feet := actor.global_position
	var depth := maxf(world.get_sea_depth_at(feet),world.get_river_depth_at(feet))
	return actor.get_meta("client_live",false) and not actor.get_meta("reconnecting",false) \
		and not actor.get_meta("disconnected",false) and not actor.get_meta("proxy_dead",false) \
		and not actor.get_meta("saved_sleeping",false) and float(actor.get_meta("proxy_health",0))>0 \
		and GameConst.wading_depth(world,feet,depth)<=.02 \
		and world.occupied_vehicle(peer)==null and world.occupied_boat(peer)==null

func owns(actor: Node3D, base: Dictionary) -> bool:
	return base.get("owner") == identity(actor) if authority else base.get("mine",false)

func can_build(actor: Node3D, base: Dictionary) -> bool:
	return (owns(actor,base) or base.get("crew",[]).has(identity(actor))) if authority else base.get("allowed",false)

func key_count(part: Dictionary) -> int:
	return Access.key_count(part,identity(world.player)) if authority else int(part.get("keys",0))

func create(kind: String, pos: Vector3, yaw: float) -> Dictionary:
	var part := {"id":"","serial":0,"rev":0,"kind":kind,"base":"","side":0,"level":0,"mask":0,
		"pos":pos,"yaw":yaw,"open":false,"mode":"","steel":false}
	part.hp = Book.max_hp(part)
	return part

func put(part: Dictionary) -> void:
	if part.id.is_empty():
		serial += 1
		part.serial = serial
		part.id = "c%d" % serial
		if part.kind in Book.ROOTS:
			part.base = part.id
	revision += 1
	part.rev = revision
	_changes[part.id] = true
	_apply(part,true)
	if part.kind == "Gate":
		var netting := rules.find(part.base,"Screen")
		if not netting.is_empty() and (not netting.get("split",false) or netting.open!=part.open):
			netting.split = true
			netting.open = part.open
			put(netting)

func _apply(part: Dictionary, live: bool) -> void:
	var id: String = part.id
	rows[id] = part
	if part.kind in Book.ROOTS:
		bases[id] = part
	if not part.base.is_empty():
		slots[rules.slot(part.base,part.kind,part.level,part.side)] = part
	var previous := {}
	if bodies.has(id):
		var existing: Assembly = bodies[id]
		if existing.refresh(part,live):
			return
		previous = existing.row
		existing.discard()
	var body := Assembly.new()
	add_child(body)
	body.setup(self,part,previous,live)
	bodies[id] = body
	obstacles.replace(body)
	if part.kind=="Bed" and is_instance_valid(world.player):
		# The inventory restore can precede the construction snapshot.
		var actor = world.player
		if actor.is_sleeping_on_bed and actor.global_position.distance_squared_to(Book.anchor(part))<.01:
			actor.fit_house_bed(body.get_node("BedInteractable"))
	if part.kind in ["Ladder","Hatch"]:
		_ladder(part.base,part.level)

func _ladder(base: String, level: int) -> void:
	var ladder := rules.find(base,"Ladder",level)
	if ladder.is_empty():
		return
	var node: Node3D = bodies[ladder.id]
	var hatch := rules.find(base,"Hatch",level)
	var blocked: bool = rules.alive(hatch) and not hatch.open
	if blocked and node.is_in_group("ladder_volume"):
		node.remove_from_group("ladder_volume")
	elif not blocked and not node.is_in_group("ladder_volume"):
		node.add_to_group("ladder_volume")

func erase(id: String) -> void:
	if not rows.has(id):
		return
	var part: Dictionary = rows[id]
	if pans.has(id):
		_pan(id,0,false)
	if authority:
		revision += 1
		_changes[id] = true
	if not part.base.is_empty():
		slots.erase(rules.slot(part.base,part.kind,part.level,part.side))
	bases.erase(id)
	rows.erase(id)
	obstacles.remove(id)
	bodies[id].discard()
	bodies.erase(id)
	if part.kind == "Hatch":
		_ladder(part.base,part.level)

func save_state() -> Variant:
	return Records.save(self) if _preserved.is_empty() else _preserved.duplicate(true).raw

func restore_state(data) -> void:
	if not authority:
		return
	# Fail closed on an unknown schema or a broken lock. Keep the original
	# block on subsequent world saves instead of writing an empty settlement.
	if not data is Dictionary or not _restore(data):
		_preserved = {"raw":data}.duplicate(true)
		push_error("Construction: invalid or unsupported save; preserved without modification.")

func _restore(data: Dictionary) -> bool:
	if data.get("schema") != Records.SCHEMA or not data.get("pieces") is Array or not data.get("banks") is Dictionary \
			or not Records.counter(data.get("serial")) or not Records.counter(data.get("revision")) or data.serial>data.revision:
		return false
	var decoded := {}
	var sockets := {}
	for raw in data.pieces:
		var part := Records.decode(raw)
		if part.is_empty() or decoded.has(part.id) or part.serial>data.serial or part.rev>data.revision:
			return false
		if not part.base.is_empty():
			var slot := rules.slot(part.base,part.kind,part.level,part.side)
			if sockets.has(slot):
				return false
			sockets[slot] = true
		decoded[part.id] = part
	var loose := {}
	for part in decoded.values():
		if part.kind not in ["Key","Load"] and decoded.get(part.base,{}).get("kind") not in Book.ROOTS:
			return false
		if part.kind == "Key":
			var lock: Dictionary = decoded.get(part.door,{})
			var copy := "%s/%d" % [part.door,part.copy]
			if lock.get("mode") != "Lock" or lock.holders[part.copy] != "" or loose.has(copy):
				return false
			loose[copy] = true
	# Losing either half of a drop (an empty slot and its loose copy) would
	# permanently strand a valid lock. Never partially load such a snapshot.
	for part in decoded.values():
		if part.mode=="Lock":
			for i in part.holders.size():
				if part.holders[i].is_empty() and not loose.has("%s/%d"%[part.id,i]):
					return false
	for bank in data.banks:
		if not bank is String or not Records.number(data.banks[bank]) or data.banks[bank]<0:
			return false
	for peer in work.jobs.keys():
		work.cancel(peer)
	work.settling.clear()
	for id in rows.keys():
		erase(id)
	_changes.clear()
	_preserved.clear()
	supplies.hauling.clear()
	revision = int(data.revision)
	serial = int(data.serial)
	supplies.banks = data.banks.duplicate()
	for part in decoded.values():
		_apply(part,false)
	_refresh_towing()
	return true

func commit() -> void:
	if not authority or _changes.is_empty():
		return
	if networked and _ready_for_peers:
		for peer in _listeners:
			if world._peer_can_receive(peer):
				_broadcast(peer,_changes.keys(),false)
	_changes.clear()
	world._save_world_change_silent()

func _physics_process(delta: float) -> void:
	if not work.jobs.is_empty():
		work.tick()
	supplies.tick(delta)

func move_load(row: Dictionary) -> void:
	_move(row.id,row.rev,row.pos,row.yaw)
	if networked:
		for peer in _listeners:
			if world._peer_can_receive(peer):
				_move.rpc_id(peer,row.id,row.rev,row.pos,row.yaw)

func impact(id: String, weapon: String) -> void:
	if not authority or not rows.has(id) or not _preserved.is_empty():
		return
	var row: Dictionary = rows[id]
	var hit := Book.damage(row,weapon)
	if not hit:
		return
	row.hp = maxi(0,row.hp-hit)
	if row.hp == 0:
		_break(row)
	put(row)
	# Resolve all pellets first. An exit in this frame still sees the debited
	# ledger, but never has to serialize an entire world eight times.
	call_deferred("commit")

func _break(row: Dictionary) -> void:
	if row.kind in Book.DOORS:
		access.retire(row)
	row.open = false
	var child := str({"Jamb":"Leaf","Window":"Shutter"}.get(row.kind,""))
	if not child.is_empty() and rules.has(row.base,child,row.level,row.side):
		var hanging := rules.find(row.base,child,row.level,row.side)
		hanging.hp = 0
		_break(hanging)
		put(hanging)
	if row.kind in ["Fence","Gate","Roof"] or row.kind in Book.EDGE:
		var cloth := rules.find(row.base,"Veil" if row.kind=="Roof" else "Screen",row.level,row.side)
		if not cloth.is_empty():
			erase(cloth.id)
			world._drop_camo_net(bases[row.base].pos+Vector3.UP*row.level*Book.RISE)

func death(actor: Node3D) -> void:
	if authority and is_instance_valid(actor):
		var peer := peer_of(actor)
		work.cancel(peer)
		supplies.park(peer)
		access.death(identity(actor),actor.global_position)

func forget(peer: int) -> void:
	_listeners.erase(peer)
	_tickets.erase(peer)
	work.settling.erase(peer)
	work.cancel(peer,false)
	if supplies.hauling.has(peer):
		supplies.park(peer)
		commit()

func _for_peer(peer: int, row: Dictionary) -> Dictionary:
	var who := str(world.net.players.get(peer,{}).get("client_id",""))
	var actor := actor_for(peer)
	if is_instance_valid(actor):
		who = identity(actor)
	return Records.visible(row,who,bases.get(row.base,{}))

func _broadcast(peer: int, ids: Array, full: bool) -> void:
	var batch := []
	var removed := []
	for id in ids:
		if rows.has(id):
			batch.append(_for_peer(peer,rows[id]))
		else:
			removed.append(id)
		if batch.size()+removed.size()>=64:
			_update.rpc_id(peer,revision,batch,removed,full,false)
			full = false
			batch = []
			removed = []
	# The final reliable batch carries the depot and quarry restock times.
	# A late joiner and the worker see the same stock before the receipt.
	_update.rpc_id(peer,revision,batch,removed,full,true,supplies.banks)

func _send_full(peer: int) -> void:
	if world._peer_can_receive(peer):
		_lock_key.rpc_id(peer,access.public_key())
		_broadcast(peer,rows.keys(),true)
		for id in pans:
			sync_pan(id,pans[id].cook,pans[id].fish,peer)
		for worker in work.jobs:
			if not work.jobs[worker].cue.is_empty():
				sync_tool(worker,peer)

@rpc("authority","reliable")
func _lock_key(pem: String) -> void:
	access.receive_public_key(pem)

@rpc("any_peer","reliable")
func _subscribe() -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not authority or not networked or peer<=1 or not world.net._accepts_client_request(peer) or _listeners.has(peer):
		return
	_listeners[peer] = true
	if _ready_for_peers:
		_send_full(peer)

var synced := false

@rpc("authority","reliable")
func _update(version: int, batch: Array, removed: Array, full: bool, last: bool, banks := {}) -> void:
	if authority or version < _last_revision:
		return
	if full:
		synced = false
		if rendered:
			view.stop_tools()
		for id in rows.keys():
			erase(id)
	_last_revision = version
	revision = version
	for id in removed:
		erase(id)
	for raw in batch:
		var row := Records.decode(raw,true)
		if not row.is_empty():
			_apply(row,synced)
	if last:
		supplies.banks = banks
		synced = true
		_refresh_towing()

@rpc("authority","unreliable_ordered")
func _move(id: String, rev: int, pos: Vector3, yaw: float) -> void:
	if not rows.has(id) or rows[id].rev!=rev or not rows[id].get("carrier",0):
		return
	rows[id].pos = pos
	rows[id].yaw = yaw
	bodies[id].transform = Assembly.pose(rows[id])

func _refresh_towing() -> void:
	if not is_instance_valid(world.player):
		return
	var me := local_peer()
	var rope := ""
	for row in rows.values():
		if row.get("carrier",0)==me:
			rope = row.id
			break
	world.player.set_meta("construction_tow",rope)

func prompt(row: Dictionary) -> String:
	match row.kind:
		"Bed":
			return Lang.t("[F] Dormir en la cama","[F] Sleep in bed")
		"Stove":
			if pans.has(row.id):
				var seconds := maxi(1,ceili((pans[row.id].due-Time.get_ticks_msec())/1000.))
				return Lang.t("Cocina ocupada · %d s","Stove in use · %d s") % seconds
			return Lang.t("[C / F] Cocinar carne o pescado · 10 s","[C / F] Cook meat or fish · 10 s")
		"Load":
			var label := Lang.t("Arrastrar","Haul") if not row.carrier else Lang.t("Soltar","Release")
			var hint := "" if row.carrier else Lang.t("   [Q] Obra","   [Q] Build")
			if row.stock == Book.STOCK:
				return "[F] %s · %s · %.1f kg" % [label,Lang.t("Caja de obra","Toolbox"),Book.weight(row.stock)] + hint
			return "[F] %s · %.1f kg · %s" % [label,Book.weight(row.stock),Book.list(row.stock)] + hint
		"Key":
			return "[F] %s · %s" % [Lang.t("Recoger llave","Take key"),row.door]
		"Crate":
			return Lang.t("[F / K] Abrir arcón","[F / K] Open chest")
		"Ladder":
			var hatch := rules.find(row.base,"Hatch",row.level)
			if rules.alive(hatch) and not hatch.open:
				return Lang.t("[F] Abrir trampilla","[F] Open hatch")
			return Lang.t("Escala · Flechas arriba / abajo","Ladder · Up / down arrows")
	var verb := Lang.t("Cerrar","Close") if row.open else Lang.t("Abrir","Open")
	if not row.mode.is_empty():
		verb = Lang.t("Cerrar con seguro","Close and lock") if row.open else (Lang.t("Código","Code") if row.mode=="Dial" else Lang.t("Usar llave","Use key"))
	return "[F] %s · %s %s · %d/%d" % [verb,Book.part_title(row),row.id,row.hp,Book.max_hp(row)]

func interact(row: Dictionary) -> void:
	if not rows.has(row.id) or not is_instance_valid(world.player):
		return
	if row.kind=="Ladder":
		var hatch := rules.find(row.base,"Hatch",row.level)
		if rules.alive(hatch):
			interact(hatch)
		return
	if row.kind=="Crate":
		if rules.within(world.player,row,2.6):
			world._toggle_backpack_ui(chests["work_"+row.id])
		return
	if row.kind in Book.FITTED:
		var actor = world.player
		if _pending or not fit(actor) or actor.is_performing_interruptible_action() or not rules.at_fixture(actor,row):
			return
		if row.kind=="Bed":
			request({"op":"Rest","target":row.id,"rev":row.rev})
			return
		if pans.has(row.id):
			actor.notice.emit(prompt(row))
			return
		var food := Galley.choose(actor)
		if food==null:
			actor.notice.emit(Lang.t("Necesitas pescado o carne sin cocinar y sin pudrir.","You need unspoiled raw fish or meat."))
			return
		if not actor.inventory.can_receive_food(Galley.recipe(food),food):
			actor.notice.emit(Lang.t("Haz sitio en el inventario.","Make room in your inventory."))
			return
		request({"op":"Cook","target":row.id,"rev":row.rev,"slot":actor.inventory.items.find(food)})
		return
	var op: String = {"Key":"TakeKey","Load":"Tow"}.get(row.kind,"Toggle")
	var req := {"op":op,"target":row.id,"rev":row.rev}
	if row.mode=="Dial" and not row.open and is_instance_valid(ui):
		ui.code(req)
	else:
		request(req)

func box_warning() -> String:
	if not _preserved.is_empty() or (networked and not authority and (not world.net.is_connected or not synced)):
		return Lang.t("Suministros sin sincronizar.","Waiting for supplies to sync.")
	if _pending or world._inventory_change_pending:
		return Lang.t("Espera a que termine la acción actual.","Wait for your current action to finish.")
	if not fit(world.player) or not work._steady(world.player):
		return Lang.t("Ponte de pie y detente para recoger la caja.","Stand up and stop moving to collect the toolbox.")
	return work.preview(world.player,{"op":"Tools"}).error

func collect_box() -> void:
	var warning := box_warning()
	if not warning.is_empty():
		world.player.notice.emit(warning)
		return
	request({"op":"Tools"})

func request(req: Dictionary) -> void:
	if _pending or not _preserved.is_empty() or not fit(world.player) or world._inventory_change_pending:
		return
	if networked and not authority and (not world.net.is_connected or not synced):
		return
	_local_ticket += 1
	_pending = _local_ticket
	if authority:
		work.start(local_peer(),req,_pending)
	elif networked:
		var order := req.duplicate()
		var pin: String = order.get("pin","")
		order.erase("pin")
		var sealed := PackedByteArray()
		if not pin.is_empty():
			sealed = access.seal(order,_pending,pin)
			if sealed.is_empty():
				_result(_pending,Lang.t("No se pudo enviar el código.","Could not send the code."),{})
				return
		if req.op not in Work.QUICK:
			if req.op=="Cook" and Records.valid_request(req) and req.has("slot") and req.slot<world.player.inventory.items.size():
				_ingredient = world.player.inventory.items[req.slot]
			world._sync_local_player_inventory()
			world._inventory_change_pending = true
			_inventory_locked = true
			# Block gameplay input during the round trip, before the animation starts.
			world.player.set_meta("construction_work",true)
		_request.rpc_id(1,order,_pending,sealed)

@rpc("any_peer","reliable")
func _request(req: Dictionary, ticket: int, sealed := PackedByteArray()) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if not authority or not _ready_for_peers or not _listeners.has(peer) or not world.net._accepts_client_request(peer) \
			or ticket<=int(_tickets.get(peer,0)):
		return
	_tickets[peer] = ticket
	if not _preserved.is_empty():
		reply(peer,ticket,Lang.t("Guardado de obra no disponible.","Construction save unavailable."))
		return
	if req.has("pin") or not Records.valid_request(req):
		reply(peer,ticket,Lang.t("Solicitud no válida.","Invalid request."))
		return
	if not sealed.is_empty():
		req.pin = access.read_pin(req,peer,ticket,sealed)
		if req.pin.is_empty():
			reply(peer,ticket,Lang.t("Código no válido.","Invalid code."))
			return
	work.start(peer,req,ticket)

@rpc("any_peer","reliable")
func _settled() -> void:
	if authority:
		work.settling.erase(multiplayer.get_remote_sender_id())

## A lit pan is a live work order, never saved stock. No inventory data is
## sent to spectators, including those joining while the stove is hot.
func sync_pan(id: String, cook: int, fish: bool, only_to := 0) -> void:
	var left := maxi(0,work.jobs[cook].due-Time.get_ticks_msec()) if cook else 0
	if only_to:
		_pan.rpc_id(only_to,id,cook,fish,left)
		return
	_pan(id,cook,fish,left)
	if networked and _ready_for_peers:
		for peer in _listeners:
			if world._peer_can_receive(peer):
				_pan.rpc_id(peer,id,cook,fish,left)

@rpc("authority","reliable")
func _pan(id: String, cook: int, fish: bool, left := 0) -> void:
	if rows.get(id,{}).get("kind")!="Stove":
		return
	if cook:
		pans[id] = {"cook":cook,"fish":fish,"due":Time.get_ticks_msec()+left}
	else:
		pans.erase(id)
	if rendered:
		view.pan(bodies[id].visual,cook!=0,fish,cook==local_peer())

func galley_heat_at(point: Vector3) -> float:
	for id in pans:
		var stove: Dictionary = rows[id]
		var local := Assembly.pose(bases[stove.base]).inverse()*point
		if absf(local.x)<1.5 and absf(local.z)<1.5 and local.y>-.25 and local.y<2.1:
			return Galley.warmth(point,Book.anchor(stove))
	return 0.

## One reliable start/stop per audible order, including the worker. A late
## listener joins mid-stroke without receiving the request or its receipt.
func sync_tool(worker: int, only_to := 0) -> void:
	var job: Dictionary = work.jobs.get(worker,{})
	var cue: String = job.get("cue","")
	var at: Vector3 = job.get("point",Vector3.ZERO)
	var length := int(job.get("duration",0))*1000
	var left := clampi(int(job.get("due",0))-Time.get_ticks_msec(),0,length)
	if only_to:
		_tool.rpc_id(only_to,worker,cue,at,length,left)
		return
	if rendered:
		_tool(worker,cue,at,length,left)
	if networked and _ready_for_peers:
		for peer in _listeners:
			if world._peer_can_receive(peer):
				_tool.rpc_id(peer,worker,cue,at,length,left)

@rpc("authority","reliable")
func _tool(worker: int, cue: String, at: Vector3, length: int, left: int) -> void:
	if rendered and not (_cancelling and worker==local_peer()):
		view.tool(worker,cue,at,length,left)

func started(peer: int, ticket: int, op: String, seconds: int) -> void:
	if peer == local_peer():
		_progress(ticket,op,seconds)
	elif networked and world._peer_can_receive(peer):
		_progress.rpc_id(peer,ticket,op,seconds)

@rpc("authority","reliable")
func _progress(ticket: int, op: String, seconds: int) -> void:
	if ticket!=_pending or _cancelling or not is_instance_valid(world.player):
		return
	_working = true
	var actor = world.player
	actor.set_meta("construction_work",true)
	actor._interact_busy = true
	actor.action_cancelled.connect(cancel,CONNECT_ONE_SHOT)
	actor.prompt_changed.emit("")
	if op!="Cook":
		actor.play_action_animation({"Fell":"mine","Quarry":"mine","Foot":"dig"}.get(op,"plant"),seconds)
	if is_instance_valid(world.hud):
		world.hud.show_countdown(Lang.t("[K] Cancelar   |   ","[K] Cancel   |   ")+Book.title(op),seconds)

func cancel() -> void:
	if not _pending or _cancelling:
		return
	if authority:
		work.cancel(local_peer())
	elif world.net.is_connected:
		_cancelling = true
		if rendered:
			view.stop_tool(local_peer())
		_stop.rpc_id(1,_pending)

@rpc("any_peer","reliable")
func _stop(ticket: int) -> void:
	var peer := multiplayer.get_remote_sender_id()
	if authority and work.jobs.get(peer,{}).get("ticket") == ticket:
		work.cancel(peer)

func reply(peer: int, ticket: int, error: String, receipt := {}) -> void:
	if peer == local_peer():
		_result(ticket,error,receipt)
	elif networked and world._peer_can_receive(peer):
		_result.rpc_id(peer,ticket,error,receipt)

@rpc("authority","reliable")
func _result(ticket: int, error: String, receipt: Dictionary) -> void:
	if ticket!=_pending:
		return
	_pending = 0
	_cancelling = false
	var actor = world.player
	if is_instance_valid(actor):
		if _working or _inventory_locked:
			actor.remove_meta("construction_work")
		if _working:
			if actor.action_cancelled.is_connected(cancel):
				actor.action_cancelled.disconnect(cancel)
			actor.cancel_active_action(false)
			if is_instance_valid(world.hud):
				world.hud.hide_countdown()
		if receipt.has("tool"):
			var held = actor.get_held_item()
			if held != null and held.item_name == receipt.tool:
				held.durability = receipt.durability
				actor.inventory.changed.emit()
		if receipt.get("net",0) < 0:
			world._consume_player_camo_net(actor)
		elif receipt.get("net",0) > 0:
			world._return_camo_net(actor,actor.global_position)
		if receipt.has("chest") and chests.has(receipt.chest):
			var chest = chests[receipt.chest]
			if world._stash_within_reach(actor,chest):
				world._set_backpack_entry_contents(receipt.chest,receipt.contents)
				var hud = world.hud
				if is_instance_valid(hud) and world._backpack_panel==null and not actor._building_busy() \
						and not (hud.chat_open or hud.inventory_visible or hud.craft_panel_visible or hud.players_list_visible) \
						and world._loot_panel==null and world._wolf_menu==null:
					world._open_backpack_ui(chest)
		if not error.is_empty():
			actor.notice.emit(error)
		elif receipt.has("rest"):
			var bed: Dictionary = rows.get(receipt.rest,{})
			if bed.get("kind")=="Bed" and fit(actor) and not actor.is_performing_interruptible_action() and rules.at_fixture(actor,bed):
				actor.start_sleep(Book.anchor(bed),true)
				if actor.is_sleeping_on_bed:
					actor.notice.emit(Lang.t("Durmiendo en la cama... pulsa D para despertar.","Sleeping in bed... press D to wake up."))
					world._sync_reliable_player_state()
		elif receipt.has("cooked"):
			if not authority and (_ingredient==null or actor.inventory.items.find(_ingredient)!=receipt.cooked \
					or not Galley.serve(actor,_ingredient,Galley.recipe(_ingredient))):
				actor.notice.emit(Lang.t("Cocción cancelada. Revisa el inventario.","Cooking cancelled. Check the inventory."))
		elif receipt.get("furnished",false):
			actor.notice.emit(Lang.t("Casa equipada. F: cama · D: despertar · C: cocinar.","House fitted. F: bed · D: wake · C: cook."))
		elif receipt.get("toolbox",false):
			actor.notice.emit(Lang.t("Caja a tus pies. H: manos libres · F: arrastrar","Toolbox at your feet. H: free hands · F: haul"))
		elif receipt.get("dropped_net",false):
			actor.notice.emit(Lang.t("Sin espacio. La tela ha quedado a tus pies.","No room. The netting is at your feet."))
		elif _working:
			actor.notice.emit(Lang.t("Trabajo terminado.","Work complete."))
		_refresh_towing()
	if receipt.has("rest") and not authority:
		_settled.rpc_id(1)
	_ingredient = null
	_working = false
	if _inventory_locked:
		world._inventory_change_pending = false
		_inventory_locked = false
		world._sync_local_player_inventory()
	completed.emit(error)
