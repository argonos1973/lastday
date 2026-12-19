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
const DESCEND_TIMEOUT := 55.0

func _heli(manager):
	if manager.world == null:
		return null
	var heli = manager.world.get("rescue_helicopter")
	if not is_instance_valid(heli) or heli.destroyed:
		return null
	return heli

func _available(heli, id: int) -> bool:
	return is_instance_valid(heli) and heli.occupant in [0, id] and heli.reserved_by in [0, id] \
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

func _can_visit_reason(manager, b: Dictionary, goal: Vector3) -> String:
	if b.has("_flight_journey"):
		return ""
	var heli = _heli(manager)
	if heli == null:
		return "no_helicopter"
	var cur: Vector3 = b.proxy.global_position
	var here := Navigation.island_at(cur)
	var there := Navigation.island_at(goal)
	if here == there:
		return ""
	if not _same_island(heli, cur):
		return "heli_elsewhere"
	if cur.distance_to(heli.global_position) > BOARD_RANGE:
		return "heli_too_far"
	if not _available(heli, int(b.bot_id)):
		return "heli_unavailable"
	if not heli.landed:
		return "heli_airborne"
	if int(b.get("team_leader_id", 0)) != 0 or bool(b.get("sleeping", false)):
		return "team_or_sleeping"
	if Time.get_ticks_msec() < int(b.get("_flight_retry_until", 0)):
		return "retry_cooldown"
	return _unsafe_reason(manager, b)

func _cancel(manager, b: Dictionary, heli) -> void:
	if is_instance_valid(heli) and heli.occupant != int(b.bot_id):
		heli.release_reservation(int(b.bot_id))
	b.erase("_flight_journey")
	b["_flight_retry_until"] = Time.get_ticks_msec() + int(RETRY_SECONDS * 1000)
	manager._stop_bot_motion(b)

# Rings are scanned once per destination cell and cached briefly: each probe
# is a handful of physics raycasts against the real world.
func _landing_site(heli, b: Dictionary, goal: Vector3) -> Vector3:
	var cache: Dictionary = b.get("_flight_site_cache", {})
	var key := "%d:%d:%d" % [Navigation.island_at(goal), int(goal.x / 12.0), int(goal.z / 12.0)]
	var now_ms := Time.get_ticks_msec()
	var cached: Dictionary = cache.get(key, {})
	if not cached.is_empty() and now_ms < int(cached.get("until", 0)):
		return cached.get("site", Vector3.INF)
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

func _begin_leg(manager, b: Dictionary, heli) -> bool:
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
	trip["land_retries"] = int(trip.get("land_retries", 0))
	return true

func travel(manager, b: Dictionary, goal: Vector3, delta: float) -> bool:
	# The walk-to-the-door leg re-enters the movement funnel: the guard must
	# win before the active journey, or the funnel and the tick recurse.
	if bool(b.get("_boat_ground_leg", false)):
		return false
	var trip: Dictionary = b.get("_flight_journey", {})
	if not trip.is_empty():
		if str(trip.stage) == "ashore":
			# Local errands stay on foot. A cross-sea goal resumes the journey:
			# home completes the round trip, another island replans the leg.
			var here := Navigation.island_at(b.proxy.global_position)
			var there := Navigation.island_at(goal)
			if there == here:
				return false
			trip["returning"] = there == 0
			trip["destination"] = trip.home if there == 0 else goal
			trip["stage"] = "board"
			trip["stage_age"] = 0.0
			return tick(manager, b, delta)
		return tick(manager, b, delta)
	if not goal.is_finite():
		return false
	var here := Navigation.island_at(b.proxy.global_position)
	var there := Navigation.island_at(goal)
	if here == there:
		return false
	var refusal := _can_visit_reason(manager, b, goal)
	if not refusal.is_empty():
		_note_rejection(b, refusal, {"goal": goal, "island": there, "phase": "departure"})
		return false
	# An ashore boat visit does not chain the aircraft: the sailing round trip
	# owns the return and the hull must not be stranded by an airlift.
	if b.has("_boat_journey"):
		return false
	var heli = _heli(manager)
	if not _available(heli, int(b.bot_id)):
		return false
	b["_flight_journey"] = {"home": b.proxy.global_position, "home_pad": heli.global_position,
		"home_yaw": heli.rotation.y, "destination": goal,
		"stage": "board", "stage_age": 0.0, "elapsed": 0.0,
		"returning": false, "ashore_seconds": 0.0, "land_retries": 0}
	return tick(manager, b, delta)

func tick(manager, b: Dictionary, delta: float) -> bool:
	var trip: Dictionary = b.get("_flight_journey", {})
	if trip.is_empty():
		return false
	var heli = _heli(manager)
	if heli == null or (heli.occupant != int(b.bot_id) and not _available(heli, int(b.bot_id))):
		_cancel(manager, b, heli)
		return false
	trip["elapsed"] = float(trip.get("elapsed", 0.0)) + delta
	trip["stage_age"] = float(trip.get("stage_age", 0.0)) + delta
	var aboard: bool = heli.occupant == int(b.bot_id)
	var stage := str(trip.stage)
	var danger := not _unsafe_reason(manager, b).is_empty()
	if stage == "ashore":
		trip["ashore_seconds"] = float(trip.get("ashore_seconds", 0.0)) + delta
		if danger or float(trip.ashore_seconds) >= VISIT_SECONDS or float(trip.elapsed) >= JOURNEY_SECONDS:
			trip["returning"] = true
			trip["destination"] = trip.home
			trip["stage"] = "board"
			trip["stage_age"] = 0.0
			return true
		return false
	if danger and not aboard and not bool(trip.returning) and stage == "board":
		# A mainland bot under pressure drops the expedition; ashore the
		# aircraft is the way out, so the walk to it continues.
		if Navigation.island_at(b.proxy.global_position) == 0:
			_cancel(manager, b, heli)
			return false
	if stage == "board":
		if aboard:
			if _begin_leg(manager, b, heli):
				return true
			heli.try_exit(int(b.bot_id))
			_cancel(manager, b, heli)
			return true
		if float(trip.elapsed) > JOURNEY_SECONDS:
			_cancel(manager, b, heli)
			return false
		if manager._bot_under_immediate_threat(b):
			return false
		if not heli.landed or not _same_island(heli, b.proxy.global_position):
			_cancel(manager, b, heli)
			return false
		if b.proxy.global_position.distance_to(heli.global_position) < 30.0 and heli.reserved_by == 0:
			heli.reserve_for_bot(int(b.bot_id))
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
		heli.try_board(int(b.bot_id))
		return true
	if not aboard:
		return false
	# Aboard: the proxy rides with the airframe and stays out of the anim system.
	b["pos"] = b.proxy.global_position
	b["rot"] = heli.rotation.y + PI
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
			heli.accept_input(int(b.bot_id), Vector4.ZERO)
			if heli.landed:
				_cancel(manager, b, heli)
			else:
				_return_flight(trip)
		return true
	if stage == "cruise":
		var site: Vector3 = trip.site
		var target := Vector3(site.x, float(trip.cruise_alt), site.z)
		heli.accept_input(int(b.bot_id), heli.autopilot_input(target, false))
		var flat := Vector2(heli.global_position.x - site.x, heli.global_position.z - site.z).length()
		if flat < 9.0:
			trip["stage"] = "descend"
			trip["stage_age"] = 0.0
		elif float(trip.stage_age) > 120.0:
			_note_rejection(b, "cruise_timeout", {"phase": "cruise", "goal": site})
			_return_flight(trip)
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
				heli.release_reservation(int(b.bot_id))
				b["pos"] = b.proxy.global_position
				b["path"] = []
				b["path_timer"] = 0.0
				if bool(trip.returning):
					b.erase("_flight_journey")
					manager._stop_bot_motion(b)
				else:
					trip["stage"] = "ashore"
					trip["ashore_seconds"] = 0.0
					trip["stage_age"] = 0.0
					b["explore_target"] = trip.destination
			return true
		if float(trip.stage_age) > DESCEND_TIMEOUT:
			# The pad scan is approximate: climb out and replan once, then give up.
			if int(trip.get("land_retries", 0)) < 1:
				trip["land_retries"] = int(trip.get("land_retries", 0)) + 1
				b.erase("_flight_site_cache")
				_note_rejection(b, "descend_retry", {"goal": trip.site})
				if _begin_leg(manager, b, heli):
					return true
			_note_rejection(b, "descend_timeout", {"goal": trip.site})
			_return_flight(trip)
		return true
	return false

func _return_flight(trip: Dictionary) -> void:
	trip["returning"] = true
	trip["destination"] = trip.home
	trip["stage"] = "cruise"
	# The pad the aircraft left is proven ground; the scan in the descent
	# stage still revalidates it in case the world changed underneath.
	trip["site"] = trip.get("home_pad", trip.home)
	trip["stage_age"] = 0.0

func save_journey(manager, heli) -> String:
	if not manager.bots.has(heli.reserved_by):
		return ""
	var b: Dictionary = manager.bots[heli.reserved_by]
	if not b.has("_flight_journey") or bool(b.proxy.get_meta("proxy_dead", false)):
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
		"trip": b["_flight_journey"], "aboard": heli.occupant == int(b.bot_id)})

func restore_pending(manager) -> void:
	var heli = _heli(manager)
	if heli == null or heli.pending_bot_restore.is_empty():
		return
	var data: Variant = str_to_var(heli.pending_bot_restore)
	heli.pending_bot_restore = ""
	if not (data is Dictionary) or not manager.bots.has(int(data.get("id", 0))):
		return
	var b: Dictionary = manager.bots[int(data.id)]
	if not (data.get("trip") is Dictionary) or not (data.get("pos") is Vector3) \
		or not (data.pos as Vector3).is_finite() or heli.occupant not in [0, int(data.id)]:
		return
	for key in data.get("fields", {}):
		b[key] = data.fields[key]
	for key in data.get("metas", {}):
		b.proxy.set_meta(key, data.metas[key])
	b.vstats.from_dict(data.get("stats", {}))
	b.proxy.set_meta("bot_gun_ammo", data.get("gun_ammo", {}))
	b.proxy.set_meta("proxy_dead", false)
	b.proxy.set_meta("proxy_health", b.vstats.health)
	b["_flight_journey"] = data.trip
	b.proxy.global_position = heli.global_position if data.get("aboard", false) else data.pos
	b["pos"] = b.proxy.global_position
	heli.reserved_by = int(b.bot_id)
	if bool(data.get("aboard", false)):
		# The aircraft restarts parked: reseat the survivor and replan the leg.
		heli.occupant = int(b.bot_id)
		heli._input_age = 0.0
		heli._controls = Vector4.ZERO
		b["_flight_journey"]["stage"] = "board"
		b["_flight_journey"]["stage_age"] = 0.0
	manager._publish_bot_to_net_players(b)
	heli._broadcast(true)
