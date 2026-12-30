extends SceneTree
## Run graphically, both with and without -- --cloud-mode.
## No world generation, network connection, model loading or save writes.

const Card = preload("res://scripts/InventoryCard.gd")
const Lang = preload("res://scripts/GameLang.gd")

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void:
		pass
	func _save_world_change_silent() -> void:
		pass

class Actor extends "res://scripts/PlayerController.gd":
	func _ready(): pass
	func _process(_delta): pass
	func _physics_process(_delta): pass

var errors := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world := World.new()
	root.add_child(world)
	current_scene = world
	var actor := Actor.new()
	world.add_child(actor)
	actor.set_process_input(false)
	actor.camera = Camera3D.new()
	actor.add_child(actor.camera)
	var cloud := preload("res://scripts/GraphicsSettings.gd").cloud_mode()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Requires a graphical display with mouse capture")
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(40, 10)
	actor._input(motion)
	var before_escape := actor.rotation.y
	check(absf(before_escape) > 0.01, "Captured movement turns the real player")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	actor._input(escape)
	escape.echo = true
	actor._input(escape)
	if cloud:
		check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Browser Escape must not leave the cloud game uncaptured")
		actor._input(motion)
		check(absf(actor.rotation.y - before_escape) > 0.01, "Camera still turns after browser Escape and recapture")
	else:
		check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Desktop Escape behavior stays unchanged")
	# Menus explicitly release the game's cursor; camera input must respect it.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var menu_yaw := actor.rotation.y
	actor._input(motion)
	check(is_equal_approx(actor.rotation.y, menu_yaw), "Visible menu cursor does not turn the camera")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(motion)
	check(absf(actor.rotation.y - menu_yaw) > 0.01, "Closing a menu restores camera movement")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	await inventory_mouse(world, actor)
	world.free()
	print("CLOUD_MOUSE_ERRORS=", errors, " cloud=", cloud)
	quit(1 if errors else 0)

## Exercise the actual HUD and GUI delivery across window focus changes.
func inventory_mouse(world: Node3D, actor: PlayerController) -> void:
	world.player = actor
	actor.inventory = Inventory.new()
	actor.add_child(actor.inventory)
	actor.stats = SurvivalStats.new()
	actor.add_child(actor.stats)
	var water = preload("res://scripts/Item.gd").create("Botella de agua", "water", 1.0)
	actor.inventory.items.append(water)
	var fruit: WorldAction = world._create_world_action("menu_fruit", "eat_food", "Higo",
		Vector3.FORWARD, Vector3.ONE, Color.WHITE, false, false)
	fruit.set_meta("item_name", "Higo")
	fruit.set_meta("item_type", "food")
	fruit.set_meta("item_quantity", 2)
	fruit.set_meta("item_use_value", 12.0)
	var day := DayNightCycle.new()
	world.add_child(day)
	day.set_process(false)
	var hud := preload("res://scripts/HUD.gd").new()
	world.add_child(hud)
	world.hud = hud
	world._mp_session = true
	hud.setup(actor, day, world)
	check(hud._geo_http == null and hud._geo_lat == GameConst.WORLD_LATITUDE and hud._geo_lon == GameConst.WORLD_LONGITUDE,
		"Joining the world uses the sky observer for weather without geolocating the player")
	world._mp_session = false # The inventory fixture has no remote pickup authority.
	hud.set_process(false)
	actor.set_process_input(true)
	root.grab_focus()
	await create_timer(.2).timeout
	hud.toggle_inventory()
	await create_timer(.4).timeout
	check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Opening the real inventory releases the native cursor")
	actor._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await process_frame
	await process_frame
	check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Restoring window focus keeps the inventory cursor free")
	var screen = hud.survival_inventory
	var card: Control
	for node in screen.find_children("*", "PanelContainer", true, false):
		if node is Card and node.payload.get("item") == water:
			card = node
			break
	check(card != null, "The real inventory contains the carried bottle")
	if card != null:
		await click_at(card.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
		check(screen.menu.visible, "A real right click opens the bottle's inventory actions")
		screen.menu.hide()
	await take_in_hand(screen, actor, fruit)
	var close: Button
	for button in screen.find_children("*", "Button", true, false):
		if button.text.begins_with("CERRAR"):
			close = button
			break
	check(close != null, "The inventory has its real close button")
	if close != null:
		await click_at(close.get_global_rect().get_center(), MOUSE_BUTTON_LEFT)
	await create_timer(.3).timeout
	check(not hud.inventory_visible, "A real left click closes the inventory")
	check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Closing the real inventory restores camera capture")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	actor.is_puppet = true
	actor._capture_mouse()
	check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "A remote character never captures the local cursor")
	actor.is_puppet = false

func take_in_hand(screen, actor: PlayerController, fruit: WorldAction) -> void:
	var target: Control
	for node in screen.vicinity.get_children():
		if node is Card and node.payload.get("world") == fruit:
			target = node
	check(target != null, "Nearby fruit appears in the real inventory")
	if target == null:
		return
	actor.stats.hunger = 40
	await click_at(target.get_global_rect().get_center(), MOUSE_BUTTON_RIGHT)
	var popup: PopupMenu = screen.menu
	var label := Lang.t("Coger en la mano", "Take in hand")
	var option := -1
	for i in popup.item_count:
		if popup.get_item_text(i) == label:
			option = i
	check(popup.visible and option >= 0, "Right-clicked food offers a separate hand action")
	if not popup.visible or option < 0:
		popup.hide()
		return
	popup.set_focused_item(option)
	# Send both edges to the window so Godot routes Enter to the popup.
	for pressed in [true, false]:
		var confirm := InputEventKey.new()
		confirm.keycode = KEY_ENTER
		confirm.physical_keycode = KEY_ENTER
		confirm.pressed = pressed
		Input.parse_input_event(confirm)
	await process_frame
	await process_frame
	check(not popup.visible and actor._interact_busy, "Enter starts the hand pickup through the popup")
	await create_timer(PlayerController.GroundGesture.DURATION + .4).timeout
	var held: Item = actor.get_held_item()
	check(held != null and held.item_name == "Higo" and fruit.depleted and actor.stats.hunger == 40
		and actor.inventory.get_item_count("Higo") == 2, "Hand pickup does not eat or duplicate the stack")
	screen.refresh()
	check(screen.visible and not popup.visible and screen.nearby().is_empty()
		and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Pickup leaves the inventory usable and removes its world card")
	var shown := 0
	for node in screen.find_children("*", "PanelContainer", true, false):
		if held != null and node is Card and node.payload.get("item") == held:
			shown += int(node.payload.get("qty", held.quantity))
	check(shown == 2, "The hand card and the stored remainder account for exactly two units")

## Deliver pointer motion and both button edges through the viewport's GUI.
func click_at(point: Vector2, button: MouseButton) -> void:
	point = root.get_final_transform() * point
	var move := InputEventMouseMotion.new()
	move.position = point
	move.global_position = point
	Input.parse_input_event(move)
	# Queue both edges together. A native mouse move between them turns a
	# synthetic click into a drag off the button on an active desktop.
	for pressed in [true, false]:
		var click := InputEventMouseButton.new()
		click.position = point
		click.global_position = point
		click.button_index = button
		click.pressed = pressed
		Input.parse_input_event(click)
	await process_frame
	await process_frame
