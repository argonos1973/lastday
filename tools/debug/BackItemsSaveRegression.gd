extends SceneTree

const ItemScript = preload("res://scripts/Item.gd")
const SaveHooks = preload("res://scripts/SaveGameHooks.gd")

class TestPlayer extends "res://scripts/PlayerController.gd":
	func _create_body() -> void:
		pass
	func _capture_mouse() -> void:
		pass

class TestWorld extends "res://scripts/Main.gd":
	var saved_world: Dictionary = {}
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void:
		pass
	func _save_world_change_silent() -> void:
		saved_world = SaveHooks.collect_world_data(self)
	func _spawn_dropped_item_visual(drop_id: String, item_name: String, item_type: String, item_weight: float, item_quantity: int, item_use_value: float, pos: Vector3, color: Color = Color(0, 0, 0, 0), broken: bool = false, spoilage: float = 0.0, contents: Array = [], wetness: float = 0.0, camo: bool = false, pelt: String = "") -> void:
		var action = _create_world_action(drop_id, "pickup_item", item_name, pos, Vector3.ONE, Color.WHITE, false, false)
		if not contents.is_empty():
			action.set_meta("contents", contents)
		if wetness > 0.001:
			action.set_meta("item_wetness", wetness)

class TestNetwork extends Node:
	var is_host := true
	var is_dedicated_server := true
	var is_connected := false
	func get_my_id() -> int: return 1

var failures := 0

func _check_saved_drops(server: TestWorld) -> void:
	# No follow-up inventory packet: the player quits as soon as the drop lands.
	var peer := Node3D.new()
	server.add_child(peer)
	server.server_proxies[42] = peer
	var rod: Item = ItemScript.create("Caña de pescar", "tool_fishing", 1.2)
	var shoulder := rod.to_dict()
	shoulder.durability = 22
	peer.set_meta("saved_held_item", rod.item_name)
	peer.set_meta("saved_held_idx", -1)
	peer.set_meta("saved_extra", {"held_item_data": rod.to_dict(), "back_items": [shoulder, {}]})
	peer.set_meta("saved_inventory", [])
	server._saved_inventory_remove(42, rod.item_name, rod.item_type, 1, 100, 100)
	var extra: Dictionary = peer.get_meta("saved_extra")
	check(not extra.has("held_item_data") and peer.get_meta("saved_held_item") == ""
		and extra.back_items[0] == shoulder, "Dropping a held rod preserves a worn rod on the shoulder")
	peer.set_meta("saved_inventory", [rod.to_dict()])
	server._saved_inventory_remove(42, rod.item_name, rod.item_type, 1, 22, 100)
	check(peer.get_meta("saved_extra").back_items[0].is_empty() and peer.get_meta("saved_inventory") == [rod.to_dict()],
		"Dropping the worn shoulder rod preserves the unused one in the bag")
	peer.set_meta("saved_held_item", rod.item_name)
	peer.set_meta("saved_extra", {"held_item_data": rod.to_dict(), "back_items": [rod.to_dict(), rod.to_dict()]})
	check(server._saved_inventory_remove(42, rod.item_name, rod.item_type, 1, 100, 100, {"shoulder": 0})
		and not server._saved_inventory_remove(42, rod.item_name, rod.item_type, 1, 100, 100, {"shoulder": 0})
		and peer.get_meta("saved_extra").back_items == [{}, rod.to_dict()]
		and peer.get_meta("saved_extra").held_item_data == rod.to_dict() and peer.get_meta("saved_inventory") == [rod.to_dict()],
		"An empty shoulder cannot spend another identical rod on a repeated drop")
	check(server._saved_inventory_remove(42, rod.item_name, rod.item_type, 1, 100, 100, {"hand": true})
		and not peer.get_meta("saved_extra").has("held_item_data") and peer.get_meta("saved_held_item") == ""
		and peer.get_meta("saved_extra").back_items[1] == rod.to_dict() and peer.get_meta("saved_inventory") == [rod.to_dict()],
		"Only the detached hand unit leaves when the shoulder and inventory contain identical rods")
	var food: Item = ItemScript.create("Higo", "food", .12, 2, 12)
	peer.set_meta("saved_inventory", [ItemScript.create("Palo", "resource", .3).to_dict(), food.to_dict()])
	peer.set_meta("saved_held_item", food.item_name)
	peer.set_meta("saved_held_idx", 1)
	server._saved_inventory_remove(42, "Palo", "resource", 1)
	server._saved_inventory_remove(42, food.item_name, food.item_type, 1)
	check(peer.get_meta("saved_held_idx") == 0 and peer.get_meta("saved_held_item") == food.item_name
		and peer.get_meta("saved_inventory")[0].quantity == 1, "Dropping one fig keeps the remaining fig selected after a slot shift")
	# With one fig in the air the third pocket is already free. A pickup
	# receipt must not merge the projectile back into the other fig.
	food.quantity = 1
	var flight := food.to_dict()
	flight.flight_id = 73
	var stick: Item = ItemScript.create("Palo", "resource", .3)
	peer.set_meta("saved_held_idx", -1)
	peer.set_meta("saved_held_item", "")
	peer.set_meta("saved_inventory", [food.to_dict(), stick.to_dict(), flight])
	var stone: Item = ItemScript.create("Piedra", "resource", .5)
	check(PlayerController.proxy_receive_pickup(peer, stone, true)
		and peer.get_meta("saved_held_idx") == 2, "Taking a stone uses the pocket freed by the throw")
	var restored := Inventory.new()
	restored.from_array(JSON.parse_string(JSON.stringify(peer.get_meta("saved_inventory"))), false)
	check(restored.get_item_count(food.item_name) == 2 and restored.get_item_count(stone.item_name) == 1,
		"Disconnecting in mid-air recovers the airborne unit once as loose cargo")
	restored.free()
	check(server._saved_inventory_remove(42, food.item_name, food.item_type, 1, 100, 100, {"flight": 73})
		and not server._saved_inventory_remove(42, food.item_name, food.item_type, 1, 100, 100, {"flight": 73})
		and peer.get_meta("saved_inventory") == [food.to_dict(), stick.to_dict(), stone.to_dict()]
		and peer.get_meta("saved_held_idx") == 2, "Landing spends only the airborne fig and preserves the held stone")
	server.server_proxies.erase(42)
	peer.free()

func _check_network_pickups() -> void:
	var server := TestWorld.new()
	root.add_child(server)
	var network := TestNetwork.new()
	server.add_child(network)
	server.net = network
	_check_saved_drops(server)
	var drop := {"id": "regression_drop", "name": "Trapos", "type": "resource", "weight": 0.05, "qty": 1, "use": 0.0, "pos": [10.0, 1.0, 10.0]}
	for attempt in range(2):
		server._net_item_dropped(drop.id, drop.name, drop.type, drop.weight, drop.qty, drop.use, Vector3(10, 1, 10))
	check(server._dropped_items.size() == 1, "Repeated drop notifications store a single item")
	server._dropped_items.append(drop.duplicate(true))
	server._net_item_picked_up(drop.id)
	check(server._dropped_items.is_empty(), "Pickup removes every legacy duplicate")
	check(server._depleted_action_ids.has(drop.id), "Server remembers the consumed item")
	check(server.saved_world.get("dropped_items", []).is_empty() and server.saved_world.get("depleted_action_ids", []).has(drop.id), "Server saves pickup removal immediately")
	var client := TestWorld.new()
	root.add_child(client)
	client._net_sync_world_state(server._depleted_action_ids, server._dropped_items, [], [], [])
	check(not client.world_actions_by_id.has(drop.id), "Joining client cannot respawn collected loot")
	check(client._depleted_action_ids.has(drop.id), "Snapshot remembers depletion even before the item exists")
	client._net_sync_world_state([], [drop], [], [], [])
	check(not client.world_actions_by_id.has(drop.id), "A stale snapshot cannot resurrect a collected item")
	server._net_item_dropped(drop.id, drop.name, drop.type, drop.weight, drop.qty, drop.use, Vector3(10, 1, 10))
	check(server._dropped_items.is_empty() and not server.world_actions_by_id.has(drop.id), "Late drop notification cannot resurrect collected loot")
	var fresh := drop.duplicate(true)
	fresh.id = "regression_fresh_drop"
	client._net_sync_world_state([], [fresh], [], [], [])
	check(client.world_actions_by_id.has(fresh.id), "A genuinely new drop still spawns")
	client._net_item_picked_up(fresh.id)
	client._net_sync_world_state([], [fresh], [], [], [])
	check(not client.world_actions_by_id.has(fresh.id), "Live pickup survives a repeated world snapshot")
	server._net_world_action_completed("regression_cut", [fresh], "", Vector3.ZERO)
	server._net_world_action_completed("regression_cut", [fresh], "", Vector3.ZERO)
	check(server._dropped_items.size() == 1, "Repeated world-action notification does not duplicate its loot")
	server._net_item_picked_up(fresh.id)
	server._net_world_action_completed("regression_cut", [fresh], "", Vector3.ZERO)
	check(server._dropped_items.is_empty(), "World-action replay cannot restore collected loot")
	var local_drop := drop.duplicate(true)
	local_drop.id = "regression_local_drop"
	client._net_sync_world_state([], [local_drop], [], [], [])
	client._dropped_items = [local_drop.duplicate(true), local_drop.duplicate(true)]
	client._net_notify_pickup(client.world_actions_by_id[local_drop.id])
	check(client._depleted_action_ids.has(local_drop.id) and client._dropped_items.is_empty(), "Local pickup removes duplicates and remembers depletion")
	check(client.saved_world.get("dropped_items", []).is_empty(), "Local pickup saves only after removing collected entries")
	client._net_sync_world_state(["regression_initial_axe"], [], [], [], [])
	client._create_world_action("regression_initial_axe", "axe_tool", "Hacha", Vector3.ZERO, Vector3.ONE, Color.WHITE, false, false)
	client._apply_pending_restore()
	check(not client.world_actions_by_id.has("regression_initial_axe"), "Depletion received during map loading applies after generation")
	client.free()
	server.free()

func _check_network_restore(backpack: String = "") -> void:
	var world := TestWorld.new()
	root.add_child(world)
	var restored := TestPlayer.new()
	world.add_child(restored)
	world.player = restored
	var clothing := "Camiseta,Pantalones,Zapatillas"
	for item_name in clothing.split(","):
		restored.equip_clothing(item_name)
	var items: Array = []
	for item_name in ["Trapos", "Palo", "Piedra", "Cuerda", "Leña"]:
		items.append(ItemScript.create(item_name, "resource", 0.05, 1, 0.0).to_dict())
	for item in restored.inventory.items:
		item.durability = 42.0
		items.append(item.to_dict())
	if not backpack.is_empty():
		items.append(ItemScript.create(backpack, "backpack", 0.5, 1, 0.0).to_dict())
	var drops: Array = []
	restored.item_dropped.connect(func(item_name, _type, _weight, _qty, _use, _pos, _color, _broken, _spoilage): drops.append(item_name))
	for attempt in range(2):
		if attempt == 1:
			world.player = null
		world._apply_restored_inventory(items, 80.0, 70.0, 60.0, clothing, backpack, "", -1, false, false, 0.0)
		if attempt == 1:
			world.player = restored
			world._apply_pending_restore()
		check(drops.is_empty(), "Network restore must not drop items (attempt %d): %s" % [attempt, drops])
		check(restored.inventory.items.size() == items.size(), "Network restore preserves every inventory entry")
		for i in range(mini(items.size(), restored.inventory.items.size())):
			check(restored.inventory.items[i].to_dict() == items[i], "Network restore preserves item payload %d" % i)
		check(restored._equipped_slots.size() == 3, "Network restore keeps the saved outfit")
		check(not restored._initializing, "Network restore releases the initialization guard")
	check(not restored.is_dead and restored.stats.health == 80.0, "Network restore keeps the living player alive")
	check(restored.equipped_backpack == backpack, "Network restore keeps the saved backpack")
	check(restored.inventory.max_slots == restored.BASE_CARRY_SLOTS + restored.TORSO_CARRY_SLOTS + restored.LEGS_CARRY_SLOTS + (restored.SMALL_BACKPACK_SLOTS if not backpack.is_empty() else 0), "Capacity is recalculated from the complete restored equipment")
	restored._initializing = true
	world._apply_restored_inventory(items, 80.0, 70.0, 60.0, clothing, backpack, "", -1, false, false, 0.0)
	check(restored._initializing and drops.is_empty(), "Nested initialization stays guarded without drops")
	restored._initializing = false
	if backpack.is_empty():
		restored.inventory.items.append(ItemScript.create("Hongo", "food", 0.05, 1, 5.0))
		restored.unequip_clothing("Camiseta")
		check(not drops.is_empty(), "Normal equipment removal still drops excess items")
	world.free()

func _check_network_structures() -> void:
	var server := TestWorld.new()
	root.add_child(server)
	var pos := Vector3(12.5, 0.3, 16.0)
	server._built_campfires = [{"id": "saved_fire", "pos": pos}]
	server._lit_campfires = [{"id": "saved_fire", "fire_name": "saved_flame"}]
	server._built_shelters = [{"id": "saved_shelter", "pos": pos, "yaw": 0.8,
		"pelt_lined": true, "camo_covered": true, "contents": [{"name": "Palo", "quantity": 3}]}]
	var restored: Dictionary = JSON.parse_string(JSON.stringify(SaveHooks.collect_world_data(server)))
	for state: Dictionary in [
		{"built_campfires": server._built_campfires, "lit_campfires": server._lit_campfires,
			"built_shelters": server._built_shelters},
		restored,
	]:
		var client := TestWorld.new()
		root.add_child(client)
		# Exercise each structure independently so a failed fire cannot hide a
		# shelter conversion failure; the replay must preserve both instances.
		for repeat in range(2):
			client._net_sync_world_state([], [], state.built_campfires, state.lit_campfires, [])
			client._net_sync_world_state([], [], [], [], [], state.built_shelters)
		var fire = client.world_actions_by_id.get("saved_fire")
		var shelter = client.world_actions_by_id.get("saved_shelter")
		var contents: Array = shelter.get_meta("contents", []) if is_instance_valid(shelter) else []
		check(is_instance_valid(fire) and fire.position.is_equal_approx(pos) and fire.get_meta("lit", false),
			"Live and restored snapshots retain a lit campfire at its saved position")
		check(is_instance_valid(shelter) and shelter.position.is_equal_approx(pos)
			and is_equal_approx(shelter.rotation.y, 0.8) and shelter.get_meta("pelt_lined", false)
			and shelter.get_meta("camo_covered", false) and contents.size() == 1
			and str(contents[0].get("name", "")) == "Palo" and int(contents[0].get("quantity", 0)) == 3,
			"Live and restored snapshots retain shelter position, lining, cover and contents")
		check(client.world_actions_by_id.size() == 2 and client._built_shelters.size() == 1,
			"Replayed structure snapshots do not duplicate their actions or storage")
		client.free()
	server.free()

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	_check_network_pickups()
	_check_network_structures()
	_check_network_restore()
	_check_network_restore("Mochila pequena")
	var player := TestPlayer.new()
	root.add_child(player)
	# Store a rifle on the back — it leaves the inventory
	var rifle = ItemScript.create("Rifle francotirador", "weapon_rifle", 3.5, 1, 0.0)
	rifle.wetness = .6
	player.inventory.items.append(rifle)  # bypass capacity — we test save/load, not slots
	check(player._store_inventory_rifle_on_back(), "Rifle stores on a shoulder slot")
	check(not _inventory_has_type(player, "weapon_rifle"), "Stored rifle leaves the inventory")
	player.inventory.items.append(ItemScript.create(GameConst.HEADLAMP_ITEM_NAME, "clothing", 0.22, 1, 0.0))
	player.equip_clothing(GameConst.HEADLAMP_ITEM_NAME)
	player._toggle_flashlight()
	var data: Dictionary = SaveHooks.collect_player_data(player)
	var back_items: Array = data.get("back_items", [])
	check(back_items.size() == 2 and str(back_items[0].get("name", "")) == "Rifle francotirador", "Back items are serialized")
	var inventory_names := []
	for d in data.get("inventory", []):
		inventory_names.append(str(d.get("name", "")))
	check(not inventory_names.has("Rifle francotirador"), "Saved inventory does not duplicate the stored rifle")
	# Restore onto a fresh player
	var restored := TestPlayer.new()
	root.add_child(restored)
	SaveHooks.apply_saved_player_data(restored, data)
	check(restored.has_headlamp_equipped() and is_instance_valid(restored.flashlight) and restored.flashlight.visible, "equipped headlamp and switch survive a save round trip")
	check(restored._has_stored_back_item_type("weapon_rifle"), "Back rifle survives the load")
	check(not _inventory_has_type(restored, "weapon_rifle"), "Restored back rifle does not duplicate into inventory")
	check(restored.use_back_item(0), "Back item returns to the hands after load")
	var held = restored.get_held_item()
	check(held != null and str(held.item_name) == "Rifle francotirador", "The held item after load is the saved rifle")
	check(held != null and is_equal_approx(held.wetness, rifle.wetness), "The shoulder preserves the rifle's condition")
	# Held back equipment is external: it leaves the inventory and its saved
	# index is -1. Saving now must keep the full payload so the next load does
	# not lose the rifle — the regression that deleted it on continue.
	var held_data: Dictionary = SaveHooks.collect_player_data(restored)
	check(str(held_data.get("held_item", "")) == "Rifle francotirador", "Held rifle is named in the save")
	check(int(held_data.get("held_index", 0)) == -1, "External held rifle saves index -1")
	var held_payload = held_data.get("held_item_data", {})
	check(held_payload is Dictionary and str(held_payload.get("type", "")) == "weapon_rifle", "Held rifle payload is serialized")
	var held_restored := TestPlayer.new()
	root.add_child(held_restored)
	SaveHooks.apply_saved_player_data(held_restored, held_data)
	var held2 = held_restored.get_held_item()
	check(held2 != null and str(held2.item_name) == "Rifle francotirador", "Externally held rifle survives the load")
	check(not _inventory_has_type(held_restored, "weapon_rifle"), "External held rifle is not duplicated into inventory")
	check(not held_restored._has_stored_back_item_type("weapon_rifle"), "External held rifle is not duplicated onto the back")
	# A separate unit of the same model must not absorb the saved weapon.
	var spare := rifle.duplicate_stack() as Item
	spare.durability = 26
	held_restored.inventory.items.append(spare)
	var both: Dictionary = JSON.parse_string(JSON.stringify(SaveHooks.collect_player_data(held_restored)))
	SaveHooks.apply_saved_player_data(held_restored, both)
	check(held_restored._held_item_external and held_restored.get_held_item().durability == held.durability
		and held_restored.inventory.get_item_count(rifle.item_name) == 1,
		"Reloading a rifle held alongside a worn spare keeps both units")
	# Legacy saves only kept the held name — the rifle must still come back.
	var legacy_held := TestPlayer.new()
	root.add_child(legacy_held)
	SaveHooks.apply_saved_player_data(legacy_held, {
		"pos": [1.0, 0.0, 2.0], "inventory": [],
		"held_item": "Rifle francotirador", "held_index": -1,
	})
	var legacy_rifle = legacy_held.get_held_item()
	check(legacy_rifle != null and str(legacy_rifle.item_name) == "Rifle francotirador", "Legacy save rebuilds the held rifle by name")
	# Old saves without back_items must not break
	var legacy := TestPlayer.new()
	root.add_child(legacy)
	SaveHooks.apply_saved_player_data(legacy, {"pos": [1.0, 0.0, 2.0], "inventory": []})
	check(not legacy._has_stored_back_item_type("weapon_rifle"), "Legacy saves without back_items load cleanly")
	player.free()
	restored.free()
	held_restored.free()
	legacy_held.free()
	legacy.free()
	if failures == 0:
		print("PASS: collected loot stays removed across syncs; network inventory restore drops no loot; back-stored items survive save and load")
	quit(1 if failures else 0)

func _inventory_has_type(player: Node, item_type: String) -> bool:
	for item in player.inventory.items:
		if item != null and str(item.item_type) == item_type:
			return true
	return false
