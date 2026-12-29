extends "res://tools/debug/ServerWorldRegression.gd"
## Drive on the actual riverbed, including a shallow crossing that is not a road.
const Truck = preload("res://scripts/Humvee.gd")
const Civil = preload("res://scripts/CivilVehicle.gd")
const Jeep = preload("res://scripts/Willys.gd")
const DT := 1.0/60.0

func run() -> void:
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	world.net.is_dedicated_server = true
	world.net.is_host = true
	root.add_child(world)
	current_scene = world
	world._road_segments = world._generate_road_segments()
	world._pass_reaches = world.RiverCourse.west_pass(world._default_river_segments())
	world.river_segments_data = world._default_river_segments()+world._pass_reaches
	world._create_river_ground(false)
	world.north_terrain = load(world.NorthTerrain.FILE)
	world.north_terrain.install_floor(world)
	await physics_frame
	await physics_frame
	for crossing: Vector2 in [Vector2(9,385),Vector2(-466,-39),Vector2(-110,-639),Vector2(-36,391)]:
		var site := Vector3(crossing.x,0,crossing.y)
		var deep := site.x == -36
		if site.x == -110:
			check(not world._is_on_road(site),"Cima shallows must exercise a non-road crossing")
		check(world.get_river_depth_at(site) > (1.0 if deep else .22),"Wet test channel at "+str(site))
		for direction in [-1,1]:
			for car: Truck in [Truck.new(),Civil.new(),Civil.new(true),Jeep.new()]:
				await _cross(world,car,site,direction,deep)
	check_presentation(world,"fords")
	print("VEHICLE_FORDS failures=",failures)
	quit(int(failures>0))

func _cross(world: World, car: Truck, site: Vector3, direction: int, deep: bool) -> void:
	var start := site-Vector3.BACK*direction*14
	start.y = world._get_exact_ground_y(start.x,start.z)
	world._register_vehicle(car,world.ground_vehicles,car.vehicle_kind,start,0 if direction<0 else PI)
	car.set_physics_process(false)
	car.occupant = 1
	await physics_frame
	var wet := false
	var speed_in_water := INF
	var stopped := false
	var peak := 0.0
	car.accept_input(1,Vector4(.4,0,0,0))
	for i in 900:
		car.simulate(DT)
		var distance := (car.position.z-site.z)*direction
		if car._wading:
			wet = true
			if absf(distance) < 1.0:
				speed_in_water = minf(speed_in_water,car.velocity.length())
			for wheel: Vector3 in car._contacts:
				var at := car.to_global(wheel*Truck.UNIT)
				if world.get_river_depth_at(at)>0:
					peak = maxf(peak,world.get_river_surface_y_at(at)-world._get_exact_ground_y(at.x,at.z))
		if distance>12:
			break
		if i>10 and car.landed and not stopped:
			stopped = true
			if not deep:
				break
			check(distance < -2 and car._too_deep,"Stop at deep water and warn the driver: "+car.vehicle_kind)
			car.accept_input(1,Vector4(-1,0,0,0))
		if stopped and distance < -11:
			break
	var finish := (car.position.z-site.z)*direction
	var label := "%s at %s dir=%d end=%.2f depth=%.2f" % [car.vehicle_kind,site,direction,finish,peak]
	check(car.health==car.MAX_HEALTH and peak<=Truck.WADING_DEPTH+.005,label+": no damage or submerged wheels")
	if deep:
		check(stopped and finish < -11 and car.gearbox.gear==-1,label+": reverse onto the dry bank")
	else:
		check(wet and speed_in_water > 1 and speed_in_water <= Truck.WADING_SPEED+.001
			and peak>.22 and not stopped and finish>12 and not car._wading
			and car.velocity.length()>Truck.WADING_SPEED,label+": slow in water, accelerate on the far bank")
	print("FORD ",label)
	world.ground_vehicles.erase(car.boat_id)
	car.free()
