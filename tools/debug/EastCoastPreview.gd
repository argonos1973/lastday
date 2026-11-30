extends SceneTree
## No-HUD gallery using production meshes, physics, water, forest and loot.
const C=preload("res://scripts/EastCoast.gd")
const Fixture=preload("res://tools/debug/EastCoastRegression.gd")
var camera: Camera3D
func _initialize() -> void: call_deferred("run")
func shot(label_: String, position: Vector3, target: Vector3, fov:=62.0) -> void:
	camera.position=position
	camera.fov=fov
	camera.look_at(target)
	for i in 30: await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://outputs/coast/preview-"+label_+".png")
	print("PREVIEW ",label_," draws=",Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		" triangles=",Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME))
func run() -> void:
	root.size=Vector2i(1280,720)
	var world:=Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene=world
	world.net=Fixture.Fixtures.TestNetwork.new()
	world.add_child(world.net)
	world.net.is_connected=false
	world._create_environment()
	world._create_invisible_collision_box("Mainland",Vector3(0,-.1,200),Vector3(1000,.2,1400))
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
	world._load_forest_tree_pack()
	var trees:=C.Landscape.preview_forest(world._forest_tree_meshes,true)
	trees.position=C.LANDSCAPE_OFFSET
	world.add_child(trees)
	camera=Camera3D.new()
	camera.far=2400
	world.add_child(camera)
	camera.make_current()
	var door=world.get_node("litoral_07_door")
	door.set_open(true,false)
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
	var wave_x:=503.0+C.shore_shift(200.0)
	await shot("olas",Vector3(wave_x+9,1.9,wave_z-13),Vector3(wave_x-1,.12,wave_z+4),58)
	await shot("olas-aerea",Vector3(wave_x+26,17,wave_z-30),Vector3(wave_x,0,wave_z+10),60)
	var beach_row=world.east_boats.get("east3")
	if beach_row!=null:
		await shot("bote-playa",beach_row.position+Vector3(-5.6,2.7,5.4),beach_row.position+Vector3(0,.45,0),52)
	var east4=world.east_boats.get("east4")
	if east4!=null:
		await shot("botes-costa",east4.position+Vector3(38,26,2),east4.position+Vector3(-6,0,0),58)
	await shot("isla-norte",C.NORTH_ISLAND+Vector3(-140,60,150),C.NORTH_ISLAND+Vector3.UP*5,58)
	var tool_p:=Vector3(807,4.2,696)
	await shot("herramientas",tool_p+Vector3(1.15,.95,1.25),tool_p+Vector3(0,.32,0),40)
	var fruit_t:=C.NORTH_ISLAND+Vector3(6,0,34)
	fruit_t.y=C.Landscape.height_at(fruit_t,C.LANDSCAPE_OFFSET)
	await shot("frutales",fruit_t+Vector3(8,4.6,9),fruit_t+Vector3(0,2.6,0),52)
	await shot("deposito",C.Military.DEPOT.pos+Vector3(.3,1.55,-4.35),C.Military.DEPOT.pos+Vector3(.3,.35,2.3),64)
	await shot("islas-aerea",C.CAY+Vector3(-160,60,140),C.CAY+Vector3.UP*7)
	await shot("base-militar",C.CAY+Vector3(-72,30,66),C.CAY+Vector3.UP*4,58)
	await shot("campamento",C.SALT_ISLAND+Vector3(2,23,48),C.SALT_ISLAND+Vector3.UP*3,58)
	var tents:=C.Military.tents()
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
	if boat.animation_player!=null: boat.animation_player.seek(.72,true)
	human.update_rowing_pose(.72)
	await shot("bote-remando",boat.position+Vector3(-4.7,2.6,4.8),boat.position+Vector3(0,.75,0),52)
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
	world._scene_quitting=true
	world.queue_free()
	for i in 5: await process_frame
	quit()
