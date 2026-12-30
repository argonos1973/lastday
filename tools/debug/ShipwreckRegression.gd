extends "res://tools/debug/SailboatRegression.gd"
## Real cannon flight, including a miss, an occupied target and both ends of
## the painter. Optional --preview --preview-output=<directory> uses the GLBs.
const Apache = preload("res://scripts/Apache.gd")
const Truck = preload("res://scripts/Humvee.gd")
const War = preload("res://scripts/WarDamage.gd")
const BotTravel = preload("res://scripts/bot_ai/BotBoatTravel.gd")
const TARGETS := ["lake", "eastsail", "eastlarge", "eastfish"]
const AIM := [Vector3(.2,.56,1), Vector3(0,4.4,-.36), Vector3(0,2.66,2), Vector3(-2,2.5,-12)]
var world: PersistentWorld
var gun: Apache
var camera: Camera3D
var output := ""
var preview := false

func run() -> void:
	preview = "--preview" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.trim_prefix("--preview-output=")
	world = PersistentWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = root.get_node("NetworkManager")
	world.net.is_host = true
	world.net.is_dedicated_server = not preview
	world.net.is_connected = false
	world.player = Node3D.new()
	world.add_child(world.player)
	world.war_damage = War.new()
	world.add_child(world.war_damage)
	if preview:
		world._create_environment()
		world._create_day_night()
		world.day_cycle.set_process(false)
		world.day_cycle.time_of_day = 15.25
		world.day_cycle._update_lighting()
		camera = Camera3D.new()
		camera.far = 3200
		camera.fov = 47
		world.add_child(camera)
		camera.make_current()
	C.create(world, not preview)
	world._spawn_helicopter("apache_1", OPEN_WATER + Vector3(0,42,68), 0)
	gun = world.helicopters.apache_1
	gun.set_physics_process(false)
	gun.occupant = 1
	gun.rpm = 1
	gun.landed = false
	var skiff := Fixtures.BoatScript.new()
	world.lake_rowboat = skiff
	world.add_child(skiff)
	var at := OPEN_WATER
	var saved := {"east_boats":{}}
	for i in TARGETS.size():
		var id: String = TARGETS[i]
		var ship = skiff if id == "lake" else world.east_boats[id]
		ship.position = at
		ship.rotation.y = PI/2
		var tender = ship.towed_boat if ship.has_method("tow_boat") else null
		if tender != null:
			tender.position = ship.tender_abeam_position()
		if id == "eastsail":
			ship.hoist = 1
			ship.boom = 0.0
		ship.set_physics_process(false)
		if id == "eastfish" and not preview:
			_offline_crew(ship)
		var aim_at: Vector3 = ship.to_global(AIM[i])
		gun.position = aim_at + Vector3(0,40,68)
		if preview:
			_frame(ship,i)
		await physics_frame
		await physics_frame
		if i == 0:
			var miss := await _fire(at+Vector3.RIGHT*4.5)
			check(miss.has("splash") and not ship.destroyed, "A round off the bow hits only water")
			var hits := []
			PlayerController.launch_firearm_projectiles(world,aim_at+Vector3.UP*15,Vector3.DOWN,Vector3.ZERO,[],
				PlayerController.RIFLE_NAME,func(body,p,d,n):
					hits.append(body)
					world._server_aircraft_contact(body,p,d,n,1,PlayerController.RIFLE_NAME))
			await wait_for(func(): return not hits.is_empty(),2,"Rifle contact")
			check(hits == [ship] and not ship.destroyed, "A rifle bullet stops at the wood without sinking the boat")
		if id == "eastsail" and not preview:
			ship.hoist = 0
			var through := await _fire(aim_at)
			check(through.has("splash") and not ship.destroyed,"No invisible hitbox over a lowered mainsail")
			ship.hoist = 1
		if preview:
			await _capture(id,"before")
		var before: Vector3 = ship.position
		var impact := await _fire(aim_at)
		check(impact.get("body") == ship and ship.destroyed, "%s: direct hit at %s" % [id,impact.get("at")])
		if not ship.destroyed:
			continue
		check(not ship.sink_from_cannon(aim_at) and not ship.can_board_from(before)
			and not ship.deck_contains(Vector3(0,2.3,0)) and not ship.is_in_group("water_boats")
			and not ship.collision_layer and not BotTravel.new()._available(ship,101),
			id+": no second explosion, dry deck, mask, collision or boarding")
		check(world.war_damage.marks.is_empty(), id+": no decal left suspended")
		if tender != null:
			check(not ship.is_towing() and not tender.destroyed and not tender.has_meta("towed_by_large")
				and tender.can_board_from(tender.position) and not ship.tow_boat(tender), id+": tender cast off intact")
		if id == "eastfish" and not preview:
			_check_crew(ship)
		var record: Dictionary = JSON.parse_string(JSON.stringify(ship.save_state()))
		if i == 0:
			saved.rowboat = record
		else:
			saved.east_boats[id] = record
		check(record.get("destroyed",false) and not record.has("bot_journey")
			and not ship._snapshot().has("ignite"), id+": a save during descent is final, not another detonation")
		if preview:
			await _present(ship)
		else:
			check(not ship._wreck_fx and not ship.visual and not ship.is_processing(), id+": dedicated logic only")
		at.z -= 90
	if not preview:
		await _finish_and_reload(saved)
	world._scene_quitting = true
	world._quit_final_sent = true
	world.net.players.clear()
	world.free()
	await process_frame
	print("SHIPWRECK_ERRORS=", errors)
	quit(int(errors > 0))

func _fire(at: Vector3, weapon = gun) -> Dictionary:
	var before: int = weapon.ammo
	var angle: Vector2 = weapon._bearing(weapon.to_local(at))
	weapon._fire_control(.2)
	weapon.accept_gunner(1,angle,true)
	weapon.accept_gunner(1,angle,false)
	weapon._fire_control(DT)
	var shot := world.get_node_or_null("ApacheRound")
	var result := {}
	check(shot != null and weapon.ammo == before-1,"One shell fired from the "+weapon.vehicle_kind)
	if shot != null:
		shot.impact.connect(func(body,p,_distance,_normal): result.merge({"body":body,"at":p}))
		shot.water_impact.connect(func(p): result["splash"] = p)
		for frame in 32:
			await physics_frame
			if not result.is_empty():
				break
	return result

func _offline_crew(ship) -> void:
	# These are the same temporary IDs a cold server gives retained bodies.
	for n in 4:
		var id := -2-n
		var cid := "retained%d"%n
		world.net.players[id] = {"offline":true,"client_id":cid,"pos":ship.position,"anim":"idle"}
		world._spawn_server_proxy(id,ship.position)
		var proxy: Node3D = world.server_proxies[id]
		proxy.set_meta("client_id",cid)
		proxy.set_meta("saved_inventory",[Item.create("Trapos","resource",.05,3).to_dict()])
		proxy.set_meta("saved_health",76.0)
		proxy.set_meta("proxy_health",76.0)
		proxy.set_meta("saved_sleeping",n==0 or n==2)
		world.proxy_by_client_id[cid] = proxy
		world.server_proxies.erase(id)
		var berth := {"seat":n-1,"boat_id":ship.boat_id,"offset":[0,0,0],"return":[530,1,4710]}
		if n == 0 or n == 2:
			berth.bunk = n/2
		check(ship.restore_rider(id,berth), "Restored sailor %d"%id)

func _check_crew(ship) -> void:
	var records: Dictionary = world._collect_server_players()
	var exits := []
	var ok: bool = records.size() == 4 and ship.occupant == 0 and not ship._crew_count() and ship.sleepers.is_empty()
	for cid in records:
		var data: Dictionary = records[cid]
		var point := Vector3(data.pos[0],data.pos[1],data.pos[2])
		ok = ok and data.sailboat.is_empty() and not data.get("sleeping",false) and data.inventory[0].quantity == 3 and data.health == 76.0 \
			and point.distance_to(ship.position) < 22 and is_equal_approx(point.y,C.WATER_Y) \
			and not exits.any(func(other): return other.distance_to(point) < 1.0)
		exits.append(point)
	check(ok, "Four separate water exits, two sleepers awake, saved equipment and no stale berths: "+str(exits))

func _finish_and_reload(saved: Dictionary) -> void:
	var ship = world.east_boats.eastfish
	var other = world.east_boats.easttender
	var launch = world.east_boats.east
	other.position = Vector3(715,.065,1100)
	launch.position = Vector3(729,.065,1100)
	var fresh = preload("res://scripts/LargeSailboat.gd").new()
	fresh.boat_id = "tow_fixture"
	fresh.position = other.position+Vector3.RIGHT*7.5
	world.add_child(fresh)
	world.east_boats[fresh.boat_id] = fresh
	fresh.set_physics_process(false)
	var truck := Truck.new()
	world._register_vehicle(truck,world.ground_vehicles,"humvee_1",other.position+Vector3.BACK*32,0)
	truck.set_physics_process(false)
	truck.crew[Truck.GUNNER] = 1
	check(fresh.tow_boat(other),"Moor the loose skiff to the test cruiser")
	await physics_frame
	var hit := await _fire(other.position+Vector3.UP*.6,truck)
	check(hit.get("body")==other and other.destroyed and not fresh.is_towing() and not fresh.destroyed and not fresh.can_tow(other),
		"Hitting the tender frees the tow vessel, not the other way round")
	Engine.time_scale = 6.0
	await create_timer(9.0).timeout
	check(ship.sink_progress > .35 and ship.sink_progress < .85 and ship.position.y < -1.0,
		"Authority lowers even the anchored trawler gradually")
	await create_timer(11.0).timeout
	Engine.time_scale = 1.0
	check(ship.sink_progress == 1.0 and not ship.visible and ship.position.y < -20
		and world.lake_rowboat.sink_progress == 1.0 and world.east_boats.eastlarge.sink_progress == 1.0
		and world.east_boats.eastsail.sink_progress == 1.0, "All four losses finish below the surface")
	var fresh_world := PersistentWorld.new()
	fresh_world.net = world.net
	root.add_child(fresh_world)
	for id in TARGETS:
		var previous = world.lake_rowboat if id == "lake" else world.east_boats[id]
		var hull = previous.get_script().new()
		hull.boat_id = id
		if id == "lake":
			fresh_world.lake_rowboat = hull
		else:
			fresh_world.east_boats[id] = hull
		fresh_world.add_child(hull)
	SaveGameHooks.restore_boats(fresh_world,saved)
	for boat in [fresh_world.lake_rowboat]+fresh_world.east_boats.values():
		check(boat.destroyed and boat.sink_progress == 1.0 and not boat.visible and not boat.collision_layer
			and not boat._wreck_fx and not boat._snapshot().has("ignite"), boat.boat_id+": cold restore below surface")
	fresh_world.free()

func _frame(ship, index: int) -> void:
	var size: float = [9.,13.,23.,48.][index]
	var lift: float = [.15,.31,.29,.16][index]
	camera.position = ship.position+Vector3(-.41,.59,.94)*size
	camera.look_at(ship.position+Vector3.UP*size*lift)

func _capture(id: String, phase: String) -> void:
	if output.is_empty():
		return
	await RenderingServer.frame_post_draw
	var image := root.get_texture().get_image()
	check(image.save_png(output.path_join(id+"-"+phase+".png")) == OK, "Captured "+id+" / "+phase)

func _present(ship) -> void:
	var id: String = ship.boat_id
	check(is_instance_valid(ship._wreck_fx) and not ship.is_in_group("water_boats"), id+": fire above flooding deck")
	for phase in [["ignition",.39/ship._sink_profile().x],["fire",.28],["list",.53],["plunge",.75],["sunk",1.]]:
		if not await wait_for(func(): return ship.sink_progress >= phase[1], 20., id+": "+phase[0]):
			return
		await _capture(id,phase[0])
	check(not ship.visible and not is_instance_valid(ship._wreck_fx), id+": extinguished")
