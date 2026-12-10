extends SceneTree
class Manager extends "res://scripts/SurvivorBotManager.gd":
	var loot_item_builds := 0
	var supply_checks := 0
	var denied_supply := Vector3.INF
	func _bot_supply_goal_allowed(_b: Dictionary, goal: Vector3) -> bool:
		supply_checks += 1
		return goal != denied_supply
	func _loot_entry_item_dict(entry: Dictionary) -> Dictionary:
		loot_item_builds += 1
		return super._loot_entry_item_dict(entry)
	func _peer_id_for_actor(actor: Node3D) -> int:
		return int(actor.get_meta("peer_id", 0))
	var los := true
	func _has_clear_shot(_a: Vector3, _b: Vector3) -> bool: return los
class LootWorld extends Node3D:
	var _dropped_items: Array = []
	var _depleted_action_ids: Array = []
	var _pickup_claims := {}
	var _pickup_claim_until := {}
	var world_actions_by_id := {}
	func is_action_depleted(id: String) -> bool:
		return _depleted_action_ids.has(id)

class WaterWorld extends LootWorld:
	var water_queries := 0
	var day_cycle = null
	func _default_river_segments() -> Array:
		water_queries += 1
		if has_meta("custom_segs"):
			return get_meta("custom_segs")
		return [{"center":Vector3(6, 0, 0), "size":Vector2(14, 7)},
			{"center":Vector3(100, 0, 0), "size":Vector2(14, 7)}]

func test_preventive_water(manager: Manager, proxy: Node3D) -> void:
	var world := WaterWorld.new()
	root.add_child(world)
	manager.world = world
	proxy.global_position = Vector3.ZERO
	var bot := {"bot_id":901, "proxy":proxy, "thirst":60.0}
	var first := manager._preventive_water_pos(bot)
	check(first.is_finite(), "preventive search finds an actual river bank")
	for i in 120:
		check(manager._preventive_water_pos(bot) == first, "stationary prevention retains the chosen bank")
	check(world.water_queries == 1, "120 stationary checks share one full water search")
	proxy.global_position = Vector3(4, 0, 0)
	var moved := manager._preventive_water_pos(bot)
	check(world.water_queries == 2 and moved != first, "travel invalidates the old bank projection")
	bot["_bad_water"] = [{"pos":moved, "until":Time.get_ticks_msec()/1000.0 + 30.0}]
	var alternate := manager._preventive_water_pos(bot)
	check(world.water_queries == 3 and alternate.distance_to(moved) > 12.0, "new unreachable veto invalidates the cached bank immediately")
	bot["thirst"] = 10.0
	var urgent := manager._preventive_water_pos(bot)
	check(world.water_queries == 4 and urgent == manager._nearest_water_pos(proxy.global_position, bot),
		"critical thirst immediately refreshes using the existing urgent water-selection rules")
	var latest := Time.get_ticks_msec()/1000.0 + 120.0
	bot["_bad_water"] = [{"pos":moved, "until":latest}, {"pos":alternate, "until":latest - 20.0}]
	check(manager._nearest_water_pos(proxy.global_position, bot) == alternate,
		"when both accesses failed, critical thirst retries the older failure rather than looping on the nearest")
	bot["_mem"] = {"known_locations":{"water:a":{"pos":[moved.x, 0, moved.z]}, "water:b":{"pos":[30,0,25]}}}
	check(manager._known_water_pos(bot) == Vector3(30,0,25), "a nearer failed water report does not hide another lead")
	check(manager._bot_drink_destination(bot) == Vector3(30,0,25),
		"an untried report wins over repeating a blocked physical access")
	bot["thirst"] = 25.0
	manager.denied_supply = Vector3(30, 0, 25)
	check(manager._known_water_pos(bot) == Vector3.INF,
		"non-critical thirst skips disallowed water reports so scan cooldown holds")
	manager.denied_supply = Vector3.INF
	var seg_a := {"center":Vector3(14, 0, 0), "size":Vector2(8, 6)}
	var seg_b := {"center":Vector3(32, 0, 0), "size":Vector2(8, 6)}
	var seg_orth := {"center":Vector3(0, 0, 38), "size":Vector2(8, 6)}
	var custom_segs := [seg_a, seg_b, seg_orth]
	world.set_meta("custom_segs", custom_segs)
	bot["thirst"] = 10.0
	proxy.global_position = Vector3.ZERO
	bot["_bad_water"] = [{"pos":Vector3(14, 0, 0), "until":latest}]
	check(manager._nearest_water_pos(Vector3.ZERO, bot).z > 20.0,
		"critical thirst avoids another segment along the same blocked bank when an orthogonal source exists")
	world.remove_meta("custom_segs")
	proxy.global_position = Vector3(4, 0, 0)
	bot["thirst"] = 60.0
	bot["_bad_water"] = []
	manager._preventive_water_pos(bot)
	var before := world.water_queries
	manager.denied_supply = moved
	check(manager._preventive_water_pos(bot) != moved and world.water_queries == before + 1,
		"losing light or supply permission invalidates a cached destination")
	manager.denied_supply = Vector3.INF
	before = world.water_queries
	OS.delay_msec(550)
	check(manager._preventive_water_pos(bot) == moved and world.water_queries == before + 1,
		"stationary cache refreshes and notices a newly available destination")
	manager.world = null
	world.free()

func test_loot_search(manager: Manager, proxy: Node3D) -> void:
	var world := LootWorld.new()
	root.add_child(world)
	manager.world = world
	proxy.set_meta("saved_inventory", [])
	var bot := {"bot_id": 901, "proxy": proxy, "backpack": "Mochila militar", "hunger": 90.0, "health": 100.0}
	var near := {"id": "near", "name": "Fusil de asalto", "type": "weapon_rifle", "weight": 3.6, "qty": 1, "pos": [28.0, 0.0, 0.0]}
	world._dropped_items = [near]
	var chosen := manager._find_nearby_valuable_loot(bot, 28.0)
	check(chosen.get("id") == "near", "loot exactly at the radius remains reachable")
	for i in range(2000):
		var far := near.duplicate(true)
		far["id"] = "far_%d" % i
		far["pos"] = [60.0 + i, 0.0, 0.0]
		world._dropped_items.append(far)
	manager.loot_item_builds = 0
	check(manager._find_nearby_valuable_loot(bot, 28.0) == chosen, "distant drops cannot change the selected local loot")
	check(manager.loot_item_builds == 1, "thousands of distant drops do not trigger recipe/inventory evaluations")
	world._dropped_items = [near]
	near["pos"] = [28.01, 0.0, 0.0]
	check(manager._find_nearby_valuable_loot(bot, 28.0).is_empty(), "loot just outside the radius is excluded")
	near["pos"] = [18.0, 35.0, 0.0]
	check(manager._find_nearby_valuable_loot(bot, 28.0).get("id") == "near", "upper floors remain reachable beyond the spherical radius")
	near["pos"] = [18.01, 3.0, 0.0]
	check(manager._find_nearby_valuable_loot(bot, 28.0).is_empty(), "upper-floor loot requires proximity to the building")
	near["pos"] = [3.0, 0.0, 0.0]
	world._pickup_claims["near"] = 902
	world._pickup_claim_until["near"] = Time.get_ticks_msec() + 10000
	check(manager._find_nearby_valuable_loot(bot, 28.0).is_empty(), "another bot's live claim still prevents selection")
	world._pickup_claims.clear()
	near["weight"] = 1000.0
	check(manager._find_nearby_valuable_loot(bot, 28.0).is_empty(), "nearby loot must still fit in the inventory")
	near["weight"] = 3.6
	world._depleted_action_ids.append("near")
	check(manager._find_nearby_valuable_loot(bot, 28.0).is_empty(), "depleted loot remains excluded")
	manager.world = null
	world.free()

func test_forage_search(manager: Manager, proxy: Node3D) -> void:
	var world := LootWorld.new()
	root.add_child(world)
	manager.world = world
	proxy.global_position = Vector3.ZERO
	var bot := {"bot_id": 901, "proxy": proxy, "hunger": 20.0, "health": 100.0}
	for index in range(2002):
		var action := WorldAction.new()
		action.action_id = str(index)
		action.action_type = "pick_fruit" if index == 1 else "eat_food"
		action.position = Vector3(4, 0, 0) if index == 0 else Vector3(2, 0, 0) if index == 1 else Vector3(100 + index, 0, 0)
		world.add_child(action)
		world.world_actions_by_id[str(index)] = action
	manager.supply_checks = 0
	check(manager._find_forage_target(bot, 20.0).get("id") == "0", "near mushrooms retain priority over nearer fruit")
	check(manager.supply_checks == 1, "two thousand distant foods trigger no supply/lighting evaluations")
	var ground_food: WorldAction = world.world_actions_by_id["0"]
	bot.hunger = 2.0
	ground_food.position = Vector3(95, 0, 0)
	check(manager._find_forage_target(bot, 100.0).get("id") == "1", "starving bot harvests nearby ripe fruit instead of travelling 95 m for a mushroom")
	bot.hunger = 20.0
	ground_food.position = Vector3(4, 0, 0)
	ground_food.set_meta("item_name", "Pez ensartado")
	check(manager._find_forage_target(bot, 20.0).get("id") == "1", "uncooked skewer on ground does not divert bot from fruit")
	manager._bot_forage_complete(bot, {"kind":"eat", "id":"0", "name":"comida"})
	check(bot.hunger == 20.0 and world._depleted_action_ids.is_empty(), "stale forage job cannot eat a raw skewer")
	ground_food.remove_meta("item_name")
	world._depleted_action_ids.append("0")
	check(manager._find_forage_target(bot, 20.0).get("id") == "1", "fruit becomes available after mushroom depletion")
	world._pickup_claims["1"] = 902
	world._pickup_claim_until["1"] = Time.get_ticks_msec() + 30000
	check(manager._find_forage_target(bot, 20.0).is_empty(), "forage respects another actor's reservation")
	world._pickup_claim_until["1"] = Time.get_ticks_msec() - 1
	check(manager._find_forage_target(bot, 20.0).get("id") == "1", "expired fruit reservation does not hide a meal")
	world._depleted_action_ids.clear()
	world._pickup_claims["0"] = bot.bot_id
	world._pickup_claim_until["0"] = Time.get_ticks_msec() + 30000
	check(manager._find_forage_target(bot, 20.0).get("id") == "0", "a bot may eat the food it already reserved for loot")
	world._pickup_claims.clear()
	world._depleted_action_ids.clear()
	manager.denied_supply = Vector3(4, 0, 0)
	check(manager._find_forage_target(bot, 20.0).get("id") == "1", "local light/safety restrictions still reject food")
	world.world_actions_by_id["1"].set_meta("fruit_ready_time", Time.get_unix_time_from_system() + 60.0)
	check(manager._find_forage_target(bot, 20.0).is_empty(), "unripe fruit remains unavailable")
	manager.denied_supply = Vector3.INF
	world.world_actions_by_id["0"].position = Vector3(20, 0, 0)
	check(manager._find_forage_target(bot, 20.0).is_empty(), "forage preserves its strict radius boundary")
	world.world_actions_by_id["0"].position = Vector3(19.99, 0, 0)
	check(manager._find_forage_target(bot, 20.0).get("id") == "0", "food just inside the radius is reachable")
	world.world_actions_by_id["0"].position = Vector3(0, 21, 0)
	check(manager._find_forage_target(bot, 20.0).is_empty(), "forage distance includes height")
	manager.world = null
	world.free()
var errors := 0
func check(ok: bool, label: String):
	if not ok:
		errors += 1
		push_error(label)
func _initialize(): call_deferred("run")
func run():
	var manager := Manager.new()
	root.add_child(manager)
	var actor := Node3D.new()
	root.add_child(actor)
	test_forage_search(manager, actor)
	test_preventive_water(manager, actor)
	var meal := {"name":"Carne asada","type":"food","quantity":1,"weight":.42,"use_value":25.0}
	actor.set_meta("saved_inventory",[meal.duplicate(true)])
	check(manager._take_peace_gift(actor).is_empty(), "never give away last meal")
	actor.set_meta("saved_inventory",[meal.duplicate(true),meal.duplicate(true)])
	var gift := manager._take_peace_gift(actor)
	check(gift.get("use_value") == 25.0 and gift.get("weight") == .42 and gift.get("quantity") == 1, "food keeps actual value and weight")
	check((actor.get_meta("saved_inventory") as Array).size() == 1, "separate stacks retain one meal")
	actor.set_meta("saved_inventory",[{"name":"Vendaje","type":"medical","quantity":2,"weight":.1,"use_value":0.0}])
	gift = manager._take_peace_gift(actor)
	check(gift.get("type") == "medical" and gift.get("weight") == .1, "bandage remains medical")
	check(actor.get_meta("saved_inventory")[0].quantity == 1, "exactly one bandage removed")
	actor.set_meta("peer_id",7)
	var b := {"last_heard_until":Time.get_ticks_msec()/1000.0+10.0,"last_heard_pos":Vector3.ZERO,"last_heard_actor":8}
	check(not manager._can_bot_hear_actor(b,actor,5.0), "another shooter's sound does not reveal silent actor")
	b.last_heard_actor = 7
	check(manager._can_bot_hear_actor(b,actor,5.0), "identified shooter is heard")
	b.last_heard_actor = 8
	actor.set_meta("moving",true)
	check(manager._can_bot_hear_actor(b,actor,5.0), "actual footsteps remain audible")
	# Percepcion honesta: vista exige alcance + linea de vision; oido exige pista sonora
	var me := Node3D.new()
	root.add_child(me)
	var bp := {"proxy": me, "bot_id": 901, "last_heard_until": 0.0, "last_heard_pos": Vector3.INF, "last_heard_actor": 0}
	actor.set_meta("moving", false)
	actor.position = Vector3(8, 0, 0)
	manager.los = false
	check(not manager._bot_perceives_actor(bp, actor, 52.0), "still actor 8 m behind a wall is not perceived")
	manager.los = true
	check(manager._bot_perceives_actor(bp, actor, 52.0), "same actor with line of sight is perceived")
	actor.position = Vector3(80, 0, 0)
	check(not manager._bot_perceives_actor(bp, actor, 52.0), "actor beyond visual range is not perceived even in the open")
	actor.set_meta("crouching", true)
	actor.position = Vector3(40, 0, 0)
	check(not manager._bot_perceives_actor(bp, actor, 52.0), "crouched actor at 40 m is harder to spot")
	actor.set_meta("crouching", false)
	# Valor aparente: mochila/arma/ropa visibles, jamas el inventario
	actor.set_meta("saved_inventory", [meal.duplicate(true), meal.duplicate(true), meal.duplicate(true), meal.duplicate(true), meal.duplicate(true), meal.duplicate(true)])
	check(is_equal_approx(manager._bot_observed_loot_value(bp, actor, 0), 0.0), "inventory contents are invisible to an observer")
	actor.set_meta("saved_backpack", "Mochila militar")
	actor.set_meta("saved_held_item", "Fusil de asalto")
	actor.set_meta("saved_clothing", "Chaqueta,Pantalon")
	check(is_equal_approx(manager._bot_observed_loot_value(bp, actor, 0), 5.0 + 4.0 + 1.2), "visible backpack + rifle + clothes define apparent value")
	# Vulnerabilidad aparente: postura o herida presenciada, no proxy_health
	actor.set_meta("proxy_health", 3.0)
	check(not manager._bot_observed_vulnerable(bp, actor, 7), "low internal health alone does not look vulnerable")
	bp["_seen_wounded"] = {7: Time.get_ticks_msec()}
	check(manager._bot_observed_vulnerable(bp, actor, 7), "a witnessed wound does")
	bp["_seen_wounded"] = {}
	actor.set_meta("saved_sleeping", true)
	check(manager._bot_observed_vulnerable(bp, actor, 7), "a sleeping survivor looks vulnerable")
	# Horario unico: mismas fases para el mundo y para los bots
	check(DayNightCycle.is_night_at(21.5) and not DayNightCycle.is_night_at(21.4) and DayNightCycle.is_night_at(5.9) and not DayNightCycle.is_night_at(6.0),
		"clock night is 21:30-06:00 from a single definition")
	check(DayNightCycle.phase_at(12.0) == "day" and DayNightCycle.phase_at(17.0) == "prep" and DayNightCycle.phase_at(20.0) == "dusk"
			and DayNightCycle.phase_at(23.0) == "night" and DayNightCycle.phase_at(6.3) == "dawn", "day phases: dawn/day/prep/dusk/night")
	check(not DayNightCycle.is_dark_at(19.4) and not DayNightCycle.is_dark_at(20.0) and DayNightCycle.is_dark_at(21.0),
		"dusk keeps usable light at 20:00 and turns dark near its end")
	check(DayNightCycle.is_dark_at(20.4, 1.0) and not DayNightCycle.is_dark_at(20.4, 0.0), "a storm brings darkness earlier at dusk")
	check(not DayNightCycle.is_dark_at(13.0, 1.0), "a storm at midday is not night")
	var prev_light := 2.0
	var monotonic := true
	for i in range(41):
		var lt := DayNightCycle.light_amount_at(19.5 + float(i) * 0.05)
		if lt > prev_light + 0.0001:
			monotonic = false
		prev_light = lt
	check(monotonic and prev_light == 0.0, "light falls smoothly through dusk with no jumps")
	test_loot_search(manager, me)
	me.free()
	actor.free()
	manager.free()
	print("BOT_SURVIVAL_PERCEPTION errors=",errors)
	quit(errors)
