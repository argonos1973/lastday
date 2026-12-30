@abstract
extends "res://scripts/Sailboat.gd"
## Common authority for walkable ships. The hull supplies floors, berths,
## entrances and propulsion; none of these interactions need a rendered player.
const BUNKS := 2
const OVERBOARD_SPEED := 3.0
const GALLEY_SECONDS := 10.0
const GALLEY_REACH := 1.5
const TOW_ROPE_LENGTH := 9.0
const TOW_ATTACH_DISTANCE := 12.0
const TOW_BREAK_DISTANCE := 22.0
var towed_boat: Node3D
var towed_boat_id := ""
var _last_tender_id := ""
var _pending_tow_id := ""
var _tow_rope: MeshInstance3D
var anchored := false
var sleepers: Dictionary = {} # peer -> {bunk, seconds}; a deck sleeper has bunk -1 and local feet
var _local_bunk := false
var _walk_time: Dictionary = {}
var _reported: PackedVector3Array = []
var _strides: Dictionary = {} # remote walker -> {to, rate, at}
var _water_exit: Dictionary = {}
var _station_timer: Timer
var _station_peer := 0
var _station_slot := -1
var _station_food: Item
var _station_action := ""
var _station_close_up := false
var _pending_station := ""
var _station_remaining := 0.0
var _pan_fish := false
var _galley_heat: MeshInstance3D
var _fish_prop: Node3D

@abstract func deck_command(action: String) -> void
@abstract func sleep_block_reason(peer_id: int) -> String
@abstract func _boarding_clear(sender: int) -> bool
@abstract func _bunk_aisle_position(bunk: int) -> Vector3
@abstract func _bunk_center(bunk: int) -> Vector3
@abstract func _at_station(peer_id: int, action: String) -> bool
## Centre of the pan, in hull coordinates.
@abstract func _galley_pan() -> Vector3
@abstract func _tow_point_world() -> Vector3
@abstract func _tow_ship_attachment_world() -> Vector3
@abstract func tender_abeam_position() -> Vector3

func _ready() -> void:
	super()
	_station_timer = Timer.new()
	_station_timer.one_shot = true
	_station_timer.timeout.connect(_finish_station)
	add_child(_station_timer)
	if visual == null:
		return
	_tow_rope = _make_rope_mesh("TowRope")
	_galley_heat = visual.find_child("GalleyHeat", true, false)
	_galley_heat.hide()
	_fish_prop = load("res://assets/models/props/fish.glb").instantiate()
	_fish_prop.scale *= GameConst.CATCH_LENGTH / GameConst.FISH_PROP_LENGTH
	_fish_prop.hide()
	visual.add_child(_fish_prop)
	for part: MeshInstance3D in _fish_prop.find_children("*", "MeshInstance3D", true, false):
		part.layers = 1 << 17
		part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		part.visibility_range_end = 55.0

func interact(actor: Node) -> void:
	# A jump can start while the server still sees the last grounded pose.
	# Check locally before sending; the authority checks again on receipt.
	if _authority() or _boarding_clear(local_peer()):
		super(actor)

func request_toggle_stand() -> void:
	deck_command("stand")

func is_at_helm(peer_id: int) -> bool:
	return occupant != 0 and occupant == peer_id and not occupant_standing and not sleepers.has(peer_id)

func compass_heading() -> float:
	# The bow is +Z, whereas north in SeaWind and on the map is -Z.
	return atan2(global_basis.z.x, -global_basis.z.z)

func heading_degrees() -> int:
	return posmod(roundi(rad_to_deg(compass_heading())), 360)

func _wheel_pose(feet: Vector3, wheel: Vector3, radius: float) -> Dictionary:
	var pose := {"seat": Transform3D(Basis.IDENTITY, feet), "standing_helm": true,
		"helm": true, "t": 0.0, "clip": "StandingHelm"}
	for hand: String in ["left", "right"]:
		var side := 1.0 if hand == "left" else -1.0
		# Regrip the upper rim rather than dragging a hand under the wheel.
		var angle := side * .45 + clampf(-rudder * 2.6, -.35, .35)
		var radial := Vector3(side * cos(angle), side * sin(angle), 0)
		pose[hand] = wheel + radius * radial
		pose[hand+"_axis"] = Vector3(-radial.y,radial.x,0)
		pose[hand+"_palm"] = -radial
		pose[hand+"_foot"] = feet + Vector3.RIGHT * side * .22
	return pose

func _walk_target_valid(_feet: Vector3, target: Vector2) -> bool:
	return boat_local_walkable(target)

## Walking and running speed on deck. A yacht has no room to run.
func deck_pace() -> Vector2:
	return Vector2.ONE * PlayerController.BOAT_WALK_SPEED

func can_run_on_deck() -> bool:
	# Compare the two components, not a float32 component against the
	# float64 walking constant: a rounded 1.6 would enable sprint on Aurora.
	var pace := deck_pace()
	return pace.y > pace.x

func _local_running() -> bool:
	var actor := _actor_for(local_peer())
	return can_run_on_deck() and actor != null and actor.is_moving and actor._boat_standing

func _report_interval() -> float:
	# At a run, ten packets a second would cut the corners of a doorway.
	return .05 if _local_running() else super()

func _local_rider_input(peer_id: int) -> Vector2:
	var input := super(peer_id)
	var actor := _actor_for(peer_id)
	if _authority() or actor == null or not actor._boat_standing or not can_run_on_deck():
		return input
	_reported.append(Vector3(input.x, actor._boat_local_height, input.y))
	if _reported.size() > 20:
		_reported.remove_at(0)
	return input

## The server trails a runner by the round trip. Its answer is only wrong when
## it lies away from every step reported during the last second.
func _passed_by(feet: Vector3) -> bool:
	for step in _reported:
		if step.distance_squared_to(feet) < 1.65*1.65:
			return true
	return _reported.is_empty()

func _standing_sync_offset(actor: Node, off: Vector3) -> Vector3:
	if actor != null and actor.is_puppet and _strides.has(actor):
		return _strides[actor].at
	return super(actor, off)

func _process(delta: float) -> void:
	_glide_walkers(delta)
	super(delta)
	_sync_sleepers()
	_update_tow_rope()

func _exit_tree() -> void:
	_clear_tow()
	super()

func _abandon_ship(exits: Array[Vector3]) -> void:
	anchored = false
	_water_exit.clear()
	_finish_station(true)
	var tender := towed_boat
	_clear_tow()
	if is_instance_valid(tender):
		tender._send_state()
	super(exits)
	sleepers.clear()
	_local_bunk = false

# Snapshots place a crewmate ten times a second. Cover each stride at an even
# speed instead of jumping from one accepted footprint to the next.
func _glide_walkers(delta: float) -> void:
	if _strides.is_empty() and crew_actors.is_empty() and (passenger == null or not passenger.is_puppet):
		return
	for actor in _strides.keys():
		if not is_instance_valid(actor) or actor.rowing_boat != self or not actor._boat_standing:
			_strides.erase(actor)
	for actor: Node3D in [passenger] + crew_actors.values():
		if not is_instance_valid(actor) or not actor.is_puppet or not actor._boat_standing:
			continue
		var id := occupant if actor == passenger else int(crew_actors.find_key(actor))
		var feet := standing_offset(id)
		if not feet.is_finite():
			continue
		var stride: Dictionary = _strides.get_or_add(actor, {"to": feet, "rate": 0.0, "at": feet})
		if stride.to != feet:
			var gap: float = stride.at.distance_to(feet)
			stride.to = feet
			stride.rate = gap / .11
			if gap > 3.0:
				stride.at = feet
		stride.at = stride.at.move_toward(feet, float(stride.rate) * delta)

func accept_input(sender: int, axis: Vector2) -> void:
	if not _authority() or not carries(sender) or sleepers.has(sender) or not axis.is_finite():
		return
	var feet := standing_offset(sender)
	if not feet.is_finite():
		if sender == occupant and not anchored and absf(axis.x) <= 1.0 and absf(axis.y) <= 1.0:
			super(sender, axis)
		return
	if not _walk_target_valid(feet, axis):
		return
	var current := Vector2(feet.x, feet.z)
	var target := axis
	# Packets contain absolute X/Z, never a floor, a jump or a helm
	# axis. Budget by berth and elapsed time, not by number of packets.
	var remote := _networked() and sender != local_peer() and _bot_proxy(sender) == null
	var seat := crew.find(sender)
	var now := Time.get_ticks_msec() * .001
	var rate := deck_pace().y * 1.35
	var credit := clampf((now - float(_walk_time.get(seat, now - .3))) * rate, 0.0, rate * .28)
	if remote:
		target = current.move_toward(target, credit)
	var offset := step_on_deck(feet, target)
	if remote:
		var spent := current.distance_to(Vector2(offset.x,offset.z))
		_walk_time[seat] = now - maxf(0.0, credit - spent) / rate
	if sender == occupant:
		_stand_offset = offset
	else:
		crew_offsets[sender] = offset

func _actor_local_on_deck(peer_id: int) -> Vector3:
	if _authority() and peer_id != local_peer() and (_networked() or _bot_proxy(peer_id) != null):
		return standing_offset(peer_id)
	var actor := _actor_for(peer_id)
	return to_local(actor.global_position) if actor != null else Vector3.INF

func free_bunk() -> int:
	for i in BUNKS:
		if not _bunk_taken(i):
			return i
	return -1

func _bunk_taken(bunk: int) -> bool:
	for sleeper in sleepers.values():
		if sleeper is Dictionary and int(sleeper.get("bunk", -1)) == bunk:
			return true
	return false

func _nearest_free_bunk(local: Vector3, max_distance := 1.45) -> int:
	var best := -1
	var best_distance := max_distance
	for i in BUNKS:
		var center := _bunk_center(i)
		if absf(center.y-local.y) > 1.25 or _bunk_taken(i):
			continue
		var flat := Vector2(local.x-center.x, local.z-center.z).length()
		if flat < best_distance:
			best_distance = flat
			best = i
	return best

func can_sleep(peer_id: int) -> bool:
	return sleep_block_reason(peer_id).is_empty()

func sleep_in_cabin(peer_id: int) -> bool:
	if not _authority():
		return false
	if sleepers.has(peer_id):
		return true
	if not can_sleep(peer_id):
		return false
	var bunk := _nearest_free_bunk(_actor_local_on_deck(peer_id))
	if bunk < 0:
		return false
	_set_sleeper(peer_id, {"bunk": bunk, "seconds": 0.0})
	return true

func _set_sleeper(peer_id: int, sleeper: Dictionary) -> void:
	sleepers[peer_id] = sleeper
	if peer_id == occupant:
		occupant_standing = false
		_axis = Vector2.ZERO
	else:
		crew_offsets.erase(peer_id)
	_send_state()

func wake_up(peer_id: int) -> bool:
	if not sleepers.has(peer_id):
		return false
	var rest: Dictionary = sleepers[peer_id]
	var feet: Vector3 = rest.feet if rest.has("feet") else _bunk_aisle_position(int(rest.bunk))
	sleepers.erase(peer_id)
	if peer_id == occupant:
		occupant_standing = true
		_stand_offset = feet
	elif has_crew(peer_id):
		crew_offsets[peer_id] = feet
	_send_state()
	return true

func is_sleeping_aboard(peer_id: int) -> bool:
	return sleepers.has(peer_id)

func _tick_sleepers(delta: float) -> void:
	for peer_id in sleepers.keys():
		if not carries(int(peer_id)):
			wake_up(int(peer_id))
			continue
		sleepers[peer_id].seconds += delta

func _sync_sleepers() -> void:
	var actor = world.get("player")
	if not is_instance_valid(actor) or not actor.has_method("start_sleep"):
		return
	# Boat snapshots may overtake the reliable inventory restore. Default
	# full rest must not wake a reclaimed sleeper before their stats arrive.
	if restored_riders.has(local_peer()) and world.get("_restored_player_id") != local_peer():
		_local_bunk = false
		return
	var in_bunk := carries(local_peer()) and sleepers.has(local_peer())
	if in_bunk != _local_bunk:
		_local_bunk = in_bunk
		if in_bunk:
			var bed := int(sleepers[local_peer()].bunk) >= 0
			if actor.is_sleeping and actor.is_sleeping_on_bed != bed:
				actor.stop_sleep()
			actor.start_sleep(actor.global_position, bed)
			if actor.is_sleeping and actor.has_signal("notice"):
				actor.notice.emit(GameLang.t("Durmiendo en la litera... pulsa D para despertar.", "Sleeping in the bunk... press D to wake up.") if bed else
					GameLang.t("Durmiendo en el suelo... pulsa D para despertar.", "Sleeping on the deck... press D to wake up."))
		elif actor.is_sleeping:
			actor.stop_sleep()
	elif in_bunk and not actor.is_sleeping:
		deck_command("wake")

func rider_save_state(peer_id: int) -> Dictionary:
	var saved := super(peer_id)
	if not saved.is_empty() and sleepers.has(peer_id):
		saved["bunk"] = int(sleepers[peer_id].bunk)
		saved["sleep_seconds"] = float(sleepers[peer_id].get("seconds", 0.0))
		if sleepers[peer_id].has("feet"):
			var feet: Vector3 = sleepers[peer_id].feet
			saved["deck_rest"] = [feet.x, feet.y, feet.z]
	return saved

func restore_rider(peer_id: int, saved: Dictionary) -> bool:
	var bunk := int(saved.get("bunk", -1))
	var floor_rest := saved.has("deck_rest")
	if bunk < -1 or bunk >= BUNKS or ((floor_rest or bunk >= 0) and bool(saved.get("standing", false))):
		return false
	var feet := _saved_vector(saved.get("deck_rest"))
	if floor_rest and (bunk >= 0 or not has_method("sleep_on_deck") or not _valid_saved_offset(feet)):
		return false
	if bunk >= 0:
		for id in sleepers:
			if id != peer_id and int(sleepers[id].bunk) == bunk:
				return false
	if not super(peer_id, saved):
		return false
	if bunk >= 0 or floor_rest:
		sleepers[peer_id] = {"bunk": bunk, "seconds": maxf(0.0, float(saved.get("sleep_seconds", 0.0)))}
		if floor_rest:
			sleepers[peer_id]["feet"] = feet
		_sync_authoritative_position()
	return true

func rebind_rider(previous: int, peer_id: int) -> void:
	if not _authority() or previous == peer_id or not carries(previous):
		return
	if sleepers.has(previous):
		sleepers[peer_id] = sleepers[previous]
		sleepers.erase(previous)
	super(previous, peer_id)

#region Galley
func use_galley(peer_id: int) -> bool:
	return _use_station(peer_id, "galley")

func station_target() -> Vector3:
	return _galley_pan() if _station_action == "galley" and _station_peer == local_peer() else Vector3.INF

func release_station_view() -> void:
	_station_close_up = false

## Eye and focus of the close-up, in hull coordinates.
func _station_view() -> PackedVector3Array:
	var pan := _galley_pan()
	return PackedVector3Array([pan + Vector3(.59, .91, -.30), pan + Vector3(-.045, .04, .045)])

func frame_station(camera: Camera3D) -> bool:
	if visual == null or not _station_close_up or _station_peer != local_peer():
		return false
	var shot := _station_view()
	if shot.is_empty():
		return false
	camera.global_position = visual.to_global(shot[0])
	camera.look_at(visual.to_global(shot[1]), visual.global_basis.y)
	return true

func _cooked_food(ingredient: Item) -> Item:
	if ingredient == null or ingredient.item_type != "food" or ingredient.quantity < 1 or ingredient.spoil_state() == 2:
		return null
	var row: Array
	match ingredient.item_name:
		"Pez crudo", "Pez ensartado":
			row = GameConst.COOKED_FISH
		"Carne ensartada", "Carne cruda":
			row = GameConst.COOKED_MEAT.get(str(ingredient.get_meta("species", "")), GameConst.COOKED_MEAT[""])
		_:
			if not ingredient.item_name.begins_with("Carne cruda de "):
				return null
			row = GameConst.COOKED_MEAT.get(ingredient.item_name.trim_prefix("Carne cruda de "), [])
			if row.is_empty():
				return null
	return Item.create(str(row[0]), "food", float(row[2]), 1, float(row[1]))

func _choose_ingredient(actor: Node) -> Item:
	var held: Item = actor.get_held_item()
	if _cooked_food(held) != null:
		return held
	var choice: Item
	for food: Item in actor.inventory.items:
		if _cooked_food(food) == null:
			continue
		if food.item_name == "Pez crudo":
			return food
		if choice == null:
			choice = food
	return choice

func _proxy_ingredient(peer_id: int, slot: int) -> Item:
	var proxy := _rider_proxy(peer_id)
	if not is_instance_valid(proxy) or proxy.get_meta("reconnecting", false):
		return null
	var bag: Array = proxy.get_meta("saved_inventory", [])
	if slot < 0 or slot >= bag.size() or not bag[slot] is Dictionary or bag[slot].get("type") != "food":
		return null
	return Item.from_dict(bag[slot])

## The lit stove warms its own room while a meal is on it. Decks overlap, so
## neither the engine room below nor the bridge above shares that heat.
func galley_heat_at(world_pos: Vector3) -> float:
	if _station_action != "galley":
		return 0.0
	var local := to_local(world_pos)
	var pan := _galley_pan()
	if not is_sheltered(local) or absf(pan.y - local.y) > 2.1:
		return 0.0
	return clampf(1.0 - Vector2(local.x - pan.x, local.z - pan.z).length() / 3.2, 0.0, 1.0)

@abstract func is_sheltered(local_pos: Vector3) -> bool

func _station_label(_action: String) -> String:
	return GameLang.t("Cocinando", "Cooking")

func _station_seconds(_action: String) -> float:
	return GALLEY_SECONDS

func _station_refusal(_action: String) -> String:
	return GameLang.t("Acércate a la cocina del camarote.", "Approach the cabin galley.")

## What a station other than the pan would produce now, or nothing and why.
func _station_supply(_action: String, _actor: Node3D) -> Item:
	return null

func _station_yield(action: String) -> Item:
	if action != "galley":
		return null
	var raw := _station_food if _station_peer == local_peer() else _proxy_ingredient(_station_peer, _station_slot)
	if raw != null and raw.item_name == _station_food.item_name and raw.get_meta("species", "") == _station_food.get_meta("species", ""):
		return _cooked_food(raw)
	return null

func _use_station(peer_id: int, action: String, slot := -1) -> bool:
	var local := peer_id == local_peer()
	var actor := _actor_for(peer_id) if local else null
	# Only the authority has a complete peer/heartbeat table. Clients can
	# already be aboard before their own player entry has been replicated.
	if not _pending_station.is_empty() or (_authority() and not _peer_alive(peer_id)):
		return false
	if local and (actor == null or actor.is_sleeping or actor.is_dead or actor._is_fishing or actor._consumption_pending):
		return false
	if not _station_action.is_empty():
		if actor != null and _station_peer != peer_id:
			actor.notice.emit(GameLang.t("La cocina está ocupada.", "The stove is in use."))
		return false
	if not _at_station(peer_id, action):
		if actor != null:
			actor.notice.emit(_station_refusal(action))
		return false
	var food: Item
	var product: Item
	if action == "galley":
		food = _choose_ingredient(actor) if local else _proxy_ingredient(peer_id, slot)
		product = _cooked_food(food)
		if product == null and actor != null:
			actor.notice.emit(GameLang.t("Necesitas pescado o carne sin cocinar y sin pudrir.", "You need unspoiled raw fish or meat."))
	else:
		product = _station_supply(action, actor)
	if product == null:
		return false
	if local:
		if not actor.inventory.can_receive_food(product, food):
			actor.notice.emit(GameLang.t("Haz sitio en el inventario.", "Make room in your inventory."))
			return false
		if not _authority():
			# The reliable inventory snapshot precedes this request. The client
			# identifies a slot, never a recipe, a reward or a duration.
			_pending_station = action
			_station_food = food
			world._sync_local_player_inventory()
			_remote_action("galley:%d" % actor.inventory.items.find(food) if food != null else action)
			return true
	_station_food = food
	_station_slot = slot
	_pan_fish = action == "galley" and product.item_name == GameConst.COOKED_FISH[0]
	_station_timer.start(_station_seconds(action))
	_show_station(action, _station_timer.time_left, peer_id)
	_send_state()
	return true

func _show_station(action: String, seconds: float, peer_id := 0) -> void:
	_station_remaining = seconds
	if _station_action == action and _station_peer == peer_id:
		return
	var mine := local_peer() in [_station_peer, peer_id]
	_station_action = action
	_station_peer = peer_id
	_station_close_up = peer_id == local_peer()
	if mine and is_instance_valid(world.get("hud")):
		if action.is_empty():
			world.hud.hide_countdown()
		else:
			world.hud.show_countdown(_station_label(action), seconds)

func _finish_station(cancelled := false) -> void:
	var peer_id := _station_peer
	if not _authority() or peer_id == 0:
		return
	_station_timer.stop()
	var action := _station_action
	var alive := _peer_alive(peer_id)
	var product: Item
	if not cancelled and alive and _at_station(peer_id, action):
		product = _station_yield(action)
	_show_station("", 0.0)
	var result: Dictionary = product.to_dict() if product != null else {}
	if peer_id == local_peer():
		receive_station_result(action, result)
	elif alive:
		world.net.cruiser_station_result.rpc_id(peer_id, action, result, boat_id)
	_station_food = null
	if not destroyed:
		_send_state()

func _check_station() -> void:
	if _station_peer != 0 and (not _peer_alive(_station_peer) or not _at_station(_station_peer, _station_action)):
		_finish_station(true)

func _request_station(sender: int, action: String) -> void:
	var kind := action.get_slice(":", 0)
	if (not _rate_ok(sender) or not _use_station(sender, kind, action.get_slice(":", 1).to_int())) and sender != local_peer():
		world.net.cruiser_station_result.rpc_id(sender, kind, {}, boat_id)

## Only the owner applies a grant, atomically with the exact reserved unit.
## The dedicated server has no player model or local Inventory. Sync the
## result immediately, in reliable order after any earlier inventory packets.
func receive_station_result(action: String, result: Dictionary) -> void:
	if not _authority() and _pending_station != action:
		return
	_pending_station = ""
	var actor := _actor_for(local_peer())
	var food := _station_food
	_station_food = null
	if actor == null or actor.is_dead or not carries(local_peer()):
		return
	var product: Item = Item.from_dict(result) if not result.is_empty() else null
	if not _accept_product(action, product, food, actor):
		actor.notice.emit(GameLang.t("Acción cancelada. Revisa tu posición y el inventario.", "Cancelled. Check your position and inventory."))
		return
	commit_provisions()

func _accept_product(action: String, product: Item, food: Item, actor: Node3D) -> bool:
	var expected := _cooked_food(food) if action == "galley" else null
	if product == null or expected == null or product.item_name != expected.item_name \
			or not actor.inventory.receive_food(product, food):
		return false
	actor.stats.add_hot_food(2)
	actor.notice.emit(GameLang.t("Listo: %s. Tab para comer." % product.item_name, "Meal ready. Open inventory to eat."))
	return true

@abstract func commit_provisions() -> void

func _update_galley_visual(delta: float) -> void:
	_station_remaining = maxf(0.0, _station_remaining - delta)
	_galley_heat.visible = _station_action == "galley"
	_fish_prop.visible = _galley_heat.visible and _pan_fish
	if _fish_prop.visible:
		_fish_prop.position = _galley_pan() + Vector3.UP * .089
		_fish_prop.rotation = Vector3(0, .35, PI * .5)
#endregion

func _launch_from_deck(sender: int, feet: Vector3, direction: Vector3, jump: bool) -> void:
	var actor := _actor_for(sender)
	if actor != null and (actor.get("is_sitting") == true or actor.get("is_prone") == true \
			or actor.get("is_sleeping") == true or (jump and (actor.get("_is_aiming") == true or actor.get("_is_fishing") == true))):
		return
	var saved_stats := {}
	if sender == local_peer():
		if jump and (actor == null or actor.stats.energy < actor.min_jump_stamina):
			return
	else:
		var state: Dictionary = world.net.players[sender]
		if state.get("sitting", false) or state.get("prone", false) or (jump and state.get("is_aiming", false)):
			return
		var proxy := _rider_proxy(sender)
		if jump and proxy != null:
			var stats = proxy.get_meta("saved_extra", {}).get("stats_extra", {})
			if not stats is Dictionary:
				return
			saved_stats = stats
			var energy = saved_stats.get("energy", 100.0)
			if not (energy is float or energy is int) or not is_finite(energy) or energy < PlayerController.DEFAULT_JUMP_STAMINA:
				return
	# No target or velocity comes from the client. Derive both from this
	# sailor's accepted deck point and the moving, turning hull.
	var origin := to_global(feet)
	var drift := velocity + (Vector3.UP * yaw_rate).cross(origin - global_position)
	var outward := global_basis * direction
	var excess := maxf(0.0, -drift.dot(outward) - HULL_SPEED)
	var push := outward * (OVERBOARD_SPEED + .5 * excess)
	var rise := PlayerController.RAIL_JUMP_FORCE if jump else 0.0
	var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	var height := origin.y - Coast.WATER_Y
	var flight := (rise + sqrt(rise * rise + 2.0 * gravity * height)) / gravity
	var water := origin + drift * flight + push * (flight - (PlayerController.RAIL_RISE_SECONDS if jump else 0.0))
	water.y = Coast.WATER_Y
	if not water.is_finite() or not Coast.BOUNDS.has_point(Vector2(water.x, water.z)) \
			or Coast.pier_hull_blocked(water) or world.get_sea_walk_depth_at(water) <= .1 or not _exit_clear(water):
		return
	var path := PhysicsRayQueryParameters3D.create(origin + Vector3.UP, water + Vector3.UP * .6, 1)
	path.exclude = [get_rid(), actor.get_rid()] if actor is CollisionObject3D else [get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(path).is_empty():
		return
	# Persist a safe water position even if the peer vanishes in flight.
	# Only the reliable release snapshot carries the initial impulse.
	_water_exit = {"peer": sender, "origin": origin, "drift": drift, "push": push, "jump": jump}
	if sender != local_peer():
		if saved_stats.has("energy"):
			saved_stats.energy -= PlayerController.DEFAULT_JUMP_STAMINA
		_request_times[sender] += ceili(flight * 1000) - 250
	if sender == occupant:
		# The release snapshot now carries a splash point, not a dry landing.
		_can_exit = false
		_exit_timer = 0.0
		exit_position = water
		_release_passenger()
		_send_state()
	else:
		_release_crew(sender, water)
	_launch_local_sailor(_water_exit)
	_water_exit = {}

func _launch_local_sailor(event: Dictionary) -> void:
	if event.get("peer") != local_peer():
		return
	var actor := _actor_for(local_peer())
	if is_instance_valid(actor):
		actor.begin_water_exit(event.origin, event.drift, event.push, event.jump)

#region Tow
func _make_rope_mesh(mesh_name: String) -> MeshInstance3D:
	var rope := MeshInstance3D.new()
	rope.name = mesh_name
	rope.mesh = ArrayMesh.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(.55, .48, .32)
	mat.roughness = .95
	if mesh_name == "TowRope":
		var fibre := ShaderMaterial.new()
		fibre.shader = load("res://shaders/tow_rope.gdshader")
		rope.set_meta("rope_material", fibre)
	else:
		mat.albedo_color = Color(.22,.25,.26)
		mat.metallic = .7
		rope.set_meta("rope_material", mat)
	rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rope.visible = false
	add_child(rope)
	return rope

func tender_distance(at: Vector3) -> float:
	return global_position.distance_to(at)

func _empty_tender(boat: Node) -> bool:
	return is_instance_valid(boat) and boat != self and not boat.has_method("autopilot_input") \
		and boat.has_method("hull_contact_half_length") and not boat.destroyed and boat.occupant == 0 and boat.reserved_by == 0 \
		and boat.pending_bot_restore.is_empty() and not boat.has_meta("towed_by_large")

func _steady_for_transfer(boat: Node) -> bool:
	# A turning stern and a skiff drifting after a collision can both read zero ahead.
	return velocity.length() <= .5 and absf(yaw_rate) <= .05 and boat.collision_velocity().length() <= .5

func can_tow(boat: Node) -> bool:
	if destroyed or not towed_boat_id.is_empty() or not _empty_tender(boat) or not _steady_for_transfer(boat):
		return false
	return tender_distance(boat.global_position) <= TOW_ATTACH_DISTANCE \
		or _tow_point_world().distance_to(boat.global_position) <= TOW_ROPE_LENGTH + 1.0

func _nearby_tender() -> Node3D:
	var nearest: Node3D
	for other in _fleet_boats():
		if not can_tow(other):
			continue
		if other.boat_id == _last_tender_id:
			return other
		if nearest == null or tender_distance(other.global_position) < tender_distance(nearest.global_position):
			nearest = other
	return nearest

func _link_tender(boat: Node3D) -> void:
	towed_boat = boat
	towed_boat_id = boat.boat_id
	_last_tender_id = towed_boat_id
	boat.set_meta("towed_by_large", boat_id)

func tow_boat(boat: Node) -> bool:
	if not _authority() or not can_tow(boat):
		return false
	_link_tender(boat)
	_send_state()
	return true


func _clear_tow() -> void:
	if is_instance_valid(towed_boat) and towed_boat.get_meta("towed_by_large", "") == boat_id:
		towed_boat.remove_meta("towed_by_large")
	towed_boat = null
	towed_boat_id = ""
	_pending_tow_id = ""
	if is_instance_valid(_tow_rope):
		_tow_rope.hide()

func release_tow() -> bool:
	if not _authority() or towed_boat_id.is_empty():
		return false
	var boat := towed_boat
	_clear_tow()
	# After release an empty boat no longer broadcasts periodic positions.
	if is_instance_valid(boat):
		boat._send_state()
	_send_state()
	return true

func _tow_vessel(id: String) -> Node3D:
	return world.get("lake_rowboat") if id == "lake" else world.east_boats.get(id)

func _apply_tow(id: String) -> void:
	if towed_boat_id != id or (not id.is_empty() and not is_instance_valid(towed_boat)):
		_clear_tow()
		towed_boat_id = id
		var boat := _tow_vessel(id)
		if destroyed or (is_instance_valid(boat) and boat.destroyed):
			_clear_tow()
		elif is_instance_valid(boat):
			_link_tender(boat)
	_update_tow_rope()

func _restore_tow(id: String) -> void:
	_clear_tow()
	_pending_tow_id = id
	towed_boat_id = id

func _restore_tender_berth(_boat: Node3D) -> void:
	pass

func _resolve_pending_tow() -> void:
	if _pending_tow_id.is_empty() or not _authority():
		return
	var boat := _tow_vessel(_pending_tow_id)
	# Resolve once, after floating every hull. Never capture an occupied or
	# missing boat later just because it happens to sail past the ship.
	if not destroyed and _empty_tender(boat) and tender_distance(boat.global_position) <= TOW_BREAK_DISTANCE:
		_restore_tender_berth(boat)
		_link_tender(boat)
		_pending_tow_id = ""
	else:
		_clear_tow()

func is_towing() -> bool:
	return is_instance_valid(towed_boat)

func _tow_target() -> Vector3:
	var moving := clampf(velocity.length() / 1.5, 0.0, 1.0)
	var aft := global_position - global_basis.z * (hull_contact_half_length() + TOW_ROPE_LENGTH + 2.0)
	return tender_abeam_position().lerp(aft, moving)

func _update_tow(delta: float) -> void:
	if not _pending_tow_id.is_empty():
		_resolve_pending_tow()
	if towed_boat_id.is_empty():
		return
	if not is_towing() or towed_boat.occupant != 0 or towed_boat.reserved_by != 0 \
			or tender_distance(towed_boat.global_position) > TOW_BREAK_DISTANCE:
		release_tow()
		return
	var target := _tow_target()
	var start: Vector3 = towed_boat.global_position
	var yaw := rotation.y
	if start.distance_squared_to(target) < .00001 and absf(angle_difference(towed_boat.rotation.y, yaw)) < .001:
		return
	if not towed_boat.contains_hull_at(target, yaw, true):
		# On a turn the projected wake can swing onto the beach. A taut
		# line pulls the tender towards the stern, not sideways onto land.
		var pull := _tow_point_world() - start
		pull.y = 0
		var slack := TOW_ROPE_LENGTH + 2.0
		if pull.length() <= slack:
			return
		target = start + pull.limit_length(pull.length() - slack)
		yaw = atan2(pull.x,pull.z)
	var step := start.lerp(target, 1.0 - exp(-delta * 1.6))
	yaw = lerp_angle(towed_boat.rotation.y, yaw, 1.0 - exp(-delta * 1.2))
	if not towed_boat.contains_hull_at(step, yaw):
		return
	if towed_boat.has_method("_float_at"):
		step = towed_boat._float_at(step)
	towed_boat.global_position = step
	towed_boat.rotation.y = yaw


func _update_tow_rope() -> void:
	if _tow_rope == null:
		return
	if towed_boat_id.is_empty() or not is_instance_valid(towed_boat):
		_tow_rope.visible = false
		return
	var tender_visual = towed_boat.get("visual")
	var tender_bow: Vector3 = (tender_visual if is_instance_valid(tender_visual) else towed_boat).to_global(Vector3(0,.48,1.9))
	var ship_point := _tow_ship_attachment_world()
	var span := ship_point.distance_to(tender_bow)
	if span > TOW_BREAK_DISTANCE:
		_tow_rope.visible = false
		return
	var slack := maxf(0.0, TOW_ROPE_LENGTH + 2.0 - span)
	_set_rope_mesh(_tow_rope, ship_point, tender_bow, clampf(.20 + slack * .13, .20, .70))


func _set_rope_mesh(rope: MeshInstance3D, a: Vector3, b: Vector3, sag := 0.0) -> void:
	# A slack painter follows both rendered hulls, with metre-scaled twisted
	# fibres and a smooth hanging curve. Physics stays on the authoritative boats.
	if rope == null:
		return
	_set_rope_path(rope, PackedVector3Array([to_local(a),to_local(b)]), sag, .022)


func _set_rope_path(rope: MeshInstance3D, route: PackedVector3Array, sag: float, radius: float) -> void:
	if route.size() < 2 or route[0].distance_squared_to(route[-1]) < .0001:
		rope.visible = false
		return
	var previous_route: PackedVector3Array = rope.get_meta("route_points", PackedVector3Array())
	var unchanged := previous_route.size() == route.size() and is_equal_approx(sag, float(rope.get_meta("route_sag", -1.0)))
	if unchanged:
		for i in route.size():
			if previous_route[i].distance_squared_to(route[i]) > .000025:
				unchanged = false
				break
	if unchanged:
		rope.visible = true
		return
	rope.set_meta("route_points", route)
	rope.set_meta("route_sag", sag)
	const SIDES := 8
	var points: Array[Vector3] = []
	for segment in route.size() - 1:
		var divisions := clampi(ceili(route[segment].distance_to(route[segment+1]) / .40), 4, 24)
		for i in divisions:
			var t := float(i) / divisions
			var p := route[segment].lerp(route[segment+1],t)
			p.y -= sin(t*PI)*sag
			points.append(p)
	points.append(route[-1])
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var indices := PackedInt32Array()
	var uv := PackedVector2Array()
	var along := 0.0
	for i in points.size():
		if i > 0:
			along += points[i].distance_to(points[i-1])
		var previous: Vector3 = points[maxi(0, i - 1)]
		var next: Vector3 = points[mini(points.size() - 1, i + 1)]
		var tangent := (next - previous).normalized()
		var reference := Vector3.UP if absf(tangent.y) < .9 else Vector3.FORWARD
		var side := tangent.cross(reference).normalized()
		var up := side.cross(tangent).normalized()
		for j in SIDES + 1:
			var angle := TAU * float(j) / float(SIDES)
			var normal := (side * cos(angle) + up * sin(angle)).normalized()
			normals.append(normal)
			tangents.append_array(PackedFloat32Array([tangent.x,tangent.y,tangent.z,1.0]))
			vertices.append(points[i] + normal * radius)
			uv.append(Vector2(along, float(j) / SIDES))
	for i in points.size() - 1:
		for j in SIDES:
			var r0 := i * (SIDES + 1) + j
			var r1 := r0 + 1
			var r2 := (i + 1) * (SIDES + 1) + j
			var r3 := r2 + 1
			indices.append_array([r0, r2, r1, r1, r2, r3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var mesh := rope.mesh as ArrayMesh
	if mesh == null:
		mesh = ArrayMesh.new()
		rope.mesh = mesh
	if mesh.get_surface_count() > 0:
		mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material = rope.get_meta("rope_material", null)
	if material is Material:
		mesh.surface_set_material(0, material)
	rope.transform = Transform3D.IDENTITY
	rope.visible = true

func transfer_tender(sender: int) -> bool:
	if destroyed or not _authority() or not _peer_alive(sender) \
			or reserved_by != 0 or not pending_bot_restore.is_empty() or _station_peer == sender:
		return false
	var leaving := carries(sender)
	var tender = towed_boat if leaving else world.occupied_boat(sender)
	if not is_instance_valid(tender) or tender.has_method("rider_pose") or tender.destroyed or tender.reserved_by != 0:
		return false
	if tender_distance(tender.global_position) > TOW_BREAK_DISTANCE or not _steady_for_transfer(tender):
		return false
	if sleepers.has(sender) or not companion_id.is_empty() or not tender.companion_id.is_empty():
		return false
	if tender.occupant != (0 if leaving else sender):
		return false
	var source = self if leaving else tender
	var dest = tender if leaving else self
	var feet := _boarding_offset(tender.global_position)
	var as_crew := not leaving and occupant != 0
	if as_crew and (not feet.is_finite() or crew.find(0) < 0 or _bot_proxy(occupant) != null):
		return false
	if source == dest or not _rate_ok(sender):
		return false
	var dry: Vector3 = source.return_position_for(sender)
	if tender == towed_boat:
		release_tow()
	if leaving and has_crew(sender):
		_release_crew(sender, tender.global_position)
	else:
		source.exit_position = dest.global_position
		source._can_exit = false
		source._exit_timer = 0.0
		source._release_passenger()
		source._send_state()
	if as_crew:
		crew[crew.find(0)] = sender
		crew_return[sender] = dry
		crew_offsets[sender] = feet
		crew_exit.erase(sender)
		_sync_crew()
	else:
		dest.occupant = sender
		dest.return_position = dry
		dest._axis = Vector2.ZERO
		dest.occupant_standing = not leaving and feet.is_finite()
		dest._stand_offset = feet if dest.occupant_standing else Vector3.ZERO
		dest._sync_passenger()
	# The other hull was a transfer point, not a dry landing.
	var landing: Dictionary = dest.find_exit_position()
	dest._can_exit = not landing.is_empty()
	if dest._can_exit:
		dest.exit_position = landing.position
	dest._sync_authoritative_position()
	dest._send_state()
	return true
#endregion
