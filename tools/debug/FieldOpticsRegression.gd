extends "res://tools/debug/NorthValleyClientRegression.gd"
## Aim at the imported models, then use each through the player's inputs.
## --sites loads the coast and observatory without streaming the full forest.

const Optics = preload("res://scripts/FieldOptics.gd")
const EastCoast = preload("res://scripts/EastCoast.gd")
const Sites = preload("res://scripts/NorthSites.gd")
const Hud = preload("res://scripts/HUD.gd")

func _sites() -> World:
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	world.net.is_host = true
	root.add_child(world)
	current_scene = world
	world._create_environment()
	world._create_day_night()
	EastCoast.create(world, false)
	Sites._high_route(world, false)
	await physics_frame
	await physics_frame
	return world

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("FieldOpticsRegression requires a renderer")
		quit(1)
		return
	var out := _preview_output()
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
	var world := await _sites() if "--sites" in OS.get_cmdline_user_args() else await generate_world(World.new(),false,true)
	world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()
	var actor := Hiker.new()
	world.player = actor
	world.add_child(actor)
	actor.set_process_input(false)
	actor.set_physics_process(false)
	actor.stats.set_process(false)
	actor.equip_backpack("Mochila militar")
	actor.camera.make_current()
	world.hud = Hud.new()
	world.add_child(world.hud)
	world.hud.setup(actor, world.day_cycle, world)
	var seen := {}
	var count := 0
	var ship = world.east_boats.eastfish
	ship.set_process(false)
	ship.set_physics_process(false)
	await physics_frame
	var devices := []
	for id: String in world.world_actions_by_id:
		if id.begins_with(Optics.PICKUP_PREFIX):
			devices.append(world.world_actions_by_id[id])
	check(devices.size()==world._camp_tents.size()+2,"One pickup per tent, observatory and station")
	devices.append_array(get_nodes_in_group("field_optics"))
	for device in devices:
		var kind := "tent"
		var at: Vector3
		var point: Vector3 = device.global_position
		var aboard := device is Optics.DeckPair
		var fixed := device is Optics.Telescope
		actor.rowing_boat = ship if aboard else null
		actor._boat_standing = aboard
		if fixed:
			kind = "telescope"
			at = device.to_global(Vector3(0,-device.position.y,2.38))
		elif aboard:
			var bridge: bool = device.slot == 0
			kind = "bridge" if bridge else "cabin"
			var feet := Vector3(1.8,9.1,3.45) if bridge else Vector3(-2.32,5.6,4.63)
			check(ship.deck.supported(feet),"Aisle aboard "+kind)
			at = ship.to_global(feet)
			ship.occupant = 1
			ship.occupant_standing = true
			ship.passenger = actor
			ship._stand_offset = feet
			actor._boat_local_offset = Vector2(feet.x,feet.z)
			actor._boat_local_height = feet.y
		else:
			var key: String = device.action_id.trim_prefix(Optics.PICKUP_PREFIX)
			if key=="observatory":
				kind = key
				at = point+Vector3(0,-1.12,-1.45)
			elif key=="litoral_07":
				kind = "station"
				at = point+Vector3.BACK*1.45
				at.y = EastCoast.STATION_GROUND+EastCoast.FLOOR_HEIGHT
			else:
				var tent: Node3D = world.get_node(key)
				at = tent.to_global(Vector3(-2.78,0,-3.95))
			var model: Node3D = world.get_node("Pickup_"+device.action_id)
			var bounds := NodeUtils.compute_node_world_aabb(model)
			check(model.scene_file_path==Optics.MODEL and bounds.get_center().distance_to(point)<.13,
				"Pickup and model coincide: "+key)
			point = bounds.get_center()
		var label := kind+" "+str(at)
		actor.global_position = at
		actor.look_at(Vector3(point.x,at.y,point.z))
		actor.camera.global_position = at+Vector3.UP*1.65-actor.global_basis.z*.48
		if aboard:
			ship.hull_swell = Transform3D(Basis(Vector3.BACK,.05),Vector3.DOWN*.32)
			ship.visual.transform = ship.hull_swell
			point = ship.visual.to_global(device.position)
			actor.camera.global_position = ship.visual.to_global(ship.to_local(actor.camera.global_position))
		actor.camera.look_at(point)
		var target = actor._get_aimed_interaction_target()
		check(target==device,"Reticle "+label+" hit "+str(target))
		if target!=device:
			continue
		actor.camera.look_at(actor.camera.global_position+actor.global_basis.z)
		check(actor._get_interaction_target()!=device,"No proximity-only view "+label)
		actor.camera.look_at(point)
		actor.global_position += Vector3.UP*7
		check(not InteractionRaycast.within_reach(actor,device,GameConst.INTERACTION_DISTANCE),"Distance measured from player "+label)
		actor.global_position = at
		var fov := actor.camera.fov
		var before: int = actor.inventory.get_item_count(Optics.ITEM)
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		actor._update_interaction_prompt()
		if not seen.has(kind) and not out.is_empty():
			if aboard:
				actor._hide_for_deck_camera(true)
			await _shot(out,kind+"-mesa")
			if aboard:
				actor._hide_for_deck_camera(false)
		check(actor._get_aimed_interaction_target()==device and not actor.is_performing_interruptible_action(),
			"Ready to pick up "+label+" target=%s clip=%s time=%.4f" % [
				actor._get_aimed_interaction_target(),actor.third_person_action_animation,actor.third_person_action_timer])
		if device is WorldAction:
			check(world._can_reach_supply(actor,device),"Clear line to the item "+label)
		if kind=="station":
			_key(actor,KEY_C)
			await _finish_pickup(actor)
			check(actor.get_held_item()==null and actor._optics==null,"C stores without looking")
			var index: int = actor.inventory.items.find_custom(func(i): return i.item_type==Optics.TYPE)
			if index >= 0:
				world.hud.toggle_inventory()
				var screen = world.hud.survival_inventory
				screen.open_actions({"item":actor.inventory.items[index]},Vector2.ZERO)
				for i in screen.menu.item_count:
					if screen.menu.get_item_text(i)==Optics.Lang.t("Usar prismáticos","Use binoculars"):
						screen.menu.id_pressed.emit(screen.menu.get_item_id(i))
						break
				screen.menu.hide()
			check(not world.hud.inventory_visible,"Using the inventory pair closes inventory")
		elif kind=="cabin" or kind=="tent" and seen.has(kind):
			_key(actor,KEY_C,true)
			await _finish_pickup(actor)
			check(actor.can_raise_glasses() and actor._optics==null,"Shift+C holds without looking "+label)
			_click(actor,MOUSE_BUTTON_RIGHT)
		else:
			_key(actor,KEY_F)
			await _finish_pickup(actor,kind=="observatory")
		check(actor.inventory.get_item_count(Optics.ITEM)==before+int(not fixed),"One physical pair per table "+label)
		if aboard:
			check(not ship.glasses_available(device.slot) and not device.visible and device.collision_layer==0,
				"Moving table and trigger are empty "+label)
		elif not fixed:
			check(world.is_action_depleted(device.action_id) and device.depleted,"Loot is depleted "+label)
		var view := actor._optics
		check(view!=null and view.fixed==fixed and view.lens.current and view.lens.fov<30 and not world.hud.visible,
			"Use optics "+label)
		if view==null:
			continue
		if not seen.has(kind) and not out.is_empty():
			await _shot(out,kind)
		else:
			await process_frame
			await process_frame
		check(actor._optics==view and not world.hud.visible,"HUD stays hidden while looking "+label)
		seen[kind] = true
		var initial := view.lens.fov
		var direction := view.lens.global_basis.z
		_click(actor,MOUSE_BUTTON_WHEEL_UP)
		var motion := InputEventMouseMotion.new()
		motion.relative = Vector2(200,80)
		actor._input(motion)
		check(view.lens.fov < initial and not direction.is_equal_approx(view.lens.global_basis.z),
			"Pan and zoom "+label)
		_key(actor,[KEY_F,KEY_ESCAPE,KEY_T][count%3])
		check(actor._optics==null and world.hud.visible and actor.camera.current and is_equal_approx(fov,actor.camera.fov)
			and actor.position.is_equal_approx(at) and (actor.rowing_boat==ship)==aboard,"Return to player "+label)
		if fixed:
			actor.use_optics(device)
			check(actor._optics != null, "Return to the eyepiece")
			actor.global_position += device.global_basis.z * 1.6
			await process_frame
			await process_frame
			check(actor._optics == null and actor.camera.current and world.hud.visible, "Leave the telescope when out of reach")
		else:
			var held := actor.third_person_hand_item_root.find_child("HeldBinoculars",true,false) as Node3D
			check(actor.can_raise_glasses() and held!=null and held.is_visible_in_tree(),"Pair stays visible in hand "+label)
			if kind == "observatory":
				_click(actor,MOUSE_BUTTON_RIGHT)
				Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
				await process_frame
				await process_frame
				check(actor._optics == null and actor.camera.current and world.hud.visible and actor.can_raise_glasses(),
					"Releasing the mouse lowers the binoculars without storing them")
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
			if kind == "station" or kind == "bridge":
				_click(actor,MOUSE_BUTTON_RIGHT)
				check(actor._optics != null, "Look again while holding "+label)
			_key(actor,KEY_H)
			check(actor.get_held_item()==null and actor.inventory.get_item_count(Optics.ITEM)==before+1
				and actor._optics==null and world.hud.visible and actor.camera.current
				and Input.mouse_mode==Input.MOUSE_MODE_CAPTURED,"Stow the same pair "+label)
		count += 1
	check(seen.size()==6 and count==world._camp_tents.size()+5,"All observation posts: "+str(seen))
	actor.rowing_boat = null
	ship.passenger = null
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	world._scene_quitting = true
	world._quit_final_sent = true
	world.queue_free()
	await process_frame
	print("FIELD_OPTICS devices=",count," failures=",failures)
	quit(int(failures>0))

func _finish_pickup(actor: Hiker, lagging_pose := false) -> void:
	var deadline := Time.get_ticks_msec()+4000
	while actor._interact_busy and Time.get_ticks_msec()<deadline:
		await physics_frame
		var step := 1.0/Engine.physics_ticks_per_second
		# A render timer can finish just before the last physics tick of the clip.
		if not lagging_pose or actor.third_person_action_timer>2*step:
			actor._update_third_person_animation(false,step)

func _shot(out: String, label: String) -> void:
	for i in 5:
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(out.path_join(label+".png"))

func _click(actor: Hiker, button: MouseButton) -> void:
	var click := InputEventMouseButton.new()
	click.button_index = button
	click.pressed = true
	actor._input(click)

func _key(actor: Hiker, code: Key, shift := false) -> void:
	var event := InputEventKey.new()
	event.keycode = code
	event.physical_keycode = code
	event.shift_pressed = shift
	event.pressed = true
	actor._input(event)
