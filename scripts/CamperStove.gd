extends Node
## The rear seat reaches one pan. No food leaves the bag until the host's
## cooking time has elapsed and the selected stack still fits the exchange.
const Galley = preload("res://scripts/Galley.gd")
const Lang = preload("res://scripts/GameLang.gd")
const PAN := Vector3(.80734,2.15552,1.73616)
const HOT := 1 << 22
const FISH := 1 << 23

var _van: Node3D
var _heat: MeshInstance3D
var _fish: Node3D
var _meat: MeshInstance3D
var flags := 0
var _cook := 0
var _seconds := 0.0
var _slot := -1
var _food: Item

func _ready() -> void:
	_van = get_parent()
	set_physics_process(false)

func setup(visual: Node3D) -> void:
	_heat = visual.get_node("GalleyHeat")
	_heat.hide()
	_meat = visual.get_node("GalleyMeat")
	_meat.hide()
	_fish = Galley.fish_model(visual)
	_fish.position = PAN + Vector3.UP * .089
	_fish.rotation = Vector3(0, .35, PI * .5)

func display(state: int) -> void:
	state &= HOT | FISH
	if flags == state:
		return
	flags = state
	if not flags:
		_food = null
		_slot = -1
	if not _heat:
		return
	_heat.visible = (state & HOT) != 0
	_fish.visible = _heat.visible and (state & FISH) != 0
	_meat.visible = _heat.visible and not _fish.visible
	var actor = _van.world.get("player")
	if not is_instance_valid(actor) or not _van.in_camper(_van.local_peer()) or actor.rowing_boat != _van:
		return
	if _heat.visible and actor._flight_view != null:
		actor._flight_view.select(actor.camera,4)
		actor._boat_prompt_timer = 0.0
	var hud = _van.world.get("hud")
	if is_instance_valid(hud) and hud.has_method("show_countdown"):
		if _heat.visible:
			hud.show_countdown(Lang.t("Cocinando","Cooking"),Galley.SECONDS)
		else:
			hud.hide_countdown()

func _at_pan(id: int) -> bool:
	return _van.in_camper(id) and _van.camper and _van.landed and not _van.destroyed and not _van.camo \
		and not _van.is_sleeping_aboard(id) and Galley.pan_distance(_van.to_local(_van.rider_position(id)),PAN) < Galley.REACH

func warmth(point: Vector3) -> float:
	if not flags or absf(point.x)>1.45 or point.y<.9 or point.y>3.22 or point.z<0 or point.z>3.5:
		return 0.0
	return Galley.warmth(point,PAN)

func use(id: int) -> bool:
	if id != _van.local_peer() or not _van.in_camper(id) or flags:
		return false
	var actor = _van._actor(id)
	if not is_instance_valid(actor) or actor.rowing_boat!=_van or actor.is_dead or actor.is_sleeping or actor._consumption_pending:
		return false
	if not _at_pan(id):
		actor.notice.emit(Lang.t("Detente para cocinar.","Park to cook."))
		return false
	var food := Galley.choose(actor)
	var meal := Galley.recipe(food)
	if not meal:
		actor.notice.emit(Lang.t("Necesitas pescado o carne sin cocinar y sin pudrir.","You need unspoiled raw fish or meat."))
		return false
	if not actor.inventory.can_receive_food(meal,food):
		actor.notice.emit(Lang.t("Haz sitio en el inventario.","Make room in your inventory."))
		return false
	var slot: int = actor.inventory.items.find(food)
	if _van._authority:
		return _start(id,slot,food)
	_food = food
	_slot = slot
	_van.world._sync_local_player_inventory()
	_light.rpc_id(1,slot)
	return true

func _sender_allowed(id: int) -> bool:
	return _van._authority and _van._subscribers.has(id) and _van.world.net._accepts_client_request(id)

@rpc("any_peer","reliable")
func _light(slot: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _sender_allowed(id) and not _cook and _at_pan(id):
		_start(id,slot,_proxy_portion(id,slot,false))

func _start(id: int, slot: int, food: Item) -> bool:
	var meal := Galley.recipe(food)
	if not meal or _cook or not _van._alive(id) or not _at_pan(id):
		return false
	_food = food
	_slot = slot
	_cook = id
	_seconds = Galley.SECONDS
	set_physics_process(true)
	display(HOT | (FISH if meal.item_name == GameConst.COOKED_FISH[0] else 0))
	_van._broadcast(true)
	return true

func cancel() -> void:
	if not _cook:
		return
	set_physics_process(false)
	_cook = 0
	display(0)
	_van._broadcast(true)

func _physics_process(delta: float) -> void:
	if not _van._alive(_cook) or not _at_pan(_cook) or _seconds < -5.0:
		cancel()
		return
	var before := _seconds
	_seconds -= delta
	if before > 0.0 and _seconds <= 0.0:
		if _cook == _van.local_peer():
			if _serve(_food,_slot):
				_van.world._save_world_change_silent()
			cancel()
		else:
			_portion_ready.rpc_id(_cook,_slot)

func _serve(food: Item, slot: int) -> bool:
	var actor = _van.world.player
	if not is_instance_valid(actor) or actor.is_dead:
		return false
	if actor.inventory.items.find(food)==slot and Galley.serve(actor,food,Galley.recipe(food)):
		return true
	actor.notice.emit(Lang.t("Cocción cancelada. Revisa el inventario.","Cooking cancelled. Check the inventory."))
	return false

## Use the same short reliable inventory barrier as a trunk withdrawal, not
## a ten-second lock. Older snapshots arrive before the claim, never after it.
@rpc("authority","reliable")
func _portion_ready(slot: int) -> void:
	var world = _van.world
	var food := _food
	_food = null
	var ticket := 0
	if _at_pan(_van.local_peer()) and is_instance_valid(world.player) and not world.player.is_dead \
			and food != null and slot==_slot and world.player.inventory.items.find(food)==slot \
			and world.player.inventory.can_receive_food(Galley.recipe(food),food):
		ticket = world._begin_inventory_change()
	_claim.rpc_id(1,ticket)
	if ticket and await world._finish_inventory_change(ticket):
		if _serve(food,slot):
			world._sync_local_player_inventory()
	elif is_instance_valid(world.player) and not world.player.is_dead:
		world.player.notice.emit(Lang.t("Cocción cancelada. Revisa el inventario.","Cooking cancelled. Check the inventory."))

@rpc("any_peer","reliable")
func _claim(ticket: int) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not _sender_allowed(id):
		return
	var accepted := false
	if id == _cook and _seconds <= 0.0:
		accepted = ticket > 0 and _van._alive(id) and _at_pan(id) and _proxy_portion(id,_slot,true)!=null
		cancel()
		if accepted:
			_van.world._save_world_change_silent()
	if ticket > 0:
		_van.world.net.pickup_claim_result.rpc_id(id,_van.boat_id,accepted,ticket)

## Rebuild the owner's real carrying limits both before lighting and at
## collection. A stack may still need a second pocket for the cooked unit.
func _proxy_portion(id: int, slot: int, commit: bool) -> Item:
	var proxy: Node3D = _van._rider_proxy(id)
	var raw := Galley.ingredient(proxy,slot)
	var meal := Galley.recipe(raw)
	if meal == null or (commit and not Galley.same_food(raw,_food)):
		return null
	var bag := PlayerController.proxy_inventory(proxy)
	var accepted := slot < bag.items.size() and Galley.same_food(bag.items[slot],raw)
	if accepted:
		accepted = bag.receive_food(meal,bag.items[slot]) if commit else bag.can_receive_food(meal,bag.items[slot])
	if accepted and commit:
		proxy.set_meta("saved_inventory",bag.to_array())
		# The owner may disconnect after the commit but before the receipt.
		var extra: Dictionary = proxy.get_meta("saved_extra",{}).duplicate(true)
		var stats: Dictionary = extra.get_or_add("stats_extra",{})
		stats.hot_food_charges = maxi(int(stats.get("hot_food_charges",0)),Galley.HOT_CHARGES)
		stats.hot_food_temp_bonus = SurvivalStats.HOT_FOOD_BONUS
		proxy.set_meta("saved_extra",extra)
		var held: int = proxy.get_meta("saved_held_idx",-1)
		if raw.quantity == 1 and held >= slot:
			proxy.set_meta("saved_held_idx",-1 if held == slot else held-1)
			if held == slot:
				proxy.set_meta("saved_held_item","")
	bag.free()
	return raw if accepted else null
