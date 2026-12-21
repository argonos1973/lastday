extends SceneTree

const ItemScript = preload("res://scripts/Item.gd")
const Lang = preload("res://scripts/GameLang.gd")

class TestPlayer extends "res://scripts/PlayerController.gd":
	func _ready() -> void:
		super._ready()
		# Only the explicit RMB and M events may move or interrupt the test actor.
		set_process_input(false)
	func _create_body() -> void:
		pass
	func _capture_mouse() -> void:
		pass

class TestWorld extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void:
		pass
	func _save_world_change_silent() -> void:
		pass

class TestNet extends Node:
	var is_connected := true
	var is_host := false
	var is_dedicated_server := false
	var peer = ENetMultiplayerPeer.new()
	var client_id := 77
	func get_my_id() -> int:
		return 77

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		print("FAIL: ", label)

func _count_name(player: Node, name: String) -> int:
	var total := 0
	for it in player.inventory.items:
		if str(it.item_name) == name:
			total += it.quantity
	return total

func _carried(actor: TestPlayer) -> Array:
	var cargo: Array = actor.inventory.to_array()
	# PlayerController continues to age the carried fish during both meals.
	for entry in cargo:
		entry.erase("spoilage")
	return cargo

func _slots_of(player: Node, name: String) -> Array:
	var out: Array = []
	for i in range(player.inventory.items.size()):
		if str(player.inventory.items[i].item_name) == name:
			out.append(i)
	return out

func _add_raw_stack(player: Node, name: String, weight: float, qty: int, use_value: float) -> void:
	var item = ItemScript.create(name, "food", weight, qty, use_value)
	player.inventory.items.append(item)

func _eat_fig_via_player(player: Node, idx: int) -> void:
	# HUD "Comer" path: select into the hand, then start consumption.
	var was_in_hand: bool = player.held_index == idx and player.hands != null and player.hands.has_item_in_hands()
	player._use_inventory_index(idx)
	if not was_in_hand and player.held_index == idx:
		player._eat_held_item()

func _press_eat(actor: TestPlayer) -> void:
	if DisplayServer.get_name() == "headless":
		actor._eat_action()
		return
	var event := InputEventKey.new()
	event.pressed = true
	event.keycode = KEY_M
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(event)

func _initialize() -> void:
	print("=== EatStackRegression ===")
	await process_frame  # root enters the tree after _initialize
	var player := TestPlayer.new()
	root.add_child(player)
	player.set_physics_process(false)
	player.stats.hunger = 50.0
	player.stats.thirst = 50.0

	# Case 1: one stack of 2 figs — eating must leave exactly 1.
	_add_raw_stack(player, "Higo", 0.10, 2, 12.0)
	var fig_idx: int = _slots_of(player, "Higo")[0]
	_eat_fig_via_player(player, fig_idx)
	check(player._consumption_pending, "Eat starts the consumption timer")

	# A second eat press during the animation must be ignored.
	player._eat_held_item()
	await create_timer(2.2).timeout
	check(_count_name(player, "Higo") == 1, "Stack of 2 figs leaves 1 after one eat (got %d)" % _count_name(player, "Higo"))

	# Case 2: two separate fig slots — eating one leaves the other intact.
	_add_raw_stack(player, "Higo", 0.10, 1, 12.0)
	_add_raw_stack(player, "Higo", 0.10, 1, 12.0)
	player.inventory.items[-2].set_meta("mark", "a")  # keep the two stacks distinct
	var fig_slots: Array = _slots_of(player, "Higo")
	check(fig_slots.size() == 3, "Separate fig slots stay unmerged (got %d slots)" % fig_slots.size())
	_eat_fig_via_player(player, fig_slots[0])
	await create_timer(2.2).timeout
	check(_count_name(player, "Higo") == 2, "Eating one fig of three total leaves 2 (got %d)" % _count_name(player, "Higo"))

	# Case 3: stack of 3 oranges — one eat leaves 2.
	_add_raw_stack(player, "Naranja", 0.20, 3, 20.0)
	var orange_idx: int = _slots_of(player, "Naranja")[0]
	_eat_fig_via_player(player, orange_idx)
	await create_timer(2.2).timeout
	check(_count_name(player, "Naranja") == 2, "Stack of 3 oranges leaves 2 after one eat (got %d)" % _count_name(player, "Naranja"))

	# Case 4: eating again only consumes another single unit.
	orange_idx = _slots_of(player, "Naranja")[0]
	player._use_inventory_index(orange_idx)  # already in hand → eats
	await create_timer(2.2).timeout
	check(_count_name(player, "Naranja") == 1, "Second eat of the held stack leaves 1 (got %d)" % _count_name(player, "Naranja"))

	# Case 5: a food pile on the ground with item_quantity > 1 loses ONE
	# unit per eat, and depletes only at zero.
	var world := TestWorld.new()
	root.add_child(world)
	player.reparent(world)
	world.player = player
	var pile = world._create_world_action("regression_fig_pile", "eat_food", "Higo", Vector3(5, 0, 5), Vector3.ONE, Color.WHITE, false, false)
	pile.set_meta("item_name", "Higo")
	pile.set_meta("item_type", "food")
	pile.set_meta("item_weight", 0.10)
	pile.set_meta("item_quantity", 3)
	pile.set_meta("item_use_value", 12.0)
	pile.set_meta("item_spoilage", 0.0)
	# El commit revalida el alcance: el comensal debe seguir junto a la pila.
	player.global_position = pile.global_position
	# The pickup gesture is followed by a separate timed meal.
	await world.handle_world_action_eat(pile, player)
	check(not pile.depleted and int(pile.get_meta("item_quantity", 0)) == 2, "Eating from a 3-fig pile leaves qty 2 (got %d, depleted=%s)" % [int(pile.get_meta("item_quantity", 0)), pile.depleted])
	check(world._dropped_items.size() == 1 and world._dropped_items[0].qty == 2, "Partial pile persists once with two figs")
	await world.handle_world_action_eat(pile, player)
	check(not pile.depleted and int(pile.get_meta("item_quantity", 0)) == 1, "Second eat leaves qty 1 (got %d, depleted=%s)" % [int(pile.get_meta("item_quantity", 0)), pile.depleted])
	check(world._dropped_items.size() == 1 and world._dropped_items[0].qty == 1, "Second meal updates the same pile")
	await world.handle_world_action_eat(pile, player)
	check(pile.depleted, "Third eat depletes the pile")
	# Drop tracking stays consistent: partial eats keep the entry, the last one removes it.
	check(world._dropped_items.is_empty(), "Depleted pile leaves no drop record")

	# Case 6: multiplayer client — a stale restore_player_inventory landing
	# during the 2s eat animation must cancel the pending eat rather than
	# consume an item the authoritative snapshot still contains.
	var mp_world := TestWorld.new()
	root.add_child(mp_world)
	var mp_net := TestNet.new()
	mp_world.add_child(mp_net)
	mp_world.net = mp_net
	var mp_player := TestPlayer.new()
	mp_world.add_child(mp_player)
	mp_player.set_physics_process(false)
	mp_world.player = mp_player
	_add_raw_stack(mp_player, "Higo", 0.10, 2, 12.0)
	var mp_idx: int = _slots_of(mp_player, "Higo")[0]
	_eat_fig_via_player(mp_player, mp_idx)
	# The eat is animating; a late restore with the server's pre-eat snapshot
	# (still 2 figs) replaces the inventory before the timer fires.
	var stale_inv: Array = [ItemScript.create("Higo", "food", 0.10, 2, 12.0).to_dict()]
	mp_world._apply_restored_inventory(stale_inv, 100.0, 60.0, 60.0, "", "", "", 0, false, false, 0.0, false, false, {})
	await create_timer(2.2).timeout
	check(_count_name(mp_player, "Higo") == 2, "Stale restore mid-eat cancels the eat, no item lost or duplicated (got %d)" % _count_name(mp_player, "Higo"))

	# Case 7: fish held in hand + M while looking at a ground mushroom must eat
	# the mushroom, not the held fish.
	var eat_world := TestWorld.new()
	root.add_child(eat_world)
	current_scene = eat_world  # _eat_action routes through get_tree().current_scene
	var eat_player := TestPlayer.new()
	eat_world.add_child(eat_player)
	eat_player.set_physics_process(false)
	eat_world.player = eat_player
	eat_player.stats.hunger = 50.0
	eat_player.stats.thirst = 50.0
	_add_raw_stack(eat_player, "Pez crudo", 0.55, 1, 24.0)
	_add_raw_stack(eat_player, "Seta", 0.05, 1, 8.0)
	var fish_idx: int = _slots_of(eat_player, "Pez crudo")[0]
	eat_player._select_held_item(fish_idx)
	check(eat_player.get_held_item() != null and str(eat_player.get_held_item().item_name) == "Pez crudo", "Fish is in hand")
	# Use the real reticle. The nearest food is not the one under the camera ray.
	eat_player.position = Vector3(30, 0, 30)
	eat_player.camera = Camera3D.new()
	eat_player.add_child(eat_player.camera)
	eat_player.camera.position = Vector3(0, 1.5, 2)
	eat_player.raycast = InteractionRaycast.new()
	eat_player.raycast.interaction_distance = eat_player.interaction_distance
	eat_player.camera.add_child(eat_player.raycast)
	var near_food = eat_world._create_world_action("other_food", "eat_food", "Higo", Vector3(30.45, 0, 29.35), Vector3.ONE * .2, Color.WHITE, false, false)
	near_food.set_meta("item_name", "Higo")
	near_food.set_meta("item_type", "food")
	var seta = eat_world._create_world_action("regression_seta", "eat_food", "Seta", Vector3(30, 0, 28), Vector3.ONE * .2, Color.WHITE, false, false)
	seta.set_meta("item_name", "Seta")
	seta.set_meta("item_type", "food")
	seta.set_meta("item_use_value", 8.0)
	seta.set_meta("item_spoilage", 0.0)
	eat_player.camera.look_at(seta.global_position + Vector3.UP * .1)
	await physics_frame
	await physics_frame
	check(eat_player._get_interaction_target() == seta, "Camera selects the aimed mushroom over nearer food")
	if DisplayServer.get_name() != "headless":
		# A second click on the same target must cancel, not start it again.
		var rmb := InputEventMouseButton.new()
		rmb.button_index = MOUSE_BUTTON_RIGHT
		rmb.pressed = true
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		eat_player._input(rmb)
		await process_frame
		await process_frame
		check(eat_player._interact_busy, "Right click starts the advertised ground action")
		eat_player._input(rmb)
		await create_timer(.2).timeout
		check(not eat_player._interact_busy and eat_player._ground_gesture == null
			and not seta.depleted and eat_player.stats.hunger == 50.0,
			"Right click during pickup cancels without immediately restarting the action")
	_press_eat(eat_player)
	await create_timer(PlayerController.GroundGesture.DURATION + .35).timeout
	check(eat_player._ground_gesture != null and eat_player._ground_gesture.phase == "eat",
		"Second press is during the actual meal")
	_press_eat(eat_player)
	var timeout := create_timer(5.0)
	while eat_player._interact_busy and timeout.time_left > 0.0:
		await process_frame
	check(not eat_player._interact_busy, "Targeted meal completes before the next action")
	check(_count_name(eat_player, "Pez crudo") == 1, "M on a targeted mushroom keeps the held fish (got %d)" % _count_name(eat_player, "Pez crudo"))
	check(seta.depleted and not near_food.depleted, "M eats only the targeted mushroom")
	check(_count_name(eat_player, "Seta") == 1, "The mushroom in the pack is untouched")

	# Case 8: C can still collect nearby food, but looking away makes M use the hand.
	eat_player.camera.rotation = Vector3.ZERO
	await physics_frame
	check(eat_player._get_aimed_interaction_target() == null, "Nothing under the reticle")
	var nearby = eat_player._get_interaction_target()
	check(nearby == near_food, "Proximity pickup still works without aiming")
	var prompt: String = eat_player.raycast.get_default_text(nearby, eat_player)
	check(prompt.contains("[C]") and not prompt.contains("[M]") and prompt.contains(Lang.t("Clic derecho", "Right click")),
		"Nearby food advertises right-click eating and C, not the reticle-only M")
	near_food.set_meta("item_quantity", 3)
	near_food.set_meta("item_weight", 0.10)
	near_food.set_meta("item_use_value", 12.0)
	eat_player.inventory.max_slots = eat_player.inventory.get_stored_count()
	eat_player.inventory.max_weight = eat_player.inventory.get_total_weight()
	eat_player.stats.hunger = 30.0
	var before := _carried(eat_player)
	var held = eat_player.get_held_item()
	var right := InputEventMouseButton.new()
	right.button_index = MOUSE_BUTTON_RIGHT
	right.pressed = true
	eat_player._on_game_mouse_button_pressed(right)
	check(eat_player._interact_busy, "RMB starts a nearby meal without exact aim")
	await _finish_ground_action(eat_player)
	check(near_food.get_meta("item_quantity") == 2 and eat_player.stats.hunger == 42.0
		and _carried(eat_player) == before and eat_player.get_held_item() == held,
		"RMB eats one nearby fig without collecting it or using the held fish, even at capacity")
	await _vicinity_meal(eat_world, eat_player, near_food)
	_press_eat(eat_player)
	await process_frame
	await process_frame
	_press_eat(eat_player)
	await create_timer(2.2).timeout
	check(_count_name(eat_player, "Pez crudo") == 0, "M with no target eats the held fish (got %d)" % _count_name(eat_player, "Pez crudo"))
	check(not near_food.depleted and not eat_player._interact_busy, "M does not start a nearby ground transaction")

	# Case 9: M with EMPTY hands must never pull food straight from inventory.
	_add_raw_stack(eat_player, "Higo", 0.10, 2, 12.0)
	eat_player.clear_hands()
	_press_eat(eat_player)
	await create_timer(2.2).timeout
	check(_count_name(eat_player, "Higo") == 2, "M with empty hands eats nothing from inventory (got %d)" % _count_name(eat_player, "Higo"))
	check(not near_food.depleted and not eat_player._interact_busy, "Empty hands do not consume nearby food either")

	# Picking up is still a distinct action, even after the first two bites.
	eat_player.equipped_backpack = "Mochila pequena"
	eat_player.refresh_carry_capacity()
	var hunger: float = eat_player.stats.hunger
	eat_player._collect()
	await _finish_ground_action(eat_player)
	check(near_food.depleted and _count_name(eat_player, "Higo") == 3 and eat_player.stats.hunger == hunger,
		"C collects the last fig without eating it")

	player.free()
	world.free()
	eat_player.free()
	eat_world.free()
	mp_player.free()
	mp_world.free()
	if failures == 0:
		print("EatStackRegression: ALL PASS")
	else:
		print("EatStackRegression: %d FAILURES" % failures)
	quit(1 if failures > 0 else 0)

func _finish_ground_action(actor: TestPlayer) -> void:
	var until := create_timer(6.0)
	while actor._interact_busy and until.time_left > 0:
		await process_frame
	check(not actor._interact_busy, "Ground action completed")

func _vicinity_meal(world: TestWorld, actor: TestPlayer, food: WorldAction) -> void:
	var day := DayNightCycle.new()
	world.add_child(day)
	day.set_process(false)
	var hud := preload("res://scripts/HUD.gd").new()
	world.add_child(hud)
	world.hud = hud
	hud.setup(actor, day, world)
	hud.set_process(false)
	hud.toggle_inventory()
	await create_timer(.35).timeout
	var screen = hud.survival_inventory
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_RIGHT
	click.pressed = true
	for card in screen.vicinity.get_children():
		if card.get_script() == preload("res://scripts/InventoryCard.gd") and card.payload.get("world") == food:
			card._gui_input(click)
			break
	var idx := -1
	var has_pickup := false
	for i in screen.menu.item_count:
		if screen.menu.get_item_text(i) == Lang.t("Comer", "Eat"):
			idx = screen.menu.get_item_id(i)
		if screen.menu.get_item_text(i) == Lang.t("Recoger", "Pick up"):
			has_pickup = true
	check(screen.menu.visible and idx >= 0 and has_pickup, "Right-click vicinity card offers Eat and Pick up")
	if idx < 0:
		return
	var original := food.position
	food.position += Vector3.RIGHT * 8
	screen.menu.id_pressed.emit(idx)
	check(not actor._interact_busy and hud.inventory_visible, "Stale menu cannot start a distant meal")
	food.position = original
	var before := _carried(actor)
	var held = actor.get_held_item()
	screen.menu.id_pressed.emit(idx)
	screen.menu.hide()
	check(actor._interact_busy and not hud.inventory_visible, "The selected card starts direct eating and closes the inventory")
	await _finish_ground_action(actor)
	check(food.get_meta("item_quantity") == 1 and actor.stats.hunger == 54.0 and _carried(actor) == before and actor.get_held_item() == held,
		"Menu consumes one portion of the chosen pile with unchanged inventory")
	for name in ["Lata de atun", "Pez crudo"]:
		check(WorldAction.pickup_kind(name, "food") == "pickup_item", name + " still requires preparation")
	check(WorldAction.pickup_kind("Lata de atun abierta", "food") == "eat_food", "Open tins allow direct eating")
