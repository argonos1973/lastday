@abstract
extends "res://scripts/Sailboat.gd"
## Common authority for walkable ships. The hull supplies floors, berths,
## entrances and propulsion; none of these interactions need a rendered player.
const BUNKS := 2
const OVERBOARD_SPEED := 3.0
var anchored := false
var sleepers: Dictionary = {} # peer -> {bunk, seconds}
var _local_bunk := false
var _walk_time: Dictionary = {}
var _water_exit: Dictionary = {}

@abstract func deck_command(action: String) -> void
@abstract func sleep_block_reason(peer_id: int) -> String
@abstract func _boarding_clear(sender: int) -> bool
@abstract func _bunk_aisle_position(bunk: int) -> Vector3
@abstract func _bunk_center(bunk: int) -> Vector3

func interact(actor: Node) -> void:
	# A jump can start while the server still sees the last grounded pose.
	# Check locally before sending; the authority checks again on receipt.
	if _authority() or _boarding_clear(local_peer()):
		super(actor)

func request_toggle_stand() -> void:
	deck_command("stand")

func is_at_helm(peer_id: int) -> bool:
	return occupant != 0 and occupant == peer_id and not occupant_standing and not sleepers.has(peer_id)

func compass_heading() -> float:
	# The bow is +Z, whereas north in SeaWind and on the map is -Z.
	return atan2(global_basis.z.x, -global_basis.z.z)

func heading_degrees() -> int:
	return posmod(roundi(rad_to_deg(compass_heading())), 360)

func _wheel_pose(feet: Vector3, wheel: Vector3, radius: float) -> Dictionary:
	var pose := {"seat": Transform3D(Basis.IDENTITY, feet), "standing_helm": true,
		"helm": true, "t": 0.0, "clip": "StandingHelm"}
	for hand: String in ["left", "right"]:
		var side := 1.0 if hand == "left" else -1.0
		# Regrip the upper rim rather than dragging a hand under the wheel.
		var angle := side * .45 + clampf(-rudder * 2.6, -.35, .35)
		var radial := Vector3(side * cos(angle), side * sin(angle), 0)
		pose[hand] = wheel + radius * radial
		pose[hand+"_axis"] = Vector3(-radial.y,radial.x,0)
		pose[hand+"_palm"] = -radial
		pose[hand+"_foot"] = feet + Vector3.RIGHT * side * .22
	return pose

func _walk_target_valid(_feet: Vector3, target: Vector2) -> bool:
	return boat_local_walkable(target)

func accept_input(sender: int, axis: Vector2) -> void:
	if not _authority() or not carries(sender) or sleepers.has(sender) or not axis.is_finite():
		return
	var feet := standing_offset(sender)
	if not feet.is_finite():
		if sender == occupant and not anchored and absf(axis.x) <= 1.0 and absf(axis.y) <= 1.0:
			super(sender, axis)
		return
	if not _walk_target_valid(feet, axis):
		return
	var current := Vector2(feet.x, feet.z)
	var target := axis
	# 10 Hz packets contain absolute X/Z, never a floor, a jump or a helm
	# axis. Budget by berth and elapsed time, not by number of packets.
	var remote := _networked() and sender != local_peer() and _bot_proxy(sender) == null
	var seat := crew.find(sender)
	var now := Time.get_ticks_msec() * .001
	var rate := PlayerController.BOAT_WALK_SPEED * 1.35
	var credit := clampf((now - float(_walk_time.get(seat, now - .3))) * rate, 0.0, .60)
	if remote:
		target = current.move_toward(target, credit)
	var offset := step_on_deck(feet, target)
	if remote:
		var spent := current.distance_to(Vector2(offset.x,offset.z))
		_walk_time[seat] = now - maxf(0.0, credit - spent) / rate
	if sender == occupant:
		_stand_offset = offset
	else:
		crew_offsets[sender] = offset

func _actor_local_on_deck(peer_id: int) -> Vector3:
	if _authority() and peer_id != local_peer() and (_networked() or _bot_proxy(peer_id) != null):
		return standing_offset(peer_id)
	var actor := _actor_for(peer_id)
	return to_local(actor.global_position) if actor != null else Vector3.INF

func free_bunk() -> int:
	for i in BUNKS:
		if not _bunk_taken(i):
			return i
	return -1

func _bunk_taken(bunk: int) -> bool:
	for sleeper in sleepers.values():
		if sleeper is Dictionary and int(sleeper.get("bunk", -1)) == bunk:
			return true
	return false

func _nearest_free_bunk(local: Vector3, max_distance := 1.45) -> int:
	var best := -1
	var best_distance := max_distance
	for i in BUNKS:
		var center := _bunk_center(i)
		if absf(center.y-local.y) > 1.25 or _bunk_taken(i):
			continue
		var flat := Vector2(local.x-center.x, local.z-center.z).length()
		if flat < best_distance:
			best_distance = flat
			best = i
	return best

func can_sleep(peer_id: int) -> bool:
	return sleep_block_reason(peer_id).is_empty()

func sleep_in_cabin(peer_id: int) -> bool:
	if not _authority():
		return false
	if sleepers.has(peer_id):
		return true
	if not can_sleep(peer_id):
		return false
	var bunk := _nearest_free_bunk(_actor_local_on_deck(peer_id))
	if bunk < 0:
		return false
	sleepers[peer_id] = {"bunk": bunk, "seconds": 0.0}
	if peer_id == occupant:
		occupant_standing = false
	else:
		crew_offsets.erase(peer_id)
	_send_state()
	return true

func wake_up(peer_id: int) -> bool:
	if not sleepers.has(peer_id):
		return false
	var bunk := int(sleepers[peer_id].bunk)
	sleepers.erase(peer_id)
	if peer_id == occupant:
		occupant_standing = true
		_stand_offset = _bunk_aisle_position(bunk)
	elif has_crew(peer_id):
		crew_offsets[peer_id] = _bunk_aisle_position(bunk)
	_send_state()
	return true

func is_sleeping_aboard(peer_id: int) -> bool:
	return sleepers.has(peer_id)

func _tick_sleepers(delta: float) -> void:
	for peer_id in sleepers.keys():
		if not carries(int(peer_id)):
			wake_up(int(peer_id))
			continue
		sleepers[peer_id].seconds += delta

func _sync_sleepers() -> void:
	var actor = world.get("player")
	if not is_instance_valid(actor) or not actor.has_method("start_sleep"):
		return
	# Boat snapshots may overtake the reliable inventory restore. Default
	# full rest must not wake a reclaimed sleeper before their stats arrive.
	if restored_riders.has(local_peer()) and world.get("_restored_player_id") != local_peer():
		_local_bunk = false
		return
	var in_bunk := carries(local_peer()) and sleepers.has(local_peer())
	if in_bunk != _local_bunk:
		_local_bunk = in_bunk
		if in_bunk:
			actor.start_sleep(actor.global_position, true)
			if actor.is_sleeping and actor.has_signal("notice"):
				actor.notice.emit(GameLang.t("Durmiendo en la litera... pulsa D para despertar.", "Sleeping in the bunk... press D to wake up."))
		elif actor.is_sleeping:
			actor.stop_sleep()
	elif in_bunk and not actor.is_sleeping:
		deck_command("wake")

func rider_save_state(peer_id: int) -> Dictionary:
	var saved := super(peer_id)
	if not saved.is_empty() and sleepers.has(peer_id):
		saved["bunk"] = int(sleepers[peer_id].bunk)
		saved["sleep_seconds"] = float(sleepers[peer_id].get("seconds", 0.0))
	return saved

func restore_rider(peer_id: int, saved: Dictionary) -> bool:
	var bunk := int(saved.get("bunk", -1))
	if bunk < -1 or bunk >= BUNKS or (bunk >= 0 and bool(saved.get("standing", false))):
		return false
	if bunk >= 0:
		for id in sleepers:
			if id != peer_id and int(sleepers[id].bunk) == bunk:
				return false
	if not super(peer_id, saved):
		return false
	if bunk >= 0:
		sleepers[peer_id] = {"bunk": bunk, "seconds": maxf(0.0, float(saved.get("sleep_seconds", 0.0)))}
		_sync_authoritative_position()
	return true

func rebind_rider(previous: int, peer_id: int) -> void:
	if not _authority() or previous == peer_id or not carries(previous):
		return
	if sleepers.has(previous):
		sleepers[peer_id] = sleepers[previous]
		sleepers.erase(previous)
	super(previous, peer_id)

func _launch_from_deck(sender: int, feet: Vector3, direction: Vector3, jump: bool) -> void:
	var actor := _actor_for(sender)
	if actor != null and (actor.get("is_sitting") == true or actor.get("is_prone") == true \
			or actor.get("is_sleeping") == true or (jump and (actor.get("_is_aiming") == true or actor.get("_is_fishing") == true))):
		return
	var saved_stats := {}
	if sender == local_peer():
		if jump and (actor == null or actor.stats.energy < actor.min_jump_stamina):
			return
	else:
		var state: Dictionary = world.net.players[sender]
		if state.get("sitting", false) or state.get("prone", false) or (jump and state.get("is_aiming", false)):
			return
		var proxy := _rider_proxy(sender)
		if jump and proxy != null:
			var stats = proxy.get_meta("saved_extra", {}).get("stats_extra", {})
			if not stats is Dictionary:
				return
			saved_stats = stats
			var energy = saved_stats.get("energy", 100.0)
			if not (energy is float or energy is int) or not is_finite(energy) or energy < PlayerController.DEFAULT_JUMP_STAMINA:
				return
	# No target or velocity comes from the client. Derive both from this
	# sailor's accepted deck point and the moving, turning hull.
	var origin := to_global(feet)
	var drift := velocity + (Vector3.UP * yaw_rate).cross(origin - global_position)
	var outward := global_basis * direction
	var excess := maxf(0.0, -drift.dot(outward) - HULL_SPEED)
	var push := outward * (OVERBOARD_SPEED + .5 * excess)
	var rise := PlayerController.RAIL_JUMP_FORCE if jump else 0.0
	var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	var height := origin.y - Coast.WATER_Y
	var flight := (rise + sqrt(rise * rise + 2.0 * gravity * height)) / gravity
	var water := origin + drift * flight + push * (flight - (PlayerController.RAIL_RISE_SECONDS if jump else 0.0))
	water.y = Coast.WATER_Y
	if not water.is_finite() or not Coast.BOUNDS.has_point(Vector2(water.x, water.z)) \
			or Coast.pier_hull_blocked(water) or world.get_sea_walk_depth_at(water) <= .1 or not _exit_clear(water):
		return
	var path := PhysicsRayQueryParameters3D.create(origin + Vector3.UP, water + Vector3.UP * .6, 1)
	path.exclude = [get_rid(), actor.get_rid()] if actor is CollisionObject3D else [get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(path).is_empty():
		return
	# Persist a safe water position even if the peer vanishes in flight.
	# Only the reliable release snapshot carries the initial impulse.
	_water_exit = {"peer": sender, "origin": origin, "drift": drift, "push": push, "jump": jump}
	if sender != local_peer():
		if saved_stats.has("energy"):
			saved_stats.energy -= PlayerController.DEFAULT_JUMP_STAMINA
		_request_times[sender] += ceili(flight * 1000) - 250
	if sender == occupant:
		# The release snapshot now carries a splash point, not a dry landing.
		_can_exit = false
		_exit_timer = 0.0
		exit_position = water
		_release_passenger()
		_send_state()
	else:
		_release_crew(sender, water)
	_launch_local_sailor(_water_exit)
	_water_exit = {}

func _launch_local_sailor(event: Dictionary) -> void:
	if event.get("peer") != local_peer():
		return
	var actor := _actor_for(local_peer())
	if is_instance_valid(actor):
		actor.begin_water_exit(event.origin, event.drift, event.push, event.jump)
