extends "res://tools/debug/LinceClientRegression.gd"
## Headless: authoritative collision and save data only. With a renderer,
## inspect each actual shell after the initial fuel explosion has expired.
const PAD := Vector3(9,.02,461)
const Damage = preload("res://scripts/WarDamage.gd")
var camera: Camera3D

func run() -> void:
	var dedicated := DisplayServer.get_name()=="headless"
	output = _preview_output()
	if not output.is_empty():
		DirAccess.make_dir_recursive_absolute(output)
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	world.net.is_host = true
	world.net.is_dedicated_server = dedicated
	root.add_child(world)
	current_scene = world
	world.war_damage = Damage.new()
	world.add_child(world.war_damage)
	if not dedicated:
		world._create_environment()
		world._create_day_night()
		world.day_cycle.set_process(false)
		world._road_segments = world._generate_road_segments()
		world.river_segments_data = world._default_river_segments()
		world._create_river_ground(true)
		world._create_leafy_floor_ground()
		await physics_frame
		world._create_road()
		camera = Camera3D.new()
		world.add_child(camera)
		camera.make_current()
	for vehicle: World.Helicopter in [Truck.new(),world.Helicopter.new(),Attack.new(),world.Willys.new(),
			CivilCar.new(),CivilCar.new(true),world.Cessna.new()]:
		var tag := vehicle.vehicle_kind
		var fleet := world.ground_vehicles if vehicle.road_vehicle else world.helicopters
		world._register_vehicle(vehicle,fleet,tag,PAD,.08)
		vehicle.set_physics_process(false)
		await physics_frame
		vehicle.searchlight = true
		if vehicle.road_vehicle:
			vehicle.headlights = true
		var live: Dictionary = JSON.parse_string(JSON.stringify(vehicle.save_state()))
		if not dedicated:
			_view(vehicle)
			await _frame(tag+"_before")
		check(vehicle._glazing!=null and vehicle._glazing.collision_layer==WindowGlass.LAYER,"Glazing "+tag)
		check(vehicle.apply_hull_damage(vehicle.health,901) and vehicle.destroyed and not vehicle.try_board(1) \
			and not vehicle.searchlight and (not vehicle.road_vehicle or not vehicle.headlights),"Disabled "+tag)
		check(vehicle._glazing.collision_layer==0 and vehicle.collision_layer==1,"Hull without glass "+tag)
		var dead: Dictionary = JSON.parse_string(JSON.stringify(vehicle.save_state()))
		if dedicated:
			check(vehicle._visual==null and vehicle._damage_fx==null and vehicle._searchlight_mount==null and \
				not ResourceLoader.has_cached("res://assets/models/props/wreck_%s.glb"%tag),"No presentation "+tag)
		else:
			var fx := vehicle._damage_fx
			check(is_instance_valid(fx._burst) and not vehicle._visual.is_visible_in_tree(),"Fresh ignition "+tag)
			await create_timer(fx.WRECK_DURATION+.14).timeout
			check(not is_instance_valid(fx._burst) and fx._smoke.emitting and fx._wreck.is_visible_in_tree(),
				"Smoke and wreck outlast the flash "+tag)
			await _frame(tag+"_burn")
			var hot := _hot_pixels()
			print("WRECK ",tag," pixels=",hot)
			check(hot>150,"Fire is visible on the actual shell "+tag)
			if not output.is_empty():
				_view(vehicle,true)
				await _frame(tag+"_rear")
		vehicle.restore_state(live)
		await process_frame
		check(not vehicle.destroyed and vehicle.searchlight==(tag in ["rescue","humvee"]) and \
			vehicle._glazing.collision_layer==WindowGlass.LAYER and (dedicated or vehicle._visual.is_visible_in_tree()),
			"Restore working hull and correct lamps "+tag)
		vehicle.restore_state(dead)
		check(vehicle.destroyed and not vehicle.searchlight and vehicle._glazing.collision_layer==0,"Reload wreck "+tag)
		if not dedicated:
			var fx := vehicle._damage_fx
			check(not is_instance_valid(fx._burst) and fx._glow.is_visible_in_tree() and not vehicle._visual.visible,
				"Reload site without replaying explosion "+tag)
			if not output.is_empty():
				world.day_cycle.time_of_day = 22.
				world.day_cycle._update_lighting()
				await _frame(tag+"_night")
		fleet.erase(tag)
		vehicle.free()
	if dedicated:
		check_presentation(world,"wrecks")
	world.free()
	await process_frame
	print("WRECK_ERRORS=",failures)
	quit(int(failures>0))

func _view(vehicle: World.Helicopter, rear := false) -> void:
	var size := float({"jeep":.77,"apache":2.38,"rescue":1.43,"cessna":1.55}.get(vehicle.vehicle_kind,1.08))
	vehicle.world.day_cycle.time_of_day = 13.5
	vehicle.world.day_cycle._update_lighting()
	camera.fov = 33
	camera.position = vehicle.to_global((Vector3(8.2,4.6,6.1) if rear else Vector3(-8,3.6,-6.5))*size)
	camera.look_at(vehicle.to_global(Vector3(0,1.76*size,0 if vehicle.road_vehicle else 1.1*size)))

func _hot_pixels() -> int:
	var image := root.get_texture().get_image()
	image.resize(480,270,Image.INTERPOLATE_BILINEAR)
	var hot := 0
	for y in range(30,217):
		for x in range(70,410):
			var pixel := image.get_pixel(x,y)
			if pixel.r>.84 and pixel.g>.24 and pixel.r>pixel.b*1.5:
				hot += 1
	return hot
