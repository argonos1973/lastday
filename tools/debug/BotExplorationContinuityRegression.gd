extends "res://tools/debug/BotDaySurvivalSimRegression.gd"
## Production decisions and memory, with the daylight simulation's flat, empty world.

func run() -> void:
	seed(514)
	var env := _new_world(12.0, 18.0)
	var mgr: DayMgr = env.mgr
	var b: Dictionary = mgr.bots[902]
	var start := Vector3(80, .4, 35)
	var second := Vector3(160, .4, 35)
	var wood := Vector3(125, .4, 90)
	var supplies := [_knife(), {"name":"Botella de agua llena","type":"water","use_value":45.0,"quantity":2},
		{"name":"Carne seca","type":"food","use_value":30.0,"quantity":2}]
	_place_bot(b, start, {"inventory":supplies})
	b.camp_spot = Vector3(-80,.4,35)
	mgr._poi_cache_built = true
	mgr._poi_cache = [{"kind":"house","pos":start}, {"kind":"house","pos":second}, {"kind":"wild","pos":wood}]
	mgr._mark_poi_visited(b, second)
	mgr._mark_poi_visited(b, wood)
	mgr._mark_poi_visited(b, start)
	var before: Array = b._mem.visited.duplicate()
	var house_step := {"action":"explore", "mode":"poi", "only_kinds":["house"]}
	check(mgr._ai_goal_intended_pos(b, house_step) == second, "preview selects the oldest eligible house")
	check(mgr._ai_goal_intended_pos(b, house_step) == second and b._mem.visited == before,
		"repeated house-only planning leaves house and forest history intact")
	mgr._mark_poi_visited(b, second)
	check(mgr._ai_goal_intended_pos(b, house_step) == start, "actual arrival rotates the next repeated destination")
	check(b._mem.exploration_regions.values().reduce(func(a, c): return a+c, 0) == 3,
		"repeat arrivals do not inflate the number of distinct discoveries")

	# A free exploration stop away from an unbuilt camp. Walk the first
	# metres towards the second site through the regular survival tick.
	b.ai_directive = {}
	b.explore_target = start
	b.explore_dwell = 0.0
	b._mem.visited = [mgr._poi_id(mgr._poi_cache[2])]
	for i in 80:
		mgr._tick_bot(b, .25)
		if b.explore_target == second and (b.proxy as Node3D).position.x > start.x + 1.0:
			break
	check(b.explore_target == second and (b.proxy as Node3D).position.x > start.x + 1.0,
		"after arriving and dwelling away from camp the bot walks on towards the unvisited house, act=%s target=%s" % [b._act,b.explore_target])
	b.explore_target = Vector3.INF
	b.explore_dwell = 0.0
	mgr._tick_bot(b,.25)
	check(b._act == "settle", "a bot between outings can still return to its building site")

	# Same physical site, two valid POI names: log the actual goal once.
	mgr._poi_cache.append({"kind":"military","pos":second})
	b.ai_directive = {"mode":"poi","_dest_id":"military:160:35"}
	b.explore_target = second
	b._mem.unreachable_pois = {}
	b._mem.events = []
	mgr._abandon_unreachable_goal(b, second, "stuck_window")
	var unreachable: Dictionary = b._mem.unreachable_pois
	check(unreachable.size() == 1 and int(unreachable.get("military:160:35", {}).get("n", 0)) == 1,
		"one failed movement records one strike for the specified POI at shared coordinates")
	check(b._mem.events.filter(func(e): return e.get("type") == "goal_unreachable").size() == 1,
		"the monitor receives one failure event")
	b.explore_target = wood
	b._s_loot = {"pos":wood,"name":"Venda","id":"unrelated"}
	b.ai_directive = {}
	mgr._abandon_unreachable_goal(b, start, "stuck_window")
	check(b.explore_target == wood and not mgr._is_goal_blacklisted(b, wood) and
		not unreachable.has("wild:125:90") and b._s_loot.get("id") == "unrelated",
		"failed route preserves the unrelated expedition and loot")
	var memory_file := "user://bot_exploration_regression_%d.json" % OS.get_process_id()
	mgr.memory_path = memory_file
	mgr.force_memory_io = true
	b._mem.score_reset_v = 1
	mgr._ai_save_memory()
	mgr._ai_flush_writes()
	var recorded: Array = b._mem.visited.duplicate()
	b._mem.visited = []
	mgr._ai_load_memory()
	check(b._mem.visited == recorded, "save/load preserves the exploration order")
	var saved: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(memory_file))
	var legacy: Dictionary = saved.bots["902"]
	legacy.erase("visited")
	legacy.known_locations = {"house:80:35":{"visits":2},"wild:125:90":{"visits":0}}
	var out := FileAccess.open(memory_file, FileAccess.WRITE)
	out.store_string(JSON.stringify(saved))
	out.close()
	mgr._ai_load_memory()
	check(b._mem.visited == ["house:80:35"], "legacy memory recovers visits without promoting sightings")
	mgr.force_memory_io = false
	DirAccess.remove_absolute(memory_file)
	env.world.free()
	env.net.free()
	print("BotExplorationContinuityRegression errors=", failures)
	quit(int(failures > 0))
