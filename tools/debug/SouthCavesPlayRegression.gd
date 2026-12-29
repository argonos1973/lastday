extends "res://tools/debug/ServerWorldRegression.gd"
## A small client world with real player interactions and the same rock as
## the full-map traversal. No save files, listeners or external services.
const Caves = preload("res://scripts/SouthCaves.gd")
const HOME := "cave_cache_north"
const PIT := "cave_fire_north"
const REST := Caves.ORIGIN + Caves.CAMPS[HOME]["rest"]
const WEST := Caves.ORIGIN + Vector3(-12,0,6)

class Player extends PlayerController:
	func _add_starting_items() -> void: pass
	func _capture_mouse() -> void: pass

class MemorySaves extends Node:
	var snapshot: Dictionary
	func has_server_save() -> bool: return true
	func load_server_game() -> Dictionary: return snapshot

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	super.check(ok, label)

func make_world(server := false, preload_save := false) -> World:
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	world.net.is_dedicated_server = server
	world.net.is_host = server
	world.net.is_connected = server
	root.add_child(world)
	current_scene = world
	if preload_save:
		SaveGameHooks.preload_saved_world_state(world)
	world._create_invisible_collision_box("Soil", Caves.ORIGIN - Vector3.UP, Vector3(90,1,100))
	world.south_caves = Caves.new()
	world.south_caves.setup(world, server)
	world._world_resources_ready = true
	if not server:
		var actor := Player.new()
		world.player = actor
		world.add_child(actor)
		actor.set_physics_process(false)
		actor.set_process(false)
		actor.set_process_input(false)
		actor.collision_layer = 0
		actor.collision_mask = 5
		actor.item_dropped.connect(world._on_item_dropped)
		actor.position = REST
	return world

func aim(actor: PlayerController, target: Node3D) -> bool:
	var p: Vector3 = target.global_position
	actor.look_at(Vector3(p.x, actor.position.y, p.z))
	actor.camera.position = Vector3.UP * 1.6
	actor.camera.look_at(p + Vector3.UP * .1)
	return actor._get_interaction_target() == target

func run() -> void:
	root.get_node("SaveGameManager").free()
	var saves := MemorySaves.new()
	saves.name = "SaveGameManager"
	root.add_child(saves)
	var world := make_world()
	await physics_frame
	await physics_frame
	var actor: PlayerController = world.player
	await _furnishings(world, actor)
	await _flames(world, actor)
	await _water(world, actor)
	await _remote_sleepers(world)
	var cot := world.south_caves.beds[0].bed_position
	actor.global_position = REST
	actor.stats.sleep = 44
	actor.start_sleep(cot, true)
	var game: Dictionary = JSON.parse_string(JSON.stringify({
		"player": SaveGameHooks.collect_player_data(actor), "world": SaveGameHooks.collect_world_data(world)}))
	var expected: Array = game.world.built_shelters[0].contents
	check(game.world.built_shelters.size() == 2 and not expected.is_empty() and game.world.built_campfires.size() == 2
		and game.world.lit_campfires.size() == 1 and game.world.depleted_action_ids.has(PIT), "JSON contains both chests, the spent pit and the new fire")
	world.free()
	await process_frame
	var local := make_world()
	SaveGameHooks.apply_saved_world_data(local, game.world)
	SaveGameHooks.apply_saved_player_data(local.player, game.player)
	await process_frame
	check(local.player.position.is_equal_approx(cot) and local.player.stats.sleep == 44
		and local.player.inventory.has_item_name("Cerillas", 1), "Single-player restoration keeps the person and gear inside")
	check(local.player.is_sleeping and local.player.is_sleeping_on_bed and local.player.collision_mask == 0,
		"Loading while asleep keeps the cot and its recovery bonus")
	local.player.stop_sleep()
	check(local.player.collision_mask == 5, "Waking after a reload restores the player's collision")
	local.player.position = WEST
	local._apply_restored_inventory(game.player.inventory, 90, 90, 90, "", "", "", -1, true, false, 0)
	check(local.player.is_sleeping and not local.player.is_sleeping_on_bed and local.player.collision_mask == 5,
		"Reconnecting on the gallery floor does not turn it into a bed")
	local.player.stop_sleep()
	_check_restore(local, expected)
	await _restock(local, local.player)
	local.free()
	await process_frame
	saves.snapshot = {"world": game.world}
	var server := make_world(true, true)
	server._load_server_world_state()
	_check_restore(server, expected)
	# The cache is shared with the client above. SouthCavesRegression
	# checks the dedicated resource cache in a fresh process.
	check(server.find_children("*", "VisualInstance3D", true, false).is_empty()
		and server.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(),
		"Dedicated restoration creates no presentation nodes")
	_server_rules(server)
	server.net.is_connected = false
	server.net.is_host = false
	server.net.is_dedicated_server = false
	server.free()
	await process_frame
	print("SOUTH_CAVES_PLAY_ERRORS=", failures)
	quit(int(failures > 0))

func _remote_sleepers(world: World) -> void:
	# The model can become ready between two pose packets, on either side of the aisle.
	for pid in [-2, 901]:
		await process_frame
		var cot: Vector3 = world.south_caves.beds[0 if pid < 0 else 3].bed_position
		var yaw := Caves.cot_yaw(cot)
		world.net.players[pid] = {"pos": cot, "rot": yaw, "sleeping": true, "offline": pid < 0,
			"anim": world.player.third_person_sleep_animation if pid < 0 else "sleep",
			"equipped_clothing": "Camiseta,Pantalones,Zapatillas"}
		world._spawn_remote_player(pid)
		world._process_pending_puppets()
		world._update_remote_players(1.0 / 60.0, false)
		var actor: PlayerController = world.remote_players[pid]
		var rig := actor._spine_skeleton
		var head := rig.to_global(rig.get_bone_global_pose(actor._head_bone_idx).origin) - cot
		check(actor.is_sleeping and actor.position.is_equal_approx(cot) and is_equal_approx(actor.rotation.y, yaw)
			and head.y > 0.0 and head.y < .5 and head.x * signf(cot.x - Caves.ORIGIN.x) > .7,
			"First visible pose on the mattress, head toward the headboard: %d %s" % [pid, head])
		var mixer := actor.third_person_animation_player
		mixer.advance(.05)
		world._update_remote_players()
		check(mixer.current_animation == actor.third_person_sleep_animation and is_equal_approx(mixer.current_animation_position, .05),
			"The first network refresh continues sleep without restarting it")
		world.net.players.erase(pid)
		world._prune_remote_players()

func _restock(world: World, actor: PlayerController) -> void:
	var site: Vector3 = Caves.ORIGIN + Caves.CAMPS[HOME].pit
	var rings := world.south_caves.get_node_or_null("Hearths")
	check(rings != null and rings.get_child_count() == Caves.CAMPS.size(), "One stone ring per camp after reloading")
	for camp: Dictionary in Caves.CAMPS.values():
		var ring := world.south_caves.get_node_or_null("Hearths/" + camp.fire_id) as MeshInstance3D
		check(ring != null and ring.mesh != null and ring.is_visible_in_tree()
			and ring.global_position.is_equal_approx(Caves.ORIGIN + camp.pit), "Stone ring stays at " + camp.fire_id)
	actor.position = site + Vector3(.35, 0, 1.65)
	actor.rotation = Vector3.ZERO
	actor.inventory.items = [Item.create("Tronco", "resource", 1, 4), Item.create("Palo", "resource", .3, 2)]
	var before := world._built_campfires.size()
	await actor._craft_campfire()
	check(world._built_campfires.size() == before + 1 and world._built_campfires.back().pos.is_equal_approx(site)
		and actor.inventory.get_item_count("Tronco") == 2, "Fresh wood fits the empty stone ring without free fuel")
	var fuel := world.get_node_or_null("PlayerCampfire_" + world._built_campfires.back().id) as MeshInstance3D
	var other := world.get_node_or_null("PlayerCampfire_cave_fire_south") as MeshInstance3D
	check(fuel != null and other != null and fuel.mesh == other.mesh and fuel.global_position.is_equal_approx(site),
		"A replacement fire adds only the fuel mesh, not a second ring")
	actor.cancel_active_action()
	await actor._craft_campfire()
	check(world._built_campfires.size() == before + 1 and actor.inventory.has_item_name("Palo")
		and actor.inventory.get_item_count("Tronco") == 2, "An occupied hearth cannot consume a second load")

func _furnishings(world: World, actor: PlayerController) -> void:
	var chest: WorldAction = world.world_actions_by_id[HOME]
	check(world.south_caves.beds.size() == 4 and world._stash_capacity_for(chest) == Caves.STORE_CAPACITY,
		"Four cots and two permanent storerooms")
	var layer := CanvasLayer.new()
	world.add_child(layer)
	world.hud = layer
	check(aim(actor, chest), "The player's reticle selects the chest, not the neighboring cots")
	actor._interact()
	check(world._backpack_action == chest and is_instance_valid(world._backpack_panel), "Interaction opens the chest inventory")
	if world._backpack_action != chest:
		return
	var original: Array = chest.get_meta("contents").duplicate(true)
	world._backpack_take(0)
	check(actor.inventory.has_item_name("Lata de guiso", 1) and chest.get_meta("contents")[0].quantity == 1,
		"Withdraw one ration")
	world._backpack_store(actor.inventory.items.find_custom(func(it): return it.item_name == "Lata de guiso"))
	check(not actor.inventory.has_item_name("Lata de guiso", 1) and chest.get_meta("contents") == original, "Deposit the ration without changing its stack")
	world._backpack_take(3)
	check(actor.inventory.has_item_name("Cerillas", 1), "Withdraw the box of matches")
	actor.position = WEST
	world._backpack_take(0)
	check(not actor.inventory.has_item_name("Lata de guiso", 1) and world._backpack_action == null,
		"Walking away closes the stash instead of transferring loot")
	world.hud = null
	layer.queue_free()
	await process_frame
	for bed: BedInteractable in world.south_caves.beds:
		var camp: Dictionary = Caves.CAMPS[HOME if bed.global_position.z < Caves.ORIGIN.z else "cave_cache_south"]
		actor.position = Caves.ORIGIN + camp.rest
		actor.stats.sleep = 12.0
		check(aim(actor, bed), "Bed is reachable from its aisle: " + bed.name)
		actor._interact()
		actor._physics_process(.15)
		check(actor.is_sleeping_on_bed and actor.global_position.is_equal_approx(bed.bed_position)
			and actor.stats.sleep > 12.0 and world._is_player_in_house(actor.position), "Sleep and recover on " + bed.name)
		_check_sleep_pose(actor, bed)
		actor.stop_sleep()
		check(actor.collision_mask == 5 and not actor.test_move(actor.global_transform, Vector3.RIGHT * .03),
			"Wake with full collision and clearance")

func _check_sleep_pose(actor: PlayerController, bed: BedInteractable) -> void:
	var frame := AABB()
	for child in bed.get_parent().get_children():
		if child.scene_file_path != World.BED_MODEL_PATH or child.position.distance_to(bed.position) > 1:
			continue
		var visual: MeshInstance3D = child.find_children("*", "MeshInstance3D", true, false).front()
		frame = visual.global_transform * visual.get_aabb()
	var player := actor.third_person_animation_player
	var skel := actor._find_skeleton(actor.third_person_model)
	var fits := frame.size.x > 3 and frame.size.z > 1.3 and Caves.on_cot(actor.position)
	player.advance(.4)
	for sample in 12:
		player.seek(player.current_animation_length * sample / 12.0, true)
		skel.force_update_all_bone_transforms()
		for i in skel.get_bone_count():
			var bone := skel.to_global(skel.get_bone_global_pose(i).origin)
			var delta := (bone - frame.get_center()).abs()
			fits = fits and delta.x < frame.size.x * .5 - .08 and delta.z < frame.size.z * .5 - .08 \
				and bone.y < actor.position.y + .65
	check(fits, "Whole sleeping animation fits the rendered frame: " + bed.name)

func _flames(world: World, actor: PlayerController) -> void:
	var pit: WorldAction = world.world_actions_by_id[PIT]
	actor.position = pit.position + Vector3.LEFT * 1.7
	actor._select_held_item(actor.inventory.items.find_custom(func(it): return it.item_name == "Cerillas"))
	check(aim(actor, pit), "Aim at a prepared fire")
	await world.handle_world_action(pit, actor)
	check(pit.action_type == "cook" and pit.get_meta("lit", false) and actor.get_held_item().durability == 9,
		"Timed ignition consumes one charge and enables cooking")
	if not pit.get_meta("lit", false):
		return
	actor.stats.body_temperature = 35
	actor.stats.wetness = .8
	world._apply_campfire_effect(actor, .3)
	check(actor.stats.body_temperature > 35 and actor.stats.wetness < .8, "The fire warms and dries the player")
	var flame: String = pit.get_meta("fire_name")
	var smoke: Vector3 = world.get_node(flame + "Light/FireVisuals").smoke_origin
	check(smoke.y > 7 and not Caves.inside(smoke), "Smoke above the ridge, heat in the room")
	world._extinguish_fires_in_rain(10)
	check(world.campfire_fire_timers.has(flame), "Downpour does not extinguish a sheltered fire")
	actor.inventory.add_item(Item.create("Pez ensartado", "food", .45))
	var slots: int = actor.inventory.max_slots
	actor.inventory.max_slots = actor.inventory.get_stored_count()
	await world.handle_world_action(pit, actor)
	check(actor.inventory.has_item_name("Pez cocinado") and not actor.inventory.has_item_name("Pez ensartado"),
		"Cooking a single skewer reuses its inventory slot")
	actor.inventory.max_slots = slots
	actor.inventory.add_item(Item.create("Carne ensartada", "food", .45))
	actor._select_held_item(actor.inventory.items.size() - 1)
	create_timer(.2).timeout.connect(func():
		world.campfire_fire_timers[flame] = 0
		world._tick_campfire_fires(false))
	await world.handle_world_action(pit, actor)
	check(actor.inventory.has_item_name("Carne ensartada") and not actor.inventory.has_item_name(GameConst.COOKED_MEAT[""][0]),
		"If the wood burns out during cooking the raw skewer is not spent")
	check(world.is_action_depleted(PIT) and not world.world_actions_by_id.has(PIT), "Prepared wood is finite")
	actor.clear_hands()
	actor.position = WEST
	actor.rotation = Vector3.ZERO
	actor.cancel_active_action()
	check(actor.inventory.add_item(Item.create("Tronco", "resource", 1, 2))
		and actor.inventory.add_item(Item.create("Palo", "resource", .3)), "Carry enough wood to replace a spent pit")
	await actor._craft_campfire()
	var replacement: Dictionary = world._built_campfires.back()
	print("CAVE new pit=",replacement, " busy=",actor.is_performing_interruptible_action(), " slots=",actor.inventory.get_stored_count(),"/",actor.inventory.max_slots)
	check(replacement.id.begins_with("player_campfire_") and absf(replacement.pos.y - WEST.y) < .05
		and not actor.inventory.has_item_name("Tronco", 1), "The player crafts a new pit on the gallery floor, not the roof")
	if replacement.id.begins_with("player_campfire_"):
		world._net_campfire_lit(replacement.id, "west_flame", replacement.pos)
		world.campfire_fire_timers.west_flame = Time.get_ticks_msec() + 75000
	world._on_item_dropped("Palo", "resource", .3, 1, 0, WEST)

func _water(world: World, actor: PlayerController) -> void:
	var tap: WorldAction = world.world_actions_by_id[Caves.PUMP_ID]
	actor.position = Caves.PUMP_STAND
	actor.stats.thirst = 50
	check(aim(actor, tap), "Pump visible and reachable at the east spring")
	actor._interact()
	world._tick_drink_hold(1.1)
	check(actor.stats.thirst > 50 and not actor.stats.sick, "Player drinks potable water")
	actor.cancel_active_action()
	actor.inventory.add_item(Item.create("Botella de plastico", "resource", .1))
	actor._select_held_item(actor.inventory.items.size() - 1)
	await world.handle_world_action(tap, actor)
	check(actor.inventory.has_item_name("Botella de agua llena", 1), "Refill while facing the pump")

func _check_restore(world: World, expected: Array) -> void:
	var label := "Dedicated" if world.net.is_dedicated_server else "Local"
	check(world.world_actions_by_id[HOME].get_meta("contents") == expected and world._built_shelters.is_empty()
		and world.south_caves.homes[HOME].contents == expected, label + " restores supplies without generating a lean-to")
	check(not world.world_actions_by_id.has(PIT) and world._built_campfires.size() == 2
		and world.get_node_or_null("PlayerCampfire_" + PIT) == null, label + " does not recreate spent wood")
	var remaining := int(world.campfire_fire_timers.get("west_flame", 0)) - Time.get_ticks_msec()
	check(remaining > 0 and remaining <= 75000 and world.campfire_positions.size() == 1,
		label + " preserves remaining burn time")
	check(world._dropped_items.filter(func(d): return d.name == "Palo" and world._entry_position(d).distance_to(WEST) < .1).size() == 1,
		label + " retains loose supplies on the gallery floor")

func _server_rules(world: World) -> void:
	var proxy := Node3D.new()
	world.add_child(proxy)
	world.server_proxies[45] = proxy
	proxy.position = REST
	var bed: BedInteractable = world.south_caves.beds[0]
	world._server_saved_players["offline"] = {"sleeping": true, "pos": bed.bed_position}
	check(not world.south_caves.allow_use(str(bed.name), proxy)
		and world.south_caves.free_cot(HOME, proxy) == world.south_caves.beds[1].bed_position,
		"After a restart, an offline sleeper without a proxy still has a cot")
	var rock := Caves.ORIGIN + Vector3(0,0,6)
	var fire: WorldAction = world.world_actions_by_id.cave_fire_south
	check(not world._net_shelter_dismantled(HOME, 45) and not world._net_item_picked_up(HOME, 45)
		and not world._claim_world_pickup(HOME, 45), "A chest cannot be taken, reserved or dismantled")
	check(not world._net_campfire_built("buried", rock, 45) and not world._net_campfire_built(PIT, REST, 45),
		"Cannot build inside a rock or recreate a spent permanent fire")
	proxy.position = fire.position + Vector3.LEFT * 6
	check(not world._net_campfire_lit(fire.action_id, "too_far", fire.position, 45), "Remote ignition respects the player's physical reach")
	proxy.position = WEST
	check(not world._net_campfire_built("unpaid", WEST, 45) and not world.world_actions_by_id.has("unpaid"),
		"Building a new pit requires real fuel, even for a nearby player")
	check(not Caves.reaches(proxy, Caves.ORIGIN + Vector3(12,0,6), 25),
		"Being under the same roof never grants reach through the central pillar")
