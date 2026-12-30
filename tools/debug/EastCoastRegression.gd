extends SceneTree

const Fixtures = preload("res://scripts/RowboatRegression.gd")
const C = preload("res://scripts/EastCoast.gd")
const Valley = preload("res://scripts/SouthValley.gd")
class SouthTestWolf extends WildlifeController:
	func _build_animal() -> void: pass
	func _play_wolf_sound(_kind: String) -> void: pass

class CoastWorld extends Fixtures.TestWorld:
	var coast_loot: Dictionary={}
	func create_mainland_ground() -> void:
		_create_invisible_collision_box("OldGround",Vector3(0,-.1,C.BOUNDS.get_center().y),
			Vector3(2*MAP_EXTENT,.2,C.BOUNDS.size.y))

	func _create_pickup_item(data: Dictionary) -> void:
		var id:=str(data.id)
		if id.begins_with("coast_"):
			coast_loot[id]=data.duplicate(true)
		if id.begins_with("coast_") or id.begins_with("litoral_"):
			super(data)

var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ",what)
	errors += int(not ok)

func helipad(world: Node3D) -> void:
	var center := C.Military.HELIPAD
	var flat := true
	for x in range(-9, 10, 3):
		for z in range(-9, 10, 3):
			var point := center + Vector3(x,0,z)
			var hit: Dictionary = world.east_ground_hit(point)
			flat = flat and not hit.is_empty() and absf(hit.position.y - center.y) < .02 \
				and absf(C.Landscape.height_at(point,C.LANDSCAPE_OFFSET) - center.y) < .02
	check(flat, "Plataforma de Pinos nivelada sobre el terreno físico y el mapa de alturas")
	var space := world.get_world_3d().direct_space_state
	var column := CylinderShape3D.new()
	column.radius = 8.0
	column.height = 20.0
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.shape = column
	probe.collision_mask = 1
	probe.transform.origin = center + Vector3.UP * 10.1
	var clear := space.intersect_shape(probe,1).is_empty()
	for spec: Dictionary in C.Landscape.trees():
		var tree := C.Landscape.tree_transform(spec,C.LANDSCAPE_OFFSET).origin
		clear = clear and Vector2(tree.x-center.x,tree.z-center.z).length() > 12.0
	check(clear, "Rotor libre de obstáculos y arbolado durante el despegue")
	var gate := Vector3(C.CAY.x,center.y+1.0,center.z)
	var route := PhysicsRayQueryParameters3D.create(gate+Vector3.LEFT*46,gate+Vector3.RIGHT*46,1)
	check(space.intersect_ray(route).is_empty(), "Acceso al helipuerto desde ambas entradas")

func ground_cover(world) -> void:
	# The northern beach bends 300 m east. Its inland apron rests on the
	# surveyed slopes, not on the box at the bottom of the shipping channel.
	world.north_coast_terrain = load(C.EastCoastDepth.NorthCoast.FILE)
	world.north_coast_terrain.install_floor(world)
	world.south_terrain = load(preload("res://scripts/SouthTerrain.gd").FILE)
	world.south_terrain.install_floor(world)
	var rng_state: int=world._world_rng.state
	var actions: int=world.world_actions_by_id.size()
	var bodies: int=world.find_children("*","StaticBody3D",true,false).size()
	world.net.is_dedicated_server=true
	await C.append_ground_cover(world)
	check(world.grass_batch_transforms.is_empty(),"El dedicado no genera vegetacion decorativa")
	world.net.is_dedicated_server=false
	await physics_frame
	for p in [Vector3(581.665,0,-839.939),Vector3(594.257,0,-863.815)]:
		check(world._get_exact_ground_y(p.x,p.z) > C.WATER_Y+.2 and world.get_sea_depth_at(p)==0
			and C.EastCoastDepth.depth(p)==0,"Dry terrain overlapping the first beach column is not a pier: "+str(p))
	await C.append_ground_cover(world)
	check(world._world_rng.state==rng_state and world.world_actions_by_id.size()==actions \
		and world.find_children("*","StaticBody3D",true,false).size()==bodies,
		"La cubierta vegetal conserva RNG, botin y colisiones del mundo")
	var counts: Array[int]=[]
	counts.resize(C.ISLANDS.size())
	counts.fill(0)
	var clear:=true
	var misplaced: Array[Vector3]=[]
	var paths_clear:=true
	var south_grass:=0
	var north_grass:=0
	var all_batches: Array=world.grass_batch_transforms+world._tall_grass_transforms
	for batch: Array in all_batches:
		for t: Transform3D in batch:
			var p:=t.origin
			for rect: Rect2 in C.Military.ground_cover_clearances():
				clear=clear and not rect.has_point(Vector2(p.x,p.z))
			var shore:=C.shore_x(p.z)
			if p.x<shore+50:
				if p.z > Valley.OLD_LIMIT:
					south_grass+=1
				if p.x>600 and p.z<GameConst.MOUNTAIN_NORTH:
					north_grass+=1
				if p.x>=shore or world.get_sea_depth_at(p)>0.0 or absf(p.y-world._get_exact_ground_y(p.x,p.z)-.008)>.002:
					misplaced.append(p)
				continue
			var h:=C.Landscape.height_at(p,C.LANDSCAPE_OFFSET)
			if h<.75 or absf(p.y-h-.008)>=.002:
				misplaced.append(p)
			paths_clear=paths_clear and C.Landscape.wear_at(p,C.LANDSCAPE_OFFSET)<.88
			for i in C.ISLANDS.size():
				var island: Vector3=C.ISLANDS[i]
				if Vector2(p.x-island.x,p.z-island.z).length()<60:
					counts[i]+=1
	check(counts.min()>100,"Vegetacion en todas las islas: %s"%str(counts))
	check(north_grass>0,"Vegetacion en la costa al este de la cordillera: %d"%north_grass)
	check(south_grass>0,"Vegetación al borde de la playa del valle: %d" % south_grass)
	check(clear and paths_clear,"Tiendas, deposito, torres, helipuerto y caminos despejados")
	check(misplaced.is_empty(),"Vegetacion sobre el terreno triangular real y fuera del agua: %d %s"%[misplaced.size(),misplaced.slice(0,5)])
	var small_clear:=true
	for rect: Rect2 in C.Military.ground_cover_clearances():
		var p:=rect.get_center()
		small_clear=small_clear and not world._can_place_ground_vegetation(Vector3(p.x,0,p.y),.8,true)
	check(small_clear,"El detalle cercano tambien respeta los accesos militares")
	var terrain: Node3D=load(C.DIR+"cay.glb").instantiate()
	var wear_ok:=false
	for mesh: MeshInstance3D in terrain.find_children("*","MeshInstance3D",true,false):
		if str(mesh.name)!="Cayo de Pinos":
			continue
		var arrays:=mesh.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array=arrays[Mesh.ARRAY_VERTEX]
		var uv=arrays[Mesh.ARRAY_TEX_UV2]
		if not uv is PackedVector2Array or uv.size()!=vertices.size():
			break
		var min_wear:=1.0
		var max_wear:=0.0
		var max_error:=0.0
		for i in vertices.size():
			min_wear=minf(min_wear,uv[i].x)
			max_wear=maxf(max_wear,uv[i].x)
			max_error=maxf(max_error,absf(uv[i].x-C.Landscape.wear_at(vertices[i])))
		wear_ok=min_wear<.01 and max_wear>.9 and max_error<.006
	terrain.free()
	check(wear_ok,"UV2 conserva el desgaste real tras exportar Blender, empaquetar e importar")
	_check_island_meshes(world)

func _check_island_meshes(world: CoastWorld) -> void:
	# Inspect the client parts, not just the original Blender scenes. Keep
	# them out of the physics world so they cannot mask a missing server floor.
	var parts := Node3D.new()
	for key in C.ISLAND_TERRAIN:
		C.install_part(parts, key, C.LANDSCAPE_OFFSET, false, 650)
	var count := 0
	for visual: MeshInstance3D in parts.find_children("*", "MeshInstance3D", true, false):
		var island := str(visual.name)
		if island not in C.ISLAND_TERRAIN.values():
			continue
		var body := world.get_node(NodePath(island)) as StaticBody3D
		var shape := body.get_child(0).shape as ConcavePolygonShape3D
		var material := visual.get_active_material(0) as ShaderMaterial
		var valid: bool = visual.mesh == C.Ridge.mesh_for(island) and visual.transform == Transform3D.IDENTITY \
			and visual.get_parent().transform == body.transform and shape.get_faces() == visual.mesh.get_faces() \
			and material.get_shader_parameter("island") == true
		var arrays := visual.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var wear: PackedVector2Array = arrays[Mesh.ARRAY_TEX_UV2]
		var colors: PackedColorArray = arrays[Mesh.ARRAY_COLOR]
		for i in vertices.size():
			if colors[i].a != 0 or absf(wear[i].x - C.Landscape.wear_at(vertices[i])) > .005:
				valid = false
				break
		check(valid, island + ": Terrain3D paint, path wear and collision triangles")
		count += 1
	parts.free()
	check(count == C.ISLANDS.size(), "One Terrain3D mesh per island")
	var roots := 0
	for spec: Dictionary in C.Landscape.trees():
		var pos := C.Landscape.tree_transform(spec, C.LANDSCAPE_OFFSET).origin
		var hit := world.east_ground_hit(pos)
		if not hit.is_empty() and absf(hit.position.y - pos.y) < .005:
			roots += 1
	check(roots == C.Landscape.trees().size(), "Island trunks on physical ground: %d" % roots)

func _check_island_floors(world: CoastWorld) -> void:
	for field: Dictionary in C.Landscape.data().fields:
		if field.name not in C.ISLAND_TERRAIN.values():
			continue
		var worst := 0.0
		var tested := 0
		# Exact corners (including the distant lighthouse), diagonal and
		# both interior triangles. The surrounding seabed is a separate body.
		for z in int(field.nz) - 1:
			for x in int(field.nx) - 1:
				for uv in [Vector2.ZERO, Vector2(.2,.85), Vector2(.5,.5), Vector2(.8,.1)]:
					var p := C.LANDSCAPE_OFFSET + Vector3(field.x + (x + uv.x) * field.step, 0, field.z + (z + uv.y) * field.step)
					var height := C.Landscape.height_at(p, C.LANDSCAPE_OFFSET)
					if height <= -5.999:
						continue
					var hit := world.east_ground_hit(p)
					worst = maxf(worst, INF if hit.is_empty() else absf(hit.position.y - height))
					tested += 1
		check(tested > 0 and worst < .005, "%s: %d terrain rays, max error %.6f m" % [field.name, tested, worst])

func walk(body: CharacterBody3D, target: Vector3) -> bool:
	for frame in 300:
		await physics_frame
		var delta := target-body.position
		if Vector2(delta.x,delta.z).length()<.16:
			if absf(delta.y)>=.22:
				print("WALK_HEIGHT position=",body.position," target=",target)
			return absf(delta.y)<.22
		var horizontal:=Vector3(delta.x,0,delta.z)
		body.velocity=horizontal.normalized()*minf(3,horizontal.length()/body.get_physics_process_delta_time())+Vector3.DOWN*2
		body.move_and_slide()
	print("WALK_BLOCKED position=",body.position," target=",target)
	for i in body.get_slide_collision_count():
		var hit := body.get_slide_collision(i)
		print("  contact ",hit.get_collider().name," at ",hit.get_position()," normal ",hit.get_normal())
	return false

func architecture(world) -> void:
	var door=world.get_node("litoral_07_door")
	door.set_open(true,false)
	await create_timer(.4).timeout
	var body:=CharacterBody3D.new()
	var shape:=CollisionShape3D.new()
	var capsule:=CapsuleShape3D.new()
	capsule.radius=.35
	capsule.height=1.75
	shape.shape=capsule
	shape.position.y=.9
	body.add_child(shape)
	body.floor_snap_length=.4
	world.add_child(body)
	body.position=C.STATION+Vector3(0,.16,7)
	var route: Array[Vector3]=[
		Vector3(0,.15,3.9),Vector3(-6.14,.15,3.9),
		Vector3(-6.14,3.95,-3.9),Vector3(-3.4,3.95,-3.9),
		Vector3(-3.4,3.95,3.9),Vector3(-4.83,3.95,3.9),
		Vector3(-4.83,7.75,-3.9),Vector3(-3.4,7.75,-3.9),
		Vector3(0,7.75,-3.9)]
	var reached:=true
	for point in route:
		if not await walk(body,C.STATION+point):
			reached=false
			print("STATION_ROUTE stopped=",body.position-C.STATION," target=",point)
			break
	check(reached,"Capsula real: entrada, segunda planta y azotea por ambas escaleras")
	if reached:
		route.reverse()
		for point in route:
			reached=reached and await walk(body,C.STATION+point)
		reached=reached and await walk(body,C.STATION+Vector3(0,.15,7))
		check(reached,"Regreso de azotea al exterior por las escaleras")
	body.free()
	var manager:=SurvivorBotManager.new()
	manager.world=world
	var proxy:=Node3D.new()
	world.add_child(proxy)
	for fallback in [false,true]:
		world.bot_nav=NavPathfinding.new() if fallback else world._new_nav_pathfinding()
		world.bot_nav.build(world.wildlife_blockers,[])
		proxy.position=C.STATION+Vector3(0,.15,7)
		var b: Dictionary={"proxy":proxy,"bot_id":901,"pos":proxy.position,"rot":0.0,
			"health":100.0,"hunger":95.0,"thirst":95.0,"energy":100.0,
			"path":[],"path_idx":0,"path_timer":0.0,"stuck_timer":0.0,"_stuck_count":0,
			"last_move_pos":proxy.position,"has_rifle":false,"avoid_t":0.0,"anim":"idle","_mem":{}}
		for destination in [Vector3(4.1,.15,-1.2),Vector3(0,3.95,-2),Vector3(0,7.75,-3.9),Vector3(0,.15,8)]:
			var target: Vector3=C.STATION+destination
			var crossed:=false
			var jumped:=false
			for tick in 1400:
				if proxy.position.distance_to(target)<.4:
					break
				var before:=proxy.position
				manager._move_bot_towards(b,target,3.5,.05,"walk")
				var q:=PhysicsRayQueryParameters3D.create(before+Vector3.UP*.85,proxy.position+Vector3.UP*.85,1)
				var hit: Dictionary=world.get_world_3d().direct_space_state.intersect_ray(q)
				if not crossed and proxy.position.distance_to(before)>.001 and not hit.is_empty():
					print("STATION_CROSS ",before-C.STATION," -> ",proxy.position-C.STATION," hit=",hit.get("collider")," waypoint=",b.get("_interior_last_waypoint"))
				if not jumped and absf(proxy.position.y-before.y)>.3:
					print("STATION_JUMP ",before-C.STATION," -> ",proxy.position-C.STATION," waypoint=",b.get("_interior_last_waypoint"))
				crossed=crossed or (proxy.position.distance_to(before)>.001 and not hit.is_empty())
				jumped=jumped or absf(proxy.position.y-before.y)>.3
				if tick%100==0:
					await physics_frame
			check(proxy.position.distance_to(target)<.4 and not crossed and not jumped,
				"Bot navega comisaria %s fallback=%s sin cruzar muros ni saltos: %s"%[destination,fallback,proxy.position-C.STATION])
			if proxy.position.distance_to(target)>=.4:
				print("STATION_BOT waypoint=",b.get("_interior_last_waypoint")," block=",b.get("_last_step_block")," route=",b.get("_station_path"))
				break
	proxy.free()
	manager.free()
	for z in [-1400,-1200,-1000,-800,-640,-480,-200,0,300,850]:
		var shift := C.shore_shift(z)
		var p:=Vector3(497+shift,0,z)
		var hit: Dictionary=world.east_ground_hit(p)
		check(not hit.is_empty() and hit.position.y>.3 and world.get_sea_depth_at(Vector3(520+shift,0,z))>3,
			"Playa y mar fisicos en Z=%d"%z)


func dock_access(world: CoastWorld) -> void:
	var gallery := Vector3(510,.71,695.2)
	check(world.get_sea_depth_at(gallery) > .5 and is_zero_approx(world.get_sea_walk_depth_at(gallery)),
		"Pier is dry navigation above real sea depth for fish and boats")
	check(world.get_sea_walk_depth_at(Vector3(510,0,697.5)) > .5,
		"Water beside the gallery stays blocked to walking")
	var beside := Vector3(510,C.WATER_Y,697.5)
	check(not world._is_water_drop_position(gallery) and not is_finite(GameConst.water_contact_height(world,gallery)),
		"An item dropped on the gallery stays dry, even with open sea below")
	check(world._is_water_drop_position(beside) and is_equal_approx(GameConst.water_contact_height(world,beside), C.WATER_Y),
		"An item dropped off the gallery still splashes")
	check(world.east_rowboat._companion_dry(gallery) and not world.east_rowboat._companion_dry(Vector3(510,0,697.5)),
		"El lobo distingue la pasarela seca del agua junto al muelle")
	# La cápsula REAL del jugador necesita el mismo snap que la utilizada
	# en las pruebas. Sin él se desengancha de las juntas del embarcadero.
	var real_actor := Fixtures.TestPlayer.new()
	world.add_child(real_actor)
	real_actor._create_body()
	# All four vessels have an actual spot on the boarding galleries where
	# the character's interaction selects that hull over the neighbouring one.
	var berths := {"east": Vector3(513,.79,695.9), "eastsail": Vector3(512.3,.79,683.2),
		"eastlarge": Vector3(514,.79,695), "easttender": Vector3(516.6,1.15,686.3)}
	for id in berths:
		real_actor.position = berths[id]
		check(real_actor._nearby_rowboat() == world.east_boats[id] and world.east_rowboat._companion_dry(real_actor.position),
			"Embarque directo desde la pasarela con F: " + id)
	check(real_actor.floor_snap_length >= .44 and real_actor.floor_max_angle >= deg_to_rad(64),
		"Actual player keeps footing over pier joints and the shore ramp")
	real_actor.free()
	var make_walker := func() -> CharacterBody3D:
		var body := CharacterBody3D.new()
		var shape := CollisionShape3D.new()
		var capsule := CapsuleShape3D.new()
		capsule.radius = .35
		capsule.height = 1.75
		shape.shape = capsule
		shape.position.y = .9
		body.add_child(shape)
		body.floor_snap_length = .45
		body.floor_max_angle = deg_to_rad(65)
		world.add_child(body)
		body.position = Vector3(496.5,1.2,689.2)
		return body
	var ends := {}
	for side in ["north","south"]:
		var body: CharacterBody3D = make_walker.call()
		var lane := 695.2 if side == "north" else 683.2
		var route := [Vector3(501,.55,689.2),Vector3(504.8,.71,689.2),Vector3(504.8,.71,lane)]
		route.append(Vector3(510.7,.68,695.8) if side == "north" else Vector3(512.3,.68,683.2))
		var complete := true
		for point: Vector3 in route:
			complete = complete and await walk(body,point)
		check(complete, "Subir por la rampa del embarcadero y recorrer el costado "+side)
		ends[side] = body.position
		body.free()
	var east: Node3D = world.east_boats["east"]
	var sail: Node3D = world.east_boats["eastsail"]
	check(east.can_board_from(ends["north"]), "El bote del embarcadero se aborda desde el costado norte")
	check(sail.can_board_from(ends["south"]), "El velero se aborda desde el costado sur")
	var walker: CharacterBody3D = make_walker.call()
	# Shore -> front door -> rear gangway -> side door -> boarding gallery.
	for target in [Vector3(505.6,.71,689.2), Vector3(509,1.62,689.2),
			Vector3(512.7,1.62,686.3), Vector3(516.6,1.15,686.3),
			Vector3(512.7,1.62,686.3), Vector3(512.6,1.62,692.4),
			Vector3(512.6,.71,695.3), Vector3(512.6,1.62,692.4)]:
		var reached := await walk(walker,target)
		check(reached, "Cruzar el recinto y sus accesos sin saltar: "+str(target))
		if not reached:
			break
	walker.free()
	# A collision-only walker misses the real bug: the water sampler used
	# to switch to swimming on the low shore gangway and pull feet below it.
	var player := Fixtures.TestPlayer.new()
	world.add_child(player)
	var previous_player = world.player
	world.player = player
	player._create_body()
	player.stats.set_process(false)
	player.position = Vector3(496.5,.7,689.2)
	var dry := true
	var reached_all := true
	for target: Vector3 in [Vector3(501,.51,689.2),Vector3(504.8,.71,689.2),
			Vector3(504.8,.71,695.2),Vector3(510.7,.71,695.2)]:
		var arrived := false
		for frame in 700:
			var flat := Vector2(target.x-player.position.x,target.z-player.position.z)
			if flat.length() < .23:
				arrived = true
				break
			player.rotation.y = atan2(-flat.x,-flat.y)
			Input.action_press("move_forward")
			await physics_frame
			player._physics_process_impl(1.0/60.0)
			dry = dry and not player._is_swimming and not player.is_in_water
		Input.action_release("move_forward")
		reached_all = reached_all and arrived
		if not arrived:
			print("DOCK_PLAYER_STUCK ",player.position," target=",target)
			break
	check(reached_all and dry and player.position.y > .60,
		"Real player reaches the berth on the gangways without swimming or sinking")
	var before := world._dropped_items.size()
	world._on_item_dropped("Piedra", "resource", .45, 1, 0., gallery)
	world._on_item_dropped("Piedra", "resource", .45, 1, 0., beside)
	check(world._dropped_items.size() == before + 1 and world.world_actions_by_id.has(world._dropped_items.back().id)
		and world._dropped_items.back().pos.distance_to(gallery) < .15,
		"Only the stone on the planks survives as a pickup at deck level")
	# Launch from directly above each surface to exercise rigid body landings,
	# not just the location test used by an ordinary inventory drop.
	before = world._dropped_items.size()
	player.item_dropped.connect(world._on_item_dropped)
	for target: Vector3 in [gallery, beside]:
		var stone: Dictionary = Item.create("Piedra", "resource", .45).to_dict()
		stone.flight_id = Time.get_ticks_usec()
		player.inventory.in_flight.append(stone)
		await player._spawn_thrown_item_physics(stone, Color.WHITE, false, target + Vector3.UP * 1.5,
			Vector3.DOWN, Node3D.new())
	# The stone can roll after impact; check the supporting planks, not the launch X/Z.
	var landed := world._dropped_items.slice(before)
	var support := world.east_ground_hit(landed[0].pos) if landed.size() == 1 else {}
	check(not support.is_empty() and support.collider.is_in_group("pier_walkway")
		and absf(landed[0].pos.y - support.position.y) < .10 and player.inventory.in_flight.is_empty(),
		"A thrown stone lands on the pier but sinks in the sea beside it")
	world.player = previous_player
	player.free()

func homestead(world: CoastWorld) -> void:
	await physics_frame
	await physics_frame
	var actor := Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	actor.item_dropped.connect(world._on_item_dropped)
	actor.hands = PlayerHands.new()
	actor.add_child(actor.hands)
	Engine.time_scale = 12
	var house := world.get_node("NorthHouseCollision")
	var bodies := house.find_children("*","StaticBody3D",true,false)
	check(not bodies.is_empty() and not (bodies[0].collision_layer & C.BED_LAYER),
		"La casa tiene paredes fisicas sin convertir su techo en suelo de la isla")
	await house_entry(world)
	Engine.time_scale = 1
	await dock_access(world)
	Engine.time_scale = 12
	var manager := SurvivorBotManager.new()
	manager.world = world
	var pumps: Array[int] = []
	pumps.resize(C.ISLANDS.size())
	pumps.fill(0)
	for action: WorldAction in world.world_actions_by_id.values():
		if action.action_type == "drink_water":
			var island := preload("res://scripts/bot_ai/BotCoastNavigation.gd").island_at(action.position)
			if island > 0:
				pumps[island-1] += 1
	check(pumps.min() == 1 and pumps.max() == 1, "Una sola fuente potable por isla: "+str(pumps))
	for key: String in C.Supplies.PUMPS:
		var action: WorldAction = world.world_actions_by_id["coast_pump_"+key]
		actor.position = action.position + Vector3(0,-.8,1.0)
		actor.rotation.y = 0
		actor.stats.thirst = 30
		world.handle_world_action(action,actor)
		world._tick_drink_hold(1.01)
		check(actor.stats.thirst == 35 and not actor.stats.sick, "Agua potable: "+key)
		var water := manager._nearest_water_pos(actor.position)
		check(Vector2(water.x,water.z).distance_to(Vector2(action.position.x,action.position.z)) < 3.0,
			"El bot encuentra la fuente cercana: "+key)
		actor.position += Vector3.BACK*5
		world._tick_drink_hold(1.01)
	manager.free()
	var tap: WorldAction = world.world_actions_by_id["coast_pump_north"]
	actor.position = tap.position + Vector3(0,-.8,1)
	var bottle: Item = Item.create("Botella de plastico","resource",.1)
	actor.inventory.items.append(bottle)
	actor._held_item_reference = bottle
	actor.hands.current_item = bottle
	await world.handle_world_action(tap,actor)
	check(actor.inventory.get_item_count("Botella de agua llena") == 1, "Rellenar la botella con agua de la bomba")
	world._create_house_loot()
	actor._held_item_reference = null
	for item_name in ["Semillas","Azada","Pala"]:
		for id: String in world.coast_loot:
			var data: Dictionary = world.coast_loot[id]
			if not id.begins_with("coast_beach_loot_") or data.name != item_name:
				continue
			var action: WorldAction = world.world_actions_by_id[id]
			actor.position = action.position
			var before: int = actor.inventory.get_item_count(item_name)
			await world._execute_world_action(action,actor)
			check(actor.inventory.get_item_count(item_name) == before+int(data.qty) and world.is_action_depleted(id),
				"Recoger el suministro de playa con su cantidad real: "+item_name)
			break
	var rods := 0
	for key: String in world.world_actions_by_id:
		if key.begins_with("coast_beach_rod_"):
			var a: WorldAction = world.world_actions_by_id[key]
			if a.get_meta("item_type") == "tool_fishing" and not world._is_water_drop_position(a.position):
				rods += 1
	check(rods == 5+C.Supplies.ISLAND_RODS.size(), "Todas las canas utilizables en tierra seca: %d" % rods)
	check(world.find_children("CoastBuoy_*","Node3D",true,false).is_empty(),
		"El dedicado no genera boyas decorativas")
	var knife: Item = Item.create("Cuchillo","weapon",.35)
	actor.inventory.items.append(knife)
	actor._held_item_reference = knife
	for island_i in C.ISLANDS.size():
		var p := C.Supplies.on_island(C.Supplies.SHRUBS[island_i*6])
		var id := "fell_bush_%d" % absi(roundi(p.x)*73856093 ^ roundi(p.z)*19349663)
		actor.position = p
		await world.handle_world_action(world.world_actions_by_id[id], actor)
		var seeds := false
		for drop in world._dropped_items:
			if drop.name == "Semillas" and absf(drop.pos[0]-p.x)<1 and absf(drop.pos[2]-p.z)<1:
				seeds = world.world_actions_by_id.has(drop.id)
		check(seeds and world.is_action_depleted(id), "Cortar deja semillas recogibles en isla %d"%island_i)
	var pickup: WorldAction = world.world_actions_by_id["coast_beach_rod_north"]
	actor.position = pickup.position
	actor._held_item_reference = null
	await world._execute_world_action(pickup,actor)
	var rod: Item
	for item in actor.inventory.items:
		if item.item_type == "tool_fishing":
			rod = item
	check(rod != null and world.is_action_depleted(pickup.action_id), "Recoger la cana de la playa la retira del mundo")
	if rod == null:
		return
	# Fishing uses a local player's rod, hand and ground meshes. The coast
	# above is built as a dedicated server and correctly has no pickup art.
	world.net.is_dedicated_server = false
	var z := 120.0
	var points := [Vector3(500+C.shore_shift(z),0,z)]
	for center: Vector3 in C.ISLANDS:
		var p := center
		while world.get_sea_depth_at(p + Vector3.LEFT*.5) <= 0:
			p.x -= .5
		points.append(p)
	points.append(C.MOORING + Vector3.RIGHT*40)
	for i in points.size():
		var p: Vector3 = points[i]
		var afloat := i == points.size()-1
		p.y = world._get_ground_height(p) if not afloat else C.WATER_Y+.5
		actor.global_position = p
		actor.rotation.y = -PI/2 if i==0 else PI/2
		if afloat:
			var boat = world.east_rowboat
			boat.position = p-Vector3.UP*.5
			boat.set_physics_process(false)
			boat.set_process(false)
			actor.rowing_boat = boat
			actor._boat_standing = false
			check(not actor._get_fishing_water_state().near, "No pesca sentado a los remos")
			actor._boat_standing = true
		var before: int = world._dropped_items.size()
		var previous := rod.durability
		var caught := false
		for attempt in 4:
			if not actor.inventory.items.has(rod):
				actor.use_back_item()
				rod = actor.get_held_item()
			seed(14+i+attempt)
			actor._held_item_reference = rod
			actor._has_fishing_rod = true
			await actor._start_fishing_near_water()
			if afloat:
				caught = actor.inventory.get_item_count("Pez crudo") > 0
			elif world._dropped_items.size() > before:
				var last: Dictionary = world._dropped_items.back()
				caught = last.name=="Pez crudo" and world.world_actions_by_id.has(last.id) and not world._is_water_drop_position(last.pos)
				if caught and i == 0:
					var mesh := world.get_node_or_null("Pickup_"+str(last.id)) as Node3D
					check(mesh != null, "El cliente muestra la captura en el suelo")
					if mesh == null:
						break
					var dropped := actor._hierarchy_local_aabb(mesh).size.z * mesh.global_basis.get_scale().z
					var hook := actor.third_person_model.find_child("Pez_capturado", true, false) as Node3D
					check(hook != null, "La animacion de captura tiene el pez en el anzuelo")
					if hook != null:
						var hooked := actor._hierarchy_local_aabb(hook).size.y * hook.global_basis.get_scale().y
						check(absf(dropped-hooked)<.01 and dropped>.25 and dropped<.40,
							"Longitud anzuelo/suelo: %.1f / %.1f cm" % [hooked*100,dropped*100])
					actor._create_third_person_item_slots()
					actor._build_held_food("Pez crudo")
					var in_hand := actor.third_person_hand_item_root.get_node("HeldFish") as Node3D
					actor._fit_held_prop_to_palm({"item_name": "Pez crudo", "item_type": "food"})
					var held_length := actor._hierarchy_local_aabb(in_hand).size.z * in_hand.global_basis.get_scale().z
					check(absf(held_length-dropped)<.01, "El pez en la mano mantiene el tamano de la captura")
			if caught:
				break
		var place := "bote" if afloat else ("playa" if i==0 else "isla %d" % i)
		check(caught and rod.durability < previous, "Captura real y desgaste: %s" % place)
	Engine.time_scale = 1
	world.player = null
	actor.free()

func house_entry(world: CoastWorld) -> void:
	var house: Node3D = world.get_node("NorthHouseCollision")
	var body := CharacterBody3D.new()
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = .35
	capsule.height = 1.75
	shape.shape = capsule
	shape.position.y = .9
	body.add_child(shape)
	body.floor_snap_length = .4
	world.add_child(body)
	var start := house.position + Vector3(-1.95, 0, 8.25)
	start.y = world.east_ground_hit(start).position.y + .04
	body.position = start
	for local: Vector3 in [Vector3(-1.95,.50,5.38),Vector3(-1.95,.59,3.25),Vector3(0,.58,0)]:
		check(await walk(body,house.position+local), "Entrar andando en casa norte: "+str(local))
	var space := world.get_world_3d().direct_space_state
	var p := house.position
	check(not space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3(5.4,1.9,0),p+Vector3(0,1.9,0),1)).is_empty(),
		"La entrada abierta conserva las paredes de la casa")
	check(world._is_player_in_house(p+Vector3(0,.5,0)) and not world._is_player_in_house(p+Vector3(0,5,0))
		and not world._is_player_in_house(p+Vector3(-1.95,.63,5.38)), "Abrigo solo dentro de casa, no sobre el techo ni en el porche")
	for i in 40:
		await physics_frame
		body.velocity = Vector3(3,-2,0)
		body.move_and_slide()
	check(body.position.x>p.x+2.75 and body.position.x<p.x+3.5,
		"La pared detiene al jugador tambien desde el interior")
	check(await walk(body,house.position+Vector3(-1.95,.59,3.25))
		and await walk(body,house.position+Vector3(-1.95,.50,5.38))
		and await walk(body,start), "Salir andando de la casa norte hasta la isla")
	body.free()

func sea_trial(world: CoastWorld) -> void:
	var actor := Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	actor.set_physics_process(false)
	actor.camera.make_current()
	var camera := Camera3D.new()
	world.add_child(camera)
	var output := "res://build/tmp"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.trim_prefix("--preview-output=")
	if DisplayServer.get_name() != "headless":
		check(DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output)) == OK,
			"Directorio para las capturas de la travesía")
	await physics_frame
	await physics_frame
	for id: String in ["east","east2"]:
		var boat = world.east_boats[id]
		boat.set_physics_process(false)
		boat.set_process(false)
		var mooring_error := 0.0
		var mooring_transform: Transform3D = boat.transform
		var water := world.get_node("CoastalWater")
		for i in 120:
			var t := i*.1
			var pose: Transform3D = boat.view_swell(t)
			var surface: float = water.sea_surface.height_at(boat.global_position,t)
			mooring_error = maxf(mooring_error,absf(C.WATER_Y+pose.origin.y-surface))
		check(mooring_error<.08 and boat.transform.is_equal_approx(mooring_transform),
			"Amarre sigue el agua renderizada sin mover la fisica: %s (error %.3f m)" % [id,mooring_error])
		boat.position = Vector3(580,C.MOORING.y,690)
		boat.rotation.y = PI/2
		actor.position = boat.position
		boat.request_action(1,"enter")
		var trough := INF
		var crest := -INF
		var tilt := 0.0
		var camera_tilt := 0.0
		var grip_error := 0.0
		var physical := true
		var foam_error := 0.0
		var wake_error := 0.0
		var sprayed := false
		var skel := actor._find_skeleton(actor.third_person_model)
		camera.make_current()
		for i in 240:
			boat.accept_input(1, Vector2(0,-1))
			boat.simulate(1.0/30)
			var flat: Transform3D = boat.transform
			boat._process(1.0/30)
			physical = physical and flat.is_equal_approx(boat.transform) and absf(flat.origin.y-C.MOORING.y)<.001
			trough = minf(trough, boat.visual.position.y)
			crest = maxf(crest, boat.visual.position.y)
			tilt = maxf(tilt, boat.visual.basis.y.angle_to(Vector3.UP))
			var level_forward: Vector3 = (boat.global_basis * Vector3(0,-2.6,7)).normalized()
			camera_tilt = maxf(camera_tilt, level_forward.angle_to(-actor.camera.global_basis.z))
			for foam: GPUParticles3D in boat._bow_foam:
				foam_error = maxf(foam_error,absf(foam.global_position.y-boat.surface_height_at(foam.global_position)))
			for sample: Dictionary in boat._surface_wake.samples:
				wake_error = maxf(wake_error,absf(sample.pos.y-boat.surface_height_at(sample.pos)-.02))
			sprayed = sprayed or (boat._bow_spray[0].emitting and boat._bow_spray[0].amount_ratio>.1)
			camera.position = boat.visual.to_global(Vector3(4.6,2.9,5.0))
			camera.look_at(boat.visual.global_position+Vector3.UP*.35)
			if i%15 == 0:
				skel.force_update_all_bone_transforms()
				var oar: Node3D = boat._oars[0]
				var target: Vector3 = oar.to_global(Vector3(.731112,.368468,.543565)) + boat.visual.global_basis*Vector3(0,.02,-.14)
				var wrist := skel.global_transform * skel.get_bone_global_pose(skel.find_bone("mixamorig_RightHand")).origin
				grip_error = maxf(grip_error,wrist.distance_to(target))
			if DisplayServer.get_name() != "headless":
				await RenderingServer.frame_post_draw
				if i in [120,200]:
					var path := output.path_join("sea-trial-%s-%d.png" % [id,i])
					check(root.get_texture().get_image().save_png(path) == OK, "Captura guardada en " + path)
		print("TRAVESIA ",id," x=",boat.position.x," physical=",physical," heave_m=",crest-trough," hull_deg=",rad_to_deg(tilt)," camera_deg=",rad_to_deg(camera_tilt)," grip_m=",grip_error)
		check(boat.position.x>598 and physical and crest-trough>.24 and tilt>deg_to_rad(2)
			and camera_tilt>deg_to_rad(.8) and grip_error<.05, "Barca, remero y camara cabalgan el oleaje: "+id)
		check(foam_error<.01 and wake_error<.01 and sprayed,
			"Espuma y estela sobre el oleaje, con salpicadura en proa: %s (%.4f / %.4f m)" % [id,foam_error,wake_error])
		var kinds = water.material_override.get_shader_parameter("boat_kinds")
		check(int(water.material_override.get_shader_parameter("boat_count")) == world.east_boats.size()
			and kinds.count(4.0) == 1 and kinds.count(3.0) == 1 and kinds.count(2.0) == 1 and kinds.count(1.0) == 1,
			"El agua distingue el pesquero, el Aurora, el balandro, la lancha y las barcas")
		check(boat._surface_wake.material_override.get_shader_parameter("boat_rows") ==
			water.material_override.get_shader_parameter("boat_rows"), "The wake avoids the same dry hulls as the sea")
		boat._release_passenger()
		# Both trials use the same channel. An idle hull at the finish
		# line would correctly stop the next rowboat before its goal.
		boat.transform = mooring_transform
	actor.camera.make_current()
	camera.free()
	var buoys := 0
	var wet := true
	var moves := false
	for child: Node in world.get_children():
		if not child.name.begins_with("CoastBuoy_"):
			continue
		buoys += 1
		var b := child as Node3D
		wet = wet and world.get_sea_depth_at(b.position) > .5
		wet = wet and b.find_children("*","StaticBody3D",true,false).is_empty()
		var first: Transform3D = b.get("visual").transform
		b.get("visual").transform = Transform3D.IDENTITY
		b._process(1.0/30)
		var next: Transform3D = b.get("visual").transform
		moves = moves or not first.is_equal_approx(next) or not next.is_equal_approx(Transform3D.IDENTITY)
	check(buoys == C.Supplies.BUOYS.size() and buoys >= 3*C.ISLANDS.size() and wet,
		"Boyas sobre agua navegable sin fisica frente a las islas: %d" % buoys)
	check(moves, "Las boyas siguen el oleaje")

func _coastal_passage(world: CoastWorld, coast, boat, start: Vector3, end: Vector3) -> void:
	var req: Vector2 = boat.nav_requirements()
	var route: Array = coast.sea_path(start,end,req.x,req.y)
	var wet: bool = not route.is_empty() and route.front().distance_to(start)<5 and route.back().distance_to(end)<5
	# Count neither grid cells nor turns: a valid shortcut may be a single
	# leg. Test the swept hull, including the joins to the actual endpoints.
	route.push_front(start)
	route.append(end)
	var samples := 0
	for i in range(1,route.size()):
		var a: Vector3 = route[i-1]
		var b: Vector3 = route[i]
		var count := ceili(a.distance_to(b))
		if not count:
			continue
		var yaw := atan2(b.x-a.x,b.z-a.z)
		for j in count+1:
			var p := a.lerp(b,float(j)/count)
			samples += 1
			if C.EastCoastDepth.depth(p)<req.x or world.get_sea_depth_at(p)<req.x or not boat.contains_hull_at(p,yaw):
				check(false,"%s coastal route obstructed at %s: %s"%[boat.boat_id,p,route])
				return
	print("COAST_SEA_ROUTE points=",route.size()-2," samples=",samples," end=",end," boat=",boat.boat_id)
	check(wet,"Boats round coastal obstacles and reach "+str(end))

func south_edge(world: CoastWorld) -> void:
	const SOUTH := GameConst.SOUTH_FAR
	check(C.BOUNDS.end.y == SOUTH, "Tierra y mar terminan juntos al sur")
	var bad_rows := 0
	for z in range(int(Valley.OLD_LIMIT)-1, int(SOUTH)):
		var line := C.shore_x(z)
		var dry := Vector3(line-2,0,z)
		var wet := Vector3(line+2,0,z)
		var hit := world.east_ground_hit(dry)
		if hit.is_empty() or hit.position.y < C.WATER_Y+.05 or world.get_sea_walk_depth_at(dry) > 0 \
				or not is_zero_approx(world.get_sea_depth_at(dry)) or world.get_sea_depth_at(wet) < .20 \
				or world.get_sea_depth_at(wet) > .75 or world.get_sea_depth_at(Vector3(line+20,0,z)) < 3:
			bad_rows += 1
	check(bad_rows == 0, "Arena seca, orilla somera y mar profundo sin cortes al sur, filas incorrectas=%d" % bad_rows)
	var salt := PackedFloat32Array()
	for action: WorldAction in world.world_actions_by_id.values():
		if action.action_type == "drink_seawater" and action.position.z > Valley.OLD_LIMIT \
				and absf(action.position.x - C.shore_x(action.position.z)) <= 3 and world.get_sea_depth_at(action.position) > .1:
			salt.append(action.position.z)
	salt.sort()
	var previous_z := Valley.OLD_LIMIT
	var largest_gap := 0.0
	for z in salt:
		largest_gap = maxf(largest_gap,z-previous_z)
		previous_z = z
	check(largest_gap <= 6.0 and previous_z >= SOUTH-9,
		"Acciones de agua salada al alcance en toda la playa sur")
	var space := world.get_world_3d().direct_space_state
	for point in [Vector3(500.5,1.1,SOUTH),Vector3(565,-1,SOUTH),Vector3(2220,-5.7,SOUTH)]:
		var ray := PhysicsRayQueryParameters3D.create(point + Vector3.FORWARD*2,point + Vector3.BACK*2,1)
		check(not space.intersect_ray(ray).is_empty(), "Borde sur cerrado a pie y a nado en %s" % point)
	var east := Vector3(C.BOUNDS.end.x, -1, 1210)
	var edge := space.intersect_ray(PhysicsRayQueryParameters3D.create(east + Vector3.LEFT*2, east + Vector3.RIGHT*2, 1))
	check(not edge.is_empty() and absf(edge.position.x - east.x) < .5, "Sea boundary east of the southern approach")
	var coast := preload("res://scripts/bot_ai/BotCoastNavigation.gd").new()
	var shore := coast.island_nav(world, 0)
	var land := Vector3(492,0,Valley.OLD_LIMIT+4)
	var beach := Vector3(502,0,1140)
	var water := Vector3(538,0,1140)
	var outside := Vector3(502,0,SOUTH+4)
	check(shore.is_cell_blocked(shore.world_to_grid(water)) and not shore.is_cell_blocked(shore.world_to_grid(beach))
		and not shore.is_cell_blocked(shore.world_to_grid(land)), "El grafo costero distingue valle, playa y mar")
	check(not world.is_bot_blocked_at(beach) and world.is_tamed_wolf_allowed_at(beach)
		and not world.is_tamed_wolf_allowed_at(water), "Bots y lobos domesticados acceden a la arena seca de la nueva playa")
	check(not world.is_wolf_allowed_at(beach) and world.is_wolf_allowed_at(Vector3(450, 0, 904)),
		"Los lobos salvajes evitan la arena y siguen entrando al valle")
	var wild_probe := SouthTestWolf.new()
	world.add_child(wild_probe)
	var sand_goal := Vector3(502, 0, 946)
	wild_probe.setup("wolf", [Vector3(450, 0, 946), sand_goal])
	wild_probe.set_process(false)
	wild_probe.global_position = Vector3(450, 0, 946)
	for step in range(360):
		wild_probe._move_towards(sand_goal, 5.0, 0.05, 8.0)
	check(wild_probe.global_position.x <= GameConst.WORLD_LIMIT + 0.01
		and C.Landscape.mainland_sand_weight(wild_probe.global_position) <= 0.28,
		"Un lobo salvaje no entra en la playa aunque persiga un objetivo en ella: %s" % wild_probe.global_position)
	wild_probe.free()
	check(shore.is_cell_blocked(shore.world_to_grid(outside)) and world.is_bot_blocked_at(outside, -.45)
		and not world.is_tamed_wolf_allowed_at(outside) and world.find_path_tamed_wolf(land, outside).is_empty(),
		"Bots y lobos evitan el vacío tras el nuevo límite sur")
	check(not world.is_bot_blocked_at(C.Military.HELIPAD) and world.is_tamed_wolf_allowed_at(C.Military.HELIPAD),
		"El helipuerto de Pinos sigue accesible para bots y lobos")
	check(world.clamp_tamed_wolf_position(beach) == beach
		and world.clamp_tamed_wolf_position(outside) == Vector3(outside.x,0,SOUTH-8),
		"El lobo recorre la arena hasta el nuevo límite sin saltar tierra adentro")
	var destination := Vector3(568,C.MOORING.y,SOUTH-12)
	var boat_path := coast.sea_path(Vector3(568,C.MOORING.y,880),destination)
	check(not boat_path.is_empty() and boat_path.back().distance_to(destination) < 4,
		"Los bots pueden trazar una ruta marítima que cruza la antigua frontera")
	# The direct chord to this second cape actually crosses the mountain.
	var cove := Vector3(544,C.MOORING.y,-620)
	var cape := Vector3(824,C.MOORING.y,-1604)
	var north := Vector3(536,C.MOORING.y,4668)
	var south := Vector3(536,C.MOORING.y,4740)
	check(C.EastCoastDepth.depth(cove.lerp(cape,.6))==0,"The northern detour cannot be sailed straight")
	for id in ["east", "eastsail", "eastlarge"]:
		var boat = world.east_boats[id]
		_coastal_passage(world,coast,boat,Vector3(560,C.MOORING.y,-620),Vector3(830,C.MOORING.y,-1320))
		_coastal_passage(world,coast,boat,cove,cape)
		_coastal_passage(world,coast,boat,cape,cove)
		_coastal_passage(world,coast,boat,north,south)
		_coastal_passage(world,coast,boat,south,north)
		check(boat.contains_hull_at(destination,0) and not boat.contains_hull_at(destination + Vector3.BACK*14,0),
			"El casco navega por el nuevo mar sin rebasar el límite: " + id)
	var previous = world.nav
	world.nav = world._new_nav_pathfinding()
	world.nav.build([], [])
	var saved_coast = world._tamed_coast_navigation
	world._tamed_coast_navigation = coast
	var goal := Vector3(100,0,GameConst.WORLD_LIMIT_Z - 10)
	for endpoints in [[land + Vector3(0,0,80), goal], [beach, goal], [goal, beach]]:
		var route := world.find_path_tamed_wolf(endpoints[0], endpoints[1])
		check(not route.is_empty() and route.back().distance_to(endpoints[1]) < 3,
			"El lobo sigue entre la playa y el valle desde %s hasta %s" % endpoints)
	var to_valley := world.find_path_tamed_wolf(C.PIER, goal)
	var to_pier := world.find_path_tamed_wolf(goal, C.PIER)
	check(not to_valley.is_empty() and (to_valley.back() as Vector3).distance_to(goal) < 3
		and not to_pier.is_empty() and (to_pier.back() as Vector3).distance_to(C.PIER) < 3,
		"El muelle y el valle enlazan en tierra en ambos sentidos")
	check(world.find_path_tamed_wolf(C.CAY, goal).is_empty(), "El lobo no cruza desde Pinos a pie")
	world._tamed_coast_navigation = saved_coast
	world.nav = previous

func needle_access(world: CoastWorld) -> void:
	var nav := preload("res://scripts/bot_ai/BotCoastNavigation.gd").new()
	var peak := C.NEEDLE_ISLAND + Vector3(51,0,-30)
	var expected := C.Landscape.height_at(peak,C.LANDSCAPE_OFFSET)
	var hit := world.east_ground_hit(peak)
	check(expected > 35 and not hit.is_empty() and absf(hit.position.y-expected)<.025
		and nav.island_at(peak)==5, "La cresta de la Aguja coincide con el terreno físico")
	var sea: Node3D = load(C.DIR+"estuary_sea.glb").instantiate()
	var mesh := sea.find_child("MarCostero",true,false) as MeshInstance3D
	check(absf(mesh.mesh.get_aabb().end.x-C.BOUNDS.size.x)<.05
		and C.BOUNDS.end.x>=2250 and world.get_sea_depth_at(Vector3(2220,0,-155))>5,
		"Mar, fondo y navegación cubren el extremo oriental")
	# Import compression on the 16 km horizon can split the seam by centimetres.
	var horizon := sea.find_child("HorizonteMarino",true,false) as MeshInstance3D
	var corners: PackedVector3Array = horizon.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var surface: PackedVector3Array = mesh.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	for z in [C.BOUNDS.position.y, C.BOUNDS.end.y]:
		var join := Vector3(C.BOUNDS.size.x,0,z)
		check(corners.has(join) and surface.has(join), "El horizonte y el mar coinciden en %s" % join)
	sea.free()
	var sail = world.east_boats.eastsail
	var landing := {}
	var berth := Vector3.ZERO
	for i in 16:
		berth = Vector3(1962+i*.4,C.MOORING.y,-122)
		if sail.contains_hull_at(berth,PI*.5):
			landing = sail.find_exit_at(berth,PI*.5)
			if not landing.is_empty() and nav.island_at(landing.position)==5:
				break
	check(not landing.is_empty() and nav.island_at(landing.position)==5,
		"El velero cabe en la cala y permite desembarcar en la isla")
	if landing.is_empty():
		return
	var sea_route := nav.sea_path(Vector3(1680,C.MOORING.y,88),berth)
	check(not sea_route.is_empty() and sea_route.back().distance_to(berth)<9,
		"Ruta navegable desde el cabo del faro hasta la cala")
	var pump := C.Supplies.on_island(C.Supplies.PUMPS.aguja)
	var end := pump+Vector3(-2,0,0)
	var path: Array = nav.island_nav(world,5).find_path(landing.position,end)
	check(not path.is_empty() and path.back().distance_to(Vector3(end.x,0,end.z))<3,
		"Paso desde la orilla hasta la fuente de la Aguja")

func lighthouse_walk(actor, target: Vector3) -> bool:
	var reached := false
	for frame in 240:
		var flat := Vector2(target.x-actor.position.x, target.z-actor.position.z)
		if flat.length() < .12:
			reached = absf(actor.position.y-target.y) < .3
			break
		actor.rotation.y = atan2(-flat.x,-flat.y)
		Input.action_press("move_forward")
		await physics_frame
		actor._physics_process_impl(1.0/60.0)
	Input.action_release("move_forward")
	if not reached:
		print("LIGHTHOUSE_WALK_BLOCKED position=",actor.position," target=",target)
	return reached

func lighthouse(world: CoastWorld) -> void:
	var site = C.Supplies.Lighthouse
	var base: Vector3 = site.origin()
	var space := world.get_world_3d().direct_space_state
	var steps: Array[Vector3] = []
	var supported := true
	var headroom := true
	for i in 120:
		var angle := PI + (i+.5)*TAU/24.0
		var point := base + Vector3(cos(angle)*2.0,.08+(i+1)*.18,sin(angle)*2.0)
		steps.append(point)
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(
			point+Vector3.UP*.06,point-Vector3.UP*.3,1))
		supported = supported and not hit.is_empty() and absf(hit.position.y-point.y)<.001
		headroom = headroom and space.intersect_ray(PhysicsRayQueryParameters3D.create(
			point+Vector3.UP*.1,point+Vector3.UP*1.85,1)).is_empty()
	check(supported and headroom, "All 120 authored treads have support and standing headroom")
	check(absf(world.east_ground_hit(base).position.y-base.y)<.01,
		"The lighthouse roof does not replace the island ground used by bots")
	var actor := Fixtures.TestPlayer.new()
	world.add_child(actor)
	var previous_player = world.player
	world.player = actor
	actor._create_body()
	actor.stats.set_process(false)
	actor.position = base+Vector3(-4,.08,6.3)
	var ascended := await lighthouse_walk(actor,base+Vector3(-4.5,.08,0))
	for point: Vector3 in steps:
		if not await lighthouse_walk(actor,point):
			ascended = false
			break
	check(ascended and actor.position.y>base.y+21.3,
		"The real player walks from the doorway up the spiral stair without jumping")
	var gallery := true
	if ascended:
		for local: Vector3 in [Vector3(-2,site.GALLERY_Y,-.45),Vector3(-3.65,site.GALLERY_Y,-.7),
				Vector3(-3.65,site.GALLERY_Y,0),Vector3(-2,site.GALLERY_Y,-.45)]:
			gallery = await lighthouse_walk(actor,base+local) and gallery
		check(gallery, "The stair opens onto the walkable gallery")
		steps.reverse()
		var descended := true
		for point: Vector3 in steps:
			if not await lighthouse_walk(actor,point):
				descended = false
				break
		check(descended and await lighthouse_walk(actor,base+Vector3(-4.5,.08,0))
			and await lighthouse_walk(actor,base+Vector3(-4.5,.08,6.3)),
			"The real player descends the spiral stair and leaves through its doorway")
	var hut: Vector3 = base+site.HUT_SHIFT
	check(await lighthouse_walk(actor,hut+Vector3(-7,.08,6.3))
		and await lighthouse_walk(actor,hut+Vector3(-7,.08,3.7))
		and await lighthouse_walk(actor,hut+Vector3(-6.8,.08,1.2)),
		"The keeper's open doorway leads into the shelter")
	check(world._is_player_in_house(actor.position)
		and not world._is_player_in_house(hut+Vector3(-7,4,2))
		and not world._is_player_in_house(hut+Vector3(-7,.1,6.3)),
		"Only the roofed interior shelters the player")
	var bed: BedInteractable = world.get_node("LighthouseKeeperBed")
	actor.stats.sleep = 15.0
	actor.stats.energy = 25.0
	bed.interact(actor)
	check(actor.is_sleeping and actor.is_sleeping_on_bed
		and actor.position.distance_to(bed.bed_position)<.1, "The keeper's bed starts actual bed sleep")
	actor.stop_sleep()
	world.player = previous_player
	actor.free()
	var navigation = preload("res://scripts/bot_ai/BotCoastNavigation.gd").new()
	var nav = navigation.island_nav(world,4)
	var pump: Vector3 = C.Supplies.on_island(C.Supplies.PUMPS.faro)
	var approach := hut+Vector3(-6.8,.08,1.2)
	var path: Array = nav.find_path(pump+Vector3(2,0,0),approach)
	check(not path.is_empty() and (path.back() as Vector3).distance_to(Vector3(approach.x,0,approach.z))<3.0,
		"The island navigation connects its water source with the keeper's interior")
	var camera := Camera3D.new()
	var observer := Fixtures.TestPlayer.new()
	world.add_child(observer)
	observer.add_child(camera)
	observer.camera = camera
	observer.position = C.PIER
	observer._sync_camera_lens()
	check(camera.far>=site.VIEW_DISTANCE, "The coastal camera can see the distant lighthouse island")
	observer.free()

func run() -> void:
	var world := CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.add_child(world.net)
	world.net.is_connected = false
	var render := "--render" in OS.get_cmdline_user_args()
	world.net.is_dedicated_server = not render
	if render:
		world._create_environment()
	world.create_mainland_ground()
	var start := Time.get_ticks_usec()
	C.create(world,not render)
	if "--south-only" in OS.get_cmdline_user_args():
		await physics_frame
		await physics_frame
		south_edge(world)
		print("EastCoastRegression south errors=",errors)
		world.queue_free()
		await process_frame
		quit(int(errors>0))
		return
	if "--lighthouse" in OS.get_cmdline_user_args():
		await physics_frame
		await physics_frame
		await lighthouse(world)
		print("LIGHTHOUSE_ERRORS=",errors)
		world.queue_free()
		await process_frame
		quit(int(errors>0))
		return
	if "--dock-only" in OS.get_cmdline_user_args():
		await physics_frame
		await physics_frame
		await dock_access(world)
		print("EastCoastRegression dock errors=",errors)
		quit(int(errors>0))
		return
	if "--sea-trial" in OS.get_cmdline_user_args() and render:
		await sea_trial(world)
		print("EastCoastRegression sea-trial errors=",errors)
		world.queue_free()
		await process_frame
		quit(int(errors>0))
		return
	if "--homestead" in OS.get_cmdline_user_args():
		await homestead(world)
		print("EastCoastRegression homestead errors=",errors)
		quit(int(errors>0))
		return
	var hills_before: int=world._generated_hills.size()
	for dedicated in [true,false]:
		world.net.is_dedicated_server=dedicated
		var expected:=RandomNumberGenerator.new()
		expected.state=world._world_rng.state
		if not dedicated:
			for i in 6*18:
				expected.randf_range(.78,1.18)
		world._create_mountain_peak("MountainPeak",Vector3(570,-.35,-400),70,50,24,-88,Color.DARK_GREEN)
		check(world._generated_hills.size()==hills_before,
			"La antigua montana de fondo no invade la playa norte (dedicado=%s)"%dedicated)
		check(world._world_rng.state==expected.state,
			"Reservar la costa conserva los sorteos del mundo (dedicado=%s)"%dedicated)
	world.net.is_dedicated_server=not render
	print("SETUP ms=", (Time.get_ticks_usec()-start)/1000.0)
	if "--cover-only" in OS.get_cmdline_user_args():
		await ground_cover(world)
		print("EastCoastRegression errors=",errors)
		quit(int(errors>0))
		return
	if "--architecture-only" in OS.get_cmdline_user_args():
		Engine.time_scale=8
		await physics_frame
		await architecture(world)
		print("EastCoastRegression errors=",errors)
		quit(int(errors>0))
		return
	var terrain: Node3D=load(C.DIR+"cay.glb").instantiate()
	var mesh=terrain.find_children("*","MeshInstance3D",true,false)[0].mesh
	var colors: PackedColorArray=mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
	var sand_weight:=false
	var forest_weight:=false
	for color in colors:
		sand_weight=sand_weight or color.r<.1
		forest_weight=forest_weight or color.r>.9
	check(sand_weight and forest_weight,"Mezcla de playa y bosque conservada al importar")
	terrain.free()
	# Baked beach: 100 m visual pieces (last one 80 m) with blend weights in
	# range (a stale layer reference once wrote UVs into them) and culled clutter.
	var beach: Node3D=load(C.DIR+"estuary_mainland.glb").instantiate()
	var pieces:={}
	var clutter:={}
	var north_dressing:=false
	var ramp_litter:=0
	var weights_ok:=true
	var wet_seen:=false
	var dry_seen:=false
	var inland_dry:=true
	for m: MeshInstance3D in beach.find_children("*","MeshInstance3D",true,false):
		var cols=m.mesh.surface_get_arrays(0)[Mesh.ARRAY_COLOR]
		var bounds := m.transform * m.mesh.get_aabb()
		var section := roundi((bounds.position.z-C.BOUNDS.position.y)/100.0)
		var start_z := C.BOUNDS.position.y+100*section
		var end_z := minf(start_z+100,C.BOUNDS.end.y)
		if str(m.name).begins_with("PlayaTramo"):
			pieces[int(str(m.name).get_slice("_",1))] = true
			weights_ok=weights_ok and absf(bounds.position.z-start_z)<.05 and absf(bounds.end.z-end_z)<.05
			var vertices: PackedVector3Array=m.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
			for i in vertices.size():
				var p: Vector3=m.transform*vertices[i]
				if p.x-C.shore_shift(p.z)<-2 and absf(p.z-C.Mouth.Z)>C.Mouth.BANK_WIDTH+5:
					inland_dry=inland_dry and cols[i].b<.01
			for c: Color in cols:
				weights_ok=weights_ok and c.r>=0 and c.r<=1 and c.g>=0 and c.g<=1 and c.b>=0 and c.b<=1
				wet_seen=wet_seen or c.b>.95
				dry_seen=dry_seen or (c.b<.05 and c.r<.05)
		elif str(m.name).begins_with("PlayaDressing"):
			clutter[int(str(m.name).get_slice("_",1))] = true
			north_dressing=north_dressing or bounds.end.z < -500.0
			if bounds.position.z<C.SALINAS_RAMP.end.y and bounds.end.z>C.SALINAS_RAMP.position.y:
				for p in m.mesh.get_faces():
					var at:=m.transform*p+Vector3(500,0,0)
					ramp_litter+=int(C.SALINAS_RAMP.has_point(Vector2(at.x,at.z)))
			weights_ok=weights_ok and cols!=null and cols.size()>500 and bounds.size.z<=104.0
	beach.free()
	var expected_sections := ceili(C.BOUNDS.size.y/100.0)
	for section in expected_sections:
		weights_ok=weights_ok and pieces.has(section) and clutter.has(section)
	check(pieces.size()==expected_sections and clutter.size()==expected_sections and weights_ok and wet_seen and dry_seen and north_dressing,
		"Playa horneada: %d tramos con arena seca/mojada y %d tramos de atrezo"%[pieces.size(),clutter.size()])
	check(ramp_litter==0,"Sin hierba ni restos a través de la rampa de Salinas: %d"%ramp_litter)
	check(inland_dry,"La franja interior detras de la duna no se pinta como arena mojada")
	for tex_path in ["aerial_beach_01/textures/aerial_beach_01_diff_2k.jpg","aerial_beach_01/textures/aerial_beach_01_nor_gl_2k.jpg",
			"rock_07/textures/rock_07_diff_4k.jpg","forest_leaves_02/textures/forest_leaves_02_diffuse_2k.jpg"]:
		# The dummy renderer cannot report mip levels: read the import recipe.
		var recipe:=FileAccess.get_file_as_string("res://assets/external/polyhaven/"+tex_path+".import")
		check(recipe.contains("compress/mode=2") and recipe.contains("mipmaps/generate=true"),
			"Textura costera comprimida en VRAM con mipmaps: "+tex_path.get_file())
	var boat = world.east_rowboat
	boat.set_physics_process(false)
	await physics_frame
	await physics_frame
	south_edge(world)
	helipad(world)
	world._world_rng.seed=GameConst.WORLD_SEED
	world._create_house_loot()
	await physics_frame
	var tents:=C.Military.tents()
	check(tents.size()==8 and C.Military.sites().size()==2,"Base grande de seis tiendas y campamento de dos")
	var accessible:=true
	var sheltered:=true
	var level:=true
	for tent: Dictionary in tents:
		var yaw:=deg_to_rad(float(tent.yaw))
		var p: Vector3=tent.pos+Vector3.UP
		var door_ray:=PhysicsRayQueryParameters3D.create(p+Vector3(0,0,8).rotated(Vector3.UP,yaw),p,1)
		var back_ray:=PhysicsRayQueryParameters3D.create(p+Vector3(0,0,-8).rotated(Vector3.UP,yaw),p,1)
		accessible=accessible and world.get_world_3d().direct_space_state.intersect_ray(door_ray).is_empty() \
			and not world.get_world_3d().direct_space_state.intersect_ray(back_ray).is_empty()
		sheltered=sheltered and world._is_player_in_house(p) and not world._is_player_in_house(p+Vector3.UP*8)
		level=level and absf(world.east_ground_hit(p).position.y-tent.pos.y)<.02
	check(accessible and level,"Entradas de las ocho tiendas libres, paredes solidas y suelo nivelado")
	check(sheltered,"Tiendas militares protegen del frio bajo su techo")
	var military_count:=0
	var lighthouse_count:=0
	var outer_count:=0
	var beach_count:=0
	var depot_count:=0
	var tool_count:=0
	var dry_loot:=true
	var camo_count:=0
	var beach_items := {}
	var military_items := {}
	for id in world.coast_loot:
		var entry: Dictionary=world.coast_loot[id]
		if str(id).begins_with("coast_beach_"):
			beach_count+=1
			var name_: String = entry.name
			beach_items[name_] = int(beach_items.get(name_,0))+1
		elif str(id).begins_with("coast_depot_"):
			depot_count+=1
		elif str(id).begins_with("coast_tool_"):
			tool_count+=1
		elif str(id).begins_with("coast_lighthouse_loot_"):
			if C.Supplies.Lighthouse.inside_shelter(entry.pos) and entry.fixed_floor:
				lighthouse_count+=1
		elif str(id).get_slice("_",1) in C.Supplies.KEYS:
			if entry.fixed_floor and (entry.name=="Tronco" or C.Supplies.inside_house(entry.pos)):
				outer_count+=1
		else:
			military_count+=1
			military_items[entry.name]=int(military_items.get(entry.name,0))+1
			if entry.type in ["clothing","backpack"] and entry.get("camo",false) \
					and world.world_actions_by_id[id].get_meta("item_camo",false):
				camo_count+=1
		dry_loot=dry_loot and world.get_sea_depth_at(entry.pos)==0
		var floor_hit:=world.east_ground_hit(entry.pos)
		# Loot under an authored shed roof (Deposito) sits on the island
		# terrain, not on the roof the ray hits first.
		var floor_y: float = floor_hit.get("position",Vector3.ZERO).y
		var terrain_y: float = C.Landscape.height_at(entry.pos,C.LANDSCAPE_OFFSET)
		if floor_y-terrain_y>2.0:
			floor_y=terrain_y
		dry_loot=dry_loot and not floor_hit.is_empty() and entry.pos.y>=floor_y-.01
	check(lighthouse_count==6,"Seis suministros sobre muebles dentro de la caseta del faro")
	check(outer_count==6*C.Supplies.OUTER.size(),"Rations, matches, bottle and three logs per outer refuge: %d"%outer_count)
	check(military_count==72 and depot_count==10 and tool_count==8 and beach_count>=90 and dry_loot,
		"Botin real: %d militar, %d deposito, %d herramientas, %d playa; todo en seco"%[military_count,depot_count,tool_count,beach_count])
	check(int(military_items.get("Rifle francotirador",0))==6 and int(military_items.get("Fusil de asalto",0))==6
		and int(military_items.get("Cargador de fusil",0))==10 and int(military_items.get("Cargador de M4",0))==12,
		"Las bases insulares guardan rifles y cargadores extra: "+str(military_items))
	var bottles := int(beach_items.get("Botella de plastico",0))+int(beach_items.get("Botella de agua llena",0))
	var food := int(beach_items.get("Lata de guiso",0))+int(beach_items.get("Lata de atun",0))
	check(bottles < beach_count*.16 and food > beach_count*.40 and beach_items.get("Semillas",0)>=8
		and beach_items.get("Azada",0)>=4 and beach_items.get("Pala",0)>=4,
		"Reparto de playa: "+str(beach_items))
	var garments:=0
	for id in world.coast_loot:
		if "_tent_" in str(id) and world.coast_loot[id].type in ["clothing","backpack"] \
				and world.coast_loot[id].name!=GameConst.HEADLAMP_ITEM_NAME:
			garments+=1
	check(camo_count==garments and garments>0,"Camuflaje en toda la ropa de las tiendas y en sus acciones de recogida")
	check(world.world_actions_by_id.has("litoral_07_sample") and world.world_actions_by_id.has("litoral_07_shells"),"Ambos objetos registrados")
	var door = world.get_node("litoral_07_door")
	for open in [false,true]:
		door.set_open(open,false)
		await create_timer(.4).timeout
		var ray := PhysicsRayQueryParameters3D.create(C.STATION+Vector3(0,1,6),C.STATION+Vector3(0,1,2))
		var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
		check(hit.is_empty() if open else hit.get("collider")==door,"Paso real por la puerta abierta=%s"%open)
	check(world._is_player_in_house(C.STATION+Vector3.UP) and not world._is_player_in_house(C.STATION+Vector3.UP*8),"Abrigo solo bajo el techo")
	check(world.get_sea_depth_at(C.CAY)==0 and world.get_river_depth_at(C.MOORING)==0,"Cayo seco y mar no potable")
	needle_access(world)
	check(not boat.find_exit_position().is_empty(),"Desembarco en el muelle")
	var initial: Vector3 = boat.position
	boat.occupant = 42
	for i in 5500:
		boat.accept_input(42,Vector2.UP)
		boat.simulate(.025)
		if i==400:
			check(boat.find_exit_position().is_empty(),"Sin desembarco en mar abierto")
	check(boat.position.x>initial.x+40 and boat.position.x<C.CAY.x-8,"Viaje fisico y parada en la orilla: %s"%boat.position)
	var exit: Dictionary = boat.find_exit_position()
	check(not exit.is_empty() and world.get_sea_depth_at(exit.position)==0,"Desembarco seco en el cayo")
	# Beach rowboats must float at their settled mooring: the analytic shore
	# profile can disagree with the baked physics mesh near the outer z rows,
	# and a dry berth jams the hull check forever.
	var boats_float:=true
	for id in world.east_boats:
		var rb = world.east_boats[id]
		rb.settle_mooring()
		var landing: Dictionary=rb.find_exit_position()
		if not rb.contains_hull_at(rb.mooring, rb.rotation.y) or landing.is_empty() or not rb.can_board_from(landing.position):
			print("BERTH ",id," at ",rb.mooring," afloat=",rb.contains_hull_at(rb.mooring,rb.rotation.y)," landing=",landing)
			boats_float=false
	check(boats_float,"Las barcas y el velero flotan y permiten embarcar desde su amarre")
	# Client swell: the strip instancing lives behind the `not server` branch,
	# so the check instantiates it directly against the real shore profile.
	var swell: Node = load("res://scripts/ShoreWaves.gd").new()
	world.add_child(swell)
	var strips_ok: bool = swell._strips.size() > 120 and swell._mesh != null \
		and swell._mesh.get_blend_shape_count() == 16
	var travel_ok := false
	if strips_ok:
		var probe_mi: MeshInstance3D = swell._strips[0].mi
		for i in 40:
			swell._process(0.1)
		var nz := 0
		var sum := 0.0
		for i in range(16):
			var v: float = probe_mi.get_blend_shape_value(i)
			if v > 0.001:
				nz += 1
			sum += v
		travel_ok = nz == 2 and absf(sum-1.0) < 0.05
	check(strips_ok and travel_ok,"Oleaje de orilla: tiras instanciadas con crossfade de 16 morphs")
	# A full-weight key must still be the 5.6 m plane: the Sketchfab copies
	# whose targets subtract the base mesh collapse it into a 0.4 m blob.
	var plane_ok:=false
	if strips_ok:
		var arrays: Array=swell._mesh.surface_get_arrays(0)
		var shapes: Array=swell._mesh.surface_get_blend_shape_arrays(0)
		plane_ok=arrays[Mesh.ARRAY_VERTEX].size()<=2000
		for shape in [shapes[5],shapes[12]]:
			var lo:=Vector3.INF
			var hi:=-Vector3.INF
			for v: Vector3 in shape[Mesh.ARRAY_VERTEX]:
				lo=lo.min(v)
				hi=hi.max(v)
			plane_ok=plane_ok and hi.x-lo.x>5.2 and hi.z-lo.z>5.2 and hi.y-lo.y>.2 and hi.y-lo.y<1.2
	check(plane_ok,"Oleaje: cada clave conserva el plano de 5,6 m con relieve de ola")
	for i in 6:
		await physics_frame
	var wash_ok:=true
	var wash_chunks:=0
	var south_wash:=-INF
	var south_breaker:=-INF
	var north_wash:=INF
	var north_breaker:=INF
	for strip in swell._strips:
		south_breaker=maxf(south_breaker,strip.mi.position.z)
		north_breaker=minf(north_breaker,strip.mi.position.z)
	var islands_wet: Dictionary={}
	for child in swell.get_children():
		if str(child.name).begins_with("IslandWash_"):
			var a: Array=child.mesh.surface_get_arrays(0)
			for i in range(0,a[Mesh.ARRAY_VERTEX].size(),swell.WASH_COLUMNS.size()):
				var dry: Vector3=a[Mesh.ARRAY_VERTEX][i]
				var wet: Vector3=a[Mesh.ARRAY_VERTEX][i+swell.WASH_COLUMNS.size()-1]
				if world.get_sea_depth_at(dry)==0 and world.get_sea_depth_at(wet)>.1:
					islands_wet[str(child.name).get_slice("_",1)]=true
		if not str(child.name).begins_with("ShoreWash"):
			continue
		wash_chunks+=1
		var wa: Array=child.mesh.surface_get_arrays(0)
		var wv: PackedVector3Array=wa[Mesh.ARRAY_VERTEX]
		var wc: PackedColorArray=wa[Mesh.ARRAY_COLOR]
		for i in range(0,wv.size(),7):
			if wc[i].a>.01:
				south_wash=maxf(south_wash,wv[i].z)
				north_wash=minf(north_wash,wv[i].z)
			var bed: Dictionary=world.east_ground_hit(wv[i])
			# The film rides just above the real sand or the sea surface,
			# never buried and never floating; the harbour stays clear.
			# Under a pier that sand is the beach below, not its boards.
			var sand: float=bed.position.y if not bed.is_empty() else -9.0
			if not bed.is_empty() and bed.collider.is_in_group("pier_walkway"):
				sand=C.EastCoastDepth.ground_height(wv[i])
			var floor_y:=maxf(sand,C.WATER_Y)
			if wc[i].a>.01 and (wv[i].y<floor_y+.005 or wv[i].y>floor_y+.08):
				wash_ok=false
			if absf(wv[i].z-690.0)<18.0 and wc[i].a>.01:
				wash_ok=false
	swell.queue_free()
	check(islands_wet.size()==C.ISLANDS.size(),"La espuma cruza de arena seca a mar en todas las islas")
	check(wash_chunks>=10 and wash_ok,"Rompiente: la cinta de espuma sigue el lecho real y evita el puerto (%d tramos)"%wash_chunks)
	check(minf(south_wash,south_breaker)>C.BOUNDS.end.y-14,
		"El oleaje y la espuma llegan al sur (z=%.1f, %.1f)"%[south_breaker,south_wash])
	check(maxf(north_wash,north_breaker)<C.BOUNDS.position.y+42.0,
		"El oleaje y la espuma llegan a la costa norte (z=%.1f, %.1f)"%[north_breaker,north_wash])
	# The mainland ground box ends at x=500 (top y=0.1): a waterline west of
	# it turns that box into an invisible underwater wall for swimmers.
	var shore_clear:=true
	for zi in range(int(C.BOUNDS.position.y), int(C.BOUNDS.end.y)+1):
		# The northern expansion deliberately moves the waterline up to 300 m
		# eastward. South of the old seam the historic beach remains unchanged.
		var max_shift := 308.0 if zi < -500.0 else (7.6 if zi <= Valley.OLD_LIMIT else 8.0)
		if C.shore_shift(zi)< -2.0 or C.shore_shift(zi)>max_shift:
			shore_clear=false
	check(shore_clear,"La orilla irregular nunca retrocede tras el borde del suelo continental")
	_check_island_floors(world)
	var specs:=C.Landscape.fish_specs(C.LANDSCAPE_OFFSET,Callable(C.EastCoastDepth,"depth"))
	var safe_fish:=specs.size()>=64
	for spec: Dictionary in specs:
		var fish:=C.Landscape.Fish.new()
		fish.center=spec.center
		fish.length=spec.length
		fish.width=spec.width
		for t in range(0,600,7):
			var p:=fish.pose_at(t)
			safe_fish=safe_fish and world.get_sea_depth_at(p)>.25 and p.y<C.WATER_Y
		fish.free()
	check(safe_fish,"Peces bajo el agua y sobre el fondo durante diez minutos")
	check(C.Landscape.trees().size()>80,"Bosque de escala real conservado fuera de las bases")
	check(get_nodes_in_group("coastal_fish").size()==(specs.size() if render else 0),
		"Peces visuales solo en el cliente")
	var saved: Dictionary = boat.save_state()
	var end: Vector3 = boat.position
	boat.position=initial
	SaveGameHooks.restore_boats(world,{"east_rowboat":saved})
	check(boat.position.distance_to(end)<.01,"Restaurar posicion del bote costero")
	boat.occupant = 0
	var actor := Fixtures.TestPlayer.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	var ocean: WorldAction=world.world_actions_by_id["coast_seawater_0"]
	actor.position=ocean.position+Vector3(-.8,.1,0)
	actor.stats.health=100
	actor.stats.thirst=80
	world.handle_world_action(ocean,actor)
	world._tick_drink_hold(1.01)
	check(actor.stats.sick and actor.stats.thirst<80 and actor.stats.health<100,
		"Beber agua marina enferma y deshidrata")
	var restored:=SurvivalStats.new()
	restored.from_dict(actor.stats.to_dict())
	check(restored.sick and restored.sick_timer>0 and restored.thirst==actor.stats.thirst,
		"Enfermedad por agua marina conservada al guardar y restaurar")
	restored.free()
	var health: float=actor.stats.health
	var thirst: float=actor.stats.thirst
	actor.position+=Vector3.LEFT*30
	world._tick_drink_hold(1.01)
	check(world._drink_hold_actor==null and actor.stats.health==health and actor.stats.thirst==thirst,
		"Alejarse cancela la bebida antes del siguiente sorbo")
	var manager:=SurvivorBotManager.new()
	manager.world=world
	manager._ensure_world_action_caches()
	check(not manager._cached_drink_ids.has(ocean.action_id),"Los bots no consideran potable el mar")
	manager.free()
	actor.position=Vector3(560,1,693)
	actor.rowing_boat=boat
	actor._boat_standing=true
	check(actor._get_fishing_water_state().near and world.get_river_depth_at(actor.position)==0,
		"Se puede lanzar la cana desde el bote sin convertir el mar en agua dulce")
	actor.rowing_boat=null
	actor._boat_standing=false
	check(world.get_nearest_fishing_water_point(C.PIER+Vector3.UP).valid,
		"Pesca accesible desde el muelle")
	var shell: Item = Item.create(C.SHELLS,C.SHELL_TYPE,.07,4)
	actor.inventory.items.append(Item.from_dict(shell.to_dict()))
	actor._load_ammo_item(actor.inventory.items[0])
	check(actor._first_ammo_item_index(false)==-1 and actor._first_ammo_item_index(true)==-1
		and actor.inventory.items[0].quantity==3 and actor._shotgun_reserve==1,
		"Los cartuchos restaurados alimentan solo la escopeta")
	actor.free()
	if not render:
		for id in [2,3]:
			var proxy := Node3D.new()
			world.add_child(proxy)
			proxy.position = C.STATION+Vector3(3,1,0)
			proxy.set_meta("saved_inventory",[])
			world.server_proxies[id]=proxy
		check(world._net_item_picked_up("litoral_07_shells",2) and not world._net_item_picked_up("litoral_07_shells",3)
			and world.server_proxies[2].get_meta("saved_inventory")[0].type==C.SHELL_TYPE
			and world.server_proxies[3].get_meta("saved_inventory").is_empty(),"Recogida simultanea: un solo inventario recibe los cartuchos")
		var id:="coast_cay_base_tent_0_loot_0"
		check(not world._net_item_picked_up(id,3),"Botin militar fuera de alcance rechazado por el servidor")
		for peer in [2,3]:
			world.server_proxies[peer].position=world.coast_loot[id].pos+Vector3.UP
		check(world._net_item_picked_up(id,3) and not world._net_item_picked_up(id,2),
			"Dos clientes no duplican el fusil de la isla")
		var reload_world:=CoastWorld.new()
		root.add_child(reload_world)
		reload_world.net=Fixtures.TestNetwork.new()
		reload_world.net.is_dedicated_server=true
		reload_world.add_child(reload_world.net)
		reload_world._depleted_action_ids=world._depleted_action_ids.duplicate()
		reload_world._create_house_loot()
		check(not reload_world.world_actions_by_id.has(id),"El fusil recogido sigue agotado al restaurar el mundo")
		reload_world.free()
	if render:
		world._load_forest_tree_pack()
		var trees:=C.Landscape.preview_forest(world._forest_tree_meshes,true)
		trees.position=C.LANDSCAPE_OFFSET
		world.add_child(trees)
		var camera:=Camera3D.new()
		world.add_child(camera)
		for p in [C.STATION+Vector3(0,2,12),C.STATION+Vector3(4,2.1,2),C.PIER+Vector3(4,2,6),Vector3(0,2,0)]:
			camera.position=p
			camera.look_at(C.STATION+Vector3(4.25,1.22,-.65) if p.z<650 and p.z>600 else C.CAY)
			for frame in 16:
				await RenderingServer.frame_post_draw
			print("FRAME ",p," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
				" primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		boat.position = initial
		camera.position = initial + Vector3(4.2,2.7,5.4)
		camera.look_at(initial + Vector3(-.55,.6,-.45))
		for frame in 16:
			await RenderingServer.frame_post_draw
		print("BERTH draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
			" primitives=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
		root.get_texture().get_image().save_png("res://build/tmp/east-berth.png")
		camera.position=C.CAY+Vector3(-160,60,140)
		camera.look_at(C.CAY+Vector3.UP*7)
		var sea=get_nodes_in_group("river_water")[0]
		check((camera.cull_mask & sea.layers)!=0 and sea.material_override.shader.resource_path=="res://shaders/water.gdshader",
			"Agua costera visible con el mismo shader del lago")
		for frame in 30:
			await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://build/tmp/east-island.png")
		camera.position=Vector3(516,1.4,699)
		camera.look_at(Vector3(516,-.4,698))
		for frame in 30:
			await RenderingServer.frame_post_draw
		root.get_texture().get_image().save_png("res://build/tmp/east-fish.png")
	print("EastCoastRegression errors=",errors)
	quit(int(errors>0))
