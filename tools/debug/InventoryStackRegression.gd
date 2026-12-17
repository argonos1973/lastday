extends SceneTree

const ItemScript = preload("res://scripts/Item.gd")
const InventoryScript = preload("res://scripts/Inventory.gd")

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	# Fresh axes stack into one slot.
	var inv = InventoryScript.new()
	inv.max_weight = 1000.0
	inv.add_item(ItemScript.create("Hacha", "tool_axe", 1.2, 1, 0.0))
	inv.add_item(ItemScript.create("Hacha", "tool_axe", 1.2, 1, 0.0))
	check(inv.items.size() == 1 and inv.items[0].quantity == 2, "two fresh axes stack into one slot")
	# A used axe still stacks; durability merges by weighted average.
	var used = ItemScript.create("Hacha", "tool_axe", 1.2, 1, 0.0)
	used.durability = 50.0
	inv.add_item(used)
	check(inv.items.size() == 1 and inv.items[0].quantity == 3, "used axe stacks with fresh axes")
	check(absf(inv.items[0].durability - 83.3333) < 0.01, "merged stack keeps average durability, got %f" % inv.items[0].durability)
	# Different items still occupy separate slots.
	inv.add_item(ItemScript.create("Palo", "resource", 0.3, 1, 0.0))
	check(inv.items.size() == 2, "different item uses its own slot")
	# Matchboxes never stack (each keeps its own charge count).
	var inv2 = InventoryScript.new()
	inv2.max_weight = 1000.0
	var m1 = ItemScript.create("Cerillas", "tool_matches", 0.05, 1, 0.0)
	var m2 = ItemScript.create("Cerillas", "tool_matches", 0.05, 1, 0.0)
	inv2.add_item(m1)
	inv2.add_item(m2)
	check(inv2.items.size() == 2, "matchboxes keep separate charge state")
	# merge_stacks applies the same averaged durability.
	var inv3 = InventoryScript.new()
	inv3.max_weight = 1000.0
	var k1 = ItemScript.create("Cuchillo", "weapon", 0.4, 1, 0.0)
	k1.durability = 40.0
	var k2 = ItemScript.create("Cuchillo", "weapon", 0.4, 1, 0.0)
	inv3.items.append(k1)
	inv3.items.append(k2)
	inv3.merge_stacks()
	check(inv3.items.size() == 1 and inv3.items[0].quantity == 2, "merge_stacks combines used+fresh knife")
	check(absf(inv3.items[0].durability - 70.0) < 0.01, "merge_stacks averages durability, got %f" % inv3.items[0].durability)
	inv.free()
	inv2.free()
	inv3.free()
	# A full bag may already contain both stacks. A save triggered by changed
	# must never see the ingredient gone before the meal has been added.
	var bag := InventoryScript.new()
	bag.max_slots = 2
	bag.add_item(ItemScript.create("Pez crudo", "food", .55, 2, 24.0))
	var meal: Item = ItemScript.create("Pez cocinado", "food", .35, 1, 50.0)
	bag.add_item(meal)
	var snapshots := []
	bag.changed.connect(func():
		snapshots.append([bag.get_item_count("Pez crudo"), bag.get_item_count("Pez cocinado")])
	)
	check(bag.receive_food(meal, bag.items[0]) and snapshots == [[1, 2]],
		"Cooking into an existing stack publishes just the complete transaction")
	bag.free()
	# Restoring a save merges compatible stacks. A partly used container must
	# keep its own contents instead of turning both units into 75% cans.
	var stats := SurvivalStats.new()
	for row in [["Lata de guiso abierta", "food", 50.0], ["Botella de agua llena", "water", 75.0]]:
		var supplies := InventoryScript.new()
		supplies.add_item(ItemScript.create(row[0], row[1], .3, 2, 20.0))
		check(supplies.use_index(0, stats), "Can take one serving of " + row[0])
		supplies.from_array(JSON.parse_string(JSON.stringify(supplies.to_array())))
		supplies.merge_stacks()
		check(supplies.items.size() == 2 and supplies.items[0].durability == 100.0
			and supplies.items[1].durability == row[2] and not supplies.combine_stack(supplies.items[0], supplies.items[1]),
			"Restore and manual stacking preserve the exact portions of " + row[0])
		supplies.free()
	stats.free()
	if failures == 0:
		print("PASS: tools stack, durability merges by average, matchboxes stay separate, meals stack atomically")
	quit(1 if failures else 0)
