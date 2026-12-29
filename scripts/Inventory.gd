extends Node
class_name Inventory

const ItemScript = preload("res://scripts/Item.gd")

signal changed
# Durability-only update: refresh UI without rebuilding held equipment.
signal condition_changed
signal item_used(message: String)

@export var max_slots := 10
@export var max_weight := 18.0
var items: Array = []
var in_flight: Array[Dictionary] = []

static func is_equipment_item(item) -> bool:
	if item == null:
		return false
	if str(item.item_type) == "backpack":
		return true
	return not str(item.get_meta("equipped_slot", "")).is_empty()

func get_stored_count() -> int:
	var count := 0
	for item in items:
		if not is_equipment_item(item):
			count += 1
	return count

func add_item(item) -> bool:
	return store_item(item) != null

## Return the actual stored copy (or the stack that absorbed the pickup).
## Name, index and items.back() can all refer to a different physical item.
func store_item(item) -> Item:
	if item == null or item.quantity <= 0:
		return null
	if str(item.get_meta("equipped_slot", "")).is_empty():
		var parent := get_parent()
		if parent != null and "_equipped_slots" in parent and parent._equipped_slots is Dictionary:
			for slot_key in parent._equipped_slots.keys():
				if str(parent._equipped_slots[slot_key]) == str(item.item_name):
					var already_bound := false
					for ex in items:
						if ex != null and str(ex.get_meta("equipped_slot", "")) == str(slot_key):
							already_bound = true
							break
					if not already_bound:
						item.set_meta("equipped_slot", str(slot_key))
					break
	var is_equip := is_equipment_item(item)
	if not is_equip and get_total_weight() + item.weight * item.quantity > max_weight:
		item_used.emit("Demasiado peso.")
		return null
	for existing in items:
		if existing.can_stack_with(item):
			var total: int = existing.quantity + item.quantity
			existing.durability = (existing.durability * existing.quantity + item.durability * item.quantity) / total
			existing.quantity = total
			# Use the higher spoilage when stacking perishable items
			if existing.is_perishable() and item.spoilage > existing.spoilage:
				existing.spoilage = item.spoilage
			changed.emit()
			return existing
	if not is_equip and get_stored_count() >= max_slots:
		item_used.emit("No queda espacio.")
		return null
	var stored: Item = item.duplicate_stack()
	items.append(stored)
	changed.emit()
	return stored

func merge_stacks() -> void:
	var i := 0
	while i < items.size():
		var j := i + 1
		while j < items.size():
			if items[i].can_stack_with(items[j]):
				var total: int = items[i].quantity + items[j].quantity
				items[i].durability = (items[i].durability * items[i].quantity + items[j].durability * items[j].quantity) / total
				items[i].quantity = total
				# Use the higher spoilage when merging perishable stacks
				if items[i].is_perishable() and items[j].spoilage > items[i].spoilage:
					items[i].spoilage = items[j].spoilage
				items.remove_at(j)
			else:
				j += 1
		i += 1
	changed.emit()

func remove_index(index: int, amount := 1):
	if index < 0 or index >= items.size() or amount <= 0:
		return null
	var item = items[index]
	var removed = item.duplicate_stack()
	removed.quantity = mini(amount, item.quantity)
	item.quantity -= removed.quantity
	if item.quantity <= 0:
		items.remove_at(index)
	changed.emit()
	return removed

## Test the final load, not the intermediate state with both a meal and its
## ingredient. A single fish frees a slot; one fish from a stack does not.
func can_receive_food(meal: Item, ingredient: Item = null) -> bool:
	if meal == null or meal.item_type != "food" or meal.quantity != 1:
		return false
	if ingredient != null and (not items.has(ingredient) or ingredient.item_type != "food" or ingredient.quantity < 1):
		return false
	return can_receive_stack(meal, ingredient)

## Check the entire pickup before asking the server to remove it from the ground.
func can_receive_stack(stack: Item, ingredient: Item = null) -> bool:
	var slots := get_stored_count()
	var weight := get_total_weight() + stack.weight * stack.quantity
	if ingredient != null:
		weight -= ingredient.weight
		if ingredient.quantity == 1:
			slots -= 1
	if weight > max_weight:
		return false
	if slots < max_slots:
		return true
	for other in items:
		if other != ingredient and other.can_stack_with(stack):
			return true
	return false

func receive_food(meal: Item, ingredient: Item = null) -> bool:
	if not can_receive_food(meal, ingredient):
		return false
	if ingredient == null:
		return add_item(meal)
	# Only add_item publishes the change. An observer must never save half
	# of a transaction, or resolve a second, identically named stack.
	var slot := items.find(ingredient)
	ingredient.quantity -= 1
	if ingredient.quantity == 0:
		items.remove_at(slot)
	if add_item(meal):
		return true
	if ingredient.quantity == 0:
		items.insert(slot, ingredient)
	ingredient.quantity += 1
	return false

func refill_water_bottle(item):
	# Validate the whole replacement before changing quantities or emitting signals.
	if item == null or not items.has(item) or item.quantity <= 0 or item.item_name not in ["Botella de plastico", "Botella de agua", "Botella de agua llena"]:
		return null
	var new_weight := 0.4
	if get_total_weight() + new_weight - item.weight > max_weight:
		item_used.emit("No puedes llevar el peso de la botella llena.")
		return null
	if item.quantity > 1 and get_stored_count() >= max_slots:
		item_used.emit("Necesitas un espacio libre para separar la botella que llenas.")
		return null
	var filled = item
	if item.quantity > 1:
		filled = item.duplicate_stack()
		filled.quantity = 1
		item.quantity -= 1
		items.append(filled)
	filled.item_name = "Botella de agua llena"
	filled.item_type = "water"
	filled.weight = new_weight
	filled.use_value = 100.0
	filled.max_durability = 100.0
	filled.durability = 100.0
	changed.emit()
	return filled

func _fmt_restore(old_h: float, new_h: float, old_t: float, new_t: float, old_hp: float, new_hp: float) -> String:
	var parts: Array = []
	var hd := new_h - old_h
	var td := new_t - old_t
	var hdmg := new_hp - old_hp
	if hd > 0.1:
		parts.append("Hambre +%.0f" % hd)
	if td > 0.1:
		parts.append("Sed +%.0f" % td)
	if hdmg > 0.1:
		parts.append("Salud +%.0f" % hdmg)
	if parts.is_empty():
		return ""
	return " (" + ", ".join(parts) + ")"

func use_index(index: int, stats) -> bool:
	if index < 0 or index >= items.size():
		return false
	var item = items[index]
	var portioned := ItemScript.is_portioned(item.item_name)
	if portioned and item.is_broken():
		item_used.emit("El recipiente esta vacio.")
		return false
	# Only the unit being used loses contents; the rest of the stack stays full.
	if portioned and item.quantity > 1:
		if get_stored_count() >= max_slots:
			item_used.emit("Necesitas un espacio libre para separar una unidad.")
			return false
		var unit = item.duplicate_stack()
		unit.quantity = 1
		item.quantity -= 1
		items.append(unit)
		index = items.size() - 1
		item = unit
	match item.item_type:
		"food":
			if item.item_name.begins_with("Lata de ") and not item.item_name.ends_with(" abierta"):
				item_used.emit("Necesitas abrir la lata con un cuchillo o hacha antes de comer.")
				return false
			# Spoiled food sickness check
			if item.is_perishable() and item.spoil_state() == 2 and stats.has_method("get_sick"):
				stats.get_sick(80.0)
				item_used.emit("Comes comida podrida. Te sientes muy mal del estomago.")
			elif item.is_perishable() and item.spoil_state() == 1 and stats.has_method("get_sick"):
				stats.get_sick(30.0)
				item_used.emit("Comes comida en mal estado. Te sientes mal.")
			# Lo comido pasa al estomago y se digiere a su ritmo: carne y pescado
			# saciando durante mucho rato, fruta y setas solo un par de minutos.
			if stats.has_method("add_food_to_stomach"):
				stats.add_food_to_stomach(item.item_name, 0.5 if item.item_name.begins_with("Lata de ") else 1.0)
			# Overeat check: eating when already full
			if stats.hunger >= stats.max_stat - 2.0:
				stats.overeat_count += 1
				if stats.overeat_count >= 3 and stats.has_method("get_sick"):
					stats.get_sick(45.0)
					stats.overeat_count = 0
					item_used.emit("Has comido demasiado. Te sientes mal del estomago.")
				else:
					item_used.emit("No tienes mas hambre pero comes de todas formas. Te sientes pesado.")
				stats.changed.emit()
				if not portioned:
					remove_index(index)
					return true
			if item.item_name.begins_with("Carne cruda"):
				var _oh: float = float(stats.hunger)
				var _ot: float = float(stats.thirst)
				var _ohp: float = float(stats.health)
				stats.hunger = min(stats.max_stat, stats.hunger + item.use_value)
				stats.thirst = min(stats.max_stat, stats.thirst + item.use_value * 0.10)
				if stats.has_method("get_sick"):
					stats.get_sick(60.0)
				stats.changed.emit()
				item_used.emit("Comes carne cruda. Te sientes mal del estomago." + _fmt_restore(_oh, float(stats.hunger), _ot, float(stats.thirst), _ohp, float(stats.health)))
				remove_index(index)
				return true
			if item.item_name == "Carne asada en palo":
				var _oh: float = float(stats.hunger)
				var _ot: float = float(stats.thirst)
				var _ohp: float = float(stats.health)
				stats.hunger = min(stats.max_stat, stats.hunger + item.use_value)
				stats.thirst = min(stats.max_stat, stats.thirst + item.use_value * 0.10)
				stats.health = min(stats.max_health, stats.health + max(5.0, item.use_value * 0.4))
				if stats.has_method("add_hot_food"):
					stats.add_hot_food(1)
				stats.changed.emit()
				item_used.emit("Comes carne asada separada del palo. Calienta tu cuerpo." + _fmt_restore(_oh, float(stats.hunger), _ot, float(stats.thirst), _ohp, float(stats.health)))
				remove_index(index)
				add_item(ItemScript.create("Palo", "material", 0.3, 1, 0.0))
				return true
			if item.item_name == "Naranja":
				var _oh: float = float(stats.hunger)
				var _ot: float = float(stats.thirst)
				var _ohp: float = float(stats.health)
				stats.hunger = min(stats.max_stat, stats.hunger + item.use_value)
				stats.thirst = min(stats.max_stat, stats.thirst + item.use_value * 0.80)
				stats.health = min(stats.max_health, stats.health + max(2.0, item.use_value * 0.2))
				stats.changed.emit()
				item_used.emit("Comes una naranja. Calma el hambre y la sed." + _fmt_restore(_oh, float(stats.hunger), _ot, float(stats.thirst), _ohp, float(stats.health)))
				remove_index(index)
				return true
			if item.item_name == "Higo":
				var _oh: float = float(stats.hunger)
				var _ot: float = float(stats.thirst)
				var _ohp: float = float(stats.health)
				stats.hunger = min(stats.max_stat, stats.hunger + item.use_value)
				stats.thirst = min(stats.max_stat, stats.thirst + item.use_value * 0.70)
				stats.health = min(stats.max_health, stats.health + max(5.0, item.use_value * 0.5))
				stats.changed.emit()
				item_used.emit("Comes un higo. Nutritivo y reconfortante." + _fmt_restore(_oh, float(stats.hunger), _ot, float(stats.thirst), _ohp, float(stats.health)))
				remove_index(index)
				return true
			if item.item_name.begins_with("Lata de ") and item.item_name.ends_with(" abierta"):
				var _oh: float = float(stats.hunger)
				var _ot: float = float(stats.thirst)
				var _ohp: float = float(stats.health)
				var eat_pct := 0.50
				var remaining_pct: float = float(item.durability_pct())
				if remaining_pct <= 0.0:
					item_used.emit("La lata esta vacia.")
					return false
				var actual_eat: float = min(eat_pct, remaining_pct)
				stats.hunger = min(stats.max_stat, stats.hunger + item.use_value * actual_eat)
				stats.thirst = min(stats.max_stat, stats.thirst + item.use_value * 0.15 * actual_eat)
				stats.health = min(stats.max_health, stats.health + max(3.0, item.use_value * 0.35 * actual_eat))
				item.reduce_durability(float(item.max_durability) * actual_eat)
				stats.changed.emit()
				var _r: String = _fmt_restore(_oh, float(stats.hunger), _ot, float(stats.thirst), _ohp, float(stats.health))
				if item.is_broken():
					item_used.emit("Comes el ultimo trozo de %s." % item.item_name + _r)
					remove_index(index)
				else:
					var new_pct := int(float(item.durability_pct()) * 100.0)
					item_used.emit("Comes un poco de %s. Queda %d%%." % [item.item_name, new_pct] + _r)
					changed.emit()
				return true
			if item.item_name.begins_with("Lata de "):
				item_used.emit("Necesitas abrir la lata con un cuchillo o hacha primero.")
				return false
			if item.item_name.begins_with("Seta"):
				var _oh: float = float(stats.hunger)
				var _ot: float = float(stats.thirst)
				var _ohp: float = float(stats.health)
				stats.hunger = min(stats.max_stat, stats.hunger + item.use_value)
				stats.thirst = min(stats.max_stat, stats.thirst + item.use_value * 0.30)
				stats.health = min(stats.max_health, stats.health + max(3.0, item.use_value * 0.35))
				stats.changed.emit()
				item_used.emit("Comes una seta. Humeda y nutritiva." + _fmt_restore(_oh, float(stats.hunger), _ot, float(stats.thirst), _ohp, float(stats.health)))
				remove_index(index)
				return true
			var _oh: float = float(stats.hunger)
			var _ot: float = float(stats.thirst)
			var _ohp: float = float(stats.health)
			stats.hunger = min(stats.max_stat, stats.hunger + item.use_value)
			stats.thirst = min(stats.max_stat, stats.thirst + item.use_value * 0.20)
			stats.health = min(stats.max_health, stats.health + max(3.0, item.use_value * 0.35))
			item_used.emit("Comida consumida. Te recuperas un poco." + _fmt_restore(_oh, float(stats.hunger), _ot, float(stats.thirst), _ohp, float(stats.health)))
			remove_index(index)
			return true
		"water":
			# Overdrink check: drinking when already hydrated
			if stats.thirst >= stats.max_stat - 2.0:
				stats.overdrink_count += 1
				if stats.overdrink_count >= 3 and stats.has_method("get_sick"):
					stats.get_sick(40.0)
					stats.overdrink_count = 0
					item_used.emit("Has bebido demasiado agua. Te sientes mal.")
				else:
					item_used.emit("No tienes sed pero bebes de todas formas. Te sientes hinchado.")
				stats.changed.emit()
				if not portioned:
					remove_index(index)
					return true
			if item.item_name == "Botella de agua" or item.item_name == "Botella de agua llena":
				var drink_pct := 0.25
				var remaining_pct: float = float(item.durability_pct())
				if remaining_pct <= 0.0:
					item_used.emit("La botella esta vacia.")
					return false
				var actual_drink: float = min(drink_pct, remaining_pct)
				var thirst_restore: float = float(item.use_value) * actual_drink
				var _ohp: float = float(stats.health)
				var _ot: float = float(stats.thirst)
				stats.thirst = min(stats.max_stat, stats.thirst + thirst_restore)
				if stats.thirst > 35.0:
					stats.health = min(stats.max_health, stats.health + max(2.0, thirst_restore * 0.15))
				item.reduce_durability(float(item.max_durability) * actual_drink)
				var new_pct := int(float(item.durability_pct()) * 100.0)
				var _r: String = _fmt_restore(0.0, 0.0, _ot, float(stats.thirst), _ohp, float(stats.health))
				if item.is_broken():
					item_used.emit("Bebes el ultimo agua de la botella." + _r)
					remove_index(index)
					add_item(ItemScript.create("Botella de plastico", "misc", 0.1, 1, 0.0))
				else:
					item_used.emit("Bebes agua de la botella. Queda %d%%." % new_pct + _r)
				stats.changed.emit()
				changed.emit()
				return true
			var _ot: float = float(stats.thirst)
			var _ohp: float = float(stats.health)
			stats.thirst = min(stats.max_stat, stats.thirst + item.use_value)
			if stats.thirst > 35.0:
				stats.health = min(stats.max_health, stats.health + max(2.0, item.use_value * 0.15))
			item_used.emit("Agua bebida." + _fmt_restore(0.0, 0.0, _ot, float(stats.thirst), _ohp, float(stats.health)))
			remove_index(index)
			return true
		"medical":
			var _ohp: float = float(stats.health)
			stats.health = min(stats.max_health, stats.health + item.use_value)
			var _feet_msg := ""
			if stats.get("feet_wound") != null and float(stats.get("feet_wound")) > 0.0:
				stats.set("feet_wound", 0.0)
				_feet_msg = " Vendas las heridas de tus pies."
			if stats.has_method("stop_bleeding") and stats.stop_bleeding():
				_feet_msg += " Detienes la hemorragia."
			var message := "Vendaje aplicado." if item.item_name == "Vendaje" else "Venda usada."
			item_used.emit(message + _feet_msg + _fmt_restore(0.0, 0.0, 0.0, 0.0, _ohp, float(stats.health)))
			remove_index(index)
			return true
		"clothing":
			item_used.emit("Te abrigas mejor.")
			return true
		"battery":
			item_used.emit("Las pilas se colocan solas al encender la linterna.")
			return false
		_:
			item_used.emit("No se puede usar ahora.")
			return false

func has_item_type(item_type: String) -> bool:
	for item in items:
		if item.item_type == item_type and item.quantity > 0:
			return true
	return false

func has_item_name(item_name: String, amount := 1) -> bool:
	return get_item_count(item_name) >= amount

func get_item_count(item_name: String) -> int:
	var total := 0
	for item in items:
		if item.item_name == item_name:
			total += item.quantity
	return total

func consume_item_name(item_name: String, amount: int) -> bool:
	if amount <= 0:
		return false
	if get_item_count(item_name) < amount:
		return false
	var remaining := amount
	var index := 0
	while index < items.size() and remaining > 0:
		if items[index].item_name == item_name:
			var taken: int = min(remaining, items[index].quantity)
			items[index].quantity -= taken
			remaining -= taken
			if items[index].quantity <= 0:
				items.remove_at(index)
				continue
		index += 1
	changed.emit()
	return true

func consume_one_type(item_type: String) -> bool:
	for i in range(items.size()):
		if items[i].item_type == item_type and items[i].quantity > 0:
			remove_index(i)
			return true
	return false

func consume_match_charge(box_index := -1) -> bool:
	for i in range(items.size() - 1, -1, -1):
		if box_index >= 0 and i != box_index:
			continue
		var item = items[i]
		if item == null or str(item.item_name) != "Cerillas":
			continue
		if item.durability <= 0.0:
			items.remove_at(i)
			changed.emit()
			return false
		item.reduce_durability(1.0)
		if item.durability <= 0.0:
			items.remove_at(i)
			changed.emit()
			return true
		changed.emit()
		return true
	return false

func get_total_weight() -> float:
	var total := 0.0
	for item in items:
		if not is_equipment_item(item):
			total += item.weight * item.quantity
	return total

func swap_items(index_a: int, index_b: int) -> void:
	if index_a < 0 or index_a >= items.size():
		return
	if index_b < 0 or index_b >= items.size():
		return
	if index_a == index_b:
		return
	var tmp = items[index_a]
	items[index_a] = items[index_b]
	items[index_b] = tmp
	changed.emit()

func split_stack(item, amount: int) -> bool:
	if not items.has(item) or amount <= 0 or amount >= item.quantity or get_stored_count() >= max_slots:
		return false
	var separated = item.duplicate_stack()
	separated.quantity = amount
	separated.cargo_location = ""
	separated.stack_separated = true
	item.quantity -= amount
	items.append(separated)
	changed.emit()
	return true

func combine_stack(source, target) -> bool:
	if source == target or not items.has(source) or not items.has(target) or not target.can_stack_with(source, true):
		return false
	var total: int = source.quantity + target.quantity
	target.durability = (source.durability * source.quantity + target.durability * target.quantity) / total
	target.spoilage = maxf(source.spoilage, target.spoilage)
	target.quantity = total
	items.erase(source)
	changed.emit()
	return true

func move_item(from_index: int, to_index: int) -> void:
	if from_index < 0 or from_index >= items.size():
		return
	if to_index < 0 or to_index >= items.size():
		return
	if from_index == to_index:
		return
	var item = items.pop_at(from_index)
	items.insert(to_index, item)
	changed.emit()

func to_array() -> Array:
	var data := []
	for item in items:
		if item == null:
			continue
		var entry: Dictionary = item.to_dict()
		# The binding belongs to this inventory, not to a dropped or traded item.
		if item.item_type in ["backpack", "clothing"] and item.has_meta("equipped_slot"):
			entry["equipped_slot"] = item.get_meta("equipped_slot")
		data.append(entry)
	# A throw is not a ground pickup until it lands. A mid-flight save
	# restores the detached unit as loose cargo, never on the worn slot.
	for entry in in_flight:
		data.append(entry.duplicate(true))
	return data

func from_array(data: Array, notify := true) -> void:
	_restore_items(data, false)
	if notify:
		changed.emit()

# A live player can still receive a pickup or light a fire during a throw.
# Only a real load/reconnect turns the airborne item back into usable cargo.
func from_live_snapshot(data: Array) -> void:
	_restore_items(data, true)

func _restore_items(data: Array, keep_flights: bool) -> void:
	in_flight.clear()
	items.clear()
	for raw_item in data:
		if raw_item is Dictionary:
			if keep_flights and raw_item.has("flight_id"):
				in_flight.append(raw_item)
				continue
			var item = ItemScript.from_dict(raw_item)
			if item.item_type == "backpack" and raw_item.get("equipped_slot") == "backpack":
				item.set_meta("equipped_slot", "backpack")
			items.append(item)

## A saved binding only disambiguates copies of the garment the player wore.
## Do not treat an arbitrary saved slot as a capacity bonus.
func worn_copy(item_name: String, slot: String, saved: Array, held_idx := -1) -> Item:
	var fallback := -1
	for i in items.size():
		var item: Item = items[i]
		if item.item_type != "clothing" or item.item_name != item_name:
			continue
		if item.get_meta("equipped_slot", "") == slot or (i < saved.size() and saved[i] is Dictionary
				and saved[i].get("name") == item_name and saved[i].get("equipped_slot") == slot):
			return item
		# Legacy saves only have a hand index. Prefer a different copy,
		# but do not invent an extra garment for a stale cursor index.
		if fallback == -1 or fallback == held_idx:
			fallback = i
	return items[fallback] if fallback >= 0 else null
