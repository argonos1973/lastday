extends "res://tools/debug/HelicopterNetworkRegression.gd"
## Isolated worlds exercising the production vehicle RPCs over ENet or --websocket.
const WS_PORT := 19086
const Truck = preload("res://scripts/Humvee.gd")
const Van = preload("res://scripts/CivilVehicle.gd")
const Attack = preload("res://scripts/Apache.gd")
const Cessna = preload("res://scripts/Cessna.gd")
const Sailing = preload("res://tools/debug/SailboatRegression.gd")
const STAND := Vector3(72,0,1250)
var _rear_record: Dictionary

class DriverVan extends "res://scripts/CivilVehicle.gd":
	var axes := Vector4.ZERO
	func flight_controls() -> Vector4:
		return axes

class DriverJeep extends "res://scripts/Willys.gd":
	var axes := Vector4.ZERO
	func flight_controls() -> Vector4:
		return axes

class Aviator extends "res://scripts/Cessna.gd":
	var axes := Vector4.ZERO
	func flight_controls() -> Vector4:
		return axes

func _fleet(world: Node) -> void:
	if "--plane" in OS.get_cmdline_user_args():
		world._create_invisible_collision_box("Runway",Vector3(220,-1,STAND.z),Vector3(500,1,180))
		world._register_vehicle(Aviator.new(),world.helicopters,Cessna.ID,STAND,-PI*.5)
		return
	world.fuel_sites["fixture"] = PAD
	world._register_vehicle(DriverVan.new(true),world.ground_vehicles,"senda_1",PAD,0)
	world._register_vehicle(DriverJeep.new(),world.ground_vehicles,"jeep_1",PAD+Vector3.RIGHT*13,0)
	world._register_vehicle(Van.new(),world.ground_vehicles,"vega_1",PAD+Vector3.RIGHT*26,0)
	world._register_vehicle(Truck.new(),world.ground_vehicles,"humvee_1",PAD+Vector3.RIGHT*39,0)
	world._spawn_helicopter("apache_1",Vector3(-35,0,12),0)

func _exercise() -> void:
	var server := _world("Host",true)
	current_scene = server
	var port := WS_PORT
	if "--websocket" in OS.get_cmdline_user_args():
		var ws := WebSocketMultiplayerPeer.new()
		if not check(ws.create_server(port,"127.0.0.1")==OK,"WebSocket loopback"):
			return
		server.net.peer = ws
	else:
		var peer: ENetMultiplayerPeer = server.net.peer
		peer.set_bind_ip("127.0.0.1")
		if not check(peer.create_server(0,3)==OK,"ENet loopback"):
			return
		port = peer.host.get_local_port()
	server.multiplayer.multiplayer_peer = server.net.peer
	_fleet(server)
	if "--plane" in OS.get_cmdline_user_args():
		await _plane(server,port)
		return
	var host: Van = server.ground_vehicles.senda_1
	var gun: Attack = server.helicopters.apache_1
	host.fuel = 0
	server.ground_vehicles.vega_1.fuel = 36.5
	server.ground_vehicles.humvee_1.fuel = 82
	gun.ammo = 27
	gun.fuel = 111.5
	var driver := _world("Driver",false)
	var visitor := _world("Visitor",false)
	for client in [driver,visitor]:
		if not await _connect_peer(client,server,port):
			return
		_fleet(client)
	var a: DriverVan = driver.ground_vehicles.senda_1
	var b: DriverVan = visitor.ground_vehicles.senda_1
	var driver_id: int = driver.net.get_my_id()
	var ap: Attack = visitor.helicopters.apache_1
	var observer: Attack = driver.helicopters.apache_1
	if not await until(func(): return a.visible and b.visible and a.fuel==0 and b.fuel==0 and ap.ammo==27 \
			and observer.fuel==111.5,"Model-specific payloads receive independent fuel and ammunition"):
		return
	await _cargo(server,driver,visitor)
	a.interact(driver.player)
	if not await until(func(): return host.occupant==driver_id and driver.player.rowing_boat==a and b.occupant==driver_id,
			"Driver seat confirmed by the server"):
		return
	check(host.camper and a._kit.is_visible_in_tree() and b._kit.is_visible_in_tree() and b._door.position.z>1,
		"Both clients start with the Senda ready to camp")
	b._request_service.rpc_id(1,"fold")
	b._request_service.rpc_id(1,"lights_on")
	b._request_service.rpc_id(1,"fuel")
	b._request_shift.rpc_id(1,0)
	b._steer.rpc_id(1,Vector4(1,1,1,0))
	await create_timer(.25).timeout
	check(host.camper and host.fuel==0 and host.landed and not host.gearbox.manual and not host.handbrake and not host.headlights,
		"Another connection cannot fuel, fold the bed, switch lights, shift or drive")
	a.request_service("fuel")
	a.request_service("fold")
	if not await until(func(): return not host.camper and not a._kit.visible and not b._kit.visible \
			and b._door.position.is_zero_approx(),"Fold the camper and close the door on both clients"): return
	server.fuel_sites.clear()
	check(not host.at_depot() and not host.service(driver_id,"sleep"),"No sleeping on the empty cargo floor")
	a.request_service("convert")
	a.request_service("sleep")
	if not await until(func(): return a.bunk and b.bunk and driver.player.is_sleeping and b._kit.visible and b.fuel>73,
			"Both clients see the conversion away from FUEL, berth and refuel"):
		return
	server.fuel_sites["fixture"] = PAD
	a.axes = Vector4(1,0,0,0)
	a._request_shift.rpc_id(1,0)
	a._request_service.rpc_id(1,"lights_on")
	await create_timer(.25).timeout
	check(host.landed and not host.gearbox.manual and not host.headlights \
			and server.server_proxies[driver_id].position.is_equal_approx(host.pilot_position()),
		"No driving or switching lights while asleep, host proxy follows berth")
	a.request_service("wake")
	if not await until(func(): return not b.bunk and not driver.player.is_sleeping and host.position.z<8 and b.position.z<10,
			"Wake, close and drive with a replicated position"):
		return
	a.request_shift(0)
	a.request_service("lights_on")
	if not await until(func(): return a.gearbox.manual and b.gearbox.manual and host.gearbox.manual,
			"Moving driver selects manual on all peers"): return
	if not await until(func(): return host.headlights and host._lamps==null and a._lamps.is_visible_in_tree() \
			and b._lamps.is_visible_in_tree(),"Moving driver lights both clients, not the dedicated host"): return
	if not await until(func(): return [a,b].all(func(car): return car._tyres!=null \
			and car._tyres.clods.all(func(p): return p.emitting) and car.world.has_node("TyreTracks")),
			"Driver and observer see earth at four contacts from the replicated motion"): return
	check(host._tyres==null and not server.has_node("TyreTracks"),"No tyre visuals on the authority")
	var target := host.gearbox.gear+1
	await create_timer(.3).timeout
	a.request_shift(1)
	if not await until(func(): return a.gearbox.gear==target and b.gearbox.gear==target and host.gearbox.gear==target \
			and b.camper and not b.bunk and not b.camo,"Gear replicates independently of camper and net flags"): return
	if target<3:
		await create_timer(.35).timeout
		a.request_shift(1)
		target += 1
	if not await until(func(): return host.velocity.length()>10.5,"Enough speed to break traction",7000): return
	a.axes = Vector4(1,1,0,0)
	await create_timer(.45).timeout
	check([a,b].all(func(car): return not car._tyres._squeal.playing and not car._tyres._scrub.playing),
		"An interpolated turn with grip stays quiet on both clients")
	a.axes = Vector4(0,1,1,0)
	if not await until(func(): return host.handbrake and a.handbrake and b.handbrake and not b.landed \
			and b.gearbox.gear==target and b.camper and b.headlights,"Rear brake leaves headlights and gear intact"): return
	if not await until(func(): return [a,b].all(func(car): return car._tyres._squeal.playing or car._tyres._scrub.playing),
			"Driver and observer hear the same physical drift"): return
	check(host._tyres==null and host.find_children("*","AudioStreamPlayer3D",true,false).is_empty(),
		"The dedicated authority simulates the slide without loading any voices")
	a.axes = Vector4(0,0,0,1)
	await until(func(): return a.landed and b.landed and not a.handbrake and not b.handbrake and b.fuel<73.95,
		"Service brake releases the handbrake; stop and consume real fuel")
	await until(func(): return [a,b].all(func(car): return not car._tyres.clods.any(func(p): return p.emitting) \
			and not car._tyres._squeal.playing and not car._tyres._scrub.playing),
		"Both clients stop throwing earth and playing skid sounds on parking")
	a.request_exit()
	await until(func(): return not b.occupant and driver.player.rowing_boat==null \
		and not b.gearbox.manual and b.gearbox.gear==1,"Driver dismount clears manual for the next driver")
	await _rear_cabin(server,driver,visitor,host,a,b)
	if errors: return
	var id: int = visitor.net.get_my_id()
	visitor.player.position = gun.to_global(Attack.Base.APACHE_DOOR)
	server.server_proxies[id].position = visitor.player.position
	ap.interact(visitor.player)
	if not await until(func(): return gun.occupant==id and gun.rpm>.95,"Second client pilots the Apache"):
		return
	var bystander: Node3D = server.server_proxies[driver_id]
	bystander.position = gun.to_global(Attack.Base.APACHE_DOOR)
	driver.player.position = bystander.position
	observer.interact(driver.player)
	if not await until(func(): return gun.has_crew(driver_id) and ap.has_crew(driver_id) \
			and driver.player.rowing_boat==observer,"Front cockpit replicated to both clients"):
		return
	check(bystander.position.is_equal_approx(gun.seat_position(0)) and not gun.accept_gunner(driver_id,Vector2.ZERO,true),
		"The copilot sits in front and cannot override the pilot's gun")
	var third := _world("Third",false)
	if not await _connect_peer(third,server,port):
		return
	_fleet(third)
	var guest: Attack = third.helicopters.apache_1
	var guest_id: int = third.net.get_my_id()
	if not await until(func(): return guest.has_crew(driver_id),"Late join sees the occupied Apache"):
		return
	third.player.position = gun.to_global(Attack.Base.APACHE_DOOR)
	server.server_proxies[guest_id].position = third.player.position
	guest._request_seat.rpc_id(1,true)
	await create_timer(.2).timeout
	check(not "[F]" in guest.get_interaction_text() and not gun.carries(guest_id) and third.player.rowing_boat==null,
		"A third survivor cannot board a two-seat Apache, even by direct RPC")
	guest._motion([guest._serial+1,gun.global_transform,Vector3.ZERO,0.0,1.0,true,id,DOOR,0.0,gun.health,
		[driver_id,guest_id,0,0]])
	check(guest.has_crew(driver_id) and not guest.carries(guest_id) and third.player.rowing_boat==null,
		"An old four-passenger snapshot cannot attach a rider behind the cockpit")
	observer.request_exit()
	if not await until(func(): return gun._crew_count()==0 and driver.player.rowing_boat==null and not ap.has_crew(driver_id),
			"The copilot can exit without unseating the pilot"):
		return
	var jeep: DriverJeep = third.ground_vehicles.jeep_1
	var willys: DriverJeep = server.ground_vehicles.jeep_1
	# A shallow channel across the Jeep's lane. Only the authority has a
	# collision floor; clients must use the replicated wet suspension.
	for world in [server,third,driver,visitor]:
		world.river_segments_data = [{"center":Vector3(28,.3,3),"size":Vector2(12,5),"yaw":0.}]
	third.player.position = willys.to_global(willys._exit_spots[0])
	server.server_proxies[guest_id].position = third.player.position
	jeep.interact(third.player)
	if not await until(func(): return jeep.occupant==guest_id and willys.occupant==guest_id,"Third survivor drives the civilian Jeep"):
		return
	jeep.axes = Vector4(.55,.2,0,0)
	if not await until(func(): return willys.position.z<10 and driver.ground_vehicles.jeep_1.position.z<11 and jeep.fuel<57,
			"Jeep steering, motion and fuel replicate separately from the van"):
		return
	for client in [driver,visitor,third]:
		check(client.ground_vehicles.vega_1.fuel==36.5 and client.ground_vehicles.humvee_1.fuel==82,
			"Parked Vega and Humvee retain independent server fuel on "+str(client.name))
	var cars := [jeep,driver.ground_vehicles.jeep_1,visitor.ground_vehicles.jeep_1]
	jeep.axes = Vector4(.8,0,0,0)
	if not await until(func(): return willys._wading and cars.all(func(car): return car._tyres!=null \
			and car._tyres._splash.playing and not car._tyres._squeal.playing),
			"Driver and both observers hear the Jeep enter water"): return
	check(willys._tyres==null and willys.find_children("*","AudioStreamPlayer3D",true,false).is_empty(),
		"Water on the dedicated authority requires no sound players")
	if not await until(func(): return willys.position.z<0 and cars.all(func(car): return not car.landed \
			and not car._wading and not car._tyres._splash.playing),
			"All three clients leave the ford sound behind while driving"): return
	jeep.axes = Vector4(0,0,0,1)
	await until(func(): return willys.landed and jeep.landed,"Jeep stops")
	jeep.request_exit()
	await until(func(): return not willys.occupant and third.player.rowing_boat==null,"Jeep releases its driver")
	await _turret(server,driver,third)
	# Before the roof gun, the only Vector4 after crew_exit was the tank.
	var old: Truck = third.ground_vehicles.humvee_1
	var rounds := old.ammo
	var bearing := old.aim
	old._motion([old._serial+1,old.global_transform,Vector3.ZERO,0.0,0.0,true,0,DOOR,0.0,old.health,
		[0,0,0,0],0,Vector4.ZERO,{},Vector4(52.5,8.5,0,0)])
	check(old.fuel==52.5 and old.reserve==8.5 and old.ammo==rounds and old.aim==bearing and not old.searchlight,
		"An unarmed Humvee snapshot updates fuel, not the gun: %s L, %s rounds"%[old.fuel,old.ammo])
	third.net.close_connection()
	server._create_invisible_collision_box("RangeBackstop",Vector3(-35,0,-8),Vector3(12,4,.3))
	bystander.position = Vector3(-33,0,-6)
	visitor.net.damage_player.rpc_id(1,driver_id,55.0,"explosion")
	visitor.net.damage_player.rpc_id(1,driver_id,55.0,"apache")
	observer._command_gun.rpc_id(1,Vector2.ZERO,true)
	await create_timer(.17).timeout
	check(bystander.get_meta("proxy_health",100.0)==100.0,"No client-reported explosions or Apache hits")
	check(gun.ammo==27,"Observers cannot fire the cannon")
	# A single network poll can deliver both edges, with the mouse already off target.
	ap._command_gun.rpc_id(1,Vector2.ZERO,true)
	ap._command_gun.rpc_id(1,Vector2(.9,0),false)
	if not await until(func(): return gun.ammo==26 and not gun._trigger and observer.ammo==26 and ap.ammo==26 and observer.fuel<111.5,
			"One Apache tap replicates a single shot and fuel consumption"):
		return
	if not await until(func(): return visitor.has_node("ShellBurst") and driver.has_node("ShellBurst"),
			"Both clients see a burst at the actual impact"):
		return
	check(not server.has_node("ShellBurst") and bystander.get_meta("proxy_health",100.0)<100.0 \
		and bystander.get_meta("saved_health",0.0)==bystander.get_meta("proxy_health",100.0),
		"Only the host resolves and saves blast damage to a remote survivor")
	var hp: float = bystander.get_meta("proxy_health",100.0)
	bystander.position = Vector3(-35,0,-9)
	server.net.players[driver_id].pos = bystander.position
	await create_timer(.26).timeout
	check(gun.ammo==26 and ap.ammo==26 and observer.ammo==26,"Releasing the trigger prevents another round")
	gun._shoot(id)
	await create_timer(.2).timeout
	check(bystander.get_meta("proxy_health",0.0)==hp,"Concrete stops both the shell and its blast")
	if "--preview" in OS.get_cmdline_user_args():
		await _observe_flight(server,gun,driver,observer)
	driver.net.close_connection()
	await until(func(): return not host._subscribers.has(driver_id),"Remove the departed driver")
	var late := _world("Rejoin",false)
	if await _connect_peer(late,server,port):
		_fleet(late)
		var rejoined: Van = late.ground_vehicles.senda_1
		await until(func(): return rejoined.camper and rejoined.headlights and not rejoined.bunk and absf(rejoined.fuel-host.fuel)<.001 \
			and rejoined.position.distance_to(host.position)<.01,"New connection gets the converted, parked van")
		check(not late.has_node("ShellBurst"),"A late join never replays an explosion")
		await _camper_disconnect(server,late,host,rejoined,visitor)

func _rear_cabin(server,driver,visitor,host: Van,a: DriverVan,b: DriverVan) -> void:
	var pilot: int = driver.net.get_my_id()
	var guest: int = visitor.net.get_my_id()
	var body: Node3D = server.server_proxies[guest]
	var actor: PlayerController = visitor.player
	var side := host.to_global(Van.DOORS[3])
	body.position = side
	actor.position = side
	b.interact(actor)
	if not await until(func(): return host.in_camper(guest) and a.in_camper(guest) and b.in_camper(guest) \
			and actor.rowing_boat==b and actor._flight_view.mode==3,"Slider boards the rear even with a free wheel"): return
	check(not host.occupant and not b.passenger and body.position.is_equal_approx(host.seat_position(Van.REAR)),
		"One physical passenger, not a camera change or a second driver")
	b.request_service("front")
	if not await until(func(): return a.occupant==guest and b.passenger==actor and actor._flight_view.mode==1,
			"Return to a free wheel without dismounting"): return
	b.request_service("rear")
	if not await until(func(): return host.in_camper(guest) and not host.occupant and b.crew_actors.get(guest)==actor,
			"Transfer from driver seat back to the camper"): return
	driver.player.position = host.to_global(Van.DOORS[0])
	server.server_proxies[pilot].position = driver.player.position
	a.axes = Vector4.ZERO
	a.interact(driver.player)
	if not await until(func(): return host.occupant==pilot and b.occupant==pilot and a.in_camper(guest),
			"A second player takes the wheel"): return
	b._steer.rpc_id(1,Vector4(1,0,0,0))
	b._request_service.rpc_id(1,"lights_off")
	b._request_shift.rpc_id(1,0)
	a._request_service.rpc_id(1,"rear")
	a._request_service.rpc_id(1,"fold")
	a._request_service.rpc_id(1,"sleep")
	await create_timer(.18).timeout
	check(host.occupant==pilot and host.in_camper(guest) and host.landed and not host.bunk and host.camper \
			and host.headlights and not host.gearbox.manual,"No stolen chair, driver input, berth or folding under a guest")
	b.request_service("sleep")
	if not await until(func(): return actor.is_sleeping and a.is_sleeping_aboard(guest) and host.is_sleeping_aboard(guest),
			"Rear passenger sleeps without owning the wheel"): return
	var saved: Dictionary = JSON.parse_string(JSON.stringify(host.rider_save_state(guest)))
	_rear_record = JSON.parse_string(JSON.stringify(server._collect_server_players()[body.get_meta("client_id")]))
	check(saved.seat==Van.REAR and saved.bunk and not host.rider_save_state(pilot).has("bunk") \
			and body.position.distance_to(host.to_global(Van.BED))<.01 and not driver.player.is_sleeping,
			"Only the sleeper saves and occupies the mattress")
	b.request_service("wake")
	if not await until(func(): return not actor.is_sleeping and not host.is_sleeping_aboard(guest),
			"Wake back into the passenger seat"): return
	var raw: Item = Item.create("Carne cruda de oso","food",.5,2,15)
	actor.inventory.add_item(raw)
	body.set_meta("saved_inventory",[raw.to_dict(),Item.create("Palo","resource",.1).to_dict(),
		Item.create("Piedra","resource",.1).to_dict()])
	b._stove._light.rpc_id(1,0)
	await create_timer(.15).timeout
	check(not host._stove.flags,"The host refuses to split a stack with no spare pocket")
	check(b.use_galley(guest),"Rear passenger lights the stove with room for a meal")
	if not await until(func(): return a._stove._meat.visible and b._stove._meat.visible and host._stove._cook==guest,
			"Both clients see meat, not fish, on the burner"): return
	var at := host.position
	a.axes = Vector4(.8,0,0,0)
	if not await until(func(): return host.position.distance_to(at)>.7 and not b.landed and b._door.position.is_zero_approx() \
			and a._door.position.is_zero_approx(),"Travel together with the sliding door shut on both clients"): return
	b._stove._light.rpc_id(1,0)
	await create_timer(.15).timeout
	check(not b.use_galley(guest) and not host._stove.flags and not b._stove._heat.visible and not a._stove._meat.visible \
		and actor.inventory.get_item_count(raw.item_name)==2 and body.get_meta("saved_inventory")[0].quantity==2,
		"Moving cancels cooking for both clients, refuses a direct relight and keeps the two raw portions")
	b._request_seat.rpc_id(1,false)
	a._request_service.rpc_id(1,"rear")
	b.request_service("front")
	if not await until(func(): return host.occupant==pilot and b.crew[0]==guest and b.crew_actors.get(guest)==actor,
			"Passenger reaches the front in motion, nobody can jump out or abandon the wheel"): return
	b.request_service("rear")
	if not await until(func(): return host.in_camper(guest) and a.in_camper(guest) and b.in_camper(guest),
			"Passenger can return to the camper on the road"): return
	a.axes = Vector4(0,0,0,1)
	if not await until(func(): return host.landed and a._door.position.z>1 and b._door.position.z>1,
			"Parking reopens the slider for both clients"): return
	b.use_galley(guest)
	if not await until(func(): return host._stove._cook==guest and b._stove._heat.visible,"Relight after stopping"): return
	b.request_exit()
	if not await until(func(): return not host.carries(guest) and not a.carries(guest) and actor.rowing_boat==null,
			"Independent exit from camper"): return
	check(host.to_local(body.position).distance_to(Van.DOORS[3])<.15 and actor.position.distance_to(body.position)<.02 \
			and actor._flight_view==null and host.occupant==pilot and not host._stove.flags and not a._stove.flags \
			and body.get_meta("saved_inventory")[0].quantity==2,"Dry side exit, on-foot camera, cold stove, no loss, driver remains")
	a.request_exit()
	await until(func(): return not host.occupant and not b.occupant and driver.player.rowing_boat==null,"Release front seat")

func _plane(server, port: int) -> void:
	var host: Aviator = server.helicopters[Cessna.ID]
	var pilot := _world("Aviator",false)
	var visitor := _world("Cabin",false)
	for client in [pilot,visitor]:
		if not await _connect_peer(client,server,port):
			return
		_fleet(client)
		var plane: Aviator = client.helicopters[Cessna.ID]
		var id: int = client.net.get_my_id()
		client.player.position = host.to_global(Cessna.DOORS[0 if client==pilot else 1])
		server.server_proxies[id].position = client.player.position
		server.net.players[id].client_id = server.server_proxies[id].get_meta("client_id")
		server.server_proxies[id].set_meta("saved_inventory",[])
		if not await until(func(): return plane.visible,"Receive Cessna at the stand"): return
		plane.interact(client.player)
		if not await until(func(): return host.carries(id) and client.player.rowing_boat==plane,"Board "+str(client.name)): return
	var local: Aviator = pilot.helicopters[Cessna.ID]
	var cabin: Aviator = visitor.helicopters[Cessna.ID]
	var pilot_id: int = pilot.net.get_my_id()
	var guest: int = visitor.net.get_my_id()
	check(host.occupant==pilot_id and host.has_crew(guest) and host.crew.size()==3 and host._visual==null,
		"Four seats on an authoritative, mesh-free host")
	cabin._steer.rpc_id(1,Vector4.ONE)
	local.axes.w = 1
	await create_timer(.3).timeout
	check(host.landed and host.position.distance_to(STAND+Vector3.UP*.02)<.01,"No vertical takeoff or steering from a passenger")
	# This fixture has no ordinary on-foot heartbeat packets.
	var pulse := func():
		for id in server.net.players:
			if not server.net.players[id].get("offline",false):
				server.net.players[id]["last_seen"] = Time.get_ticks_msec()
	physics_frame.connect(pulse)
	local.axes = Vector4(1,0,0,1)
	if not await until(func(): return not cabin.landed and cabin.on_wheels and cabin.velocity.length()>4,"Taxi before lifting off"): return
	if not await until(func(): return not cabin.on_wheels and cabin.position.y>2,"Take off at speed, replicated to the cabin",10500): return
	cabin.request_exit()
	local.axes = Vector4(0,0,0,-.46)
	await create_timer(.35).timeout
	check(host.has_crew(guest) and not host.try_exit(pilot_id),"No mid-air dismounts")
	if not await until(func(): return local.on_wheels and cabin.on_wheels,"Touch down before braking",9500): return
	local.axes = Vector4(-1,0,0,0)
	if not await until(func(): return host.landed and cabin.landed and local.landed,"Stop on the runway",7500): return
	check(host.health==host.MAX_HEALTH and host.fuel<host.fuel_capacity and absf(host.fuel-cabin.fuel)<.1
		and cabin.gear_down and local.gear_down and not cabin.afloat and not local.afloat,
		"Soft landing, fuel and hull replicated")
	cabin.request_exit()
	local.request_exit()
	await until(func(): return host.occupant==0 and host._crew_count()==0 and pilot.player.rowing_boat==null \
		and visitor.player.rowing_boat==null,"Both doors and avatars released")
	check(pilot.player.position.distance_to(visitor.player.position)>1,"Separate exit positions")
	await _amphibian(server,port,pilot,visitor,host,local,cabin)
	physics_frame.disconnect(pulse)

func _amphibian(server,port: int,pilot,visitor,host: Aviator,local: Aviator,cabin: Aviator) -> void:
	var first: int = pilot.net.get_my_id()
	var guest: int = visitor.net.get_my_id()
	var cid: String = server.net.players[first].client_id
	local.axes = Vector4.ZERO
	local.interact(pilot.player)
	if not await until(func(): return host.occupant==first,"Reboard on wheels"): return
	cabin.interact(visitor.player)
	if not await until(func(): return host.has_crew(guest) and cabin.has_crew(guest),"Reboard the cabin"): return
	local.axes = Vector4(1,0,0,1)
	if not await until(func(): return cabin.position.y>4 and not cabin.gear_down,"Gear retracts after rotation",12000): return
	local.axes = Vector4.ZERO
	if not await until(func(): return local.position.x>555,"Fly beyond the beach",10500): return
	local.axes.w = -.4
	if not await until(func(): return cabin.afloat and local.afloat,"Water landing reaches both stations",8000): return
	local.axes = Vector4(-1,0,0,0)
	check(not host.try_exit(guest) and not cabin.landed and not local.on_wheels and not cabin.gear_down
		and host._gear==null and not server.has_meta(&"water_contacts"),"No exits at speed or effects on the authority")
	if not await until(func(): return local.landed and cabin.landed and host.landed,"Settle at the mooring",8500): return
	var at := host.position
	check(host.health==host.MAX_HEALTH and host.afloat and cabin.position.distance_to(at)<.01
		and at.y<-.1 and local.afloat and not local.gear_down,"Replica waterline and health")
	cabin.request_exit()
	if not await until(func(): return visitor.player.rowing_boat==null and not local.has_crew(guest),
			"Step into the water while the pilot stays"): return
	check(host.can_board_from(visitor.player.position) and host.occupant==first,"Swimmer beside the right hull")
	cabin.interact(visitor.player)
	if not await until(func(): return host.has_crew(guest) and visitor.player.rowing_boat==cabin,"Return from the water"): return
	local.axes = Vector4(.57,0,-1,0)
	if not await until(func(): return cabin.afloat and cabin.rotation.y>-.5*PI+.15,"Taxi with the water rudders"): return
	local.axes = Vector4(-1,0,0,0)
	if not await until(func(): return host.landed and local.landed and cabin.landed,"Stop after turning"): return
	var berth := host.global_transform
	var tank := host.fuel
	var pilot_body: Node3D = server.server_proxies[first]
	pilot_body.set_meta("saved_inventory",[Item.create("Piedra","resource",.45,3).to_dict()])
	pilot_body.set_meta("saved_health",73.0)
	pilot_body.set_meta("proxy_health",73.0)
	pilot.net.close_connection()
	if not await until(func(): return server.proxy_by_client_id.has(cid) and cabin.rpm==0,
			"Lost pilot link stops the engine at anchor"): return
	check(host.global_transform==berth and absf(tank-host.fuel)<.01 and host.occupant==first and host.has_crew(guest),
		"Keep the pilot out of the sea without burning fuel")
	var returned := _world("Reconnected",false)
	if not await _connect_peer(returned,server,port): return
	var id: int = returned.net.get_my_id()
	server.net.players.erase(first)
	server.net.players[id].client_id = cid
	# Three network trees share one SceneTree. Let the returning peer buffer
	# the actual spawn/inventory RPCs as it would while loading the map.
	current_scene = null
	check(server._match_proxy_to_client(id,cid),"Reclaim the pilot by persistent identity")
	_fleet(returned)
	var helm: Aviator = returned.helicopters[Cessna.ID]
	var restored := await until(func(): return helm.occupant==id and cabin.occupant==id and returned.player.rowing_boat==helm \
			and returned.net._has_buffered_spawn_pos and returned.net._has_buffered_restore,"New pilot connection and old passenger")
	current_scene = server
	if not restored: return
	returned.player.inventory.name = "Inventory"
	returned._apply_pending_restore()
	check(server.server_proxies[id]==pilot_body and returned.player.stats.health==73
		and returned.player.inventory.items.size()==1 and returned.player.inventory.get_item_count("Piedra")==3
		and returned.net._buffered_spawn_pos.distance_to(host.pilot_position())<.01
		and returned.player.position.distance_to(host.pilot_position())<.01,
		"The pilot gets the original HP, stack and seat coordinates, not the runway")
	check(helm.afloat and not helm.on_wheels and not helm.gear_down and helm.has_crew(guest)
		and helm.position.distance_to(berth.origin)<.01 and not host.carries(first),"Late join at the same waterline")
	helm.axes = Vector4(1,0,0,1)
	if not await until(func(): return not cabin.afloat and not helm.afloat and not helm.gear_down and cabin.position.y>2 \
			and host.health==host.MAX_HEALTH,"Water takeoff with pilot and passenger after reconnect",15500): return
	returned.net.close_connection()
	if not await until(func(): return server.proxy_by_client_id.has(cid) and cabin.landed and cabin.afloat and cabin.rpm==0,
			"Loss of the pilot in flight returns the aircraft to the last mooring"): return
	var saved: Dictionary = server._collect_server_players()
	check(host.global_transform==berth and host.occupant==id and cabin.occupant==id and host.has_crew(guest)
		and cabin.position.distance_to(berth.origin)<.01 and pilot_body.position.distance_to(host.pilot_position())<.01
		and saved[cid].sailboat.get("seat")==-1 and saved[cid].health==73 and saved[cid].inventory[0].quantity==3,
		"Do not strand the disconnected pilot in the sea after a flight")

func _turret(server, driver, visitor) -> void:
	var host: Truck = server.ground_vehicles.humvee_1
	var cab: Truck = driver.ground_vehicles.humvee_1
	var ring: Truck = visitor.ground_vehicles.humvee_1
	var first: int = driver.net.get_my_id()
	var second: int = visitor.net.get_my_id()
	for client in [driver,visitor]:
		var id: int = client.net.get_my_id()
		client.player.position = host.to_global(Truck.DOORS[0 if id==first else 1])
		server.server_proxies[id].position = client.player.position
		client.ground_vehicles.humvee_1.interact(client.player)
		if not await until(func(): return client.player.rowing_boat==client.ground_vehicles.humvee_1,
				"Humvee occupant "+str(client.name)): return
	ring.request_station()
	if not await until(func(): return host.occupant==first and host.gunner_id()==second and cab.gunner_id()==second \
			and ring.gunner_actor()==visitor.player,"Passenger climbs into the ring without moving the driver"): return
	cab.request_service("beam_on")
	cab.request_service("lights_on")
	if not await until(func(): return host.headlights and host.searchlight and cab.headlights and cab.searchlight \
			and ring._lamps.is_visible_in_tree() and ring._searchlight_mount.is_visible_in_tree(),
			"Both lamps replicate to the gunner"): return
	cab.request_service("lights_off")
	ring._request_service.rpc_id(1,"beam_off")
	cab._request_station.rpc_id(1)
	cab._command_gun.rpc_id(1,Vector2.ZERO,true)
	await create_timer(.22).timeout
	check(host.searchlight and host._searchlight_mount==null and not host.headlights and ring.searchlight \
		and not ring.headlights and host.save_state().searchlight,"Gunner cannot extinguish the driver's searchlight")
	check(host.ammo==120 and host.occupant==first and host.gunner_id()==second,"Driver cannot take or fire the occupied gun")
	ring._command_gun.rpc_id(1,Vector2(.4,0),true)
	ring._command_gun.rpc_id(1,Vector2(.4,0),false)
	if not await until(func(): return host.ammo==119 and cab.ammo==119 and ring.ammo==119,
			"Only the gunner fires, both riders see the same ammunition"): return
	ring.request_station()
	if not await until(func(): return host.gunner_id()==0 and host.has_crew(second) and ring.gunner_id()==0 \
			and visitor.player.rowing_boat==ring,"G returns to a cabin seat while the driver stays at the wheel"): return
	ring.request_exit()
	cab.request_exit()
	await until(func(): return not host.occupant and host._crew_count()==0 and driver.player.rowing_boat==null \
		and visitor.player.rowing_boat==null,"Both Humvee riders dismount")

func _cargo_matches(client, car: Truck) -> bool:
	# The host owns current_scene. Deliver this peer's queued stash updates
	# to its own viewport, just as a client does on completing world entry.
	client.net.flush_regrowth_events(client)
	return client.ground_vehicles[car.boat_id].hold_to_dict().items==car.hold_to_dict().items

func _cargo(server, driver, visitor) -> void:
	var aid: int = driver.net.get_my_id()
	var bid: int = visitor.net.get_my_id()
	var a: Node3D = server.server_proxies[aid]
	var b: Node3D = server.server_proxies[bid]
	var stone: Dictionary = Item.create("Piedra","resource",.5).to_dict()
	var box: Dictionary = Item.create("Cerillas","tool_matches",.05).to_dict()
	for car: Truck in server.ground_vehicles.values():
		var id := car.action_id
		var slots := car.trunk_limits.x
		var kg := car.trunk_limits.y
		var gate := car.to_global(Vector3(0,0,car._half_size.y*Truck.UNIT+.85))
		a.set_meta("saved_inventory",[stone,stone])
		a.position = car.to_global(Vector3(0,0,-car._half_size.y*Truck.UNIT-.5))
		check(not server._net_backpack_store(aid,id,stone,0,[]),"No trunk access at bonnet "+id)
		a.position = gate
		car.hold_from_dict({"items":[Item.create("Piedra","resource",.5,kg*2-1).to_dict()]})
		check(server._net_backpack_store(aid,id,stone,0,car.hold_to_dict().items) and car.hold_weight()==kg \
			and not server._net_backpack_store(aid,id,stone,0,car.hold_to_dict().items) \
			and a.get_meta("saved_inventory")==[stone],"Enforce weight even when stacking: %s %d kg"%[id,kg])
		var contents := []
		for i in slots-1:
			contents.append(box)
		car.hold_from_dict({"items":contents})
		b.position = gate+Vector3.RIGHT*.5
		b.set_meta("saved_inventory",[box])
		driver.net.backpack_store.rpc_id(1,id,stone,0,0,contents)
		visitor.net.backpack_store.rpc_id(1,id,box,0,0,contents)
		await until(func(): return car.hold_items.size()==slots,"Two players request the last slot: %s %d slots"%[id,slots])
		await until(func(): return _cargo_matches(driver,car) and _cargo_matches(visitor,car),
			"Both players receive the same final trunk contents: "+id)
		var remaining: Array = a.get_meta("saved_inventory")+b.get_meta("saved_inventory")
		var last: Dictionary = car.hold_to_dict().items.back()
		check(((last==stone and remaining==[box]) or (last==box and remaining==[stone])) \
			and not server._net_backpack_store(bid if last==stone else aid,id,remaining[0],0,car.hold_to_dict().items),
			"Exactly one pays; no extra slot even with fresh contents "+id)
	for proxy in [a,b]:
		proxy.position = DOOR
		proxy.set_meta("saved_inventory",[])

func _camper_disconnect(server, client, host: Van, local: Van, observer) -> void:
	var id: int = client.net.get_my_id()
	var body: Node3D = server.server_proxies[id]
	var cid: String = body.get_meta("client_id")
	server.net.players[id].client_id = cid
	body.set_meta("saved_inventory",[])
	body.position = host.to_global(Van.DOORS[0])
	client.player.position = body.position
	local.interact(client.player)
	if not await until(func(): return local.occupant==id,"Reboard the parked camper"):
		return
	check(local.hold_items.is_empty(),"Joining alone does not disclose the contents of every trunk")
	local.open_trunk()
	if not await until(func(): return _cargo_matches(client,host) and local.hold_items.size()==32,
			"The full trunk survives folding, camping, driving and reopening on a new connection"):
		return
	local.request_shift(0)
	if not await until(func(): return local.gearbox.manual,"Choose manual before saving"):
		return
	local.request_shift(1)
	if not await until(func(): return local.gearbox.gear==2,"Select second before sleeping"):
		return
	local.request_service("sleep")
	if not await until(func(): return client.player.is_sleeping and host.is_sleeping_aboard(id),"Sleep before losing the link"):
		return
	var saved: Dictionary = JSON.parse_string(JSON.stringify(server._collect_server_players()[cid]))
	var parked: Dictionary = JSON.parse_string(JSON.stringify(host.save_state()))
	var ws := server.net.peer is WebSocketMultiplayerPeer
	if ws:
		for peer_id in [id,observer.net.get_my_id()]:
			server.net.players[peer_id].in_world = true
		for i in 32:
			var deer := WildlifeController.new()
			deer.name = "Deer_"+str(i)
			deer.process_mode = Node.PROCESS_MODE_DISABLED
			server.add_child(deer)
			server._cached_wildlife.append(deer)
	client.net.close_connection()
	if ws:
		# The sleeper left between polls. A send can close its server socket
		# partway through this batch; the other player still needs every chunk.
		server._broadcast_animals()
		await until(func(): return observer.net._animals_seen.size()==32,
			"Observer receives the entire wildlife batch as the camper disconnects")
	if not await until(func(): return server.proxy_by_client_id.has(cid),"Disconnect in the camper"):
		return
	await physics_frame
	check(host.is_sleeping_aboard(id) and body.position.distance_to(host.to_global(Van.BED))<.01,
		"The offline sleeper stays in the bunk, not on the road")
	var offline_save: Dictionary = JSON.parse_string(JSON.stringify(server._collect_server_players()[cid]))
	check(offline_save.sleeping and offline_save.sailboat==saved.sailboat,
		"Saving after disconnect preserves the same berth and safe exit")

	# Recreate both the hull and its offline survivor through the server save path.
	var viewport := SubViewport.new()
	viewport.own_world_3d = true
	root.add_child(viewport)
	var world := Sailing.PersistentWorld.new()
	viewport.add_child(world)
	world.net = Sailing.SailNetwork.new()
	world.add_child(world.net)
	world.net.players.clear()
	world._create_invisible_collision_box("Ground",Vector3.DOWN,Vector3(200,1,200))
	var van := Van.new(true)
	world._register_vehicle(van,world.ground_vehicles,"senda_1",PAD,0)
	await physics_frame
	SaveGameHooks.restore_boats(world,{"senda_1":parked})
	world._server_saved_players[cid] = saved
	world._restore_saved_sailors()
	await physics_frame
	var offline := van.occupant
	check(offline < -1 and van.is_sleeping_aboard(offline) and world._collect_server_players()[cid].sleeping
		and van.gearbox.manual and van.gearbox.gear==2 and van.headlights and van._lamps==null
		and van.hold_items.size()==32 and is_equal_approx(van.hold_weight(),host.hold_weight()),
		"Restart keeps the bunk, cargo, headlights and selector while offline")
	world.net.players.erase(offline)
	world.net.players[71] = {"client_id":cid,"last_seen":Time.get_ticks_msec()}
	check(world._match_proxy_to_client(71,cid),"Recover the sleeper by identity")
	await process_frame
	await physics_frame
	check(van.is_sleeping_aboard(71) and not van.carries(offline) and world.restored_positions.get(71,Vector3.INF).distance_to(van.to_global(Van.BED))<.01,
		"Reconnect at the bunk with no duplicate driver")
	world.server_proxies[71].set_meta("reconnecting",false)
	check(van.service(71,"wake") and van.service(71,"lights_off") and not van.headlights \
			and van.try_exit(71) and not van.occupant and not van.bunk,
		"Wake, switch off the headlights and release the camper after reconnect")
	check(van.try_board(71) and van.service(71,"sleep"),"Use the bunk again after a normal exit")
	world.server_proxies[71].set_meta("proxy_dead",true)
	await physics_frame
	check(not van.occupant and not van.bunk,"A dead sleeper does not reserve the camper")
	world._server_saved_players = {"guest":_rear_record}
	world._restore_saved_sailors()
	await physics_frame
	var rear: int = van.crew[Van.REAR]
	check(rear < -1 and not van.occupant and van.is_sleeping_aboard(rear) and world._collect_server_players().guest.sleeping,
		"Restore an offline rear berth independently of the driver")
	world.net.players.erase(rear)
	world.net.players[72] = {"client_id":"guest","last_seen":Time.get_ticks_msec()}
	check(world._match_proxy_to_client(72,"guest"),"Reconnect the rear passenger under a new peer ID")
	await physics_frame
	world.server_proxies[72].set_meta("reconnecting",false)
	check(van.is_sleeping_aboard(72) and not van.carries(rear) and not van.occupant \
		and world.restored_positions[72].distance_to(van.to_global(Van.BED))<.01 and van.try_exit(72) \
		and van._crew_count()==0 and not van.is_sleeping_aboard(72),"One rear sleeper, no phantom driver, exit from bed")
	world._scene_quitting = true
	world._quit_final_sent = true
	viewport.free()

func _observe_flight(server, gun: Attack, driver, observer: Attack) -> void:
	var out := ""
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			out = arg.trim_prefix("--preview-output=")
	if out.is_empty() or DisplayServer.get_name()=="headless":
		check(false,"Remote preview requires a renderer and --preview-output")
		return
	DirAccess.make_dir_recursive_absolute(out)
	var viewport := driver.get_viewport() as SubViewport
	viewport.size = Vector2i(1024,576)
	viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	var camera := Camera3D.new()
	driver.add_child(camera)
	camera.make_current()
	var sun := DirectionalLight3D.new()
	driver.add_child(sun)
	sun.rotation_degrees = Vector3(-54,51,0)
	var sky := WorldEnvironment.new()
	sky.environment = Environment.new()
	sky.environment.background_mode = Environment.BG_COLOR
	sky.environment.background_color = Color(.55,.72,.88)
	sky.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	sky.environment.ambient_light_color = Color(.55,.64,.72)
	driver.add_child(sky)
	gun._controls = Vector4(0,0,0,1)
	for i in 94:
		gun.simulate(1.0/60.0)
	gun._controls = Vector4.ZERO
	if not await until(func(): return observer.position.y>4 and not observer.landed, "Remote flight from replicated motion"):
		return
	camera.position = gun.position+Vector3(12,4,12)
	camera.fov = 43
	camera.look_at(gun.position+Vector3(0,3.3,1))
	await create_timer(.74).timeout
	var old: Basis
	for i in 3:
		await RenderingServer.frame_post_draw
		check(not old.is_equal_approx(observer._main_rotor.basis) and observer._engine.playing,
			"Remote pilot's rotor advances with sound")
		old = observer._main_rotor.basis
		check(viewport.get_texture().get_image().save_png(out.path_join("observer_%d.png"%i))==OK,"Observer capture")
	gun.velocity = Vector3(-3,0,0)
	gun.apply_hull_damage(gun.health,driver.net.get_my_id())
	await until(func(): return is_instance_valid(observer._damage_fx._burst), "Observer receives airborne destruction")
	await create_timer(.42).timeout
	await RenderingServer.frame_post_draw
	check(viewport.get_texture().get_image().save_png(out.path_join("observer_fall.png"))==OK,"Remote explosion capture")
	check(observer.destroyed and not observer._visual.is_visible_in_tree() and observer._damage_fx._wreck.is_visible_in_tree()
		and not server.has_node("WaterPlume") and gun._visual==null and gun._damage_fx==null,
		"Dedicated flight and damage stay visual-free")
