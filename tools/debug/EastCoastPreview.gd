extends SceneTree
## No-HUD gallery using production meshes, physics, water, forest and loot.
const C=preload("res://scripts/EastCoast.gd")
const Fixture=preload("res://tools/debug/EastCoastRegression.gd")
var camera: Camera3D
var output_dir:="res://outputs/coast"
func _initialize() -> void: call_deferred("run")
func shot(label_: String, position: Vector3, target: Vector3, fov:=62.0) -> void:
	var selected:=OS.get_cmdline_user_args()
	# Una galería es un conjunto de vistas, no solo el nombre de la
	# primera imagen. Los parámetros --preview-output tampoco filtran tomas.
	var group := "velero-crucero" in selected or "muelle-preview" in selected or "choques-preview" in selected
	var named := []
	for arg in selected:
		if not arg.begins_with("--"):
			named.append(arg)
	if not named.is_empty() and label_ not in named and not group:
		return
	camera.position=position
	camera.fov=fov
	camera.look_at(target)
	var world=current_scene
	world.player.position=camera.position
	world._update_grass_visibility()
	for i in 30:
		world._update_near_ground_cover()
		await RenderingServer.frame_post_draw
	while is_instance_valid(world._near_ground_cover) and not world._near_ground_cover.pending.is_empty():
		world._update_near_ground_cover()
		await RenderingServer.frame_post_draw
	if "--measure" in selected:
		var cpu: Array[float]=[]
		var gpu: Array[float]=[]
		var started:=Time.get_ticks_usec()
		for i in 120:
			await RenderingServer.frame_post_draw
			cpu.append(RenderingServer.viewport_get_measured_render_time_cpu(root.get_viewport_rid())+RenderingServer.get_frame_setup_time_cpu())
			gpu.append(RenderingServer.viewport_get_measured_render_time_gpu(root.get_viewport_rid()))
		var fps:=120.0*1000000.0/(Time.get_ticks_usec()-started)
		cpu.sort()
		gpu.sort()
		print("COAST_MEASURE ",JSON.stringify({"view":label_,"fps":fps,"cpu_median_ms":cpu[60],
			"cpu_p95_ms":cpu[114],"gpu_median_ms":gpu[60],"gpu_p95_ms":gpu[114]}))
	root.get_texture().get_image().save_png(output_dir+"/preview-"+label_+".png")
	var vp:=root.get_viewport_rid()
	print("PREVIEW ",label_," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		" triangles=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME),
		" cpu_ms=",snappedf(RenderingServer.viewport_get_measured_render_time_cpu(vp)+RenderingServer.get_frame_setup_time_cpu(),.01),
		" gpu_ms=",snappedf(RenderingServer.viewport_get_measured_render_time_gpu(vp),.01),
		" vram_mb=",snappedf(Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED)/1048576.0,.1))
func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output_dir=arg.trim_prefix("--preview-output=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(output_dir))
	root.size=Vector2i(1280,720)
	RenderingServer.viewport_set_measure_render_time(root.get_viewport_rid(),true)
	var world:=Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene=world
	world.net=Fixture.Fixtures.TestNetwork.new()
	world.add_child(world.net)
	world.net.is_connected=false
	world._create_environment()
	var south := "--south" in OS.get_cmdline_user_args()
	if south:
		world.river_segments_data = world._default_river_segments()
		world._create_river_ground(true)
		world._create_leafy_floor_ground()
		preload("res://scripts/SouthValley.gd").build_relief(world)
	else:
		world._create_invisible_collision_box("Mainland", Vector3(0,-.1,C.BOUNDS.get_center().y), Vector3(1000,.2,C.BOUNDS.size.y))
	C.create(world,false)
	var water:=world.get_node("CoastalWater") as MeshInstance3D
	var horizon: MeshInstance3D
	for child in water.get_children():
		if child is MeshInstance3D:
			horizon=child
	if horizon==null or horizon.material_override!=water.material_override \
			or water.material_override.get_shader_parameter("use_river_flow")!=false:
		push_error("Sea and horizon must share the configured animated lake material")
		quit(1)
		return
	world._world_rng.seed=GameConst.WORLD_SEED
	world._create_house_loot()
	for id in world.coast_loot:
		if str(id).begins_with("coast_depot_") or str(id) in ["coast_tool_0","coast_tool_1"]:
			var model:=world.get_node_or_null("Pickup_"+str(id)) as Node3D
			if model==null or absf(NodeUtils.get_node_world_aabb_min_y(model)-float(world.coast_loot[id].pos.y))>.025:
				push_error("Depot pickup must rest on its authored support: "+str(id))
				quit(1)
				return
	world._load_forest_tree_pack()
	var trees:=C.Landscape.preview_forest(world._forest_tree_meshes,true)
	trees.position=C.LANDSCAPE_OFFSET
	world.add_child(trees)
	var tree_positions: Array=[]
	if south:
		var batches := []
		for i in world._forest_tree_meshes.size():
			batches.append([])
		var rng := RandomNumberGenerator.new()
		rng.seed = GameConst.WORLD_SEED + 36004
		await world._append_southern_growth(batches, tree_positions, rng, false, true)
		world._flush_forest_multimeshes(batches)
	for spec: Dictionary in C.Landscape.trees():
		tree_positions.append(C.Landscape.tree_transform(spec,C.LANDSCAPE_OFFSET).origin)
	await world._build_forest_understory_multimeshes(tree_positions)
	# The same script can compare an older exported pack lacking this method.
	if "--baseline" not in OS.get_cmdline_user_args():
		var coast:=C.new()
		await coast.call("append_ground_cover",world)
	await world._flush_bush_multimeshes()
	await world._flush_grass_batches()
	world.player=Node3D.new()
	world.add_child(world.player)
	camera=Camera3D.new()
	camera.far=2400
	world.add_child(camera)
	camera.make_current()
	var door=world.get_node("litoral_07_door")
	door.set_open(true,false)
	if south:
		world._create_day_night()
		world.day_cycle.set_process(false)
		world.day_cycle.time_of_day = 10.75
		world.day_cycle._update_lighting()
		await shot("playa-sur", Vector3(550,46,1127), Vector3(492,3,1021), 49)
		await shot("arena-sur", Vector3(C.shore_x(1090)-6,2.1,1090), Vector3(C.shore_x(1040)-3,1.3,1040), 59)
		world.queue_free()
		await process_frame
		quit()
		return
	if "--islands" in OS.get_cmdline_user_args():
		world._create_day_night()
		world.day_cycle.set_process(false)
		world.day_cycle.time_of_day = 10.75
		world.day_cycle._update_lighting()
		var cape: Vector3 = C.Supplies.Lighthouse.origin()
		await shot("faro", cape+Vector3(24,12,35), cape+Vector3(-3,12,0), 48)
		await shot("farero", cape+Vector3(-3.5,2.1,10.5), cape+Vector3(-8.1,1.9,3.8), 49)
		await shot("cabo", cape+Vector3(74,34,52), cape+Vector3(-14,4,0), 49)
		await shot("aguja", C.NEEDLE_ISLAND+Vector3(-149,66,114), C.NEEDLE_ISLAND+Vector3(6,7,0), 45)
		await shot("cala", Vector3(1934,5,-126), Vector3(2020,7,-154), 46)
		world.day_cycle.time_of_day = GameConst.NIGHT_START - .54
		world.day_cycle._update_lighting()
		var lamp = world.get_node("LighthouseBeacon")
		lamp._process(.01)
		lamp.set_process(false)
		lamp._sweep.rotation.y = -1.32
		await shot("faro-noche", cape+Vector3(31,20,71), cape+Vector3(14,11,0), 37)
		world.queue_free()
		await process_frame
		quit()
		return
	if "velero-crucero" in OS.get_cmdline_user_args():
		var ship = world.east_boats.eastlarge
		await shot("velero-crucero", ship.to_global(Vector3(13, 8, 18)), ship.to_global(Vector3(0, 3.8, 0)), 49)
		await shot("crucero-proa", ship.to_global(Vector3(1.0, 5.0, 17)), ship.to_global(Vector3(0, 2.7, 0)), 53)
		await shot("crucero-popa", ship.to_global(Vector3(0, 12, -16)), ship.to_global(Vector3(0, 2.2, 0)), 53)
		await shot("cubierta-crucero", ship.to_global(Vector3(8, 6, 1)), ship.to_global(Vector3(-.8, 1.5, 0)), 43)
		var tender = world.east_boats.easttender
		var painter: Vector3 = ship._tow_ship_attachment_world().lerp(tender.visual.to_global(Vector3(0,.48,1.9)),.5)
		await shot("crucero-cabo",ship.to_global(Vector3(-6,3,2.5)),painter,48)
		await shot("crucero-compania",ship.to_global(Vector3(.55,1.55,-.45)),ship.to_global(Vector3(.55,.65,1.45)),58)
		await shot("crucero-escaleras",ship.to_global(Vector3(.55,1.55,.30)),ship.to_global(Vector3(.55,.60,1.42)),54)
		await shot("crucero-camarote",ship.to_global(Vector3(.72,2.05,1.32)),ship.to_global(Vector3(-.15,1.1,3.95)),62)
		await shot("crucero-literas",ship.to_global(Vector3(.45,1.95,2.22)),ship.to_global(Vector3(0,1.3,4.35)),58)
		if "--skip-anchor-preview" not in OS.get_cmdline_user_args() and ship.drop_anchor():
			while ship._anchor_progress < .999:
				await RenderingServer.frame_post_draw
			await shot("crucero-cadena",ship.to_global(Vector3(2.5,.6,10)),ship._anchor.global_position.lerp(ship.visual.to_global(ship.ANCHOR_ROLLER),.60),53)
			await shot("crucero-ancla-fondo",ship._anchor.global_position+ship.global_basis*Vector3(1.4,.2,1.3),ship._anchor.global_position+Vector3(0,-.45,0),52)
			ship.raise_anchor()
			while ship._anchor_progress > .001:
				await RenderingServer.frame_post_draw
		if "--skip-anchor-preview" not in OS.get_cmdline_user_args():
			await shot("crucero-ancla-recogida",ship.to_global(Vector3(2.5,3.5,9.6)),ship.visual.to_global(Vector3(0,2.05,7.45)),52)
		quit()
		return
	if "muelle-preview" in OS.get_cmdline_user_args():
		await shot("muelle-desde-tierra", Vector3(494, 4.0, 700), Vector3(509, .8, 690), 55)
		await shot("muelle-pasarela", Vector3(511, 5.0, 680), Vector3(508, 1.0, 691), 55)
		await shot("muelle-embarque", Vector3(528, 7.0, 700), Vector3(513, 1.6, 692), 51)
		quit()
		return
	if "choques-preview" in OS.get_cmdline_user_args():
		var cruiser = world.east_boats.eastlarge
		var skiff = world.east_boats.east2
		for vessel in [cruiser, skiff]:
			vessel.set_physics_process(false)
		cruiser.release_tow()
		cruiser.global_position = Vector3(700, .065, 300)
		cruiser.rotation.y = PI / 2
		cruiser.occupant = 1
		cruiser.velocity = Vector3(5.5, 0, 0)
		cruiser.hoist = 0.0
		skiff.global_position = Vector3(715, .065, 300)
		skiff.rotation.y = PI / 2
		skiff.speed = 0.0
		skiff.drift_velocity = Vector3.ZERO
		await shot("choque-antes", Vector3(712, 9.0, 279), Vector3(709, 1.5, 300), 48)
		for tick in 17:
			cruiser.simulate(.15)
			cruiser._apply_large_boat_limits(.15)
			skiff.simulate(.15)
		await shot("choque-despues", Vector3(712, 9.0, 279), Vector3(709, 1.5, 300), 48)
		print("HULL_PREVIEW cruiser_bumps=", cruiser.bumps, " skiff=", skiff.global_position)
		quit()
		return
	await shot("comisaria",C.STATION+Vector3(14,10,19),C.STATION+Vector3(0,4,0))
	await shot("recepcion",C.STATION+Vector3(.8,1.75,3.5),C.STATION+Vector3(-2.7,1.2,-.6),72)
	await shot("escaleras",C.STATION+Vector3(-3.7,1.7,4.25),C.STATION+Vector3(-6.1,3,-1.5),72)
	await shot("segunda-planta",C.STATION+Vector3(-3.25,5.55,-3.85),C.STATION+Vector3(.5,4.9,.5),76)
	await shot("azotea",C.STATION+Vector3(5.8,10,4.3),C.STATION+Vector3(-4.8,8,-2),74)
	await shot("inventario",C.STATION+Vector3(4.7,1.65,-1.2),C.STATION+Vector3(4,.98,-2.45),53)
	await shot("muelle",Vector3(507,4.5,702),Vector3(512,.5,690),68)
	await shot("costa-completa",Vector3(1220,720,900),Vector3(510,0,180),68)
	await shot("playa-norte",Vector3(513,2.6,-400),Vector3(499,.3,-320),64)
	await shot("orilla",Vector3(502,1.7,204),Vector3(508,.05,148),68)
	var wave_z:=200.0
	var wave_x:=C.shore_x(wave_z)
	await shot("olas",Vector3(wave_x+12,1.9,wave_z-14),Vector3(wave_x+1,.12,wave_z+6),58)
	await shot("olas-aerea",Vector3(wave_x+30,19,wave_z-32),Vector3(wave_x+3,0,wave_z+10),60)
	await shot("olas-orilla",Vector3(wave_x-4.5,1.5,wave_z-7),Vector3(wave_x+2.5,.2,wave_z+5),62)
	await shot("olas-cenital",Vector3(wave_x+3,26,wave_z),Vector3(wave_x+3.2,0,wave_z+.5),60)
	# Beach read at eye level: along the strand, the foredune, from the surf.
	await shot("playa-paseo",Vector3(wave_x-3.2,1.7,wave_z-18),Vector3(wave_x-.5,.5,wave_z+12),66)
	await shot("playa-duna",Vector3(wave_x-5.0,1.15,wave_z+2.5),Vector3(wave_x-8.2,.45,wave_z+7.5),55)
	await shot("playa-rompiente",Vector3(wave_x+7.5,1.2,wave_z-9),Vector3(wave_x-3,.3,wave_z+6),62)
	await shot("playa-detalle",Vector3(wave_x+.3,.75,wave_z-2.6),Vector3(wave_x-.6,.42,wave_z+1.2),50)
	var beach_row=world.east_boats.get("east3")
	if beach_row!=null:
		var painted:=false
		for m in beach_row.visual.find_children("*","MeshInstance3D",true,false):
			for i in m.mesh.get_surface_count():
				var paint=m.get_surface_override_material(i)
				if paint is ShaderMaterial and paint.get_shader_parameter("wood")!=null:
					painted=true
		if not painted:
			push_error("Beach boat missing painted hull with baked wood")
			quit(1)
			return
		await shot("bote-playa",beach_row.position+Vector3(-5.6,2.7,5.4),beach_row.position+Vector3(0,.45,0),52)
	var east4=world.east_boats.get("east4")
	if east4!=null:
		await shot("botes-costa",east4.position+Vector3(38,26,2),east4.position+Vector3(-6,0,0),58)
	await shot("isla-norte",C.NORTH_ISLAND+Vector3(-140,60,150),C.NORTH_ISLAND+Vector3.UP*5,58)
	var shore_views := {C.CAY:"cayo", C.SALT_ISLAND:"sal", C.NORTH_ISLAND:"norte",
		C.LIGHTHOUSE_ISLAND:"faro", C.NEEDLE_ISLAND:"aguja"}
	for island: Vector3 in C.ISLANDS:
		var edge := island
		while C.Landscape.height_at(edge,C.LANDSCAPE_OFFSET)>C.WATER_Y:
			edge.x-=.5
		await shot("resaca-"+str(shore_views.get(island,island)),edge+Vector3(-15,6,-13),edge+Vector3(1,.2,5),57)
	var tool_p:=Vector3(807,4.2,696)
	await shot("herramientas",tool_p+Vector3(1.15,.95,1.25),tool_p+Vector3(0,.32,0),40)
	var fruit_t:=C.NORTH_ISLAND+Vector3(6,0,34)
	fruit_t.y=C.Landscape.height_at(fruit_t,C.LANDSCAPE_OFFSET)
	await shot("frutales",fruit_t+Vector3(8,4.6,9),fruit_t+Vector3(0,2.6,0),52)
	var pump := C.Supplies.on_island(C.Supplies.PUMPS.cay)
	await shot("fuente-cayo",pump+Vector3(-2.4,1.94,-3.3),pump+Vector3.UP*.88,42)
	var house := C.Supplies.on_island(C.Supplies.HOUSE)
	await shot("casa-norte",house+Vector3(-12,3.4,15),house+Vector3.UP*1.6,55)
	await shot("casa-norte-acceso",house+Vector3(-1.56,1.9,6.7),house+Vector3(-1.56,1.6,1.3),66)
	await shot("casa-norte-interior",house+Vector3(-1.56,1.9,2.4),house+Vector3(.3,1.5,-1),72)
	var buoy_p := Vector3(C.Supplies.BUOYS[4].x,C.WATER_Y,C.Supplies.BUOYS[4].y)
	await shot("boyas-sal",buoy_p+Vector3(-7.5,1.5,-7.5),buoy_p+Vector3(0,.35,0),54)
	await shot("deposito",C.Military.DEPOT.pos+Vector3(.3,1.55,-4.35),C.Military.DEPOT.pos+Vector3(.3,.35,2.3),64)
	await shot("almacen-exterior",C.Military.DEPOT.pos+Vector3(-9,5,-10),C.Military.DEPOT.pos+Vector3(0,1.2,0),55)
	await shot("almacen-interior",C.Military.DEPOT.pos+Vector3(-.8,1.7,-2.1),C.Military.DEPOT.pos+Vector3(.2,1.1,1.8),72)
	await shot("almacen-frente",C.Military.DEPOT.pos+Vector3(.4,1.8,-8),C.Military.DEPOT.pos+Vector3(0,1.5,0),62)
	await shot("islas-aerea",C.CAY+Vector3(-160,60,140),C.CAY+Vector3.UP*7)
	await shot("base-militar",C.CAY+Vector3(-72,30,66),C.CAY+Vector3.UP*4,58)
	await shot("helipuerto",C.Military.HELIPAD+Vector3(-10,19,14),C.Military.HELIPAD,57)
	await shot("base-suelo",C.CAY+Vector3(-35,5.9,0),C.CAY+Vector3(-9,4.4,6),66)
	var undergrowth:=C.CAY+Vector3(-61,0,28)
	undergrowth.y=C.Landscape.height_at(undergrowth,C.LANDSCAPE_OFFSET)
	await shot("sotobosque",undergrowth+Vector3(0,1.65,0),undergrowth+Vector3(11,.7,-4),66)
	var dune:=C.CAY+Vector3(-85,0,25)
	dune.y=C.Landscape.height_at(dune,C.LANDSCAPE_OFFSET)
	await shot("transicion-isla",dune+Vector3(-3,2.2,4),undergrowth+Vector3(0,1,0),66)
	await shot("campamento",C.SALT_ISLAND+Vector3(2,23,48),C.SALT_ISLAND+Vector3.UP*3,58)
	var tents:=C.Military.tents()
	for id in world.coast_loot:
		if world.coast_loot[id].name=="Chaqueta camuflaje":
			var p: Vector3=world.coast_loot[id].pos
			await shot("uniforme-isla",p+Vector3(.7,1.25,1.1),p+Vector3.UP*.28,45)
			break
	if not tents.is_empty():
		var tent: Dictionary=tents[0]
		var yaw:=deg_to_rad(float(tent.yaw))
		await shot("tienda-botin",tent.pos+Vector3(3.2,1.7,4).rotated(Vector3.UP,yaw),
			tent.pos+Vector3(-1.1,.25,-.8).rotated(Vector3.UP,yaw),58)
		var rifle: Vector3=tent.pos+Vector3(-2.8,.1,-3.5).rotated(Vector3.UP,yaw)
		await shot("rifle-militar",rifle+Vector3(1.45,1.05,1.75).rotated(Vector3.UP,yaw),rifle,40)
	for id in world.coast_loot:
		if str(id).begins_with("coast_beach_loot_") and world.coast_loot[id].pos.x>600:
			var pos: Vector3=world.coast_loot[id].pos
			await shot("botin-playa",pos+Vector3(-2.2,1.55,-2.4),pos,45)
			break
	var boat=world.east_rowboat
	if boat.animation_player==null or boat._oars.size()!=2 or boat._oars.has(null):
		push_error("Pier launch must retain both animated oars and their water contacts")
		quit(1)
		return
	boat.set_physics_process(false)
	boat.position=Vector3(550,.065,693)
	boat.rotation.y=PI/2
	var human:=PlayerController.new()
	human.is_puppet=true
	world.add_child(human)
	human.setup_as_puppet()
	world.player=human
	human.global_position=boat.global_position
	boat.occupant=1
	boat.passenger=null
	boat._sync_passenger()
	boat.rowing_time=.72
	if boat.animation_player!=null: boat.animation_player.seek(.72,true)
	human.update_rowing_pose(.72)
	await shot("bote-remando",boat.position+Vector3(-4.7,2.6,4.8),boat.position+Vector3(0,.75,0),52)
	boat.rowing_time=1.5
	human.update_rowing_pose(1.5)
	await shot("bote-remos-retorno",boat.position+Vector3(-4.7,2.6,4.8),boat.position+Vector3(0,.75,0),52)
	var fish: Dictionary=C.Landscape.fish_specs(C.LANDSCAPE_OFFSET,Callable(C.EastCoastDepth,"depth"))[20]
	await shot("peces-norte",fish.center+Vector3(1.5,1.8,2.3),fish.center,46)
	var swim_spot:=Vector3(524,C.WATER_Y-1.42,742)
	if world.get_sea_depth_at(swim_spot)>=1.2:
		var swimmer:=PlayerController.new()
		swimmer.is_puppet=true
		world.add_child(swimmer)
		swimmer.setup_as_puppet()
		swimmer.puppet_apply(swim_spot,-2.2,"motion/swim")
		swimmer.third_person_animation_player.seek(1.1,true)
		swimmer._update_puppet_ground_alignment(1.0)
		await shot("nadar",swim_spot+Vector3(-4.6,3.4,4.9),swim_spot+Vector3(0,.4,0),52)
		swimmer.free()
	# Swim exit: the same swimmer back on its feet in knee-deep water.
	var wade_z:=742.0
	var wade_x:=503.5+C.shore_shift(wade_z)
	var wader:=PlayerController.new()
	wader.is_puppet=true
	world.add_child(wader)
	wader.setup_as_puppet()
	wader.puppet_apply(Vector3(wade_x,0,wade_z),-2.2,"walk")
	wader.third_person_animation_player.seek(.4,true)
	wader._update_puppet_ground_alignment(1.0)
	await shot("nado-salida",Vector3(wade_x-4.2,1.8,wade_z+4.6),Vector3(wade_x,.55,wade_z),52)
	wader.free()
	# Settled moorings: the previously stranded boats now float in the shallows.
	var east2=world.east_boats.get("east2")
	if east2!=null:
		await shot("bote-amarre-sur",east2.mooring+Vector3(-7.5,4.2,5.8),east2.mooring+Vector3(.4,.3,0),55)
	var east5=world.east_boats.get("east5")
	if east5!=null:
		await shot("bote-amarre-norte",east5.mooring+Vector3(-7.5,4.2,5.8),east5.mooring+Vector3(.4,.3,0),55)
	# Rowing effects: oar splash + wake trail after real simulate ticks.
	var row4=world.east_boats.get("east4")
	if row4!=null:
		row4.occupant=1
		for i in 220:
			row4.accept_input(1,Vector2.UP)
			row4.simulate(.025)
		await shot("remada-estela",row4.position+Vector3(-6.8,3.4,5.6),row4.position+Vector3(.6,.35,0),55)
		row4.occupant=0
		row4.speed=0.0
		row4.position=row4.mooring
	world._scene_quitting=true
	world.queue_free()
	for i in 5: await process_frame
	quit()
