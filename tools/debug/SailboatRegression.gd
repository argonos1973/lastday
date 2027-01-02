extends SceneTree
## Sailboat physics, berth, crew and autopilot checks on the real coast.
##   Godot --headless --path . --script res://tools/debug/SailboatRegression.gd [-- --polar]
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const C = preload("res://scripts/EastCoast.gd")
const Wind = preload("res://scripts/SeaWind.gd")
const HullContact = preload("res://scripts/BoatCollision.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
const DT := 1.0 / 60.0
const OPEN_WATER := Vector3(700, .065, 300)

class VisualPlayer extends Fixtures.PlayerScript:
	func _ready() -> void:
		super()
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
	func _capture_mouse() -> void:
		pass

class SailNetwork extends Node:
	var is_connected := true
	var is_host := true
	var is_dedicated_server := true
	var peer = null
	var rowboat_state: Dictionary = {}
	var east_boat_states: Dictionary = {}
	var east_boat_peers: Dictionary = {}
	var sailboat_peers: Dictionary = {}
	var authoritative_weather: Dictionary = {}
	var players := {1: {"pos": Vector3.ZERO}, 2: {"pos": Vector3.ZERO}, 3: {"pos": Vector3.ZERO}, 4: {"pos": Vector3.ZERO}}
	func get_my_id() -> int:
		return 1
	func peer_alive(_id: int) -> bool:
		return true

var errors := 0

class PersistentWorld extends Fixtures.TestWorld:
	var restored_inventory := {}
	var restored_positions: Dictionary[int, Vector3] = {}
	func _delayed_send_reconnect_state(peer_id: int, pos: Vector3, inv: Array, _hp: float, _hunger: float, _thirst: float, _clothing: String, _backpack: String, _held_item: String, _held_idx: int, _sleeping: bool, _sitting: bool, _rot: float, _prone: bool = false, _crouching: bool = false, _extra: Dictionary = {}) -> void:
		restored_positions[peer_id] = pos
		restored_inventory[peer_id] = inv.duplicate(true)
	func _delayed_send_saved_appearance(_peer_id: int, _cid: String) -> void:
		pass
	func _restore_tamed_wolf(_peer_id: int, _wolf_name: String) -> void:
		pass

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, what: String) -> void:
	if "--websocket" in OS.get_cmdline_user_args():
		what = what.replace("ENet", "WebSocket")
	print("PASS " if ok else "FAIL ", what)
	errors += int(not ok)

func wind(speed: float, from_deg: float) -> void:
	Wind.test_reading = Vector2(speed, from_deg)
	Wind.steady = true

## Places the boat so the true wind comes from `twa` degrees off the bow
## (positive = from port) and returns the boat's yaw.
func aim(boat, twa: float, from_deg: float) -> float:
	var from := deg_to_rad(from_deg)
	var wind_from := Vector3(sin(from), 0, -cos(from))
	var wind_yaw := atan2(wind_from.x, wind_from.z)
	return wrapf(wind_yaw - deg_to_rad(twa), -PI, PI)

func reset(boat, pos: Vector3, yaw: float) -> void:
	boat.global_position = pos
	boat.rotation.y = yaw
	boat.velocity = Vector3.ZERO
	boat.yaw_rate = 0.0
	boat.heel = 0.0
	boat.set("_heel_rate", 0.0)
	boat.rudder = 0.0
	boat.boom = 0.0
	boat.jib = 0.0
	boat.hoist = 1.0
	boat.board = 1.0
	boat.bumps = 0
	boat.gybes = 0
	boat.set("_pinned_time", 0.0)

func hold_heading(boat, yaw: float) -> void:
	var error := wrapf(yaw - boat.rotation.y, -PI, PI)
	boat.accept_input(1, Vector2(-clampf(error * 3.0 - boat.yaw_rate, -1, 1), 0))

func sail(boat, seconds: float, yaw: float) -> Dictionary:
	var heel_peak := 0.0
	var speeds := []
	for i in int(seconds / DT):
		hold_heading(boat, yaw)
		boat.simulate(DT)
		heel_peak = maxf(heel_peak, absf(boat.heel))
		if i * DT > seconds - 10.0:
			speeds.append(boat.velocity.dot(Vector3(sin(boat.rotation.y), 0, cos(boat.rotation.y))))
	var mean := 0.0
	for v in speeds:
		mean += float(v)
	mean /= maxf(speeds.size(), 1)
	var fwd := Vector3(sin(boat.rotation.y), 0, cos(boat.rotation.y))
	var side := Vector3(cos(boat.rotation.y), 0, -sin(boat.rotation.y))
	var leeway := rad_to_deg(atan2(absf(boat.velocity.dot(side)), maxf(absf(boat.velocity.dot(fwd)), .01)))
	return {"speed": mean, "heel": rad_to_deg(heel_peak), "leeway": leeway, "sheet": boat.sheet, "boom": rad_to_deg(boat.boom)}

func run() -> void:
	if "--persistence" in OS.get_cmdline_user_args():
		await persistent_riders()
		return
	if "--net-server" in OS.get_cmdline_user_args() or "--net-client" in OS.get_cmdline_user_args():
		await network_trial()
		return
	var render := "--render" in OS.get_cmdline_user_args()
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = SailNetwork.new()
	world.net.is_dedicated_server = not render
	world.add_child(world.net)
	world._create_invisible_collision_box("OldGround", Vector3(0,-.1,C.BOUNDS.get_center().y),
		Vector3(2*world.MAP_EXTENT,.2,C.BOUNDS.size.y))
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(render)
	C.create(world, not render)
	var actor: Node3D = VisualPlayer.new() if render else Fixtures.TestPlayer.new()
	world.add_child(actor)
	world.player = actor
	for i in 4:
		await physics_frame
	var boat = world.east_boats.get("eastsail")
	check(boat != null and boat.has_method("rider_pose"), "El velero existe en la costa como bote del este")
	if boat == null:
		quit(1)
		return
	boat.set_physics_process(false)
	boat.set_process(false)
	if render:
		await presentation(world, boat, actor)
		world._scene_quitting = true
		world._quit_final_sent = true
		world.net.is_connected = false
		print("SAILBOAT_VISUAL_ERRORS=", errors)
		quit(int(errors > 0))
		return
	# --- Berth -------------------------------------------------------------
	check(boat.global_position.distance_to(boat.BERTH) < .01, "Amarrado en su atraque junto al muelle")
	check(boat.contains_hull_at(boat.global_position, boat.rotation.y), "El casco flota en el atraque")
	var exit: Dictionary = boat.find_exit_position()
	check(not exit.is_empty() and exit.position.y > .6 and exit.position.x > 508.0 and exit.position.z > 682.1 and exit.position.z < 684.4,
		"Se desembarca sobre el costado sur del embarcadero: %s" % str(exit))
	check(not exit.is_empty() and boat.can_board_from(exit.position), "Se embarca desde el muelle")
	var launch = world.east_boats["east"]
	check(launch.global_position.distance_to(boat.global_position) > 5.0, "No invade el atraque de la lancha")
	var pier_point: Vector3 = exit.position
	check(boat.boarding_distance(pier_point) < launch.boarding_distance(pier_point),
		"En el costado sur del embarcadero el embarque prioriza el velero")
	var pier_centre: Vector3 = exit.position
	actor.global_position = pier_centre
	world.net.players[1]["pos"] = pier_centre
	check(boat.can_board_from(pier_centre), "El centro transitable del muelle queda dentro del embarque")
	check(actor._nearby_rowboat() == boat, "La tecla F selecciona el velero desde el centro del muelle")
	actor._interact()
	check(boat.occupant == 1 and actor.rowing_boat == boat, "F sube al timón desde el costado del embarcadero")
	boat.set("_request_times", {})
	boat.request_action(1, "exit")
	check(boat.occupant == 0 and actor.rowing_boat == null, "La comprobación de embarque baja de nuevo al muelle")
	check(not boat.can_board_from(Vector3(512.1, .68, 694.8)), "El alcance no permite subir al velero desde el costado opuesto del embarcadero")
	# --- Polar ---------------------------------------------------------------
	var polar := {}
	for tws in [5.1, 7.7, 10.3]:
		for twa in [30.0, 45.0, 60.0, 90.0, 120.0, 150.0, 180.0]:
			wind(tws, 270.0)
			var yaw := aim(boat, twa, 270.0)
			reset(boat, OPEN_WATER, yaw)
			boat.occupant = 1
			boat.autotrim = true
			var result := sail(boat, 70.0, yaw)
			polar["%d/%d" % [int(tws * 10), int(twa)]] = result
			print("POLAR tws=%.1f twa=%3d speed=%.2f heel=%.1f leeway=%.1f sheet=%.2f boom=%.0f" %
				[tws, twa, result.speed, result.heel, result.leeway, result.sheet, result.boom])
	check(polar["77/30"].speed < 1.2, "Proa al viento (30 grados) el velero apenas avanza")
	check(polar["77/45"].speed > 2.0, "Ciñendo a 45 grados avanza")
	check(polar["77/90"].speed > 3.6 and polar["77/90"].speed < 5.4, "Través con 15 nudos: %.2f m/s" % polar["77/90"].speed)
	check(polar["77/180"].speed > 1.6 and polar["77/180"].speed < polar["77/90"].speed, "Empopada más lenta que el través")
	check(polar["51/90"].speed < polar["77/90"].speed and polar["77/90"].speed < polar["103/90"].speed,
		"Más viento, más velocidad")
	check(polar["77/90"].heel > 4.0 and polar["77/90"].heel < 24.0, "Escora razonable al través: %.1f" % polar["77/90"].heel)
	check(polar["103/60"].heel < 34.0, "Con viento fuerte la escora se mantiene bajo control")
	check(polar["77/60"].leeway < 9.0, "La orza limita la deriva: %.1f" % polar["77/60"].leeway)
	check(polar["77/180"].boom > 60.0 or polar["77/180"].boom < -60.0, "En popa la botavara va abierta")
	check(absf(polar["77/45"].boom) < 25.0, "Ciñendo la botavara va cazada")
	# --- Steering --------------------------------------------------------------
	wind(7.7, 270.0)
	var start_yaw := aim(boat, 90.0, 270.0)
	reset(boat, OPEN_WATER, start_yaw)
	sail(boat, 25.0, start_yaw)
	for i in int(5.0 / DT):
		boat.accept_input(1, Vector2(-1, 0))
		boat.simulate(DT)
	var turned := rad_to_deg(absf(wrapf(boat.rotation.y - start_yaw, -PI, PI)))
	check(turned > 35.0, "El timón gira el barco en marcha: %.0f grados en 5 s" % turned)
	# --- Tack ------------------------------------------------------------------
	var close_port := aim(boat, 50.0, 270.0)
	reset(boat, OPEN_WATER, close_port)
	sail(boat, 30.0, close_port)
	var side_before: float = boat.windward
	var boom_before: float = boat.boom
	var target := aim(boat, -50.0, 270.0)
	var tacked := false
	for i in int(25.0 / DT):
		hold_heading(boat, target)
		boat.simulate(DT)
		if signf(boat.boom) != signf(boom_before) and absf(boat.boom) > .15 and boat.windward != side_before:
			tacked = true
	check(tacked, "Virada por avante: la botavara y la banda de barlovento cambian")
	check(boat.velocity.length() > 1.0, "Sale de la virada navegando: %.2f m/s" % boat.velocity.length())
	# --- Gybe ------------------------------------------------------------------
	var broad := aim(boat, 150.0, 270.0)
	reset(boat, OPEN_WATER, broad)
	sail(boat, 25.0, broad)
	var other := aim(boat, -150.0, 270.0)
	for i in int(20.0 / DT):
		hold_heading(boat, other)
		boat.simulate(DT)
	check(boat.gybes >= 1, "Trasluchada detectada al cruzar la popa (%d)" % boat.gybes)
	# --- In irons --------------------------------------------------------------
	var irons := aim(boat, 0.0, 270.0)
	reset(boat, OPEN_WATER, irons)
	for i in int(15.0 / DT):
		boat.accept_input(1, Vector2(1, 0))
		boat.simulate(DT)
	var twa_after := rad_to_deg(absf(wrapf(boat.rotation.y - irons, -PI, PI)))
	check(twa_after > 45.0, "Con el timón a una banda sale de proa al viento (%.0f grados)" % twa_after)
	# --- Shallow water ---------------------------------------------------------
	wind(7.7, 90.0)
	var shoreward := aim(boat, 150.0, 90.0)
	reset(boat, Vector3(540, .065, 300), shoreward)
	var grounded := false
	for i in int(60.0 / DT):
		hold_heading(boat, shoreward)
		boat.simulate(DT)
		if not boat.contains_hull_at(boat.global_position, boat.rotation.y):
			grounded = true
	check(not grounded, "Nunca entra en agua demasiado somera")
	check(world.get_sea_depth_at(boat.global_position) >= boat.MIN_DEPTH, "Se detiene antes de varar: profundidad %.2f m" % world.get_sea_depth_at(boat.global_position))
	check(boat.bumps >= 1, "El roce con el fondo se registra para sonido y efectos")
	check(boat.board < .5, "La orza se recoge en aguas someras (%.2f)" % boat.board)
	# --- Hull contacts ------------------------------------------------------------
	wind(0.0, 270.0)
	var row_a = world.east_boats["east2"]
	var row_b = world.east_boats["east3"]
	for vessel in [row_a, row_b]:
		vessel.set_physics_process(false)
		vessel.set_process(false)
	var row_a_home: Vector3 = row_a.global_position
	var row_a_yaw: float = row_a.rotation.y
	var row_b_home: Vector3 = row_b.global_position
	var row_b_yaw: float = row_b.rotation.y
	# A moving sloop gives way to the lighter rowboat instead of passing through it.
	reset(boat, Vector3(700, .065, 300), PI / 2)
	boat.occupant = 1
	boat.hoist = 0.0
	boat.velocity = Vector3(2.5, 0, 0)
	row_a.global_position = Vector3(707, .065, 300)
	row_a.rotation.y = PI / 2
	row_a.occupant = 0
	row_a.speed = 0.0
	row_a.drift_velocity = Vector3.ZERO
	for i in int(5.0 / DT):
		boat.simulate(DT)
		row_a.simulate(DT)
	var after_contact := HullContact.capsule_contact(boat.global_position, boat.rotation.y,
		boat.hull_contact_half_length(), boat.hull_contact_radius(), row_a.global_position,
		row_a.rotation.y, row_a.hull_contact_half_length(), row_a.hull_contact_radius())
	check(row_a.global_position.x > 707.4, "El choque velero-bote empuja la barca ligera: %s" % str(row_a.global_position))
	check(boat.velocity.length() < 2.1, "El velero pierde energía en el choque: %.2f m/s" % boat.velocity.length())
	check(boat.bumps >= 1, "El choque contra otro casco se registra para el crujido")
	check(after_contact.is_empty() or float(after_contact.get("penetration", 0.0)) < .025,
		"La separación resuelve la penetración entre cascos")
	# Rowboats exchange momentum with each other too, including unmanned hulls.
	row_a.global_position = Vector3(700, .065, 340)
	row_a.rotation.y = PI / 2
	row_a.speed = 0.0
	row_a.drift_velocity = Vector3(2.0, 0, 0)
	row_b.global_position = Vector3(704.5, .065, 340)
	row_b.rotation.y = PI / 2
	row_b.speed = 0.0
	row_b.drift_velocity = Vector3.ZERO
	for i in int(4.0 / DT):
		row_a.simulate(DT)
		row_b.simulate(DT)
	check(row_b.global_position.x > 704.8, "El choque entre botes transfiere movimiento al segundo casco: %s" % str(row_b.global_position))
	# The middle Cay buoy is a fixed mooring in navigable water. The sloop can
	# touch it and glance off, but its hull never occupies the buoy.
	reset(boat, Vector3(682, .065, 700), PI / 2)
	boat.occupant = 1
	boat.hoist = 0.0
	boat.velocity = Vector3(2.2, 0, 0)
	boat.bumps = 0
	var buoy: Vector2 = Supplies.BUOYS[1]
	for i in int(10.0 / DT):
		boat.simulate(DT)
	var buoy_contact := HullContact.capsule_circle_contact(boat.global_position, boat.rotation.y,
		boat.hull_contact_half_length(), boat.hull_contact_radius(), buoy, .58)
	check(boat.bumps >= 1, "El velero registra el choque con la boya")
	check(boat.global_position.x < 695.6, "La boya detiene el casco antes de atravesarla: %s" % str(boat.global_position))
	check(buoy_contact.is_empty() or float(buoy_contact.get("penetration", 0.0)) < .025,
		"El contacto con la boya queda resuelto fuera del obstáculo")
	# A person astern can walk the empty sloop into deeper water; the force is
	# weak, but sustained pressure must overcome the mooring idealization.
	reset(boat, Vector3(700, .065, 300), PI / 2)
	boat.occupant = 0
	boat.hoist = 0.0
	boat.velocity = Vector3.ZERO
	var pusher := Vector3(695.8, 1.0, 300)
	check(boat.accept_external_push(1, Vector3.RIGHT, 1.0, pusher), "La posición de popa acepta un empuje humano")
	for i in int(4.0 / DT):
		if i % 6 == 0:
			pusher.x = boat.global_position.x - 4.2
			boat.accept_external_push(1, Vector3.RIGHT, 1.0, pusher)
		boat.simulate(DT)
	check(boat.global_position.x > 700.15 and boat.velocity.x > .08,
		"El empuje sostenido mueve el velero amarrado: pos=%s v=%.2f" % [str(boat.global_position), boat.velocity.x])
	# The donated Mixamo pushing take is available as a shared in-place motion.
	var motions: Dictionary = actor._motion_animations
	if motions.is_empty():
		motions = preload("res://scripts/CharacterMotionLibrary.gd").install(actor)
		actor._motion_animations = motions
	check(str(motions.get("push", "")) == "motion/push", "La animación Pushing.fbx queda registrada como motion/push")
	actor._pushing_boat = boat
	actor._pushing_boat_timer = 1.0
	actor._update_third_person_animation(true, DT)
	check(actor.third_person_animation_player.current_animation == "motion/push", "Empujar el velero usa la animación de empuje")
	actor._clear_boat_push()
	# Restore the beach boats for the independent mooring and bot tests.
	row_a.global_position = row_a_home
	row_a.rotation.y = row_a_yaw
	row_a.speed = 0.0
	row_a.drift_velocity = Vector3.ZERO
	row_a.drift_yaw_rate = 0.0
	row_b.global_position = row_b_home
	row_b.rotation.y = row_b_yaw
	row_b.speed = 0.0
	row_b.drift_velocity = Vector3.ZERO
	row_b.drift_yaw_rate = 0.0
	# --- Pinned in the estuary --------------------------------------------------
	# Production hull pose: the straightest part of the outlet, one side barely
	# afloat. The current is exactly axis-aligned there and used to be cancelled
	# forever by the same shallow contour. A crewed hull must instead fend off
	# toward deeper water and become sailable again.
	wind(4.2, 270.0)
	var pinned := Vector3(470.678833007812, .065, -228.77473449707)
	var pinned_yaw := -1.71612846851349
	reset(boat, pinned, pinned_yaw)
	boat.occupant = 1
	for i in int(15.0 / DT):
		boat.accept_input(1, Vector2.ZERO)
		boat.simulate(DT)
	check(boat.global_position.distance_to(pinned) > 2.0,
		"El velero desvarado en el estuario alcanza agua navegable: %s" % str(boat.global_position))
	check(boat.contains_hull_at(boat.global_position, boat.rotation.y), "Tras desvarar el casco sigue en agua válida")
	check(boat._hull_depth(boat.global_position) > boat.MIN_DEPTH,
		"La maniobra deja el casco en agua suficiente: %.2f m" % boat._hull_depth(boat.global_position))
	# --- Unmanned ----------------------------------------------------------------
	wind(10.3, 270.0)
	reset(boat, boat.BERTH, PI / 2)
	boat.occupant = 0
	boat.hoist = 0.0
	var moored: Vector3 = boat.global_position
	for i in int(60.0 / DT):
		boat.simulate(DT)
	check(boat.global_position.distance_to(moored) < .05 and boat.hoist < .01,
		"Sin nadie a bordo sigue amarrado y con las velas recogidas (deriva %.3f m)" % boat.global_position.distance_to(moored))
	# --- Crew ----------------------------------------------------------------------
	actor.global_position = exit.position
	world.net.players[1]["pos"] = exit.position
	for id in [2, 3, 4]:
		world.net.players[id]["pos"] = exit.position + Vector3(.3 * id, 0, 0)
	boat.request_action(1, "enter")
	check(boat.occupant == 1, "El primero en subir toma el timón")
	for id in [2, 3]:
		boat.set("_request_times", {})
		boat.request_action(id, "enter")
	check(boat.crew.count(2) == 1 and boat.crew.count(3) == 1, "Dos pasajeros se sientan en la bancada: %s" % str(boat.crew))
	check(world.occupied_boat(2) == boat, "El mundo localiza al pasajero en el velero")
	boat.request_action(4, "enter")
	check(boat.crew.has(4) and boat._crew_count() == 3, "Tercer pasajero")
	world.net.players[5] = {"pos": exit.position}
	boat.request_action(5, "enter")
	check(not boat.crew.has(5) and boat.occupant != 5, "Con tres pasajeros el velero está completo")
	boat.set("_request_times", {})
	boat.request_action(2, "helm")
	check(boat.occupant == 1 and boat.crew.has(2), "Con patrón no se puede tomar el timón")
	boat.set("_request_times", {})
	boat.request_action(1, "helm")
	check(boat.occupant == 2 and boat.crew.count(1) == 1 and boat._crew_count() == 3,
		"Con las cuatro plazas ocupadas el patrón intercambia asiento con un pasajero")
	boat.set("_request_times", {})
	boat.request_action(2, "helm")
	check(boat.occupant == 1 and boat.crew.count(2) == 1 and boat._crew_count() == 3,
		"El intercambio completo se puede devolver sin duplicar plazas")
	boat.set("_request_times", {})
	boat.request_action(3, "exit")
	check(not boat.crew.has(3), "Un pasajero baja al muelle")
	boat.set("_request_times", {})
	boat.request_action(1, "helm")
	check(boat.occupant == 0 and boat.crew.has(1), "El patrón cede el timón y pasa a la bancada")
	boat.set("_request_times", {})
	boat.request_action(2, "helm")
	check(boat.occupant == 2 and not boat.crew.has(2), "Un pasajero toma el timón libre")
	var seat_a: Vector3 = boat._seat_origin(0)
	boat.set("_side_blend", -boat.get("_side_blend"))
	check(signf(boat._seat_origin(0).x) != signf(seat_a.x), "Los asientos cambian de banda al virar")
	world.net.players[4]["offline"] = true
	boat._release_dead_crew()
	check(not boat.crew.has(4), "Un pasajero desconectado libera su asiento")
	check(not boat.reserve_for_bot(99), "Con pasajeros a bordo un bot no puede reservarlo")
	for id in boat.crew.duplicate():
		if int(id) != 0:
			boat.set("_request_times", {})
			boat.request_action(int(id), "exit")
	boat.set("_request_times", {})
	boat.request_action(2, "exit")
	check(boat.occupant == 0 and boat._crew_count() == 0, "Todos bajan en el muelle")
	check_saved_crew(world, boat, actor, exit.position)
	# --- Autopilot ---------------------------------------------------------------
	wind(7.7, 270.0)
	var start := Vector3(840, .065, 250)
	var mark := Vector3(720, .065, 230)   # 120 m almost dead upwind (wind from the west)
	reset(boat, start, PI / 2)
	boat.occupant = 1
	boat.autotrim = true
	var tacks := 0
	var last_tack: float = 0.0
	var arrived := false
	for i in int(240.0 / DT):
		var input: Vector2 = boat.autopilot_input(mark, true)
		if boat.get("_ap_tack") != last_tack and last_tack != 0.0:
			tacks += 1
		last_tack = boat.get("_ap_tack")
		boat.accept_input(1, input)
		boat.simulate(DT)
		if Vector2(boat.global_position.x - mark.x, boat.global_position.z - mark.z).length() < 6.0:
			arrived = true
			break
	check(arrived, "El piloto ciñe en bordadas hasta una marca a barlovento (%s)" % str(boat.global_position))
	check(tacks >= 1, "El piloto vira al menos una vez (%d)" % tacks)
	# --- Aboard consumption ---------------------------------------------------
	# Seated at the rig the hands never come free: eating and drinking must run
	# straight from the inventory. Regression for the lethal block where a
	# sailor could not drink at all and died of thirst mid-crossing.
	reset(boat, OPEN_WATER, aim(boat, 90.0, 270.0))
	boat.occupant = 1
	var sailor = Fixtures.TestPlayer.new()
	world.add_child(sailor)
	for i in 2:
		await physics_frame
	sailor.rowing_boat = boat
	check(sailor._is_sailing(), "El patron de pruebas cuenta como navegando")
	var bottle = Fixtures.ItemScript.create("Botella de agua llena", "water", .5, 1, 60.0)
	sailor.inventory.add_item(bottle)
	sailor.stats.thirst = 40.0
	var idx := -1
	for i in sailor.inventory.items.size():
		if str(sailor.inventory.items[i].item_type) == "water":
			idx = i
	check(idx >= 0, "La botella entra en el inventario")
	sailor._use_inventory_index(idx)
	check(sailor._consumption_pending, "Beber desde el inventario arranca a bordo del velero")
	var waited := 0.0
	while sailor._consumption_pending and waited < 4.0:
		await physics_frame
		waited += DT
	check(not sailor._consumption_pending, "El trago termina")
	check(sailor.stats.thirst > 50.0, "La sed sube tras beber a bordo: %.1f" % sailor.stats.thirst)
	var berries = Fixtures.ItemScript.create("Moras", "food", .1, 1, 12.0)
	sailor.inventory.add_item(berries)
	sailor.stats.hunger = 40.0
	var food_idx := -1
	for i in sailor.inventory.items.size():
		if str(sailor.inventory.items[i].item_type) == "food":
			food_idx = i
	sailor._use_inventory_index(food_idx)
	check(sailor._consumption_pending, "Comer tambien arranca a bordo del velero")
	waited = 0.0
	while sailor._consumption_pending and waited < 4.0:
		await physics_frame
		waited += DT
	check(sailor.stats.hunger > 45.0, "El hambre sube tras comer a bordo: %.1f" % sailor.stats.hunger)
	var axe = Fixtures.ItemScript.create("Hacha", "tool_axe", 1.5, 1, 0.0)
	sailor.inventory.add_item(axe)
	sailor._select_held_item(sailor.inventory.items.size() - 1)
	check(sailor.get_held_item() == null, "Las armas y herramientas siguen bloqueadas al timon")
	sailor.start_sleep()
	check(sailor.is_sleeping, "El patrón puede entrar en sueño a bordo")
	sailor.stats.sleep = 20.0
	sailor.stats.energy = 20.0
	for frame in 120:
		sailor._physics_process(DT)
	check(sailor.stats.sleep > 25.0 and sailor.stats.energy > 23.0,
		"Dormir a bordo recupera sueño y energía: %.1f/%.1f" % [sailor.stats.sleep, sailor.stats.energy])
	sailor.stop_sleep()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	sailor.rowing_boat = null
	boat.occupant = 0
	sailor.queue_free()

	print("SAILBOAT_ERRORS=", errors)
	Wind.test_reading = Vector2(-1, 0)
	Wind.steady = false
	world._scene_quitting = true
	world._quit_final_sent = true
	world.net.is_connected = false
	quit(int(errors > 0))

func check_saved_crew(world, boat, actor, shore: Vector3) -> void:
	var dedicated: bool = world.net.is_dedicated_server
	world.net.is_dedicated_server = false
	actor.position = shore
	boat.set("_request_times", {})
	boat.request_action(1, "enter")
	boat.set("_request_times", {})
	boat.request_action(1, "helm")
	boat.position = OPEN_WATER
	boat.sheet = .23
	boat.autotrim = true
	boat.board = .48
	boat.boom = -.36
	boat.jib = -.28
	boat.hoist = .7
	boat._sync_crew()
	var saved: Dictionary = JSON.parse_string(JSON.stringify(boat.save_state()))
	boat._leave_crew(1, true)
	check(actor.rowing_boat == null and actor._sailing_ik.is_empty(),
		"Al bajar se liberan los contactos del esqueleto")
	world.net.is_dedicated_server = true
	var restored = boat.get_script().new()
	world.add_child(restored)
	restored.set_process(false)
	restored.set_physics_process(false)
	world.east_boats.eastsail = restored
	world.net.is_dedicated_server = false
	restored.restore_state(saved, actor)
	check(restored.has_crew(1) and restored.occupant == 0 and actor.rowing_boat == restored
		and restored.position.distance_to(OPEN_WATER) < .01,
		"Un guardado local recupera al pasajero en su bancada en mar abierto")
	check(restored.return_position_for(1).distance_to(shore) < .01
		and is_equal_approx(restored.sheet, .23) and is_equal_approx(restored.board, .48)
		and is_equal_approx(restored.boom, -.36) and is_equal_approx(restored.hoist, .7)
		and restored.autotrim, "Se recuperan controles, aparejo y punto de regreso a tierra")
	restored.restore_state(saved, actor)
	check(restored.crew.count(1) == 1 and actor._sailing_ik.size() == 2,
		"Restaurar de nuevo no duplica plazas ni modificadores de contacto")
	world.net.is_dedicated_server = true
	check(not restored.save_state().has("local_crew_seat"),
		"El guardado dedicado no conserva identificadores efímeros de tripulantes")
	world.net.is_dedicated_server = false
	restored._leave_crew(1, true)
	saved.erase("local_crew_seat")
	saved.erase("local_crew_return")
	restored.restore_state(saved, actor)
	check(restored.occupant == 1 and restored._crew_count() == 0 and actor.rowing_boat == restored,
		"El guardado local también recupera al patrón")
	restored.free()
	world.east_boats.eastsail = boat
	world.net.is_dedicated_server = dedicated

func check_hiked_gestures(boat, sailor) -> void:
	# A bottle can touch the lips yet pass completely through the shirt on
	# the way there. Measure the rendered grip against the inclined torso.
	var skeleton: Skeleton3D = sailor._hand_skeleton
	var hip := skeleton.find_bone(sailor._resolve_mixamo_bone_name(skeleton, "mixamorig_Hips"))
	for drinking in [true, false]:
		var prop: Node3D = sailor._drink_hand_root if drinking else sailor.third_person_hand_item_root
		var hand: int = sailor._left_hand_bone_idx if drinking else sailor._hand_bone_idx
		var name := "Botella de agua" if drinking else "Pez cocinado"
		var sample := {}
		var measure := func():
			var pelvis := skeleton.to_global(skeleton.get_bone_global_pose(hip).origin)
			var head := skeleton.to_global(skeleton.get_bone_global_pose(sailor._head_bone_idx).origin)
			var front: Vector3 = sailor.third_person_model.global_basis.x.cross(head - pelvis).normalized()
			var wrist := skeleton.global_transform * skeleton.get_bone_global_pose(hand)
			var elbow := skeleton.to_global(skeleton.get_bone_global_pose(skeleton.get_bone_parent(hand)).origin)
			sample.depth = front.dot(prop.global_position - pelvis)
			sample.bend = rad_to_deg((wrist.origin - elbow).angle_to(wrist.basis.y))
		skeleton.skeleton_updated.connect(measure)
		sailor.puppet_apply_visuals("", name, "")
		sailor.puppet_apply(sailor.global_position, sailor.rotation.y, "drink" if drinking else "eat", 1200 if drinking else 340)
		boat._process(DT)
		await process_frame
		skeleton.skeleton_updated.disconnect(measure)
		check(prop.get_child_count() == 1 and prop.get_child(0).is_visible_in_tree() and not sample.is_empty()
			and sample.depth > .25 and sample.bend < 45.0,
			"%s stays in front of the leaning sailor, side %d: %s" % [name, boat.windward, sample])
		sailor.puppet_apply(sailor.global_position, sailor.rotation.y, "idle")
		sailor.puppet_apply_visuals("", "", "")

func presentation(world, boat, actor) -> void:
	## Exercise the real retargeting and skeleton modifiers on the real sea.
	root.size = Vector2i(1280, 720)
	root.audio_listener_enable_3d = true
	var audio_bus := AudioServer.bus_count
	AudioServer.add_bus()
	AudioServer.set_bus_name(audio_bus, "SailingRegression")
	var capture := AudioEffectCapture.new()
	capture.buffer_length = 1.0
	AudioServer.add_bus_effect(audio_bus, capture)
	for value in boat._audio.values():
		if value is AudioStreamPlayer3D:
			value.bus = "SailingRegression"
	check(AudioServer.get_driver_name() != "Dummy", "La prueba usa una salida de audio real")
	print("SAILING_AUDIO_DRIVER=", AudioServer.get_driver_name())
	var overlay := CanvasLayer.new()
	world.add_child(overlay)
	var panel := Control.new()
	overlay.add_child(panel)
	panel.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var instruments := preload("res://scripts/SailingInstruments.gd").new()
	instruments.player = actor
	panel.add_child(instruments)
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_SKY
	env.environment.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color(.16, .39, .63)
	sky.sky_horizon_color = Color(.72, .81, .86)
	sky.ground_horizon_color = sky.sky_horizon_color
	env.environment.sky.sky_material = sky
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color(.75, .85, 1)
	env.environment.ambient_light_energy = .75
	world.add_child(env)
	var sun := DirectionalLight3D.new()
	sun.rotation_degrees = Vector3(-45, -35, 0)
	sun.light_energy = 1.25
	sun.shadow_enabled = true
	world.add_child(sun)
	var camera := Camera3D.new()
	camera.fov = 58
	world.add_child(camera)
	camera.make_current()
	wind(7.7, 270)
	boat.global_position = OPEN_WATER
	boat.rotation.y = aim(boat, 65, 270)
	actor.global_position = boat.global_position
	boat.request_action(1, "enter")
	check(actor.third_person_animation_player.has_animation("sailing/HelmPort")
		and actor.third_person_animation_player.has_animation("sailing/CrewStarboard"),
		"Las cuatro posturas de Blender se importan y adaptan al personaje")
	var sailors: Array = [actor]
	for id in [2, 3, 4]:
		var crew := VisualPlayer.new()
		world.add_child(crew)
		crew.is_puppet = true
		crew.global_position = boat.global_position
		world.remote_players[id] = crew
		boat.request_action(id, "enter")
		sailors.append(crew)
	camera.make_current()
	check(boat._crew_count() == 3, "Patrón y tres personajes reales a bordo")
	var measured := {}
	var details := {}
	for sailor in sailors:
		var skeleton: Skeleton3D = sailor._find_skeleton(sailor.third_person_model)
		skeleton.skeleton_updated.connect(func():
			var pose: Dictionary = boat.rider_pose(sailor)
			if pose.is_empty():
				return
			var contact := 0.0
			var limbs := {}
			for hand: String in ["Left", "Right"]:
				var bone := skeleton.find_bone(sailor._resolve_mixamo_bone_name(skeleton, "mixamorig_%sHand" % hand))
				var wrist := skeleton.global_transform * skeleton.get_bone_global_pose(bone).origin
				var target: Vector3 = boat.visual.to_global(pose[hand.to_lower()])
				var grip: Dictionary = sailor._grip_rig_for(skeleton, bone, hand == "Left")
				var knuckle: Vector3 = skeleton.global_transform * (skeleton.get_bone_global_pose(bone) * (grip.knuckle as Vector3))
				var arm := skeleton.find_bone(sailor._resolve_mixamo_bone_name(skeleton, "mixamorig_%sArm" % hand))
				var fore := skeleton.find_bone(sailor._resolve_mixamo_bone_name(skeleton, "mixamorig_%sForeArm" % hand))
				var shoulder := skeleton.global_transform * skeleton.get_bone_global_pose(arm).origin
				var elbow := skeleton.global_transform * skeleton.get_bone_global_pose(fore).origin
				limbs[hand] = {"error": knuckle.distance_to(target), "reach": shoulder.distance_to(elbow) + elbow.distance_to(wrist),
					"distance": shoulder.distance_to(target), "shoulder": boat.visual.to_local(shoulder), "target": pose[hand.to_lower()]}
				contact = maxf(contact, knuckle.distance_to(target))
			var feet := []
			for side: String in ["Left", "Right"]:
				var foot := skeleton.find_bone(sailor._resolve_mixamo_bone_name(skeleton, "mixamorig_%sFoot" % side))
				feet.append(boat.visual.to_local(skeleton.global_transform * skeleton.get_bone_global_pose(foot).origin))
			limbs["feet"] = feet
			measured[sailor.get_instance_id()] = contact
			details[sailor.get_instance_id()] = limbs
		)
	boat.hoist = 1.0
	boat.sail_fill = .9
	var max_contact := 0.0
	var foot_contact := 0.0
	for side in [1.0, -1.0]:
		for hike in [0.0, 1.0]:
			boat.windward = side
			boat._side_blend = side
			boat.hike = hike
			boat.heel = -side * .2 * hike
			boat.rudder = side * .4
			boat.boom = -side * .55
			boat.jib = -side * .4
			boat.sail_fill = -side * .9
			for frame in 48:
				boat.rudder = sin(TAU * float(maxi(0, frame - 12)) / 35.0) * boat.MAX_RUDDER
				boat._process(1.0 / 60.0)
				camera.global_position = boat.visual.to_global(Vector3(-side * 4.5, 3, -3.7))
				camera.look_at(boat.visual.to_global(Vector3(side * .6, 1.25, -1.15)))
				await process_frame
				if frame >= 12:
					for value in measured.values():
						max_contact = maxf(max_contact, float(value))
			for value in measured.values():
				max_contact = maxf(max_contact, float(value))
			for limb_data in details.values():
				for foot: Vector3 in limb_data.feet:
					foot_contact = maxf(foot_contact, absf(foot.y - .54))
			for sailor in [sailors[0], sailors[1]]:
				print("SAILING_CONTACT side=", side, " hike=", hike, " helm=", sailor == actor,
					" limbs=", details.get(sailor.get_instance_id(), {}))
			await RenderingServer.frame_post_draw
			root.get_texture().get_image().save_png("res://build/tmp/sailboat/godot_crew_%s_%d.png" %
				["port" if side > 0 else "starboard", int(hike)])
			if side > 0 and hike == 1:
				camera.global_position = boat.visual.to_global(Vector3(-1.8, 2.8, -3.5))
				camera.look_at(boat.visual.to_global(Vector3(.85, 1.1, -1.95)))
				await RenderingServer.frame_post_draw
				root.get_texture().get_image().save_png("res://build/tmp/sailboat/godot_helm_detail.png")
			if hike == 1:
				await check_hiked_gestures(boat, sailors[1])
	check(measured.size() == 4 and max_contact < .12,
		"Manos en caña, escota y apoyos, ambas bandas y posturas (error %.3f m)" % max_contact)
	check(foot_contact < .015, "Los pies se apoyan en la bañera en todas las posturas (error %.3f m)" % foot_contact)
	var fixed_camera: Transform3D = actor.camera.global_transform
	actor._top_camera = true
	boat._process(1.0 / 60.0)
	check(actor.camera.global_transform.is_equal_approx(fixed_camera),
		"La cámara del velero respeta las vistas 1–6")
	actor._top_camera = false
	boat.autotrim = true
	boat.hoist = 1.0
	var yaw: float = boat.rotation.y
	for frame in 210:
		if frame == 170:
			capture.clear_buffer()
		hold_heading(boat, yaw)
		boat.simulate(1.0 / 30.0)
		boat._process(1.0 / 30.0)
		camera.global_position = boat.global_transform * Vector3(-12, 7, -10)
		camera.look_at(boat.global_position + Vector3.UP * 3.4)
		await process_frame
	check(boat._fx_speed > 1 and boat._surface_wake.samples.size() > 10,
		"El velero navega y deja una estela sobre la superficie real")
	instruments._process(1.0)
	check(instruments.visible and bool(instruments.status.helm) and float(instruments.status.speed) > 1
		and Rect2(Vector2.ZERO, Vector2(root.size)).encloses(instruments.get_global_rect()),
		"El panel muestra viento, velocidad, escora y controles dentro de la pantalla")
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png("res://build/tmp/sailboat/godot_underway.png")
	var samples := capture.get_buffer(capture.get_frames_available())
	var peak := 0.0
	for sample in samples:
		peak = maxf(peak, maxf(absf(sample.x), absf(sample.y)))
	check(boat._audio.wind.playing and boat._audio.rush.playing and peak > .0005 and peak < .98,
		"Viento y agua producen audio en el mezclador con margen (pico %.4f)" % peak)
	check(boat._audio.creak_streams.size() == 3 and boat._audio.slap_streams.size() == 3
		and boat._audio.ping_streams.size() == 2 and boat._audio.luff.stream != null
		and boat._audio.gybe.stream != null, "Están disponibles los sonidos de velas, madera, cabos y golpes de agua")
	var saved_quitting: bool = world._scene_quitting
	world._scene_quitting = true
	boat._update_sail_audio(.1)
	check(not boat._audio.wind.playing and not boat._audio.rush.playing and not boat._audio.luff.playing,
		"Los bucles se detienen al abandonar el mundo")
	world._scene_quitting = saved_quitting
	for value in boat._audio.values():
		if value is AudioStreamPlayer3D:
			value.bus = "Master"
	AudioServer.remove_bus(audio_bus)
	print("SAILBOAT_RENDER speed=", boat._fx_speed, " contact=", max_contact)
	for sailor in sailors:
		sailor._clear_sailing_ik()

## Save the authoritative berth through disconnect, movement, new peer IDs, and JSON restart.
func persistent_riders() -> void:
	var net = root.get_node("NetworkManager")
	net.is_host = true
	net.is_connected = true
	net.is_dedicated_server = true
	var shirt = Item.create("Camiseta", "clothing", .3)
	shirt.reduce_durability(1.0)
	shirt.set_meta("clothing_color", Color(.25, .5, .75))
	var cargo := [shirt.to_dict(), Item.create("Trapos", "resource", .05, 3).to_dict()]
	for scenario: String in ["sloop-helm", "sloop-crew", "aurora-deck", "aurora-crew", "aurora-bunk",
			"gelliswick-helm", "gelliswick-crew", "gelliswick-engine", "gelliswick-bunk", "gelliswick-rest"]:
		var world := PersistentWorld.new()
		root.add_child(world)
		current_scene = world
		world.net = net
		net.players.clear()
		var hull_type := scenario.get_slice("-", 0)
		var vessel_id: String = {"sloop":"eastsail", "aurora":"eastlarge", "gelliswick":"eastfish"}[hull_type]
		var script_name: String = {"sloop":"Sailboat", "aurora":"LargeSailboat", "gelliswick":"Gelliswick"}[hull_type]
		var ship = load("res://scripts/%s.gd" % script_name).new()
		ship.boat_id = vessel_id
		world.add_child(ship)
		ship.set_process(false)
		ship.set_physics_process(false)
		world.east_boats[ship.boat_id] = ship
		ship.position = OPEN_WATER
		var shore := Vector3(514, .7, 684)
		var cid: String = "persist-" + scenario
		net.players[42] = {"client_id": cid, "name": scenario, "pos": OPEN_WATER, "anim": "idle"}
		world._spawn_server_proxy(42)
		var proxy: Node3D = world.server_proxies[42]
		proxy.set_meta("client_id", cid)
		proxy.set_meta("saved_inventory", cargo.duplicate(true))
		proxy.set_meta("saved_health", 83.0)
		if scenario.ends_with("-crew"):
			ship.crew[1] = 42
			ship.crew_return[42] = shore
		else:
			ship.occupant = 42
			ship.return_position = shore
		if scenario == "aurora-deck":
			ship.occupant_standing = true
			ship._stand_offset = Vector3(0, 1.0, 3.55)
			ship.request_action(42, "lights_on")
		elif scenario == "aurora-crew":
			ship.request_action(42, "stand")
			ship.accept_input(42, Vector2(-.45, -2.60))
			check(ship.standing_offset(42).is_finite() and not ship.occupant_standing,
				"A passenger walks independently without claiming an empty wheel")
		elif scenario == "gelliswick-crew":
			ship.crew_offsets[42] = ship.Deck.HELM
		elif scenario == "gelliswick-rest":
			ship.occupant_standing = true
			ship._stand_offset = Vector3(-1.25,12.62,8.3)
			ship.request_action(42, "deck_sleep")
			check(ship.is_sleeping_aboard(42) and ship.free_bunk() == 0, "Server accepts a rest on the upper deck")
		elif scenario == "gelliswick-engine":
			ship.occupant_standing = true
			ship._stand_offset = Vector3(0, ship.Deck.DECK, ship.Deck.HELM.z)
		elif scenario.ends_with("-bunk"):
			ship.cabin_lights = false
			ship.sleepers[42] = {"bunk": 1, "seconds": 17.0}
			proxy.set_meta("saved_sleeping", true)
			ship.request_action(42, "lights_on")
			check(not ship.cabin_lights, "A sleeping sailor cannot switch on the cabin from a bunk")
		ship._sync_authoritative_position()
		var local: Vector3 = ship.to_local(proxy.global_position)
		net.players[42]["offline"] = true
		world._on_remote_player_disconnected(42)
		check(ship.carries(42) and world.proxy_by_client_id.get(cid) == proxy,
			scenario + ": disconnect keeps the persistent body aboard")
		if not ship.carries(42):
			world._scene_quitting = true
			world._quit_final_sent = true
			world.free()
			continue
		ship.position += Vector3(15, 0, 8)
		ship.rotation.y += .6
		ship._sync_authoritative_position()
		check(proxy.global_position.distance_to(ship.to_global(local)) < .01,
			scenario + ": the disconnected body follows the moving and turning hull")
		var saved: Dictionary = JSON.parse_string(JSON.stringify(world._collect_server_players()))
		check(saved[cid].get("sailboat", {}).get("boat_id", "") == ship.boat_id,
			scenario + ": the JSON save records the vessel and berth")
		net.players.erase(42)
		net.players[77] = {"client_id": cid, "name": scenario, "pos": Vector3.ZERO}
		check(world._match_proxy_to_client(77, cid) and ship.carries(77) and not ship.carries(42),
			scenario + ": reconnect binds the same berth to the new connection")
		await process_frame
		check(world.server_proxies[77] == proxy and proxy.global_position.distance_to(ship.to_global(local)) < .01
			and float(proxy.get_meta("saved_health")) == 83.0 and proxy.get_meta("saved_inventory") == cargo,
			scenario + ": reconnect keeps the current hull position, health, and equipment")
		check(world.restored_inventory.get(77) == cargo,
			scenario + ": the new peer receives the worn clothing, tint and stack intact")
		if scenario.ends_with("-bunk"):
			check(ship.sleepers.has(77) and not ship.sleepers.has(42) and int(ship.sleepers[77].bunk) == 1,
				"The sleeping sailor reclaims the same bunk without duplicating its reservation")
		var hull: Dictionary = JSON.parse_string(JSON.stringify(ship.save_state()))
		saved = JSON.parse_string(JSON.stringify(world._collect_server_players()))
		world.server_proxies.clear()
		world.proxy_by_client_id.clear()
		proxy.free()
		net.players.clear()
		world._server_saved_players = saved
		var vessel_script = ship.get_script()
		ship.free()
		ship = vessel_script.new()
		ship.boat_id = vessel_id
		world.add_child(ship)
		ship.set_process(false)
		ship.set_physics_process(false)
		world.east_boats[ship.boat_id] = ship
		ship.restore_state(hull)
		if scenario.begins_with("aurora"):
			check(ship.cabin_lights == (scenario == "aurora-deck"),
				scenario + ": JSON restart restores the cabin switch before any sailor reconnects")
		world.call("_restore_saved_sailors")
		check(world.proxy_by_client_id.has(cid), scenario + ": restart recreates the offline sailor aboard")
		if world.proxy_by_client_id.has(cid):
			proxy = world.proxy_by_client_id[cid]
			var parked_id: int = int(proxy.get_meta("peer_id"))
			check(parked_id < -1 and ship.carries(parked_id) and float(proxy.get_meta("proxy_health")) == 83.0,
				"Offline bodies retain their health and cannot collide with real connection IDs or the absent-player sentinel")
			ship.position += Vector3(-9, 0, 12)
			ship.rotation.y -= .4
			ship._sync_authoritative_position()
			net.players.erase(parked_id)
			net.players[88] = {"client_id": cid, "name": scenario, "pos": Vector3.ZERO}
			check(world._match_proxy_to_client(88, cid) and ship.carries(88)
				and proxy.global_position.distance_to(ship.to_global(local)) < .01,
				scenario + ": reconnect after restart follows the vessel's new position")
			await process_frame
			check(world.restored_inventory.get(88) == JSON.parse_string(JSON.stringify(cargo)),
				scenario + ": restart preserves the full inventory sent on reconnect")
			if scenario == "gelliswick-rest":
				check(ship.is_sleeping_aboard(88) and ship.wake_up(88) and ship.standing_offset(88).distance_to(local) < .01,
					"Restored deck sleeper wakes at the same height, without reserving a cabin")
			if scenario.ends_with("-bunk"):
				check(ship.sleepers.has(88) and int(ship.sleepers[88].bunk) == 1,
					"The restored bunk survives a server restart")
			net.players.erase(88)
			net.players[99] = {"client_id": cid, "name": scenario, "pos": Vector3.ZERO}
			check(world._match_proxy_to_client(99, cid), scenario + ": a new connection can arrive before the old disconnect")
			world._on_remote_player_disconnected(88)
			check(ship.carries(99) and not ship.carries(88) and world.server_proxies[99] == proxy,
				scenario + ": the late disconnect cannot detach the reclaimed sailor")
			await process_frame
			if scenario.ends_with("-crew"):
				ship._leave_crew(99, true)
			else:
				ship.exit_position = shore
				ship._release_passenger()
			check(world._collect_server_players()[cid].get("sailboat", {}).is_empty(),
				scenario + ": disembarking clears the saved vessel attachment")
			ship.restore_rider(99, saved[cid].sailboat)
			if scenario == "aurora-deck":
				var older: Dictionary = saved[cid].sailboat.duplicate()
				for offset in [[-.15, .60, 1.70], [.18, .60, 4.25], [.42, .60, 2.85]]:
					older.offset = offset
					var ok: bool = ship.restore_rider(99, older)
					var feet: Vector3 = ship.standing_offset(99)
					check(ok and is_equal_approx(feet.z, offset[2]) and is_equal_approx(feet.y, ship.CABIN_SOLE)
						and ship.boat_local_walkable(Vector2(feet.x, feet.z)), "Pre-refit cabin save moves onto the aisle: %s" % feet)
			proxy.set_meta("proxy_dead", true)
			proxy.set_meta("saved_health", 0.0)
			world._on_remote_player_disconnected(99)
			check(not ship.carries(99) and world._collect_server_players()[cid].get("sailboat", {}).is_empty(),
				scenario + ": a dead character cannot reclaim a living sailor's berth")
		world._scene_quitting = true
		world._quit_final_sent = true
		world.free()
	net.is_connected = false
	net.players.clear()
	print("SAIL_PERSISTENCE_ERRORS=", errors)
	quit(int(errors > 0))

func wait_for(condition: Callable, seconds: float, label: String) -> bool:
	var deadline := Time.get_ticks_msec() + int(seconds * 1000)
	while not condition.call() and Time.get_ticks_msec() < deadline:
		await create_timer(.025).timeout
	var ok := bool(condition.call())
	check(ok, label)
	return ok

## Use the visible inventory action and send the resulting bottle and stats to the server.
func network_drink(world, actor, bottle, location: String) -> void:
	actor.stats.thirst = 20.0
	var water_before: float = bottle.durability
	var hud = world.hud
	hud.toggle_inventory()
	var screen = hud.survival_inventory
	screen.open_actions({"item": bottle}, Vector2(20, 20))
	for index in screen.menu.item_count:
		if screen.menu.get_item_text(index) == "Beber":
			screen.menu.id_pressed.emit(screen.menu.get_item_id(index))
			break
	screen.menu.hide()
	check(actor._consumption_pending, "ENet: the inventory starts drinking " + location)
	await wait_for(func(): return not actor._consumption_pending, 12, "ENet: the sip finishes " + location)
	check(actor.stats.thirst > 20.0 and is_equal_approx(bottle.durability, water_before - 25.0),
		"ENet: drinking restores thirst and consumes one quarter of the bottle " + location)
	world._sync_local_player_inventory()
	await create_timer(.15).timeout

## Exercise Aurora's accepted equipment, consumption, and bunk transitions through real RPCs.
## The graphical cruiser fixture covers keys and bone poses; this pair checks
## that equipment waits for authority and that walking reaches the server's bunk.
func cruiser_network_actions(world, boat, actor, server: bool, counts: Dictionary) -> void:
	var net = world.net
	var day := DayNightCycle.new()
	# Start both peers at noon, then change only the server's clock.
	day.fixed_time = true
	world.day_cycle = day
	world.add_child(day)
	day.set_process(false)
	if server:
		print("CRUISER_NETWORK_READY")
		var stood := false
		var slept := false
		var woke := false
		var received_sips := {}
		var gestures := {}
		var received_catch := false
		var received_meal := false
		var received_bite := false
		var deadline := Time.get_ticks_msec() + 105000
		var moved_offline := false
		while Time.get_ticks_msec() < deadline:
			# Sunset after the initial hello, while Aurora is empty and not sending motion.
			if not net.cruiser_peers.is_empty() and counts.gone == 0:
				day.time_of_day = GameConst.NIGHT_START
			boat._physics_process(.05)
			var state: Dictionary = net.players.get(boat.occupant, {})
			if state.get("anim") in ["drink", "eat"]:
				var place := "helm" if not boat.occupant_standing else ("cabin" if boat.is_sheltered(boat._stand_offset) else "deck")
				gestures[place + ":" + state.anim] = state.get("held_item", "")
			stood = stood or boat.occupant_standing
			slept = slept or not boat.sleepers.is_empty()
			woke = woke or (slept and boat.sleepers.is_empty() and boat.occupant_standing)
			for proxy in world.server_proxies.values():
				var ate: bool = received_meal and float(proxy.get_meta("saved_hunger", 0.0)) > 85.0
				if float(proxy.get_meta("saved_thirst", 0.0)) <= 20.0:
					continue
				for item in proxy.get_meta("saved_inventory", []):
					if item.get("name") == "Pez crudo" and int(item.quantity) == 1:
						received_catch = true
					if item.get("name") == "Pez cocinado" and int(item.quantity) == 1:
						received_meal = received_catch
						ate = false
					if item.get("name") == "Botella de agua":
						var remaining := int(item.get("durability", 100.0))
						if remaining in [75, 50, 25]:
							received_sips[remaining] = true
				received_bite = received_bite or ate
			if counts.gone > 0 and not moved_offline:
				moved_offline = true
				day.time_of_day = GameConst.SUNRISE_END
				check(boat.occupant != 0 and world.proxy_by_client_id.has("sailing-test-cruiser"),
					"ENet: disconnect keeps the sailor aboard as a persistent body")
				boat.position += Vector3(5, 0, 7)
			if counts.connected >= 3 and counts.gone >= 3:
				break
			await create_timer(.05).timeout
		check(stood and slept and woke,
			"ENet: server accepted leaving the wheel, sleeping in a bunk, and waking (%s/%s/%s)" % [stood, slept, woke])
		check(boat.cabin_lights and not boat.position_lights,
			"ENet: sunrise changes only the running lights on the dedicated server")
		check(received_sips.size() == 3, "ENet: the server received all three sips with restored thirst and reduced water: %s" % [received_sips.keys()])
		check(gestures == {"helm:drink": "Botella de agua", "deck:drink": "Botella de agua",
				"cabin:drink": "Botella de agua", "cabin:eat": "Pez cocinado"},
			"ENet: the vessel preserves each gesture and its public prop instead of rowing: %s" % gestures)
		check(received_meal, "ENet: the dedicated inventory records the catch and then the meal without a rendered sailor")
		check(received_bite, "ENet: eating removes the fish and restores hunger on the server")
		check(counts.gone >= 3 and boat.occupant != 0 and boat.sleepers.size() == 1
			and world.proxy_by_client_id.size() == 1 and boat.sleepers.has(boat.occupant),
			"ENet: repeated reconnects retain one body in the same bunk (connections=%d, gone=%d, bunks=%d, bodies=%d)" %
			[counts.connected, counts.gone, boat.sleepers.size(), world.proxy_by_client_id.size()])
		return
	if not await wait_for(func(): return net.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED,
			8, "ENet: cruiser client connected"):
		return
	net.is_connected = true
	var id: int = net.get_my_id()
	net.request_rowboat.rpc_id(1, "east:hello")
	net.request_rowboat.rpc_id(1, "eastlarge:hello")
	if not await wait_for(func(): return net.east_boat_states.has("eastlarge"), 5, "ENet: cruiser snapshot received"):
		return
	var lanterns: Node3D = boat.visual.find_child("PositionLights", true, false)
	var cabin: Node3D = boat.visual.find_child("CabinLights", true, false)
	await wait_for(func(): return boat.position_lights and lanterns.visible and not day.is_dark() and boat.occupant == 0,
		3, "ENet: an observer sees the empty boat light up at server dusk despite local noon")
	boat.deck_command("lights_on")
	await create_timer(.3).timeout
	net.request_rowboat.rpc_id(1, "eastlarge:enter")
	if not await wait_for(func(): return actor.rowing_boat == boat, 5, "ENet: the player boards the wheel"):
		return
	check(not cabin.visible and not boat.cabin_lights, "ENet: the pre-boarding light request was rejected")
	# TestWorld skips Main's process loop. Send real 20 Hz pose updates as
	# well as inventory snapshots, which do not carry the temporary prop.
	world._has_received_spawn_pos = true
	var poses := Timer.new()
	world.add_child(poses)
	poses.timeout.connect(world._sync_local_player_state)
	poses.start(.05)
	actor.set_process(true)
	actor.set_physics_process(true)
	actor.stats.sleep = 100.0
	actor.stats.energy = 100.0
	world.hud = preload("res://scripts/HUD.gd").new()
	world.add_child(world.hud)
	world.hud.setup(actor, day, world)
	world.hud.set_process(false)
	check(actor.inventory.add_item(Item.create("Botella de agua", "water", .5, 1, 20.0)),
		"ENet: carry a bottle aboard")
	var bottle = actor.inventory.items.back()
	await network_drink(world, actor, bottle, "at the helm")
	boat.deck_command("lights_on")
	check(not cabin.visible, "ENet: the cabin waits for authority before illuminating")
	await wait_for(func(): return cabin.visible and lanterns.visible, 3,
		"ENet: the accepted switch illuminates the cabin without disabling the sidelights")
	await create_timer(.3).timeout
	boat.deck_command("lights_on")
	check(actor.receive_pickup_item(Fixtures.ItemScript.create("Rifle francotirador", "weapon_rifle", 4.0, 1, 0.0)),
		"ENet: receive a shoulder weapon")
	# Boarding and helm changes share the server's action cooldown.
	await create_timer(.3).timeout
	check(actor.use_back_item() and actor.get_held_item() == null and not actor._boat_standing,
		"ENet: the equipment request leaves inventory unchanged before the standing reply")
	if not await wait_for(func(): return actor._boat_standing and actor._has_rifle_equipped(), 4,
			"ENet: the accepted standing reply equips the selected weapon"):
		return
	actor._store_held_item()
	await network_drink(world, actor, bottle, "on deck")
	check(boat.cabin_lights, "ENet: repeating the same light command does not toggle it back")
	boat.deck_command("troll")
	if not await wait_for(func(): return boat._station_action == "troll", 3, "ENet: the stern line deploys after authority accepts"):
		return
	check(not actor.inventory.has_item_name("Pez crudo"), "ENet: no fish before the reel-in")
	if not await wait_for(func(): return actor.inventory.get_item_count("Pez crudo") == 1, 16,
			"ENet: the server grants a single catch"):
		return
	net.request_rowboat.rpc_id(1, "eastlarge:galley:%d" % (actor.inventory.items.size() - 1))
	await create_timer(.45).timeout
	check(boat._station_action.is_empty() and not actor.inventory.has_item_name("Pez cocinado"),
		"ENet: a direct cooking request from the stern is rejected")
	for point: Vector2 in [Vector2(.45, -5.1), Vector2(.45, -1.25), Vector2(.55, .75),
			Vector2(.55, 1.45), Vector2(.20, 1.70), Vector2(.65, 2.20), Vector2(.55, 2.85),
			Vector2(.36, 3.08), Vector2(.15, 3.20), Vector2(.07, 3.30), Vector2(0, 3.55)]:
		actor._boat_local_offset = point
		if not await wait_for(func(): return Vector2(boat._stand_offset.x, boat._stand_offset.z).distance_to(point) < .04,
				2, "ENet: server confirms deck position %s" % point):
			return
		if point == Vector2(.20, 1.70):
			boat.deck_command("galley")
			if not await wait_for(func(): return boat._station_action == "galley", 3, "ENet: galley starts at the validated walking offset"):
				return
			if not await wait_for(func(): return actor.inventory.has_item_name("Pez cocinado"), 14,
					"ENet: cook the catch directly on the stove"):
				return
			check(actor.inventory.get_item_count("Pez cocinado") == 1 and not actor.inventory.has_item_name("Pez crudo"),
				"ENet: exactly one cooked meal replaces one raw catch")
	net.request_rowboat.rpc_id(1, "eastlarge:sails_raise")
	if not await wait_for(func(): return boat.velocity.length() > .75, 10,
			"ENet: Aurora sails with the player beside the cabin bunk"):
		return
	await network_drink(world, actor, bottle, "in the cabin while sailing")
	check(boat.can_sleep(id), "ENet: the cabin prompt recognizes a reachable bunk")
	actor._boat_sleep_key_pressed()
	if not await wait_for(func(): return actor.is_sleeping and boat.is_sleeping_aboard(id), 4,
			"ENet: the cabin request receives the sleeping snapshot"):
		return
	var stable := true
	var until := Time.get_ticks_msec() + 750
	while Time.get_ticks_msec() < until:
		stable = stable and actor.is_sleeping and actor.is_sleeping_on_bed and boat.is_sleeping_aboard(id)
		await process_frame
	check(stable and bool(boat.rider_pose(actor).get("bunk", false)),
		"ENet: a fully rested player keeps the visible bunk pose while sailing over repeated snapshots")
	actor._boat_sleep_key_pressed()
	await wait_for(func(): return not actor.is_sleeping and not boat.is_sleeping_aboard(id) and actor._boat_standing,
		4, "ENet: waking releases the bunk and restores walking")
	check(not actor.is_crouching and boat.is_sheltered(boat.to_local(actor.global_position)),
		"ENet: the waking player stands upright in the cabin")
	stable = true
	until = Time.get_ticks_msec() + 750
	while Time.get_ticks_msec() < until:
		stable = stable and not actor.is_sleeping and actor._boat_standing and not boat.is_sleeping_aboard(id)
		await process_frame
	check(stable, "ENet: repeated post-wake snapshots keep walking enabled")
	for sleeping in [false, true]:
		if sleeping:
			actor.stats.sleep = 20.0
			actor.stats.energy = 20.0
			actor._boat_sleep_key_pressed()
			if not await wait_for(func(): return actor.is_sleeping and boat.is_sleeping_aboard(net.get_my_id()), 4,
					"ENet: sleep before disconnecting in the cabin"):
				return
		actor.stats.health = 73.0
		actor.stats.thirst = 55.0
		if not sleeping:
			actor.stats.hunger = 45.0
		# Use the real payload, including all worn pockets and back slots.
		# A single equipped_clothing string loses capacity on reconnect.
		var item_count: int = actor.inventory.items.size()
		world._sync_local_player_inventory()
		await create_timer(.3).timeout
		var previous: int = net.get_my_id()
		boat.set_physics_process(false)
		boat.set_process(false)
		actor.set_physics_process(false)
		net.peer.close()
		net.is_connected = false
		root.get_multiplayer().multiplayer_peer = null
		await create_timer(.4).timeout
		actor.end_rowing(OPEN_WATER)
		# The next connection starts with a fresh client's presentation and stats.
		actor.stop_sleep()
		boat._local_bunk = false
		boat.cabin_lights = false
		actor.stats.health = 100.0
		actor.stats.sleep = 100.0
		actor.stats.energy = 100.0
		net.east_boat_states.clear()
		net.players.clear()
		check(_open_connection(net, false) == OK, "ENet: reopen the connection")
		root.get_multiplayer().multiplayer_peer = net.peer
		if not await wait_for(func(): return net.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED,
				5, "ENet: reconnect transport is ready"):
			return
		net.is_connected = true
		boat.set_process(true)
		boat.set_physics_process(true)
		actor.set_physics_process(true)
		net.request_rowboat.rpc_id(1, "east:hello")
		net.request_rowboat.rpc_id(1, "eastlarge:hello")
		if not await wait_for(func(): return (boat.carries(net.get_my_id()) and actor.rowing_boat == boat
				and actor.stats.health < 80), 7, "ENet: saved character and berth reach the new client"):
			return
		check(net.get_my_id() != previous and not boat.carries(previous)
			and actor.global_position.distance_to(boat.rider_position(net.get_my_id())) < .2
			and actor.inventory.items.size() == item_count,
			"ENet: reconnect follows the moved vessel without duplicating the character or losing inventory (%d/%d)" %
			[actor.inventory.items.size(), item_count])
		check(actor.inventory.get_item_count("Pez cocinado") == (0 if sleeping else 1) and not actor.inventory.has_item_name("Pez crudo"),
			"ENet: reconnect neither loses the cooked meal nor restores it after eating")
		check(cabin.visible and not lanterns.visible,
			"ENet: a new connection receives the saved switch and current daylight")
		if sleeping:
			check(actor.is_sleeping and actor.is_sleeping_on_bed and boat.is_sleeping_aboard(net.get_my_id())
				and actor.stats.sleep < 30 and actor._sleep_recovery_needed,
				"ENet: the reconnecting sailor remains visibly asleep in the bunk (%s/%s/%s, rest=%.2f, recovery=%s)" %
				[actor.is_sleeping, actor.is_sleeping_on_bed, boat.is_sleeping_aboard(net.get_my_id()),
				actor.stats.sleep, actor._sleep_recovery_needed])
		else:
			check(actor._boat_standing and boat.is_sheltered(boat.to_local(actor.global_position)),
				"ENet: the reconnecting sailor can walk inside the moving cabin")
			var meal = actor.inventory.items.filter(func(it): return it.item_name == "Pez cocinado")
			if meal.is_empty():
				return
			var hunger: float = actor.stats.hunger
			world.hud.toggle_inventory()
			var screen = world.hud.survival_inventory
			screen.open_actions({"item": meal[0]}, Vector2(20, 20))
			for index in screen.menu.item_count:
				if screen.menu.get_item_text(index) == "Comer":
					screen.menu.id_pressed.emit(screen.menu.get_item_id(index))
					break
			screen.menu.hide()
			check(actor._consumption_pending, "ENet: Comer starts on the restored meal")
			await wait_for(func(): return not actor._consumption_pending, 6, "ENet: finish eating while sailing")
			check(actor.stats.hunger > hunger and not actor.inventory.has_item_name("Pez cocinado"),
				"ENet: the restored meal can be eaten in the cabin")
			await create_timer(.3).timeout

## Same ENet transport as the skipper test, but with a second human at
## the wheel. Neither the passenger nor their jump may displace the helm.
func cruiser_network_passenger(world, boat, actor, server: bool, counts: Dictionary) -> void:
	var net = world.net
	if server:
		net.players[1] = {"pos": OPEN_WATER, "anim": "idle"}
		boat.occupant = 1
		boat.set_physics_process(true)
		print("CRUISER_PASSENGER_READY")
		if not await wait_for(func(): return boat._crew_count() == 1, 25, "ENet: passenger boarded"):
			return
		var rider := int(boat.crew[0])
		if not await wait_for(func(): return boat.standing_offset(rider).x > 1.8 and boat.standing_offset(rider).is_finite(),
				10, "ENet: passenger reaches the rail via the steps"):
			return
		if not await wait_for(func(): return not boat.carries(rider), 4, "ENet: crew slot released on jump"):
			return
		check(boat.is_at_helm(1) and boat.to_local(boat.crew_exit[rider]).x > 4.0
			and world.occupied_boat(rider) == null, "ENet: only the passenger ends up in the sea")
		await wait_for(func(): return boat.has_crew(rider) and boat.is_at_helm(1), 7, "ENet: swimmer reclaims a bench")
		await wait_for(func(): return counts.gone > 0, 5, "ENet: passenger received the boarding response")
		return
	if not await wait_for(func(): return net.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED,
			8, "ENet: passenger connected"):
		return
	check(not boat._authority() and not boat.can_board_from(boat.to_global(Vector3(3.5, -1.2, 0))),
		"ENet: the connecting passenger cannot take a local copy of the helm")
	net.is_connected = true
	var id: int = net.get_my_id()
	net.connection_succeeded.emit()
	if not await wait_for(func(): return boat.occupant == 1, 4, "ENet: occupied wheel received"):
		return
	net.request_rowboat.rpc_id(1, "eastlarge:enter")
	if not await wait_for(func(): return actor.rowing_boat == boat and boat.has_crew(id), 4, "ENet: aboard as passenger"):
		return
	world._has_received_spawn_pos = true
	var poses := Timer.new()
	world.add_child(poses)
	poses.timeout.connect(world._sync_local_player_state)
	poses.start(.05)
	actor.set_process(true)
	actor.set_physics_process(true)
	await create_timer(.3).timeout
	boat.request_toggle_stand()
	if not await wait_for(func(): return actor._boat_standing, 3, "ENet: a passenger can leave the bench"):
		return
	boat.deck_command("overboard")
	boat.request_toggle_stand()
	await create_timer(.3).timeout
	check(actor._boat_standing and boat.is_at_helm(1), "ENet: no jump through the cockpit or helm theft")
	for point in [Vector2(-.45, .1), Vector2(1.90, .1)]:
		actor._boat_local_offset = point
		if not await wait_for(func(): return boat.standing_offset(id).distance_to(
				Vector3(point.x, boat.boat_deck_height(point), point.y)) < .05, 4, "ENet: server accepts %s" % point):
			return
	var energy: float = actor.stats.energy
	boat.deck_command("overboard")
	check(actor.rowing_boat == boat and actor.stats.energy == energy, "ENet: no jump before authority replies")
	if not await wait_for(func(): return actor.rowing_boat == null and actor.is_jumping, 2, "ENet: accepted jump starts in the air"):
		return
	check(actor.stats.energy == energy - actor.jump_stamina_cost, "ENet: jump cost applied once")
	if not await wait_for(func(): return actor._is_swimming, 3, "ENet: the local passenger falls into the sea"):
		return
	await create_timer(.3).timeout
	boat.interact(actor)
	await wait_for(func(): return actor.rowing_boat == boat and not actor._boat_standing and not actor._is_swimming,
		4, "ENet: the swimmer boards a free seat")

func _open_connection(net, server: bool) -> Error:
	if "--websocket" in OS.get_cmdline_user_args():
		net.peer = WebSocketMultiplayerPeer.new()
		return net.peer.create_server(15574, "127.0.0.1") if server else net.peer.create_client("ws://127.0.0.1:15574")
	net.peer = ENetMultiplayerPeer.new()
	if server:
		net.peer.set_bind_ip("127.0.0.1")
		return net.peer.create_server(15574, 4)
	return net.peer.create_client("127.0.0.1", 15574)

## Real ENet or WebSocket peers exercise the existing RPCs, including an older coastal
## client which never announces sailing support. Run server, skipper, crew,
## and --legacy clients as separate processes on loopback port 15574.
func network_trial() -> void:
	var args := OS.get_cmdline_user_args()
	var server := "--net-server" in args
	var cruiser := "--cruiser" in args
	var crew_client := "--crew" in args
	var legacy := "--legacy" in args
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	var net = root.get_node("NetworkManager")
	var api := root.get_multiplayer()
	for signal_name in ["peer_connected", "peer_disconnected", "connected_to_server", "server_disconnected", "connection_failed"]:
		for connection in api.get_signal_connection_list(signal_name):
			api.disconnect(signal_name, connection.callable)
	world.net = net
	net.is_host = server
	net.is_connected = server
	net.is_dedicated_server = server
	# Main marks a pending join before loading the coast. This fixture opens
	# the socket afterwards, but the boats still need to subscribe on connect.
	world._mp_session = true
	net.players.clear()
	var counts := {"connected": 0, "gone": 0}
	# A swimmer approaching Aurora starts alongside, not inside the keel.
	var arrival := OPEN_WATER + Vector3(3.5, -1.2, 0) if cruiser else OPEN_WATER
	if server and _open_connection(net, true) != OK:
		check(false, "ENet: open loopback transport")
		quit(1)
		return
	if server:
		api.peer_connected.connect(func(id: int):
			counts.connected += 1
			var cid := "sailing-test-cruiser" if cruiser else "sailing-test-" + str(id)
			net.players[id] = {"client_id": cid, "pos": arrival, "anim": "idle", "name": "Sailing test"}
			if world.proxy_by_client_id.has(cid):
				for previous in net.players.keys():
					if previous != id and net.players[previous].get("client_id", "") == cid:
						net.players.erase(previous)
				world._match_proxy_to_client(id, cid)
				return
			var proxy := Node3D.new()
			world.add_child(proxy)
			proxy.position = arrival
			proxy.set_meta("peer_id", id)
			proxy.set_meta("client_id", cid)
			world.server_proxies[id] = proxy
		)
		api.peer_disconnected.connect(func(id: int):
			counts.gone += 1
			net._on_peer_disconnected(id)
		)
		net.player_disconnected.connect(world._on_remote_player_disconnected)
		api.multiplayer_peer = net.peer
	world.river_segments_data = [{"center": Vector3(250, .085, -307), "size": Vector2(150, 90), "yaw": 0.0}]
	var lake := Fixtures.BoatScript.new()
	lake.position = Vector3(260, .325, -280)
	lake.lake_center = Vector3(250, .085, -307)
	world.lake_rowboat = lake
	world.add_child(lake)
	var initial_lake := lake.position
	var boat
	var actor
	if not legacy:
		C.create(world, server)
		boat = world.east_boats.eastlarge if cruiser else world.east_boats.eastsail
		if not server and not cruiser:
			# This fixture drives RPC input directly; idle keyboard polling
			# would overwrite its steering packets with zero every 100 ms.
			boat.set_physics_process(false)
		if server:
			if cruiser:
				boat.release_tow()
				boat.autotrim = true
			boat.position = OPEN_WATER
			boat.rotation.y = aim(boat, 65, 270)
			boat.set_physics_process(false)
			wind(7.7, 270)
		else:
			actor = VisualPlayer.new() if cruiser else Fixtures.TestPlayer.new()
			world.player = actor
			world.add_child(actor)
			actor.position = arrival
	# Load the coast and sailor before starting the WebSocket handshake.
	# Synchronous mesh loading can otherwise block polling past its timeout.
	if not server:
		if _open_connection(net, false) != OK:
			check(false, "ENet: connect to loopback")
			quit(1)
			return
		api.multiplayer_peer = net.peer
	if cruiser and crew_client:
		await cruiser_network_passenger(world, boat, actor, server, counts)
	elif cruiser:
		await cruiser_network_actions(world, boat, actor, server, counts)
	elif server:
		print("SAIL_NETWORK_READY")
		var first := 0
		var sailed := false
		var exchanged := false
		var unauthorized_input := false
		var had_crew := false
		var started := false
		var deadline := Time.get_ticks_msec() + 30000
		while Time.get_ticks_msec() < deadline:
			if boat.occupant != 0 and first == 0:
				first = boat.occupant
			started = started or boat._crew_count() > 0
			if started:
				boat._physics_process(.05)
			had_crew = had_crew or boat._crew_count() > 0
			sailed = sailed or boat.position.distance_to(OPEN_WATER) > 2
			exchanged = exchanged or (boat.occupant != 0 and boat.occupant != first)
			if not exchanged and boat.occupant == first:
				unauthorized_input = unauthorized_input or absf(boat.rudder) > .04
			if counts.connected >= 3 and counts.gone >= 3:
				break
			await create_timer(.05).timeout
		check(had_crew and sailed, "ENet: tripulación sincronizada y movimiento del servidor")
		check(exchanged, "ENet: intercambio del timón entre dos clientes")
		check(not unauthorized_input, "ENet: el pasajero no puede dirigir el barco")
		check(boat.occupant != 0 and boat._crew_count() == 1 and net.sailboat_peers.is_empty(),
			"ENet: los dos navegantes desconectados siguen a bordo sin controlar el barco")
		var saved: Dictionary = world._collect_server_players()
		check(saved.size() == 3, "Las desconexiones conservan los tres personajes")
	else:
		if not await wait_for(func(): return net.peer.get_connection_status() == MultiplayerPeer.CONNECTION_CONNECTED,
				8, "ENet: conexión al servidor"):
			quit(1)
			return
		net.is_connected = true
		var id: int = net.get_my_id()
		if legacy:
			net.request_rowboat.rpc_id(1, "east:hello")
			await create_timer(10).timeout
			check(not net.east_boat_states.has("eastsail") and lake.position.distance_to(initial_lake) < .01,
				"Un cliente costero antiguo no recibe el velero ni mueve su bote del lago")
		else:
			net.request_rowboat.rpc_id(1, "eastsail:hello")
			await wait_for(func(): return net.east_boat_states.has("eastsail"), 5, "Se recibe el estado inicial del velero")
			if crew_client:
				await wait_for(func(): return boat.occupant != 0, 6, "El patrón ocupa el timón")
			net.request_rowboat.rpc_id(1, "eastsail:enter")
			await wait_for(func(): return actor.rowing_boat == boat and world.occupied_boat(id) == boat,
				5, "El cliente queda sentado en su plaza")
			var stale: Dictionary = net.east_boat_states.get("eastsail", {}).duplicate(true)
			await create_timer(.3).timeout
			if crew_client:
				net.rowboat_input.rpc_id(1, Vector2.ONE)
				await wait_for(func(): return boat.occupant == 0, 12, "El patrón cede el timón")
				net.request_rowboat.rpc_id(1, "eastsail:helm")
				await wait_for(func(): return boat.occupant == id, 4, "El pasajero toma el timón")
				var yaw: float = boat.rotation.y
				for frame in 40:
					net.rowboat_input.rpc_id(1, Vector2(.7, 0))
					await create_timer(.05).timeout
				check(absf(wrapf(boat.rotation.y - yaw, -PI, PI)) > .1,
					"El nuevo patrón gobierna el rumbo desde su cliente")
				net.request_rowboat.rpc_id(1, "eastsail:exit")
				await create_timer(.3).timeout
				check(boat.occupant == id, "El servidor rechaza bajar en mar abierto")
			else:
				net.request_rowboat.rpc_id(1, "eastsail:trim")
				await wait_for(func(): return boat._crew_count() > 0, 8, "Llega el otro tripulante")
				for frame in 150:
					net.rowboat_input.rpc_id(1, Vector2.ZERO)
					await create_timer(.05).timeout
					if boat.position.distance_to(OPEN_WATER) > 2 and boat.hoist > .9 and boat.autotrim:
						break
				check(boat.position.distance_to(OPEN_WATER) > 2 and boat.hoist > .9 and boat.autotrim,
					"El cliente ve el avance, la izada y el trimado (distancia %.2f m, izada %.2f, auto %s)" %
					[boat.position.distance_to(OPEN_WATER), boat.hoist, boat.autotrim])
				net.request_rowboat.rpc_id(1, "eastsail:helm")
				await wait_for(func(): return boat.occupant not in [0, id] and boat.has_crew(id),
					5, "El antiguo patrón conserva una plaza al ceder el timón")
				await wait_for(func(): return boat.occupant != id and bool(net.players.get(boat.occupant, {}).get("offline", false)),
					6, "El patrón desconectado permanece a bordo")
				net.request_rowboat.rpc_id(1, "eastsail:helm")
				await wait_for(func(): return boat.occupant == id and boat._crew_count() == 1,
					4, "El tripulante restante recupera el timón conservando al desconectado en su plaza")
				boat.apply_network_state(stale)
				check(boat.occupant == id and boat._crew_count() == 1 and actor.rowing_boat == boat,
					"Un estado atrasado no expulsa ni duplica a la tripulación")
				net.sync_rowboat({"boat_id": "east_unknown", "seq": 99999, "pos": Vector3.ZERO})
				check(lake.position == initial_lake, "Un identificador desconocido no se aplica al bote del lago")
	world._scene_quitting = true
	world._quit_final_sent = true
	net.is_connected = false
	net.peer.close()
	net.peer = null
	api.multiplayer_peer = null
	print("SAIL_NETWORK_ERRORS=", errors)
	world.free()
	quit(int(errors > 0))
