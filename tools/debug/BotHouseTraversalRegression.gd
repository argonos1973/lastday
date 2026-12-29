extends SceneTree
const CityBlock = preload("res://scripts/CityBlock.gd")
const CityExpansion = preload("res://scripts/CityExpansion.gd")

class World extends "res://scripts/Main.gd":
	func _ready() -> void: set_process(false); set_physics_process(false)
	func _exit_tree() -> void: pass
	func _spawn_remote_player(_id: int) -> void: pass
	func _get_exact_ground_y(_x: float, _z: float, _from_y: float = 500.0) -> float: return .025
class Manager extends SurvivorBotManager:
	func _bot_carry_ratio(_b: Dictionary) -> float: return 0.0
	func _kill_bot(b: Dictionary, cause: String) -> void: b["death_cause"] = cause
	func _abandon_unreachable_goal(b: Dictionary, _goal: Vector3, _nav_reason: String = "") -> void: b["abandoned"] = true
	func _ai_note_loot(_b: Dictionary, _nm: String, _tp: String) -> void: pass
	func _auto_equip_best_gear(_b: Dictionary) -> void: pass

var errors := 0
var checks := 0
var world: World
var manager: Manager
var actor: Node3D
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok: errors += 1; push_error(message)
func bot() -> Dictionary:
	return {"proxy":actor,"bot_id":901,"pos":actor.position,"rot":0.0,"health":100.0,"hunger":95.0,"thirst":95.0,"energy":100.0,"path":[],"path_idx":0,"path_timer":0.0,"stuck_timer":0.0,"_stuck_count":0,"last_move_pos":actor.position,"has_rifle":false,"avoid_t":0.0,"anim":"idle","_mem":{}}
func travel(goal: Vector3, label: String) -> void:
	var b := bot()
	var crossed := false
	for tick in 700:
		if actor.position.distance_to(goal) < .3: break
		var before := actor.position
		manager._move_bot_towards(b,goal,6.2,.1,"run")
		var q := PhysicsRayQueryParameters3D.create(before+Vector3.UP,actor.position+Vector3.UP,5)
		if before.distance_to(actor.position) > .001 and not actor.get_world_3d().direct_space_state.intersect_ray(q).is_empty(): crossed = true
		if before.distance_to(actor.position) < .001:
			check(str(b.anim) == "idle", label+" stops animation when blocked")
		# Complete only door tweens, using the same animation as the real world.
		for door in get_nodes_in_group("doors"):
			if door._tween != null and door._tween.is_running(): door._tween.custom_step(.1)
		if tick % 10 == 0: await physics_frame
	check(actor.position.distance_to(goal)<.4,"%s reaches goal: %s -> %s waypoint=%s" % [label,actor.position,goal,b.get("_interior_last_waypoint")])
	check(not crossed,label+" crosses no walls")

func city_drink_escape(city: Node3D) -> void:
	# Live regression: Carlos and Ataulfo died dehydrated on the ground floor of
	# city_10 while nominally walking to the plaza fountain. The full decision
	# tick —not only the movement primitive— must leave the front-facing house,
	# route around its shell and reach water behind/north of the building.
	if world.day_cycle == null:
		world.day_cycle = DayNightCycle.new()
		world.day_cycle.process_mode = Node.PROCESS_MODE_DISABLED
		world.day_cycle.time_of_day = 14.0
		world.add_child(world.day_cycle)
	var fountain_pos := Vector3(41.0, 0.0, 728.0)
	var drink = world._create_world_action("city10_escape_drink", "drink_water", "Fuente de la plaza", fountain_pos + Vector3(0, .9, 0), Vector3(4.6, 1.7, 4.6), Color.TRANSPARENT, true, false)
	if drink != null:
		drink.set_meta("drink_source", "de la fuente")
		drink.set_meta("water_reach", 2.8)
	manager._spawn_bot(manager.BOT_CONFIGS[0])
	var b: Dictionary = manager.bots[901]
	var city10: Node3D = city.buildings[9]
	var inside := city10.to_global(Vector3(0, .12, -1.0))
	b.proxy.global_position = inside
	b.proxy.set_meta("saved_pos", inside)
	b["pos"] = inside
	b["thirst"] = 8.0
	b["hunger"] = 90.0
	b["health"] = 100.0
	b["energy"] = 100.0
	b["sleep"] = 100.0
	b["drink_scan"] = 0.0
	b["drink_at"] = Vector3.INF
	b["drink_walk_t"] = 0.0
	b["_bad_water"] = []
	b["_s_leader"] = null
	b["_s_foe"] = null
	b["_s_predator"] = null
	b["_s_loot"] = {}
	b["_s_prey"] = null
	var st: SurvivalStats = b.get("vstats")
	if st != null:
		st.body_temperature = 36.6
		st.wetness = 0.0
		st.energy = 100.0
		st.sleep = 100.0
	var escaped := false
	var hydrated := false
	var min_dist := INF
	for tick in 500:
		manager._tick_bot(b, .1)
		var pos: Vector3 = b.proxy.global_position
		min_dist = minf(min_dist, Vector2(pos.x - fountain_pos.x, pos.z - fountain_pos.z).length())
		if not world._is_player_in_house(pos):
			escaped = true
		if float(b["thirst"]) >= 95.0:
			hydrated = true
			break
		if tick % 5 == 0:
			await physics_frame
	print("city10 drink escape: pos=%s act=%s drink_at=%s escaped=%s min_dist=%.2f thirst=%.1f" % [b.proxy.global_position, b.get("_act"), b.get("drink_at"), escaped, min_dist, float(b["thirst"])])
	check(escaped, "city_10 ground floor: critical thirst leaves the building")
	check(hydrated or min_dist < 4.0, "city_10 ground floor: critical thirst reaches the plaza fountain (min_d=%.2f thirst=%.1f)" % [min_dist, float(b["thirst"])])
	# The same full decision tick must descend an upper city floor. This is the
	# exact live death pocket in city_06: sofa side, y=3.92, critical thirst,
	# destination outside at the plaza fountain.
	var city06: Node3D = city.buildings[5]
	var upstairs := city06.to_global(Vector3(-1.5, 3.92, -0.3))
	b.proxy.global_position = upstairs
	b.proxy.set_meta("saved_pos", upstairs)
	b["pos"] = upstairs
	b["thirst"] = 8.0
	b["drink_scan"] = 0.0
	b["drink_at"] = Vector3.INF
	b["drink_walk_t"] = 0.0
	b["_bad_water"] = []
	var descended := false
	var upstairs_min_dist := INF
	for tick in 650:
		manager._tick_bot(b, .1)
		var upos: Vector3 = b.proxy.global_position
		upstairs_min_dist = minf(upstairs_min_dist, Vector2(upos.x - fountain_pos.x, upos.z - fountain_pos.z).length())
		if upos.y < 1.0:
			descended = true
		if float(b["thirst"]) >= 95.0:
			break
		if tick % 5 == 0:
			await physics_frame
	print("city06 upstairs drink escape: pos=%s act=%s descended=%s min_dist=%.2f thirst=%.1f" % [b.proxy.global_position, b.get("_act"), descended, upstairs_min_dist, float(b["thirst"])])
	check(descended, "city_06 upper floor: critical thirst descends the stairs")
	check(float(b["thirst"]) >= 95.0 or upstairs_min_dist < 4.0,
		"city_06 upper floor: critical thirst reaches the fountain after descending (min_d=%.2f thirst=%.1f)" % [upstairs_min_dist, float(b["thirst"])])
	# Ataulfo died dehydrated in the same rotated flat-roof pocket of city_03
	# (local ~=(-1.3,3.92,-0.3)). The full thirst decision —not only the
	# movement primitive— must abandon loot/material work, descend and leave.
	var city03: Node3D = city.buildings[2]
	var c3up := city03.to_global(Vector3(-1.3, 3.92, -0.3))
	b.proxy.global_position = c3up
	b.proxy.set_meta("saved_pos", c3up)
	b["pos"] = c3up
	b["thirst"] = 42.0
	b["drink_scan"] = 0.0
	b["drink_at"] = Vector3.INF
	b["drink_walk_t"] = 0.0
	b["_bad_water"] = []
	var c3_descended := false
	var returned_to_camp := false
	var c3_min_dist := INF
	for tick in 650:
		manager._tick_bot(b, .1)
		var c3pos: Vector3 = b.proxy.global_position
		if b.get("_act") == "settle" and b.get("drink_at", Vector3.INF) == fountain_pos:
			returned_to_camp = true
		c3_min_dist = minf(c3_min_dist, Vector2(c3pos.x - fountain_pos.x, c3pos.z - fountain_pos.z).length())
		if c3pos.y < 1.0:
			c3_descended = true
		if float(b["thirst"]) >= 95.0:
			break
		if tick % 5 == 0:
			await physics_frame
	print("city03 upstairs drink escape: pos=%s act=%s descended=%s min_dist=%.2f thirst=%.1f" % [b.proxy.global_position, b.get("_act"), c3_descended, c3_min_dist, float(b["thirst"])])
	check(c3_descended, "city_03 upper floor: critical thirst descends the stairs")
	check(not returned_to_camp, "city_03 upper floor: the fountain trip continues after descending")
	check(float(b["thirst"]) >= 95.0 or c3_min_dist < 4.0,
		"city_03 upper floor: critical thirst reaches the fountain after descending (min_d=%.2f thirst=%.1f)" % [c3_min_dist, float(b["thirst"])])
	# Carlos's later death occurred only half a metre away, on the room side
	# of the solid partition at local z=-1.0. The old (-1.5,-1.2) waypoint
	# crossed that wall; the actual opening spans x=-3.5..-2.1.
	var c3wall := city03.to_global(Vector3(-1.7, 3.92, -0.8))
	b.proxy.global_position = c3wall
	b.proxy.set_meta("saved_pos", c3wall)
	b["pos"] = c3wall
	b.erase("_last_step_block")
	manager._move_bot_towards(b, city03.to_global(Vector3(-1.5, 3.92, -1.2)), 6.2, .05, "run")
	var blocked_step: Dictionary = b.get("_last_step_block", {})
	check(blocked_step.get("collider") == "Solid_Building_col" and blocked_step.get("steered", false),
		"city_03 partition: successful sideways steering still records the original blocking wall")
	b.proxy.global_position = c3wall
	b.proxy.set_meta("saved_pos", c3wall)
	b["pos"] = c3wall
	b["thirst"] = 7.0
	b["hunger"] = 50.0
	b["sleep"] = 23.0
	b["energy"] = 85.0
	b["drink_at"] = Vector3(38, 0, 721)
	b["drink_walk_t"] = 0.0
	b["_bad_water"] = []
	b["path"] = []
	var c3wall_descended := false
	for tick in 1200:
		manager._tick_bot(b, .05)
		if b.proxy.global_position.y < 1.0:
			c3wall_descended = true
		if float(b["thirst"]) >= 95.0:
			break
		if tick % 3 == 0: await physics_frame
	check(c3wall_descended, "city_03 partition pocket: thirst escape descends through the real opening")
	check(float(b["thirst"]) >= 95.0,
		"city_03 partition pocket: drinks before dehydration (pos=%s thirst=%.1f)" % [b.proxy.global_position, float(b["thirst"])])
	# Elena died dehydrated on the ground floor of city_11 (rotated PI) while
	# nominally drinking. The full decision tick must leave that exact ground-floor
	# pocket too; a static movement-only traversal is not sufficient coverage.
	var city11: Node3D = city.buildings[10]
	var c11pos0 := city11.to_global(Vector3(0.2, 0.12, -1.1))
	b.proxy.global_position = c11pos0
	b.proxy.set_meta("saved_pos", c11pos0)
	b["pos"] = c11pos0
	b["thirst"] = 8.0
	b["drink_scan"] = 0.0
	b["drink_at"] = Vector3.INF
	b["drink_walk_t"] = 0.0
	b["_bad_water"] = []
	var c11_escaped := false
	var c11_min_dist := INF
	for tick in 500:
		manager._tick_bot(b, .1)
		var c11pos: Vector3 = b.proxy.global_position
		c11_min_dist = minf(c11_min_dist, Vector2(c11pos.x - fountain_pos.x, c11pos.z - fountain_pos.z).length())
		if not world._is_player_in_house(c11pos):
			c11_escaped = true
		if float(b["thirst"]) >= 95.0:
			break
		if tick % 5 == 0:
			await physics_frame
	print("city11 drink escape: pos=%s act=%s drink_at=%s escaped=%s min_dist=%.2f thirst=%.1f" % [b.proxy.global_position, b.get("_act"), b.get("drink_at"), c11_escaped, c11_min_dist, float(b["thirst"])])
	check(c11_escaped, "city_11 ground floor: critical thirst leaves the building")
	check(float(b["thirst"]) >= 95.0 or c11_min_dist < 4.0,
		"city_11 ground floor: critical thirst reaches the fountain (min_d=%.2f thirst=%.1f)" % [c11_min_dist, float(b["thirst"])])
	await city_ground_partition_escape(city, b)
	await city_thirst_traps(city, b)
	if drink != null:
		world.world_actions_by_id.erase("city10_escape_drink")
		drink.queue_free()

func city_ground_partition_escape(city: Node3D, b: Dictionary) -> void:
	# The live low-floor failure sits behind the partition, not inside it.
	# Use 50 ms movement ticks: a 100 ms test can escape by a different side
	# probe and conceal the oscillation at (25.1,0.1,757.9).
	for index in [9, 10]:
		var building: Node3D = city.buildings[index]
		var start := building.to_global(Vector3(.1, .12, -1.1))
		b.proxy.global_position = start
		b.proxy.set_meta("saved_pos", start)
		b["pos"] = start
		b["thirst"] = 8.0
		b["hunger"] = 90.0
		b["energy"] = 85.0
		b["drink_at"] = Vector3.INF
		b["drink_scan"] = 0.0
		b["drink_walk_t"] = 0.0
		b["_bad_water"] = []
		b["_unreachable"] = []
		b["path"] = []
		b["path_timer"] = 0.0
		var crossed_partition := false
		for tick in 1000:
			var before: Vector3 = b.proxy.global_position
			manager._tick_bot(b, .05)
			var after: Vector3 = b.proxy.global_position
			if before.distance_to(after) > .001:
				var query := PhysicsRayQueryParameters3D.create(before + Vector3.UP * .9, after + Vector3.UP * .9, 1)
				if not world.get_world_3d().direct_space_state.intersect_ray(query).is_empty():
					crossed_partition = true
			if float(b["thirst"]) >= 95.0: break
			if tick % 3 == 0: await physics_frame
		check(float(b["thirst"]) >= 95.0,
			"city_%02d ground partition: exits and drinks (pos=%s thirst=%.1f)" % [index + 1, b.proxy.global_position, float(b["thirst"])])
		check(not crossed_partition, "city_%02d ground partition: escape crosses no wall" % (index + 1))

func city_thirst_traps(city: Node3D, b: Dictionary) -> void:
	# Elena died at (26.4,3.9,697.3) behind the city_04 upstairs sofa.
	# This is a pitched roof: the flat-roof doorway fix did not apply.
	var cases: Array = []
	for index in [3, 0, 4, 7, 8, 11, 12, 15]:
		cases.append([index, Vector3(-1.4, 3.92, -.3), "upper front"])
	# Kael's later exhaustion death at (23.88,.1,786.76) was on the
	# outside of city_12's front jamb, still inside the containment margin.
	for index in [0, 11]:
		cases.append([index, Vector3(1.12, .1, 6.24), "outside door margin"])
	for spec in cases:
		var index: int = spec[0]
		var building: Node3D = city.buildings[index]
		var start := building.to_global(spec[1])
		b.proxy.global_position = start
		b.proxy.set_meta("saved_pos", start)
		b["pos"] = start
		b["thirst"] = 18.0
		b["hunger"] = 90.0
		b["health"] = 100.0
		b["energy"] = 85.0
		b["drink_at"] = Vector3.INF
		b["drink_scan"] = 0.0
		b["drink_walk_t"] = 0.0
		b["_bad_water"] = []
		b["_unreachable"] = []
		b["path"] = []
		b["path_timer"] = 0.0
		b.erase("_last_step_block")
		var crossed := false
		for tick in 1200:
			var before: Vector3 = b.proxy.global_position
			manager._tick_bot(b, .05)
			var after: Vector3 = b.proxy.global_position
			if before.distance_to(after) > .001:
				var query := PhysicsRayQueryParameters3D.create(before + Vector3.UP * .9, after + Vector3.UP * .9, 1)
				if not world.get_world_3d().direct_space_state.intersect_ray(query).is_empty(): crossed = true
			if float(b["thirst"]) >= 95.0: break
			if tick % 3 == 0: await physics_frame
		var label := "city_%02d %s" % [index + 1, spec[2]]
		print("%s: start=%s pos=%s thirst=%.1f block=%s" %
			[label, start, b.proxy.global_position, float(b["thirst"]), b.get("_last_step_block", {})])
		check(float(b["thirst"]) >= 95.0 and float(b["health"]) > 0.0 and b.proxy.global_position.y < 1.0,
			label + ": escapes and drinks alive")
		check(not crossed, label + ": no wall/furniture crossing")
	for index in [0, 11]:
		var building: Node3D = city.buildings[index]
		var door := building.get_node(str(CityBlock.BUILDINGS[index].id) + "_door") as Door
		door.set_open(false, false)
		if door._tween != null: door._tween.custom_step(1.0)
		world._server_door_states[door.name] = false
		world._refresh_nav_door_caches()
		await physics_frame
		actor.position = building.to_global(Vector3(1.12, .1, 6.24))
		await travel(building.to_global(Vector3(.15, .12, 4.6)), "city_%02d entry from outside door margin" % (index + 1))

# Reproduces the visible "should I enter or not?" failure: the strategic/reactive
# target may legitimately change while the actor is already inside the doorway.
# A human finishes the step through the portal and then reassesses; reversing in
# the jamb reads as hesitation and wedges the actor against the frame.
func door_commitment_reversal() -> void:
	var house_center := Vector3(-35.0, 0.0, -40.0)
	var door_center := Vector3(-34.85, 0.1, -35.75)
	var inside_goal := house_center + Vector3(0.0, 0.1, 0.0)
	var outside_goal := door_center + Vector3(0.0, 0.0, 7.0)
	var door6 := world.get_node("Casa abandonada 6 Door") as Door
	door6.set_open(true, false)
	if door6._tween != null:
		door6._tween.custom_step(1.0)
	world._server_door_states[door6.name] = true
	world._refresh_nav_door_caches()

	# A stable entry must keep the exact interior goal: the commitment is a
	# reversal guard, not a return to the discarded inner-jamb waypoint.
	var aligned_outside := door_center + Vector3(0.0, 0.0, 0.35)
	var stable_probe := bot()
	var stable_wp: Vector3 = manager._resolve_building_interior_waypoint(stable_probe, aligned_outside, inside_goal)
	check(stable_wp == inside_goal,
		"door commitment does not rewrite an aligned stable entry goal (wp=%s goal=%s)" % [stable_wp, inside_goal])

	# A stale uninterrupted-exit cache must not pull the bot away when it has
	# genuinely finished leaving and its stable destination is back indoors.
	var cache_probe := bot()
	var stale_exit := door_center + Vector3(0.0, 0.0, 4.2)
	cache_probe["_building_exit_wp"] = stale_exit
	cache_probe["_building_exit_until"] = Time.get_ticks_msec() + 8000
	var reentry_wp: Vector3 = manager._resolve_building_interior_waypoint(cache_probe, door_center + Vector3(0.0, 0.0, 2.0), inside_goal)
	check(reentry_wp != stale_exit,
		"stable indoor reentry supersedes the stale uninterrupted-exit cache (wp=%s)" % reentry_wp)

	# Entering: once the body is in the opening, flipping the high-level target
	# back outside must not pull the bot out before it reaches the inner side.
	actor.position = door_center + Vector3(0.0, 0.0, 2.4)
	var b := bot()
	var reversed := false
	var reverse_z := 0.0
	var crossed_inside := false
	var backed_out_before_crossing := false
	var reversed_out := false
	for tick in 600:
		if not reversed and actor.position.z <= door_center.z:
			reversed = true
			reverse_z = actor.position.z
		manager._move_bot_towards(b, outside_goal if reversed else inside_goal, 3.8, 0.05, "walk")
		if reversed:
			if actor.position.z <= door_center.z - 1.1:
				crossed_inside = true
			if not crossed_inside and actor.position.z >= reverse_z + 0.35:
				backed_out_before_crossing = true
				break
			if crossed_inside and actor.position.z >= door_center.z + 1.6:
				reversed_out = true
				break
		if tick % 3 == 0:
			await physics_frame
	print("door commitment entry: reversed=%s reverse_z=%.2f pos=%s crossed=%s backed_out=%s out=%s" %
		[reversed, reverse_z, actor.position, crossed_inside, backed_out_before_crossing, reversed_out])
	check(reversed, "door commitment entry reaches the doorway before the rehearsal reversal")
	check(crossed_inside and not backed_out_before_crossing,
		"door commitment entry finishes crossing before reconsidering (pos=%s crossed=%s backed_out=%s)" % [actor.position, crossed_inside, backed_out_before_crossing])
	check(reversed_out, "a stable reversal is deliberately reconsidered after the safe crossing, not permanently latched")

	# High-level reactive goals can flicker when two stimuli compete. Once the
	# crossing has been completed, that noise must not drag the body back through
	# the portal: wait for one side of the decision to remain stable instead.
	actor.position = door_center + Vector3(0.0, 0.0, 2.4)
	var fb := bot()
	var reverse_started := false
	var flickering := false
	var flicker_started_msec := 0
	var flicker_ticks := 0
	var escaped_during_flicker := false
	for tick in 600:
		var target := inside_goal
		if not reverse_started and actor.position.z <= door_center.z:
			reverse_started = true
		if reverse_started and not flickering:
			target = outside_goal
			if actor.position.z <= door_center.z - 1.1:
				flickering = true
		elif flickering:
			target = inside_goal if tick % 2 == 0 else outside_goal
			flicker_ticks += 1
		manager._move_bot_towards(fb, target, 3.8, 0.05, "walk")
		if flickering:
			if flicker_started_msec == 0:
				flicker_started_msec = Time.get_ticks_msec()
			if actor.position.z >= door_center.z + 0.8:
				escaped_during_flicker = true
				break
			if Time.get_ticks_msec() - flicker_started_msec >= 1800:
				break
		await physics_frame
	print("door commitment flicker: reverse_started=%s flickering=%s ticks=%d pos=%s escaped=%s" %
		[reverse_started, flickering, flicker_ticks, actor.position, escaped_during_flicker])
	check(reverse_started and flickering, "door commitment flicker reaches the committed inner side before noise starts")
	check(not escaped_during_flicker,
		"door commitment ignores inside/outside goal flicker instead of reversing through the portal (pos=%s)" % actor.position)
	var reached_inside := false
	for tick in 180:
		manager._move_bot_towards(fb, inside_goal, 3.8, 0.05, "walk")
		if actor.position.distance_to(inside_goal) < 0.55:
			reached_inside = true
			break
		await physics_frame
	check(reached_inside, "door commitment resumes the stable inside goal after the flicker (pos=%s)" % actor.position)

	# Commitment must not become a trap: an urgent tactical reversal may leave
	# the portal immediately instead of walking farther into danger.
	actor.position = door_center + Vector3(0.0, 0.0, 2.4)
	var eb := bot()
	eb["_act"] = "predator"
	var urgent_reversed := false
	var urgent_reverse_z := 0.0
	var urgent_crossed := false
	var urgent_backed_out := false
	for tick in 240:
		if not urgent_reversed and actor.position.z <= door_center.z:
			urgent_reversed = true
			urgent_reverse_z = actor.position.z
		manager._move_bot_towards(eb, outside_goal if urgent_reversed else inside_goal, 3.8, 0.05, "walk")
		if urgent_reversed:
			if actor.position.z <= door_center.z - 1.1:
				urgent_crossed = true
				break
			if actor.position.z >= urgent_reverse_z + 0.45:
				urgent_backed_out = true
				break
		await physics_frame
	check(urgent_reversed and urgent_backed_out and not urgent_crossed,
		"urgent threat reversal can leave the doorway immediately (reversed=%s backed=%s crossed=%s pos=%s)" %
		[urgent_reversed, urgent_backed_out, urgent_crossed, actor.position])

	# Completion-tick noise is still noise: once a reversal owned the crossing,
	# flicking back to the original side on that exact tick must not erase the
	# reassessment memory.
	var completion_pos := door_center + Vector3(0.0, 0.0, -1.5)
	var portal := manager._nearest_door_portal(completion_pos)
	var memory_bot := bot()
	memory_bot["_door_portal_commit"] = {
		"portal": str(portal.get("id", "")), "wp": completion_pos,
		"center": door_center, "out": portal.get("out", Vector2(0.0, 1.0)),
		"along": -1.45, "dir": -1.0, "end_inside": true,
		"until": Time.get_ticks_msec() + 1000, "reversed": true,
	}
	manager._active_door_portal_waypoint(memory_bot, completion_pos, inside_goal)
	check(memory_bot.has("_door_portal_hold"),
		"door commitment remembers reversal noise even when the completion tick flickers back inside")
	actor.position = completion_pos
	memory_bot = bot()
	memory_bot["_door_portal_hold"] = {"until": Time.get_ticks_msec() + 1000,
		"max_until": Time.get_ticks_msec() + 2000, "portal": str(portal.get("id", "")),
		"end_inside": true, "goal_side": true, "goal_since": Time.get_ticks_msec()}
	memory_bot["stuck_timer"] = 1.9
	memory_bot["macro_timer"] = 5.9
	manager._move_bot_towards(memory_bot, inside_goal, 3.8, 0.05, "walk")
	check(float(memory_bot.get("stuck_timer", 1.0)) == 0.0 and float(memory_bot.get("macro_timer", 1.0)) == 0.0,
		"door reassessment resets stuck recovery clocks before the stationary hold returns")

func door_commitment_exit_reversal() -> void:
	# Exits use the same commitment in the opposite direction: once the body is
	# in the frame, a reversed indoor target must wait for the outer safe side.
	var house_center := Vector3(-35.0, 0.0, -40.0)
	var door_center := Vector3(-34.85, 0.1, -35.75)
	var inside_goal := house_center + Vector3(0.0, 0.1, 0.0)
	var outside_goal := door_center + Vector3(0.0, 0.0, 7.0)
	var door6 := world.get_node("Casa abandonada 6 Door") as Door
	door6.set_open(true, false)
	if door6._tween != null:
		door6._tween.custom_step(1.0)
	world._server_door_states[door6.name] = true
	world._refresh_nav_door_caches()
	actor.position = door_center + Vector3(0.0, 0.0, -1.4)
	var b := bot()
	var reversed := false
	var reverse_z := 0.0
	var crossed_outside := false
	var backed_in_before_crossing := false
	var reversed_in := false
	for tick in 600:
		if not reversed and actor.position.z >= door_center.z - 0.10:
			reversed = true
			reverse_z = actor.position.z
		manager._move_bot_towards(b, inside_goal if reversed else outside_goal, 3.8, 0.05, "walk")
		if reversed:
			if actor.position.z >= door_center.z + 1.5:
				crossed_outside = true
			if not crossed_outside and actor.position.z <= reverse_z - 0.35:
				backed_in_before_crossing = true
				break
			if crossed_outside and actor.position.z <= door_center.z - 1.2:
				reversed_in = true
				break
		if tick % 3 == 0:
			await physics_frame
	print("door commitment exit: reversed=%s reverse_z=%.2f pos=%s crossed=%s backed_in=%s in=%s" %
		[reversed, reverse_z, actor.position, crossed_outside, backed_in_before_crossing, reversed_in])
	check(reversed, "door commitment exit reaches the doorway before the rehearsal reversal")
	check(crossed_outside and not backed_in_before_crossing,
		"door commitment exit finishes crossing before reconsidering (pos=%s crossed=%s backed_in=%s)" % [actor.position, crossed_outside, backed_in_before_crossing])
	check(reversed_in, "a stable indoor reversal is deliberately reconsidered after the safe exit")

func city_door_commitment_reversal(city: Node3D) -> void:
	# Same reversal in a rotated city facade: the commitment must be expressed
	# in the doorway's local in/out axis, never in world Z.
	var index := 11 # city_12, yaw PI
	var building: Node3D = city.buildings[index]
	var def: Dictionary = CityBlock.BUILDINGS[index]
	var door := building.get_node(str(def.id) + "_door") as Door
	door.set_open(true, false)
	if door._tween != null:
		door._tween.custom_step(1.0)
	world._server_door_states[door.name] = true
	world._refresh_nav_door_caches()
	var door_local := Vector3(0.15, 0.12, 6.08)
	var inside_goal := building.to_global(Vector3(0.15, 0.12, 2.4))
	var outside_goal := building.to_global(Vector3(0.15, 0.12, 9.6))
	actor.global_position = building.to_global(Vector3(0.15, 0.12, 8.35))
	var b := bot()
	var reversed := false
	var reverse_z := 0.0
	var crossed_inside := false
	var backed_out_before_crossing := false
	var reversed_out := false
	for tick in 600:
		var lc := building.to_local(actor.global_position)
		if not reversed and lc.z <= door_local.z:
			reversed = true
			reverse_z = lc.z
		manager._move_bot_towards(b, outside_goal if reversed else inside_goal, 3.8, 0.05, "walk")
		lc = building.to_local(actor.global_position)
		if reversed:
			if lc.z <= door_local.z - 1.1:
				crossed_inside = true
			if not crossed_inside and lc.z >= reverse_z + 0.35:
				backed_out_before_crossing = true
				break
			if crossed_inside and lc.z >= door_local.z + 1.6:
				reversed_out = true
				break
		if door._tween != null and door._tween.is_running():
			door._tween.custom_step(0.05)
		if tick % 3 == 0:
			await physics_frame
	print("city door commitment: reversed=%s reverse_z=%.2f local=%s crossed=%s backed_out=%s out=%s" %
		[reversed, reverse_z, building.to_local(actor.global_position), crossed_inside, backed_out_before_crossing, reversed_out])
	check(reversed, "rotated city door reaches the portal before the rehearsal reversal")
	check(crossed_inside and not backed_out_before_crossing,
		"rotated city door finishes entry before reconsidering (local=%s crossed=%s backed_out=%s)" % [building.to_local(actor.global_position), crossed_inside, backed_out_before_crossing])
	check(reversed_out, "rotated city door stable reversal is reconsidered after the safe crossing")

func mixed_building_departures(city: Node3D) -> void:
	world._remote_tent_pos = Vector3(460, 0, 0)
	world._create_tent_shell_colliders(world._remote_tent_pos, 120, "RaidTentWalls", "RaidTentRoof")
	await physics_frame
	await physics_frame
	for sample in [
		["live barn to military tent", Vector3(48.5, 2.25, 111.9), Vector3(460, .1, 0)],
		["house 4 to military tent", Vector3(42, .12, 26), Vector3(460, .1, 0)],
		["city room to clock-tower gun", city.buildings[10].to_global(Vector3(.5, .12, -1.8)), Vector3(41, 29.46, 750)],
	]:
		actor.global_position = sample[1]
		var b := bot()
		var goal: Vector3 = sample[2]
		var first: Vector3 = manager._resolve_building_interior_waypoint(b, actor.global_position, goal)
		check(first.distance_to(actor.global_position) < 30.0, sample[0] + " resolves the current exit first")
		var crossed := false
		for tick in 2400:
			var before := actor.global_position
			manager._move_bot_towards(b, goal, 6.2, .05, "run")
			var after := actor.global_position
			if before.distance_to(after) > .001:
				var query := PhysicsRayQueryParameters3D.create(before + Vector3.UP * .9, after + Vector3.UP * .9, 1)
				if not world.get_world_3d().direct_space_state.intersect_ray(query).is_empty(): crossed = true
			if after.distance_to(goal) < 1.0: break
			for door in get_nodes_in_group("doors"):
				if door._tween != null and door._tween.is_running(): door._tween.custom_step(.05)
			if tick % 3 == 0: await physics_frame
		check(actor.global_position.distance_to(goal) < 1.0, "%s reaches destination (pos=%s)" % [sample[0], actor.global_position])
		check(not crossed, sample[0] + " crosses no walls")

func hot_house_escape() -> void:
	var fire := Vector3(-20,0,30)
	var pit := WorldAction.new()
	world.add_child(pit)
	pit.position = fire
	pit.action_type = "light_campfire"
	world.world_actions_by_id["hot_house"] = pit
	check(world._net_campfire_lit("hot_house","TestHouseFire",fire),"house 10 fire is burning")
	var door := world.get_node("Casa abandonada 10 Door") as Door
	door.set_open(false,false)
	if door._tween != null: door._tween.custom_step(1.0)
	world._server_door_states[door.name] = false
	world._refresh_nav_door_caches()
	world.day_cycle = DayNightCycle.new()
	world.day_cycle.process_mode = Node.PROCESS_MODE_DISABLED
	world.day_cycle.time_of_day = 23.0
	world.add_child(world.day_cycle)
	manager._spawn_bot(manager.BOT_CONFIGS[1])
	var b: Dictionary = manager.bots[902]
	var carlos: Node3D = b.proxy
	carlos.position = Vector3(-20.5,.1,30.7)
	carlos.set_meta("proxy_health",14.0)
	b.merge({"pos":carlos.position,"health":14.0,"hide_timer":5.0,"sleeping":true},true)
	var st: SurvivalStats = b.vstats
	st.body_temperature = 37.95
	var crossed := 0
	var through_door := true
	var min_hp := float(b.health)
	for i in 400:
		var before := carlos.position
		manager._tick_bot(b,.05)
		min_hp = minf(min_hp,st.health)
		if st.dead: break
		if world._is_player_in_house(before) != world._is_player_in_house(carlos.position):
			crossed += 1
			through_door = through_door and door.is_open and absf(carlos.position.x + 20.0) < 1.0 and carlos.position.z > 33.0
		if door._tween != null and door._tween.is_running(): door._tween.custom_step(.05)
		if i % 5 == 0: await physics_frame
	print("Hot house 10: crossings=%d min_hp=%.2f final_hp=%.2f temp=%.2f" % [crossed,min_hp,st.health,st.body_temperature])
	check(crossed == 1 and through_door and not world._is_player_in_house(carlos.position),
		"hot house 10: escapes through the door once (pos=%s crossings=%s)" % [carlos.position,crossed])
	check(not st.dead and st.body_temperature < 37.8 and st.health > min_hp and min_hp < 14.0,
		"hot house 10: thermal damage stops and health recovers (min=%.2f hp=%.2f temp=%.2f)" % [min_hp,st.health,st.body_temperature])
	# Same exposure without an escape: the fatal tick must name the damage.
	carlos.position = fire + Vector3(1,0,0)
	b.health = .04
	st.dead = false
	st.body_temperature = 37.95
	manager._bot_survival_tick(b,.05)
	check(b.get("death_cause") == "heatstroke","fatal moderate overheating is not an unexplained death")

func run() -> void:
	world = World.new()
	root.add_child(world)
	current_scene = world
	world._register_server_house_blockers()
	world.VillageArchitecture.fences(world, true)
	for h in world._HOUSE_SHELL_LAYOUT:
		world._create_house(Vector3(h[2],0,h[3]),h[0],h[1],h[4],h[5],h[6],true)
	var barns := [Vector3(45,0,120),Vector3(-340,0,280)] + world.SouthValley.BARNS
	for origin in barns:
		world._create_barn_shell_colliders(origin,str(origin.x))
	var city := preload("res://scripts/CityBlock.gd").new()
	city.position = CityExpansion.CENTER
	world.add_child(city)
	for idx in CityBlock.BUILDINGS.size():
		var building := city.load_building(idx)
		var def: Dictionary = CityBlock.BUILDINGS[idx]
		var door := building.get_node(str(def.id)+"_door") as Door
		var fp: Vector2 = def.get("footprint",Vector2(6,6))
		var yaw := float(def.yaw)
		var i := world._register_wildlife_blocker(building.global_position,fp.length())
		var out := Vector3.BACK.rotated(Vector3.UP,yaw)
		world.wildlife_blockers[i].merge({"door":door,"door_name":str(door.name),"door_pos":door.global_position,"door_center":building.to_global(Vector3(.15,.12,6.08)),"door_out_dir":Vector2(out.x,out.z),"city_building_index":idx,"building_yaw":yaw,"house_bounds":Rect2(Vector2(building.global_position.x-fp.x,building.global_position.z-fp.y),fp*2)},true)
	world.bot_nav = NavPathfinding.new() if "--fallback-nav" in OS.get_cmdline_user_args() else world._new_nav_pathfinding()
	print("HOUSE_NAV ", "GDScript" if "--fallback-nav" in OS.get_cmdline_user_args() else world.bot_nav.get_class())
	world.bot_nav.build(world.wildlife_blockers,[])
	world.wolf_nav = world.bot_nav
	world.nav = world.bot_nav
	world._refresh_nav_door_caches()
	manager = Manager.new()
	root.add_child(manager)
	manager.world = world
	actor = Node3D.new()
	root.add_child(actor)
	await physics_frame
	await physics_frame
	await door_commitment_reversal()
	await door_commitment_exit_reversal()
	await city_door_commitment_reversal(city)
	if "--door-commit-only" in OS.get_cmdline_user_args():
		print("BotHouseTraversal door commitment: checks=%d errors=%d" % [checks, errors])
		actor.free(); manager.free(); world.free()
		quit(1 if errors else 0)
		return
	# Rebuilding the door cache must never open a straight path through a
	# fence. Exercise the actual bot steps as well as the grid route.
	for mid: Vector3 in [Vector3(-8,.1,0), Vector3(16,.1,40)]:
		var left := mid + Vector3.LEFT * 4
		var right := mid + Vector3.RIGHT * 4
		check(not world.bot_nav._is_path_clear(left,right), "Fence survives door updates at " + str(mid))
		actor.position = left
		await travel(right, "Around the village fence at " + str(mid))
		await travel(left, "Return around the village fence at " + str(mid))
	for h in world._HOUSE_SHELL_LAYOUT:
		var center := Vector3(h[2],0,h[3])
		var target := center+Vector3(0,0,-1)
		for offset in [Vector3(0,0,-h[5]*.5-5),Vector3(h[4]*.5+5,0,0)]:
			var door := world.get_node(str(h[0])+" Door") as Door
			door.set_open(false,false)
			if door._tween != null: door._tween.custom_step(1.0)
			world._server_door_states[door.name] = false
			world._refresh_nav_door_caches()
			actor.position = center+offset
			await travel(target,str(h[1])+" enter "+str(offset))
			check(door.is_open,str(h[1])+" opened door")
			# Another survivor closes the door while the bot is in the room.
			door.set_open(false,false)
			if door._tween != null: door._tween.custom_step(1.0)
			world._server_door_states[door.name] = false
			world._refresh_nav_door_caches()
			await travel(center+offset,str(h[1])+" exit")
			check(door.is_open,str(h[1])+" reopens door from inside")
		var wall_out := center+Vector3(h[4]*.5+.8,0,0)
		var item_in := center+Vector3(h[4]*.5-.8,.3,0)
		check(manager._is_step_blocked(center+Vector3(h[4]*.5+.4,0,0),center+Vector3(h[4]*.5-.3,0,0)),str(h[1])+" margin escape never enters through a wall")
		check(not manager._bot_can_reach_loot(wall_out,item_in),str(h[1])+" cannot loot through side wall")
		check(manager._bot_can_reach_loot(center,center+Vector3(.5,.3,0)),str(h[1])+" can collect reachable interior loot")
		actor.position = wall_out
		actor.set_meta("saved_inventory",[])
		var entry := {"id":str(h[1])+"_test_loot","name":"Palo","type":"material","weight":.1,"qty":1,"pos":item_in}
		world._dropped_items = [entry]
		var looter := bot()
		manager._collect_loot_entry(looter,entry)
		check(world._dropped_items.size()==1 and actor.get_meta("saved_inventory").is_empty(),str(h[1])+" outside collection keeps item in world")
		await travel(center,str(h[1])+" goes inside to loot")
		await travel(center+Vector3(h[4]*.5-1.3,0,0),str(h[1])+" approaches interior item")
		manager._collect_loot_entry(looter,entry)
		check(world._dropped_items.is_empty() and manager._bot_item_count(actor,"Palo")==1,str(h[1])+" interior loot transfers once to inventory")
	# Live hypothermia regression: Kael was INSIDE Casa 8 at (-40.6,-7.9)
	# while the thermal refuge target was inside Casa 1. The resolver iterated
	# Casa 1 first and aimed through Casa 8's wall; he oscillated there until
	# nav_blocked and then froze. The current building's exit must be resolved
	# before any destination-house entrance.
	actor.position = Vector3(-40.6, 0.1, -7.9)
	var kael_probe := bot()
	var kael_goal := Vector3(-23.0, 0.1, -17.0)
	var kael_wp: Vector3 = manager._resolve_door_approach_goal(kael_probe, actor.position, kael_goal)
	check(kael_wp.x < -35.0 and kael_wp.z > -5.0,
		"casa8->casa1: resolver exits current Casa 8 before entering Casa 1 (wp=%s)" % kael_wp)
	await travel(kael_goal, "casa8 interior reaches Casa 1 refuge")
	# Casa 6's centre is farther than the outdoor-nav cutoff from its door.
	# Once aligned with an open door the bot must cross the inner jamb waypoint;
	# the coarse exterior path must not pull it back out of the doorway.
	var door6 := world.get_node("Casa abandonada 6 Door") as Door
	door6.set_open(true, false)
	if door6._tween != null: door6._tween.custom_step(1.0)
	world._server_door_states[door6.name] = true
	world._refresh_nav_door_caches()
	actor.position = Vector3(-34.85, 0.1, -35.2)
	await travel(Vector3(-35.0, 0.1, -40.0), "casa6 aligned open doorway enters")
	# Carlos' wet/cold live approach did not start perfectly centred: the outdoor
	# path reached the Casa 6 jamb around x=-35.4. Once aligned, exterior nav and
	# facade repulsion must not retake control and pendulum the bot out of the
	# doorway; the portal crossing stays committed until the real interior.
	actor.position = Vector3(55.0, 0.1, 68.2)
	await travel(Vector3(-35.0, 0.1, -40.0), "casa6 live off-centre approach enters")
	for idx in CityBlock.BUILDINGS.size():
		var building: Node3D = city.buildings[idx]
		actor.position = building.to_global(Vector3(0,.12,-11))
		await travel(building.to_global(Vector3(.15,.12,4.6)),building.name+" enter from rear")
		await travel(building.to_global(Vector3(11,.12,0)),building.name+" exit to side")
	# Regression from the live dehydration death: Elena was pinned upstairs in
	# city_06 beside the upper sofa at local (-1.5,3.92,-0.3). From that exact
	# pocket the bot must still reach the landing, descend and leave the house.
	var city06: Node3D = city.buildings[5]
	actor.position = city06.to_global(Vector3(-1.5,3.92,-0.3))
	await travel(city06.to_global(Vector3(11,.12,0)),"city_06 upper floor sofa pocket exits")
	# Live regression after the dry-nav deploy: Carlos/Kael were stuck in the
	# same upper sofa pocket at local ~=(-1.6,3.92,-0.7), but their real goal
	# was a distant explore target southwest of the city, not the side-exit
	# probe above. The descent must not depend on the caller choosing a kinder
	# outdoor destination.
	actor.position = city06.to_global(Vector3(-1.6,3.92,-0.7))
	await travel(Vector3(36.0,0.1,556.0),"city_06 upper sofa pocket reaches distant explore goal")
	# Elena died in the ground floor of city_11 (rotated PI) around local
	# ~(0.2,0.12,-1.1): the drink/explore route toward the southwest never
	# left the house and ended in a stuck_window nav veto.
	var city11: Node3D = city.buildings[10]
	actor.position = city11.to_global(Vector3(0.2,0.12,-1.1))
	await travel(Vector3(34.0,0.1,706.0),"city_11 ground floor reaches live drink goal")
	# Live regression: Kael remained running in city_03 (rotated PI, flat roof)
	# around local (-1.1,3.92,-0.1). Both mirrored flat-roof variants must
	# descend from that pocket instead of oscillating on the landing.
	for idx in [2,3]:
		var cb: Node3D = city.buildings[idx]
		actor.position = cb.to_global(Vector3(-1.1,3.92,-0.1))
		await travel(cb.to_global(Vector3(11,.12,0)),"city_%02d rotated upper pocket exits" % (idx+1))
	# Ataulfo's live city_15 trap was the opposite bedroom pocket, local
	# (2.4,3.92,-0.6): furniture and the stair partition make the direct landing
	# vector cross solid geometry. The descent must use the positive-z lane,
	# pass west of the obstruction and only then cross the upper corridor.
	var city15: Node3D = city.buildings[14]
	actor.position = city15.to_global(Vector3(2.4,3.92,-0.6))
	await travel(city15.to_global(Vector3(11,.12,0)),"city_15 live upper bedroom pocket exits")
	for origin: Vector3 in barns:
		for side in [-1,1]:
			# The stall, ladder and timber uprights interrupt the direct
			# line to loot on either side of the central aisle.
			for target in [Vector3.ZERO, Vector3(-1.7,0,-4.8), Vector3(2.9,0,4.7)]:
				actor.position = origin+Vector3(9,0,side*6)
				await travel(origin+target,"barn %s enter %s to %s" % [origin,side,target])
				await travel(origin+Vector3(-9,0,side*6),"barn %s exit %s from %s" % [origin,side,target])
	await city_drink_escape(city)
	await hot_house_escape()
	await mixed_building_departures(city)
	print("BotHouseTraversal: checks=%d errors=%d" % [checks,errors])
	actor.free(); manager.free(); world.free()
	quit(1 if errors else 0)
