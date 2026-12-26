extends SceneTree
## Passenger, persistence and autopilot regression for the military helicopter.
## --headless for simulation. Crew ids 2-6 are emulated remote survivors.
const Fixture = preload("res://tools/debug/EastCoastRegression.gd")
const C = preload("res://scripts/EastCoast.gd")
const H = preload("res://scripts/RescueHelicopter.gd")
const Apache = preload("res://scripts/Apache.gd")
const Sailing = preload("res://tools/debug/SailboatRegression.gd")
const DT := 1.0/60.0
const PAD := C.Military.HELIPAD
var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, message: String) -> void:
	print("PASS " if ok else "FAIL ", message)
	errors += int(not ok)

func move(heli: H, seconds: float, axes: Vector4) -> void:
	heli._controls = axes
	for i in roundi(seconds / DT):
		heli.simulate(DT)

func check_reconnect(berth: Dictionary) -> int:
	var world := Sailing.PersistentWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Sailing.SailNetwork.new()
	world.add_child(world.net)
	world.net.players.clear()
	var ids := [H.BOAT_ID, H.SUMMIT_ID, H.CITY_ID]
	for i in ids.size():
		var id: String = ids[i]
		world._spawn_helicopter(id, PAD + Vector3.LEFT * 50 * i, .25 * i)
		var seat := berth.duplicate()
		seat.boat_id = id
		world._server_saved_players["passenger-" + id] = {"sailboat": seat, "health": 81.0, "inventory": []}
	world._spawn_helicopter("apache_1",PAD+Vector3.RIGHT*50,0)
	var apache: H = world.helicopters.apache_1
	for seat in range(-1,4):
		world._server_saved_players["tandem%d"%seat] = {"inventory":[], "pos":[0,156,0],
			"sailboat":{"boat_id":"apache_1","seat":seat,"return":[12,.05,8]}}
	world._restore_saved_sailors()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(world._collect_server_players()))
	check(apache.occupant < -1 and apache._crew_count()==1 and saved.tandem0.sailboat.seat==0
		and saved["tandem-1"].sailboat.seat==-1, "Only pilot and copilot are restored aboard the Apache")
	for seat in range(1,4):
		var cid := "tandem%d"%seat
		check(not world.proxy_by_client_id.has(cid) and world._entry_position(world._server_saved_players[cid]).is_equal_approx(Vector3(12,.05,8)),
			"Former transport berth %d returns to ground, not an in-flight position"%seat)
	await physics_frame
	await physics_frame
	var old_id := int(apache.crew[0])
	check(apache.occupant==0 and old_id < -1, "A disconnected pilot releases the controls but not the copilot's place")
	world.net.players.erase(old_id)
	world.net.players[78] = {"client_id":"tandem0","pos":Vector3.ZERO}
	check(world._match_proxy_to_client(78,"tandem0") and apache.crew==[78] and not apache.carries(old_id),
		"Reconnecting Apache copilot reclaims the front seat once")
	for peer in [79,80]:
		world.net.players[peer] = {"pos":apache.to_global(Apache.Base.APACHE_DOOR),"last_seen":Time.get_ticks_msec()}
	check(apache.try_board(79) and not apache.try_board(80) and not apache.restore_rider(80,saved.tandem0.sailboat),
		"A new pilot can board, but a third rider cannot take the restored copilot's place")
	for i in ids.size():
		var heli: H = world.helicopters[ids[i]]
		var cid := "passenger-" + heli.boat_id
		var proxy: Node3D = world.proxy_by_client_id.get(cid)
		if not is_instance_valid(proxy):
			check(false, "Restart recreates the passenger's persistent body on " + heli.boat_id)
			continue
		var offline_id := int(proxy.get_meta("peer_id"))
		check(offline_id < -1 and saved[cid].sailboat.get("seat", -1) == berth.seat
			and saved[cid].sailboat.boat_id == heli.boat_id and world.piloted_aircraft(offline_id) == heli,
			"A second server save preserves the offline passenger's seat on " + heli.boat_id)
		heli.position += Vector3(20, 30, 10)
		heli._sync_riders()
		world.net.players.erase(offline_id)
		var peer := 71 + i
		world.net.players[peer] = {"client_id": cid, "pos": Vector3.ZERO}
		check(world._match_proxy_to_client(peer, cid) and world.server_proxies[peer] == proxy
			and heli.crew[int(berth.seat)] == peer and not heli.carries(offline_id),
			"Reconnect rebinds the offline passenger without duplication on " + heli.boat_id)
		await process_frame
		check(world.restored_positions.has(peer) and world.restored_positions[peer].is_equal_approx(heli.seat_position(int(berth.seat))),
			"Reconnect restores the passenger at the moving seat on " + heli.boat_id)
		var other: H = world.helicopters[ids[(i + 1) % ids.size()]]
		check(not other.restore_rider(peer + 100, heli.rider_save_state(peer)),
			"A berth from %s is not valid on %s" % [heli.boat_id, other.boat_id])
		heli.position -= Vector3(20, 30, 10)
		var pilot := 1000 + 10 * i
		for n in 5:
			world.net.players[pilot + n] = {"pos": heli.to_global(H.EXIT_DOORS[0]), "last_seen": Time.get_ticks_msec()}
			check(heli.try_board(pilot + n) == (n < 4), "%s: boarding with %d people already aboard" % [heli.boat_id, n + 1])
		check(heli.occupant == pilot and heli._crew_count() == 4 and heli.crew[int(berth.seat)] == peer,
			"Filling %s keeps its own reconnected passenger seated" % heli.boat_id)
	world._scene_quitting = true
	world._quit_final_sent = true
	var restored := world.restored_positions.size()
	world.free()
	return restored

func run() -> void:
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Sailing.SailNetwork.new()
	world.net.is_connected = true
	world.net.is_host = true
	world.net.is_dedicated_server = false
	world.add_child(world.net)
	C.install_part(world, "cay", C.LANDSCAPE_OFFSET, true, 650)
	C.Military.create(world, true)
	var heli := H.new()
	heli.name = "RescueHelicopter"
	heli.position = PAD + Vector3.UP * .02
	heli.rotation.y = C.Military.HELIPAD_YAW
	world.rescue_helicopter = heli
	world.add_child(heli)
	var pilot = Fixture.Fixtures.TestPlayer.new()
	world.add_child(pilot)
	world.player = pilot
	pilot.position = heli.to_global(Vector3(2.1, .05, -1.23))
	# Emulated fellow survivors: puppets for the rig, proxies for authority.
	var riders := {1: pilot}
	for id in [2, 3, 4, 5, 6]:
		var actor = Fixture.Fixtures.TestPlayer.new()
		world.add_child(actor)
		actor.position = pilot.position + Vector3(8.0 + id, 0, 4.0)
		world.remote_players[id] = actor
		riders[id] = actor
		var proxy := Node3D.new()
		proxy.position = actor.position
		proxy.set_meta("peer_id", id)
		proxy.set_meta("client_id", "crew-%d" % id)
		world.add_child(proxy)
		world.server_proxies[id] = proxy
		world.net.players[id] = {"pos": actor.position, "anim": "idle",
			"client_id": "crew-%d" % id, "last_seen": Time.get_ticks_msec()}
	await physics_frame
	await physics_frame

	# --- boarding order -----------------------------------------------------
	var door: Vector3 = pilot.position
	check(not heli.has_crew(0), "Empty slots are not passengers")
	check(heli.try_board(1), "pilot boards first")
	check(heli.occupant == 1 and world.piloted_aircraft(1) == heli, "pilot owns the aircraft")
	for id in [2, 3, 4, 5]:
		world.remote_players[id].position = door
		world.server_proxies[id].position = door
		world.net.players[id]["pos"] = door
		world.net.players[id]["last_seen"] = Time.get_ticks_msec()
		check(heli.try_board(id), "passenger %d boards" % id)
	check(heli.crew == [2, 3, 4, 5], "four cabin seats fill in order: " + str(heli.crew))
	check(not heli.try_board(6), "sixth survivor is refused a full helicopter")
	check(not heli.try_board(2), "a rider cannot board twice")
	check(world.piloted_aircraft(3) == heli, "passenger resolves as carried by the aircraft")
	check(heli._crew_count() == 4, "crew count")

	# --- seating ------------------------------------------------------------
	var seat_positions := []
	for seat in H.CREW_SEATS:
		var pos: Vector3 = heli.seat_position(seat)
		check(not seat_positions.has(pos), "seat %d distinct" % seat)
		seat_positions.append(pos)
		var actor = riders[int(heli.crew[seat])]
		var pose: Dictionary = heli.rider_pose(actor)
		check(not pose.is_empty() and pose.has("seat"), "passenger pose %d exists" % seat)
		heli._sync_riders()
		check(world.server_proxies[int(heli.crew[seat])].global_position.distance_to(pos) < .01,
			"proxy follows seat %d" % seat)
	if not heli.crew.has(2):
		check(false, "copilot aboard for the grip test")
		print("HelicopterCrewRegression errors=", errors)
		world.free()
		quit(1)
		return
	var copilot_pose: Dictionary = heli.rider_pose(riders[2])
	check(copilot_pose.has("right") and copilot_pose.has("cyclic"), "copilot works the mirrored cyclic")
	var hinge := heli._visual.get_node("CopilotCyclic") as Node3D
	# The copilot stick is the same mirrored part: its grip rides at the same
	# local offset the pilot's StickGrip marker documents.
	var grip_local: Vector3 = (heli._visual.get_node("Cyclic") as Node3D).get_node("StickGrip").position
	check(hinge != null and heli._visual.to_local(hinge.to_global(grip_local)).distance_to(copilot_pose.right) < .001,
		"copilot hand tracks the copilot grip exactly")
	var rear_pose: Dictionary = heli.rider_pose(riders[3])
	check(not rear_pose.has("right") and rear_pose.has("left_foot"), "rear bench sits without controls")

	# --- prompt and boarding rules ------------------------------------------
	check("completo" in heli.get_interaction_text() or "full" in heli.get_interaction_text().to_lower(),
		"full helicopter says so")
	heli.crew[3] = 0
	check("pasajero" in heli.get_interaction_text() or "passenger" in heli.get_interaction_text().to_lower(),
		"free seat offers the passenger prompt")
	heli.crew[3] = 5

	# --- exit fan-out -------------------------------------------------------
	var exits := {}
	for id in [2, 3]:
		check(heli.try_exit(id), "passenger %d steps out" % id)
		exits[id] = world.net.players[id].get("pos", Vector3.ZERO)
	check(not heli.crew.has(2) and not heli.crew.has(3), "seats free after leaving")
	check(exits[2] is Vector3 and exits[2].is_finite() and exits[2].distance_to(heli.global_position) < 6.0,
		"first exit beside the airframe")
	check(exits[2].distance_to(exits[3]) > .8, "successive exits fan out instead of stacking: " + str(exits[2].distance_to(exits[3])))
	for id in [2, 3]:
		world.remote_players[id].position = door
		world.server_proxies[id].position = door
		world.net.players[id]["pos"] = door
		world.net.players[id]["last_seen"] = Time.get_ticks_msec()
	check(heli.try_board(2) and heli.try_board(3), "passengers re-board")

	# --- rider save contract -------------------------------------------------
	var saved_rider: Dictionary = heli.rider_save_state(4)
	check(saved_rider.get("boat_id") == "rescue_helicopter" and int(saved_rider.get("seat", -9)) == 2,
		"passenger save state carries the aircraft id and seat")
	var json_rider: Dictionary = JSON.parse_string(JSON.stringify(saved_rider))
	heli.crew[2] = 0
	heli.crew_return.erase(4)
	check(heli.restore_rider(4, json_rider) and int(heli.crew[2]) == 4, "restore_rider reclaims the berth")
	check(not heli.restore_rider(6, json_rider), "a taken berth refuses a second identity")

	# --- crash release -------------------------------------------------------
	heli.landed = false
	heli.global_position.y += 30.0
	heli._set_health(0.0, true)
	for i in 600:
		heli.simulate(DT)
		if heli.landed:
			break
	check(heli.landed and heli.occupant == 0 and heli._crew_count() == 0,
		"a crash landing releases the pilot and every passenger")
	check(world.net.players[4].get("pos", Vector3.INF).is_finite(), "passenger bodies land in the world")
	var separated := true
	for id in range(1, 6):
		for other in range(1, id):
			if riders[id].global_position.distance_to(riders[other].global_position) < .8:
				separated = false
	check(separated, "A full cabin and the pilot have five distinct exits on open ground")
	heli._set_health(H.MAX_HEALTH, false)
	heli.global_position = PAD + Vector3.UP * .02
	heli.rotation.y = C.Military.HELIPAD_YAW
	heli._parked = heli.global_transform
	heli.velocity = Vector3.ZERO
	pilot.position = heli.to_global(Vector3(2.1, .05, -1.23))

	# --- landing scan ---------------------------------------------------------
	check(heli.scan_landing(PAD, 30.0, 0.0).is_finite(), "scan finds the proven pad")
	var sea_site: Vector3 = heli.scan_landing(Vector3(1250, .3, 600), 30.0, 0.0)
	check(sea_site == Vector3.INF, "open water yields no pad")

	# --- autopilot end to end --------------------------------------------------
	check(heli.try_board(1), "pilot boards for the autonomous flight")
	var want := Vector3(745, 4.0, 640)
	var site: Vector3 = heli.scan_landing(want, 60.0, 0.0)
	check(site.is_finite(), "scan finds a pad west of the compound")
	var cruise := 85.0
	var stage := "climb"
	var t := 0.0
	var landed_ok := false
	var max_lean_speed := 0.0
	while t < 200.0 and site.is_finite():
		var target: Vector3
		var flat := Vector2(heli.global_position.x - site.x, heli.global_position.z - site.z).length()
		if stage == "climb":
			target = Vector3(heli.global_position.x, cruise, heli.global_position.z)
			if heli.global_position.y >= cruise - 2.5:
				stage = "cruise"
		elif stage == "cruise":
			target = Vector3(site.x, cruise, site.z)
			if flat < 9.0:
				stage = "descend"
		else:
			target = site - Vector3.UP * 1.2
		var axes: Vector4 = heli.autopilot_input(target, stage == "descend")
		if not axes.is_finite():
			check(false, "autopilot output finite")
			break
		heli._controls = axes
		heli.simulate(DT)
		max_lean_speed = maxf(max_lean_speed, Vector2(heli.velocity.x, heli.velocity.z).length())
		t += DT
		if heli.landed and t > 5.0:
			landed_ok = true
			break
	check(landed_ok, "autonomous climb, cruise and touchdown in %.1f s" % t)
	if landed_ok:
		check(Vector2(heli.global_position.x - site.x, heli.global_position.z - site.z).length() < 3.0,
			"touchdown within 3 m of the scanned pad: " + str(heli.global_position))
		check(heli._exit_point().is_finite(), "doors usable at the scanned pad")
	# hover stability: zero input holds position
	if landed_ok:
		heli.landed = false
		heli.global_position.y += 25.0
		heli.velocity = Vector3.ZERO
		var before := heli.global_position
		move(heli, 4.0, heli.autopilot_input(before, true))
		for i in roundi(4.0 / DT):
			heli._controls = heli.autopilot_input(before, true)
			heli.simulate(DT)
		check(heli.global_position.distance_to(before) < 2.0, "autopilot holds a hover: " + str(heli.global_position.distance_to(before)))
	world.free()
	check((await check_reconnect(json_rider)) == 4, "Three transports and an Apache completed passenger reconnection")
	print("HelicopterCrewRegression errors=", errors)
	quit(int(errors > 0))
