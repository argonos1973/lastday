extends SceneTree
## Optional observer in the disposable loopback server, never the client or its export.

func _initialize() -> void:
	call_deferred("run")

func _outfit_matches(inventory: Array, clothing: String) -> bool:
	var expected := PackedStringArray(["Camiseta", "Pantalones", "Zapatillas"])
	var equipped := clothing.split(",", false)
	var names := PackedStringArray()
	for slot: Dictionary in inventory:
		if slot.type != "clothing" or slot.quantity != 1:
			return false
		names.append(slot.name)
	names.sort()
	equipped.sort()
	return names == expected and equipped == expected

func run() -> void:
	var net = root.get_node("NetworkManager")
	if not net.is_dedicated_server or net._ws_bind_active != "127.0.0.1" or OS.get_environment("HOME") != "/tmp/world":
		quit(2)
		return
	change_scene_to_file("res://scenes/Main.tscn")
	var survivor := 0
	var start := Vector2.ZERO
	var travel := 0.0
	var checkpoint := Vector2.INF
	var body := 0
	var inventory: Array = []
	var parked_inventory: Array = []
	var parked := false
	var clothing := ""
	while true:
		await create_timer(.1).timeout
		if not is_instance_valid(current_scene):
			continue
		for peer in net.players:
			if peer <= 1 or net.players[peer].get("is_ai_bot", false):
				continue
			var proxy: Node3D = current_scene.server_proxies.get(peer)
			if not is_instance_valid(proxy) or not proxy.get_meta("client_live", false):
				continue
			var pos := Vector2(proxy.global_position.x, proxy.global_position.z)
			if not survivor:
				survivor = peer
				start = pos
			if survivor != peer:
				push_error("More than one live peer during browser handoff")
				quit(3)
				return
			travel = maxf(travel, start.distance_to(pos))
			if not checkpoint.is_finite() and FileAccess.file_exists("/tmp/qa-connected"):
				checkpoint = pos
				body = proxy.get_instance_id()
				inventory = proxy.get_meta("saved_inventory", []).duplicate(true)
				clothing = proxy.get_meta("saved_clothing", "")
			if not parked and FileAccess.file_exists("/tmp/qa-parked"):
				parked = true
				if body == proxy.get_instance_id() and clothing == proxy.get_meta("saved_clothing", ""):
					parked_inventory = proxy.get_meta("saved_inventory", []).duplicate(true)
			if FileAccess.file_exists("/tmp/qa-end"):
				# Compare before death turns the equipment into corpse loot.
				if not checkpoint.is_finite() or not parked or not _outfit_matches(inventory, clothing):
					push_error("No occupied server checkpoint during the video gap")
					quit(4)
					return
				# Only the longer run crosses the first minute of simulation.
				# Generate one complete wear tick, never mask a field in the payload.
				var worn := inventory.duplicate(true)
				for slot: Dictionary in worn:
					var item = Item.from_dict(slot)
					item.reduce_durability(1.0)
					slot.durability = item.durability
				var after: Array = proxy.get_meta("saved_inventory", [])
				var wear := []
				if after == inventory or after == worn:
					for i in inventory.size():
						wear.append(snappedf(inventory[i].durability - after[i].durability, .01))
				print("QA_HANDOFF=", JSON.stringify({
					"server_travel_m": travel,
					"position_drift_m": checkpoint.distance_to(pos),
					"same_body": body == proxy.get_instance_id(),
					"same_when_parked": inventory == parked_inventory,
					"same_loadout": not wear.is_empty() and clothing == proxy.get_meta("saved_clothing", ""),
					"inventory_slots": inventory.size(),
					"clothing_wear": wear,
				}))
				net.force_death_to_client.rpc_id(peer, "")
				return
