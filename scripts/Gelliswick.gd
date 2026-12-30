extends "res://scripts/CabinBoat.gd"
## Svitzer Gelliswick. Board at either aft ladder, then walk to the controls.
## +Z points towards the bow; +X is port (towards the Salinas pier at spawn).
const Deck = preload("res://scripts/GelliswickDeck.gd")
const Optics = preload("res://scripts/FieldOptics.gd")
const Lights = preload("res://scripts/MarineLights.gd")
const MODEL := "res://assets/models/props/gelliswick.glb"
const TENDER_ID := "eastfishtender"
const LADDER_REACH := 3.3
const CRUISE := 6.5
const ASTERN := 3.0
const BRAKING := 1.28
const DRAFT := 1.85
# Stable order in the layout, boat snapshots and saves: port, starboard.
const RODS := ["RodPort", "RodStarboard"]
const RACK_REACH := 1.3
const GLASSES := ["BridgeGlasses", "CabinGlasses"]
const TABLES := [Vector3(2.71, Deck.BRIDGE+1.27, 3.45), Vector3(-3.484, Deck.CABINS+1.139, 4.627)]
const WASH := [Vector3(1.85, .65, 17.7), Vector3(5.75, .28, 10.6),
	Vector3(6.13, .20, 0), Vector3(6.04, .28, -12.0), Vector3(5.0, .34, -17.9)]
# Longitudinal position, beam including rubbing strakes, keel depth.
const STATIONS := [Vector3(-18.7, 3.55, .75), Vector3(-17, 6.1, 1.2),
	Vector3(-14, 6.92, 1.66), Vector3(-10, 6.92, DRAFT), Vector3(-6, 6.92, DRAFT),
	Vector3(-2, 6.92, DRAFT), Vector3(2, 6.92, DRAFT), Vector3(6, 6.92, DRAFT),
	Vector3(10, 6.92, DRAFT), Vector3(13, 6.31, 1.75), Vector3(16, 5.1, 1.38),
	Vector3(18.7, 2.9, .74)]

var deck := Deck.new()
var cabin_lights := true
var bridge_lights := false
var _remote_wheel_free := true
var _wheel: Node3D
var _radar: Node3D
var _lamps: Node3D
var _bridge: Node3D
var _panel_lights: Node3D
var _running: Node3D
var _sounder: MeshInstance3D
var _rest_poses := {}
var glasses_taken := 0:
	set(mask):
		if glasses_taken == mask:
			return
		glasses_taken = mask & 3
		if visual != null:
			for slot in GLASSES.size():
				var available := glasses_available(slot)
				visual.get_node(GLASSES[slot]).visible = available
				var sensor := get_node("Glasses%d" % slot) as Area3D
				sensor.visible = available
				sensor.collision_layer = Optics.LAYER if available and not destroyed else 0
var rods_taken := 0:
	set(mask):
		if mask == rods_taken:
			return
		rods_taken = mask & 3
		if visual != null:
			for slot in RODS.size():
				visual.get_node(RODS[slot]).visible = rod_available(slot)

func _ready() -> void:
	anchored = true
	_last_tender_id = TENDER_ID
	var berth := position
	super()
	mooring = berth
	WindowGlass.install(world,self,boat_id,"gelliswick",visual)
	if visual != null:
		set_meta(&"field_glasses",true)
		for slot in TABLES.size():
			var pair: Node3D = load(Optics.MODEL).instantiate()
			pair.name = GLASSES[slot]
			pair.position = TABLES[slot]
			pair.rotation.y = PI if slot == 0 else PI*.5
			visual.add_child(pair)
			add_child(Optics.DeckPair.new(self, slot, TABLES[slot]))
		for part: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
			var offshore := part == _running or part.get_parent() == _running or part.name in [&"SvitzerGelliswick", &"GelliswickRefit"]
			part.visibility_range_end = 680 if offshore else 155

func _create_hull_collision() -> void:
	for box: AABB in deck.solids + deck.floors:
		_add_hull_box(box.get_center(), box.size)

func _detail_model() -> PackedScene:
	return null # All fittings are in the refitted GLB.

func _create_visual() -> Node3D:
	var model: Node3D = load(MODEL).instantiate()
	_wheel = model.find_child("Helm", true, false)
	_radar = model.find_child("Radar", true, false)
	_lamps = model.find_child("HouseLights", true, false)
	_bridge = model.get_node("BridgeLights")
	_panel_lights = model.get_node("PanelLights")
	_running = model.find_child("RunningLights", true, false)
	var lights := [_lamps, _bridge, _running, _panel_lights]
	var windows: Dictionary = WindowGlass.LAYOUT.get_meta("plans").gelliswick
	for part: MeshInstance3D in model.find_children("*", "MeshInstance3D", true, false):
		var lit := part in lights
		for i in part.mesh.get_surface_count():
			var base := part.get_active_material(i) as StandardMaterial3D
			if part.name == windows.node and i == windows.surface:
				# Each pane is a closed box. Drawing both faces with the default
				# acrylic highlights doubles the glare from the ceiling lamps.
				var glass := base.duplicate() as StandardMaterial3D
				glass.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				glass.cull_mode = BaseMaterial3D.CULL_BACK
				glass.vertex_color_use_as_albedo = true
				glass.albedo_color = Color(.50,.56,.62,.055)
				glass.metallic = 0
				glass.metallic_specular = .08
				glass.roughness = .33
				part.set_surface_override_material(i,glass)
				continue
			# The original scan is texture-only. Godot can also leave vertex
			# colour disabled on the first painted surface following it.
			if not (part.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR) or (not lit and base.vertex_color_use_as_albedo):
				continue
			var mat := base.duplicate() as StandardMaterial3D
			mat.vertex_color_use_as_albedo = true
			if lit:
				# These lamps carry their colours in vertices, not an emission map.
				mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			part.set_surface_override_material(i, mat)
	_sounder = load("res://scripts/GelliswickSounder.gd").new()
	model.get_node("SounderFace").add_child(_sounder)
	_running.add_child(Lights.halo(model.get_node("BowPort").position, Lights.PORT, .25, true))
	_running.add_child(Lights.halo(model.get_node("BowStarboard").position, Lights.STARBOARD, .25, true))
	_running.add_child(Lights.halo(model.get_node("Masthead").position, Color.WHITE, .16))
	_running.add_child(Lights.flood(model.get_node("AftFlood").position, Vector3(1.5,Deck.DECK,-9), 13, 6))
	for mount: Node3D in model.find_children("Boarding*", "Node3D", false, false):
		var gate := Vector3(signf(mount.position.x)*Deck.GATE_X, Deck.DECK, Deck.GATE_Z)
		_running.add_child(Lights.flood(mount.position, gate, 4.5, 2.4))
	# Keep the bunk lights below the wheelhouse sole without shadow maps.
	for at: Vector3 in [Vector3(0,8.15,-2.4), Vector3(-2.8,8.1,6.2), Vector3(2.8,8.1,6.2)]:
		var down := Lights.flood(at,at+Vector3.DOWN,5.6,1.65)
		down.light_color = Color("#ffe0b3")
		down.spot_angle = 80
		_lamps.add_child(down)
	for at: Vector3 in [Vector3(0,4.85,-1.6), Vector3(0,4.85,3.1), Vector3(0,4.85,8.2),
			Vector3(0,11.9,3.3), Vector3(0,11.9,8.2)]:
		var light := OmniLight3D.new()
		light.position = at
		light.light_color = Color("#e0f2ff")
		light.light_energy = .85 if at.y > Deck.BRIDGE else 1.65
		light.omni_range = 5.6
		light.distance_fade_enabled = true
		light.distance_fade_begin = 48
		light.distance_fade_length = 18
		(_bridge if at.y > Deck.BRIDGE else _lamps).add_child(light)
	return model

func _update_rig(delta: float) -> void:
	_update_galley_visual(delta)
	_wheel.rotation.z = -rudder * 2.6
	_radar.rotate_y(delta * 1.7)
	_bridge.visible = bridge_lights
	_panel_lights.visible = bridge_lights
	_lamps.visible = cabin_lights
	var clock := world.get("day_cycle") as DayNightCycle
	_running.visible = clock != null and clock.is_dark()
	_sounder.refresh(self,delta,_running.visible and not bridge_lights)

func _water_fx_scale() -> Vector2:
	return Vector2(5.95, 5.34)

func _full_wash_speed() -> float:
	return CRUISE

func _create_hull_wash() -> void:
	super()
	_surface_wake.screw_spacing = 4.1
	_surface_wake.transom_radius = WASH[4].x
	for crest in _bow_crests:
		# The shader moves the unit plane along the entire 38 m hull.
		crest.custom_aabb = AABB(Vector3(-13,-2,-27), Vector3(26,5,54))

func _wash_sections() -> Array:
	return WASH

func _create_water_audio(_hull: Vector2) -> void:
	for key in ["diesel", "rush"]:
		var sound := AudioStreamPlayer3D.new()
		var wav := _load_fx_stream("res://assets/audio/humvee_engine.wav" if key == "diesel" else WAKE_LOOP_PATH) as AudioStreamWAV
		if wav == null:
			sound.free()
			continue
		wav.loop_mode = AudioStreamWAV.LOOP_FORWARD
		wav.loop_end = int(wav.get_length() * wav.mix_rate)
		sound.stream = wav
		sound.position = Vector3(0, 3.1, 2.4) if key == "diesel" else Vector3(0, .4, -11)
		sound.bus = AudioSystem.exterior_bus()
		sound.unit_size = 11
		sound.max_distance = 95
		sound.max_db = -6
		sound.volume_db = -80
		add_child(sound)
		_audio[key] = sound

func _update_sail_audio(delta: float) -> void:
	var power := clampf(velocity.length()/CRUISE, 0, 1)
	var running := not anchored and (is_at_helm(occupant) or power > .03)
	_loop_level("diesel", -16.0+10*power if running else -80.0, .58+.45*power, delta)
	_loop_level("rush", -19.0+12*power if power > .03 else -80.0, .65+.42*power, delta)

func hull_contact_half_length() -> float:
	return 18.7

func hull_contact_radius() -> float:
	return 6.84

func hull_mass() -> float:
	# The contact solver splits both displacement and impulse by inverse mass.
	return INF if anchored else 185000.0

func nav_requirements() -> Vector2:
	return Vector2(DRAFT+.15, 19.6)

func passage_speed_estimate() -> float:
	# Budget the slower return leg under power, not the sailboat's wind speed.
	return ASTERN

func contains_hull_at(pos: Vector3, yaw: float, ignore_contacts := false) -> bool:
	if not pos.is_finite() or not is_finite(yaw) or not Coast.BOUNDS.has_point(Vector2(pos.x,pos.z)):
		return false
	var forward := Vector3(sin(yaw), 0, cos(yaw))
	var port := Vector3(forward.z, 0, -forward.x)
	var sea := Coast.BOUNDS.grow(-.5)
	for station: Vector3 in STATIONS:
		var keel := pos + forward * station.x
		if Coast.pier_hull_blocked(keel) or world.get_sea_depth_at(keel) < station.z:
			return false
		for sign_ in [-1.0, 1.0]:
			var side := port * station.y * float(sign_)
			var edge := keel + side
			if not sea.has_point(Vector2(edge.x,edge.z)) or Coast.pier_hull_blocked(edge) \
					or world.get_sea_depth_at(edge) < .15:
				return false
			var bilge := keel + side*.55
			if Coast.pier_hull_blocked(bilge) or world.get_sea_depth_at(bilge) < station.z*.87:
				return false
	return ignore_contacts or _contacts_clear(pos, yaw, .05)

func simulate(delta: float) -> void:
	if destroyed:
		return
	_input_age += delta
	_hull_impact_cooldown = maxf(_hull_impact_cooldown-delta, 0)
	if _input_age > .5 or not is_at_helm(occupant) or anchored:
		_axis = Vector2.ZERO
	rudder = move_toward(rudder, -_axis.x * MAX_RUDDER, delta * .85)
	if anchored:
		velocity = Vector3.ZERO
		speed = 0
		yaw_rate = 0
		return
	var fwd := global_basis.z
	var port := global_basis.x
	var demand := -_axis.y * (CRUISE if _axis.y < 0 else ASTERN)
	var u := velocity.dot(fwd)
	var braking := u*demand < 0 or absf(demand) < absf(u)
	u = move_toward(u, demand, delta * (BRAKING if braking else .68))
	# Twin screws allow a slow pivot even at zero headway in a tight berth.
	var turn := rudder * (.14 + .038 * absf(u))
	yaw_rate = lerpf(yaw_rate, turn, 1.0-exp(-delta*1.7))
	velocity = fwd*u + port*velocity.dot(port)*exp(-delta*2.3)
	if velocity.length_squared() < 1e-7:
		velocity = Vector3.ZERO
	if absf(yaw_rate) < .0001:
		yaw_rate = 0
	if not velocity.is_zero_approx() or yaw_rate != 0:
		_move_hull(delta, false)
		_resolve_hull_contacts(delta)
	speed = velocity.dot(global_basis.z)

func _physics_process(delta: float) -> void:
	super(delta)
	if _authority():
		_tick_sleepers(delta)
		_check_station()
		_update_tow(delta)

func tender_distance(at: Vector3) -> float:
	# A nine-metre painter astern of this hull is already 30 m from its centre.
	var p := to_local(at)
	return Vector2(p.x, p.z-clampf(p.z, -hull_contact_half_length(), 0.0)).length()

func tender_abeam_position() -> Vector3:
	# At Salinas the rower can also step directly off the quay astern.
	return to_global(Vector3(5.25, 0, -22.3))

func _tow_target() -> Vector3:
	var p := to_local(towed_boat.global_position)
	if p.z > -16.5:
		# Lead a newly attached skiff along its own side before rounding the stern.
		return to_global(Vector3(9.6 if p.x > 0 else -9.6, 0, -18.6))
	return super()

func _tow_point_world() -> Vector3:
	var stern := Vector3(0, Deck.DECK+1.10, -17.65)
	return visual.to_global(stern) if visual != null else to_global(stern)

func _tow_ship_attachment_world() -> Vector3:
	var p := to_local(towed_boat.global_position)
	if p.z < -20.0:
		return _tow_point_world()
	var cleat := Vector3(signf(p.x)*4.61, Deck.DECK+.44, -16.15)
	return visual.to_global(cleat) if visual != null else to_global(cleat)

func _boarding_distance_local(local: Vector3) -> float:
	# F ranks overlapping berths by the nearest point on the 1.46 m rung,
	# not its centre behind the uprights. Keep the reach test independent.
	var along := maxf(absf(local.z-Deck.GATE_Z)-.73, 0.0)
	return maxf(Vector2(absf(local.x)-6.70, along).length()-.055, 0.0)

func can_board_from(pos: Vector3) -> bool:
	if destroyed or not pos.is_finite() or velocity.length() > .55 or absf(yaw_rate) > .025:
		return false
	var p := to_local(pos)
	var gap := Vector2(absf(p.x)-Deck.GATE_X, p.z-Deck.GATE_Z)
	return absf(p.x) >= 6.25 and gap.length_squared() <= LADDER_REACH*LADDER_REACH \
		and pos.y <= global_position.y+Deck.DECK+.25 and pos.y >= Coast.WATER_Y-PlayerController.SWIM_SUBMERGED-.25

func _boarding_clear(sender: int) -> bool:
	if carries(sender):
		return false
	var body := _bot_proxy(sender)
	if body != null:
		if reserved_by != sender or occupant != 0:
			return false
	else:
		body = _actor_for(sender) if sender == local_peer() else _rider_proxy(sender)
	var pos: Vector3 = body.global_position if body != null else world.net.players[sender].get("pos", Vector3.INF)
	if not can_board_from(pos) or (body != null and (body.get("is_jumping") == true or body.get("_is_falling_from_height") == true)):
		return false
	if pos.y > Coast.WATER_Y:
		var hit := _shore_hit(pos)
		if hit.is_empty() or absf(pos.y-hit.position.y) > .26:
			return false
	var base := Vector3(pos.x, maxf(Coast.WATER_Y, pos.y), pos.z)
	var ray := PhysicsRayQueryParameters3D.create(base+Vector3.UP*.7, to_global(_boarding_offset(pos))+Vector3.UP*.7, 1)
	ray.exclude = [get_rid(), body.get_rid()] if body is CollisionObject3D else [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _boarding_offset(pos: Vector3) -> Vector3:
	return Vector3(5.36 if to_local(pos).x > 0 else -5.36, Deck.DECK, Deck.GATE_Z)

func companion_seat() -> Vector3:
	return Vector3(-1.56, Deck.DECK, -12.8)

func find_exit_at(at: Vector3, heading_yaw := NAN) -> Dictionary:
	if velocity.length() > .55 or absf(yaw_rate) > .025:
		return {}
	var frame := Transform3D(Basis(Vector3.UP, rotation.y if is_nan(heading_yaw) else heading_yaw), at)
	for side in [1.0, -1.0]:
		var exit := _ladder_landing(frame, side)
		if not exit.is_empty():
			return exit
	return {}

func _ladder_landing(frame: Transform3D, side: float) -> Dictionary:
	for along in [0.0, -1.15, 1.15]:
		for gap in [1.94, 1.15, 2.62]:
			var point := frame * Vector3(side*(Deck.GATE_X+gap), 0, Deck.GATE_Z+along)
			var hit := _shore_hit(point)
			if hit.is_empty() or hit.normal.y < .8 or hit.position.y <= Coast.WATER_Y+.015 or hit.position.y > 2.15:
				continue
			var dry: Vector3 = hit.position + Vector3.UP*.08
			if _exit_clear(dry):
				return {"position": dry}
	return {}

func deck_contains(local: Vector3) -> bool:
	if destroyed or local.y < Deck.DECK-.08 or local.y > 16.0 or absf(local.x) > 6.2:
		return false
	for floor_box in deck.floors:
		if local.y >= floor_box.end.y-.08 and local.x >= floor_box.position.x and local.x <= floor_box.end.x \
				and local.z >= floor_box.position.z and local.z <= floor_box.end.z:
			return true
	return false

func is_sheltered(feet: Vector3) -> bool:
	return Deck.shelter(feet)

func on_bridge(peer_id: int) -> bool:
	if is_at_helm(peer_id):
		return true
	var feet := _actor_local_on_deck(peer_id)
	return absf(feet.y-Deck.BRIDGE) < .05 and Deck.shelter(feet)

static func rack_rod() -> Item:
	var rod: Item = Item.create("Caña de pescar", "tool_fishing", .6)
	rod.stack_separated = true
	return rod

func rod_available(slot: int) -> bool:
	return slot >= 0 and slot < RODS.size() and (rods_taken & (1 << slot)) == 0

func rod_in_reach(feet: Vector3) -> int:
	for slot in RODS.size():
		if rod_available(slot) and feet.distance_squared_to(deck.rod_racks[slot]) <= RACK_REACH * RACK_REACH:
			return slot
	return -1

func _give_local_rod(actor: PlayerController, rod: Item) -> bool:
	var shoulder := actor._find_free_back_slot()
	if not actor.receive_pickup_item(rod):
		return false
	# The inventory signal can move a long tool straight onto a shoulder.
	if actor.get_held_item() == null and actor._boat_standing:
		if shoulder >= 0 and actor.get_back_item_data(shoulder).get("type") == "tool_fishing":
			actor.use_back_item(shoulder)
		else:
			actor.equip_item_by_name(rod.item_name)
	actor.notice.emit(GameLang.t("Coges una caña de pescar.", "You take a fishing rod."))
	return true

func take_rod(sender: int, slot: int) -> bool:
	if not _authority() or not rod_available(slot) or not carries(sender) or not _peer_alive(sender) \
			or sleepers.has(sender) or not standing_offset(sender).is_finite() or rod_in_reach(_actor_local_on_deck(sender)) != slot:
		return false
	var rod := rack_rod()
	if sender == local_peer():
		if not _give_local_rod(world.player, rod):
			return false
	elif not _give_remote_supply(sender, rod):
		return false
	rods_taken |= 1 << slot
	_send_state()
	commit_provisions()
	return true

func glasses_available(slot: int) -> bool:
	return slot >= 0 and slot < TABLES.size() and (glasses_taken & (1 << slot)) == 0

func take_glasses(sender: int, slot: int, in_hand := false) -> bool:
	if not _authority() or not glasses_available(slot) or not carries(sender) or not _peer_alive(sender) \
			or sleepers.has(sender) or not standing_offset(sender).is_finite():
		return false
	var feet := _actor_local_on_deck(sender)
	var table: Vector3 = TABLES[slot]
	if absf(feet.y - (Deck.BRIDGE if slot == 0 else Deck.CABINS)) > .05 \
			or Vector2(feet.x-table.x, feet.z-table.z).length() > 2.5:
		return false
	# Check the level, authored hull, not the client-only rolling table.
	for box in deck.solids:
		if box.intersects_segment(feet + Vector3.UP*1.65, table + Vector3.UP*.12) != null:
			return false
	if sender == local_peer():
		if not world.player.receive_pickup_item(Optics.glasses(), in_hand):
			return false
	elif not _give_remote_supply(sender, Optics.glasses(), in_hand):
		return false
	glasses_taken |= 1 << slot
	_send_state()
	commit_provisions()
	return true

# Supplies move with the hull. Commit a single unit and its bit before the
# receipt, so even a disconnect before the reply restores the same inventory.
func _give_remote_supply(sender: int, item: Item, in_hand := false) -> bool:
	var bot := _bot_proxy(sender)
	if bot != null:
		var mgr = world.survivor_bot_mgr
		var items: Array = bot.get_meta("saved_inventory", [])
		if not mgr._bot_try_add_inventory_item(mgr.bots[sender], items, item.to_dict()):
			return false
		bot.set_meta("saved_inventory", items)
		return true
	return PlayerController.proxy_receive_pickup(_rider_proxy(sender), item, in_hand)

func use_rod_rack() -> bool:
	var slot := rod_in_reach(_actor_local_on_deck(local_peer()))
	if slot < 0:
		return false
	var actor: PlayerController = world.player
	if actor._interact_busy or actor._consumption_pending:
		return true
	if not actor.inventory.can_receive_stack(rack_rod()):
		actor.notice.emit(GameLang.t("No tienes espacio para la caña.", "No room for the fishing rod."))
	elif _authority():
		take_rod(local_peer(), slot)
	else:
		_request_rod(actor, slot)
	return true

func _request_rod(actor: PlayerController, slot: int) -> void:
	await _request_supply(actor, RODS[slot])

func use_glasses(slot: int, in_hand: bool, look := false) -> void:
	var actor: PlayerController = world.player
	if not glasses_available(slot) or actor._interact_busy or actor._consumption_pending:
		return
	var pair := Optics.glasses()
	var fits: bool = actor.can_take_pickup_in_hand(pair) if in_hand else actor.inventory.can_receive_stack(pair)
	if not fits:
		actor.notice.emit(GameLang.t("No tienes espacio para los prismáticos.", "No room for binoculars."))
		return
	var received := take_glasses(local_peer(), slot, in_hand) if _authority() else await _request_supply(actor, GLASSES[slot], in_hand)
	if received and look and is_instance_valid(actor) and actor.rowing_boat == self:
		actor.use_optics()

func _request_supply(actor: PlayerController, key: String, in_hand := false) -> bool:
	var ticket: int = world._begin_inventory_change()
	if ticket == 0:
		return false
	actor._interact_busy = true
	_remote_action("%s:%d" % [key, ticket] + (":hands" if in_hand else ""))
	var accepted: bool = await world._finish_inventory_change(ticket)
	if not is_instance_valid(actor):
		return false
	actor._interact_busy = false
	if not accepted:
		actor.notice.emit(GameLang.t("El objeto ya no está a tu alcance.", "The item is no longer within reach."))
		return false
	if actor.is_dead:
		return false
	var received := _give_local_rod(actor, rack_rod()) if key in RODS else actor.receive_pickup_item(Optics.glasses(), in_hand)
	if received:
		commit_provisions()
	return received

func fishing_water_point(origin: Vector3, direction: Vector3) -> Vector3:
	var p := to_local(origin)
	var cast := (global_basis.inverse()*direction).slide(Vector3.UP).normalized()
	if absf(p.y-Deck.DECK) > .08 or is_sheltered(p):
		return Vector3.INF
	if not ((absf(p.x) > 4.7 and cast.x*signf(p.x) > .52) or (p.z < -14 and cast.z < -.6)):
		return Vector3.INF
	var water := to_global(p+cast*8)
	if Coast.pier_hull_blocked(water) or world.get_sea_depth_at(water) < .4:
		return Vector3.INF
	water.y = surface_height_at(water) if visual != null else Coast.WATER_Y
	return water

func deck_pace() -> Vector2:
	return Vector2(GameConst.CHARACTER_WALK_SPEED, GameConst.CHARACTER_RUN_SPEED)

func _galley_pan() -> Vector3:
	return deck.galley

func _at_station(peer_id: int, action: String) -> bool:
	# Any sailor can cook, not only whoever holds the skipper's berth.
	if action != "galley" or sleepers.has(peer_id) or not standing_offset(peer_id).is_finite():
		return false
	var feet := _actor_local_on_deck(peer_id)
	return absf(feet.y-Deck.CABINS) < .05 and Vector2(feet.x-deck.galley.x, feet.z-deck.galley.z).length() < GALLEY_REACH

func _station_refusal(_action: String) -> String:
	return GameLang.t("La cocina está junto a los camarotes, a estribor.", "The galley is by the cabins, on the starboard side.")

func _walk_target_valid(_feet: Vector3, target: Vector2) -> bool:
	return absf(target.x) < 6.2 and absf(target.y) < 18

func step_on_deck(feet: Vector3, target: Vector2) -> Vector3:
	return deck.walk(feet, target)

func _valid_saved_offset(offset: Vector3) -> bool:
	return deck.supported(offset)

func _standing_sync_offset(actor: Node, off: Vector3) -> Vector3:
	if actor != null and actor.get("_boat_standing") == true and not actor.is_puppet:
		var local: Vector2 = actor._boat_local_offset
		return Vector3(local.x, actor._boat_local_height, local.y)
	return super(actor, off)

func deck_camera_position(eye: Vector3, desired: Vector3) -> Vector3:
	return deck.camera_position(eye, desired)

func helm_chase_camera(yaw: float, pitch: float, zoom: float) -> Transform3D:
	# Frame the extra length of the tow as the line pays out, not the sideways
	# motion of the skiff. Keep the same zoom control and a stable horizon.
	var trail := 0.0
	if is_towing():
		trail = clampf(-to_local(towed_boat.global_position).z - hull_contact_half_length(), 0, TOW_BREAK_DISTANCE)
	var pivot := to_global(Vector3(0, 6.4 - trail*.15, -trail*.65))
	var distance := 23.0 + 1.33*zoom + trail*.5
	var elevation := clampf(-pitch+.19, .20, 1.42)
	var boom := Vector3(0, sin(elevation), cos(elevation)).rotated(Vector3.UP, yaw)
	var eye := pivot + global_basis*boom*distance
	var ray := PhysicsRayQueryParameters3D.create(pivot, eye, 1)
	ray.exclude = [get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if not hit.is_empty():
		eye = hit.position.move_toward(pivot, .25)
	return Transform3D(Basis.IDENTITY, eye).looking_at(pivot)

func _bunk_center(bunk: int) -> Vector3:
	return Vector3(3.44 if bunk == 0 else -3.44, Deck.CABINS+.85, 7.72)

func _bunk_aisle_position(bunk: int) -> Vector3:
	return Vector3(2.12 if bunk == 0 else -2.12, Deck.CABINS, 7.72)

func sleep_on_deck(peer_id: int) -> bool:
	if not _authority() or not carries(peer_id) or sleepers.has(peer_id) or _station_peer == peer_id:
		return false
	# The server already knows the level as well as X/Z. Never accept a bed
	# number, position or floor from the requesting client.
	var feet := Deck.HELM if is_at_helm(peer_id) else _actor_local_on_deck(peer_id)
	if not deck.supported(feet):
		return false
	_set_sleeper(peer_id, {"bunk": -1, "seconds": 0.0, "feet": feet})
	return true

func sleep_block_reason(peer_id: int) -> String:
	var feet := _actor_local_on_deck(peer_id)
	if not standing_offset(peer_id).is_finite() or absf(feet.y-Deck.CABINS) > .05 or absf(feet.x) < 1.4 or feet.z < 5.7:
		return GameLang.t("Entra en un camarote y acércate a la cama.", "Walk into a cabin and approach the bed.")
	if _nearest_free_bunk(feet) < 0:
		return GameLang.t("Acércate a una cama libre.", "Move next to an empty bed.")
	return ""

func _seat_origin(seat: int) -> Vector3:
	var id := occupant if seat < 0 else int(crew[seat])
	if sleepers.has(id):
		if sleepers[id].has("feet"):
			return sleepers[id].feet
		var p := _bunk_center(int(sleepers[id].bunk))
		return p + Vector3(.46*signf(p.x), .025, .06)
	return Deck.HELM

func rider_pose(actor: Node) -> Dictionary:
	var id := occupant if actor == passenger else int(crew_actors.find_key(actor))
	if sleepers.has(id):
		var seat := -1 if id == occupant else crew.find(id)
		var p := _seat_origin(seat)
		if sleepers[id].has("feet"):
			if not _rest_poses.has(seat) or _rest_poses[seat].at != p:
				_rest_poses[seat] = deck.rest_pose(p)
			return _rest_poses[seat]
		return {"bunk": true, "seat": Transform3D(Basis.IDENTITY, p),
			"bunk_eye": Vector3(signf(p.x)*1.64, 7.88, 6.15),
			"bunk_focus": Vector3(signf(p.x)*3.4, 6.75, 7.85)}
	return _wheel_pose(Deck.HELM, Deck.WHEEL, .456) if id == occupant else {}

func _wheel_free() -> bool:
	# An offline body retains its berth, not exclusive control of the wheel.
	# Only the authority can distinguish it from a connected skipper.
	if not _authority():
		return _remote_wheel_free
	return not is_at_helm(occupant) or not _peer_alive(occupant)

func _wheel_action(sender: int, action: String) -> void:
	if is_at_helm(sender):
		if action in ["stand", "leave_helm"] and _rate_ok(sender):
			occupant_standing = true
			_stand_offset = Deck.HELM
			_axis = Vector2.ZERO
			_send_state()
		return
	if action == "leave_helm" or not _wheel_free() or _actor_local_on_deck(sender).distance_to(Deck.HELM) > 1.2:
		return
	var actor := _actor_for(sender)
	if actor != null and not actor.is_puppet and not actor.prepare_to_row():
		return
	if occupant == 0:
		_swap_helm(sender)
	elif _rate_ok(sender):
		if occupant == sender:
			occupant_standing = false
			_stand_offset = Vector3.ZERO
			_axis = Vector2.ZERO
			_send_state()
		else:
			# The relieved skipper stays on the same tread or in the same bunk.
			if not sleepers.has(occupant):
				crew_offsets[occupant] = _stand_offset if occupant_standing else Deck.HELM+Vector3.RIGHT*1.35
			_exchange_helm(crew.find(sender))

func _abandon_ship(exits: Array[Vector3]) -> void:
	cabin_lights = false
	bridge_lights = false
	super(exits)

func request_action(sender: int, action: String) -> void:
	if destroyed or not _authority() or not _peer_alive(sender):
		return
	var key := action.get_slice(":", 0)
	if key in RODS or key in GLASSES:
		var ticket := action.get_slice(":", 1).to_int()
		if ticket > 0 and sender != local_peer() and can_sync_to(sender):
			var in_hand := action.get_slice_count(":") == 3 and action.get_slice(":", 2) == "hands"
			var accepted := take_rod(sender, RODS.find(key)) if key in RODS else take_glasses(sender, GLASSES.find(key), in_hand)
			world.net.pickup_claim_result.rpc_id(sender, boat_id + ":" + key, accepted, ticket)
		return
	if action == "enter":
		if _boarding_clear(sender):
			super(sender, action)
		return
	if action == "tender":
		transfer_tender(sender)
		return
	if action.begins_with("galley:") and action.get_slice(":", 1).is_valid_int():
		_request_station(sender, action)
		return
	if not carries(sender):
		return
	if action == "wake":
		if _rate_ok(sender):
			wake_up(sender)
		return
	if sleepers.has(sender):
		return
	match action:
		"stand", "leave_helm", "take_helm":
			_wheel_action(sender, action)
		"tow_attach", "tow_release":
			if occupant in [0, sender] and _rate_ok(sender):
				if action == "tow_attach":
					tow_boat(_nearby_tender())
				else:
					release_tow()
		"anchor_up", "anchor_down":
			if is_at_helm(sender) and velocity.length() <= .55 and _rate_ok(sender):
				anchored = action == "anchor_down"
				_axis = Vector2.ZERO
				_send_state()
		"lights_on", "lights_off", "bridge_on", "bridge_off":
			var bridge := action.begins_with("bridge_")
			var on := action.ends_with("_on")
			if bridge and not on_bridge(sender):
				return
			if on != (bridge_lights if bridge else cabin_lights) and _rate_ok(sender):
				if bridge:
					bridge_lights = on
				else:
					cabin_lights = on
				_send_state()
				world._save_world_change_silent()
		"cabin":
			if _rate_ok(sender):
				sleep_in_cabin(sender)
		"deck_sleep":
			if _rate_ok(sender):
				sleep_on_deck(sender)
		"galley":
			use_galley(sender)
		"exit", "overboard":
			var feet := _actor_local_on_deck(sender)
			if not Deck.gate(feet) or not _rate_ok(sender):
				return
			if action == "overboard":
				_launch_from_deck(sender, feet, Vector3.RIGHT*signf(feet.x), true)
				return
			if velocity.length() > .55 or absf(yaw_rate) > .025:
				return
			var landing := _ladder_landing(global_transform, signf(feet.x))
			if landing.is_empty():
				return
			if sender == occupant:
				exit_position = landing.position
				_release_passenger()
				_send_state()
			else:
				_release_crew(sender, landing.position)

func request_exit() -> void:
	deck_command("exit")

func deck_command(action: String) -> void:
	var id := local_peer()
	if action == "galley":
		use_galley(id)
		return
	var feet := _actor_local_on_deck(id)
	var reason := ""
	match action:
		"tow_attach", "tow_release":
			if occupant not in [0, id]:
				reason = GameLang.t("El patrón controla el amarre.", "The skipper controls the line.")
			elif action == "tow_attach" and _nearby_tender() == null:
				reason = GameLang.t("Detén el barco y acerca un bote libre a popa.", "Stop and bring a free rowboat astern.")
		"tender":
			if velocity.length() > .5 or absf(yaw_rate) > .05:
				reason = GameLang.t("Detén el pesquero para pasar al bote.", "Stop the trawler before transferring.")
			elif carries(id) and not is_towing():
				reason = GameLang.t("Amarra un bote con Y.", "Attach a tender with Y.")
		"stand":
			if not is_at_helm(id) and feet.distance_to(Deck.HELM) > 1.2:
				reason = GameLang.t("Sube al puente y acércate a la rueda.", "Go up to the bridge and approach the wheel.")
			elif not is_at_helm(id) and not _wheel_free():
				reason = GameLang.t("El timón está ocupado.", "The helm is occupied.")
			else:
				action = "leave_helm" if is_at_helm(id) else "take_helm"
		"anchor_up", "anchor_down":
			if not is_at_helm(id):
				reason = GameLang.t("El ancla se gobierna desde el puente.", "Operate the anchor from the helm.")
			elif velocity.length() > .55:
				reason = GameLang.t("Detén el barco antes de fondear.", "Stop the ship before dropping anchor.")
		"cabin":
			reason = sleep_block_reason(id)
		"exit", "overboard":
			if not Deck.gate(feet):
				reason = GameLang.t("Ve a una de las escalerillas amarillas de popa.", "Go to either yellow ladder aft.")
			elif action == "exit":
				var landing := find_exit_position()
				if landing.is_empty():
					reason = GameLang.t("Arrima el barco al muelle y detén los motores.", "Come alongside the pier and stop.")
				elif to_local(landing.position).x * feet.x < 0:
					reason = GameLang.t("Usa la escalerilla del lado del muelle.", "Use the ladder facing the pier.")
	if not reason.is_empty():
		var actor := _actor_for(id)
		if actor != null:
			actor.notice.emit(reason)
		return
	if _authority():
		request_action(id, action)
	else:
		if action == "take_helm" and not world.player.prepare_to_row():
			return
		_remote_action(action)

func get_interaction_text(_actor = null) -> String:
	if reserved_by != 0:
		return GameLang.t("Gelliswick · reservado", "Gelliswick · reserved")
	if occupant != 0 and _crew_count() >= CREW_SEATS:
		return GameLang.t("Gelliswick · completo", "Gelliswick · full")
	return GameLang.t("Gelliswick · [F] subir a cubierta", "Gelliswick · [F] board via ladder")

func passenger_prompt() -> String:
	var id := local_peer()
	if sleepers.has(id):
		return GameLang.t("D: despertar", "D: wake up")
	# Use the last dry landing probed by the server, but stop advertising it
	# immediately if the hull has moved out of reach between snapshots.
	var side := signf(to_local(exit_position).x) if _can_exit and can_board_from(exit_position) else 0.0
	if is_at_helm(id):
		if side > 0:
			return GameLang.t("Salida: escalerilla de babor (izq.)", "Ashore: port ladder (left)")
		if side < 0:
			return GameLang.t("Salida: escalerilla de estribor (dcha.)", "Ashore: starboard ladder (right)")
		return GameLang.t("G: levar ancla para zarpar", "G: weigh anchor to depart") if anchored else \
			GameLang.t("Flechas: navegar · E: soltar la rueda", "Arrows: steer and throttle · E: leave helm")
	var feet := _actor_local_on_deck(id)
	if feet.distance_to(Deck.HELM) <= 1.2:
		if not _wheel_free():
			return GameLang.t("El timón está ocupado.", "The helm is occupied.")
		return GameLang.t("E: tomar el timón", "E: take helm")
	if can_sleep(id):
		return GameLang.t("B / F: dormir en la cama", "B / F: sleep in the bunk")
	if _at_station(id, "galley"):
		if _station_peer == id:
			return GameLang.t("Cocinando · No te alejes", "Cooking · Stay close")
		return GameLang.t("La cocina está ocupada", "The stove is in use") if _station_peer != 0 else \
			GameLang.t("C: cocinar pescado o carne", "C: cook fish or meat")
	if feet.y < Deck.DECK + .1 and feet.z < -12:
		var actor := _actor_for(id)
		if actor != null and actor._has_fishing_rod_in_hand():
			return GameLang.t("Mira al mar · F o clic para lanzar", "Face open water · F or click to cast")
		if rod_in_reach(feet) >= 0:
			return GameLang.t("F: coger caña de pescar", "F: take fishing rod")
		if rods_taken != 3:
			return GameLang.t("Cañas en los soportes de popa", "Fishing rods in the stern racks")
	if Deck.gate(feet):
		if side * feet.x > 0:
			return GameLang.t("F: bajar al muelle", "F: step onto pier")
		return GameLang.t("Espacio: saltar al agua · J: volver a subir", "Space: jump in · J: climb back aboard")
	if feet.y > Deck.BRIDGE+.1:
		return GameLang.t("Cubierta de observación · Baja por popa", "Observation deck · Stairs aft")
	if feet.z > 10.5:
		return GameLang.t("Castillo de proa · Escaleras a ambos lados", "Forecastle · Stairs on both sides")
	if feet.y > Deck.CABINS+.1:
		return GameLang.t("Puente · E junto a la rueda", "Bridge · E next to the wheel")
	if feet.y > Deck.DECK+.1:
		return GameLang.t("Cocina a estribor · Camarotes · Escalera al puente", "Galley to starboard · Cabins · Stairs to bridge")
	if is_sheltered(feet):
		return GameLang.t("Sala de máquinas · Salida a popa", "Engine room · Exit aft")
	return GameLang.t("Máquinas: puerta central · Puente: dos escaleras", "Engine room: middle door · Bridge: two flights up")

func sailing_status() -> Dictionary:
	var controls := PackedStringArray()
	var id := local_peer()
	if is_at_helm(id):
		controls.append(GameLang.t("↑ / ↓  Avante / atrás    ← / →  Girar", "↑ / ↓  Ahead / astern    ← / →  Turn"))
		controls.append(GameLang.t("G  Levar ancla    E  Soltar timón", "G  Weigh anchor    E  Leave helm") if anchored else \
			GameLang.t("G  Fondear en parado    E  Soltar timón", "G  Anchor when stopped    E  Leave helm"))
	elif not is_sleeping_aboard(id):
		controls.append(GameLang.t("Flechas  Caminar (Mayús: correr)    E  Timón", "Arrows  Walk (Shift: run)    E  Helm"))
		controls.append(GameLang.t("D  Dormir aquí    B / F  Cama", "D  Sleep here    B / F  Bunk"))
		var level := _actor_local_on_deck(id).y
		if level < Deck.DECK + .1:
			controls.append(GameLang.t("Popa: F  Coger caña / pescar    H  Guardar", "Stern: F  Take rod / fish    H  Stow"))
		elif absf(level - Deck.CABINS) < .1 and _actor_local_on_deck(id).z > -4.2:
			controls.append(GameLang.t("Cocina: C  Cocinar pescado o carne", "Galley: C  Cook fish or meat"))
	if not controls.is_empty():
		if occupant in [0,id]:
			controls.append(GameLang.t("Y  Soltar bote    Mayús+J  Saltar al bote", "Y  Release tender    Shift+J  Board tender")
				if is_towing() else GameLang.t("Y  Amarrar bote cercano", "Y  Attach nearby rowboat"))
		elif is_towing():
			controls.append(GameLang.t("Mayús+J  Saltar al bote", "Shift+J  Board tender"))
		if on_bridge(id):
			controls.append(GameLang.t("L  Apagar luces del puente", "L  Switch bridge lights off") if bridge_lights else \
				GameLang.t("L  Encender luces del puente", "L  Switch bridge lights on"))
		controls.append(GameLang.t("Clic central  Vista    Mayús+L  Camarotes", "Middle click  View    Shift+L  Cabins"))
	return {"motor": true, "speed": velocity.length(), "heading": heading_degrees(),
		"depth": world.get_sea_depth_at(global_position), "anchored": anchored,
		"astern": velocity.dot(global_basis.z) < -.08, "advice": passenger_prompt(), "deck_controls": controls}

func can_sync_to(id: int) -> bool:
	var peers = world.net.get("fishing_boat_peers")
	return peers is Dictionary and peers.has(id)

func commit_provisions() -> void:
	if _authority():
		world._save_world_change_silent()
	else:
		world._sync_local_player_inventory()

func _snapshot() -> Dictionary:
	var state := super()
	state["fishing"] = {"anchor": anchored, "lights": cabin_lights, "bridge_lights": bridge_lights, "free_helm": _wheel_free(),
		"walkers": crew_offsets.duplicate(), "bunks": sleepers.duplicate(true), "rods_taken": rods_taken,
		"glasses_taken": glasses_taken, "tow": towed_boat_id}
	if not _water_exit.is_empty():
		state.fishing["water_exit"] = _water_exit
	if _station_peer != 0:
		state.fishing["galley"] = {"cook": _station_peer, "seconds": _station_timer.time_left, "fish": _pan_fish}
	return state

func apply_network_state(state: Dictionary) -> void:
	if _authority() or int(state.get("seq",-1)) <= _last_sequence or state.get("boat_id") != boat_id:
		return
	var ship: Dictionary = state.get("fishing", {})
	var id := local_peer()
	var aboard := carries(id)
	if _last_sequence < 0 or global_position.distance_to(state.pos) > 30:
		global_position = state.pos
		rotation.y = state.yaw
	anchored = bool(ship.get("anchor",true))
	cabin_lights = bool(ship.get("lights",true))
	bridge_lights = bool(ship.get("bridge_lights",cabin_lights))
	rods_taken = int(ship.get("rods_taken", 0))
	glasses_taken = int(ship.get("glasses_taken", 0))
	_remote_wheel_free = bool(ship.get("free_helm", true))
	crew_offsets = ship.get("walkers", {})
	sleepers = ship.get("bunks", {})
	super(state)
	_apply_tow(str(ship.get("tow", "")))
	if aboard and not carries(id) and ship.has("water_exit"):
		_launch_local_sailor(ship.water_exit)
	var stove: Dictionary = ship.get("galley", {})
	_pan_fish = bool(stove.get("fish", false))
	_show_station("" if stove.is_empty() else "galley", float(stove.get("seconds", 0.0)), int(stove.get("cook", 0)))
	# A lost corner packet can put prediction on the wrong side of a doorway.
	var feet := standing_offset(id)
	var actor := _actor_for(id)
	if aboard and feet.is_finite() and actor != null and actor._boat_standing and not _passed_by(feet):
		_reported.clear()
		actor._boat_local_offset = Vector2(feet.x, feet.z)
		actor._boat_local_height = feet.y

func save_state() -> Dictionary:
	var state := super()
	state["anchored"] = anchored
	state["cabin_lights"] = cabin_lights
	state["bridge_lights"] = bridge_lights
	state["rods_taken"] = rods_taken
	state["glasses_taken"] = glasses_taken
	state["tow"] = towed_boat_id
	if not _dedicated() and carries(local_peer()):
		state["local_berth"] = rider_save_state(local_peer())
	return state

func restore_state(state: Dictionary, actor: Node3D = null) -> void:
	if not _authority() or state.is_empty():
		return
	super(state)
	rods_taken = int(state.get("rods_taken", 0))
	glasses_taken = int(state.get("glasses_taken", 0))
	if destroyed:
		return
	anchored = bool(state.get("anchored", true))
	cabin_lights = bool(state.get("cabin_lights", true))
	bridge_lights = bool(state.get("bridge_lights",cabin_lights))
	_restore_tow(str(state.get("tow", TENDER_ID)))
	if actor != null and not actor.is_dead and restore_rider(local_peer(), state.get("local_berth", {})):
		companion_id = str(state.get("wolf", ""))
		_sync_passenger()
		_sync_crew()
