extends StaticBody3D
class_name WorldAction

const GameLang = preload("res://scripts/GameLang.gd")
const MINING_SECONDS := 5
const INTERACTION_LAYER := 2
const HAND_PICKUPS := ["pickup_item", "axe_tool", "hoe_tool", "shovel_tool", "hammer_tool",
	"pickaxe_tool", "matches_tool", "backpack_pickup", "eat_food", "wood", "stone",
	"wolf_meat_raw", "bird_meat_raw", "pickup_torch", "plant_seeds"]

@export var action_id := ""
@export var action_type := "":
	set(value):
		_remove_interaction_index()
		action_type = value
		_update_interaction_index()
@export var display_name := ""
@export var depleted := false
@export var repeatable := false
@export var action_state := ""
@export var growth := 0.0
@export var grow_time := 45.0
var _rot_timer := 0.0

var _mesh_instance: MeshInstance3D
var _collision: CollisionShape3D
var _marker_size := Vector3.ONE
var _marker_color := Color.WHITE
var _visual_children: Array[Node] = []

const TICK_GROUP := &"ticking_world_actions"
const TREE_GROUP := &"fell_tree_actions"
const TICK_TYPES := ["farm_plot", "wolf_meat_raw", "deer_meat_raw", "fox_meat_raw", "bird_meat_raw"]
static var _box_shapes: Dictionary = {}
const BOX_SHAPE_CACHE_LIMIT := 128

static var _interaction_cells: Dictionary = {}
static var _food_cells: Dictionary = {}
static var _wide_interactions: Dictionary = {}
const FOOD_PADDING := 0.5
var _interaction_cell := Vector2i.ZERO
var _interaction_indexed := false
var _interaction_spatial := false

func _enter_tree() -> void:
	set_notify_transform(true)
	set_notify_local_transform(true)
	_update_interaction_index()

func _exit_tree() -> void:
	_remove_interaction_index()

func _notification(what: int) -> void:
	if what == NOTIFICATION_TRANSFORM_CHANGED or what == NOTIFICATION_LOCAL_TRANSFORM_CHANGED:
		_update_interaction_index()

func _update_interaction_index() -> void:
	if not is_inside_tree() or depleted:
		return
	# Type changes and tree entry both refresh the small service groups. Most
	# pickups never grow/rot, so the world need not visit every item to find these.
	_update_service_group(TICK_GROUP, action_type in TICK_TYPES)
	_update_service_group(TREE_GROUP, action_type == "fell_tree")
	if action_type == "wolf_meat_raw" or has_meta("wolf_food"):
		add_to_group("wolf_meat_pickups")
	elif is_in_group("wolf_meat_pickups"):
		remove_from_group("wolf_meat_pickups")
	var spatial := action_type in ["fell_tree", "fell_bush", "mine_vein", "pickup_item", "wolf_meat_raw", "bird_meat_raw", "axe_tool", "hoe_tool", "shovel_tool", "hammer_tool", "pickaxe_tool", "matches_tool", "plant_seeds", "farm_plot", "gut_wolf"]
	# Ordinary food has a padded interaction range, unlike e.g. pickups.
	# Leave oversized boxes on the unrestricted path with shelters and logs.
	if action_type == "eat_food":
		spatial = maxf(_marker_size.x, _marker_size.z) <= 2.0 * FOOD_PADDING
	var pos := global_position
	var cell := Vector2i(floori(pos.x / GameConst.INTERACTION_CELL_SIZE), floori(pos.z / GameConst.INTERACTION_CELL_SIZE))
	if _interaction_indexed and _interaction_spatial == spatial and (not spatial or cell == _interaction_cell):
		return
	_remove_interaction_index()
	_interaction_cell = cell
	_interaction_spatial = spatial
	if spatial:
		var cells := _food_cells if action_type == "eat_food" else _interaction_cells
		if not cells.has(cell):
			cells[cell] = {}
		cells[cell][get_instance_id()] = self
	elif action_type in ["cut_log", "eat_food", "light_campfire", "cook", "shelter", "cave_cache"]:
		_wide_interactions[get_instance_id()] = self
	else:
		return
	_interaction_indexed = true

func _update_service_group(group: StringName, active: bool) -> void:
	if active and not is_in_group(group):
		add_to_group(group)
	elif not active and is_in_group(group):
		remove_from_group(group)

func _remove_interaction_index() -> void:
	if not _interaction_indexed:
		return
	if _interaction_spatial:
		var cells := _food_cells if action_type == "eat_food" else _interaction_cells
		var entries: Dictionary = cells.get(_interaction_cell, {})
		entries.erase(get_instance_id())
		if entries.is_empty():
			cells.erase(_interaction_cell)
	else:
		_wide_interactions.erase(get_instance_id())
	_interaction_indexed = false

static func _append_nearby(candidates: Array, cells: Dictionary, pos: Vector3, pad: float) -> void:
	var min_cell := Vector2i(floori((pos.x - pad) / GameConst.INTERACTION_CELL_SIZE), floori((pos.z - pad) / GameConst.INTERACTION_CELL_SIZE))
	var max_cell := Vector2i(floori((pos.x + pad) / GameConst.INTERACTION_CELL_SIZE), floori((pos.z + pad) / GameConst.INTERACTION_CELL_SIZE))
	for x in range(min_cell.x, max_cell.x + 1):
		for z in range(min_cell.y, max_cell.y + 1):
			var entries = cells.get(Vector2i(x, z))
			if entries != null:
				candidates.append_array(entries.values())

static func get_nearby_interactables(pos: Vector3, pad: float = 2.0, food_reach := 0.0) -> Array:
	var candidates: Array = _wide_interactions.values()
	_append_nearby(candidates, _food_cells, pos, maxf(pad, food_reach + FOOD_PADDING))
	_append_nearby(candidates, _interaction_cells, pos, pad)
	return candidates

func setup(id: String, type: String, label: String, size: Vector3, color: Color, can_repeat := false, marker_visible := true) -> void:
	action_id = id
	display_name = label
	repeatable = can_repeat
	_make_box(size, color)
	action_type = type
	if _mesh_instance != null:
		_mesh_instance.visible = false
	add_to_group("world_actions")
	add_to_group("interactable")

func disable_collision() -> void:
	if action_type == "fell_bush" or action_type == "fell_tree":
		collision_layer = 0
		collision_mask = 0
		if _collision != null:
			_collision.disabled = true
	elif action_type == "pick_fruit":
		collision_layer = 1
		collision_mask = 0
		add_to_group("prop_collision")
	else:
		collision_layer = INTERACTION_LAYER
		collision_mask = 0

func water_interaction_error(actor, facing := Vector3.INF) -> String:
	if not is_instance_valid(actor) or actor.get("is_dead") == true:
		return "No puedes beber ahora."
	if not is_inside_tree() or (depleted and not repeatable):
		return "Ya no puedes alcanzar el agua."
	var offset: Vector3 = actor.global_position - global_position
	if absf(offset.y) > 2.0:
		return "Acércate al agua."
	offset.y = 0.0
	if has_meta("water_reach"):
		if offset.length() > float(get_meta("water_reach")):
			return "Acércate a la fuente."
	elif _collision != null and _collision.shape is BoxShape3D:
		var local_pos := _collision.to_local(actor.global_position)
		var half_size: Vector3 = _collision.shape.size * 0.5
		var edge := Vector2(maxf(0.0, absf(local_pos.x) - half_size.x), maxf(0.0, absf(local_pos.z) - half_size.z))
		if edge.length() > 3.5:
			return "Acércate al agua."
	if get_meta("water_requires_facing", false) == true:
		# Server proxies have a position, but their yaw lives in the pose packet.
		var forward: Vector3 = facing if facing.is_finite() else -actor.global_basis.z
		forward.y = 0.0
		if offset.length_squared() < 0.01 or forward.normalized().dot(-offset.normalized()) < 0.7:
			return "Mira hacia la fuente para beber o llenar la botella."
	return ""

func interact(player) -> void:
	if action_type == "pickup_item" and get_meta("item_type", "") == "tool_optics":
		collect(player, true, true)
		return
	if has_meta("no_pickup") and bool(get_meta("no_pickup")):
		player.notice.emit("%s esta rota y no se puede coger." % display_name)
		return
	if depleted and not repeatable:
		player.notice.emit("%s ya no tiene nada util." % display_name)
		return
	var main := get_tree().current_scene
	if main != null and main.has_method("handle_world_action"):
		main.handle_world_action(self, player)

func can_take_in_hand() -> bool:
	return action_type in HAND_PICKUPS and not depleted and not is_queued_for_deletion() \
		and not get_meta("no_pickup", false) and int(get_meta("item_quantity", 1)) > 0

func collect(player, in_hand := false, look := false) -> void:
	if action_type == "mine_vein":
		return
	if has_meta("no_pickup") and bool(get_meta("no_pickup")):
		player.notice.emit("%s esta rota y no se puede coger." % display_name)
		return
	if depleted and not repeatable:
		player.notice.emit("%s ya no tiene nada util." % display_name)
		return
	var main := get_tree().current_scene
	if main != null and main.has_method("handle_world_action_collect"):
		if in_hand:
			if can_take_in_hand():
				main.handle_world_action_collect(self, player, true, look)
		else:
			main.handle_world_action_collect(self, player)

func mark_depleted() -> void:
	depleted = true
	_remove_interaction_index()
	_update_service_group(TICK_GROUP, false)
	_update_service_group(TREE_GROUP, false)
	_update_service_group(&"wolf_meat_pickups", false)
	if _mesh_instance != null:
		_mesh_instance.visible = false
	if _collision != null:
		_collision.disabled = true
	collision_layer = 0
	collision_mask = 0
	remove_from_group("interactable")
	remove_from_group("world_actions")
	_clear_visual_children()
	var swarm := get_node_or_null("FlySwarm")
	if swarm != null:
		swarm.queue_free()
	# Auto-register in Main's depleted list so it persists across save/load
	var main := get_tree().current_scene
	if main != null and main.get("_depleted_action_ids") != null:
		if not main.is_action_depleted(action_id):
			main._depleted_action_ids.append(action_id)
		if action_id.begins_with("mushroom_") and main.has_method("_track_mushroom_depleted"):
			main._track_mushroom_depleted(action_id, global_position)
		elif action_id.begins_with("fell_tree_") and main.has_method("_track_tree_depleted"):
			main._track_tree_depleted(action_id, global_position)

func set_crop_state(state: String, new_growth := 0.0) -> void:
	action_state = state
	growth = new_growth
	if state == "ready" and not has_meta("ready_unix"):
		set_meta("ready_unix", Time.get_unix_time_from_system())
	_update_crop_visual()

func is_crop_watered() -> bool:
	return action_type == "farm_plot" and Time.get_unix_time_from_system() < float(get_meta("watered_until", 0.0))

func water_crop() -> void:
	set_meta("watered_until", Time.get_unix_time_from_system() + GameConst.CROP_WATER_SECONDS)

func tick_growth(delta: float, moist_rate := 1.0) -> void:
	if action_type == "farm_plot" and action_state == "planted":
		# Soil moisture: rain supplies moist_rate from Main; manual watering
		# keeps its own window via the watered_until meta. They do not stack.
		var rate := maxf(moist_rate, GameConst.CROP_MOIST_GROWTH if is_crop_watered() else 1.0)
		var prev_stage := clampi(int(growth / maxf(grow_time, 1.0) * 3.0), 0, 2)
		growth += delta * rate
		if growth >= grow_time:
			set_crop_state("ready", growth)
		elif clampi(int(growth / maxf(grow_time, 1.0) * 3.0), 0, 2) != prev_stage:
			_update_crop_visual()
	if action_type == "farm_plot" and action_state == "ready":
		var ready_at := float(get_meta("ready_unix", Time.get_unix_time_from_system()))
		if Time.get_unix_time_from_system() - ready_at >= GameConst.CROP_ROT_SECONDS:
			set_crop_state("rotten")
	if action_type == "wolf_meat_raw" or action_type == "deer_meat_raw" or action_type == "fox_meat_raw" or action_type == "bird_meat_raw":
		if _rot_timer <= 0.0:
			_rot_timer = 600.0
		_rot_timer = max(0.0, _rot_timer - delta)
		if _rot_timer <= 0.0:
			var main := get_tree().current_scene
			if main != null and "world_actions_by_id" in main:
				main.world_actions_by_id.erase(action_id)
			queue_free()

static func pickup_kind(item_name: String, item_type: String) -> String:
	if item_name == "Semillas":
		return "plant_seeds"
	if item_type != "food" or item_name == "Pez crudo":
		return "pickup_item"
	if item_name.begins_with("Lata de ") and not item_name.ends_with(" abierta"):
		return "pickup_item"
	return "eat_food"

func can_eat_from_ground() -> bool:
	if depleted or is_queued_for_deletion() or get_meta("no_pickup", false) == true \
			or action_type not in ["eat_food", "wolf_meat_raw", "bird_meat_raw"]:
		return false
	var food := str(get_meta("item_name", display_name))
	if pickup_kind(food, str(get_meta("item_type", "food"))) != "eat_food" or int(get_meta("item_quantity", 1)) <= 0:
		return false
	return not food.begins_with("Lata de ") or (float(get_meta("item_durability", 100.0)) > 0.0 \
		and float(get_meta("item_max_durability", 100.0)) > 0.0)

func ground_eat_label() -> String:
	return GameLang.t("Comer", "Eat") if action_type == "eat_food" else GameLang.t("Comer (cruda)", "Eat (raw)")

static func hand_hint() -> String:
	return GameLang.t(" | [Mayús+C] Coger en la mano", " | [Shift+C] Take in hand")

func get_interaction_text(_player = null) -> String:
	var text := _action_text(_player)
	if can_take_in_hand() and not text.is_empty():
		return text + hand_hint()
	return text

func _action_text(_player) -> String:
	if has_meta("no_pickup") and bool(get_meta("no_pickup")):
		return "%s - Ropa rota, no se puede coger" % display_name
	# Indicador de putrefacción para comida en el suelo
	var spoil_tag := ""
	if has_meta("item_spoilage"):
		var spoil: float = float(get_meta("item_spoilage", 0.0))
		if spoil >= 100.0:
			spoil_tag = " (PODRIDO)"
		elif spoil >= 50.0:
			spoil_tag = " (CADUCADO)"
	# Indicador de humedad para ropa/items mojados en el suelo
	var wet_tag := ""
	if has_meta("item_wetness"):
		var w: float = float(get_meta("item_wetness", 0.0))
		if w >= 0.8:
			wet_tag = " (EMPAPADA)"
		elif w >= 0.45:
			wet_tag = " (MOJADA)"
		elif w > 0.02:
			wet_tag = " (HUMEDA)"
	if action_type == "farm_plot":
		var moist_tag := " (tierra humeda)" if is_crop_watered() else ""
		match action_state:
			"planted":
				if _player != null and _player.has_method("get_held_item"):
					var held_w = _player.get_held_item()
					if held_w != null and str(held_w.item_type) == "water" and not (held_w.has_method("is_broken") and held_w.is_broken()):
						return "%s creciendo%s - [F] Regar" % [display_name, moist_tag]
				return "%s creciendo%s" % [display_name, moist_tag]
			"ready":
				return "%s - [F] Recolectar" % display_name
			"rotten":
				return "%s podrido - [F] Limpiar" % display_name
			_:
				return "%s - [F] Plantar semillas" % display_name
	match action_type:
		"gut_wolf":
			if get_meta("gutted", false):
				return "%s vacio" % display_name
			if _player_has_blade(_player):
				return "Destripar - [F] | Coger - [C] (mochila)"
			return "Coger - [C] (mochila)"
		"eat_food", "wolf_meat_raw", "bird_meat_raw":
			var label := display_name + spoil_tag + wet_tag
			var pickup := GameLang.t("[C] Coger", "[C] Pick up")
			if not can_eat_from_ground():
				return label + " - " + pickup
			var mouse := GameLang.t("[Clic derecho]", "[Right click]")
			if _player == null or not _player.has_method("_get_aimed_interaction_target") or _player._get_aimed_interaction_target() == self:
				mouse += " / [M]"
			return "%s - %s %s | %s" % [label, mouse, ground_eat_label(), pickup]
		"mine_vein":
			var tool = _player.get_held_item() if _player != null and _player.has_method("get_held_item") else null
			if not can_mine_with(tool):
				return GameLang.t("Veta de piedra - Equipa un pico en buen estado", "Stone vein - Equip a working pickaxe")
			return GameLang.t("Veta de piedra - [F] Picar (%d s)", "Stone vein - [F] Mine (%d s)") % MINING_SECONDS
		"fell_tree":
			if not _player_has_axe(_player):
				return ""
			return "%s - [F] Talar (10s)" % display_name
		"fell_bush":
			if not _player_has_blade(_player):
				return ""
			return "%s - [F] Cortar (5s)" % display_name
		"cut_log":
			if not _player_has_axe(_player):
				return ""
			return "%s - [F] Cortar" % display_name
		"build_cabin":
			return "%s - [F] Construir cabana" % display_name
		"pickup_item", "axe_tool", "hoe_tool", "shovel_tool", "hammer_tool", "pickaxe_tool", "matches_tool", "backpack_pickup", "coat", "pickup_torch":
			if get_meta("item_type", "") == "tool_optics":
				return GameLang.t("Prismáticos - [F] Coger y mirar | [C] Coger", "Binoculars - [F] Pick up and look | [C] Pick up")
			if get_meta("item_name", "") == "Piedra":
				return GameLang.t("Piedra x%d - [C] Coger", "Stone x%d - [C] Pick up") % int(get_meta("item_quantity", 1))
			if action_type == "backpack_pickup" or str(get_meta("item_type", "")) == "backpack":
				var n_contents: int = (get_meta("contents", []) as Array).size()
				var count_tag := " (%d)" % n_contents if n_contents > 0 else ""
				return "%s%s%s%s - [C] Coger | [K] Abrir" % [display_name, spoil_tag, wet_tag, count_tag]
			if _is_clothing():
				if _player_has_knife(_player) and not _is_rag_exempt():
					return "%s%s%s - [F] Cortar para trapos | [C] Coger" % [display_name, spoil_tag, wet_tag]
				return "%s%s%s - [F] Equipar | [C] Coger" % [display_name, spoil_tag, wet_tag]
			return "%s%s%s - [C] Coger" % [display_name, spoil_tag, wet_tag]
		"plant_seeds":
			return "%s - [F] Plantar (azada/pala) | [C] Coger" % display_name
		"wood", "stone":
			return "%s - [C] Coger" % display_name
		"forage":
			return "%s - [F] Recolectar | [C] Coger" % display_name
		"fish":
			return "%s - [F] Pescar" % display_name
		"hunt":
			return "%s - [F] Rastrear" % display_name
		"pick_fruit":
			var now := Time.get_unix_time_from_system()
			var ready: float = float(get_meta("fruit_ready_time", 0.0))
			if now < ready:
				return "%s - Fruta madurando (%ds)" % [display_name, int(ceil(ready - now))]
			return "%s - [F] Recoger fruta" % display_name
		"drink_seawater":
			if _player!=null:
				var error:=water_interaction_error(_player)
				if not error.is_empty():
					return error
			return "Beber agua del mar (enferma) - [F]"
		"drink_water":
			if _player != null:
				var water_error := water_interaction_error(_player)
				if not water_error.is_empty():
					return water_error
			if _player != null and _player.has_method("get_held_item"):
				var held = _player.get_held_item()
				var _hands = _player.get("hands") if _player.has_method("get") else null
				var _in_hands = _hands != null and _hands.has_method("has_item_in_hands") and _hands.has_item_in_hands()
				if _in_hands and held != null and held.item_name == "Botella de plastico":
					return "Llenar botella - [F]"
				if _in_hands and held != null and held.item_name in ["Botella de agua", "Botella de agua llena"] and float(held.durability) < float(held.max_durability):
					return "Llenar botella - [F]"
			return "Beber agua - [F]"
		"light_campfire":
			return "Encender fogata - [F] (cerillas o 2 palos)"
		"cook":
			if get_meta("cooking", false):
				return ""
			if _player != null and _player.has_method("get_held_item"):
				var held = _player.get_held_item()
				if held != null and held.item_name == "Carne ensartada":
					return "Cocinar carne ensartada - [F]"
				if held != null and held.item_name == "Pez ensartado":
					return "Cocinar pez ensartado - [F]"
				var inv = _player.get("inventory")
				if inv != null and inv.has_method("has_item_name"):
					if inv.has_item_name("Carne ensartada") or inv.has_item_name("Pez ensartado"):
						return "Cocinar - [F] (pondras la carne ensartada en la mano)"
			return "Fogata encendida - lleva carne o pez ensartado en la mano"
		"cave_cache":
			return GameLang.t("%s - [F] o [K] Abrir   [Z] Mapa", "%s - [F] or [K] Open   [Z] Map") % display_name
		"shelter":
			var stash_n: int = (get_meta("contents", []) as Array).size()
			var stash_tag := " (%d)" % stash_n if stash_n > 0 else ""
			var lines: Array[String] = []
			if bool(get_meta("camo_covered", false)):
				lines.append("[F] Quitar tela de camuflaje (+frío)")
			elif _player != null:
				var pinv = _player.get("inventory")
				var pheld = _player.get_held_item() if _player.has_method("get_held_item") else null
				var has_cnet: bool = (pheld != null and str(pheld.item_name) == "Tela de camuflaje") or (pinv != null and pinv.has_method("has_item_name") and bool(pinv.has_item_name("Tela de camuflaje")))
				if has_cnet:
					lines.append("[F] Cubrir con tela de camuflaje (+frío)")
			if bool(get_meta("pelt_lined", false)):
				lines.append("[C] Quitar pieles del suelo (+frío)")
			elif _player != null:
				var pinv2 = _player.get("inventory")
				var pelt_count := 0
				if pinv2 != null and "items" in pinv2:
					for pit in pinv2.items:
						if pit != null and str(pit.item_name).begins_with("Piel de "):
							pelt_count += int(pit.quantity)
				if pelt_count >= 4:
					lines.append("[C] Forrar suelo con 4 pieles (+frío)")
				else:
					lines.append("[C] Forrar suelo con 4 pieles (%d/4)" % pelt_count)
			lines.append("[N] Desmontar refugio (11 palos)")
			lines.append("[K] Objetos%s" % stash_tag)
			lines.append(GameLang.t("[Z] Mapa del mundo","[Z] World map"))
			return "\n".join(PackedStringArray(lines))
	return "%s - [F]" % display_name

func to_dict() -> Dictionary:
	var meta_dict := {}
	for mk in get_meta_list():
		meta_dict[mk] = get_meta(mk)
	return {
		"id": action_id,
		"action_type": action_type,
		"display_name": display_name,
		"depleted": depleted,
		"state": action_state,
		"growth": growth,
		"meta": meta_dict
	}

func from_dict(data: Dictionary) -> void:
	var saved_type := str(data.get("action_type", ""))
	if not saved_type.is_empty():
		action_type = saved_type
	var saved_name := str(data.get("display_name", ""))
	if not saved_name.is_empty():
		display_name = saved_name
	depleted = bool(data.get("depleted", depleted))
	action_state = str(data.get("state", action_state))
	growth = float(data.get("growth", growth))
	var saved_meta = data.get("meta", {})
	if saved_meta is Dictionary:
		for mk in saved_meta.keys():
			set_meta(mk, saved_meta[mk])
	if depleted and not repeatable:
		mark_depleted()
	else:
		_update_crop_visual()

func _make_box(size: Vector3, color: Color) -> void:
	_marker_size = size
	_marker_color = color
	_collision = CollisionShape3D.new()
	# Shapes are immutable after setup. Each action keeps its own collider and
	# enabled state; identical dimensions share the geometry/physics resource.
	var shape: BoxShape3D = _box_shapes.get(size)
	if shape == null:
		shape = BoxShape3D.new()
		shape.size = size
		if _box_shapes.size() < BOX_SHAPE_CACHE_LIMIT:
			_box_shapes[size] = shape
	_collision.shape = shape
	_collision.position.y = size.y * 0.5
	add_child(_collision)

func _ensure_marker_mesh() -> void:
	if is_instance_valid(_mesh_instance):
		return
	# Only the missing-farm-asset fallback uses this box. Interaction reach and
	# raycasts use the collision above, independent of a rendered mesh.
	_mesh_instance = MeshInstance3D.new()
	var box := BoxMesh.new()
	box.size = _marker_size
	_mesh_instance.mesh = box
	_mesh_instance.position.y = _marker_size.y * 0.5
	var material := StandardMaterial3D.new()
	material.albedo_color = _marker_color
	material.roughness = 0.95
	_mesh_instance.material_override = material
	add_child(_mesh_instance)

const FARM_BED_MODEL := "res://assets/models/props/farming/farm_plot.glb"

func _update_crop_visual() -> void:
	if action_type != "farm_plot":
		return
	_clear_visual_children()
	# The tilled soil bed comes from Blender; hide any old fallback marker.
	if _mesh_instance != null:
		_mesh_instance.visible = false
	_add_farm_bed()
	match action_state:
		"planted":
			var stage := clampi(int(growth / maxf(grow_time, 1.0) * 3.0), 0, 2)
			_add_crop_rows(stage)
		"ready":
			_add_crop_rows(3)
		"rotten":
			_add_crop_rows(3)
			_wither_crop_rows()

func _add_farm_bed() -> void:
	if not ResourceLoader.exists(FARM_BED_MODEL):
		_ensure_marker_mesh()
		_mesh_instance.visible = true
		return
	var scene := load(FARM_BED_MODEL) as PackedScene
	if scene == null:
		return
	var bed := scene.instantiate()
	bed.name = "FarmBed"
	bed.scale = Vector3.ONE * 1.55
	add_child(bed)
	_visual_children.append(bed)
	_fit_farm_bed_to_ground(bed)

# Sample terrain once per plot; growth updates reuse the same ground profile.
# Individual mesh instances are deformed, never the shared imported resource.
var _farm_ground_grid: PackedFloat32Array = PackedFloat32Array()

func _farm_ground_offset(x: float, z: float) -> float:
	if _farm_ground_grid.is_empty():
		var tree := get_tree()
		var world: Node = tree.current_scene if tree != null else null
		for j in 5:
			for i in 5:
				var point := to_global(Vector3(-1.0+i*.5, 0, -1.0+j*.5))
				var height := global_position.y
				# Analytic terrain height only — a raycast would pull verts up
				# onto roofs/props standing over the plot and stretch the bed.
				if world != null and world.has_method("_get_ground_height"):
					height = world._get_ground_height(point)
				_farm_ground_grid.append(height-global_position.y)
	var gx := clampf((x+1.0)*2.0, 0.0, 3.999)
	var gz := clampf((z+1.0)*2.0, 0.0, 3.999)
	var ix := int(gx)
	var iz := int(gz)
	return lerpf(lerpf(_farm_ground_grid[iz*5+ix],_farm_ground_grid[iz*5+ix+1],gx-ix), lerpf(_farm_ground_grid[(iz+1)*5+ix],_farm_ground_grid[(iz+1)*5+ix+1],gx-ix),gz-iz)

func _fit_farm_bed_to_ground(bed: Node3D) -> void:
	for node in bed.find_children("*", "MeshInstance3D", true, false):
		var mi := node as MeshInstance3D
		if mi.mesh == null: continue
		var fitted := ArrayMesh.new()
		var frame := global_transform.affine_inverse() * mi.global_transform
		var inverse := frame.affine_inverse()
		for surface in mi.mesh.get_surface_count():
			var arrays := mi.mesh.surface_get_arrays(surface)
			var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX].duplicate()
			for i in vertices.size():
				var p := frame * vertices[i]
				p.y += _farm_ground_offset(p.x,p.z)
				vertices[i] = inverse * p
			arrays[Mesh.ARRAY_VERTEX] = vertices
			var material := mi.mesh.surface_get_material(surface)
			if material is StandardMaterial3D and material.resource_name == "Cultivated_earth":
				material = material.duplicate()
				material.vertex_color_use_as_albedo = true
				material.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				var colors := PackedColorArray()
				for vertex in vertices:
					var p := frame * vertex
					var edge := .91-maxf(absf(p.x),absf(p.z))+.025*sin(p.x*33+p.z*21)
					colors.append(Color(1,1,1,clampf(edge/.17,0,1)))
				arrays[Mesh.ARRAY_COLOR] = colors
			fitted.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
			fitted.surface_set_material(surface,material)
		mi.mesh = fitted

func _add_crop_rows(stage: int) -> void:
	var path := "res://assets/models/props/farming/crop_stage_%d.glb" % stage
	if not ResourceLoader.exists(path):
		return
	var scene := load(path) as PackedScene
	if scene == null:
		return
	# Repeatable per-plot variation: clients and growth stages keep the same
	# planting positions without consuming the gameplay RNG.
	var visual_rng := RandomNumberGenerator.new()
	visual_rng.seed = hash(action_id)
	# Roots sit inside the continuous Blender ridge (crest about 8 cm,
	# scaled up with the bed). Three furrows hold a 3x3 planting grid.
	var plant_idx := 0
	for rx in [-0.527, 0.0, 0.527]:
		for rz in [-0.52, 0.0, 0.52]:
			var plant := scene.instantiate()
			plant.name = "CropPlant_%d" % plant_idx
			plant_idx += 1
			plant.position = Vector3(rx + visual_rng.randf_range(-0.022, 0.022), 0.030, rz + visual_rng.randf_range(-0.030, 0.030))
			plant.position.y += _farm_ground_offset(plant.position.x,plant.position.z)
			plant.rotation.y = visual_rng.randf_range(-PI, PI)
			plant.scale = Vector3.ONE * visual_rng.randf_range(1.45, 1.80)
			add_child(plant)
			_visual_children.append(plant)

func _wither_crop_rows() -> void:
	# Rotten crop: same mature plants, dried out brown.
	var dead := StandardMaterial3D.new()
	dead.albedo_color = Color(0.13, 0.085, 0.03)
	dead.roughness = 1.0
	var stack: Array = []
	for child in _visual_children:
		if is_instance_valid(child) and child.name.begins_with("CropPlant"):
			stack.append(child)
	while not stack.is_empty():
		var node = stack.pop_back()
		if node is MeshInstance3D:
			node.material_override = dead
			for si in range(node.mesh.get_surface_count() if node.mesh != null else 0):
				node.set_surface_override_material(si, dead)
		for child in node.get_children():
			stack.append(child)

func _clear_visual_children() -> void:
	for child in _visual_children:
		if is_instance_valid(child):
			child.queue_free()
	_visual_children.clear()

func _is_clothing() -> bool:
	if action_type == "pickup_item" and has_meta("item_type"):
		return str(get_meta("item_type")) == "clothing"
	return false

static func can_mine_with(tool: Item) -> bool:
	return tool != null and tool.item_type == "tool_pickaxe" and tool.item_name == "Pico" and not tool.is_broken()

func _player_has_axe(player) -> bool:
	if player == null or not player.has_method("get_held_item"):
		return false
	var held = player.get_held_item()
	if held == null:
		return false
	if held.item_type in ["tool_axe", "axe_tool"]:
		return true
	if str(held.item_name) in ["Hacha", "Hacha de piedra"]:
		return true
	return false

func _player_has_blade(player) -> bool:
	if player == null or not player.has_method("get_held_item"):
		return false
	var held = player.get_held_item()
	if held == null:
		return false
	if held.item_type == "weapon":
		return true
	if held.item_type in ["tool_axe", "axe_tool"]:
		return true
	if str(held.item_name) in ["Hacha", "Hacha de piedra", "Cuchillo de piedra", "Cuchillo de hueso", "Piedra afilada"]:
		return true
	return false

func _player_has_knife(player) -> bool:
	if player == null:
		return false
	if player.has_method("get_held_item"):
		var held = player.get_held_item()
		if held != null and str(held.item_name) in ["Cuchillo", "Cuchillo de piedra", "Cuchillo de hueso", "Piedra afilada", "Hacha", "Hacha de piedra"]:
			return true
	return false

func _is_rag_exempt() -> bool:
	if not has_meta("item_name"):
		return false
	return CraftingSystem.is_rag_exempt(str(get_meta("item_name")))
