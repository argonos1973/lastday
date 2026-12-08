extends SceneTree
const Fixture = preload("res://tools/debug/EastCoastRegression.gd")
const Coast = preload("res://scripts/EastCoast.gd")
var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	errors += int(not ok)

func run() -> void:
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
	ship._request_times.clear()
	ship.request_action(1, "anchor_down")
	check(ship.anchored, "Helmsman drops anchor")
	ship._request_times.clear()
	ship.request_action(1, "cabin")
	ship._sync_sleepers()
	check(world.player.is_sleeping and ship._seat_origin(-1) == ship.BUNK_POS[0], "Rest in actual cabin bunk")
	ship.wake_up(1)
	ship._sync_sleepers()
	var item = Item.create("Test cargo","resource",.5,2,0)
	world.player.inventory.add_item(item)
	world._backpack_action = ship
	world._backpack_store(0)
	check(ship.hold_weight() == .5 and world.player.inventory.items[0].quantity == 1, "Deposit one unit through player inventory")
	world._backpack_action = ship
	world._backpack_take(0)
	check(ship.hold_weight() == 0 and world.player.inventory.get_item_count("Test cargo") == 2, "Withdraw without duplicating cargo")
	var saved: Dictionary = ship.save_state()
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
	tender.global_position = ship.global_position - ship.global_basis.z * 11.0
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
	ship.Wind.test_reading = Vector2(-1,0)
	ship.Wind.steady = false
	print("CRUISER_ERRORS=", errors)
	world.free()
	quit(int(errors > 0))
