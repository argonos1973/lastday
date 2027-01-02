extends Node
class_name SaveGameHooks

const ItemScript = preload("res://scripts/Item.gd")
const DoorScript = preload("res://scripts/Door.gd")
const SouthCaves = preload("res://scripts/SouthCaves.gd")

static func is_multiplayer_world(main: Node) -> bool:
	# A peer exists before the handshake; _mp_session outlives a lost peer.
	# Neither transition may load or overwrite the single-player world.
	var network = main.get("net")
	return main.get("_mp_session") == true or (network != null and (network.is_connected or network.get("peer") != null))

static func maybe_save_game(main: Node, player: Node) -> void:
	if main == null or not is_instance_valid(main):
		return
	if is_multiplayer_world(main):
		return
	if player == null or not is_instance_valid(player):
		return
	var sgm = main.get_node_or_null("/root/SaveGameManager")
	if sgm == null:
		return
	sgm.save_game(collect_player_data(player), collect_world_data(main))

static func maybe_load_saved_game(main: Node, player: Node) -> void:
	if main == null or not is_instance_valid(main):
		return
	if is_multiplayer_world(main):
		# Pure clients never touch save files — the server sends world state via RPC
		if main.net == null or not main.net.is_host:
			return
		# Server/host mode: restore world from the server save, never the single-player file
		var sgm := main.get_node_or_null("/root/SaveGameManager")
		if sgm != null and not main.net.is_dedicated_server:
			sgm.enable_auto_save()
		if sgm == null or not sgm.has_server_save():
			return
		var server_save: Dictionary = sgm.load_server_game()
		if server_save.is_empty():
			return
		apply_saved_world_data(main, server_save.get("world", {}))
		restore_boats(main, server_save.get("world", {}))
		# Host (non-dedicated): restore own player saved under its client_id
		if not main.net.is_dedicated_server and player != null and is_instance_valid(player):
			var pdata: Dictionary = server_save.get("players", {}).get(str(main.net.client_id), {})
			if not pdata.is_empty():
				apply_saved_player_data(player, pdata)
				_restore_local_seat(main, pdata)
				if player.inventory != null:
					player.inventory.merge_stacks()
		return
	# Enable auto-save for single player
	var sgm = main.get_node_or_null("/root/SaveGameManager")
	if sgm != null:
		sgm.enable_auto_save()
	var gsess: Node = main.get_node_or_null("/root/GameSession")
	if gsess == null or gsess.selected_character_id != "saved":
		return
	if sgm == null or not sgm.has_save():
		return
	var save_data: Dictionary = sgm.load_game()
	if save_data.is_empty():
		return
	# As on the playing host, install fixed beds before resolving a sleeper.
	apply_saved_world_data(main, save_data.get("world", {}))
	var pdata: Dictionary = save_data.get("player", {})
	apply_saved_player_data(player, pdata)
	restore_boats(main, save_data.get("world", {}), player,
		str(pdata.get("boat_id", "lake")) if pdata.get("rowboat_aboard", false) else "")
	_restore_local_seat(main, pdata)
	# Merge duplicate stacks (e.g. torches that were in separate slots)
	if player != null and is_instance_valid(player) and player.inventory != null:
		player.inventory.merge_stacks()

static func preload_saved_world_state(main: Node) -> void:
	if main == null or not is_instance_valid(main):
		return
	var save_data: Dictionary = {}
	var resident: Dictionary = {}
	var sgm = main.get_node_or_null("/root/SaveGameManager")
	if is_multiplayer_world(main):
		# Pure clients never touch save files — the server sends world state via RPC
		if main.net == null or not main.net.is_host:
			return
		# Server/host mode: preload from the server save, never the single-player file
		if sgm == null or not sgm.has_server_save():
			return
		save_data = sgm.load_server_game()
		if save_data.is_empty():
			return
		main._server_saved_players = save_data.get("players", {})
		if not main.net.is_dedicated_server:
			resident = main._server_saved_players.get(str(main.net.client_id), {})
	else:
		var gsess: Node = main.get_node_or_null("/root/GameSession")
		if gsess == null or gsess.selected_character_id != "saved":
			return
		if sgm == null or not sgm.has_save():
			return
		save_data = sgm.load_game()
		if save_data.is_empty():
			return
		resident = save_data.get("player", {})
	# Prepare the saved sector before creating the local actor. Inventory and
	# boats still restore once the corresponding scene nodes exist.
	if not resident.is_empty() and not main._has_pending_spawn_pos:
		var start: Vector3 = main._entry_position(resident)
		if start.is_finite():
			main._pending_spawn_pos = start
			main._has_pending_spawn_pos = true
	var world_data: Dictionary = save_data.get("world", {})
	if world_data.has("mushroom_regrow"):
		main._mushroom_regrow = decode_regrowth(world_data.mushroom_regrow)
	if world_data.has("tree_regrow"):
		main._tree_regrow = decode_regrowth(world_data.tree_regrow)
	# Pre-load depleted action IDs so world generation can skip cut trees
	var depleted = world_data.get("depleted_action_ids", [])
	# Load legitimately cut tree IDs to filter out fake fell_tree_* from _deactivate_tree bug
	var legit_cut: Array = world_data.get("legit_cut_trees", [])
	for tree_id in legit_cut:
		if not main._legit_cut_trees.has(tree_id):
			main._legit_cut_trees.append(tree_id)
	for action_id in depleted:
		# Only keep fell_tree_* IDs that were legitimately cut
		if str(action_id).begins_with("fell_tree_") and not legit_cut.has(action_id):
			continue
		if not main.is_action_depleted(action_id):
			main._depleted_action_ids.append(action_id)
	# Pre-load picked-up loot IDs so world generation can skip already-collected loot
	var picked_up: Array = world_data.get("picked_up_loot_ids", [])
	for loot_id in picked_up:
		if not main.is_action_depleted(loot_id):
			main._depleted_action_ids.append(loot_id)
	# Pre-load fruit tree cooldowns so they persist across sessions
	var fruit_cooldowns: Dictionary = world_data.get("fruit_tree_cooldowns", {})
	for action_id in fruit_cooldowns.keys():
		main._pending_fruit_cooldowns[action_id] = float(fruit_cooldowns[action_id])
	# Pre-load fruit tree types so the correct fruit is assigned after world gen
	var fruit_types: Dictionary = world_data.get("fruit_tree_types", {})
	for action_id in fruit_types.keys():
		main._pending_fruit_types[action_id] = str(fruit_types[action_id])

static func collect_player_data(player: Node) -> Dictionary:
	if player == null or not is_instance_valid(player):
		return {}
	var data := {}
	data["pos"] = [player.global_position.x, player.global_position.y, player.global_position.z]
	data["rot"] = player.rotation.y
	data["rowboat_aboard"] = is_instance_valid(player.get("rowing_boat"))
	if data["rowboat_aboard"] and player.rowing_boat.has_method("flight_controls"):
		# A flight resumes at the last safe landing, which can be a mooring.
		var safe: Vector3 = player.rowing_boat.return_position_for(1)
		data["pos"] = [safe.x, safe.y, safe.z]
		data["rowboat_aboard"] = false
		var car = player.rowing_boat
		if car.has_method("in_camper") and car.landed and not car.destroyed \
				and (car.in_camper(1) or car.is_sleeping_aboard(1)):
			data["sailboat"] = car.rider_save_state(1)
		elif car.vehicle_kind == "cessna" and car.parked_afloat and not car.destroyed:
			data["sailboat"] = car.rider_save_state(1)
	if data["rowboat_aboard"]:
		data["boat_id"] = player.rowing_boat.boat_id
	data["rifle_ammo"] = player.rifle_ammo_state()
	var anim := "idle"
	if player.has_method("_get_current_anim"):
		anim = player._get_current_anim()
	data["anim"] = anim
	# Stats (full dict: health, hunger, thirst, energy, sleep, body_temperature, sick, wetness, survival_seconds, etc.)
	if player.get("stats") != null and player.stats.has_method("to_dict"):
		data["stats"] = player.stats.to_dict()
		# Legacy flat fields kept for backward-compat with older saves/tools
		data["health"] = player.stats.health
		data["hunger"] = player.stats.hunger
		data["thirst"] = player.stats.thirst
		data["survival_seconds"] = player.stats.survival_seconds
	else:
		data["health"] = 100.0
		data["hunger"] = 100.0
		data["thirst"] = 100.0
	# State flags
	data["sleeping"] = player.get("is_sleeping") != null and bool(player.get("is_sleeping"))
	data["sitting"] = player.get("is_sitting") != null and bool(player.get("is_sitting"))
	data["prone"] = player.get("is_prone") != null and bool(player.get("is_prone"))
	data["crouching"] = player.get("is_crouching") != null and bool(player.get("is_crouching"))
	# Inventory
	data["inventory"] = player.inventory.to_array() if player.get("inventory") != null else []
	# Equipped clothing
	var clothing := ""
	var equipped_slots = player.get("_equipped_slots")
	if equipped_slots == null:
		equipped_slots = {}
	if equipped_slots != null and not equipped_slots.is_empty():
		var clothing_items: Array = []
		for slot in equipped_slots.keys():
			var item_name: String = str(equipped_slots[slot])
			if not item_name.is_empty():
				clothing_items.append(item_name)
		clothing = ",".join(clothing_items)
	data["equipped_clothing"] = clothing
	if player.has_method("has_headlamp_equipped") and player.has_headlamp_equipped():
		data["headlamp_on"] = is_instance_valid(player.flashlight) and player.flashlight.visible
	# Backpack
	var eb = player.get("equipped_backpack")
	data["equipped_backpack"] = str(eb) if eb != null else ""
	# Items carried on the back/shoulders (rifle, fishing rod, spear). Storing
	# them removes them from inventory.items, so they must be saved separately
	# or they are lost on load.
	var back_items: Array = []
	var stored_back = player.get("_stored_back_items")
	if stored_back is Array:
		for entry in stored_back:
			back_items.append(entry.duplicate(true) if entry is Dictionary else {})
	data["back_items"] = back_items
	# Empty hands are a state, not the item at the inventory cursor.
	var actual_held = player.get_held_item()
	data["held_item"] = str(actual_held.item_name) if actual_held != null else ""
	data["held_index"] = player.inventory.items.find(actual_held) if actual_held != null else -1
	# Back equipment (rifle, rod, spear) held in the hands lives outside the
	# inventory, so its index is always -1. Persist the full payload or loading
	# cannot rebuild it and the item is silently deleted.
	data["held_item_data"] = actual_held.to_dict() if actual_held != null else {}
	# Character appearance
	var gsess: Node = Engine.get_main_loop().get_root().get_node_or_null("/root/GameSession")
	if gsess != null:
		data["char_name"] = str(gsess.get_meta("char_name", ""))
		data["character_id"] = gsess.selected_character_id
		data["top_color"] = _color_to_str(gsess.selected_top_color)
		data["bottom_color"] = _color_to_str(gsess.selected_bottom_color)
		data["shoes_color"] = _color_to_str(gsess.selected_shoes_color)
		data["hair_color"] = _color_to_str(gsess.selected_hair_color)
		data["skin_color"] = _color_to_str(gsess.selected_skin_color)
		data["top_camo"] = bool(gsess.get_meta("top_camo", false))
		data["bottom_camo"] = bool(gsess.get_meta("bottom_camo", false))
		if gsess.has_meta("hair_style"):
			data["hair_style"] = str(gsess.get_meta("hair_style"))
	return data

## The local player has no server proxy. Restore the same parked berth only
## after the hull, keeping the saved door position as a fallback for old saves.
static func _restore_local_seat(main: Node, data: Dictionary) -> void:
	var berth = data.get("sailboat")
	if not berth is Dictionary or data.get("rowboat_aboard", false) or data.get("health", 0) <= 0:
		return
	var vehicle = main.vessel_by_id(str(berth.get("boat_id", "")))
	if not is_instance_valid(vehicle) or not vehicle.has_method("flight_controls") or not vehicle.landed:
		return
	if vehicle.vehicle_kind == "cessna" and vehicle.afloat:
		vehicle.restore_rider(1, berth)
	elif vehicle.camper and (berth.get("seat") == vehicle.REAR or (berth.get("seat") == -1 and berth.get("bunk", false))):
		vehicle.restore_rider(1, berth)

static func restore_boats(main: Node, world: Dictionary, actor: Node3D = null, aboard := "") -> void:
	# Hull validation and re-floating must see the saved waterline first.
	if is_instance_valid(main.get("west_lock")) and world.get("west_lock") is Dictionary:
		main.west_lock.restore_state(world.west_lock)
	for fleet in [main.get("helicopters"), main.get("ground_vehicles")]:
		if fleet is Dictionary:
			for id in fleet:
				if is_instance_valid(fleet[id]) and world.get(id) is Dictionary:
					fleet[id].restore_state(world[id])
	if is_instance_valid(main.get("construction")):
		main.construction.supplies.restore_cargo()
	var pending := {}
	if is_instance_valid(main.get("lake_rowboat")) and world.has("rowboat"):
		pending[main.lake_rowboat] = world.rowboat
	var saved_boats: Dictionary = world.get("east_boats", {})
	var live_boats = main.get("east_boats")
	if live_boats is Dictionary:
		for id in live_boats:
			var boat = live_boats[id]
			var state: Dictionary = world.get("east_rowboat", {}) if id == "east" else saved_boats.get(id, {})
			if is_instance_valid(boat) and not state.is_empty():
				pending[boat] = state
	# A saved hull may be in another boat's vacated home berth. Float them
	# all before checking hull contacts or attaching any riders.
	if pending.size() > 1:
		for boat in pending:
			boat.restore_hull(pending[boat], true)
	for boat in pending:
		boat.restore_state(pending[boat], actor if aboard == boat.boat_id else null)
	for boat in pending:
		if boat.has_method("_resolve_pending_tow"):
			boat._resolve_pending_tow()

## Preserve absolute deadlines and positions through the JSON save format.
static func encode_regrowth(entries: Dictionary) -> Dictionary:
	var result := {}
	for id in entries:
		var entry: Dictionary = entries[id].duplicate()
		var pos: Vector3 = entry.pos
		entry.pos = [pos.x, pos.y, pos.z]
		result[id] = entry
	return result

static func decode_regrowth(entries: Dictionary) -> Dictionary:
	var result := {}
	for id in entries:
		if not entries[id] is Dictionary:
			continue
		var entry: Dictionary = entries[id].duplicate()
		var pos = entry.get("pos")
		if pos is Array and pos.size() == 3:
			pos = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
		if not pos is Vector3 or not pos.is_finite() or float(entry.get("until", 0.0)) <= 0.0:
			continue
		entry.pos = pos
		result[str(id)] = entry
	return result

static func remaining_fire_times(timers: Dictionary) -> Dictionary:
	var remaining := {}
	var now := Time.get_ticks_msec()
	for fire_name in timers:
		# Keep zero: omitting a just-expired flame would give it a fresh burn.
		remaining[fire_name] = maxi(0, int(timers[fire_name]) - now)
	return remaining

# Send the same caches to joining peers and disk. Keep permanent cave
# fittings out of _built_shelters (placement, salvage and lean-to cameras).
static func shelter_state(main: Node) -> Array:
	var shelters: Array = main.get("_built_shelters")
	var caves = main.get("south_caves")
	return shelters + caves.homes.values() if is_instance_valid(caves) else shelters

static func collect_world_data(main: Node) -> Dictionary:
	var data := {}
	if is_instance_valid(main.get("west_lock")):
		data["west_lock"] = main.west_lock.save_state()
	if is_instance_valid(main.get("war_damage")):
		data["war_damage"] = main.war_damage.save_state()
	if is_instance_valid(main.get("construction")):
		data["construction"] = main.construction.save_state()
	data["mushroom_regrow"] = encode_regrowth(main._mushroom_regrow)
	data["tree_regrow"] = encode_regrowth(main._tree_regrow)
	if main.get("survivor_bot_mgr") is SurvivorBotManager and is_instance_valid(main.get("south_caves")):
		data["cave_residents"] = main.survivor_bot_mgr.save_cave_residents()
	for fleet in [main.get("helicopters"), main.get("ground_vehicles")]:
		if fleet is Dictionary:
			for id in fleet:
				if is_instance_valid(fleet[id]):
					data[id] = fleet[id].save_state()
	if is_instance_valid(main.get("lake_rowboat")):
		data["rowboat"] = main.lake_rowboat.save_state()
	var boat_states := {}
	var live_boats = main.get("east_boats")
	if live_boats is Dictionary:
		for id in live_boats:
			var boat = live_boats[id]
			if is_instance_valid(boat):
				boat_states[id] = boat.save_state()
				if id == "east":
					data["east_rowboat"] = boat_states[id]
	data["east_boats"] = boat_states
	# Depleted action IDs (trees chopped, mushrooms eaten, etc.)
	data["depleted_action_ids"] = main.get("_depleted_action_ids").duplicate()
	# Dropped items in the world
	var dropped := []
	for d in main.get("_dropped_items"):
		var dcopy: Dictionary = main._current_torch_drop(d) if d.get("type") == "tool_torch" else d.duplicate()
		if dcopy.has("pos") and dcopy["pos"] is Vector3:
			dcopy["pos"] = [dcopy["pos"].x, dcopy["pos"].y, dcopy["pos"].z]
		dropped.append(dcopy)
	data["dropped_items"] = dropped
	# Legitimately cut trees (to filter out fake fell_tree_* from _deactivate_tree bug)
	data["legit_cut_trees"] = main.get("_legit_cut_trees").duplicate()
	# Built campfires
	var campfires := []
	for cf in main.get("_built_campfires"):
		var cfcopy: Dictionary = cf.duplicate()
		if cfcopy.has("pos") and cfcopy["pos"] is Vector3:
			cfcopy["pos"] = [cfcopy["pos"].x, cfcopy["pos"].y, cfcopy["pos"].z]
		campfires.append(cfcopy)
	data["built_campfires"] = campfires
	# Lit campfires
	var lit := []
	for lc in main.get("_lit_campfires"):
		var lccopy: Dictionary = lc.duplicate()
		if lccopy.has("pos") and lccopy["pos"] is Vector3:
			lccopy["pos"] = [lccopy["pos"].x, lccopy["pos"].y, lccopy["pos"].z]
		lit.append(lccopy)
	data["lit_campfires"] = lit
	# Built shelters
	var shelters := []
	for sh in shelter_state(main):
		var shcopy: Dictionary = sh.duplicate()
		if shcopy.has("pos") and shcopy["pos"] is Vector3:
			shcopy["pos"] = [shcopy["pos"].x, shcopy["pos"].y, shcopy["pos"].z]
		shelters.append(shcopy)
	data["built_shelters"] = shelters
	# Planted crops (position + real-time planting timestamp drive growth)
	var crops := []
	for c in main.get("_planted_crops"):
		var ccopy: Dictionary = c.duplicate()
		var now := Time.get_unix_time_from_system()
		var wa = main.world_actions_by_id.get(str(c.get("id", "")))
		if wa != null and is_instance_valid(wa):
			ccopy["crop_state"] = wa.action_state
			ccopy["growth"] = wa.growth
			ccopy["ready_unix"] = float(wa.get_meta("ready_unix", ccopy.get("ready_unix", 0.0)))
			ccopy["updated_unix"] = now
		else:
			GameConst.advance_crop(ccopy, now)
		ccopy["saved_unix"] = now
		if ccopy.has("pos") and ccopy["pos"] is Vector3:
			ccopy["pos"] = [ccopy["pos"].x, ccopy["pos"].y, ccopy["pos"].z]
		crops.append(ccopy)
	data["planted_crops"] = crops
	# Open doors — in single player, check door nodes directly
	var open_doors: Array = []
	var net_node = main.get_node_or_null("/root/NetworkManager")
	if net_node != null and net_node.is_dedicated_server:
		var door_states = main.get("_server_door_states")
		if door_states != null:
			for door_name in door_states.keys():
				if bool(door_states[door_name]):
					open_doors.append(door_name)
	else:
		for door in main.get_tree().get_nodes_in_group("doors"):
			if is_instance_valid(door) and "is_open" in door and door.is_open:
				open_doors.append(door.name)
	data["open_doors"] = open_doors
	# Torch fire positions (lit torches on ground)
	data["torch_fire_positions"] = []
	var tfp = main.get("torch_fire_positions")
	if tfp == null:
		tfp = []
	for pos in tfp:
		if pos is Vector3:
			data["torch_fire_positions"].append([pos.x, pos.y, pos.z])
	# Campfire fire timers (remaining time in ms, not absolute timestamp)
	var fire_timers = main.get("campfire_fire_timers")
	data["campfire_fire_timers"] = remaining_fire_times(fire_timers if fire_timers != null else {})
	# Fruit tree cooldowns — persist pick_fruit ready times
	var fruit_cd := {}
	var wabi = main.get("world_actions_by_id")
	if wabi != null:
		for action_id in wabi.keys():
			var action = wabi[action_id]
			if action != null and is_instance_valid(action) and action.action_type == "pick_fruit":
				var rt = action.get_meta("fruit_ready_time", 0.0)
				fruit_cd[action_id] = rt
	data["fruit_tree_cooldowns"] = fruit_cd
	# Fruit tree types — persist which fruit each tree produces
	var fruit_types := {}
	if wabi != null:
		for action_id in wabi.keys():
			var action = wabi[action_id]
			if action != null and is_instance_valid(action) and action.action_type == "pick_fruit":
				fruit_types[action_id] = str(action.get_meta("fruit_type_name", "Higo"))
	data["fruit_tree_types"] = fruit_types
	# Keep the position fallback for old readers, without scanning the entire
	# forest or recording the same cut twice when its action is still active.
	var cut_tree_positions := []
	for id in data.legit_cut_trees:
		if not main.is_action_depleted(id):
			continue
		var tree: Dictionary = main._tree_entry_for_action(id)
		var action = main.world_actions_by_id.get(id)
		if not tree.is_empty() or is_instance_valid(action):
			var pos: Vector3 = tree.pos if not tree.is_empty() else action.global_position
			cut_tree_positions.append([pos.x, pos.y, pos.z])
	data["cut_tree_positions"] = cut_tree_positions
	# Dead wildlife — persist corpses so they don't respawn alive
	var dead_wildlife := []
	for node in main.get_tree().get_nodes_in_group("wildlife"):
		if node == null or not is_instance_valid(node):
			continue
		if node.get("_is_dead") == true:
			dead_wildlife.append({
				"name": node.name,
				"type": node.get("animal_type"),
				"black": node.get("black_coat") == true,
				"pos": [node.global_position.x, node.global_position.y, node.global_position.z],
				"rot": node.rotation.y,
				"gutted": bool(node.get("_gutted")),
				"health": float(node.get("health")),
				"rot_timer": float(node.get("_rot_timer"))
			})
	data["dead_wildlife"] = dead_wildlife
	# Lobos domesticados — el vínculo con el jugador local sobrevive al save/load
	var tamed_wildlife := []
	for node in main.get_tree().get_nodes_in_group("wildlife"):
		if not is_instance_valid(node) or not node is WildlifeController:
			continue
		if node.animal_type != "wolf" or node.tamed_to.is_empty() or node._is_dead or node.is_puppet:
			continue
		if node._owner_dead_timer > 0.0 or (node._owner_node != null and is_instance_valid(node._owner_node) and bool(node._owner_node.get_meta("proxy_dead", false))):
			continue
		var stay_v = node.get("_stay_pos")
		var stay: Vector3 = stay_v if stay_v is Vector3 else node.global_position
		# Human boat seats are released across dedicated-server restarts.
		# Keep their wolves on the last safe shore too. A local save restores
		# the occupied boat and reattaches its named companion after loading.
		var saved_pos: Vector3 = node.global_position
		if is_instance_valid(node.riding_boat):
			saved_pos = node.riding_boat.companion_shore_position(node.riding_boat.return_position)
			stay = saved_pos
		tamed_wildlife.append({
			"name": node.name,
			"owner": str(node.get("tamed_to")),
			"black": node.black_coat,
			"owner_client_id": node._owner_client_id,
			"pos": [saved_pos.x, saved_pos.y, saved_pos.z],
			"mode": str(node.get("_follow_mode")),
			"stay_pos": [stay.x, stay.y, stay.z],
			"health": float(node.get("health")),
			"hunger": float(node.get("_wolf_hunger"))
		})
	data["tamed_wildlife"] = tamed_wildlife
	return data

static func apply_saved_player_data(player: Node, data: Dictionary) -> void:
	if player == null or not is_instance_valid(player) or data.is_empty():
		return
	# Prevent _recalculate_carry_capacity from dropping items during restore
	var prev_init = player.get("_initializing")
	player.set("_initializing", true)
	# Position
	var pos_arr = data.get("pos", [8.0, 0.4, 2.5])
	if pos_arr is Array and pos_arr.size() >= 3:
		player.global_position = SouthCaves.restored_position(Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2])))
	# TEMP TEST: also land on the lake shore when continuing a saved game.
	if "--debug-lake-spawn" in OS.get_cmdline_user_args():
		var dbg_main = player.get_tree().current_scene if player.is_inside_tree() else null
		if dbg_main != null and dbg_main.has_method("_apply_debug_lake_spawn"):
			dbg_main._apply_debug_lake_spawn()
		else:
			player.global_position = Vector3(257.0, 0.6, -267.5)
	# Rotation
	player.rotation.y = float(data.get("rot", 0.0))
	# Reset velocity
	player.velocity = Vector3.ZERO
	if "_is_falling_from_height" in player:
		player._is_falling_from_height = false
	if "_fall_height" in player:
		player._fall_height = 0.0
	if "_max_fall_height" in player:
		player._max_fall_height = 0.0
	if "is_jumping" in player:
		player.is_jumping = false
	if "_jump_velocity" in player:
		player._jump_velocity = 0.0
	# Stats
	if player.get("stats") != null:
		if data.has("stats") and player.stats.has_method("from_dict"):
			player.stats.from_dict(data["stats"])
		else:
			# Legacy fallback for older saves without full stats dict
			player.stats.health = float(data.get("health", 100.0))
			player.stats.hunger = float(data.get("hunger", 100.0))
			player.stats.thirst = float(data.get("thirst", 100.0))
			player.stats.survival_seconds = float(data.get("survival_seconds", 0.0))
			player.stats.changed.emit()
	# Inventory — filter out removed clothing items (migrated out of the game)
	# Records without an "inventory" key are bare (appearance-only) entries:
	# clearing would wipe the starting gear and leave the character without
	# clothes, so only replace the inventory when the field is present.
	var _removed_items := ["Chaqueta militar", "Chaqueta militar azul", "Chaqueta militar negra II"]
	var items_data = data.get("inventory", [])
	var held_index := int(data.get("held_index", -1))
	if data.has("inventory") and player.has_node("Inventory"):
		var inv = player.get_node("Inventory")
		if inv != null:
			# Preserve the selected copy when migrating away older clothes
			# before it. A name lookup alone may select a worn garment.
			if held_index >= 0 and held_index < items_data.size():
				var before: Array = items_data.slice(0, held_index)
				held_index -= before.filter(func(d): return not d is Dictionary or d.get("name") in _removed_items).size()
			items_data = items_data.filter(func(d): return d is Dictionary and d.get("name") not in _removed_items)
			inv.from_array(items_data, false)
	# Restore character appearance colors into GameSession so
	# _apply_character_colors picks them up correctly.
	# This must happen BEFORE equipping clothing so that clothing_color
	# from inventory items overrides the default top_color.
	var gsess: Node = Engine.get_main_loop().get_root().get_node_or_null("/root/GameSession")
	if gsess != null:
		if data.has("top_color"):
			gsess.selected_top_color = _str_to_color(str(data["top_color"]))
		if data.has("bottom_color"):
			gsess.selected_bottom_color = _str_to_color(str(data["bottom_color"]))
		if data.has("shoes_color"):
			gsess.selected_shoes_color = _str_to_color(str(data["shoes_color"]))
		if data.has("hair_color"):
			gsess.selected_hair_color = _str_to_color(str(data["hair_color"]))
		if data.has("skin_color"):
			gsess.selected_skin_color = _str_to_color(str(data["skin_color"]))
		if data.has("top_camo"):
			gsess.set_meta("top_camo", bool(data["top_camo"]))
		if data.has("bottom_camo"):
			gsess.set_meta("bottom_camo", bool(data["bottom_camo"]))
		if data.has("hair_style"):
			gsess.set_meta("hair_style", str(data["hair_style"]))
		elif data.has("char_name"):
			gsess.set_meta("hair_style", preload("res://scripts/CharacterGrooming.gd").style_for(str(data["char_name"])))
	# Re-apply character colors on the player model BEFORE equipping saved clothing
	if player.has_method("_apply_character_colors"):
		player._apply_character_colors()
	# Restore equipped clothing — filter out removed items from save migration
	var equipped_clothing := str(data.get("equipped_clothing", ""))
	if not equipped_clothing.is_empty():
		var _filtered_slots: Array = []
		for _s in equipped_clothing.split(","):
			var _sn := str(_s).strip_edges()
			if not _sn.is_empty() and _sn not in _removed_items:
				_filtered_slots.append(_sn)
		equipped_clothing = ",".join(_filtered_slots)
	if not equipped_clothing.is_empty():
		if "_equipped_slots" in player:
			var old_slots: Dictionary = player._equipped_slots.duplicate()
			player._equipped_slots.clear()
			for old_item in old_slots.values():
				var oitem := str(old_item)
				if not oitem.is_empty():
					player.unequip_clothing(oitem)
		for default_item in ["Camiseta", "Pantalones", "Zapatillas"]:
			player.unequip_clothing(default_item)
		var slots := equipped_clothing.split(",")
		for slot_name in slots:
			if not slot_name.is_empty():
				player.restore_worn_clothing(slot_name, "", items_data, held_index)
	# Restore equipped backpack
	if player.has_method("has_headlamp_equipped") and player.has_headlamp_equipped():
		player._ensure_flashlight_node()
		player.flashlight.visible = bool(data.get("headlamp_on", false))
		player._sync_headlamp_light_pose()
	var equipped_backpack := str(data.get("equipped_backpack", ""))
	if not equipped_backpack.is_empty() and player.has_method("equip_backpack"):
		player.equip_backpack(equipped_backpack)
	# Restore items carried on the back — they are not part of the inventory list
	var back_items = data.get("back_items", [])
	if back_items is Array and "_stored_back_items" in player:
		for slot in range(mini(back_items.size(), player._stored_back_items.size())):
			var entry = back_items[slot]
			if entry is Dictionary and not str(entry.get("name", "")).is_empty():
				player._stored_back_items[slot] = entry.duplicate(true)
				if player.has_method("_build_stored_back_visual"):
					player._build_stored_back_visual(slot)
			else:
				player._stored_back_items[slot] = null
	# Restore only an explicitly saved held item, including empty hands.
	var ammo: Dictionary = data.get("rifle_ammo", {})
	player.restore_shotgun_ammo(ammo)
	player._rifle_ammo_initialized = bool(ammo.get("initialized", false))
	player._rifle_magazine = clampi(int(ammo.get("magazine", 0)), 0, player.RIFLE_MAG_SIZE)
	player._rifle_reserve_ammo = maxi(0, int(ammo.get("reserve", 0)))
	player._m4_ammo_initialized = bool(ammo.get("m4_initialized", false))
	player._m4_magazine = clampi(int(ammo.get("m4_magazine", 0)), 0, player.M4_MAG_SIZE)
	player._m4_reserve_ammo = maxi(0, int(ammo.get("m4_reserve", 0)))
	var held_item_data = data.get("held_item_data", {})
	if not held_item_data is Dictionary:
		held_item_data = {}
	player.restore_held_item(str(data.get("held_item", "")), held_index, held_item_data)
	# Only resume sleep on known, traversable cave floors or fixed cots.
	# Legacy shelters may no longer be there at load time.
	player.is_sleeping = false
	player.is_sitting = bool(data.get("sitting", false))
	player.is_prone = bool(data.get("prone", false))
	player.is_crouching = bool(data.get("crouching", false))
	if bool(data.get("sleeping", false)):
		var pos: Vector3 = player.global_position
		if SouthCaves.inside(pos):
			player.start_sleep(pos, SouthCaves.on_cot(pos))
		elif BedInteractable.fixed_at(player, pos) != null:
			player.start_sleep(pos, true)
	# Restore _initializing flag
	player.set("_initializing", prev_init)

static func restore_saved_structures(main: Node, data: Dictionary) -> void:
	# This is also the dedicated server's restore path, after site registration.
	if is_instance_valid(main.get("war_damage")) and data.get("war_damage") is Dictionary:
		main.war_damage.restore_state(data.war_damage)
	if is_instance_valid(main.get("construction")) and data.has("construction"):
		main.construction.restore_state(data.construction)
	main._restore_structures(data.get("built_campfires", []), data.get("lit_campfires", []),
		data.get("built_shelters", []), data.get("campfire_fire_timers", {}))
	# A resident's inventory belongs in the save, never in a joining peer's
	# public chest snapshot. Restore both from the same transaction.
	if data.get("cave_residents") is Dictionary and main.get("survivor_bot_mgr") is SurvivorBotManager:
		main.survivor_bot_mgr.restore_cave_residents(data.cave_residents)

static func apply_saved_world_data(main: Node, data: Dictionary) -> void:
	if data.is_empty():
		return
	if data.has("mushroom_regrow"):
		var cycles := decode_regrowth(data.mushroom_regrow)
		for id in cycles:
			# Generation has already corrected old positions against the new
			# terrain. The second phase of loading must not undo that work.
			if main._mushroom_regrow.has(id):
				cycles[id].pos = main._mushroom_regrow[id].pos
			elif is_instance_valid(main.world_actions_by_id.get(id)):
				cycles[id].pos = main.world_actions_by_id[id].global_position
		main._mushroom_regrow = cycles
	if data.has("tree_regrow"):
		main._tree_regrow = decode_regrowth(data.tree_regrow)
		for id in main._tree_regrow:
			var tree: Dictionary = main._tree_entry_for_action(id)
			if not tree.is_empty():
				main._tree_regrow[id].pos = tree.pos
	# Depleted action IDs — remove from world
	var depleted = data.get("depleted_action_ids", [])
	var legit_cut: Array = data.get("legit_cut_trees", [])
	# Restore legit cut trees list
	for tree_id in legit_cut:
		if not main._legit_cut_trees.has(tree_id):
			main._legit_cut_trees.append(tree_id)
	for action_id in depleted:
		# Skip fake fell_tree_* IDs (from _deactivate_tree bug)
		if str(action_id).begins_with("fell_tree_") and not legit_cut.has(action_id):
			continue
		if SouthCaves.prepared_fire(action_id):
			main._net_item_picked_up(action_id)
			continue
		if main.world_actions_by_id.has(action_id):
			var action = main.world_actions_by_id[action_id]
			if main.has_method("_hide_action_visual"):
				main._hide_action_visual(action)
			action.mark_depleted()
			main.world_actions_by_id.erase(action_id)
		if not main.is_action_depleted(action_id):
			main._depleted_action_ids.append(action_id)
	# Fallback: use saved cut tree positions to hide any trees that weren't caught by ID matching
	var cut_positions = data.get("cut_tree_positions", [])
	for pos_arr in cut_positions:
		if pos_arr is Array and pos_arr.size() >= 3:
			var cpos := Vector3(float(pos_arr[0]), float(pos_arr[1]), float(pos_arr[2]))
			if main.has_method("_restore_cut_tree_position"):
				main._restore_cut_tree_position(cpos)
	main._restore_pickup_snapshot(data.get("dropped_items", []), true)
	restore_saved_structures(main, data)
	# Planted crops — growth derives from the stored unix timestamp, so crops
	# planted before the save resume at the correct stage (offline growth).
	var saved_crops = data.get("planted_crops", [])
	for c in saved_crops:
		var c_id := str(c.get("id", ""))
		if c_id.is_empty() or main.is_action_depleted(c_id):
			continue
		var cpos_raw = c.get("pos", [0.0, 0.0, 0.0])
		var cpos: Vector3
		if cpos_raw is Array:
			cpos = Vector3(float(cpos_raw[0]), float(cpos_raw[1]), float(cpos_raw[2]))
		else:
			cpos = cpos_raw
		if main.has_method("_plant_crop"):
			# Legacy local saves already include growth up to saved_unix.
			var plot: Dictionary = c.duplicate()
			if plot.has("saved_unix"):
				plot.updated_unix = plot.saved_unix
			GameConst.advance_crop(plot, Time.get_unix_time_from_system())
			main._plant_crop(cpos, plot.crop_state, float(plot.get("growth", 0.0)), c_id,
				float(plot.get("watered_until", 0.0)), plot.ready_unix)
	# Open doors
	var open_doors = data.get("open_doors", [])
	main._pending_open_doors = open_doors.duplicate()
	if main.has_method("_apply_pending_doors"):
		main._apply_pending_doors()
	# Dead wildlife — mark existing animals as dead or skip respawn
	var dead_wl = data.get("dead_wildlife", [])
	for dw in dead_wl:
		var dw_name := str(dw.get("name", ""))
		var dw_type := str(dw.get("type", "wolf"))
		var dw_gutted := bool(dw.get("gutted", false))
		var dw_pos_raw = dw.get("pos", [0.0, 0.0, 0.0])
		var dw_pos: Vector3
		if dw_pos_raw is Array:
			dw_pos = Vector3(float(dw_pos_raw[0]), float(dw_pos_raw[1]), float(dw_pos_raw[2]))
		else:
			dw_pos = dw_pos_raw
		var dw_rot := float(dw.get("rot", 0.0))
		# Find the animal by name in the current scene
		var found := false
		for node in main.get_tree().get_nodes_in_group("wildlife"):
			if node == null or not is_instance_valid(node):
				continue
			if node.name == dw_name:
				node.set("_is_dead", true)
				if node.has_method("set_black_coat"):
					node.set_black_coat(bool(dw.get("black", false)))
				node.set("_gutted", dw_gutted)
				node.set("health", 0.0)
				node.set("_rot_timer", float(dw.get("rot_timer", 300.0)))
				node.global_position = dw_pos
				node.rotation.y = dw_rot
				if node.has_method("_lie_corpse_flat"):
					node._lie_corpse_flat()
				found = true
				break
		if not found:
			# Store for post-wildlife-creation application
			if "_pending_dead_wildlife" not in main:
				main._pending_dead_wildlife = []
			main._pending_dead_wildlife.append(dw)
	# Lobos domesticados — restaurar vínculo tras la carga
	var tamed_wl = data.get("tamed_wildlife", [])
	for tw in tamed_wl:
		var tw_name := str(tw.get("name", ""))
		var tw_found := false
		for node in main.get_tree().get_nodes_in_group("wildlife"):
			if node == null or not is_instance_valid(node):
				continue
			if node.name == tw_name:
				_apply_tamed_wildlife_entry(node, tw)
				tw_found = true
				break
		if not tw_found:
			if "_pending_tamed_wildlife" not in main:
				main._pending_tamed_wildlife = []
			main._pending_tamed_wildlife.append(tw)

static func _apply_tamed_wildlife_entry(node: Node, tw: Dictionary) -> void:
	if not is_instance_valid(node) or not node is WildlifeController or node.animal_type != "wolf" or node._is_dead or node.is_puppet:
		return
	node._owner_node = null
	node._owner_client_id = str(tw.get("owner_client_id", ""))
	var tw_pos_raw = tw.get("pos", null)
	if tw_pos_raw is Array and tw_pos_raw.size() >= 3:
		node.global_position = Vector3(float(tw_pos_raw[0]), float(tw_pos_raw[1]), float(tw_pos_raw[2]))
	node.set("tamed_to", str(tw.get("owner", "local")))
	node.join_pack(null)
	node.set_black_coat(bool(tw.get("black", false)))
	node.set("_follow_mode", str(tw.get("mode", "follow")))
	var tw_stay_raw = tw.get("stay_pos", null)
	if tw_stay_raw is Array and tw_stay_raw.size() >= 3:
		node.set("_stay_pos", Vector3(float(tw_stay_raw[0]), float(tw_stay_raw[1]), float(tw_stay_raw[2])))
	if tw.has("health"):
		node.set("health", float(tw["health"]))
	if tw.has("hunger"):
		node.set("_wolf_hunger", float(tw["hunger"]))
	node.set("_state", "follow" if str(tw.get("mode", "follow")) == "follow" else "guard")

static func _color_to_str(c: Color) -> String:
	return "%.4f,%.4f,%.4f" % [c.r, c.g, c.b]

static func _str_to_color(s: String) -> Color:
	if s.is_empty():
		return Color(0, 0, 0, 0)
	var parts := s.split(",")
	if parts.size() < 3:
		return Color(0, 0, 0, 0)
	return Color(float(parts[0]), float(parts[1]), float(parts[2]))
