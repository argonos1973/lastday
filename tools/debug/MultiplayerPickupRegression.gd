extends SceneTree

const Caves = preload("res://scripts/SouthCaves.gd")
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Optics = preload("res://scripts/FieldOptics.gd")
const West = preload("res://scripts/WestTerrain.gd")

class TestMain extends "res://scripts/Main.gd":
	var at_hand_commit := {}
	var splashes: Array[Vector3] = []

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass
	func _play_water_drop_effect(pos: Vector3, _shot := Vector3.ZERO) -> void:
		if not net.is_dedicated_server:
			splashes.append(pos)
	func _save_world_change_silent() -> void:
		# Snapshot before sending the receipt, not after the client syncs.
		if net != null and net.is_host and at_hand_commit.is_empty() and is_action_depleted(Optics.PICKUP_PREFIX + "race"):
			at_hand_commit = JSON.parse_string(JSON.stringify(_collect_server_players()))
	func _commit_pickup(action, hide_visual := true) -> void:
		# WorldAction.mark_depleted registers with current_scene. Don't let a
		# local pickup deplete the host's copy before its RPC gets there.
		var previous := get_tree().current_scene
		get_tree().current_scene = self
		super(action, hide_visual)
		get_tree().current_scene = previous

class ProbeNet extends "res://scripts/NetworkManager.gd":
	var replies: Dictionary = {}
	var gifts: Array = []
	var messages: Array = []
	var client_world: Node

	func _dispatch_regrowth_event(method: String, args: Array) -> void:
		# Each in-process peer has its own game scene, while SceneTree has one.
		if not is_instance_valid(client_world):
			return
		var previous := get_tree().current_scene
		get_tree().current_scene = client_world
		super(method, args)
		get_tree().current_scene = previous

	func _on_connected_to_server() -> void:
		is_connected = true
		chat_message_received.connect(func(sender, _name, text, _target, _recipient, _group):
			messages.append({"sender": sender, "text": text}))
		var id := multiplayer.get_unique_id()
		players[id] = {"name":"Probe", "ready":true}
		_register_player.rpc_id(1, id, "Probe", client_id, _join_password)
	@rpc("authority", "reliable")
	func pickup_claim_result(id: String, accepted: bool, meal_ticket := 0) -> void:
		if meal_ticket == 0:
			replies[id] = accepted
		if is_instance_valid(client_world):
			var previous := get_tree().current_scene
			get_tree().current_scene = client_world
			super(id, accepted, meal_ticket)
			get_tree().current_scene = previous
	@rpc("authority", "reliable")
	func backpack_give(data: Dictionary) -> void:
		gifts.append(data)
		if is_instance_valid(client_world) and is_instance_valid(client_world.player):
			client_world._net_backpack_give(data)
	@rpc("any_peer", "reliable")
	func world_action_completed(id: String, spawns: Array, extra: String, pos: Vector3) -> void:
		if not is_instance_valid(client_world):
			return
		var previous := get_tree().current_scene
		get_tree().current_scene = client_world
		super(id, spawns, extra, pos)
		get_tree().current_scene = previous

class NightBots extends "res://scripts/SurvivorBotManager.gd":
	func _is_world_night() -> bool: return true

# An activated action and a distant, unactivated tree must both disappear.
func tree_fixture(world: Node3D, active: bool) -> MultiMesh:
	var pos := Vector3(60, 0, 60)
	var entry := {"id":987654,"pos":pos,"visual_name":""}
	world._tree_entries_by_id[987654] = entry
	world._tree_grid[Vector2i.ZERO] = [entry]
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = CylinderMesh.new()
	mm.instance_count = 1
	var transform := Transform3D(Basis.IDENTITY, pos)
	mm.set_instance_transform(0, transform)
	var visual := MultiMeshInstance3D.new()
	visual.multimesh = mm
	world.add_child(visual)
	world._tree_mm_slots[world._tree_mm_slot_key(pos)] = [[mm, 0, transform]]
	if world.net == null or not world.net.is_dedicated_server:
		var viewer := Node3D.new()
		world.add_child(viewer)
		viewer.position = pos
		world.player = viewer
		world._create_forest_collision([pos])
		world._update_forest_collision(true)
	if active:
		var action := WorldAction.new()
		action.action_id = "fell_tree_987654"
		action.action_type = "fell_tree"
		action.position = pos
		world.add_child(action)
		world.world_actions_by_id[action.action_id] = action
	return mm

func check_bot_tree_chain(main, a: ProbeNet, b: ProbeNet) -> void:
	var old_dedicated: bool = main.net.is_dedicated_server
	main.net.is_dedicated_server = true
	var clients: Array = []
	var meshes: Array = []
	for peer in [a, b]:
		var view := TestMain.new()
		root.add_child(view)
		view.net = peer
		view._world_resources_ready = true
		peer.client_world = view
		clients.append(view)
		meshes.append(tree_fixture(view, peer == a))
	tree_fixture(main, true)
	var manager := NightBots.new()
	main.add_child(manager)
	manager.set_process(false)
	manager.world = main
	var proxy := Node3D.new()
	main.add_child(proxy)
	main.server_proxies[901] = proxy
	proxy.position = Vector3(60, 0, 60)
	proxy.set_meta("saved_inventory", [
		{"name":"Hacha","type":"tool_axe","quantity":1,"weight":1.4,"durability":80.0},
		{"name":"Palo","type":"resource","quantity":1,"weight":0.3}])
	var bot := {"proxy":proxy,"bot_id":901,"clothing":"","backpack":"Mochila militar",
		"torch_lit":false,"held_item":"Hacha","campfire_id":"","campfire_pos":Vector3.INF,
		"shelter_id":"","hunger":80.0,"thirst":80.0,"health":100.0,"_mem":{}}
	manager._bot_fell_tree_complete(bot, {"id":"fell_tree_987654","pos":proxy.position})
	await create_timer(0.3).timeout
	var tree_ray := PhysicsRayQueryParameters3D.create(Vector3(58,3,60), Vector3(62,3,60), 1)
	check(main.get_world_3d().direct_space_state.intersect_ray(tree_ray).is_empty(), "felling removes the grouped forest trunk collision above the stump")
	for view in clients:
		view.player.position = Vector3(450,0,450)
		view._update_forest_collision(true)
		view.player.position = Vector3(60,0,60)
		view._update_forest_collision(true)
	await physics_frame
	await physics_frame
	check(main.get_world_3d().direct_space_state.intersect_ray(tree_ray).is_empty(), "returning to the forest does not recreate the felled trunk collision")
	check(clients.all(func(view): return view.raycast_distant_props(tree_ray.from, tree_ray.to).is_empty()),
		"analytical projectile rays also ignore the cut trunk")
	var logs: Array = main._dropped_items.filter(func(e): return str(e.id).begins_with("pickup_Tronco_fell_tree_987654_"))
	check(logs.size() == 4 and manager._bot_item_count(proxy, "Tronco") == 0,
		"bot felling creates four distinct world logs, never direct inventory grants")
	check(main._legit_cut_trees.has("fell_tree_987654"), "server records a legitimate cut for persistence")
	check(not manager._bot_build_and_light_campfire(bot, Vector3(65,0,60)),
		"felled tree alone cannot pay for a campfire before pickup")
	for i in clients.size():
		var view = clients[i]
		check(view._hidden_tree_transforms.has(Vector3(60,0,60)) and view._cut_remains_positions.size() == 1,
			"real peer %d hides the standing tree and creates visible stump/log remains" % i)
		check(logs.all(func(e): return view.world_actions_by_id.has(e.id)),
			"real peer %d receives all four log pickups" % i)
		if DisplayServer.get_name() != "headless":
			check(meshes[i].get_instance_transform(0).basis.get_scale().length() < 0.001,
				"GPU tree instance is hidden for peer %d" % i)
	# The existing reach/rise must finish before either log enters inventory.
	# A broken/lost axe after chopping must not block picking up the logs.
	proxy.set_meta("saved_inventory", [{"name":"Palo","type":"resource","quantity":1,"weight":0.3}])
	for entry in logs.slice(0, 2):
		proxy.global_position = manager._loot_entry_pos(entry)
		var before: int = manager._bot_item_count(proxy, "Tronco")
		bot["_s_loot"] = entry
		manager._bot_prepare_night_supplies(bot, 0.7)
		check(manager._bot_item_count(proxy, "Tronco") == before, "pickup cannot grant a log before the gesture finishes")
		manager._bot_prepare_night_supplies(bot, 0.8)
		check(manager._bot_item_count(proxy, "Tronco") == before + 1, "completed ground gesture acquires one real log")
	await create_timer(0.3).timeout
	check(clients.all(func(view): return not view.world_actions_by_id.has(logs[0].id) and not view.world_actions_by_id.has(logs[1].id)),
		"both peers remove the two collected logs")
	var saved := SaveGameHooks.collect_world_data(main)
	var restored := TestMain.new()
	root.add_child(restored)
	tree_fixture(restored, true)
	SaveGameHooks.apply_saved_world_data(restored, JSON.parse_string(JSON.stringify(saved)))
	check(restored._depleted_action_ids.has("fell_tree_987654") and restored._cut_remains_positions.size() == 1,
		"save/load retains the cut tree and visible remains")
	check(restored.world_actions_by_id.has(logs[2].id) and not restored.world_actions_by_id.has(logs[0].id),
		"save/load restores only uncollected logs")
	check(absf(float(restored._tree_regrow.fell_tree_987654.until)-float(main._tree_regrow.fell_tree_987654.until)) < .001,
		"save/load preserves the authoritative tree growth deadline")
	var late := TestMain.new()
	root.add_child(late)
	tree_fixture(late, true)
	late._net_sync_world_state(main._depleted_action_ids.duplicate(), main._dropped_items.duplicate(true), [], [], [], [], [], main._resource_regrowth_state())
	check(late._hidden_tree_transforms.has(Vector3(60,0,60)) and late._cut_remains_positions.size() == 1 and late.world_actions_by_id.has(logs[3].id),
		"late world sync hides an activated tree and restores remaining logs")
	check(absf(float(late._tree_regrow.fell_tree_987654.until)-float(main._tree_regrow.fell_tree_987654.until)) < .001,
		"a late join receives the same growth cycle")
	check(manager._bot_build_and_light_campfire(bot, Vector3(63,0,60)),
		"two acquired logs and one stick build the real campfire")
	check(manager._bot_item_count(proxy, "Tronco") == 0 and manager._bot_item_count(proxy, "Palo") == 0,
		"real campfire consumes exactly the acquired materials")
	check(not manager._ensure_bot_campfire_lit(bot, 20.0), "real world refuses bot ignition without matches or extra sticks")
	proxy.set_meta("saved_inventory", [{"name":"Cerillas","type":"tool_matches","quantity":1,"durability":2.0}])
	manager._ensure_bot_campfire_lit(bot, 1.4)
	check(not main.world_actions_by_id[bot.campfire_id].get_meta("lit", false), "real fire stays unlit until the timer finishes")
	manager._ensure_bot_campfire_lit(bot, 0.11)
	# Drain reliable RPCs before returning to the unrelated pickup cases.
	await create_timer(0.2).timeout
	check(clients.all(func(view): return view.world_actions_by_id.has(bot.campfire_id) and view.world_actions_by_id[bot.campfire_id].get_meta("lit", false)),
		"both real clients receive the completed campfire ignition")
	clients[1]._world_resources_ready = false
	main._extinguish_fires_in_rain(8.0)
	check(await wait_for(func(): return clients[0]._lit_campfires.is_empty() and b._buffered_regrowth_events.size() == 1),
		"one server rain decision reaches a playing and a loading client")
	check(not clients[1]._lit_campfires.is_empty() and main._net_campfire_lit(bot.campfire_id, "relit", bot.campfire_pos),
		"only the loading client still sees the old flame")
	main.net.campfire_lit.rpc(bot.campfire_id, "relit", bot.campfire_pos)
	check(await wait_for(func(): return clients[0].campfire_fire_timers.has("relit") and b._buffered_regrowth_events.size() == 2),
		"reignition follows rain on the same reliable channel")
	clients[1]._world_resources_ready = true
	b.flush_regrowth_events(clients[1])
	check(clients.all(func(view): return view.campfire_fire_timers.keys() == ["relit"] and view.campfire_positions.size() == 1),
		"the original fire cannot keep heating after the queued relight")
	main.campfire_fire_timers.relit = 0
	main._tick_campfire_fires()
	var pit_gone := func(view): return view.campfire_positions.is_empty() and not view.world_actions_by_id.has(bot.campfire_id)
	check(await wait_for(func(): return clients.all(pit_gone)), "burnout removes the pit on both peers")
	await check_resource_regrowth(main, a, b, clients)
	await check_chat_delivery(main, manager, a, b, clients)
	await check_player_tree_cut(main, a, b)
	for peer in [a, b]:
		peer.client_world = null
	for view in clients:
		view.free()
	restored.free()
	late.free()
	main.server_proxies.erase(901)
	proxy.free()
	manager.free()
	main.net.is_dedicated_server = old_dedicated

func check_player_tree_cut(main: TestMain, cutter: ProbeNet, loading: ProbeNet) -> void:
	# The bot's tree has regrown; the remaining logs from its first harvest are still there.
	var id := "fell_tree_987654"
	var pos: Vector3 = main._tree_entry_for_action(id).pos
	var client: TestMain = cutter.client_world
	var observer: TestMain = loading.client_world
	var peer := cutter.get_my_id()
	var proxy := Node3D.new()
	main.add_child(proxy)
	main.server_proxies[peer] = proxy
	proxy.position = pos + Vector3.RIGHT
	var actor := Fixtures.TestPlayer.new()
	client.add_child(actor)
	client.player = actor
	actor.position = proxy.position
	var action: WorldAction = client._create_world_action(id, "fell_tree", "Arbol", pos, Vector3.ONE, Color.WHITE, false, false)
	var before := main._dropped_items.size()
	check(await client._acquire_world_pickup(action, actor) and not await client._finish_tool_harvest(action)
		and not main.is_action_depleted(id), "an empty hand cannot complete a tree claim")
	client._release_world_pickup(action, id)
	actor.inventory.add_item(Item.create("Hacha", "tool_axe", 1.2))
	actor.equip_item_by_name("Hacha")
	observer._world_resources_ready = false
	await client.handle_world_action(action, actor)
	var logs := main._dropped_items.slice(before)
	var saved: Array = proxy.get_meta("saved_inventory", [])
	check(logs.size() == 4 and action.depleted and logs.all(func(drop): return client.world_actions_by_id.has(drop.id))
		and saved.size() == 1 and saved[0].durability == actor.get_held_item().durability and saved[0].durability < 100,
		"real axe action confirms four new pickups and identical wear before the next inventory sync")
	check(await wait_for(func(): return loading._buffered_regrowth_events.size() == 2 and not main._pickup_claims.has(id))
		and not observer.is_action_depleted(id), "the loading peer queues the deadline and the confirmed harvest")
	observer._world_resources_ready = true
	loading.flush_regrowth_events(observer)
	check(observer.is_action_depleted(id) and logs.all(func(drop): return observer.world_actions_by_id.has(drop.id))
		and absf(float(observer._tree_regrow[id].until) - float(main._tree_regrow[id].until)) < .001,
		"an unactivated sector receives the same logs and growth deadline after loading")
	main.server_proxies.erase(peer)
	proxy.free()

func check_chat_delivery(main, manager: SurvivorBotManager, a: ProbeNet, b: ProbeNet, clients: Array) -> void:
	var id := a.multiplayer.get_unique_id()
	var human := Node3D.new()
	main.add_child(human)
	main.server_proxies[id] = human
	main.survivor_bot_mgr = manager
	manager._spawn_bot(manager.BOT_CONFIGS[1])
	var donor: Dictionary = manager.bots[902]
	donor.team_leader_id = id
	donor.proxy.global_position = Vector3(100, 0.4, 100)
	human.global_position = donor.proxy.global_position + Vector3.RIGHT * 3.0
	donor.proxy.set_meta("saved_inventory", [{"name":"Botella de agua llena", "type":"water", "quantity":2, "use_value":35.0}])
	var before: int = main._dropped_items.size()
	a.send_chat_message.rpc_id(1, "Do you have water?", 902, "")
	await wait_for(func(): return a.messages.size() >= 2)
	check(a.messages.size() == 2 and a.messages[1].sender == 902 and "2" in a.messages[1].text and b.messages.is_empty()
		and main._dropped_items.size() == before and manager._bot_drink_count(donor.proxy) == 2,
		"asking about stock answers privately without creating a world pickup")
	a.messages.clear()
	a.send_chat_message.rpc_id(1, "Dame agua", 902, "")
	await wait_for(func(): return a.messages.size() >= 2)
	check(a.messages.size() == 2 and a.messages[0].sender == id and a.messages[1].sender == 902 and b.messages.is_empty(),
		"the request and reply arrive once, in order, only in the requester's DM")
	check(main._dropped_items.size() == before + 1 and manager._bot_drink_count(donor.proxy) == 1,
		"a chat delivery moves just one bottle from the stack to the world")
	if main._dropped_items.size() > before:
		var drop: Dictionary = main._dropped_items.back()
		check(await wait_for(func(): return clients.all(func(view): return view.world_actions_by_id.has(drop.id))),
			"both connected clients see the same collectible without rejoining")
		check(manager._find_nearby_valuable_loot(donor, 4.0).is_empty() and main._claim_world_pickup(drop.id, id),
			"the recipient can collect the bottle before the donor takes it back")
		b.release_pickup_claim.rpc_id(1, drop.id)
		b.request_pickup_claim.rpc_id(1, drop.id)
		await wait_for(func(): return b.replies.has(drop.id))
		check(b.replies.get(drop.id) == false and main._pickup_claims.get(drop.id) == id,
			"another client cannot release or take over the chat delivery")
		a.release_pickup_claim.rpc_id(1, drop.id)
		check(await wait_for(func(): return not main._pickup_claims.has(drop.id)), "the recipient may release the delivery")
	donor.proxy.set_meta("saved_inventory", [{"name":"Lata de judias abierta", "type":"food", "quantity":1,
		"weight":0.2, "use_value":12.0, "durability":2.0, "max_durability":10.0, "spoilage":0.4}])
	a.send_chat_message.rpc_id(1, "Dame comida", 902, "")
	await wait_for(func(): return a.messages.size() >= 4)
	var tin: Dictionary = main._dropped_items.back()
	var preserved := func(view) -> bool:
		var action = view.world_actions_by_id.get(tin.id)
		return is_instance_valid(action) and action.get_meta("item_durability", 0.0) == 2.0 \
			and action.get_meta("item_max_durability", 0.0) == 10.0 and is_equal_approx(action.get_meta("item_spoilage", 0.0), 0.4)
	check(tin.get("type") == "food" and await wait_for(func(): return clients.all(preserved)),
		"both clients receive the actual remaining portions and spoilage")
	main.server_proxies.erase(id)
	main.server_proxies.erase(902)
	main.net.players.erase(902)
	main.survivor_bot_mgr = null
	donor.proxy.free()
	human.free()

func wait_for(predicate: Callable, timeout_msec := 3000) -> bool:
	var deadline := Time.get_ticks_msec() + timeout_msec
	while Time.get_ticks_msec() < deadline:
		if predicate.call():
			return true
		await process_frame
	return bool(predicate.call())

func check_resource_regrowth(main, a: ProbeNet, b: ProbeNet, clients: Array) -> void:
	var id := "fell_tree_987654"
	var now := Time.get_unix_time_from_system()
	var cycle: Dictionary = main._tree_regrow[id]
	cycle.started = now-36*3600.0
	cycle.until = now+36*3600.0
	clients[1]._world_resources_ready = false
	clients[0]._regrowth_clock_offset = 86400.0
	main.net.resource_regrowth_started.rpc(id, Vector3(60,0,60), cycle.started, cycle.until, now)
	check(await wait_for(func(): return (absf(float(clients[0]._tree_regrow[id].started)-float(cycle.started)) < .001
		and b._buffered_regrowth_events.size() == 1)), "growth deadlines reach live peers and buffer during loading")
	check(absf(clients[0]._regrowth_clock_offset) < 1.0,
		"server time corrects a client's skewed growth clock")
	main.TreeRegrowth.tick(main, float(cycle.until)+1.0, true)
	check(await wait_for(func(): return not clients[0].is_action_depleted(id) and b._buffered_regrowth_events.size() == 2),
		"authoritative maturity travels through the real multiplayer transport")
	check(clients[1].is_action_depleted(id), "loading peer waits until its snapshot is applied")
	clients[1]._world_resources_ready = true
	current_scene = clients[1]
	b.flush_regrowth_events(clients[1])
	current_scene = main
	check(not clients[1].is_action_depleted(id) and clients[1]._tree_regrow.is_empty(),
		"buffered growth and maturity replay in order after loading")
	var mushroom := "mushroom_888"
	var pos := Vector3(67,0,60)
	for view in clients:
		view._create_mushroom_pickup(mushroom, pos)
	main._create_mushroom_pickup(mushroom, pos)
	clients[1]._world_resources_ready = false
	main._net_item_picked_up(mushroom)
	var first_until: float = main._mushroom_regrow[mushroom].until
	main._mushroom_regrow[mushroom].until = now-1.0
	main._check_mushroom_regrow()
	main._net_item_picked_up(mushroom)
	check(await wait_for(func(): return b._buffered_regrowth_events.size() == 3),
		"mushroom pickup, respawn, and pickup queue in network order")
	clients[1]._world_resources_ready = true
	current_scene = clients[1]
	b.flush_regrowth_events(clients[1])
	current_scene = main
	check(clients[1].is_action_depleted(mushroom) and not clients[1].world_actions_by_id.has(mushroom)
		and float(clients[1]._mushroom_regrow[mushroom].until) >= first_until,
		"loading cannot resurrect a mushroom that another player picked again")

class Actor extends Node3D:
	signal notice(message: String)
	var _interact_busy := false
	var _action_serial := 0
	var inventory := Inventory.new()
	var stats := SurvivalStats.new()
	func _init() -> void:
		add_child(inventory)
		add_child(stats)
	func _mark_action_started() -> int:
		_action_serial += 1
		return _action_serial

class Farmer extends Actor:
	var bottle: Item = Item.create("Botella de agua llena", "water", .5, 1, 45.0)
	func get_held_item() -> Item:
		return bottle

func _pile(world: TestMain, id: String) -> WorldAction:
	var pile = world._create_world_action(id, "eat_food", "Higo", Vector3(0, 0, -.7), Vector3.ONE, Color.WHITE, false)
	pile.set_meta("item_name", "Higo")
	pile.set_meta("item_type", "food")
	pile.set_meta("item_quantity", 2)
	pile.set_meta("item_use_value", 12.0)
	world._dropped_items.append({"id":id, "name":"Higo", "type":"food", "qty":2, "weight":.1,
		"use":12.0, "pos":pile.position, "static_loot":true})
	return pile

func check_meals(main: TestMain, a: ProbeNet, b: ProbeNet, eater: Actor) -> void:
	var client: TestMain = a.client_world
	var observer := TestMain.new()
	root.add_child(observer)
	b.client_world = observer
	observer.net = b
	client._world_resources_ready = true
	observer._world_resources_ready = true
	var other := Actor.new()
	observer.add_child(other)
	eater.stats.hunger = 20.0
	other.stats.hunger = 40.0
	var aid := a.multiplayer.get_unique_id()
	var bid := b.multiplayer.get_unique_id()
	var proxy: Node3D = main.server_proxies[aid]
	var before: Array = proxy.get_meta("saved_inventory").duplicate(true)
	var id := "house_loot_figs"
	var pile := _pile(main, id)
	var local := _pile(client, id)
	var remote := _pile(observer, id)
	proxy.position.x = 40
	check(not main._claim_world_pickup(id, aid), "known static food is subject to server reach")
	proxy.position.x = 0
	check(main._claim_world_pickup(id, aid), "nearby player can reserve static food")
	check(not main._apply_ground_craft_state(id, 1, 100, bid), "another player cannot change a reserved stack")
	await client.handle_world_action_eat(local, eater)
	check(await wait_for(func(): return remote.get_meta("item_quantity") == 1 and not main._pickup_claims.has(id)),
		"first portion reaches the other player and releases its claim")
	check(pile.get_meta("item_quantity") == 1 and local.get_meta("item_quantity") == 1 and eater.stats.hunger == 32.0,
		"one completed meal takes one unit on the host and the eater")
	var late := TestMain.new()
	root.add_child(late)
	var regenerated := _pile(late, id)
	late._net_sync_world_state([], main._world_state_drops().filter(func(d): return d.id == id), [], [], [])
	check(regenerated.get_meta("item_quantity") == 1, "late join does not refill a partially eaten static stack")
	late.free()

	client.handle_world_action_eat(local, eater)
	check(await wait_for(func(): return main._pickup_claims.get(id) == aid), "meal starts in reach")
	proxy.position.x = 40
	check(await wait_for(func(): return not eater._interact_busy and not main._pickup_claims.has(id), 5000),
		"refused meal releases its claim")
	check(not pile.depleted and not local.depleted and not remote.depleted and eater.stats.hunger == 32.0,
		"server rejecting the last bite after movement grants no local nutrition")
	proxy.position.x = 0
	client.handle_world_action_eat(local, eater)
	check(await wait_for(func(): return main._pickup_claims.get(id) == aid), "last bite is reserved")
	await observer.handle_world_action_eat(remote, other)
	check(await wait_for(func(): return not eater._interact_busy and not main._pickup_claims.has(id) and remote.depleted, 5000),
		"one contested last bite is consumed on all peers")
	check(pile.depleted and local.depleted and eater.stats.hunger == 44.0 and other.stats.hunger == 40.0,
		"only the winner gets the last serving")
	check(proxy.get_meta("saved_inventory") == before and not main._dropped_items.any(func(d): return d.id == id),
		"reconnecting before inventory sync cannot recover an eaten item")
	await check_shared_bed(main, client, observer)
	await check_orchard(main, client, observer, eater, other)
	await check_player_drops(main, client, observer, other)
	await check_hand_pickup(main, client, observer)
	await check_cave_camp(main, client, observer)
	b.client_world = null
	observer.free()

func check_hand_pickup(main: TestMain, client: TestMain, observer: TestMain) -> void:
	var views := [client, observer]
	var id := Optics.PICKUP_PREFIX + "race"
	var at := Vector3(35, 0, -15)
	var desk := at + Vector3(0, 1, -1)
	for scene in [main, client, observer]:
		Optics.place(scene, "race", desk, 0)
	for view: TestMain in views:
		var pid: int = view.net.get_my_id()
		var proxy: Node3D = main.server_proxies[pid]
		proxy.position = at
		proxy.set_meta("client_id", view.net.client_id)
		view.player = Fixtures.TestPlayer.new()
		view.add_child(view.player)
		view.player.inventory.name = "Inventory"
		view.player._initializing = false
		view.player.position = at
		view.player.receive_pickup_item(Item.create("Caña de pescar", "tool_fishing", 1.2), true)
		view._sync_local_player_inventory()
	var aid: int = client.net.get_my_id()
	var hero: Node3D = main.server_proxies[aid]
	check(await wait_for(func(): return hero.get_meta("saved_extra", {}).has("held_item_data")),
		"The hand payload reaches the server before a swap")
	# Check the authority independently of the client's preflight.
	hero.set_meta("saved_inventory", [Item.create("Piedra", "resource", .45, 100).to_dict()])
	check(not main._claim_world_pickup(id, aid) or not main._net_item_picked_up(id, aid),
		"A full player cannot deplete a pair on the server")
	main._pickup_claims.erase(id)
	main._pickup_claim_until.erase(id)
	hero.set_meta("saved_inventory", [])
	client.handle_world_action_collect(client.world_actions_by_id[id], client.player, true)
	check(await wait_for(func(): return main._pickup_claims.get(id) == aid), "Reserve the pair from the desk")
	hero.position.x += 3
	check(await wait_for(func(): return not client.player._interact_busy and not main._pickup_claims.has(id))
		and client.player._has_fishing_rod_in_hand() and client.player.inventory.items.is_empty()
		and not main.is_action_depleted(id), "An out-of-reach receipt leaves the rod held and the table intact")
	hero.position = at
	for view: TestMain in views:
		view.handle_world_action_collect(view.world_actions_by_id[id], view.player, true)
		check(view.player._has_fishing_rod_in_hand(), "Claiming must not optimistically stow a tool")
	var raised := func(view): return view.player.can_raise_glasses()
	var done := func(view): return not view.player._interact_busy and view.is_action_depleted(id)
	check(await wait_for(func(): return views.all(done) and not main._pickup_claims.has(id), 5000)
		and views.filter(raised).size() == 1, "One hand wins the real binocular pickup")
	var winner: TestMain
	for view: TestMain in views:
		var proxy: Node3D = main.server_proxies[view.net.get_my_id()]
		if raised.call(view):
			winner = view
			check(await wait_for(func(): return proxy.get_meta("saved_held_item", "") == Optics.ITEM),
				"The hand selection is synchronized")
			var data: Dictionary = main.at_hand_commit.get(view.net.client_id, {})
			check(not data.is_empty() and data.get("held_item") == Optics.ITEM, "The pre-receipt save already owns the binoculars")
			if data.is_empty():
				continue
			view.player.inventory.items.clear()
			view._apply_restored_inventory(data.inventory, 99, 90, 80, "", "", data.held_item, data.held_idx,
				false, false, 0, false, false, data.extra)
			check(view.player.can_raise_glasses() and view.player.inventory.get_item_count(Optics.ITEM) == 1
				and view.player._has_stored_back_item_type("tool_fishing") and not data.extra.has("held_item_data"),
				"After JSON restore the winner holds one pair, with one rod on a shoulder")
		else:
			check(view.player._has_fishing_rod_in_hand() and view.player.inventory.items.is_empty()
				and not view.player._has_stored_back_item_type("tool_fishing"), "The losing hand never changes")
			check(not main._net_item_dropped("drop_unowned_glasses", Optics.ITEM, Optics.TYPE, Optics.WEIGHT,
				1, 0, at, Color.TRANSPARENT, view.net.get_my_id()), "The losing player cannot drop another pair")
	if winner != null and winner.player.can_raise_glasses():
		var other: TestMain = observer if winner == client else client
		winner.player.item_dropped.connect(winner._on_item_dropped)
		winner.player._drop_held_item()
		var drops := winner._dropped_items.filter(func(d): return d.get("name") == Optics.ITEM and d.id.begins_with("drop_"))
		if drops.size() == 1 and await wait_for(func(): return other.world_actions_by_id.has(drops[0].id)):
			var drop_id: String = drops[0].id
			await other.handle_world_action_collect(other.world_actions_by_id[drop_id], other.player, true)
			check(other.player.can_raise_glasses() and winner.player.inventory.get_item_count(Optics.ITEM) == 0
				and await wait_for(func(): return winner.is_action_depleted(drop_id) and main.is_action_depleted(drop_id)),
				"Another player can pick up the dropped pair without refilling the table")
		else:
			check(false, "The dropped pair reaches the other player once")
	for view: TestMain in views:
		view.player.free()
		view.player = null
	var late := TestMain.new()
	root.add_child(late)
	Optics.place(late, "race", desk, 0)
	late._net_sync_world_state([id] if main.is_action_depleted(id) else [], main._world_state_drops().filter(
		func(drop): return drop.id == id), [], [], [])
	check(not late.world_actions_by_id.has(id) and not main._world_state_drops().any(func(drop): return drop.id == id),
		"The table stays empty for a late arrival")
	late.free()

func check_shared_bed(main: TestMain, client: TestMain, observer: TestMain) -> void:
	var dedicated: bool = main.net.is_dedicated_server
	main.net.is_dedicated_server = true
	var farmer := Farmer.new()
	client.add_child(farmer)
	var peer: int = client.net.get_my_id()
	var other: int = observer.net.get_my_id()
	# At a 4 cm ground height the pouch's 2 cm lift crosses an ID boundary.
	var ground := StaticBody3D.new()
	var slab := BoxShape3D.new()
	slab.size = Vector3(2, .08, 2)
	ground.shape_owner_add_shape(ground.create_shape_owner(ground), slab)
	main.add_child(ground)
	ground.position = Vector3(4, 0, -4)
	await physics_frame
	await physics_frame
	var seed := ground.position + Vector3.UP * .06
	farmer.position = seed + Vector3.BACK
	main.server_proxies[peer].position = farmer.position
	var planter := Fixtures.TestPlayer.new()
	client.add_child(planter)
	client.player = planter
	planter.position = farmer.position
	var hoe: Item = planter.inventory.store_item(Item.create("Azada", "tool_hoe", .9))
	planter.equip_item_by_name("Azada")
	var pouch := "seeds_slope"
	for view in [main, client, observer]:
		view._net_item_dropped(pouch, "Semillas", "seed", .02, 1, 0., seed)
	var id := main._crop_id_for_pos(seed)
	var action: WorldAction = client.world_actions_by_id[pouch]
	check(not main._net_world_action_completed(pouch, [], "planted_crop", seed, peer)
		and not main._net_world_action_completed("", [], "planted_crop", seed, peer),
		"clients cannot choose a plot position or bypass the sowing claim")
	# Start with clear soil. The neighbour builds a real fire pit during the dig.
	var builder := Fixtures.TestPlayer.new()
	observer.add_child(builder)
	observer.player = builder
	builder.position = seed + Vector3.LEFT * 2
	main.server_proxies[other].position = builder.position
	builder.inventory.items = [Item.create("Tronco", "resource", 1, 2), Item.create("Palo", "resource", .3)]
	var digging := [false]
	planter.notice.connect(func(_text): digging[0] = true, CONNECT_ONE_SHOT)
	client.handle_world_action(action, planter)
	check(await wait_for(func(): return digging[0] and main._pickup_claims.get(pouch) == peer)
		and await observer.request_campfire_build(seed + Vector3.LEFT, false)
		and await wait_for(func(): return not client._built_campfires.is_empty() and not observer._built_campfires.is_empty())
		and planter._interact_busy and builder.inventory.items.is_empty(),
		"a second player builds a campfire while the first is digging")
	check(await wait_for(func(): return not planter._interact_busy and not main._pickup_claims.has(pouch), 8000)
		and not action.depleted and not main.is_action_depleted(pouch) and hoe.durability == 100.0
		and main._planted_crops.is_empty() and client._planted_crops.is_empty() and observer._planted_crops.is_empty(),
		"rejected placement keeps the seeds and tool intact on both peers")
	observer.player = null
	builder.free()
	main.server_proxies[other].position = seed + Vector3.RIGHT * 30
	if not main._built_campfires.is_empty():
		var pit_id: String = main._built_campfires.back().id
		for view in [main, client, observer]:
			view._remove_burnt_pit(pit_id)
			view.world_actions_by_id[pit_id].queue_free()
			view.world_actions_by_id.erase(pit_id)
	client.handle_world_action(action, planter)
	check(await wait_for(func(): return main._pickup_claims.get(pouch) == peer), "fresh claim after rejected sow")
	main.server_proxies[peer].position = seed + Vector3.RIGHT * 6
	check(await wait_for(func(): return not planter._interact_busy and not main._pickup_claims.has(pouch), 8000)
		and not action.depleted and not main.is_action_depleted(pouch) and hoe.durability == 100.0
		and main._planted_crops.is_empty(), "server rechecks the farmer's reach before spending the seed")
	main.server_proxies[peer].position = planter.position
	observer._world_resources_ready = false
	client.handle_world_action(action, planter)
	check(await wait_for(func(): return main._pickup_claims.get(pouch) == peer)
		and not main._request_tool_harvest(peer, pouch) and not main._request_tool_harvest(other, pouch),
		"holding the hoe cannot skip the four seconds or steal another player's claim")
	check(await wait_for(func(): return not planter._interact_busy and not main._pickup_claims.has(pouch), 8000)
		and main.is_action_depleted(pouch) and action.depleted and main._planted_crops.size() == 1
		and not main.world_actions_by_id.has(id) and client.world_actions_by_id.has(id)
		and not main._dropped_items.any(func(drop): return drop.id == pouch)
		and is_equal_approx(hoe.durability, 98.2)
		and is_equal_approx(main.server_proxies[peer].get_meta("saved_inventory")[0].durability, hoe.durability),
		"one successful sow consumes the pouch and saves the same wear before the next inventory sync")
	client.player = null
	var plot: WorldAction = client.world_actions_by_id.get(id)
	if not plot:
		quit(1)
		return
	check(client._crop_id_for_pos(plot.position) != id, "interaction point is below the original seed pouch")
	await client.handle_world_action(plot, farmer)
	check(await wait_for(func(): return observer.net._buffered_regrowth_events.size() == 2),
		"planting and watering queue in order while the neighbour loads")
	observer._world_resources_ready = true
	observer.net.flush_regrowth_events(observer)
	var remote: WorldAction = observer.world_actions_by_id.get(id)
	check(remote != null and remote.is_crop_watered() and not observer.world_actions_by_id.has(pouch)
		and main._planted_crops.back().watered_until > Time.get_unix_time_from_system(),
		"water reaches the original server plot and the loaded neighbour")
	var visitor := TestMain.new()
	root.add_child(visitor)
	var snapshot: Dictionary = JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(main)))
	visitor._net_sync_world_state([], [], [], [], [], [], snapshot.planted_crops, main._resource_regrowth_state())
	var restored: WorldAction = visitor.world_actions_by_id.get(id)
	check(restored != null and restored.is_crop_watered() and restored.position.is_equal_approx(plot.position),
		"a late join restores the wet bed on the same slope")
	visitor.free()
	check(not main._claim_world_pickup(id, other), "a distant player cannot lock the bed")
	main.server_proxies[other].position = seed + Vector3.LEFT
	check(not main._net_world_action_completed("", [], "crop_harvested", seed, other)
		and not main._net_world_action_completed(id, [], "", Vector3.ZERO, other),
		"a nearby player cannot empty or remove the plot without the claim")
	main._planted_crops.back().crop_state = "ready"
	plot.set_crop_state("ready", plot.grow_time)
	client.handle_world_action(plot, farmer)
	check(await wait_for(func(): return plot.has_meta("farm_busy")) and not main._claim_world_pickup(id, other),
		"the server reserves the crop for the entire harvest")
	check(await wait_for(func(): return remote != null and remote.action_state == "empty" and not main._pickup_claims.has(id))
		and main._planted_crops.back().crop_state == "empty" and farmer.inventory.has_item_name("Verduras", 3)
		and not plot.has_meta("ready_unix") and not plot.is_crop_watered() and not remote.is_crop_watered(),
		"one harvest empties the bed and clears the water timer for both players")
	for view in [main, client, observer]:
		view._remove_crop(id)
	# A partly used bag stays on the ground. Unlike the old vegetation rule,
	# the server and the two clients must all allow the western survey.
	var at := Vector3(-1850, 23.02, 211)
	var stack := "mill_seeds"
	var west: West = load(West.FILE)
	var views := [main, client, observer]
	var previous := views.map(func(view): return view.west_terrain)
	for view in views:
		view.west_terrain = west
		view._net_item_dropped(stack, "Semillas", "resource", .05, 3, 0., at)
	planter.position = at + Vector3.BACK
	main.server_proxies[peer].position = planter.position
	client.player = planter
	await client.handle_world_action(client.world_actions_by_id[stack], planter)
	var matches := func(v) -> bool:
		return v._planted_crops.size() == 1 and v.world_actions_by_id.has(stack) \
			and v.world_actions_by_id[stack].get_meta("item_quantity") == 2
	check(await wait_for(func(): return views.all(matches))
		and main._planted_crops[0].id == main._crop_id_for_pos(at)
		and main._world_state_drops().any(func(d): return d.id == stack and d.qty == 2)
		and is_equal_approx(hoe.durability, 96.4),
		"the sawmill bed and two remaining seeds agree on both clients and the next snapshot")
	main.server_proxies[other].position = at + Vector3.LEFT
	check(not main._claim_world_pickup(stack, other, 3) and main._claim_world_pickup(stack, other, 2),
		"a neighbour cannot pick up the original stack after one seed was planted")
	main._pickup_claims.erase(stack)
	main._pickup_claim_until.erase(stack)
	for i in views.size():
		views[i]._remove_crop(main._crop_id_for_pos(at))
		views[i]._net_item_picked_up(stack)
		views[i].west_terrain = previous[i]
	client.player = null
	planter.free()
	main.server_proxies[peer].position = Vector3.ZERO
	main.server_proxies[other].position = Vector3.ZERO
	main.net.is_dedicated_server = dedicated
	farmer.free()
	ground.free()

func check_orchard(main: TestMain, client: TestMain, observer: TestMain, picker: Actor, other: Actor) -> void:
	var terrain: West = load(West.FILE)
	var p := Vector3.INF
	for tree in terrain.fruit_trees:
		var root_pos := Vector3(tree.x,tree.y,tree.z)
		if tree.w == 0 and root_pos.distance_to(West.MILL) < 30:
			p = root_pos
			break
	check(p.is_finite(), "sawmill has an orange tree")
	if not p.is_finite():
		return
	var id := "pick_fruit_%d" % main._tree_slot_id(p)
	var proxy: Node3D = main.server_proxies[client.net.get_my_id()]
	var rival: Node3D = main.server_proxies[observer.net.get_my_id()]
	var inventory: Array = proxy.get_meta("saved_inventory")
	proxy.set_meta("saved_inventory", [{"name":"Naranja", "type":"food", "quantity":1}])
	var late := TestMain.new()
	root.add_child(late)
	var dedicated: bool = main.net.is_dedicated_server
	main.net.is_dedicated_server = true
	for world in [main, client, observer, late]:
		world.west_terrain = terrain
		world._create_fruit_tree(p,0)
		if not world.world_actions_by_id.has(id):
			check(false,"the western orchard exists on every peer")
			return
	for actor in [picker,other,proxy,rival]:
		actor.position = p+Vector3.BACK*1.6
	var drops := func(): return main._dropped_items.filter(func(d): return str(d.id).begins_with("fruit_"))
	var tree: WorldAction = main.world_actions_by_id[id]
	var local: WorldAction = client.world_actions_by_id[id]
	var remote: WorldAction = observer.world_actions_by_id[id]
	# The four copies share a physics space. Each reach check excludes its
	# own trunk, but the other three copies would act like walls.
	for view in [main, client, observer, late]:
		view.world_actions_by_id[id].collision_layer = 0
	# A passing helicopter must not block a valid harvest or hide a real wall.
	var canopy := TestMain.FlightTrees.new()
	main.add_child(canopy)
	canopy.refresh(main, p + Vector3.UP * 8)
	await physics_frame
	await physics_frame
	var sight := PhysicsRayQueryParameters3D.create(proxy.position + Vector3.UP, p + Vector3.UP)
	check(main.get_world_3d().direct_space_state.intersect_ray(sight).get("collider") == canopy,
		"the aircraft canopy crosses the server's harvest trace")
	var pid: int = client.net.get_my_id()
	check(not main._harvest_fruit(id, pid) and not main._net_item_dropped(
		"fruit_unclaimed", "Naranja", "food", .2, 1, 20.0, p, Color.TRANSPARENT, pid),
		"a client cannot commit without a reservation or submit its own harvest drops")
	check(not main._net_item_dropped("drop_extra", "Naranja", "food", .2, 2, 20.0, p, Color.TRANSPARENT, pid),
		"an ordinary inventory drop cannot create extra oranges")
	proxy.position = p + Vector3.BACK * 4.5
	check(not main._claim_world_pickup(id, pid), "the server uses body reach, not camera range")
	proxy.position = p + Vector3.FORWARD * 1.6
	check(not main._claim_world_pickup(id, pid), "the server rejects a tree behind the picker")
	proxy.position = picker.position
	client.handle_world_action(local,picker)
	check(await wait_for(func(): return main._pickup_claims.get(id) == client.net.get_my_id()),"fruit tree reserved during the gesture")
	proxy.position.x += 12
	check(await wait_for(func(): return not picker._interact_busy and not main._pickup_claims.has(id),5000)
		and drops.call().is_empty() and local.get_meta("fruit_ready_time") == 0.0, "a picker who left the tree gets no fruit or cooldown")
	proxy.position = picker.position
	observer._world_resources_ready = false
	var queued: int = observer.net._buffered_regrowth_events.size()
	client.handle_world_action(local,picker)
	check(await wait_for(func(): return main._pickup_claims.get(id) == client.net.get_my_id()), "picker retries after returning")
	await observer.handle_world_action(remote,other)
	check(await wait_for(func(): return not picker._interact_busy and not main._pickup_claims.has(id),5000), "winning fruit claim committed and released")
	var ready: float = tree.get_meta("fruit_ready_time")
	var fruit: Array = drops.call()
	check(fruit.size() == 2 and ready > Time.get_unix_time_from_system()+295.0 and absf(local.get_meta("fruit_ready_time")-ready) < 1.0,
		"one authoritative crop of two oranges and a five minute cooldown")
	check(proxy.get_meta("saved_inventory").size() == 1,"harvest is not a drop from the picker's own inventory")
	check(not main._claim_world_pickup(id,observer.net.get_my_id()), "a new claim cannot bypass ripening")
	# The picker's receipt is not a barrier on the observer's socket.
	check(await wait_for(func(): return observer.net._buffered_regrowth_events.size() == queued + 3),
		"The loading observer receives the deadline and both fruit drops before replay")
	observer._world_resources_ready = true
	observer.net.flush_regrowth_events(observer)
	late._net_sync_world_state([],main._world_state_drops(),[],[],[],[],[],main._resource_regrowth_state())
	for view in [client,observer,late]:
		check(absf(view.world_actions_by_id[id].get_meta("fruit_ready_time")-ready) < 1.0 and fruit.size() == 2
			and fruit.all(func(d): return view.world_actions_by_id.has(d.id) and view.world_actions_by_id[d.id].can_eat_from_ground()),
			"picker, loading observer and late joiner have the same deadlines and edible fruit")
	if fruit.size() == 2 and observer.world_actions_by_id.has(fruit[0].id):
		var picked: String = fruit[0].id
		var old_inventory: Array = rival.get_meta("saved_inventory")
		rival.set_meta("saved_inventory", [])
		other.position = fruit[0].pos + Vector3.RIGHT
		rival.position = other.position
		var orange: WorldAction = observer.world_actions_by_id[picked]
		other.inventory.max_weight = 0.0
		await observer.handle_world_action_collect(orange, other)
		check(await wait_for(func(): return not main._pickup_claims.has(picked)) and not orange.depleted
			and drops.call().size() == 2 and rival.get_meta("saved_inventory").is_empty(),
			"a full pack leaves both oranges on the ground")
		other.inventory.max_weight = 18.0
		observer.handle_world_action_collect(orange, other)
		check(await wait_for(func(): return main._pickup_claims.get(picked) == observer.net.get_my_id()),
			"orange is reserved during pickup")
		rival.position.x += 12
		check(await wait_for(func(): return not other._interact_busy and not main._pickup_claims.has(picked), 5000)
			and not other.inventory.has_item_name("Naranja") and rival.get_meta("saved_inventory").is_empty()
			and not orange.depleted and drops.call().size() == 2,
			"an orange refused at commit is not granted locally or on reconnect")
		rival.position = other.position
		if not orange.depleted:
			await observer.handle_world_action_collect(orange, other)
		check(await wait_for(func(): return client.is_action_depleted(picked) and not main._pickup_claims.has(picked))
			and other.inventory.has_item_name("Naranja") and rival.get_meta("saved_inventory").size() == 1
			and rival.get_meta("saved_inventory")[0].name == "Naranja", "the other player can take one orange and reconnect with it")
		late._net_sync_world_state([picked],main._world_state_drops(),[],[],[],[],[],main._resource_regrowth_state())
		check(drops.call().size() == 1 and not late.world_actions_by_id.has(picked)
			and late.world_actions_by_id.has(fruit[1].id) and absf(late.world_actions_by_id[id].get_meta("fruit_ready_time")-ready) < 1.0,
			"resync preserves the uncollected orange without refilling the tree")
		check(not main._net_item_picked_up(fruit[1].id, pid), "fallen fruit still needs a pickup reservation")
		picker.position = fruit[1].pos + Vector3.LEFT
		proxy.position = picker.position
		var hunger: float = picker.stats.hunger
		await client.handle_world_action_eat(client.world_actions_by_id[fruit[1].id], picker)
		check(await wait_for(func(): return observer.is_action_depleted(fruit[1].id))
			and picker.stats.hunger == hunger + 20.0 and not picker.inventory.has_item_name("Naranja")
			and proxy.get_meta("saved_inventory").size() == 1, "the second orange is eaten, not stored")
		picker.position = p + Vector3.BACK * 1.6
		proxy.position = picker.position
		rival.set_meta("saved_inventory", old_inventory)
	var fake := {"id":"fruit_unclaimed", "name":"Naranja", "type":"food", "pos":p}
	check(not main._net_world_action_completed("", [fake], "", Vector3.ZERO, pid),
		"other world actions cannot supply a client-created crop")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 2.2, .1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = p + Vector3(0, 1.1, 1.0)
	tree.set_meta("fruit_ready_time", Time.get_unix_time_from_system() - 1)
	check(main._claim_world_pickup(id, pid), "the tree is available after ripening")
	main.add_child(wall)
	await physics_frame
	await physics_frame
	check(not main._harvest_fruit(id, pid), "a barrier during the gesture prevents the server harvest")
	wall.free()
	canopy.free()
	check(not main._apply_ground_craft_state(id, 0, 0.0, pid), "a craft cannot consume a fruit tree")
	main._pickup_claim_until[id] = Time.get_ticks_msec() - 1
	check(not main._harvest_fruit(id, pid), "an expired claim cannot harvest a ripe tree")
	client.net.release_pickup_claim.rpc_id(1, id)
	check(await wait_for(func(): return not main._pickup_claims.has(id)), "interrupted fruit claim released")
	var cell := West.forage_cell(West.MILL)
	var cap: Vector3 = terrain.mushrooms[cell][0]
	var mushroom := West.mushroom_id(cap)
	for view in [main, client, observer]:
		view._west_mushroom_cells[cell] = true
		view._create_mushroom_pickup(mushroom, cap)
	proxy.position = cap + Vector3.FORWARD
	check(not main._claim_world_pickup(mushroom, pid), "a player cannot reserve a mushroom behind them")
	proxy.position = cap + Vector3.BACK
	picker.position = proxy.position
	check(not main._net_item_picked_up(mushroom, pid) and not main._net_world_action_completed(mushroom, [], "", cap, pid),
		"a mushroom cannot be depleted without its own reservation")
	await client.handle_world_action_collect(client.world_actions_by_id[mushroom], picker)
	check(await wait_for(func(): return observer._mushroom_regrow.has(mushroom) and not main._pickup_claims.has(mushroom))
		and picker.inventory.has_item_name("Seta amanita") and main.is_action_depleted(mushroom)
		and absf(observer._mushroom_regrow[mushroom].until - main._mushroom_regrow[mushroom].until) < .01,
		"picking a western mushroom shares one real-day deadline")
	main.net.is_dedicated_server = dedicated
	proxy.set_meta("saved_inventory",inventory)
	for actor in [picker,other,proxy,rival]:
		actor.position = Vector3.ZERO
	late.free()

func check_cave_camp(main: TestMain, client: TestMain, observer: TestMain) -> void:
	var id := "cave_cache_north"
	var pit_id: String = Caves.CAMPS[id].fire_id
	var views := [client, observer]
	var worlds := [main, client, observer]
	for view: TestMain in worlds:
		view.south_caves = Caves.new()
		view.south_caves.setup(view, false)
	var home: Dictionary = main.south_caves.homes[id]
	var original: Array = home.contents.duplicate(true)
	for view: TestMain in views:
		var pid: int = view.net.get_my_id()
		main.server_proxies[pid].set_meta("saved_inventory", [])
		view.player = Fixtures.TestPlayer.new()
		view.add_child(view.player)
		view.player.position = home.pos
		view._backpack_action = view.world_actions_by_id[id]
		view.net.sync_player_state.rpc_id(1, pid, home.pos, 0.0, "idle", "", "", "")
	check(await wait_for(func(): return views.all(func(v): return main.net.players[v.net.get_my_id()].pos == home.pos)),
		"Both players enter the cave on a player-hosted game")
	check(views.all(func(v): return main.server_proxies[v.net.get_my_id()].position == home.pos),
		"Host checks reach at the accepted player positions, not at spawn")
	# The dedicated loop normally moves these proxies each tick.
	main.net.is_dedicated_server = true
	for view: TestMain in views:
		main.server_proxies[view.net.get_my_id()].position = home.pos
		view._backpack_take(3)
	var has_matches := func(v): return v.player.inventory.has_item_name("Cerillas", 1)
	var shared := func(v): return v.world_actions_by_id[id].get_meta("contents") == home.contents \
		and v.south_caves.homes[id].contents == home.contents
	check(await wait_for(func(): return views.any(has_matches) and views.all(shared)),
		"Simultaneous withdrawals update both views of the real cave chest")
	var winner: TestMain = client if has_matches.call(client) else observer
	var other: TestMain = observer if winner == client else client
	var proxy: Node3D = main.server_proxies[winner.net.get_my_id()]
	check(home.contents.size() == original.size() - 1 and other.player.inventory.items.is_empty()
		and proxy.get_meta("saved_inventory") == [original[3]] and home.contents[3].name == "Venda",
		"Exactly one matchbox leaves the chest, not the next item")
	if has_matches.call(winner):
		var fire: WorldAction = winner.world_actions_by_id[pit_id]
		var actor: PlayerController = winner.player
		actor.position = fire.position + Vector3.LEFT * 1.7
		actor._select_held_item(0)
		proxy.position = fire.position + Vector3.RIGHT * 6
		await winner.handle_world_action(fire, actor)
		await create_timer(.15).timeout
		var unlit := func(v): return not v.world_actions_by_id[pit_id].get_meta("lit", false)
		check(worlds.all(unlit) and actor.inventory.items[0].durability == 10,
			"An out-of-reach ignition cannot leave local heat or cost a match")
		proxy.position = actor.position
		await winner.handle_world_action(fire, actor)
		check(await wait_for(func(): return worlds.all(func(v): return not unlit.call(v)))
			and actor.inventory.items[0].durability == 9 and proxy.get_meta("saved_inventory")[0].durability == 9,
			"One accepted ignition lights the same pit on both peers and costs one charge on reconnect")
		actor.position = home.pos
		proxy.position = home.pos
		winner._backpack_store(0)
		check(await wait_for(func(): return home.contents.size() == original.size() and views.all(shared))
			and home.contents.back().durability == 9 and proxy.get_meta("saved_inventory").is_empty(),
			"Returning the used box stores its remaining charges in both views and the save")
		main.server_proxies[other.net.get_my_id()].position = home.pos + Vector3.RIGHT * 4
		other._backpack_take(0)
		other.net.backpack_store.rpc_id(1, id, original[3])
		await create_timer(.15).timeout
		check(home.contents.size() == original.size() and home.contents[0].quantity == 2
			and other.player.inventory.items.is_empty(), "No remote loot or unowned deposits at the cave")
		await check_shared_fire(main, views)
		await check_cave_builds(main, views)
		await check_spring(main, other)
		await check_shared_cots(main, views)
	for view: TestMain in views:
		main.server_proxies[view.net.get_my_id()].position = Vector3.ZERO
		view._backpack_action = null
		view.player.free()
		view.player = null
	main.net.is_dedicated_server = false

func check_shared_fire(main: TestMain, views: Array) -> void:
	var id := "cave_fire_south"
	var before := main.campfire_positions.size()
	for view: TestMain in views:
		var actor: PlayerController = view.player
		var fire: WorldAction = view.world_actions_by_id[id]
		actor.position = fire.position + Vector3.RIGHT * 1.5
		main.server_proxies[view.net.get_my_id()].position = actor.position
		var full := Item.create("Cerillas", "tool_matches", .1) as Item
		var spare := full.duplicate_stack() as Item
		spare.durability = 3
		actor.inventory.items = [full, spare]
		actor._select_held_item(0)
		view.handle_world_action(fire, actor)
	var agreed := func(v): return not v.player._interact_busy \
		and v.world_actions_by_id[id].get_meta("fire_name", "") == main.world_actions_by_id[id].get_meta("fire_name", "")
	check(await wait_for(func(): return main.world_actions_by_id[id].get_meta("lit", false) and views.all(agreed))
		and main.campfire_positions.size() == before + 1, "Two concurrent ignitions create one shared flame")
	var charges := 0
	for view: TestMain in views:
		var inv: Inventory = view.player.inventory
		var proxy: Node3D = main.server_proxies[view.net.get_my_id()]
		charges += int(inv.items[0].durability)
		check(inv.items[1].durability == 3 and proxy.get_meta("saved_inventory") == inv.to_array(),
			"The spare matchbox is untouched on the client and on reconnect")
	check(charges == 19, "Only the successful lighter spends a match from the box in hand")

func check_cave_builds(main: TestMain, views: Array) -> void:
	var world: TestMain = views[0]
	var builder: PlayerController = world.player
	var proxy: Node3D = main.server_proxies[world.net.get_my_id()]
	var floor_pos := Caves.ORIGIN + Vector3(-12, 0, 6)
	var before := main._built_campfires.size()
	for view: TestMain in views:
		var actor: PlayerController = view.player
		actor.item_dropped.connect(view._on_item_dropped)
		actor.cancel_active_action()
		actor.clear_hands()
		actor.position = floor_pos
		actor.rotation.y = 0
		actor.inventory.items.clear()
	builder.inventory.items = [Item.create("Tronco", "resource", 1, 2), Item.create("Palo", "resource", .3)]
	world._sync_local_player_inventory()
	proxy.position = Caves.PUMP_STAND
	await builder._craft_campfire()
	await create_timer(.15).timeout
	check(main._built_campfires.size() == before and world._built_campfires.size() == before
		and builder.inventory.get_item_count("Tronco") == 2 and builder.inventory.has_item_name("Palo")
		and proxy.get_meta("saved_inventory") == builder.inventory.to_array(),
		"A rejected build leaves no local pit and costs no carried firewood")
	proxy.position = floor_pos
	builder.cancel_active_action()
	await builder._craft_campfire()
	var same_builds := func(v): return v._built_campfires == main._built_campfires
	check(await wait_for(func(): return main._built_campfires.size() == before + 1 and views.all(same_builds))
		and builder.inventory.items.is_empty() and proxy.get_meta("saved_inventory").is_empty(),
		"An accepted build spends the recipe once, including on reconnect")

	# A dedicated restart can leave only the JSON records, with no pickup nodes.
	var stacks := {"gallery_logs": ["Tronco", 2], "gallery_stick": ["Palo", 1]}
	for id: String in stacks:
		var data: Array = stacks[id]
		main._dropped_items.append({"id": id, "name": data[0], "type": "resource", "qty": data[1],
			"pos": [floor_pos.x, floor_pos.y, floor_pos.z]})
		for view: TestMain in views:
			var pile = view._create_world_action(id, "pickup_item", data[0], floor_pos, Vector3.ONE, Color.WHITE, false)
			pile.set_meta("item_name", data[0])
			pile.set_meta("item_type", "resource")
			pile.set_meta("item_quantity", data[1])
	builder.cancel_active_action()
	builder.rotation.y = PI
	main._pickup_claims.gallery_stick = views[1].net.get_my_id()
	main._pickup_claim_until.gallery_stick = Time.get_ticks_msec() + 10000
	await builder._craft_campfire()
	await create_timer(.15).timeout
	check(main._built_campfires.size() == before + 1 and views.all(same_builds)
		and not main.is_action_depleted("gallery_logs") and not main.is_action_depleted("gallery_stick"),
		"A reserved stick keeps the entire ground recipe intact")
	main._pickup_claims.erase("gallery_stick")
	main._pickup_claim_until.erase("gallery_stick")
	for view: TestMain in views:
		main.server_proxies[view.net.get_my_id()].position = floor_pos
		view.player.cancel_active_action()
		view.player.rotation.y = PI
		view.player._craft_campfire()
	await create_timer(2.4).timeout
	check(main._built_campfires.size() == before + 2 and views.all(same_builds)
		and main.is_action_depleted("gallery_logs") and main.is_action_depleted("gallery_stick")
		and views.all(func(v): return v.is_action_depleted("gallery_logs") and v.is_action_depleted("gallery_stick")),
		"Two builders sharing one ground recipe produce one pit on all peers")

func check_spring(main: TestMain, view: TestMain) -> void:
	var actor: PlayerController = view.player
	var proxy: Node3D = main.server_proxies[view.net.get_my_id()]
	var pump: WorldAction = view.world_actions_by_id[Caves.PUMP_ID]
	actor.position = Caves.PUMP_STAND
	actor.rotation.y = 0
	actor.stats.thirst = 30
	await view.handle_world_action(pump, actor)
	view._tick_drink_hold(1.1)
	check(view._drink_hold_actor == null and actor.stats.thirst == 30,
		"The client cannot drink while the server still sees it in the sleeping chamber")
	proxy.position = actor.position
	var pose: Dictionary = main.net.players[view.net.get_my_id()]
	pose.sleeping = true
	await view.handle_world_action(pump, actor)
	check(view._drink_hold_actor == null, "A server-side sleeper cannot start drinking")
	pose.sleeping = false
	pose.rot = PI
	await view.handle_world_action(pump, actor)
	check(view._drink_hold_actor == null, "The server checks the player's facing at the pump")
	pose.rot = 0.0
	await view.handle_world_action(pump, actor)
	await view._tick_drink_hold(1.1)
	check(view._drink_hold_actor == actor and actor.stats.thirst == 35, "A player at the spring can drink")
	proxy.position = Caves.ORIGIN
	await view._tick_drink_hold(1.1)
	check(view._drink_hold_actor == null and actor.stats.thirst == 35, "Losing server reach interrupts the next sip")
	proxy.position = actor.position
	await view.handle_world_action(pump, actor)
	actor.rotation.y = PI
	await view._tick_drink_hold(1.1)
	check(view._drink_hold_actor == null and actor.stats.thirst == 35, "Turning away cancels the next sip")

func check_shared_cots(main: TestMain, views: Array) -> void:
	for view: TestMain in views:
		var actor: PlayerController = view.player
		actor.position = main.south_caves.homes.cave_cache_north.pos
		actor.stats.sleep = 25
		main.server_proxies[view.net.get_my_id()].position = actor.position
		view.south_caves.beds[0].interact(actor)
	var settled := func(v): return not v.player._interact_busy
	var awake := func(v): return not v.player.is_sleeping
	check(await wait_for(func(): return views.all(settled)) and views.filter(awake).size() == 1,
		"Two simultaneous requests cannot put both campers on the same cot")
	for view: TestMain in views:
		if not view.player.is_sleeping:
			view.south_caves.beds[1].interact(view.player)
	check(await wait_for(func(): return views.all(settled) and not views.any(awake))
		and views[0].player.position.distance_to(views[1].player.position) > 2,
		"The second camper can use the other cot")

func check_shared_bag(main: TestMain, client: TestMain, observer: TestMain) -> void:
	var id := "two_player_bag"
	var views := [client, observer]
	var original := [Item.create("Palo", "resource", .3, 1).to_dict()]
	for view in [main, client, observer]:
		var bag = view._create_world_action(id, "backpack_pickup", "Mochila pequena", Vector3.ZERO,
			Vector3.ONE, Color.WHITE, false, false)
		bag.set_meta("contents", original.duplicate(true))
		view._dropped_items.append({"id":id, "type":"backpack", "pos":Vector3.ZERO, "contents":original.duplicate(true)})
		if view != main:
			view.player = preload("res://scripts/RowboatRegression.gd").TestPlayer.new()
			view.add_child(view.player)
			view._backpack_action = bag
			main.server_proxies[view.net.get_my_id()].set_meta("saved_inventory", [])
	var bag = main.world_actions_by_id[id]
	var aid: int = client.net.get_my_id()
	var bid: int = observer.net.get_my_id()
	check(main._claim_world_pickup(id, aid), "one player is picking up the whole bag")
	observer._backpack_take(0)
	await create_timer(.25).timeout
	check(bag.get_meta("contents") == original and observer.player.inventory.items.is_empty(),
		"a competing withdrawal cannot copy cargo from a reserved bag")
	main._pickup_claims.erase(id)
	main._pickup_claim_until.erase(id)
	var previous_gifts: int = observer.net.gifts.size()
	main.server_proxies[bid].set_meta("saved_inventory", [Item.create("Piedra", "resource", .5, 100).to_dict()])
	observer.net.backpack_take.rpc_id(1, id, 0, original)
	await create_timer(.25).timeout
	check(bag.get_meta("contents") == original and observer.net.gifts.size() == previous_gifts,
		"The server refuses a withdrawal that cannot fit and leaves the stick in the bag")
	# Reset the fixture independently so one failed check cannot mask the next.
	for view in [main, client, observer]:
		view._net_backpack_contents_synced(id, original.duplicate(true))
	for view in views:
		view.player.inventory.items.clear()
		main.server_proxies[view.net.get_my_id()].set_meta("saved_inventory", [])
		view._backpack_take(0)
	check(await wait_for(func(): return views.all(func(v): return v.world_actions_by_id[id].get_meta("contents").is_empty())),
		"both views receive the emptied bag")
	await create_timer(.15).timeout
	var count := func(view): return view.player.inventory.get_item_count("Palo")
	check(count.call(client) + count.call(observer) == 1 and bag.get_meta("contents").is_empty()
		and views.all(func(v): return main.server_proxies[v.net.get_my_id()].get_meta("saved_inventory").size() == count.call(v)),
		"simultaneous withdrawals have exactly one winner in the world and on reconnect")
	var can := Item.create("Lata de guiso abierta", "food", .2, 1, 20) as Item
	can.durability = 50
	client.player.inventory.add_item(can)
	client._sync_local_player_inventory()
	main.server_proxies[aid].position.x = 30
	client._backpack_store(client.player.inventory.items.size() - 1)
	await create_timer(.25).timeout
	check(client.player.inventory.get_item_count(can.item_name) == 1 and bag.get_meta("contents").is_empty(),
		"a refused deposit after moving away keeps the original half can")
	main.server_proxies[aid].position.x = 0
	var stone: Dictionary = Item.create("Piedra", "resource", .5, 1).to_dict()
	observer.net.backpack_store.rpc_id(1, id, stone)
	await create_timer(.25).timeout
	check(bag.get_meta("contents").is_empty() and not observer.player.inventory.has_item_name("Piedra"),
		"An unowned deposit neither enters the stash nor creates a refund")
	var red := Item.create("Camiseta", "clothing", .3) as Item
	red.set_meta("clothing_color", Color.RED)
	var deposited := red.to_dict()
	var blue := red.duplicate_stack() as Item
	blue.set_meta("clothing_color", Color.BLUE)
	client.player.inventory.items.assign([red, blue])
	client._backpack_store(0)
	check(client.player.inventory.items == [red, blue], "No local deposit before the host checks the selected shirt")
	check(await wait_for(func(): return client.player.inventory.items == [blue] \
		and observer.world_actions_by_id[id].get_meta("contents") == [deposited])
		and main.server_proxies[aid].get_meta("saved_inventory") == [blue.to_dict()],
		"A deposit leaves the same copy on the player and the host")
	client._net_backpack_contents_synced(id, [])
	await client._backpack_store(0)
	check(client.player.inventory.items == [blue] and main.server_proxies[aid].get_meta("saved_inventory") == [blue.to_dict()]
		and bag.get_meta("contents") == [deposited] and client.world_actions_by_id[id].get_meta("contents") == [deposited],
		"A stale deposit refreshes the bag without charging the other shirt")
	var loose: WorldAction = main._create_world_action("not_a_bag", "pickup_item", "Palo", Vector3.ZERO, Vector3.ONE, Color.WHITE, false, false)
	loose.set_meta("item_type", "resource")
	check(not main._net_backpack_store(aid, loose.action_id, blue.to_dict(), 0) and not loose.has_meta("contents")
		and main.server_proxies[aid].get_meta("saved_inventory") == [blue.to_dict()], "A loose stick is not a container")
	var almost_full := []
	for i in main.BACKPACK_STASH_CAPACITY - 1:
		almost_full.append(Item.create("Cerillas", "tool_matches", .05, 1).to_dict())
	for view in [main, client, observer]:
		view._net_backpack_contents_synced(id, almost_full.duplicate(true))
	var stored_can := {}
	for view in views:
		var supply: Item
		if view == client:
			supply = Item.create("Lata de guiso abierta", "food", .2, 1, 20) as Item
			supply.durability = 50
			stored_can = supply.to_dict()
		else:
			supply = Item.from_dict(stone) as Item
		view.player.inventory.items.assign([supply])
		view._sync_local_player_inventory()
		view._backpack_store(0)
	check(await wait_for(func(): return views.all(func(v):
		return v.world_actions_by_id[id].get_meta("contents").size() == main.BACKPACK_STASH_CAPACITY)),
		"simultaneous stores fill the final slot once")
	await create_timer(.25).timeout
	var stored: Array = bag.get_meta("contents")
	var remaining: Array = client.player.inventory.to_array() + observer.player.inventory.to_array()
	check(remaining.size() == 1 and stored.size() == main.BACKPACK_STASH_CAPACITY
		and ((remaining[0] == stone and stored.back() == stored_can) or (remaining[0] == stored_can and stored.back() == stone))
		and main.server_proxies[aid].get_meta("saved_inventory") == client.player.inventory.to_array()
		and main.server_proxies[bid].get_meta("saved_inventory") == observer.player.inventory.to_array(),
		"only the winner pays for the last slot; both saved inventories retain exact quantities")
	for view in views:
		view._backpack_action = null
		view.player.free()
		view.player = null

func check_player_drops(main: TestMain, client: TestMain, observer: TestMain, eater: Actor) -> void:
	await check_shared_bag(main, client, observer)
	var giver := preload("res://scripts/RowboatRegression.gd").TestPlayer.new()
	client.add_child(giver)
	client.player = giver
	var sources: Array[Dictionary] = []
	giver.item_dropped.connect(func(_n, _t, _w, _q, _u, _p, _c, _b, _s):
		sources.append(giver.get_meta("pending_drop_source", {}).duplicate()))
	giver.item_dropped.connect(client._on_item_dropped)
	var tin := Item.create("Lata de guiso abierta", "food", .2, 1, 20.0) as Item
	tin.max_durability = 10
	tin.durability = 5
	giver.inventory.add_item(tin)
	giver.drop_inventory_item(0)
	var tin_id: String = client._dropped_items.back().id
	if await wait_for(func(): return observer.world_actions_by_id.has(tin_id)):
		var partial := func(view) -> bool:
			var action = view.world_actions_by_id.get(tin_id)
			return is_instance_valid(action) and action.get_meta("item_durability", 0) == 5 \
				and action.get_meta("item_max_durability", 0) == 10
		check([main, client, observer].all(partial) and main._world_state_drops().any(func(d):
			return d.id == tin_id and d.get("durability") == 5 and d.get("max_durability") == 10),
			"a half-eaten can dropped from inventory stays half full for both peers and a late join")
		var before: float = eater.stats.hunger
		await observer.handle_world_action_eat(observer.world_actions_by_id[tin_id], eater)
		check(await wait_for(func(): return main.is_action_depleted(tin_id) and client.is_action_depleted(tin_id))
			and observer.is_action_depleted(tin_id) and eater.stats.hunger == before + 10,
			"the other player gets exactly the last half, not a fresh can")
	else:
		check(false, "inventory drop reaches the other client")
	var torch := Item.create("Antorcha", "tool_torch", .3) as Item
	torch.durability = 24
	torch.set_meta("torch_lit", true)
	giver.inventory.add_item(torch)
	observer._world_resources_ready = false
	giver.drop_inventory_item(0)
	var torch_id: String = client._dropped_items.back().id
	check(await wait_for(func(): return observer.net._buffered_regrowth_events.size() == 1)
		and not observer.world_actions_by_id.has(torch_id), "a torch dropped while loading waits for the floor")
	await create_timer(0.7).timeout
	observer._world_resources_ready = true
	observer.net.flush_regrowth_events(observer)
	if observer.campfire_fire_timers.has(torch_id):
		check(abs(int(main.campfire_fire_timers[torch_id]) - int(observer.campfire_fire_timers[torch_id])) < 350,
			"loading time is not added to the torch's life")
		var proxy: Node3D = main.server_proxies[observer.net.get_my_id()]
		await observer.handle_world_action_collect(observer.world_actions_by_id[torch_id], eater)
		check(await wait_for(func(): return main.is_action_depleted(torch_id) and not client.campfire_fire_timers.has(torch_id))
			and not observer.campfire_fire_timers.has(torch_id), "pickup stops the torch heating the ground everywhere")
		var held := eater.inventory.items.back() as Item if not eater.inventory.items.is_empty() else null
		var items: Array = proxy.get_meta("saved_inventory")
		check(held != null and held.is_lit_torch() and held.durability < 24 and held.durability > 0
			and items.any(func(d): return d.get("torch_lit", false) and absf(d.durability - held.durability) < 1.0),
			"the picker and the reconnect inventory agree on the lit torch's remaining fuel")
	else:
		check(false, "the other client sees the burning torch")
	var meat := Item.create("Carne cruda", "food", .3, 1, 15) as Item
	meat.spoilage = 76
	giver.inventory.add_item(meat)
	giver.drop_inventory_item(0)
	var meat_id: String = client._dropped_items.back().id
	check(await wait_for(func(): return observer.world_actions_by_id.has(meat_id))
		and observer.world_actions_by_id[meat_id].get_meta("item_spoilage") == 76
		and main._world_state_drops().any(func(d): return d.id == meat_id and d.get("spoilage") == 76),
		"fresh relay and late join both preserve spoiled food")
	# Same name and condition, different tint. The worn copy comes last, so
	# removing the last matching stack would leave the dropped one in hand.
	var spare := Item.create("Camiseta", "clothing", .3) as Item
	spare.set_meta("clothing_color", Color.RED)
	var worn := spare.duplicate_stack() as Item
	worn.set_meta("clothing_color", Color.BLUE)
	worn.set_meta("equipped_slot", "torso")
	giver._equipped_slots["torso"] = worn.item_name
	giver.inventory.items.append_array([spare, worn])
	giver._select_held_item(0)
	client._sync_local_player_inventory()
	var sender: Node3D = main.server_proxies[client.net.get_my_id()]
	check(await wait_for(func(): return sender.get_meta("saved_held_item", "") == spare.item_name \
		and sender.get_meta("saved_inventory", []).size() == 2), "Both shirts reach the host before the drop")
	giver._update_drop_key(true, .08)
	giver._update_drop_key(false, .01)
	var shirt_id: String = client._dropped_items.back().id
	var shirt_source: Dictionary = sources.back()
	client.player = null # No deferred inventory packet after disconnect.
	# The host accepting the drop is not a barrier on the observer's socket.
	# Drain the relay before switching that peer to the loading phase.
	check(await wait_for(func(): return observer.world_actions_by_id.has(shirt_id))
		and observer.world_actions_by_id[shirt_id].get_meta("item_color") == Color.RED
		and sender.get_meta("saved_inventory") == giver.inventory.to_array()
		and sender.get_meta("saved_clothing_colors") == [Color.BLUE]
		and sender.get_meta("saved_held_idx") == -1 and sender.get_meta("saved_held_item") == "",
		"Dropping the red shirt keeps only the blue one equipped on immediate reconnect")
	# The blue shirt now occupies the old index of the red one.
	check(shirt_source.get("inventory") == 0 and not main._net_item_dropped("stale_red", spare.item_name, spare.item_type, spare.weight, 1, 0,
		sender.position, Color.RED, client.net.get_my_id(), [], 0, false, "", false, 100, 100, 0, 0, shirt_source)
		and sender.get_meta("saved_inventory") == giver.inventory.to_array() and not main.world_actions_by_id.has("stale_red"),
		"A stale drop cannot spend the shirt that shifted into the same slot")
	check(not main._net_item_dropped("stale_blue", worn.item_name, worn.item_type, worn.weight, 1, 0,
		sender.position, Color.BLUE, client.net.get_my_id(), [], 0, false, "", false, 100, 100, 0, 0, shirt_source)
		and sender.get_meta("saved_inventory") == giver.inventory.to_array() and not main.world_actions_by_id.has("stale_blue"),
		"A spent drop receipt cannot consume even an exact match in the same slot")
	client.player = giver
	var pack := Item.create("Mochila pequena", "backpack", .8) as Item
	var sticks := Item.create("Palo", "resource", .3, 2) as Item
	sticks.cargo_location = "backpack"
	var stone := Item.create("Piedra", "resource", .5) as Item
	var contents := [stone.to_dict(), sticks.to_dict()]
	pack.contents.append(stone)
	giver.inventory.items.append_array([sticks, pack])
	giver.equip_backpack(pack.item_name, pack)
	giver.drop_inventory_item(giver.inventory.items.find(pack))
	var pack_id: String = client._dropped_items.back().id
	client.player = null
	check(await wait_for(func(): return observer.world_actions_by_id.has(pack_id))
		and observer.world_actions_by_id[pack_id].get_meta("contents", []) == contents
		and sender.get_meta("saved_backpack") == "" and sender.get_meta("saved_inventory") == giver.inventory.to_array()
		and giver.inventory.items == [worn], "Dropping a worn pack transfers its nested and assigned cargo once before disconnect")
	client.player = giver
	var tossed := worn.duplicate_stack() as Item
	tossed.set_meta("clothing_color", Color.RED)
	tossed.set_meta("clothing_camo", true)
	tossed.wetness = .65
	giver.inventory.items.append_array([tossed, stone])
	giver._select_held_item(1)
	giver.third_person_hand_item_root = Node3D.new()
	giver.third_person_back_item_root = Node3D.new()
	giver.add_child(giver.third_person_hand_item_root)
	giver.add_child(giver.third_person_back_item_root)
	giver.third_person_hand_item_root.position.y = 1.6
	giver._sync_third_person_equipment(tossed)
	var before_throw := client._dropped_items.size()
	giver._update_drop_key(true, .4)
	giver._select_held_item(2)
	giver._update_drop_key(true, .4)
	giver._update_drop_key(false, .01)
	check(giver.get_held_item() == stone and giver.inventory.items == [worn, tossed, stone]
		and giver.inventory.in_flight.is_empty() and client._dropped_items.size() == before_throw,
		"Switching hands during a charged G press does not throw the replacement")
	giver._select_held_item(1)
	giver._update_drop_key(true, .4)
	giver._update_drop_key(false, .01)
	client._sync_local_player_inventory()
	giver.drop_inventory_item(giver.inventory.items.find(stone))
	check(giver._equipped_item_for_slot("torso") == worn and giver.inventory.items == [worn]
		and client._dropped_items.size() == before_throw + 1, "Throwing a spare keeps the worn shirt during another drop")
	if await wait_for(func(): return client._dropped_items.size() == before_throw + 2):
		var landed: String = client._dropped_items.back().id
		check(await wait_for(func(): return observer.world_actions_by_id.has(landed))
			and observer.world_actions_by_id[landed].get_meta("item_color") == Color.RED
			and observer.world_actions_by_id[landed].get_meta("item_camo", false)
			and is_equal_approx(observer.world_actions_by_id[landed].get_meta("item_wetness", 0.0), .65)
			and sender.get_meta("saved_inventory") == giver.inventory.to_array()
			and sender.get_meta("saved_clothing_colors") == [Color.BLUE],
			"The thrown shirt keeps its own tint, camouflage and wetness across a mid-flight sync")
	else:
		check(false, "Thrown shirt lands")
	await check_sunk_throw(main, client, observer, giver, sender)
	client.player = null
	giver.free()
	await check_inherited_drops(main, client, observer)

func check_sunk_throw(main: TestMain, client: TestMain, observer: TestMain, giver: PlayerController, sender: Node3D) -> void:
	var target := Vector3(9, .5, 4)
	var peers := [main, client, observer]
	var counts := []
	for view in peers:
		view.river_segments_data = [{"center":target, "size":Vector2(6, 6), "yaw":0.}]
		view.splashes.clear()
		counts.append(view._dropped_items.size())
	var cargo: Array = giver.inventory.to_array()
	var stone: Dictionary = Item.create("Piedra", "resource", .45).to_dict()
	stone.flight_id = Time.get_ticks_usec()
	giver.inventory.in_flight.append(stone)
	client._sync_local_player_inventory()
	check(await wait_for(func(): return sender.get_meta("saved_inventory") == giver.inventory.to_array()),
		"The host can restore an unfinished throw")
	await giver._spawn_thrown_item_physics(stone, Color.TRANSPARENT, false, target + Vector3.UP, Vector3.DOWN, Node3D.new())
	client.player = null # Disconnect before any deferred inventory update.
	check(await wait_for(func(): return sender.get_meta("saved_inventory") == cargo and observer.splashes.size() == 1)
		and client.splashes.size() == 1 and client.splashes[0].distance_to(observer.splashes[0]) < .01
		and giver.inventory.to_array() == cargo and counts == peers.map(func(view): return view._dropped_items.size()),
		"A throw into water splashes once for each client and cannot reappear on reconnect")
	for view in peers:
		view.river_segments_data = []

func check_inherited_drops(main: TestMain, client: TestMain, observer: TestMain) -> void:
	# The same saved gear reaches a playing peer, a loading peer and a late
	# joiner through three different code paths.
	var proxy := Node3D.new()
	main.add_child(proxy)
	proxy.position = Vector3(10, 0, 10)
	for view in [client, observer]:
		main.server_proxies[view.net.get_my_id()].position = proxy.position
	var cargo := [Item.create("Palo", "resource", .3, 2).to_dict(),
		Item.create("Piedra", "resource", .5, 100).to_dict(),
		{"name":"Lata de guiso abierta", "type":"food", "weight":.1, "quantity":1,
			"durability":10, "max_durability":10, "use_value":20}]
	proxy.set_meta("saved_backpack", "Mochila pequena")
	proxy.set_meta("saved_inventory", [
		{"name":"Lata de guiso abierta", "type":"food", "durability":5, "max_durability":10, "use_value":20},
		{"name":"Higo", "type":"food", "spoilage":76, "quantity":2, "use_value":12},
		{"name":"Botella de agua llena", "type":"water", "durability":25, "max_durability":100},
		{"name":"Antorcha", "type":"tool_torch", "durability":120, "max_durability":600, "torch_lit":true},
		{"name":"Mochila pequena", "type":"backpack", "weight":.8, "durability":43, "max_durability":100,
			"wetness":.5, "contents":cargo},
	])
	observer._world_resources_ready = false
	main._drop_player_loot(77, proxy)
	main._drop_player_loot(77, proxy)
	proxy.free()
	var drops := main._world_state_drops().filter(func(d): return d.id.begins_with("death_loot_77_"))
	check(drops.size() == 5 and await wait_for(func(): return observer.net._buffered_regrowth_events.size() == 5 \
		and drops.all(func(d): return client.world_actions_by_id.has(d.id))),
		"gear dropped on death reaches both live and loading clients once")
	var ids := {}
	for drop in drops:
		ids[drop.name] = drop.id
	if not ids.has("Mochila pequena") or not ids.has("Lata de guiso abierta"):
		check(false, "death includes the equipped backpack and the opened can")
		return
	# One unit leaves the bag after the drop but before the second player
	# finishes loading. The queued drop must not overwrite that withdrawal.
	var gift_count: int = client.net.gifts.size()
	client.net.backpack_take.rpc_id(1, ids["Mochila pequena"], 0, cargo)
	check(await wait_for(func(): return client.net.gifts.size() == gift_count + 1 and observer.net._buffered_regrowth_events.size() == 6)
		and client.net.gifts.back().name == "Palo" and client.net.gifts.back().quantity == 1,
		"the first peer takes one stick from the inherited bag during loading")
	observer._world_resources_ready = true
	observer.net.flush_regrowth_events(observer)
	var late := TestMain.new()
	root.add_child(late)
	drops = main._world_state_drops().filter(func(d): return d.id.begins_with("death_loot_77_"))
	late._net_sync_world_state([], drops, [], [], [], [], [], main._resource_regrowth_state())
	for drop in drops:
		var matches := func(view) -> bool:
			var action = view.world_actions_by_id.get(drop.id)
			if not is_instance_valid(action):
				return false
			match drop.name:
				"Lata de guiso abierta":
					return action.action_type == "eat_food" and action.get_meta("item_durability", -1) == 5 \
						and action.get_meta("item_max_durability", -1) == 10
				"Higo":
					return action.get_meta("item_spoilage", 0) == 76 and action.get_meta("item_quantity", 0) == 2
				"Botella de agua llena":
					return action.get_meta("item_durability", -1) == 25
				"Mochila pequena":
					var left: Array = action.get_meta("contents", [])
					return action.get_meta("item_durability", -1) == 43 and action.get_meta("item_wetness", 0) == .5 \
						and left.size() == 3 and left[0].quantity == 1 and left[1].quantity == 100 and left[2].durability == 10
				"Antorcha":
					return action.action_type == "pickup_torch" and view.campfire_fire_timers.has(drop.id) \
						and view._torch_fuel(drop.id, 600) <= 120
			return false
		check([main, client, observer, late].all(matches), "same remaining contents after death: " + str(drop.name))
	late.free()
	await check_inherited_pickup(main, client, observer, ids["Lata de guiso abierta"], ids["Mochila pequena"])

func check_inherited_pickup(main: TestMain, client: TestMain, observer: TestMain, tin_id: String, bag_id: String) -> void:
	var picker := preload("res://scripts/RowboatRegression.gd").TestPlayer.new()
	observer.add_child(picker)
	observer.player = picker
	picker.inventory.name = "Inventory"
	picker._initializing = false
	var pid: int = observer.net.get_my_id()
	var proxy: Node3D = main.server_proxies[pid]
	proxy.set_meta("client_id", "picker")
	# Death scatters loot up to three metres from the body, beyond arm's reach.
	picker.position = observer.world_actions_by_id[tin_id].global_position + Vector3.BACK
	proxy.position = picker.position
	observer.handle_world_action_collect(observer.world_actions_by_id[tin_id], picker)
	check(await wait_for(func(): return main._pickup_claims.get(tin_id) == pid), "the loaded peer reserves the partial can")
	client.net.request_pickup_claim.rpc_id(1, tin_id)
	check(await wait_for(func(): return not picker._interact_busy and client.is_action_depleted(tin_id))
		and client.net.replies.get(tin_id) == false and not main._net_item_picked_up(tin_id, pid)
		and picker.inventory.items.size() == 1 and picker.inventory.items[0].durability == 5,
		"a contested half can is picked up exactly once")
	var spare := Item.create("Mochila pequena", "backpack", .8) as Item
	spare.stack_separated = true
	picker.inventory.items.append(spare)
	picker.position = observer.world_actions_by_id[bag_id].global_position + Vector3.BACK
	proxy.position = picker.position
	await observer.handle_world_action(observer.world_actions_by_id[bag_id], picker)
	check(await wait_for(func():
		return client.is_action_depleted(bag_id) and main.is_action_depleted(bag_id) \
			and proxy.get_meta("saved_backpack", "") == "Mochila pequena" \
			and proxy.get_meta("saved_inventory", []) == picker.inventory.to_array()),
		"equipping the inherited backpack synchronizes its final contents")
	var record: Dictionary = JSON.parse_string(JSON.stringify(main._collect_server_players().picker))
	for attempt in 2:
		var items: Array = picker.inventory.to_array()
		var bags: Array = picker.inventory.items.filter(func(it): return it.item_type == "backpack")
		var cans := items.filter(func(d): return d.type == "food")
		check(bags.size() == 2 and bags[0].contents.is_empty() and not bags[0].has_meta("equipped_slot")
			and bags[1].get_meta("equipped_slot", "") == "backpack" and bags[1].durability == 43 and bags[1].wetness == .5
			and bags[1].contents.size() == 1 and bags[1].contents[0].item_name == "Piedra"
			and bags[1].contents[0].quantity == 100 and picker.inventory.get_item_count("Palo") == 1
			and cans.size() == 2 and cans[0].durability == 5 and cans[1].durability == 10,
			"one full can, one half can and only overflow in the worn bag " + ("at pickup" if not attempt else "after JSON restore"))
		if attempt == 0:
			picker.inventory.items.clear()
			observer._apply_restored_inventory(record.inventory, 90, 70, 60, "", record.get("backpack", ""), "", -1, false, false, 0)
	check(not main._world_state_drops().any(func(d): return d.id in [tin_id, bag_id]),
		"a late join cannot collect the inherited items again")
	observer.player = null
	picker.free()

var failures := 0
func check(ok: bool, label: String) -> void:
	if not ok: failures += 1
	print("PASS: " if ok else "FAIL: ", label)

func probe(label: String) -> ProbeNet:
	var scope := Node.new()
	scope.name = label
	root.add_child(scope)
	var api := MultiplayerAPI.create_default_interface()
	api.root_path = scope.get_path()
	set_multiplayer(api, scope.get_path())
	var n := ProbeNet.new()
	n.name = "NetworkManager"
	scope.add_child(n)
	n.client_id = "pickup_regression_" + label
	n.join_game("ws://127.0.0.1:19081" if OS.get_cmdline_user_args().has("--websocket") else "127.0.0.1")
	return n

func _initialize() -> void: call_deferred("run")
func run() -> void:
	var server = root.get_node("NetworkManager")
	# Do not advertise the test world on the LAN or open UDP for a WebSocket run.
	var err: Error
	if OS.get_cmdline_user_args().has("--websocket"):
		var ws := WebSocketMultiplayerPeer.new()
		ws.outbound_buffer_size = 4 * 1024 * 1024
		ws.inbound_buffer_size = 1024 * 1024
		err = ws.create_server(19081, "127.0.0.1")
		server.peer = ws
	else:
		var enet := ENetMultiplayerPeer.new()
		enet.set_bind_ip("127.0.0.1")
		err = enet.create_server(GameConst.GAME_PORT, 2)
		server.peer = enet
	if err != OK:
		check(false, "loopback listener: " + error_string(err))
		quit(1)
		return
	server.multiplayer.multiplayer_peer = server.peer
	server.is_host = true
	server.is_connected = true
	server.players[1] = {"name": "Host", "pos": server.SPAWN_POS, "rot": 0.0, "ready": true}
	var main := TestMain.new()
	root.add_child(main)
	current_scene = main
	main.net = server
	main._world_resources_ready = true
	var a := probe("PickupA")
	var b := probe("PickupB")
	await create_timer(0.6).timeout
	var aid := a.multiplayer.get_unique_id()
	var bid := b.multiplayer.get_unique_id()
	check(server.players.has(aid) and server.players.has(bid), "two real clients registered")
	await check_bot_tree_chain(main, a, b)
	for id in [aid, bid]:
		var proxy := Node3D.new()
		main.add_child(proxy)
		proxy.set_meta("saved_inventory", [])
		main.server_proxies[id] = proxy
	var gesture := PlayerController.GroundGesture.packet("pickup", "floor|test", "Seta amanita", "food", 0.7)
	# Poses use unreliable_ordered. Send at the real 20 Hz cadence instead
	# of requiring one particular datagram to survive the initial sync.
	for _wait in range(40):
		a.sync_player_state.rpc_id(1, aid, Vector3.ZERO, 0.0, gesture, "", "", "")
		await create_timer(0.05).timeout
		if str(server.players[aid].get("anim", "")) == gesture and str(b.players.get(aid, {}).get("anim", "")) == gesture:
			break
	check(str(server.players[aid].get("anim", "")) == gesture and str(b.players.get(aid, {}).get("anim", "")) == gesture,
		"pickup identity and phase reach the host and the other real client unchanged")
	if OS.get_cmdline_user_args().has("--websocket"):
		check(server.can_send_snapshot(aid), "healthy WebSocket accepts snapshots")
		# Stop polling the receiver while filling the OS/TCP buffers. Production
		# must stop adding poses before the WebSocket's 4 MB queue is exhausted.
		multiplayer_poll = false
		var snapshot := {"_gen":0,"_total":1,"deer_test":{"t":"deer","x":1.0,"padding":"x".repeat(80000)}}
		var packet_bound := var_to_bytes(snapshot).size()+256 # RPC/WebSocket framing.
		for generation in 256:
			if not server.can_send_snapshot(aid): break
			snapshot["_gen"] = generation
			server.sync_animals.rpc_id(aid, snapshot)
		var queued_bytes: int = (server.peer as WebSocketMultiplayerPeer).get_peer(aid).get_current_outbound_buffered_amount()
		check(queued_bytes < int(server.SNAPSHOT_QUEUE_LIMIT)+packet_bound,
			"snapshot backlog stops within one packet of the configured limit (%d bytes)" % queued_bytes)
		check(not server.can_send_snapshot(aid), "queued wildlife snapshot applies backpressure")
		check(server.can_send_snapshot(bid), "slow client does not block healthy client")
		multiplayer_poll = true
		await create_timer(.6).timeout
		check(server.can_send_snapshot(aid), "snapshots resume after buffer drains")
		check(a.animals.has("deer_test"), "wildlife snapshot reaches WebSocket client")
	main._dropped_items.append({"id":"skin", "name":"Tocado de oso", "type":"clothing", "qty":1, "pos":Vector3.ZERO, "pelt":"bear"})
	a.request_pickup_claim.rpc_id(1, "skin")
	b.request_pickup_claim.rpc_id(1, "skin")
	await create_timer(0.25).timeout
	check(a.replies.has("skin") and b.replies.has("skin") and a.replies["skin"] != b.replies["skin"], "simultaneous claims have exactly one winner")
	var winner: ProbeNet = a if a.replies.get("skin", false) else b
	var loser: ProbeNet = b if winner == a else a
	var winner_id := winner.multiplayer.get_unique_id()
	check(not main._net_item_picked_up("skin", loser.multiplayer.get_unique_id()), "non-owner cannot commit a reserved pickup")
	# Failed local capacity check: release lets the other player try again.
	winner.release_pickup_claim.rpc_id(1, "skin")
	await create_timer(0.15).timeout
	check(not main._pickup_claims.has("skin"), "cancelled pickup releases reservation")
	winner.request_pickup_claim.rpc_id(1, "skin")
	await create_timer(0.15).timeout
	# Use the production RPC, not the probe's receiving override.
	winner.rpc_id(1, "item_picked_up", "skin")
	await create_timer(0.15).timeout
	check(main._depleted_action_ids.has("skin"), "owner commit depletes world item")
	check(not main._net_item_picked_up("skin", loser.multiplayer.get_unique_id()), "already depleted item rejects duplicate commit")
	var inv: Array = main.server_proxies[winner_id].get_meta("saved_inventory")
	check(inv.size() == 1 and inv[0].get("pelt_species") == "bear", "reconnect inventory preserves pelt species")
	var original: Array = [{"name":"Piedra", "type":"resource", "quantity":1}, {"name":"Tronco", "type":"resource", "quantity":1}]
	main._dropped_items.append({"id":"stash", "pos":Vector3.ZERO, "contents":original.duplicate(true)})
	a.backpack_take.rpc_id(1, "stash", 0, original)
	await create_timer(0.15).timeout
	b.backpack_take.rpc_id(1, "stash", 0, original)
	await create_timer(0.15).timeout
	check(a.gifts.size() == 1 and a.gifts[0]["name"] == "Piedra", "first stash withdrawal returns selected item")
	check(b.gifts.is_empty(), "stale stash selection never returns the shifted item")
	b.backpack_take.rpc_id(1, "stash", 0, [original[1]])
	await create_timer(0.15).timeout
	check(b.gifts.size() == 1 and b.gifts[0]["name"] == "Tronco", "refreshed stash selection succeeds")
	# Un refugio no pertenece al peer que lo construyó: cualquier jugador dentro
	# de alcance puede abrir el alijo, sacar y guardar por la ruta autoritativa.
	var sh_id := "foreign_shelter"
	var sh_contents: Array = [{"name":"Piedra", "type":"resource", "quantity":1}]
	var sh_action = main._create_world_action(sh_id, "shelter", "Refugio", Vector3.ZERO, Vector3(2.0, 1.5, 3.0), Color.WHITE, true, false)
	sh_action.set_meta("contents", sh_contents.duplicate(true))
	main._built_shelters.append({"id":sh_id, "pos":Vector3.ZERO, "yaw":0.0, "contents":sh_contents.duplicate(true), "pelt_lined":false, "camo_covered":false})
	main.server_proxies[bid].global_position = Vector3(20.0, 0.0, 0.0)
	b.backpack_take.rpc_id(1, sh_id, 0, sh_contents)
	await create_timer(0.15).timeout
	check(b.gifts.size() == 1, "out-of-range player cannot raid a shelter")
	main.server_proxies[bid].global_position = Vector3.ZERO
	b.backpack_take.rpc_id(1, sh_id, 0, sh_contents)
	await create_timer(0.15).timeout
	check(b.gifts.size() == 2 and b.gifts[1]["name"] == "Piedra", "non-owner takes an item from another shelter")
	check((sh_action.get_meta("contents", []) as Array).is_empty() and (main._built_shelters[0].get("contents", []) as Array).is_empty(), "shelter take persists authoritative contents")
	b.backpack_store.rpc_id(1, sh_id, Item.from_dict(original[1]).to_dict())
	await create_timer(0.15).timeout
	check((sh_action.get_meta("contents", []) as Array).size() == 1 and str(sh_action.get_meta("contents", [])[0].get("name", "")) == "Tronco", "non-owner stores an item in another shelter")
	check((main._built_shelters[0].get("contents", []) as Array).size() == 1, "shelter store persists authoritative contents")
	# Exercise the actual client handler: no optimistic inventory mutation.
	var client := TestMain.new()
	root.add_child(client)
	client.net = a
	a.client_world = client
	var actor := Actor.new()
	client.add_child(actor)
	var action := WorldAction.new()
	action.action_type = "pickup_item"
	action.action_id = "client_gate"
	action.set_meta("item_name", "Piedra")
	action.set_meta("item_type", "resource")
	client.add_child(action)
	main._dropped_items.append({"id":"client_gate", "name":"Piedra", "type":"resource", "qty":1, "pos":Vector3.ZERO})
	check(main._claim_world_pickup("client_gate", bid), "other player reserves client test item")
	client.handle_world_action_collect(action, actor)
	check(actor.inventory.items.is_empty(), "inventory unchanged while awaiting authority")
	await create_timer(0.25).timeout
	check(actor.inventory.items.is_empty() and not action.depleted and not actor._interact_busy, "denied claim leaves inventory and item untouched")
	main._pickup_claims.erase("client_gate")
	client.handle_world_action_collect(action, actor)
	actor._action_serial += 1
	actor._interact_busy = false
	await create_timer(0.25).timeout
	check(actor.inventory.items.is_empty() and not action.depleted and not main._pickup_claims.has("client_gate"),
		"cancelling while awaiting the server releases the claim and never starts the pickup")
	actor.inventory.max_weight = 0.0
	await client.handle_world_action_collect(action, actor)
	await create_timer(0.15).timeout
	check(not main._pickup_claims.has("client_gate") and not action.depleted, "full inventory releases claim without consuming item")
	actor.inventory.max_weight = 18.0
	await client.handle_world_action_collect(action, actor)
	await create_timer(0.15).timeout
	check(actor.inventory.items.size() == 1 and main._depleted_action_ids.has("client_gate"), "granted claim adds exactly one item and commits to server")
	check(not main._pickup_claims.has("client_gate"), "successful handler releases claim")
	await check_meals(main, a, b, actor)
	# world_action_completed respeta el claim: tala/construccion/desmontaje
	# commitean por esa RPC, no por item_picked_up.
	main._pickup_claims["treeX"] = aid
	main._pickup_claim_until["treeX"] = Time.get_ticks_msec() + 60000
	check(not main._net_world_action_completed("treeX", [], "", Vector3.ZERO, bid), "world_action_completed rejected for another peer's claim")
	# La reserva caduca: un peer vivo que nunca libera no bloquea para siempre.
	main._pickup_claim_until["treeX"] = Time.get_ticks_msec() - 1
	check(main._claim_world_pickup("treeX", bid), "expired claim can be re-taken by another peer")
	check(main._net_world_action_completed("treeX", [], "", Vector3.ZERO, bid), "new claim owner may complete its reserved action")
	# Tipos consumibles/de construccion recien cubiertos por el claim.
	for t in ["pick_fruit", "fell_tree", "fell_bush", "cut_log", "build_cabin", "shelter", "plant_seeds", "farm_plot"]:
		var wa := WorldAction.new()
		wa.action_type = t
		check(main._pickup_needs_claim(wa), "claim covers %s" % t)
		wa.free()
	# Revalidacion de alcance: quien se aleja durante el timer no commitea.
	var far_actor := Actor.new()
	client.add_child(far_actor)
	far_actor.global_position = Vector3(100.0, 0.0, 0.0)
	var wa_reach := WorldAction.new()
	wa_reach.action_id = "reach_a"
	wa_reach.action_type = "pickup_item"
	client.add_child(wa_reach)
	check(not main._actor_still_reaches(wa_reach, far_actor, 15.0), "walked-away actor fails commit reach check")
	far_actor.global_position = Vector3(1.0, 0.0, 0.0)
	check(main._actor_still_reaches(wa_reach, far_actor, 15.0), "near actor passes commit reach check")
	wa_reach.free()
	far_actor.free()
	client.free()
	a.close_connection()
	b.close_connection()
	server.close_connection()
	main.free()
	a.get_parent().queue_free()
	b.get_parent().queue_free()
	await process_frame
	print("failures=", failures)
	quit(1 if failures else 0)
