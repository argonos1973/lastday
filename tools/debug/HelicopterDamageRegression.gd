extends SceneTree
## Vehicle lifecycle and persistence with the production body and player seat.
const H = preload("res://scripts/RescueHelicopter.gd")
const Truck = preload("res://scripts/Humvee.gd")
const Fixture = preload("res://scripts/RowboatRegression.gd")
const PAD := Vector3(15, .02, 12)
const DOOR := PAD + Vector3(2.12, .03, -1.23)
var errors := 0

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	errors += int(not ok)

func snapshot(craft: H) -> Dictionary:
	return JSON.parse_string(JSON.stringify(craft.save_state()))

func settle(craft: H) -> void:
	for i in 600:
		if craft.landed:
			return
		craft.simulate(1.0/60)

func _run() -> void:
	var world := Fixture.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixture.TestNetwork.new()
	world.net.is_connected = false
	world.add_child(world.net)
	world._create_invisible_collision_box("Ground", Vector3(0,-1,0), Vector3(200,1,200))
	var pilot := Fixture.TestPlayer.new()
	world.player = pilot
	world.add_child(pilot)
	pilot.position = DOOR
	var heli := H.new()
	heli.position = PAD
	world.add_child(heli)
	world.rescue_helicopter = heli
	heli.set_physics_process(false)
	await physics_frame
	var legacy := {"pos":[PAD.x,PAD.y,PAD.z],"yaw":0.0}
	check(heli.try_board(1),"Pilot starts the fuel exhaustion exercise")
	heli.accept_input(1,Vector4(0,0,0,1))
	for i in 245:
		heli.simulate(1.0/60)
	check(heli.position.y>10 and heli.fuel<heli.fuel_capacity and not heli.service(1,"fuel"),
		"Takeoff burns fuel and locks the tank")
	heli.fuel = .001
	settle(heli)
	check(heli.landed and heli.health==H.MAX_HEALTH and heli.fuel==0 and heli.position.distance_to(PAD)<.03,
		"Out of fuel: autorotate to dry level ground despite held collective")
	var can := heli.reserve
	check(heli.service(1,"fuel") and not heli.service(1,"fuel") and heli.fuel==can and heli.reserve==0,
		"Away from service pads the jerrycan is finite")
	var empty_can := snapshot(heli)
	heli.try_exit(1)
	heli.restore_state(legacy)
	heli.restore_state(empty_can)
	check(heli.reserve==0 and heli.fuel==can,"A restart does not manufacture emergency fuel")
	heli.restore_state(legacy)
	pilot.position = DOOR
	for invalid in [0.0, -1.0, NAN, INF]:
		check(not heli.apply_hull_damage(invalid,2) and heli.health == H.MAX_HEALTH, "Ignored invalid damage %s" % invalid)
	check(heli.apply_hull_damage(200, 2) and heli.apply_hull_damage(250, 901)
		and heli.health == 150 and heli._damage_fx._stage == 2, "Unoccupied aircraft receives cumulative damage")
	var damaged := snapshot(heli)
	heli.restore_state(legacy)
	check(heli.health == H.MAX_HEALTH and not heli.destroyed, "Old saves default to intact")
	heli.restore_state(damaged)
	check(heli.health == 150 and heli.try_board(1), "Partial damage survives saving, aircraft remains usable")
	check(heli.apply_hull_damage(150,902) and heli.destroyed and heli.landed and not heli.occupant
		and not is_instance_valid(pilot.rowing_boat), "Exact remaining damage on the pad ends piloting")
	check(not heli.can_board_from(pilot.position) and not heli.try_board(1) and not heli.apply_hull_damage(1,2),
		"Wreck cannot be started or destroyed twice")
	await physics_frame
	check(heli._rotor_disc.disabled and heli.collision_layer == 1, "Wreck stays solid without the flight disc")
	heli.restore_state(legacy)
	await physics_frame
	pilot.position = DOOR
	check(not heli._rotor_disc.disabled and heli.try_board(1), "Restoring live aircraft restores flight collision")
	heli.landed = false
	heli.position = Vector3(20,40,-20)
	heli.velocity = Vector3(5,2,1)
	heli.rpm = 1
	heli.apply_hull_damage(600,2)
	var flash := heli._damage_fx._burst
	var ignition := flash.global_position
	heli.simulate(.2)
	check(heli.destroyed and not heli.landed and heli.position.y < 40, "No hover after loss of power")
	check(flash.global_position.is_equal_approx(ignition) and flash.has_node("Fuel") and flash.has_node("Fragments")
		and not flash.has_node("Dust"),"Blast and fragments stay at the impact while the aircraft falls")
	var falling := snapshot(heli)
	var site := heli.position
	heli.release_disconnected_peer(1)
	check(not heli.occupant and not heli.landed and heli.position == site and pilot.position == DOOR,
		"Disconnect during descent leaves the wreck in the air, releasing only the pilot")
	settle(heli)
	check(heli.landed and heli.position.y < .1 and heli.position.z < -15, "Wreck settles away from the pad without the pilot")
	heli.restore_state(falling)
	check(heli.destroyed and not heli.landed and heli.position.is_equal_approx(site), "Reload resumes a fall without a pilot")
	settle(heli)
	var wreck := snapshot(heli)
	site = heli.position
	heli.restore_state(legacy)
	heli.restore_state(wreck)
	check(heli.destroyed and heli.landed and heli.position.is_equal_approx(site)
		and not is_instance_valid(heli._damage_fx._burst), "Saved wreck stays disabled at the crash site, without a new flash")
	heli.restore_state(legacy)
	pilot.position = DOOR
	check(heli.try_board(1), "Pilot starts over-water scenario")
	heli.position = Vector3(1250, 22, 650)
	heli.landed = false
	heli.apply_hull_damage(600,2)
	settle(heli)
	check(heli.landed and not heli.occupant and heli.position.y < .3
		and pilot.position.x > 1240 and pilot.position.y > 0 and pilot.position.y < 1
		and not is_instance_valid(pilot.rowing_boat), "Crash over open water returns the pilot to the water surface")
	# Manual simulation advanced hundreds of ticks in one frame. Allow the
	# independently timed sound and flash to expire before destroying the world.
	await create_timer(H.DamageFX.WRECK_DURATION+.25).timeout
	check(not is_instance_valid(heli._damage_fx._burst), "One-shot destruction effects are released")
	await _blast(world)
	world._scene_quitting = true
	world.queue_free()
	await create_timer(.2).timeout
	print("HelicopterDamageRegression errors=", errors)
	quit(1 if errors else 0)

func _blast(world: Node) -> void:
	var gun := preload("res://scripts/Apache.gd").new()
	gun.position = Vector3(0,10,-45)
	world.add_child(gun)
	gun.set_physics_process(false)
	for i in 4:
		var truck := Truck.new()
		world._register_vehicle(truck,world.ground_vehicles,"test%d"%i,Vector3(i*4.1,0,0),0)
		truck.set_physics_process(false)
	var direct = world.ground_vehicles.test0
	var near = world.ground_vehicles.test1
	var far = world.ground_vehicles.test2
	var outside = world.ground_vehicles.test3
	# The temporary flight tree collider is parented to the vehicle which
	# streamed it, even though the actual tree can be 20 m away.
	var tree := Vector3(0,0,-18)
	H.Trees.register_extra(world,tree,H.Trees.PINE,8)
	direct._trees.refresh(world,direct.position)
	# physics_frame precedes the solver. Let the new fleet enter broadphase.
	await physics_frame
	await physics_frame
	var canopy: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(
		PhysicsRayQueryParameters3D.create(tree+Vector3.UP*10,tree,H.FLIGHT_MASK))
	if not canopy.is_empty():
		gun._contact(canopy.collider,canopy.position,27,canopy.normal,1,world.player)
	check(canopy.get("collider")==direct._trees and direct.health==H.MAX_HEALTH,
		"A shell striking a streamed tree cannot damage its distant owner")
	var sight := PhysicsRayQueryParameters3D.create(near.hull_center(),outside.hull_center(),H.FLIGHT_MASK,[near.get_rid()])
	sight.hit_from_inside = true
	var stop: Dictionary = world.get_world_3d().direct_space_state.intersect_ray(sight)
	check(stop.get("collider")==far,"A parked vehicle stands across the blast line")
	gun._contact(direct,Vector3(1.15,.9,1.96)*Truck.UNIT,1,Vector3.RIGHT,1,world.player)
	check(direct.health==480 and near.health<600 and far.health==600,
		"One direct hit, weaker splash on a neighbour, none outside the shell radius")
	check(near.apply_hull_damage(near.health-10,1) and near.health==10,"Weaken the second hull")
	check(direct.apply_hull_damage(480,1) and direct.destroyed,"Destroy the first hull")
	print("BLAST chain: ",[direct.health,near.health,far.health,outside.health])
	check(near.destroyed and far.health<600 and outside.health==600,
		"Secondary vehicle destruction propagates once and the next hull provides cover")
	var saved := snapshot(direct)
	var hp: float = far.health
	direct.restore_state(saved)
	check(not direct.apply_hull_damage(600,1) and hp==far.health,
		"Neither a saved wreck nor shooting it again repeats its explosion")
	# Drive into the rear bumper twice with the other vehicle unoccupied.
	far.position = outside.position + Vector3.BACK * (4.91*Truck.UNIT+.24)
	await physics_frame
	var before: float = outside.health
	far._drive(12.0,1.0/30)
	var struck: float = outside.health
	far._drive(12.0,1.0/30)
	check(struck < before and outside.health == struck, "A rebound is not a second collision")
	for i in 60:
		far.simulate(1.0/60)
		outside._physics_process(1.0/60)
	far._drive(12.0,1.0/30)
	check(outside.health < struck and not outside.occupant, "A parked vehicle takes damage again after a separate impact")
