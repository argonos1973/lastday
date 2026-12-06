extends SceneTree
## Ghost-shelter protocol: a client build is a preview until the server
## confirms. Rejection or timeout must tear the local copy down and refund.

const Fixtures = preload("res://scripts/RowboatRegression.gd")

var errors := 0
func check(cond: bool, msg: String) -> void:
	if cond: print("PASS ", msg)
	else: errors += 1; print("FAIL ", msg)

func _init() -> void:
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	world.net = Fixtures.TestNetwork.new()
	world.net.is_host = false
	world.add_child(world.net)
	var actor = Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	for i in 3:
		await physics_frame
	# Build locally the way a networked client does.
	var pos := Vector3(10, 0.4, 10)
	world._on_item_dropped("shelter", "material", 2.0, 1, 0.0, pos)
	check(world._pending_shelters.size() == 1, "Client build enters pending state")
	var sh_id: String = world._pending_shelters.keys()[0]
	check(not world._built_shelters.is_empty(), "Preview shelter visible locally")
	# Server accepts.
	world._net_shelter_build_result(sh_id, true)
	check(world._pending_shelters.is_empty(), "Confirmation clears the pending entry")
	check(world._built_shelters.size() == 1, "Confirmed shelter stays")
	# Server rejects the next one.
	var sticks_before := 0
	for item in actor.inventory.items:
		if str(item.item_name) == "Palo":
			sticks_before += int(item.quantity)
	world._on_item_dropped("shelter", "material", 2.0, 1, 0.0, pos + Vector3(4, 0, 0))
	var sh_id2: String = world._pending_shelters.keys()[0]
	world._net_shelter_build_result(sh_id2, false)
	check(world._pending_shelters.is_empty(), "Rejection clears the pending entry")
	check(world._built_shelters.size() == 1, "Ghost shelter torn down, only the confirmed one stays")
	var sticks_after := 0
	for item in actor.inventory.items:
		if str(item.item_name) == "Palo":
			sticks_after += int(item.quantity)
	check(sticks_after - sticks_before == 11, "Rejection refunds the 11 sticks: %+d" % (sticks_after - sticks_before))
	# No answer at all: the timeout must tear the ghost down too.
	world._on_item_dropped("shelter", "material", 2.0, 1, 0.0, pos + Vector3(8, 0, 0))
	var sh_id3: String = world._pending_shelters.keys()[0]
	world._pending_shelters[sh_id3]["deadline_msec"] = 0
	world._process_pending_shelters()
	check(world._pending_shelters.is_empty() and world._built_shelters.size() == 1,
		"Timeout tears down the unanswered ghost")
	print("SHELTER_CONFIRM_ERRORS=", errors)
	quit(int(errors > 0))
