extends "res://tools/debug/WallSectionRegression.gd"
## Real lots and physics, with only the server's repair clock advanced.
const Stock = preload("res://scripts/SiteStock.gd")
const Truck = preload("res://scripts/Humvee.gd")
const Apache = preload("res://scripts/Apache.gd")
const Base = preload("res://scripts/NorthAirbase.gd")
const Rules = Damage.Buildings
const H := Rules.HOUR
var damage: Damage

class Survivor extends Node3D:
	var is_dead := false

func run() -> void:
	var server := DisplayServer.get_name()=="headless"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.get_slice("=",1)
			DirAccess.make_dir_recursive_absolute(output)
	world = await _districts(server)
	damage = world.war_damage
	if not server:
		damage.rubble_mesh("Olmo")
		await damage.warm_impact(camera)
	await _sections()
	await _legacy()
	await _cycle()
	await _limit()
	await _stock()
	if server:
		check_presentation(world,"recovery")
	print("RECOVERY lots=",damage.map_lots().size()," nav=",world.bot_nav.get_class()," failures=",failures)
	world.free()
	await process_frame
	quit(int(failures>0))

func _probe(bay: Section) -> Dictionary:
	if bay.bit in [Section.LOWER,Section.UPPER]:
		return _ray(bay)
	var roof := bay.bit==Section.ROOF
	var from := Vector3(0,5,0) if roof else Vector3(0,1.28,-.48)
	var to := Vector3(0,-.35,0) if roof else Vector3(0,1.28,.48)
	return world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(bay.to_global(from),bay.to_global(to),5))

func _fire_at(bay: Section, rounds: int) -> void:
	var id := str(bay.name)
	for n in rounds:
		var hit := _probe(bay)
		if hit.is_empty() or damage._site_of(hit.collider,hit.position,hit.normal)!=id:
			check(false,"No solid section on round %d: %s %s"%[n+1,id,hit])
			return
		damage.strike(hit.collider,hit.position,hit.normal)
		check(damage.is_ruined(id)==(n+1==rounds),"Wrong resistance for "+id)
		await physics_frame
	check(_probe(bay).is_empty(),"Opening still blocked: "+id)

func _sections() -> void:
	var now := damage._now()
	var lot: Damage.Ruin = damage._sites.city_02.root
	var bays := []
	for suffix in ["_partition","_upper","_divider","_roof","_breach"]:
		var bay: Section = damage._sites["city_02"+suffix].root
		await _fire_at(bay,2 if bay.bit in [Section.PARTITION,Section.DIVIDER] else (4 if bay.bit==Section.LOWER else 3))
		bays.append(bay)
		for open in bays:
			check(_probe(open).is_empty(),"Opening reclosed by another section: "+str(open.name))
	check(not damage.is_ruined("city_02") and damage._wear.city_02==3*Damage.ROUND_DAMAGE,
		"Both floors of one pier, the roof and two room dividers cannot bring down the block")
	var roof: Section = damage._sites.city_02_roof.root
	var under := roof.global_position-Vector3.UP*2
	check(not world._is_player_in_house(under) and world._is_player_in_house(under-Vector3.UP*4),
		"A roof hole exposes the top floor, not the room below the slab")
	var door: WindowGlass = damage.glazing.city_02_door
	damage.shatter(door.site,0,door.global_position)
	check(door.broken.size()==1 and not damage.recover(now+H-5),"No early glazing repair")
	damage.recover(now+H+30)
	check(door.broken.is_empty() and not damage.shattered.has(door.site) and door._shape.shape!=null,
		"Replaced pane and solid backing after one hour")
	if camera:
		await _view("cortes",under+Vector3(1,14,2),under)
		# A GPU readback can resume after physics for this frame.
		await physics_frame
	damage.recover(now+2*H+30)
	check(not damage._wear.has("city_02") and damage.is_ruined("city_02_breach"),"Surface repairs leave a real hole")
	damage.recover(now+4*H+30)
	await physics_frame
	for bay in bays:
		check(_probe(bay).is_empty()==(bay.bit not in [Section.LOWER,Section.PARTITION]),"Independent four-hour repair: "+str(bay.name))
	check(not damage._sites.city_02_breach.root._blocker.has("breach") and not damage.in_ruins(lot.position),
		"Passage removed without losing upstairs")
	damage.recover(now+6*H+30)
	await physics_frame
	for bay in bays:
		check(not _probe(bay).is_empty(),"Missing original shape after repairs: "+str(bay.name))
	check(world._is_player_in_house(under) and damage.debris.is_empty(),"Shelter and street restored")
	var tiles: Section = damage._sites.house_1_roof.root
	await _fire_at(tiles,3)
	check(not damage._wear.has("house_1") and not world._is_player_in_house(tiles.global_position-Vector3.UP*2),
		"Village roof is local, not a support")
	damage.recover(damage._now()+6*H+1)
	await physics_frame
	check(not _probe(tiles).is_empty() and damage.buildings.repairs.is_empty(),"Village roof resealed: "+str(damage.buildings.repairs))

func _legacy() -> void:
	var before := damage._now()
	damage.restore_state({"ruined":["house_2"],"wear":{"house_3":84.},"glass":{"house_4_door":[0.]}})
	var rules := damage.buildings
	var now := damage._now()
	check(rules.repairs.size()==3 and rules.repairs.values().all(func(t): return t>=before and t<=now)
		and not damage.recover(before+H-1.),"Old damage gets a full first cycle, not an immediate repair")
	damage.recover(now+2*H+1.)
	check(damage.shattered.is_empty() and damage._wear.is_empty() and damage.is_ruined("house_2"),
		"Legacy glazing and structural stress clear independently")
	var center: Vector3 = damage._sites.house_2.root.global_position
	var offline := Node3D.new()
	world.add_child(offline)
	offline.position = center+Vector3.RIGHT*200
	offline.set_meta("saved_pos",center)
	world.proxy_by_client_id.offline = offline
	var due := now+12*H+1.
	check(not damage.recover(due),"A parked survivor's sleeping position takes priority over its temporary transform")
	world.proxy_by_client_id.erase("offline")
	offline.free()
	for structures in [world._built_campfires,world._built_shelters,world._planted_crops]:
		structures.append({"pos":[center.x,center.y,center.z]})
		check(not damage.recover(due),"Do not build over a saved fire, shelter or crop")
		structures.pop_back()
	world._install_construction()
	world.construction.rows.base_probe = {"id":"base_probe","base":"","pos":center}
	check(not damage.recover(due),"No restoration over a player's foundation")
	world.construction.rows.erase("base_probe")
	check(damage.recover(due) and rules.repairs.is_empty() and not damage.is_ruined("house_2"),
		"Reopen the old house only after the footprint clears")
	await physics_frame

func _wall(lot: Damage.Ruin, side: Vector3) -> Dictionary:
	var target := Vector3(1.32,1.4,0) if side.z else Vector3(0,1.4,-1.68)
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(
		lot.to_global(target+side*(lot.bounds.size*.5+Vector3.ONE)),lot.to_global(target),5))

func _hit(lot: Damage.Ruin, side: Vector3, rounds: int) -> void:
	var hit := _wall(lot,side)
	if hit.is_empty() or damage._site_of(hit.collider,hit.position,hit.normal)!=str(lot.name):
		check(false,"Missing bearing wall "+str(lot.name)+" "+str(side))
		return
	for i in rounds:
		damage.strike(hit.collider,hit.position,hit.normal)
		if damage.is_ruined(str(lot.name)):
			break

func _cycle() -> void:
	var lot: Damage.Ruin = damage._sites.house_1.root
	var front := lot.to_global(Vector3(14,6,18))
	var focus := lot.to_global(Vector3(0,2,0))
	var socket := lot.to_global(Vector3(.25,1.24,.3))
	Stock.place(world,"supply_a","water",socket)
	Stock.place(world,"supply_b","knife",socket+Vector3.LEFT)
	var bottle: WorldAction = world.world_actions_by_id.supply_a
	var original := bottle.global_position
	var count := world.wildlife_blockers.size()
	var door: Door = world.get_node("Casa abandonada 1 Door")
	var gun := Survivor.new()
	world.add_child(gun)
	gun.position = lot.position+Vector3.RIGHT*110
	world.player = gun
	await _view("intacta",front,focus)
	_hit(lot,Vector3.FORWARD,32)
	check(not damage.is_ruined("house_1") and damage.marks.size()==1 and damage._wear.house_1==126.,
		"A whole burst into the same backing spends only one load path")
	_hit(lot,Vector3.RIGHT,2)
	check(not damage.is_ruined("house_1"),"Second support holds until its last hit")
	_hit(lot,Vector3.RIGHT,1)
	await physics_frame
	if not damage.is_ruined("house_1"):
		check(false,"Missing two-support collapse")
		return
	var now: float = damage.buildings.repairs.house_1
	check(not door.is_inside_tree() and not damage.glazing.has("house_1_door") and damage.in_ruins(focus)
		and not world._is_player_in_house(focus) and bottle.global_position.y<.4,"Removed shelter and placed supplies")
	check(world._claim_world_pickup("supply_b",1),"Reserve a single item from the ruins")
	world._commit_pickup(world.world_actions_by_id.supply_b)
	var dropped := {"id":"repair_drop","name":"Semillas","type":"resource","qty":3,"pos":lot.global_position+Vector3.UP*.07}
	world._track_dropped_item(dropped)
	check(world.wildlife_blockers.size()>count,"The rubble owns its own obstacles")
	check(not damage.recover(now+3*H+1),"Player within 150 m holds the first phase")
	gun.is_dead = true
	check(damage.buildings.safe(world,lot,now+3*H+1),"A dead local player cannot reserve the repair area")
	gun.is_dead = false
	gun.position += Vector3.RIGHT*60
	world._server_saved_players.test = {"pos":[focus.x,focus.y,focus.z],"health":80}
	check(not damage.recover(now+3*H+1),"Saved offline occupant without a proxy")
	world._server_saved_players.clear()
	var bot := Node3D.new()
	world.add_child(bot)
	bot.set_meta("is_ai_bot",true)
	bot.position = focus
	world.server_proxies[120] = bot
	check(not damage.recover(now+3*H+1),"Bot inside the fallen house")
	bot.set_meta("proxy_health",0.)
	check(damage.buildings.safe(world,lot,now+3*H+1),"No reservation for a proxy that has lost its last HP")
	world.server_proxies.clear()
	world.ground_vehicles["probe"] = bot
	check(not damage.recover(now+3*H+1),"Parked vehicle blocks reconstruction")
	world.ground_vehicles.erase("probe")
	bot.free()
	damage.buildings.fighting(damage._sites,focus,now+3*H)
	check(not damage.recover(now+3*H+599),"Recent combat blocks all phases")
	if camera:
		await create_timer(7.).timeout
		await _view("ruina",front,focus)
	for step in [1,2,3]:
		check(damage.recover(now+step*3*H+600) and damage.buildings.stages.get("house_1")==step,
			"House recovery stage "+str(step))
		await physics_frame
		check(world.has_node("Ruin_house_1")== (step==1) and world.has_node("Patio_house_1")== (step>=2)
			and world.has_node("PatioCubierta_house_1")== (step==3),"Physical work layers "+str(step))
		if step>=2:
			var body: StaticBody3D = world.get_node("Patio_house_1")
			var post := body.get_child(0) as CollisionShape3D
			check(world.is_bot_blocked_at(post.global_position,.35) and not lot.contains(bottle.global_position)
				and damage.debris.is_empty(),"Workers have real obstacles, supplies accessible, street cleared")
		if step==2:
			gun.position = focus
			check(not damage.recover(now+24*H) and not world.has_node("PatioCubierta_house_1"),"No roof over the visitor")
			gun.position = focus+Vector3.RIGHT*200
		await _view(["","limpieza","andamio","restauracion"][step],front,focus)
	var fixed := world.wildlife_blockers.size()
	check(damage.is_ruined("house_1") and not door.is_inside_tree(),"No premature restored wall")
	damage.recover(now+12*H+1)
	await physics_frame
	await physics_frame
	check(not damage.is_ruined("house_1") and door.is_inside_tree() and not door.is_open and world._is_player_in_house(focus)
		and not _wall(lot,Vector3.FORWARD).is_empty() and damage.glazing.has("house_1_door"),"Full house and physics back after 12 hours")
	check(bottle.global_position.distance_to(original)<.01 and world.is_action_depleted("supply_b")
		and not world._claim_world_pickup("supply_b",1),"Only the unclaimed supply went back to its shelf")
	var seeds: WorldAction = world.world_actions_by_id.repair_drop
	check(not lot.contains(seeds.global_position) and seeds.get_meta("item_quantity")==3
		and seeds.global_position.distance_to(world._entry_position(dropped))<.01,"Player drop preserved outside the new walls")
	check(world._ruin_passages.is_empty() and damage._ruins.is_empty() and damage.landings.is_empty()
		and damage.debris.is_empty() and damage.buildings.stages.is_empty() and not world.has_node("Patio_house_1")
		and not world.has_node("PatioCubierta_house_1"),"No duplicate navigation passage, scaffold or debris")
	await _view("recuperada",front,focus)
	await _fire_at(damage._sites.house_1_breach.root,3)
	_hit(lot,Vector3.RIGHT,3)
	check(damage.is_ruined("house_1") and world.wildlife_blockers.size()==fixed,"Second siege reuses the same rubble blockers")
	damage.recover(damage._now()+9*H+1)
	check(world.has_node("PatioCubierta_house_1") and world.wildlife_blockers.size()==fixed,"Reuse the worksite's blockers")
	damage.recover(damage._now()+12*H+5)
	await physics_frame
	check(not _ray(damage._sites.house_1_breach.root).is_empty() and door.is_inside_tree(),"Intact wall after second rebuild")
	world.player = null
	gun.free()

func _limit() -> void:
	for i in range(1,7):
		var lot: Damage.Ruin = damage._sites["city_%02d"%i].root
		_hit(lot,Vector3.FORWARD,3)
		_hit(lot,Vector3.RIGHT,3)
		check(not damage.is_ruined(str(lot.name)),"Large building needs three distinct supports")
		_hit(lot,Vector3.BACK,2)
		check(damage.is_ruined(str(lot.name))==(i<=5),"District limit number "+str(i))
	await _fire_at(damage._sites.city_06_breach.root,4)
	var door: WindowGlass = damage.glazing.city_06_door
	damage.shatter(door.site,0,door.global_position)
	check(door.broken.has(0) and damage.is_ruined("city_06_breach") and not damage.is_ruined("city_06"),
		"Glazing and bay remain destructible at capacity")
	var now := damage._now()
	damage.recover(now+12*H+2)
	check(damage.buildings.stages.size()==5 and damage.is_ruined("city_01"),"A city block is still rebuilding at 12 hours")
	damage.recover(now+24*H+2)
	await physics_frame
	check(damage._ruins.is_empty() and damage.ruined.is_empty(),"The district recovers after 24 hours")
	var next: Damage.Ruin = damage._sites.city_06.root
	for side in [Vector3.FORWARD,Vector3.RIGHT,Vector3.BACK]:
		_hit(next,side,3)
	check(damage.is_ruined("city_06"),"The next block can fall after repairs")

func _stock() -> void:
	var pad := Base.pad(0)
	world.fuel_sites.motor = Base.ORIGIN+Vector3(77,0,25)
	var heli := Apache.new()
	var car := Truck.new()
	world._register_vehicle(heli,world.helicopters,"apache_1",pad,0)
	world._register_vehicle(car,world.ground_vehicles,"humvee_1",world.fuel_sites.motor,0)
	heli.set_physics_process(false)
	car.set_physics_process(false)
	heli.occupant = 1
	car.crew[Truck.GUNNER] = 2
	heli.ammo = 42
	car.ammo = 0
	heli._fire_control(4.95)
	car._fire_control(4.95)
	check(heli.ammo==42 and car.ammo==0,"No early rounds")
	var saved: Dictionary = JSON.parse_string(JSON.stringify(heli.save_state()))
	heli.occupant = 0
	heli._reset_gun()
	heli.restore_state(saved)
	heli.occupant = 1
	check(is_equal_approx(heli.rearming,4.95) and heli.service_stock()==120,
		"Resume a partial reload on the same pad without charging the magazine early")
	heli._fire_control(.06)
	car._fire_control(.06)
	check(heli.ammo==120 and car.ammo==42 and car.service_stock()==0,"Simultaneous requests split a single belt")
	car._fire_control(6.)
	check(car.ammo==42 and not car.rearming,"An empty depot does not start an endless countdown")
	var gunner := Node3D.new()
	world.add_child(gunner)
	world.player = gunner
	car.crew[Truck.GUNNER] = 1
	car.ammo = 0
	check(car.accept_gunner(1,Vector2.ZERO,true),"A valid gunner presses the trigger")
	car._fire_control(.016)
	check(car.ammo==0 and not world.has_node("ApacheRound"),"An empty vehicle cannot fire on credit")
	world.player = null
	gunner.free()
	car.crew[Truck.GUNNER] = 2
	world.fuel_sites.taller = Vector3(104,0,782)
	car.position = world.fuel_sites.taller
	car._fire_control(6.)
	check(car.at_depot() and car.service_stock()==-1 and car.ammo==0,"Fuel only at a civilian pump")
	world.fuel_sites.vega = world.SouthSites.FIELD_DEPOT
	car.position = world.fuel_sites.vega
	car._fire_control(5.01)
	check(car.ammo==120 and car.service_stock()==0 and heli.service_stock()==0,
		"La Vega has its own belt, independent from the Lince motor pool")
	var stores := Damage.Stores.new()
	stores.restore(JSON.parse_string(JSON.stringify(damage.save_state())).magazines)
	var refill: float = stores.stores.lince[1]
	check(absf(refill-damage._now()-86400.)<1. and stores.available("lince",refill-1.)==0
		and stores.available("lince",refill)==120 and stores.draw("lince",240,refill+2*86400)==120,
		"Restock deadline survives JSON without banking days")

func _view(label: String, eye: Vector3, target: Vector3) -> void:
	if not camera or output.is_empty():
		return
	camera.position = eye
	camera.fov = 46.
	camera.look_at(target)
	for i in 6:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join(label+".png"))
