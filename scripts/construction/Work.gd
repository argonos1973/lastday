extends RefCounted
## Server work orders. Preview and both ends of a timed operation use the
## same plan. Only the last check can debit a pile or move an item.
const Book = preload("res://scripts/construction/Catalog.gd")
const Access = preload("res://scripts/construction/Access.gd")
const Lang = preload("res://scripts/GameLang.gd")
const Records = preload("res://scripts/construction/Records.gd")
const QUICK := ["Toggle","TakeKey","DropKey","Tow","Load","Unload","Crew","Inspect"]
var site
var world
var jobs := {}
var reserved := {}

func _init(parent) -> void:
	site = parent
	world = site.world

func _stale() -> String:
	return Lang.t("El tajo ha cambiado. Vuelve a elegir.","The work site changed. Choose again.")

func _denied() -> String:
	return Lang.t("No tienes permiso de obra.","No building permission.")

func _target(request: Dictionary) -> Dictionary:
	var row: Dictionary = site.rows.get(request.get("target",""),{})
	return row if not row.is_empty() and row.rev == request.get("rev",-1) else {}

func immediate(actor: Node3D, request: Dictionary) -> String:
	var row := _target(request)
	if row.is_empty() or reserved.has(row.id):
		return _stale()
	var peer: int = site.peer_of(actor)
	var identity: String = site.identity(actor)
	if request.op == "Tow" and row.kind == "Load":
		return site.supplies.toggle_tow(peer,actor,row)
	if site.supplies.hauling.has(peer):
		return Lang.t("Suelta la carga con F.","Release the load with F.")
	match request.op:
		"Toggle":
			return site.access.toggle(actor,row,request.get("pin",""))
		"TakeKey":
			if row.kind == "Key":
				return site.access.collect(actor,row)
		"DropKey":
			if row.mode=="Lock" and site.access.drop_key(row,identity,actor.global_position):
				return ""
		"Load","Unload":
			return site.supplies.transfer(actor,row,request.op=="Unload")
		"Crew":
			if row.kind not in Book.ROOTS or row.owner != identity or not site.rules.within(actor,row):
				return _denied()
			var other: Node3D = site.actor_for(request.get("peer",0))
			if not site.fit(other) or actor.global_position.distance_to(other.global_position)>4.:
				return Lang.t("El compañero debe estar a tu lado.","Your teammate must be beside you.")
			var guest: String = site.identity(other)
			if guest==identity or guest.is_empty():
				return _denied()
			if row.crew.has(guest):
				row.crew.erase(guest)
			else:
				row.crew.append(guest)
			site.put(row)
			return ""
	return _stale()

func _upgrade(actor: Node3D, request: Dictionary, plan: Dictionary) -> String:
	var row := _target(request)
	if not site.rules.alive(row) or row.kind in ["Key","Load"] or not site.rules.within(actor,row):
		return _stale()
	var base: Dictionary = site.bases.get(row.base,{})
	if base.is_empty() or not site.can_build(actor,base):
		return _denied()
	if plan.op not in ["Repair","Recover"] and not site.owns(actor,base):
		return _denied()
	plan.at = Book.anchor(row)
	plan.target = row
	match plan.op:
		"Lock","Dial":
			if row.kind not in Book.DOORS or not row.mode.is_empty() or row.open:
				return Lang.t("Elige una puerta cerrada sin cerradura.","Choose a closed door without a lock.")
		"Straps":
			if row.kind not in Book.DOORS or row.steel or row.open:
				return Lang.t("Cierra una puerta de madera.","Close a wooden door.")
		"Gate":
			if row.kind != "Fence":
				return Lang.t("Primero monta una empalizada.","Fit a palisade first.")
			var gate := row.duplicate()
			gate.kind = "Gate"
			if not site.rules.can_swing(gate):
				return Lang.t("Deja sitio para ambas hojas.","Clear both gate leaves.")
		"Repair":
			if row.hp >= Book.max_hp(row):
				return Lang.t("No necesita reparación.","No repairs needed.")
			plan.cost = Book.repair_cost(row)
		"Recover":
			if row.kind not in site.rules.SKINS:
				return _stale()
		"Dismantle":
			if row.kind in site.rules.SKINS:
				return Lang.t("Usa Retirar la red.","Use Recover netting.")
			if not row.mode.is_empty() and not row.open:
				return Lang.t("Primero abre con la llave o el código.","Unlock and open the door first.")
			return site.rules.removal_error(row)
	return ""

func preview(actor: Node3D, req: Dictionary) -> Dictionary:
	if not Records.valid_request(req) or not Book.RECIPES.has(req.op):
		return {"error":_stale()}
	var recipe: Array = Book.RECIPES[req.op]
	var plan := {"op":req.op,"at":actor.global_position,"seconds":recipe[2],
		"cost":recipe[3].duplicate(),"pay":[],"error":"","resources":[]}
	if req.op in Book.SUPPLY:
		plan.error = site.supplies.prepare(actor,req,plan)
	elif req.op in Book.UPGRADES:
		plan.error = _upgrade(actor,req,plan)
	else:
		plan.error = site.rules.place(actor,req,plan)
	if not plan.error.is_empty():
		return plan
	plan.error = site.supplies.settle_plan(actor,plan)
	if not plan.error.is_empty():
		plan.missing = true
		return plan
	if plan.has("part"):
		var part: Dictionary = plan.part
		if part.kind not in Book.ROOTS:
			plan.resources.append(site.rules.slot(part.base,part.kind,part.level,part.side))
	if plan.has("source"):
		plan.resources.append(plan.source)
	if plan.has("target"):
		plan.resources.append(plan.target.id)
	if plan.has("lots"):
		plan.resources.append_array(plan.lots)
	for lot in plan.pay:
		plan.resources.append(lot.id)
	if plan.has("kit"):
		plan.resources.append(plan.kit)
	for id in plan.resources:
		if reserved.has(id) and reserved[id]!=site.peer_of(actor):
			plan.error = Lang.t("Otra persona está trabajando aquí.","Another survivor is working here.")
			break
	return plan

func _apply(actor: Node3D, plan: Dictionary, lock: Dictionary) -> String:
	if plan.op in Book.SUPPLY:
		return "" if site.supplies.make(actor,plan) else _stale()
	if plan.op == "Recover":
		if actor == world.player:
			plan.dropped_net = not world._return_camo_net(actor,actor.global_position)
		else:
			var net := Item.create("Tela de camuflaje","material",.8,1,0.) as Item
			plan.recovered = PlayerController.proxy_receive_pickup(actor,net)
			if not plan.recovered:
				world._drop_camo_net(actor.global_position)
				plan.dropped_net = true
		site.erase(plan.target.id)
		return ""
	site.supplies.spend(actor,plan)
	if plan.has("part"):
		var part: Dictionary = plan.part
		if part.kind in Book.ROOTS:
			part.owner = site.identity(actor)
			part.crew = []
		if plan.has("replace"):
			site.erase(plan.replace)
		part.spent = plan.cost
		if part.kind == "Flights" and part.level > 0:
			_set_stair_landing(part,true)
		site.put(part)
		return ""
	var row: Dictionary = plan.target
	match plan.op:
		"Lock","Dial":
			row.merge(lock,true)
		"Straps":
			row.steel = true
			row.hp *= 2
		"Repair":
			row.hp = mini(Book.max_hp(row),int(row.hp)+ceili(Book.max_hp(row)*.20))
		"Gate":
			var fraction := float(row.hp)/Book.max_hp(row)
			row.kind = "Gate"
			row.hp = maxi(1,roundi(Book.max_hp(row)*fraction))
			site.supplies.add(row.spent,plan.cost)
		"Dismantle":
			site.access.retire(row)
			if row.kind == "Flights" and row.level > 0:
				_set_stair_landing(row,false)
			if row.kind in Book.ROOTS:
				for dependent in site.rows.values():
					if dependent.base == row.id and dependent.id != row.id:
						site.erase(dependent.id)
			site.erase(row.id)
			site.supplies.salvage(row,actor.global_position)
			return ""
	site.put(row)
	return ""

func _set_stair_landing(upper: Dictionary, continuing: bool) -> void:
	# Only the last landing has a guard across the start of the next flight.
	var lower: Dictionary = site.rules.find(upper.base,"Flights",upper.level-1,upper.side)
	lower.mask = Book.STAIRS_CONTINUE if continuing else 0
	site.put(lower)

func health(actor: Node3D) -> float:
	return actor.stats.health if actor == world.player else float(actor.get_meta("proxy_health",100.))

## Only timed work needs a steady stance. Hauling and using doors must still
## work in motion, and a proxy has no local body velocity.
func _steady(actor: Node3D) -> bool:
	if actor == world.player:
		return not actor.is_crouching and not actor.is_prone and Vector2(actor.velocity.x,actor.velocity.z).length_squared()<.01
	var pose: Dictionary = world.net.players[site.peer_of(actor)]
	var clip := str(pose.get("anim","")).to_lower()
	return not (pose.get("prone",false) or pose.get("crouching",false) or clip.contains("walk") or clip.contains("run"))

func _tool(actor: Node3D) -> Dictionary:
	var item: Dictionary = site.supplies.tool(actor)
	if item.is_empty():
		return {}
	var slot: int = actor.get_held_item().get_instance_id() if actor==world.player else actor.get_meta("saved_held_idx",-1)
	return {"slot":slot,"name":item.get("name",""),"type":item.get("type",""),"wear":item.get("durability",100.)}

## Watch only the stock, part and permit used by this order, not another
## survivor's unrelated work on the other side of the map.
func _revisions(request: Dictionary, plan: Dictionary) -> Dictionary:
	var revisions := {}
	var base: String = plan.target.base if plan.op in Book.UPGRADES else request.get("base","")
	if site.bases.has(base):
		revisions[base] = site.bases[base].rev
	for id in plan.resources:
		if site.rows.has(id):
			revisions[id] = site.rows[id].rev
	return revisions

func _current(revisions: Dictionary) -> bool:
	for id in revisions:
		if site.rows.get(id,{}).get("rev")!=revisions[id]:
			return false
	return true

func start(peer: int, request: Dictionary, ticket: int) -> void:
	var actor: Node3D = site.actor_for(peer)
	if not site.fit(actor) or not Records.valid_request(request) or jobs.has(peer):
		site.reply(peer,ticket,_denied())
		return
	if request.op=="Inspect":
		var chest := _target(request)
		if chest.get("kind")!="Crate" or not site.rules.within(actor,chest,2.6):
			site.reply(peer,ticket,Lang.t("Arcón fuera de alcance.","Chest out of reach."))
			return
		# Never include the stored items in a build snapshot or a public delta.
		site.reply(peer,ticket,"",{"chest":"work_"+chest.id,"contents":chest.contents})
		return
	if request.op in QUICK:
		var result := immediate(actor,request)
		if result.is_empty():
			site.commit()
		site.reply(peer,ticket,result)
		return
	if site.supplies.hauling.has(peer):
		site.reply(peer,ticket,Lang.t("Deja el trineo con F.","Park the skid with F."))
		return
	if not _steady(actor):
		site.reply(peer,ticket,Lang.t("Ponte de pie y detente para trabajar.","Stand up and stop moving to work."))
		return
	if request.op=="Dial" and not Access.valid_pin(request.get("pin","")):
		site.reply(peer,ticket,Lang.t("Elige cuatro cifras.","Choose four digits."))
		return
	var plan := preview(actor,request)
	if not plan.error.is_empty():
		site.reply(peer,ticket,plan.error)
		return
	# Keep only the prospective lock, never the digits, during the work timer.
	var lock := {}
	if plan.op in ["Lock","Dial"]:
		site.access.fit_lock(lock,plan.op,site.identity(actor),request.get("pin",""))
	var order := request.duplicate()
	order.erase("pin")
	for id in plan.resources:
		reserved[id] = peer
	jobs[peer] = {"req":order,"lock":lock,"ticket":ticket,"at":actor.global_position,
		"identity":site.identity(actor),"hp":health(actor),"tool":_tool(actor),"revisions":_revisions(request,plan),
		"resources":plan.resources,"cost":plan.cost,"duration":plan.seconds,
		"due":Time.get_ticks_msec()+plan.seconds*1000}
	site.started(peer,ticket,request.op,plan.seconds)

func cancel(peer: int, notify := true) -> void:
	if not jobs.has(peer):
		return
	var job: Dictionary = jobs[peer]
	for id in job.resources:
		reserved.erase(id)
	jobs.erase(peer)
	if notify:
		site.reply(peer,job.ticket,Lang.t("Obra interrumpida. No se ha gastado material.","Work stopped. No supplies used."))

func tick() -> void:
	for peer in jobs.keys():
		var job: Dictionary = jobs[peer]
		var actor: Node3D = site.actor_for(peer)
		if not site.fit(actor) or not _steady(actor) or site.identity(actor)!=job.identity or actor.global_position.distance_to(job.at)>.4 \
				or _tool(actor)!=job.tool or not _current(job.revisions):
			cancel(peer)
			continue
		# Recovery is passive. Compare damage with the last tick, not the start of a long job.
		var hp := health(actor)
		if hp < job.hp:
			cancel(peer)
			continue
		job.hp = hp
		if Time.get_ticks_msec() < job.due:
			continue
		var plan := preview(actor,job.req)
		cancel(peer,false)
		if plan.error.is_empty() and (plan.seconds>job.duration or plan.cost!=job.cost or plan.resources!=job.resources):
			plan.error = _stale()
		if plan.error.is_empty():
			plan.error = _apply(actor,plan,job.lock)
		if plan.error.is_empty():
			site.commit()
		var receipt := {}
		if plan.get("dropped_net",false):
			receipt.dropped_net = true
		if plan.error.is_empty() and actor != world.player:
			if plan.get("wear",false) or plan.get("hammer",false):
				receipt.tool = job.tool.name
				receipt.durability = site.supplies.tool(actor).get("durability",0.)
			if plan.get("net",false) or plan.get("recovered",false):
				receipt.net = -1 if plan.get("net",false) else 1
		site.reply(peer,job.ticket,plan.error,receipt)
