extends RefCounted
## One pan, one portion. Boats, campers and houses use the same ingredients,
## capacity, freshness rules and fitted fish.
const Lang = preload("res://scripts/GameLang.gd")
const SECONDS := 10.0
const REACH := 1.5
const HOT_CHARGES := 2

static func recipe(ingredient: Item) -> Item:
	if ingredient == null or ingredient.item_type != "food" or ingredient.quantity < 1 or ingredient.spoil_state() == 2:
		return null
	var row: Array
	match ingredient.item_name:
		"Pez crudo", "Pez ensartado":
			row = GameConst.COOKED_FISH
		"Carne ensartada", "Carne cruda":
			row = GameConst.COOKED_MEAT.get(str(ingredient.get_meta("species", "")), GameConst.COOKED_MEAT[""])
		_:
			if not ingredient.item_name.begins_with("Carne cruda de "):
				return null
			row = GameConst.COOKED_MEAT.get(ingredient.item_name.trim_prefix("Carne cruda de "), [])
			if row.is_empty():
				return null
	return Item.create(str(row[0]), "food", float(row[2]), 1, float(row[1]))

static func choose(actor: Node) -> Item:
	var held: Item = actor.get_held_item()
	if recipe(held) != null:
		return held
	var choice: Item
	for food: Item in actor.inventory.items:
		if recipe(food) == null:
			continue
		if food.item_name == "Pez crudo":
			return food
		if choice == null:
			choice = food
	return choice

static func ingredient(proxy: Node3D, slot: int) -> Item:
	if not is_instance_valid(proxy) or proxy.get_meta("reconnecting", false):
		return null
	var bag: Array = proxy.get_meta("saved_inventory", [])
	if slot < 0 or slot >= bag.size() or not bag[slot] is Dictionary or bag[slot].get("type") != "food" \
			or bag[slot].has("flight_id") or bag[slot].has("drop_receipt"):
		return null
	return Item.from_dict(bag[slot])

static func same_food(a: Item, b: Item) -> bool:
	return a != null and b != null and a.item_name == b.item_name and a.get_meta("species", "") == b.get_meta("species", "")

## Passing the reserved ingredient commits the exchange on the server.
## A stack may still need a second pocket for the cooked unit.
static func proxy_portion(proxy: Node3D, slot: int, reserved: Item = null) -> Item:
	var raw := ingredient(proxy,slot)
	var meal := recipe(raw)
	if meal == null or (reserved != null and not same_food(raw,reserved)):
		return null
	var bag := PlayerController.proxy_inventory(proxy)
	var accepted := slot < bag.items.size() and same_food(bag.items[slot],raw)
	if accepted:
		accepted = bag.receive_food(meal,bag.items[slot]) if reserved != null else bag.can_receive_food(meal,bag.items[slot])
	if accepted and reserved != null:
		proxy.set_meta("saved_inventory",bag.to_array())
		# The owner may disconnect after the commit but before the receipt.
		var extra: Dictionary = proxy.get_meta("saved_extra",{}).duplicate(true)
		var stats: Dictionary = extra.get_or_add("stats_extra",{})
		stats.hot_food_charges = maxi(int(stats.get("hot_food_charges",0)),HOT_CHARGES)
		stats.hot_food_temp_bonus = SurvivalStats.HOT_FOOD_BONUS
		proxy.set_meta("saved_extra",extra)
		var held: int = proxy.get_meta("saved_held_idx",-1)
		if raw.quantity == 1 and held >= slot:
			proxy.set_meta("saved_held_idx",-1 if held == slot else held-1)
			if held == slot:
				proxy.set_meta("saved_held_item","")
	bag.free()
	return raw if accepted else null

static func serve(actor: Node3D, food: Item, product: Item) -> bool:
	var expected := recipe(food)
	if product == null or expected == null or product.item_name != expected.item_name \
			or not actor.inventory.receive_food(expected, food):
		return false
	actor.stats.add_hot_food(HOT_CHARGES)
	actor.notice.emit(Lang.t("Listo: %s. Tab para comer." % expected.item_name, "Meal ready. Open inventory to eat."))
	return true

static func fish_model(visual: Node3D) -> Node3D:
	var fish: Node3D = load("res://assets/models/props/fish.glb").instantiate()
	fish.scale *= GameConst.CATCH_LENGTH / GameConst.FISH_PROP_LENGTH
	fish.hide()
	visual.add_child(fish)
	for part: MeshInstance3D in fish.find_children("*", "MeshInstance3D", true, false):
		part.layers = 1 << 17
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.visibility_range_end = 55.0
	return fish

static func pan_distance(point: Vector3, pan: Vector3) -> float:
	return Vector2(point.x - pan.x, point.z - pan.z).length()

static func warmth(point: Vector3, pan: Vector3) -> float:
	return clampf(1.0 - pan_distance(point, pan) / 3.2, 0.0, 1.0)
