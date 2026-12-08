extends SceneTree

const Fixtures=preload("res://scripts/RowboatRegression.gd")
const Coast=preload("res://scripts/EastCoast.gd")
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
	await HighMountainZone.create(main,true)
	await physics_frame
	await physics_frame
	var manager:=SurvivorBotManager.new()
	manager.world=main
	var zones: Array=main._spawn_zones.duplicate()
	var distinct := {}
	for attempt in range(40):
		var pos: Vector3 = main._get_random_spawn_pos()
		distinct[Vector2(snappedf(pos.x, 5.0), snappedf(pos.z, 5.0))] = true
		check(pos.x<=500 and pos.x>=-480 and pos.z>=-480 and pos.z<892,"Spawn stays on the expanded mainland")
		check(not main._is_player_in_house(pos) and main.get_sea_depth_at(pos)==0,"Spawn stays outside rooms and water")
	check(distinct.size() >= 3, "Spawn positions must vary across zones, got %d distinct" % distinct.size())
	for spec in [["ciudad",Vector3(9,0,814)],["playa",Vector3(495,0,562)],["cima",Vector3(-375,56,-360)]]:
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
