extends SceneTree
## Small real physics world, no save files. Only the work clock is advanced.
## Run on both packages. The GUI and model checks are in ConstructionClientRegression.
const Site = preload("res://scripts/construction/Site.gd")
const Book = Site.Book
const Civil = preload("res://scripts/CivilVehicle.gd")
const Truck = preload("res://scripts/Humvee.gd")
const Shots = preload("res://scripts/VehicleShots.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const BASE := Vector3(180,0,154)
const YARD := BASE+Vector3.RIGHT*12
const TOWER := BASE+Vector3.LEFT*12
const STEPS := BASE+Vector3.FORWARD*14
const CLOTH := "Tela de camuflaje"

class World extends "res://scripts/Main.gd":
	var saves := 0
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _save_world_change_silent() -> void:
		saves += 1
	func _exit_tree() -> void: pass

class Actor extends PlayerController:
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		inventory = Inventory.new()
		add_child(inventory)
		stats = SurvivalStats.new()
		add_child(stats)
		stats.set_process(false)
		camera = Camera3D.new()
		add_child(camera)
	func _sync_held_item() -> void: pass

var world: World
var site: Site
var actor: Actor
var errors := 0
var result := ""

func _initialize() -> void:
	if OS.has_feature("dedicated_server"):
		root.get_node("NetworkManager").call_deferred("close_connection")
	call_deferred("run")

func check(ok: bool, label: String) -> bool:
	if not ok:
		errors += 1
		print("FAIL ",label,"  ",result)
	else:
		print("PASS ",label)
	return ok

func run() -> void:
	world = World.new()
	root.add_child(world)
	current_scene = world
	actor = Actor.new()
	world.player = actor
	world.add_child(actor)
	site = Site.new()
	world.construction = site
	world.add_child(site)
	site.completed.connect(func(msg): result = msg)
	world._create_invisible_collision_box("Field",BASE-Vector3.UP,Vector3(70,1,70))
	await physics_frame
	await physics_frame
	_harvest()
	if not errors:
		await _haul()
	if not errors:
		_clearing()
	if not errors:
		await _house()
	if not errors:
		await _gate()
	if not errors:
		await _tower()
	if not errors:
		await _stairs()
	if not errors:
		await _restore()
	if not errors:
		await _shoot()
	world.free()
	await process_frame
	print("CONSTRUCTION_ERRORS=",errors)
	quit(int(errors>0))

func order(req: Dictionary) -> bool:
	result = "(no receipt)"
	site.request(req)
	if site.work.jobs.has(1):
		site.work.jobs[1].due = 0
		site.work.tick()
	return result.is_empty()

func attach(base: Dictionary, op: String, side := 0, level := 0) -> bool:
	return check(order({"op":op,"base":base.id,"side":side,"level":level}),
		"%s / %s %d:%d"%[base.id,op,level,side])

func target(op: String, row: Dictionary, pin := "") -> bool:
	return order({"op":op,"target":row.id,"rev":row.rev,"pin":pin})

func hold(label: String, kind: String) -> void:
	actor._held_item_reference = Item.create(label,kind,1.2)
	actor.inventory.items.append(actor._held_item_reference)

## The restart and two-process tests start with the same rotated house.
static func furnished_cabin(ledger: Site, center: Vector3) -> Dictionary:
	var base := ledger.create("Foot",center,PI/6)
	base.merge({"owner":"resident","crew":[]})
	base.mask = 15
	ledger.put(base)
	for spec in [["Floor",0],["Frame",0],["Jamb",0],["Wall",1],["Window",2],["Wall",3],["Roof",0]]:
		var part := ledger.create(spec[0],base.pos,base.yaw)
		part.base = base.id
		part.side = spec[1]
		if part.kind=="Frame": part.mask = 255
		ledger.rules._socket(part,base)
		var plan := {"part":part,"resources":[]}
		var error := ledger.rules.plan_interior(plan)
		ledger.put(part)
		if error.is_empty() and plan.has("fittings"):
			ledger.rules.furnish(plan)
	return base

func _harvest() -> void:
	actor.position = Site.Supplies.YARDS["Ciudad"]
	var supplies := site.supplies
	check(supplies.next_box(actor.position).id=="Ciudad","Nearest available toolbox at the workshop")
	check(order({"op":"Tools"}) and not order({"op":"Tools"}),"Toolbox depot is finite")
	check(supplies.next_box(actor.position).id=="Aserradero","The guide skips the empty workshop")
	world.war_damage = Damage.new()
	world.war_damage.ruined.west_Mill = true
	check(supplies.next_box(actor.position).id=="La Veta","No directions to a ruined sawmill")
	var deadlines := supplies.banks.duplicate()
	for id in Site.Supplies.YARDS:
		supplies.banks[id] = deadlines.Ciudad
	check(supplies.next_box(BASE).is_empty() and not order({"op":"Tools"}),"All four depots empty, no duplicate box")
	supplies.banks.Aserradero = world._regrowth_now()+90
	check("30 min" in supplies.box_wait(),"No restock promise for a ruined sawmill")
	world.war_damage.free()
	world.war_damage = null
	actor.position = BASE
	check("2 min" in site.work.preview(actor,{"op":"Tools"}).error,
		"Show the first usable restock rather than the nearest empty depot")
	actor.position = Site.Supplies.YARDS.Ciudad
	world._regrowth_clock_offset = Site.Supplies.PERIOD+1
	check(supplies.next_box(actor.position).id=="Ciudad" and supplies.banks.Ciudad==deadlines.Ciudad,
		"Restock on the world clock without rewriting the deadline")
	world._regrowth_clock_offset = 0
	supplies.banks = deadlines
	var log_pos := actor.position + Vector3.FORWARD*1.75
	world._register_batched_tree(0,Transform3D(Basis.IDENTITY,log_pos),true)
	var tree := site.supplies.tree_near(actor)
	var fell := {"op":"Fell","target":tree}
	check(not tree.is_empty() and not order(fell),"Cannot fell without an axe")
	hold("Hacha","tool_axe")
	var first_axe = actor.get_held_item()
	site.request(fell)
	if not check(site.work.jobs.has(1),"Start a timed cut with the first axe"): return
	hold("Hacha","tool_axe")
	site.work.jobs[1].due = 0
	site.work.tick()
	if not check(not result.is_empty() and site.work.reserved.is_empty() and site.supplies.mature(tree) \
		and first_axe.durability==100. and actor.get_held_item().durability==100.,"Swapping axes interrupts the cut without using either"): return
	check(order(fell) and actor.get_held_item().durability==95.5 and world._tree_regrow.has(tree) and not order(fell),
		"One cut, two long logs, one tool charge and the normal regrowth clock")
	check(order({"op":"SawBeam"}) and order({"op":"SawBoards"}) and not order({"op":"SawShingles"}),
		"Saw where the tree fell, never use a log twice")
	var stock := {}
	for lot in site.supplies.sources(actor,actor.position,false):
		site.supplies.add(stock,lot.stock)
	check(stock.get("V")==1 and stock.get("T")==10,"One beam and ten planks in total")
	hold("Pico","tool_pickaxe")
	for i in 4:
		actor.position = Site.Supplies.bank(i)
		check(order({"op":"Quarry"}),"La Veta face %d"%(i+1))
	check(order({"op":"Quarry"}) and order({"op":"Quarry"}),"Three cuts at one face")
	check(not order({"op":"Quarry"}) and actor.get_held_item().durability==73.,"Exhausted face costs no pick wear")
	actor._held_item_reference = null
	var lot: Dictionary = site.rows.values().back()
	check(target("Tow",lot) and lot.carrier==1 and target("Tow",lot) and lot.carrier==0,"Hook and park a 61.8 kg skid")

func _haul() -> void:
	world.net = root.get_node("NetworkManager")
	world.net.is_dedicated_server = true
	var truck := Civil.new()
	var yard := BASE+Vector3(21,0,18)
	world._register_vehicle(truck,world.ground_vehicles,"vega_1",yard,0.)
	check(truck._visual==null,"Cargo checks do not require the Vega model")
	truck.set_physics_process(false)
	actor.position = yard+Vector3.BACK*4.8
	await physics_frame
	site.supplies.load_at(actor.position,{"X":1},0.)
	var timber: Dictionary = site.rows.values().back()
	check(target("Tow",timber) and not target("Load",timber),"Do not simultaneously tow and load the same log")
	actor.position.x += 5.
	site.supplies.tick(.2)
	check(not timber.carrier and actor.get_meta("construction_tow","").is_empty(),"A broken tow line releases the controls")
	actor.position.x -= 5.
	truck.hold_items.append(Item.create("Piedra","resource",.45,100))
	for i in 2:
		site.supplies.load_at(actor.position,{"X":1},0.)
		check(target("Load",site.rows.values().back()),"Load at the stopped Vega's tailgate")
	check(truck.hold_free_weight()==115. and not target("Load",timber),"Ordinary luggage and long stock share 400 kg")
	var saved := JSON.parse_string(JSON.stringify(site.save_state())) as Dictionary
	site.restore_state(saved)
	truck.position.x -= 8.
	var parcel: Dictionary = site.rows.values().back()
	check(truck.hold_free_weight()==115. and not target("Unload",parcel),"Reload preserves cargo, not a pickup at the old position")
	actor.position.x -= 8.
	check(target("Unload",parcel) and not target("Unload",parcel) and truck.hold_free_weight()==235. \
		and parcel.pos==actor.position and parcel.stock=={"X":1},"Unload exactly once beside the moved truck")
	# The remaining log takes a slot even if the other cargo is very light.
	while truck.hold_items.size()<truck.trunk_limits.x-1:
		truck.hold_items.append(Item.create("Palo","resource",.1))
	check(truck.hold_free_weight()>Book.CARRY_KG and not target("Load",parcel)
		and world._stash_capacity_for(truck)==truck.hold_items.size(),"Luggage and tied loads cannot spend the last slot twice")
	truck.hold_items.pop_back()
	check(target("Load",parcel) and world._stash_capacity_for(truck)==truck.hold_items.size()
		and target("Unload",parcel) and world._stash_capacity_for(truck)==truck.hold_items.size()+1,
		"Unloading makes the occupied slot available to luggage again")
	await _racks(truck)
	await physics_frame

func _racks(vega: Civil) -> void:
	vega.hold_items.clear()
	var van := Civil.new(true)
	world._register_vehicle(van,world.ground_vehicles,"senda_1",BASE+Vector3(-21,0,18),0.)
	van.set_physics_process(false)
	await physics_frame
	for truck: Civil in [vega,van]:
		var title := truck.boat_id
		var room := 2 if truck.camper else 3
		actor.position = truck.position+Vector3.BACK*4.8
		for i in room-truck.timber_slots.size():
			site.supplies.load_at(actor.position,{"T":2},0.)
			check(target("Load",site.rows.values().back()),title+" tie down another bundle")
		site.supplies.load_at(actor.position,{"T":1},0.)
		check(not target("Load",site.rows.values().back()) and truck.hold_free_weight()>7. \
			and truck.timber_slots.size()==room and not truck.can_cover(),title+" no double use of a roof slot despite spare kg")
		var save: Dictionary = JSON.parse_string(JSON.stringify(site.save_state()))
		site.restore_state(save)
		site.supplies.restore_cargo()
		await physics_frame
		var lots := site.supplies.cargo(title)
		if not check(lots.size()==room and truck.timber_slots.size()==room and truck._rack==null,
			title+" restart keeps each load once with no artwork"): return
		var a := truck.to_global(Vector3(-2.,3.70 if truck.camper else 3.18,2.))
		var b := a+Vector3.RIGHT*4.
		check(_trace(a,b).get("collider")==truck and Shots.new(truck).intersect(a,b).get("collider")==truck,
			title+" roof load blocks gunfire including the occupied hull path")
		var count := site.rows.size()
		var old := actor.position
		actor.position = BASE
		truck.position.z -= 10.
		truck.force_update_transform()
		truck._damage(1000.)
		site.supplies.spill(truck)
		check(truck.destroyed and truck.timber_slots.is_empty() and site.rows.size()==count and site.supplies.cargo(title).is_empty(),
			title+" crash releases original loads once")
		for lot in lots:
			check(not lot.has("rack") and not lot.has("cargo") and lot.pos.distance_to(truck.position)<5. \
				and lot.pos.distance_to(old)>8. and site.bodies[lot.id].get_child(0) is Area3D,
				title+" cargo lands beside the wreck, not at departure")

func _stock(p: Vector3, level := 0) -> void:
	var at := p + Vector3.UP*level*Book.RISE
	site.supplies.load_at(at,Book.STOCK,0)
	for i in 4:
		site.supplies.load_at(at,{"M":4,"P":4},0)
	for i in 20:
		site.supplies.load_at(at,{"V":2,"T":4},0)
	for i in 6:
		site.supplies.load_at(at,{"T":15},0)
	site.supplies.load_at(at,{"J":3},0)
	site.supplies.load_at(at,{"J":1,"R":2},0)
	site.commit()

func _foundation(p: Vector3, op := "Foot") -> Dictionary:
	actor.position = p+Vector3.BACK*2.95
	_stock(actor.position)
	var req := {"op":op,"point":p,"turn":0}
	if not check(order(req),op+" committed"):
		return {}
	return site.bases.values().back()

func _clearing() -> void:
	var point := BASE+Vector3(-21,0,-8)
	world._register_batched_tree(0,Transform3D(Basis.IDENTITY,point),true)
	actor.position = point+Vector3.BACK*2.9
	_stock(actor.position)
	var mark := {"op":"Foot","point":point}
	check(not order(mark),"A standing trunk blocks the plot")
	actor.position.z -= 1.
	hold("Hacha","tool_axe")
	var id := site.supplies.tree_near(actor)
	if not check(order({"op":"Fell","target":id}),"Fell the tree before laying foundations"): return
	actor._held_item_reference = null
	actor.position.z += 1.
	if not check(order(mark),"Build on the actual cut site"): return
	var base: Dictionary = site.bases.values().back()
	var due: float = world._tree_regrow[id].until
	Growth.tick(world,due+1.,true)
	check(world.is_action_depleted(id) and world._tree_regrow[id].until==due,"No regrown trunk inside a foundation and no new deadline")
	check(target("Dismantle",base) and Growth.tick(world,due+2.,true) and not world.is_action_depleted(id),
		"Removing the last footing releases the mature tree")

func _house() -> void:
	actor.position = BASE+Vector3.BACK*3
	var mark := {"op":"Foot","point":BASE}
	check(not order(mark) and site.bases.is_empty(),"Missing supplies cannot create a plot")
	_stock(actor.position)
	var before := JSON.stringify(site.save_state())
	actor.velocity = Vector3.RIGHT
	if not check(not order(mark) and site.work.reserved.is_empty(),"Cannot start footing work while walking"): return
	actor.velocity = Vector3.ZERO
	site.request(mark)
	if not check(site.work.jobs.has(1),"Stand still to start footing work"): return
	actor.is_prone = true
	site.work.tick()
	check(site.work.jobs.is_empty() and site.work.reserved.is_empty(),"Going prone interrupts work without moving")
	actor.is_prone = false
	if errors: return
	site.request(mark)
	check(site.work.jobs.has(1) and before==JSON.stringify(site.save_state()),"No spending at the start")
	site.cancel()
	check(before==JSON.stringify(site.save_state()) and site.work.reserved.is_empty(),"Cancel releases everything")
	site.request(mark)
	actor.position.x += .6
	site.work.tick()
	check(before==JSON.stringify(site.save_state()) and site.work.jobs.is_empty(),"Walking cancels work")
	actor.position.x -= .6
	actor.stats.health = 75.
	site.request(mark)
	actor.stats.health = 76.
	site.work.tick()
	if not check(site.work.jobs.has(1),"Passive healing does not interrupt construction"): return
	actor.stats.health = 75.5
	site.work.tick()
	check(before==JSON.stringify(site.save_state()) and site.work.jobs.is_empty() and site.work.reserved.is_empty(),
		"Damage after healing cancels work even above the starting health")
	actor.stats.health = 100.
	check(order(mark) and not order(mark) and site.bases.size()==1,"Duplicate confirmation cannot charge twice")
	if site.bases.is_empty(): return
	var base: Dictionary = site.bases.values()[0]
	var stock := {}
	for lot in site.supplies.sources(actor,BASE,false):
		site.supplies.add(stock,lot.stock)
	check(stock.get("M",0)==0 and stock.P==8 and stock.H==32,"Exactly four new footings")
	check(not order({"op":"Roof","base":base.id}),"A roof cannot float")
	if not attach(base,"Floor") or not attach(base,"Frame"): return
	if not attach(base,"Threshold") or not attach(base,"Jamb") or not attach(base,"Leaf"): return
	var leaf := site.rules.find(base.id,"Leaf")
	check(not target("Dial",leaf,"+123") and target("Dial",leaf,"0742"),"Only a four-digit code, including leading zeros")
	for attempt in 4:
		check(not target("Toggle",leaf,"1234") and not leaf.open,"No owner bypass")
		if attempt<3:
			site.access.attempts.values().front().time = 0
	check(site.access.attempts.values().front().time>=int(Time.get_unix_time_from_system())+29 \
		and not target("Toggle",leaf,"0742") and not leaf.open,"Four mistakes block even a correct code for 30 seconds")
	var public_row := Site.Records.visible(leaf,"guest",base)
	check(not public_row.has("salt") and not public_row.has("check") and not public_row.has("owner")
		and not JSON.stringify(site.save_state()).contains('"0742"'),"No clear PIN in save, no verifier on the wire")
	site.access.attempts.clear()
	var origin := BASE+Vector3(0,.28,3)
	var inside := BASE+Vector3.UP*.28
	check(site.obstacles.crosses(origin,inside) and world.is_bot_blocked_at(inside+Vector3.BACK*1.5,.36),
		"Closed doorway blocks both bot routes and movement")
	check(target("Toggle",leaf,"0742") and not site.obstacles.crosses(origin,inside),"Code opens a real passage")
	actor.position = inside+Vector3.BACK*1.5
	check(not target("Toggle",leaf) and leaf.open,"Cannot close on a survivor")
	actor.position = BASE+Vector3.BACK*3
	check(target("Toggle",leaf) and not target("Toggle",leaf) and not leaf.open,"Closing locks again")
	check(not target("Dismantle",leaf),"A locked leaf cannot be dismantled")
	actor.position = inside
	_stock(inside)
	if not attach(base,"Wall",1) or not attach(base,"Window",2) or not attach(base,"Shutter",2): return
	if not attach(base,"Wall",3) or not attach(base,"Crate",1): return
	var chest := site.rules.find(base.id,"Crate",0,1)
	world._set_backpack_entry_contents("work_"+chest.id,[Item.create("Piedra","resource",.45).to_dict()])
	check(not target("Dismantle",chest),"Do not lose stored items")
	var expected := _supplies_left()
	# A bag can land in the bed space while the last roof order is running.
	site.request({"op":"Roof","base":base.id})
	if not check(site.work.jobs.has(1),"Start the last order with a clear interior"): return
	world._dropped_items.append({"id":"bag_at_window","pos":inside+Vector3.FORWARD})
	site.work.jobs[1].due = 0
	site.work.tick()
	world._dropped_items.pop_back()
	if not check(not result.is_empty() and _supplies_left()==expected and site.work.reserved.is_empty()
			and not site.rules.has(base.id,"Roof") and _one("Bed").is_empty() and _one("Stove").is_empty(),
			"An obstruction stops the entire fitting order without spending the roof"): return
	for k in Book.RECIPES.Roof[3]:
		expected[k] -= Book.RECIPES.Roof[3][k]
	expected.wear += 1
	if not attach(base,"Roof"): return
	if not check(_supplies_left()==expected and site.rules.has(base.id,"Bed",0,2) and site.rules.has(base.id,"Stove",0,3),
			"Finishing the roof supplies the Aurora bed and galley for the price of the roof alone"): return
	var bed := _one("Bed")
	var stove := _one("Stove")
	check(target("Rest",bed) and actor._get_current_anim()==PlayerController.HOUSE_SLEEP and site.rules.bed_busy(bed)
		and not site.rules.removal_error(bed).is_empty(),"A sleeping resident holds the bed against use and removal")
	actor.stop_sleep()
	check(actor.position.distance_to(inside)<.1 and not site.rules.bed_busy(bed) and not site.obstacles.blocked(actor.position,.35),
		"Wake in a walkable aisle and release the bed")
	actor.position = base.pos+Vector3.FORWARD*1.72
	check(not target("Rest",bed),"Cannot get into bed through a window")
	actor.position = inside
	_test_stove(stove)
	check(site.obstacles.sheltered(inside) and not site.obstacles.sheltered(origin),"Only the roof footprint is sheltered")
	check(world._is_player_in_house(inside) and world._is_loot_sheltered(inside),"The closed house shelters its resident and supplies")
	var shutter := site.rules.find(base.id,"Shutter",0,2)
	check(target("Toggle",shutter) and not world._is_player_in_house(inside) and world._is_loot_sheltered(inside) \
		and target("Toggle",shutter),"An opening lets in the wind but the roof still keeps supplies dry")
	actor.inventory.items.append(Item.create(CLOTH,"material",.8,2))
	if not attach(base,"Veil") or not attach(base,"Screen",2): return
	check(not actor.inventory.has_item_name(CLOTH),"Cloth is charged once per attachment")
	check(target("Recover",site.rules.find(base.id,"Screen",0,2)) and actor.inventory.has_item_name(CLOTH),
		"Recover a single net")
	await physics_frame

func _supplies_left() -> Dictionary:
	var total := {"wear":0}
	for row in site.rows.values():
		if row.kind=="Load":
			site.supplies.add(total,row.stock)
			total.wear += int(row.get("wear",0))
	return total

func _test_stove(stove: Dictionary) -> void:
	var raw: Item = actor.inventory.store_item(Item.create("Pez crudo","food",.55,2,24.))
	var req := {"op":"Cook","target":stove.id,"rev":stove.rev,"slot":actor.inventory.items.find(raw)}
	var slots: int = actor.inventory.max_slots
	actor.inventory.max_slots = actor.inventory.get_stored_count()
	check(not order(req) and raw.quantity==2 and site.pans.is_empty(),"A full bag cannot split a catch")
	actor.inventory.max_slots = slots
	raw.spoilage = 100
	check(not order(req) and raw.quantity==2,"Refuse spoiled food without spending it")
	raw.spoilage = 0
	site.request(req)
	if not check(site.pans.has(stove.id) and site.galley_heat_at(actor.position)>0.
			and site.galley_heat_at(stove.pos+Vector3.LEFT)==0.,"The working stove warms the room, not the outside"): return
	actor.stats.health -= 1.
	site.work.tick()
	check(raw.quantity==2 and site.pans.is_empty() and site.galley_heat_at(actor.position)==0.,
		"Taking damage extinguishes the stove and preserves the food")
	actor.stats.health = 100.
	check(order(req) and raw.quantity==1 and actor.inventory.get_item_count("Pez cocinado")==1
		and actor.stats.hot_food_charges==2 and site.pans.is_empty(),"One finished portion, one raw fish and a warm meal")
	actor.inventory.consume_item_name("Pez crudo",1)
	actor.inventory.consume_item_name("Pez cocinado",1)

func _gate() -> void:
	var base := _foundation(YARD,"Stakes")
	if base.is_empty() or not attach(base,"Fence"): return
	var gate := site.rules.find(base.id,"Fence")
	if not check(target("Gate",gate) and target("Lock",gate),"Convert panel and fit a physical lock"): return
	if not attach(base,"Screen"): return
	actor.position = YARD + Vector3.BACK*2.35
	check(target("DropKey",gate) and target("DropKey",gate) and not target("Toggle",gate),"No master key when both copies are lost")
	var guest := Node3D.new()
	guest.position = actor.position
	world.add_child(guest)
	guest.set_meta("client_id","guest")
	var item: Dictionary = site.rows.values().back()
	check(not site.access.toggle(guest,gate,"").is_empty() and site.access.collect(guest,item).is_empty()
		and not site.access.collect(guest,item).is_empty(),"A real copy is required and cannot be picked up twice")
	check(site.access.toggle(guest,gate,"").is_empty() and site.rules.find(base.id,"Screen").open,
		"Second survivor opens both leaves with the transferred key")
	check(target("Toggle",gate) and not gate.open,"Anyone can close, nobody can reopen without a key")
	guest.set_meta("is_ai_bot",true)
	check(not site.access.toggle(guest,gate,"").is_empty() and not world.bot_try_open_door_at(guest.position,83),
		"Bot cannot use the regular door path to bypass this gate")
	guest.remove_meta("is_ai_bot")
	site.access.death("guest",guest.position)
	check(not site.access.toggle(guest,gate,"").is_empty(),"Keys fall on death")
	guest.free()
	var ground_key: Dictionary = site.rows.values().back()
	check(target("TakeKey",ground_key) and site.key_count(gate)==1 and target("Straps",gate),"Recovered key, reinforced gate")
	check(site.obstacles.concealed(YARD+Vector3(.3,1,4),YARD+Vector3(.3,1,-4)),"Gate net conceals a silhouette")
	var box: Dictionary = site.supplies.sources(actor,gate.pos,false).filter(func(lot): return lot.stock.has("K")).front().stock
	var before: Dictionary = box.duplicate()
	site.impact(gate.id,"cannon")
	site.request({"op":"Repair","target":gate.id,"rev":gate.rev})
	if not check(site.work.jobs.has(1),"Start repairing the damaged gate"): return
	site.impact(gate.id,PlayerController.M4_NAME)
	site.work.jobs[1].due = 0
	site.work.tick()
	check(box==before and gate.hp==832 and site.work.reserved.is_empty(),"A new hit cancels the stale repair without spending")
	check(target("Repair",gate) and gate.hp==1048 and box.C==before.C-4 and box.H==before.H-1,
		"Plated gate repairs use a fitting and four nails for 20 percent of full strength")
	check(target("Repair",gate) and gate.hp==1080 and not target("Repair",gate) and gate.mode=="Lock",
		"Repair caps at full strength and keeps the same lock")
	await physics_frame

func _tower() -> void:
	var base := _foundation(TOWER)
	if base.is_empty() or not attach(base,"Floor"): return
	var loads := []
	for level in 2:
		actor.position = base.pos + Vector3(.92,level*Book.RISE,.06)
		if not attach(base,"Frame",0,level): return
		for side in [1,2,3]:
			if not attach(base,"Brace",side,level): return
		if not attach(base,"Loft",0,level) or not attach(base,"Ladder",0,level) or not attach(base,"Hatch",0,level): return
		if level==0:
			# Stage the upper storeys on the ground before leaving it.
			for count in [9,6]:
				var batch := []
				for stock in [Book.STOCK,{"T":15}]:
					site.supplies.load_at(TOWER+Vector3(.68,0,2.52),stock,0)
					batch.append(site.rows.values().back())
				for i in count:
					site.supplies.load_at(TOWER+Vector3(.68,0,2.52),{"V":2,"T":4},0)
					batch.append(site.rows.values().back())
				loads.append(batch)
		var hatch := site.rules.find(base.id,"Hatch",level)
		var ladder := site.rules.find(base.id,"Ladder",level)
		check(not site.bodies[ladder.id].is_in_group("ladder_volume"),"Closed hatch prevents climbing")
		if not check(target("Toggle",hatch),"Open hatch from the lower deck"): return
		actor.position.x = base.pos.x
		for step in 60:
			actor._update_ladder_climb_physics(Vector2.UP,1./60.)
			if not actor.is_climbing_ladder:
				break
		check(is_equal_approx(actor.position.y,base.pos.y+(level+1)*Book.RISE+.08),"Climb through the real opening")
		if not check(target("Toggle",hatch),"Close hatch at the landing"): return
		actor.position = base.pos + Vector3(.18,(level+1)*Book.RISE,.96)
		for lot in loads[level]:
			if not order({"op":"Hoist","target":lot.id,"rev":lot.rev,"base":base.id}):
				check(false,"Lift from open edge on level %d"%level)
				return
		check(absf(loads[level][0].pos.y-actor.position.y)<.01,"Hoist to level %d without spawning new supplies"%(level+1))
	actor.position = base.pos+Vector3(0,5.4,0)
	if not attach(base,"Frame",0,2): return
	for i in 4:
		if not attach(base,"Parapet",i,2): return
	actor.inventory.items.append(Item.create(CLOTH,"material",.8,2))
	if not attach(base,"Screen",0,2) or not attach(base,"Fly",0,2): return
	check(world._is_loot_sheltered(actor.position) and not world._is_player_in_house(actor.position),
		"An observation fly sheds rain but does not create a sealed room")
	var eyes := actor.position+Vector3.UP*1.55
	var outside := eyes+Vector3.BACK*8
	check(site.obstacles.concealed(eyes,outside) and _trace(eyes,outside).is_empty(),"Observation net conceals but cannot stop a shot")
	var guard := SurvivorBotManager.new()
	guard.world = world
	check(not guard._bot_visible_segment(outside-Vector3.UP*1.3,eyes),"The net masks the lookout from bot sight")
	guard.free()
	check(not order({"op":"Loft","level":2,"base":base.id}),"No third storey")
	for level in [1,0]:
		var lid := site.rules.find(base.id,"Hatch",level)
		actor.position = base.pos + Vector3(-.98,(level+1)*Book.RISE,0)
		if not check(target("Toggle",lid),"Open hatch from above"): return
		for step in 60:
			actor._update_ladder_climb_physics(Vector2.DOWN,1./60.)
			if not actor.is_climbing_ladder:
				break
		check(is_equal_approx(actor.position.y,base.pos.y+level*Book.RISE+.06),"Descend the matching ladder")
		check(target("Toggle",lid),"Close hatch from below")
	await physics_frame

func _stairs() -> void:
	var base := _foundation(STEPS)
	if base.is_empty() or not attach(base,"Floor") or not attach(base,"Frame"): return
	actor.position = base.pos
	_stock(actor.position)
	for side in [1,2,3]:
		if not attach(base,"Brace",side): return
	if not attach(base,"Deck") or not attach(base,"Flights"): return
	await physics_frame
	for offset: Vector3 in [Vector3(-.68,.73,3.65),Vector3(0,1.35,5.16),Vector3(.68,2.08,3.65),Vector3(.68,2.70,2.04)]:
		var point: Vector3 = base.pos+offset
		var hit := _trace(point+Vector3.UP*.25,point-Vector3.UP*.25)
		check(not hit.is_empty() and hit.collider.is_in_group("stair_surface") and absf(hit.position.y-point.y)<.09,
			"Return stair support at %.2f m"%offset.y)
	var guard: Vector3 = base.pos+Vector3(-.68,3.24,2.64)
	check(not _trace(guard+Vector3.FORWARD*.3,guard+Vector3.BACK*.3).is_empty(),"Guard at the last landing")
	actor.position = base.pos+Vector3.UP*Book.RISE
	_stock(actor.position)
	if not attach(base,"Frame",0,1): return
	for side in [1,2,3]:
		if not attach(base,"Brace",side,1): return
	if not attach(base,"Deck",0,1) or not attach(base,"Flights",0,1): return
	actor.position = base.pos+Vector3.LEFT*5
	var walker := Actor.new()
	world.add_child(walker)
	walker._create_body()
	walker.position = base.pos+Vector3(-2.9,-.25,2.15)
	await physics_frame
	# Rays alone miss both a drop before the first tread and a rail left
	# across the upper flight. Walk continuously without a jump or warp.
	for point: Vector3 in stair_route(base.pos,walker.position):
		if not check(_walk_stairs(walker,point),"Walk stairs to %s, reached %s"%[point-base.pos,walker.position-base.pos]):
			break
	walker.free()
	actor.position = base.pos+Vector3.UP*Book.RISE
	check(target("Dismantle",site.rules.find(base.id,"Flights",1)),"Remove the upper flight from the deck")
	await physics_frame
	check(not _trace(guard+Vector3.FORWARD*.3,guard+Vector3.BACK*.3).is_empty(),"Restore the guard on dismantling")

static func stair_route(origin: Vector3, entry: Vector3) -> Array:
	var route := [entry]
	for level in 2:
		var start := origin+Vector3.UP*level*Book.RISE
		for p: Vector3 in [Vector3(-.68,0,2.15),Vector3(-.68,1.35,5.16),Vector3(.68,1.35,5.16),
				Vector3(.68,2.7,2.15),Vector3(.68,2.7,.82)]:
			route.append(start+p)
	var back := route.slice(0,route.size()-1)
	back.reverse()
	return route.slice(1)+back

func _walk_stairs(walker: Actor, to: Vector3) -> bool:
	for i in 210:
		var from := walker.position
		var direction := to-from
		direction.y = 0.
		if direction.length()<.055:
			return from.distance_to(to)<.16 and walker.is_on_floor()
		walker.velocity = direction.normalized()*3.+Vector3.DOWN*(1. if walker.is_on_floor() else -walker.velocity.y+.18)
		walker.move_and_slide()
		if site.obstacles.crosses(from,walker.position):
			return false
	return false

func _trace(a: Vector3,b: Vector3) -> Dictionary:
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,5))

func _restore() -> void:
	var data: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world)))
	var count := site.rows.size()
	for part in data.construction.pieces:
		if Site.Records.decode(part).is_empty():
			check(false,"Rejected JSON row %s: %s"%[part.id,part.kind])
	SaveGameHooks.restore_saved_structures(world,data)
	await physics_frame
	var gate := _one("Gate")
	check(gate.get("steel",false) and site.key_count(gate)==1 and site.rows.size()==count and _one("Crate").get("contents",[]).size()==1
		and site._preserved.is_empty() and site.supplies.banks.size()==5,"JSON restores keyrings, supplies, chest and loose key exactly once")
	if errors: return
	var incomplete: Dictionary = data.construction.duplicate(true)
	incomplete.pieces = incomplete.pieces.filter(func(part): return part.kind!="Key")
	check(not site._restore(incomplete) and site.rows.size()==count and is_same(gate,_one("Gate")),
		"Reject a missing loose key before replacing any part of the live settlement")
	actor.position = YARD + Vector3.BACK*2.35
	check(target("Toggle",gate) and target("Toggle",gate),"The restored copy works")
	var leaf := _one("Leaf")
	actor.position = BASE + Vector3.BACK*2.8
	var from := BASE+Vector3(0,1.4,3.8)
	var to := BASE+Vector3(0,1.4,0)
	check(not target("Toggle",leaf) and target("Toggle",leaf,"0742") and _trace(from,to).is_empty(),
		"Restored PIN opens a clear passage without owner access")
	await physics_frame
	check(target("Toggle",leaf) and _trace(from,to).get("collider")==site.bodies[leaf.id].get_child(0),
		"A closing door stops a shot on the very same tick")
	var cabin: Dictionary = site.bases[leaf.base]
	var bed := _one("Bed")
	var stove := _one("Stove")
	if not check(not bed.is_empty() and not stove.is_empty() and site.rules.find(cabin.id,"Floor").get("furnished",false)
			and site.pans.is_empty(),"The fitted cabin survives JSON without an active burner"): return
	# Legacy saves have neither the furniture nor the one-time fitting marker.
	var legacy := site.save_state() as Dictionary
	legacy.pieces = legacy.pieces.filter(func(part): return part.kind not in Book.FITTED)
	for part in legacy.pieces:
		part.erase("furnished")
	site.restore_state(legacy)
	actor.position = cabin.pos
	if not check(_one("Bed").is_empty() and _one("Stove").is_empty(),"Loading an old house never builds over its contents"): return
	var stock := _supplies_left()
	if not attach(cabin,"Bed",2) or not attach(cabin,"Stove",3): return
	stock.wear += 2
	check(_supplies_left()==stock and not order({"op":"Stove","base":cabin.id,"side":3})
		and not order({"op":"Bed","base":cabin.id,"side":2}) and _one("Crate").contents.size()==1,
		"Retrofitting uses tools, not supplies, and preserves the chest")
	actor.position = BASE+Vector3.BACK*2.8

func _one(kind: String) -> Dictionary:
	for row in site.rows.values():
		if row.kind==kind: return row
	return {}

func _approach(breached: bool) -> void:
	var guard := SurvivorBotManager.new()
	world.add_child(guard)
	guard.world = world
	var bot := Node3D.new()
	world.add_child(bot)
	bot.add_to_group("ai_survivor_bot")
	var outside := BASE+Vector3.BACK*3.8
	var inside := BASE+Vector3.UP*.28
	var sight := guard._has_clear_shot(outside,inside)
	var wall := guard._wall_between(outside,inside)
	check(sight==breached and wall!=breached,
		"Bot sight and wall checks follow the opening: breached=%s sight=%s wall=%s"%[breached,sight,wall])
	for navigator in [world._new_nav_pathfinding(),NavPathfinding.new()]:
		world.bot_nav = navigator
		navigator.build(world.wildlife_blockers,[])
		bot.position = outside
		var state := {"bot_id":901,"proxy":bot,"path":[],"path_timer":0.,"path_idx":0,"rot":0.,
			"stuck_timer":0.,"_stuck_count":0,"avoid_t":0.,"avoid_sign":1.}
		var entered := false
		for step in 80:
			guard._move_bot_towards(state,inside,3.8,.05,"walk")
			if bot.position.distance_to(inside)<.65:
				entered = true
				break
		check(entered==breached and not _one("Leaf").open,
			"Bot enters only through a breach: %s breached=%s at %s"%[navigator.get_class(),breached,bot.position])
	world.bot_nav = null
	guard.free()
	bot.free()

func _shoot() -> void:
	var leaf := _one("Leaf")
	var gate := _one("Gate")
	actor.position = BASE+Vector3(0,0,15)
	_approach(false)
	var start := BASE+Vector3(0,1.5,4)
	var back := BASE+Vector3(0,1.5,0)
	var damage := []
	var contacts := []
	var record := func(body,_point,_distance,_normal):
		contacts.append(body.get_meta("work_id",str(body)))
	await physics_frame
	for weapon in [PlayerController.M4_NAME,PlayerController.RIFLE_NAME,PlayerController.Shotgun.NAME]:
		var hp: int = leaf.hp
		PlayerController.launch_firearm_projectiles(world,start,Vector3.FORWARD,Vector3.ZERO,[],weapon,record)
		await physics_frame
		await physics_frame
		damage.append(hp-leaf.hp)
	check(damage==[12,30,48] and contacts.count(leaf.id)==10,
		"One M4 round, rifle bullet and eight pellets: %s, contacts: %s"%[damage,contacts])
	site.impact(gate.id,PlayerController.M4_NAME)
	check(gate.hp==1072,"Steel independently changes damage and gate strength")
	var gun := Truck.new()
	world._register_vehicle(gun,world.ground_vehicles,"humvee_1",actor.position,0.)
	gun.set_physics_process(false)
	await physics_frame
	gun._shoot(1,gun._bearing(gun.to_local(Book.anchor(leaf))))
	for i in 5: await physics_frame
	check(leaf.hp==30 and leaf.mode=="Dial" and not _trace(start,back).is_empty(),
		"One Humvee cannon round damages the locked door without opening it")
	PlayerController.launch_firearm_projectiles(world,start,Vector3.FORWARD,Vector3.ZERO,[],PlayerController.RIFLE_NAME,func(_a,_b,_c,_d): pass)
	await physics_frame
	await physics_frame
	check(leaf.hp==0 and leaf.mode.is_empty() and _trace(start,back).is_empty()
		and not site.obstacles.crosses(BASE+Vector3.BACK*3,BASE),"Broken door leaves no invisible lock, wall or nav obstacle")
	_approach(true)
	contacts.clear()
	PlayerController.launch_firearm_projectiles(world,start,Vector3.FORWARD,Vector3.ZERO,[],PlayerController.M4_NAME,record)
	await physics_frame
	await physics_frame
	check(contacts==[_one("Shutter").id],"The next bullet reaches the rear shutter: "+str(contacts))
	for i in 5:
		site.impact(gate.id,"cannon")
	check(gate.hp==0 and site.key_count(gate)==0 and _one("Key").is_empty(),"Destroyed gate retires even a loose copy")
	var rail := _one("Parapet")
	var screen := site.rules.find(rail.base,"Screen",rail.level,rail.side)
	for i in 2:
		site.impact(rail.id,"cannon")
	check(not screen.is_empty() and not site.rows.has(screen.id) and not site.obstacles.cloth.has(screen.id),
		"No hanging cloth or concealment behind a destroyed parapet")
	var loose := world._dropped_items.filter(func(d): return d.name==CLOTH and d.qty==1)
	check(loose.size()==2 and loose[0].id!=loose[1].id and loose.all(func(d): return world.world_actions_by_id.has(d.id)),
		"The gate and parapet each drop one usable piece of netting")
	var state: Dictionary = JSON.parse_string(JSON.stringify(site.save_state()))
	site.restore_state(state)
	await physics_frame
	check(_one("Leaf").hp==0 and _trace(start,back).is_empty() and _one("Gate").hp==0,"Breach survives a second reload")
	actor.position = BASE+Vector3.BACK*2.8
	var frame := _one("Jamb")
	check(target("Dismantle",frame) and not site.rows.has(frame.id) and not target("Dismantle",frame),
		"Salvage once, remove the part from the save")
