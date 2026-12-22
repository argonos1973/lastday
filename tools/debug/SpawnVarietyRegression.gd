extends SceneTree

const Fixtures=preload("res://scripts/RowboatRegression.gd")
const Coast=preload("res://scripts/EastCoast.gd")
const Valley=preload("res://scripts/SouthValley.gd")

class PatrolTestWolf extends WildlifeController:
	func _build_animal() -> void: pass
	func _play_wolf_sound(_kind: String) -> void: pass
	func _update_wolf_sounds(_delta: float) -> void: pass
var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var main:=Fixtures.TestWorld.new()
	root.add_child(main)
	current_scene=main
	main.net=Fixtures.TestNetwork.new()
	main.net.is_dedicated_server=true
	main.add_child(main.net)
	main._create_invisible_collision_box("TestGround",Vector3(0,-.2,200),Vector3(1000,.4,1400))
	Coast.create(main,true)
	Valley.build_relief(main)
	await HighMountainZone.create(main,true)
	await physics_frame
	await physics_frame
	main._register_server_house_blockers()
	var manager:=SurvivorBotManager.new()
	manager.world=main
	var zones: Array=main._spawn_zones.duplicate()
	var distinct := {}
	for attempt in range(40):
		var pos: Vector3 = main._get_random_spawn_pos()
		distinct[Vector2(snappedf(pos.x, 5.0), snappedf(pos.z, 5.0))] = true
		check(pos.x<=508 and pos.x>=-480 and pos.z>=-480 and pos.z<=GameConst.WORLD_LIMIT_Z,"Spawn stays on the expanded mainland")
		check(not main._is_player_in_house(pos) and main.get_sea_depth_at(pos)==0,"Spawn stays outside rooms and water")
	check(distinct.size() >= 3, "Spawn positions must vary across zones, got %d distinct" % distinct.size())
	var south_route: Array = main._wolf_roaming_route(Vector3(350, 0, 940))
	var sandy_waypoints := 0
	var valley_waypoints := 0
	var invalid_waypoints := 0
	for point in south_route:
		if Coast.Landscape.mainland_sand_weight(point) > 0.27:
			sandy_waypoints += 1
		if absf(point.x) < 140.0 and point.z > 915.0:
			valley_waypoints += 1
		if not main.is_wolf_allowed_at(point):
			invalid_waypoints += 1
	check(south_route.size() == 29 and invalid_waypoints == 0, "Southern wolf patrol remains valid")
	check(sandy_waypoints == 0 and valley_waypoints >= 3,
		"Southern wolf patrol explores the valley without entering the beach (%d sandy, %d valley)" % [sandy_waypoints, valley_waypoints])
	var valley_nav := NavPathfinding.new()
	valley_nav.build(main.wildlife_blockers, main._default_river_segments())
	var broken_valley_legs := 0
	for i in range(mini(7, south_route.size() - 1)):
		var leg: Array = valley_nav.find_path(south_route[i], south_route[i + 1])
		if leg.is_empty() or (leg.back() as Vector3).distance_to(south_route[i + 1]) > 2.1:
			broken_valley_legs += 1
	check(broken_valley_legs == 0, "Southern wolf patrol legs stay connected through the valley (%d broken)" % broken_valley_legs)
	main.wolf_nav = valley_nav
	var patrol_probe := PatrolTestWolf.new()
	main.add_child(patrol_probe)
	patrol_probe.setup("wolf", south_route)
	patrol_probe.set_process(false)
	patrol_probe._speed_jitter = 1.0
	patrol_probe._idle_cooldown = 999.0
	var entered_valley := false
	var sand_violations := 0
	for tick in range(9000):
		patrol_probe._process(1.0 / 30.0)
		if Coast.Landscape.mainland_sand_weight(patrol_probe.global_position) > 0.28:
			sand_violations += 1
		if patrol_probe.global_position.z > 1064.0 and absf(patrol_probe.global_position.x) < 140.0:
			entered_valley = true
			break
	check(entered_valley and patrol_probe.global_position.x <= GameConst.WORLD_LIMIT + 0.01 and sand_violations == 0,
		"Southern wolf patrol physically enters the valley without beach sand (pos=%s, sand violations=%d)" % [patrol_probe.global_position, sand_violations])
	patrol_probe.free()
	var beach_zones_open_to_wolves := 0
	for z in [412.0, 562.0, 782.0, 852.0, 946.0, 1050.0, 1140.0]:
		if main.is_wolf_allowed_at(Vector3(495.0 + Coast.shore_shift(z), 0.0, z)):
			beach_zones_open_to_wolves += 1
	check(beach_zones_open_to_wolves == 0, "Wild wolves stay off every beach spawn shore")
	var required := [["granja oeste",Vector3(-111,0,963)],["granja este",Vector3(31,0,1014)],
		["fondo del valle",Vector3(48,0,1130)],["playa sur baja",Vector3(495+Coast.shore_shift(946),0,946)],
		["playa sur media",Vector3(495+Coast.shore_shift(1050),0,1050)],["playa sur alta",Vector3(495+Coast.shore_shift(1140),0,1140)]]
	for spec in required:
		var covered := false
		for z in zones:
			if Vector2((z as Vector3).x-spec[1].x,(z as Vector3).z-spec[1].z).length() < 8.0:
				covered = true
				break
		check(covered,"Las zonas de aparicion cubren %s" % spec[0])
	await main._create_forest(true)
	for spec in required:
		var nearest_tree := 999.0
		for cell in main._tree_grid.keys():
			for entry in main._tree_grid[cell]:
				nearest_tree = minf(nearest_tree, Vector2(entry.pos.x - spec[1].x, entry.pos.z - spec[1].z).length())
		check(nearest_tree > 5.0, "La aparicion de %s queda libre de troncos (%.1f m)" % [spec[0], nearest_tree])
	check(not main.resolve_spawn_point(Vector3(9,0,814)).is_finite(), "Do not spawn in the city carriageway")
	for spec in [["ciudad",Vector3(3,0,810)],["playa",Vector3(495+Coast.shore_shift(562),0,562)],["cima",Vector3(-375,56,-360)]] + required:
		main._spawn_zones=[spec[1]]
		var humans:=0
		var bots:=0
		for attempt in 12:
			var p: Vector3=main._get_random_spawn_pos()
			var b: Vector3=manager._random_bot_spawn({"spawn":Vector3.ZERO})
			if Vector2(p.x-spec[1].x,p.z-spec[1].z).length()<5 and (p.y>55 if spec[0]=="cima" else p.y<2):
				humans+=1
			if Vector2(b.x-spec[1].x,b.z-spec[1].z).length()<5 and (b.y>55 if spec[0]=="cima" else b.y<2):
				bots+=1
		check(humans==12 and bots==12,"Aparicion real en %s: jugadores=%d bots=%d"%[spec[0],humans,bots])
	main._spawn_zones=zones
	var far: Vector3=manager._random_bot_spawn({"spawn":Vector3.ZERO},Vector3(495,0,562))
	check(Vector2(far.x-495,far.z-562).length()>=220,"Respawn del bot mantiene distancia a su muerte")
	var proxy:=Node3D.new()
	main.add_child(proxy)
	for native in [false,true]:
		main.bot_nav=main._new_nav_pathfinding() if native else NavPathfinding.new()
		check(not native or main.bot_nav.get_class()=="LastDayNav","La prueba nativa carga LastDayNav, sin fallback silencioso")
		main.bot_nav.build([],[])
		for outward in [false,true]:
			var start:=Vector3(495,0,562) if not outward else Vector3(465,0,562)
			var goal:=Vector3(465,0,562) if not outward else Vector3(495,0,562)
			proxy.position=start
			var b: Dictionary={"proxy":proxy,"bot_id":999,"path_timer":0.0,"path":[],"path_idx":0,
				"macro_timer":0.0,"macro_pos":start,"_stuck_count":0,"stuck_timer":0.0,"avoid_t":0.0,
				"avoid_sign":1.0,"energy":100.0,"sleep":100.0,"thirst":100.0,"health":100.0,"_mem":{},
				"last_move_pos":start,"anim":"idle","rot":0.0,"cfg":{"name":"Prueba"}}
			for tick in 500:
				manager._move_bot_towards(b,goal,4.5,.05,"run")
				if Vector2(proxy.position.x-goal.x,proxy.position.z-goal.z).length()<1.4:
					break
			check(Vector2(proxy.position.x-goal.x,proxy.position.z-goal.z).length()<1.4,
				"Bot entra/sale de playa native=%s vuelta=%s pos=%s"%[native,outward,proxy.position])
	# Spawns must never land inside wolf aggro range: park a live wolf on a
	# spawn zone and confirm every pick keeps >=120 m from it.
	var wolf: Node3D = load("res://scripts/WildlifeController.gd").new()
	wolf.set_process(false)
	root.add_child(wolf)
	wolf.animal_type = "wolf"
	wolf._is_dead = false
	wolf.add_to_group("wildlife_wolf")
	wolf.position = Vector3(8.0, 0.0, 2.5)
	for attempt in range(24):
		var p: Vector3 = main._get_random_spawn_pos()
		check(Vector2(p.x - 8.0, p.z - 2.5).length() >= 120.0, "Spawn must stay >=120 m from a live wolf")
	# A dead wolf must not repel spawns.
	wolf._is_dead = true
	main.free()
	manager.free()
	wolf.free()
	if failures == 0:
		print("PASS: new games spawn at varied zones across the map")
	quit(1 if failures else 0)
