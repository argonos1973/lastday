extends SceneTree
const Fixture = preload("res://tools/debug/EastCoastRegression.gd")
const Coast = preload("res://scripts/EastCoast.gd")
var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	errors += int(not ok)

func capture(filename: String) -> void:
	var directory := "res://build/tmp/aurora-preview"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			directory = arg.trim_prefix("--preview-output=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(directory))
	root.get_texture().get_image().save_png(directory.path_join(filename))

func press_boat_key(actor, code: Key, shift := false) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.pressed = true
	key.shift_pressed = shift
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(key)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func sailing_key(code: Key, down: bool, shift := false, echo := false) -> void:
	var key := InputEventKey.new()
	key.keycode = code
	key.physical_keycode = code
	key.unicode = 48 if code == KEY_KP_0 else (code if code < 128 else 0)
	key.pressed = down
	key.shift_pressed = shift
	key.echo = echo
	Input.parse_input_event(key)
	await process_frame

func press_zero(code := KEY_0, repeat := false) -> void:
	for edge in ([1, 2, 0] if repeat else [1, 0]):
		await sailing_key(code, edge != 0, false, edge == 2)
	await create_timer(.15).timeout

func check_console(actor, ship) -> void:
	var model: Node3D = ship.visual
	var cabin: Node3D = model.find_child("CabinLights", true, false)
	var rocker: Node3D = model.find_child("CabinSwitch", true, false)
	var switch_off := rocker.rotation.x
	await sailing_key(KEY_L, true, true)
	await create_timer(.3).timeout
	await sailing_key(KEY_L, true, true, true)
	await sailing_key(KEY_L, false, true)
	check(ship.cabin_lights and cabin.is_visible_in_tree() and rocker.rotation.x != switch_off and not ship.position_lights,
		"Shift+L switches the cabin on once at the wheel, independently of daytime running lights")
	var previous := root.get_camera_3d()
	actor.camera.make_current()
	var fov: float = actor.camera.fov
	var near_plane: float = actor.camera.near
	await sailing_key(KEY_Z, true)
	await advance_aboard(actor, ship, 3)
	var panel: Node3D = model.find_child("PanelPrint", true, false)
	var distance: float = actor.camera.global_position.distance_to(panel.global_position)
	check(distance < 3.5 and ship.passenger_prompt().is_empty() and actor.camera.is_position_in_frustum(rocker.global_position)
		and actor.camera.is_position_in_frustum(model.find_child("WindNeedle", true, false).global_position),
		"Holding Z frames the actual companionway panel even when the sailing HUD is hidden")
	var card: Node3D = model.find_child("CompassCard", true, false)
	var binnacle: Node3D = model.find_child("HelmCard", true, false)
	var log_hand: Node3D = model.find_child("LogNeedle", true, false)
	var wind_hand: Node3D = model.find_child("WindNeedle", true, false)
	var heading: Label3D = model.find_child("Heading", true, false)
	var zero := log_hand.basis.y
	ship.velocity = Vector3(3.6011, 0, 0)
	ship.aws = 5.1444
	ship.awa = PI * .5
	ship.heel = .25
	var north_ok := true
	for course in [[180, 0], [0, 180], [-90, 270], [-179.8, 0], [90, 90]]:
		ship.rotation.y = deg_to_rad(course[0])
		ship._process(.12)
		var north: Vector3 = ship.global_basis.inverse() * Vector3.FORWARD
		north_ok = north_ok and binnacle.basis.y.normalized().dot(north) > .999 \
			and card.basis.y.dot(Vector3(north.x, north.z, 0)) > .999 \
			and heading.text == "HDG %03d°" % course[1] and ship.sailing_status().heading == course[1]
	check(north_ok, "Both moving cards point north across all quadrants and 359.8 rounds to 000")
	check(zero.y < -.6 and log_hand.basis.y.y > .99 and wind_hand.basis.y.x > .99
		and model.find_child("BoatSpeed", true, false).text == "7.0 kn"
		and model.find_child("ApparentWind", true, false).text == "10.0 kn",
		"The log leaves zero for mid-scale at 7 kn; 10 kn apparent wind from port points left")
	var pendulum: Node3D = model.find_child("HeelNeedle", true, false)
	check(absf(pendulum.global_basis.y.dot(ship.global_basis.x)) < .05, "Clinometer counters heel against the horizon")
	await RenderingServer.frame_post_draw
	capture("aurora-consola.png")
	await sailing_key(KEY_Z, false)
	ship.rotation.y = 0
	ship.velocity = Vector3.ZERO
	ship.awa = 0.0
	ship.aws = 0.0
	ship.heel = 0.0
	await advance_aboard(actor, ship, 3)
	check(actor.camera.global_position.distance_to(panel.global_position) > 10.0 and actor.camera.fov == fov
		and actor.camera.near == near_plane,
		"Releasing Z returns to the original helm camera")
	previous.make_current()

func check_console_from_steps(actor, ship) -> void:
	var previous := root.get_camera_3d()
	var start: Vector2 = actor._boat_local_offset
	actor.camera.make_current()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor.set_process_input(true)
	await sailing_key(KEY_Z, true)
	var reference: Image
	for feet: Vector2 in [start, Vector2(-.64, .30), Vector2(-1.03, .42)]:
		actor._boat_local_offset = feet
		await advance_aboard(actor, ship, 3)
		await RenderingServer.frame_post_draw
		# Compare the actual dials to the same view from the wheel. A frustum
		# test alone still passes if the sailor's back fills the picture.
		var image := root.get_texture().get_image()
		var size := Vector2i(Vector2(.50, .70) * image.get_height())
		var panel := image.get_region(Rect2i((image.get_size() - size) / 2, size))
		if reference == null:
			reference = panel
		else:
			var difference := reference.compute_image_metrics(panel, false)
			check(difference.mean < .025, "Z keeps dials readable from step %s (mean difference %.4f)" % [feet, difference.mean])
	await sailing_key(KEY_Z, false)
	await advance_aboard(actor, ship, 3)
	var visible := false
	for mesh: MeshInstance3D in actor.third_person_model.find_children("*", "MeshInstance3D", true, false):
		visible = visible or (mesh.is_visible_in_tree() and (mesh.layers & actor.camera.cull_mask) != 0)
	check(visible and actor._boat_standing and actor.camera.global_position.distance_to(actor.global_position) > 3,
		"Releasing Z shows the standing sailor and restores the deck camera")
	actor._boat_local_offset = start
	actor.set_process_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	previous.make_current()

func toggle_during_action(actor, hud, code: Key) -> void:
	var visible: bool = hud.sailing_instruments.visible
	actor.set_process_input(true)
	await press_zero(code)
	actor.set_process_input(false)
	check(hud.sailing_instruments.visible != visible, "Panel changes while an onboard action is in progress")

func check_sailing_panel(world, actor, hud) -> void:
	var panel: Control = hud.sailing_instruments
	var debug_before: bool = world._debug_visible
	world.set_process_input(true)
	actor.set_process_input(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	check(panel.is_visible_in_tree() and root.get_visible_rect().encloses(panel.get_global_rect()),
		"Aurora's instruments fit on screen at the helm")
	await press_zero(KEY_0, true)
	check(not panel.visible and world._debug_visible == debug_before,
		"Holding 0 hides only the sailing panel, without toggling debug or repeating")
	await RenderingServer.frame_post_draw
	capture("timon-sin-panel.png")
	var ship = actor.rowing_boat
	await check_console(actor, ship)
	hud.toggle_inventory()
	await sailing_key(KEY_L, true, true)
	await sailing_key(KEY_L, false, true)
	await press_zero()
	hud.toggle_inventory()
	await create_timer(.3).timeout
	check(not panel.visible and ship.cabin_lights, "Inventory input preserves the hidden panel and the cabin switch")
	await press_zero()
	check(panel.is_visible_in_tree() and world._debug_visible == debug_before, "0 restores live wind instruments")
	await RenderingServer.frame_post_draw
	capture("timon-con-panel.png")
	# The HUD reads the autoload's roster; use two local entries, no network connection.
	var net = root.get_node("NetworkManager")
	var roster: Dictionary = net.players
	var connected: bool = net.is_connected
	net.players = {1: {"name": "Ana"}, 2: {"name": "Leo"}}
	net.is_connected = true
	hud.open_chat(2)
	await process_frame
	await press_zero()
	check(hud.chat_input.text == "0" and panel.visible and world._debug_visible == debug_before,
		"Typing 0 in chat neither hides the instruments nor opens debug")
	await sailing_key(KEY_L, true, true)
	await sailing_key(KEY_L, false, true)
	check(hud.chat_input.text == "0L" and ship.cabin_lights, "Uppercase L in chat never operates the lights")
	hud.close_chat()
	net.players = roster
	net.is_connected = connected
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	actor.set_process_input(false)
	world.set_process_input(false)

func advance_aboard(actor, ship, frames: int) -> void:
	for frame in frames:
		actor._physics_process_impl(1.0 / 60.0)
		actor._process(1.0 / 60.0)
		ship._process(1.0 / 60.0)
		await process_frame

## Exercise the visible popup while the rider accepts input.
func click_inventory_aboard(hud, actor, item, location: String, double_use := false) -> void:
	hud.toggle_inventory()
	actor.set_process_input(true)
	await create_timer(.4).timeout
	var screen = hud.survival_inventory
	var card: Control
	for node in screen.find_children("*", "PanelContainer", true, false):
		if node.get_script() == preload("res://scripts/InventoryCard.gd") and node.payload.get("item") == item:
			card = node
			break
	check(card != null, "The carried item is visible " + location)
	if card != null:
		var point := root.get_final_transform() * card.get_global_rect().get_center()
		var motion := InputEventMouseMotion.new()
		motion.position = point
		motion.global_position = point
		Input.parse_input_event(motion)
		await process_frame
		for pressed in [true, false]:
			var click := InputEventMouseButton.new()
			click.position = point
			click.global_position = point
			click.button_index = MOUSE_BUTTON_LEFT if double_use else MOUSE_BUTTON_RIGHT
			click.double_click = double_use and pressed
			click.pressed = pressed
			Input.parse_input_event(click)
			await process_frame
		if not double_use:
			var option := -1
			var label := "Comer" if item.item_type == "food" else "Beber"
			for index in screen.menu.item_count:
				if screen.menu.get_item_text(index) == label:
					option = index
			check(screen.menu.visible and option >= 0, "Mouse selection opens " + label + " " + location)
			if option >= 0:
				screen.menu.id_pressed.emit(screen.menu.get_item_id(option))
				screen.menu.hide()
	check(actor._consumption_pending and not hud.inventory_visible,
		("Double-clicking the held bottle drinks " if double_use else "The menu starts using %s " % item.item_name) + location)
	if hud.inventory_visible:
		screen.menu.hide()
		hud.toggle_inventory()
	await create_timer(.3).timeout
	actor.set_process_input(false)

func onboard_actions() -> void:
	# Only the scripted window events should reach the sailor. A real click
	# on the desktop during a sip would otherwise cancel the action.
	root.unfocusable = true
	root.mouse_passthrough = true
	Engine.max_fps = 60
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	var sailing = preload("res://tools/debug/SailboatRegression.gd")
	world.net = sailing.SailNetwork.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = false
	world.add_child(world.net)
	var ship := preload("res://scripts/LargeSailboat.gd").new()
	world.add_child(ship)
	world.east_boats["eastlarge"] = ship
	ship.set_process(false)
	ship.set_physics_process(false)
	ship.anchored = true
	var actor = sailing.VisualPlayer.new()
	world.add_child(actor)
	world.player = actor
	ship.occupant = 1
	ship.passenger = actor
	actor.begin_rowing(ship)
	var day := DayNightCycle.new()
	world.day_cycle = day
	world.add_child(day)
	day.set_process(false)
	var hud := preload("res://scripts/HUD.gd").new()
	world.add_child(hud)
	world.hud = hud
	hud.setup(actor, day, world)
	hud.set_process(false)
	var light := DirectionalLight3D.new()
	world.add_child(light)
	light.rotation_degrees = Vector3(-50, 30, 0)
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color.WHITE
	world.add_child(environment)
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(.95, 3.1, -3.0)
	camera.look_at(Vector3(0, 2.5, -5.1))
	camera.make_current()
	await advance_aboard(actor, ship, 10)
	await check_sailing_panel(world, actor, hud)
	actor.stats.thirst = 20.0
	var bottle = Item.create("Botella de agua", "water", .5, 1, 20.0)
	actor.inventory.add_item(bottle)
	bottle = actor.inventory.items.back()
	var skeleton: Skeleton3D = actor._find_skeleton(actor.third_person_model)
	var contact := {"gap": INF, "bottle": false, "socket_gap": 0.0, "front": false, "bend": 0.0}
	skeleton.skeleton_updated.connect(func():
		if actor._drink_hand_root.get_child_count() != 1:
			return
		# The old grip bent most on the way back to the wheel, not at the lips.
		var hand: int = actor._left_hand_bone_idx
		var wrist := skeleton.global_transform * skeleton.get_bone_global_pose(hand)
		var elbow := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.get_bone_parent(hand)).origin)
		contact.bend = maxf(contact.bend, rad_to_deg((wrist.origin - elbow).angle_to(wrist.basis.y)))
		contact.socket_gap = maxf(contact.socket_gap, wrist.origin.distance_to(actor._drink_hand_root.global_position))
		var phase: float = actor._consumption_clip_time(true)
		if phase >= actor.DRINK_SIP_START and phase <= actor.DRINK_SIP_END:
			var bottle_node: Node3D = actor._drink_hand_root.get_child(0)
			var mouth: Vector3 = actor._sailing_mouth_target(actor.third_person_model.global_transform)
			var rim := bottle_node.to_global(actor.ConsumptionPose.BOTTLE_RIM)
			contact.gap = minf(contact.gap, rim.distance_to(mouth))
			contact.bottle = bottle_node.is_visible_in_tree() and not actor.third_person_hand_item_root.visible
			var head_position := skeleton.to_global(skeleton.get_bone_global_pose(actor._head_bone_idx).origin)
			contact.front = contact.front or (wrist.origin - head_position).dot(actor.third_person_model.global_basis.z.normalized()) > .03
	)
	await click_inventory_aboard(hud, actor, bottle, "at the Aurora helm")
	check(actor._consumption_pending, "Beber from the actual inventory menu starts at the wheel")
	await toggle_during_action(actor, hud, KEY_0)
	check(actor._consumption_pending and ship.is_at_helm(1), "0 does not interrupt the sip or release the helm")
	var deadline := Time.get_ticks_msec() + 15000
	var captured := false
	while actor._consumption_pending and Time.get_ticks_msec() < deadline:
		await advance_aboard(actor, ship, 1)
		if not captured and actor._sailing_consumption_progress() > .4 and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			capture("acciones-bebiendo-timon.png")
			captured = true
	check(actor.stats.thirst > 20.0 and bottle.durability < 100.0, "Drinking aboard consumes water and restores thirst")
	check(contact.bottle and float(contact.gap) < .025, "Drinking carries the bottle rim to the lips: %.3f" % contact.gap)
	check(float(contact.bend) < 45.0, "The wrist stays aligned from release to regrip: %.1f degrees" % contact.bend)
	check(contact.front and float(contact.socket_gap) < .25,
		"The sip stays in front of the face and the bottle follows the rendered hand: %.3f" % contact.socket_gap)
	actor.cancel_active_action()
	actor.is_puppet = true
	contact.gap = INF
	contact.bottle = false
	contact.front = false
	contact.socket_gap = 0.0
	for frame in int(actor._drink_animation_length * 35):
		if frame % 6 == 0:
			actor.puppet_apply(actor.global_position, actor.rotation.y, "drink")
		await advance_aboard(actor, ship, 1)
	check(contact.bottle and float(contact.gap) < .025, "Repeated remote pose packets show the same bottle and sip without restarting: %.3f" % contact.gap)
	check(contact.front and float(contact.socket_gap) < .25, "The remote bottle follows the final modified hand")
	actor.puppet_apply(actor.global_position, actor.rotation.y, "idle")
	await advance_aboard(actor, ship, 2)
	check(actor._drink_hand_root.get_child_count() == 0 and not actor._consumption_audio.playing,
		"A remote completed sip removes the bottle and stops its audio")
	actor.is_puppet = false

	ship._request_times.clear()
	press_boat_key(actor, KEY_E)
	await advance_aboard(actor, ship, 2)
	actor._boat_local_offset = Vector2(.45, -2.0)
	await advance_aboard(actor, ship, 2)
	await toggle_during_action(actor, hud, KEY_KP_0)
	check(actor._boat_standing and ship.occupant_standing, "Keypad 0 restores the panel on deck without taking the wheel")
	actor.stats.thirst = 20.0
	var deck_water: float = bottle.durability
	await click_inventory_aboard(hud, actor, bottle, "standing on the Aurora deck")
	check(actor.third_person_action_animation == actor.third_person_drink_animation,
		"Drinking upright on deck plays the bottle animation")
	deadline = Time.get_ticks_msec() + 15000
	while actor._consumption_pending and Time.get_ticks_msec() < deadline:
		await advance_aboard(actor, ship, 1)
	check(actor.stats.thirst > 20.0 and bottle.durability < deck_water,
		"The deck sip consumes water and restores thirst")
	press_boat_key(actor, KEY_S)
	check(actor.is_sitting, "S sits down on the deck")
	var seated_position: Vector2 = actor._boat_local_offset
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Input.action_press("move_forward")
	await advance_aboard(actor, ship, 5)
	check(actor._boat_local_offset.distance_to(seated_position) < .01, "Sitting never slides over the deck during the posture transition")
	await advance_aboard(actor, ship, 30)
	Input.action_release("move_forward")
	check(not actor.is_sitting and not actor.is_prone, "Movement stands up from a seated deck posture")
	press_boat_key(actor, KEY_S)
	press_boat_key(actor, KEY_E)
	check(not actor.is_sitting and actor._boat_standing and ship.occupant_standing,
		"E stands up from the deck without trying to teleport to the wheel")

	var rifle = Item.create("Rifle francotirador", "weapon_rifle", 4.0, 1, 0.0)
	check(actor.receive_pickup_item(rifle), "Acquire a rifle for the shoulder shortcut")
	check(actor.get_held_item() == null and actor._stored_back_items.any(func(data): return not data.is_empty()), "Rifle starts on a shoulder")
	press_boat_key(actor, KEY_J)
	await advance_aboard(actor, ship, 2)
	check(actor._has_rifle_equipped(), "J equips the shoulder weapon while walking aboard")
	if actor.get_held_item() == null:
		actor.use_back_item()
	actor._rifle_magazine = 0
	actor._rifle_reserve_ammo = 5
	press_boat_key(actor, KEY_R)
	check(actor._is_reloading, "R reloads an equipped weapon on deck")
	actor.cancel_active_action()
	actor._store_held_item()
	actor._boat_local_offset = Vector2(0, -5.10)
	await advance_aboard(actor, ship, 3)
	ship._request_times.clear()
	press_boat_key(actor, KEY_E)
	await advance_aboard(actor, ship, 3)
	check(not actor._boat_standing, "Return to the wheel before using the equipment menu")
	var shoulder: int = actor.BACK_SLOT_LEFT if actor._is_back_slot_occupied(actor.BACK_SLOT_LEFT) else actor.BACK_SLOT_RIGHT
	hud._on_use_back_item_pressed(shoulder)
	await advance_aboard(actor, ship, 30)
	check(actor._has_rifle_equipped() and actor._boat_standing and ship.occupant_standing,
		"Using equipment immediately after taking the wheel survives the action cooldown and waits for confirmation")
	ship._request_times.clear()
	ship.request_action(1, "leave_helm")
	check(actor._has_rifle_equipped() and ship.occupant_standing, "A repeated release request cannot retake the wheel or stow the weapon")
	var aim := InputEventMouseButton.new()
	aim.button_index = MOUSE_BUTTON_RIGHT
	aim.pressed = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(aim)
	await advance_aboard(actor, ship, 18)
	check(actor._is_aiming and absf(actor.camera.position.z) < .5, "Weapon aiming uses the player's eye rather than the boat chase camera")
	var pitch: float = actor._pitch
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(30, -150)
	actor._input(motion)
	await advance_aboard(actor, ship, 2)
	check(actor._pitch > pitch and absf(actor.camera.rotation.x - actor._pitch) < .06,
		"Mouse movement controls vertical aim aboard")
	actor._rifle_magazine = 2
	actor._shoot_cooldown = 0
	var shot := InputEventMouseButton.new()
	shot.button_index = MOUSE_BUTTON_LEFT
	shot.pressed = true
	actor._input(shot)
	check(actor._rifle_magazine == 1, "The normal fire input shoots an equipped rifle aboard")
	actor._cancel_aim()
	actor.cancel_active_action()
	actor._store_held_item()

	actor._boat_local_offset = Vector2(0, 3.4)
	await advance_aboard(actor, ship, 40)
	press_boat_key(actor, KEY_L)
	check(ship.cabin_lights, "The personal flashlight key does not change the cabin lights")
	press_boat_key(actor, KEY_L, true)
	check(not ship.cabin_lights and not ship.visual.find_child("CabinLights", true, false).is_visible_in_tree(),
		"Shift+L also works when standing inside Aurora's cabin")
	actor.stats.thirst = 20.0
	contact.gap = INF
	contact.bottle = false
	var cabin_top: float = body_top(actor, ship).y
	var max_cabin_top := cabin_top
	await click_inventory_aboard(hud, actor, bottle, "inside the Aurora cabin")
	check(actor._consumption_pending, "Beber starts from the actual inventory menu in the cabin")
	deadline = Time.get_ticks_msec() + 15000
	captured = false
	camera.position = Vector3(.75, 2.96, 1.65)
	camera.look_at(Vector3(0, 2.42, 3.4))
	while actor._consumption_pending and Time.get_ticks_msec() < deadline:
		await advance_aboard(actor, ship, 1)
		max_cabin_top = maxf(max_cabin_top, body_top(actor, ship).y)
		if not captured and actor._sailing_consumption_progress() > .4 and DisplayServer.get_name() != "headless":
			await RenderingServer.frame_post_draw
			capture("acciones-bebiendo-camarote.png")
			captured = true
	check(actor.stats.thirst > 20.0 and not actor.is_crouching and max_cabin_top < 3.50,
		"Standing drink stays inside the cabin, top %.3f" % max_cabin_top)
	check(contact.bottle and float(contact.gap) < .025, "The cabin bottle reaches the lips: %.3f" % contact.gap)
	actor._select_held_item(actor.inventory.items.find(bottle))
	var held_water: float = bottle.durability
	actor.stats.thirst = 20.0
	await click_inventory_aboard(hud, actor, bottle, "inside the Aurora cabin", true)
	deadline = Time.get_ticks_msec() + 15000
	while actor._consumption_pending and Time.get_ticks_msec() < deadline:
		await advance_aboard(actor, ship, 1)
	check(actor.stats.thirst > 20.0 and bottle.durability < held_water,
		"Using the bottle already in hand restores thirst and consumes its water")
	check(float(contact.bend) < 45.0, "Wrist stays aligned on remote, deck and cabin sips: %.1f degrees" % contact.bend)
	check(not actor.is_performing_interruptible_action() and ship.can_sleep(1),
		"The finished drink releases input to the bunk on the same frame")
	actor.stats.sleep = 100.0
	actor.stats.energy = 100.0
	ship._request_times.clear()
	press_boat_key(actor, KEY_F)
	await advance_aboard(actor, ship, 45)
	check(actor.is_sleeping and ship.is_sleeping_aboard(1), "F lies in the cabin bunk and remains resting even when already rested")
	check(bool(ship.rider_pose(actor).get("bunk", false)), "The occupied bunk owns the visible sleeping pose")
	actor.set_process_input(true)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	await sailing_key(KEY_SHIFT, true, true)
	await sailing_key(KEY_L, true, true)
	await sailing_key(KEY_L, false, true)
	await sailing_key(KEY_SHIFT, false)
	check(actor.is_sleeping and not ship.cabin_lights, "The light chord neither wakes a sleeper nor switches the cabin")
	await press_zero(KEY_KP_0)
	check(actor.is_sleeping and not hud.sailing_instruments.visible, "Keypad 0 hides wind without waking the sailor")
	await press_zero()
	actor.set_process_input(false)
	if DisplayServer.get_name() != "headless":
		actor.camera.make_current()
		await RenderingServer.frame_post_draw
		capture("acciones-litera.png")
	press_boat_key(actor, KEY_D)
	await advance_aboard(actor, ship, 3)
	check(not actor.is_sleeping and not ship.is_sleeping_aboard(1) and actor._boat_standing,
		"D wakes up onto the cabin aisle")
	actor.stats.sleep = 99.0
	actor.stats.energy = 99.0
	ship._request_times.clear()
	press_boat_key(actor, KEY_F)
	await advance_aboard(actor, ship, 120)
	check(not actor.is_sleeping and not ship.is_sleeping_aboard(1) and actor.stats.sleep == 100.0,
		"Sleep still finishes automatically after actually recovering missing rest")
	ship.anchored = false
	ship.velocity = Vector3(0, 0, 1.2)
	actor.stats.sleep = 10.0
	actor.stats.energy = 20.0
	ship._request_times.clear()
	press_boat_key(actor, KEY_D)
	await advance_aboard(actor, ship, 1)
	var sleeping_offset: Vector3 = actor.global_position - ship.global_position
	var remains_asleep: bool = actor.is_sleeping
	for frame in 90:
		ship.position += ship.velocity / 60.0
		ship._tick_sleepers(1.0 / 60.0)
		await advance_aboard(actor, ship, 1)
		remains_asleep = remains_asleep and actor.is_sleeping and ship.is_sleeping_aboard(1)
	check(remains_asleep and actor.is_sleeping_on_bed and actor.stats.sleep > 10.0 and actor.stats.energy > 20.0,
		"D rests and recovers in a bunk while the unanchored Aurora moves")
	check((actor.global_position - ship.global_position).distance_to(sleeping_offset) < .03,
		"The sleeping character follows the moving bunk instead of remaining at a fixed world position")
	press_boat_key(actor, KEY_D)
	await advance_aboard(actor, ship, 3)
	check(not actor.is_sleeping and not ship.is_sleeping_aboard(1) and actor._boat_standing,
		"D wakes onto the cabin aisle while Aurora is moving")
	await land_and_eat(actor, ship, hud)
	world._scene_quitting = true
	world._quit_final_sent = true
	world.net.is_connected = false
	print("CRUISER_ACTION_ERRORS=", errors)
	quit(int(errors > 0))

func land_and_eat(actor, ship, hud) -> void:
	ship.position = Vector3(700, .065, 300)
	ship.rotation.y = .37
	actor._boat_local_offset = Vector2(-.38, -5.27)
	await advance_aboard(actor, ship, 5)
	var away: Vector3 = ship.fishing_water_point(actor.global_position, -ship.global_basis.z)
	check(away.is_finite() and ship.to_local(away).z < -ship.LARGE_HALF_LENGTH
		and absf(away.y - ship.surface_height_at(away)) < .001, "A portable rod also casts beyond Aurora's stern onto the wave")
	check(not ship.fishing_water_point(actor.global_position, ship.global_basis.z).is_finite(),
		"Facing the cabin from the cockpit does not cast into the hull")
	press_boat_key(actor, KEY_F, true)
	await advance_aboard(actor, ship, 5)
	check(ship._fishing_line.visible and not ship._galley_heat.visible and actor.rowing_boat == ship,
		"Shift+F fishes from the mounted rod without disembarking")
	await toggle_during_action(actor, hud, KEY_0)
	check(ship._station_action == "troll", "0 leaves the line in the water")
	var deadline := Time.get_ticks_msec() + 17000
	var reeled := false
	actor.camera.make_current()
	while ship._fishing_line.visible and Time.get_ticks_msec() < deadline:
		ship.position += ship.global_basis.z * 1.2 / 60.0
		await advance_aboard(actor, ship, 1)
		if not reeled and ship._fish_prop.visible and ship._station_remaining < .72:
			reeled = true
			check(actor.camera.is_position_in_frustum(ship._fish_prop.global_position), "Fishing camera follows the landed fish")
			await RenderingServer.frame_post_draw
			capture("pesca-popa.png")
	check(reeled and actor.inventory.get_item_count("Pez crudo") == 1,
		"The line reels in one visible fish while sailing")
	actor._boat_local_offset = Vector2(.10, 1.70)
	await advance_aboard(actor, ship, 5)
	press_boat_key(actor, KEY_C)
	await advance_aboard(actor, ship, 4)
	check(ship._galley_heat.visible and ship._fish_prop.visible and not ship._fishing_line.visible,
		"C puts the fresh catch in the hot pan")
	await toggle_during_action(actor, hud, KEY_KP_0)
	check(ship._station_action == "galley", "Restoring instruments leaves the fish cooking")
	check(actor.camera.is_position_in_frustum(ship._fish_prop.global_position), "The player camera can see the pan")
	await RenderingServer.frame_post_draw
	capture("cocina-pescado.png")
	var galley_view: Vector3 = actor.camera.global_basis.z
	turn_view(actor, ship, Vector2(90, 45))
	check(actor.camera.global_basis.z.dot(galley_view) < .8 and ship._galley_heat.visible,
		"Moving the mouse releases the galley close-up without cancelling the meal")
	turn_view(actor, ship, Vector2(-90, -45))
	deadline = Time.get_ticks_msec() + 14000
	while ship._galley_heat.visible and Time.get_ticks_msec() < deadline:
		await advance_aboard(actor, ship, 1)
	check(actor.inventory.get_item_count("Pez cocinado") == 1 and not actor.inventory.has_item_name("Pez crudo"),
		"Cooking completes with exactly one meal")
	actor.stats.hunger = 20
	for meal in actor.inventory.items:
		if meal.item_name == "Pez cocinado":
			await click_inventory_aboard(hud, actor, meal, "beside the stove")
			break
	await toggle_during_action(actor, hud, KEY_0)
	check(actor._consumption_pending, "0 leaves the meal in progress")
	deadline = Time.get_ticks_msec() + 5000
	while actor._consumption_pending and Time.get_ticks_msec() < deadline:
		await advance_aboard(actor, ship, 1)
	check(actor.stats.hunger > 20 and not actor.inventory.has_item_name("Pez cocinado") and not actor.is_crouching,
		"Comer consumes the cooked catch and restores hunger upright at the stove")

func inventory_meals(world, ship) -> void:
	var actor = world.player
	var hud := preload("res://scripts/HUD.gd").new()
	hud.player = actor
	world.add_child(hud)
	actor.stats.hunger = 25.0
	actor.inventory.add_item(Item.create("Lata de comida", "food", .4, 2, 25.0))
	var can = actor.inventory.items.back()
	hud.selected_slot_index = actor.inventory.items.find(can)
	hud._on_eat_pressed()
	check(not actor._consumption_pending and can.quantity == 2 and not can.item_name.ends_with(" abierta"),
		"Eating a closed can aboard still requires a blade")
	actor.inventory.add_item(Item.create("Cuchillo", "tool_knife", .2, 1, 0.0))
	var capacity: int = actor.inventory.max_slots
	actor.inventory.max_slots = actor.inventory.get_stored_count()
	hud.selected_slot_index = actor.inventory.items.find(can)
	hud._on_eat_pressed()
	check(can.quantity == 2 and not can.item_name.ends_with(" abierta"),
		"Opening a stacked can with a full bag loses no food")
	actor.inventory.max_slots = capacity
	hud.selected_slot_index = actor.inventory.items.find(can)
	hud._on_eat_pressed()
	check(can.quantity == 1 and can.item_name.ends_with(" abierta")
		and actor.inventory.get_item_count("Lata de comida") == 1,
		"Comer opens one can from the actual inventory menu at the helm")
	hud.selected_slot_index = actor.inventory.items.find(can)
	hud._on_eat_pressed()
	var waited := 0.0
	while actor._consumption_pending and waited < 4.0:
		await create_timer(.05).timeout
		waited += .05
	check(actor.stats.hunger > 25.0 and can.durability < 100.0,
		"Comer at the helm restores hunger and consumes only the selected portion")
	var hunger: float = actor.stats.hunger
	ship.occupant_standing = true
	ship._stand_offset = Vector3(.55, .60, 2.9)
	actor._boat_local_offset = Vector2(.55, 2.9)
	actor.global_position = ship.to_global(ship._stand_offset)
	actor._boat_standing = true
	# Manual crouch remains available even though the new roof no longer forces it.
	actor.is_crouching = true
	hud.selected_slot_index = actor.inventory.items.find(can)
	hud._on_eat_pressed()
	waited = 0.0
	while actor._consumption_pending and waited < 4.0:
		await create_timer(.05).timeout
		waited += .05
	check(actor.stats.hunger > hunger and actor.is_crouching and actor.third_person_action_animation.is_empty(),
		"Comer in the cabin respects a manual crouch")
	actor._boat_standing = false
	ship.occupant_standing = false
	ship._stand_offset = Vector3.ZERO
	actor._boat_forced_crouch = false
	actor.is_crouching = false
	actor.inventory.items.clear()
	hud.queue_free()

func body_top(actor, ship: Node3D) -> Vector3:
	var top := Vector3(0, -INF, 0)
	for node in actor.third_person_model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not mesh.is_visible_in_tree() or mesh.skin == null or mesh.mesh == null:
			continue
		var posed := mesh.bake_mesh_from_current_skeleton_pose()
		var local: Transform3D = ship.visual.global_transform.affine_inverse() * mesh.global_transform
		for surface in posed.get_surface_count():
			for vertex: Vector3 in posed.surface_get_arrays(surface)[Mesh.ARRAY_VERTEX]:
				var point: Vector3 = local * vertex
				if point.y > top.y:
					top = point
	return top

func rig_and_anchor_preview(world, ship, actor, camera: Camera3D) -> void:
	ship.hoist = 1.0
	var crossings := []
	for boom: float in [-ship.BOOM_MAX,0.0,ship.BOOM_MAX]:
		for jib: float in [-.7,0.0,.7]:
			ship.boom = boom
			ship.jib = jib
			ship._process(1.0/60)
			for line_name: String in ship._ropes:
				var rope: MeshInstance3D = ship._ropes[line_name]
				var local: Transform3D = ship.visual.global_transform.affine_inverse() * rope.global_transform
				for vertex: Vector3 in rope.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
					var p := local * vertex
					if p.z > .80 and p.z < 5.18 and absf(p.x) < ship.cabin_half_width(p.z)-.02 \
							and p.y > .65 and p.y < 3.77:
						crossings.append("%s %.2f/%.2f" % [line_name,boom,jib])
						break
	check(crossings.is_empty(),"Actual sheet tubes clear the cabin over both tacks: %s" % [crossings])
	ship.boom = .48
	ship.jib = .20
	ship._process(1.0/60)
	camera.position = Vector3(13,8,-18)
	camera.look_at(Vector3(0,3.8,0))
	camera.fov = 49
	await RenderingServer.frame_post_draw
	capture("aurora-aparejo.png")

	ship.global_position = ship.LARGE_BERTH
	ship.rotation.y = .35
	camera.position = ship.to_global(Vector3(13,8,-18))
	camera.look_at(ship.to_global(Vector3(0,3.8,0)))
	ship.velocity = Vector3(1,0,0)
	press_boat_key(actor,KEY_G)
	check(not ship.anchored,"G refuses to deploy an anchor while moving too fast")
	ship.velocity = Vector3.ZERO
	ship._request_times.clear()
	press_boat_key(actor,KEY_G)
	check(ship.anchored,"G deploys the anchor after leaving the wheel")
	for frame in 160:
		ship._process(1.0/60)
		await process_frame
	var anchor: MeshInstance3D = ship._anchor
	var bounds: AABB = anchor.global_transform * anchor.get_aabb()
	var bed: float = ship.anchor_position.y-ship.anchor_depth
	check(absf(bounds.position.y-bed)<.08,
		"Blender anchor crown rests on the seabed: bottom %.3f, bed %.3f" % [bounds.position.y,bed])
	var fixed: Transform3D = anchor.global_transform
	ship.visual.transform = Transform3D(Basis.from_euler(Vector3(.09,0,-.14)),Vector3(0,.18,0))
	ship._update_anchor_visual(0)
	check(anchor.global_transform.is_equal_approx(fixed),"Deployed anchor stays on the bottom under hull heave and roll")
	var chain: MultiMesh = ship._anchor_visual.multimesh
	var last_link: Vector3 = ship._anchor_visual.to_global(chain.get_instance_transform(chain.visible_instance_count-1).origin)
	check(chain.visible_instance_count>10 and last_link.distance_to(anchor.global_position)<.07,
		"Interlocking chain reaches the actual anchor shackle")
	camera.position = anchor.global_position+Vector3(1.4,.2,1.3)
	camera.look_at(anchor.global_position+Vector3(0,-.45,0))
	camera.fov = 52
	await RenderingServer.frame_post_draw
	capture("ancla-desplegada.png")

	# Round trip the real wire packet and apply it as a client whose smoothed
	# hull is still behind the server. The anchor's fixed pose must agree.
	var snapshot: Dictionary = bytes_to_var(var_to_bytes(ship._snapshot()))
	snapshot.seq = ship._last_sequence+1
	var ship_transform: Transform3D = ship.global_transform
	world.net.is_host = false
	ship.global_position += Vector3(.5,0,-.3)
	ship.anchor_position = Vector3.INF
	ship.anchor_yaw = 0.0
	ship.apply_network_state(snapshot)
	ship._update_anchor_visual(0)
	check(anchor.global_transform.is_equal_approx(fixed),"Client snapshot preserves the seabed anchor despite hull interpolation")
	world.net.is_host = true
	ship.global_transform = ship_transform
	ship._request_times.clear()
	press_boat_key(actor,KEY_G)
	check(not ship.anchored,"G weighs anchor from the cabin")
	for frame in 160:
		ship._process(1.0/60)
		await process_frame
	check(anchor.transform.is_equal_approx(ship._anchor_home),"Anchor returns to its authored bow-roller cradle")
	var tender := preload("res://scripts/EastBoat.gd").new()
	tender.boat_id = "easttender"
	world.add_child(tender)
	tender.set_process(false)
	tender.set_physics_process(false)
	tender.global_position = ship.tender_abeam_position()
	world.east_boats = {"eastlarge": ship, "easttender": tender}
	ship._request_times.clear()
	press_boat_key(actor, KEY_Y)
	ship._update_tow_rope()
	check(ship.towed_boat == tender and ship._tow_rope.visible,
		"Y attaches an empty tender while the skipper walks on deck")
	camera.position = ship.to_global(Vector3(14,8,19))
	camera.look_at(ship.to_global(Vector3(0,3,0)))
	var instruments := preload("res://scripts/SailingInstruments.gd").new()
	instruments.player = actor
	root.add_child(instruments)
	await process_frame
	instruments._process(.2)
	const UILang = preload("res://scripts/GameLang.gd")
	var displayed_controls := " ".join(instruments.status.deck_controls)
	check(instruments.visible
		and displayed_controls.contains(UILang.t("Y: soltar bote", "Y: release tender"))
		and displayed_controls.contains(UILang.t("Mayús+R", "Shift+R")),
		"Persistent instrument panel exposes the tender and sail controls (%s)" % UILang.lang())
	await RenderingServer.frame_post_draw
	capture("aurora-controles-y-remolque.png")
	instruments.queue_free()
	ship._request_times.clear()
	press_boat_key(actor, KEY_Y)
	check(ship.towed_boat == null and not ship._tow_rope.visible,
		"Y releases the tender and immediately hides its rope")
	var released: Dictionary = bytes_to_var(var_to_bytes(ship._snapshot()))
	ship.tow_boat(tender)
	ship._update_tow_rope()
	released.seq = ship._last_sequence + 1
	world.net.is_host = false
	ship.apply_network_state(released)
	check(ship.towed_boat == null and not ship._tow_rope.visible and ship.sails_lowered,
		"Client snapshot removes the old tow rope and preserves lowered sails")
	world.net.is_host = true
	actor._boat_local_offset = Vector2(0,3.55)
	ship._stand_offset = Vector3(0,.60,3.55)
	actor.global_position = ship.to_global(ship._stand_offset)
	ship._request_times.clear()
	var interact := InputEventAction.new()
	interact.action = "interact"
	interact.pressed = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(interact)
	ship._sync_sleepers()
	check(ship.sleepers.has(1) and actor.is_sleeping, "F at a cabin bunk sleeps instead of trying to disembark")
	ship.wake_up(1)
	ship._sync_sleepers()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	camera.position = ship.to_global(Vector3(2.5,3.5,9.6))
	camera.look_at(ship.visual.to_global(Vector3(0,2.05,7.45)))
	await RenderingServer.frame_post_draw
	capture("ancla-recogida.png")

func authored_walk_surfaces(world: Node3D, ship: Node3D) -> void:
	# Use the exported triangles as an independent oracle. A scripted height
	# can be internally consistent while putting the player below the visible deck.
	var fittings: Node3D = preload("res://assets/models/props/sloop_deckhouse.glb").instantiate()
	world.add_child(fittings)
	fittings.position = Vector3(0, 30, 0)
	for part: MeshInstance3D in fittings.find_children("*", "MeshInstance3D", true, false):
		var body := StaticBody3D.new()
		var collision := CollisionShape3D.new()
		collision.shape = part.mesh.create_trimesh_shape()
		body.add_child(collision)
		part.add_child(body)
	await physics_frame
	await physics_frame
	var missing := []
	var samples := 0
	for zi in range(-36, 35):
		for xi in range(-10, 11):
			var p := Vector2(xi * .20, zi * .20 + .013)
			if not ship.boat_local_walkable(p):
				continue
			var feet: Vector3 = fittings.to_global(Vector3(p.x, ship.boat_deck_height(p), p.y))
			var query := PhysicsRayQueryParameters3D.create(feet + Vector3.UP * .34, feet - Vector3.UP * .08, 1)
			var hit := world.get_world_3d().direct_space_state.intersect_ray(query)
			samples += 1
			if hit.is_empty() or absf(hit.position.y - feet.y) > .045:
				missing.append(p)
	check(missing.is_empty(), "Walkable feet match Blender's deck, steps and cabin (%d samples; mismatches %s)" % [samples, missing.slice(0,12)])
	var shape := CapsuleShape3D.new()
	shape.radius = GameConst.CHARACTER_RADIUS
	shape.height = GameConst.character_height()
	var body_query := PhysicsShapeQueryParameters3D.new()
	body_query.shape = shape
	body_query.collision_mask = 1
	var steps := 0
	var contacts := []
	for berth in 2:
		var wake: Vector3 = ship._bunk_aisle_position(berth)
		var feet := Vector2(wake.x, wake.z)
		for direction in [-1.0, 1.0]:
			var goal := 1.7 if direction < 0 else 4.65
			var stride := Vector2(0, direction * PlayerController.BOAT_WALK_SPEED / 60.0)
			for frame in 240:
				var next: Vector2 = ship.clamp_boat_local_move(feet, feet + stride)
				var pos := Vector3(next.x, ship.CABIN_SOLE + .5 * shape.height + GameConst.CHARACTER_FOOT_CLEARANCE, next.y)
				body_query.transform = Transform3D(Basis.IDENTITY, fittings.to_global(pos))
				if next.distance_to(feet) > stride.length() + .0001 or not ship.boat_local_path_clear(feet, next) \
						or not world.get_world_3d().direct_space_state.intersect_shape(body_query, 1).is_empty():
					contacts.append(next)
				steps += 1
				feet = next
				if direction * (feet.y - goal) >= 0:
					break
			check(direction * (feet.y - goal) >= 0, "Walk between bunk %d and galley past the mast: %s" % [berth, feet])
	check(contacts.is_empty(), "Capsule clears both bunks and galley (%d steps, contacts %s)" % [steps, contacts.slice(0, 4)])
	check(not ship.boat_local_path_clear(Vector2(.55,2.2), Vector2(1.8,2.2)),
		"Cabin wall cannot be crossed to reach the side deck")
	check(not ship.boat_local_walkable(Vector2(1.8,5.0)) and ship.boat_local_walkable(Vector2(0,-6.2))
		and not ship.boat_local_path_clear(Vector2(0,-5.3), Vector2(0,-6.2)),
		"The aft deck is usable without walking through the cockpit coaming")
	for side: float in [-1.0, 1.0]:
		var feet := Vector2(side * 1.86, .1)
		for step in 160:
			feet = ship.clamp_boat_local_move(feet, feet + Vector2(0, .05))
		check(feet.y > 6.1 and absf(feet.x) < .8, "Follow the narrowing side deck to the bow: %s" % feet)
		for step in 280:
			feet = ship.clamp_boat_local_move(feet, feet - Vector2(0, .05))
		check(feet.y < -6.5 and ship.boat_local_path_clear(feet, Vector2(0, -6.8)),
			"Return along the same side and round the stern: %s" % feet)
	fittings.queue_free()

func check_bench_support(ship, actor) -> void:
	# The free hand and the returning hand must both clear the padded bench.
	var sk: Skeleton3D = actor._hand_skeleton
	var heights := {}
	var measure := func():
		for hand: int in [actor._left_hand_bone_idx, actor._hand_bone_idx]:
			var wrist := sk.to_global(sk.get_bone_global_pose(hand).origin)
			heights[hand] = ship.visual.to_local(wrist).y
	sk.skeleton_updated.connect(measure)
	ship.crew[1] = 1
	ship._sync_crew()
	press_boat_key(actor, KEY_L, true)
	ship.request_action(2, "lights_off")
	check(ship.cabin_lights and ship.position_lights, "A passenger can light the cabin but someone ashore cannot extinguish it")
	ship._request_times.clear()
	press_boat_key(actor, KEY_L, true)
	var lanterns: Node3D = ship.visual.find_child("PositionLights", true, false)
	var lamps := lanterns.find_children("*", "OmniLight3D", false, false)
	var night_ok: bool = not ship.cabin_lights and lanterns.is_visible_in_tree() and lamps.size() == 3
	for lamp: OmniLight3D in lamps:
		var color := lamp.light_color
		if lamp.position.z < 0:
			night_ok = night_ok and minf(color.r, minf(color.g, color.b)) > .8
		elif lamp.position.x > 0:
			night_ok = night_ok and color.r > .9 and color.g < .1
		else:
			night_ok = night_ok and color.g > .9 and color.r < .1
	check(night_ok, "Switching off the cabin at night leaves red to port, green to starboard and a white stern light")
	ship._request_times.clear()
	for side in [1.0, -1.0]:
		ship._side_blend = side
		ship.hike = 1.0 if side > 0 else 0.0
		for i in 16:
			ship._process(1.0 / 60.0)
			await process_frame
		check(heights.size() == 2 and heights.values().min() > 1.22,
			"Both passenger wrists stay above the cushion on side %d: %s" % [side, heights])
	sk.skeleton_updated.disconnect(measure)
	ship.crew[1] = 0
	ship._process(1.0 / 60.0)
	await process_frame

func occupied_helm() -> void:
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	var sailing = preload("res://tools/debug/SailboatRegression.gd")
	world.net = sailing.SailNetwork.new()
	world.net.is_dedicated_server = false
	world.add_child(world.net)
	world.day_cycle = DayNightCycle.new()
	world.add_child(world.day_cycle)
	world.day_cycle.set_process(false)
	world.day_cycle.time_of_day = GameConst.NIGHT_START
	var ship := preload("res://scripts/LargeSailboat.gd").new()
	world.add_child(ship)
	ship.set_physics_process(false)
	ship.set_process(false)
	var actor = sailing.VisualPlayer.new()
	world.add_child(actor)
	world.player = actor
	await check_bench_support(ship, actor)
	ship.occupant = 1
	ship.passenger = actor
	actor.begin_rowing(ship)
	press_boat_key(actor, KEY_R, true)
	check(not ship.sails_lowered, "Shift+R raises Aurora sails from the actual input")
	ship._request_times.clear()
	press_boat_key(actor, KEY_R, true)
	check(ship.sails_lowered, "Shift+R lowers Aurora sails from the actual input")
	var standing_pose: Dictionary = ship.rider_pose(actor)
	check(bool(standing_pose.get("standing_helm", false)) and standing_pose.seat.origin.y < .8,
		"Wheel uses a standing animation and feet on the cockpit sole")
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(.72,2.35,-3.15)
	camera.look_at(Vector3(0,1.75,-4.9))
	camera.make_current()
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52,42,0)
	world.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	world.add_child(env)
	var skeleton: Skeleton3D = actor._find_skeleton(actor.third_person_model)
	var errors_by_hand := {}
	var meal_contact := {"gap": INF}
	skeleton.skeleton_updated.connect(func():
		for side in ["Left","Right"]:
			var bone := skeleton.find_bone(actor._resolve_mixamo_bone_name(skeleton,"mixamorig_"+side+"Hand"))
			var rig: Dictionary = actor._grip_rig_for(skeleton,bone,side == "Left")
			var grip := skeleton.global_transform * (skeleton.get_bone_global_pose(bone) * (rig.knuckle as Vector3))
			var offset := ship._wheel.to_local(grip)
			errors_by_hand[side] = Vector2(Vector2(offset.x,offset.y).length()-ship.WHEEL_RADIUS,offset.z).length()
		# Skeleton modifiers restore their input poses after skinning. Inspect
		# the rendered hand in this signal, as with the wheel contacts above.
		if actor._consumption_pending and actor._consumption_clip_time(false) >= actor.EAT_BITE_START:
			var hand_pos := skeleton.to_global(skeleton.get_bone_global_pose(actor._hand_bone_idx).origin)
			var food: Node3D = actor.third_person_hand_item_root
			if food.is_visible_in_tree() and food.get_child_count() == 1 and hand_pos.distance_to(food.global_position) < .24 \
					and actor._drink_hand_root.get_child_count() == 0:
				meal_contact.gap = minf(meal_contact.gap, food.global_position.distance_to(actor._sailing_mouth_target(actor.third_person_model.global_transform)))
	)
	for angle: float in [-ship.MAX_RUDDER,ship.MAX_RUDDER,0.0]:
		ship.rudder = angle
		for frame in 20:
			ship._process(1.0/60)
			await process_frame
		check(errors_by_hand.size()==2 and errors_by_hand.values().max()<.10,
				"Both hands touch the wheel at rudder %.2f: %s" % [angle,errors_by_hand])
	await RenderingServer.frame_post_draw
	capture("timon-con-personaje.png")
	press_boat_key(actor,KEY_E)
	check(ship.occupant_standing, "E releases the wheel through the real input handler")
	actor.update_rowing_pose(0.0)
	# The first release worked; the next release retained the wheel contacts
	# because returning to the helm never reset the actor's standing flag.
	for cycle in 2:
		ship._request_times.clear()
		press_boat_key(actor,KEY_E)
		ship._process(1.0/60)
		await process_frame
		check(not ship.occupant_standing and not actor._boat_standing,
			"Returning to the wheel clears walking state, cycle %d" % cycle)
		ship._request_times.clear()
		press_boat_key(actor,KEY_E)
		ship._process(1.0/60)
		await process_frame
		check(ship.occupant_standing and actor._sailing_ik.is_empty(),
			"Repeated E releases the wheel contacts, cycle %d" % cycle)
	for frame in 45:
		actor._physics_process_impl(1.0/60)
		ship._process(1.0/60)
		await process_frame
	var relaxed := true
	for side: String in ["Left","Right"]:
		var hand := skeleton.find_bone(actor._resolve_mixamo_bone_name(skeleton,"mixamorig_"+side+"Hand"))
		var shoulder := skeleton.find_bone(actor._resolve_mixamo_bone_name(skeleton,"mixamorig_"+side+"Arm"))
		var hand_y: float = skeleton.to_global(skeleton.get_bone_global_pose(hand).origin).y
		var shoulder_y: float = skeleton.to_global(skeleton.get_bone_global_pose(shoulder).origin).y
		print("CRUISER_ARM ",side," hand_below_shoulder=",shoulder_y-hand_y)
		relaxed = relaxed and shoulder_y-hand_y > .35
	check(relaxed and actor._sailing_ik.is_empty(), "Hands relax below the shoulders after leaving the wheel")
	await RenderingServer.frame_post_draw
	capture("despues-de-E.png")
	await check_console_from_steps(actor, ship)

	var roof: Node3D = preload("res://assets/models/props/sloop_deckhouse.glb").instantiate()
	world.add_child(roof)
	roof.position = Vector3(0,30,0)
	for mesh: MeshInstance3D in roof.find_children("*","MeshInstance3D",true,false):
		var body := StaticBody3D.new()
		body.collision_layer = 1 << 19
		body.collision_mask = 0
		var shape := CollisionShape3D.new()
		shape.shape = mesh.mesh.create_trimesh_shape()
		body.add_child(shape)
		mesh.add_child(body)
	await physics_frame
	for point: Vector2 in [Vector2(.55,.85),Vector2(.92,.96),Vector2(.55,1.1),Vector2(.55,1.6),
			Vector2(.55,2.9),Vector2(0,4.4),Vector2(.07,4.72)]:
		actor._boat_local_offset = point
		actor.is_crouching = false
		for frame in 40:
			actor._physics_process_impl(1.0/60)
			ship._process(1.0/60)
			await process_frame
		var top := body_top(actor,ship)
		# Ray from the actual head, so a berth beneath the leaning head is
		# not mistaken for a ceiling. A head above the roof finds no hit.
		var start := top + Vector3.UP * 30
		var query := PhysicsRayQueryParameters3D.create(start,Vector3(top.x,34.2,top.z),1 << 19)
		query.hit_back_faces = true
		var ceiling := world.get_world_3d().direct_space_state.intersect_ray(query)
		check(not actor.is_crouching and not ceiling.is_empty() and top.y < float(ceiling.position.y)-30-.10,
			"Head stays under Blender's ceiling at %s: head %.3f, ceiling %s, crouch %s" %
			[point,top.y,ceiling.get("position",Vector3.ZERO).y-30,actor.is_crouching])
		if is_equal_approx(point.y, 2.9):
			actor.inventory.add_item(Item.create("Moras", "food", .1, 1, 15.0))
			actor.stats.hunger = 30.0
			actor._consume_aboard(actor.inventory.items.back())
			var meal_started := Time.get_ticks_msec()
			var head_max := top.y
			meal_contact.gap = INF
			var captured := false
			var sampled := 0
			while actor._consumption_pending and Time.get_ticks_msec() - meal_started < 5000:
				actor._physics_process_impl(1.0/60)
				ship._process(1.0/60)
				await process_frame
				sampled += 1
				if sampled % 8 == 0:
					head_max = maxf(head_max, body_top(actor, ship).y)
				if not captured and actor._consumption_clip_time(false) >= actor.EAT_BITE_START:
					camera.position = Vector3(.82,3.0,1.1)
					camera.look_at(Vector3(.4,2.36,3.2))
					await RenderingServer.frame_post_draw
					capture("aurora-comiendo-camarote.png")
					captured = true
			ship._process(0)
			check(actor.stats.hunger > 30 and not actor.is_crouching and not ceiling.is_empty() and head_max < float(ceiling.position.y)-30-.05,
				"Eating upright in the cabin restores hunger below the ceiling: %.3f" % head_max)
			check(float(meal_contact.gap) < .10 and actor._sailing_ik.is_empty() and actor.third_person_hand_item_root.get_child_count() == 0,
				"The right hand brings the berries to the mouth and releases them: %.3f" % meal_contact.gap)
		camera.position = Vector3(-4,3.8,7)
		camera.look_at(Vector3(0,2,2.5))
		await RenderingServer.frame_post_draw
		capture("camarote-cabeza-%.1f.png" % point.y)
	roof.queue_free()
	for point: Vector2 in [Vector2(.45,-3.5), Vector2(1.75,1.8), Vector2(.55,1.1), Vector2(.55,2.0)]:
		actor._boat_local_offset = point
		var floor_y: float = ship.boat_deck_height(point)
		actor.global_position = ship.to_global(Vector3(point.x,floor_y,point.y))
		actor.is_crouching = ship.boat_local_requires_crouch(point)
		var lowest := INF
		var highest := -INF
		for frame in 45:
			actor._update_third_person_animation(true,1.0/60)
			ship._process(1.0/60)
			await process_frame
			if frame < 15:
				continue
			var support := INF
			for i in skeleton.get_bone_count():
				var bone_name := str(skeleton.get_bone_name(i))
				if bone_name.contains("Foot") or bone_name.contains("Toe"):
					var foot := ship.visual.to_local(skeleton.to_global(skeleton.get_bone_global_pose(i).origin))
					support = minf(support,foot.y-floor_y)
			lowest = minf(lowest,support)
			highest = maxf(highest,support)
		check(lowest > -.04 and highest < .11,
			"Walking animation stays on the rendered deck at %s: %.3f..%.3f m" % [point,lowest,highest])
	await rig_and_anchor_preview(world,ship,actor,camera)
	world._scene_quitting = true
	world._quit_final_sent = true
	world.net.is_connected = false
	quit(int(errors > 0))

func _cheek_height(actor, ship: Node3D, sk: Skeleton3D, bone: int, pillow_x: float) -> float:
	var lowest := INF
	for node in actor.third_person_model.find_children("*", "MeshInstance3D", true, false):
		var mesh := node as MeshInstance3D
		if not mesh.is_visible_in_tree() or mesh.skin == null or mesh.mesh == null:
			continue
		var binds := {}
		for i in mesh.skin.get_bind_count():
			if mesh.skin.get_bind_name(i) == sk.get_bone_name(bone) or mesh.skin.get_bind_bone(i) == bone:
				binds[i] = true
		if binds.is_empty():
			continue
		var posed := mesh.bake_mesh_from_current_skeleton_pose()
		for s in posed.get_surface_count():
			var source := mesh.mesh.surface_get_arrays(s)
			if source[Mesh.ARRAY_BONES] == null:
				continue
			var vertices: PackedVector3Array = posed.surface_get_arrays(s)[Mesh.ARRAY_VERTEX]
			var indices: PackedInt32Array = source[Mesh.ARRAY_BONES]
			var weights: PackedFloat32Array = source[Mesh.ARRAY_WEIGHTS]
			var stride := indices.size() / vertices.size()
			for v in vertices.size():
				for j in stride:
					var k := v * stride + j
					if weights[k] > .5 and binds.has(indices[k]):
						var p := ship.to_local(mesh.to_global(vertices[v]))
						if absf(p.x - pillow_x) < .22 and absf(p.z - 4.72) < .13:
							lowest = minf(lowest, p.y)
						break
	return lowest

func cabin_preview() -> void:
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	var sailing = preload("res://tools/debug/SailboatRegression.gd")
	world.net = sailing.SailNetwork.new()
	world.net.is_dedicated_server = false
	world.add_child(world.net)
	var ship := preload("res://scripts/LargeSailboat.gd").new()
	world.add_child(ship)
	ship.set_physics_process(false)
	ship.set_process(false)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-52,42,0)
	world.add_child(light)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = .75
	world.add_child(env)
	var stair_actor = sailing.VisualPlayer.new()
	world.add_child(stair_actor)
	stair_actor.global_position = ship.to_global(Vector3(.55,.64,1.10))
	stair_actor.rotation.y = PI
	stair_actor.third_person_animation_player.play(stair_actor.third_person_idle_animation)
	var cabin_actor = sailing.VisualPlayer.new()
	world.add_child(cabin_actor)
	cabin_actor.global_position = ship.to_global(Vector3(.35,.60,1.90))
	cabin_actor.rotation.y = PI * .65
	cabin_actor.third_person_animation_player.play(cabin_actor.third_person_idle_animation)
	var bunk_actor = sailing.VisualPlayer.new()
	world.add_child(bunk_actor)
	world.player = bunk_actor
	ship.occupant = 1
	ship.passenger = bunk_actor
	ship.occupant_standing = false
	ship.sleepers[1] = {"bunk": 0, "seconds": 0.0}
	bunk_actor.begin_rowing(ship)
	bunk_actor.start_sleep()
	bunk_actor._update_sailing_pose()
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.make_current()
	for frame in 8:
		await process_frame
	# Frame the full standing character against the sill and the ceiling.
	cabin_actor.hide()
	bunk_actor.hide()
	camera.position = Vector3(.55,2.04,-1.20)
	camera.look_at(Vector3(.55,2.04,1.10))
	await RenderingServer.frame_post_draw
	capture("crucero-personas-compania.png")
	stair_actor.hide()
	cabin_actor.show()
	camera.position = Vector3(.83,2.32,4.28)
	camera.look_at(Vector3(-.06,1.99,1.82))
	await RenderingServer.frame_post_draw
	capture("crucero-persona-camarote.png")
	cabin_actor.hide()
	bunk_actor.show()
	var sk: Skeleton3D = bunk_actor._find_skeleton(bunk_actor.third_person_model)
	for berth in 2:
		ship.sleepers[1].bunk = berth
		var center: Vector3 = ship.BUNK_POS[berth]
		camera.position = Vector3(-center.x * .70, 2.20, 4.60)
		camera.look_at(Vector3(center.x, 1.45, 4.12))
		for frame in 4:
			bunk_actor._update_sailing_pose()
			await process_frame
		var bone := sk.find_bone(bunk_actor._resolve_mixamo_bone_name(sk, "mixamorig_Head"))
		var head := ship.to_local(sk.to_global(sk.get_bone_global_pose(bone).origin))
		check(absf(head.x - signf(center.x)*.61) < .22 and absf(head.z - 4.72) < .16 and head.y > 1.44 and head.y < 1.53,
				"Head rests over pillow in bunk %d: %s" % [berth, head])
		var cheek := _cheek_height(bunk_actor, ship, sk, bone, signf(center.x) * .61)
		check(absf(cheek - 1.3175) < .018, "Head mesh contacts pillow in bunk %d: y=%.3f" % [berth, cheek])
		await RenderingServer.frame_post_draw
		var filename := "crucero-persona-litera" if berth == 0 else "crucero-persona-litera-estribor"
		capture("%s.png" % filename)
		camera.position = Vector3(-center.x * .10, 1.64, 5.05)
		camera.look_at(Vector3(center.x, 1.44, 4.72))
		await RenderingServer.frame_post_draw
		capture("%s-cabeza.png" % filename)
	ship.wake_up(1)
	bunk_actor.stop_sleep()
	ship._sync_sleepers()
	bunk_actor.update_rowing_pose(0)
	await process_frame
	var wake_top := body_top(bunk_actor,ship).y
	check(not bunk_actor.is_crouching and wake_top > 2.5 and wake_top < 3.50,
		"Waking in the cabin stands upright on the first frame: %.3f" % wake_top)
	world._scene_quitting = true
	world._quit_final_sent = true
	world.net.is_connected = false
	quit(int(errors > 0))

func finish_station(ship) -> void:
	for child in ship.get_children():
		if child is Timer and not child.is_stopped():
			child.timeout.emit()
	await process_frame

func check_provisions(world, ship) -> void:
	var actor = world.player
	var bag: Inventory = actor.inventory
	var stove: Vector3 = ship._stand_offset
	var stern := Vector3(-.38, ship.COCKPIT_SOLE, -5.27)
	var original_slots := bag.max_slots
	bag.max_slots = 1
	bag.add_item(Item.create("Pez crudo", "food", .55, 2, 24.0))
	var pair: Item = bag.items[0]
	check(not ship.use_galley(1), "The galley refuses to split a stack without room for the meal")
	await finish_station(ship)
	check(bag.items.size() == 1 and pair.quantity == 2, "Full bag keeps both fish untouched")
	bag.items.clear()
	bag.add_item(Item.create("Pez crudo", "food", .55, 1, 24.0))
	check(ship.use_galley(1) and not ship.use_galley(1), "One pan accepts a raw catch directly, no skewer or duplicate job")
	await finish_station(ship)
	check(bag.get_item_count("Pez crudo") == 0 and bag.get_item_count("Pez cocinado") == 1,
		"Cooking reuses the last slot freed by the raw fish")
	bag.items.clear()
	bag.max_slots = original_slots
	bag.add_item(Item.create("Pez crudo", "food", .55, 1, 24.0))
	var raw: Item = bag.items[0]
	raw.spoilage = 100
	check(not ship.use_galley(1), "Rotten fish cannot be turned into a fresh meal")
	raw.spoilage = 0
	ship.use_galley(1)
	bag.remove_index(0)
	bag.add_item(Item.create("Pez crudo", "food", .55, 1, 24.0))
	await finish_station(ship)
	check(bag.get_item_count("Pez crudo") == 1 and not bag.has_item_name("Pez cocinado"),
		"A different fish in the same slot is not consumed")
	ship.use_galley(1)
	actor.global_position = ship.to_global(stern)
	ship._stand_offset = stern
	actor._boat_local_offset = Vector2(stern.x, stern.z)
	await finish_station(ship)
	check(bag.get_item_count("Pez crudo") == 1 and not ship.use_galley(1),
		"Leaving the cabin cancels cooking and the stove cannot be used from the stern")
	bag.items.clear()
	ship._request_times.clear()
	ship.deck_command("troll")
	await finish_station(ship)
	check(bag.get_item_count("Pez crudo") == 1, "Aurora's mounted rod lands one fish in the player's bag at the berth")
	bag.items.clear()
	ship._stand_offset = stove
	actor._boat_local_offset = Vector2(stove.x, stove.z)
	actor.global_position = ship.to_global(stove)
	ship._request_times.clear()
	ship.deck_command("troll")
	await finish_station(ship)
	check(not bag.has_item_name("Pez crudo") and not actor._get_fishing_water_state().facing,
		"Neither the stern line nor a handheld rod can cast through the cabin")

func walk_deck(actor, ship, action: String, frames: int) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	Input.action_press(action)
	for i in frames:
		actor._physics_process_impl(1.0 / 60.0)
		if actor.rowing_boat != ship:
			break
		ship._sync_passenger()
		ship._sync_crew()
	Input.action_release(action)
	ship._process(1.0 / 60.0)

func turn_view(actor, ship, degrees: Vector2) -> void:
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	var mouse := InputEventMouseMotion.new()
	mouse.relative = -degrees * (PI / 180.0) / actor.mouse_sensitivity
	actor._input(mouse)
	ship._process(1.0 / 60.0)

func water_authority() -> void:
	const Sailing = preload("res://tools/debug/SailboatRegression.gd")
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Sailing.SailNetwork.new()
	world.add_child(world.net)
	var ship := preload("res://scripts/LargeSailboat.gd").new()
	ship.position = Sailing.OPEN_WATER
	world.east_boats["eastlarge"] = ship
	world.add_child(ship)
	ship.set_physics_process(false)
	ship.set_process(false)
	var near := ship.to_global(Vector3(3.1, -.9, 0))
	var proxy := Node3D.new()
	world.add_child(proxy)
	world.server_proxies[3] = proxy
	proxy.global_position = near
	world.net.players[2].pos = near
	world.net.players[3].pos = near
	ship.request_action(2, "enter")
	ship.request_action(3, "enter")
	ship._request_times.clear()
	ship.request_action(3, "stand")
	ship.accept_input(2, Vector2(.7, 0))
	var start := ship.standing_offset(3)
	ship.accept_input(3, Vector2(-.5, .1))
	var step := ship.standing_offset(3)
	check(step.is_finite() and step.z > start.z and step.distance_to(start) <= .61
		and ship._axis == Vector2(.7, 0) and ship.is_at_helm(2),
		"Passenger coordinates never steer or teleport across the cockpit")
	ship._request_times.clear()
	ship.request_action(3, "overboard")
	ship.request_action(2, "overboard")
	check(ship.carries(3) and ship.is_at_helm(2), "Neither a bench aisle nor the wheel is a rail")
	var edge := Vector2(1.91, .1)
	ship.crew_offsets[3] = Vector3(edge.x, ship.boat_deck_height(edge), edge.y)
	ship._sync_authoritative_position()
	var rail := proxy.global_position
	ship.accept_input(3, Vector2(NAN, INF))
	ship.accept_input(3, Vector2(0, 23))
	ship.request_action(4, "overboard")
	ship.request_action(3, "overboard:100:200")
	check(ship.rider_position(3).is_equal_approx(rail) and ship.has_crew(3), "Reject invalid movement, sender and supplied exit position")
	var wall := StaticBody3D.new()
	world.add_child(wall)
	wall.position = ship.to_global(Vector3(4.0, 1, 0))
	var obstacle := CollisionShape3D.new()
	obstacle.shape = BoxShape3D.new()
	obstacle.shape.size = Vector3(1.2, 5.0, 3.0)
	wall.add_child(obstacle)
	await physics_frame
	ship._request_times.clear()
	ship.request_action(3, "overboard")
	check(ship.has_crew(3), "Blocked water leaves the passenger aboard")
	var behind_wall := ship.to_global(Vector3(5.1, -1.2, 0))
	world.net.players[4].pos = behind_wall
	ship.request_action(4, "enter")
	check(not ship.has_crew(4), "A swimmer cannot board through another hull without a rendered player")
	ship._request_times.clear()
	world.net.players[4].pos.y = Coast.WATER_Y
	ship.request_action(4, "enter")
	check(not ship.has_crew(4), "The surface frame of a splash is not a pier above the blocking hull")
	wall.queue_free()
	await physics_frame
	await physics_frame
	proxy.set_meta("saved_extra", {"stats_extra": {"energy": 1.0}})
	ship._request_times.clear()
	ship.request_action(3, "overboard")
	check(ship.has_crew(3), "The server rejects a tired passenger's jump")
	proxy.set_meta("saved_extra", {"stats_extra": {"energy": 50.0}})
	for flag in ["prone", "sitting", "is_aiming"]:
		world.net.players[3][flag] = true
		ship._request_times.clear()
		ship.request_action(3, "overboard")
		check(ship.has_crew(3), "No rail jump while %s" % flag)
		world.net.players[3][flag] = false
	ship._request_times.clear()
	ship.request_action(3, "overboard")
	check(not ship.carries(3) and ship.is_at_helm(2) and proxy.global_position.x > rail.x + 1
		and world.net.players[3].pos == proxy.global_position and ship.crew_offsets.is_empty(),
		"The server places just the jumping passenger in clear water")
	ship.request_action(3, "enter")
	check(not ship.carries(3) and proxy.get_meta("saved_extra").stats_extra.energy == 40.0,
		"The server charges only the accepted jump and waits for splashdown before reboarding")
	for rejected: Vector3 in [Vector3.INF, near + Vector3(20,0,0), near + Vector3.UP * 8, near + Vector3.UP * 2,
			near - Vector3.UP * 1.5, ship.to_global(Vector3(0, -1, 0))]:
		ship._request_times.clear()
		proxy.global_position = rejected
		world.net.players[3].pos = rejected
		ship.request_action(3, "enter")
		check(not ship.carries(3), "Reject boarding from %s" % rejected)
	ship._request_times.clear()
	world.net.players[3].pos = near
	ship.request_action(3, "enter")
	check(not ship.carries(3), "A nearby pose packet cannot override a distant server body")
	ship._request_times.clear()
	proxy.global_position = near
	ship.request_action(3, "enter")
	check(ship.has_crew(3) and not ship.standing_offset(3).is_finite() and ship.is_at_helm(2),
		"Valid reboarding restores a passenger berth, not the wheel")
	world.net.is_connected = false
	world.free()
	print("CRUISER_WATER_ERRORS=", errors)
	quit(int(errors > 0))

func free_deck() -> void:
	const Sailing = preload("res://tools/debug/SailboatRegression.gd")
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Sailing.SailNetwork.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = false
	world.add_child(world.net)
	var ship := preload("res://scripts/LargeSailboat.gd").new()
	ship.position = Sailing.OPEN_WATER
	ship.rotation.y = .67
	world.east_boats["eastlarge"] = ship
	world.add_child(ship)
	ship.set_process(false)
	ship.set_physics_process(false)
	var actor := Sailing.VisualPlayer.new()
	world.player = actor
	world.add_child(actor)
	actor.position = ship.to_global(Vector3(3, 0, -2))
	actor.camera.make_current()
	var light := DirectionalLight3D.new()
	world.add_child(light)
	light.rotation_degrees = Vector3(-48, 35, 0)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color.WHITE
	env.environment.ambient_light_energy = .75
	world.add_child(env)
	await physics_frame
	await physics_frame
	press_boat_key(actor, KEY_J)
	await advance_aboard(actor, ship, 2)
	check(ship.occupant == 1 and not actor._boat_standing, "J boards Aurora at the wheel")
	var behind_mast := ship.deck_camera_position(Vector3(1.95, 3.25, 2.62), Vector3(-1.95, 9, 2.62))
	check(behind_mast.x > 0.0 and behind_mast.y > 4.0, "An exterior orbit stops before the mast above the cabin roof")
	var heading := actor.camera.global_basis.z
	turn_view(actor, ship, Vector2(180, 0))
	check(actor.camera.global_basis.z.dot(heading) < -.85, "Turn to look astern without steering")
	turn_view(actor, ship, Vector2(180, 0))
	check(actor.camera.global_basis.z.dot(heading) > .99, "Complete a full turn with the mouse at the wheel")
	turn_view(actor, ship, Vector2(0, 85))
	check(-actor.camera.global_basis.z.y > .85, "Look up at the rig from the wheel")
	turn_view(actor, ship, Vector2(0, -150))
	check(-actor.camera.global_basis.z.y < -.85, "Look down from high above the hull")
	turn_view(actor, ship, Vector2(0, 65))
	press_boat_key(actor, KEY_5)
	check(actor._top_camera, "The helm also accepts the numbered views")
	press_boat_key(actor, KEY_6)
	ship._request_times.clear()
	press_boat_key(actor, KEY_E)
	ship._process(0.0)
	walk_deck(actor, ship, "move_forward", 195)
	check(actor._boat_standing and absf(actor._boat_local_offset.y - .1) < .12,
		"Forward from the wheel clears the pedestal and reaches the steps")
	await RenderingServer.frame_post_draw
	capture("aurora-escalones.png")
	var distance := actor.camera.global_position.distance_to(actor.global_position)
	var wheel := InputEventMouseButton.new()
	wheel.button_index = MOUSE_BUTTON_WHEEL_UP
	wheel.pressed = true
	actor._input(wheel)
	ship._process(0.0)
	check(actor.camera.global_position.distance_to(actor.global_position) < distance - .2,
		"The first scroll notch actually zooms on deck")
	walk_deck(actor, ship, "move_forward", 60)
	check(ship.is_sheltered(ship.to_local(actor.global_position)), "Walk through the companionway into the cabin")
	await RenderingServer.frame_post_draw
	capture("aurora-camara-interior.png")
	var energy: float = actor.stats.energy
	press_boat_key(actor, KEY_SPACE)
	check(ship.carries(1) and not actor.is_jumping and actor.stats.energy == energy,
		"Space cannot launch through a cabin wall")
	turn_view(actor, ship, Vector2(180, 84))
	var lens := ship.visual.to_local(actor.camera.global_position)
	check(-actor.camera.global_basis.z.y > .8 and lens.y < 3.7 and lens.z > .78,
		"Look behind and up inside the cabin without piercing the roof")
	turn_view(actor, ship, Vector2(-180, -84))
	wheel.button_index = MOUSE_BUTTON_MIDDLE
	actor._input(wheel)
	ship._process(0.0)
	check(not actor.third_person_model.visible and actor.camera.global_position.distance_to(
		ship.visual.to_global(ship.to_local(actor.global_position) + Vector3.UP * 1.65)) < .15,
		"First person uses eye height in the heeled cabin")
	actor._input(wheel)
	walk_deck(actor, ship, "move_back", 60)
	walk_deck(actor, ship, "move_left", 65)
	check(actor._boat_local_offset.x > 1.7 and ship.to_local(actor.global_position).y > 1.5,
		"Climb from the cockpit onto the port side deck")
	walk_deck(actor, ship, "move_forward", 240)
	check(actor._boat_local_offset.y > 6.1, "Real input reaches the bow without micromanaging the taper")
	await RenderingServer.frame_post_draw
	capture("aurora-camara-proa.png")
	walk_deck(actor, ship, "move_back", 505)
	walk_deck(actor, ship, "move_right", 60)
	var stern := ship.to_local(actor.global_position)
	check(stern.z < -6.3 and absf(stern.x) < .4 and stern.y > 1.5,
		"Walk around the cockpit onto the raised aft deck")
	ship._request_times.clear()
	actor.stats.energy = 1.0
	press_boat_key(actor, KEY_SPACE)
	check(ship.carries(1) and not actor.is_jumping, "A tired sailor cannot vault the rail")
	actor.stats.energy = energy
	var health: float = actor.stats.health
	press_boat_key(actor, KEY_SPACE)
	check(not ship.carries(1) and actor.rowing_boat == null and actor.is_jumping and actor.velocity.y > 0.0
		and actor.stats.energy == energy - actor.jump_stamina_cost, "Space leaves the stern with a real jump and one stamina charge")
	var peak: float = actor.position.y
	for step in 120:
		await physics_frame
		actor._physics_process_impl(actor.get_physics_process_delta_time())
		peak = maxf(peak, actor.position.y)
		if step == 30:
			press_boat_key(actor, KEY_J)
			check(actor.rowing_boat == null and not actor.is_in_water, "No reboarding or swimming in midair")
	check(peak > ship.position.y + stern.y + .6 and ship.to_local(actor.position).z < ship.CRUISER_STERN - .4
		and actor._is_swimming and not actor.is_jumping and actor.third_person_model.visible
		and actor.wetness > 0 and actor.stats.health == health,
		"The jump clears the hull collider and ends in normal swimming")
	var splash := ship.to_local(actor.position)
	Input.action_press("move_forward")
	for step in 24:
		await physics_frame
		actor._physics_process_impl(actor.get_physics_process_delta_time())
	Input.action_release("move_forward")
	check(actor._is_swimming and ship.to_local(actor.position).z > splash.z + .3, "Swim back towards the hull under player control")
	ship._request_times.clear()
	press_boat_key(actor, KEY_J)
	await advance_aboard(actor, ship, 2)
	check(actor.rowing_boat == ship and not actor._is_swimming and not actor._boat_standing,
		"Swim back and reboard with J")
	for outward: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.BACK]:
		ship._request_times.clear()
		press_boat_key(actor, KEY_E)
		ship._process(0.0)
		walk_deck(actor, ship, "move_forward", 195)
		walk_deck(actor, ship, "move_right" if outward == Vector3.LEFT else "move_left", 100)
		if outward == Vector3.BACK:
			walk_deck(actor, ship, "move_forward", 240)
		var takeoff := ship.to_local(actor.position)
		ship._request_times.clear()
		press_boat_key(actor, KEY_SPACE)
		for step in 95:
			await physics_frame
			actor._physics_process_impl(actor.get_physics_process_delta_time())
		check(actor._is_swimming and (ship.to_local(actor.position) - takeoff).dot(outward) > 2.8
			and actor.stats.health == health, "Swim clear of the lifelines after jumping from %s" % takeoff)
		var towards := "move_back" if outward == Vector3.BACK else ("move_right" if outward == Vector3.RIGHT else "move_left")
		Input.action_press(towards)
		for step in 18:
			await physics_frame
			actor._physics_process_impl(actor.get_physics_process_delta_time())
		Input.action_release(towards)
		press_boat_key(actor, KEY_J)
		await advance_aboard(actor, ship, 2)
		check(actor.rowing_boat == ship and not actor._is_swimming, "Reboard after swimming towards the hull from %s" % outward)
	ship._request_times.clear()
	press_boat_key(actor, KEY_E)
	ship._process(0.0)
	actor._boat_local_offset = Vector2(-1.1, -6.8)
	ship._request_times.clear()
	walk_deck(actor, ship, "move_back", 42)
	ship._request_times.clear()
	ship.interact(actor)
	check(actor.rowing_boat == null, "Direct interaction cannot reboard a sailor falling from the transom")
	for step in 60:
		await physics_frame
		actor._physics_process_impl(actor.get_physics_process_delta_time())
	check(actor.rowing_boat == null and actor._is_swimming and ship.to_local(actor.position).z < -7.9,
		"Walking out through the open transom leads to the water without Space")
	# At speed, the last sailor leaving causes the empty yacht to furl its
	# sails and slow down. A fixed launch velocity can land back on the hull.
	press_boat_key(actor, KEY_J)
	ship._request_times.clear()
	press_boat_key(actor, KEY_E)
	ship._process(0.0)
	actor._boat_local_offset = Vector2(.95, -6.45)
	ship.velocity = ship.global_basis.z * ship.LARGE_TOP_SPEED
	ship.heel = .22
	ship._process(1.0 / 60.0)
	var start := ship.position
	ship._request_times.clear()
	press_boat_key(actor, KEY_SPACE)
	var landed_on_ship := false
	for step in 100:
		await physics_frame
		var dt: float = actor.get_physics_process_delta_time()
		ship._physics_process(dt)
		actor._physics_process_impl(dt)
		landed_on_ship = landed_on_ship or actor.is_on_floor()
	var relative := ship.to_local(actor.position)
	check(not landed_on_ship and start.distance_to(ship.position) > 5.0 and actor._is_swimming and relative.z < ship.CRUISER_STERN - .4,
		"Clear the slowing transom when jumping from a heeled yacht at full speed: %s" % relative)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	print("CRUISER_FREEDOM_ERRORS=", errors)
	world.free()
	quit(int(errors > 0))

func run() -> void:
	if "--water" in OS.get_cmdline_user_args():
		await water_authority()
		return
	if "--freedom" in OS.get_cmdline_user_args():
		await free_deck()
		return
	if "--actions" in OS.get_cmdline_user_args():
		await onboard_actions()
		return
	if "--helm-preview" in OS.get_cmdline_user_args():
		await occupied_helm()
		return
	if "--cabin-preview" in OS.get_cmdline_user_args():
		await cabin_preview()
		return
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixture.Fixtures.TestNetwork.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = true
	world.add_child(world.net)
	world.player = Fixture.Fixtures.TestPlayer.new()
	world.add_child(world.player)
	Coast.create(world, true)
	await physics_frame
	await physics_frame
	var ship = world.east_boats.eastlarge
	var tender = world.east_boats.easttender
	check(ship.contains_hull_at(ship.position, ship.rotation.y), "Berth clears pier, launch and seabed")
	check(ship.towed_boat == tender, "Real animated rowboat starts attached")
	var landing: Dictionary = ship.find_exit_position()
	check(not landing.is_empty(), "Ship has dry boarding access")
	if landing.is_empty():
		quit(1)
		return
	world.player.position = landing.position
	ship.request_action(1, "enter")
	check(ship.occupant == 1, "Board from walkway")
	await inventory_meals(world, ship)
	check(ship.sails_lowered and ship._desired_hoist(true, false, false) == 0.0,
		"Aurora keeps its sails stowed until the skipper raises them")
	ship._request_times.clear()
	ship.deck_command("sails_raise")
	check(not ship.sails_lowered and ship._desired_hoist(true, false, false) == 1.0,
		"The skipper can raise sails explicitly")
	ship._request_times.clear()
	ship.deck_command("sails_lower")
	check(ship.sails_lowered and ship._snapshot().large.sails_lowered
		and ship.save_state().large_sails_lowered, "Lowered sails persist in snapshots and saves")
	ship.hoist = 1.0
	ship.Wind.test_reading = Vector2.ZERO
	ship.Wind.steady = true
	for frame in 20:
		ship._physics_process(.1)
	check(ship.hoist < .01, "Lowering the sails actually furls the rig through authoritative physics")
	# Las plazas de tripulación se sitúan en los bancos reales del crucero;
	# ampliar las coordenadas del balandro colocaba a los personajes fuera.
	var crew_fit := true
	for seat in 3:
		var spot: Vector3 = ship._seat_origin(seat)
		crew_fit = crew_fit and absf(spot.x) >= .9 and absf(spot.x) <= 1.2
		crew_fit = crew_fit and absf(spot.y - 1.22) < .02
		crew_fit = crew_fit and spot.z >= -5.55 and spot.z <= -1.05
	check(crew_fit, "All three crew seats fit the actual cockpit benches")
	ship._request_times.clear()
	ship.request_action(1, "anchor_down")
	check(ship.anchored, "Helmsman drops anchor")
	ship._request_times.clear()
	ship.request_action(1, "cabin")
	ship._sync_sleepers()
	check(not world.player.is_sleeping, "Helm seat is not inside the cabin")
	check(ship.boat_local_walkable(Vector2(0, -5.2))
		and ship.boat_local_walkable(Vector2(.62, .85))
		and ship.boat_local_walkable(Vector2(.55, 2.2))
		and ship.boat_local_walkable(Vector2(0, 3.5))
		and ship.boat_local_walkable(Vector2(1.70, 2.5))
		and ship.boat_local_walkable(Vector2(0, 5.45)), "Cockpit, cabin, side decks and foredeck walkable")
	check(not ship.boat_local_walkable(Vector2(1.2, 2.5))
		and ship.clamp_boat_local_move(Vector2(0, 3.5), Vector2(1.6, 3.5)).x < 1.0,
		"Cabin walls and berths block walking")
	var companion_route := [Vector2(0,-5.2), Vector2(.45,-5.2), Vector2(.45,-1.25),
		Vector2(.55,.75), Vector2(.55,1.45), Vector2(.65,2.20),
		Vector2(.55,2.85), Vector2(.36,3.08), Vector2(.15,3.20), Vector2(.07,3.30), Vector2(0,3.55)]
	var companion_clear := true
	for ri in range(companion_route.size() - 1):
		companion_clear = companion_clear and ship.boat_local_path_clear(companion_route[ri], companion_route[ri + 1])
	check(companion_clear, "Companionway stairs connect cockpit to cabin")
	check(absf(ship.boat_deck_height(Vector2(.55, .90)) - .68) < .01
		and absf(ship.boat_deck_height(Vector2(.55, 1.10)) - .64) < .01
		and absf(ship.boat_deck_height(Vector2(.55, 1.30)) - .60) < .01
		and absf(ship.boat_deck_height(Vector2(.55, 1.60)) - .60) < .01,
		"Shallow companionway meets the raised cabin sole")
	await authored_walk_surfaces(world, ship)
	check(not ship.boat_local_requires_crouch(Vector2(.55, .95))
		and not ship.boat_local_requires_crouch(Vector2(.55, 1.65))
		and not ship.boat_local_requires_crouch(Vector2(0, 4.4))
		and not ship.boat_local_requires_crouch(Vector2(1.8, 1.65)),
		"Companionway, galley, berths and side decks have standing headroom")
	ship._request_times.clear()
	ship.request_action(1, "stand")
	check(ship.occupant_standing and ship._stand_offset.z < -4.5, "Helmsman stands up at wheel")
	ship._request_times.clear()
	ship.request_action(1,"anchor_up")
	check(not ship.anchored,"Walking skipper can weigh anchor")
	ship._request_times.clear()
	ship.request_action(1,"anchor_down")
	check(ship.anchored,"Walking skipper can drop anchor")
	ship.request_action(2,"anchor_up")
	check(ship.anchored,"Other peers cannot operate the skipper's anchor")
	# Remote walkers send absolute deck coordinates over rowboat_input. The
	# server must place its proxy there even while anchored; moving the local
	# test player directly used to hide this broken contract.
	world.player.is_puppet = true
	world.player._boat_standing = true
	world.player._boat_local_offset = Vector2(0, -5.2)
	world.server_proxies[1] = world.player
	for point: Vector2 in companion_route:
		ship.accept_input(1, point)
		ship._sync_authoritative_position()
	var remote_local: Vector3 = ship.to_local(world.player.global_position)
	check(Vector2(remote_local.x, remote_local.z).distance_to(companion_route[-1]) < .03
		and ship.can_sleep(1), "Remote walking packets reach the bunks while anchored")
	var remote_offset: Vector3 = ship._stand_offset
	ship.accept_input(2, Vector2(0, -5.2))
	ship.accept_input(1, Vector2(NAN, 0))
	check(ship._stand_offset == remote_offset, "Other peers and nonfinite deck coordinates are rejected")
	ship._request_times.clear()
	ship.request_action(1, "cabin")
	check(ship.sleepers.has(1), "Server accepts sleeping from the replicated cabin position")
	ship.wake_up(1)
	world.server_proxies.erase(1)
	world.player.is_puppet = false
	# Moverse hasta la compañía no debe permitir teletransporte de vuelta
	# al timón al pulsar E: el servidor verifica la posición ACTUAL.
	# Stand on the port side of the aisle. At x=0 a world-space round trip
	# can make either bunk nearer, while both checks below require bunk 0.
	var cabin_local := Vector3(-.07, ship.boat_deck_height(Vector2(-.07, 3.30)), 3.30)
	world.player._boat_local_offset = Vector2(cabin_local.x, cabin_local.z)
	world.player._boat_standing = true
	world.player.global_position = ship.to_global(cabin_local)
	ship._request_times.clear()
	ship.request_action(1, "stand")
	check(ship.occupant_standing, "E cannot teleport from cabin back to the wheel")
	# Desde los pasillos se llega a proa; los bancos de la bañera bloquean
	# pasar a través de su madera aunque el casco sea cinemático.
	check(not ship.boat_local_walkable(Vector2(1.05, -3.32))
		and ship.boat_local_walkable(Vector2(1.65, 1.15))
		and ship.boat_local_walkable(Vector2(.18, 5.85)),
		"Walk corridors respect benches, side decks and bow")
	check(absf(ship.LARGE_LENGTH - 2.0 * ship.hull_contact_half_length()) < .01 and
		ship.LARGE_BEAM >= 2.0 * ship.hull_contact_radius() - .02,
		"Cruiser scale fits its 15.1 x 4.55 m floating footprint")
	# El servidor solo conoce el punto donde el timonel se levantó; al caminar
	# por el barco la posición real está en el PlayerController. La ayuda y la
	# tecla de dormir deben usar esa posición real, no el punto inicial.
	ship._stand_offset = Vector3(0, ship.boat_deck_height(Vector2(0, -5.15)), -5.15)
	world.player._boat_local_offset = Vector2(cabin_local.x, cabin_local.z)
	world.player._boat_standing = true
	world.player.global_position = ship.to_global(cabin_local)
	check(ship.passenger_prompt().contains("B/D: dormir"), "Cabin prompt follows the walking position")
	ship._request_times.clear()
	world.player._boat_sleep_key_pressed()
	ship._sync_sleepers()
	check(world.player.is_sleeping and ship.sleepers.has(1) and not ship.occupant_standing and ship._seat_origin(-1) == ship.bunk_pose_position(0), "D key rests in actual cabin bunk")
	ship.wake_up(1)
	world.player.stop_sleep()
	ship._sync_sleepers()
	check(ship.occupant_standing and ship._stand_offset.z > 2.0, "Wake up standing inside cabin")
	ship._request_times.clear()
	ship.request_action(1, "cabin")
	ship._sync_sleepers()
	check(world.player.is_sleeping and not ship.occupant_standing and ship._seat_origin(-1) == ship.bunk_pose_position(0), "Direct bunk command still rests in cabin")
	ship.wake_up(1)
	world.player.stop_sleep()
	ship._sync_sleepers()
	var galley_local := Vector3(.10, ship.boat_deck_height(Vector2(.10, 1.70)), 1.70)
	ship._stand_offset = galley_local
	world.player._boat_local_offset = Vector2(galley_local.x, galley_local.z)
	world.player._boat_standing = true
	world.player.global_position = ship.to_global(galley_local)
	var skewer = Item.create("Carne ensartada", "food", .45, 1, 8.0)
	world.player.inventory.add_item(skewer)
	for si in range(world.player.inventory.items.size()):
		if str(world.player.inventory.items[si].item_name) == "Carne ensartada":
			world.player._select_held_item(si)
			break
	ship._request_times.clear()
	check(ship.use_galley(1), "Galley accepts skewered food beside stove")
	for child in ship.get_children():
		if child is Timer:
			child.timeout.emit()
	await ship.get_tree().process_frame
	var cooked := false
	for it in world.player.inventory.items:
		if it != null and str(it.item_name) == "Carne cocinada":
			cooked = true
	check(cooked, "Galley cooks skewered food")
	world.player.inventory.items.clear()
	await check_provisions(world, ship)
	var item = Item.create("Test cargo","resource",.5,2,0)
	world.player.inventory.add_item(item)
	world._backpack_action = ship
	world._backpack_store(0)
	check(ship.hold_weight() == .5 and world.player.inventory.items[0].quantity == 1, "Deposit one unit through player inventory")
	world._backpack_action = ship
	world._backpack_take(0)
	check(ship.hold_weight() == 0 and world.player.inventory.get_item_count("Test cargo") == 2, "Withdraw without duplicating cargo")
	var saved: Dictionary = ship.save_state()
	var legacy_saved: Dictionary = saved.duplicate(true)
	legacy_saved["x"] = ship.LEGACY_LARGE_BERTH.x
	legacy_saved["z"] = ship.LEGACY_LARGE_BERTH.z
	ship.restore_state(legacy_saved)
	check(ship.position.distance_to(ship.LARGE_BERTH) < .01, "Migrate factory berth to enlarged hull")
	var previous: Vector3 = ship.PREVIOUS_LARGE_BERTH
	legacy_saved["x"] = previous.x
	legacy_saved["z"] = previous.z
	legacy_saved.large_anchor.pos = [previous.x, previous.y, previous.z]
	tender.position = previous + Vector3(-2, 0, ship.LARGE_HALF_BEAM + 2.3)
	ship.restore_state(legacy_saved)
	ship._resolve_pending_tow()
	check(ship.position.distance_to(ship.LARGE_BERTH) < .01 and ship.anchor_position.distance_to(ship.LARGE_BERTH) < .01
		and ship.towed_boat == tender and tender.position.distance_to(ship.tender_abeam_position()) < .01,
		"Anchored cruiser and attached tender both leave the launch channel clear after migration")
	ship.restore_state(saved)
	ship._resolve_pending_tow()
	ship._request_times.clear()
	check(ship.transfer_tender(1) and tender.occupant == 1 and not ship.is_towing(), "Transfer to free rowing boat")
	ship._request_times.clear()
	check(ship.transfer_tender(1) and ship.occupant == 1 and tender.occupant == 0, "Return to helm")
	ship._request_times.clear()
	ship.request_action(1, "tow_attach")
	check(ship.towed_boat == tender, "Reattach same tender")
	ship.restore_state(saved, world.player)
	ship._resolve_pending_tow()
	check(ship.towed_boat == tender and ship.anchored, "Restore anchor and tow")
	ship._request_times.clear()
	ship.request_action(1, "anchor_up")
	check(not ship.anchored, "Weigh anchor")
	ship.global_position = Vector3(650,.065,420)
	ship.rotation.y = 0
	tender.global_position = ship.global_position - ship.global_basis.z * (ship.LARGE_HALF_LENGTH + ship.TOW_ROPE_LENGTH + 2.0)
	var stern_start: Vector3 = tender.global_position
	var bow_start: Vector3 = ship.global_position
	ship.Wind.test_reading = Vector2(8,90)
	ship.Wind.steady = true
	ship.autotrim = true
	ship._request_times.clear()
	ship.request_action(1, "sails_raise")
	for step in 180:
		ship.accept_input(1, Vector2(-.55, 0))
		ship.simulate(.05)
		ship._apply_large_boat_limits(.05)
		ship._update_tow(.05)
	check(ship.global_position.distance_to(bow_start) > 2 and absf(ship.rotation.y) > .1, "Rudder changes course underway")
	check(ship.towed_boat == tender and tender.global_position.distance_to(stern_start) > 2 and tender.global_position.distance_to(ship.global_position) < ship.TOW_BREAK_DISTANCE, "Tender follows sailing hull")
	ship.Wind.test_reading = Vector2.ZERO
	ship.Wind.steady = true
	ship.release_tow()
	# Colisión a pasos lentos (150 ms): barco grande contra bote ligero.
	# Verifica transferencia de momento y evita que uno atraviese al otro.
	var skiff = world.east_boats["east2"]
	skiff.set_physics_process(false)
	ship.set_physics_process(false)
	ship.global_position = Vector3(700, .065, 300)
	ship.rotation.y = PI / 2
	ship.velocity = Vector3(6.2, 0, 0)
	ship.yaw_rate = 0.0
	ship.rudder = 0.0
	ship.hoist = 0.0
	ship.anchored = false
	ship.bumps = 0
	skiff.global_position = Vector3(715.0, .065, 300)
	skiff.rotation.y = PI / 2
	skiff.speed = 0.0
	skiff.drift_velocity = Vector3.ZERO
	var before_skiff: float = skiff.global_position.x
	for step in 18:
		ship.simulate(.15)
		ship._apply_large_boat_limits(.15)
		skiff.simulate(.15)
	var overlap := preload("res://scripts/BoatCollision.gd").capsule_contact(
		ship.global_position, ship.rotation.y, ship.hull_contact_half_length(), ship.hull_contact_radius(),
		skiff.global_position, skiff.rotation.y, skiff.hull_contact_half_length(), skiff.hull_contact_radius())
	check(skiff.global_position.x > before_skiff + .10,
		"Cruiser impact pushes the rowing boat, even with 150 ms frames")
	check(overlap.is_empty() or float(overlap.get("penetration", 0.0)) < .05,
		"Large cruiser and rowing boat finish separated")
	check(ship.bumps > 0, "Large cruiser records an audible hull impact")
	# Dos barcas pequeñas sin tripulación también intercambian velocidad.
	var skiff_b = world.east_boats["east3"]
	skiff_b.set_physics_process(false)
	skiff.global_position = Vector3(700, .065, 345)
	skiff.rotation.y = PI / 2
	skiff.speed = 0.0
	skiff.drift_velocity = Vector3(2.4, 0, 0)
	skiff_b.global_position = Vector3(706.2, .065, 345)
	skiff_b.rotation.y = PI / 2
	skiff_b.speed = 0.0
	skiff_b.drift_velocity = Vector3.ZERO
	for step in 24:
		skiff.simulate(.15)
		skiff_b.simulate(.15)
	check(skiff_b.global_position.x > 706.3, "Unmanned rowing boats exchange impulse")
	var skiff_overlap := preload("res://scripts/BoatCollision.gd").capsule_contact(
		skiff.global_position, skiff.rotation.y, skiff.hull_contact_half_length(), skiff.hull_contact_radius(),
		skiff_b.global_position, skiff_b.rotation.y, skiff_b.hull_contact_half_length(), skiff_b.hull_contact_radius())
	check(skiff_overlap.is_empty() or float(skiff_overlap.get("penetration", 0.0)) < .05,
		"Rowing boats cannot remain interpenetrating")
	ship.Wind.test_reading = Vector2(-1,0)
	ship.Wind.steady = false
	print("CRUISER_ERRORS=", errors)
	world.free()
	quit(int(errors > 0))
