extends RefCounted
## Server-owned motor transport. The same survivor, seat and visit follow a
## trip across restarts; only the route and controls differ on the road.
const Road = preload("res://scripts/bot_ai/BotRoadTravel.gd")
const Airstrip = preload("res://scripts/bot_ai/BotAirstripTravel.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const Navigation = preload("res://scripts/bot_ai/BotCoastNavigation.gd")
const Interruptions = preload("res://scripts/bot_ai/BotInterruptionManager.gd")
const West = preload("res://scripts/WestTerrain.gd")
const North = preload("res://scripts/NorthTerrain.gd")
const NorthCoast = preload("res://scripts/NorthCoastTerrain.gd")
const South = preload("res://scripts/SouthTerrain.gd")
const VISIT_SECONDS := 180.0
const JOURNEY_SECONDS := 600.0
const RETRY_SECONDS := 90.0
const WALK_SPEED := 3.5
const BOARD_RANGE := 260.0
const VISIT_RADIUS := 140.0
const MIN_LAND_TRIP := 420.0
const CRUISE_SPEED := 18.0
const CLIMB_AND_LAND_SECONDS := 90.0
# The stick controller actually cruises at ~18 m/s and descends at ~2.2 m/s.
# Keep the original margin for short hops and budget longer legs by distance.
const CLIMB_TIMEOUT := 55.0
const CRUISE_TIMEOUT := 160.0
const CRUISE_MARGIN := 30.0
const DESCEND_TIMEOUT := 80.0

# Search origins, not guaranteed landing points. The three rocky islands have
# narrow clearings near the west shore rather than at their central peaks.
const ISLAND_CLEARINGS := [
	Coast.CAY, Coast.SALT_ISLAND + Vector3(0, 0, 8), Vector3(692, 0, -275),
	Vector3(1448, 0, 179), Vector3(1973, 0, -111),
]
const NORTH_GATES := [
	Vector3(-110,0,-636), Vector3(-178,0,-780), Vector3(-248,0,-900),
	Vector3(-360,0,-1015), Vector3(-442,0,-1138),
] + North.Pass.AIR_GATES
var _road := Road.new()

static func fleet(world: Node) -> Dictionary:
	var aircraft = world.get("helicopters") if is_instance_valid(world) else null
	return aircraft if aircraft is Dictionary else {}

func _available(heli, id: int) -> bool:
	return is_instance_valid(heli) and heli.bot_operable() \
		and heli.occupant in [0, id] and heli.reserved_by in [0, id] \
		and heli._crew_count() == 0 and heli.pending_bot_restore.is_empty()

static func _trucks(world: Node) -> Dictionary:
	var vehicles = world.get("ground_vehicles") if is_instance_valid(world) else null
	return vehicles if vehicles is Dictionary else {}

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

# Budget both flight legs and the double exertion of walking to the pad.
# Never bar a stranded survivor from flying off an island for lack of supplies.
func _outbound_cost(b: Dictionary, pad: Vector3, goal: Vector3) -> float:
	if not goal.is_finite() or Navigation.island_at(pad) != 0:
		return 0.0
	var landing := West.helipad_near(goal)
	if not landing.is_finite():
		landing = North.helipad_near(goal)
	if not landing.is_finite():
		landing = South.Roads.landing_for(goal)
	var island := Navigation.island_at(goal)
	if island > Coast.INNER.size():
		landing = Coast.Supplies.pad(island-1-Coast.INNER.size())
	var walk := pad.distance_to(b.proxy.global_position)
	if landing.is_finite():
		walk += 2.0 * landing.distance_to(goal)
	var site := landing if landing.is_finite() else goal
	return 2.0 * (CLIMB_AND_LAND_SECONDS + _air_distance(pad,site,_north_air_route(pad,site)) / CRUISE_SPEED \
		+ walk / WALK_SPEED)

func _unsafe_reason(manager, b: Dictionary, visiting := false, cost := 0.0) -> String:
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
	var st: SurvivalStats = b.get("vstats")
	var reserve := Interruptions.thirst_vital_line(b) + 5.0
	var water := reserve
	var food := Interruptions.hunger_vital_line(b) + 5.0
	if visiting and st != null:
		var trip: Dictionary = b["_flight_journey"]
		var site: Vector3 = trip.site
		var home: Vector3 = trip.get("home_pad",trip.home)
		cost = float(trip.cost)*.55 if trip.has("road") else \
			CLIMB_AND_LAND_SECONDS + _air_distance(site,home,_north_air_route(site,home)) / CRUISE_SPEED
		cost += 2.0 * site.distance_to(b.proxy.global_position) / WALK_SPEED
	if st != null:
		water += cost * st.thirst_decay
		food += cost * st.hunger_decay * .5
	var body := float(b.get("thirst", 100))
	if body < water:
		# Horizonte can cost more than a full thirst bar. Cover the outward
		# leg and reserve in the body; only real drinks can cover the rest.
		if body < reserve + (water-reserve)*.5 or body + manager._bot_carried_water_value(b.proxy) < water:
			return "body_water_low"
	if float(b.get("hunger", 100)) < food:
		return "hunger_low"
	if st != null:
		if st.sleep < maxf(30.0, 14.0 + cost * st.sleep_decay):
			return "sleep_low"
		# Sitting still during cruise can cool a dry pilot below the departure
		# margin. Ashore, walking warms them; the real freezing alert still wins.
		if st.body_temperature < 36.0 and (not visiting or st.wetness > .12):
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
	if not goal.is_finite():
		return "invalid_goal"
	if b.has("_flight_journey"):
		return ""
	var here := Navigation.island_at(b.proxy.global_position)
	var there := Navigation.island_at(goal)
	if here < 0 or there < 0:
		return "invalid_island"
	if here == there:
		return ""
	return _departure_reason(manager, b, here, {}, goal)

func expedition_pad(manager, b: Dictionary) -> Vector3:
	if b.has("_flight_journey") or Navigation.island_at(b.proxy.global_position) != 0:
		return Vector3.INF
	var departure := {}
	if not _departure_reason(manager, b, 0, departure).is_empty():
		return Vector3.INF
	return departure.heli.global_position

func can_reach_from_pad(manager, b: Dictionary, pad: Vector3, goal: Vector3) -> bool:
	return pad.is_finite() and _saves_time(b.proxy.global_position, pad, goal) \
		and _unsafe_reason(manager, b, false, _outbound_cost(b, pad, goal)).is_empty()

func _departure_reason(manager, b: Dictionary, here: int, departure: Dictionary, goal := Vector3.INF) -> String:
	if b.has("_boat_journey") or b.has("_trip_water") or Interruptions.active_water_leg(b.get("_trip_water_leg", {})):
		return "boat_committed"
	var aircraft := fleet(manager.world)
	if aircraft.is_empty():
		return "no_helicopter"
	var cur: Vector3 = b.proxy.global_position
	var rejection := "heli_elsewhere"
	var best := INF
	for heli in aircraft.values():
		if not is_instance_valid(heli):
			continue
		var distance := cur.distance_squared_to(heli.global_position)
		if distance > BOARD_RANGE * BOARD_RANGE:
			if rejection == "heli_elsewhere":
				rejection = "heli_too_far"
			continue
		if Navigation.island_at(heli.global_position) != here:
			continue
		if not _available(heli, int(b.bot_id)):
			rejection = "heli_unavailable"
			continue
		if not heli.landed:
			rejection = "heli_airborne"
			continue
		var flight_time := 180.0
		if goal.is_finite():
			flight_time += 2.0*_air_distance(heli.global_position,goal,_north_air_route(heli.global_position,goal))/CRUISE_SPEED
		var fuel_needed := flight_time*.48
		if heli is Airstrip.Cessna:
			if not Airstrip.connects(heli.global_position,goal):
				continue
			fuel_needed = Airstrip.MIN_FUEL
		if heli.fuel < fuel_needed and not heli.at_depot():
			rejection = "fuel"
			continue
		if distance < best:
			best = distance
			departure["heli"] = heli
	if best == INF:
		return rejection
	if int(b.get("team_leader_id", 0)) != 0 or bool(b.get("sleeping", false)):
		return "team_or_sleeping"
	if b.has("_water_escape") or b.get("_act") == "water_escape":
		return "water_escape"
	if Time.get_ticks_msec() < int(b.get("_flight_retry_until", 0)):
		return "retry_cooldown"
	return _unsafe_reason(manager, b, false, _outbound_cost(b, departure.heli.global_position, goal))

func _saves_time(cur: Vector3, pad: Vector3, goal: Vector3) -> bool:
	# Mixed walking/jogging versus the walk to the door, spin-up, climb,
	# descent, final approach on foot and the actual cruise (not top speed).
	return _air_time(cur, pad, goal) < cur.distance_to(goal) / 4.0

func _air_time(cur: Vector3, pad: Vector3, goal: Vector3) -> float:
	var flight := _air_distance(pad,goal,_north_air_route(pad,goal))
	return cur.distance_to(pad) / WALK_SPEED + 70.0 + flight / CRUISE_SPEED

func _cancel(manager, b: Dictionary, heli) -> void:
	if not b.has("_flight_journey"):
		return
	var id := int(b.bot_id)
	if is_instance_valid(heli):
		# Both exit paths release the pilot's reservation themselves.
		if heli.occupant != id:
			heli.release_reservation(id)
		elif not heli.landed or not heli.try_exit(id):
			if is_instance_valid(heli):
				heli._return_to_parking()
	b["pos"] = b.proxy.global_position
	b.erase("_flight_journey")
	b["_flight_retry_until"] = Time.get_ticks_msec() + int(RETRY_SECONDS * 1000)
	b["path"] = []
	b["path_timer"] = 0.0
	manager._stop_bot_motion(b)

# Rings are scanned once per destination cell and cached briefly: each probe
# is a handful of physics raycasts against the real world.
func _landing_site(heli, b: Dictionary, goal: Vector3, returning := false) -> Vector3:
	var cache: Dictionary = b.get("_flight_site_cache", {})
	var island := Navigation.island_at(goal)
	var center := goal
	if not returning and island > 0:
		center = Coast.Supplies.pad(island-1-Coast.INNER.size()) if island > Coast.INNER.size() else ISLAND_CLEARINGS[island-1]
	elif not returning and South.Roads.landing_for(goal).is_finite():
		center = South.Roads.landing_for(goal)
	elif not returning and West.contains(goal):
		var apron := West.helipad_near(goal)
		if apron.is_finite():
			center = apron
	elif not returning and North.contains(goal):
		var north_apron := North.helipad_near(goal)
		if north_apron.is_finite():
			center = north_apron
	elif heli.world.has_method("_get_ground_height"):
		# The POI can be the top of a tower, beyond the ground probe's reach.
		center.y = heli.world._get_ground_height(center)
	var approach: Vector3 = center - heli.global_position
	var yaw := atan2(-approach.x, -approach.z) if approach.length() > 25.0 else float(heli.rotation.y)
	var key := "%s:%d:%d:%d:%d" % [heli.boat_id, island, int(goal.x / 12.0), int(goal.z / 12.0), int(returning)]
	var now_ms := Time.get_ticks_msec()
	var cached: Dictionary = cache.get(key, {})
	if not cached.is_empty() and now_ms < int(cached.get("until", 0)):
		var point: Vector3 = cached.get("site", Vector3.INF)
		if not point.is_finite() or heli._pad_valid(point, yaw):
			return point
	var site: Vector3 = heli.scan_landing(center, 42.0, yaw, true)
	if not site.is_finite() and island > 0 and center != goal:
		site = heli.scan_landing(goal, 42.0, yaw, true)
	if site.is_finite() and Navigation.island_at(site) != island:
		site = Vector3.INF
	cache[key] = {"until": now_ms + 60000, "site": site}
	b["_flight_site_cache"] = cache
	return site

func _north_gate(p: Vector3) -> int:
	# Approach from the nearest open end, never diagonally over the rim.
	p.y = 0
	if not North.contains(p):
		return 0 if p.distance_squared_to(NORTH_GATES.front()) < p.distance_squared_to(NORTH_GATES.back()) else NORTH_GATES.size()-1
	var nearest := 0
	var best := INF
	for i in NORTH_GATES.size():
		var gate: Vector3 = NORTH_GATES[i]
		var distance := Vector2(p.x-gate.x,p.z-gate.z).length_squared()
		if distance < best:
			nearest = i
			best = distance
	return nearest

func _north_air_route(origin: Vector3, site: Vector3) -> Array:
	if not North.contains(origin) and not North.contains(site):
		return []
	const High = North.Pass.High
	var from_high := North.helipad_near(origin) == High.LANDING
	var to_high := North.helipad_near(site) == High.LANDING
	if from_high != to_high:
		# The northern rim exceeds the autopilot's 150 m cruise altitude.
		var base := site if from_high else origin
		var gates := _pass_gates(base,High.WEST[0])
		gates.append_array(High.WEST)
		gates.append_array(High.RIDGE.slice(High.RIDGE.find(High.WEST_FORK)+1,High.RIDGE.find(High.LANDING)))
		if from_high:
			gates.reverse()
		return gates
	return _pass_gates(origin,site)

func _pass_gates(origin: Vector3, site: Vector3) -> Array:
	var first := _north_gate(origin)
	var last := _north_gate(site)
	var step := signi(last-first)
	var route := []
	if step == 0:
		return route
	for i in range(first,last+step,step):
		var gate: Vector3 = NORTH_GATES[i]
		if Vector2(origin.x-gate.x,origin.z-gate.z).length() > 24 and Vector2(site.x-gate.x,site.z-gate.z).length() > 24:
			route.append(gate)
	return route

func _air_distance(origin: Vector3, site: Vector3, gates: Array) -> float:
	var length := 0.0
	for gate: Vector3 in gates:
		length += origin.distance_to(gate)
		origin = gate
	return length+origin.distance_to(site)

func _measure_cruise_point(heli, probe: Vector3) -> float:
	# The northern rim rises beyond the vertical reach of the ordinary probe.
	# Use the exact baked survey there; physics still covers the old massif,
	# roofs and every non-surveyed part of the route.
	var north_terrain = heli.world.get("north_terrain") if is_instance_valid(heli.world) else null
	if north_terrain != null and North.contains(probe):
		return north_terrain.height(probe.x, probe.z)
	if NorthCoast.contains(probe) and is_instance_valid(heli.world) and heli.world.get("north_coast_terrain") != null:
		return heli.world.north_coast_terrain.height(probe.x,probe.z)
	return heli._probe_ground(probe)

func _cruise_altitude(heli, origin: Vector3, site: Vector3, air_route: Array = []) -> float:
	if minf(origin.x, site.x) < GameConst.WEST_SEAM or minf(origin.z,site.z) <= GameConst.MOUNTAIN_NORTH \
			or maxf(origin.z,site.z) >= GameConst.MOUNTAIN_SOUTH or maxf(origin.x,site.x) > 2250:
		# Four intervals miss entire ridges on a 4 km flight. Start above
		# the crests so a high ridge cannot be above the ground probe.
		var high := maxf(origin.y, site.y)
		var waypoints := [origin]
		waypoints.append_array(air_route)
		waypoints.append(site)
		for leg in range(waypoints.size()-1):
			var a: Vector3 = waypoints[leg]
			var b: Vector3 = waypoints[leg+1]
			var steps := maxi(1,ceili(a.distance_to(b) / 20.0))
			for i in range(1, steps+1):
				var probe := a.lerp(b, float(i) / steps)
				probe.y = maxf(60.0, high)
				high = maxf(high, _measure_cruise_point(heli, probe))
		return clampf(high + 62.0, 82.0, 150.0)
	var peak := -INF
	for t in [0.0, .25, .5, .75, 1.0]:
		peak = maxf(peak, heli._probe_ground(origin.lerp(site, t)))
	if peak == -INF:
		peak = 0.0
	return clampf(peak + 62.0, 82.0, 150.0)

func _away_from_base(trip: Dictionary, heli) -> bool:
	# Two mainland pads share island 0. A restored first flight may already
	# have a planned site, but the aircraft is still parked at its home pad.
	return trip.has("site") and heli.global_position.distance_to(trip.get("home_pad", trip.home)) > 3.0

func _begin_leg(b: Dictionary, heli) -> bool:
	var trip: Dictionary = b["_flight_journey"]
	if trip.has("road"):
		return Road.begin(heli,trip)
	var goal: Vector3 = trip.get("home_pad", trip.home) if bool(trip.returning) else trip.destination
	if heli is Airstrip.Cessna:
		return Airstrip.begin(heli,trip,goal)
	var site := _landing_site(heli, b, goal, trip.returning)
	if site == Vector3.INF:
		_note_rejection(b, "landing_none", {"goal": goal, "island": Navigation.island_at(goal), "phase": "plan"})
		if trip.returning or not _away_from_base(trip, heli):
			return false
		# A new destination picked during a visit can lack a safe landing.
		# Keep the return leg instead of leaving the pilot at the last stop.
		_next_leg(trip,trip.home)
		site = _landing_site(heli,b,trip.get("home_pad",trip.home),true)
		if not site.is_finite():
			return false
	trip["site"] = site
	trip["air_route"] = _north_air_route(heli.global_position, site)
	trip["cruise_alt"] = _cruise_altitude(heli, heli.global_position, site, trip.air_route)
	var air_distance := _air_distance(heli.global_position,site,trip.air_route)
	trip["cruise_timeout"] = maxf(CRUISE_TIMEOUT, air_distance / CRUISE_SPEED + CRUISE_MARGIN)
	trip["stage"] = "climb"
	trip["stage_age"] = 0.0
	trip.erase("diverted")
	return true

func _next_leg(trip: Dictionary, goal: Vector3) -> void:
	trip["returning"] = Navigation.island_at(goal) == Navigation.island_at(trip.home)
	trip["destination"] = trip.home if trip.returning else goal
	trip["stage"] = "board"
	trip["stage_age"] = 0.0
	trip["land_retries"] = 0
	trip.erase("approach")

# Get through the perimeter before steering around tents. A short route around
# a nearby tent can otherwise override the longer grid route to the real gate.
func _gate_approach(heli, cur: Vector3) -> Array:
	var pad: Vector3 = heli.global_position
	var gate := Vector3.INF
	var outward := Vector3.ZERO
	var path := []
	var world = heli.world
	if world.has_method("_inside_city_base") and world._inside_city_base(pad, 0):
		if not world._inside_city_base(cur, 0):
			gate = world._city_gate
			var yaw := deg_to_rad(world.CITY_TENT_YAW)
			outward = Vector3.BACK.rotated(Vector3.UP, yaw)
			var local: Vector3 = (cur - world._city_tent_pos).rotated(Vector3.UP, -yaw)
			var outer: Rect2 = world.CITY_BASE_BOUNDS.grow(4.0)
			if local.z < outer.end.y and (local.x < outer.position.x or local.x > outer.end.x):
				var x := clampf(local.x, outer.position.x, outer.end.x)
				path.append(world._city_tent_pos + Vector3(x, 0, outer.end.y).rotated(Vector3.UP, yaw))
	elif HighMountainZone._inside_military_base_compound(Vector2(pad.x, pad.z), 0):
		if not HighMountainZone._inside_military_base_compound(Vector2(cur.x, cur.z), 0):
			outward = Vector3.BACK.rotated(Vector3.UP, deg_to_rad(HighMountainZone.BASE_YAW_DEG))
			gate = HighMountainZone.BASE_ORIGIN + outward * HighMountainZone.BASE_BOUNDS.end.y
	elif Navigation.island_at(pad) > 0:
		for base in Coast.Military.sites():
			var half := Vector2(base.half_x, base.half_z)
			var bounds := Rect2(Vector2(base.origin.x, base.origin.z) - half, half * 2.0)
			if not bounds.has_point(Vector2(pad.x, pad.z)) or bounds.has_point(Vector2(cur.x, cur.z)):
				continue
			if base.id == "cay_base":
				outward = Vector3.LEFT if cur.x < base.origin.x else Vector3.RIGHT
				gate = base.origin + outward * half.x
				# Stay outside the long wall until past its corner. Otherwise
				# the facade router aims for a tent on the other side.
				if absf(cur.z - gate.z) >= half.y and absf(cur.x - base.origin.x) < half.x:
					var corner := gate + outward * 4.0
					corner.z += signf(cur.z - gate.z) * (half.y + 4.0)
					corner.y = Coast.EastCoastDepth.ground_height(corner)
					path.append(corner)
			else:
				outward = Vector3.BACK
				gate = base.origin + outward * half.y
				# Salt has no rear gate. Round the nearer end of the north
				# wall before following the outside of the camp to the south.
				if cur.z < bounds.end.y:
					var outer := bounds.grow(4.0)
					var side_x := outer.position.x if cur.x < base.origin.x else outer.end.x
					if cur.z < bounds.position.y and absf(cur.x - base.origin.x) < half.x:
						var rear := Vector3(side_x, 0, outer.position.y)
						rear.y = Coast.EastCoastDepth.ground_height(rear)
						path.append(rear)
					var front := Vector3(side_x, 0, outer.end.y)
					front.y = Coast.EastCoastDepth.ground_height(front)
					path.append(front)
			break
	if not gate.is_finite():
		return []
	if cur.distance_to(gate) >= 2.2:
		path.append(gate + outward * 4.0)
	path.append(gate - outward * 4.0)
	return path

func _boarding_point(heli, cur: Vector3, trip: Dictionary) -> Vector3:
	if not trip.has("approach"):
		trip["approach"] = _gate_approach(heli, cur)
	var approach: Array = trip.approach
	while not approach.is_empty() and cur.distance_to(approach[0]) < 1.5:
		approach.pop_front()
	if not approach.is_empty():
		return approach[0]
	var nearest := Vector3.INF
	# The rear exits are at the very edge of the cockpit interaction radius.
	# A walking step can stop just outside it when approaching from the tail.
	for door in heli._exit_spots.slice(0,2):
		var point: Vector3 = heli.to_global(door)
		if cur.distance_squared_to(point) < cur.distance_squared_to(nearest):
			nearest = point
	return nearest

func expedition_cars(manager, b: Dictionary, cur: Vector3) -> Array:
	if b.has("_flight_journey") or b.has("_boat_journey") or b.has("_trip_water") \
			or Interruptions.active_water_leg(b.get("_trip_water_leg", {})) \
			or b.get("team_leader_id",0) != 0 or b.get("sleeping",false) or b.has("_water_escape") \
			or Time.get_ticks_msec() < int(b.get("_flight_retry_until",0)):
		return []
	var cars := []
	for truck in _trucks(manager.world).values():
		if not is_instance_valid(truck) or cur.distance_squared_to(truck.global_position) > Road.BOARD_RANGE * Road.BOARD_RANGE:
			continue
		if _available(truck,b.bot_id) and truck.landed and truck.occupant == 0:
			cars.append(truck)
	cars.sort_custom(func(a, other):
		return cur.distance_squared_to(a.global_position) < cur.distance_squared_to(other.global_position))
	return cars

# A nearly empty car should not hide a viable one in the next bay. Preview
# the first feasible trip without reserving anything; compare all at departure.
func drive_saving(manager, b: Dictionary, cars: Array, goal: Vector3) -> float:
	var cur: Vector3 = b.proxy.global_position
	if cur.distance_squared_to(goal) < Road.MIN_TRIP * Road.MIN_TRIP:
		return 0.0
	for truck in cars:
		var plan := _road.plan(truck,cur,goal)
		if not plan.is_empty() and _unsafe_reason(manager,b,false,plan.cost).is_empty():
			return plan.saving
	return 0.0

func _plan_drive(manager, b: Dictionary, cur: Vector3, goal: Vector3, report: Dictionary = {}) -> Dictionary:
	var best := {}
	for truck in expedition_cars(manager,b,cur):
		var option := {"vehicle_id":truck.boat_id,"reason":"no_road",
			"fuel":snappedf(truck.fuel,.1),"to_car_m":roundi(cur.distance_to(truck.global_position))}
		var plan := _road.plan(truck,cur,goal,option)
		if not plan.is_empty() and plan.time >= best.get("time",INF):
			continue
		if not plan.is_empty():
			option.reason = _unsafe_reason(manager,b,false,plan.cost)
			if option.reason.is_empty() and not manager._bot_can_expedition(b):
				option.reason = "not_ready"
		if not option.reason.is_empty():
			if report.is_empty():
				report.merge(option)
			continue
		plan.aircraft_id = truck.boat_id
		plan.home_pad = truck.global_position
		option.reason = "selected"
		report.clear()
		report.merge(option)
		best = plan
	return best

func travel(manager, b: Dictionary, goal: Vector3, delta: float) -> bool:
	# The walk-to-the-door leg re-enters the movement funnel: the guard must
	# win before the active journey, or the funnel and the tick recurse.
	if bool(b.get("_boat_ground_leg", false)) or b.has("_boat_journey") or not goal.is_finite():
		return false
	var trip: Dictionary = b.get("_flight_journey", {})
	if not trip.is_empty():
		if str(trip.stage) == "ashore":
			# A mainland visit shares island id 0 with home. Walk local errands
			# but recover the aircraft before setting off across the map again.
			var here := Navigation.island_at(b.proxy.global_position)
			var there := Navigation.island_at(goal)
			if there < 0:
				return false
			if there == here:
				# A descent is still a local visit to the mine. Measure from
				# its only entrance, not straight through the mountain.
				var destination := North.Pass.MOUTH if North.Pass.inside_gallery(goal) else goal
				if here != 0 or destination.distance_to(trip.site) <= VISIT_RADIUS or destination==trip.destination:
					return false
				_next_leg(trip, trip.home)
			elif trip.has("road") or trip.aircraft_id == Airstrip.Cessna.ID:
				_next_leg(trip, trip.home)
			else:
				_next_leg(trip, goal)
		return tick(manager, b, delta)
	var cur: Vector3 = b.proxy.global_position
	var here := Navigation.island_at(cur)
	var there := Navigation.island_at(goal)
	if here < 0 or there < 0:
		return false
	# Never divert combat, rescue, gathering or a short walk to an aircraft.
	var mainland := here == 0 and there == 0
	if here == there and (not mainland or b.get("_act") != "explore" or b.get("explore_target") != goal \
			or cur.distance_squared_to(goal) < Road.MIN_TRIP * Road.MIN_TRIP):
		return false
	var report := {}
	var drive := _plan_drive(manager,b,cur,goal,report) if mainland else {}
	if not report.is_empty():
		report.goal = goal
		b["_road_decision"] = report
	if drive.is_empty() and mainland and cur.distance_squared_to(goal) < MIN_LAND_TRIP * MIN_LAND_TRIP:
		return false
	var departure := {}
	var refusal := _departure_reason(manager, b, here, departure, goal)
	if not drive.is_empty() and (not refusal.is_empty() or drive.time < _air_time(cur,departure.heli.global_position,goal)):
		drive.merge({"home":cur,"destination":goal,"stage":"board","stage_age":0.0,
			"elapsed":0.0,"returning":false,"ashore_seconds":0.0})
		b["_flight_journey"] = drive
		return tick(manager,b,delta)
	if not drive.is_empty():
		report.reason = "air_faster"
	if not refusal.is_empty():
		if not mainland or refusal not in ["no_helicopter", "heli_elsewhere", "heli_too_far"]:
			_note_rejection(b, refusal, {"goal": goal, "island": there, "phase": "departure"})
		return false
	# Pick once. Walking past another aircraft, flying over it or changing
	# islands during a visit must never transfer the reservation or controls.
	var heli = departure.heli
	if mainland and (not _saves_time(cur, heli.global_position, goal) or not manager._bot_can_expedition(b)):
		return false
	b["_flight_journey"] = {"aircraft_id": heli.boat_id, "home": b.proxy.global_position, "home_pad": heli.global_position,
		"destination": goal,
		"stage": "board", "stage_age": 0.0, "elapsed": 0.0,
		"returning": false, "ashore_seconds": 0.0, "land_retries": 0}
	return tick(manager, b, delta)

## The apron is outside the yard. Finish the approach after survival and
## combat checks, before optional errands can send the pilot back across the map.
func approach_yard(manager, b: Dictionary, delta: float) -> bool:
	var trip: Dictionary = b.get("_flight_journey", {})
	if trip.get("stage") != "ashore" or trip.get("visited", false):
		return false
	var goal: Vector3 = trip.destination
	if (not trip.has("road") and trip.aircraft_id != Airstrip.Cessna.ID and not West.helipad_near(goal).is_finite() and not North.helipad_near(goal).is_finite() \
			and not South.Roads.landing_for(goal).is_finite()) or manager._is_goal_blacklisted(b, goal):
		return false
	var here: Vector3 = b.proxy.global_position
	if here.distance_to(goal) < 3.0 and manager._at_exploration_level(here, goal):
		manager._mark_poi_visited(b, goal)
		trip["visited"] = true
		b.explore_target = Vector3.INF
		return false
	b._act = "explore"
	manager._move_bot_towards(b, goal, WALK_SPEED, delta, "walk")
	return true

func tick(manager, b: Dictionary, delta: float) -> bool:
	var trip: Dictionary = b.get("_flight_journey", {})
	if trip.is_empty():
		return false
	var driving := trip.has("road")
	var vehicles := _trucks(manager.world) if driving else fleet(manager.world)
	var heli = vehicles.get(trip.get("aircraft_id", ""))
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
	if stage == "ashore":
		trip["ashore_seconds"] = float(trip.get("ashore_seconds", 0.0)) + delta
		if not _unsafe_reason(manager, b, true).is_empty() or float(trip.ashore_seconds) >= VISIT_SECONDS or float(trip.elapsed) >= JOURNEY_SECONDS:
			_next_leg(trip, trip.home)
			return true
		return false
	if stage == "board":
		# A player can take the car or use its fuel before the bot is close
		# enough to reserve it. Never start a stale outbound trip.
		if driving and not trip.returning and heli.fuel < trip.cost * Road.FUEL_PER_SECOND and not heli.at_depot():
			_cancel(manager,b,heli)
			return false
		if not bool(trip.returning) and not _unsafe_reason(manager, b, false,
				float(trip.cost) if driving else _outbound_cost(b, heli.global_position, trip.destination)).is_empty():
			# Reject the unsafe onward flight, not the return from a visit.
			if not _away_from_base(trip, heli):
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
		b["_act"] = "board_" + heli.boat_id.get_slice("_",0) if driving else "board_heli"
		if b.proxy.global_position.distance_to(heli.global_position) < 30.0 and heli.reserved_by == 0 \
				and not heli.reserve_for_bot(int(b.bot_id)):
			_cancel(manager, b, heli)
			return false
		if not heli.can_board_from(b.proxy.global_position):
			var point := _boarding_point(heli, b.proxy.global_position, trip)
			b["_boat_ground_leg"] = true
			manager._move_bot_towards(b, point, WALK_SPEED, delta, "walk")
			b.erase("_boat_ground_leg")
			return true
		b["held_item"] = ""
		b.proxy.set_meta("saved_held_item", "")
		if not heli.try_board(int(b.bot_id)):
			_cancel(manager, b, heli)
		elif heli.at_depot() and heli.fuel < heli.fuel_capacity*.8:
			heli.service(int(b.bot_id),"fuel")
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
	if driving:
		b["_act"] = "drive_" + heli.boat_id.get_slice("_",0) + ("_return" if trip.returning else "")
		if stage == "drive":
			if float(trip.stopped) >= 6.0 or float(trip.stage_age) > float(trip.cost)+30.0:
				heli.accept_input(int(b.bot_id),Road.BRAKE)
				if heli.landed:
					_cancel(manager,b,heli)
			else:
				Road.drive(heli,trip,delta)
			return true
	else:
		b["_act"] = "fly_return" if bool(trip.returning) else "fly_heli"
	if heli is Airstrip.Cessna and stage != "park":
		if not Airstrip.fly(heli,trip,delta):
			_note_rejection(b,"runway_blocked",{"phase":stage})
			_cancel(manager,b,heli)
		elif stage == "takeoff" and trip.stage == "cruise":
			manager._ai_stat_inc(b,"flight_departures")
		return true
	if stage == "climb":
		var target := Vector3(heli.global_position.x, float(trip.cruise_alt), heli.global_position.z)
		heli.accept_input(int(b.bot_id), heli.autopilot_input(target, false))
		if heli.global_position.y >= float(trip.cruise_alt) - 2.5:
			manager._ai_stat_inc(b, "flight_departures")
			trip["stage"] = "cruise"
			trip["stage_age"] = 0.0
		elif float(trip.stage_age) > CLIMB_TIMEOUT:
			_note_rejection(b, "climb_timeout", {"phase": "climb"})
			_abort_leg(manager, b, heli)
		return true
	if stage == "cruise":
		var site: Vector3 = trip.site
		var air_route: Array = trip.get("air_route", [])
		while not air_route.is_empty():
			var gate: Vector3 = air_route.front()
			if Vector2(heli.global_position.x-gate.x,heli.global_position.z-gate.z).length() >= 24.0:
				break
			air_route.pop_front()
		var horizontal := site if air_route.is_empty() else air_route.front()
		var target := Vector3(horizontal.x, float(trip.cruise_alt), horizontal.z)
		heli.accept_input(int(b.bot_id), heli.autopilot_input(target, false))
		var flat := Vector2(heli.global_position.x - site.x, heli.global_position.z - site.z).length()
		if flat < 9.0:
			# A pad can change hands while the pilot is crossing the valley.
			if not heli._pad_valid(site, heli.rotation.y):
				var alternative: Vector3 = heli.scan_landing(site, 42.0, heli.rotation.y, true)
				if trip.get("diverted", false) or not alternative.is_finite() or Navigation.island_at(alternative) != Navigation.island_at(site):
					_note_rejection(b, "landing_occupied", {"phase":"cruise", "goal":site})
					_abort_leg(manager, b, heli)
					return true
				trip.site = alternative
				trip["diverted"] = true
				return true
			trip["stage"] = "descend"
			trip["stage_age"] = 0.0
		elif float(trip.stage_age) > float(trip.get("cruise_timeout", CRUISE_TIMEOUT)):
			_note_rejection(b, "cruise_timeout", {"phase": "cruise", "goal": site})
			_abort_leg(manager, b, heli)
		return true
	if stage == "descend" or stage == "park":
		var site: Vector3 = trip.site
		# Aim below the pad: the proportional loop would otherwise hold a
		# hover a hand above the skids and never let the touchdown trigger.
		if not heli is Airstrip.Cessna:
			heli.accept_input(int(b.bot_id), Road.BRAKE if driving else heli.autopilot_input(site - Vector3.UP * 1.2, true))
		if heli.landed:
			heli.accept_input(int(b.bot_id), Vector4.ZERO)
			heli.try_exit(int(b.bot_id),trip.destination if driving and not trip.returning else Vector3.INF)
			if heli.occupant == 0:
				b["pos"] = b.proxy.global_position
				b["path"] = []
				b["path_timer"] = 0.0
				b["sense_t"] = 0.0
				if bool(trip.returning):
					manager._ai_stat_inc(b, "drive_returns" if driving else "flight_returns")
					b.erase("_flight_journey")
					if Navigation.island_at(b.pos) == 0:
						b["_flight_retry_until"] = Time.get_ticks_msec() + int(RETRY_SECONDS * 1000)
					b["explore_target"] = Vector3.INF
					manager._stop_bot_motion(b)
				else:
					var island := Navigation.island_at(b.pos)
					manager._ai_stat_inc(b, "drive_arrivals" if driving else ("flight_island_landings" if island > 0 else "flight_mainland_landings"))
					manager.record_bot_event(int(b.bot_id), "drive_arrival" if driving else "flight_landing", heli.boat_id, str(island), b.pos)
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
	var b: Dictionary = manager.bots.get(heli.reserved_by, {})
	# A walk-off frees the seat for players. Save the visiting survivor with
	# the parked craft without granting a new reservation on restart.
	if heli.reserved_by == 0 and heli.occupant == 0 and heli.landed and heli._crew_count() == 0:
		for visitor in manager.bots.values():
			var trip: Dictionary = visitor.get("_flight_journey", {})
			if trip.get("aircraft_id") == heli.boat_id and trip.get("stage") in ["ashore", "board"]:
				b = visitor
				break
	if b.is_empty():
		return ""
	if b.get("_flight_journey", {}).get("aircraft_id", "") != heli.boat_id or bool(b.proxy.get_meta("proxy_dead", false)):
		return ""
	var fields: Dictionary = {}
	for key in ["health", "hunger", "thirst", "sick_timer", "clothing", "clothing_colors", "held_item",
		"backpack", "shelter_id", "shelter_pos", "camp_spot", "explore_target"]:
		if b.has(key):
			fields[key] = b[key]
	var metas: Dictionary = {}
	for key: StringName in b.proxy.get_meta_list():
		if str(key).begins_with("saved_"):
			metas[key] = b.proxy.get_meta(key)
	return var_to_str({"id": int(b.bot_id), "pos": b.proxy.global_position, "fields": fields,
		"stats": b.vstats.to_dict(), "metas": metas, "gun_ammo": b.proxy.get_meta("bot_gun_ammo", {}),
		"trip": b["_flight_journey"], "aboard": heli.occupant == int(b.bot_id), "reserved": heli.reserved_by != 0,
		"rider": heli.rider_save_state(int(b.bot_id))})

func restore_pending(manager) -> void:
	for heli in fleet(manager.world).values()+_trucks(manager.world).values():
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
	if trip.get("aircraft_id", heli.boat_id) != heli.boat_id or heli.road_vehicle != trip.has("road"):
		return
	if not (trip.get("home") is Vector3 and trip.home.is_finite() and trip.get("destination") is Vector3 \
			and trip.destination.is_finite()) or not trip.has("returning"):
		return
	if heli.road_vehicle:
		if not trip.road is PackedVector2Array or trip.road.size() < 3 \
				or trip.get("stage") not in ["board","drive","park","ashore"] \
				or (trip.stage in ["drive","park"] and not data.get("aboard",false)) \
				or (trip.stage in ["park","ashore"] and not (trip.get("site") is Vector3 and trip.site.is_finite())) \
				or not is_finite(float(trip.get("cost",INF))) or trip.cost <= 0:
			return
		for p: Vector2 in trip.road:
			if not p.is_finite():
				return
		if trip.stage == "drive":
			var index := int(trip.get("next",-1))
			if index < 0 or index >= trip.road.size() or index == (trip.road.size()-1 if trip.returning else 0) \
					or not trip.has("reverse") or not trip.has("stopped") or heli.occupant != 0:
				return
			if trip.has("turn"):
				var turn = trip.turn
				if not turn is Dictionary or turn.get("gear") not in [-1.0,1.0] or turn.get("side") not in [-1.0,1.0] \
						or not is_finite(float(turn.get("yaw",INF))) or int(turn.get("arc",0)) not in range(1,Road.TURN_ARCS+1):
					return
	elif heli is Airstrip.Cessna:
		if trip.get("stage") not in ["board","taxi","takeoff","cruise","final","rollout","park","ashore"]:
			return
	elif trip.get("stage") not in ["board","climb","cruise","descend","ashore"]:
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
		if not heli.road_vehicle and (trip.get("stage") not in ["descend","park"] or heli.global_position.distance_to(trip.get("site", Vector3.INF)) > 3.0):
			trip["stage"] = "board"
		trip["stage_age"] = 0.0
	else:
		b.proxy.global_position = data.pos
	b["_flight_journey"] = trip
	b["pos"] = b.proxy.global_position
	b.proxy.set_meta("saved_pos", b.pos)
	if aboard or bool(data.get("reserved", true)):
		heli.reserved_by = int(b.bot_id)
	manager._publish_bot_to_net_players(b)
	heli._broadcast(true)
