extends CharacterBody3D
## Server-simulated military transport with a pilot and four cabin seats.
## The airframe owns flight; PlayerController supplies the seated rig, orbit
## camera and IK. Bots fly it through autopilot_input() on the authority.
signal impacted(strength: float)

const Lang = preload("res://scripts/GameLang.gd")
const Cockpit = preload("res://scripts/HelicopterCockpit.gd")
const Rotor = preload("res://scripts/RotorPresentation.gd")
const FlightDisplay = preload("res://scripts/HelicopterDisplay.gd")
const DamageFX = preload("res://scripts/HelicopterDamageFX.gd")
const VehicleLights = preload("res://scripts/VehicleLights.gd")
const Blast = preload("res://scripts/VehicleBlast.gd")
const VehicleShots = preload("res://scripts/VehicleShots.gd")
const Service = preload("res://scripts/VehicleService.gd")
const Sea = preload("res://scripts/SeaSwell.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
# The dedicated mountain survey and rocks support wheels as well as skids.
const ROAD_MASK := 1 | 4 | preload("res://scripts/MountainRidge.gd").AIRCRAFT_LAYER | Trees.TRUNK_LAYER
const FLIGHT_MASK := ROAD_MASK | Trees.CROWN_LAYER
const MODEL := "res://assets/models/props/rescue_helicopter.glb"
const SEAT := Vector3(.43, 1.10, -1.10)
# Front copilot, two rear side seats and the centre jump seat. Their camera
# positions already exist in HelicopterCockpit; these are the body anchors.
const PASSENGER_SEATS := [
	Vector3(-.43, 1.10, -1.10),
	Vector3(-.55, .98, .08),
	Vector3(.55, .98, .08),
	Vector3(0.0, .98, .55),
]
const CREW_SEATS := 4 # ET-071 capacity and legacy packet width, excluding the pilot.
# Absolute altitude: the northern survey now reaches 265 m, 272 m with trees.
const ALTITUDE_LIMIT := 320.0
const MAX_SPEED := 32.0
const SNAP_DISTANCE_SQ := 10.0 * 10.0
const SEND_INTERVAL := 1.0 / 15.0
const INPUT_TIMEOUT := .4
const PEER_TIMEOUT := GameConst.PEER_TIMEOUT_MS
const MAX_HEALTH := 600.0
const SEARCHLIGHT_FLAG := 1 << 10 # Humvee uses bits 2..9 for transmission, road and headlamps.
const BEAM_REST := Vector2(0,deg_to_rad(-74))
const BEAM_MIN := Vector2(-PI/2,-PI/2)
const BEAM_MAX := Vector2(PI/2,deg_to_rad(-6))
const HULL_CENTER := Vector3(0, 1.38, -.46)
const BOAT_ID := "rescue_helicopter" # Original Cayo save key.
const SUMMIT_ID := "summit_helicopter"
const CITY_ID := "city_helicopter"

var boat_id := BOAT_ID
# The two Lince variants keep the same seated-rider, authority and packet
# contract. Their geometry, propulsion and optional payload remain local.
var vehicle_kind := "rescue"
var road_vehicle := false
var armed := false
var fuel_capacity := 820.0
var reserve_capacity := 80.0
var fuel := 820.0
var reserve := 80.0
var camper := false
var bunk := false
var camo := false
var _searchlight_mount: Node3D
var _beam_head: Node3D
var _shown_beam := BEAM_REST
var beam_aim := BEAM_REST:
	set(angles):
		if not angles.is_finite():
			return
		beam_aim = angles.clamp(BEAM_MIN,BEAM_MAX)
		# The pilot and the initial snapshot must not wait for interpolation.
		if _beam_head != null and (not searchlight or not occupant or occupant == local_peer()):
			_pose_beam(beam_aim)
var beam_sight := false:
	set(active):
		if beam_sight and not active and is_instance_valid(passenger) and passenger._flight_view != null:
			passenger._flight_view.restore_lens(passenger.camera)
		beam_sight = active
var searchlight := false:
	set(on):
		searchlight = on and has_searchlight() and not destroyed and not camo
		if not searchlight:
			beam_sight = false
		if _searchlight_mount != null:
			_searchlight_mount.visible = searchlight
var _net_cover: Node3D
var _model_path := MODEL
var _model_unit := 1.0
var _max_speed := MAX_SPEED
var _back_speed := 12.0
var _side_speed := 11.0
var _climb_speed := 8.5
var _agility := 10.0
var _engine_path := "res://assets/audio/helicopter_rotor.wav"
var _pilot_seat := SEAT
var _passenger_seats := PASSENGER_SEATS
var view_seats := Cockpit.SEATS
var view_angles := Cockpit.ANGLES
var _rotor_radius := 5.35
var _rotor_height := 3.40
var _landing_points := [Vector3(-1.12,0,-1.45),Vector3(-1.12,0,1.45),
	Vector3(1.12,0,-1.45),Vector3(1.12,0,1.45)]
var _exit_spots := EXIT_SPOTS
var world: Node
var health := MAX_HEALTH
var destroyed: bool:
	get: return health <= 0.0
var occupant := 0
var reserved_by := 0
var passenger: Node3D # pilot actor; cabin riders live in crew_actors
var crew: Array = []
var crew_return: Dictionary = {}
var crew_exit: Dictionary = {}
var crew_actors: Dictionary = {}
var _crew_collision: Dictionary = {}
var occupant_standing := false
var rowing := false
var hull_swell := Transform3D.IDENTITY
var landed := true
var rpm := 0.0
var _parked := Transform3D.IDENTITY
var _return_point := Vector3.ZERO
var _controls := Vector4.ZERO # forward, yaw left, right, vertical
var _yaw_rate := 0.0
var _input_age := 0.0
var _send_age := 0.0
var _subscribers := {}
var _serial := 0
var _networked := false
var _authority := true
var _target := Transform3D.IDENTITY
var _arrival_age := 0.0
var _trees: Trees
var _impact_wait := 0.0
var _impact_kick := 0.0
var _visual: Node3D
var _damage_fx: DamageFX
var _glazing: WindowGlass
var _rotor_disc: CollisionShape3D
var _tail_disc: CollisionShape3D
var _flight_bounds: Array[AABB] = []
var _clearance: PhysicsShapeQueryParameters3D
var _main_rotor: Node3D
var _tail_rotor: Node3D
var _main_spin: Rotor
var _tail_spin: Rotor
var _linkage: Cockpit.Linkage
var _engine: AudioStreamPlayer3D
var _impact_sound: AudioStreamPlayer3D
var _engine_load := 0.0
var _readout: FlightDisplay
var _readout_timer := 0.0
var _exit := Vector3.ZERO
var _proxy_collision: PhysicsBody3D
# client_id del piloto cuya desconexion devolvio la aeronave al aparcamiento.
# Al reconectar recibe el aviso de por que el helicoptero no esta donde lo dejo,
# y se limpia. Viaja en el savegame porque el caso tipico es el reinicio del
# servidor con alguien a los mandos.
var _return_notice_cid := ""
var _return_notice_pos := Vector3.ZERO
var _notice_poll := 0.0
# Serialized bot flight waiting for its survivor after a restart, same
# contract as Rowboat.pending_bot_restore.
var pending_bot_restore := ""

func _ready() -> void:
	world = get_parent()
	crew.resize(_passenger_seats.size())
	crew.fill(0)
	fuel = fuel_capacity
	reserve = reserve_capacity
	_networked = world.get("net") != null and SaveGameHooks.is_multiplayer_world(world)
	_authority = not _networked or world.net.is_host
	_parked = global_transform
	_target = _parked
	process_priority = 100
	collision_layer = 1
	collision_mask = ROAD_MASK if road_vehicle else FLIGHT_MASK
	add_to_group("interactable")
	add_to_group(&"vehicle_hull")
	_trees = Trees.new(road_vehicle)
	add_child(_trees)
	# Match the units baked into the Blender vertices and hinge origins.
	# Never scale a physics body or mutate a shared seat array.
	if _model_unit != 1.0:
		var fit := func(p: Vector3) -> Vector3: return p*_model_unit
		_pilot_seat *= _model_unit
		_passenger_seats = _passenger_seats.map(fit)
		view_seats = view_seats.map(fit)
		_landing_points = _landing_points.map(fit)
		_rotor_radius *= _model_unit
		_rotor_height *= _model_unit
	_build_hull()
	VehicleShots.prepare(vehicle_kind)
	if _rotor_radius > 0.0:
		_rotor_disc = _disc(Vector3.UP*_rotor_height,_rotor_radius,.12)
		_prepare_clearance()
	if world.get("net") == null or not world.net.is_dedicated_server:
		_visual = load(_model_path).instantiate()
		add_child(_visual)
		_damage_fx = DamageFX.new()
		add_child(_damage_fx)
		_damage_fx.setup(_visual,vehicle_kind)
		_engine = AudioStreamPlayer3D.new()
		_engine.name = "Rotor"
		_engine.position.y = 2.45
		_engine.stream = load(_engine_path)
		_engine.max_distance = 325.0
		_engine.unit_size = 17.0
		_engine.max_db = -3.0
		_engine.volume_db = -50.0
		add_child(_engine)
		_impact_sound = AudioStreamPlayer3D.new()
		_impact_sound.name = "CabinImpact"
		_impact_sound.stream = load(DamageFX.IMPACT)
		_impact_sound.unit_size = 14.0
		_impact_sound.max_distance = 145.0
		add_child(_impact_sound)
		connect(&"impacted", _play_impact)
		_setup_model()
		if has_searchlight():
			_searchlight_mount = VehicleLights.mount_searchlight(_visual,not road_vehicle)
			if vehicle_kind == "rescue":
				_beam_head = _searchlight_mount.get_parent()
	else:
		set_process(false)
	_glazing = WindowGlass.install(world,self,boat_id,_model_path.get_file().get_basename(),_visual)
	if not _authority:
		# Do not display a duplicate at the pad while waiting for the real position.
		visible = false
		collision_layer = 0
		if not world.net.is_connected:
			await world.net.connection_succeeded
		_subscribe.rpc_id(1)

func _build_hull() -> void:
	_box(HULL_CENTER, Vector3(2.12, 2.64, 4.93))
	_box(Vector3(0, 1.89, 4.45), Vector3(.53, .69, 5.94))
	_box(Vector3(.16, 2.27, 7.24), Vector3(.58, 1.88, 1.99))

func _setup_model() -> void:
	_linkage = Cockpit.Linkage.new(_visual)
	_main_rotor = _visual.get_node("MainRotor")
	_tail_rotor = _visual.get_node("TailRotor")
	var apache := vehicle_kind == "apache"
	_main_spin = Rotor.new(_main_rotor,true,apache,_rotor_radius)
	_tail_spin = Rotor.new(_tail_rotor,false,apache,_tail_disc.shape.radius if _tail_disc else .866)

func _disc(center: Vector3, radius: float, thickness: float) -> CollisionShape3D:
	var col := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = thickness
	col.shape = shape
	col.position = center
	add_child(col)
	return col

func _box(center: Vector3, size: Vector3) -> CollisionShape3D:
	var col := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = size*_model_unit
	col.shape = shape
	col.position = center*_model_unit
	add_child(col)
	return col

# A single rotated broad-phase box for the Apache extends far past both
# rotors. Keep the thin disc separate from the fuselage and tail.
func _prepare_clearance() -> void:
	var hull := AABB()
	for part in get_children():
		if not part is CollisionShape3D:
			continue
		var size: Vector3
		if part.shape is CylinderShape3D:
			size = Vector3(part.shape.radius*2.,part.shape.height,part.shape.radius*2.)
		elif part.shape is BoxShape3D:
			size = part.shape.size
		else:
			return
		var box: AABB = part.transform * AABB(-size*.5,size)
		if part == _rotor_disc:
			_flight_bounds.append(box)
		else:
			hull = hull.merge(box)
	_flight_bounds.append(hull)
	_clearance = PhysicsShapeQueryParameters3D.new()
	_clearance.exclude = [get_rid()]
	_clearance.shape = BoxShape3D.new()

func _clear_flight(pose: Transform3D, motion: Vector3) -> bool:
	# Only reject empty space. Any overlap, even at the start of a move,
	# goes through the original swept shapes, recovery and damage response.
	if not _clearance or destroyed or _trees.has_pending_crowns() \
			or (vehicle_kind!="cessna" and not HighMountainZone.in_bounds_xz(pose.origin.x,pose.origin.z)):
		return false
	var space := get_world_3d().direct_space_state
	var travel := pose.basis.transposed()*motion
	_clearance.collision_mask = collision_mask
	for bounds in _flight_bounds:
		_clearance.shape.size = bounds.size + travel.abs() + Vector3.ONE*.02
		_clearance.transform = pose.translated_local(bounds.get_center()+travel*.5)
		if not space.intersect_shape(_clearance,1).is_empty():
			return false
	return true

func _move_in_flight(motion: Vector3) -> KinematicCollision3D:
	if _clear_flight(global_transform,motion):
		global_position += motion
		return null
	return move_and_collide(motion,false,.001)

func local_peer() -> int:
	return world.net.get_my_id() if _networked else 1

func hull_center() -> Vector3:
	return to_global(HULL_CENTER*_model_unit)

# Only a resolved collision in the local simulation or on the host can
# change durability. This is deliberately not a client-callable RPC.
func apply_hull_damage(amount: float, source_id: int) -> bool:
	if not _authority or destroyed or not is_finite(amount) or amount <= 0.0:
		return false
	if source_id == occupant or crew.has(source_id) or source_id <= 0:
		return false
	_damage(amount,source_id,"projectile/blast")
	return true

func _damage(amount: float, source_id := 0, cause := "blast") -> void:
	if not _authority or destroyed:
		return
	if not landed and not road_vehicle:
		print("[FLIGHT] %s at %s cause=%s source=%d hp=%.1f->%.1f" % [
			boat_id,global_position,cause,source_id,health,maxf(0.0,health-amount)])
	_set_health(maxf(0.0, health - amount), true)
	if destroyed:
		camo = false
		_show_camo()
		_controls = Vector4.ZERO
		_yaw_rate = 0.0
		# The hull has already transitioned to a wreck, so a secondary blast
		# cannot trigger this vehicle twice. Neither saves nor snapshots enter here.
		Blast.resolve(self,hull_center(),source_id,true)
		if landed or road_vehicle:
			_finish_crash()
			return
	_broadcast(true)

func _collision_damage(speed: float, other: Object = null) -> void:
	if not _authority or destroyed or speed <= 1.8 or _impact_wait > 0:
		return
	# Only the incoming normal speed counts. Resting against the obstacle,
	# gentle taxi taps and the rebound must not drain the hull every tick.
	_impact_wait = .72
	var loss := pow(maxf(0,speed-(3.0 if road_vehicle else 4.0)),2) * (1.58 if road_vehicle else .79)
	if loss < 1.0:
		var force := clampf(speed/18.0,.15,1)
		_impact(force)
		_broadcast(true,0,force)
		return
	if is_instance_valid(other) and other != self and other.has_method("_collision_damage") \
			and other._authority and not other.destroyed and other._impact_wait <= 0:
		other._impact_wait = .72
		other._damage(loss*.75,0,boat_id)
	var obstacle := "tree" if other is Trees else (str(other.name) if other is Node else "yaw")
	_damage(loss,0,"%s %.1f m/s" % [obstacle,speed])

func _set_health(value: float, live: bool) -> void:
	if health == value:
		return
	var old := health
	health = value
	if destroyed:
		searchlight = false
	if destroyed != (old <= 0.0):
		# Keep the hull solid, but no shot can shatter a missing windscreen.
		if is_instance_valid(_glazing):
			_glazing.collision_layer = 0 if destroyed else WindowGlass.LAYER
		# The swept rotor disc only exists while the aircraft can fly.
		if _rotor_disc != null:
			_rotor_disc.set_deferred("disabled", destroyed)
		if _tail_disc != null:
			_tail_disc.set_deferred("disabled", destroyed)
		_trees.clear()
	if is_instance_valid(_damage_fx):
		_damage_fx.set_condition(health / MAX_HEALTH, destroyed, live)
	_readout_timer = 0
	if not live or health >= old:
		return
	# A fatal hit is still a contact. Live peers hear it once; restores and
	# late subscriptions only reconstruct the wreck above.
	_impact(1.0 if destroyed else clampf((old-health) / MAX_HEALTH * 3.0, .13, .55))
	if not occupant:
		_impact_kick = 0.0
	if is_instance_valid(passenger) and passenger == world.get("player"):
		if road_vehicle or vehicle_kind == "cessna":
			passenger.notice.emit(Lang.t("Vehículo destruido", "Vehicle destroyed") if destroyed else
				Lang.t("Estado del vehículo: %d%%", "Vehicle condition: %d%%") % roundi(100.0*health/MAX_HEALTH))
			return
		if destroyed:
			passenger.notice.emit(Lang.t("Helicóptero destruido", "Helicopter destroyed"))
		elif old > MAX_HEALTH * .35 and health <= MAX_HEALTH * .35:
			passenger.notice.emit(Lang.t("Daños críticos en el helicóptero", "Critical helicopter damage"))

func pilot_position() -> Vector3:
	return to_global(_pilot_seat - Vector3.UP * .52)

func seat_position(seat: int) -> Vector3:
	return to_global(_passenger_seats[clampi(seat, 0, _passenger_seats.size() - 1)] - Vector3.UP * .52)

func carries(peer_id: int) -> bool:
	return peer_id != 0 and (occupant == peer_id or crew.has(peer_id))

func has_crew(peer_id: int) -> bool:
	return peer_id != 0 and crew.has(peer_id)

func _crew_count() -> int:
	var total := 0
	for id in crew:
		if int(id) != 0:
			total += 1
	return total

func rider_position(peer_id: int) -> Vector3:
	if peer_id == 0:
		return global_position
	if occupant == peer_id:
		return pilot_position()
	var seat := crew.find(peer_id)
	return seat_position(seat) if seat >= 0 else global_position

# Pilot and copilot work the controls; the cabin riders simply sit. All share
# the CrewPort base clip and the reclined seat back of the cockpit rig.
func _rider_index(actor: Node) -> int:
	if actor == passenger:
		return -1
	for id in crew_actors:
		if crew_actors[id] == actor:
			return crew.find(int(id))
	return -1

func rider_pose(actor: Node) -> Dictionary:
	if _linkage == null:
		return {}
	var seat := _rider_index(actor)
	if seat < 0:
		# A departing pilot can still sample the centred controls for one frame.
		return _linkage.rider_pose(_pilot_seat) if actor == passenger or occupant == 0 else {}
	if seat == 0:
		return _linkage.copilot_pose(_passenger_seats[seat])
	# Rear bench: hands in the lap, boots flat on the cabin floor.
	return _seated_pose(_passenger_seats[seat])

func _seated_pose(origin: Vector3) -> Dictionary:
	var backrest := Basis(Vector3.RIGHT, .10) * Basis(Vector3.UP, PI)
	return {"clip":"CrewPort", "t":0.0, "helm":false,
		"seat":Transform3D(backrest, origin), "hip_lift":0.0,
		"left_foot":origin + Vector3(-.16, -.14, -.62),
		"right_foot":origin + Vector3(.16, -.14, -.62)}

func boarding_distance(pos: Vector3) -> float:
	var p := to_local(pos)
	return Vector3(absf(p.x) - 1.16, p.y, p.z + 1.24).length()

func can_board_from(pos: Vector3) -> bool:
	if not (_authority or _serial > 0) or destroyed or not landed or absf(pos.y-global_position.y) >= 1.0:
		return false
	# The covered prompt removes the net from its skirt, not from inside it.
	return cover_reaches(pos) if camo else boarding_distance(pos) < 1.85

func get_interaction_text(_actor = null) -> String:
	if destroyed:
		return Lang.t("Helicóptero destruido", "Helicopter destroyed")
	if camo:
		return _camo_hint(_actor)
	if reserved_by != 0:
		return Lang.t("Helicóptero reservado por un superviviente", "Helicopter reserved by a survivor")
	if occupant == 0:
		if vehicle_kind == "apache":
			return Lang.t("[F] Pilotar Apache", "[F] Fly Apache")+_service_hint()+_camo_hint(_actor)
		return Lang.t("[F] Pilotar helicóptero militar", "[F] Fly military helicopter")+_service_hint()+_camo_hint(_actor)
	if _crew_count() < _passenger_seats.size():
		if vehicle_kind == "apache":
			return Lang.t("[F] Subir de copiloto al Apache", "[F] Board Apache as copilot")
		return Lang.t("[F] Subir al helicóptero de pasajero", "[F] Ride the helicopter as a passenger")
	return Lang.t("Helicóptero completo", "Helicopter full")

func passenger_prompt() -> String:
	if destroyed:
		return Lang.t("Sin control", "Out of control")
	if fuel <= 0.0:
		return Lang.t("Sin combustible","Out of fuel") if landed else Lang.t("Autorrotación","Autorotation")
	if landed and occupant != 0 and rpm < .95:
		return Lang.t("Arrancando rotor", "Starting rotor")
	return Lang.t("En tierra", "Landed") if landed else "%d m  ·  %d km/h" % [
		roundi(global_position.y), roundi(Vector2(velocity.x, velocity.z).length() * 3.6)]

func at_depot() -> bool:
	return landed and Service.nearby(world,global_position,road_vehicle)

func _service_hint() -> String:
	return Lang.t("  ·  [R] Repostar a bordo","  ·  [R] Refuel aboard") if at_depot() else ""

func has_searchlight() -> bool:
	return vehicle_kind in ["humvee","rescue"]

## Only the preview is lit during entry. Never toggle a live aircraft or
## start its rotor to draw the lens and blade sweep hidden while parked.
func make_searchlight_preview() -> SpotLight3D:
	if _beam_head == null:
		return null
	var spot := _searchlight_mount.get_node("Searchlight").duplicate(0) as SpotLight3D
	spot.transform = Transform3D.IDENTITY
	spot.light_energy = 0.0
	spot.spot_angle = 70.0 # Cover the gimbal's sweep, not just its resting direction.
	var surfaces := _searchlight_mount.find_children("*", "MeshInstance3D", false, false)
	surfaces.append(_main_spin._sweep)
	for source in surfaces:
		var sample := source.duplicate(0) as MeshInstance3D
		sample.position = Vector3.FORWARD * 3.0
		sample.scale = Vector3.ONE * 0.1
		sample.show()
		spot.add_child(sample)
	return spot

func _pose_beam(angles: Vector2) -> void:
	_shown_beam = angles
	_beam_head.rotation = Vector3(angles.y,angles.x,0)

## Same input and optical path as the Apache, without a trigger or a gunner.
func weapon_input(actor: Node, event: InputEvent) -> bool:
	if _beam_head == null or not searchlight or actor != passenger or occupant != local_peer():
		return false
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_RIGHT:
		beam_sight = event.pressed
		return true
	if beam_sight and event is InputEventMouseMotion:
		beam_aim -= event.relative * actor.mouse_sensitivity * .54
		return true
	return false

func sight_camera(actor: Node) -> bool:
	if not beam_sight or actor != passenger:
		return false
	actor.camera.near = .04
	actor.camera.fov = 42
	actor.camera.global_transform = _searchlight_mount.global_transform.translated_local(Vector3.FORWARD*.08)
	return true

func _service_available(action: String) -> bool:
	return landed or (has_searchlight() and action in ["beam_on","beam_off"])

func request_service(action: String) -> void:
	if action == "fuel" and local_peer()==occupant and not destroyed and not landed and is_instance_valid(passenger):
		passenger.notice.emit(Lang.t("Frena para repostar.","Stop to refuel.") if road_vehicle else
			Lang.t("Aterriza para repostar.","Land to refuel."))
	if local_peer() != occupant or destroyed or not _service_available(action):
		return
	if _authority:
		service(occupant,action)
	elif action == "beam_off" and vehicle_kind == "rescue":
		# The switch can precede the next 15 Hz steering sample.
		_request_service.rpc_id(1,action,_beam_code())
	else:
		_request_service.rpc_id(1,action)

@rpc("any_peer","reliable")
func _request_service(action: String, beam := 0) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if _authority and _subscribers.has(sender) and world.net._accepts_client_request(sender):
		if action == "beam_off" and sender == occupant and _alive(sender):
			_accept_beam(beam)
		service(sender,action)

func service(id: int, action: String) -> bool:
	if not _authority or destroyed or not _service_available(action) or id != occupant or not _alive(id):
		return false
	if action == "fuel" and not bunk:
		if at_depot():
			if fuel >= fuel_capacity and reserve >= reserve_capacity:
				return false
			fuel = fuel_capacity
			reserve = reserve_capacity
		else:
			var amount := minf(fuel_capacity-fuel,reserve)
			if amount <= 0:
				return false
			reserve -= amount
			fuel += amount
	elif not _cabin_action(action):
		return false
	_broadcast(true)
	if world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")
	return true

func _cabin_action(action: String) -> bool:
	if action not in ["beam_on","beam_off"] or not has_searchlight() or camo or searchlight == (action=="beam_on"):
		return false
	searchlight = action=="beam_on"
	return true

#region Camouflage netting
const COVER_REACH := 3.4

func can_cover() -> bool:
	return landed and rpm <= 0.0 and occupant == 0 and _crew_count() == 0 and reserved_by == 0 \
		and not destroyed and pending_bot_restore.is_empty()

func cover_reaches(pos: Vector3) -> bool:
	return pos.is_finite() and boarding_distance(pos) <= COVER_REACH

func can_drape_net(actor) -> bool:
	return not camo and can_cover() and world.has_method("_player_has_camo_net") and world._player_has_camo_net(actor)

func _camo_hint(actor = null) -> String:
	if camo:
		return Lang.t("[F] Quitar la tela de camuflaje","[F] Remove the camouflage netting")
	if can_drape_net(actor):
		return Lang.t("  ·  [E] Camuflar con tela","  ·  [E] Cover with netting")
	return ""

## Host only. The caller has already settled who owns the piece of netting.
func set_camo(covered: bool) -> bool:
	if not _authority or camo == covered or (covered and not can_cover()):
		return false
	camo = covered
	_show_camo()
	_broadcast(true)
	if world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")
	return true

func _show_camo() -> void:
	if camo:
		searchlight = false
	if _visual == null or camo == is_instance_valid(_net_cover):
		return
	if not camo:
		_net_cover.queue_free()
		_net_cover = null
		return
	if _main_spin != null:
		# Match the stopped blade positions used by create_vehicle_nets.py.
		_main_spin.park(PI*.25)
		_tail_spin.park(0.0)
	_net_cover = load("res://assets/models/props/camo_%s.glb" % vehicle_kind).instantiate()
	_net_cover.name = "CamouflageNet"
	add_child(_net_cover)
	if world.has_method("_apply_camo_net_material"):
		world._apply_camo_net_material(_net_cover)

func request_camo(cover: bool, ticket: int) -> void:
	_request_camo.rpc_id(1,cover,ticket)

@rpc("any_peer","reliable")
func _request_camo(cover: bool, ticket: int) -> void:
	var sender := multiplayer.get_remote_sender_id()
	if ticket <= 0 or not _authority or not _subscribers.has(sender) or not world.net._accepts_client_request(sender):
		return
	var body := _rider_proxy(sender)
	var done: bool = is_instance_valid(body) and cover_reaches(body.global_position) \
		and world._settle_vehicle_camo(self,sender,cover)
	world.net.pickup_claim_result.rpc_id(sender,boat_id,done,ticket)
#endregion

func interact(actor: Node) -> void:
	if actor != world.get("player") or not can_board_from(actor.global_position):
		return
	if camo:
		if world.has_method("toggle_vehicle_camo"):
			world.toggle_vehicle_camo(self)
		return
	if reserved_by != 0 or (occupant != 0 and _crew_count() >= _passenger_seats.size()):
		return
	if actor.is_dead or actor.is_sleeping or actor._interact_busy or actor._consumption_pending or is_instance_valid(actor.rowing_boat):
		return
	if actor.get_held_item() != null:
		actor._store_held_item()
		if actor.get_held_item() != null:
			actor.notice.emit(Lang.t("Guarda el objeto para subir.", "Free your hands to climb aboard."))
			return
	if _authority:
		try_board(local_peer())
	else:
		_request_seat.rpc_id(1, true)

func request_exit() -> void:
	if not carries(local_peer()):
		return
	if not landed:
		var actor := _actor(local_peer())
		if is_instance_valid(actor):
			actor.notice.emit(Lang.t("Detén el vehículo antes de salir.", "Stop the vehicle before exiting.") if road_vehicle or vehicle_kind=="cessna" else
				Lang.t("Aterriza en suelo llano antes de salir.", "Land on level ground before exiting."))
		return
	if _authority:
		try_exit(local_peer())
	else:
		_request_seat.rpc_id(1, false)

func _actor(id: int) -> Node3D:
	if id == local_peer():
		return world.get("player")
	return world.remote_players.get(id) if world.get("remote_players") is Dictionary else null

func _proxy(id: int) -> Node3D:
	return world.server_proxies.get(id) if world.get("server_proxies") is Dictionary else null

func _bot_proxy(peer_id: int) -> Node3D:
	if not _authority:
		return null
	var manager = world.get("survivor_bot_mgr")
	if manager == null or not manager.bots.has(peer_id):
		return null
	var proxy = manager.bots[peer_id].get("proxy")
	return proxy if is_instance_valid(proxy) else null

## Persistent proxies keep their seat even after leaving the connected-peer map.
func _rider_proxy(peer_id: int) -> Node3D:
	var bot := _bot_proxy(peer_id)
	if bot != null:
		return bot
	var connected = world.get("server_proxies")
	if connected is Dictionary and connected.has(peer_id):
		return connected[peer_id]
	var offline = world.get("proxy_by_client_id")
	var cid := str(world.net.players.get(peer_id, {}).get("client_id", "")) if world.get("net") != null else ""
	return offline.get(cid) if offline is Dictionary and not cid.is_empty() else null

func _alive(id: int, require_link := true) -> bool:
	if id <= 0:
		return false
	var bot := _bot_proxy(id)
	if bot != null:
		return not bool(bot.get_meta("proxy_dead", false)) and float(bot.get_meta("proxy_health", 100.0)) > 0.0
	var actor := _actor(id)
	if is_instance_valid(actor) and actor.get("is_dead") == true:
		return false
	if not _networked:
		return id == 1 and is_instance_valid(actor)
	var data: Dictionary = world.net.players.get(id, {})
	if data.is_empty() or (require_link and data.get("offline", false)):
		return false
	if str(data.get("anim", "")).begins_with("dead") and not data.get("is_ai_bot", false):
		return false
	if require_link and id != local_peer() and not data.get("is_ai_bot", false) and Time.get_ticks_msec() - int(data.get("last_seen", 0)) > PEER_TIMEOUT:
		return false
	var proxy := _proxy(id)
	return not is_instance_valid(proxy) or not (proxy.get_meta("proxy_dead",false) or proxy.get_meta("reconnecting",false))

func _claimed_elsewhere(peer_id: int) -> bool:
	if world.has_method("occupied_boat") and world.occupied_boat(peer_id) != null:
		return true
	for fleet in [world.get("helicopters"), world.get("ground_vehicles")]:
		if not fleet is Dictionary:
			continue
		for other in fleet.values():
			if other != self and is_instance_valid(other) and (other.carries(peer_id) or other.reserved_by == peer_id):
				return true
	return false

func bot_operable() -> bool:
	return not camo and not destroyed and not bunk

func reserve_for_bot(peer_id: int) -> bool:
	if not _authority or not bot_operable():
		return false
	var proxy := _bot_proxy(peer_id)
	if proxy == null or not _alive(peer_id) or occupant not in [0, peer_id] or reserved_by not in [0, peer_id]:
		return false
	if not landed or _crew_count() > 0 or not pending_bot_restore.is_empty() or proxy.global_position.distance_to(global_position) > 30.0:
		return false
	if _claimed_elsewhere(peer_id):
		return false
	if reserved_by == 0:
		reserved_by = peer_id
		_broadcast(true)
	return true

func release_reservation(peer_id: int) -> void:
	if _authority and reserved_by == peer_id:
		reserved_by = 0
		_broadcast(true)

## Pick a seat from the validated boarding position, never a client-supplied index.
func _boarding_seat(_pos: Vector3, _bot: bool) -> int:
	return -1 if not occupant else crew.find(0)

func try_board(id: int) -> bool:
	if not _authority or destroyed or camo or not landed or not _alive(id):
		return false
	if not pending_bot_restore.is_empty():
		return false
	if occupant != 0 and _crew_count() >= _passenger_seats.size():
		return false
	if reserved_by not in [0, id] or carries(id):
		return false
	# Automated trips never take passengers, including an occupied turret.
	var bot := _bot_proxy(id)
	if bot != null and not bot_operable():
		return false
	if (bot != null and (occupant != 0 or _crew_count() > 0)) or (occupant != 0 and _bot_proxy(occupant) != null):
		return false
	if _claimed_elsewhere(id):
		return false
	var actor := _actor(id)
	var proxy := bot if bot != null else _proxy(id)
	var pos: Vector3
	if is_instance_valid(proxy):
		pos = proxy.global_position
	elif is_instance_valid(actor):
		if actor.get("is_sleeping") == true or is_instance_valid(actor.get("rowing_boat")):
			return false
		pos = actor.global_position
	elif _networked and world.net.players.has(id):
		pos = world.net.players[id].get("pos", Vector3.INF)
	else:
		return false
	if not can_board_from(pos):
		return false
	var seat := _boarding_seat(pos,bot != null)
	if seat < -1 or (seat == -1 and occupant) or (seat >= 0 and crew[seat]):
		return false
	_recent_exits.erase(id)
	crew_exit.erase(id)
	if seat == -1:
		occupant = id
		_return_point = pos
		_controls = Vector4.ZERO
		_input_age = 0.0
		if proxy is PhysicsBody3D:
			_proxy_collision = proxy
			add_collision_exception_with(proxy)
		_attach_pilot()
	else:
		crew[seat] = id
		crew_return[id] = pos
		if proxy is PhysicsBody3D:
			_crew_collision[id] = proxy
			add_collision_exception_with(proxy)
		_sync_crew()
	_sync_riders()
	_broadcast(true)
	return true

func try_exit(id: int, towards := Vector3.INF) -> bool:
	if not _authority or not landed or id <= 0:
		return false
	if id == occupant:
		var point := _exit_point_at(global_transform,.78,towards)
		if not point.is_finite():
			return false
		_release(point)
		return true
	if crew.has(id):
		var point := _exit_point_at(global_transform,.78,towards)
		if not point.is_finite():
			return false
		_release_crew(id, point)
		return true
	return false

func release_disconnected_peer(id: int) -> void:
	_subscribers.erase(id)
	if not _authority or id <= 0:
		return
	if id == occupant:
		_return_to_parking()
	elif crew.has(id) and not _keep_disconnected_rider(id):
		# Sin persistencia que reclamar, el cuerpo queda en tierra firme en
		# vez de colgado de un asiento en vuelo o teletransportado al hangar.
		_release_crew(id, crew_return.get(id, _return_point))

## Detach before publishing death and dropping loot. A moving car may be
## kilometres from the door at which this passenger originally boarded.
func release_fallen_rider(id: int) -> void:
	if not _authority or not carries(id) or destroyed:
		return
	if id==occupant and not landed and not road_vehicle:
		_return_to_parking()
		return
	var point := _exit_point_at(global_transform,.78,rider_position(id)) if landed or road_vehicle else Vector3.INF
	if not point.is_finite():
		point = return_position_for(id)
	if id==occupant:
		_parked = global_transform
		_release(point)
	else:
		_release_crew(id,point)

func _keep_disconnected_rider(peer_id: int) -> bool:
	var proxy := _rider_proxy(peer_id)
	return proxy != null and not str(proxy.get_meta("client_id", "")).is_empty() \
		and not bool(proxy.get_meta("is_ai_bot", false)) \
		and not bool(proxy.get_meta("proxy_dead", false)) and float(proxy.get_meta("saved_health", 100.0)) > 0.0 \
		and float(proxy.get_meta("proxy_health", 100.0)) > 0.0

## Rebind a retained body atomically before any delayed reconnect payload is sent.
func rebind_rider(previous: int, peer_id: int) -> void:
	if not _authority or peer_id <= 0 or not carries(previous) or carries(peer_id) or _claimed_elsewhere(peer_id):
		return
	if occupant == previous:
		occupant = peer_id
		passenger = null
	else:
		crew[crew.find(previous)] = peer_id
		crew_return[peer_id] = crew_return.get(previous, _return_point)
		crew_return.erase(previous)
		crew_actors.erase(previous)
		if _crew_collision.has(previous):
			_crew_collision[peer_id] = _crew_collision[previous]
			_crew_collision.erase(previous)
	crew_exit.erase(peer_id)
	_sync_riders()

# El aviso espera a que el piloto reconecte y este dentro del mundo: sin pos
# todavia no hay personaje que lo lea. Se entrega una vez y se limpia guardando,
# para que no vuelva a salir en el siguiente arranque.
func _poll_return_notice(delta: float) -> void:
	if _return_notice_cid.is_empty() or not _networked:
		return
	_notice_poll -= delta
	if _notice_poll > 0.0:
		return
	_notice_poll = 1.0
	for pid in world.net.players:
		var pl: Dictionary = world.net.players[pid]
		if str(pl.get("client_id", "")) != _return_notice_cid or pl.get("offline", false):
			continue
		if not pl.has("pos") or not world.net.peer_alive(pid) or not is_instance_valid(_proxy(pid)) or not _alive(pid):
			return
		_return_notice_cid = ""
		_deliver_return_notice(pid, Lang.t(
			"La aeronave regresó a su aparcamiento cuando te desconectaste en vuelo.",
			"The aircraft returned to its parking spot when you disconnected mid-flight."))
		if world.has_method("_save_world_change_silent"):
			world.call_deferred("_save_world_change_silent")
		return

func _deliver_return_notice(pid: int, text: String) -> void:
	world.net.notice_to_client.rpc_id(pid, text)

func _return_recipient() -> String:
	# The heartbeat can expire before peer_disconnected. A living pilot gets
	# the same notice in either order, but death must not overwrite the cause.
	if not _networked or occupant <= 0 or _bot_proxy(occupant) != null or not _alive(occupant, false):
		return ""
	return str(world.net.players[occupant].get("client_id", ""))

func _snap_pose(pose: Transform3D) -> void:
	if global_position.distance_squared_to(pose.origin) <= SNAP_DISTANCE_SQ:
		global_transform = pose
		return
	# GodotPhysics caches a kinematic body's entire last sweep for one tick.
	# Reinitialise at the destination instead of testing kilometres of terrain
	# on the first real movement after a load, late join or pilot loss.
	PhysicsServer3D.body_set_mode(get_rid(), PhysicsServer3D.BODY_MODE_STATIC)
	PhysicsServer3D.body_set_mode(get_rid(), PhysicsServer3D.BODY_MODE_KINEMATIC)
	global_transform = pose
	force_update_transform()
	reset_physics_interpolation()

func _return_to_parking() -> void:
	# A dead or silent pilot can still be connected. Keep sending them the
	# authoritative seat change until their transport actually disconnects.
	if destroyed:
		# Losing the pilot must not teleport a falling wreck back to the pad.
		_release(_return_point, false)
		return
	var cid := _return_recipient()
	if not cid.is_empty() and global_transform.origin.distance_squared_to(_parked.origin) > 4.0:
		_return_notice_cid = cid
		_return_notice_pos = _parked.origin
	_snap_pose(_parked)
	# Los pasajeros viajan dentro: sus asientos acompañan a la aeronave y sus
	# cuerpos vuelven con ella al aparcamiento, desconectados o no.
	_park_disconnected_pilot()
	_sync_riders()
	if not _return_notice_cid.is_empty() and world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")

func _park_disconnected_pilot() -> void:
	_release(_return_point)

func _release(point: Vector3, stopped := true) -> void:
	var old_id := occupant
	bunk = false
	occupant = 0
	if reserved_by == old_id:
		reserved_by = 0
	landed = stopped
	_exit = point
	_note_exit(old_id, point)
	if stopped:
		velocity = Vector3.ZERO
	_yaw_rate = 0.0
	_controls = Vector4.ZERO
	_trees.clear()
	_impact_wait = 0.0
	_impact_kick = 0.0
	if is_instance_valid(_proxy_collision):
		remove_collision_exception_with(_proxy_collision)
	_proxy_collision = null
	_detach_pilot()
	var proxy := _rider_proxy(old_id)
	if is_instance_valid(proxy):
		proxy.global_position = point
		proxy.set_meta("saved_pos", point)
	if _networked and world.net.players.has(old_id):
		world.net.players[old_id]["pos"] = point
	_broadcast(true)

func _release_crew(peer_id: int, point: Vector3) -> void:
	var seat := crew.find(peer_id)
	if seat < 0:
		return
	crew[seat] = 0
	crew_exit[peer_id] = point
	_note_exit(peer_id, point)
	_detach_crew_actor(peer_id, point)
	var collision = _crew_collision.get(peer_id)
	_crew_collision.erase(peer_id)
	if is_instance_valid(collision):
		remove_collision_exception_with(collision)
	var proxy := _rider_proxy(peer_id)
	if is_instance_valid(proxy):
		proxy.global_position = point
		proxy.set_meta("saved_pos", point)
	if _networked and world.net.players.has(peer_id):
		world.net.players[peer_id]["pos"] = point
	crew_return.erase(peer_id)
	_broadcast(true)

func _attach_pilot() -> void:
	var actor := _actor(occupant)
	if not is_instance_valid(actor) or actor.get("is_dead") == true or actor.get("third_person_model") == null:
		return
	if not is_instance_valid(passenger):
		actor.begin_rowing(self)
		if actor.rowing_boat != self:
			return
		passenger = actor
		if actor is PhysicsBody3D:
			add_collision_exception_with(actor)
	passenger.global_position = pilot_position()
	passenger.rotation.y = rotation.y

func _detach_pilot() -> void:
	beam_sight = false
	_controls = Vector4.ZERO
	if _linkage != null:
		_linkage.drive(Vector4.ZERO, 0)
	if is_instance_valid(_readout):
		_readout.hide()
	if is_instance_valid(passenger):
		if passenger is PhysicsBody3D:
			remove_collision_exception_with(passenger)
		if passenger.get("rowing_boat") == self:
			passenger.end_rowing(_exit)
	passenger = null

func _sync_riders() -> void:
	if occupant != 0:
		var pos := pilot_position()
		var pilot_proxy := _rider_proxy(occupant)
		if is_instance_valid(pilot_proxy):
			pilot_proxy.global_position = pos
			pilot_proxy.set_meta("saved_pos", pos)
		if _networked and world.net.players.has(occupant):
			world.net.players[occupant]["pos"] = pos
			world.net.players[occupant]["rot"] = rotation.y
	for seat in crew.size():
		var id := int(crew[seat])
		if id == 0:
			continue
		var pos := seat_position(seat)
		var proxy := _rider_proxy(id)
		if is_instance_valid(proxy):
			proxy.global_position = pos
			proxy.set_meta("saved_pos", pos)
		if _networked and world.net.players.has(id):
			world.net.players[id]["pos"] = pos
			world.net.players[id]["rot"] = rotation.y

func _detach_crew_actor(peer_id: int, exit_pos: Vector3) -> void:
	var actor = crew_actors.get(peer_id)
	crew_actors.erase(peer_id)
	if is_instance_valid(actor) and actor != passenger and actor.get("rowing_boat") == self:
		if actor is PhysicsBody3D:
			remove_collision_exception_with(actor)
		if actor.is_inside_tree():
			actor.end_rowing(exit_pos)
		else:
			actor.rowing_boat = null

func _sync_crew() -> void:
	for id in crew_actors.keys():
		if not crew.has(int(id)):
			_detach_crew_actor(int(id), crew_exit.get(id, crew_return.get(id, global_position)))
	for seat in crew.size():
		var id := int(crew[seat])
		if id == 0:
			continue
		var actor := _actor(id)
		if not is_instance_valid(actor) or actor.get("third_person_model") == null or actor.get("is_dead") == true:
			continue
		if crew_actors.get(id) != actor or actor.get("rowing_boat") != self:
			if actor.get("rowing_boat") != self:
				actor.begin_rowing(self)
				if actor.get("rowing_boat") != self:
					continue
			crew_actors[id] = actor
			if actor is PhysicsBody3D:
				add_collision_exception_with(actor)
		actor.global_position = seat_position(seat)
		actor.rotation.y = rotation.y

func return_position_for(peer_id: int) -> Vector3:
	return crew_return.get(peer_id, _return_point)

## JSON-safe authority state; connection IDs are replaced when the same identity returns.
func rider_save_state(peer_id: int) -> Dictionary:
	if not carries(peer_id):
		return {}
	var shore := return_position_for(peer_id)
	var state := {"boat_id": boat_id, "seat": -1 if occupant == peer_id else crew.find(peer_id),
		"return": [shore.x, shore.y, shore.z]}
	if bunk and occupant == peer_id:
		state["bunk"] = true
	return state

static func _saved_vector(value: Variant) -> Vector3:
	if not value is Array or value.size() != 3:
		return Vector3.INF
	for component in value:
		if not component is float and not component is int:
			return Vector3.INF
	return Vector3(float(value[0]), float(value[1]), float(value[2]))

## Reserve a saved seat without replacing another rider or trusting a client's position.
func restore_rider(peer_id: int, state: Dictionary) -> bool:
	if not _authority or peer_id == 0 or str(state.get("boat_id", "")) != boat_id or _claimed_elsewhere(peer_id):
		return false
	var seat := int(state.get("seat", -2))
	var shore := _saved_vector(state.get("return"))
	if destroyed or camo or seat < -1 or seat >= _passenger_seats.size() or not shore.is_finite():
		return false
	if reserved_by not in [0,peer_id] or (occupant != peer_id and _bot_proxy(occupant) != null):
		return false
	if _bot_proxy(peer_id) != null and (not bot_operable() or seat != -1 or _crew_count() > 0):
		return false
	if carries(peer_id) and seat != (-1 if occupant == peer_id else crew.find(peer_id)):
		return false
	if (seat < 0 and occupant not in [0, peer_id]) or (seat >= 0 and int(crew[seat]) not in [0, peer_id]):
		return false
	if seat < 0:
		occupant = peer_id
		bunk = camper and landed and state.get("bunk",false) == true
		_return_point = shore
		_controls = Vector4.ZERO
		_input_age = 0.0
	else:
		crew[seat] = peer_id
		crew_return[peer_id] = shore
	crew_exit.erase(peer_id)
	_sync_riders()
	_broadcast(true)
	return true

# Boat-style broadcast hook used by the shared reconnect/save paths.
func _send_state() -> void:
	_broadcast(true)

func save_state() -> Dictionary:
	# Live flights resume at the last landing. Wrecks stay at the crash site,
	# including if the game was saved during the descent.
	var pose := global_transform if destroyed else _parked
	var p := pose.origin
	var data := {"boat_id":boat_id, "pos":[p.x,p.y,p.z], "yaw":pose.basis.get_euler().y,
		"health":health,"fuel":fuel,"reserve":reserve,"falling":destroyed and not landed}
	if camo:
		data["camo"] = true
	if searchlight:
		data["searchlight"] = true
	if vehicle_kind == "rescue" and beam_aim != BEAM_REST:
		data["beam_aim"] = [beam_aim.x,beam_aim.y]
	if vehicle_kind == "van":
		data["camper"] = camper
	var cid := _return_notice_cid
	if cid.is_empty() and not destroyed and not landed and not road_vehicle:
		# Un reinicio ahora reanuda la aeronave en el aparcamiento, no donde vuela:
		# el piloto merece saber por que.
		cid = _return_recipient()
	if not cid.is_empty():
		data["return_notice"] = cid
		data["return_pos"] = [_parked.origin.x, _parked.origin.y, _parked.origin.z]
	var manager = world.get("survivor_bot_mgr")
	if not bot_operable():
		return data
	if not pending_bot_restore.is_empty():
		data["bot_journey"] = pending_bot_restore
	elif manager != null and manager.has_method("save_boat_journey"):
		# Restart from the last safe pad or road position, never in mid-air.
		var journey: String = manager.save_boat_journey(self)
		if not journey.is_empty():
			data["bot_journey"] = journey
	return data

func _valid_saved_height(p: Vector3, _yaw: float, _state: Dictionary) -> bool:
	return p.y >= -.1

func restore_state(state: Dictionary) -> void:
	var coords = state.get("pos")
	if not _authority or occupant or str(state.get("boat_id", boat_id)) != boat_id or not coords is Array or coords.size()!=3:
		return
	var p := Vector3(float(coords[0]), float(coords[1]), float(coords[2]))
	var yaw := float(state.get("yaw", 0.0))
	if not p.is_finite() or not is_finite(yaw) or _bounded(p) != p or not _valid_saved_height(p,yaw,state):
		return
	var hp := float(state.get("health", MAX_HEALTH))
	var tank := float(state.get("fuel",fuel_capacity))
	var can := float(state.get("reserve",reserve_capacity))
	if not is_finite(hp) or not is_finite(tank) or not is_finite(can):
		return
	fuel = clampf(tank,0,fuel_capacity)
	reserve = clampf(can,0,reserve_capacity)
	camper = vehicle_kind == "van" and state.get("camper",true) == true
	bunk = false
	camo = state.get("camo",false) == true and hp > 0
	_show_camo()
	_impact_wait = 0
	_set_health(clampf(hp, 0.0, MAX_HEALTH), false)
	searchlight = state.get("searchlight",false) == true
	if vehicle_kind == "rescue":
		var angles = state.get("beam_aim")
		beam_aim = BEAM_REST
		if angles is Array and angles.size() == 2 and typeof(angles[0]) in [TYPE_INT,TYPE_FLOAT] and typeof(angles[1]) in [TYPE_INT,TYPE_FLOAT]:
			beam_aim = Vector2(angles[0],angles[1])
	landed = not (destroyed and state.get("falling", false) == true)
	rpm = 0
	velocity = Vector3.ZERO
	_parked = Transform3D(Basis(Vector3.UP,yaw),p)
	_snap_pose(_parked)
	_target = _parked
	_return_notice_cid = str(state.get("return_notice", ""))
	var rp = state.get("return_pos")
	if rp is Array and rp.size() == 3:
		_return_notice_pos = Vector3(float(rp[0]), float(rp[1]), float(rp[2]))
	pending_bot_restore = str(state.get("bot_journey", "")) if bot_operable() else ""
	_restore_payload(state)
	_broadcast(true)

func _restore_payload(_state: Dictionary) -> void:
	pass

func _bounded(p: Vector3, _origin := Vector3.ZERO) -> Vector3:
	# Land and open water now share both outer parallels. Crossing a former
	# inside corner must not displace a vehicle on either axis.
	p.x = clampf(p.x, GameConst.MOUNTAIN_WEST + 16.0, Sea.BOUNDS.end.x - 9.0)
	p.y = minf(p.y, ALTITUDE_LIMIT)
	p.z = clampf(p.z, GameConst.NORTH_FAR + 16.0, GameConst.SOUTH_FAR - 16.0)
	return p

func _water_level(p: Vector3) -> float:
	if Sea.BOUNDS.has_point(Vector2(p.x,p.z)):
		return .265
	if world.has_method("get_river_depth_at") and world.get_river_depth_at(p) > .0:
		return world.get_river_surface_y_at(p)
	return -INF

func _exclude_rids() -> Array[RID]:
	var ids: Array[RID] = [get_rid()]
	if passenger is CollisionObject3D:
		ids.append(passenger.get_rid())
	if is_instance_valid(_proxy_collision):
		ids.append(_proxy_collision.get_rid())
	for id in crew_actors:
		var actor = crew_actors[id]
		if actor is CollisionObject3D and is_instance_valid(actor):
			ids.append(actor.get_rid())
	for id in _crew_collision:
		var body = _crew_collision[id]
		if is_instance_valid(body):
			ids.append(body.get_rid())
	return ids

func _ground(p: Vector3, reach: float) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(p+Vector3.UP*reach,p-Vector3.UP*reach,collision_mask,_exclude_rids())
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	var min_up := .84 if road_vehicle else .94
	if hit.is_empty() or hit.normal.y < min_up or not hit.collider is StaticBody3D or hit.collider is Trees or hit.collider.is_in_group("water_boats"):
		return Vector3.INF
	if hit.position.y < _water_level(hit.position) + .04:
		return Vector3.INF
	return hit.position

# Doors on both sides of the cockpit and the cabin. Riders leaving one after
# another fan out along the airframe instead of stacking inside each other.
# Dedicated-server proxies carry no collision shape, so occupancy is tracked
# logically: a door beside a very recent exit is skipped for a few seconds.
const COCKPIT_DOORS := [Vector3(2.12, 0, -1.23), Vector3(-2.12, 0, -1.23)]
const EXIT_DOORS := COCKPIT_DOORS + [Vector3(2.12, 0, .30), Vector3(-2.12, 0, .30)]
# A full flight has five people and only four doors. The last person can
# step forward beside the nose, still within reach of a cockpit door.
const EXIT_SPOTS := EXIT_DOORS + [Vector3(2.12, 0, -2.7), Vector3(-2.12, 0, -2.7)]
var _recent_exits: Dictionary = {}

func _note_exit(id: int, p: Vector3) -> void:
	if not p.is_finite():
		return
	_recent_exits.erase(id)
	_recent_exits[id] = [p, Time.get_ticks_msec()]
	# Keep recent exits in motion packets in case they overtake a reliable
	# seat change, but never accumulate every visitor since server startup.
	if _recent_exits.size() > 8:
		var oldest: int = _recent_exits.keys()[0]
		_recent_exits.erase(oldest)
		crew_exit.erase(oldest)

func _exit_blocked(p: Vector3) -> bool:
	var now := Time.get_ticks_msec()
	for entry in _recent_exits.values():
		if now - int(entry[1]) < 4000 and (entry[0] as Vector3).distance_to(p) < 1.2:
			return true
	return false

func _exit_support(p: Vector3, reach: float) -> Vector3:
	return _ground(p,reach)

func _exit_point_at(xform: Transform3D, reach := .78, towards := Vector3.INF) -> Vector3:
	var q := PhysicsShapeQueryParameters3D.new()
	var shape := CapsuleShape3D.new()
	shape.radius = .41
	shape.height = 1.94
	q.shape = shape
	q.exclude = _exclude_rids()
	q.collision_mask = collision_mask
	var fallback := Vector3.INF
	var best := Vector3.INF
	for door in _exit_spots:
		var p := _exit_support(xform * door, reach)
		if not p.is_finite():
			continue
		q.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP*1.03)
		if not get_world_3d().direct_space_state.intersect_shape(q,1).is_empty():
			continue
		if _exit_blocked(p):
			if not fallback.is_finite():
				fallback = p + Vector3.UP * .05
			continue
		if not towards.is_finite():
			return p + Vector3.UP * .05
		# A walking route can start underneath the parked vehicle. Prefer a
		# clear door on the destination side without bypassing the exit probes.
		if not best.is_finite() or p.distance_squared_to(towards) < best.distance_squared_to(towards):
			best = p
	if best.is_finite():
		return best + Vector3.UP * .05
	# Every door beside a fresh exit still beats staying inside a full cabin.
	return fallback

func _exit_point() -> Vector3:
	return _exit_point_at(global_transform)

func _land() -> bool:
	# Check the actual skid or wheel contacts, including the Apache tailwheel.
	var top := -INF
	var bottom := INF
	for offset: Vector3 in _landing_points:
		var p := _ground(to_global(offset),.42)
		if not p.is_finite():
			return false
		top = maxf(top,p.y)
		bottom = minf(bottom,p.y)
	if top-bottom > .26 or top > global_position.y + .12:
		return false
	var outside := _exit_point()
	if not outside.is_finite():
		return false
	global_position.y = top+.02
	_park(outside)
	return true

func _park(outside: Vector3) -> void:
	landed = true
	velocity = Vector3.ZERO
	_yaw_rate = 0.0
	_return_point = outside
	for id in crew_return.keys():
		# El ultimo aterrizaje es la referencia en tierra de toda la cabina:
		# una desconexion en el siguiente tramo deja el cuerpo aqui, no en el
		# embarque original.
		crew_return[id] = outside
	_parked = global_transform
	_return_notice_cid = ""
	if world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")

# ---------------------------------------------------------------------------
# Bot flight interface. The travel module owns the route and the landing
# decision; the airframe owns the low-level control loops.
# ---------------------------------------------------------------------------

## Direct control write, mirroring the sailboat's accept_input: the autopilot
## result feeds the same input channel a networked pilot's stick would.
func accept_input(peer_id: int, axes: Vector4) -> void:
	if not _authority or destroyed or occupant == 0 or peer_id != occupant or not axes.is_finite():
		return
	_controls = axes.clampf(-1.0, 1.0)
	_input_age = 0.0

## Proportional controller in the airframe frame. target is a world position
## with the desired altitude; final damps the approach speed for the terminal
## hover above a landing pad.
func autopilot_input(target: Vector3, final: bool) -> Vector4:
	if not target.is_finite():
		return Vector4.ZERO
	var to := target - global_position
	var flat := Vector3(to.x, 0.0, to.z)
	var dist := flat.length()
	var cruise := 11.0 if final else _max_speed * .75
	var want := Vector3.ZERO
	if dist > .05:
		want = flat / dist * minf(cruise, dist * .9)
	var inv := global_basis.inverse()
	var err := inv * want - inv * Vector3(velocity.x, 0.0, velocity.z)
	var cx := clampf(-err.z / 9.0, -1.0, 1.0)
	var cz := clampf(err.x / 9.0, -1.0, 1.0)
	var cy := 0.0
	if dist > 25.0 and want.length() > 4.0:
		# Cruise nose-first: forward translation is three times faster than
		# strafing. Near the pad the hull keeps its heading and translates.
		var want_yaw := atan2(-want.x, -want.z)
		cy = clampf(wrapf(want_yaw - rotation.y, -PI, PI) * 1.4, -1.0, 1.0)
	var climb := clampf(to.y * .45, -4.2, 6.5)
	var cw := clampf((climb - velocity.y) * .22, -1.0, 1.0)
	return Vector4(cx, cy, cz, cw)

# Highest solid ground under p, ignoring water, tree canopies and hulls.
func _probe_ground(p: Vector3) -> float:
	var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 90.0, p - Vector3.UP * 30.0,
		FLIGHT_MASK, _exclude_rids())
	var hit := get_world_3d().direct_space_state.intersect_ray(q)
	if hit.is_empty() or not hit.collider is StaticBody3D or hit.collider is Trees or hit.collider.is_in_group("water_boats"):
		return -INF
	return hit.position.y

# A tree trunk inside the descent cylinder ends the flight. The canopy is not
# part of the physics world away from the aircraft, so vegetation is checked
# against the deterministic grid instead of shape queries.
func _tree_hazard(center: Vector3, radius: float) -> bool:
	if world == null or not world.has_method("_tree_grid_key"):
		return false
	var felled: Dictionary = world.get("_felled_tree_positions") if world.get("_felled_tree_positions") is Dictionary else {}
	var first: Vector2i = world._tree_grid_key(center - Vector3(radius, 0, radius))
	var last: Vector2i = world._tree_grid_key(center + Vector3(radius, 0, radius))
	var grids: Array = []
	if world.get("_tree_grid") is Dictionary:
		grids.append(world._tree_grid)
	var extra: Variant = world.get_meta(Trees.EXTRA, {}) if world.has_meta(Trees.EXTRA) else {}
	if extra is Dictionary:
		grids.append(extra)
	for cells: Dictionary in grids:
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				for entry: Dictionary in cells.get(Vector2i(x, z), []):
					var tree: Vector3 = entry.pos
					if felled.has(world._tree_mm_slot_key(tree)):
						continue
					if Vector2(center.x - tree.x, center.z - tree.z).length_squared() <= radius * radius:
						return true
	return false

## Validate one pad candidate in world space: the same dry/level/door rules
## the touchdown uses, plus rotor clearance and vegetation.
func _pad_valid(pos: Vector3, yaw: float) -> bool:
	var xform := Transform3D(Basis(Vector3.UP, yaw), pos)
	var top := -INF
	var bottom := INF
	for offset: Vector3 in _landing_points:
		var g := _ground(xform * offset, 6.0)
		if not g.is_finite():
			return false
		top = maxf(top, g.y)
		bottom = minf(bottom, g.y)
	if top - bottom > .24:
		return false
	if absf(pos.y - top) > 3.5:
		return false
	if _exit_point_at(Transform3D(Basis(Vector3.UP, yaw), Vector3(pos.x, top + .02, pos.z)), 6.0) == Vector3.INF:
		return false
	if _tree_hazard(pos, _rotor_radius+2.15):
		return false
	# During a remote scan these trees may not have streamed into physics.
	if _tail_disc and _tree_hazard(xform*_tail_disc.position,_tail_disc.shape.radius+2.15):
		return false
	xform.origin.y = top+.02
	if vehicle_kind == "apache" and test_move(xform,Vector3.ZERO,null,.001,true):
		return false
	# Rotor clearance: a free cylinder the size of the disc above the skids.
	var q := PhysicsShapeQueryParameters3D.new()
	var disc := CylinderShape3D.new()
	disc.radius = _rotor_radius+.25
	disc.height = 4.4*_model_unit
	q.shape = disc
	q.exclude = _exclude_rids()
	q.collision_mask = FLIGHT_MASK
	q.transform = Transform3D(Basis.IDENTITY, Vector3(pos.x, top + disc.height*.5+.1, pos.z))
	return get_world_3d().direct_space_state.intersect_shape(q, 1).is_empty()

## Scan rings around the desired spot for a usable pad. Returns the ground
## point or Vector3.INF. The probe is world-space and works remotely.
func scan_landing(center: Vector3, radius := 30.0, yaw := 0.0, terrain_only := false) -> Vector3:
	for ring in range(0, int(radius) + 1, 4):
		var steps := maxi(1, ring * 2)
		for i in steps:
			var p := center + Vector3.RIGHT.rotated(Vector3.UP, TAU * i / steps) * ring
			var g := _probe_ground(p)
			if g == -INF or g < _water_level(p) + .04:
				continue
			# A flat roof can support both skids but strand a bot above its route.
			if terrain_only and world.has_method("_get_ground_height") and absf(g - world._get_ground_height(p)) > .65:
				continue
			p.y = g + .02
			if not _pad_valid(p, yaw):
				continue
			if terrain_only:
				# Leave room for the tail and for braking drift at touchdown.
				if _tree_hazard(p, 9.0):
					continue
				var air := Transform3D(Basis(Vector3.UP, yaw), p + Vector3.UP * 40.0)
				if test_move(air, Vector3.DOWN * 39.8, null, .15):
					continue
			return p
	return Vector3.INF

static func _stick(raw: Vector2) -> Vector2:
	const DEAD_ZONE := .18
	var strength := clampf((raw.length()-DEAD_ZONE) / (1.0-DEAD_ZONE), 0, 1)
	return raw.normalized() * strength

static func pad_controls(pad: int) -> Vector4:
	var stick := _stick(Vector2(Input.get_joy_axis(pad, JOY_AXIS_LEFT_X), Input.get_joy_axis(pad, JOY_AXIS_LEFT_Y)))
	var lift := _stick(Vector2(Input.get_joy_axis(pad, JOY_AXIS_RIGHT_X), Input.get_joy_axis(pad, JOY_AXIS_RIGHT_Y)))
	return Vector4(-stick.y, -lift.x, stick.x, -lift.y)

func flight_controls() -> Vector4:
	if Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused:
		return Vector4.ZERO
	var move := Input.get_vector("move_left","move_right","move_forward","move_back")
	var axes := Vector4(-move.y+int(Input.is_key_pressed(KEY_W))-int(Input.is_key_pressed(KEY_S)),
		-move.x+int(Input.is_key_pressed(KEY_A))-int(Input.is_key_pressed(KEY_D)),
		int(Input.is_key_pressed(KEY_E))-int(Input.is_key_pressed(KEY_Q)),
		int(Input.is_key_pressed(KEY_SPACE))-int(Input.is_key_pressed(KEY_CTRL)))
	var pads := Input.get_connected_joypads()
	if not pads.is_empty():
		axes += pad_controls(pads[0])
	return axes.clampf(-1.0,1.0)

func _impact(strength: float) -> void:
	_impact_kick = strength
	impacted.emit(strength)

func _crash_exit() -> Vector3:
	var door := _exit_point()
	if door.is_finite():
		return door
	# An ordinary landing requires dry, level ground. After a crash allow
	# swimming and sloped terrain, while still checking space for the actor.
	var clearance := PhysicsShapeQueryParameters3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = .41
	capsule.height = 1.94
	clearance.shape = capsule
	clearance.exclude = _exclude_rids()
	clearance.collision_mask = FLIGHT_MASK
	var space := get_world_3d().direct_space_state
	for offset in [Vector3(2.4,0,-1), Vector3(-2.4,0,-1), Vector3(0,0,-4),
			Vector3(3.5,0,1.5), Vector3(-3.5,0,1.5)]:
		var p := to_global(offset)
		var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*2.0, p-Vector3.UP*15.0,
			FLIGHT_MASK, clearance.exclude)
		var surface := space.intersect_ray(ray)
		var water := _water_level(p)
		if not surface.is_empty() and surface.position.y >= water:
			if surface.normal.y < .6 or not surface.collider is StaticBody3D:
				continue
			p = surface.position
		elif is_finite(water):
			p.y = water
		else:
			continue
		if _exit_blocked(p):
			continue
		clearance.transform = Transform3D(Basis.IDENTITY, p + Vector3.UP*1.07)
		if space.intersect_shape(clearance,1).is_empty():
			return p + Vector3.UP*.09
	# A completely enclosed wreck has no safe exit.
	return _return_point

func _finish_crash() -> void:
	landed = true
	reserved_by = 0
	rpm = 0.0
	velocity = Vector3.ZERO
	_parked = global_transform
	for id in crew.duplicate():
		if int(id) != 0:
			_release_crew(int(id), _crash_exit())
	if occupant:
		_release(_crash_exit())
	else:
		_broadcast(true)
	if world.has_method("_save_world_change_silent"):
		world.call_deferred("_save_world_change_silent")

func _fall(delta: float) -> void:
	rpm = move_toward(rpm, 0.0, delta * .74)
	var drift := Vector3(velocity.x, 0, velocity.z).move_toward(Vector3.ZERO, delta * 6.0)
	if not drift.is_zero_approx():
		var travel := _bounded(global_position + drift * delta, global_position) - global_position
		if move_and_collide(travel, false, .001):
			drift = Vector3.ZERO
	velocity = Vector3(drift.x, maxf(-40.0, minf(0.0, velocity.y) - 9.8 * delta), drift.z)
	var bottom := maxf(-.08, _water_level(global_position) - .25)
	var descent := maxf(velocity.y * delta, bottom - global_position.y)
	if move_and_collide(Vector3.UP * minf(descent, 0.0), false, .001) or global_position.y <= bottom + .001:
		_finish_crash()

func _autorotate(delta: float) -> void:
	# No water hover or altitude hold without power. The rotor coasts and
	# the pilot can steer towards an open patch while losing altitude.
	rpm = move_toward(rpm,.65,delta*.31)
	_trees.refresh(world,global_position)
	var target := global_basis*Vector3(_controls.z*3,0,-_controls.x*6)
	var drift := Vector3(velocity.x,0,velocity.z).move_toward(target,delta*5)
	var h := _bounded(global_position+drift*delta,global_position)-global_position
	var hit := move_and_collide(h,false,.001)
	if hit:
		_collision_damage(maxf(-drift.dot(hit.get_normal()),0),hit.get_collider())
		drift = Vector3.ZERO
	if destroyed:
		return
	var descent := move_toward(velocity.y,-4.4,delta*7)
	velocity = Vector3(drift.x,descent,drift.z)
	var limit := maxf(-.08,_water_level(global_position)-.1)
	var dy := maxf(limit-global_position.y,descent*delta)
	hit = move_and_collide(Vector3.UP*dy,false,.001)
	if not hit and global_position.y>limit+.001:
		return
	if hit and not hit.get_collider() is Trees and hit.get_normal().y>.94 and _land():
		_collision_damage(drift.length(),hit.get_collider())
		_broadcast(true)
	else:
		landed = true
		_damage(MAX_HEALTH,0,"autorotation")

func simulate(delta: float) -> void:
	if not _authority:
		return
	if destroyed:
		if not landed:
			_fall(delta)
		return
	_impact_wait = maxf(0.0, _impact_wait-delta)
	if occupant:
		var burn := .066 if landed else .25+.14*minf(1,velocity.length()/_max_speed)+.08*maxf(_controls.w,0)
		fuel = maxf(0,fuel-burn*delta)
		if fuel <= 0:
			if landed:
				rpm = move_toward(rpm,0,delta*.53)
			else:
				_autorotate(delta)
			return
	rpm = move_toward(rpm, 1.0 if occupant else 0.0, delta * .46)
	if not occupant or rpm < .95:
		return
	if landed:
		if _controls.w <= 0.0:
			return
		landed = false
	_trees.refresh(world, global_position)
	var hit_speed := 0.0
	var struck: Object
	# Yaw is applied to the collision body. Tilt only the model and its rider.
	_yaw_rate = move_toward(_yaw_rate, _controls.y*1.22, delta*2.7)
	if absf(_yaw_rate) > .001:
		var next := global_transform.rotated_local(Vector3.UP, _yaw_rate*delta)
		if _clear_flight(next,Vector3.ZERO) or not test_move(next,Vector3.ZERO,null,.001,true):
			global_transform = next
		else:
			hit_speed = absf(_yaw_rate) * 7.3*_model_unit
			_yaw_rate = 0
	var target := global_basis * Vector3(_controls.z * _side_speed, 0,
		-_controls.x * (_max_speed if _controls.x > 0 else _back_speed))
	var v := Vector3(velocity.x,0,velocity.z).move_toward(target,delta*_agility)
	var up := move_toward(velocity.y, _controls.w * (_climb_speed if _controls.w > 0 else 5.2), delta*maxf(9.5,_agility))
	var horizontal := _bounded(global_position + v*delta, global_position) - global_position
	if horizontal.length_squared() > 0:
		var hit := _move_in_flight(horizontal)
		if hit:
			# Measure the impact in 3D before projecting the steering response.
			# Flattening first turns a shallow grade into a vertical wall.
			var normal := hit.get_normal()
			var inward := maxf(-normal.dot(v), 0.0)
			if hit.get_collider() is Trees:
				inward = hit.get_collider().strike_speed(hit,inward)
			if inward > hit_speed:
				struck = hit.get_collider()
				hit_speed = inward
			normal.y = 0
			normal = normal.normalized()
			if normal.is_zero_approx():
				normal = -v.normalized()
			v = v.slide(normal) * .45 + normal * clampf((inward-1.0)*.18, 0, 3)
		else:
			# A correction at a world boundary must never add kinetic energy.
			v = (horizontal / delta).limit_length(v.length())
	else:
		v = Vector3.ZERO
	var dy := minf(ALTITUDE_LIMIT-global_position.y,up*delta)
	if global_position.y < 60.0 and (dy < 0 or horizontal.length_squared() > 0 or global_position.y < 1.1):
		# A level departure from a low beach can also put the skids in water.
		# Recover clearance gradually and keep dry shoreline landings possible.
		var water := _water_level(global_position)
		if global_position.y + dy < water+.8 and not _ground(global_position,1.0).is_finite():
			dy = maxf(dy, minf(2.0*delta,water+.8-global_position.y))
	if global_position.y+dy < -.1:
		dy = -.1-global_position.y
	velocity = Vector3(v.x,dy/delta,v.z)
	if not is_zero_approx(dy):
		var contact := _move_in_flight(Vector3.UP*dy)
		if contact:
			velocity.y = 0.0
			if dy < 0 and not contact.get_collider() is Trees and contact.get_normal().y > .94 and v.length() < 2.5 and _land():
				_broadcast(true)
				return
			var inward := maxf(0.0,-contact.get_normal().y*dy/delta)
			if inward > hit_speed:
				struck = contact.get_collider()
				hit_speed = inward
			velocity.y = -signf(dy)*clampf((absf(dy)/delta-1.0)*.25, 0, 2)
	_collision_damage(hit_speed,struck)

func _release_dead_crew() -> void:
	for id in crew.duplicate():
		if int(id) == 0 or _alive(int(id)):
			continue
		if _keep_disconnected_rider(int(id)):
			continue
		_release_crew(int(id), crew_return.get(int(id), _return_point))

func _physics_process(delta: float) -> void:
	if beam_sight and (Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or get_tree().paused \
			or not is_instance_valid(passenger) or passenger.is_dead or passenger._is_chat_open()):
		beam_sight = false
	if _networked and not world.net.is_connected:
		return
	if _authority:
		_poll_return_notice(delta)
		if reserved_by != 0 and not _alive(reserved_by) and not carries(reserved_by):
			release_reservation(reserved_by)
		_release_dead_crew()
		if occupant and not _alive(occupant):
			_return_to_parking()
		var idle := not occupant and rpm <= 0.0 and landed and not _manned()
		if idle:
			# A parked hull can be struck again without ever starting its engine.
			_impact_wait = maxf(0.0, _impact_wait-delta)
			return
		if destroyed:
			_controls = Vector4.ZERO
		elif occupant == local_peer():
			_controls = flight_controls()
		else:
			_input_age += delta
			if _input_age > INPUT_TIMEOUT:
				_controls = Vector4.ZERO
		simulate(delta)
		if destroyed and landed:
			return # _finish_crash already sent the final reliable snapshot.
		if occupant or _crew_count() > 0:
			_sync_riders()
		_send_age += delta
		var stopped := not occupant and rpm == 0.0 and landed and not _manned()
		if _send_age >= SEND_INTERVAL or stopped:
			_send_age = 0
			_broadcast(stopped)
	else:
		if not occupant and rpm <= 0.0 and landed:
			return
		_arrival_age += delta
		if not destroyed and occupant == local_peer():
			# The pilot sees an immediate response, independent of the network tick.
			_controls = flight_controls()
			_send_age += delta
			if _send_age >= SEND_INTERVAL:
				_send_age = 0
				if searchlight and vehicle_kind == "rescue":
					_steer.rpc_id(1,_controls,_beam_code())
				else:
					_steer.rpc_id(1,_controls)
		elif _arrival_age > INPUT_TIMEOUT:
			_controls = Vector4.ZERO
		# Predict at most a fraction of a second. Late packets cannot keep it flying.
		var lead := minf(_arrival_age,.12) if not landed else .0
		var goal := _target.rotated_local(Vector3.UP,_yaw_rate*lead)
		if lead > 0.0:
			# Prediction is visual only. Don't extrapolate the nose or rotor
			# through a wall while the authoritative impact is in transit.
			if not destroyed:
				_trees.refresh(world, _target.origin)
			var travel := _bounded(_target.origin + velocity * lead, _target.origin) - _target.origin
			if not _clear_flight(goal,travel) and test_move(goal, travel, null, .001, true):
				goal = _target
			else:
				goal.origin += travel
		global_transform = global_transform.interpolate_with(goal,1.0-exp(-delta*20.0))
	if occupant:
		_attach_pilot()
	_sync_crew()

# A client subscribes only after creating this node. Older clients do not
# receive RPCs for a vehicle absent from their scene. Inputs never carry poses.
@rpc("any_peer", "reliable")
func _subscribe() -> void:
	var id := multiplayer.get_remote_sender_id()
	if _authority and _networked and id > 1 and world.net.players.has(id):
		_subscribers[id] = true
		_broadcast(true,id)

@rpc("any_peer", "reliable")
func _request_seat(enter: bool) -> void:
	var id := multiplayer.get_remote_sender_id()
	if not _authority or not _subscribers.has(id) or not world.net._accepts_client_request(id):
		return
	if enter:
		try_board(id)
	else:
		try_exit(id)

@rpc("any_peer", "unreliable_ordered")
func _steer(axes: Vector4, beam := 0) -> void:
	var id := multiplayer.get_remote_sender_id()
	if _authority and not destroyed and id == occupant and _subscribers.has(id) and axes.is_finite() and world.net._accepts_client_request(id):
		_controls = axes.clampf(-1.0,1.0)
		_input_age = 0
		if beam and _alive(id):
			_accept_beam(beam)

# The ET-071 has no camper. Its unused tanks.z carries two angles in 0.05
# degree steps, exactly representable in a float32. Zero is the legacy pose.
func _beam_code() -> int:
	var yaw := roundi(rad_to_deg(beam_aim.x)*20)+1800
	return (roundi(-rad_to_deg(beam_aim.y)*20) << 12) | yaw

func _decode_beam(code: int) -> Vector2:
	return Vector2((code & 4095)-1800,-(code >> 12))*deg_to_rad(.05) if code else BEAM_REST

func _accept_beam(code: int) -> void:
	if vehicle_kind == "rescue" and searchlight and code > 0 and code < (1 << 24):
		beam_aim = _decode_beam(code)

## Someone works a station that needs snapshots with the engine off.
func _manned() -> bool:
	return false

func _append_payload(_state: Array) -> void:
	pass

func _read_payload(_state: Array) -> void:
	pass

func _vehicle_flags() -> int:
	return int(bunk) | (int(camo) << 1) | (SEARCHLIGHT_FLAG if searchlight else 0)

func _read_vehicle_flags(flags: int, occupied: bool) -> void:
	camo = (flags & 2) != 0
	_show_camo()
	searchlight = (flags & SEARCHLIGHT_FLAG) != 0
	bunk = camper and (flags & 1) != 0 and landed and not destroyed and occupied

func _broadcast(reliable: bool, only := 0, impact := 0.0) -> void:
	if not _networked or not _authority or _subscribers.is_empty() or not world.net.is_connected:
		return
	_serial += 1
	# Durability travels with motion too, so a newer motion packet overtaking
	# a reliable damage event cannot discard the condition change.
	# Controls keep their slot even after the pilot leaves: passenger exits
	# must not shift one field to the left on the very last disembarkation.
	# Older clients expect exactly four entries. Padding is never a seat.
	var seats := [0, 0, 0, 0]
	for i in crew.size():
		seats[i] = crew[i]
	var state := [_serial, global_transform, velocity, _yaw_rate, rpm, landed, occupant, _exit, impact,
		health, seats, reserved_by, _controls, crew_exit.duplicate()]
	_append_payload(state)
	# Append after the variant payload (Apache gun remains at index 14).
	var equipment := _beam_code() if vehicle_kind == "rescue" else int(camper)
	state.append(Vector4(fuel,reserve,equipment,_vehicle_flags()))
	for id in _subscribers:
		if (only != 0 and only != id) or not world.net.peer_alive(id):
			continue
		if reliable:
			_event.rpc_id(id,state)
		elif world.net.can_send_snapshot(id):
			_motion.rpc_id(id,state)

@rpc("authority", "reliable")
func _event(state: Array) -> void:
	_motion(state)
	if state.size() > 8 and state[8] > 0.0 and not destroyed and occupant and occupant == state[6]:
		_impact(state[8])

@rpc("authority", "unreliable_ordered")
func _motion(state: Array) -> void:
	if _authority or not world.net.is_connected or state.size() < 8 or state[0] <= _serial:
		return
	var live := _serial > 0
	_serial = state[0]
	_target = state[1]
	velocity = state[2]
	_yaw_rate = state[3]
	rpm = state[4]
	landed = state[5]
	_exit = state[7]
	if occupant != state[6] or not visible or landed or global_position.distance_squared_to(_target.origin)>SNAP_DISTANCE_SQ:
		_snap_pose(_target)
	if state.size() >= 10:
		_set_health(state[9], live)
	# A 15-field Apache predates fuel; a 15-field Humvee predates its gun.
	# On current armed vehicles the gun precedes the final tank vector.
	var has_gun := armed and (not road_vehicle or state.size() >= 16)
	if has_gun or vehicle_kind == "cessna":
		_read_payload(state)
	if state.size() >= (16 if has_gun else 15) and state.back() is Vector4:
		var tanks: Vector4 = state.back()
		fuel = tanks.x
		reserve = tanks.y
		camper = vehicle_kind=="van" and tanks.z>0
		var predicting: bool = searchlight and occupant == local_peer() and occupant == state[6]
		_read_vehicle_flags(int(tanks.w), state[6]!=0)
		if vehicle_kind == "rescue" and not (predicting and searchlight):
			beam_aim = _decode_beam(int(tanks.z))
	var next_crew: Array = state[10] if state.size() > 10 and state[10] is Array else [0, 0, 0, 0]
	reserved_by = int(state[11]) if state.size() > 11 else 0
	visible = true
	collision_layer = 1
	_arrival_age = 0.0
	if occupant != state[6]:
		_trees.clear()
		_impact_kick = 0
		if occupant and next_crew.has(occupant) and is_instance_valid(passenger):
			# Climbed to another station without leaving the vehicle.
			crew_actors[occupant] = passenger
			passenger = null
		_detach_pilot()
		occupant = state[6]
		if occupant and crew.has(occupant) and crew_actors.has(occupant):
			passenger = crew_actors[occupant]
			crew_actors.erase(occupant)
		if occupant:
			_attach_pilot()
	if state.size() > 13 and state[13] is Dictionary:
		crew_exit = (state[13] as Dictionary).duplicate()
	elif state.size() == 13 and state[12] is Dictionary:
		# The first cabin build omitted controls for an empty pilot seat.
		crew_exit = (state[12] as Dictionary).duplicate()
	else:
		crew_exit.clear()
	if next_crew.size() == CREW_SEATS and crew.size() < CREW_SEATS:
		next_crew = next_crew.slice(0, crew.size())
	if next_crew.size() == crew.size() and next_crew != crew:
		# Riders leaving their seat detach at their exit point; new riders
		# attach in _sync_crew once their puppet exists on this client.
		for id in crew:
			if int(id) != 0 and not next_crew.has(int(id)):
				_detach_crew_actor(int(id), crew_exit.get(int(id), _exit))
		crew = next_crew.duplicate()
		_sync_crew()
	if occupant and occupant != local_peer():
		# Before cabin seats existed, controls followed health directly.
		var axes_index := 10 if state.size() > 10 and state[10] is Vector4 else 12
		_controls = state[axes_index] if state.size() > axes_index and state[axes_index] is Vector4 else Vector4.ZERO

func _update_instruments(delta: float) -> void:
	if passenger != world.player or passenger._flight_view == null or passenger._flight_view.mode == Cockpit.EXTERIOR:
		if is_instance_valid(_readout):
			_readout.hide()
		return
	if not is_instance_valid(_readout):
		_readout = FlightDisplay.new()
		_readout.name = "FlightDisplay"
		_readout.tandem = vehicle_kind == "apache"
		_readout.piston = vehicle_kind == "cessna"
		_visual.get_node("DisplayMount").add_child(_readout)
	_readout_timer -= delta
	if _readout.visible and _readout_timer > 0.0:
		return
	_readout_timer = .10
	_readout.show()
	_readout.refresh(self)

func _process(delta: float) -> void:
	_sync_crew()
	if _beam_head != null and _shown_beam != beam_aim:
		# Smooth the observer's 15 Hz samples in gimbal space, not world space.
		var snap := not occupant or _shown_beam.distance_squared_to(beam_aim) < .0000001
		_pose_beam(beam_aim if snap else _shown_beam.lerp(beam_aim,1.0-exp(-delta*26.0)))
	if landed and not occupant and crew_actors.is_empty() and rpm == 0 and not _engine.playing and not _main_spin._sweep.visible:
		return
	var local_speed := global_basis.inverse() * velocity
	var lean := Vector3(local_speed.z*.006,0,_yaw_rate*.13-local_speed.x*.013) if not landed else Vector3.ZERO
	lean.x += _impact_kick * .27
	_impact_kick = move_toward(_impact_kick, 0.0, delta*3.0)
	hull_swell.basis = hull_swell.basis.slerp(Basis.from_euler(lean),1.0-exp(-delta*5.0))
	_visual.transform = hull_swell
	var spinning := maxf(.65,rpm) if not landed and not destroyed else rpm
	_main_spin.advance(delta,spinning)
	_tail_spin.advance(delta,spinning)
	if occupant:
		_linkage.drive(Vector4.ZERO if destroyed else _controls, delta)
	if is_instance_valid(passenger) and not passenger.is_dead:
		passenger.update_rowing_pose(0.0)
		_update_instruments(delta)
	for id in crew_actors:
		var actor = crew_actors[id]
		if is_instance_valid(actor) and not actor.get("is_dead"):
			actor.update_rowing_pose(0.0)
	if rpm > .0 and not destroyed:
		# The governed rotor changes little at full speed. Increase load on
		# climb and at cruise, smoothing the transitions between snapshots.
		var load_factor := clampf(velocity.length() / _max_speed + maxf(velocity.y, 0.0) * .085, 0.0, 1.0)
		_engine_load = lerpf(_engine_load, load_factor, 1.0-exp(-delta*3.0))
		_engine.pitch_scale = lerpf(.36, 1.0, rpm) + .038*_engine_load
		_engine.volume_db = lerpf(-48.0, -7.0, smoothstep(.02, .99, rpm)) + _engine_load*3.0
		if not _engine.playing:
			_engine.play()
	elif _engine.playing:
		_engine.stop()

func _play_impact(strength: float) -> void:
	if not is_instance_valid(_impact_sound):
		return
	_impact_sound.volume_db = lerpf(-12.0, -1.0, strength)
	_impact_sound.pitch_scale = lerpf(1.09, .76, strength)
	_impact_sound.play()
