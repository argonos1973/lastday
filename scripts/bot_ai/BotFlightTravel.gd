extends RefCounted
## Server-owned helicopter transport. Land decisions still belong to
## SurvivorBotManager; this module owns boarding, the flight legs and the
## return, mirroring the boat contract. Bots fly alone: a reserved aircraft
## never mixes passengers with an automated flight.
const Coast = preload("res://scripts/EastCoast.gd")
const Navigation = preload("res://scripts/bot_ai/BotCoastNavigation.gd")
const Interruptions = preload("res://scripts/bot_ai/BotInterruptionManager.gd")
const VISIT_SECONDS := 180.0
const JOURNEY_SECONDS := 600.0
const RETRY_SECONDS := 90.0
const WALK_SPEED := 3.5
const BOARD_RANGE := 260.0
const CLIMB_TIMEOUT := 40.0
const CRUISE_TIMEOUT := 120.0
const DESCEND_TIMEOUT := 55.0

static func fleet(world: Node) -> Dictionary:
	var aircraft = world.get("helicopters") if is_instance_valid(world) else null
	return aircraft if aircraft is Dictionary else {}

func _available(heli, id: int) -> bool:
	return is_instance_valid(heli) and not heli.destroyed and heli.occupant in [0, id] and heli.reserved_by in [0, id] \
		and heli._crew_count() == 0 and heli.pending_bot_restore.is_empty()

func _note_rejection(b: Dictionary, reason: String, details: Dictionary = {}) -> void:
	if reason.is_empty() or b.is_empty():
		return
	var now_ms := Time.get_ticks_msec()
	var key := reason + "|" + str(details.get("island", "")) + "|" + str(details.get("phase", ""))
	if str(b.get("_flight_reject_key", "")) == key and now_ms - int(b.get("_flight_reject_ms", 0)) < 5000:
		return
	b["_flight_reject_key"] = key
	b["_flight_reject_ms"] = now_ms
	var entry := {"t": float(now_ms) / 1000.0, "reason": reason,
		"thirst": snappedf(float(b.get("thirst", 0.0)), 0.1),
		"health": snappedf(float(b.get("health", 0.0)), 0.1)}
	for k in details.keys():
		var v = details[k]
		entry[k] = [snappedf(v.x, 0.1), snappedf(v.y, 0.1), snappedf(v.z, 0.1)] if v is Vector3 else v
	var log: Array = b.get("_flight_rejections", [])
	log.append(entry)
	while log.size() > 12:
		log.pop_front()
	b["_flight_rejections"] = log
	b["_flight_last_rejection"] = entry.duplicate(true)

# Flights last minutes, not the hours a sailing round trip can take: there is
# no hydration budget, but the same vital signs still gate departure.
func _unsafe_reason(manager, b: Dictionary) -> String:
	if manager._is_world_night():
		return "night"
	if manager._is_pre_night():
		return "pre_night"
	if manager._bot_under_immediate_threat(b):
		return "threat"
	if manager._bot_is_freezing(b):
		return "freezing"
	if float(b.get("health", 100)) < 65:
		return "health_low"
	if float(b.get("thirst", 100)) < Interruptions.thirst_vital_line(b) + 5.0:
		return "body_water_low"
	if float(b.get("hunger", 100)) < Interruptions.hunger_vital_line(b) + 5.0:
		return "hunger_low"
	var st: SurvivalStats = b.get("vstats")
	if st != null:
		if st.sleep < 30:
			return "sleep_low"
		if st.body_temperature < 36.0:
			return "cold"
		if st.bleeding > 0:
			return "bleeding"
	return ""

func _same_island(heli, pos: Vector3) -> bool:
	return Navigation.island_at(heli.global_position) == Navigation.island_at(pos)

## Cheap admission for the POI picker and the movement funnel. The expensive
## landing scan is deferred to the departure itself.
func can_visit(manager, b: Dictionary, goal: Vector3, _assume_prepared := false) -> bool:
	return _can_visit_reason(manager, b, goal).is_empty()

func _can_visit_reason(manager, b: Dictionary, goal: Vector3, departure := {}) -> String:
	if not goal.is_finite():
		return "invalid_goal"
	if b.has("_boat_journey"):
		return "boat_committed"
	if b.has("_flight_journey"):
		return ""
	var aircraft := fleet(manager.world)
	if aircraft.is_empty():
		return "no_helicopter"
	var cur: Vector3 = b.proxy.global_position
	var here := Navigation.island_at(cur)
	var there := Navigation.island_at(goal)
	if here < 0 or there < 0:
		return "invalid_island"
	if here == there:
		return ""
	var rejection := "heli_elsewhere"
	var best := INF
	for heli in aircraft.values():
		if not is_instance_valid(heli) or Navigation.island_at(heli.global_position) != here:
			continue
		var distance := cur.distance_squared_to(heli.global_position)
		if distance > BOARD_RANGE * BOARD_RANGE:
			if rejection == "heli_elsewhere":
				rejection = "heli_too_far"
			continue
		if not _available(heli, int(b.bot_id)):
			rejection = "heli_unavailable"
			continue
		if not heli.landed:
			rejection = "heli_airborne"
			continue
		if distance < best:
			best = distance
			departure["heli"] = heli
	if best == INF:
		return rejection
	if int(b.get("team_leader_id", 0)) != 0 or bool(b.get("sleeping", false)):
		return "team_or_sleeping"
	if Time.get_ticks_msec() < int(b.get("_flight_retry_until", 0)):
		return "retry_cooldown"
	return _unsafe_reason(manager, b)

func _cancel(manager, b: Dictionary, heli) -> void:
	var id := int(b.bot_id)
	if is_instance_valid(heli):
		if heli.occupant == id and not heli.try_exit(id):
			# Use the same safe parking recovery as a lost pilot, never a midair exit.
			heli._return_to_parking()
		heli.release_reservation(id)
	b["pos"] = b.proxy.global_position
	b.erase("_flight_journey")
	b["_flight_retry_until"] = Time.get_ticks_msec() + int(RETRY_SECONDS * 1000)
	b["path"] = []
	b["path_timer"] = 0.0
	manager._stop_bot_motion(b)

# Rings are scanned once per destination cell and cached briefly: each probe
# is a handful of physics raycasts against the real world.
func _landing_site(heli, b: Dictionary, goal: Vector3) -> Vector3:
	var cache: Dictionary = b.get("_flight_site_cache", {})
	var key := "%s:%d:%d:%d" % [heli.boat_id, Navigation.island_at(goal), int(goal.x / 12.0), int(goal.z / 12.0)]
	var now_ms := Time.get_ticks_msec()
	var cached: Dictionary = cache.get(key, {})
	if not cached.is_empty() and now_ms < int(cached.get("until", 0)):
		var point: Vector3 = cached.get("site", Vector3.INF)
		if not point.is_finite() or heli._pad_valid(point, heli.rotation.y):
			return point
	# Prefer open ground near the goal; islands are small enough that a single
	# scan radius covers the usable shore.
	var site: Vector3 = heli.scan_landing(goal, 42.0, heli.rotation.y)
	if site == Vector3.INF:
		var island := Navigation.island_at(goal)
		if island >= 1 and island <= Coast.ISLANDS.size():
			site = heli.scan_landing(Coast.ISLANDS[island - 1], 90.0, heli.rotation.y) as Vector3
	cache[key] = {"until": now_ms + 60000, "site": site}
	b["_flight_site_cache"] = cache
	return site

func _cruise_altitude(heli, origin: Vector3, site: Vector3) -> float:
	var peak := -INF
	for t in [0.0, .25, .5, .75, 1.0]:
		peak = maxf(peak, heli._probe_ground(origin.lerp(site, t)))
	if peak == -INF:
		peak = 0.0
	return clampf(peak + 62.0, 82.0, 150.0)

func _begin_leg(b: Dictionary, heli) -> bool:
	var trip: Dictionary = b["_flight_journey"]
	var goal: Vector3 = trip.get("home_pad", trip.home) if bool(trip.returning) else trip.destination
	var site := _landing_site(heli, b, goal)
	if site == Vector3.INF:
		_note_rejection(b, "landing_none", {"goal": goal, "island": Navigation.island_at(goal), "phase": "plan"})
		return false
	trip["site"] = site
	trip["cruise_alt"] = _cruise_altitude(heli, heli.global_position, site)
	trip["stage"] = "climb"
	trip["stage_age"] = 0.0
	return true

func _next_leg(trip: Dictionary, goal: Vector3) -> void:
	trip["returning"] = Navigation.island_at(goal) == Navigation.island_at(trip.home)
	trip["destination"] = trip.home if trip.returning else goal
	trip["stage"] = "board"
	trip["stage_age"] = 0.0
	trip["land_retries"] = 0

func travel(manager, b: Dictionary, goal: Vector3, delta: float) -> bool:
	# The walk-to-the-door leg re-enters the movement funnel: the guard must
	# win before the active journey, or the funnel and the tick recurse.
	if bool(b.get("_boat_ground_leg", false)) or b.has("_boat_journey") or not goal.is_finite():
		return false
	var trip: Dictionary = b.get("_flight_journey", {})
	if not trip.is_empty():
		if str(trip.stage) == "ashore":
			# Local errands stay on foot. A cross-sea goal resumes the journey:
			# home completes the round trip, another island replans the leg.
			var here := Navigation.island_at(b.proxy.global_position)
			var there := Navigation.island_at(goal)
			if there < 0 or there == here:
				return false
			_next_leg(trip, goal)
		return tick(manager, b, delta)
	var here := Navigation.island_at(b.proxy.global_position)
	var there := Navigation.island_at(goal)
	if here == there:
		return false
	var departure := {}
	var refusal := _can_visit_reason(manager, b, goal, departure)
	if not refusal.is_empty():
		_note_rejection(b, refusal, {"goal": goal, "island": there, "phase": "departure"})
		return false
	# Pick once. Walking past another aircraft, flying over it or changing
	# islands during a visit must never transfer the reservation or controls.
	var heli = departure.heli
	b["_flight_journey"] = {"aircraft_id": heli.boat_id, "home": b.proxy.global_position, "home_pad": heli.global_position,
		"destination": goal,
		"stage": "board", "stage_age": 0.0, "elapsed": 0.0,
		"returning": false, "ashore_seconds": 0.0, "land_retries": 0}
	return tick(manager, b, delta)

func tick(manager, b: Dictionary, delta: float) -> bool:
	var trip: Dictionary = b.get("_flight_journey", {})
	if trip.is_empty():
		return false
	var heli = fleet(manager.world).get(trip.get("aircraft_id", ""))
	var aboard: bool = is_instance_valid(heli) and heli.occupant == int(b.bot_id)
	if not aboard and not _available(heli, int(b.bot_id)):
		_cancel(manager, b, heli)
		return false
	if heli.destroyed:
		# The falling wreck still owns the pilot until _finish_crash places them.
		b["pos"] = b.proxy.global_position
		return true
	trip["elapsed"] = float(trip.get("elapsed", 0.0)) + delta
	trip["stage_age"] = float(trip.get("stage_age", 0.0)) + delta
	var stage := str(trip.stage)
	var danger := not _unsafe_reason(manager, b).is_empty()
	if stage == "ashore":
		trip["ashore_seconds"] = float(trip.get("ashore_seconds", 0.0)) + delta
		if danger or float(trip.ashore_seconds) >= VISIT_SECONDS or float(trip.elapsed) >= JOURNEY_SECONDS:
			_next_leg(trip, trip.home)
			return true
		return false
	if stage == "board":
		if danger and not bool(trip.returning):
			# Cancel at the departure island, but keep the way home from a visit.
			if Navigation.island_at(b.proxy.global_position) == Navigation.island_at(trip.home):
				_cancel(manager, b, heli)
				return false
			_next_leg(trip, trip.home)
		if aboard:
			if _begin_leg(b, heli):
				return true
			_cancel(manager, b, heli)
			return true
		# The visit deadline triggers a return, not an immediate cancellation
		# of the walk back to the aircraft.
		if float(trip.stage_age) > JOURNEY_SECONDS:
			_cancel(manager, b, heli)
			return false
		if manager._bot_under_immediate_threat(b) or bool(b.get("sleeping", false)):
			return false
		if not heli.landed or not _same_island(heli, b.proxy.global_position):
			_cancel(manager, b, heli)
			return false
		if b.proxy.global_position.distance_to(heli.global_position) < 30.0 and heli.reserved_by == 0 \
				and not heli.reserve_for_bot(int(b.bot_id)):
			_cancel(manager, b, heli)
			return false
		if not heli.can_board_from(b.proxy.global_position):
			# Walk to the nearer side door of the parked aircraft.
			var best := Vector3.INF
			var best_d := INF
			for door in heli.EXIT_DOORS:
				var p: Vector3 = heli.to_global(door)
				p.y = manager._ground_y(p.x, p.z, p.y)
				var d: float = b.proxy.global_position.distance_squared_to(p)
				if d < best_d:
					best_d = d
					best = p
			if best.is_finite():
				b["_boat_ground_leg"] = true
				manager._move_bot_towards(b, best, WALK_SPEED, delta, "walk")
				b.erase("_boat_ground_leg")
			return true
		b["held_item"] = ""
		b.proxy.set_meta("saved_held_item", "")
		if not heli.try_board(int(b.bot_id)):
			_cancel(manager, b, heli)
		return true
	if not aboard:
		_cancel(manager, b, heli)
		return false
	# Aboard: the proxy rides with the airframe and stays out of the anim system.
	b["pos"] = b.proxy.global_position
	b["rot"] = heli.rotation.y
	b["sleeping"] = false
	b["sitting"] = false
	b["prone"] = false
	b["crouching"] = false
	b["is_aiming"] = false
	b["torch_lit"] = false
	b["anim"] = "idle"
	b.proxy.set_meta("torch_lit", false)
	b["_act"] = "fly_return" if bool(trip.returning) else "fly_heli"
	if stage == "climb":
		var target := Vector3(heli.global_position.x, float(trip.cruise_alt), heli.global_position.z)
		heli.accept_input(int(b.bot_id), heli.autopilot_input(target, false))
		if heli.global_position.y >= float(trip.cruise_alt) - 2.5:
			trip["stage"] = "cruise"
			trip["stage_age"] = 0.0
		elif float(trip.stage_age) > CLIMB_TIMEOUT:
			_note_rejection(b, "climb_timeout", {"phase": "climb"})
			_abort_leg(manager, b, heli)
		return true
	if stage == "cruise":
		var site: Vector3 = trip.site
		var target := Vector3(site.x, float(trip.cruise_alt), site.z)
		heli.accept_input(int(b.bot_id), heli.autopilot_input(target, false))
		var flat := Vector2(heli.global_position.x - site.x, heli.global_position.z - site.z).length()
		if flat < 9.0:
			trip["stage"] = "descend"
			trip["stage_age"] = 0.0
		elif float(trip.stage_age) > CRUISE_TIMEOUT:
			_note_rejection(b, "cruise_timeout", {"phase": "cruise", "goal": site})
			_abort_leg(manager, b, heli)
		return true
	if stage == "descend":
		var site: Vector3 = trip.site
		# Aim below the pad: the proportional loop would otherwise hold a
		# hover a hand above the skids and never let the touchdown trigger.
		heli.accept_input(int(b.bot_id), heli.autopilot_input(site - Vector3.UP * 1.2, true))
		if heli.landed:
			heli.accept_input(int(b.bot_id), Vector4.ZERO)
			heli.try_exit(int(b.bot_id))
			if heli.occupant == 0:
				b["pos"] = b.proxy.global_position
				b["path"] = []
				b["path_timer"] = 0.0
				if bool(trip.returning):
					b.erase("_flight_journey")
					b["explore_target"] = Vector3.INF
					manager._stop_bot_motion(b)
				else:
					trip["stage"] = "ashore"
					trip["ashore_seconds"] = 0.0
					trip["stage_age"] = 0.0
					b["explore_target"] = trip.destination
			elif float(trip.stage_age) > DESCEND_TIMEOUT:
				_cancel(manager, b, heli)
			return true
		if float(trip.stage_age) > DESCEND_TIMEOUT:
			# The pad scan is approximate: climb out and replan once, then give up.
			if int(trip.get("land_retries", 0)) < 1:
				trip["land_retries"] = int(trip.get("land_retries", 0)) + 1
				b.erase("_flight_site_cache")
				_note_rejection(b, "descend_retry", {"goal": trip.site})
				if _begin_leg(b, heli):
					return true
			_note_rejection(b, "descend_timeout", {"goal": trip.site})
			_abort_leg(manager, b, heli)
		return true
	return false

func _abort_leg(manager, b: Dictionary, heli) -> void:
	# Re-scan home and regain altitude before turning back. A failed return
	# must not restart the very same blocked leg indefinitely.
	var trip: Dictionary = b["_flight_journey"]
	if not heli.landed and not bool(trip.returning):
		heli.accept_input(int(b.bot_id), Vector4.ZERO)
		_next_leg(trip, trip.home)
		if _begin_leg(b, heli):
			return
	_cancel(manager, b, heli)

func save_journey(manager, heli) -> String:
	if not manager.bots.has(heli.reserved_by):
		return ""
	var b: Dictionary = manager.bots[heli.reserved_by]
	if b.get("_flight_journey", {}).get("aircraft_id", "") != heli.boat_id or bool(b.proxy.get_meta("proxy_dead", false)):
		return ""
	var fields: Dictionary = {}
	for key in ["health", "hunger", "thirst", "sick_timer", "clothing", "clothing_colors", "held_item",
		"backpack", "shelter_id", "shelter_pos", "camp_spot"]:
		if b.has(key):
			fields[key] = b[key]
	var metas: Dictionary = {}
	for key: StringName in b.proxy.get_meta_list():
		if str(key).begins_with("saved_"):
			metas[key] = b.proxy.get_meta(key)
	return var_to_str({"id": int(b.bot_id), "pos": b.proxy.global_position, "fields": fields,
		"stats": b.vstats.to_dict(), "metas": metas, "gun_ammo": b.proxy.get_meta("bot_gun_ammo", {}),
		"trip": b["_flight_journey"], "aboard": heli.occupant == int(b.bot_id),
		"rider": heli.rider_save_state(int(b.bot_id))})

func restore_pending(manager) -> void:
	for heli in fleet(manager.world).values():
		if is_instance_valid(heli) and not heli.pending_bot_restore.is_empty():
			_restore_journey(manager, heli)

func _restore_journey(manager, heli) -> void:
	var data: Variant = str_to_var(heli.pending_bot_restore)
	heli.pending_bot_restore = ""
	if not (data is Dictionary) or not manager.bots.has(int(data.get("id", 0))):
		return
	var b: Dictionary = manager.bots[int(data.id)]
	if not (data.get("trip") is Dictionary) or not (data.get("pos") is Vector3) \
		or not (data.pos as Vector3).is_finite() or b.has("_boat_journey") or b.has("_flight_journey") \
		or not _available(heli, int(data.id)):
		return
	var trip: Dictionary = data.trip
	if trip.get("aircraft_id", heli.boat_id) != heli.boat_id:
		return
	trip["aircraft_id"] = heli.boat_id
	var aboard := bool(data.get("aboard", false))
	if aboard:
		var rider: Dictionary = data.get("rider", {})
		if rider.is_empty():
			# Older journeys saved only the parked airframe and the pilot ID.
			var door: Vector3 = heli._exit_point()
			if not door.is_finite():
				return
			rider = {"boat_id": heli.boat_id, "seat": -1, "return": [door.x, door.y, door.z]}
		if int(rider.get("seat", -2)) != -1 or not heli.restore_rider(int(data.id), rider):
			return
	for key in data.get("fields", {}):
		b[key] = data.fields[key]
	for key in data.get("metas", {}):
		b.proxy.set_meta(key, data.metas[key])
	b.vstats.from_dict(data.get("stats", {}))
	b.proxy.set_meta("bot_gun_ammo", data.get("gun_ammo", {}))
	b.proxy.set_meta("proxy_dead", false)
	b.proxy.set_meta("proxy_health", b.vstats.health)
	if aboard:
		# A live flight restarts at the previous pad. A save between touchdown
		# and disembarking already has the aircraft on the destination pad.
		if trip.get("stage") != "descend" or heli.global_position.distance_to(trip.get("site", Vector3.INF)) > 3.0:
			trip["stage"] = "board"
		trip["stage_age"] = 0.0
	else:
		b.proxy.global_position = data.pos
	b["_flight_journey"] = trip
	b["pos"] = b.proxy.global_position
	b.proxy.set_meta("saved_pos", b.pos)
	heli.reserved_by = int(b.bot_id)
	manager._publish_bot_to_net_players(b)
	heli._broadcast(true)
