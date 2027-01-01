extends StaticBody3D

const Coast = preload("res://scripts/EastCoast.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
const HullContact = preload("res://scripts/BoatCollision.gd")
const West = preload("res://scripts/WestTerrain.gd")
const FLOAT_OFFSET := .2
const Swell := preload("res://scripts/SeaSwell.gd")
const CYCLE := 2.0
const MAX_SPEED := 3.2
const HULL_MARGIN := 3.0
const BOARD_REACH := 4.6
const WATER_Y := FLOAT_OFFSET
const STAND_Y := 0.5
const COMPANION_SEAT := Vector3(0, 0.5, 1.55)
const COMPANION_REACH := 9.0
# El sync_player_state llega a ~20 Hz; 8 s sin actividad = transporte muerto.
const PEER_TIMEOUT_MS := GameConst.PEER_TIMEOUT_MS
const OAR_SPLASH_PATH := "res://objetocaeagua.mp3"
const WAKE_LOOP_PATH := "res://assets/audio/sailing/hull_rush_loop.wav"
# Half-width at y=.27, flare (dx/dy), longitudinal station, bow to stern.
# The sheer is considerably wider than the part actually cutting the water.
const SKIFF_SECTIONS := [Vector3(.17, 1.2, 2.18), Vector3(.57, .9, 1.33),
	Vector3(.71, .9, 0), Vector3(.69, .85, -1.3), Vector3(.58, .8, -2.45)]

# Lake, beach and tender share this rig. A dedicated hull never needs it.
static var _rowing_rig: PackedScene

var lake_center := Vector3.ZERO
var lake_size := Vector2(150, 90)
var lake_yaw := 0.0
var boat_id := "lake"
var destroyed := false
var sink_progress := 0.0
var _wreck_origin := Vector3.ZERO
var _wreck_hit := Vector3.ZERO
var _wreck_fx: Node3D
var occupant := 0
var reserved_by := 0
var pending_bot_restore := ""
var occupant_standing := false
var rowing_time := 0.0
var rowing := false
var speed := 0.0
var drift_velocity := Vector3.ZERO
var drift_yaw_rate := 0.0
var exit_position := Vector3.ZERO
var return_position := Vector3.ZERO
var world: Node
var visual: Node3D
var hull_swell := Transform3D.IDENTITY
var _water_seconds := 0.0
var _sea_surface: Swell.SurfaceSampler
var animation_player: AnimationPlayer
var passenger: Node3D
var companion_id := ""
var companion: Node3D
var companion_exit := Vector3.ZERO
var _axis := Vector2.ZERO
var _stand_offset := Vector3.ZERO
var _input_age := 0.0
var _send_timer := 0.0
var _exit_timer := 0.0
var _can_exit := false
var _network_position := Vector3.ZERO
var _network_yaw := 0.0
var _sequence := 0
var _last_sequence := -1
var _request_times: Dictionary = {}
var _surface_wake: MeshInstance3D
var _wake: GPUParticles3D
var _oar_splash_l: GPUParticles3D
var _oar_splash_r: GPUParticles3D
var _oar_audio: AudioStreamPlayer3D
var _oar_audio_remaining := 0.0
var _wake_audio: AudioStreamPlayer3D
var _fx_prev_pos := Vector3.ZERO
var _fx_speed := 0.0
var _fx_velocity := Vector3.ZERO
var _external_push := Vector3.ZERO
var _external_push_age := 999.0
var _hull_impact_cooldown := 0.0
var _bow_crests: Array[MeshInstance3D] = []
var _bow_flow := 0.0
var _bow_travel := 1.0
var _bow_foam: Array[GPUParticles3D] = []
var _bow_spray: Array[GPUParticles3D] = []
var _oar_foam: Array[GPUParticles3D] = []
var _oar_ripples: Array[GPUParticles3D] = []
var _oars: Array[Node3D] = []
var _blade_points := [Vector3(-1.283951, -0.863600, -1.250282), Vector3(1.264295, -0.852445, -1.235754)]
var _previous_blades: Array[Vector3] = []
var _blade_velocities := [Vector3.ZERO, Vector3.ZERO]
var _oar_pulling := [false, false]
var _foam_texture: Texture2D
var _ripple_texture: Texture2D

func _ready() -> void:
	world = get_parent()
	add_to_group("interactable")
	add_to_group("prop_collision")
	collision_layer = 1
	collision_mask = 0
	process_priority = 100
	_create_hull_collision()
	if not _dedicated():
		add_to_group("water_boats")
		visual = _create_visual()
		add_child(visual)
		var players := visual.find_children("*", "AnimationPlayer", true, false)
		if not players.is_empty():
			animation_player = players[0]
			animation_player.play("Animation")
			animation_player.pause()
		_create_hull_wash()
		_create_water_fx()
		# Neither hull nor wake belongs in the lake's cached reflection.
		for part in find_children("*", "GeometryInstance3D", true, false):
			part.layers = 1 << 17
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_fx_prev_pos = global_position
	_network_position = position
	_network_yaw = rotation.y
	if not _authority():
		if _networked():
			# Apply cached losses only after the subclass has fitted its
			# lights, glazing, interactable sensors and tow lines.
			ready.connect(_join_fleet, CONNECT_ONE_SHOT)
		else:
			world.net.connection_succeeded.connect(_join_fleet, CONNECT_ONE_SHOT)

func _create_hull_collision() -> void:
	_add_hull_box(Vector3(0, .49, .15), Vector3(1.95, .8, 5.3))

func _add_hull_box(center: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	col.shape = shape
	col.position = center
	add_child(col)

func _join_fleet() -> void:
	var state: Dictionary = world.net.rowboat_state if boat_id == "lake" \
		else world.net.east_boat_states.get(boat_id, {})
	if not state.is_empty():
		apply_network_state(state)
	if boat_id != "lake":
		world.net.request_rowboat.rpc_id(1, "east:hello")

func _visual_model() -> PackedScene:
	if _rowing_rig == null:
		_rowing_rig = load("res://assets/models/props/rowboat_animated.glb")
	return _rowing_rig

func _create_visual() -> Node3D:
	return _visual_model().instantiate()

func _remote_action(action: String) -> void:
	if _networked():
		world.net.request_rowboat.rpc_id(1, action if boat_id == "lake" else boat_id + ":" + action)

func _networked() -> bool:
	return world != null and world.get("net") != null and world.net.is_connected

func _authority() -> bool:
	# Loading the coast can finish before the client's registration handshake.
	return world == null or world.get("net") == null or world.net.is_host or not SaveGameHooks.is_multiplayer_world(world)

func _dedicated() -> bool:
	return world.get("net") != null and world.net.is_dedicated_server

func local_peer() -> int:
	return world.net.get_my_id() if _networked() else 1

func get_interaction_text(_actor = null) -> String:
	if occupant != 0:
		return "Bote ocupado"
	return "Bote reservado por un superviviente" if reserved_by != 0 else "Entrar en bote - [F]"

func nearby_ship() -> Node3D:
	var fleet = world.get("east_boats")
	if not fleet is Dictionary or has_method("rider_pose"):
		return null
	var nearest: Node3D
	var best := INF
	for id in ["eastlarge", "eastfish"]:
		var ship = fleet.get(id)
		if is_instance_valid(ship) and not ship.destroyed:
			var distance: float = ship.tender_distance(global_position)
			if distance <= ship.TOW_BREAK_DISTANCE and distance < best:
				nearest = ship
				best = distance
	return nearest

func _bot_proxy(peer_id: int) -> Node3D:
	if not _authority():
		return null
	var manager = world.get("survivor_bot_mgr")
	if manager == null or not manager.bots.has(peer_id):
		return null
	var proxy = manager.bots[peer_id].get("proxy")
	return proxy if is_instance_valid(proxy) else null

func reserve_for_bot(peer_id: int) -> bool:
	if destroyed or has_meta("towed_by_large"):
		return false
	var proxy := _bot_proxy(peer_id)
	if proxy == null or not _peer_alive(peer_id) or occupant not in [0,peer_id] or reserved_by not in [0,peer_id]:
		return false
	if proxy.global_position.distance_to(global_position)>30.0:
		return false
	if reserved_by==0:
		reserved_by=peer_id
		_send_state()
	return true

func release_reservation(peer_id: int) -> void:
	if _authority() and reserved_by==peer_id:
		reserved_by=0
		_send_state()

func can_board_from(pos: Vector3) -> bool:
	return not destroyed and pos.is_finite() and absf(pos.y - global_position.y) < 3.0 and Vector2(pos.x, pos.z).distance_to(Vector2(global_position.x, global_position.z)) <= BOARD_REACH

# Ranks boats a player could board from the same spot (pier berths overlap).
func boarding_distance(pos: Vector3) -> float:
	return Vector2(pos.x, pos.z).distance_to(Vector2(global_position.x, global_position.z))

# A finite offset means the rider boards on foot, not at a seat.
func _boarding_offset(_pos: Vector3) -> Vector3:
	return Vector3.INF

# Hull footprint (boat-local) where a drop lands on the deck, not in the water.
func deck_contains(local: Vector3) -> bool:
	return not destroyed and absf(local.x) <= 1.05 and absf(local.z - 0.15) <= 2.8 and local.y > 0.3

# Contact model used by the kinematic fleet. The rowboat family is not a
# rigid body: rowing, sailing, swelling, boarding and network interpolation
# remain authoritative. These hooks only add momentum exchange when two
# waterline hull capsules (or a moored buoy) actually meet.
func hull_contact_half_length() -> float:
	return 2.65

func hull_contact_radius() -> float:
	return .92

func hull_mass() -> float:
	return 280.0

func collision_velocity() -> Vector3:
	var result := global_basis.z * speed + drift_velocity
	if occupant != 0 and world != null:
		result += world.get_river_current_at(global_position)
	result.y = 0.0
	return result

func add_collision_velocity(delta_v: Vector3) -> void:
	if not delta_v.is_finite():
		return
	drift_velocity += delta_v
	drift_velocity.y = 0.0
	if drift_velocity.length() > 2.8:
		drift_velocity = drift_velocity.normalized() * 2.8

func add_collision_yaw_rate(delta_w: float) -> void:
	if is_finite(delta_w):
		drift_yaw_rate = clampf(drift_yaw_rate + delta_w, -1.1, 1.1)

func _fleet_boats() -> Array:
	var result: Array = []
	if world == null:
		return result
	var seen := {}
	var lake = world.get("lake_rowboat")
	if is_instance_valid(lake):
		result.append(lake)
		seen[lake.get_instance_id()] = true
	var fleet = world.get("east_boats")
	if fleet is Dictionary:
		for vessel in fleet.values():
			if is_instance_valid(vessel) and not seen.has(vessel.get_instance_id()):
				result.append(vessel)
				seen[vessel.get_instance_id()] = true
	elif is_instance_valid(world.get("east_rowboat")) and not seen.has(world.east_rowboat.get_instance_id()):
		result.append(world.east_rowboat)
	return result

func _hull_contacts_at(pos: Vector3, yaw: float, padding := 0.0) -> Array:
	var contacts: Array = []
	if not pos.is_finite() or not is_finite(yaw):
		return contacts
	var half_length := hull_contact_half_length()
	var radius := hull_contact_radius() + padding * .5
	for vessel in _fleet_boats():
		if vessel == self or not is_instance_valid(vessel) or not vessel.has_method("hull_contact_half_length") or vessel.destroyed:
			continue
		# Avoid the capsule solver for vessels moored kilometres away.
		var other: Vector3 = vessel.global_position
		var reach: float = half_length + vessel.hull_contact_half_length() + padding
		if absf(pos.x-other.x) > reach or absf(pos.z-other.z) > reach:
			continue
		var contact := HullContact.capsule_contact(pos, yaw, half_length, radius,
			other, vessel.rotation.y, vessel.hull_contact_half_length(),
			vessel.hull_contact_radius() + padding * .5)
		if not contact.is_empty():
			contact["other"] = vessel
			contacts.append(contact)
	# Kinematic boats do not use the aircraft's 3D sweep. Treat its keels
	# as fixed obstacles, never displacing the pilot's saved mooring.
	var plane = world.vessel_by_id(world.Cessna.ID) if world and world.has_method("vessel_by_id") else null
	if is_instance_valid(plane) and plane.afloat and not plane.destroyed:
		var contact := HullContact.float_contact(plane.global_transform,pos,yaw,half_length,radius+padding*.5)
		if not contact.is_empty():
			contacts.append(contact)
	# Marker buoys are client visuals, but their moorings are fixed world
	# obstacles. The constants are the authoritative positions on dedicated
	# servers too, where no CoastBuoy node exists.
	for xz: Vector2 in Supplies.BUOYS:
		var contact := HullContact.capsule_circle_contact(pos, yaw, half_length, radius,
			xz, HullContact.BUOY_RADIUS + padding * .5)
		if not contact.is_empty():
			contact["buoy"] = xz
			contacts.append(contact)
	return contacts

func _contacts_clear(pos: Vector3, yaw: float, padding := 0.0) -> bool:
	return _hull_contacts_at(pos, yaw, padding).is_empty()

func _move_collision_correction(offset: Vector3) -> bool:
	if not offset.is_finite() or offset.length_squared() < .00000001:
		return true
	var candidate := global_position + offset
	if not contains_hull_at(candidate, rotation.y, true):
		return false
	global_position = _float_at(candidate)
	return true

func _register_hull_impact(_strength: float) -> void:
	pass

func _hull_inertia() -> float:
	var length := hull_contact_half_length() * 2.0
	var beam := hull_contact_radius() * 2.0
	return hull_mass() * (length * length + beam * beam) / 12.0

func _apply_collision_torque(contact_pos: Vector3, impulse: Vector3) -> void:
	var r := contact_pos - global_position
	var torque := r.z * impulse.x - r.x * impulse.z
	add_collision_yaw_rate(torque / maxf(_hull_inertia(), 1.0) * .35)

func _resolve_hull_contacts(_delta: float) -> void:
	if not _authority() or world == null or not is_inside_tree():
		return
	for contact in _hull_contacts_at(global_position, rotation.y):
		var penetration := float(contact.get("penetration", 0.0))
		if penetration < .008:
			continue
		var normal: Vector3 = contact.get("normal", Vector3.ZERO)
		normal.y = 0.0
		if normal.length_squared() < .000001:
			continue
		normal = normal.normalized()
		var other = contact.get("other")
		var inv_self := 1.0 / maxf(hull_mass(), 1.0)
		var inv_other := 0.0 if other == null else 1.0 / maxf(other.hull_mass(), 1.0)
		var inv_total := inv_self + inv_other
		if inv_total <= 0.0:
			continue
		# Positional correction is mass-weighted and never drives either hull
		# into shallow water or the pier. If one side cannot move, the other
		# tries to absorb the remaining separation.
		var correction := minf(penetration + .012, .48)
		var self_share := correction * inv_self / inv_total
		var other_share := correction * inv_other / inv_total
		var self_moved := _move_collision_correction(normal * self_share)
		var other_moved := true
		if other != null and other_share > 0.0:
			other_moved = other._move_collision_correction(-normal * other_share)
		if not self_moved and other != null and other_share > 0.0:
			other._move_collision_correction(-normal * self_share)
		elif not other_moved:
			_move_collision_correction(normal * other_share)
		var va := collision_velocity()
		var vb: Vector3 = Vector3.ZERO if other == null else other.collision_velocity()
		var closing: float = (va - vb).dot(normal)
		if closing >= -.025:
			continue
		var restitution := .08 if other == null else .16
		var impulse_size: float = -(1.0 + restitution) * closing / inv_total
		var impulse: Vector3 = normal * impulse_size
		add_collision_velocity(impulse * inv_self)
		_apply_collision_torque(contact.get("contact", global_position), impulse)
		if other != null:
			other.add_collision_velocity(-impulse * inv_other)
			other._apply_collision_torque(contact.get("contact", other.global_position), -impulse)
		var impact := absf(closing) + penetration * 2.0
		if impact > .45 and _hull_impact_cooldown <= 0.0:
			_hull_impact_cooldown = .45
			_register_hull_impact(impact)
		# El barco embestido también debe oír y registrar el golpe.
		if other != null and impact > .45 and other._hull_impact_cooldown <= 0.0:
			other._hull_impact_cooldown = .45
			other._register_hull_impact(impact)

func accept_external_push(sender: int, direction: Vector3, intensity: float, actor_pos: Vector3) -> bool:
	if destroyed or not _authority() or not direction.is_finite() or not actor_pos.is_finite() or not is_finite(intensity):
		return false
	if sender == 0 or not _peer_alive(sender) or (has_method("carries") and bool(call("carries", sender))):
		return false
	direction.y = 0.0
	if direction.length_squared() < .04:
		return false
	if HullContact.capsule_surface_distance(global_position, rotation.y,
			hull_contact_half_length(), hull_contact_radius(), actor_pos) > .88:
		return false
	var depth := _hull_depth(actor_pos)
	var surface: float = world.get_river_surface_y_at(actor_pos)
	var supported: bool = actor_pos.y > surface + .25
	if not supported and depth > 1.18:
		return false
	var leverage := 1.0 if supported else (.68 if depth > .62 else 1.0)
	_external_push = direction.normalized() * clampf(intensity, 0.0, 1.0) * leverage
	_external_push_age = 0.0
	return true

func _apply_external_push(delta: float) -> void:
	_external_push_age += delta
	if _external_push_age > .34:
		_external_push = Vector3.ZERO
	if _external_push.is_zero_approx():
		return
	# 125 N-ish normalized impulse: light rowboats answer clearly, while the
	# 950 kg sloop only gathers steerage after a sustained push.
	add_collision_velocity(_external_push * (125.0 / maxf(hull_mass(), 1.0)) * delta)

func companion_seat() -> Vector3:
	return COMPANION_SEAT

func return_position_for(_peer_id: int) -> Vector3:
	return return_position

func release_disconnected_peer(peer_id: int) -> void:
	if not _authority() or occupant != peer_id:
		return
	exit_position = global_position if _occupant_dead() else return_position
	_release_passenger()
	_send_state()

func interact(actor: Node) -> void:
	if actor == null or actor.get("is_dead") == true or not can_board_from(actor.global_position):
		return
	if actor.get("is_sleeping") == true or actor.get("_interact_busy") == true or actor.get("_consumption_pending") == true:
		return
	if occupant == 0 and actor.get_held_item() != null:
		actor._store_held_item()
		if actor.get_held_item() != null:
			actor.notice.emit("Guarda el objeto de las manos antes de entrar en el bote.")
			return
	if _authority():
		request_action(local_peer(), "enter")
	else:
		_remote_action("enter")

func request_exit() -> void:
	if _authority():
		request_action(local_peer(), "exit")
	else:
		_remote_action("exit")

func request_toggle_stand() -> void:
	# Empty hands before asking to sit; a full inventory/back can refuse storage.
	if occupant_standing:
		var actor := _actor_for(local_peer())
		if actor != null and not actor.prepare_to_row():
			return
	if _authority():
		request_action(local_peer(), "stand")
	else:
		_remote_action("stand")

func _actor_for(peer_id: int) -> Node3D:
	if peer_id == local_peer() and world.get("player") != null:
		return world.player
	return world.remote_players.get(peer_id) if world.get("remote_players") != null else null

func _peer_alive(peer_id: int) -> bool:
	var bot := _bot_proxy(peer_id)
	if bot != null:
		return not bool(bot.get_meta("proxy_dead",false)) and float(bot.get_meta("proxy_health",100.0))>0.0
	if not _networked():
		return peer_id == 1 and world.player != null and not world.player.is_dead
	if not world.net.players.has(peer_id):
		return false
	var data: Dictionary = world.net.players[peer_id]
	if data.get("offline", false) or str(data.get("anim", "")).contains("dead"):
		return false
	# Heartbeat: si el ocupante deja de emitir su estado (crash, cierre a la
	# fuerza o un socket medio abierto que el transporte aun no declara muerto
	# — p.ej. WebSocket tras el proxy), el asiento se libera al vencer el
	# timeout en vez de quedar ocupado para siempre.
	if peer_id != local_peer() and data.has("last_seen") and Time.get_ticks_msec() - int(data["last_seen"]) > PEER_TIMEOUT_MS:
		return false
	var actor := _actor_for(peer_id)
	if actor != null and actor.get("is_dead") == true:
		return false
	var proxy: Node = world.server_proxies.get(peer_id)
	return proxy == null or not proxy.get_meta("proxy_dead", false)

func boat_local_walkable(local: Vector2) -> bool:
	return absf(local.x) <= 1.0 and local.y >= -2.6 and local.y <= 2.7


func boat_local_path_clear(_from: Vector2, _to: Vector2) -> bool:
	return true


func clamp_boat_local_move(current: Vector2, desired: Vector2) -> Vector2:
	if boat_local_walkable(desired) and boat_local_path_clear(current, desired):
		return desired
	var sideways := Vector2(desired.x, current.y)
	if boat_local_walkable(sideways) and boat_local_path_clear(current, sideways):
		return sideways
	var along := Vector2(current.x, desired.y)
	if boat_local_walkable(along) and boat_local_path_clear(current, along):
		return along
	return current


func boat_deck_height(local: Vector2) -> float:
	return STAND_Y


func step_on_deck(feet: Vector3, target: Vector2) -> Vector3:
	var next := clamp_boat_local_move(Vector2(feet.x, feet.z), target)
	return Vector3(next.x, boat_deck_height(next), next.y)


func request_action(sender: int, action: String) -> void:
	if destroyed or not _authority() or not _peer_alive(sender):
		return
	var now := Time.get_ticks_msec()
	if now - int(_request_times.get(sender, -1000)) < 250 and _bot_proxy(sender)==null:
		return
	_request_times[sender] = now
	if action == "enter":
		if occupant != 0 or not pending_bot_restore.is_empty() or reserved_by not in [0,sender] or (world.has_method("occupied_boat") and world.occupied_boat(sender) != null):
			return
		var actor := _bot_proxy(sender)
		if actor==null:
			actor=_actor_for(sender)
		var pos: Vector3 = actor.global_position if actor != null else world.net.players[sender].get("pos", Vector3.INF)
		if not can_board_from(pos):
			return
		if actor != null and (actor.get("is_sleeping") == true or actor.get("_interact_busy") == true or actor.get("_consumption_pending") == true):
			return
		return_position = pos
		occupant = sender
		_axis = Vector2.ZERO
		var feet := _boarding_offset(pos)
		occupant_standing = feet.is_finite()
		_stand_offset = feet if occupant_standing else Vector3.ZERO
		_input_age = 0.0
		_sync_passenger()
		_board_companion(sender)
	elif action == "exit" and occupant == sender:
		var shore := find_exit_position()
		if shore.is_empty():
			return
		exit_position = shore.position
		_release_passenger()
	elif action == "stand" and occupant == sender:
		var actor := _actor_for(sender)
		if occupant_standing and actor != null and not bool(actor.get("is_puppet")) and not actor.prepare_to_row():
			return
		occupant_standing = not occupant_standing
		_axis = Vector2.ZERO
		if not occupant_standing:
			_stand_offset = Vector3.ZERO
	_send_state()

func accept_input(sender: int, axis: Vector2) -> void:
	if not _authority() or sender != occupant or occupant == 0 or not axis.is_finite():
		return
	_input_age = 0.0
	if occupant_standing:
		# De pie en el casco el vector lleva el desplazamiento local del
		# ocupante (x = bordo, y = proa-popa), no la direccion de remo. Se
		# permite pasar de la borda: simulate() lo detecta como caida al agua.
		_stand_offset = step_on_deck(_stand_offset, axis)
	else:
		_axis = axis.limit_length(1.0)

func _offset_overboard(off: Vector3) -> bool:
	return absf(off.x) > 0.85 or off.z < -2.45 or off.z > 2.55

func water_local(pos: Vector3) -> Vector3:
	return (pos - lake_center).rotated(Vector3.UP, -lake_yaw)

func contains_hull(pos: Vector3) -> bool:
	return contains_hull_at(pos,rotation.y)

# The western side of the sea bounds opens only wherever the river actually
# carries enough water. The other three limits still protect the edge of the map.
func _inside_boating_bounds(pos: Vector3) -> bool:
	var point := Vector2(pos.x, pos.z)
	if Coast.BOUNDS.grow(-3).has_point(point):
		return true
	# The playable sea is inset 3 m to clear its perimeter walls. Only its
	# western mouth has no wall; its full width joins the freshwater bed.
	if Coast.BOUNDS.has_point(point) and absf(pos.z - Coast.Mouth.Z) < Coast.Mouth.half_width_at(pos.x):
		return pos.x < Coast.Mouth.COAST_ORIGIN_X + 3.0
	return world.get_river_depth_at(pos) > 0.0

func _hull_depth(point: Vector3) -> float:
	if Coast.BOUNDS.has_point(Vector2(point.x, point.z)):
		var sea: float = world.get_sea_depth_at(point)
		if sea >= .5:
			return sea
		return maxf(sea, world.get_river_depth_at(point))
	return world.get_river_depth_at(point)

func _float_at(pos: Vector3) -> Vector3:
	pos.y = world.get_river_surface_y_at(pos) - FLOAT_OFFSET
	return pos

func contains_hull_at(pos: Vector3, yaw: float, ignore_contacts := false) -> bool:
	if not pos.is_finite() or world == null or not _inside_boating_bounds(pos):
		return false
	var heading := Vector3(sin(yaw), 0, cos(yaw))
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	var offshore := Coast.BOUNDS.has_point(Vector2(pos.x, pos.z))
	var western := pos.x <= GameConst.WEST_SEAM and world.get("west_terrain") != null
	for offset: Vector3 in [Vector3.ZERO, heading * 2.35, -heading * 2.35, side, -side]:
		var point := pos + offset
		if western and (world.west_terrain.hull_blocked(point) or (world.west_lock != null and world.west_lock.blocked(point))):
			return false
		if Coast.pier_hull_blocked(point):
			return false
		# The pointed ends rise clear of the keel. The original lake berth
		# floats in shallow water; retain the verified .27 m offshore draft.
		var draft := .27 if offshore or offset == Vector3.ZERO else .15
		if _hull_depth(point) < draft:
			return false
	if not ignore_contacts and not _contacts_clear(pos, yaw, .045):
		return false
	return true

func clamp_to_lake(pos: Vector3) -> Vector3:
	if world != null and contains_hull(pos):
		return _float_at(pos)
	# Before the world exists (new boat) or for an invalid legacy save,
	# project back inside its original lake as before.
	var p := water_local(pos)
	var radii := lake_size * 0.425 - Vector2.ONE * HULL_MARGIN
	var radius := Vector2(p.x / radii.x, p.z / radii.y).length()
	if radius > 1.0:
		p.x /= radius
		p.z /= radius
	p.y = -FLOAT_OFFSET
	return lake_center + p.rotated(Vector3.UP, lake_yaw)

func simulate(delta: float) -> void:
	if destroyed:
		return
	_input_age += delta
	if West.in_lock(position) and world.get("west_lock") != null and world.west_lock.moving():
		speed = 0.0
		drift_velocity = Vector3.ZERO
		drift_yaw_rate = 0.0
		rowing = false
		return
	_hull_impact_cooldown = maxf(0.0, _hull_impact_cooldown - delta)
	_apply_external_push(delta)
	drift_velocity *= exp(-delta * 1.15)
	if drift_velocity.length_squared() < .0001:
		drift_velocity = Vector3.ZERO
	drift_yaw_rate *= exp(-delta * 1.8)
	if _input_age > 0.5 or occupant == 0:
		_axis = Vector2.ZERO
	if occupant != 0 and occupant_standing and _offset_overboard(_stand_offset):
		# El ocupante camino mas alla de la borda: cae al agua ahi mismo.
		exit_position = _float_at(global_position + global_basis * Vector3(_stand_offset.x, 0.0, _stand_offset.z))
		_release_passenger()
		_send_state()
		return
	var can_row := occupant != 0 and not occupant_standing
	rowing = can_row and _axis.length_squared() > 0.01
	var steer := _axis if can_row else Vector2.ZERO
	var target_speed := -steer.y * MAX_SPEED
	speed = move_toward(speed, target_speed, delta * (1.3 if rowing else 2.0))
	if steer.x != 0.0:
		var old_yaw := rotation.y
		rotation.y -= steer.x * delta * 0.7
		if not contains_hull_at(global_position, rotation.y, true):
			rotation.y = old_yaw
	if absf(drift_yaw_rate) > .0001:
		var drift_yaw := rotation.y + drift_yaw_rate * delta
		if contains_hull_at(global_position, drift_yaw, true):
			rotation.y = drift_yaw
		else:
			drift_yaw_rate = 0.0
	# Integración por tramos: el solver de contactos no puede evitar un
	# atravesamiento si un bote rápido cruza un casco completo en un frame.
	# Recalcular la velocidad entre subpasos aplica inmediatamente el impulso.
	var initial_motion := global_basis.z * speed + drift_velocity
	if occupant != 0:
		initial_motion += world.get_river_current_at(global_position)
	var steps := clampi(ceili(initial_motion.length() * delta / .24), 1, 24)
	var step_delta := delta / float(steps)
	for step in steps:
		var motion := global_basis.z * speed + drift_velocity
		if occupant != 0:
			motion += world.get_river_current_at(global_position)
		if motion.length_squared() <= .00000001:
			break
		var proposed := global_position + motion * step_delta
		if contains_hull_at(proposed, rotation.y, true):
			global_position = _float_at(proposed)
			_resolve_hull_contacts(step_delta)
		else:
			speed = 0.0
			drift_velocity = Vector3.ZERO
			break
	_resolve_hull_contacts(delta)
	if rowing:
		rowing_time = fposmod(rowing_time + delta, CYCLE)
	else:
		_settle_rowing_time(delta)

func _settle_rowing_time(delta: float) -> void:
	# Sin entrada, remos y pose vuelven al reposo del ciclo en lugar de quedar
	# congelados a media braçada. Soltar las flechas deja al ocupante sentado.
	var rest := 0.0 if rowing_time <= CYCLE * 0.5 else CYCLE
	rowing_time = move_toward(rowing_time, rest, delta * 1.4)
	if rowing_time >= CYCLE:
		rowing_time = 0.0

func standing_offset(peer_id: int) -> Vector3:
	return _stand_offset if peer_id != 0 and peer_id == occupant and occupant_standing else Vector3.INF

func _local_rider_input(peer_id: int) -> Vector2:
	var offset := standing_offset(peer_id)
	if not offset.is_finite():
		return _local_input()
	# Physics can run before the first standing pose. Don't send the stale
	# zero from the seat as a move to the middle of the boat.
	var actor := _actor_for(peer_id)
	if actor != null and actor.get("_boat_standing") == true:
		return actor._boat_local_offset
	return Vector2(offset.x, offset.z)

func _report_interval() -> float:
	return .1

func _physics_process(delta: float) -> void:
	if world.get("_scene_quitting") == true:
		return
	var local := local_peer()
	if _authority():
		if reserved_by!=0 and pending_bot_restore.is_empty() and not _peer_alive(reserved_by):
			reserved_by=0
			_send_state()
		if occupant != 0 and not _peer_alive(occupant):
			release_disconnected_peer(occupant)
		if not _dedicated() and (occupant == local or standing_offset(local).is_finite()):
			accept_input(local, _local_rider_input(local))
		simulate(delta)
		_exit_timer -= delta
		if occupant != 0 and _exit_timer <= 0:
			_exit_timer = 0.3
			var shore := find_exit_position()
			_can_exit = not shore.is_empty()
			if _can_exit:
				exit_position = shore.position
		_sync_authoritative_position()
	elif _networked() and (occupant == local or standing_offset(local).is_finite()):
		_input_age += delta
		if _input_age >= _report_interval():
			_input_age = 0.0
			world.net.rowboat_input.rpc_id(1, _local_rider_input(local))
	_send_timer += delta
	if _authority() and _send_timer >= 0.1 and (boat_id == "lake" or occupant != 0 or has_meta("towed_by_large")):
		_send_timer = 0.0
		_send_state()

func _local_input() -> Vector2:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused:
		return Vector2.ZERO
	return Input.get_vector("move_left", "move_right", "move_forward", "move_back")

# Presentation only. Sample the swell in world space so turning or orbiting
# the camera does not restart a wave. Lake chop is smaller than open sea.
func view_swell(seconds: float) -> Transform3D:
	var underway := smoothstep(.04, 1.8, _fx_speed)
	var pose: Transform3D
	if Coast.BOUNDS.has_point(Vector2(global_position.x, global_position.z)):
		pose = _sea_swell(seconds)
	else:
		pose = Swell.pose(global_position, global_basis, seconds, underway * .29)
		# The lake has ripples, not ocean waves. Never lift the keel clear.
		pose.origin.y *= .34
	# Settle into the water under way. The pull rocks the boat back and
	# drives it forward; on recovery it settles bow first. No collider motion.
	var pull := sin(TAU * rowing_time / CYCLE) if rowing else 0.0
	var travel := signf(_fx_velocity.dot(global_basis.z))
	pose.origin.y -= underway * (.063 + .013 * pull)
	pose.origin.z += underway * .043 * pull * travel
	pose.basis *= Basis(Vector3.RIGHT, -underway * (.010 + .021 * pull) * travel)
	return pose

func _sea_height_at(point: Vector3) -> float:
	if _sea_surface == null:
		var water := world.get_node_or_null("CoastalWater")
		if water != null:
			_sea_surface = water.get("sea_surface")
	if _sea_surface != null:
		var sampled := _sea_surface.height_at(point,_water_seconds)
		if is_finite(sampled):
			return sampled
	var depth := Coast.EastCoastDepth.depth(point)
	var deep := smoothstep(.02, .85, depth / 2.6)
	var edge := Vector2(point.x, point.z) - Coast.BOUNDS.position
	var far_edge := Coast.BOUNDS.size - edge
	deep *= smoothstep(0, 24, minf(minf(edge.x, edge.y), minf(far_edge.x, far_edge.y)))
	return Coast.WATER_Y + Swell.height(point, _water_seconds, deep, Swell.wind_scale(world, _water_seconds))

func _sea_swell(seconds: float) -> Transform3D:
	_water_seconds = seconds
	# A mooring constrains drift, not buoyancy. Sample the hull footprint so
	# the bow and stern follow a wave together instead of pivoting at a point.
	var fore := surface_height_at(global_position + global_basis.z*2.0)
	var aft := surface_height_at(global_position - global_basis.z*2.0)
	var port := surface_height_at(global_position - global_basis.x*.7)
	var starboard := surface_height_at(global_position + global_basis.x*.7)
	var up := Vector3((port-starboard)/1.4, 1, (aft-fore)/4.0).normalized()
	return Transform3D(Basis(Quaternion(Vector3.UP,up)),
		Vector3(0,(fore+aft+port+starboard)*.25-(global_position.y + FLOAT_OFFSET),0))

func surface_height_at(point: Vector3) -> float:
	if Coast.BOUNDS.has_point(Vector2(point.x, point.z)):
		return _sea_height_at(point)
	# The oars and foam meet the river, not the rolling plane of the boat.
	return world.get_river_surface_y_at(point)

func _water_contact(local_point: Vector3) -> Vector3:
	var p := visual.to_global(local_point)
	p.y = surface_height_at(p)
	return to_local(p)

func _wash_sections() -> Array:
	return SKIFF_SECTIONS

func _wash_point(section: Vector3, side: float) -> Vector3:
	var p := visual.transform * Vector3(section.x * side, .27, section.z)
	var water_y := surface_height_at(to_global(p)) - global_position.y
	# Where the lower rail meets a wave, the flared hull is wider. Conversely
	# the foam must hug the narrower, lifted windward side rather than hover.
	var flare := clampf((water_y - p.y) * section.y, -.8 * section.x, .44)
	p.x += side * flare
	p.y = water_y
	return p

func _stream_waterline(index: int, travel: float, pressure: float) -> Vector3:
	var side := 1.0 if index == 0 else -1.0
	var sections := _wash_sections()
	var entry := _wash_point(sections[0 if travel > 0 else 4], side)
	entry.y = surface_height_at(to_global(entry)) - global_position.y
	_bow_foam[index].position = entry
	var crest := _bow_crests[index]
	crest.visible = pressure > .045
	if not crest.visible:
		return entry
	var beam := _wash_point(sections[2], side)
	var material := crest.material_override as ShaderMaterial
	material.set_shader_parameter("entry", entry)
	material.set_shader_parameter("shoulder", _wash_point(sections[1 if travel > 0 else 3], side))
	material.set_shader_parameter("beam", beam)
	material.set_shader_parameter("quarter", _wash_point(sections[3 if travel > 0 else 1], side))
	material.set_shader_parameter("exit_point", _wash_point(sections[4 if travel > 0 else 0], side))
	material.set_shader_parameter("pressure", pressure)
	material.set_shader_parameter("flow", _bow_flow)
	return beam

func _process(delta: float) -> void:
	if not _authority():
		global_position = global_position.lerp(_network_position, 1.0 - exp(-delta * 18.0))
		# The chamber keeps moving after a disconnect. Moored boats no
		# longer send 10 Hz rider packets, but still follow its shared level.
		if West.in_lock(global_position) and world.get("west_lock") != null:
			global_position.y = world.west_lock.level - FLOAT_OFFSET
		rotation.y = lerp_angle(rotation.y, _network_yaw, 1.0 - exp(-delta * 18.0))
		if rowing:
			rowing_time = fposmod(rowing_time + delta, CYCLE)
		elif occupant != 0:
			_settle_rowing_time(delta)
	var teleported := _sample_water_velocity(delta) if visual != null else false
	if visual != null:
		_water_seconds = Swell.seconds()
		hull_swell = view_swell(_water_seconds)
		visual.transform = hull_swell
	_sync_passenger()
	if animation_player != null:
		animation_player.seek(rowing_time, true)
	if is_instance_valid(passenger):
		passenger.update_rowing_pose(rowing_time)
	_sync_companion()
	_emit_water_fx(delta, teleported)

func _sync_passenger() -> void:
	if occupant == 0:
		return
	var actor := _actor_for(occupant)
	if actor == null or actor.get("third_person_model") == null or actor.get("is_dead") == true:
		return
	if passenger != actor:
		passenger = actor
		passenger.begin_rowing(self)
	if occupant_standing:
		var off := _stand_offset
		if actor == world.get("player"):
			var lo = actor.get("_boat_local_offset")
			if lo is Vector2:
				off = Vector3(lo.x, boat_deck_height(Vector2(lo.x, lo.y)), lo.y)
		passenger.global_position = global_position + global_basis * off
	else:
		passenger.global_position = global_position
		passenger.rotation.y = rotation.y + PI

func _occupant_dead() -> bool:
	var bot := _bot_proxy(occupant)
	if bot != null and bool(bot.get_meta("proxy_dead",false)):
		return true
	var actor := _actor_for(occupant)
	if actor != null and actor.get("is_dead") == true:
		return true
	if _networked():
		var proxy: Node = world.server_proxies.get(occupant)
		return (proxy != null and proxy.get_meta("proxy_dead", false)) or str(world.net.players.get(occupant, {}).get("anim", "")).contains("dead")
	return false

func _release_passenger() -> void:
	var was_dead := _occupant_dead()
	var old_id := occupant
	if _authority() and not companion_id.is_empty():
		companion_exit = companion_shore_position(exit_position)
	_release_companion()
	occupant = 0
	_axis = Vector2.ZERO
	_stand_offset = Vector3.ZERO
	occupant_standing = false
	speed = 0.0
	rowing = false
	if is_instance_valid(passenger):
		passenger.end_rowing(exit_position)
	passenger = null
	if _networked() and world.net.players.has(old_id):
		world.net.players[old_id]["pos"] = exit_position
		world.net.players[old_id]["anim"] = "dead" if was_dead else "idle"
	if _authority():
		var proxy: Node = world.server_proxies.get(old_id)
		if proxy != null:
			proxy.global_position = exit_position
			proxy.set_meta("saved_pos", exit_position)

## Persistent sailors may be disconnected (including negative IDs after a restart).
func _rider_proxy(peer_id: int) -> Node3D:
	var connected = world.get("server_proxies")
	if connected is Dictionary and connected.has(peer_id):
		return connected[peer_id]
	var offline = world.get("proxy_by_client_id")
	var cid := str(world.net.players.get(peer_id, {}).get("client_id", "")) if world.get("net") != null else ""
	return offline.get(cid) if offline is Dictionary and not cid.is_empty() else null

## Only called by a server-simulated cannon contact, never by an ordinary bullet,
## a near miss or a client action. Release all berths before publishing the loss.
func sink_from_cannon(point: Vector3) -> bool:
	if destroyed or not _authority() or not point.is_finite():
		return false
	_begin_wreck(point, 0.0, true)
	_abandon_ship([])
	var manager = world.get("survivor_bot_mgr")
	if is_instance_valid(manager):
		manager.boat_travel.vessel_lost(manager, boat_id)
	_publish_state(true)
	return true

func _abandon_ship(exits: Array[Vector3]) -> void:
	if occupant != 0:
		exit_position = _abandon_position(occupant, exits)
		_release_passenger()
	if has_meta("towed_by_large"):
		var ship = world.east_boats.get(get_meta("towed_by_large"))
		if is_instance_valid(ship) and ship.towed_boat == self:
			ship._clear_tow()
			ship._send_state()
		remove_meta("towed_by_large")
	reserved_by = 0
	pending_bot_restore = ""
	_can_exit = false

func _abandon_position(id: int, exits: Array[Vector3]) -> Vector3:
	var feet: Vector3 = to_local(call("rider_position", id)) if has_method("rider_position") else _stand_offset
	var half_length := hull_contact_half_length()
	var along := clampf(feet.z, -.78 * half_length, .78 * half_length)
	var landing := _float_at(to_global(Vector3(0, 0, along))) + Vector3.UP * FLOAT_OFFSET
	# Launch clear of the rail, not back on the island of embarkation. Test
	# both beams: there may be a quay or another vessel alongside. Dedicated
	# proxies don't collide, so reserve a separate patch of water for each.
	for offset in [0.0, 1.4, -1.4, 2.8, -2.8, 4.2, -4.2]:
		var found := false
		for side in [1.0, -1.0]:
			var beam: float = (hull_contact_radius()+1.25)*side
			var at := to_global(Vector3(beam, 0, along+offset))
			at.y = world.get_river_surface_y_at(at)
			if _hull_depth(at) < .25 or not _exit_clear(at) or exits.any(func(p): return p.distance_squared_to(at) < 1.0):
				continue
			landing = at
			found = true
			break
		if found:
			break
	exits.append(landing)
	var proxy := _rider_proxy(id)
	var bot := _bot_proxy(id)
	if bot != null:
		proxy = bot
	var state: Dictionary = world.net.players.get(id, {}) if world.get("net") != null else {}
	state["pos"] = landing
	state["anim"] = "idle"
	if proxy != null:
		proxy.global_position = landing
		proxy.set_meta("saved_pos", landing)
	for flag in ["sleeping", "sitting", "prone", "crouching"]:
		state[flag] = false
		if proxy != null:
			proxy.set_meta(flag, false)
			proxy.set_meta("saved_"+flag, false)
	return landing

## Seconds afloat and descent in metres, including the heeled mast or bridge.
func _sink_profile() -> Vector2:
	match boat_id:
		"eastsail": return Vector2(9, 8)
		"eastlarge": return Vector2(12, 13)
		"eastfish": return Vector2(18, 24)
		_: return Vector2(6, 3.8)

func _begin_wreck(point: Vector3, progress: float, ignite: bool) -> void:
	destroyed = true
	_wreck_origin = global_position
	_wreck_hit = point
	set_process(false)
	set_physics_process(false)
	collision_layer = 0
	for group in [&"interactable", &"prop_collision", &"water_boats"]:
		if is_in_group(group):
			remove_from_group(group)
	for sensor: CollisionObject3D in find_children("*", "CollisionObject3D", true, false):
		sensor.collision_layer = 0
	for part in get_children():
		if part is AudioStreamPlayer3D:
			part.stop()
		elif part is Node3D and part != visual:
			part.hide()
			if part is GPUParticles3D:
				part.emitting = false
	speed = 0.0
	drift_velocity = Vector3.ZERO
	drift_yaw_rate = 0.0
	rowing = false
	if progress < 1.0 and visual != null:
		_wreck_fx = load("res://scripts/ShipwreckFX.gd").new()
		add_child(_wreck_fx)
		_wreck_fx.setup(self, point, ignite)
	_sink_to(progress)
	if progress < 1.0:
		var flood := create_tween().set_process_mode(Tween.TWEEN_PROCESS_PHYSICS)
		flood.tween_method(_sink_to, progress, 1.0, _sink_profile().x * (1.0-progress))
		if _authority():
			flood.tween_callback(_send_state)

func _sink_to(progress: float) -> void:
	if progress < sink_progress:
		return
	sink_progress = progress
	global_position.y = _wreck_origin.y - _sink_profile().y * progress * progress * progress
	if is_instance_valid(_wreck_fx):
		_wreck_fx.advance(progress)
	if progress >= 1.0:
		hide()
		if is_instance_valid(_wreck_fx):
			_wreck_fx.queue_free()
			_wreck_fx = null

func _companion_belongs_to(wolf: Node, peer_id: int) -> bool:
	return str(wolf.get("tamed_to")) == str(peer_id) or (
		str(wolf.get("tamed_to")) == "local" and peer_id == local_peer() and not _dedicated())

func _board_companion(peer_id: int) -> void:
	# One bonded wolf per player. Never collect a wild animal, another
	# player's companion, or a wolf deliberately left guarding a position.
	for wolf in get_tree().get_nodes_in_group("wildlife"):
		if not wolf is WildlifeController or wolf.is_puppet or wolf._is_dead:
			continue
		if wolf.animal_type != "wolf" or wolf._follow_mode != "follow" or not _companion_belongs_to(wolf, peer_id):
			continue
		if is_instance_valid(wolf.riding_boat) or wolf.global_position.distance_to(return_position) > COMPANION_REACH:
			continue
		# The player's boarding point can lie just inside the wolf's wider
		# shoreline margin. Reach its dry approach, then step into the hull.
		var approach: Vector3 = wolf.global_position.move_toward(return_position,
			maxf(0.0, wolf.global_position.distance_to(return_position) - 1.0))
		if not wolf._direct_route_allowed(approach):
			continue
		companion_id = str(wolf.name)
		companion = wolf
		companion.begin_boat_ride(self)
		_sync_companion()
		break

func _sync_companion() -> void:
	if occupant == 0 or companion_id.is_empty():
		return
	if not is_instance_valid(companion):
		# Animal and boat snapshots can arrive in either order, including
		# when joining a crossing already in progress.
		var puppets = world.get("puppet_animals")
		if not _authority() and puppets is Dictionary:
			companion = puppets.get(companion_id)
		else:
			for wolf in get_tree().get_nodes_in_group("wildlife"):
				if wolf is WildlifeController and not wolf.is_puppet and str(wolf.name) == companion_id:
					companion = wolf
					break
		if not is_instance_valid(companion):
			return
		if _authority() and not _companion_belongs_to(companion, occupant):
			companion_id = ""
			companion = null
			return
	if companion.riding_boat != self:
		companion.begin_boat_ride(self)
	# Use the same rendered transform as the hull, without independently
	# interpolating the wolf through the water on observers.
	var hull: Node3D = visual if is_instance_valid(visual) else self
	companion.global_position = hull.to_global(companion_seat())
	companion.rotation.y = rotation.y

func companion_shore_position(preferred: Vector3) -> Vector3:
	var anchor := preferred
	if not _companion_dry(anchor):
		var shore := find_exit_position()
		# A disconnect/fall overboard must not strand a land animal at sea.
		anchor = shore.position if not shore.is_empty() else return_position
	for i in 12:
		var probe := anchor + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 12.0) * 1.25
		var query := PhysicsRayQueryParameters3D.create(probe + Vector3.UP * 2, probe - Vector3.UP * 3, 1)
		query.exclude = [get_rid()]
		var hit := get_world_3d().direct_space_state.intersect_ray(query)
		if hit.is_empty() or hit.normal.y < .8 or absf(hit.position.y - anchor.y) > .65:
			continue
		probe = hit.position
		if not _companion_dry(probe):
			continue
		if _exit_clear(probe) and (not world.has_method("is_tamed_wolf_allowed_at") or world.is_tamed_wolf_allowed_at(probe, companion)):
			return probe
	return anchor # The player's already-validated landing remains the fallback.

func _companion_dry(pos: Vector3) -> bool:
	if world.has_method("get_river_depth_at") and world.get_river_depth_at(pos) > .02:
		return false
	# Footing is on the pier's deck, even where boats and fish have water below.
	if world.has_method("get_sea_walk_depth_at"):
		return world.get_sea_walk_depth_at(pos) <= .02
	return not world.has_method("get_sea_depth_at") or world.get_sea_depth_at(pos) <= .02

func _release_companion() -> void:
	if is_instance_valid(companion):
		companion.end_boat_ride(companion_exit)
	companion = null
	companion_id = ""

func _sync_authoritative_position() -> void:
	if occupant == 0:
		return
	var authoritative_pos := to_global(_stand_offset) if occupant_standing else global_position
	if world.get("net")!=null and world.net.players.has(occupant):
		world.net.players[occupant]["pos"] = authoritative_pos
		if not occupant_standing:
			world.net.players[occupant]["rot"] = rotation.y + PI
	var proxy: Node = world.server_proxies.get(occupant)
	if proxy != null:
		proxy.global_position = authoritative_pos

# Exit-position cache: the scan fans physics raycasts + shape queries, and the
# bot travel logic asks several times per server tick while a journey runs.
# The result can only change when the hull moves or someone blocks the spot,
# so reuse it while the transform holds and re-scan every few hundred ms.
var _exit_cache: Dictionary = {}
const EXIT_CACHE_MSEC := 300

func find_exit_position() -> Dictionary:
	var now := Time.get_ticks_msec()
	var cached: Dictionary = _exit_cache
	if not cached.is_empty() and now - int(cached.msec) < EXIT_CACHE_MSEC \
			and cached.pos.distance_squared_to(global_position) < .0004 \
			and absf(wrapf(cached.yaw - rotation.y, -PI, PI)) < .001:
		return cached.result
	var result := find_exit_at(global_position)
	_exit_cache = {"pos": global_position, "yaw": rotation.y, "msec": now, "result": result}
	return result

func find_exit_at(at: Vector3) -> Dictionary:
	if boat_id != "lake":
		return _find_bank_exit(at)
	var p := water_local(at)
	var radii := lake_size * 0.425
	var angle := atan2(p.z / radii.y, p.x / radii.x)
	for offset in [0.0, 0.06, -0.06, 0.12, -0.12]:
		var theta: float = angle + offset
		var edge := Vector3(cos(theta) * (radii.x + 1.0), 0, sin(theta) * (radii.y + 1.0))
		var pos := lake_center + edge.rotated(Vector3.UP, lake_yaw)
		if Vector2(pos.x, pos.z).distance_to(Vector2(at.x, at.z)) > BOARD_REACH:
			continue
		if world.get_river_depth_at(pos) > 0.02:
			continue
		var query := PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 8.0, pos - Vector3.UP * 3.0, 1)
		query.exclude = [get_rid()]
		var ground := get_world_3d().direct_space_state.intersect_ray(query)
		if ground.is_empty() or ground.normal.y < 0.8 or ground.position.y < lake_center.y - .65 or ground.position.y > lake_center.y + 1.5:
			continue
		pos.y = ground.position.y + 0.12
		if _exit_clear(pos):
			return {"position": pos}
	return _find_bank_exit(at) if Vector2(p.x / radii.x, p.z / radii.y).length() > .84 else {}

func _shore_hit(point: Vector3) -> Dictionary:
	if Coast.BOUNDS.has_point(Vector2(point.x, point.z)):
		return world.east_ground_hit(point)
	var q := PhysicsRayQueryParameters3D.create(point + Vector3.UP * 3.0, point - Vector3.UP * 5.0, 1)
	q.exclude = [get_rid()]
	if is_instance_valid(passenger):
		q.exclude = [get_rid(), passenger.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(q)

func _find_bank_exit(at: Vector3) -> Dictionary:
	if at.x > Coast.PIER.x + 15 and world.get_sea_depth_at(at) > 1.8 and not Coast.near_salinas_pier(at):
		return {}
	var waterline: float = world.get_river_surface_y_at(at)
	if West.in_lock(at):
		return {}
	if at.x <= GameConst.WEST_SEAM:
		# There is deep water *under* a pier. Verify a dry board and capsule
		# clearance, not seabed height or a decorative piling.
		for dock: Vector3 in West.PORTS.values():
			var deck := dock
			if dock == West.PIER:
				deck.x = clampf(at.x,dock.x-4.8,dock.x+4.8)
				deck.z -= 33.35
			else:
				deck.z = clampf(at.z,dock.z-15.5,dock.z)
			if Vector2(at.x-deck.x,at.z-deck.z).length() > BOARD_REACH or absf(deck.y-waterline) > 1.5:
				continue
			var hit := _shore_hit(deck)
			if not hit.is_empty() and absf(hit.position.y-deck.y) < .05 and _exit_clear(deck+Vector3.UP*.08):
				return {"position":deck+Vector3.UP*.08}
	for radius: float in [2.4, 3.5, 4.4]:
		for i in 12:
			var point := at + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / 12) * radius
			var coastal := Coast.BOUNDS.has_point(Vector2(point.x, point.z))
			if not coastal and world.get_river_depth_at(point) > .02:
				continue
			var hit := _shore_hit(point)
			if hit.is_empty() or hit.normal.y < .8:
				continue
			# Inland ground can lie just below the rendered waterline outside
			# the river mask. Coastal piers and beach are physically above it.
			var min_height := waterline + (.015 if coastal else -.65)
			if hit.position.y < min_height or hit.position.y > waterline + 1.5:
				continue
			var pos: Vector3 = hit.position + Vector3.UP * .08
			if _exit_clear(pos):
				return {"position": pos}
	return {}

func _exit_clear(pos: Vector3) -> bool:
	var body := CapsuleShape3D.new()
	body.radius = .34
	body.height = 1.75
	var clearance := PhysicsShapeQueryParameters3D.new()
	clearance.shape = body
	clearance.transform.origin = pos + Vector3.UP*.9
	clearance.collision_mask = 1
	clearance.exclude = [get_rid()]
	if is_instance_valid(passenger):
		clearance.exclude = [get_rid(),passenger.get_rid()]
	return get_world_3d().direct_space_state.intersect_shape(clearance,1).is_empty()

func passenger_prompt() -> String:
	if global_position.x <= GameConst.WEST_SEAM and world.get("west_lock") != null and not occupant_standing:
		var guidance: String = world.west_lock.guidance(global_position)
		if not guidance.is_empty():
			return guidance
	var stand_hint := "E: sentarse" if occupant_standing else "E: ponerse de pie"
	if occupant_standing:
		var actor := _actor_for(occupant)
		if actor != null and actor.has_method("get_held_item"):
			var held = actor.get_held_item()
			if held != null:
				match str(held.item_type):
					"tool_fishing":
						# Con la caña en la mano F lanza: salir es sentarse y luego F.
						return "LMB/F: lanzar | E: sentarse"
					"weapon_rifle":
						stand_hint += " | LMB: disparar | RMB: apuntar"
	var exit_hint := "F: salir del bote" if _can_exit else "Acercate a la orilla para salir"
	return exit_hint + " | " + stand_hint

func _create_hull_wash() -> void:
	_surface_wake = load("res://scripts/RowboatWake.gd").new()
	_surface_wake.name = "SurfaceWake"
	_surface_wake.wake_scale = _wash_sections()[2].x / .71
	_surface_wake.surface_height = Callable(self, "_sea_height_at")
	add_child(_surface_wake)
	_foam_texture = _water_particle_texture(false)
	var sheet := PlaneMesh.new()
	sheet.subdivide_width = 9
	sheet.subdivide_depth = 39
	for i in 2:
		var crest := MeshInstance3D.new()
		crest.name = "BowCrestL" if i == 0 else "BowCrestR"
		crest.mesh = sheet
		crest.custom_aabb = AABB(Vector3(-6, -2, -8), Vector3(12, 5, 16))
		crest.visibility_range_end = 110.0
		crest.visible = false
		var material := ShaderMaterial.new()
		material.shader = load("res://shaders/bow_foam.gdshader")
		material.render_priority = 3
		material.set_shader_parameter("side", 1.0 if i == 0 else -1.0)
		material.set_shader_parameter("beam_scale", _wash_sections()[2].x)
		material.set_shader_parameter("foam_cells", load("res://shaders/water_foam.tres"))
		crest.material_override = material
		add_child(crest)
		_bow_crests.append(crest)

func _create_water_fx() -> void:
	_ripple_texture = _water_particle_texture(true)
	_wake = _make_foam(70, 1.15)
	_wake.name = "WakeFx"
	var wake_mat := _wake.process_material as ParticleProcessMaterial
	wake_mat.emission_box_extents = Vector3(0.55, 0, 0.16)
	wake_mat.scale_min = 0.3
	wake_mat.scale_max = 0.65
	_wake.position = Vector3(0, WATER_Y, 2.5)
	add_child(_wake)
	for i in range(2):
		var side := 1.0 if i == 0 else -1.0
		var suffix := "L" if i == 0 else "R"
		var foam := _make_foam(40, 1.25)
		(foam.process_material as ParticleProcessMaterial).color = Color(.91, .97, .98, .71)
		foam.name = "BowFoam" + suffix
		foam.position = Vector3(side * 0.72, WATER_Y, -2.4)
		add_child(foam)
		_bow_foam.append(foam)
		var spray := _make_spray(24, 0.55, false)
		spray.name = "BowSpray" + suffix
		spray.position = foam.position
		add_child(spray)
		_bow_spray.append(spray)
		var churn := _make_foam(40, 1.6)
		churn.name = "OarFoam" + suffix
		add_child(churn)
		_oar_foam.append(churn)
		var ripple := _make_foam(2, 2.1, true)
		ripple.name = "OarRipple" + suffix
		ripple.one_shot = true
		ripple.explosiveness = 0.8
		add_child(ripple)
		_oar_ripples.append(ripple)
		var oar := visual.find_child("OarLeft" if i == 0 else "OarRight", true, false) as Node3D
		_oars.append(oar)
		_previous_blades.append(to_local(oar.to_global(_blade_points[i])) if oar != null else Vector3.ZERO)
	_oar_splash_l = _make_splash(Vector3(-2.1, WATER_Y, -1))
	_oar_splash_r = _make_splash(Vector3(2.1, WATER_Y, -1))
	_oar_audio = AudioStreamPlayer3D.new()
	_oar_audio.bus = AudioSystem.exterior_bus()
	_oar_audio.name = "OarSplashAudio"
	_oar_audio.unit_size = 5.0
	_oar_audio.max_distance = 45.0
	_oar_audio.stream = _load_fx_stream(OAR_SPLASH_PATH)
	_oar_audio.position = Vector3(0, WATER_Y, 0.3)
	add_child(_oar_audio)
	_wake_audio = AudioStreamPlayer3D.new()
	_wake_audio.bus = AudioSystem.exterior_bus()
	_wake_audio.name = "WakeAudio"
	_wake_audio.unit_size = 7.0
	_wake_audio.max_db = -3.0
	_wake_audio.max_distance = 30.0
	var wake_stream := _load_fx_stream(WAKE_LOOP_PATH) as AudioStreamWAV
	if wake_stream != null:
		wake_stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wake_stream.loop_end = int(wake_stream.get_length() * wake_stream.mix_rate)
	_wake_audio.stream = wake_stream
	_wake_audio.volume_db = -80.0
	add_child(_wake_audio)

func _make_splash(pos: Vector3) -> GPUParticles3D:
	var splash := _make_spray(36, 0.6, false)
	splash.name = "OarSplash" + ("L" if pos.x < 0 else "R")
	splash.position = pos
	add_child(splash)
	return splash

func _water_particle_texture(ripple: bool) -> Texture2D:
	var image := Image.create(96, 96, false, Image.FORMAT_RGBA8)
	var noise := FastNoiseLite.new()
	noise.seed = 73
	noise.frequency = 0.18
	for y in range(96):
		for x in range(96):
			var p := (Vector2(x, y) - Vector2(47.5, 47.5)) / 47.5
			var radius := p.length()
			var grain := noise.get_noise_2d(x, y) * 0.5 + 0.5
			var alpha := 0.0
			if ripple:
				alpha = exp(-pow((radius - 0.72 + (grain - 0.5) * 0.025) / 0.035, 2.0)) * lerpf(0.45, 0.85, grain)
			else:
				alpha = (1.0 - smoothstep(0.3, 1.0, radius)) * smoothstep(0.32, 0.7, grain)
			image.set_pixel(x, y, Color(0.86, 0.94, 0.96, alpha))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _particle_fade() -> GradientTexture1D:
	var gradient := Gradient.new()
	gradient.offsets = PackedFloat32Array([0.0, 0.12, 0.55, 1.0])
	gradient.colors = PackedColorArray([Color(1, 1, 1, 0), Color.WHITE, Color(1, 1, 1, 0.65), Color(1, 1, 1, 0)])
	var texture := GradientTexture1D.new()
	texture.gradient = gradient
	return texture

func _make_foam(amount: int, lifetime: float, ripple := false) -> GPUParticles3D:
	var p := _make_spray(amount, lifetime, false)
	var mat := p.process_material as ParticleProcessMaterial
	mat.gravity = Vector3.ZERO
	mat.direction = Vector3.BACK
	mat.spread = 0.0
	mat.initial_velocity_min = 0.08
	mat.initial_velocity_max = 0.18
	mat.emission_box_extents = Vector3(0.09, 0, 0.09)
	mat.scale_min = 0.35 if ripple else 0.22
	mat.scale_max = 0.55 if ripple else 0.48
	mat.color = Color(0.72, 0.84, 0.81, 0.38)
	if ripple:
		mat.initial_velocity_min = 0.0
		mat.initial_velocity_max = 0.0
		mat.color = Color(0.76, 0.87, 0.88, 0.55)
	var curve := Curve.new()
	curve.add_point(Vector2(0, 0.25))
	curve.add_point(Vector2(0.25, 0.6))
	curve.add_point(Vector2(1, 1.0))
	var growth := CurveTexture.new()
	growth.curve = curve
	mat.scale_curve = growth
	mat.scale_min *= 3.5 if ripple else 2.6
	mat.scale_max *= 3.5 if ripple else 2.6
	var mesh := PlaneMesh.new()
	mesh.size = Vector2.ONE
	var surf := StandardMaterial3D.new()
	surf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	surf.vertex_color_use_as_albedo = true
	surf.albedo_texture = _ripple_texture if ripple else _foam_texture
	surf.roughness = 1.0
	surf.no_depth_test = false
	surf.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	surf.cull_mode = BaseMaterial3D.CULL_DISABLED
	surf.render_priority = 3
	mesh.material = surf
	p.draw_pass_1 = mesh
	return p

func _make_spray(amount: int, lifetime: float, one_shot: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.amount = amount
	p.lifetime = lifetime
	p.local_coords = false
	p.one_shot = one_shot
	p.explosiveness = 1.0 if one_shot else 0.0
	p.randomness = 0.65
	p.emitting = false
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.visibility_aabb = AABB(Vector3(-16, -2, -16), Vector3(32, 6, 32))
	var mat := ParticleProcessMaterial.new()
	mat.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	mat.emission_box_extents = Vector3(0.12, 0.015, 0.12)
	mat.direction = Vector3(0, 1, 0.4).normalized()
	mat.spread = 28.0
	mat.initial_velocity_min = 0.65
	mat.initial_velocity_max = 1.5
	mat.gravity = Vector3(0, -5.0, 0)
	mat.scale_min = 0.018
	mat.scale_max = 0.045
	mat.color = Color(0.8, 0.91, 0.96, 0.7)
	mat.color_ramp = _particle_fade()
	p.process_material = mat
	var mesh := SphereMesh.new()
	mesh.radius = 0.5
	mesh.height = 1.0
	mesh.radial_segments = 6
	mesh.rings = 3
	var surf := StandardMaterial3D.new()
	surf.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	surf.vertex_color_use_as_albedo = true
	surf.roughness = 0.25
	surf.render_priority = 3
	mesh.material = surf
	p.draw_pass_1 = mesh
	return p

func _load_fx_stream(path: String) -> AudioStream:
	if ResourceLoader.exists(path):
		var loaded = ResourceLoader.load(path, "", ResourceLoader.CACHE_MODE_IGNORE)
		if loaded is AudioStream:
			return loaded
	var disk_path := ProjectSettings.globalize_path(path)
	if path.get_extension().to_lower() == "mp3" and FileAccess.file_exists(disk_path):
		var mp3 := AudioStreamMP3.load_from_file(disk_path)
		if mp3 is AudioStream:
			return mp3
	return null

# The wake follows actual hull motion, including current and client interpolation.
func streaming_velocity() -> Vector3:
	return _fx_velocity.limit_length(_fx_speed)

func _sample_water_velocity(delta: float, speed_limit := MAX_SPEED, response := 12.0) -> bool:
	if delta <= 0.0:
		return false
	var displacement := global_position - _fx_prev_pos
	displacement.y = 0
	_fx_prev_pos = global_position
	if displacement.length() > maxf(1.0, speed_limit * delta * 3.0):
		# World-space droplets would otherwise outlive the trail after a snap.
		for emitter in get_children():
			if emitter is GPUParticles3D:
				emitter.restart()
				emitter.emitting = false
		_fx_velocity = Vector3.ZERO
		_fx_speed = 0.0
		return true
	_fx_velocity = _fx_velocity.lerp(displacement / delta, 1.0 - exp(-delta * response))
	_fx_speed = minf(_fx_velocity.length(), speed_limit)
	return false

func _emit_water_fx(delta: float, teleported: bool) -> void:
	if _wake == null or delta <= 0.0:
		return
	var moving := not teleported and _fx_speed > 0.18
	var strength := clampf(_fx_speed / MAX_SPEED, 0.0, 1.0)
	var longitudinal := _fx_velocity.dot(global_basis.z)
	if absf(longitudinal) > .18:
		_bow_travel = signf(longitudinal)
	var travel := _bow_travel
	_bow_flow += absf(longitudinal) * delta
	var stern: Vector3 = _wash_sections()[4 if travel > 0 else 0]
	_wake.position = _water_contact(Vector3(0, WATER_Y, stern.z))
	if _surface_wake != null:
		# A light skiff sheds less foam than a sailing hull. Leave a short
		# pulse on the water for each pull rather than a continuous white jet.
		var pull := sin(TAU * rowing_time / CYCLE) if rowing else 0.0
		var wash := strength * (.56 + .16 * pull) if moving else 0.0
		_surface_wake.advance(delta, _wake.global_position + Vector3.UP * .02, global_basis.x, wash, teleported)
	_wake.emitting = moving
	_wake.amount_ratio = maxf(0.05, strength * strength)
	var wake_mat := _wake.process_material as ParticleProcessMaterial
	wake_mat.direction = Vector3(0, 0, -travel)
	wake_mat.initial_velocity_min = 0.08 + strength * 0.12
	wake_mat.initial_velocity_max = 0.2 + strength * 0.35
	for i in range(_bow_foam.size()):
		var side := 1.0 if i == 0 else -1.0
		var foam := _bow_foam[i]
		_stream_waterline(i, travel, strength * .78 if moving else 0.0)
		foam.emitting = moving
		foam.amount_ratio = maxf(0.05, strength)
		var mat := foam.process_material as ParticleProcessMaterial
		# World-space foam stays behind as the hull advances. Push it
		# sideways clear of the widening bow before it reaches the benches.
		mat.direction = Vector3(side, 0, -travel * .16).normalized()
		mat.initial_velocity_min = .34 + strength * .96
		mat.initial_velocity_max = .65 + strength * 1.06
		var spray := _bow_spray[i]
		spray.position = foam.position
		var contact := to_global(foam.position)
		var ahead := contact + global_basis.z * travel
		var impact := clampf(.45 + (surface_height_at(ahead)-contact.y)*4.0,.15,1.0)
		spray.emitting = moving and strength > 0.3
		spray.amount_ratio = clampf(strength * (.28 + impact), .05, 1.0)
		var spray_mat := spray.process_material as ParticleProcessMaterial
		spray_mat.direction = Vector3(side * 0.7, 0.65, -travel * 0.5).normalized()
		spray_mat.initial_velocity_min = 0.3 + strength * 0.3
		spray_mat.initial_velocity_max = .65 + strength * 1.2 + impact * .68
	if _wake_audio != null and _wake_audio.stream != null:
		var target := lerpf(-19.0, -6.0, strength) if moving else -80.0
		_wake_audio.volume_db = lerpf(_wake_audio.volume_db, target, 1.0 - exp(-delta * 4.0))
		_wake_audio.pitch_scale = lerpf(0.85, 1.05, strength)
		if _wake_audio.volume_db > -55.0 and not _wake_audio.playing:
			_wake_audio.play()
		elif _wake_audio.volume_db < -55.0 and _wake_audio.playing:
			_wake_audio.stop()
	_oar_audio_remaining = maxf(0.0, _oar_audio_remaining - delta)
	if _oar_audio != null and (_oar_audio_remaining == 0.0 or not rowing):
		_oar_audio.stop()
	_update_oar_fx(delta, teleported)

func _update_oar_fx(delta: float, teleported: bool) -> void:
	var entered := false
	for i in range(_oars.size()):
		var oar := _oars[i]
		if oar == null:
			continue
		var blade := to_local(oar.to_global(_blade_points[i]))
		var pivot := to_local(oar.global_position)
		var measured_velocity := (blade - _previous_blades[i]) / delta
		_blade_velocities[i] = _blade_velocities[i].lerp(measured_velocity, 1.0 - exp(-delta * 18.0)) if rowing and not teleported else Vector3.ZERO
		var blade_velocity: Vector3 = _blade_velocities[i]
		_previous_blades[i] = blade
		var depth := pivot.y - blade.y
		var water_y := surface_height_at(to_global(blade)) - global_position.y
		var contact := pivot.lerp(blade, clampf((pivot.y - water_y) / maxf(depth, 0.001), 0.0, 1.0))
		contact.y = water_y
		var pulling := rowing and not teleported and blade.y < water_y and blade_velocity.z > 0.15 and blade_velocity.length() < 6.0
		var force := clampf(blade_velocity.length() / 2.0, 0.15, 1.0)
		var spray := _oar_splash_l if i == 0 else _oar_splash_r
		spray.position = contact
		spray.emitting = pulling
		spray.amount_ratio = force
		var spray_mat := spray.process_material as ParticleProcessMaterial
		spray_mat.direction = Vector3(blade_velocity.x * 0.25, 0.9, 0.6).normalized()
		spray_mat.initial_velocity_max = lerpf(0.8, 1.6, force)
		var foam := _oar_foam[i]
		foam.position = contact
		foam.emitting = pulling
		foam.amount_ratio = force
		var foam_mat := foam.process_material as ParticleProcessMaterial
		foam_mat.direction = Vector3(blade_velocity.x, 0, maxf(0.1, blade_velocity.z)).normalized()
		if pulling and not _oar_pulling[i]:
			_oar_ripples[i].position = contact
			_oar_ripples[i].restart()
			entered = true
		_oar_pulling[i] = pulling
	if entered and _oar_audio != null and not _oar_audio.playing:
		_oar_audio.position = (_oar_foam[0].position + _oar_foam[1].position) * 0.5
		_play_stroke_audio()

# objetocaeagua.mp3 holds three splashes whose attacks start at 2.45/4.80/7.10 s
# (10 ms RMS envelope); each stroke starts a hair before one of them so the
# sound lands with the blade entering the water instead of ~0.45 s late.
const OAR_SPLASH_OFFSETS := [2.43, 4.78, 7.08]
var _oar_splash_idx := 0

func _play_stroke_audio() -> void:
	if _oar_audio != null and _oar_audio.stream != null:
		_oar_audio.pitch_scale = randf_range(0.94, 1.06)
		_oar_audio.volume_db = randf_range(-7.0, -4.0)
		_oar_audio.play(OAR_SPLASH_OFFSETS[_oar_splash_idx])
		_oar_splash_idx = (_oar_splash_idx + 1) % OAR_SPLASH_OFFSETS.size()
		_oar_audio_remaining = 1.15

func _snapshot() -> Dictionary:
	_sequence += 1
	var state := {"seq": _sequence, "pos": global_position, "yaw": rotation.y, "occupant": occupant, "reserved_by": reserved_by, "standing": occupant_standing, "offset": _stand_offset, "time": rowing_time, "rowing": rowing, "exit": exit_position, "can_exit": _can_exit}
	state["wolf"] = companion_id
	state["wolf_exit"] = companion_exit
	if boat_id != "lake":
		state["boat_id"] = boat_id
	if destroyed:
		# Always send the waterline, not a partially submerged starting pose.
		state["pos"] = _wreck_origin
		state["sink"] = sink_progress
		state["impact"] = _wreck_hit
	return state

func can_sync_to(id: int) -> bool:
	return boat_id == "lake" or world.net.east_boat_peers.has(id)

func send_snapshot(id: int) -> void:
	if can_sync_to(id):
		world.net.sync_rowboat.rpc_id(id, _snapshot())

func _send_state() -> void:
	_publish_state(false)

func _publish_state(ignite: bool) -> void:
	if not _networked() or not _authority():
		return
	var state := _snapshot()
	if ignite:
		state["ignite"] = true
	for id in world.net.players:
		if world.net.players[id].get("is_ai_bot",false):
			continue
		if not can_sync_to(id):
			continue
		if id != local_peer() and not world.net.players[id].get("offline", false) and world.net.peer_alive(id):
			world.net.sync_rowboat.rpc_id(id, state)

func apply_network_state(state: Dictionary) -> void:
	if _authority() or int(state.get("seq", -1)) <= _last_sequence:
		return
	if state.has("sink"):
		var t := clampf(float(state.sink), 0.0, 1.0)
		if not destroyed:
			global_position = state.pos
			rotation.y = state.yaw
			# A cached packet may be the first state seen by a loading coast.
			_begin_wreck(state.impact, t, _last_sequence >= 0 and state.get("ignite", false))
		elif t > sink_progress:
			_sink_to(t)
	elif _last_sequence < 0 and West.in_lock(state.pos):
		# A late observer must not see a hull fly here from its birth berth.
		global_position = state.pos
		rotation.y = state.yaw
	_last_sequence = int(state.seq)
	reserved_by=int(state.get("reserved_by",0))
	exit_position = state.exit
	companion_exit = state.get("wolf_exit", exit_position)
	var next_occupant: int = state.occupant
	if occupant != next_occupant:
		_release_passenger()
		occupant = next_occupant
	var next_companion := str(state.get("wolf", ""))
	if companion_id != next_companion:
		_release_companion()
		companion_id = next_companion
	_network_position = state.pos
	_network_yaw = state.yaw
	occupant_standing = bool(state.get("standing", false))
	var off = state.get("offset", Vector3.ZERO)
	_stand_offset = off if off is Vector3 else Vector3.ZERO
	rowing_time = state.time
	rowing = state.rowing
	_can_exit = state.can_exit

func save_state() -> Dictionary:
	var saved := {"x": global_position.x, "z": global_position.z, "yaw": rotation.y, "return": [return_position.x, return_position.y, return_position.z]}
	if destroyed:
		saved["destroyed"] = true
		return saved
	if not companion_id.is_empty():
		saved["wolf"] = companion_id
	var manager = world.get("survivor_bot_mgr")
	if not pending_bot_restore.is_empty():
		saved["bot_journey"]=pending_bot_restore
	elif reserved_by!=0 and manager!=null and manager.has_method("save_boat_journey"):
		saved["bot_journey"]=manager.save_boat_journey(self)
	return saved

func restore_hull(state: Dictionary, defer_contacts := false) -> bool:
	if destroyed or state.is_empty() or not _authority():
		return false
	var pos := Vector3(float(state.get("x", global_position.x)), lake_center.y, float(state.get("z", global_position.z)))
	var yaw := float(state.get("yaw", rotation.y))
	if not pos.is_finite() or not is_finite(yaw):
		return false
	rotation.y = yaw
	if state.get("destroyed", false):
		# Retire before the contact pass: another boat may now occupy this
		# berth. A restart never replays the explosion or the descent.
		global_position = _float_at(pos)
		_begin_wreck(global_position, 1.0, false)
		_abandon_ship([])
		return false
	# The solver leaves a smaller gap than the extra clearance for new
	# moorings. Only an actual overlap should invalidate a saved position.
	if contains_hull_at(pos, yaw, true) and (defer_contacts or _contacts_clear(pos, yaw)):
		global_position = _float_at(pos)
	elif not defer_contacts:
		global_position = clamp_to_lake(pos)
	return true

func restore_state(state: Dictionary, actor: Node3D = null) -> void:
	if not restore_hull(state):
		return
	var dry = state.get("return", [])
	if dry is Array and dry.size() == 3:
		return_position = Vector3(float(dry[0]), float(dry[1]), float(dry[2]))
	pending_bot_restore=str(state.get("bot_journey",""))
	if actor != null and not actor.is_dead:
		occupant = local_peer()
		companion_id = str(state.get("wolf", ""))
		_sync_passenger()

func _exit_tree() -> void:
	if is_instance_valid(companion):
		companion_exit = return_position
		_release_companion()
	if is_instance_valid(passenger) and passenger.is_inside_tree():
		passenger.end_rowing(return_position)
