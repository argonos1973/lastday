extends "res://scripts/EastBoat.gd"
## 7.2 m sloop moored at the east pier. A skipper steers (left/right) and trims
## the sheet (up/down, R = automatic trim); up to three passengers ride on the
## windward bench and cross the cockpit when the boat tacks. It reuses the
## rowboat's occupancy, reservation, network, save and companion plumbing;
## the sailing physics runs on the authority only and observers render the
## synced sail state. Bots skipper it through autopilot_input().
##
## Conventions (boat-local): +X port, +Y up, +Z bow, design waterline y=.20.
## rotation.y grows when the bow turns to port. boom/jib > 0: swung to port.
## heel > 0: mast leaning to port. rudder > 0: steering the bow to port.
const Wind := preload("res://scripts/SeaWind.gd")
const GameLang = preload("res://scripts/GameLang.gd")
const SAILBOAT_MODEL := "res://assets/models/props/sailboat.glb"
const WOOD_TEXTURE := "res://assets/models/props/rowboat_animated_rowboat_wood_diff_2k.jpg"
const BERTH := Vector3(514.0, .065, 680.0)
const PIER_BOARD_DISTANCE := 4.2
const CREW_SEATS := 3
const MASS := 950.0
const SAIL_AREA := 19.0
const AIR_DENSITY := 1.225
const BOOM_MIN := .087
const BOOM_MAX := 1.43
const JIB_MIN := .17
const JIB_MAX := 1.25
const MAX_RUDDER := .56
const RUDDER_RATE := 1.7
const SHEET_RATE := .33
const DRAG_LINEAR := .04
const DRAG_QUADRATIC := .03
const HULL_SPEED := 3.6
const WAVE_DRAG := .35
const TOP_SPEED := 7.0
const HALF_LENGTH := 3.25
const WATERLINE := .2
const HALF_BEAM := 1.05
const MIN_DEPTH := .45

## The keel and the 7,4 m hull need more than the rowing floor: route the
## bot's sea graph around coves the sloop cannot actually swing through.
func nav_requirements() -> Vector2:
	return Vector2(MIN_DEPTH + .12, 4.2)
const BOARD_DISTANCE := 3.2
const SEAT_Y := .80
const HELM_Z := -1.95
const CREW_Z := [-1.30, -.68, -.06]
const SHEET_BLOCK := Vector3(0, .47, -1.2)
const BOOM_SHEET_POINT := Vector3(0, -.05, -2.0)
const SAIL_AUDIO_DIR := "res://assets/audio/sailing/"
const SLOOP_SECTIONS := [Vector3(.10, .85, 3.05), Vector3(.74, .79, 1.65),
	Vector3(1, .76, 0), Vector3(.98, .80, -1.65), Vector3(.64, 1.42, -3.43)]

var velocity := Vector3.ZERO
var yaw_rate := 0.0
var rudder := 0.0
var sheet := .65
var boom := 0.0
var jib := 0.0
var heel := 0.0
var luff := 0.0
var sail_fill := 0.0
var hoist := 0.0
var board := 1.0
var hike := 0.0
var windward := -1.0
var autotrim := false
var awa := 0.0
var aws := 0.0
var crew: Array = [0, 0, 0]
var crew_return: Dictionary = {}
var crew_exit: Dictionary = {}
var crew_actors: Dictionary = {}
# A walking sailor keeps their berth but is no longer pinned to the bench.
var crew_offsets: Dictionary = {}
var restored_riders: Array = []
var gybes := 0
var bumps := 0
var _heel_rate := 0.0
var _side_blend := -1.0
var _ap_tack := 0.0
var _ap_coast := false
var _ap_stop := false
var _ap_departing := false
var _ap_pushoff := 0.0
var _ap_pushoff_dir := Vector3.ZERO
var _grip_axis := Vector3.RIGHT
var _net_velocity := Vector3.ZERO
var _net_age := 0.0
var _target: Dictionary = {}
var _pinned_time := 0.0
var _ap_error := 0.0
var _sail_send_timer := 0.0
var _seen_gybes := 0
var _seen_bumps := 0
var _vis_pitch := 0.0
var _vis_roll := 0.0
var _vis_heave := 0.0
var _vis_pitch_rate := 0.0
var _last_view_seconds := -1.0
var _boom_node: Node3D
var _jib_node: Node3D
var _rudder_node: Node3D
var _extension_node: Node3D
var _board_node: Node3D
var _vane_node: Node3D
var _fenders: Node3D
var _main_material: ShaderMaterial
var _jib_material: ShaderMaterial
var _jib_rest_basis := Basis.IDENTITY
var _tiller_end_rest := Vector3(0, -.08, 1.4)
var _rudder_rest := Vector3(0, 1.06, -3.66)
var _ropes: Dictionary = {}
var _grip_local := Vector3.ZERO
var _sheet_hand_local := Vector3.ZERO
var _fx: Dictionary = {}
var _audio: Dictionary = {}
var _creak_timer := 2.0
var _slap_timer := 1.0
var _ping_timer := 4.0
var _bow_immersion := NAN
var _bow_rise := 0.0
var _bow_cooldown := 0.0
var _audio_rng := RandomNumberGenerator.new()

func _create_hull_collision() -> void:
	_add_hull_box(Vector3(0, .55, .05), Vector3(2.3, .95, 7.0))

func _ready() -> void:
	mooring = BERTH
	super()
	var fittings := _detail_model() if visual != null else null
	if fittings != null:
		for m in visual.find_children("*", "MeshInstance3D", true, false):
			var mesh_name := str(m.name)
			m.visibility_range_end = 420.0 if mesh_name in ["MainSail", "JibSail", "Rig", "Hull", "BoomMesh"] else 160.0
		# Fit hardware to the unscaled hull, never to Aurora's enlarged rig.
		var details := fittings.instantiate()
		visual.add_child(details)
		for part: MeshInstance3D in details.find_children("*", "MeshInstance3D", true, false):
			part.layers = 1 << 17
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.visibility_range_end = 85.0

func _join_fleet() -> void:
	super()
	_remote_action("hello")

func _detail_model() -> PackedScene:
	return load("res://assets/models/props/sloop_details.glb")

# Transverse and longitudinal scales, relative to Esperanza's waterline.
func _water_fx_scale() -> Vector2:
	return Vector2.ONE

func _full_wash_speed() -> float:
	return 4.4

func _wash_sections() -> Array:
	return SLOOP_SECTIONS

func _flat(v: Vector3) -> Vector3:
	v.y = 0.0
	return v.normalized() if v.length_squared() > 1e-8 else Vector3.FORWARD

#region Visual
func _create_visual() -> Node3D:
	var model: Node3D = load(SAILBOAT_MODEL).instantiate()
	_boom_node = model.find_child("Boom", true, false)
	_jib_node = model.find_child("Jib", true, false)
	_rudder_node = model.find_child("Rudder", true, false)
	_extension_node = model.find_child("TillerExtension", true, false)
	_board_node = model.find_child("Centerboard", true, false)
	_vane_node = model.find_child("Windvane", true, false)
	_fenders = model.find_child("Fenders", true, false)
	if _jib_node != null:
		_jib_rest_basis = _jib_node.basis
	if _rudder_node != null:
		_rudder_rest = _rudder_node.position
		var tiller := _rudder_node.find_child("TillerEnd", true, false) as Node3D
		if tiller != null:
			_tiller_end_rest = tiller.position
	var wood: Texture2D = load(WOOD_TEXTURE) if ResourceLoader.exists(WOOD_TEXTURE) else null
	var finishes: Dictionary = {}
	for m: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		for i in m.mesh.get_surface_count():
			var base := m.mesh.surface_get_material(i) as StandardMaterial3D
			if base == null:
				continue
			var key := str(base.resource_name)
			if str(m.name) in ["MainSail", "JibSail"]:
				var sail := ShaderMaterial.new()
				sail.shader = load("res://shaders/sail.gdshader")
				var is_jib := str(m.name) == "JibSail"
				sail.set_shader_parameter("jib", 1.0 if is_jib else 0.0)
				sail.set_shader_parameter("chord_foot", 2.4 if is_jib else 3.2)
				sail.set_shader_parameter("chord_head", .08 if is_jib else .3)
				sail.set_shader_parameter("span", 6.4 if is_jib else 7.24)
				sail.set_shader_parameter("luff_y", Vector2(.16, 6.55) if is_jib else Vector2(.06, 7.3))
				sail.set_shader_parameter("luff_z", -.05 if is_jib else -.07)
				sail.set_shader_parameter("twist", .25 if is_jib else .35)
				m.set_surface_override_material(i, sail)
				if is_jib:
					_jib_material = sail
				else:
					_main_material = sail
				continue
			if not finishes.has(key):
				var finish := base.duplicate() as StandardMaterial3D
				if key in ["SB_Teak", "SB_Spar"] and wood != null:
					finish.albedo_texture = wood
					finish.albedo_color = Color(.79, .76, .68) if key == "SB_Teak" else Color(.90, .89, .82)
					finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
					finish.uv1_scale = Vector3(.9, .9, .9) if key == "SB_Teak" else Vector3(2.5, .35, 1)
					finish.roughness = .48 if key == "SB_Teak" else .36
				elif key == "SB_Topside":
					finish.albedo_color = Color(.83, .84, .80)
					finish.roughness = .28
					finish.clearcoat_enabled = true
					finish.clearcoat = .35
				finishes[key] = finish
			m.set_surface_override_material(i, finishes[key])
	for rope_name in ["mainsheet", "mainsheet_tail", "jib_sheet", "lazy_sheet"]:
		var rope := MeshInstance3D.new()
		rope.name = "Rope_" + rope_name
		var cylinder := CylinderMesh.new()
		cylinder.top_radius = .0075
		cylinder.bottom_radius = .0075
		cylinder.height = 1.0
		cylinder.radial_segments = 5
		cylinder.rings = 1
		var mat := StandardMaterial3D.new()
		mat.albedo_color = Color(.78, .72, .58)
		mat.roughness = .9
		cylinder.material = mat
		rope.mesh = cylinder
		rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		model.add_child(rope)
		_ropes[rope_name] = rope
	return model

func _set_rope(rope_name: String, a: Vector3, b: Vector3, sag := 0.0) -> void:
	var rope: MeshInstance3D = _ropes.get(rope_name)
	if rope == null:
		return
	var mid := (a + b) * .5 + Vector3.DOWN * sag
	var axis := b - a
	var length := axis.length()
	if length < .01:
		rope.visible = false
		return
	rope.visible = true
	var y := axis / length
	var x := y.cross(Vector3.FORWARD if absf(y.z) < .9 else Vector3.RIGHT).normalized()
	var z := x.cross(y).normalized()
	rope.transform = Transform3D(Basis(x, y * length, z), mid)

func _update_rig(delta: float) -> void:
	if _boom_node != null:
		_boom_node.rotation = Vector3(0, -boom, 0)
	if _jib_node != null:
		_jib_node.basis = _jib_rest_basis * Basis(Vector3.UP, -jib)
	var seconds := Wind.seconds()
	for mat in [_main_material, _jib_material]:
		if mat != null:
			mat.set_shader_parameter("fill", sail_fill)
			mat.set_shader_parameter("luff", luff)
			mat.set_shader_parameter("hoist", hoist)
			mat.set_shader_parameter("sail_time", seconds)
	if _rudder_node != null:
		_rudder_node.rotation = Vector3(0, -rudder, 0)
	var tiller_end := _rudder_rest + Basis(Vector3.UP, -rudder) * _tiller_end_rest
	if _board_node != null:
		_board_node.rotation = Vector3(lerpf(1.45, 0.0, board), 0, 0)
	if _vane_node != null:
		var from_local := Vector3(sin(awa), 0, cos(awa))
		_vane_node.rotation.y = lerp_angle(_vane_node.rotation.y, atan2(from_local.x, from_local.z), 1.0 - exp(-delta * 6.0))
	if _fenders != null:
		_fenders.visible = hoist < .02 and velocity.length() < .3 and global_position.distance_to(BERTH) < 3.0
	# Tiller extension: from the tiller end toward the skipper's aft hand.
	var side := signf(_side_blend) if absf(_side_blend) > .01 else windward
	var helm_seat := _seat_origin(-1)
	var hiking := hike * absf(_side_blend)
	var rest_hand := helm_seat + Vector3(-side * lerpf(.30, .15, hiking), .42, -.24)
	var direction := (rest_hand - tiller_end)
	var extension_length := clampf(direction.length(), .55, 1.8)
	if occupant == 0:
		direction = Vector3(0, -.15, 1)
		extension_length = .74
	direction = direction.normalized()
	_grip_axis = direction
	_grip_local = tiller_end + direction * extension_length
	if _extension_node != null:
		var up := Vector3.UP if absf(direction.y) < .95 else Vector3.RIGHT
		var x := up.cross(direction).normalized()
		# Telescopic extension lets the skipper retain a bent arm while
		# hiking or moving the tiller to either side of the cockpit.
		_extension_node.transform = Transform3D(Basis(x, direction.cross(x).normalized(),
			direction * (extension_length / .74)), tiller_end)
	# Center mainsheet: boom -> floor block -> skipper's forward hand.
	var boom_point := Basis(Vector3.UP, -boom) * BOOM_SHEET_POINT + Vector3(0, 1.95, 1.18)
	_set_rope("mainsheet", boom_point, SHEET_BLOCK, 0.0)
	_sheet_hand_local = helm_seat + Vector3(side * lerpf(-.32, .08, hiking), .42, .30)
	if occupant != 0:
		_set_rope("mainsheet_tail", SHEET_BLOCK, _sheet_hand_local, .04)
	else:
		_set_rope("mainsheet_tail", SHEET_BLOCK, SHEET_BLOCK + Vector3(.18, -.04, .25), 0.0)
	if _jib_node != null:
		var clew := _jib_node.transform * Vector3(0, 1.0, -2.24)
		var lee := 1.0 if jib >= 0.0 else -1.0
		var fairlead := Vector3(lee * .92, .97, -.45)
		var lazy := Vector3(-lee * .92, .97, -.45)
		_set_rope("jib_sheet", clew, fairlead, 0.0)
		_set_rope("lazy_sheet", clew, lazy, .35 * hoist)
		(_ropes["lazy_sheet"] as Node3D).visible = hoist > .1
		(_ropes["jib_sheet"] as Node3D).visible = hoist > .1
#endregion

#region Occupancy
func _crew_count() -> int:
	var total := 0
	for id in crew:
		total += int(int(id) != 0)
	return total

func has_crew(peer_id: int) -> bool:
	return peer_id != 0 and crew.has(peer_id)

func carries(peer_id: int) -> bool:
	return peer_id != 0 and (occupant == peer_id or crew.has(peer_id))

func standing_offset(peer_id: int) -> Vector3:
	return crew_offsets.get(peer_id, Vector3.INF) if has_crew(peer_id) else super(peer_id)

func actor_standing_offset(actor: Node3D) -> Vector3:
	if actor == passenger:
		return standing_offset(occupant)
	var id = crew_actors.find_key(actor)
	return standing_offset(id) if id != null else Vector3.INF

func get_interaction_text(_actor = null) -> String:
	if reserved_by != 0 and occupant != reserved_by:
		return GameLang.t("Velero reservado por un superviviente", "Sailboat reserved by a survivor")
	if occupant == 0:
		return GameLang.t("Subir al velero al timón - [F]", "Board the sailboat at the helm - [F]")
	if _crew_count() < CREW_SEATS and _bot_proxy(occupant) == null:
		return GameLang.t("Subir al velero como pasajero - [F]", "Board the sailboat as a passenger - [F]")
	return GameLang.t("Velero completo", "Sailboat full")

func boarding_distance(pos: Vector3) -> float:
	return _boarding_distance_local(to_local(pos))

func _boarding_distance_local(local: Vector3) -> float:
	var nearest := Vector3(clampf(local.x, -HALF_BEAM, HALF_BEAM), 0, clampf(local.z, -3.5, 3.6))
	return Vector2(local.x - nearest.x, local.z - nearest.z).length()

func can_board_from(pos: Vector3) -> bool:
	return not destroyed and pos.is_finite() and absf(pos.y - global_position.y) <= 3.0 and boarding_distance(pos) <= PIER_BOARD_DISTANCE

func interact(actor: Node) -> void:
	if actor == null or actor.get("is_dead") == true or not can_board_from(actor.global_position):
		return
	if actor.get("is_sleeping") == true or actor.get("_interact_busy") == true or actor.get("_consumption_pending") == true:
		return
	if actor.get_held_item() != null:
		actor._store_held_item()
		if actor.get_held_item() != null:
			actor.notice.emit(GameLang.t("Guarda el objeto de las manos antes de embarcar.", "Put away what you are holding before boarding."))
			return
	if _authority():
		request_action(local_peer(), "enter")
	else:
		_remote_action("enter")

func request_toggle_stand() -> void:
	if _authority():
		request_action(local_peer(), "helm")
	else:
		_remote_action("helm")

func request_toggle_autotrim() -> void:
	if _authority():
		request_action(local_peer(), "trim")
	else:
		_remote_action("trim")

func reserve_for_bot(peer_id: int) -> bool:
	return _crew_count() == 0 and super(peer_id)

func request_action(sender: int, action: String) -> void:
	if destroyed or not _authority() or not _peer_alive(sender):
		return
	var departing_bot := action == "enter" and occupant == 0 and _bot_proxy(sender) != null
	match action:
		"stand":
			return
		"trim":
			if occupant == sender and _rate_ok(sender):
				autotrim = not autotrim
				_send_state()
			return
		"helm":
			_swap_helm(sender)
			return
		"enter":
			if occupant != 0 and not crew.has(sender):
				_board_crew(sender)
				return
		"exit":
			if crew.has(sender):
				_leave_crew(sender)
				return
	super(sender, action)
	if departing_bot and occupant == sender:
		_ap_departing = true
		_ap_tack = 0.0
		if _hull_depth(global_position) < 4.0:
			_ap_pushoff = 13.0
			_ap_pushoff_dir = _flat(global_basis.z)

func _rate_ok(sender: int) -> bool:
	var now := Time.get_ticks_msec()
	if now - int(_request_times.get(sender, -1000)) < 250 and _bot_proxy(sender) == null:
		return false
	_request_times[sender] = now
	return true

func _board_crew(sender: int) -> void:
	if not _rate_ok(sender) or _crew_count() >= CREW_SEATS or reserved_by not in [0, occupant] \
			or _bot_proxy(occupant) != null or not pending_bot_restore.is_empty():
		return
	if world.has_method("occupied_boat") and world.occupied_boat(sender) != null:
		return
	var actor := _actor_for(sender)
	var pos: Vector3 = actor.global_position if actor != null else world.net.players[sender].get("pos", Vector3.INF)
	if not can_board_from(pos):
		return
	if actor != null and (actor.get("is_sleeping") == true or actor.get("_interact_busy") == true or actor.get("_consumption_pending") == true):
		return
	var seat := crew.find(0)
	crew[seat] = sender
	crew_return[sender] = pos
	crew_exit.erase(sender)
	var feet := _boarding_offset(pos)
	if feet.is_finite():
		crew_offsets[sender] = feet
	_sync_crew()
	_send_state()

func _leave_crew(sender: int, forced := false) -> void:
	var seat := crew.find(sender)
	if seat < 0:
		return
	var exit_pos := Vector3.INF
	if forced:
		exit_pos = crew_return.get(sender, global_position)
	else:
		var shore := find_exit_position()
		if shore.is_empty():
			return
		exit_pos = shore.position
	_release_crew(sender, exit_pos)

func _release_crew(sender: int, exit_pos: Vector3) -> void:
	crew[crew.find(sender)] = 0
	crew_offsets.erase(sender)
	crew_exit[sender] = exit_pos
	_detach_crew(sender, exit_pos)
	if _networked() and world.net.players.has(sender):
		world.net.players[sender]["pos"] = exit_pos
	var proxy := _rider_proxy(sender)
	if proxy != null:
		proxy.global_position = exit_pos
		proxy.set_meta("saved_pos", exit_pos)
	crew_return.erase(sender)
	if not destroyed:
		_send_state()

func _abandon_ship(exits: Array[Vector3]) -> void:
	velocity = Vector3.ZERO
	yaw_rate = 0.0
	for id in crew.duplicate():
		if id != 0:
			_release_crew(id, _abandon_position(id, exits))
	super(exits)

func _swap_helm(sender: int) -> void:
	if not _rate_ok(sender):
		return
	if crew.has(sender) and occupant != 0 and not _peer_alive(occupant):
		_exchange_helm(crew.find(sender))
		return
	if crew.has(sender) and occupant == 0 and reserved_by == 0 and pending_bot_restore.is_empty():
		var seat := crew.find(sender)
		crew[seat] = 0
		crew_offsets.erase(sender)
		return_position = crew_return.get(sender, return_position)
		crew_return.erase(sender)
		crew_actors.erase(sender)
		occupant = sender
		_axis = Vector2.ZERO
		occupant_standing = false
		_input_age = 0.0
		_sync_passenger()
		_send_state()
	elif occupant == sender and companion_id.is_empty() and _bot_proxy(sender) == null:
		# With every bench occupied, exchange places with the first sailor.
		if _crew_count() == CREW_SEATS:
			_exchange_helm(0)
			return
		var seat := crew.find(0)
		crew[seat] = sender
		crew_return[sender] = return_position
		if is_instance_valid(passenger):
			crew_actors[sender] = passenger
		passenger = null
		occupant = 0
		autotrim = false
		_axis = Vector2.ZERO
		_send_state()

## Exchange the helm with a seated rider, retaining both sailors aboard.
func _exchange_helm(seat: int) -> void:
	var next := int(crew[seat])
	crew_offsets.erase(next)
	var next_return: Vector3 = crew_return.get(next, return_position)
	crew[seat] = occupant
	crew_return.erase(next)
	crew_return[occupant] = return_position
	if is_instance_valid(passenger):
		crew_actors[occupant] = passenger
	passenger = crew_actors.get(next)
	crew_actors.erase(next)
	occupant = next
	return_position = next_return
	occupant_standing = false
	_stand_offset = Vector3.ZERO
	_axis = Vector2.ZERO
	_input_age = 0.0
	_sync_passenger()
	_sync_crew()
	_send_state()

func _release_dead_crew() -> void:
	for id in crew.duplicate():
		if int(id) != 0 and not _peer_alive(int(id)):
			if _keep_disconnected_rider(int(id)):
				continue
			var actor := _actor_for(int(id))
			var proxy := _rider_proxy(int(id))
			var dead: bool = (actor != null and actor.get("is_dead") == true) or (proxy != null and bool(proxy.get_meta("proxy_dead", false)))
			crew_return[int(id)] = global_position if dead else crew_return.get(int(id), global_position)
			_leave_crew(int(id), true)

func return_position_for(peer_id: int) -> Vector3:
	return crew_return.get(peer_id, return_position)

func release_disconnected_peer(peer_id: int) -> void:
	if not _authority():
		return
	if _keep_disconnected_rider(peer_id):
		if occupant == peer_id:
			_axis = Vector2.ZERO
		_sync_authoritative_position()
		return
	if crew.has(peer_id):
		_leave_crew(peer_id, true)
	else:
		super(peer_id)

func _keep_disconnected_rider(peer_id: int) -> bool:
	var proxy := _rider_proxy(peer_id)
	return proxy != null and not str(proxy.get_meta("client_id", "")).is_empty() \
		and not bool(proxy.get_meta("is_ai_bot", false)) \
		and not bool(proxy.get_meta("proxy_dead", false)) and float(proxy.get_meta("saved_health", 100.0)) > 0.0 \
		and float(proxy.get_meta("proxy_health", 100.0)) > 0.0

func _occupant_dead() -> bool:
	var proxy := _rider_proxy(occupant)
	return super() or (proxy != null and (bool(proxy.get_meta("proxy_dead", false)) or float(proxy.get_meta("saved_health", 100.0)) <= 0.0))

func rider_position(peer_id: int) -> Vector3:
	if not carries(peer_id):
		return global_position
	var offset := standing_offset(peer_id)
	if offset.is_finite():
		return to_global(_standing_sync_offset(_actor_for(peer_id), offset))
	var seat := -1 if occupant == peer_id else crew.find(peer_id)
	return to_global(_seat_origin(seat))

## JSON-safe authority state; connection IDs are replaced when the same identity returns.
func rider_save_state(peer_id: int) -> Dictionary:
	if not carries(peer_id):
		return {}
	var shore := return_position_for(peer_id)
	var offset := standing_offset(peer_id)
	var standing := offset.is_finite()
	offset = _standing_sync_offset(_actor_for(peer_id), offset) if standing else Vector3.ZERO
	return {"boat_id": boat_id, "seat": -1 if occupant == peer_id else crew.find(peer_id),
		"standing": standing, "offset": [offset.x, offset.y, offset.z],
		"return": [shore.x, shore.y, shore.z]}

static func _saved_vector(value: Variant) -> Vector3:
	if not value is Array or value.size() != 3:
		return Vector3.INF
	for component in value:
		if not component is float and not component is int:
			return Vector3.INF
	return Vector3(float(value[0]), float(value[1]), float(value[2]))

func _valid_saved_offset(offset: Vector3) -> bool:
	return boat_local_walkable(Vector2(offset.x, offset.z))

## Reserve a saved berth without replacing another sailor or trusting a client's position.
func restore_rider(peer_id: int, state: Dictionary) -> bool:
	if destroyed or not _authority() or peer_id == 0 or str(state.get("boat_id", "")) != boat_id:
		return false
	var seat := int(state.get("seat", -2))
	var shore := _saved_vector(state.get("return"))
	var offset := _saved_vector(state.get("offset"))
	if seat < -1 or seat >= CREW_SEATS or not shore.is_finite() or not offset.is_finite():
		return false
	if carries(peer_id) and seat != (-1 if occupant == peer_id else crew.find(peer_id)):
		return false
	if (seat < 0 and occupant not in [0, peer_id]) or (seat >= 0 and int(crew[seat]) not in [0, peer_id]):
		return false
	var standing := bool(state.get("standing", false))
	if standing and ((seat >= 0 and not has_method("deck_command")) or not _valid_saved_offset(offset)):
		return false
	if seat < 0:
		occupant = peer_id
		return_position = shore
		occupant_standing = standing
		_stand_offset = offset if standing else Vector3.ZERO
		_axis = Vector2.ZERO
	else:
		crew[seat] = peer_id
		crew_return[peer_id] = shore
		if standing:
			crew_offsets[peer_id] = offset
		else:
			crew_offsets.erase(peer_id)
	crew_exit.erase(peer_id)
	_sync_authoritative_position()
	return true

## Rebind a retained body atomically before any delayed reconnect payload is sent.
func rebind_rider(previous: int, peer_id: int) -> void:
	if not _authority() or previous == peer_id or not carries(previous):
		return
	if occupant == previous:
		occupant = peer_id
		passenger = null
	else:
		crew[crew.find(previous)] = peer_id
		crew_return[peer_id] = crew_return.get(previous, return_position)
		crew_return.erase(previous)
		crew_actors.erase(previous)
		if crew_offsets.has(previous):
			crew_offsets[peer_id] = crew_offsets[previous]
			crew_offsets.erase(previous)
	crew_exit.erase(peer_id)
	_request_times.erase(previous)
	_sync_authoritative_position()

func _detach_crew(peer_id: int, exit_pos: Vector3) -> void:
	var actor = crew_actors.get(peer_id)
	crew_actors.erase(peer_id)
	if is_instance_valid(actor) and actor != passenger and actor.get("rowing_boat") == self:
		if actor.is_inside_tree():
			actor.end_rowing(exit_pos)
		else:
			actor.rowing_boat = null

func _sync_crew() -> void:
	for id in crew_actors.keys():
		if not crew.has(id):
			_detach_crew(int(id), crew_exit.get(id, crew_return.get(id, global_position)))
	for seat in CREW_SEATS:
		var id := int(crew[seat])
		if id == 0:
			continue
		var actor := _actor_for(id)
		if actor == null or actor.get("third_person_model") == null or actor.get("is_dead") == true:
			continue
		if crew_actors.get(id) != actor:
			crew_actors[id] = actor
			if actor.get("rowing_boat") != self:
				actor.begin_rowing(self)
		actor.global_position = rider_position(id)
		if not crew_offsets.has(id):
			actor.rotation.y = rotation.y + PI

func _standing_sync_offset(actor: Node, off: Vector3) -> Vector3:
	# Only the local walker predicts between accepted boat snapshots.
	var lo = actor.get("_boat_local_offset") if actor != null else null
	if lo is Vector2 and bool(actor.get("_boat_standing")) and not bool(actor.get("is_puppet")):
		var local := Vector2(lo.x, lo.y)
		var deck_y := boat_deck_height(local) if has_method("boat_deck_height") else off.y
		off = Vector3(lo.x, deck_y, lo.y)
	return off


func _sync_passenger() -> void:
	if occupant == 0:
		return
	var actor := _actor_for(occupant)
	if actor == null or actor.get("third_person_model") == null or actor.get("is_dead") == true:
		return
	if passenger != actor:
		passenger = actor
		if actor.get("rowing_boat") != self:
			passenger.begin_rowing(self)
	passenger.global_position = rider_position(occupant)
	if not occupant_standing:
		passenger.rotation.y = rotation.y + PI

func _sync_authoritative_position() -> void:
	var riders := {occupant: -1} if occupant != 0 else {}
	for seat in CREW_SEATS:
		if int(crew[seat]) != 0:
			riders[int(crew[seat])] = seat
	for id: int in riders:
		var pos := rider_position(id)
		if world.get("net") != null and world.net.players.has(id):
			world.net.players[id]["pos"] = pos
			if not standing_offset(id).is_finite():
				world.net.players[id]["rot"] = rotation.y + PI
		var proxy := _rider_proxy(id)
		if proxy != null:
			proxy.global_position = pos
			proxy.set_meta("saved_pos", pos)

func _physics_process(delta: float) -> void:
	if world.get("_scene_quitting") == true:
		return
	if _authority():
		_release_dead_crew()
	super(delta)
	if _authority() and occupant == 0 and _crew_count() > 0 and _exit_timer <= 0:
		_exit_timer = .3
		var shore := find_exit_position()
		_can_exit = not shore.is_empty()
		if _can_exit:
			exit_position = shore.position
	if _authority() and _networked() and occupant == 0:
		_sail_send_timer += delta
		if _sail_send_timer >= .1 and (_crew_count() > 0 or velocity.length() > .05 or (hoist > .001 and hoist < .999)):
			_sail_send_timer = 0.0
			_send_state()

func _exit_tree() -> void:
	for id in crew_actors.keys():
		_detach_crew(int(id), crew_return.get(id, return_position))
	super()
#endregion

#region Hull geometry
func hull_contact_half_length() -> float:
	return 3.50

func hull_contact_radius() -> float:
	return 1.05

func hull_mass() -> float:
	return MASS

func collision_velocity() -> Vector3:
	var result := velocity
	result.y = 0.0
	return result

func add_collision_velocity(delta_v: Vector3) -> void:
	if not delta_v.is_finite():
		return
	velocity += delta_v
	velocity.y = 0.0
	if velocity.length() > TOP_SPEED:
		velocity = velocity.normalized() * TOP_SPEED

func add_collision_yaw_rate(delta_w: float) -> void:
	if is_finite(delta_w):
		yaw_rate = clampf(yaw_rate + delta_w, -1.25, 1.25)

func _register_hull_impact(_strength: float) -> void:
	bumps += 1

func contains_hull_at(pos: Vector3, yaw: float, ignore_contacts := false) -> bool:
	if not _inside_boating_bounds(pos):
		return false
	var heading := Vector3(sin(yaw), 0, cos(yaw))
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	# Keel clearance follows create_sailboat.section with a 3 cm margin.
	# The flared sides need only surface clearance; their bottom is above
	# the waterline. Include the transom corners in pier contact checks.
	for sample: Array in [[0.0, 0.0, MIN_DEPTH], [3.6, 0.0, .04], [-3.5, 0.0, .12],
			[-3.5, .98, .04], [-3.5, -.98, .04], [0.0, 1.2, .04], [0.0, -1.2, .04],
			[1.8, 0.0, .38], [-1.9, 0.0, .36], [1.8, .8, .04], [1.8, -.8, .04],
			[-1.9, 1.15, .04], [-1.9, -1.15, .04]]:
		var point: Vector3 = pos + heading * float(sample[0]) + side * float(sample[1])
		if Coast.pier_hull_blocked(point):
			return false
		if _hull_depth(point) < float(sample[2]):
			return false
	if not ignore_contacts and not _contacts_clear(pos, yaw, .045):
		return false
	return true

func settle_mooring() -> void:
	_mooring_settled = true

# (half beam, half length) probing frame: Aurora's wide hull and long ends
# put the sloop's raw offsets inside her own freeboard, so shore exits scale.
func _exit_dims() -> Vector2:
	return Vector2(HALF_BEAM, 3.55)

func _board_reach() -> float:
	return BOARD_DISTANCE

func find_exit_at(at: Vector3, heading_yaw := NAN) -> Dictionary:
	if world.get_sea_depth_at(at) > 3.0 and at.x > Coast.PIER.x + 20 and not Coast.near_salinas_pier(at):
		return {}
	var yaw := rotation.y if is_nan(heading_yaw) else heading_yaw
	var heading := Vector3(sin(yaw), 0, cos(yaw))
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	var dims := _exit_dims()
	var candidates: Array = []
	for spread in [.65, 1.25, 1.85, 2.35, 3.1]:
		var lateral: float = dims.x + spread
		for along_scale in [0.0, -.4, .4, -.75, .75]:
			var along: float = along_scale * dims.y
			for s in [1.0, -1.0]:
				candidates.append(at + side * s * lateral + heading * along)
	for beyond in [.5, 1.3, 2.1]:
		candidates.append(at + heading * (dims.y + beyond))
		candidates.append(at - heading * (dims.y + beyond))
	# Dry ground first; a knee-deep wade ashore only when nothing dry is in reach.
	var bot := _bot_skipper()
	for wade in [false, true]:
		for p: Vector3 in candidates:
			var offset := p - at
			if _boarding_distance_local(Vector3(side.dot(offset), 0, heading.dot(offset))) > _board_reach() - .04:
				continue
			var hit := _shore_hit(p)
			if hit.is_empty() or hit.normal.y < .8 or hit.position.y > 1.5:
				continue
			var depth: float = world.get_river_surface_y_at(at) - hit.position.y
			if depth > ((.05 if bot else .35) if wade else -.015):
				continue
			var pos: Vector3 = hit.position + Vector3.UP * .08
			if bot and world.get_sea_walk_depth_at(pos) > .06:
				continue
			if _exit_clear(pos):
				return {"position": pos}
	return {}

func deck_contains(local: Vector3) -> bool:
	return not destroyed and absf(local.x) <= 1.12 and local.z >= -3.5 and local.z <= 3.55 and local.y > .3

func companion_seat() -> Vector3:
	return Vector3(0, 1.32, 2.35)

func _seat_origin(seat: int) -> Vector3:
	var side := _side_blend
	var crossing := 1.0 - absf(side)
	var reach := hike * (1.0 - crossing)
	var z: float = HELM_Z if seat < 0 else float(CREW_Z[clampi(seat, 0, CREW_SEATS - 1)])
	return Vector3(side * lerpf(.82, 1.0, reach), SEAT_Y + .14 * reach - .06 * crossing, z)
#endregion

#region Physics (authority)
func accept_input(sender: int, axis: Vector2) -> void:
	if occupant_standing:
		super(sender, axis)
		return
	if not _authority() or sender != occupant or occupant == 0 or not axis.is_finite():
		return
	_input_age = 0.0
	_axis = Vector2(clampf(axis.x, -1.0, 1.0), clampf(axis.y, -1.0, 1.0))

func _bot_skipper() -> bool:
	return occupant != 0 and _bot_proxy(occupant) != null

static func lift_coefficient(alpha: float) -> float:
	if alpha < .38:
		return 1.45 * sin(alpha / .38 * PI * .5)
	return 1.45 * cos(clampf((alpha - .38) / (PI * .5 - .38), 0.0, 1.0) * PI * .5)

static func drag_coefficient(alpha: float) -> float:
	return .07 + 1.25 * sin(alpha) * sin(alpha)

## Aerodynamic force per unit dynamic pressure and area for a sail whose
## boom sits at `boom_angle`. Lift is normal to the flow on the side the
## cloth is pushed toward (away from the face the wind strikes), so a beam
## reach drives forward and a backed sail pushes the bow off. Pointing too
## high (apparent wind under ~20 degrees) lets the jib backwind the main and
## the drive collapses: the no-go zone.
static func sail_force(flow: Vector3, fwd: Vector3, port: Vector3, boom_angle: float, attack: float) -> Vector3:
	var chord := -fwd * cos(boom_angle) + port * sin(boom_angle)
	var face := Vector3.UP.cross(chord)
	if face.dot(flow) < 0.0:
		face = -face
	var lift_dir := face - flow * face.dot(flow)
	lift_dir = lift_dir.normalized() if lift_dir.length_squared() > 1e-8 else Vector3.ZERO
	var apparent := absf(atan2(-flow.dot(port), -flow.dot(fwd)))
	var pointing := smoothstep(.35, .6, apparent)
	return lift_dir * lift_coefficient(attack) * pointing + flow * drag_coefficient(attack) * lerpf(.6, 1.0, pointing)

## Sheet setting that holds the boom ~20 degrees inside the streaming angle.
static func trimmed_sheet(free_angle: float) -> float:
	var wanted := clampf(absf(free_angle) - .36, BOOM_MIN, BOOM_MAX)
	return clampf(inverse_lerp(BOOM_MIN, BOOM_MAX, wanted), 0.0, 1.0)

func _desired_hoist(helm: bool, moored: bool, bot: bool) -> float:
	return (.25 if bot and _ap_coast else 1.0) if helm and not moored else 0.0

func simulate(delta: float) -> void:
	if destroyed:
		return
	_input_age += delta
	# A crewed departure from the pier can be pushed straight off the timbers
	# with the boat hook while the sails are still down. Without this small
	# offshoring motion a head-to-wind sloop has no steerage and its stern
	# cannot sweep clear of the hut before the first tack.
	if _ap_pushoff > 0.0 and _bot_skipper():
		var push_step := global_position + _ap_pushoff_dir * delta * .52
		if contains_hull_at(push_step, rotation.y, true):
			global_position = _float_at(push_step)
			_ap_pushoff = maxf(0.0, _ap_pushoff - delta * .52)
		else:
			_ap_pushoff = 0.0
	_hull_impact_cooldown = maxf(0.0, _hull_impact_cooldown - delta)
	_apply_external_push(delta)
	if (_input_age > .5 and not _bot_skipper()) or occupant == 0:
		_axis = Vector2.ZERO
	var helm := occupant != 0 and _peer_alive(occupant)
	var bot := _bot_skipper()
	var externally_pushed := not _external_push.is_zero_approx()
	var anchored := (not (helm or _crew_count() > 0) or (bot and _ap_stop)) and not externally_pushed
	var desired_hoist := _desired_hoist(helm, anchored, bot)
	hoist = move_toward(hoist, desired_hoist, delta * (.5 if desired_hoist > hoist else .8))
	rudder = move_toward(rudder, -_axis.x * MAX_RUDDER if helm else 0.0, delta * RUDDER_RATE)
	var fwd := _flat(global_basis.z)
	var port := _flat(global_basis.x)
	var air := Wind.velocity(world, Wind.seconds()) - velocity
	aws = air.length()
	var air_side := air.dot(port)
	var air_fwd := air.dot(fwd)
	awa = atan2(-air_side, -air_fwd)
	var free := atan2(air_side, -air_fwd)
	if helm and _ap_coast and _bot_skipper():
		sheet = move_toward(sheet, 1.0, delta * SHEET_RATE * 2.0)
	elif helm and (autotrim or _bot_skipper()):
		sheet = move_toward(sheet, trimmed_sheet(free), delta * SHEET_RATE * 1.4)
	elif helm:
		sheet = clampf(sheet + _axis.y * SHEET_RATE * delta, 0.0, 1.0)
	else:
		sheet = move_toward(sheet, 1.0, delta * .5)
	var limit := lerpf(BOOM_MIN, BOOM_MAX, sheet)
	var before := boom
	boom = move_toward(boom, clampf(free, -limit, limit) if hoist > .05 else 0.0, delta * (.9 + aws * .22))
	if before != 0.0 and signf(before) != signf(boom) and absf(awa) > 1.9 and hoist > .5 and aws > 3.0:
		gybes += 1
	var jib_limit := lerpf(JIB_MIN, JIB_MAX, sheet)
	jib = move_toward(jib, clampf(free, -jib_limit, jib_limit) if hoist > .05 else 0.0, delta * (1.2 + aws * .25))
	var alpha := wrapf(free - boom, -PI, PI)
	var attack := absf(alpha)
	var flog := (1.0 - smoothstep(.05, .22, attack)) * hoist
	luff = lerpf(luff, flog, 1.0 - exp(-delta * 5.0))
	sail_fill = lerpf(sail_fill, signf(alpha) * smoothstep(.05, .3, attack) * hoist, 1.0 - exp(-delta * 4.0))
	var force := Vector3.ZERO
	if aws > .05:
		var flow := air / aws
		var dynamic := .5 * AIR_DENSITY * aws * aws
		force = sail_force(flow, fwd, port, boom, attack) * dynamic * SAIL_AREA * hoist * pow(cos(heel), 1.5)
		force += flow * dynamic * 1.4
	var underway := helm or _crew_count() > 0
	if anchored:
		# An empty boat lies to its mooring or anchor: no windage creep.
		force = Vector3.ZERO
	var u := velocity.dot(fwd)
	var w := velocity.dot(port)
	var resistance := DRAG_LINEAR * u + DRAG_QUADRATIC * u * absf(u) + WAVE_DRAG * signf(u) * pow(maxf(absf(u) - HULL_SPEED, 0.0), 2.0)
	u += (force.dot(fwd) / MASS - resistance) * delta
	if anchored:
		u = move_toward(u, 0.0, delta * .7)
	if underway or velocity.length_squared() > 1e-6:
		var depth := _hull_depth(global_position)
		board = move_toward(board, clampf((depth - .7) / .9, 0.0, 1.0), delta * .5)
	w += force.dot(port) / MASS * delta
	w *= exp(-delta * lerpf(1.1, 3.8, board))
	if anchored:
		w = move_toward(w, 0.0, delta * .7)
	velocity = fwd * u + port * w
	var riders := _crew_count() + int(helm)
	var leeward_heel := absf(heel)
	hike = lerpf(hike, clampf((leeward_heel - .07) / .2, 0.0, 1.0) if riders > 0 else 0.0, 1.0 - exp(-delta * 1.5))
	var righting := 12500.0 + 1150.0 * hike * riders
	var target_heel := asin(clampf(force.dot(port) * 2.4 / righting, -.6, .6))
	_heel_rate += ((target_heel - heel) * 10.0 - _heel_rate * 4.5) * delta
	heel = clampf(heel + _heel_rate * delta, -.62, .62)
	if hoist > .3:
		if boom > .14:
			windward = -1.0
		elif boom < -.14:
			windward = 1.0
	_side_blend = move_toward(_side_blend, windward, delta * .8)
	# Steerage grows with flow over the blade; at a standstill sculling the
	# tiller still swings the bow so a boat caught head to wind can escape.
	var steer := rudder * (u * .115 + .16) - heel * .03 * clampf(u, 0.0, 4.0)
	yaw_rate = lerpf(yaw_rate, steer, 1.0 - exp(-delta * 2.2))
	_move_hull(delta, anchored, bot and _ap_departing)
	_fend_off_bottom(delta, bot, underway)
	_resolve_hull_contacts(delta)
	speed = velocity.dot(fwd)
	rowing = false

# Propulsion is vessel-specific; turning, grounding and hull impulses are not.
func _move_hull(delta: float, anchored: bool, departing := false) -> void:
	if absf(yaw_rate) > 1e-5:
		var yaw := rotation.y + yaw_rate * delta
		if contains_hull_at(global_position, yaw, true):
			rotation.y = yaw
		else:
			yaw_rate = 0.0
	# Subpasos contra otros cascos: a velocidad alta o con frames lentos
	# una sola prueba al final del movimiento permite atravesar una barca.
	# El agua/fondo/pier se siguen comprobando con el muestreo original.
	var motion := velocity
	if not anchored:
		motion += world.get_river_current_at(global_position)
	var steps := clampi(ceili(motion.length() * delta / .24), 1, 24)
	var step_delta := delta / float(steps)
	var moved := false
	for step in steps:
		motion = velocity
		if not anchored:
			motion += world.get_river_current_at(global_position)
		if motion.length_squared() <= 1e-8:
			break
		var proposed := global_position + motion * step_delta
		if contains_hull_at(proposed, rotation.y, true):
			global_position = _float_at(proposed)
			_pinned_time = 0.0
			moved = true
		else:
			if velocity.length() > .8:
				bumps += 1
			# Mantener el deslizamiento por la orilla también con subpasos.
			# Esto evita encallar el barco de vela al rozar el fondo.
			var x_step := global_position + Vector3(motion.x * step_delta, 0, 0)
			var z_step := global_position + Vector3(0, 0, motion.z * step_delta)
			var slide_x := absf(motion.x) > .001 and contains_hull_at(x_step, rotation.y, true)
			var slide_z := absf(motion.z) > .001 and contains_hull_at(z_step, rotation.y, true)
			if slide_x and (not slide_z or absf(motion.x) > absf(motion.z)):
				global_position = _float_at(x_step)
				velocity.z = 0.0
				_pinned_time = 0.0
				moved = true
			elif slide_z:
				global_position = _float_at(z_step)
				velocity.x = 0.0
				_pinned_time = 0.0
				moved = true
			else:
				velocity *= -.12
				_pinned_time += step_delta
				yaw_rate *= .3
				break
		_resolve_hull_contacts(step_delta)
	if not moved and motion.length_squared() <= 1e-8 and not departing:
		_pinned_time = 0.0

func _fend_off_bottom(delta: float, bot: bool, underway: bool) -> void:
	if bot and _ap_departing and _ap_stop and absf(_ap_error) > .15 and absf(yaw_rate) < .04:
		_pinned_time += delta
	# In knee-deep marginal water the crew can fend the hull off the bottom
	# with the boat hook. This matters most in the estuary: a pinned hull can
	# lie parallel to a straight channel with the stream pressing it into a
	# contour that neither the rudder nor the sails can cross. Once the bow
	# reaches genuinely deeper water the normal sailing physics takes over.
	if underway and not (bot and _ap_stop and not _ap_departing) and _pinned_time > 1.5 and velocity.length() < .8:
		var depth_now := _hull_depth(global_position)
		if depth_now > .03 and depth_now < 1.35:
			var probe := .75
			var gradient := Vector2(
				_hull_depth(global_position + Vector3(probe, 0, 0)) - _hull_depth(global_position - Vector3(probe, 0, 0)),
				_hull_depth(global_position + Vector3(0, 0, probe)) - _hull_depth(global_position - Vector3(0, 0, probe)))
			if gradient.length_squared() > 1e-6:
				var push := Vector3(gradient.x, 0.0, gradient.y).normalized()
				var push_step := global_position + push * delta * .42
				if contains_hull_at(push_step, rotation.y, true):
					global_position = _float_at(push_step)
#endregion

#region Autopilot (bots)
const PILOT_WIND_ANGLE := .87

## Passage budgets include tacks and the lower windward speed in light air.
func passage_speed_estimate() -> float:
	return clampf(Wind.mean(world, Wind.seconds()).x * .22, 1.0, 2.2)

## Find a sailing departure with room to turn and a clear hull corridor.
## A clear endpoint alone can lie beyond a sandbar or a projecting bank.
func departure_waypoint() -> Vector3:
	var from := Wind.from_direction(world, Wind.seconds())
	var wind_yaw := atan2(from.x, from.z)
	var best := Vector3.INF
	var best_score: float = -INF
	for offset in [0.0, .35, -.35, .7, -.7, 1.05, -1.05, PI * .5, -PI * .5, PI]:
		var heading: float = rotation.y + float(offset)
		var relative := wrapf(heading - wind_yaw, -PI, PI)
		if absf(relative) < PILOT_WIND_ANGLE:
			heading = wind_yaw + (1.0 if relative >= 0 else -1.0) * PILOT_WIND_ANGLE
		var turn := wrapf(heading - rotation.y, -PI, PI)
		var steps := maxi(1, ceili(absf(turn) / .12))
		var clear := true
		for step in range(steps + 1):
			if not contains_hull_at(global_position, rotation.y + turn * float(step) / steps):
				clear = false
				break
		if not clear:
			continue
		var destination := global_position + Vector3(sin(heading), 0, cos(heading)) * 12.0
		for step in range(1, 7):
			if not contains_hull_at(global_position.lerp(destination, float(step) / 6), heading):
				clear = false
				break
		if clear:
			# Favor deeper water over following the bank. With the board
			# raised, leeway can pin a nearly parallel course to a lee shore.
			var score: float = _hull_depth(destination) - absf(turn) * .15
			if score > best_score:
				best = destination
				best_score = score
	if best.is_finite():
		return best
	# A marginal landing can leave the keel unable to swing in place even
	# though a few metres along the moored heading there is enough water to
	# turn. Use that first offshoring waypoint as the departure; the boat-hook
	# push below can cover it head to wind, then the ordinary sea path turns.
	var fwd := Vector3(sin(rotation.y), 0, cos(rotation.y))
	var push_best := Vector3.INF
	var push_score := -INF
	for sign_ in [1.0, -1.0]:
		for dist in [4.0, 6.0, 8.0, 10.0, 12.0]:
			var candidate: Vector3 = global_position + fwd * float(dist) * float(sign_)
			var corridor := true
			for step in range(1, 7):
				if not contains_hull_at(global_position.lerp(candidate, float(step) / 6.0), rotation.y):
					corridor = false
					break
			if not corridor:
				continue
			var depth: float = _hull_depth(candidate)
			if depth < nav_requirements().x + .15:
				continue
			var score: float = depth - float(dist) * .025
			if score > push_score:
				push_best = candidate
				push_score = score
	return push_best

## Choose a sailable final leg to a dry landing. An upwind berth needs an
## oblique approach with turning room before the pier, rather than a tack
## alongside it. Small berth adjustments preserve access as the wind veers.
func docking_route(berth: Vector3, shore: Vector3) -> Dictionary:
	var from := Wind.from_direction(world, Wind.seconds())
	var wind_yaw := atan2(from.x, from.z)
	var toward_shore := shore - berth
	toward_shore.y = 0
	toward_shore = toward_shore.normalized()
	var best := {}
	var best_score := INF
	for offset in [0.0, .75, 1.5, 2.25, -.75, -1.5, -2.25]:
		var p: Vector3 = berth + toward_shore * float(offset)
		for i in 24:
			var heading := TAU * i / 24.0
			if absf(wrapf(heading - wind_yaw, -PI, PI)) < PILOT_WIND_ANGLE + .15:
				continue
			var approach := p - Vector3(sin(heading), 0, cos(heading)) * 26.0
			var score: float = global_position.distance_to(approach) + absf(float(offset)) * 3.0
			if score >= best_score:
				continue
			var clear := true
			for step in range(14):
				if not contains_hull_at(p.lerp(approach, step / 13.0), heading):
					clear = false
					break
			if not clear or find_exit_at(p, heading).is_empty():
				continue
			best = {"boat": p, "shore": shore, "approach": approach}
			best_score = score
	return best

## Input for a bot skipper sailing toward `target`: beats to windward in
## tacks when the mark lies inside the no-go cone, tacks early when shallow
## water lies ahead and eases the sheets to coast into the final berth.
func autopilot_input(target: Vector3, final: bool) -> Vector2:
	_ap_stop = false
	var to := target - global_position
	to.y = 0.0
	var distance := to.length()
	var bearing := atan2(to.x, to.z)
	var from := Wind.from_direction(world, Wind.seconds())
	var wind_yaw := atan2(from.x, from.z)
	var rel := wrapf(bearing - wind_yaw, -PI, PI)
	var close := PILOT_WIND_ANGLE
	var heading := bearing
	if absf(rel) < close and distance > 6.0:
		if _ap_tack == 0.0:
			var current := wrapf(rotation.y - wind_yaw, -PI, PI)
			var first_side: float = 1.0 if current >= 0.0 else -1.0
			# Exactly head to wind either side looks equally good to the angle
			# test, but a berth may leave room to swing only one way (the new
			# pier hut sits on the positive side). Pick the side the hull can
			# physically rotate toward before committing to the tack.
			var best_side: float = first_side
			var best_score := -INF
			for side in [first_side, -first_side]:
				var trial: float = wind_yaw + side * close
				if not contains_hull_at(global_position, trial, true):
					continue
				var ahead: Vector3 = global_position + Vector3(sin(trial), 0, cos(trial)) * 12.0
				var corridor := true
				for step in range(1, 7):
					if not contains_hull_at(global_position.lerp(ahead, float(step) / 6.0), trial, true):
						corridor = false
						break
				if not corridor:
					continue
				var score := _hull_depth(ahead) - absf(wrapf(trial - rotation.y, -PI, PI)) * .05
				if score > best_score:
					best_score = score
					best_side = side
			_ap_tack = best_side
		if _ap_tack > 0.0 and rel < -(close - .12):
			_ap_tack = -1.0
		elif _ap_tack < 0.0 and rel > close - .12:
			_ap_tack = 1.0
		heading = wind_yaw + _ap_tack * close
		var ahead := global_position + Vector3(sin(heading), 0, cos(heading)) * 16.0
		if not contains_hull_at(ahead, heading):
			_ap_tack = -_ap_tack
			heading = wind_yaw + _ap_tack * close
	else:
		_ap_tack = 0.0
	var u := velocity.dot(_flat(global_basis.z))
	_ap_coast = final and distance < u * u / .6 + 5.0
	var error := wrapf(heading - rotation.y, -PI, PI)
	_ap_error = error
	if _ap_departing:
		# Keep the mooring until the tiller has swung the bow onto its
		# departure course. Hoisting head to wind at a lee berth otherwise
		# blows the hull ashore before it has any steerage.
		_ap_stop = absf(error) > .15
		if not _ap_stop:
			_ap_departing = false
	return Vector2(-clampf(error * 2.4 - yaw_rate * .8, -1.0, 1.0), 0.0)

## Douse the sails and stop at the selected landing before the bot disembarks.
func autopilot_stop() -> void:
	_ap_stop = true
	_axis = Vector2.ZERO
#endregion

#region Network
func can_sync_to(id: int) -> bool:
	var announced = world.net.get("sailboat_peers")
	return announced is Dictionary and announced.has(id)

func _snapshot() -> Dictionary:
	var state := super()
	var restored: Array = []
	for id in [occupant] + crew:
		var proxy := _rider_proxy(int(id)) if int(id) != 0 else null
		if proxy != null and bool(proxy.get_meta("restored_sailor", false)):
			restored.append(int(id))
	state["restored_riders"] = restored
	state["sail"] = [boom, jib, rudder, heel, sheet, luff, hoist, board, hike, windward, sail_fill,
		velocity.x, velocity.z, yaw_rate, awa, aws, 1.0 if autotrim else 0.0, float(gybes), float(bumps)]
	state["crew"] = crew.duplicate()
	var exits := {}
	for id in crew_exit:
		exits[id] = crew_exit[id]
	state["crew_exit"] = exits
	return state

func apply_network_state(state: Dictionary) -> void:
	if _authority() or int(state.get("seq", -1)) <= _last_sequence:
		return
	var before := _last_sequence
	var old_occupant := occupant
	var next_crew: Array = state.get("crew", [0, 0, 0])
	var sail = state.get("sail")
	if not destroyed and state.get("sink", 1.0) < 1.0 and _main_material != null and sail is Array and sail.size() >= 19:
		# A late observer has no preceding frame of rig animation. Fit the
		# cloth to the last real trim before locating the hole in it.
		boom = sail[0]
		jib = sail[1]
		hoist = sail[6]
		sail_fill = sail[10]
		_update_rig(0.0)
	if old_occupant != 0 and next_crew.has(old_occupant):
		# Skipper moved to a passenger seat: keep the rider aboard.
		if is_instance_valid(passenger):
			crew_actors[old_occupant] = passenger
		passenger = null
	super(state)
	if _authority() or _last_sequence == before:
		return
	restored_riders = state.get("restored_riders", []).duplicate()
	var promoted := int(state.get("occupant", 0))
	if promoted != 0 and crew_actors.has(promoted):
		passenger = crew_actors[promoted]
		crew_actors.erase(promoted)
	var exits = state.get("crew_exit", {})
	if exits is Dictionary:
		for id in exits:
			crew_exit[int(id)] = exits[id]
	if next_crew.size() == CREW_SEATS:
		crew = next_crew.duplicate()
	if sail is Array and sail.size() >= 19:
		_target = {"boom": float(sail[0]), "jib": float(sail[1]), "rudder": float(sail[2]), "heel": float(sail[3]),
			"luff": float(sail[5]), "hoist": float(sail[6]), "board": float(sail[7]), "hike": float(sail[8]),
			"fill": float(sail[10]), "awa": float(sail[14])}
		sheet = float(sail[4])
		windward = float(sail[9])
		_net_velocity = Vector3(float(sail[11]), 0, float(sail[12]))
		yaw_rate = float(sail[13])
		aws = float(sail[15])
		autotrim = float(sail[16]) > .5
		gybes = int(sail[17])
		bumps = int(sail[18])
		_net_age = 0.0
	_sync_crew()

func save_state() -> Dictionary:
	var saved := super()
	saved["sailing"] = {"sheet": sheet, "autotrim": autotrim, "board": board,
		"boom": boom, "jib": jib, "heel": heel, "hoist": hoist}
	# Local games restore their one sailor here; dedicated berths belong to
	# the persistent player records, independent of connection IDs.
	if not _dedicated() and crew.has(local_peer()):
		var dry: Vector3 = return_position_for(local_peer())
		saved["local_crew_seat"] = crew.find(local_peer())
		saved["local_crew_return"] = [dry.x, dry.y, dry.z]
	return saved

func restore_state(state: Dictionary, actor: Node3D = null) -> void:
	if not _authority() or state.is_empty():
		return
	var seat := clampi(int(state.get("local_crew_seat", -1)), -1, CREW_SEATS - 1)
	super(state, actor if seat < 0 else null)
	if destroyed:
		return
	var sailing = state.get("sailing", {})
	if sailing is Dictionary:
		for spec in [["sheet", 0.0, 1.0], ["board", 0.0, 1.0]]:
			var value := float(sailing.get(spec[0], get(spec[0])))
			if is_finite(value):
				set(spec[0], clampf(value, spec[1], spec[2]))
		autotrim = bool(sailing.get("autotrim", false))
		if actor != null or not pending_bot_restore.is_empty():
			for spec in [["boom", -BOOM_MAX, BOOM_MAX], ["jib", -JIB_MAX, JIB_MAX],
					["heel", -.62, .62], ["hoist", 0.0, 1.0]]:
				var value := float(sailing.get(spec[0], 0.0))
				if is_finite(value):
					set(spec[0], clampf(value, spec[1], spec[2]))
	if actor != null and not actor.is_dead and seat >= 0:
		crew[seat] = local_peer()
		var dry = state.get("local_crew_return", [])
		if dry is Array and dry.size() == 3:
			var point := Vector3(float(dry[0]), float(dry[1]), float(dry[2]))
			crew_return[local_peer()] = point if point.is_finite() else return_position
		_sync_crew()

func _ease_to_target(delta: float) -> void:
	if _target.is_empty():
		return
	var k := 1.0 - exp(-delta * 9.0)
	boom = lerp_angle(boom, _target.boom, k)
	jib = lerp_angle(jib, _target.jib, k)
	rudder = lerpf(rudder, _target.rudder, k)
	heel = lerpf(heel, _target.heel, 1.0 - exp(-delta * 6.0))
	luff = lerpf(luff, _target.luff, k)
	hoist = lerpf(hoist, _target.hoist, k)
	board = lerpf(board, _target.board, k)
	hike = lerpf(hike, _target.hike, k)
	sail_fill = lerpf(sail_fill, _target.fill, k)
	awa = lerp_angle(awa, _target.awa, k)
	velocity = _net_velocity
	_side_blend = move_toward(_side_blend, windward, delta * .8)
#endregion

#region Presentation
func _process(delta: float) -> void:
	if not _authority():
		_net_age += delta
		var lead := minf(_net_age, .3)
		var predicted := _network_position + _net_velocity * lead
		global_position = global_position.lerp(Vector3(predicted.x, _network_position.y, predicted.z), 1.0 - exp(-delta * 10.0))
		rotation.y = lerp_angle(rotation.y, _network_yaw + yaw_rate * lead, 1.0 - exp(-delta * 10.0))
		_ease_to_target(delta)
	var teleported := _sample_water_velocity(delta, TOP_SPEED, 10.0) if visual != null else false
	if visual != null:
		if teleported:
			_last_view_seconds = -1.0
			_bow_cooldown = 0.0
		_water_seconds = Swell.seconds()
		hull_swell = view_swell(_water_seconds)
		visual.transform = hull_swell
		_update_rig(delta)
	_sync_passenger()
	if is_instance_valid(passenger):
		passenger.update_rowing_pose(0.0)
	_sync_crew()
	for id in crew_actors:
		var actor = crew_actors[id]
		if is_instance_valid(actor):
			actor.update_rowing_pose(0.0)
	_sync_companion()
	if visual != null:
		_emit_sail_fx(delta, teleported)
		_update_sail_audio(delta)

func view_swell(seconds: float) -> Transform3D:
	var dt := seconds - _last_view_seconds
	var reset := _last_view_seconds < 0 or dt < 0.0 or dt > .3
	_last_view_seconds = seconds
	dt = clampf(dt, 0.0, .1)
	_water_seconds = seconds
	var f := global_basis.z
	var s := global_basis.x
	var hull := _water_fx_scale()
	var fore := surface_height_at(global_position + f * 2.9 * hull.y)
	var aft := surface_height_at(global_position - f * 2.9 * hull.y)
	var port_h := surface_height_at(global_position + s * hull.x)
	var stbd := surface_height_at(global_position - s * hull.x)
	var u := velocity.dot(_flat(f))
	var run := clampf(u / 4.5, -1.0, 1.0)
	var target_pitch := atan2(fore - aft, 5.8 * hull.y) + .009 * run
	var target_roll := atan2(port_h - stbd, 2.0 * hull.x) * .9
	var heave := (fore + aft + port_h + stbd) * .25 - (global_position.y + FLOAT_OFFSET)
	# Immerse the boot stripe, settling slightly deeper as the stern squats.
	heave -= .04 * hull.x + .024 * run * run
	if reset:
		_vis_pitch = target_pitch
		_vis_pitch_rate = 0.0
		_vis_roll = target_roll
		_vis_heave = heave
	else:
		# A heavier hull lags the swell slightly instead of locking to it.
		var response := 6.2 / sqrt(hull.y)
		_vis_pitch_rate += ((target_pitch - _vis_pitch) * response - _vis_pitch_rate * 1.28) * response * dt
		_vis_pitch += _vis_pitch_rate * dt
		_vis_roll = lerpf(_vis_roll, target_roll, 1.0 - exp(-dt * response * .76))
		_vis_heave = lerpf(_vis_heave, heave, 1.0 - exp(-dt * response * 1.15))
	var basis := Basis(Vector3.BACK, _vis_roll - heel) * Basis(Vector3.RIGHT, -_vis_pitch)
	return Transform3D(basis, Vector3(0, _vis_heave, 0))

## Seat, clip and hand targets (visual-local) for a rider of this boat.
func rider_pose(actor: Node) -> Dictionary:
	var helm := actor == passenger
	var seat := -1
	if not helm:
		for id in crew_actors:
			if crew_actors[id] == actor:
				seat = crew.find(int(id))
		if seat < 0:
			return {}
	var side := _side_blend
	var s := signf(side) if absf(side) > .01 else windward
	var crossing := 1.0 - absf(side)
	var origin := _seat_origin(seat)
	var facing := Vector3(-s * (.86 if helm else .97), 0, .5 if helm else .24).normalized()
	var x_axis := Vector3.UP.cross(facing).normalized()
	var pose := {"seat": Transform3D(Basis(x_axis, Vector3.UP, facing), origin),
		"clip": ("Helm" if helm else "Crew") + ("Port" if s > 0.0 else "Starboard"),
		"t": hike * (1.0 - crossing), "helm": helm, "side": s}
	var aft_hand := "right" if s > 0.0 else "left"
	var fwd_hand := "left" if s > 0.0 else "right"
	if helm:
		pose[aft_hand] = _grip_local
		pose[fwd_hand] = _sheet_hand_local
		pose[aft_hand + "_axis"] = _grip_axis
		pose[fwd_hand + "_axis"] = (_sheet_hand_local - SHEET_BLOCK).normalized()
	else:
		var z := origin.z
		pose[aft_hand] = Vector3(s * lerpf(.6, .98, hike * absf(side)),
			SEAT_Y + .03 + .13 * hike * absf(side), z - .32)
		pose[fwd_hand] = Vector3(s * 1.1, 1.0, z + .25)
	var hiking := hike * absf(side)
	var feet := Vector3(s * lerpf(.40 if helm else .50, .52 if helm else .56, hiking),
		.54, origin.z + (.27 if helm else .12))
	var span := lerpf(.20, .16, hiking)
	pose["left_foot"] = feet + x_axis * span
	pose["right_foot"] = feet - x_axis * span
	return pose

func passenger_prompt() -> String:
	# Steering and trim belong on the wind panel, not across the sailor's view.
	var hint := GameLang.t("F: bajar del velero", "F: leave the sailboat") if _can_exit else GameLang.t("Acércate a la orilla para bajar", "Get close to shore to leave")
	if crew.has(local_peer()):
		if occupant == 0:
			hint += GameLang.t(" · E: tomar el timón", " · E: take the helm")
	elif _crew_count() > 0 and companion_id.is_empty():
		hint += GameLang.t(" · E: ceder el timón", " · E: hand over the helm")
	return hint

## Instrument values for the HUD of a rider of this boat.
func sailing_status() -> Dictionary:
	# The boom streams opposite to where the apparent wind comes from.
	var best := trimmed_sheet(-awa)
	var trim_state := "luffing" if luff > .4 else ("overtrimmed" if sheet < best - .15 else "good")
	if hoist < .5:
		trim_state = "stowed"
	return {"awa": awa, "aws": aws, "speed": velocity.length(), "sheet": sheet, "autotrim": autotrim,
		"heel": heel, "luff": luff, "trim": trim_state, "helm": occupant == local_peer()}
#endregion

#region Water FX
# Soft-edged clusters leave gaps between airborne droplets instead of
# displaying a collection of fuzzy white discs in a close pass at the bow.
func _spray_texture() -> Texture2D:
	var image := Image.create(64, 64, false, Image.FORMAT_RGBA8)
	image.fill(Color(1, 1, 1, 0))
	var rng := RandomNumberGenerator.new()
	rng.seed = 4609
	for i in 24:
		var r := rng.randf_range(1.2, 3.65)
		var offset := Vector2.RIGHT.rotated(rng.randf() * TAU) * sqrt(rng.randf()) * 25.0
		var center := Vector2(32, 32) + offset
		for x in range(floori(center.x - r), ceili(center.x + r)):
			for y in range(floori(center.y - r * 1.6), ceili(center.y + r * 1.6)):
				var d := Vector2(x - center.x, (y - center.y) * .625).length() / r
				var a := maxf(image.get_pixel(x, y).a, 1.0 - smoothstep(.20, 1.0, d))
				image.set_pixel(x, y, Color(1, 1, 1, a))
	image.generate_mipmaps()
	return ImageTexture.create_from_image(image)

func _create_water_fx() -> void:
	_audio_rng.randomize()
	var hull := _water_fx_scale()
	# One textured billboard per parcel of spray, shared between all emitters.
	var droplets := QuadMesh.new()
	droplets.size = Vector2.ONE
	var mist := StandardMaterial3D.new()
	mist.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	mist.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	mist.billboard_keep_scale = true
	mist.vertex_color_use_as_albedo = true
	mist.albedo_texture = _spray_texture()
	mist.depth_draw_mode = BaseMaterial3D.DEPTH_DRAW_DISABLED
	mist.render_priority = 4
	droplets.material = mist
	_wake = _make_foam(120, 1.15)
	_wake.name = "WakeFx"
	(_wake.process_material as ParticleProcessMaterial).emission_box_extents = Vector3(.75 * hull.x, 0, .2)
	add_child(_wake)
	for i in 2:
		var suffix := "L" if i == 0 else "R"
		var foam := _make_foam(70, .96)
		foam.name = "BowFoam" + suffix
		add_child(foam)
		_bow_foam.append(foam)
		var spray := _make_spray(116, .42, false)
		spray.draw_pass_1 = droplets
		spray.name = "BowSpray" + suffix
		var spray_mat := spray.process_material as ParticleProcessMaterial
		spray_mat.scale_min = .105
		spray_mat.scale_max = .29
		spray_mat.angle_min = -75.0
		spray_mat.angle_max = 75.0
		spray_mat.gravity = Vector3(0, -8.0, 0)
		spray_mat.color = Color(.94, .98, 1, .95)
		spray_mat.emission_box_extents = Vector3(.105, .02, .22 * hull.y)
		add_child(spray)
		_bow_spray.append(spray)
		var wash := _make_foam(60, 1.15)
		wash.name = "SideWash" + suffix
		add_child(wash)
		_fx["wash" + suffix] = wash
	var slam := _make_spray(140, .62, true)
	slam.draw_pass_1 = droplets
	slam.name = "BowSlam"
	var slam_mat := slam.process_material as ParticleProcessMaterial
	slam_mat.spread = 55.0
	slam_mat.initial_velocity_min = 1.6
	slam_mat.initial_velocity_max = 3.6
	slam_mat.scale_min = .08
	slam_mat.scale_max = .24
	slam_mat.gravity = Vector3(0, -8.0, 0)
	slam_mat.direction = Vector3(0, 1, -.25).normalized()
	slam_mat.emission_box_extents = Vector3(.36 * hull.x, .05, .20 * hull.y)
	add_child(slam)
	_fx["slam"] = slam
	var rail := _make_spray(50, .7, false)
	rail.draw_pass_1 = droplets
	rail.name = "RailSpray"
	var rail_mat := rail.process_material as ParticleProcessMaterial
	rail_mat.scale_min = .05
	rail_mat.scale_max = .14
	add_child(rail)
	_fx["rail"] = rail
	_create_water_audio(hull)

func _create_water_audio(hull: Vector2) -> void:
	# The chase camera is well behind the stern. Scale the audible source
	# with hull length but cap its gain when the listener comes up to it.
	for spec: Array in [["wind", "wind_loop", 9.0, 70.0, Vector3(0, 5.0, .5)], ["rush", "hull_rush_loop", 6.5 + hull.y * 3, 55.0, Vector3(0, .3, -.6)],
			["luff", "sail_luff_loop", 6.0, 70.0, Vector3(0, 4.0, -.2)], ["creak", "", 3.0, 30.0, Vector3(0, .9, -1.0)],
			["slap", "", 9.0 + hull.y * 4, 62.0, Vector3(0, .25, 3.05 * hull.y)], ["ping", "", 3.0, 40.0, Vector3(0, 6.0, 1.25)],
			["gybe", "gybe_bang", 6.0, 70.0, Vector3(0, 2.0, -.5)]]:
		var player := AudioStreamPlayer3D.new()
		player.bus = AudioSystem.exterior_bus()
		player.name = "Sail" + str(spec[0]).capitalize() + "Audio"
		player.unit_size = float(spec[2])
		player.max_distance = float(spec[3])
		player.position = spec[4]
		if spec[0] in ["slap", "rush"]:
			player.max_db = -1.0
		var stream_name := str(spec[1])
		if stream_name == "wind_loop":
			player.stream = _load_fx_stream("res://assets/external/audio/wind_loop.wav")
		elif not stream_name.is_empty():
			player.stream = _load_fx_stream(SAIL_AUDIO_DIR + stream_name + ".wav")
		if stream_name.ends_with("_loop") and player.stream is AudioStreamWAV:
			var wav := player.stream as AudioStreamWAV
			wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
			if wav.loop_end <= wav.loop_begin:
				wav.loop_end = int(wav.get_length() * wav.mix_rate)
		player.volume_db = -80.0
		add_child(player)
		_audio[spec[0]] = player
	_audio["creak_streams"] = _variants("rigging_creak", 3)
	_audio["slap_streams"] = _variants("wave_slap", 3)
	_audio["ping_streams"] = _variants("rope_ping", 2)

func _variants(base: String, count: int) -> Array:
	var result: Array = []
	for i in count:
		var stream := _load_fx_stream(SAIL_AUDIO_DIR + base + "_%d.wav" % (i + 1))
		if stream != null:
			result.append(stream)
	return result

func _emit_water_fx(_delta: float, _teleported: bool) -> void:
	pass

func _emit_sail_fx(delta: float, teleported: bool) -> void:
	if _wake == null or delta <= 0.0:
		return
	var hull := _water_fx_scale()
	var longitudinal := _fx_velocity.dot(global_basis.z)
	var moving := not teleported and _fx_speed > .25
	var wash_speed := _full_wash_speed()
	var strength := clampf(_fx_speed / wash_speed, 0.0, 1.0)
	var ahead := clampf(absf(longitudinal) / wash_speed, 0.0, 1.0) if moving else 0.0
	# Do not swap the wake between ends on small amounts of sideways drift.
	var travel := signf(longitudinal) if absf(longitudinal) > .25 else _bow_travel
	var sections := _wash_sections()
	# In reverse the stem extends past the forward spray station.
	_wake.position = _water_contact(Vector3(0, WATERLINE, -3.45 * travel * hull.y))
	if _surface_wake != null:
		_surface_wake.advance(delta, _wake.global_position + Vector3.UP * .02, global_basis.x, strength if moving else 0.0, teleported, travel < 0.0)
	_wake.emitting = moving
	_wake.amount_ratio = maxf(.05, strength * strength)
	var wake_mat := _wake.process_material as ParticleProcessMaterial
	wake_mat.direction = Vector3(0, 0, -travel)
	wake_mat.initial_velocity_min = .1 + strength * .2
	wake_mat.initial_velocity_max = .25 + strength * .5
	# Relative rise of the sea at the stem gives a burst as the bow digs
	# into a crest. Reset on network corrections and direction changes.
	var bow_z: float = sections[0 if travel > 0 else 4].z
	var stem := visual.transform * Vector3(0, WATERLINE, bow_z)
	var world_stem := to_global(stem)
	var immersion := surface_height_at(world_stem) - world_stem.y
	_bow_cooldown = maxf(0.0, _bow_cooldown - delta)
	if not moving or travel != _bow_travel or is_nan(_bow_immersion) or delta > .20:
		_bow_rise = 0.0
	else:
		_bow_rise = lerpf(_bow_rise, (immersion - _bow_immersion) / delta, 1.0 - exp(-12.0 * delta))
	_bow_immersion = immersion
	_bow_travel = travel
	_bow_flow += absf(longitudinal) * delta
	var impact := smoothstep(.035, .29, _bow_rise) * smoothstep(-.10, .075, immersion)
	for i in _bow_foam.size():
		var side := 1.0 if i == 0 else -1.0
		var lee := clampf(1.0 + side * heel * 1.75, .36, 1.55)
		var pressure := minf(1.45, ahead * lee * (1.0 + impact * .6))
		var beam := _stream_waterline(i, travel, pressure)
		var foam: GPUParticles3D = _bow_foam[i]
		foam.emitting = ahead > .05
		foam.amount_ratio = maxf(.05, ahead)
		var foam_mat := foam.process_material as ParticleProcessMaterial
		foam_mat.direction = Vector3(side * .9, 0, -travel).normalized()
		foam_mat.initial_velocity_min = .2 + strength * .5
		foam_mat.initial_velocity_max = .4 + strength * 1.1
		var spray: GPUParticles3D = _bow_spray[i]
		spray.position = foam.position + Vector3.UP * .05
		# The leeward bow buries itself when heeled: more spray on that side.
		spray.emitting = ahead > .15
		spray.amount_ratio = clampf(pressure * (.38 + ahead * .67), .05, 1.0)
		var spray_mat := spray.process_material as ParticleProcessMaterial
		spray_mat.direction = Vector3(side * .96, .90 + impact * .42, -travel * .09).normalized()
		spray_mat.initial_velocity_min = .9 + pressure * 1.20
		spray_mat.initial_velocity_max = 1.45 + pressure * 3.10
		var wash: GPUParticles3D = _fx["wash" + ("L" if i == 0 else "R")]
		wash.position = beam
		wash.emitting = pressure > .12
		wash.amount_ratio = clampf(strength * lee * .8, .05, 1.0)
		(wash.process_material as ParticleProcessMaterial).direction = Vector3(side * .4, 0, -travel).normalized()
	var slam: GPUParticles3D = _fx["slam"]
	if travel > 0.0 and ahead > .28 and impact > .30 and _bow_cooldown <= 0.0:
		slam.position = stem + Vector3.UP * (immersion + .045)
		slam.amount_ratio = clampf(ahead * (.35 + impact), .25, 1.0)
		slam.restart()
		_bow_cooldown = 1.05
		_slap_timer = maxf(_slap_timer, .95)
		_play_variant("slap", _audio.get("slap_streams", []), lerpf(-7.0, .0, .55 * ahead + .45 * impact))
	var rail: GPUParticles3D = _fx["rail"]
	var lee_side := signf(heel) if absf(heel) > .01 else 1.0
	rail.position = _water_contact(Vector3(lee_side * 1.15 * hull.x, WATERLINE, -.6 * hull.y)) + Vector3.UP * .08
	rail.emitting = moving and absf(heel) > .3 and strength > .4
	rail.amount_ratio = clampf((absf(heel) - .3) * 4.0 * strength, .05, 1.0)
	(rail.process_material as ParticleProcessMaterial).direction = Vector3(lee_side * .6, .8, -.4 * travel).normalized()

func _play_variant(key: String, streams: Array, volume: float) -> void:
	var player: AudioStreamPlayer3D = _audio.get(key)
	if player == null or streams.is_empty():
		return
	player.stream = streams[_audio_rng.randi_range(0, streams.size() - 1)]
	player.volume_db = volume + _audio_rng.randf_range(-2.0, 1.0)
	player.pitch_scale = _audio_rng.randf_range(.9, 1.1)
	player.play()

func _loop_level(key: String, target_db: float, pitch: float, delta: float) -> void:
	var player: AudioStreamPlayer3D = _audio.get(key)
	if player == null or player.stream == null:
		return
	player.volume_db = lerpf(player.volume_db, target_db, 1.0 - exp(-delta * 3.0))
	player.pitch_scale = pitch
	if player.volume_db > -50.0 and not player.playing:
		player.play(_audio_rng.randf() * maxf(player.stream.get_length() - .1, 0.0))
	elif player.volume_db < -55.0 and player.playing:
		player.stop()

func _update_sail_audio(delta: float) -> void:
	if _audio.is_empty():
		return
	if world.get("_loading_overlay") != null or bool(world.get("_scene_quitting")):
		for value in _audio.values():
			if value is AudioStreamPlayer3D:
				value.stop()
				value.volume_db = -80.0
		_seen_gybes = gybes
		_seen_bumps = bumps
		return
	var manned := occupant != 0 or _crew_count() > 0
	var near := hoist > .05 or manned
	var wind_level := clampf((aws - 2.0) / 10.0, 0.0, 1.0)
	_loop_level("wind", lerpf(-26.0, -9.0, wind_level) if near else -80.0, lerpf(.85, 1.2, wind_level), delta)
	var strength := clampf(_fx_speed / 4.4, 0.0, 1.0)
	var pressure := minf(1.0, strength + smoothstep(0, .3, _bow_rise) * .23)
	_loop_level("rush", lerpf(-17.0, -3.0, pressure) if _fx_speed > .3 else -80.0, lerpf(.78, 1.16, pressure), delta)
	_loop_level("luff", lerpf(-30.0, -7.0, luff * wind_level) if luff > .12 and hoist > .3 else -80.0, lerpf(.9, 1.15, wind_level), delta)
	if gybes != _seen_gybes:
		_seen_gybes = gybes
		var bang: AudioStreamPlayer3D = _audio.get("gybe")
		if bang != null and bang.stream != null:
			bang.volume_db = lerpf(-8.0, 0.0, wind_level)
			bang.play()
	if bumps != _seen_bumps:
		_seen_bumps = bumps
		_play_variant("creak", _audio.get("creak_streams", []), -2.0)
	if not manned:
		return
	_creak_timer -= delta * (1.0 + absf(_heel_rate) * 6.0 + absf(_vis_pitch_rate) * 3.0)
	if _creak_timer <= 0.0:
		_creak_timer = _audio_rng.randf_range(3.0, 8.0)
		_play_variant("creak", _audio.get("creak_streams", []), lerpf(-20.0, -10.0, absf(heel) / .5))
	_slap_timer -= delta
	if _slap_timer <= 0.0:
		_slap_timer = _audio_rng.randf_range(1.2, 3.5) / (1.0 + strength)
		_play_variant("slap", _audio.get("slap_streams", []), lerpf(-19.0, -8.0, pressure))
	_ping_timer -= delta * (.5 + wind_level)
	if _ping_timer <= 0.0:
		_ping_timer = _audio_rng.randf_range(4.0, 11.0)
		if luff > .25 or hoist < .5:
			_play_variant("ping", _audio.get("ping_streams", []), lerpf(-26.0, -14.0, wind_level))
#endregion
