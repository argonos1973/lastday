extends SceneTree
## Ghost-shelter protocol: a client build is a preview until the server
## confirms. Rejection or timeout must tear the local copy down and refund.

const Fixtures = preload("res://scripts/RowboatRegression.gd")

class Network extends Fixtures.TestNetwork:
	var requests := {}
	var last_inventory := []

	# OfflineMultiplayerPeer is peer 1. Run the outgoing RPCs locally so the
	# fixture can inspect both the placement request and the eventual refund.
	@rpc("any_peer", "call_local", "reliable")
	func shelter_built(id: String, pos: Vector3, yaw: float) -> void:
		requests[id] = {"pos": pos, "yaw": yaw}

	@rpc("any_peer", "call_local", "reliable")
	func sync_player_inventory(items: Array, _hp, _hunger, _thirst, _clothing, _bag, _held, _idx,
			_sleeping, _sitting, _yaw, _prone, _crouching, _extra) -> void:
		last_inventory = items

var errors := 0
func check(cond: bool, msg: String) -> void:
	if cond: print("PASS ", msg)
	else: errors += 1; print("FAIL ", msg)

func _init() -> void:
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	world.net = Network.new()
	world.net.is_host = false
	world.add_child(world.net)
	var actor = Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	for i in 3:
		await physics_frame
	# Build locally the way a networked client does.
	var pos := Vector3(10, 0.4, 10)
	actor.set_meta("shelter_placement_yaw", 0.5)
	world._on_item_dropped("shelter", "material", 2.0, 1, 0.0, pos)
	check(world._pending_shelters.size() == 1, "Client build enters pending state")
	var sh_id: String = world._pending_shelters.keys()[0]
	check(world.net.requests.get(sh_id, {}) == {"pos": world._pending_shelters[sh_id].pos, "yaw": 0.5},
		"Server receives the preview position and yaw under the same ID")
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
	await process_frame
	var synced_sticks := 0
	for item in world.net.last_inventory:
		if item.name == "Palo":
			synced_sticks += int(item.quantity)
	check(synced_sticks == sticks_before + 22, "Both refunds reach the next inventory sync exactly once")
	world.free()
	print("SHELTER_CONFIRM_ERRORS=", errors)
	quit(int(errors > 0))
