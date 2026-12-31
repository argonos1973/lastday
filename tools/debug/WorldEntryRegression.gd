extends SceneTree
const FlightDisplay = preload("res://scripts/HelicopterDisplay.gd")

class Cover extends Node3D:
	var pending := [0,1,2,3,4,5,6,7]
	var focus := Vector3.INF
	var focus_updates := 0
	func update_focus(position_world: Vector3, _detail: float):
		focus = position_world
		focus_updates += 1
class Player extends Node3D:
	var third_person_model := Node3D.new()
	var third_person_ground_offset := 0.0
	func _ready(): add_child(third_person_model)
class Avatar extends Node3D:
	var third_person_model: Node3D
	var third_person_ground_offset := 0.0
	var setups := 0
	func setup_as_puppet(): setups += 1
class Net extends Node:
	var is_connected := true
	var is_host := false
	var is_dedicated_server := false
	var players := {}
	var animals := {}
class World extends "res://scripts/Main.gd":
	func _ready(): set_process(false); set_physics_process(false)
	func _exit_tree():
		_quit_final_sent = true
		super._exit_tree()
	func _world_entry_render_positions(original_position: Vector3) -> Array[Vector3]:
		return [Vector3(20, 2, 20), original_position]
	func _update_near_ground_cover():
		if not _near_ground_cover.pending.is_empty(): _near_ground_cover.pending.pop_front()
	func update_cover_real(): super._update_near_ground_cover()
func _initialize(): call_deferred("run")
func check_m4_sight(actor: PlayerController) -> int:
	var sight := actor.find_child("AdsViewport", true, false) as SubViewport
	if sight == null or sight.get_texture().get_image().is_invisible():
		push_error("Entry must draw the M4 sight before the first aim")
		return 1
	var errors := 0
	var slot := actor._find_free_back_slot()
	if slot < 0 or not actor.receive_pickup_item(Item.create(actor.M4_NAME, "weapon_rifle", 3.0)) or not actor.use_back_item(slot):
		push_error("Could not equip the M4 after entry")
		return 1
	for attempt in 2:
		if actor._is_aiming or is_instance_valid(actor._scope_overlay) or sight.get_parent().is_visible_in_tree() \
				or RenderingServer.viewport_get_update_mode(sight.get_viewport_rid()) != RenderingServer.VIEWPORT_UPDATE_DISABLED:
			errors += 1;push_error("An inactive sight must not cover the world or render in the background")
		actor._toggle_aim()
		var overlay = actor._scope_overlay
		if not is_instance_valid(overlay) or overlay._ads_viewport != sight or not sight.get_parent().is_visible_in_tree():
			push_error("Every M4 aim must show the viewport prepared during entry")
			return errors + 1
		await RenderingServer.frame_post_draw
		if not overlay._ads_gun_rig.transform.is_equal_approx(Transform3D.IDENTITY) or overlay._ads_flash_light.light_energy != 0.0:
			errors += 1;push_error("Reopening the M4 sight must not replay recoil or flash")
		if RenderingServer.viewport_get_update_mode(sight.get_viewport_rid()) != RenderingServer.VIEWPORT_UPDATE_DISABLED:
			errors += 1;push_error("A steady sight must reuse its rendered image")
		# Freeze the 20 ms pose: a synchronous GPU readback can take longer
		# than the entire flash on a cold renderer.
		overlay.set_process(false)
		var steady := sight.get_texture().get_image().get_data()
		overlay.muzzle_flash()
		overlay._process(.02)
		if RenderingServer.viewport_get_update_mode(sight.get_viewport_rid()) == RenderingServer.VIEWPORT_UPDATE_DISABLED:
			errors += 1;push_error("Firing must redraw the sight")
		if attempt == 0:
			await process_frame
			await RenderingServer.frame_post_draw
			if sight.get_texture().get_image().get_data() == steady:
				errors += 1;push_error("The muzzle flash and recoil must reach the rendered image")
			actor._cancel_aim()
		else:
			actor._toggle_aim()
		await process_frame
	if not actor.receive_pickup_item(Item.create(actor.RIFLE_NAME, "weapon_rifle", 3.5)):
		push_error("Could not pick up the second rifle")
		return errors + 1
	# The burst has ended but the shooter's animation is still playing.
	actor.third_person_action_animation = actor._rifle_fire_animation
	actor.third_person_action_timer = .25
	actor._is_firing = true
	var aim := InputEventMouseButton.new()
	aim.button_index = MOUSE_BUTTON_RIGHT
	aim.pressed = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(aim)
	if actor._rifle_fire_animation.is_empty() or not actor._is_aiming or not sight.get_parent().is_visible_in_tree():
		push_error("The first right click after a burst must reopen the M4 sight")
		return errors + 1
	# J swaps shoulders without releasing the right mouse button.
	if not actor.use_back_item(slot) or not is_instance_valid(actor._scope_overlay) \
			or actor._scope_overlay._iron_sights or sight.get_parent().is_visible_in_tree():
		errors += 1;push_error("Switching to the sniper rifle must hide the M4 immediately")
	if not actor.use_back_item(slot) or not is_instance_valid(actor._scope_overlay) or actor._scope_overlay._ads_viewport != sight:
		errors += 1;push_error("Switching back must reuse the prepared M4")
	if not actor.store_held_on_back() or actor._is_aiming or is_instance_valid(actor._scope_overlay):
		errors += 1;push_error("Stowing an aimed M4 must release the sight")
	return errors

func check_equipment_preparation(world: Node3D) -> int:
	if DisplayServer.get_name() == "headless":
		return 0
	var errors := 0
	var old_camera := root.get_camera_3d()
	var old_mouse := Input.mouse_mode
	var actor := preload("res://scripts/PlayerController.gd").new()
	actor.name = "Player"
	world.add_child(actor)
	actor.set_process(false)
	actor.set_physics_process(false)
	# Match Main during loading. Mouse motion from the desktop would rotate
	# the actor between the two snapshots, independently of preparation.
	actor.set_process_input(false)
	# The window can receive focus after the first frame. Finish the real
	# player's deferred mouse capture before measuring the preview actors.
	root.grab_focus()
	var focus_deadline := Time.get_ticks_msec() + 3000
	while not root.has_focus() and Time.get_ticks_msec() < focus_deadline:
		await process_frame
	await process_frame
	actor.camera.make_current()
	var snapshot := func() -> Array:
		return [actor.inventory.items.map(func(item): return item.to_dict()),
			actor._equipped_slots.duplicate(true), actor.equipped_backpack,
			actor._has_rifle, actor._mounted_rifle_item, actor.global_transform, Input.mouse_mode]
	var before: Array = snapshot.call()
	actor.prepare_combat_effects()
	actor.begin_combat_render_warmup()
	var holder: Node3D = actor._combat_warm_holder
	actor.begin_combat_render_warmup()
	if actor._combat_warm_holder != holder:
		errors += 1;push_error("Repeated equipment preparation must reuse its holder")
	var previews := holder.find_children("EquipmentWarmup*", "", false, false)
	if previews.size() != 2:
		errors += 1;push_error("Both common animated equipment variants must be prepared")
	for preview in previews:
		if preview.inventory != null or preview.equipment != null or preview.is_in_group("remote_player") or preview.collision_layer != 0 or preview.collision_mask != 0:
			errors += 1;push_error("Preparation avatars must have no inventory, network identity or active collision")
		for hitbox in preview.find_children("*", "CollisionObject3D", true, false):
			if hitbox.collision_layer != 0 or hitbox.collision_mask != 0:
				errors += 1;push_error("Preparation hitboxes must not affect the world")
	for frame in 3:
		await process_frame
		await RenderingServer.frame_post_draw
	var after: Array = snapshot.call()
	for i in before.size():
		if before[i] != after[i]:
			var field: String = ["inventory", "slots", "backpack", "equipment", "mount", "transform", "mouse mode"][i]
			errors += 1;push_error("Preparation changed the player's " + field)
	if actor.is_processing_input():
		errors += 1;push_error("Preparation re-enabled input behind the loading screen")
	if root.get_camera_3d() != actor.camera:
		errors += 1;push_error("Preparation changed the player's camera")
	actor.finish_combat_render_warmup()
	if is_instance_valid(holder) or actor._combat_warm_holder != null:
		errors += 1;push_error("Equipment preparation must release every temporary avatar")
	errors += await check_m4_sight(actor)
	actor.free()
	if is_instance_valid(old_camera): old_camera.make_current()
	Input.mouse_mode = old_mouse
	return errors
func run():
	var previous_mute := AudioServer.is_bus_mute(0)
	AudioServer.set_bus_mute(0, false)
	var world := World.new(); root.add_child(world); current_scene = world
	world.net=Net.new();world.add_child(world.net)
	world.player=Player.new();world.add_child(world.player)
	world._near_ground_cover=Cover.new();world.add_child(world._near_ground_cover)
	world._create_loading_overlay()
	world._hold_loading_audio()
	var avatars := []
	for i in 4:
		var avatar := Avatar.new();world.add_child(avatar);avatars.append(avatar);world._pending_puppets.append(avatar)
	var errors := 0
	errors += await check_equipment_preparation(world)
	var audio := AudioSystem.new()
	world.add_child(audio)
	audio.set_process(false)
	var previous_volume := AudioServer.get_bus_volume_db(0)
	AudioServer.set_bus_volume_db(0, -6.0)
	audio.setup(world.player, null)
	if not is_equal_approx(AudioServer.get_bus_volume_db(0), -6.0):
		errors += 1;push_error("Starting ambience must preserve the user's Master volume")
	AudioServer.set_bus_volume_db(0, previous_volume)
	if not AudioServer.is_bus_mute(0):
		errors += 1;push_error("World construction and render preparation must be silent")
	world._process_pending_puppets();world._process_pending_puppets()
	var count := 0
	for avatar in avatars: count += avatar.setups
	if count != 1: errors += 1;push_error("Loading admits only one avatar per frame, including repeated calls")
	if DisplayServer.get_name() != "headless":
		world.net.animals={"wolf_a":{"t":"wolf","x":0.0,"y":0.0,"z":0.0},"wolf_b":{"t":"wolf","x":3.0,"y":0.0,"z":0.0}}
		world._update_puppet_animals();world._update_puppet_animals()
		if world.puppet_animals.size()!=1: errors+=1;push_error("Repeated calls must not spawn two animal models in a frame")
	var resumed := [0]
	var count_frame := func(): resumed[0] += 1
	process_frame.connect(count_frame)
	await world._prepare_world_entry_details()
	process_frame.disconnect(count_frame)
	if resumed[0] < 7: errors += 1;push_error("Entry must yield while the nearby cover is being built")
	if not world._near_ground_cover.pending.is_empty() or not world._pending_puppets.is_empty(): errors += 1;push_error("Entry returned before local detail / actors were ready")
	if DisplayServer.get_name() != "headless" and world.puppet_animals.size()!=2: errors+=1;push_error("Entry must finish the initial animal snapshot")
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position = Vector3(2,3,7)
	camera.rotation = Vector3(-.2,.4,.1)
	camera.fov = 73.0
	camera.cull_mask = 1 | (1 << 17)
	camera.make_current()
	var original_view := camera.global_transform
	var original_player: Transform3D = world.player.transform
	var directions := {}
	var positions := {}
	var view_settings := [true]
	var instrument_draws := [0]
	var pad := Vector3(-395,56,-369)
	var pad_seen := [false]
	var lit_cockpit := [false]
	var mobile := DisplayServer.get_name() != "headless" and RenderingServer.get_current_rendering_method() == "mobile"
	var receiver: MeshInstance3D
	if mobile:
		receiver = MeshInstance3D.new()
		receiver.layers = 1 << 17
		receiver.mesh = BoxMesh.new()
		receiver.position = Vector3.FORWARD * 4
		camera.add_child(receiver)
	if DisplayServer.get_name() != "headless":
		world.net.is_connected = false
		world._spawn_helicopter(world.Helicopter.SUMMIT_ID, pad, 0)
		world.aviation_sites[world.Helicopter.SUMMIT_ID] = pad
		world.net.is_connected = true
	var observe_draw := func():
		var active := root.get_camera_3d()
		if active != null and active != camera:
			for panel in active.get_children():
				if panel is FlightDisplay and active.is_position_in_frustum(panel.global_position):
					instrument_draws[0] += 1
					var preview := active.get_node_or_null("Searchlight") as SpotLight3D
					if preview != null and preview.is_visible_in_tree() and preview.shadow_enabled:
						lit_cockpit[0] = active.global_position.distance_to(pad) < 5
			view_settings[0] = view_settings[0] and active.cull_mask == camera.cull_mask and world.player.transform.is_equal_approx(original_player)
			if active.global_position.distance_to(pad) < 100:
				pad_seen[0] = pad_seen[0] or active.is_position_in_frustum(pad)
			else:
				directions[active.global_basis.z.snapped(Vector3.ONE * .001)] = true
				positions[active.global_position] = true
				view_settings[0] = view_settings[0] and active.fov == camera.fov
	RenderingServer.frame_post_draw.connect(observe_draw)
	await world._prepare_world_entry_render()
	RenderingServer.frame_post_draw.disconnect(observe_draw)
	if DisplayServer.get_name() != "headless" and (directions.size() != 8 or positions.size() != 2 or not positions.has(original_view.origin) or not view_settings[0]):
		errors += 1;push_error("Entry must render distant views and spawn in eight directions without moving the player")
	if DisplayServer.get_name() != "headless":
		var aircraft = world.helicopters[world.Helicopter.SUMMIT_ID]
		if instrument_draws[0] == 0 or instrument_draws[0] > 2 or aircraft.occupant or is_instance_valid(aircraft._readout):
			errors += 1;push_error("Draw the instruments briefly during entry without boarding or activating an idle cockpit")
		var beam: SpotLight3D = aircraft._searchlight_mount.get_node("Searchlight")
		if aircraft.searchlight or aircraft._searchlight_mount.visible or aircraft._main_spin._sweep.visible \
				or beam.spot_angle != 16.0 or beam.spot_range != 370.0 or not beam.shadow_enabled:
			errors += 1;push_error("Entry must leave the parked rotor and the real searchlight untouched")
	if root.get_camera_3d() != camera or not camera.global_transform.is_equal_approx(original_view) or not world.player.transform.is_equal_approx(original_player):
		errors += 1;push_error("Render warmup must restore the camera without moving the player or changing their view")
	if world.get_node_or_null("EntryRenderWarmup") != null or world._entry_render_focus.is_finite():
		errors += 1;push_error("Render warmup must release its temporary camera and focus")
	if mobile:
		if not pad_seen[0] or not lit_cockpit[0]:
			errors += 1;push_error("Entry must prepare the spotlight from the cockpit and above the distant helipad")
		# Exercise both the bare beam and the pilot's overlapping muzzle light.
		var spot := SpotLight3D.new()
		spot.light_cull_mask = receiver.layers
		spot.spot_range = 8
		camera.add_child(spot)
		var omni := OmniLight3D.new()
		omni.light_cull_mask = receiver.layers
		omni.omni_range = 8
		spot.add_child(omni)
		var counter := RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION
		var before := RenderingServer.get_rendering_info(counter)
		for overlap in [false, true]:
			omni.visible = overlap
			await process_frame
			await RenderingServer.frame_post_draw
		if RenderingServer.get_rendering_info(counter) != before:
			errors += 1;push_error("First spotlight after entry compiled a new material variant")
		spot.free()
		receiver.free()
	var grass := MultiMeshInstance3D.new()
	world.add_child(grass)
	world._grass_batch_nodes.append(grass)
	world.update_cover_real()
	var cover = world._near_ground_cover
	if cover.focus != world.player.global_position:
		errors += 1;push_error("Normal camera anchors ground cover to the player")
	camera.global_position = Vector3(-7,3,0)
	world.update_cover_real()
	if cover.focus != world.player.global_position:
		errors += 1;push_error("Orbiting the camera must not move ground-cover focus")
	camera.global_position = Vector3(100,30,100)
	world.update_cover_real()
	if cover.focus != camera.global_position:
		errors += 1;push_error("Detached views still request ground cover at the camera")
	var updates: int = cover.focus_updates
	world._entry_render_focus = Vector3.ONE
	world.update_cover_real()
	if cover.focus_updates != updates:
		errors += 1;push_error("Render preparation must not rebuild distant ground cover")
	world._entry_render_focus = Vector3.INF
	camera.global_transform = original_view
	world._grass_batch_nodes.clear()
	var sea := preload("res://scripts/SeaAmbience.gd").new()
	world.add_child(sea)
	sea.set_process(false)
	world.player.position = Vector3(preload("res://scripts/EastCoast.gd").shore_x(437), .2, 437)
	sea._process(.31)
	if sea._player.playing or sea._offshore.playing:
		errors += 1;push_error("Surf must not start while the loading overlay covers the world")
	world._loading_countdown = .001
	world._process_loading_countdown(.01)
	sea._process(.31)
	if AudioServer.is_bus_mute(0) or not sea._player.playing or sea._player.volume_db > -19.0:
		errors += 1;push_error("Completing loading restores sound and starts quieter surf at the shore")
	const Wind = preload("res://scripts/SeaWind.gd")
	var old_reading := Wind.test_reading
	var old_steady := Wind.steady
	Wind.steady = true
	world.player.position = Vector3(700, .265, 300)
	Wind.test_reading = Vector2(4.2, 270)
	for i in 12: sea._process(.31)
	var calm_db := sea._offshore.volume_db
	Wind.test_reading.x = 12.0
	for i in 12: sea._process(.31)
	var rough_db := sea._offshore.volume_db
	print("OFFSHORE_AUDIO calm_db=", calm_db, " rough_db=", rough_db)
	if sea._player.playing or not sea._offshore.playing or calm_db < -16 or rough_db < calm_db + 4.0 or rough_db > -5:
		errors += 1;push_error("Offshore wash replaces beach surf and grows with wind without clipping")
	Wind.test_reading = old_reading
	Wind.steady = old_steady
	world.player.position.x = 300
	for i in 12: sea._process(.31)
	if sea._player.playing or sea._offshore.playing:
		errors += 1;push_error("The surf must still stop inland")
	AudioServer.set_bus_mute(0, true)
	world._create_loading_overlay()
	world._loading_countdown = .001
	world._process_loading_countdown(.01)
	if not AudioServer.is_bus_mute(0):
		errors += 1;push_error("Loading must preserve the user's existing mute preference")
	AudioServer.set_bus_mute(0, false)
	world._create_loading_overlay()
	world._near_ground_cover.pending=[1,2,3]
	world._scene_quitting=true
	await world._prepare_world_entry_details()
	await world._prepare_world_entry_render()
	if world._near_ground_cover.pending.size()!=3: errors+=1;push_error("Disconnect/quit cancels the entry preparation")
	world.queue_free();for i in 4:await process_frame
	if AudioServer.is_bus_mute(0):
		errors += 1;push_error("Leaving during loading must not leave the menu muted")
	AudioServer.set_bus_mute(0, previous_mute)
	print("WORLD_ENTRY errors=",errors)
	quit(1 if errors else 0)
