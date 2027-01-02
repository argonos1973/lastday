extends "res://tools/debug/ServerWorldRegression.gd"
## Exercise every real site, not a demo wall. Repeat with --fallback-nav.
## A rendered run accepts --preview-output=<directory>.
const Damage = preload("res://scripts/WarDamage.gd")
const Section = preload("res://scripts/WallSection.gd")
const Navigation = preload("res://tools/debug/BotHouseTraversalRegression.gd")
var world: World
var manager: SurvivorBotManager
var camera: Camera3D
var output := ""
var crossings := 0

func run() -> void:
	var server := DisplayServer.get_name()=="headless"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.get_slice("=",1)
			DirAccess.make_dir_recursive_absolute(output)
	world = await generate_world() if server and "--world" in OS.get_cmdline_user_args() else await _districts(server)
	manager = Navigation.Manager.new()
	world.add_child(manager)
	manager.world = world
	manager.set_process(false)
	world.survivor_bot_mgr = manager
	var damage: Damage = world.war_damage
	var bays: Array[Section] = []
	for site in damage._sites.values():
		if site.root is Section and site.root.bit==Section.LOWER:
			bays.append(site.root)
	check(bays.size()==28, "12 different village lots and 16 city lots")
	for bay in bays:
		var id: String = bay.get_meta("war_site")
		var hit := _ray(bay)
		if hit.is_empty():
			check(false, id+" missing intact collision")
			continue
		var inside := bay.to_global(Vector3(1.,.1,0))
		var outside := bay.to_global(Vector3(-1.65,.1,0))
		check(manager._wall_between(outside,inside) and world.is_bot_blocked_at(bay.global_position,.42),
			id+" initially sealed")
		var city := id.begins_with("city_")
		var upper: Section = damage._sites[bay.building_id+"_upper"].root if city else null
		var upper_first := city and bay.building_id.trim_prefix("city_").to_int()%2==0
		if upper_first:
			await _pier(upper,bay,false)
		var preview := camera!=null and id in ["house_1_breach","house_10_breach","city_01_breach","city_03_breach"]
		if preview:
			await _picture(bay,"intact")
		var far := _ray(bay,Vector3(0,1.2,-2.05))
		if not far.is_empty():
			check(damage._site_of(far.collider,far.position,far.normal)==bay.building_id,id+" far hit belongs to the lot")
			# The two city piers already take seven of the eight rounds.
			if not city:
				damage.strike(far.collider,far.position,far.normal)
		check(not damage._wear.has(id),id+" a nearby hit is not damage to the bay")
		for i in (3 if city else 2):
			damage.strike(hit.collider,hit.position,hit.normal)
		check(not damage.is_ruined(id) and not _ray(bay).is_empty(),id+" partial damage still stops shots")
		if preview:
			await _picture(bay,"scar")
		# Fire in the physics phase like RifleProjectile, not frame_post_draw.
		await physics_frame
		damage.strike(hit.collider,hit.position,hit.normal)
		await physics_frame
		check(damage.is_ruined(id) and _ray(bay).is_empty(),id+" open to the next round")
		check(not _ray(bay,Vector3(0,1.2,-1.7)).is_empty() and not _ray(bay,Vector3(0,3.35,0)).is_empty(),
			id+" solid jamb and lintel")
		check(not manager._wall_between(outside,inside) and not world.is_bot_blocked_at(bay.global_position,.42)
			and manager._wall_between(outside+Vector3.BACK,inside+Vector3.BACK),id+" only the gap is navigable")
		if id=="house_1_breach":
			await _through_dust(bay,outside,inside)
		if preview:
			await _picture(bay,"dust")
			await create_timer(2.5).timeout
			await _picture(bay,"open")
			await _picture(bay,"inside",true)
		if city:
			if not upper_first:
				await _pier(upper,bay,true)
			check(_ray(bay).is_empty() and _ray(upper).is_empty() and not damage.is_ruined(bay.building_id),
				id+" both shots pass before the eighth shell")
			check(not _ray(upper,Vector3(0,-.2,0)).is_empty(),id+" beam remains solid")
	# move_and_slide uses the render delta unless called in a physics frame.
	await physics_frame
	for bay in bays:
		if not damage.is_ruined(bay.get_meta("war_site")):
			continue
		var gap: Vector3 = bay.global_position
		var id := str(bay.name)
		for grid in [world.bot_nav,world.bot_dry_nav]:
			check(not grid.is_cell_blocked(grid.world_to_grid(gap)),id+" coarse nav still sealed")
		_capsule(bay)
		_bot(bay)
		check(not bay._blocker.door.is_open,id+" original door stays shut")
	if server:
		check_presentation(world,"breaches")
	print("WALL_SECTIONS lots=",bays.size()," crossings=",crossings," grid=",world.bot_nav.get_class()," failures=",failures)
	world.free()
	quit(int(failures>0))

func _through_dust(bay: Section, outside: Vector3, inside: Vector3) -> void:
	await create_timer(.32).timeout
	check(not manager._has_clear_shot(outside,inside),"Fresh dust hides the target from the bot")
	var hits := []
	PlayerController.launch_firearm_projectiles(world,outside+Vector3.UP*1.2,bay.global_basis.x,Vector3.ZERO,[],
		PlayerController.M4_NAME,func(_body,p,_distance,_normal): hits.append(bay.to_local(p)))
	for i in 3:
		await physics_frame
	check(hits.size()==1 and hits[0].x>.6,"A real M4 round crosses the dust and stops inside the house")
	await create_timer(1.3).timeout
	check(manager._has_clear_shot(outside,inside) and not manager._has_clear_shot(
		outside+Vector3.BACK*1.7,inside+Vector3.BACK*1.7),"Clear aim through the gap only after the dust settles")

func _pier(upper: Section, bay: Section, open: bool) -> void:
	var id: String = upper.get_meta("war_site")
	for i in 3:
		var hit := _ray(upper)
		if hit.is_empty():
			check(false,id+" pier lost too early")
			return
		world.war_damage.strike(hit.collider,hit.position,hit.normal)
		await physics_frame
	check(world.war_damage.is_ruined(id) and _ray(upper).is_empty(),id+" upper pier open")
	check(_ray(bay).is_empty()==open and bay._blocker.has("breach")==open,id+" independent lower route")
	if camera and id in ["city_01_upper","city_02_upper"]:
		await _picture(upper,"opening")

func _districts(server: bool) -> World:
	var w := World.new()
	w.net = root.get_node("NetworkManager")
	w.net.is_dedicated_server = server
	w.net.is_host = true
	root.add_child(w)
	current_scene = w
	w._world_rng.seed = GameConst.WORLD_SEED
	w._terrain_rng.seed = w.TERRAIN_SEED
	w.war_damage = Damage.new()
	w.add_child(w.war_damage)
	w._road_segments = w._generate_road_segments()
	w._create_invisible_collision_box("Field",Vector3(0,-1,500),Vector3(500,1,1300))
	if server:
		w._register_server_house_blockers()
	else:
		w._create_environment()
		w._create_day_night()
		w.day_cycle.fixed_time = true
		w.day_cycle.time_of_day = 12
		w.day_cycle._update_lighting()
		w._cover_ground = w.CoverSurface.new()
		w._create_leafy_floor_ground()
		camera = Camera3D.new()
		w.add_child(camera)
		camera.make_current()
	for h in w._HOUSE_SHELL_LAYOUT:
		w._create_house(Vector3(h[2],0,h[3]),h[0],h[1],h[4],h[5],h[6],server)
	for h in w.SouthValley.HOMES:
		w._create_house(h.pos,h.label,h.id,h.w,h.d,h.h,server)
	await w.CityExpansion.create(w,server)
	w.bot_nav = w._new_nav_pathfinding()
	w.bot_dry_nav = w._new_nav_pathfinding()
	for grid in [w.bot_nav,w.bot_dry_nav]:
		grid.build(w.wildlife_blockers,[])
	w._refresh_nav_door_caches()
	await physics_frame
	await physics_frame
	return w

func _ray(bay: Section, at := Vector3(0,1.38,0)) -> Dictionary:
	var q := PhysicsRayQueryParameters3D.create(bay.to_global(at+Vector3.LEFT*.58),bay.to_global(at+Vector3.RIGHT*.58),5)
	return world.get_world_3d().direct_space_state.intersect_ray(q)

func _capsule(bay: Section) -> void:
	var actor := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = GameConst.CHARACTER_RADIUS
	capsule.height = GameConst.character_height()
	shape.shape = capsule
	shape.position.y = GameConst.CHARACTER_FOOT_CLEARANCE+capsule.height*.5
	actor.add_child(shape)
	world.add_child(actor)
	actor.floor_snap_length = .45
	actor.floor_max_angle = deg_to_rad(65)
	actor.global_position = bay.to_global(Vector3(-1.45,.12,0))
	for sign_x in [1,-1]:
		for step in 90:
			actor.velocity = bay.global_basis.x*sign_x*GameConst.CHARACTER_WALK_SPEED+Vector3.DOWN*2
			actor.move_and_slide()
			if bay.to_local(actor.position).x*sign_x > 1.18:
				break
		var finish := bay.to_local(actor.position)
		var passed: bool = finish.x*sign_x>1.18 and absf(finish.z)<.4 and absf(finish.y)<.28
		crossings += int(passed)
		check(passed,"%s capsule %d stopped at %s" % [bay.name,sign_x,finish])
	actor.free()

func _bot(bay: Section) -> void:
	var actor := Node3D.new()
	world.add_child(actor)
	actor.position = bay.to_global(Vector3(-2.6,.1,.06))
	var b := {"proxy":actor,"bot_id":901,"pos":actor.position,"rot":0.0,"health":100.0,"hunger":95.0,
		"thirst":95.0,"energy":100.0,"path":[],"path_idx":0,"path_timer":0.0,"stuck_timer":0.0,
		"_stuck_count":0,"last_move_pos":actor.position,"has_rifle":false,"avoid_t":0.0,"anim":"idle","_mem":{}}
	for x: float in [1.65,-2.6]:
		var goal := bay.to_global(Vector3(x,.1,0))
		for tick in 48:
			manager._move_bot_towards(b,goal,4.,.05,"walk")
			if actor.position.distance_to(goal)<.32:
				break
		check(actor.position.distance_to(goal)<.32,"%s bot to %s stopped at %s, aim %s" % [
			bay.name,x,bay.to_local(actor.position),b.get("_interior_last_waypoint")])
	actor.free()

func _picture(bay: Section, label: String, inside := false) -> void:
	camera.global_position = bay.to_global(Vector3(2.9,1.55,.08) if inside else Vector3(-4.3,1.64,1.3))
	camera.look_at(bay.to_global(Vector3(0,1.55,0)))
	for tick in (5 if label=="dust" else 20):
		await RenderingServer.frame_post_draw
	if not output.is_empty():
		var file := output.path_join(str(bay.name)+"-"+label+".png")
		check(root.get_texture().get_image().save_png(file)==OK,"Save "+file)
