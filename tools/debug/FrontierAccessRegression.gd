extends "res://tools/debug/LinceRegression.gd"
## Walk through the actual entrances, not just a waist-high ray. Exercise
## the same solid kit at rotated sites and on the outer islands.

func run() -> void:
	var world := await generate_world()
	world.survivor_bot_mgr = null
	check_presentation(world,"frontier buildings")
	for vehicle in world.helicopters.values()+world.ground_vehicles.values():
		vehicle.set_physics_process(false)
	var actor := Walker.new()
	world.add_child(actor)
	world.player = actor
	actor.stats.set_process(false)
	actor.walk_speed = 5.0
	actor.collision_mask = 5
	actor.camera.make_current()
	await physics_frame
	var rooms := 0
	var lodges := 0
	var bays := 0
	for building in world.get_children():
		if not building is StaticBody3D:
			continue
		var depth := 0
		var label := str(building.name)
		if building.has_meta(&"war_bounds"):
			var room: AABB = building.get_meta(&"war_bounds")
			depth = ceili(-room.position.z+.3)
			lodges += int(building.has_node("CotLeft"))
		elif building.has_node("CotLeft"):
			depth = 4
			lodges += 1
		elif label.begins_with("FerreraBlock") or label == "Observatory":
			depth = 8
		elif label == "VegaTerminal":
			depth = 12
		elif label.begins_with("FerreraMill") or label.begins_with("Hangar"):
			depth = 10 if label.begins_with("FerreraMill") else 14
			_bay(world.ground_vehicles.senda_1,building.global_transform,depth,label)
			bays += 1
		else:
			continue
		_enter(actor,building,depth)
		rooms += 1
	var pump: WorldAction = world.world_actions_by_id.south_pump_tejeras
	actor.position = pump.position+Vector3(0,-.8,1.3)
	actor.rotation.y = 0
	actor.camera.position = Vector3.UP*1.6
	actor.camera.look_at(pump.position)
	actor.stats.thirst = 30
	check(actor._get_interaction_target()==pump,"Reach the plaza hand pump")
	await world.handle_world_action(pump,actor)
	world._tick_drink_hold(1.01)
	check(actor.stats.thirst==35 and not actor.stats.sick,"Drink clean water in Las Tejeras")
	actor.position += Vector3.BACK*5
	world._tick_drink_hold(1.01)
	var house: StaticBody3D = world.get_node("TejerasBotica")
	var cot: BedInteractable = house.get_node("CotLeft")
	cot.interact(actor)
	check(actor.is_sleeping_on_bed,"Rest in the pharmacy before the collapse")
	var health: float = actor.stats.health
	world.war_damage.wear("tejeras_botica",500)
	await physics_frame
	await physics_frame
	check(not actor.is_sleeping and actor.collision_mask==5 and not house.has_node("CotLeft")
		and actor.stats.health==health-46,"A falling roof wakes and hurts the sleeper once")
	_walk(actor,house.position,"Escape the destroyed pharmacy")
	_walk(actor,house.to_global(Vector3.FORWARD*11),"Leave through the ruined arcade")
	for i in Site.PADS.size():
		_bay(world.ground_vehicles.senda_1,Transform3D(Basis.IDENTITY,Site.pad(i)+Vector3.BACK*Site.HANGAR_Z),
			14,"Lince hangar %d"%(i+1))
		bays += 1
	for i in Site.PARKING.size():
		var truck: Truck = world.ground_vehicles["humvee_%d"%(i+1)]
		var centre := Site.ORIGIN+Vector3(Site.PARKING[i],0,Site.GARAGE.y)
		_bay(truck,Transform3D(Basis.IDENTITY,centre),10,truck.boat_id)
		bays += 1
	check(rooms==42 and lodges==20 and bays==16,"Missing buildings or vehicle approaches")
	print("FRONTIER rooms=",rooms," beds=",lodges*2," bays=",bays," failures=",failures)
	quit(int(failures>0))

func _walk(actor: Walker, to: Vector3, label: String) -> void:
	Input.action_press("move_forward")
	for i in 540:
		var d := actor.position-to
		if Vector2(d.x,d.z).length()<.22:
			break
		actor.rotation.y = atan2(d.x,d.z)
		actor._physics_process_impl(STEP)
	Input.action_release("move_forward")
	check(actor.position.distance_to(to)<.48 and not actor._is_swimming,
		"%s: stalled at %s on the way to %s"%[label,actor.position,to])

func _enter(actor: Walker, building: StaticBody3D, depth: int) -> void:
	var outside := building.to_global(Vector3(0,0,-depth-3))
	var inside := building.position
	if building.name=="VegaTerminal":
		inside = building.to_global(Vector3(0,0,depth+3))
	# The visible character is taller than the movement capsule.
	var top := Vector3.UP*2.85
	var ray := PhysicsRayQueryParameters3D.create(outside+top,inside+top,1)
	check(actor.get_world_3d().direct_space_state.intersect_ray(ray).is_empty(),"Headroom "+str(building.name))
	actor.position = outside+Vector3.UP*.045
	actor.velocity = Vector3.ZERO
	_walk(actor,inside,building.name)
	# Only the five Tejeras interiors have this three-item aisle layout.
	if building.has_meta(&"war_bounds"):
		var id: String = building.get_meta(&"war_site")
		var actions: Dictionary = building.get_parent().world_actions_by_id
		var aisle := building.to_local(actions[id+"_bottle"].position)
		aisle.x -= signf(aisle.x)*1.4
		_walk(actor,building.to_global(aisle),id)
		for kind in ["ration","bottle","matches"]:
			var pickup: WorldAction = actions[id+"_"+kind]
			actor.look_at(Vector3(pickup.position.x,actor.position.y,pickup.position.z))
			actor.camera.position = Vector3.UP*1.6
			actor.camera.look_at(pickup.position)
			check(actor._get_interaction_target()==pickup,"Target "+pickup.action_id+" from the aisle")
		_walk(actor,inside,building.name)
	if building.has_node("CotLeft"):
		for side in ["Left","Right"]:
			var bed: BedInteractable = building.get_node("Cot"+side)
			var aisle := building.to_global(Vector3(bed.position.x-signf(bed.position.x)*2.1,0,bed.position.z))
			_walk(actor,aisle,building.name)
			actor.camera.position = Vector3.UP*1.6
			actor.camera.look_at(bed.global_position)
			actor.stats.sleep = 10
			check(actor._get_interaction_target()==bed,"Reach "+str(bed.get_path()))
			actor._interact()
			actor._physics_process_impl(.1)
			check(actor.is_sleeping_on_bed and actor.stats.sleep>10 and actor.position.distance_to(bed.bed_position)<.02,
				"Sleep on "+str(bed.get_path()))
			actor.stop_sleep()
			check(actor.collision_mask==5,"Restore collision on waking")
			_walk(actor,inside,building.name)
	_walk(actor,outside,building.name)

func _bay(truck: Truck, bay: Transform3D, depth: int, label: String) -> void:
	# Reverse into the bay, then leave nose first, testing all four tyre
	# contacts and both the swept and the final hull at each step.
	var parked := truck.global_transform
	var start := bay.translated_local(Vector3(0,.02,-depth-6))
	truck.global_transform = start
	for speed in [-5.0,5.0]:
		for i in (depth+6)*4:
			if not truck._drive(speed,.05):
				check(false,"Blocked %s at %s"%[label,truck.position])
				truck.global_transform = parked
				return
		var target := bay.origin if speed<0 else start.origin
		check(truck.position.distance_to(target)<.12 and truck.health==truck.MAX_HEALTH,"Undamaged "+label)
		if speed<0 and truck.vehicle_kind=="humvee":
			check(truck.at_depot(),"Refuel in the motor pool: "+label)
	truck.global_transform = parked
