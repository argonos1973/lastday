extends "res://tools/debug/SailboatRegression.gd"
## Real road transmission, hulls, survivor proxies and damage, on a flat test road.
const Truck = preload("res://scripts/Humvee.gd")
const Civil = preload("res://scripts/CivilVehicle.gd")
const Jeep = preload("res://scripts/Willys.gd")
const Manager = preload("res://tools/debug/HelicopterBasesRegression.gd").LocalManager
const START := Vector3(34,.02,43)
var world: PersistentWorld
var walker: Node3D

func run() -> void:
	world = PersistentWorld.new()
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	world.net = root.get_node("NetworkManager")
	world.net.close_connection()
	world.net.is_host = true
	world.net.is_dedicated_server = true
	world.net.is_connected = false
	world._create_invisible_collision_box("Road",Vector3(34,-1,43),Vector3(100,1,120))
	for id in [2,3,4]:
		world._spawn_server_proxy(id,START+Vector3.RIGHT*22)
		var proxy: Node3D = world.server_proxies[id]
		proxy.set_meta("reconnecting",false)
		proxy.set_meta("client_live",true)
		proxy.set_meta("client_id","human-%d"%id)
		proxy.set_meta("saved_inventory",[Item.create("Trapos","resource",.05,3).to_dict()])
		world.net.players[id] = {"last_seen":Time.get_ticks_msec(),"client_id":"human-%d"%id}
	walker = world.server_proxies[3]
	await physics_frame
	await physics_frame
	for car: Truck in [Jeep.new(),Truck.new(),Civil.new(true),Civil.new()]:
		world._register_vehicle(car,world.ground_vehicles,car.vehicle_kind+"_1",START,0)
		car.set_physics_process(false)
		await physics_frame
		_exercise(car)
		if car.armed:
			await _edges(car)
		world.ground_vehicles.erase(car.boat_id)
		car.free()
	await _survivors()
	world._scene_quitting = true
	world.free()
	await process_frame
	print("RUNOVER_ERRORS=",errors)
	quit(int(errors>0))

func _reset(car: Truck, speed: float, at: Vector3, yaw := 0.0) -> void:
	car.global_transform = Transform3D(Basis(Vector3.UP,yaw),START)
	car.velocity = -car.basis.z*speed
	car.landed = false
	car._reset_drive()
	car.gearbox.gear = -1 if speed<0 else 1
	car.occupant = 2
	car._sync_riders()
	car.accept_input(2,Vector4.ZERO)
	walker.global_position = car.to_global(at)
	walker.set_meta("proxy_health",100.0)
	walker.set_meta("saved_health",100.0)
	world.net.players[3]["pos"] = walker.global_position

func _exercise(car: Truck) -> void:
	var label := car.vehicle_kind+": "
	var nose := car._half_size.y*car.UNIT
	_reset(car,1.2,Vector3.FORWARD*(nose+.5))
	car.accept_input(2,Vector4(.05,0,0,0))
	for i in 75: car.simulate(DT)
	check(car.position.z>walker.position.z+1.7 and walker.get_meta("proxy_health")==100.0,
		label+"parking yields without injury")
	_reset(car,14,Vector3(car._half_size.x*car.UNIT+.65,0,-nose-.8))
	for i in 36: car.simulate(DT)
	check(car.position.z<START.z-7 and walker.get_meta("proxy_health")==100.0,label+"clear pass beside the doors")
	_reset(car,12,Vector3(0,4.5,-nose-.8))
	for i in 25: car.simulate(DT)
	check(walker.get_meta("proxy_health")==100.0,label+"no contact upstairs")
	_reset(car,-3.6,Vector3.BACK*(nose+.6),.9)
	for i in 24: car.simulate(DT)
	var light: float = walker.get_meta("proxy_health")
	check(light<100 and light>70 and car.velocity.length()>1,label+"reverse injures once and keeps rolling")
	_reset(car,8,Vector3.FORWARD*(nose+.8),-1.27)
	var before := walker.position
	for i in 16: car.simulate(DT)
	var hp: float = walker.get_meta("proxy_health")
	check(hp>0 and hp<light and walker.position.distance_to(before)>.65 and car.velocity.length()>4,
		label+"a faster bumper strike clears the survivor from the path")
	for i in 36: car.simulate(DT)
	var saved: Dictionary = world._collect_server_players()["human-3"]
	check(hp==walker.get_meta("proxy_health") and saved.health==hp and saved.inventory[0].quantity==3 \
		and Vector3(saved.pos[0],saved.pos[1],saved.pos[2]).distance_to(walker.position)<.01,
		label+"rear axle cannot hit twice; health, position and inventory survive")
	print("RUNOVER ",label,"reverse HP=",light," forward HP=",hp)
	check(car.health==car.MAX_HEALTH and world.server_proxies[2].get_meta("proxy_health")==100.0 \
		and car._visual==null and car._impact_sound==null,label+"driver, bodywork and dedicated presentation unchanged")

func _edges(car: Truck) -> void:
	_reset(car,14,Vector3.FORWARD*4.2)
	car.crew[car.GUNNER] = 3
	for i in 28: car.simulate(DT)
	check(walker.get_meta("proxy_health")==100.0 and car.position.z<START.z-5,"The ring gunner is not a target")
	car.crew[car.GUNNER] = 0
	_reset(car,14,Vector3.FORWARD*4.2)
	walker.set_meta("client_live",false)
	for i in 28: car.simulate(DT)
	check(walker.get_meta("proxy_health")==100.0,"No hit on a connection's placeholder spawn")
	walker.set_meta("client_live",true)
	_reset(car,14,Vector3.FORWARD*4.2)
	var guard := Civil.new(true)
	world._register_vehicle(guard,world.ground_vehicles,"senda_2",START+Vector3.LEFT*28,0)
	guard.set_physics_process(false)
	guard.occupant = 3
	guard.bunk = true
	for i in 30: car.simulate(DT)
	check(walker.get_meta("proxy_health")==100.0,"A stale proxy cannot injure a Senda sleeper")
	world.ground_vehicles.erase("senda_2")
	guard.free()
	_reset(car,8,Vector3.FORWARD*4.2)
	var test := car.global_transform.translated(Vector3.FORWARD*2)
	check(car._pedestrian_blocked(test) and walker.get_meta("proxy_health")==100.0,"Planning a turn cannot inflict damage")
	car._authority = false
	car.simulate(.25)
	check(not car._drive(8,.25) and car.position==START and walker.get_meta("proxy_health")==100.0,"No predicted hit on a client")
	car._authority = true
	_reset(car,-3,Vector3.FORWARD*3.32)
	for i in 12: car.simulate(DT)
	check(car.position.z>START.z+.5 and walker.get_meta("proxy_health")==100.0,"Reverse away from an existing contact")
	_reset(car,13,Vector3.FORWARD*4.2)
	var wall := world._create_invisible_collision_box("Wall",START+Vector3(0,0,-3.7),Vector3(8,4,.15))
	await physics_frame
	await physics_frame
	car.simulate(.14)
	check(car.landed and car.health<car.MAX_HEALTH and walker.get_meta("proxy_health")==100.0,
		"Wall stops a sweep before any pedestrian damage")
	wall.free()
	car.health = car.MAX_HEALTH
	_reset(car,8,Vector3.FORWARD*4.2)
	var stop := world._create_invisible_collision_box("Behind",walker.position+Vector3.FORWARD*.55,Vector3(9,4,.12))
	await physics_frame
	await physics_frame
	car.accept_input(2,Vector4(1,0,0,0))
	for i in 100: car.simulate(DT)
	check(car.landed and walker.position.distance_to(START+Vector3.FORWARD*4.2)<.01 \
		and walker.get_meta("proxy_health")>40 and walker.get_meta("proxy_health")<70,
		"A pinned pedestrian takes one hit and is not pushed through masonry")
	stop.free()
	_reset(car,11,Vector3(2.27,0,0))
	car._slip = .68
	car.accept_input(2,Vector4(0,0,1,0))
	for i in 14: car.simulate(DT)
	check(walker.get_meta("proxy_health")<100.0 and walker.get_meta("proxy_health")>40.0,
		"Sideways drift uses closing speed, not full engine speed")
	_reset(car,8,Vector3.FORWARD*4.2)
	for i in 10: car.simulate(DT)
	var hp: float = walker.get_meta("proxy_health")
	for i in 30:
		walker.position = car.to_global(Vector3.FORWARD*3.44)
		car.simulate(DT)
	check(hp<100 and walker.get_meta("proxy_health")==hp,"Persistent contact is not a per-frame attack")
	walker.position = car.to_global(Vector3.FORWARD*8)
	for i in 60: car.simulate(DT)
	check(walker.get_meta("proxy_health")<hp,"Clearing the vehicle allows a separate second strike")
	_reset(car,8,Vector3.RIGHT*16)
	var parked: Node3D = world.server_proxies[4]
	parked.position = START+Vector3.FORWARD*4.2
	parked.set_meta("has_real_pos",true)
	parked.set_meta("saved_sleeping",true)
	world._on_remote_player_disconnected(4)
	for i in 20: car.simulate(DT)
	var saved: Dictionary = world._collect_server_players()["human-4"]
	check(world.proxy_by_client_id["human-4"]==parked and not saved.sleeping and saved.health>0 and saved.health<70 \
		and saved.inventory[0].quantity==3 and absf(parked.position.x-START.x)>2,
		"A disconnected body keeps its identity, injury and loadout off the road")
	parked.position = START+Vector3.RIGHT*19

func _survivors() -> void:
	var car := Civil.new()
	world._register_vehicle(car,world.ground_vehicles,"vega_1",START,0)
	car.set_physics_process(false)
	world.net.players[2]["char_name"] = "Conductor"
	var mgr := Manager.new()
	world.survivor_bot_mgr = mgr
	world.add_child(mgr)
	mgr.world = world
	mgr.set_process(false)
	mgr._spawn_bot(mgr.BOT_CONFIGS[0])
	var b: Dictionary = mgr.bots[901]
	var proxy: Node3D = b.proxy
	await physics_frame
	_reset(car,7,Vector3.RIGHT*14)
	proxy.position = START+Vector3.FORWARD*4.55
	proxy.set_meta("prone",true)
	b.prone = true
	b.pos = proxy.position
	for i in 18: car.simulate(DT)
	check(b.health<100 and b.health>0 and b.vstats.bleeding>0 and b.pos==proxy.position and not b.prone and b.flinch_timer>0 \
		and b.get("_last_attacker_id")==2 and b.get("_last_hit_weapon")=="runover",
		"Surviving bot flinches and identifies the driver")
	_reset(car,19,Vector3(.62,0,-5.0))
	proxy.position = START+Vector3(-.62,0,-5)
	b.pos = proxy.position
	proxy.set_meta("saved_inventory",[Item.create("Trapos","resource",.05,2).to_dict()])
	var prior := world._dropped_items.size()
	car.simulate(.55)
	check(walker.get_meta("proxy_dead") and proxy.get_meta("proxy_dead") and car.velocity.length()>12,
		"One long physics step can cross and kill two different survivors")
	var mem: Dictionary = mgr._memory[901]
	check(mem.get("last_death_weapon")=="runover" and mem.get("last_death_killer")=="Conductor" \
		and mem.get("last_death_cause")=="runover","Bot death recorded as a run-over, not a punch")
	var drops := world._dropped_items.size()
	var rags := []
	for drop in world._dropped_items.slice(prior):
		if drop.name == "Trapos":
			rags.append(drop.qty)
	rags.sort()
	car.position = START
	car.simulate(.55)
	var saved: Dictionary = world._collect_server_players()["human-3"]
	check(saved.dead and saved.health==0 and saved.inventory.is_empty() and world._dropped_items.size()==drops \
		and drops==prior+2+b.cfg.starting_clothing.size() and rags==[2,3] and mem.deaths==1,
		"Return over both bodies: each inventory and the bot's clothes drop once")
	mgr._spawn_bot(mgr.BOT_CONFIGS[1])
	world.net.is_dedicated_server = false
	var local := Fixtures.TestPlayer.new()
	world.player = local
	world.add_child(local)
	local._create_body()
	local._is_aiming = true
	local.is_sitting = true
	local.position = START+Vector3.FORWARD*4.5
	car.position = START
	car.occupant = 902
	car._sync_riders()
	car.velocity = Vector3.FORWARD*7
	car.accept_input(902,Vector4.ZERO)
	await physics_frame
	await physics_frame
	for i in 18: car.simulate(DT)
	check(local.stats.health<100 and local.stats.health>0 and absf(local.position.x-START.x)>2 \
		and not local.is_sitting and not local._is_aiming and local.stats.bleeding>0 and car.health==car.MAX_HEALTH,
		"A bot driver hits the local physical capsule without treating it as a wall")
