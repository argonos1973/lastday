extends RefCounted
## Long stock never enters the client-authored pocket inventory. A skid, a
## saw cut and a building site all transfer the same server-owned lots.
const Book = preload("res://scripts/construction/Catalog.gd")
const Assembly = preload("res://scripts/construction/Assembly.gd")
const Lang = preload("res://scripts/GameLang.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const West = preload("res://scripts/WestTerrain.gd")
const South = preload("res://scripts/SouthSites.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const MILL := West.MILL + Vector3(0,0,-10)
const YARDS := {
	"Ciudad": Vector3(104,0,782),
	"Aserradero": MILL,
	"La Ferrera": South.MILL + Vector3(-6,0,-2),
	"La Veta": Pass.MOUTH + Vector3(0,0,7),
}
const PERIOD := 1800
const YARD_REACH := 8.0
const RANGE := 4.5
var site
var world
var banks := {}
var hauling := {}
var _tow_clock := 0.0

func _init(parent) -> void:
	site = parent
	world = site.world

func _mill_open() -> bool:
	return not (is_instance_valid(world.war_damage) and world.war_damage.is_ruined("west_Mill"))

func mill_working(p: Vector3) -> bool:
	return p.distance_to(MILL) <= 18.0 and _mill_open()

func tree_near(actor: Node3D) -> String:
	var here := actor.global_position
	var facing := -actor.global_basis.z
	var cell: Vector2i = world._tree_grid_key(here)
	var best := ""
	var score := INF
	for x in range(cell.x-1,cell.x+2):
		for z in range(cell.y-1,cell.y+2):
			for tree in world._tree_grid.get(Vector2i(x,z),[]):
				var v: Vector3 = tree.pos - here
				if v.length_squared() > 5.76:
					continue
				var id := "fell_tree_%d" % tree.id
				var s := v.length() - facing.dot(v.normalized())
				if s < score and mature(id):
					best = id
					score = s
	return best

func mature(id: String) -> bool:
	var tree: Dictionary = world._tree_entry_for_action(id)
	if tree.is_empty() or id != "fell_tree_%d" % tree.id or tree.has("fruit") or tree.get("cannon_only",false) \
			or world.is_action_depleted(id) or world._felled_tree_positions.has(world._tree_mm_slot_key(tree.pos)):
		return false
	var xf: Transform3D = tree.get("mm_transform",Transform3D.IDENTITY)
	var height := float(tree.get("tree_scale",xf.basis.x.length())) * float(Trees.TOP[clampi(int(tree.get("variant_idx",0)),0,Trees.TOP.size()-1)])
	return height >= 7.5

static func bank(i: int) -> Vector3:
	return Pass.MINE + Pass.vein_frame(i) * Vector3(0,.12,1.48)

func closest(p: Vector3, quarry: bool) -> Dictionary:
	if not quarry:
		return _nearest(p,YARDS)
	var nodes := {}
	for i in Pass.FACES.size():
		nodes["La Veta %d" % (i+1)] = bank(i)
	return _nearest(p,nodes)

func _box_ready_at(id: String) -> float:
	if YARDS[id]==MILL and not _mill_open():
		return INF
	return float(banks.get(id,0))

func box_in_reach(p: Vector3) -> bool:
	if not site._preserved.is_empty() or (not site.authority and not site.synced):
		return false
	for id in YARDS:
		if p.distance_squared_to(YARDS[id]) <= YARD_REACH*YARD_REACH:
			return _box_ready_at(id) <= world._regrowth_now()
	return false

func next_box(p: Vector3) -> Dictionary:
	if not site._preserved.is_empty() or (not site.authority and not site.synced):
		return {}
	var now: float = world._regrowth_now()
	var stocked := {}
	for id in YARDS:
		if _box_ready_at(id) <= now:
			stocked[id] = YARDS[id]
	return _nearest(p,stocked)

func box_wait() -> String:
	var earliest := INF
	for id in YARDS:
		earliest = minf(earliest,_box_ready_at(id))
	var left: float = earliest-world._regrowth_now()
	if not is_finite(left) or left<=0:
		return Lang.t("Sin cajas disponibles","No toolboxes available")
	return Lang.t("Próxima caja en %d min","Next toolbox in %d min") % ceili(left/60.)

static func _nearest(p: Vector3, nodes: Dictionary) -> Dictionary:
	var found := {}
	for id in nodes:
		var d := p.distance_to(nodes[id])
		if found.is_empty() or d < found.distance:
			found = {"id":id,"distance":d,"pos":nodes[id]}
	return found

func tool(actor: Node3D) -> Dictionary:
	if actor == world.player:
		var held = actor.get_held_item()
		return held.to_dict() if held != null else {}
	return world._held_harvest_entry(actor)

func has_tool(actor: Node3D, op: String) -> bool:
	var raw := tool(actor)
	if float(raw.get("durability",100)) <= 0:
		return false
	if op == "Fell":
		return raw.get("type") == "tool_axe" and raw.get("name") == "Hacha"
	return raw.get("type") == "tool_pickaxe" and raw.get("name") == "Pico"

func wear(actor: Node3D, amount: float) -> void:
	if actor == world.player:
		actor.get_held_item().reduce_durability(amount)
		actor.inventory.changed.emit()
	else:
		var raw := tool(actor)
		var item := Item.from_dict(raw) as Item
		item.reduce_durability(amount)
		raw.durability = item.durability

func _source_clear(actor: Node3D, p: Vector3, tree := false) -> bool:
	var start := actor.global_position + Vector3.UP*1.25
	var end := p + Vector3.UP*(1.05 if tree else .23)
	var excluded: Array[RID] = []
	if actor is CollisionObject3D:
		excluded.append(actor.get_rid())
	var ray := PhysicsRayQueryParameters3D.create(start,end,5,excluded)
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty():
		return true
	var collider = hit.collider
	return (tree and (collider.has_meta("forest_tree_id") or str(collider.name).begins_with("ForestCol"))) \
		or (not collider.has_meta("work_id") and hit.position.distance_to(end) < (.46 if tree else .18))

func prepare(actor: Node3D, request: Dictionary, plan: Dictionary) -> String:
	var p := actor.global_position
	var op: String = plan.op
	if hauling.has(site.peer_of(actor)):
		return Lang.t("Deja el trineo con F.", "Park the skid with F.")
	if op == "Fell":
		var id: String = request.get("target","")
		if not id.begins_with("fell_tree_") or not id.trim_prefix("fell_tree_").is_valid_int() or not mature(id):
			return Lang.t("Busca un árbol adulto talable.", "Find a mature fellable tree.")
		var at: Vector3 = world._tree_entry_for_action(id).pos
		if p.distance_to(at) > 2.4 or not _source_clear(actor,at,true):
			return Lang.t("Acércate al tronco.", "Move closer to the trunk.")
		if not has_tool(actor,op):
			return Lang.t("Equipa un hacha de acero.", "Equip a working steel axe.")
		if world._stash_reserved(id):
			return Lang.t("Alguien está talando ese árbol.","Someone is already cutting this tree.")
		plan.source = id
		plan.at = at
		plan.wear = true
	elif op in ["Tools","Quarry"]:
		var quarry := op == "Quarry"
		var nearest := closest(p,quarry)
		# Give directions to available stock, but validate collection and
		# explain a local cooldown at the actual site under the player's feet.
		if not quarry and nearest.distance > YARD_REACH:
			nearest = next_box(p)
			if nearest.is_empty():
				return box_wait()
		if nearest.distance > (3.2 if quarry else YARD_REACH) or (quarry and not _source_clear(actor,nearest.pos)):
			return Lang.t("Punto de trabajo: %s · %d m", "Work site: %s · %d m") % [nearest.id,ceili(nearest.distance)]
		if quarry and not has_tool(actor,op):
			return Lang.t("Equipa un pico en buen estado.", "Equip a working pickaxe.")
		if nearest.pos == MILL and not mill_working(p):
			return Lang.t("Aserradero en ruinas.", "The sawmill is in ruins.")
		# Store the time the last missing cut will be back. A restart cannot
		# refill the face and a long absence never banks more than three cuts.
		var left: float = float(banks.get(nearest.id,0)) - world._regrowth_now()
		if left > PERIOD * (2 if quarry else 0):
			return Lang.t("%s se repone en %d min.", "%s restocks in %d min.") % [nearest.id,ceili((left - (PERIOD*2 if quarry else 0))/60.)]
		plan.source = nearest.id
		plan.wear = quarry
		if quarry:
			plan.at = nearest.pos
	elif op == "Bundle":
		plan.lots = _bundle(actor)
		if plan.lots.size() < 2:
			return Lang.t("Acerca dos cargas que sumen hasta 120 kg.", "Bring two loads totalling up to 120 kg.")
	elif op == "Hoist":
		var load_: Dictionary = site.rows.get(request.get("target",""),{})
		var lift := hoist(actor,load_)
		if lift.is_empty() or lift.base != request.get("base") or load_.rev != request.get("rev"):
			return Lang.t("Acerca la carga al borde libre y sube a la plataforma.","Park the load outside a free edge and climb onto the platform.")
		plan.at = lift.at
		plan.source = lift.socket
		plan.target = load_
		plan.seconds *= lift.level
	elif op in Book.SAW:
		if mill_working(p):
			plan.seconds = 10
		else:
			for row in site.rows.values():
				if row.kind == "Bench" and site.rules.within(actor,row,2.6):
					plan.seconds = 20
					break
	return ""

## The same skid can be hauled up from the open face of a watchtower.
## Derive both endpoints from the actual load and the deck under the worker.
func hoist(actor: Node3D, lot: Dictionary) -> Dictionary:
	if lot.get("kind") != "Load" or lot.carrier or lot.has("cargo") or lot.stock.has("X"):
		return {}
	var feet := actor.global_position
	var lift: float = feet.y-lot.pos.y
	if lift<2.1 or lift>6.25 or feet.distance_squared_to(lot.pos)>53.:
		return {}
	for base in site.bases.values():
		if base.kind!="Foot" or not site.can_build(actor,base) or base.pos.distance_squared_to(feet)>39.:
			continue
		var level := roundi((feet.y-base.pos.y)/Book.RISE)
		if level<1 or level>2 or not (site.rules.has(base.id,"Deck",level-1) or site.rules.has(base.id,"Loft",level-1)):
			continue
		for side in 4:
			var xf := Assembly.pose(base)*Transform3D(Book.axis(side),Vector3.UP*level*Book.RISE)
			var local := xf.affine_inverse()*feet
			var source: Vector3 = xf.affine_inverse()*lot.pos
			if absf(local.y)>.32 or absf(local.x)>1.4 or local.z<.55 or local.z>1.51 \
					or absf(source.x)>1.2 or source.z<1.92 or source.z>3.2:
				continue
			if site.rules.alive(site.rules.find(base.id,"edge",level,side)) or site.rules.has(base.id,"Flights",level-1,side):
				continue
			var upper := xf*Vector3(source.x,.6,source.z)
			var at := xf*Vector3(source.x,0,1.06)
			var query := PhysicsRayQueryParameters3D.create(lot.pos+Vector3.UP*.18,upper,5)
			query.hit_from_inside = true
			if not actor.get_world_3d().direct_space_state.intersect_ray(query).is_empty() or not _source_clear(actor,upper):
				continue
			return {"base":base.id,"level":level,"at":at,"socket":site.rules.slot(base.id,"edge",level,side)}
	return {}

func _bundle(actor: Node3D) -> Array:
	var lots := []
	var kg := 0.0
	for row in site.rows.values():
		if row.kind != "Load" or row.carrier or row.has("cargo") or row.pos.distance_to(actor.global_position) > Book.REACH:
			continue
		var weight := Book.weight(row.stock)
		if weight + kg <= Book.CARRY_KG and _source_clear(actor,row.pos):
			kg += weight
			lots.append(row.id)
	return lots

func sources(actor: Node3D, at: Vector3, ground: bool) -> Array:
	var out := []
	var p := actor.global_position
	for row in site.rows.values():
		if row.kind == "Load" and not row.carrier and not row.has("cargo") and p.distance_squared_to(row.pos) <= RANGE*RANGE \
				and at.distance_squared_to(row.pos) <= 36.0 and _source_clear(actor,row.pos):
			out.append({"id":row.id,"stock":row.stock,"distance":p.distance_squared_to(row.pos)})
	out.sort_custom(func(a,b): return a.distance < b.distance)
	if not ground:
		return out
	# The same physical piles as K crafting. Never charge someone else's
	# backpack, trunk, reserved pickup or the contents of a closed room.
	for d in world._dropped_items:
		var material = Book.LOOSE.get(d.get("name"))
		if not material or world._stash_reserved(d.id) or world.is_action_depleted(d.id):
			continue
		var pos: Vector3 = world._entry_position(d)
		if not pos.is_finite() or p.distance_squared_to(pos) > RANGE*RANGE or at.distance_squared_to(pos) > 36 or not _source_clear(actor,pos):
			continue
		var stack: Dictionary = world._ground_craft_stock(d.id)
		if not stack.is_empty() and stack.qty > 0:
			out.append({"id":d.id,"stock":{material:stack.qty},"stack":stack})
	return out

static func add(dest: Dictionary, stock: Dictionary) -> void:
	for k in stock:
		dest[k] = int(dest.get(k,0)) + int(stock[k])

func settle_plan(actor: Node3D, plan: Dictionary) -> String:
	var cost: Dictionary = plan.cost.duplicate()
	var tool_needed: bool = plan.op not in Book.SUPPLY or (plan.op in Book.SAW and plan.seconds == 30)
	if plan.op in ["Screen","Fly","Veil","Recover"]:
		tool_needed = false
	if cost.is_empty() and not tool_needed:
		return ""
	if tool_needed and plan.op not in Book.SAW:
		var held := tool(actor)
		if held.get("name") == "Martillo" and held.get("type") == "tool_hammer" and float(held.get("durability",100)) > 0:
			tool_needed = false
			plan.hammer = true
	var stacks := sources(actor,plan.at,cost.has("N") or cost.has("P") or cost.has("R"))
	for lot in stacks:
		if tool_needed and lot.stock.has("K"):
			plan.kit = lot.id
			tool_needed = false
		var used := {}
		for k in lot.stock:
			var n := mini(cost.get(k,0),lot.stock[k])
			if n > 0:
				cost[k] -= n
				used[k] = n
		if not used.is_empty():
			lot.used = used
			plan.pay.append(lot)
	if tool_needed:
		return Lang.t("Acerca la caja con serrucho y martillo.", "Bring the toolbox with saw and hammer.")
	if cost.get("N",0) == 1 and _has_net(actor):
		plan.net = true
		cost.N = 0
	var missing := Book.list(cost)
	return "" if missing.is_empty() else Lang.t("Falta: ", "Missing: ")+missing

func _has_net(actor: Node3D) -> bool:
	if actor == world.player:
		return world._player_has_camo_net(actor)
	var items: Array = actor.get_meta("saved_inventory",[]).duplicate()
	items.append(actor.get_meta("saved_extra",{}).get("held_item_data"))
	for raw in items:
		if raw is Dictionary and raw.get("name") == "Tela de camuflaje" and raw.get("type") == "material" and raw.get("quantity",1) > 0:
			return true
	return false

func spend(actor: Node3D, plan: Dictionary) -> void:
	if plan.has("kit"):
		var kit: Dictionary = site.rows[plan.kit]
		kit.wear = int(kit.get("wear",0)) + 1
		if kit.wear >= 100:
			kit.wear = 0
			kit.stock.K -= 1
			if kit.stock.K==0:
				kit.stock.erase("K")
		if kit.stock.is_empty():
			site.erase(kit.id)
		else:
			site.put(kit)
	if plan.get("hammer",false):
		wear(actor,1)
	if plan.get("net",false):
		if actor == world.player:
			world._consume_player_camo_net(actor)
		else:
			world._saved_inventory_remove(site.peer_of(actor),"Tela de camuflaje","material",1)
	for lot in plan.pay:
		if lot.has("stack"):
			var qty: int = lot.stack.qty - int(lot.used.values()[0])
			world._commit_ground_craft(lot.id,lot.stack,qty,lot.stack.durability)
			if site.networked:
				world.net.ground_craft_state_changed.rpc(lot.id,qty,lot.stack.durability)
			continue
		var row: Dictionary = site.rows[lot.id]
		for k in lot.used:
			row.stock[k] -= lot.used[k]
			if row.stock[k] == 0:
				row.stock.erase(k)
		if row.stock.is_empty():
			site.erase(row.id)
		else:
			site.put(row)

func load_at(at: Vector3, stock: Dictionary, yaw: float, wear_used := 0) -> void:
	var row: Dictionary = site.create("Load",at,yaw)
	row.stock = stock.duplicate()
	row.carrier = 0
	row.wear = wear_used
	site.put(row)

func salvage(part: Dictionary, at: Vector3) -> void:
	var condition := 1.0 if Book.max_hp(part)==0 else float(part.hp)/Book.max_hp(part)
	var stock := {}
	var offset := Vector3.ZERO
	for k in part.get("spent",{}):
		if k not in ["M","T","V","H","P","J","R"]:
			continue
		var qty := floori(int(part.spent[k])*condition*(1.0 if k=="H" else .7))
		for i in qty:
			if Book.weight(stock)+Book.MATERIALS[k][2]>Book.CARRY_KG:
				load_at(at+offset,stock,part.yaw)
				stock.clear()
				offset.x += .22
			stock[k] = stock.get(k,0)+1
	if not stock.is_empty():
		load_at(at+offset,stock,part.yaw)

func make(actor: Node3D, plan: Dictionary) -> bool:
	var op: String = plan.op
	var p := actor.global_position
	var yaw := actor.rotation.y
	if op == "Fell":
		if not world._commit_harvest(plan.source,[],"tree_remains",plan.at):
			return false
		for side in [-1,1]:
			load_at(plan.at + Basis(Vector3.UP,yaw).x*.41*side,{"X":1},yaw)
	elif op in ["Quarry","Tools"]:
		var now: float = world._regrowth_now()
		banks[plan.source] = maxf(now,float(banks.get(plan.source,0))) + PERIOD
		load_at(p,{"M":4,"P":4} if op == "Quarry" else Book.STOCK,yaw)
	elif op in Book.SAW:
		var source: Dictionary = site.rows[plan.pay.front().id]
		var at: Vector3 = source.pos
		spend(actor,plan)
		load_at(at,Book.SAW[op],yaw)
	elif op == "Bundle":
		var stock := {}
		var worn := 0
		for id in plan.lots:
			add(stock,site.rows[id].stock)
			worn += int(site.rows[id].get("wear",0))
			site.erase(id)
		if worn >= 100:
			stock.K -= floori(worn/100.0)
		load_at(p,stock,yaw,worn%100)
	elif op == "Hoist":
		plan.target.pos = plan.at
		site.put(plan.target)
	if plan.get("wear",false):
		wear(actor,world.HARVEST_WEAR)
	return true

func toggle_tow(peer: int, actor: Node3D, part: Dictionary) -> String:
	if part.carrier == peer and hauling.get(peer) == part.id:
		park(peer)
		return ""
	if part.carrier or part.has("cargo") or hauling.has(peer) or actor.global_position.distance_to(part.pos)>2.8 or not _source_clear(actor,part.pos):
		return Lang.t("Carga ocupada o inaccesible.", "Load in use or unreachable.")
	if not tool(actor).is_empty() or actor != world.player and not str(actor.get_meta("saved_held_item","")).is_empty():
		return Lang.t("Deja las manos libres para arrastrar.", "Free your hands to pull the skid.")
	hauling[peer] = part.id
	part.carrier = peer
	site.put(part)
	return ""

func trunk(actor: Node3D):
	for vehicle in world.ground_vehicles.values():
		if vehicle.has_method("trunk_reaches") and vehicle.trunk_reaches(actor,site.peer_of(actor)):
			return vehicle
	return null

func cargo(id: String) -> Array:
	return site.rows.values().filter(func(row): return row.get("cargo") == id)

func cargo_weight(id: String) -> float:
	var kg := 0.
	for row in cargo(id):
		kg += Book.weight(row.stock)
	return kg

func _free_rack(truck) -> int:
	var slots := Book.rack_slots(truck.vehicle_kind)
	var occupied := {}
	for lot in cargo(truck.boat_id):
		if lot.has("rack"):
			occupied[lot.rack] = true
	var excluded: Array[RID] = [truck.get_rid()]
	for i in slots.size():
		if occupied.has(i):
			continue
		var at: Transform3D = truck.global_transform.translated_local(slots[i][1])
		if not site.rules.occupied(at,slots[i][2],excluded):
			return i
	return -1

func _unload(part: Dictionary, at: Vector3, yaw: float) -> void:
	part.erase("cargo")
	part.erase("rack")
	part.pos = at
	part.yaw = yaw
	site.put(part)

## Move the original lots, never create pickups from a second inventory.
## A parked vehicle retains its load when the driver gets out or disconnects.
func spill(truck) -> void:
	if not site.authority:
		return
	var lots := cargo(truck.boat_id)
	for i in lots.size():
		var side := Vector3(-2.55 if i%2==0 else 2.55,0,.85 if i%4<2 else -.85)
		var near: Vector3 = truck.to_global(side)
		var ground: Vector3 = truck._exit_point_at(truck.global_transform,1.9,near)
		_unload(lots[i],ground if ground.is_finite() else near,truck.rotation.y)

func restore_cargo() -> void:
	if not site.authority:
		return
	# Both the construction ledger and the saved vehicle poses must be ready.
	var seats := {}
	for row in site.rows.values():
		if not row.has("cargo"):
			continue
		var truck = world.ground_vehicles.get(row.cargo)
		if not is_instance_valid(truck):
			_unload(row,row.pos,row.yaw)
		elif truck.destroyed:
			spill(truck)
		elif Book.timber(row.stock):
			var key := "%s:%d"%[row.cargo,row.get("rack",-1)]
			if not row.has("rack") or row.rack>=Book.rack_slots(truck.vehicle_kind).size() or seats.has(key):
				_unload(row,row.pos,row.yaw)
			else:
				seats[key] = true

func transfer(actor: Node3D, part: Dictionary, unload: bool) -> String:
	var truck = trunk(actor)
	if not is_instance_valid(truck) or part.kind!="Load" or part.carrier:
		return Lang.t("Acércate al portón del vehículo parado.","Stand at the parked vehicle's tailgate.")
	if unload:
		if part.get("cargo") != truck.boat_id:
			return Lang.t("La carga no está en ese vehículo.","Load not on board.")
		_unload(part,actor.global_position,truck.rotation.y)
	else:
		if part.has("cargo") or not site.rules.within(actor,part,2.8):
			return Lang.t("Acerca la carga al maletero.","Move the load closer to the trunk.")
		if Book.timber(part.stock) and truck.vehicle_kind not in Book.RACKS:
			return Lang.t("La madera larga necesita la Vega o la Senda.","Use a Vega or Senda for long timber.")
		if truck.hold_items.size() >= truck.trunk_item_slots():
			return Lang.t("No quedan huecos en el maletero.","No trunk slots left.")
		if Book.weight(part.stock) > truck.hold_free_weight():
			return Lang.t("Se excede la carga útil.","Over payload limit.")
		if Book.timber(part.stock):
			var slot := _free_rack(truck)
			if slot<0:
				return Lang.t("Sin espacio libre en la baca.","No clear space on the rack.")
			part.rack = slot
		part.cargo = truck.boat_id
		site.put(part)
	return ""

func park(peer: int) -> void:
	if hauling.has(peer):
		var part: Dictionary = site.rows[hauling[peer]]
		part.carrier = 0
		hauling.erase(peer)
		site.put(part)
		if peer == site.local_peer():
			site._refresh_towing()

func tick(delta: float) -> void:
	if hauling.is_empty():
		return
	_tow_clock += delta
	if _tow_clock < .15:
		return
	var elapsed := _tow_clock
	_tow_clock = 0
	for peer in hauling.keys():
		var actor: Node3D = site.actor_for(peer)
		var row: Dictionary = site.rows[hauling[peer]]
		if not site.fit(actor) or not tool(actor).is_empty() or (actor != world.player and not str(actor.get_meta("saved_held_item","")).is_empty()):
			park(peer)
			site.commit()
			continue
		var offset: Vector3 = actor.global_position - row.pos
		var distance := Vector2(offset.x,offset.z).length()
		if distance > maxf(3.6,1.9+elapsed*5) or absf(offset.y) > 1.8 or not _source_clear(actor,row.pos):
			park(peer)
			site.commit()
			continue
		if distance <= 1.72:
			continue
		var p: Vector3 = actor.global_position - offset * (1.72/distance)
		var query := PhysicsRayQueryParameters3D.create(p+Vector3.UP*.75,p-Vector3.UP*1.9,5)
		var floor_hit := actor.get_world_3d().direct_space_state.intersect_ray(query)
		if not floor_hit.is_empty():
			p.y = floor_hit.position.y
		if floor_hit.is_empty() or floor_hit.normal.y < .64 or world.get_river_depth_at(p) > .25 or world.get_sea_depth_at(p) > .25:
			park(peer)
			site.commit()
			continue
		row.pos = p
		row.yaw = atan2(-offset.x,-offset.z)
		site.move_load(row)
