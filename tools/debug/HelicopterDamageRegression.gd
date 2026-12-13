extends SceneTree
## Vehicle lifecycle and persistence with the production body and player seat.
const H = preload("res://scripts/RescueHelicopter.gd")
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
	heli.simulate(.2)
	check(heli.destroyed and not heli.landed and heli.position.y < 40, "No hover after loss of power")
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
	await create_timer(1.35).timeout
	check(not is_instance_valid(heli._damage_fx._burst), "One-shot destruction effects are released")
	world._scene_quitting = true
	world.queue_free()
	await create_timer(.2).timeout
	print("HelicopterDamageRegression errors=", errors)
	quit(1 if errors else 0)
