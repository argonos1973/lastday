extends "res://tools/debug/EastCoastRegression.gd"
## Salinas: physical shoreline and real player. No user save or public listener.
const SOUTH = preload("res://scripts/SouthTerrain.gd")
const Vessel = preload("res://scripts/Gelliswick.gd")
const Deck = Vessel.Deck
const Sailing = preload("res://tools/debug/SailboatRegression.gd")
const BOARD := Vector3(532,1.38,4710)
var output := "res://build/tmp/gelliswick/"
var preview := false
var ship: Vessel
var sailor: PlayerController
var panel: Control
var stairs := {}
var outside_steps := {}
var walked := 0
var unsupported := []
var one_rod_save := {}

func run() -> void:
	preview = "--preview" in OS.get_cmdline_user_args()
	var world := CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.add_child(world.net)
	world.net.is_connected = false
	world.net.is_dedicated_server = not preview
	world.south_terrain = load(SOUTH.FILE)
	world.south_terrain.install_floor(world)
	if preview:
		for arg in OS.get_cmdline_user_args():
			if arg.begins_with("--preview-output="):
				output = arg.trim_prefix("--preview-output=")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output))
		root.size = Vector2i(1440,810)
		world._create_environment()
		world._create_day_night()
		world.day_cycle.set_process(false)
		world.day_cycle.time_of_day = 10.25
		world.day_cycle._update_lighting()
		var plains = preload("res://scripts/SouthLandscape.gd").new()
		world.add_child(plains)
		plains._relief(load(SOUTH.SURFACE).get_meta("survey"))
		plains._highways(world)
	C.create(world,not preview)
	ship = world.east_boats.eastfish
	ship.set_process(false)
	ship.set_physics_process(false)
	await physics_frame
	await physics_frame
	var tender = world.east_boats[Vessel.TENDER_ID]
	check(ship.towed_boat == tender and tender.get_meta("towed_by_large","") == ship.boat_id
		and world.east_boats.eastlarge.towed_boat == world.east_boats.easttender
		and tender.contains_hull(tender.position) and not tender.find_exit_position().is_empty(),
		"Independent Gelliswick and Aurora tenders, both afloat with quay access")
	if not preview:
		tow_reload(world,tender)
		if "--deck-only" not in OS.get_cmdline_user_args():
			await salinas_access(world)
	await vessel_trial(world)
	world._scene_quitting = true
	world._quit_final_sent = true
	print("GELLISWICK_ERRORS=",errors)
	world.queue_free()
	await process_frame
	quit(int(errors>0))

func tow_reload(world, tender) -> void:
	var saved := {"east_boats": {}}
	for boat in [ship,tender]:
		saved.east_boats[boat.boat_id] = boat.save_state()
	check(saved.east_boats[ship.boat_id].get("tow") == tender.boat_id, "Save records this particular tender")
	ship.release_tow()
	tender.position = Vector3(710,.065,4400)
	SaveGameHooks.restore_boats(world, JSON.parse_string(JSON.stringify(saved)))
	check(ship.towed_boat == tender and tender.position.distance_to(tender.mooring)<.05,
		"JSON reload resolves the tow only after restoring the tender hull")
	ship.release_tow()
	saved.east_boats[ship.boat_id] = ship.save_state()
	SaveGameHooks.restore_boats(world, JSON.parse_string(JSON.stringify(saved)))
	check(not ship.is_towing() and not tender.has_meta("towed_by_large"), "A released line stays released on reload")
	check(ship.tow_boat(tender), "Reattach after reload")

func salinas_access(world: CoastWorld) -> void:
	var landing := world.east_ground_hit(BOARD)
	check(not landing.is_empty() and landing.collider.is_in_group("pier_walkway")
		and absf(landing.position.y-BOARD.y)<.01 and world.get_sea_depth_at(BOARD)>5.5
		and world.get_sea_walk_depth_at(BOARD)==0, "Salinas: dry landing over deep, fishable water")
	check(world.get_sea_walk_depth_at(BOARD+Vector3.BACK*2) > 5.5
		and not world.east_boats.east6.contains_hull(BOARD)
		and world.east_boats.east6.contains_hull(world.east_boats.east6.position),
		"The quay blocks hulls, not open water or the original beach rowboat")
	var actor := Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	actor._create_body()
	actor.stats.set_process(false)
	for id in ["east6", "eastsail", "eastlarge"]:
		var boat = world.east_boats[id]
		var saved: Transform3D = boat.transform
		# Come alongside the free north face, opposite the Gelliswick.
		boat.position = Vector3(535, C.MOORING.y, C.SALINAS_HEAD.position.y-boat.hull_contact_radius()-1.15)
		boat.rotation.y = PI/2
		var shore: Dictionary = boat.find_exit_position()
		if not shore.is_empty():
			actor.position = shore.position
		check(boat.contains_hull(boat.position) and not shore.is_empty()
			and world.get_sea_walk_depth_at(actor.position) == 0 and actor._nearby_rowboat() == boat,
			"Dry landing and reboarding on Salinas' north side: "+id)
		if id == "eastlarge":
			var berth := ship.position
			boat.position = berth-ship.basis.x*(ship.hull_contact_radius()+boat.hull_contact_radius()-.28)
			boat.velocity = ship.basis.x*2.0
			boat._resolve_hull_contacts(.05)
			check(boat.bumps > 0 and ship._contacts_clear(berth,ship.rotation.y)
				and ship.position.distance_to(berth) < .0001 and ship.velocity.is_zero_approx(),
				"Side impact separates the cruiser without moving the anchored trawler")
			boat.velocity = Vector3.ZERO
		boat.transform = saved
	# At East Pier the tender is also in range of the last dry planks.
	var home := ship.transform
	ship.position = Vector3(524.0851,C.MOORING.y,673.4901)
	ship.rotation.y = deg_to_rad(194)
	var east := ship.find_exit_position()
	if not east.is_empty():
		actor.position = east.position
	check(ship.contains_hull(ship.position) and not east.is_empty() and ship._boarding_clear(1)
		and world.east_boats.easttender.can_board_from(actor.position) and actor._nearby_rowboat() == ship,
		"F at the East Pier landing selects the ladder, not the nearby tender")
	var skiff = world.east_boats.east6
	var beach: Transform3D = skiff.transform
	skiff.position = Vector3(532,C.MOORING.y,4713)
	skiff.rotation.y = PI/2
	check(skiff.contains_hull(skiff.position) and not skiff.find_exit_position().is_empty(),
		"The beach rowboat can use the vacated Salinas berth")
	check_fleet_reload(world,skiff,beach,home)
	var tender = world.east_boats[Vessel.TENDER_ID]
	check(not ship.is_towing() and not tender.has_meta("towed_by_large") and tender.position.distance_to(tender.mooring)<.05,
		"Reloading at East Pier cannot pull a tender left four kilometres away at Salinas")
	ship.transform = home
	skiff.position = home.origin - ship.global_basis.x*(ship.hull_contact_radius()+skiff.hull_contact_radius()-.1)
	skiff._resolve_hull_contacts(.05)
	check(skiff._contacts_clear(skiff.position,skiff.rotation.y), "The fenders separate the two hulls")
	check_fleet_reload(world,skiff,beach,home)
	skiff.transform = beach
	check(not ship.is_towing() and ship.tow_boat(tender), "Returning to Salinas requires an explicit new line")
	var road: Vector3 = SOUTH.Roads.BEACH[-1]
	actor.position = road+Vector3.UP*.2
	var path := [Vector3(493,0,4708),Vector3(503,0,4708),Vector3(522,0,4708),BOARD,
		Vector3(558,0,4708),BOARD,Vector3(522,0,4708),Vector3(503,0,4708),Vector3(493,0,4708),road]
	var dry := true
	for target: Vector3 in path:
		var arrived := false
		for frame in 1000:
			var flat := Vector2(target.x-actor.position.x,target.z-actor.position.z)
			if flat.length()<.20:
				arrived = true
				break
			actor.rotation.y = atan2(-flat.x,-flat.y)
			Input.action_press("move_forward")
			await physics_frame
			actor._physics_process_impl(1.0/60.0)
			dry = dry and not actor._is_swimming and not actor.is_in_water
		Input.action_release("move_forward")
		if not arrived:
			check(false, "Blocked at %s walking to %s" % [actor.position,target])
			break
	check(dry and actor.position.distance_to(road)<.6,"Real player walks road - quay - road without swimming")
	world.player = null
	actor.free()

func check_fleet_reload(world: CoastWorld, skiff, beach: Transform3D, home: Transform3D) -> void:
	var saved: Dictionary = JSON.parse_string(JSON.stringify({"east_boats":{
		"east6":skiff.save_state(), "eastfish":ship.save_state()}}))
	var boat_at: Transform3D = skiff.transform
	var ship_at := ship.transform
	skiff.transform = beach
	ship.transform = home
	SaveGameHooks.restore_boats(world,saved)
	check(skiff.transform.is_equal_approx(boat_at) and ship.transform.is_equal_approx(ship_at),
		"Reload moored hulls at %s and %s, got %s and %s" % [boat_at.origin,ship_at.origin,skiff.position,ship.position])

func vessel_trial(world: CoastWorld) -> void:
	var landing := ship.find_exit_position()
	var berth := ship.global_position
	check(berth.distance_to(ship.mooring) < .01 and ship.contains_hull(berth) \
		and not landing.is_empty() and ship.can_board_from(landing.position), "Gelliswick afloat, ladder alongside Salinas: "+str(landing))
	check(not ship.contains_hull_at(berth,ship.rotation.y+.32)
		and not ship.contains_hull_at(berth+Vector3.FORWARD*4,ship.rotation.y)
		and not ship.contains_hull_at(Vector3(505,0,4738),0)
		and not ship.can_board_from(berth) and not ship.can_board_from(BOARD+Vector3.RIGHT*10),
		"Bow swing, broadside, shallow water and boarding from inside keel or across deck rejected")
	if preview:
		await art_trial(world)
	else:
		var shapes := ship.get_children().filter(func(n): return n is CollisionShape3D)
		check(ship.visual == null and ship._audio.is_empty() and ship._wheel == null
			and ship._fish_prop == null and ship._galley_heat == null
			and shapes.size() == ship.deck.floors.size()+ship.deck.solids.size()
			and ship.get_children().all(func(n): return n is CollisionShape3D or n == ship._station_timer),
			"Dedicated ship contains only physical deck shapes and the cooking timer")
	if landing.is_empty():
		return
	sailor = Sailing.VisualPlayer.new() if preview else Fixtures.TestPlayer.new()
	world.player = sailor
	world.add_child(sailor)
	if not preview:
		sailor._create_body()
	sailor.stats.set_process(false)
	sailor.position = landing.position
	sailor.camera.make_current()
	if preview:
		panel = preload("res://scripts/SailingInstruments.gd").new()
		panel.player = sailor
		world.add_child(panel)
		sailor.camera.far = 2000
	check(sailor._nearby_rowboat() == ship, "Real F interaction selects the Gelliswick at the pier")
	sailor._interact()
	ship._process(.016)
	ship._physics_process(.016)
	var gate := ship.standing_offset(1)
	check(sailor.rowing_boat == ship and sailor._boat_standing and Deck.gate(gate)
		and not ship.is_sheltered(gate), "Board on foot at the port ladder instead of teleporting to the wheel")
	if not gate.is_finite():
		return
	await shot("03-embarque", PI, -12)
	check(not sailor._deck_first_person and sailor.third_person_model.visible and
		sailor.camera.global_position.distance_to(sailor.global_position) > 3.0,
		"F opens behind a visible sailor, not at eye height")
	await deck_rest("03-descanso")
	if not await tender_trial(world): return
	operate("stand")
	operate("anchor_up")
	check(not ship.is_at_helm(1) and ship.anchored and not ship.can_sleep(1), "No helm, anchor or bunk from the boarding ladder")
	ship.request_action(1,"bridge_on")
	check(not ship.bridge_lights and ship.cabin_lights,"Cannot switch the bridge on from the ladder")
	check(not ship.take_rod(1,0) and not ship.take_rod(1,1), "No taking rods from the ladder")
	check(not ship.take_glasses(1,0) and not ship.take_glasses(1,1) and not ship.use_galley(1),
		"No taking binoculars or cooking from the ladder")
	check(ship.fishing_water_point(ship.to_global(Vector3(-5.42,2.1,-10)), -ship.global_basis.x).is_finite()
		and not ship.fishing_water_point(ship.to_global(Vector3(0,2.1,0)), ship.global_basis.x).is_finite(),
		"Cast out from the working deck, not through a bulkhead")
	for side in [1.0,-1.0]:
		var aft := Vector3(side*5.36,Deck.DECK,Deck.GATE_Z)
		var path := [aft,Vector3(aft.x,2.1,9.70),Vector3(aft.x,4.1,12.88),
			Vector3(side*3.78,4.1,12.88),Vector3(side*3.78,4.1,14.51),
			Vector3(side*2.47,4.1,15.59),Vector3(side*1.54,4.1,16.47)]
		if not walk_aboard(path): return
		check(not ship.is_sheltered(feet()) and ship.deck_contains(feet()) and
			ship.step_on_deck(feet(), Vector2(0,13.1)).z > 14.85, "Forecastle stairs and solid windlass")
		if side > 0:
			await shot("03-proa", .34, -18)
			await deck_rest()
		path.reverse()
		if not walk_aboard(path): return
		check(not ship.is_sheltered(feet()) and Deck.gate(feet()), "Walk the side deck back to the ladder")
	var gallery := [Vector3(-2.18,2.1,-10.05),Vector3(-2.18,9.1,-3.48),Vector3(2.30,12.62,-3.48),
		Vector3(2.30,12.62,-.45),Vector3(-1.23,12.62,-.45),Vector3(-1.23,12.62,8.44)]
	if not walk_aboard(gallery): return
	check(ship.deck_contains(feet()) and not ship.is_sheltered(feet()),"Reach the compass deck beside the mast")
	await shot("03-observacion", PI-.43, -16)
	await deck_rest("03-descanso-alto")
	gallery.reverse()
	if not walk_aboard(gallery + [Vector3(-5.36,Deck.DECK,Deck.GATE_Z)]): return
	if not preview:
		await swim_back()
		if not ship.carries(1): return
	if not walk_aboard([Vector3(0,2.1,-10.05)]): return
	if not await fishing_trial(): return
	if not walk_aboard([Vector3(0,2.1,-16.2),Vector3(0,2.1,-10.05)]): return
	await shot("03-cubierta", PI, -4)
	if not walk_aboard([Vector3(0,2.1,-2.84)]): return
	await shot("04-maquinas", PI, -6)
	if preview:
		test_pace()
	if not walk_aboard([Vector3(0,2.1,7.2)]): return
	await deck_rest()
	check(ship.is_sheltered(feet()) and not ship.can_sleep(1)
		and ship.step_on_deck(Vector3(0,2.1,3),Vector2(5,3)).x < 1.01,
		"Walk the length of the engine room without crossing the diesels or accessing a bunk overhead")
	operate("exit")
	check(ship.carries(1), "F cannot disembark through the engine room walls")
	if not walk_aboard([Vector3(0,2.1,-10.05),Vector3(2.91,2.1,-10.05),Vector3(2.91,5.6,-3.15)]): return
	await shot("05-distribuidor", 2.32, -6)
	if not walk_aboard([Vector3(-2.51,5.6,-3.15), Vector3(-2.51,5.6,-1.5)]): return
	await cook()
	if not walk_aboard([Vector3(-2.51,5.6,-3.15)]): return
	for side in [1.0,-1.0]:
		if not walk_aboard([Vector3(side*2.51,5.6,-3.15),Vector3(side*2.51,5.6,3.92)]): return
		await shot("06-camarote" if side > 0 else "07-camarote", PI+side*.12, -14)
		if not walk_aboard([Vector3(side*2.12,5.6,3.92),Vector3(side*2.12,5.6,7.72)]): return
		if side > 0:
			if not walk_aboard([Vector3(2.12,5.6,5.91),Vector3(0,5.6,5.91)]): return
			await shot("06-pasillo", PI, -7)
			await deck_rest()
			if not walk_aboard([Vector3(-2.12,5.6,5.91), Vector3(2.12,5.6,5.91),Vector3(2.12,5.6,7.72)]): return
		check(ship.can_sleep(1) and absf(ship.step_on_deck(feet(), Vector2(-side*3,7.72)).x)>1.45
			and absf(ship.step_on_deck(feet(),Vector2(side*5,7.72)).x)<2.4, "Camarote: bed and partition are solid, aisle usable")
		operate("cabin")
		check(sailor.is_sleeping and ship.is_sleeping_aboard(1)
			and int(ship.sleepers[1].bunk)==(0 if side>0 else 1), "Sleep in the selected cabin")
		await shot("08-litera" if side>0 else "09-litera")
		if preview:
			var sk: Skeleton3D = sailor._find_skeleton(sailor.third_person_model)
			var bone := sk.find_bone(sailor._resolve_mixamo_bone_name(sk, "mixamorig_Head"))
			var head := ship.visual.to_local(sk.to_global(sk.get_bone_global_pose(bone).origin))
			check(head.distance_to(Vector3(side*3.44,6.79,8.84)) < .23, "Head rests on the pillow: "+str(head))
		operate("wake")
		check(sailor._boat_standing and not sailor.is_sleeping and ship.deck.supported(feet()),"Wake on the cabin floor")
		if not walk_aboard([Vector3(side*2.12,5.6,3.92),Vector3(side*2.51,5.6,3.92),Vector3(side*2.51,5.6,-3.15)]): return
	if not walk_aboard([Vector3(0,5.6,-3.15),Vector3(0,9.1,4.6)]): return
	await shot("10-puente", PI, -7)
	if not walk_aboard([Deck.HELM]): return
	check(ship.is_sheltered(feet()) and not ship.can_sleep(1)
		and ship.deck_camera_position(Vector3(1.8,7.2,7.72),Vector3(-2.4,7.2,7.72)).x > 1.17,
		"Bridge is sheltered, no sleeping through floor; camera cannot enter the other cabin")
	operate("bridge_on")
	operate("lights_off")
	check(ship.bridge_lights and not ship.cabin_lights,"Walking across the bridge: L and Shift+L are independent")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(ship.save_state()))
	check_local_reload(world,saved)
	operate("lights_on")
	operate("stand")
	check(ship.is_at_helm(1) and not sailor._boat_standing, "E at the wheel takes the helm")
	if not ship.is_at_helm(1): return
	operate("bridge_off")
	check(not ship.bridge_lights and ship.cabin_lights and ship.is_at_helm(1),"Switch off at the wheel without leaving it")
	await deck_rest()
	operate("stand")
	var port := ship.GameLang.t("babor", "port ladder")
	var starboard := ship.GameLang.t("estribor", "starboard ladder")
	check(port in ship.passenger_prompt(), "The helm identifies the port ladder at the home berth")
	if preview:
		switch_view()
	await shot("11-timon", PI, -10)
	if preview:
		check(ship._sounder.visible and ship._sounder._heading == ship.heading_degrees()
			and absf(ship._sounder._depths[0] - world.get_sea_depth_at(berth)) < .02,
			"Live helm depth and course agree with the boat")
		var language := ship.GameLang.lang()
		ship.GameLang._cached = "en"
		await shot("11-helm-en", PI, -10)
		check("port ladder" in panel.status.advice and "Ahead" in panel.status.deck_controls[0]
			and "Weigh anchor" in panel.status.deck_controls[1], "English landing, anchor and motor controls")
		ship.GameLang._cached = language
		switch_view()
	else:
		var tender = world.east_boats[Vessel.TENDER_ID]
		ship.position.z = 2*C.SALINAS_PIER.z-berth.z
		tender.position.z += ship.position.z-berth.z
		ship._physics_process(.31)
		check(ship.contains_hull(ship.position) and starboard in ship.passenger_prompt()
			and ship.to_local(ship.exit_position).x < 0, "The opposite face of Salinas uses the starboard ladder")
		ship.position = berth
		tender.position = tender.mooring
		ship._physics_process(.31)
	steer(Vector2.UP, 20)
	check(ship.global_position.is_equal_approx(berth), "Anchor holds against throttle")
	operate("anchor_up")
	steer(Vector2.UP, 380)
	var skiff = world.east_boats[Vessel.TENDER_ID]
	check(ship.towed_boat == skiff and ship.to_local(skiff.position).z < -27.0
		and skiff.contains_hull(skiff.position), "Tender follows the moving stern without penetrating the hull")
	check(not ship.anchored and ship.speed > 6 and ship.position.x > berth.x+80
		and ship.find_exit_position().is_empty() and port not in ship.passenger_prompt()
		and starboard not in ship.passenger_prompt(), "Powered departure, no stale landing or distant exit")
	operate("anchor_down")
	check(not ship.anchored,"Cannot drop anchor at cruising speed")
	check(not ship.transfer_tender(1) and ship.towed_boat == skiff,"No transfer at cruising speed")
	if preview:
		await shot("12-remolque", PI, -10)
		check(ship._tow_rope.is_visible_in_tree() and
			sailor.camera.is_position_in_frustum(skiff.to_global(Vector3(0,0,-2.5))),
			"The default helm view includes the stern of the moving tender")
		await shot("12-navegacion", 2.28, -10)
		check(ship._wake.emitting and ship._audio.has("diesel") and ship._audio.diesel.playing,
			"Powered run emits a stern wake and diesel audio")
	steer(Vector2.ZERO, 120)
	if preview:
		await night_watch(world)
	var course := ship.rotation.y
	steer(Vector2.RIGHT, 100)
	steer(Vector2.ZERO, 80)
	check(ship.heading_degrees() > 105 and ship.velocity.length() < .01,
		"Pivot to starboard in open water without forward thrust")
	steer(Vector2.LEFT, 100)
	steer(Vector2.ZERO, 80)
	check(absf(angle_difference(course,ship.rotation.y)) < .001, "Port rudder restores the course for docking")
	for i in 1400:
		if ship.position.x-berth.x <= 3.45: break
		steer(Vector2.DOWN, 1)
	steer(Vector2.ZERO, 100)
	operate("anchor_down")
	check(ship.position.distance_to(berth)<.65 and ship.anchored and not ship.find_exit_position().is_empty(),
		"Reverse under power, stop and tie up alongside the same pier: "+str(ship.position))
	check(ship.towed_boat == skiff and skiff.position.distance_to(ship.tender_abeam_position())<.15
		and skiff.contains_hull(skiff.position), "Auxiliary clears the turn and returns with the trawler")
	operate("stand")
	if not walk_aboard([Vector3(0,5.6,-3.15),Vector3(2.91,5.6,-3.15),Vector3(2.91,2.1,-10.05),gate]): return
	check(stairs.size()==28 and unsupported.is_empty(), "28 steps, %d supported walking samples; mismatches: %s" % [walked,unsupported.slice(0,4)])
	check(outside_steps.size() == 59, "All 59 additional treads on both sides, gallery and compass deck: %d" % outside_steps.size())
	operate("exit")
	check(not ship.carries(1) and sailor.rowing_boat==null and world.get_sea_walk_depth_at(sailor.position) == 0
		and ship.can_board_from(sailor.position), "Back on dry boards next to the ladder")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE

func switch_view() -> void:
	var click := InputEventMouseButton.new()
	click.button_index = MOUSE_BUTTON_MIDDLE
	click.pressed = true
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	sailor._input(click)

func night_watch(world: CoastWorld) -> void:
	var day: DayNightCycle = world.day_cycle
	var sky: ShaderMaterial = day.world_environment.environment.sky.sky_material
	var date := day._zero_utc+day.time_of_day*3600
	var pose := ship.transform
	var port: Node3D = world.find_child("PierBeacon2",true,false)
	var starboard: Node3D = world.find_child("PierBeacon3",true,false)
	# Look back at Salinas through the intact central pane from the real helm.
	ship.rotation.y = -PI*.5
	ship.position.z = C.SALINAS_PIER.z
	switch_view()
	day._sync_clock(Time.get_unix_time_from_datetime_string("2026-12-30T20:18:00"))
	for mode in ["lit","dark","overcast"]:
		var cloud := 1.0 if mode == "overcast" else 0.0
		day.weather_cloud_cover = cloud
		day._update_lighting()
		day.time_changed.emit()
		sky.set_shader_parameter("small_cloud_cover",cloud)
		sky.set_shader_parameter("large_cloud_cover",cloud)
		if mode != "overcast":
			operate("bridge_on" if mode == "lit" else "bridge_off")
		await shot("12-bridge-"+mode,PI,-10)
		var image := root.get_texture().get_image()
		var red := _brightest(image,sailor.camera,port.global_position)
		var green := _brightest(image,sailor.camera,starboard.global_position)
		check(red.r > .4 and red.r > 2*red.g and green.g > .4 and green.g > 2*green.r,
			"Salinas beacons through the windscreen (%s): %s %s" % [mode,red,green])
		check(ship._bridge.is_visible_in_tree() == (mode == "lit") and ship._panel_lights.visible == (mode == "lit")
			and ship._lamps.is_visible_in_tree() and ship._running.is_visible_in_tree() and ship._sounder.visible,
			"Independent bridge, navigation, cabins and sounder: "+mode)
	ship.transform = pose
	switch_view()
	day._sync_clock(date)
	day.weather_cloud_cover = 0
	sky.set_shader_parameter("small_cloud_cover",.1)
	sky.set_shader_parameter("large_cloud_cover",.05)
	day._update_lighting()
	day.time_changed.emit()
	ship._process(.016)

func tender_trial(world) -> bool:
	var boat = world.east_boats[Vessel.TENDER_ID]
	var other = world.east_boats.east6
	var shore := ship.return_position
	operate("tow_release")
	check(not ship.is_towing() and not boat.has_meta("towed_by_large") and
		(not preview or not ship._tow_rope.visible), "Y releases the boat and its line")
	var home: Transform3D = other.transform
	other.position = ship.to_global(Vector3(-9.6,0,-12))
	var moored: Vector3 = boat.position
	boat.position = Vector3(702,.065,4400)
	other.reserved_by = 901
	check(not ship.can_tow(other) and not ship.can_tow(boat), "Reject bot reservations and distant rowboats")
	other.reserved_by = 0
	other.occupant = 2
	check(not ship.can_tow(other), "No line to an occupied rowboat")
	other.occupant = 0
	other.drift_velocity = Vector3.RIGHT
	check(not ship.can_tow(other), "No line while the rowboat slides sideways after a hit")
	other.drift_velocity = Vector3.ZERO
	ship.yaw_rate = .22
	check(not ship.can_tow(other), "No line while the stern swings across the berth")
	ship.yaw_rate = 0
	operate("tow_attach")
	check(ship.towed_boat == other, "Y can moor a different nearby empty rowboat")
	operate("tow_release")
	other.transform = home
	boat.position = moored
	operate("tow_attach")
	check(ship.towed_boat == boat and (not preview or ship._tow_rope.visible), "Y reattaches the auxiliary")
	if not ship.is_towing(): return false
	operate("tender")
	boat._process(.016)
	check(boat.occupant == 1 and sailor.rowing_boat == boat and not ship.carries(1) and not ship.is_towing()
		and boat.return_position == shore, "Shift+J hands control to the rowing boat and casts off")
	if boat.occupant != 1: return false
	if preview:
		for frame in 6:
			boat._process(.016)
			await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(output.path_join("03-auxiliar.png")) == OK, "Capture auxiliary")
	operate("tender")
	check(ship.carries(1) and sailor.rowing_boat == ship and sailor._boat_standing and not sailor._deck_first_person
		and Deck.gate(feet()) and not boat.occupant and ship.return_position == shore,
		"Shift+J returns on foot to the nearest ladder, retaining the original dry return")
	operate("tow_attach")
	return ship.carries(1) and ship.is_towing()

func deck_rest(label := "") -> void:
	var at := feet()
	sailor.stats.sleep = 60
	operate("deck_sleep")
	check(ship.is_sleeping_aboard(1) and sailor.is_sleeping and not sailor.is_sleeping_on_bed
		and ship.free_bunk() == 0 and not ship.is_at_helm(1), "D rests on this deck, not in a berth: " + str(at))
	if not ship.is_sleeping_aboard(1): return
	var saved: Dictionary = JSON.parse_string(JSON.stringify(ship.rider_save_state(1)))
	check(Vessel._saved_vector(saved.get("deck_rest")).distance_to(at) < .02,
		"Saved deck rest includes exact level and footprint")
	if preview:
		sailor._physics_process_impl(.2)
		check(is_equal_approx(sailor.stats.sleep,61.0), "Deck rest recovers at the ground rate")
	if not label.is_empty():
		await shot(label)
	operate("wake")
	check(sailor._boat_standing and not sailor.is_sleeping and at.distance_to(feet()) < .02
		and ship.deck.supported(feet()), "D gets up at the same spot: " + str(feet()))
	sailor.stats.sleep = 100

func test_pace() -> void:
	var audio := AudioSystem.new()
	ship.world.add_child(audio)
	audio.set_process(false)
	audio.player = sailor
	audio._create_players()
	audio._load_footstep_audio()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	sailor._rowing_view_yaw = PI
	sailor._last_forward_press_time = -1
	sailor._sprint_double_tap = false
	Input.action_press("move_forward")
	var before := feet()
	sailor._physics_process_impl(.1)
	var walk := feet().distance_to(before)*10
	audio._update_footsteps(.1)
	check(audio.footstep_player.playing and audio.footstep_player.stream == audio.walk_stream,
		"Real deck displacement starts the walk recording despite zero world velocity")
	var energy: float = sailor.stats.energy
	Input.action_press("sprint")
	before = feet()
	sailor._last_forward_press_time = -1
	sailor._physics_process_impl(.1)
	var run_speed := feet().distance_to(before)*10
	audio._update_footsteps(.1)
	check(audio.footstep_player.playing and audio.footstep_player.stream == audio.run_stream
		and not audio.water_footstep_player.playing, "Sprinting aboard switches to running, not water")
	check(walk > 3.5 and run_speed > walk*1.5 and sailor.is_sprinting and sailor.stats.energy < energy,
		"Walking and sprinting through the engine room at %.2f / %.2f m/s" % [walk,run_speed])
	Input.action_release("sprint")
	Input.action_release("move_forward")
	ship.accept_input(1,sailor._boat_local_offset)
	sailor._physics_process_impl(.1)
	audio._update_footsteps(.1)
	check(not audio.footstep_player.playing, "No footsteps while stopped aboard")
	audio.free()

func cook() -> void:
	var fish := "Pez crudo"
	var meal: String = GameConst.COOKED_FISH[0]
	var bag: Inventory = sailor.inventory
	bag.add_item(Item.create(fish,"food",.55,2,24))
	var raw: int = bag.get_item_count(fish)
	var cooked: int = bag.get_item_count(meal)
	operate("galley")
	check(ship._station_peer==1 and ship._pan_fish and ship._station_timer.time_left>9.8
		and ship.galley_heat_at(sailor.position)>0 and ship.galley_heat_at(sailor.position+Vector3.UP*3.5)==0
		and not ship.use_galley(1),"One ten-second pan, heat confined to the cabin deck")
	if preview:
		check(ship._galley_heat.visible and ship._fish_prop.visible and ship.frame_station(sailor.camera),
			"Lit stove with fish on the Gelliswick's own pan")
		await shot("05-cocina")
	ship._finish_station()
	ship._finish_station()
	check(bag.get_item_count(fish)==raw-1 and bag.get_item_count(meal)==cooked+1
		and ship.galley_heat_at(sailor.position)==0,"Cook one fish exactly once")
	operate("galley")
	if not walk_aboard([Vector3(-2.51,5.6,-3.15)]): return
	ship._check_station()
	check(ship._station_peer==0 and bag.get_item_count(fish)==raw-1 and bag.get_item_count(meal)==cooked+1,
		"Leaving the stove cancels without spending the next fish")

func fishing_trial() -> bool:
	if not walk_aboard([Vector3(0,2.1,-12.25)]): return false
	await shot("03-popa", 0, -7)
	for slot in 2:
		var rack := ship.deck.rod_racks[slot]
		var mark := rack + Vector3.BACK*1.04
		if not walk_aboard([Vector3(mark.x,2.1,-12.25), mark]): return false
		sailor.rotation.y = ship.rotation.y
		sailor._rowing_view_yaw = 0
		check(ship.rod_in_reach(feet()) == slot and not ship.take_rod(1,1-slot)
			and sailor._get_fishing_water_state().facing, "Reach the right rack and cast over the stern: "+str(slot))
		if preview:
			var part: MeshInstance3D = ship.visual.get_node(Vessel.RODS[slot])
			check(part.visible and part.get_aabb().size.y > 2 and ship.visual.get_node("RodRack"+Vessel.RODS[slot].trim_prefix("Rod")).position.distance_to(rack)<.01,
				"Authored rod and exported grip location agree")
			await shot("03-soporte-%d"%slot, 0, -23)
		var limit: float = sailor.inventory.max_weight
		sailor.inventory.max_weight = .1
		check(not ship.take_rod(1,slot) and ship.rod_available(slot), "Too heavy: rod stays in its rack")
		sailor.inventory.max_weight = limit
		if preview:
			operate("interact")
		else:
			ship.use_rod_rack()
		var rod: Item = sailor.get_held_item()
		check(rod != null and rod.item_type == "tool_fishing" and not ship.rod_available(slot)
			and not ship.take_rod(1,slot) and (not preview or not ship.visual.get_node(Vessel.RODS[slot]).visible),
			"Exactly one held rod, matching mesh removed: "+str(slot))
		if rod == null: return false
		if slot == 0:
			one_rod_save = JSON.parse_string(JSON.stringify(ship.save_state()))
		if preview:
			await cast_aboard(slot)
		else:
			sailor._store_held_item()
		if not walk_aboard([Vector3(mark.x,2.1,-12.25)]): return false
	check(ship.rods_taken == 3 and sailor._back_slot_count() == 2 and sailor.get_held_item() == null,
		"Two physical rods on shoulders, none left in the racks")
	return walk_aboard([Vector3(0,2.1,-12.25)])

func cast_aboard(slot: int) -> void:
	var speed := Engine.time_scale
	Engine.time_scale = 4
	sailor._deck_first_person = false
	sailor._pitch = deg_to_rad(-10)
	operate("interact")
	var seen := false
	for i in 1600:
		if not sailor._is_fishing: break
		await physics_frame
		sailor._physics_process_impl(1.0/60.0)
		ship._process(1.0/60.0)
		if not seen and sailor._active_rod_visual_key == sailor.THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION \
				and sailor._active_rod_visual_player.current_animation_position > .16:
			seen = true
			await shot("03-lance-%d"%slot, 0, -10)
	Engine.time_scale = speed
	sailor._deck_first_person = false
	var worn := 0
	for entry in sailor._stored_back_items:
		if entry is Dictionary and entry.get("type") == "tool_fishing" and entry.durability < entry.max_durability:
			worn += 1
	check(seen and worn == slot+1 and not sailor._is_fishing, "F casts, animates the line, wears and stows rod "+str(slot))

func swim_back() -> void:
	operate("overboard")
	check(not ship.carries(1) and sailor._overboard_velocity.is_finite(), "Jump from the seaward gate")
	if ship.carries(1): return
	for frame in 130:
		await physics_frame
		sailor._physics_process_impl(1.0/60.0)
		if sailor._is_swimming and not sailor._overboard_velocity.is_finite(): break
	check(sailor._is_swimming and ship.can_board_from(sailor.position),
		"Clear the fenders and swim beside the ladder: "+str(feet()))
	operate("enter")
	check(ship.carries(1) and Deck.gate(feet()) and feet().x < 0, "Climb back onto the same side from the water")
	check(not ship._can_exit, "The water landing is never offered as a pier exit")
	ship._physics_process(.016)

func feet() -> Vector3:
	return ship.to_local(sailor.global_position)

func steer(axis: Vector2, frames: int) -> void:
	for i in frames:
		ship.accept_input(1,axis)
		ship.simulate(.05)
		ship._update_tow(.05)
		if preview: ship._process(.05)
	ship._process(.016)

func walk_aboard(points: Array) -> bool:
	for target: Vector3 in points:
		var before := feet()
		var arrived := false
		for i in 520:
			var p := feet()
			var motion := Vector2(target.x-p.x, target.z-p.z)
			if motion.length() < .036:
				arrived = absf(p.y-target.y)<.045
				break
			if preview:
				Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
				sailor._rowing_view_yaw = atan2(-motion.x,-motion.y)
				Input.action_press("move_forward")
				sailor._physics_process_impl(minf(1.0/60.0,motion.length()/sailor.sprint_speed))
				Input.action_release("move_forward")
				ship.accept_input(1,sailor._boat_local_offset)
			else:
				ship.accept_input(1, Vector2(p.x,p.z)+motion.limit_length(.08))
				var accepted := ship.standing_offset(1)
				sailor._boat_local_offset = Vector2(accepted.x,accepted.z)
				sailor._boat_local_height = accepted.y
			ship._sync_passenger()
			var next := feet()
			if absf(next.y-p.y) > .15:
				var top := next if next.y > p.y else p
				if top.z > 9.7:
					outside_steps[Vector2i(signi(roundi(top.x)),roundi(top.y*100))] = true
				elif top.y > Deck.BRIDGE+.05 or (top.z < -4.2 and top.x < -1.0):
					outside_steps[Vector2i(0,roundi(top.y*100))] = true
				else:
					stairs[roundi((top.y-Deck.DECK)*4)] = true
			walked += 1
			if not ship.deck.supported(next) or next.distance_to(ship.standing_offset(1))>.025 or absf(p.y-next.y)>.26:
				unsupported.append(next)
			if next.distance_to(p)<.001: break
		if not arrived:
			check(false, "Blocked going from %s to %s at %s; server %s" % [before,target,feet(),ship.standing_offset(1)])
			return false
	ship._process(.016)
	return true

func operate(action: String) -> void:
	ship._request_times.clear()
	if preview:
		var key := InputEventKey.new()
		key.keycode = {"anchor_up":KEY_G,"anchor_down":KEY_G,"lights_on":KEY_L,"lights_off":KEY_L,
			"bridge_on":KEY_L,"bridge_off":KEY_L,
			"stand":KEY_E,"cabin":KEY_B,"deck_sleep":KEY_D,"wake":KEY_D,"exit":KEY_F,"interact":KEY_F,"galley":KEY_C,
			"tow_attach":KEY_Y,"tow_release":KEY_Y,"tender":KEY_J}[action]
		key.physical_keycode = key.keycode
		key.pressed = true
		key.shift_pressed = action in ["lights_on","lights_off","tender"]
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		sailor._input(key)
	else:
		ship.request_action(1,action)
	ship._process(.016)
	ship._process(.016)

func check_local_reload(world, saved: Dictionary) -> void:
	if not preview:
		# In the headless run the shore fixture deliberately has no local save.
		check(not saved.has("local_berth"),"Dedicated hull does not store ephemeral peer IDs")
	var clone := Vessel.new()
	clone.boat_id = "eastfish"
	world.add_child(clone)
	clone.set_physics_process(false)
	clone.set_process(false)
	var actor := Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	# A reload replaces the original ship in the fleet, not a second hull
	# competing for the exact same berth.
	world.east_boats[ship.boat_id] = clone
	clone.restore_state(one_rod_save)
	check(not clone.rod_available(0) and clone.rod_available(1) and (not preview or
		(not clone.visual.get_node("RodPort").visible and clone.visual.get_node("RodStarboard").visible)),
		"JSON reload leaves only the unclaimed rod")
	clone.restore_state(saved, actor if preview else null)
	check(clone.rods_taken == 3, "No rod respawns on a second reload")
	check(clone.bridge_lights and not clone.cabin_lights, "JSON reload restores the two switches separately")
	if preview:
		check(not clone.cabin_lights and clone.anchored and clone.standing_offset(1).distance_to(Deck.HELM)<.05
			and actor.rowing_boat == clone and clone.position.distance_to(ship.position)<.05, "JSON reload keeps bridge, lights, anchor and hull position")
	world.east_boats[ship.boat_id] = ship
	clone.free()
	world.player = sailor
	actor.free()

func art_trial(world: CoastWorld) -> void:
	var refit: MeshInstance3D = ship.visual.find_child("GelliswickRefit",true,false)
	var survey: MeshInstance3D = ship.visual.find_child("SvitzerGelliswick",true,false)
	var painted := true
	for part: MeshInstance3D in [refit, ship._running]:
		for surface in part.mesh.get_surface_count():
			painted = painted and part.get_active_material(surface).vertex_color_use_as_albedo
	check(painted and survey.get_active_material(0).albedo_texture != null,
		"The original scan keeps its texture; the stern, bow and running lights keep their paint")
	var body := StaticBody3D.new()
	var col := CollisionShape3D.new()
	body.collision_layer = 1 << 26
	col.shape = refit.mesh.create_trimesh_shape()
	body.add_child(col)
	world.add_child(body)
	body.position = Vector3(0,30,0)
	await physics_frame
	await physics_frame
	var tested := 0
	var misses := []
	for floor_box in ship.deck.floors:
		var bounds := Rect2(floor_box.position.x,floor_box.position.z,floor_box.size.x,floor_box.size.z)
		var nx := ceili(bounds.size.x/.32)
		var nz := ceili(bounds.size.y/.32)
		for i in nx:
			for j in nz:
				var p := bounds.position+bounds.size*Vector2((i+.5)/nx,(j+.5)/nz)
				var foot := Vector3(p.x,floor_box.end.y,p.y)
				if not ship.deck.supported(foot): continue
				tested += 1
				var probe := PhysicsRayQueryParameters3D.create(body.to_global(foot)+Vector3.UP*.12,
					body.to_global(foot)-Vector3.UP*.08,body.collision_layer)
				var hit := world.get_world_3d().direct_space_state.intersect_ray(probe)
				if hit.is_empty() or absf(body.to_local(hit.position).y-foot.y) > .06:
					misses.append(foot)
	check(misses.is_empty() and tested > 2500, "Blender support triangles: %d tested, %d mismatches: %s" % [tested,misses.size(),misses.slice(0,5)])
	body.free()
	var cam := Camera3D.new()
	cam.far = 2000
	world.add_child(cam)
	cam.make_current()
	for view in [["01-salinas", Vector3(490,3.25,4713),Vector3(531,5.2,4710),51],
			["02-gelliswick",Vector3(574,17,4681),Vector3(539,6.9,4717),44]]:
		cam.fov = view[3]
		cam.position = view[1]
		cam.look_at(view[2])
		await shot(view[0])
	var day: DayNightCycle = world.day_cycle
	var hour := day.time_of_day
	day.time_of_day = 23.7
	day._update_lighting()
	day.time_changed.emit()
	ship.cabin_lights = false
	cam.fov = 25
	cam.position = Vector3(644,6.5,ship.position.z)
	cam.look_at(Vector3(ship.position.x,6.5,ship.position.z))
	await shot("balizas")
	# A visible mesh with vertex paint need not actually emit any light.
	# Check the rendered bearings from a hundred metres off the bow.
	var image := root.get_texture().get_image()
	var red := _brightest(image, cam, ship.visual.to_global(Vector3(3.91,13.08,8.54)))
	var green := _brightest(image, cam, ship.visual.to_global(Vector3(-3.91,13.08,8.54)))
	var white := _brightest(image, cam, ship.visual.to_global(Vector3(0,21.88,4.85)))
	check(red.r > .6 and red.r > red.g*2 and green.g > .6 and green.g > green.r*2
		and minf(white.r,minf(white.g,white.b)) > .6, "Lights visible offshore with cabins off: %s %s %s" % [red,green,white])
	cam.fov = 60
	cam.position = Vector3(526.6,3.56,4707.1)
	cam.look_at(Vector3(532.7,3.39,4712.4))
	await shot("embarque-nocturno")
	image = root.get_texture().get_image()
	var step := _brightest(image, cam, ship.visual.to_global(Vector3(5.99,Deck.DECK+.02,Deck.GATE_Z)))
	check(step.r > .35 and step.g > .18, "Lit boarding step with cabins off: "+str(step))
	day.time_of_day = hour
	day._update_lighting()
	day.time_changed.emit()
	ship.cabin_lights = true
	ship._process(.016)
	check(not ship._running.visible and ship._lamps.visible, "Daylight and house lights are independent")
	cam.free()

func _brightest(image: Image, cam: Camera3D, at: Vector3) -> Color:
	var point := Vector2i(cam.unproject_position(at)*Vector2(image.get_size())/root.get_visible_rect().size)
	var peak := Color.BLACK
	for x in range(point.x-9,point.x+10):
		for y in range(point.y-9,point.y+10):
			var pixel := image.get_pixel(x,y)
			if pixel.v > peak.v:
				peak = pixel
	return peak

func shot(label: String, yaw := PI, pitch := 0.0) -> void:
	if not preview: return
	if sailor != null:
		sailor._rowing_view_yaw = yaw
		sailor._pitch = deg_to_rad(pitch)
		panel._timer = 0
	var moving := absf(ship.speed) > 1
	# Allow one complete 250 ms sounder refresh after changing view or lighting.
	var settle := 18 if label == "11-timon" or label.begins_with("12-bridge-") else 8
	for frame in (72 if moving else settle):
		if moving:
			ship.accept_input(1,Vector2.UP)
			ship.simulate(1.0/60.0)
			ship._update_tow(1.0/60.0)
		ship._process(1.0/60.0)
		await RenderingServer.frame_post_draw
	var ok := root.get_texture().get_image().save_png(output.path_join(label+".png"))
	check(ok == OK,"Capture "+label)
