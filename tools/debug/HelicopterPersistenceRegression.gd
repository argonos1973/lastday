extends SceneTree
## Contrato de persistencia del helicoptero por la ruta real de produccion:
## el mundo crea una instancia NUEVA en el helipuerto y el restore la aplica
## encima. Un wreck debe seguir wreck en el lugar del accidente y nunca
## reaparecer intacto en el helipuerto.
const H = preload("res://scripts/RescueHelicopter.gd")
const Fixture = preload("res://scripts/RowboatRegression.gd")
const PAD := Vector3(820, 4.2, 690)
var errors := 0

class NoticeHeli extends H:
	var notices: Array = []
	func _deliver_return_notice(pid: int, text: String) -> void:
		notices.append([pid, text])

class SavingWorld extends Fixture.TestWorld:
	var saves := 0
	func _save_world_change_silent() -> void:
		saves += 1

class NoticeNet extends Fixture.TestNetwork:
	var alive := true
	func peer_alive(_pid: int) -> bool:
		return alive

func _initialize() -> void:
	call_deferred("_run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	errors += int(not ok)

func snapshot(craft: H) -> Dictionary:
	return JSON.parse_string(JSON.stringify(craft.save_state()))

func spawn(world: Node, cls = H) -> H:
	var heli: H = cls.new()
	heli.position = PAD
	world.add_child(heli)
	heli.set_physics_process(false)
	return heli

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
	world._create_invisible_collision_box("Ground", Vector3(0,-1,0), Vector3(2400,1,2400))
	var pilot := Fixture.TestPlayer.new()
	world.player = pilot
	world.add_child(pilot)
	pilot.position = Vector3(100, 1, 100)

	# 1. Live aparcado lejos del helipuerto, con danio: la instancia fresca del
	# reinicio debe aparecer en el aparcamiento con la salud guardada — nunca
	# quedarse en el helipuerto como nuevo.
	var donor := spawn(world)
	donor.position = Vector3(-15.5, .12, 134.3)
	donor.rotation.y = -1.745
	donor.landed = true
	donor._parked = donor.global_transform
	donor._set_health(409.0, false)
	donor.searchlight = true
	donor.beam_aim = Vector2(.72,-.58)
	await physics_frame
	var saved_live := snapshot(donor)
	donor.queue_free()
	var fresh := spawn(world)
	await physics_frame
	fresh.restore_state(saved_live)
	check(fresh.position.distance_to(Vector3(-15.5,.12,134.3)) < .01
		and abs(fresh.rotation.y + 1.745) < .01 and abs(fresh.health - 409.0) < .01
		and not fresh.destroyed, "Restart restores the live aircraft at its parking with its damage")
	check(fresh.position.distance_squared_to(PAD) > 1.0, "Restored aircraft never stays at the helipad")
	check(fresh.searchlight and fresh.beam_aim.is_equal_approx(Vector2(.72,-.58)) and not fresh.beam_sight,
		"The parked searchlight resumes its bearing, not the pilot camera")

	# 2. Wreck destruido en el lugar del accidente: debe seguir wreck, en el
	# mismo sitio, con salud cero. Es el bug del reaparecido en el helipuerto.
	var crash_site := Vector3(127.1, .1, 729.5)
	var wreck_donor := spawn(world)
	wreck_donor.position = crash_site + Vector3.UP * 20
	wreck_donor.landed = false
	wreck_donor.rpm = 1.0
	wreck_donor.apply_hull_damage(600.0, 2)
	settle(wreck_donor)
	check(wreck_donor.destroyed and wreck_donor.landed, "Harness wreck settles destroyed")
	var saved_wreck := snapshot(wreck_donor)
	var wreck_pos: Vector3 = wreck_donor.position
	wreck_donor.queue_free()
	var fresh_wreck := spawn(world)
	await physics_frame
	fresh_wreck.restore_state(saved_wreck)
	check(fresh_wreck.destroyed and fresh_wreck.landed and fresh_wreck.health <= 0.0
		and fresh_wreck.position.is_equal_approx(wreck_pos),
		"Restarted wreck stays destroyed at the crash site")
	check(not fresh_wreck.position.is_equal_approx(PAD) and fresh_wreck.health <= 0.0,
		"Wreck never resurrects intact at the helipad")

	# 3. Wreck cayendo en el momento del guardado: el reinicio reanuda la caida
	# y termina en el suelo, no en el helipuerto.
	var fall_donor := spawn(world)
	fall_donor.position = Vector3(300, 30, -100)
	fall_donor.landed = false
	fall_donor.rpm = 1.0
	fall_donor.apply_hull_damage(600.0, 3)
	fall_donor.simulate(.2)
	check(fall_donor.destroyed and not fall_donor.landed, "Harness wreck is mid-fall")
	var saved_falling := snapshot(fall_donor)
	check(saved_falling.get("falling") == true, "Mid-fall wreck is saved as falling")
	fall_donor.queue_free()
	var fresh_fall := spawn(world)
	await physics_frame
	fresh_fall.restore_state(saved_falling)
	check(fresh_fall.destroyed and not fresh_fall.landed, "Restarted falling wreck resumes the descent")
	settle(fresh_fall)
	check(fresh_fall.landed and fresh_fall.position.y < 1.0 and fresh_fall.position.distance_squared_to(PAD) > 1.0,
		"Resumed wreck finishes the crash where it fell")

	# 4. Round-trip JSON: lo que se guarda es exactamente lo que se restaura,
	# para los tres estados.
	var again := spawn(world)
	again.restore_state(snapshot(fresh))
	check(again.position.distance_to(fresh.position) < .01 and abs(again.health - fresh.health) < .01,
		"Save-restore-save round trip is stable")
	saved_live.erase("beam_aim")
	again.restore_state(saved_live)
	check(again.searchlight and again.beam_aim == H.BEAM_REST,"Legacy switch without angles restores the landing beam")

	# 5. El aterrizaje guarda la partida: sin ello todo aterrizaje tras el ultimo
	# autoguardado se perdia en un reinicio y la aeronave retrocedia en el tiempo.
	var sworld := SavingWorld.new()
	root.add_child(sworld)
	sworld.net = Fixture.TestNetwork.new()
	sworld.net.is_connected = false
	sworld.add_child(sworld.net)
	sworld._create_invisible_collision_box("Ground", Vector3(0,-1,0), Vector3(400,1,400))
	var lpilot := Fixture.TestPlayer.new()
	sworld.player = lpilot
	sworld.add_child(lpilot)
	lpilot.position = Vector3(50, 1, 50)
	var lander: H = spawn(sworld)
	await physics_frame
	var saves_before: int = sworld.saves
	lander.position = Vector3(50, .1, 50)
	lander.velocity = Vector3.ZERO
	lander.landed = false
	check(lander._land() and lander.landed, "Harness aircraft completes a flat ground landing")
	await physics_frame
	await physics_frame
	check(sworld.saves > saves_before, "A normal landing saves the world, like a crash does")

	# 6. Desconexion en pleno vuelo: la aeronave vuelve al aparcamiento y registra
	# al piloto para el aviso. Aterrizaje normal limpia el aviso.
	var nworld := SavingWorld.new()
	root.add_child(nworld)
	var nnet := NoticeNet.new()
	nnet.is_connected = true
	nnet.is_host = true
	nnet.players = {7: {"pos": Vector3.ZERO, "client_id": "cid-piloto"}}
	nworld.net = nnet
	nworld.add_child(nnet)
	nworld._create_invisible_collision_box("Ground", Vector3(0,-1,0), Vector3(400,1,400))
	var npilot := Fixture.TestPlayer.new()
	nworld.player = npilot
	nworld.add_child(npilot)
	npilot.position = Vector3(60, 1, 60)
	var flyer: NoticeHeli = spawn(nworld, NoticeHeli)
	await physics_frame
	var pad_before := flyer.global_position
	flyer.position = Vector3(200, 30, 200)
	flyer.landed = false
	flyer.occupant = 7
	nnet.players[7]["offline"] = true
	flyer.release_disconnected_peer(7)
	check(flyer.position.distance_squared_to(pad_before) < 1.0,
		"Disconnect mid-flight returns the aircraft to its parking")
	check(flyer._return_notice_cid == "cid-piloto",
		"The return records the pilot for the reconnection notice")

	# 7. El aviso se entrega una vez cuando el piloto reconecta y luego se limpia.
	nnet.players[7]["offline"] = false
	nnet.players[7]["last_seen"] = Time.get_ticks_msec()
	nnet.players[7]["pos"] = Vector3(60, 1, 60)
	flyer._poll_return_notice(2.0)
	check(flyer.notices.is_empty(), "A player list entry is not a restored body")
	var proxy := Node3D.new()
	nworld.add_child(proxy)
	nworld.server_proxies[7] = proxy
	proxy.set_meta("reconnecting", true)
	flyer._poll_return_notice(2.0)
	check(flyer.notices.is_empty(), "Wait for the reconnecting body to finish restoring")
	proxy.set_meta("reconnecting", false)
	for i in 80:
		flyer._poll_return_notice(0.1)
	check(flyer.notices.size() == 1 and int(flyer.notices[0][0]) == 7
		and "aparcamiento" in str(flyer.notices[0][1]),
		"Reconnected pilot receives the parking return notice once")
	check(flyer._return_notice_cid.is_empty(), "The notice clears after delivery")
	for i in 80:
		flyer._poll_return_notice(0.1)
	check(flyer.notices.size() == 1, "No second notice is sent")

	# 8. El aviso viaja en el savegame: guardado en pleno vuelo con piloto y
	# restaurado, para el caso del reinicio del servidor con alguien a los mandos.
	flyer.position = Vector3(150, 40, 150)
	flyer.landed = false
	flyer.occupant = 7
	var saved_notice := snapshot(flyer)
	check(str(saved_notice.get("return_notice", "")) == "cid-piloto",
		"Mid-flight save carries the pending return notice")
	var spos: Array = saved_notice.get("pos", [])
	check(spos is Array and spos.size() == 3
		and Vector3(spos[0], spos[1], spos[2]).distance_squared_to(Vector3(150, 40, 150)) > 1.0,
		"Mid-flight save writes the parking spot, never the live flight position")
	var rfresh: NoticeHeli = spawn(nworld, NoticeHeli)
	await physics_frame
	rfresh.restore_state(saved_notice)
	check(rfresh._return_notice_cid == "cid-piloto", "The restore recovers the pending notice")

	# A death can trigger a world save before the next aircraft physics tick.
	nnet.players[7]["anim"] = "dead"
	check(not snapshot(flyer).has("return_notice"), "Saving a dead pilot does not queue a disconnect notice")
	flyer._physics_process(1.0 / 60.0)
	flyer._poll_return_notice(2.0)
	check(flyer.landed and not flyer.occupant and flyer.position.is_equal_approx(pad_before)
		and flyer.notices.size() == 1 and flyer._return_notice_cid.is_empty(),
		"Pilot death parks the aircraft without reporting a lost connection")
	nnet.players[7]["anim"] = "idle"
	flyer.position = Vector3(150, 40, 150)
	flyer.landed = false
	flyer.occupant = 7
	nnet.players[7]["last_seen"] = Time.get_ticks_msec() - H.PEER_TIMEOUT - 1
	flyer._physics_process(1.0 / 60.0)
	flyer._poll_return_notice(2.0)
	check(flyer.landed and not flyer.occupant and flyer._return_notice_cid == "cid-piloto"
		and flyer.notices.size() == 1, "A timeout before transport loss preserves the notice for reconnection")

	nworld._scene_quitting = true
	nworld.queue_free()
	sworld._scene_quitting = true
	sworld.queue_free()
	world._scene_quitting = true
	world.queue_free()
	await create_timer(.2).timeout
	print("HelicopterPersistenceRegression errors=", errors)
	quit(1 if errors else 0)
