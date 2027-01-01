extends "res://tools/debug/ServerWorldRegression.gd"
## A flat test strip, real four-wheel support and the same input as a remote driver.

const Truck = preload("res://scripts/Humvee.gd")
const Civil = preload("res://scripts/CivilVehicle.gd")
const Jeep = preload("res://scripts/Willys.gd")
const START := Vector3(-64,2,210)
const AVENUE := START+Vector3.RIGHT*30
const TREE := AVENUE+Vector3.FORWARD*28
const STEP := 1.0/60

func run() -> void:
	_four_wheel_drive()
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	world.net.is_host = true
	world.net.is_dedicated_server = true
	root.add_child(world)
	current_scene = world
	world._create_invisible_collision_box("TestTrack",Vector3(-64,1,-65),Vector3(90,1,780))
	# No pedestrian cells here. An aircraft is streaming both crowns over
	# the road while each car must still find the solid tree up ahead.
	var flight := Truck.Trees.new()
	world.add_child(flight)
	for side in [-1,1]:
		Truck.Trees.register_extra(world,AVENUE+Vector3(side*2.1,0,-10),Truck.Trees.FOREST,1.2)
	Truck.Trees.register_extra(world,TREE,Truck.Trees.PINE,10)
	flight.refresh(world,AVENUE+Vector3.FORWARD*12)
	await physics_frame
	for car: Truck in [Truck.new(),Civil.new(),Civil.new(true),Jeep.new()]:
		world._register_vehicle(car,world.ground_vehicles,car.vehicle_kind,START,0)
		car.set_physics_process(false)
		car.occupant = 1
		await physics_frame
		_measure(car)
		_shifts(car)
		_drift(car)
		_avenue(car)
		await _pinned(car)
		world.ground_vehicles.erase(car.vehicle_kind)
		car.free()
	check_presentation(world,"driving")
	print("DRIVING failures=",failures)
	quit(int(failures>0))

func _avenue(car: Truck) -> void:
	var label := car.vehicle_kind+": "
	car.occupant = 0
	car.restore_state({"pos":[AVENUE.x,AVENUE.y,AVENUE.z]})
	car.occupant = 1
	check(not car.road_blocked(car.transform,Vector3.FORWARD*16,false),label+"bot can see past branches")
	for i in 480:
		_pedal(car,1,1)
		if i>30 and car.landed:
			break
	var impact := car.position
	var hp := car.health
	check(car.landed and impact.z>TREE.z and impact.z<TREE.z+5 and hp<car.MAX_HEALTH,
		label+"cross the canopy, stop and take damage at the trunk")
	_pedal(car,-1,170)
	check(car.position.z>impact.z+2 and car.health==hp,label+"reverse away without another impact")
	car.world._remove_felled_tree_collision(TREE)
	_pedal(car,1,320)
	check(car.position.z<TREE.z-5 and car.health==hp,label+"drive through after felling the tree")
	car.world._restore_felled_tree_collision(TREE)

func _pinned(car: Truck) -> void:
	# A tyre or wing already overlaps a newly streamed trunk. Even the
	# first millimetre of motion used to fail in both gears.
	var reach := car._half_size.x*car.UNIT+.15
	var wing := 0.0
	for panel in car._pedestrians.panels:
		wing = maxf(wing,panel.end.x)
	var foot_trunk: StaticBody3D
	for direction: int in [1,-1]:
		if direction<0:
			foot_trunk = car.world._create_tree_collision("WalkingTrunk",TREE)
		var start := TREE+Vector3(reach*direction,.02,-car._contacts[0].z*car.UNIT)
		car.occupant = 0
		car.restore_state({"pos":[start.x,start.y,start.z]})
		car.occupant = 1
		car._trees.refresh(car.world,start)
		await physics_frame
		var label := "%s side %d"%[car.vehicle_kind,direction]
		check(car.road_blocked(car.global_transform,Vector3.FORWARD*.001),"Contact at wheel: "+label)
		var barrier: StaticBody3D = car.world._create_invisible_collision_box("NoShoulder",
			start+Vector3.RIGHT*direction*(wing+.075),Vector3(.12,2.5,12))
		await physics_frame
		_pedal(car,direction,75)
		check(car.position.distance_to(start)<.005,"No push through a wall: "+label)
		barrier.free()
		await physics_frame
		_pedal(car,direction,210)
		check((start.z-car.position.z)*direction>5 and (car.position.x-start.x)*direction>0
			and absf(start.x-car.position.x)<.25 and car.health==car.MAX_HEALTH,
			"Ease off the trunk without damage or clipping: "+label+" "+str(car.position-start))
	foot_trunk.free()

func _four_wheel_drive() -> void:
	for gear in [1,-1]:
		var speeds := []
		for grip in [Vector4.ONE,Vector4(1,1,0,0),Vector4(0,0,1,1),Vector4(1,0,0,1),Vector4.ZERO]:
			var box := Truck.Transmission.new(20,2)
			box.wheel_grip = grip
			box.gear = gear
			var speed := 0.0
			for tick in 60:
				speed = box.advance(speed,gear,false,true,STEP)
			speeds.append(speed*gear)
		check(speeds[0]>speeds[1] and speeds[1]>.5 and speeds[1]==speeds[2]
			and speeds[2]==speeds[3] and speeds[4]==0,
			"Either axle or two opposite wheels can pull the car, but not four slipping tyres: "+str(speeds))

func _pedal(car: Truck, amount: float, ticks: int, brake := false) -> void:
	car.accept_input(1,Vector4(amount,0,0,int(brake)))
	for i in ticks:
		car.simulate(STEP)

func _drift(car: Truck) -> void:
	var id := car.vehicle_kind
	var parked := car.save_state()
	for side: int in [-1,1]:
		car.occupant = 0
		car.restore_state(parked)
		car.occupant = 1
		car.accept_input(1,Vector4(1,side,1,0))
		for tick in 20:
			car.simulate(STEP)
		check(car.landed and car.handbrake and car.velocity.is_zero_approx(),"Handbrake holds at rest "+id)
		for tick in 600:
			_pedal(car,1,1)
			if car.velocity.length() >= 12: break
		car.accept_input(1,Vector4(1,side,0,0))
		for tick in 15:
			car.simulate(STEP)
		var start := car.velocity.length()
		check(start>11 and absf(car.velocity.dot(car.global_basis.x))<.001,"Corner with grip "+id)
		car.accept_input(1,Vector4(1,side,1,0))
		for tick in 33:
			car.simulate(STEP)
		var speed := car.velocity.length()
		var slide := car.velocity.dot(car.global_basis.x)*side
		print("DRIFT ",id," turn=",side," speed=",speed," lateral=",slide)
		check(car.handbrake and speed<start and speed>8 and slide>2.5 and not car.landed,
			"Rear lock slows and slides outwards "+id)
		car.accept_input(1,Vector4(0,-side,0,0))
		car.simulate(STEP)
		check(not car.handbrake and car.velocity.dot(car.global_basis.x)*side>1,
			"Releasing does not snap the velocity to the bonnet "+id)
		for tick in 32:
			car.simulate(STEP)
		check(absf(car.velocity.dot(car.global_basis.x))<.01 and car.velocity.length()>6,
			"Counter-steer recovers traction without stopping "+id)
		car.accept_input(1,Vector4(0,side,1,0))
		for tick in 8:
			car.simulate(STEP)
		car._input_age = car.INPUT_TIMEOUT+1
		for tick in 100:
			car.simulate(STEP)
		check(car.landed and not car.handbrake and car.health==car.MAX_HEALTH,"Lost controls stop safely "+id)

func _measure(car: Truck) -> void:
	var origin := car.position
	_pedal(car,1,15)
	_pedal(car,0,60)
	var tap := car.position.distance_to(origin)
	var start := car.position
	_pedal(car,1,60)
	var one := car.velocity.length()*3.6
	_pedal(car,1,120)
	var three := car.velocity.length()*3.6
	var span := start.distance_to(car.position)
	var ratios := {}
	for i in 60*21:
		_pedal(car,1,1)
		ratios[car.gearbox.gear] = true
	check(ratios.keys()==[2,3,4,5],"Successive automatic shifts "+car.vehicle_kind)
	var top := car.velocity.length()
	var stop := car.position
	_pedal(car,0,240,true)
	print("DRIVE %s tap=%.2fm first=%.1fkm/h 3s=%.1fkm/h distance=%.2fm top=%.1fkm/h brake=%.2fm" % [
		car.vehicle_kind,tap,one,three,span,top*3.6,car.position.distance_to(stop)])
	check(tap>0 and tap<.25 and one>2 and one<8 and three>10 and three<23,
		"Fine control from rest: "+car.vehicle_kind)
	check(absf(top-car.gearbox.top_speed)<.1 and car.landed and car.health==car.MAX_HEALTH
		and car.gearbox.gear==1 and car.position.distance_to(stop)<39,
		"Cruise and stop: "+car.vehicle_kind)

func _shifts(car: Truck) -> void:
	var id := car.vehicle_kind
	_pedal(car,1,100)
	_pedal(car,-1,30)
	check(car.landed,"Opposite pedal brakes without reversing "+id)
	_pedal(car,-1,240)
	check(car.velocity.dot(car.global_basis.z)>3 and car.velocity.length()<3.7
		and car.gearbox.gear==-1,"Limited reverse "+id)
	_pedal(car,1,120,true)
	check(car.landed and not car.shift(2,0) and not car.shift(1,3),"Brake priority and driver only "+id)
	check(car.shift(1,0) and car.gearbox.manual and car.shift(1,1),"Manual R to N "+id)
	_pedal(car,1,45)
	check(car.landed and car.gearbox.gear==0 and car.rpm>.8,"No drive in neutral "+id)
	check(car.shift(1,1),"Select first "+id)
	_pedal(car,1,240)
	var first := car.velocity.length()
	check(first>3 and first<5 and car.rpm>.9 and not car.shift(1,-1),"Hold first at the limiter "+id)
	check(car.shift(1,1),"Select second "+id)
	_pedal(car,1,24)
	check(car.rpm<.8 and car.velocity.length()<first+.5,"Clutch interrupts drive and revs drop "+id)
	_pedal(car,1,210)
	check(car.velocity.length()>first*1.6 and not car.shift(1,-1),"Reject over-revving downshift "+id)
	_pedal(car,0,90,true)
	check(car.landed and car.shift(1,-1) and car.shift(1,0) and not car.gearbox.manual,"Resume automatic "+id)
