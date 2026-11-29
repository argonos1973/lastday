extends SceneTree

const Fixtures = preload("res://scripts/RowboatRegression.gd")
const C = preload("res://scripts/EastCoast.gd")
class CoastWorld extends Fixtures.TestWorld:
	var coast_loot: Dictionary={}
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
	world._create_invisible_collision_box("OldGround",Vector3(0,-.1,300),Vector3(1000,.2,1400))
	var start := Time.get_ticks_usec()
	C.create(world,not render)
	print("SETUP ms=", (Time.get_ticks_usec()-start)/1000.0)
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
	var boat = world.east_rowboat
	boat.set_physics_process(false)
	await physics_frame
	await physics_frame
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
	var beach_count:=0
	var dry_loot:=true
	for id in world.coast_loot:
		var entry: Dictionary=world.coast_loot[id]
		if str(id).begins_with("coast_beach_"):
			beach_count+=1
		else:
			military_count+=1
		dry_loot=dry_loot and world.get_sea_depth_at(entry.pos)==0
		var floor_hit:=world.east_ground_hit(entry.pos)
		dry_loot=dry_loot and not floor_hit.is_empty() and entry.pos.y>=floor_hit.position.y
	check(military_count==48 and beach_count>=30 and dry_loot,
		"Botin real: %d militar, %d playa; todo en seco"%[military_count,beach_count])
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
	var sampler_matches:=true
	for x in range(670,920,9):
		for z in range(620,760,13):
			var p:=Vector3(x,0,z)
			var hit:=world.east_ground_hit(p)
			if not hit.is_empty() and hit.position.y < 8:
				sampler_matches=sampler_matches and absf(hit.position.y-C.Landscape.height_at(p,C.LANDSCAPE_OFFSET))<.025
	check(sampler_matches,"Relieve horneado coincide con el suelo fisico")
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
		and actor.inventory.items[0].quantity==4,"Los cartuchos restaurados no alimentan ningun fusil")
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
