extends SceneTree
const Fixture = preload("res://tools/debug/EastCoastRegression.gd")
const Coast = preload("res://scripts/EastCoast.gd")
var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	errors += int(not ok)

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
	for zi in range(-27, 35):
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
	check(not ship.boat_local_path_clear(Vector2(.55,2.2), Vector2(1.8,2.2)),
		"Cabin wall cannot be crossed to reach the side deck")
	check(not ship.boat_local_walkable(Vector2(1.8,5.0)) and not ship.boat_local_walkable(Vector2(0,-6.2)),
		"Bow taper and aft coaming prevent walking beyond the real well")
	fittings.queue_free()

func occupied_helm() -> void:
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
	var actor = sailing.VisualPlayer.new()
	world.add_child(actor)
	world.player = actor
	ship.occupant = 1
	ship.passenger = actor
	actor.begin_rowing(ship)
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
	skeleton.skeleton_updated.connect(func():
		for side in ["Left","Right"]:
			var bone := skeleton.find_bone(actor._resolve_mixamo_bone_name(skeleton,"mixamorig_"+side+"Hand"))
			var rig: Dictionary = actor._grip_rig_for(skeleton,bone,side == "Left")
			var grip := skeleton.global_transform * (skeleton.get_bone_global_pose(bone) * (rig.knuckle as Vector3))
			var offset := ship._wheel.to_local(grip)
			errors_by_hand[side] = Vector2(Vector2(offset.x,offset.y).length()-ship.WHEEL_RADIUS,offset.z).length()
	)
	for angle: float in [-ship.MAX_RUDDER,ship.MAX_RUDDER,0.0]:
		ship.rudder = angle
		for frame in 20:
			ship._process(1.0/60)
			await process_frame
		check(errors_by_hand.size()==2 and errors_by_hand.values().max()<.10,
				"Both hands touch the wheel at rudder %.2f: %s" % [angle,errors_by_hand])
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://outputs/coast/timon-con-personaje.png")
	ship.occupant_standing = true
	ship._stand_offset = ship._seat_origin(-1)
	actor.update_rowing_pose(0.0)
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
	stair_actor.is_crouching = true
	stair_actor._update_crouch_collision()
	if not stair_actor.third_person_sneak_animation.is_empty():
		stair_actor.third_person_animation_player.play(stair_actor.third_person_sneak_animation)
	var cabin_actor = sailing.VisualPlayer.new()
	world.add_child(cabin_actor)
	cabin_actor.global_position = ship.to_global(Vector3(.38,.60,2.10))
	cabin_actor.rotation.y = PI * .82
	if not cabin_actor.third_person_idle_animation.is_empty():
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
	camera.position = Vector3(.55,1.55,-.35)
	camera.look_at(Vector3(.35,.65,2.15))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://outputs/coast/crucero-personas-compania.png")
	camera.position = Vector3(.72,1.95,1.45)
	camera.look_at(Vector3(-.10,1.2,4.20))
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://outputs/coast/crucero-persona-camarote.png")
	stair_actor.hide()
	cabin_actor.hide()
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
		root.get_texture().get_image().save_png("res://outputs/coast/%s.png" % filename)
		camera.position = Vector3(-center.x * .10, 1.64, 5.05)
		camera.look_at(Vector3(center.x, 1.44, 4.72))
		await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://outputs/coast/%s-cabeza.png" % filename)
	world._scene_quitting = true
	world._quit_final_sent = true
	world.net.is_connected = false
	quit(int(errors > 0))

func run() -> void:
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
		Vector2(.42,2.85), Vector2(.15,3.20), Vector2(0,3.55)]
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
	check(ship.boat_local_requires_crouch(Vector2(.55, .95))
		and not ship.boat_local_requires_crouch(Vector2(.55, 1.65)),
		"Low companionway forces crouching only at the door")
	ship._request_times.clear()
	ship.request_action(1, "stand")
	check(ship.occupant_standing and ship._stand_offset.z < -4.5, "Helmsman stands up at wheel")
	# Moverse hasta la compañía no debe permitir teletransporte de vuelta
	# al timón al pulsar E: el servidor verifica la posición ACTUAL.
	var cabin_local := Vector3(0, ship.boat_deck_height(Vector2(0, 3.30)), 3.30)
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
