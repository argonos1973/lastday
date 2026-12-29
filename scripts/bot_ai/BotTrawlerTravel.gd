extends RefCounted
## The working berth at Salinas has a straight deep-water fairway. Leave and
## return along it without swinging a 37 m hull across the quay.
const Ship = preload("res://scripts/Gelliswick.gd")
const Deck = Ship.Deck
const APPROACH := 80.0
const OFFSHORE := 72.0
# Both passages, four walks between decks, one cast and docking manoeuvres.
const ABOARD_SECONDS := 140.0
const FOOT := Vector3(2.91, Deck.DECK, Deck.GATE_Z)
const LANDING := Vector3(2.91, Deck.CABINS, -3.15)
const CROSSING := Vector3(0, Deck.CABINS, -3.15)
const BRIDGE := Vector3(0, Deck.BRIDGE, 4.6)

static func plan(manager, b: Dictionary, ship: Ship, has_rod: bool) -> Dictionary:
	if not ship.pending_bot_restore.is_empty() or not ship.anchored or absf(ship.global_basis.z.x) < .995:
		return {}
	var berth := ship.find_exit_position()
	if berth.is_empty() or not Ship.Coast.SALINAS_HEAD.has_point(Vector2(berth.position.x, berth.position.z)):
		return {}
	var slot := 0
	if not has_rod:
		slot = 0 if ship.rod_available(0) else 1
		if not ship.rod_available(slot) or not manager._bot_would_fit(b,
				b.proxy.get_meta("saved_inventory", []), Ship.rack_rod().to_dict()):
			return {}
	var course := ship.global_basis.z * signf(ship.global_basis.z.x)
	for metres in range(0, int(OFFSHORE)+1, 3):
		if not ship.contains_hull_at(ship.global_position + course*metres, ship.rotation.y):
			return {}
	var rack := ship.deck.rod_racks[slot] + Vector3.BACK*1.04
	# Reverse the same walk after casting (or an interruption). The two
	# flights overlap in plan, so keep the height of each landing.
	var route := PackedVector3Array([ship._boarding_offset(berth.position), FOOT, LANDING, CROSSING,
		BRIDGE, Deck.HELM, BRIDGE, CROSSING, LANDING, FOOT, Vector3(rack.x, Deck.DECK, -12.25), rack])
	return {"boat_id":ship.boat_id, "home":berth.position, "home_boat":ship.global_position,
		"home_yaw":ship.rotation.y, "destination":ship.global_position + course*OFFSHORE,
		"mode":"trawl", "stage":"approach", "returning":false, "elapsed":0.0,
		"route":route, "step":1, "slot":slot}

static func _return(b: Dictionary, trip: Dictionary, at_wheel: bool, danger: bool) -> void:
	trip.returning = true
	trip.safety_return = danger
	b.erase("_fish_state")
	if not at_wheel:
		trip.step -= 1
		trip.stage = "deck"

static func _pilot(ship: Ship, trip: Dictionary, id: int) -> void:
	var target: Vector3 = trip.home_boat if trip.returning else trip.destination
	# Don't accumulate stopping error over successive trips from the same berth.
	if trip.returning and target.distance_to(ship.mooring) < 1.0:
		target = ship.mooring
	var along := (target-ship.global_position).dot(ship.global_basis.z)
	if absf(along) <= .10:
		ship.accept_input(id, Vector2.ZERO)
		if ship.velocity.length() > .4:
			return
		if not ship.anchored:
			ship.request_action(id, "anchor_down")
			return
		ship.request_action(id, "leave_helm")
		if not ship.is_at_helm(id):
			trip.step += -1 if trip.returning else 1
			trip.stage = "deck"
		return
	var limit := Ship.CRUISE if along > 0 else Ship.ASTERN
	var speed := minf(limit, minf(1.5*absf(along), .9*sqrt(2.0 * Ship.BRAKING * absf(along))))
	# Check the stopping distance again: a player may have moved a skiff
	# into the channel since the berth was surveyed.
	var lookahead := minf(absf(along), 2.0 + ship.speed*ship.speed/(2.0*Ship.BRAKING))
	if not ship.contains_hull_at(ship.global_position + ship.global_basis.z*signf(along)*lookahead, ship.rotation.y):
		ship.accept_input(id, Vector2.ZERO)
		trip.returning = true
		trip.safety_return = true
		return
	if ship.anchored:
		ship.request_action(id, "anchor_up")
	ship.accept_input(id, Vector2(0, -signf(along)*speed/limit))

static func _fish(manager, b: Dictionary, ship: Ship, trip: Dictionary, delta: float) -> void:
	b._act = "fish"
	b.rot = ship.rotation.y
	trip.stage = "fish"
	if not manager._bot_has_fishing_rod(b.proxy) and not ship.take_rod(b.bot_id, trip.slot):
		_return(b, trip, false, false)
		return
	if not manager._bot_try_fish(b, delta) or b.get("_fish_state", {}).is_empty():
		_return(b, trip, false, false)
		b.held_item = ""
		b.proxy.set_meta("saved_held_item", "")
		ship.commit_provisions()
		return
	b.held_item = manager._bot_rod_name(b.proxy)
	b.proxy.set_meta("saved_held_item", b.held_item)
	var clip := PlayerController.THIRD_PERSON_EXTERNAL_ROD_IDLE_ANIMATION
	if b._fish_state.t < PlayerController.FISHING_CAST_DURATION:
		clip = PlayerController.THIRD_PERSON_EXTERNAL_ROD_FISH_START_ANIMATION
	elif b._fish_state.get("bite", false):
		clip = PlayerController.THIRD_PERSON_EXTERNAL_ROD_FISH_END_ANIMATION
	b.anim = "rod/" + clip

static func tick(manager, b: Dictionary, ship: Ship, trip: Dictionary, delta: float, danger: bool) -> void:
	var id := int(b.bot_id)
	var pilot := ship.is_at_helm(id)
	if danger and not trip.returning:
		_return(b, trip, pilot, true)
	manager._stop_bot_motion(b)
	b._act = "boat_return" if trip.returning else "row_boat"
	b.held_item = ""
	b.proxy.set_meta("saved_held_item", "")
	if pilot:
		_pilot(ship, trip, id)
		return
	var feet := ship.standing_offset(id)
	var target: Vector3 = trip.route[trip.step]
	if feet.distance_to(target) > .02:
		var start := Vector2(feet.x, feet.z)
		var stride := ship.deck_pace().x*delta
		# At 10 Hz a full walking stride is longer than a 35 cm tread.
		if absf(target.y-feet.y) > .05:
			stride = minf(stride, .34)
		var next := start.move_toward(Vector2(target.x, target.z), stride)
		ship.accept_input(id, next)
		ship._sync_authoritative_position()
		var direction := ship.global_basis * (target-feet)
		b.rot = atan2(-direction.x, -direction.z)
		b.anim = "stairs" if absf(direction.y) > .05 else "walk"
	elif trip.step == 0:
		ship.request_action(id, "exit")
	elif target.is_equal_approx(Deck.HELM):
		ship.request_action(id, "take_helm")
		if ship.is_at_helm(id):
			trip.stage = "row"
	elif trip.step == trip.route.size()-1:
		_fish(manager, b, ship, trip, delta)
	else:
		trip.step += -1 if trip.returning else 1
