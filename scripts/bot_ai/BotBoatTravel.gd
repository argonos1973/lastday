extends RefCounted
## Server-owned transport. Land decisions still belong to SurvivorBotManager.
const Coast=preload("res://scripts/EastCoast.gd")
const Navigation=preload("res://scripts/bot_ai/BotCoastNavigation.gd")
const Interruptions=preload("res://scripts/bot_ai/BotInterruptionManager.gd")
const River = preload("res://scripts/bot_ai/BotRiverPassage.gd")
const Trawler = preload("res://scripts/bot_ai/BotTrawlerTravel.gd")
const VISIT_SECONDS:=180.0
const JOURNEY_SECONDS:=600.0
const RETRY_SECONDS:=90.0
const WALK_SPEED:=3.5
var navigation:=Navigation.new()
var _landing_cache: Dictionary={}

func _pos_array(pos: Vector3) -> Array:
	return [snappedf(pos.x,0.1),snappedf(pos.y,0.1),snappedf(pos.z,0.1)]

func _note_rejection(b: Dictionary, reason: String, details: Dictionary={}) -> void:
	if reason.is_empty() or b.is_empty():
		return
	var now_ms:=Time.get_ticks_msec()
	var key:=reason+"|"+str(details.get("island",""))+"|"+str(details.get("boat",""))+"|"+str(details.get("phase",""))
	if str(b.get("_boat_reject_key",""))==key and now_ms-int(b.get("_boat_reject_ms",0))<5000:
		return
	b["_boat_reject_key"]=key
	b["_boat_reject_ms"]=now_ms
	var entry:={"t":float(now_ms)/1000.0,"reason":reason,
		"thirst":snappedf(float(b.get("thirst",0.0)),0.1),
		"hunger":snappedf(float(b.get("hunger",0.0)),0.1),
		"health":snappedf(float(b.get("health",0.0)),0.1)}
	for k in details.keys():
		var v=details[k]
		entry[k]=_pos_array(v) if v is Vector3 else v
	var log: Array = b.get("_boat_rejections",[])
	log.append(entry)
	while log.size()>12:
		log.pop_front()
	b["_boat_rejections"]=log
	b["_boat_last_rejection"]=entry.duplicate(true)

func _boat(manager, id: String):
	if id == "lake":
		return manager.world.get("lake_rowboat")
	var boats = manager.world.get("east_boats")
	if boats is Dictionary and boats.has(id):
		return boats[id]
	return manager.world.get("east_rowboat") if id == "east" else null

func _sea_boats(manager) -> Array:
	var result: Array = []
	var boats = manager.world.get("east_boats")
	if boats is Dictionary:
		for boat in boats.values():
			if is_instance_valid(boat):
				result.append(boat)
	if result.is_empty() and is_instance_valid(manager.world.get("east_rowboat")):
		result.append(manager.world.east_rowboat)
	return result

func _available(boat, id: int) -> bool:
	return is_instance_valid(boat) and not boat.destroyed and not boat.has_meta("towed_by_large") and boat.occupant in [0,id] and boat.reserved_by in [0,id] \
		and (not boat.has_method("rider_pose") or boat._crew_count() == 0)

## A sailing passage budgets for beating to windward, not just hull speed.
func _passage_speed(boat) -> float:
	return boat.passage_speed_estimate() if is_instance_valid(boat) and boat.has_method("passage_speed_estimate") else 3.2

# Nearest free sea boat on this bot's side: beach moorings give several
# candidates, so pick the closest that still has a valid shore exit.
func _pick_boat(manager, b: Dictionary, destination := 0, assume_prepared := false, trace = null):
	var here := Navigation.island_at(b.proxy.global_position)
	var best = null
	var best_dist := INF
	var carried: float = manager._bot_carried_water_value(b.proxy)
	var hydration := float(b.get("thirst", 100)) + carried
	if assume_prepared:
		hydration = 100.0 + carried + 45.0 * _empty_bottles(b.proxy)
	for boat in _sea_boats(manager):
		var boat_id := str(boat.boat_id)
		if boat_id == "eastfish":
			continue # The trawler needs a quay, not an island beach.
		if boat.global_position.x < Coast.BOUNDS.position.x:
			continue # Vessels up the river are not sea departures.
		if not _available(boat, int(b.bot_id)):
			if trace is Array: trace.append({"boat":boat_id,"reason":"unavailable"})
			continue
		if here == 0 and destination > 0 and hydration < _trip_hydration_needed(b, boat, destination) \
				and (not assume_prepared or not _prepared_water_source(manager,b,boat,destination,hydration).is_finite()):
			if trace is Array: trace.append({"boat":boat_id,"reason":"hydration_budget",
				"need":snappedf(_trip_hydration_needed(b, boat, destination),0.1),
				"hydration":snappedf(hydration,0.1)})
			continue
		var d: float = b.proxy.global_position.distance_squared_to(boat.global_position)
		if d>=best_dist:
			if trace is Array: trace.append({"boat":boat_id,"reason":"farther"})
			continue
		var exit: Dictionary = boat.find_exit_position()
		if exit.is_empty() or Navigation.island_at(exit.position) != here:
			if trace is Array: trace.append({"boat":boat_id,"reason":"no_same_land_exit"})
			continue
		best_dist = d
		best = boat
	return best

func _thirst_limit(manager, b: Dictionary) -> float:
	var thirst_limit:=maxf(45,Interruptions.thirst_vital_line(b)+10)
	var trip: Dictionary=b.get("_boat_journey",{})
	if not trip.is_empty() and not manager._bot_has_drink(b.proxy):
		# Leave enough water in the body for the crossing and a freshwater
		# approach on land, even after the carried bottle has been consumed.
		var vessel = _boat(manager, str(trip.boat_id))
		var crossing: float=b.proxy.global_position.distance_to(trip.home_boat)*1.25/_passage_speed(vessel)
		thirst_limit=maxf(thirst_limit,35+(crossing+60)*.2)
	return thirst_limit

func _unsafe_reason(manager, b: Dictionary, skip_thirst:=false, feasibility:=false) -> String:
	if manager._is_world_night():
		return "night"
	if manager._is_pre_night():
		return "pre_night"
	if manager._bot_under_immediate_threat(b):
		return "threat"
	if manager._bot_is_freezing(b):
		return "freezing"
	if feasibility:
		return ""
	var st: SurvivalStats=b.get("vstats")
	if float(b.get("health",100))<65:
		return "health_low"
	if not skip_thirst and float(b.get("thirst",100))<_thirst_limit(manager,b):
		return "return_water_low"
	if float(b.get("hunger",100))<maxf(40,Interruptions.hunger_vital_line(b)+8):
		return "hunger_low"
	if st!=null:
		if st.sleep<38:
			return "sleep_low"
		if st.body_temperature<36.0:
			return "cold"
		if st.bleeding>0:
			return "bleeding"
	return ""

func _unsafe(manager, b: Dictionary, skip_thirst:=false) -> bool:
	return not _unsafe_reason(manager,b,skip_thirst).is_empty()

# Fillable empties riding in the pack: only the plastic bottle is refillable
# at a shore for certain, so canteens and drinks already full do not count.
func _empty_bottles(proxy) -> int:
	var total:=0
	for it in proxy.get_meta("saved_inventory",[]):
		if it is Dictionary and str(it.get("name",""))=="Botella de plastico":
			total+=int(it.get("quantity",1))
	return total

# assume_prepared evaluates admission as it will stand after a preparation
# drink (full body, every empty bottle topped up) instead of right now. The
# POI picker uses it to judge whether an island is reachable at all; the
# departure itself always runs the strict numbers.
func can_visit(manager, b: Dictionary, goal: Vector3, assume_prepared:=false) -> bool:
	var reason:=_can_visit_reason(manager,b,goal,assume_prepared)
	if not reason.is_empty():
		_note_rejection(b,reason,{"goal":goal,"assume_prepared":assume_prepared,
			"island":Navigation.island_at(goal)})
	return reason.is_empty()

func _can_visit_reason(manager, b: Dictionary, goal: Vector3, assume_prepared:=false) -> String:
	var cur: Vector3=b.proxy.global_position
	var here:=Navigation.island_at(cur)
	var there:=Navigation.island_at(goal)
	if here==there:
		return ""
	if b.has("_flight_journey"):
		return "flight_committed"
	var trip: Dictionary=b.get("_boat_journey",{})
	if there!=0 or trip.is_empty():
		var safety:=_unsafe_reason(manager,b,assume_prepared,assume_prepared)
		if not safety.is_empty():
			return safety
	var pick_trace: Array=[]
	var boat = _boat(manager,str(trip.boat_id)) if not trip.is_empty() else _pick_boat(manager,b,there,assume_prepared,pick_trace)
	if not _available(boat,int(b.bot_id)):
		for rejected in pick_trace:
			if str((rejected as Dictionary).get("reason",""))=="hydration_budget":
				return "hydration_budget"
		return "boat_unavailable"
	if there==0 and b.has("_boat_journey"):
		return ""
	if Time.get_ticks_msec()<int(b.get("_boat_retry_until",0)):
		return "retry_cooldown"
	if int(b.get("team_leader_id",0))!=0 or bool(b.get("sleeping",false)):
		return "team_or_sleeping"
	# Reserve enough hydration for both legs before choosing an island.
	# The budget counts the body plus the water actually carried: an empty
	# container adds nothing and a single sip no longer waives the check —
	# every crossing must close its numbers before departure instead of
	# turning back thirsty in the middle of the sea. The return guard keeps
	# checking the actual position and thirst throughout the visit.
	var thirst_now:=float(b.get("thirst",100))
	var carried: float=manager._bot_carried_water_value(b.proxy)
	var hydration:=thirst_now+carried
	if assume_prepared:
		hydration=100.0+carried+45.0*_empty_bottles(b.proxy)
	if here==0 and hydration<_trip_hydration_needed(b,boat,there) \
			and (not assume_prepared or not _prepared_water_source(manager,b,boat,there,hydration).is_finite()):
		return "hydration_budget"
	var exit: Dictionary=boat.find_exit_position()
	if exit.is_empty() or Navigation.island_at(exit.position)!=here:
		return "no_same_land_exit"
	if assume_prepared:
		return ""
	if thirst_now+carried<maxf(60,Interruptions.thirst_vital_line(b)+15):
		return "carried_water_low"
	if thirst_now<Interruptions.thirst_vital_line(b)+5.0:
		return "body_water_low"
	if float(b.get("hunger",100))<maxf(50,Interruptions.hunger_vital_line(b)+10):
		return "hunger_low_departure"
	return ""

func _deferrable_refusal(reason: String) -> bool:
	return ["night","pre_night","threat","freezing","health_low","hunger_low","sleep_low","cold","bleeding","team_or_sleeping","hunger_low_departure"].has(reason)

# Total hydration (body + carried water) a departure must budget for a round
# trip: berth walk, both sea legs, a scouting stop and the freshwater return.
func _trip_hydration_needed(b: Dictionary, boat, island: int, origin:=Vector3.INF) -> float:
	var start: Vector3 = origin if origin.is_finite() else b.proxy.global_position
	# The POI picker caches admission per island: use its centre for every
	# destination on it, including the walk inland after docking.
	var crossing: float=boat.global_position.distance_to(Coast.ISLANDS[island-1])/_passage_speed(boat)
	# A short scouting stop, a minute to reach fresh water on return and the
	# same 35-point reserve used by _unsafe. Long visits need carried drinks.
	return _water_walk_budget(start,boat.global_position)+(crossing*2.0+10.0+60.0)*.2

func _water_walk_budget(from: Vector3, to: Vector3) -> float:
	return 35.0+from.distance_to(to)/WALK_SPEED*.2

## Split an inland expedition at a real mainland refill near its berth.
## Both the approach and the subsequent sea round trip must fit the reserve.
func _prepared_water_source(manager, b: Dictionary, boat, island: int, hydration: float) -> Vector3:
	if hydration<_trip_hydration_needed(b,boat,island,boat.global_position):
		return Vector3.INF
	var water: Vector3=manager._nearest_water_pos(boat.global_position,b)
	if not water.is_finite() or Navigation.island_at(water)!=Navigation.island_at(b.proxy.global_position):
		return Vector3.INF
	if hydration<_water_walk_budget(b.proxy.global_position,water) \
			or hydration<_trip_hydration_needed(b,boat,island,water):
		return Vector3.INF
	return water

# Strict admission failed for a mainland bot aiming at an island. When the
# prepared numbers can close (the only deficit is drinkable water), send the
# bot to fill up instead of dropping the destination: the existing trip-water
# leg walks it to the source, where the drink action refills every bottle and
# leaves the body full — after which the strict check passes on its own.
# Bound retries for each island. A failed water source must not prevent a
# later expedition to another island, or a fresh attempt after its cooldown.
func _prepare_for_crossing(manager, b: Dictionary, goal: Vector3) -> bool:
	if not can_visit(manager,b,goal,true):
		return false
	var island:=Navigation.island_at(goal)
	var boat=_pick_boat(manager,b,island,true)
	var carried: float=manager._bot_carried_water_value(b.proxy)
	var prepared:=100.0+carried+45.0*_empty_bottles(b.proxy)
	var water:=Vector3.INF
	if prepared<_trip_hydration_needed(b,boat,island):
		water=_prepared_water_source(manager,b,boat,island,prepared)
		# A depleted explorer drinks locally before undertaking the longer walk.
		if water.is_finite() and float(b.get("thirst",0.0))+carried<_water_walk_budget(b.proxy.global_position,water):
			water=Vector3.INF
	return _start_boat_water_prep(manager,b,island,water)

func _start_boat_water_prep(manager, b: Dictionary, route_key: int, water:=Vector3.INF) -> bool:
	var now := Time.get_ticks_msec()
	var leg: Dictionary=b.get("_trip_water_leg",{})
	if not leg.is_empty() and now <= int(leg.get("until",now)) and str(leg.get("done",""))=="" and not bool(leg.get("failed",false)):
		return bool(leg.get("boat_prep",false))
	var retries: Dictionary = b.get("_boat_water_retries", {})
	var attempt: Dictionary = retries.get(route_key, {})
	var count := int(attempt.get("count", 0)) if now < int(attempt.get("until", 0)) else 0
	if count >= 2:
		return false
	var wp: Vector3=water if water.is_finite() else manager._nearest_water_pos(b.proxy.global_position,b)
	if wp==Vector3.INF:
		return false
	var walk_seconds: float=b.proxy.global_position.distance_to(wp)/WALK_SPEED
	var deadline := now + int(maxf(300.0,walk_seconds+60.0)*1000.0)
	b["_trip_water_leg"]={"pos":wp,"until":deadline,"boat_prep":true}
	retries[route_key] = {"count":count + 1,"until":deadline + int(RETRY_SECONDS * 1000)}
	b["_boat_water_retries"] = retries
	return true

func _food_seconds(manager, b: Dictionary) -> float:
	var stats: SurvivalStats = b.vstats
	var food := float(b.hunger)-Interruptions.hunger_vital_line(b)
	var saved := SurvivalStats.satiated_seconds(stats.stomach,stats.stomach_rate)
	for item in b.proxy.get_meta("saved_inventory",[]):
		if not item is Dictionary or not manager._bot_edible_item(item):
			continue
		var count := float(item.get("quantity",1))
		if str(item.name).ends_with(" abierta"):
			count *= clampf(float(item.get("durability",100))/float(item.get("max_durability",100)),0,1)
		var meal := SurvivalStats.food_digestion(item.name)
		food += count * float(item.get("use_value",18.0))
		saved += count * SurvivalStats.satiated_seconds(meal.bulk,meal.rate)
	return food / stats.hunger_decay + saved

func _water_needed(b: Dictionary, seconds: float) -> float:
	# Walking and rowing both cost twice the idle rate. Allow for sweat.
	return Interruptions.thirst_vital_line(b) + seconds * b.vstats.thirst_decay * 2.2

func _provisioned(manager, b: Dictionary, origin: int, dest: int, walk: float, hydration: float) -> bool:
	var terrain = manager.world.get("west_terrain")
	if terrain == null or manager.world.get("west_lock") == null or b.get("vstats") == null:
		return false
	var river := navigation.river
	river.prepare(terrain)
	# Only a reusable bottle contributes to later legs. A canteen or a
	# single disposable drink can still help on the initial walk and row.
	var capacity: float = 100.0 + 45.0 * (_empty_bottles(b.proxy) + manager._bot_item_count(b.proxy,"Botella de agua llena"))
	var total := walk + River.shore(dest).distance_to(River.DOCKS.get(dest,River.shore(dest))) / WALK_SPEED
	var port := origin
	while port != dest:
		var next := River.next_call(port,dest)
		var seconds := river.leg_seconds(port,next)
		total += seconds
		# No fresh water on the beach. Budget the return to the lake too.
		if next == River.BEACH:
			seconds *= 2.0
		var available := hydration if port == origin else capacity
		if available < _water_needed(b,seconds + (walk if port == origin else 0.0)) \
				or capacity < _water_needed(b,seconds):
			return false
		port = next
	return _food_seconds(manager,b) >= total*2.0

# Ordinary walking, recovery and unavailable boats keep their ground route.
func _river_boat(manager, b: Dictionary, port: int, assume_prepared := false, dest := 0):
	if manager.world == null or port == 0 or b.has("_boat_journey") or b.has("_flight_journey") or bool(b.get("sleeping", false)) \
			or int(b.get("team_leader_id", 0)) != 0 or Time.get_ticks_msec() < int(b.get("_boat_retry_until", 0)):
		return null
	var lake = manager.world.get("lake_rowboat")
	# Older scenarios may have a lake and a beach without a connecting river.
	if not is_instance_valid(lake) or not River.exists_in(manager.world) or _unsafe(manager, b, assume_prepared):
		return null
	var hydration: float = manager._bot_carried_water_value(b.proxy)
	hydration += 100.0 + 45.0 * _empty_bottles(b.proxy) if assume_prepared else float(b.get("thirst",100))
	var candidates: Array = [lake]
	candidates.append_array(_sea_boats(manager))
	var chosen = null
	var best := INF
	for boat in candidates:
		if not _available(boat, int(b.bot_id)) or boat.has_method("autopilot_input") \
				or River.port_near(boat.global_position, River.ACCESS_RADIUS) != port:
			continue
		var d: float = b.proxy.global_position.distance_to(boat.global_position)
		if d >= best or boat.find_exit_position().is_empty():
			continue
		if River.DOCKS.has(port) or River.DOCKS.has(dest):
			if not _provisioned(manager,b,port,dest,d/WALK_SPEED,hydration):
				continue
		else:
			var seconds := d / WALK_SPEED + 2.0 * navigation.river.crossing_distance() / _passage_speed(boat)
			if hydration < 35.0 + (seconds + 70.0) * .2:
				continue
		chosen = boat
		best = d
	return chosen

func river_destination(manager, b: Dictionary) -> int:
	var port := River.port_near(b.proxy.global_position, River.ACCESS_RADIUS)
	if port == 0:
		return 0
	if manager.world.get("west_terrain") != null:
		var options := River.PORTS.duplicate()
		if River.PORTS.find(port) < River.PORTS.size()/2:
			options.reverse()
		for dest: int in options:
			if dest != port and not manager._is_pos_already_visited(b,River.shore(dest)) \
					and _river_boat(manager,b,port,true,dest) != null:
				return dest
		return 0
	if _river_boat(manager,b,port,true) == null:
		return 0
	return River.BEACH if port == River.LAKE else River.LAKE

func _river_travel(manager, b: Dictionary, goal: Vector3, delta: float) -> bool:
	var trip: Dictionary = b.get("_boat_journey", {})
	if not trip.is_empty():
		if str(trip.get("mode", "")) == "river" and str(trip.stage) == "ashore" \
				and goal.distance_to(trip.destination) > River.ACCESS_RADIUS:
			_return(trip, false)
			return tick(manager, b, delta)
		return false
	if str(b.get("_act", "")) != "explore":
		return false
	var dest := River.port_near(goal, 2.0)
	if dest == 0:
		return false
	var origin := River.port_near(b.proxy.global_position, River.ACCESS_RADIUS)
	if origin == 0 or origin == dest:
		return false
	var boat = _river_boat(manager, b, origin, false, dest)
	if boat == null:
		if _river_boat(manager, b, origin, true,dest) != null and _start_boat_water_prep(manager, b, -dest):
			var leg: Dictionary = b["_trip_water_leg"]
			leg["river_origin"] = origin
			leg["river_goal"] = goal
			manager._stop_bot_motion(b)
			return true
		return false
	_start_river_journey(b, boat, origin, dest, goal)
	return tick(manager, b, delta)

# A detour to freshwater can take a bot outside the berth's ordinary
# discovery radius. Recheck the original port upon refill, before the
# actor walks towards the opposite coast or a different landing.
func resume_river_after_refill(manager, b: Dictionary, leg: Dictionary) -> void:
	var goal: Vector3 = leg.river_goal
	var dest := River.port_near(goal,2.0)
	var boat = _river_boat(manager, b, int(leg.river_origin),false,dest)
	if is_instance_valid(boat):
		_start_river_journey(b, boat, leg.river_origin, dest, goal)

func _start_river_journey(b: Dictionary, boat, origin: int, dest: int, goal: Vector3) -> void:
	(b.get("_boat_water_retries", {}) as Dictionary).erase(-dest)
	b["_boat_journey"] = {"boat_id": str(boat.boat_id), "home": boat.find_exit_position().position,
			"home_boat": boat.global_position, "home_yaw": boat.rotation.y, "mode":"river", "river_port":dest,
			"elapsed":0.0, "destination":goal, "stage":"approach", "returning":false, "safety_return":false}
	if River.DOCKS.has(origin) or River.DOCKS.has(dest):
		b._boat_journey.merge({"river_origin":origin,"at_port":origin})

func travel(manager, b: Dictionary, goal: Vector3, delta: float) -> bool:
	if bool(b.get("_boat_ground_leg",false)):
		return false
	var current: Dictionary = b.get("_boat_journey", {})
	if str(current.get("mode", "")) == "river":
		return _river_travel(manager, b, goal, delta)
	var here:=Navigation.island_at(b.proxy.global_position)
	var there:=Navigation.island_at(goal)
	if here==there:
		return _river_travel(manager, b, goal, delta)
	var refusal:=_can_visit_reason(manager,b,goal)
	if not refusal.is_empty():
		_note_rejection(b,refusal,{"goal":goal,"island":there,"phase":"departure"})
		# Water deficits start a refill leg. Recoverable safety refusals keep
		# the expedition pending while the survival loop handles them.
		if here==0 and there>0 and refusal in ["hydration_budget","carried_water_low","body_water_low","return_water_low"] \
				and _prepare_for_crossing(manager,b,goal):
			manager._stop_bot_motion(b)
			return true
		manager._stop_bot_motion(b)
		if _deferrable_refusal(refusal):
			return true
		b["explore_target"]=Vector3.INF
		return true
	var trip: Dictionary=b.get("_boat_journey",{})
	var boat = _boat(manager,str(trip.boat_id)) if not trip.is_empty() else _pick_boat(manager,b,there)
	if not is_instance_valid(boat):
		return false
	if trip.is_empty():
		var home: Vector3 = b.proxy.global_position
		var home_boat: Vector3 = boat.global_position
		var home_yaw: float = boat.rotation.y
		if here > 0 and there == 0:
			# A survivor may lose the outbound reservation while ashore.
			# Its current island berth cannot become the mainland destination.
			home_boat = boat.mooring
			home_yaw = PI * .5
			var exit: Dictionary = boat.find_exit_at(home_boat, home_yaw) if boat.has_method("autopilot_input") else boat.find_exit_at(home_boat)
			if exit.is_empty() or Navigation.island_at(exit.position) != 0:
				_note_rejection(b, "home_berth_unavailable", {"boat": str(boat.boat_id)})
				manager._stop_bot_motion(b)
				return true
			home = exit.position
		trip={"boat_id":str(boat.boat_id),"home":home,"home_boat":home_boat,
			"home_yaw":home_yaw,"elapsed":0.0,"mode":"visit"}
		b["_boat_journey"]=trip
		var water_retries: Dictionary = b.get("_boat_water_retries", {})
		water_retries.erase(there)
	trip["destination"]=goal
	trip["stage"]="approach"
	trip["returning"]=there==0
	trip["safety_return"]=false
	trip["ashore_seconds"]=0.0
	return tick(manager,b,delta)

func try_fishing_trip(manager, b: Dictionary) -> bool:
	if b.has("_boat_journey") or b.has("_flight_journey") \
		or Time.get_ticks_msec()<int(b.get("_boat_retry_until",0)) or int(b.get("team_leader_id",0))!=0:
		return false
	var ship = _boat(manager, "eastfish")
	var nearby: bool = _available(ship, int(b.bot_id)) and b.proxy.global_position.distance_to(ship.global_position) <= Trawler.APPROACH
	var has_rod: bool = manager._bot_has_fishing_rod(b.proxy)
	if (not nearby and not has_rod) or _unsafe(manager,b):
		return false
	if nearby and float(b.get("thirst",100)) + manager._bot_carried_water_value(b.proxy) \
			>= _water_walk_budget(b.proxy.global_position,ship.global_position) + (Trawler.ABOARD_SECONDS + 60.0)*.2:
		var trip := Trawler.plan(manager, b, ship, has_rod)
		if not trip.is_empty():
			b["_boat_journey"] = trip
			return true
	if not has_rod:
		return false
	var candidates: Array = [_boat(manager, "lake")]
	candidates.append_array(_sea_boats(manager))
	for boat in candidates:
		if is_instance_valid(boat) and boat.has_method("autopilot_input"):
			continue
		if not _available(boat,int(b.bot_id)) or b.proxy.global_position.distance_to(boat.global_position)>35:
			continue
		var exit: Dictionary=boat.find_exit_position()
		if exit.is_empty() or Navigation.island_at(exit.position)!=Navigation.island_at(b.proxy.global_position):
			continue
		var direction: Vector3=(boat.lake_center-boat.global_position).normalized() if boat.boat_id=="lake" else Vector3.RIGHT
		var spot: Vector3=boat.global_position+direction*14
		if not boat.contains_hull_at(spot,boat.rotation.y):
			continue
		b["_boat_journey"]={"boat_id":str(boat.boat_id),"home":exit.position,"home_boat":boat.global_position,
			"home_yaw":boat.rotation.y,"destination":spot,"mode":"fish","stage":"approach",
			"returning":false,"elapsed":0.0}
		return true
	return false

func fishing_shore(manager, b: Dictionary) -> Vector3:
	var cur: Vector3=b.proxy.global_position
	if not Coast.BOUNDS.grow(25).has_point(Vector2(cur.x,cur.z)):
		return Vector3.INF
	var cached: Dictionary=b.get("_sea_fishing_spot",{})
	if not cached.is_empty() and cur.distance_to(cached.origin)<12 \
		and not manager._is_goal_blacklisted(b,cached.pos):
		return cached.pos
	var best:=Vector3.INF
	var distance:=INF
	for radius in [0.0,4.0,8.0,16.0,28.0,44.0]:
		for i in 16:
			var p: Vector3=cur+Vector3.RIGHT.rotated(Vector3.UP,TAU*i/16)*radius
			p.y=manager._ground_y(p.x,p.z)
			if p.y<Coast.WATER_Y or p.y>Coast.WATER_Y+1.3 or manager._is_pos_blocked(p) \
				or Navigation.island_at(p)!=Navigation.island_at(cur) or manager._is_goal_blacklisted(b,p):
				continue
			for j in 8:
				var wet:=p+Vector3.RIGHT.rotated(Vector3.UP,TAU*j/8)*5
				if Coast.BOUNDS.has_point(Vector2(wet.x,wet.z)) and manager.world.get_sea_depth_at(wet)>.5:
					var d:=cur.distance_squared_to(p)
					if d<distance:
						distance=d
						best=p
					break
		if best!=Vector3.INF:
			break
	b["_sea_fishing_spot"]={"origin":cur,"pos":best}
	return best

func _pier_lane_z(boat_id: String) -> float:
	# La lancha y Aurora amarran al costado sur del muelle; Esperanza, al norte.
	return 695.8 if boat_id in ["east", "eastlarge"] else 684.5

func _walk(manager, b: Dictionary, goal: Vector3, delta: float) -> void:
	b["_boat_ground_leg"]=true
	manager._move_bot_towards(b,goal,WALK_SPEED,delta,"walk")
	b.erase("_boat_ground_leg")

func _landing(boat, goal: Vector3, island: int) -> Dictionary:
	var centre: Vector3 = Coast.ISLANDS[island-1] if island >= 1 and island <= Coast.ISLANDS.size() else goal
	var bp: Vector3=boat.global_position
	var key:="%s:%d:%d:%d:%d:%d" % [str(boat.boat_id),island,int(goal.x/8.0),int(goal.z/8.0),int(bp.x/4.0),int(bp.z/4.0)]
	var now_ms:=Time.get_ticks_msec()
	var cached: Dictionary=_landing_cache.get(key,{})
	if not cached.is_empty() and now_ms<int(cached.get("until",0)):
		return (cached.get("value",{}) as Dictionary).duplicate(true)
	var best: Dictionary={}
	var best_score:=INF
	for i in 40:
		var outward:=Vector3.RIGHT.rotated(Vector3.UP,TAU*i/40)
		var yaw:=atan2(-outward.x,-outward.z)
		for r in range(170,20,-1):
			var p:=centre+outward*r
			p.y=Coast.MOORING.y
			var depth:=Coast.EastCoastDepth.depth(p)
			if depth<.32 or depth>1.8 or not boat.contains_hull_at(p,yaw):
				continue
			var exit: Dictionary=boat.find_exit_at(p, yaw) if boat.has_method("autopilot_input") else boat.find_exit_at(p)
			if exit.is_empty() or Navigation.island_at(exit.position)!=island:
				continue
			var score: float=boat.global_position.distance_to(p)+exit.position.distance_to(goal)*.2
			if boat.has_method("autopilot_input"):
				score+=maxf(0.0,1.0-depth)*30.0
			if score<best_score:
				# The broad transom can ground on a shelf that clears the bow.
				# Keep a two-way channel from each new cove to turning depth.
				if island > Coast.INNER.size() and not _clear_channel(boat,p,outward,yaw):
					continue
				best_score=score
				best={"boat":p,"shore":exit.position,"approach":p+outward*12}
			break
	if _landing_cache.size()>64:
		_landing_cache.clear()
	_landing_cache[key]={"until":now_ms+20000,"value":best.duplicate(true)}
	return best

func _clear_channel(boat, p: Vector3, outward: Vector3, yaw: float) -> bool:
	for step in range(0,13,2):
		var here := p+outward*step
		if not boat.contains_hull_at(here,yaw) or not boat.contains_hull_at(here,yaw+PI):
			return false
	return true

# The first 12 m from the launch still lie alongside the cruiser. Follow
# the channel to a sea-grid node outside both hulls before changing heading.
func _launch_channel(boat, berth: Vector3) -> Vector3:
	if boat.boat_id != "east" or berth.distance_to(Coast.MOORING) > 1.5:
		return Vector3.INF
	var gate := Vector3(540, Coast.MOORING.y, 700)
	var heading := atan2(gate.x - berth.x, gate.z - berth.z)
	var steps := ceili(berth.distance_to(gate) / 2.0)
	for step in range(steps + 1):
		if not boat.contains_hull_at(berth.lerp(gate, float(step) / steps), heading):
			return Vector3.INF
	return gate

func _plan(boat, trip: Dictionary, b: Dictionary={}) -> bool:
	var landing: Dictionary={}
	if bool(trip.returning):
		var p: Vector3=trip.home_boat
		var yaw: float=trip.home_yaw
		var channel := _launch_channel(boat, p)
		if channel.is_finite():
			landing={"boat":p,"shore":trip.home,"approach":channel}
		elif boat.has_method("docking_route"):
			landing = boat.docking_route(p, trip.home)
		else:
			# A boat can dock stern-first; its saved heading alone does
			# not identify the side of the berth with open water.
			var approach:=Vector3.INF
			var best_depth:=-INF
			for sign_ in [1.0,-1.0]:
				var candidate: Vector3=p+Vector3(sin(yaw),0,cos(yaw))*14*sign_
				var clear:=true
				for step in range(1,6):
					if not boat.contains_hull_at(p.lerp(candidate,step/5.0),yaw):
						clear=false
						break
				var depth: float=Coast.EastCoastDepth.depth(candidate) if str(boat.boat_id).begins_with("east") else -candidate.distance_to(boat.lake_center)
				if clear and depth>best_depth:
					best_depth=depth
					approach=candidate
			if not approach.is_finite():
				_note_rejection(b,"return_approach_none",{"boat":str(boat.boat_id),"island":Navigation.island_at(trip.destination)})
				return false
			landing={"boat":p,"shore":trip.home,"approach":approach}
	elif str(trip.mode) == "river":
		landing = River.landing(boat, int(trip.river_port))
	elif str(trip.mode)=="fish":
		landing={"boat":trip.destination,"approach":trip.destination}
	else:
		landing=_landing(boat,trip.destination,Navigation.island_at(trip.destination))
	if landing.is_empty():
		_note_rejection(b,"landing_none",{"boat":str(boat.boat_id),"island":Navigation.island_at(trip.destination),
			"goal":trip.destination,"returning":bool(trip.returning)})
		return false
	var path: Array=[]
	if str(boat.boat_id).begins_with("east") or str(trip.mode) == "river":
		var departure: Vector3=boat.global_position
		var channel := _launch_channel(boat, departure)
		if channel.is_finite():
			departure = channel
		elif boat.has_method("departure_waypoint"):
			departure = boat.departure_waypoint()
			if not departure.is_finite():
				_note_rejection(b,"departure_none",{"boat":str(boat.boat_id),"island":Navigation.island_at(trip.destination),
					"pos":boat.global_position,"returning":bool(trip.returning)})
				return false
		elif str(trip.mode) != "river" or not boat.find_exit_position().is_empty():
			# A returning rowboat may face shore. Check the whole departure
			# corridor and prefer deeper water rather than taking the first
			# endpoint that fits; that could send it back into the pier.
			var best_depth := -INF
			for sign_ in [1.0,-1.0]:
				var candidate: Vector3=boat.global_position+boat.global_basis.z*12*sign_
				var clear := true
				for step in range(1,7):
					if not boat.contains_hull_at(boat.global_position.lerp(candidate,step/6.0),boat.rotation.y):
						clear = false
						break
				var depth: float = Coast.EastCoastDepth.depth(candidate) if str(boat.boat_id).begins_with("east") else -candidate.distance_to(boat.lake_center)
				if clear and depth > best_depth:
					departure=candidate
					best_depth=depth
		var nav_req: Vector2 = boat.nav_requirements() if boat.has_method("nav_requirements") else Vector2(.32, 3.2)
		path=navigation.sea_path(departure,landing.approach,nav_req.x,nav_req.y)
		if path.is_empty():
			_note_rejection(b,"sea_path_empty",{"boat":str(boat.boat_id),"island":Navigation.island_at(trip.destination),
				"pos":departure,"goal":landing.approach,"returning":bool(trip.returning)})
			return false
		path.push_front(departure)
		path.append(landing.approach)
	path.append(landing.boat)
	trip["landing"]=landing
	trip["path"]=path
	trip["path_index"]=0
	trip["stage"]="row"
	trip["stalled"]=0.0
	trip["last_boat_pos"]=boat.global_position
	trip["last_boat_yaw"]=boat.rotation.y
	return true

func _return(trip: Dictionary, safety:=true) -> void:
	trip["returning"]=true
	trip["safety_return"]=safety
	trip["destination"]=trip.home
	trip["stage"]="approach"
	trip.erase("path")

func _cancel(manager, b: Dictionary, boat) -> void:
	if is_instance_valid(boat):
		boat.release_reservation(int(b.bot_id))
	b.erase("_boat_journey")
	b.erase("_fish_state")
	b["_boat_retry_until"]=Time.get_ticks_msec()+int(RETRY_SECONDS*1000)
	b["explore_target"]=Vector3.INF
	b["path"]=[]
	b["path_timer"]=0.0
	manager._stop_bot_motion(b)

func vessel_lost(manager, boat_id: String) -> void:
	# Include the survivor still walking to a berth, before they reserve it.
	for b: Dictionary in manager.bots.values():
		if b.get("_boat_journey", {}).get("boat_id", "") == boat_id:
			_cancel(manager, b, null)
			b.pos = b.proxy.global_position

func _river_stop(manager, b: Dictionary, trip: Dictionary, delta: float) -> bool:
	var stats: SurvivalStats = b.vstats
	var pos: Vector3 = b.proxy.global_position
	var port: int = trip.at_port
	var night: bool = manager._is_world_night()
	# An interruption on land leaves the reservation and the exact leg intact.
	if b.sleeping or manager._bot_under_immediate_threat(b) or manager._bot_is_freezing(b) \
			or stats.bleeding > 0 or stats.body_temperature > GameConst.BOT_HEAT_ALERT_TEMP:
		return false
	if port != River.BEACH and (not trip.get("refilled",false) or b.thirst < 55):
		if not manager.world._is_near_river(pos,3.2):
			_walk(manager,b,trip.landing.shore,delta)
			return true
		b._act = "drink"
		if manager._drink_at_source(b,delta,night):
			trip.refilled = true
		return true
	if b.hunger < Interruptions.hunger_vital_line(b) and not manager._bot_has_edible_food(b.proxy):
		return false
	if not trip.returning and port == trip.river_port and not night:
		if pos.distance_to(trip.destination) > 2.0:
			b._act = "explore"
			_walk(manager,b,trip.destination,delta)
			return true
		manager._mark_poi_visited(b,pos)
		trip.returning = true
		b.explore_target = trip.home
	var dest: int = trip.river_origin if trip.returning else trip.river_port
	var river := navigation.river
	river.prepare(manager.world.west_terrain)
	var next := River.next_call(port,dest)
	var seconds := river.leg_seconds(port,next) + pos.distance_to(trip.landing.shore)/WALK_SPEED
	trip.rest_sleep = minf(55.0,14.0+seconds*stats.sleep_decay)
	if night or manager._is_pre_night() or stats.sleep < trip.rest_sleep:
		manager._stop_bot_motion(b)
		b._act = "rest"
		if not manager._bot_try_start_sleep(b,night):
			b.sitting = true
			b.anim = "sit"
		return true
	var water: float = b.thirst+manager._bot_carried_water_value(b.proxy)
	if water < _water_needed(b,seconds) or b.health < 65:
		return false
	trip.erase("rest_sleep")
	trip.stage = "approach"
	b.sitting = false
	b.path = []
	b.path_timer = 0.0
	return true

func tick(manager, b: Dictionary, delta: float) -> bool:
	var trip: Dictionary=b.get("_boat_journey",{})
	if trip.is_empty():
		return false
	var boat=_boat(manager,str(trip.boat_id))
	if not _available(boat,int(b.bot_id)):
		_cancel(manager,b,boat)
		return false
	trip["elapsed"]=float(trip.get("elapsed",0.0))+delta
	var aboard: bool=boat.occupant==int(b.bot_id)
	var trawler := str(trip.get("mode","")) == "trawl"
	if trawler and not aboard and (trip.stage != "approach" or not boat.anchored \
			or boat.global_position.distance_to(trip.home_boat) > .2 or absf(angle_difference(boat.rotation.y, trip.home_yaw)) > .01):
		_cancel(manager,b,boat)
		return false
	if aboard and boat.has_method("bot_prepare_departure"):
		boat.bot_prepare_departure(int(b.bot_id))
	var staged := trip.has("river_origin")
	if staged and trip.stage == "stop":
		return _river_stop(manager,b,trip,delta)
	# At sea a poor reserve means turn home. Here the next dry bank is much
	# closer than home, and a lock will be closed behind the boat.
	var danger := not staged and _unsafe(manager,b)
	if str(trip.stage)=="dock_exit":
		var pos: Vector3=b.proxy.global_position
		if Navigation.island_at(pos) != 0 or (pos.x<500.4 and absf(pos.z-Coast.PIER.z)<2.5):
			_cancel(manager,b,boat)
			return false
		var lane_z: float = _pier_lane_z(str(trip.boat_id))
		var point: Vector3
		# A crosswind can put the skipper on the narrow tender landing.
		# Go through the rear door and down the front stairs, not across
		# the wall to the side gallery used on departure.
		if pos.x > 506.0 and absf(pos.z-Coast.PIER.z) < 4.0:
			if pos.x > 512.8:
				point=Vector3(512.6,0,686.3)
			elif pos.x > 510.0:
				point=Vector3(509,0,689.2)
			else:
				point=Vector3(505.4,0,689.2)
		elif pos.x>506.0:
			point=Vector3(505.4,0,lane_z)
		elif absf(pos.z-Coast.PIER.z)>.55:
			point=Vector3(505.3,0,Coast.PIER.z)
		else:
			point=Vector3(500.2,0,Coast.PIER.z)
		point.y=manager._ground_y(point.x,point.z,pos.y)
		_walk(manager,b,point,delta)
		return true
	if str(trip.stage)=="ashore":
		trip["ashore_seconds"]=float(trip.get("ashore_seconds",0.0))+delta
		if danger or float(trip.ashore_seconds)>=VISIT_SECONDS or float(trip.elapsed)>=JOURNEY_SECONDS:
			_return(trip,danger)
		else:
			return false
	if danger and not bool(trip.returning) and not (trawler and aboard):
		if not aboard and Navigation.island_at(b.proxy.global_position)==0:
			_cancel(manager,b,boat)
			return false
		_return(trip)
	if str(trip.stage)=="approach":
		if not aboard:
			if not staged and float(trip.elapsed)>JOURNEY_SECONDS and Navigation.island_at(b.proxy.global_position)==0:
				_cancel(manager,b,boat)
				return false
			if manager._bot_under_immediate_threat(b):
				return false
			if manager._bot_try_bleeding_firstaid(b,delta):
				b["_act"]="firstaid"
				return true
			var stats: SurvivalStats=b.get("vstats")
			if bool(b.get("sleeping", false)) or (stats!=null and (stats.body_temperature<35.5 or stats.sleep<=8.0)):
				return false
			var exit: Dictionary=boat.find_exit_position()
			if exit.is_empty():
				_cancel(manager,b,boat)
				return false
			if b.proxy.global_position.distance_to(boat.global_position)<30 and not boat.reserve_for_bot(int(b.bot_id)):
				_cancel(manager,b,boat)
				return false
			b["_act"]="board_boat"
			if not boat.can_board_from(b.proxy.global_position) or (trawler and not boat._boarding_clear(int(b.bot_id))):
				var point: Vector3=exit.position
				var pier_boat: bool = (boat.boat_id=="east" and boat.global_position.distance_to(Coast.MOORING)<20) \
					or (boat.boat_id=="eastsail" and boat.global_position.distance_to(Vector3(514.0,.065,680.0))<20) \
					or (boat.boat_id=="eastlarge" and boat.global_position.distance_to(Vector3(524.2,.065,694.2))<20)
				if pier_boat:
					# La caseta del embarcadero no es una superficie plana: los bots entran por
					# la rampa central y rodean el casco por el pasillo lateral de su amarre.
					var lane_z: float = _pier_lane_z(str(boat.boat_id))
					var pos: Vector3=b.proxy.global_position
					if pos.x<470:
						point=Vector3(472,0,Coast.PIER.z)
					elif pos.x<502.5:
						point=Vector3(503,0,690)
					elif pos.x<505.1 and absf(pos.z-690)<1.8:
						point=Vector3(505.3,0,690)
					elif pos.x<506.0 and absf(pos.z-lane_z)>.55:
						point=Vector3(505.4,0,lane_z)
					point.y=manager._ground_y(point.x,point.z,pos.y)
				_walk(manager,b,point,delta)
				return true
			b["held_item"]=""
			b.proxy.set_meta("saved_held_item","")
			boat.request_action(int(b.bot_id),"enter")
			if boat.occupant!=int(b.bot_id):
				return true
		if trawler:
			trip.stage = "deck"
			return true
		if boat.occupant_standing:
			b["held_item"]=""
			b.proxy.set_meta("saved_held_item","")
			boat.request_action(int(b.bot_id),"stand")
			if boat.occupant_standing:
				return true
		var planned := false
		if staged:
			var course := navigation.river.plan_leg(boat,trip)
			if not course.is_empty():
				trip.path = course
				trip.path_index = 0
				trip.stage = "row"
				trip.stalled = 0.0
				trip.last_boat_pos = boat.global_position
				trip.last_boat_yaw = boat.rotation.y
				planned = true
		else:
			planned = _plan(boat,trip,b)
		if not planned:
			boat.accept_input(int(b.bot_id),Vector2.ZERO)
			boat.request_action(int(b.bot_id),"exit")
			if boat.occupant==0:
				_cancel(manager,b,boat)
			return true
	if not aboard:
		aboard=boat.occupant==int(b.bot_id)
	if not aboard:
		return false
	b["pos"]=b.proxy.global_position
	if not trawler or not boat.occupant_standing:
		b["rot"]=boat.rotation.y+PI
	b["sleeping"]=false
	b["sitting"]=false
	b["prone"]=false
	b["crouching"]=false
	b["is_aiming"]=false
	b["torch_lit"]=false
	b["anim"]="idle"
	b.proxy.set_meta("torch_lit",false)
	b["_act"]="boat_return" if bool(trip.returning) else "row_boat"
	if trawler:
		Trawler.tick(manager, b, boat, trip, delta, danger or float(trip.elapsed) > JOURNEY_SECONDS)
		b.pos = b.proxy.global_position
		if boat.occupant == 0:
			_cancel(manager,b,boat)
		return true
	if staged and boat.world.west_lock.moving() and boat.world.west_lock._in_range(boat.global_position):
		boat.accept_input(int(b.bot_id),Vector2.ZERO)
		trip.stalled = 0.0
		return true
	if str(trip.stage)=="fish":
		boat.accept_input(int(b.bot_id),Vector2.ZERO)
		if not boat.occupant_standing:
			boat.request_action(int(b.bot_id),"stand")
			return true
		b["_act"]="fish"
		manager._bot_try_fish(b,delta)
		if not b.has("_fish_state") or (b["_fish_state"] as Dictionary).is_empty():
			if float(b.get("fish_cd",0))>0 or not manager._bot_has_fishing_rod(b.proxy):
				_return(trip,false)
		return true
	var path: Array=trip.get("path",[])
	var index:=int(trip.get("path_index",0))
	var sailing: bool = boat.has_method("autopilot_input")
	if index>=path.size():
		if sailing:
			boat.autopilot_stop()
		boat.accept_input(int(b.bot_id),Vector2.ZERO)
		if absf(boat.speed)>.2:
			return true
		if str(trip.mode)=="fish" and not bool(trip.returning):
			trip["stage"]="fish"
			return true
		boat.request_action(int(b.bot_id),"exit")
		if boat.occupant==0:
			b["pos"]=b.proxy.global_position
			b["path"]=[]
			b["path_timer"]=0.0
			if staged and trip.bound != trip.river_origin:
				trip.at_port = trip.bound
				trip.landing.shore = b.pos
				trip.stage = "stop"
				trip.refilled = false
				trip.erase("path")
				b.drinking_timer = 0.0
				manager._stop_bot_motion(b)
			elif bool(trip.returning):
				var pos: Vector3=b.proxy.global_position
				if str(trip.boat_id) in ["east","eastsail","eastlarge"] and Navigation.island_at(pos) == 0 \
						and pos.x>500.0 and pos.x<530.0 and pos.z>680.0 and pos.z<700.0:
					# The crossing is complete as soon as the skipper is standing
					# on the pier. Keep only the short walk-off in the journey;
					# another bot may use the moored boat meanwhile.
					boat.release_reservation(int(b.bot_id))
					trip["stage"]="dock_exit"
				else:
					_cancel(manager,b,boat)
			else:
				trip["stage"]="ashore"
				trip["ashore_seconds"]=0.0
				b["explore_target"]=trip.destination
		else:
			# Braking can carry the hull just outside the dry landing radius.
			trip["path_index"]=path.size()-1
		return true
	var target: Vector3=path[index]
	var direction: Vector3=target-boat.global_position
	direction.y=0
	var distance:=direction.length()
	var final_dock := index==path.size()-1 and (bool(trip.returning) or str(trip.mode)!="fish")
	var capture := (5.5 if index == path.size() - 1 else 8.0) if sailing else (.7 if index==path.size()-1 else 1.6)
	var align := staged and index == path.size()-2 and River.DOCKS.has(trip.bound)
	if align:
		capture = .65
	var can_advance := distance < capture
	if can_advance and align and not navigation.river.confirm_berth(boat,trip):
		boat.accept_input(int(b.bot_id),Vector2.ZERO)
		return true
	if can_advance and sailing and index + 1 < path.size():
		var next_leg: Vector3 = path[index + 1] - boat.global_position
		next_leg.y = 0
		var next_heading := atan2(next_leg.x, next_leg.z)
		var lookahead := minf(next_leg.length(), 24.0)
		var steps := maxi(1, ceili(lookahead / 2.0))
		for step in range(steps + 1):
			var p: Vector3 = boat.global_position + next_leg.normalized() * lookahead * float(step) / steps
			if not boat.contains_hull_at(p, next_heading):
				can_advance = false
				break
	if can_advance and (not final_dock or not boat.find_exit_position().is_empty()):
		trip["path_index"]=index+1
		return true
	if staged:
		# Ferry across the current. Pointing straight at a berth lets even
		# the gentle cross-stream drift pin the stern against its pilings.
		var current: Vector3 = boat.world.get_river_current_at(boat.global_position)
		direction -= current * maxf(1.25,distance/boat.MAX_SPEED)
	var yaw:=atan2(direction.x,direction.z)
	var difference:=wrapf(yaw-boat.rotation.y,-PI,PI)
	var reverse:=absf(difference)>PI*.5
	if reverse:
		difference=wrapf(yaw+PI-boat.rotation.y,-PI,PI)
	var throttle:=minf(1.0,distance/4.0) if absf(difference)<.5 else 0.0
	if staged and not final_dock and not align:
		# Do not brake at every survey sample on a continuous bend.
		throttle = cos(difference) if absf(difference) < 1.1 else 0.0
	if float(b.get("consume_anim_t",0.0))>0:
		throttle=0
	if sailing:
		boat.accept_input(int(b.bot_id), boat.autopilot_input(target, final_dock or index >= path.size() - 2))
	else:
		boat.accept_input(int(b.bot_id),Vector2(clampf(-difference*2.0,-1,1),throttle if reverse else -throttle))
	b["held_item"]=""
	b.proxy.set_meta("saved_held_item","")
	# A sailing vessel pivoting through a tack barely translates: counting
	# only displacement would reset the journey mid-maneuver, which is what
	# trapped the cruiser in the shallow bay west of the cay.
	var turned:=absf(wrapf(boat.rotation.y-float(trip.get("last_boat_yaw",boat.rotation.y)),-PI,PI))
	if boat.global_position.distance_to(trip.last_boat_pos)>.2 or turned>.3:
		trip["last_boat_pos"]=boat.global_position
		trip["last_boat_yaw"]=boat.rotation.y
		trip["stalled"]=0.0
	else:
		trip["stalled"]=float(trip.get("stalled",0.0))+delta
	if float(trip.stalled)>15 and not staged:
		trip["stage"]="approach"
	return true

func save_journey(manager, boat) -> String:
	if not manager.bots.has(boat.reserved_by):
		return ""
	var b: Dictionary=manager.bots[boat.reserved_by]
	if not b.has("_boat_journey") or bool(b.proxy.get_meta("proxy_dead",false)):
		return ""
	var fields: Dictionary={}
	for key in ["health","hunger","thirst","sick_timer","clothing","clothing_colors","held_item",
		"backpack","shelter_id","shelter_pos","camp_spot"]:
		if b.has(key):
			fields[key]=b[key]
	if b._boat_journey.has("river_origin"):
		for key in ["sleeping","sitting","drinking_timer","explore_target"]:
			fields[key] = b[key]
	var metas: Dictionary={}
	for key: StringName in b.proxy.get_meta_list():
		if str(key).begins_with("saved_"):
			metas[key]=b.proxy.get_meta(key)
	var saved := {"id":int(b.bot_id),"pos":b.proxy.global_position,"fields":fields,
		"stats":b.vstats.to_dict(),"metas":metas,"gun_ammo":b.proxy.get_meta("bot_gun_ammo",{}),
		"trip":b["_boat_journey"],"aboard":boat.occupant==int(b.bot_id)}
	if boat.boat_id == "eastfish" and saved.aboard:
		saved.rider = boat.rider_save_state(int(b.bot_id))
		fields.fish_cd = b.get("fish_cd", 0.0)
		fields._fish_state = b.get("_fish_state", {})
	return var_to_str(saved)

func restore_pending(manager) -> void:
	var boats: Array = [_boat(manager, "lake")]
	boats.append_array(_sea_boats(manager))
	for boat in boats:
		var boat_id := str(boat.boat_id) if is_instance_valid(boat) else ""
		if not is_instance_valid(boat) or boat.destroyed or boat.pending_bot_restore.is_empty():
			continue
		var data: Variant=str_to_var(boat.pending_bot_restore)
		boat.pending_bot_restore=""
		if not (data is Dictionary) or not manager.bots.has(int(data.get("id",0))):
			continue
		var b: Dictionary=manager.bots[int(data.id)]
		if not (data.get("trip") is Dictionary) or str(data.trip.get("boat_id",""))!=boat_id \
			or not (data.get("pos") is Vector3) or not (data.pos as Vector3).is_finite() \
			or boat.occupant not in [0,int(data.id)]:
			continue
		var aboard := bool(data.get("aboard",false))
		if boat_id == "eastfish":
			if not _available(boat,int(data.id)) or data.trip.get("mode") != "trawl":
				continue
			if aboard and not boat.restore_rider(int(data.id), data.get("rider",{})):
				continue
		for key in data.get("fields",{}):
			b[key]=data.fields[key]
		for key in data.get("metas",{}):
			b.proxy.set_meta(key,data.metas[key])
		b.vstats.from_dict(data.get("stats",{}))
		b.proxy.set_meta("bot_gun_ammo",data.get("gun_ammo",{}))
		b.proxy.set_meta("proxy_dead",false)
		b.proxy.set_meta("proxy_health",b.vstats.health)
		b["_boat_journey"]=data.trip
		boat.reserved_by=int(b.bot_id)
		b.proxy.global_position = data.pos
		if aboard and boat_id == "eastfish":
			# Rejoin the exact tread or helm. Replanning from the pier can put
			# someone in the wheelhouse with their feet still on the lower deck.
			boat._sync_authoritative_position()
			if not b.get("_fish_state",{}).is_empty():
				b._fish_state.at = Time.get_ticks_msec()
		elif aboard:
			b.proxy.global_position = boat.global_position
			boat.occupant=int(b.bot_id)
			# The saved water path knows which side of the gates we came
			# from. Replanning from the last bank would reverse the stroke.
			if not data.trip.has("river_origin") or not data.trip.has("path"):
				b["_boat_journey"]["stage"]="approach"
		b["pos"]=b.proxy.global_position
		manager._publish_bot_to_net_players(b)
		boat._send_state()
