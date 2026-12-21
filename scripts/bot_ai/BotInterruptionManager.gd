extends RefCounted
## Observes the existing reactive system; never performs combat or survival actions.
## Ordered reasons share ONE suspended interval, including chained emergencies.
const Sea = preload("res://scripts/SeaSwell.gd")
const West = preload("res://scripts/WestTerrain.gd")
const PRIORITY := {"combat": 100, "escape": 95, "cold": 90, "heat": 90, "bleeding": 85,
	"thirst": 80, "hunger": 75, "exhaustion": 70, "recovery": 70, "night_refuge": 65,
	"sleep": 60, "supplies": 50, "trip_water": 55, "regroup": 45, "assist": 45}

static func priority(reasons_list: Array) -> int:
	var value := 0
	for reason in reasons_list:
		value = maxi(value, int(PRIORITY.get(reason, 0)))
	return value

# Umbrales vitales aprendidos, compartidos con SurvivorBotManager. La capa de
# planes y la capa reactiva deben mirar la misma linea: si el curriculum dice
# que este bot muere por inanicion/deshidratacion, suspender el plan al limite
# base deja demasiado poco tiempo para completar el viaje que acaba de ordenar.
static func hunger_vital_line(b: Dictionary) -> float:
	var mem: Dictionary = b.get("_mem", {})
	var lessons := float((mem.get("death_lessons", {}) as Dictionary).get("starved", 0))
	var experience := mini(3, int((mem.get("experience", {}) as Dictionary).get("forage", 0)))
	var line := 40.0 + minf(15.0, lessons * 2.0) + 4.0 * float(experience)
	if bool(mem.get("scarcity", false)):
		line += 6.0
	return minf(65.0, line)

static func thirst_vital_line(b: Dictionary) -> float:
	var mem: Dictionary = b.get("_mem", {})
	var lessons := float((mem.get("death_lessons", {}) as Dictionary).get("dehydrated", 0))
	var line := 35.0 + minf(18.0, lessons * 6.0)
	if bool(mem.get("scarcity", false)):
		line += 6.0
	return minf(55.0, line)

# La capa de planes historicamente entra mas tarde que la ruptura reactiva
# (hambre 35/sed 30 frente a 40/35): eso sigue valiendo para un bot nuevo.
# Lo que aprende el curriculum es el INCREMENTO sobre esa base, no reescribir
# tambien el contrato base de los planes estrategicos.
static func hunger_interrupt_line(b: Dictionary) -> float:
	return 35.0 + (hunger_vital_line(b) - 40.0)

static func thirst_interrupt_line(b: Dictionary) -> float:
	return 30.0 + (thirst_vital_line(b) - 35.0)

static func predator_demands_response(b: Dictionary, predator: Node3D) -> bool:
	if predator == null or not is_instance_valid(predator):
		return false
	var proxy = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy) or not (proxy is Node3D):
		return false
	if Time.get_ticks_msec() - int(b.get("_wolf_bite_msec", -999999)) < 6000:
		return true
	var state := str(predator.get("_state"))
	if state in ["chase_player", "attack", "bear_warn"]:
		return true
	if state in ["flee", "retreat", "eating", "seek_corpse", "fight_wolf", "chase_prey", "follow", "guard", "wary_torch"]:
		return false
	var dist := (proxy as Node3D).global_position.distance_to(predator.global_position)
	var close_range := 12.0 if str(predator.get("animal_type")) == "bear" else 8.0
	return dist <= close_range

static func sea_walk_depth(world: Node, pos: Vector3) -> float:
	# A pier supports the actor above the seabed. Keep inland probes cheap.
	if pos.x < Sea.BOUNDS.position.x or world == null or not world.has_method("get_sea_walk_depth_at"):
		return 0.0
	return world.get_sea_walk_depth_at(pos)

static func river_walk_depth(world: Node, pos: Vector3) -> float:
	# A walk probe, unlike hull draft, stops at the pier. Do not invent a
	# floor for a swimmer under the boards or alongside their actual edges.
	if pos.x <= GameConst.WEST_SEAM:
		var deck := West.deck_height(pos)
		if deck != -INF and pos.y >= deck-.15:
			return 0.0
	return world.get_river_depth_at(pos)

static func recovery_depth(world: Node, pos: Vector3) -> float:
	return maxf(river_walk_depth(world,pos), sea_walk_depth(world, pos))

static func dry_recovery_leg(world, from_pos: Vector3, to_pos: Vector3) -> bool:
	# Check the whole short warming leg, not just its endpoint. Normal travel
	# may ford water; a hypothermia recovery must not repeatedly soak the bot.
	if world == null or not world.has_method("get_river_depth_at"):
		return true
	var depth := recovery_depth(world, from_pos)
	# One depth query per metre was ~200 queries on a long refuge leg, per
	# candidate, per tick. Rivers are >=8 m wide; a 2 m stride still lands
	# inside any real crossing — same verdict, ~2x fewer terrain queries.
	var samples := maxi(1, ceili(Vector2(to_pos.x - from_pos.x, to_pos.z - from_pos.z).length() / 2.0))
	for i in range(1, samples + 1):
		var next_depth := recovery_depth(world, from_pos.lerp(to_pos, float(i) / samples))
		# If already wet, permit an exit that does not lead deeper. Once dry,
		# stay dry even when the destination is on another bank.
		if next_depth > (0.05 if depth <= 0.05 else depth + 0.02):
			return false
		depth = next_depth
	return depth <= 0.05

static func active_water_leg(leg: Dictionary) -> bool:
	return not leg.is_empty() and not bool(leg.get("failed", false)) and str(leg.get("done", "")).is_empty() \
		and int(leg.get("until", 0)) >= Time.get_ticks_msec()

static func reasons(b: Dictionary, d: Dictionary, night: bool = false) -> Array:
	var out: Array = []
	var old: Array = d.get("interruptions", [])
	var action := str(d.get("action", ""))
	var act := str(b.get("_act", ""))
	var sensed_predator = b.get("_s_predator")
	if is_instance_valid(sensed_predator) and predator_demands_response(b, sensed_predator):
		out.append("combat")
	else:
		for key in ["_s_foe", "aggro_target"]:
			if is_instance_valid(b.get(key)):
				out.append("combat")
				break
	if night and act == "night_watch" and float(b.get("_night_watch_t", 0.0)) > 0.0 and not out.has("combat"):
		out.append("combat") # listening pauses the route's watchdog like other threat responses
	if float(b.get("flee_until", 0.0)) > 0.0 or float(b.get("hide_timer", 0.0)) > 0.0:
		out.append("escape")
	var st = b.get("vstats")
	if st != null:
		if float(st.body_temperature) < (35.7 if old.has("cold") else 35.45):
			out.append("cold")
		if float(st.body_temperature) > (GameConst.BOT_HEAT_RECOVERY_TEMP if old.has("heat") else GameConst.BOT_HEAT_ALERT_TEMP):
			out.append("heat")
		if float(st.bleeding) > 0.0:
			out.append("bleeding")
		if action != "rest" and float(st.sleep) < (35.0 if old.has("exhaustion") else 15.0):
			out.append("exhaustion")
	var hunger_line := hunger_interrupt_line(b)
	var hunger_exit := minf(85.0, hunger_line + 15.0)
	if (action != "forage" or str(d.get("purpose", "")) == "water") and float(b.get("hunger", 100.0)) < (hunger_exit if old.has("hunger") else hunger_line):
		out.append("hunger")
	var thirst_line := thirst_interrupt_line(b)
	var thirst_exit := minf(75.0, thirst_line + 15.0)
	if str(d.get("purpose", "")) != "water" and float(b.get("thirst", 100.0)) < (thirst_exit if old.has("thirst") else thirst_line):
		out.append("thirst")
	if bool(b.get("sleeping", false)) and action != "rest":
		out.append("sleep")
	# Comfort positioning around a fire is not itself an emergency. Actual
	# cold/heat above already keeps recovery suspended until its safe band;
	# treating every warm_up/cool_off as urgent can prevent leaving camp.
	if action != "rest" and act in ["freeze_march", "fire_rescue", "night_supplies", "firstaid", "water_escape", "need_light"]:
		out.append("recovery")
	if act in ["board_boat","boat_return"] and bool(b.get("_boat_journey",{}).get("safety_return",false)):
		out.append("recovery")
	if night and action not in ["rest", "return_home"] and act in ["rest", "rest_home"]:
		out.append("night_refuge")
	# A finite local food/water job can interrupt a strategic trip even above
	# critical thresholds. Mere stale work dictionaries do not suspend a plan.
	if action not in ["forage", "hunt"] and act in ["forage", "farm", "cook", "eat", "drink"] \
			and (float(b.get("hunger", 100.0)) < 75.0 or float(b.get("thirst", 100.0)) < 65.0):
		out.append("supplies")
	var water_leg: Dictionary = b.get("_trip_water_leg", {})
	if b.has("_trip_water") or (bool(water_leg.get("boat_prep", false)) and active_water_leg(water_leg)):
		out.append("trip_water")
	if int(b.get("_meet_id", 0)) > 0 and b.get("_meet_promise", {}).get("id") == b["_meet_id"]:
		out.append("assist")
	elif b.has("_regroup") and int(b["_regroup"].get("until", 0)) > Time.get_ticks_msec():
		out.append("regroup")
	return out
