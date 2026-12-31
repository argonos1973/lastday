extends "res://tools/debug/SailboatRegression.gd"
## Real flights through the occupied road fleet in a physics-only world.
const Truck = preload("res://scripts/Humvee.gd")
const Civil = preload("res://scripts/CivilVehicle.gd")
const Jeep = preload("res://scripts/Willys.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const Manager = preload("res://tools/debug/BotUnderFireRegression.gd").FireManager
const PAD := Vector3(34,.02,43)
const SHOOTER := 2
const DRIVER := 3
const BOT := 903
var world: PersistentWorld
var mgr: Manager

func run() -> void:
	seed(9281)
	world = PersistentWorld.new()
	root.add_child(world)
	current_scene = world
	world.set_physics_process(false)
	world.net = root.get_node("NetworkManager")
	world.net.close_connection()
	world._mp_session = true
	world.net.is_dedicated_server = true
	world.net.is_host = true
	world.war_damage = Damage.new()
	world.add_child(world.war_damage)
	world._create_invisible_collision_box("Road",PAD+Vector3.DOWN,Vector3(100,1,120))
	_survivor(SHOOTER)
	_survivor(BOT)
	mgr = Manager.new()
	world.add_child(mgr)
	mgr.world = world
	mgr.set_process(false)
	for car: Truck in [Jeep.new(),Truck.new(),Civil.new(true),Civil.new()]:
		world._register_vehicle(car,world.ground_vehicles,car.vehicle_kind+"_1",PAD,.38)
		car.set_physics_process(false)
		await physics_frame
		await _exercise(car)
		world.ground_vehicles.clear()
		car.free()
	check(world.find_children("*","AudioStreamPlayer3D",true,false).is_empty()
		and world.find_children("*","MeshInstance3D",true,false).is_empty(),"No client resources on authority")
	world._scene_quitting = true
	world.free()
	await process_frame
	print("VEHICLE_HITS_ERRORS=",errors)
	quit(int(errors>0))

func _survivor(id: int) -> Node3D:
	var cid := "human-%d"%id
	world.net.players[id] = {"last_seen":Time.get_ticks_msec(),"client_id":cid,"char_name":cid}
	world._spawn_server_proxy(id,PAD+Vector3.RIGHT*25)
	var proxy: Node3D = world.server_proxies[id]
	proxy.set_meta("client_id",cid)
	proxy.set_meta("client_live",true)
	proxy.set_meta("reconnecting",false)
	proxy.set_meta("has_real_pos",true)
	proxy.set_meta("saved_inventory",[Item.create("Trapos","resource",.05,3).to_dict()])
	return proxy

func _shoot(car: Truck, at: Vector3, from: Vector3, weapon := PlayerController.M4_NAME) -> void:
	var proxy: Node3D = world.server_proxies[SHOOTER]
	var origin := car.to_global(from)
	proxy.position = origin-Vector3.UP*1.4
	proxy.set_meta("saved_inventory",[{"name":weapon,"type":"weapon_rifle","quantity":1}])
	proxy.set_meta("saved_extra",{"rifle_ammo":{"magazine":1,"m4_magazine":3,"shotgun_magazine":1}})
	proxy.remove_meta("aircraft_shot_due")
	world.net.players[SHOOTER]["held_item"] = weapon
	world._server_check_world_shot(SHOOTER,origin,origin.direction_to(car.to_global(at)),Vector3.ZERO)
	for tick in 5:
		await physics_frame

func _hp(id: int) -> float:
	return world.server_proxies[id].get_meta("proxy_health")

func _exercise(car: Truck) -> void:
	var label := car.vehicle_kind+": "
	var count := car.crew.size()+1
	for i in count:
		_survivor(DRIVER+i)
		check(car.restore_rider(DRIVER+i,{"boat_id":car.boat_id,"seat":i-1,"return":[30,0,43]}),
			label+"occupy "+str(i))
	await physics_frame
	var start := car.health
	var head := car._pilot_seat+Vector3(0,.98,.07)
	var front := head+Vector3.FORWARD*14
	front.y = 1.6
	await _shoot(car,head,front)
	check(_hp(DRIVER)>39 and _hp(DRIVER)<41 and car._glazing.broken.size()==1 and car.health==start,
		label+"first shot through windscreen hits driver, not hull, hp="+str(_hp(DRIVER)))
	var injury: Dictionary = world.server_proxies[DRIVER].get_meta("saved_extra")
	check(injury.get("stats_extra",{}).get("bleeding",0)>0 and world.server_proxies[DRIVER].get_meta("saved_health")==_hp(DRIVER),
		label+"save actual wound before acknowledgement")
	var before := _hp(DRIVER)
	# Just above the instrument binnacle, but below the neck.
	await _shoot(car,head-Vector3.UP*.23,front)
	check(before-_hp(DRIVER)>27 and before-_hp(DRIVER)<29 and car.health==start,
		label+"exposed upper chest through already broken glass")
	for i in range(1,count):
		var slider := car.camper and i-1==Civil.REAR
		var point:Vector3 = car._passenger_seats[i-1]+Vector3(0,.98,-.10 if slider else .07)
		if car.armed and i-1==Truck.GUNNER:
			point = Vector3(.04,3.91,1.0)
		var side := Vector3.LEFT if point.x<0 else Vector3.RIGHT
		var source := point+side*12
		if slider:
			car.landed = false
			var closed := car.health
			await _shoot(car,point,source)
			check(_hp(DRIVER+i)==100 and car.health<closed,label+"closed sliding door protects the camper rider")
			car.landed = true
		if car.armed and i-1!=Truck.GUNNER:
			# The rear part of each Humvee window has an opaque sliding
			# armour plate. Fire diagonally through the forward opening.
			var previous := car.health
			await _shoot(car,point,source)
			check(_hp(DRIVER+i)==100 and car.health<previous,label+"sliding armour "+str(i))
			source += Vector3.FORWARD*9
		var target: Node3D = world.server_proxies[DRIVER+i]
		check(mgr._bot_clear_to_actor(car.to_global(source)-Vector3.UP*1.3,target),
			label+"bot sees exposed passenger "+str(i))
		var eye := car.to_global(source)
		var aim := mgr._bot_target_torso(target,eye)
		check(aim.distance_to(car.to_global(point))<.65,label+"bot aims at passenger "+str(i))
		start = car.health
		await _shoot(car,point,source)
		check(_hp(DRIVER+i)>39 and _hp(DRIVER+i)<41 and car.health==start,
			label+"passenger "+str(i)+" hp="+str(_hp(DRIVER+i)))
	var hip := car._pilot_seat
	start = car.health
	before = _hp(DRIVER)
	await _shoot(car,hip,hip+Vector3.FORWARD*12)
	check(car.health<start and _hp(DRIVER)==before,label+"engine blocks fire")
	if car.vehicle_kind!="jeep":
		var behind_door := hip+Vector3.UP*.26
		start = car.health
		await _shoot(car,behind_door,behind_door+Vector3.LEFT*12)
		check(car.health<start and _hp(DRIVER)==before,label+"door remains cover")
	var drops := world._dropped_items.size()
	car.accept_input(DRIVER,Vector4(1,.3,0,0))
	await _bot_shot(car)
	check(_hp(DRIVER+1)==0 and not car.carries(DRIVER+1) and car.occupant==DRIVER and car._controls.x==1.0,
		label+"bot kills the exposed passenger without ejecting the driver")
	await _shoot(car,head,front)
	check(_hp(DRIVER)==0 and not car.occupant and car._controls==Vector4.ZERO and not car.destroyed,
		label+"driver death releases the wheel, not the remaining passengers")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(world._collect_server_players()))
	check(saved["human-3"].dead and saved["human-3"].sailboat.is_empty() and saved["human-3"].inventory.is_empty()
		and world._dropped_items.size()==drops+2 and car._crew_count()==count-2,
		label+"two deaths, two drops and no reclaim of a dead rider")
	if car.camper:
		var rider := DRIVER+2
		var aim := Civil.REAR_CHAIR+Vector3(0,.98,-.10)
		var hp := _hp(rider)
		# Switch seats after launch. The old position is no longer a hit.
		var fire := func(): await _shoot(car,aim,aim+Vector3.RIGHT*35)
		fire.call()
		await physics_frame
		check(car.service(rider,"front") and car.occupant==rider,label+"leave rear seat during flight")
		for tick in 6:
			await physics_frame
		check(_hp(rider)==hp and car.service(rider,"rear"),label+"no hit on a vacated seat")
		await _shoot(car,aim,aim+Vector3.RIGHT*12)
		check(_hp(rider)==0 and not car.carries(rider) and not car.occupant and not car._crew_count(),
			label+"lethal shot through open slider releases rear seat")
	for i in count:
		world.server_proxies[DRIVER+i].free()
		world.server_proxies.erase(DRIVER+i)

func _bot_shot(car: Truck) -> void:
	var shooter: Node3D = world.server_proxies[BOT]
	var target: Node3D = world.server_proxies[DRIVER+1]
	var point: Vector3 = car._passenger_seats[0]+Vector3(8,0,.07)
	point.y = 0.0
	if car.armed:
		point.z -= 6.0
	shooter.position = car.to_global(point)
	shooter.look_at(target.position)
	shooter.set_meta("bot_gun_ammo",{"initialized":true,"magazine":5,"reserve":0})
	var weapon := PlayerController.RIFLE_NAME
	shooter.set_meta("saved_inventory",[{"name":weapon,"type":"weapon_rifle","quantity":1}])
	var b := {"proxy":shooter,"bot_id":BOT,"faction":"hostile","health":100.0,"energy":100.0,
		"anim":"idle","rot":shooter.rotation.y,"held_item":weapon,"_mem":{"personality":{},"stats":{}}}
	mgr.bots[BOT] = b
	for shot in 4:
		for i in 24:
			mgr._bot_aim_decay(b,.05)
			mgr._bot_aim_tick(b,target,shooter.position.distance_to(target.position),true,.05,"sniper")
		if not mgr._bot_fire_rifle_round(b,target,48.0,weapon):
			break
		for tick in 4:
			await physics_frame
		print("BOT_ROUND ",car.vehicle_kind," ",shot+1," pilot=",_hp(DRIVER)," front=",_hp(DRIVER+1)," hull=",car.health)
		if not car.carries(DRIVER+1):
			break
	mgr.bots.clear()
	shooter.position = PAD+Vector3.RIGHT*25
