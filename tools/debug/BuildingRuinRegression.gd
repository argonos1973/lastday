extends "res://tools/debug/ServerWorldRegression.gd"
## The actual map, including the shared Lince collider. No listener or user save.
## Repeat with --fallback-nav. --reload also builds a fresh world from JSON.
const Damage = preload("res://scripts/WarDamage.gd")
const Base = preload("res://scripts/NorthAirbase.gd")
const Truck = preload("res://scripts/Humvee.gd")
const Navigation = preload("res://tools/debug/BotHouseTraversalRegression.gd")
const STEP := 1./60.
const MASK := 5 | WindowGlass.LAYER
var world: World
var damage: Damage
var air
var truck
var manager: SurvivorBotManager
var shots := 0
var supplies := {}
var output := ""
var camera: Camera3D

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.get_slice("=",1)
			DirAccess.make_dir_recursive_absolute(output)
	var server := DisplayServer.get_name()=="headless"
	await _map(server)
	await _pass()
	await _battery()
	var state := JSON.parse_string(JSON.stringify(SaveGameHooks.collect_world_data(world))) as Dictionary
	# Remaining sites: survey a real, solid exterior before collapsing it.
	var count := 0
	for id: String in damage._sites.keys():
		if not damage._sites.has(id) or not damage._sites[id].root is Damage.Ruin:
			continue
		count += 1
		if not damage.is_ruined(id):
			_survey(id)
	await physics_frame
	await physics_frame
	_check_ruins()
	if server:
		check_presentation(world,"demolished")
	print("RUINS lots=",count," shots=",shots," drops=",supplies.size()," nav=",world.bot_nav.get_class()," failures=",failures)
	world.free()
	await process_frame
	if "--reload" in OS.get_cmdline_user_args():
		await _map(server)
		SaveGameHooks.apply_saved_world_data(world,state)
		await physics_frame
		await physics_frame
		for id: String in state.war_damage.ruined:
			check(damage.is_ruined(id) and world.has_node("Ruin_"+id),"Missing ruin on reload: "+id)
		check(not world.has_node("Collapse") and not world.has_node("ShatteringGlass"),"Silent reload")
		check(damage._wear==state.war_damage.wear and damage.marks.size()==state.war_damage.marks.size(),
			"Independent partial damage and scars survive JSON")
		check(damage.glazing.VegaControl.broken.size()==1,"Only the shot pane stays open")
		_check_ruins()
		world.free()
		await process_frame
	print("BUILDING_FAILURES=",failures)
	quit(int(failures>0))

func _map(server: bool) -> void:
	world = await generate_world(World.new(),server,not server)
	manager = Navigation.Manager.new()
	world.add_child(manager)
	manager.world = world
	manager.set_process(false)
	world.survivor_bot_mgr = manager
	world.player = CharacterBody3D.new()
	world.add_child(world.player)
	for craft in world.helicopters.values()+world.ground_vehicles.values()+world.east_boats.values():
		craft.set_physics_process(false)
	damage = world.war_damage
	air = world.helicopters.apache_2
	truck = world.ground_vehicles.humvee_1
	if not server:
		world.day_cycle.fixed_time = true
		world.day_cycle.time_of_day = 12
		world.day_cycle._update_lighting()
		camera = Camera3D.new()
		world.add_child(camera)
		camera.make_current()

func _pass() -> void:
	var spot := Vector3(-398.1,101.75,-420.4)
	air.rotation.y = -2.42
	var forward: Vector3 = -air.global_basis.z
	air.position = spot-forward*48
	air.velocity = forward*32
	air.rpm = 1.
	air.landed = false
	air.occupant = 1
	var timings := []
	var distance := INF
	for tick in 100:
		air.accept_input(1,Vector4(1,0,0,0))
		var start := Time.get_ticks_usec()
		air.simulate(STEP)
		timings.append(Time.get_ticks_usec()-start)
		distance = minf(distance,air.position.distance_to(spot))
	check(distance<1 and (air.position-spot).dot(forward)>17 and air.health==air.MAX_HEALTH,
		"Apache crosses the recorded Cima position without stopping: "+str(air.position))
	var tower := Transform3D(Basis.IDENTITY,Vector3(-382.42,108,-382.42))
	check(not air._clear_flight(tower,Vector3.ZERO) and air.test_move(tower,Vector3.ZERO,null,.001,true),
		"The real communications tower still stops the helicopter")
	timings.sort()
	print("CIMA simulated=100 nearest_m=",distance," median_us=",timings[50]," max_us=",timings.back())

func _battery() -> void:
	var control := Base.CONTROL
	await _view("Lince",control+Vector3(24,15,-44),control+Vector3.UP*10)
	for gun in [air,truck]:
		var index := 1 if gun==air else 2
		var p := control+Vector3(.83 if gun==air else 2.45,17.44,-6.56)
		await _fire(gun,control+Vector3(0,19 if gun==air else .02,-42),p)
		check(damage.glazing.LinceControl.broken.size()==index and damage.marks.is_empty()
			and damage._wear.get("LinceControl")==index*Damage.ROUND_DAMAGE,"Glass: one hole, one hit and no scar")
	await _view("Cristal",control+Vector3(5,18,-15),control+Vector3(.9,17,-6))
	await _demolish("LinceControl",Vector3(-2516.79,105.35,-910.57),Vector3.FORWARD)
	await _demolish("lince_guard_0",Vector3(-2404.37,96.24,-996.07),Vector3.FORWARD)
	await _demolish("lince_bay_-36",Vector3(-2496.1,96.1,-919.28),Vector3.FORWARD)
	check(not _ray(Base.ORIGIN+Vector3(0,2,54),Base.ORIGIN+Vector3(0,2,50)).is_empty()
		and not _ray(Base.ORIGIN+Vector3(0,2,64),Base.ORIGIN+Vector3(0,2,58)).is_empty(),
		"Neighbouring hangar and perimeter still solid on the same body")
	await _fire(air,Vector3(24,28,646),Vector3(24,8,658.9))
	check(damage._wear.get("city_02")==Damage.ROUND_DAMAGE,"Roof belongs to the same city lot")
	await _demolish("city_02",Vector3(23.36,2.71,656.86),Vector3.FORWARD)
	await _demolish("litoral_07",Vector3(20.46,1.58,625),Vector3.FORWARD)
	await _demolish("clock_tower",Vector3(38.6,12.8,743.8),Vector3.FORWARD)
	var radio := Vector3(-382.42,108,-382.42)
	var route := manager._bot_tower_at(radio)
	check(not route.is_empty(),"The intact summit has a climbing route")
	var guard := {"explore_target":radio,"climb_route":route.get("points",[]),"climb_i":1,
		"_ambush":{"post":radio},"_overwatch":{"post":radio},"path":[radio],"_facade_path":[radio]}
	manager.bots[991] = guard
	await _demolish("summit_comms",radio,Vector3.FORWARD)
	check(manager._bot_tower_at(radio).is_empty() and guard.climb_route.is_empty()
		and not guard._ambush.has("post") and not guard.has("_overwatch")
		and guard.path.is_empty() and not guard.has("_facade_path"),"A pending climb and ambush abandoned the fallen tower")
	manager.bots.erase(991)
	await _demolish("house_1",Vector3(-25,3.5,-22.7),Vector3.FORWARD)
	await _fire(truck,Vector3(40,1,700.1),Vector3(50.9,2.3,700.1))
	check(damage._wear.get("city_07")==Damage.ROUND_DAMAGE,"Partial facade damage")
	damage.shatter("VegaControl",0,damage.glazing.VegaControl.global_position)
	for entry in [
		["west_Hall",Vector3(-11.86,6.14,-25.51),Vector3.LEFT,air],
		["west_Power",Vector3(3.87,1.89,-13),Vector3.BACK,truck],
		["west_Landing",Vector3(-11.13,1.89,-13),Vector3.BACK,air],
		["faro",Vector3(-9.4,1.84,2),Vector3.LEFT,truck]]:
		var id: String = entry[0]
		var glass: WindowGlass = damage.glazing[id]
		var p := glass.to_global(entry[1])
		var from: Vector3 = p+glass.global_basis*entry[2]*12+Vector3.UP*(1.5 if entry[3]==air else -1.75)
		await _fire(entry[3],from,p)
		check(glass.broken.size()==1 and damage._wear.get(id)==Damage.ROUND_DAMAGE,"One structural glass hit: "+id)

func _fire(gun, at: Vector3, target: Vector3) -> void:
	air.occupant = 1 if gun==air else 0
	truck.crew[Truck.GUNNER] = 1 if gun==truck else 0
	var other = truck if gun==air else air
	other.position = Base.ORIGIN+Vector3(0,120,0)
	gun.position = at
	gun.rotation.y = atan2(at.x-target.x,at.z-target.z)
	var angles: Vector2 = gun._bearing(gun.to_local(target))
	gun._fire_control(gun.SHOT_INTERVAL)
	var before: int = gun.ammo
	check(gun.accept_gunner(1,angles,true) and gun.accept_gunner(1,angles,false),"Tap "+gun.boat_id)
	gun._fire_control(STEP)
	var shot := world.get_node_or_null("ApacheRound")
	if not shot:
		check(false,"No round: "+gun.boat_id)
		return
	shots += 1
	var contacts := []
	shot.impact.connect(func(body,p,_d,_n): contacts.append([body.name,p]))
	shot.set_physics_process(false)
	for i in 12:
		shot._physics_process(STEP)
		if shot.is_queued_for_deletion():
			break
	check(before-gun.ammo==1 and contacts.size()==1,"Single contact at %s: %s"%[target,contacts])
	await process_frame
	await physics_frame

func _demolish(id: String, point: Vector3, outside: Vector3) -> void:
	var site: Node3D = damage._sites[id].root
	var eye := point+outside*25+Vector3(8,5,0)
	await _view(id+"-intact",eye,point)
	var n := int(damage._wear.get(id,0.)/Damage.ROUND_DAMAGE)
	var total := int(damage._sites[id].strength/Damage.ROUND_DAMAGE)
	for i in range(n,total):
		var gun = air if i%2==0 else truck
		await _fire(gun,point+outside*12+Vector3.UP*(3 if gun==air else 0),point)
		if i<total-1 and damage._wear.get(id)!=(i+1)*Damage.ROUND_DAMAGE:
			check(false,"%s wrong damage after shot %d: %s"%[id,i+1,damage.save_state().wear])
			return
	check(damage.is_ruined(id) and not damage.marks.any(func(m): return m[5]==id),
		"Complete collapse without suspended scars: "+id)
	check(_ray(point+outside*2,point-outside*2).is_empty(),"Old wall still blocks "+id)
	print("DESTROYED ",id," rounds=",total," origin=",site.global_position)
	await _view(id+"-ruined",eye,site.global_position)

func _ray(a: Vector3, b: Vector3) -> Dictionary:
	return world.get_world_3d().direct_space_state.intersect_ray(PhysicsRayQueryParameters3D.create(a,b,MASK))

func _survey(id: String) -> void:
	var lot: Damage.Ruin = damage._sites[id].root
	for direction: Vector3 in [Vector3.BACK,Vector3.RIGHT,Vector3.FORWARD,Vector3.LEFT]:
		for height: float in [2.7,1.8,4.1,6.3]:
			var side := direction.cross(Vector3.UP)
			var target := Vector3.UP*height+side*lot.bounds.size*.23
			var hit := _ray(lot.to_global(target+direction*(lot.bounds.size*.5+Vector3.ONE*2)),lot.to_global(target))
			if hit.is_empty() or hit.collider is WindowGlass or damage._site_of(hit.collider,hit.position,hit.normal)!=id:
				continue
			for i in 20:
				damage.strike(hit.collider,hit.position,hit.normal)
				if damage.is_ruined(id):
					return
			break
	check(false,"No destructible exterior: "+id)

func _check_ruins() -> void:
	var occupied := {}
	for lot in damage._ruins:
		var id := str(lot.name)
		check(not world._is_player_in_house(lot.global_position) and not damage._wear.has(id)
			and not damage.glazing.has(id) and not damage._sites.has(id+"_breach"),"Stale site: "+id)
		for idx in lot._blockers:
			var p: Vector3 = world.wildlife_blockers[idx].pos
			check(idx not in world.bot_blocker_indices_at(p),"Stale obstacle "+id)
		if camera:
			check(world.has_node("Ruin_"+id+"/Debris"),"Missing visible debris "+id)
			if id.begins_with("CoastTower_"):
				check(not world.has_node(id) and not world.has_node(id+"Net"),"Floating coast tower "+id)
	if damage.is_ruined("city_watch"):
		check(not world.has_node("MilitaryBaseWatchTower") and not world.has_node("MilitaryBaseWatchTowerCamoNet")
			and world._watchtower_climb.is_empty(),"The city tower lost its stairs, mesh and net")
	if damage.is_ruined("summit_watch"):
		check(not world.has_node("SummitMilitaryWatchTower") and not world.has_node("SummitMilitaryWatchTowerCamoNet")
			and not manager._bot_overwatch_post("summit").is_finite(),"No summit watch post or hanging net")
	check(not manager._is_in_any_building_3d(Vector3(25,.1,663)) and not manager._is_in_clock_tower(manager.CT_ORIGIN)
		and not manager._is_in_any_building_3d(Base.CONTROL+Vector3.UP*16),"Obsolete bot route")
	var eyes := Camera3D.new()
	var aim := InteractionRaycast.new()
	aim.interaction_distance = GameConst.INTERACTION_DISTANCE
	world.player.add_child(eyes)
	world.player.add_child(aim)
	eyes.position = Vector3.UP*1.62
	for drop: Dictionary in world._dropped_items:
		var action = world.world_actions_by_id.get(drop.id)
		if not is_instance_valid(action) or action.depleted:
			continue
		var pos: Vector3 = action.global_position
		if not damage.in_ruins(pos):
			continue
		var ray := PhysicsRayQueryParameters3D.create(pos+Vector3.UP*.65,pos-Vector3.UP,air.FLIGHT_MASK)
		var ground := world.get_world_3d().direct_space_state.intersect_ray(ray)
		check(not ground.is_empty() and absf(pos.y-ground.position.y-.07)<.06 and world._entry_position(drop).distance_to(pos)<.01,
			"Suspended loot "+drop.id+" "+str(pos))
		var cell := Vector2(pos.x,pos.z).snapped(Vector2.ONE*.05)
		check(not occupied.has(cell),"Stacked loot: "+drop.id)
		occupied[cell] = drop.id
		check(_reachable(action,eyes,aim),"No clear approach for "+drop.id)
		if supplies.has(drop.id):
			check(pos.distance_to(supplies[drop.id])<.01,"Shifted after reload: "+drop.id)
		supplies[drop.id] = pos
	eyes.free()
	aim.free()
	check(supplies.has_all(["summit_comms_top_m4","frontier_lince_control"]),"Upper-floor supplies still present")

func _reachable(action: WorldAction, eyes: Camera3D, aim: InteractionRaycast) -> bool:
	var at := action.global_position
	if manager._loot_approach(action.action_id,at)!=at:
		return false
	# Aim at the item itself. Backpacks intentionally have no proximity
	# fallback and a nearby trigger must not steal the reticle.
	for i in 12:
		var p := at+Vector3.RIGHT.rotated(Vector3.UP,i*TAU/12)*.95
		p.y = world._placement_ground_y(p)
		if world.is_bot_blocked_at(p,GameConst.CHARACTER_RADIUS):
			continue
		world.player.global_position = p
		eyes.look_at(at)
		if aim.get_aimed_interactable(world.player,eyes)==action and InteractionRaycast.has_line_of_sight(world.player,action):
			return true
	return false

func _view(label: String, eye: Vector3, target: Vector3) -> void:
	if not camera or output.is_empty():
		return
	camera.position = eye
	camera.look_at(target)
	for i in 10:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join(label+".png"))
