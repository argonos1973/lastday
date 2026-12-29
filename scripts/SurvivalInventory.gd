extends PanelContainer

const Card = preload("res://scripts/InventoryCard.gd")
const Cargo = preload("res://scripts/InventoryCargo.gd")
const GameLang = preload("res://scripts/GameLang.gd")
const WorldActions = preload("res://scripts/WorldAction.gd")
const Optics = preload("res://scripts/FieldOptics.gd")
const Crafting = preload("res://scripts/CraftingSystem.gd")
var hud
var player
var vicinity: VBoxContainer
var equipment: VBoxContainer
var cargo: VBoxContainer
var weight: Label
var search: LineEdit
var menu: PopupMenu
var actions: Array[Callable] = []
var split_dialog: ConfirmationDialog
var split_amount: SpinBox
var split_item
var collapsed_compartments: Dictionary = {}
var signature := ""
var selected_filter := "all"
var refresh_pending := false
var _vicinity_timer := 0.0
var portrait: SubViewportContainer
var portrait_signature := ""
var portrait_focus := Vector3.ZERO
var portrait_yaw := 0.5
var portrait_dragging := false
const PICKUPS := WorldActions.HAND_PICKUPS + ["coat", "gut_wolf"]

func setup(owner_hud) -> void:
	hud = owner_hud
	player = hud.player
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	offset_left = 24
	offset_right = -24
	offset_top = 70
	offset_bottom = -65
	add_theme_stylebox_override("panel", style(Color(0.035, 0.042, 0.039, 0.96)))
	var layout := VBoxContainer.new()
	layout.add_theme_constant_override("separation", 12)
	add_child(layout)
	var bar := HBoxContainer.new()
	layout.add_child(bar)
	var title := text_label("INVENTARIO", 24)
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar.add_child(title)
	weight = text_label("", 16)
	bar.add_child(weight)
	var close := Button.new()
	close.text = "CERRAR  [TAB]"
	close.pressed.connect(hud.toggle_inventory)
	bar.add_child(close)
	var columns := HBoxContainer.new()
	columns.size_flags_vertical = Control.SIZE_EXPAND_FILL
	columns.add_theme_constant_override("separation", 16)
	layout.add_child(columns)
	vicinity = column(columns, "CERCANÍA", 0.8)
	equipment = column(columns, "SUPERVIVIENTE / EQUIPO", 0.9)
	var right := column(columns, "ALMACENAMIENTO", 1.5)
	search = LineEdit.new()
	search.placeholder_text = "Buscar objeto…"
	search.text_changed.connect(func(_value): request_refresh(true))
	right.add_child(search)
	var filters := OptionButton.new()
	for label in ["Todos los objetos", "Comida", "Agua", "Herramientas", "Armas", "Ropa", "Materiales", "Medicina"]:
		filters.add_item(label)
	filters.item_selected.connect(func(index):
		selected_filter = ["all", "food", "water", "tool", "weapon", "clothing", "resource", "medical"][index]
		request_refresh(true))
	right.add_child(filters)
	cargo = VBoxContainer.new()
	right.add_child(cargo)
	var footer := text_label("ARRASTRAR  mover / combinar     DOBLE CLIC  coger / usar     CLIC DERECHO  acciones", 13)
	footer.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	layout.add_child(footer)
	menu = PopupMenu.new()
	add_child(menu)
	menu.id_pressed.connect(func(id):
		if id >= 0 and id < actions.size():
			actions[id].call()
		request_refresh(true))
	split_dialog = ConfirmationDialog.new()
	split_dialog.title = "Separar pila"
	split_dialog.ok_button_text = "Separar"
	split_dialog.cancel_button_text = "Cancelar"
	var split_layout := VBoxContainer.new()
	split_layout.add_child(text_label("Unidades para la nueva pila", 16))
	split_amount = SpinBox.new()
	split_amount.min_value = 1
	split_amount.step = 1
	split_amount.custom_minimum_size.x = 280
	split_layout.add_child(split_amount)
	split_dialog.add_child(split_layout)
	add_child(split_dialog)
	split_dialog.confirmed.connect(func():
		if not player.inventory.split_stack(split_item, int(split_amount.value)):
			player.notice.emit("No se puede separar: revisa la cantidad y el espacio libre.")
		split_item = null
		request_refresh(true))
	visibility_changed.connect(func():
		if not visible:
			menu.hide()
			split_dialog.hide()
			split_item = null
		else:
			portrait_signature = ""
			request_refresh(true))
	request_refresh(true)

func style(color: Color) -> StyleBoxFlat:
	var result := StyleBoxFlat.new()
	result.bg_color = color
	result.set_border_width_all(1)
	result.border_color = Color(0.28, 0.31, 0.28)
	result.set_content_margin_all(10)
	return result

func text_label(value: String, font_size := 14) -> Label:
	var label := Label.new()
	label.text = value
	label.add_theme_font_size_override("font_size", font_size)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return label

func column(parent: Control, title: String, ratio: float) -> VBoxContainer:
	var outer := VBoxContainer.new()
	outer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	outer.size_flags_stretch_ratio = ratio
	parent.add_child(outer)
	outer.add_child(text_label(title, 17))
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	outer.add_child(scroll)
	var contents := VBoxContainer.new()
	contents.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	contents.add_theme_constant_override("separation", 8)
	scroll.add_child(contents)
	return contents

func _process(delta: float) -> void:
	if not visible:
		return
	_vicinity_timer += delta
	if _vicinity_timer >= 0.7:
		_vicinity_timer = 0.0
		request_refresh()

func _unhandled_key_input(event: InputEvent) -> void:
	if visible and event.is_pressed() and event.keycode == KEY_ESCAPE:
		hud.toggle_inventory()
		get_viewport().set_input_as_handled()

func request_refresh(force := false) -> void:
	if force:
		signature = ""
	if not refresh_pending:
		refresh_pending = true
		call_deferred("refresh")

func nearby() -> Array:
	var result: Array = []
	for action in WorldActions.get_nearby_interactables(player.global_position, 2.0):
		if reachable(action):
			result.append(action)
	if player != null and player.get_tree() != null:
		for node in player.get_tree().get_nodes_in_group("wildlife"):
			if reachable(node) and not result.has(node):
				result.append(node)
	result.sort_custom(func(a, b): return player.global_position.distance_squared_to(a.global_position) < player.global_position.distance_squared_to(b.global_position))
	return result

func _is_dead_wildlife_corpse(node) -> bool:
	return is_instance_valid(node) and not (node is WorldActions) and bool(node.get("_is_dead")) and not bool(node.get("_gutted")) and node.has_method("_corpse_item_name")

func reachable(action) -> bool:
	if not is_instance_valid(action) or action.is_queued_for_deletion():
		return false
	if _is_dead_wildlife_corpse(action):
		return player.global_position.distance_to(action.global_position) <= 2.4
	if not ("depleted" in action) or action.depleted or action.action_type not in PICKUPS or bool(action.get_meta("no_pickup", false)):
		return false
	if action.action_type == "gut_wolf" and bool(action.get_meta("gutted", false)):
		return false
	if player.global_position.distance_to(action.global_position) > 2.0:
		return false
	if action is WorldActions and action.can_take_in_hand():
		return InteractionRaycast.has_line_of_sight(player, action)
	# Do not collect through walls or the floor above/below the player.
	var query := PhysicsRayQueryParameters3D.create(player.global_position + Vector3.UP, action.global_position + Vector3.UP * 0.1)
	query.exclude = [player.get_rid()]
	var hit: Dictionary = player.get_world_3d().direct_space_state.intersect_ray(query)
	return hit.is_empty() or hit.get("collider") == action

func refresh() -> void:
	refresh_pending = false
	if not visible or menu.visible or split_dialog.visible or get_viewport().gui_is_dragging():
		return
	var ground := nearby()
	var state := str(player.inventory.to_array()) + str(player._equipped_slots) + str(player.get_held_item()) + str(player.equipped_backpack) + str(player._rifle_magazine) + ":" + str(player._rifle_reserve_ammo) + ":" + str(player._m4_magazine) + ":" + str(player._m4_reserve_ammo)
	state+=":"+str(player._shotgun_magazine)+":"+str(player._shotgun_reserve)
	for slot in range(2):
		state += str(player.get_back_item_data(slot))
	for action in ground:
		state += ":%s/%s" % [action.get_instance_id(), action.get_meta("item_quantity", 1)]
	state += search.text + selected_filter
	if state == signature:
		return
	signature = state
	# Keep the character preview alive while cargo/search changes.
	if portrait != null and portrait.get_parent() == equipment:
		equipment.remove_child(portrait)
	for parent in [vicinity, equipment, cargo]:
		for child in parent.get_children():
			parent.remove_child(child)
			child.queue_free()
	var carry_weight: float = player._get_total_carry_weight() if player.has_method("_get_total_carry_weight") else player.inventory.get_total_weight()
	var stored_count: int = player.inventory.get_stored_count() if player.inventory.has_method("get_stored_count") else player.inventory.items.size()
	weight.text = "%.1f / %.1f kg · %d / %d espacios" % [carry_weight, player.inventory.max_weight, stored_count, player.inventory.max_slots]
	var floor_card = make_card("Soltar al suelo", {}, "ground")
	floor_card.tooltip_text = "Arrastra aquí para soltar una unidad. Alcance de recogida: 2 m."
	vicinity.add_child(floor_card)
	for action in ground:
		var wlabel: String = str(action._corpse_item_name()) if _is_dead_wildlife_corpse(action) else str(action.display_name)
		var qty := int(action.get_meta("item_quantity", 1))
		if qty > 1:
			wlabel += " x%d" % qty
		vicinity.add_child(make_card(wlabel, {"world": action, "label": wlabel}, ""))
	if ground.is_empty():
		vicinity.add_child(text_label("No hay objetos al alcance."))
	var held = player.get_held_item()
	update_portrait()
	if portrait != null:
		equipment.add_child(portrait)
	equipment.add_child(text_label("MANOS", 16))
	equipment.add_child(make_card("Manos libres" if held == null else item_text(held, 1, true), {} if held == null else {"item": held, "label": held.item_name, "qty": 1, "from_hands": true}, "hands"))
	if held != null:
		button(equipment, "Guardar", func(): player._store_held_item(); request_refresh(true))
	equipment.add_child(text_label("EQUIPAMIENTO", 16))
	var equip_zone = make_card("Equipar", {}, "equipment")
	equip_zone.tooltip_text = "Arrastra ropa o una mochila aquí para equiparla."
	equipment.add_child(equip_zone)
	var equipment_grid := GridContainer.new()
	equipment_grid.columns = 2
	equipment.add_child(equipment_grid)
	for slot in ["head", "headlamp", "face", "torso", "chaleco", "hands", "legs", "feet", "backpack"]:
		var names := {"head": "Cabeza", "headlamp": "Frontal", "face": "Cara", "torso": "Torso", "chaleco": "Chaleco", "hands": "Guantes", "legs": "Piernas", "feet": "Pies", "backpack": "Mochila"}
		var item = player._equipped_item_for_slot(slot)
		equipment_grid.add_child(make_card(names[slot] if item == null else item.item_name, {} if item == null else {"item": item, "label": item.item_name}, "equip:" + slot))
	for slot in range(2):
		var data: Dictionary = player.get_back_item_data(slot)
		button(equipment, "Hombro %d · %s" % [slot + 1, data.get("name", "Vacío")], func():
			if str(data.get("name", "")).is_empty() and player.can_store_held_on_back():
				player.store_held_on_back(slot)
			else:
				player.use_back_item(slot)
			request_refresh(true))
	# Backpacks are equipment, not cargo slots. Show spares without assigning
	# them to their own storage or making them count against pocket capacity.
	var worn_bag = player._equipped_item_for_slot("backpack")
	var spare_grid: GridContainer
	for bag in player.inventory.items:
		if bag == null or bag.item_type != "backpack" or bag == worn_bag or bag == held or not matches_filter(bag):
			continue
		if spare_grid == null:
			cargo.add_child(text_label(GameLang.t("MOCHILAS DE REPUESTO", "SPARE BACKPACKS"), 14))
			spare_grid = GridContainer.new()
			spare_grid.columns = 3
			cargo.add_child(spare_grid)
		spare_grid.add_child(make_card(item_text(bag), {"item": bag, "label": bag.item_name}, ""))
	var containers := Cargo.compartments(player)
	var groups := Cargo.arrange(player.inventory.items, containers)
	if groups.has("overflow"):
		containers.append({"id": "overflow", "name": "SIN ESPACIO", "capacity": groups.overflow.size()})
	for container in containers:
		var items: Array = groups[container.id]
		var folded: bool = bool(collapsed_compartments.get(container.id, false)) and search.text.is_empty() and selected_filter == "all"
		var header = make_card("%s  %s   %d / %d" % ["▸" if folded else "▾", container.name, items.size(), container.capacity], {}, container.id)
		header.set_meta("compartment_header", container.id)
		header.tooltip_text = "Clic: plegar / desplegar. Arrastra aquí para guardar."
		cargo.add_child(header)
		if folded:
			continue
		var grid := GridContainer.new()
		grid.columns = 3
		grid.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		cargo.add_child(grid)
		var held_item = player.get_held_item()
		for item in items:
			if item == held_item and item.quantity <= 1:
				continue
			if matches_filter(item):
				var grid_payload := {"item": item, "label": item.item_name}
				if item == held_item:
					grid_payload["qty"] = item.quantity - 1
					grid_payload["held_remainder"] = true
				var card_qty: int = int(grid_payload.get("qty", item.quantity))
				grid.add_child(make_card(item_text(item, card_qty, item != held_item), grid_payload, container.id))
		if items.size() < container.capacity:
			var free_slot = make_card("+", {}, container.id)
			free_slot.tooltip_text = "Espacio libre: arrastra un objeto aquí."
			grid.add_child(free_slot)

func toggle_compartment(id: String) -> void:
	collapsed_compartments[id] = not bool(collapsed_compartments.get(id, false))
	request_refresh(true)

func item_text(item, qty_override: int = -1, show_held_tag: bool = true) -> String:
	var shown_q: int = qty_override if qty_override > 0 else int(item.quantity)
	var state: String = "EN MANOS · " if (show_held_tag and player.get_held_item() == item) else ""
	if _is_worn(item):
		state += "EQUIPADO · "
	if item.has_method("is_wet") and item.is_wet():
		state += "%s · " % item.wet_state_label()
	var extra_ammo := ""
	if item.item_type == "weapon_rifle" and player.has_method("get_rifle_info"):
		var ri: Dictionary = player.get_rifle_info(str(item.item_name))
		extra_ammo = "\nCargador: %d/%d · Cargadores: %d (%d balas) [R]" % [int(ri.get("magazine", 0)), int(ri.get("mag_size", 5)), int(ri.get("magazines_left", 0)), int(ri.get("reserve", 0))]
		if item.item_name==preload("res://scripts/Shotgun.gd").NAME:
			extra_ammo="\nCartuchos: %d/%d · Reserva: %d [R]"%[int(ri.magazine),int(ri.mag_size),int(ri.reserve)]
	elif item.item_name == "Chaleco táctico" and player.has_method("get_rifle_info"):
		var ri2: Dictionary = player.get_rifle_info()
		extra_ammo = "\n%d cargadores de fusil (%d balas)" % [int(ri2.get("magazines_left", 0)), int(ri2.get("reserve", 0))]
	elif item.item_type == "weapon_bow" and player.has_method("_count_inventory_arrows"):
		extra_ammo = "\nFlechas en inventario: %d" % int(player._count_inventory_arrows())
	return "%s%s\nx%d · %.2f kg · %d%%%s" % [state, item.item_name, shown_q, item.weight * float(shown_q), item.durability_pct() * 100, extra_ammo]

func matches_filter(item) -> bool:
	if not search.text.is_empty() and not search.text.to_lower() in item.item_name.to_lower():
		return false
	if selected_filter == "all":
		return true
	if selected_filter == "resource":
		return item.item_type in ["resource", "material", "misc", "seed", "battery"]
	if selected_filter == "clothing":
		return item.item_type in ["clothing", "backpack"]
	return str(item.item_type).begins_with(selected_filter)

func make_card(title: String, payload: Dictionary, destination: String):
	var card = Card.new()
	card.screen = self
	card.payload = payload
	card.destination = destination
	card.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	card.custom_minimum_size = Vector2(0, 32)
	var panel := style(Color(0.085, 0.10, 0.09, 0.95))
	panel.set_content_margin_all(6)
	card.add_theme_stylebox_override("panel", panel)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(details)
	var item = payload.get("item")
	if payload.has("world"):
		var action = payload.world
		if _is_dead_wildlife_corpse(action):
			item = preload("res://scripts/Item.gd").create(str(action._corpse_item_name()), "material", 8.0, 1)
		else:
			var types := {"pickup_torch": "tool_torch", "backpack_pickup": "backpack", "wolf_meat_raw": "food", "bird_meat_raw": "food", "axe_tool": "tool_axe", "hoe_tool": "tool_hoe", "shovel_tool": "tool_shovel", "hammer_tool": "tool_hammer", "pickaxe_tool": "tool_pickaxe", "matches_tool": "tool_matches", "gut_wolf": "material"}
			var type: String = types.get(action.action_type, str(action.get_meta("item_type", "resource")))
			var name: String = {"wood": "Tronco", "stone": "Piedra"}.get(action.action_type, str(action.get_meta("item_name", action.display_name)))
			item = preload("res://scripts/Item.gd").create(name, type, float(action.get_meta("item_weight", 8.0 if action.action_type == "gut_wolf" else 0.0)), int(action.get_meta("item_quantity", 1)))
			if action.has_meta("item_color") and (str(item.item_type) != "clothing" or PlayerController.clothing_accepts_color(str(item.item_name))):
				item.set_meta("clothing_color", action.get_meta("item_color"))
			item.set_meta("clothing_camo", bool(action.get_meta("item_camo", false)))
			item.wetness = float(action.get_meta("item_wetness", 0.0))
	if item != null:
		card.custom_minimum_size.x = 96
		var image := Control.new()
		image.custom_minimum_size.y = 78
		image.mouse_filter = Control.MOUSE_FILTER_IGNORE
		details.add_child(image)
		add_item_thumbnail(image, item)
		var shown_qty := int(payload.get("qty", item.quantity))
		if shown_qty > 1:
			var quantity := text_label("×%d" % shown_qty, 13)
			quantity.set_anchors_and_offsets_preset(Control.PRESET_TOP_RIGHT)
			quantity.grow_horizontal = Control.GROW_DIRECTION_BEGIN
			image.add_child(quantity)
		if payload.has("item") and not bool(payload.get("held_remainder", false)) and (player.get_held_item() == item or _is_worn(item)):
			panel.border_color = Color(0.65, 0.74, 0.43)
	var label := text_label(str(item.item_name) if item != null else title, 12 if item != null else 13)
	label.text_overrun_behavior = TextServer.OVERRUN_TRIM_ELLIPSIS
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER if item != null else HORIZONTAL_ALIGNMENT_LEFT
	if item != null and item.item_type == "weapon_rifle" and player.has_method("get_rifle_info"):
		var ri_card: Dictionary = player.get_rifle_info(str(item.item_name))
		label.text += ("\n%d/%d · %d cart." if item.item_name==preload("res://scripts/Shotgun.gd").NAME else "\n%d/%d · %d carg.") % [int(ri_card.get("magazine", 0)), int(ri_card.get("mag_size", 5)), int(ri_card.get("magazines_left", 0))]
	elif item != null and item.item_name == "Chaleco táctico" and player.has_method("get_rifle_info"):
		var ri_vest: Dictionary = player.get_rifle_info()
		label.text += "\n%d cargadores (%d)" % [int(ri_vest.get("magazines_left", 0)), int(ri_vest.get("reserve", 0))]
	elif item != null and item.item_type == "ammo":
		label.text += "\n%d balas" % maxi(1, int(item.use_value))
	if item != null and item.has_method("is_wet") and item.is_wet():
		label.text += "\n[%s]" % item.wet_state_label()
		label.add_theme_color_override("font_color", item.wet_state_color())
	details.add_child(label)
	if payload.has("item"):
		var condition := ProgressBar.new()
		condition.custom_minimum_size.y = 3
		condition.show_percentage = false
		condition.value = item.durability_pct() * 100.0
		condition.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var background := StyleBoxFlat.new()
		background.bg_color = Color(0.14, 0.15, 0.14)
		condition.add_theme_stylebox_override("background", background)
		var fill := StyleBoxFlat.new()
		fill.bg_color = Color(0.52, 0.62, 0.34) if condition.value > 50 else Color(0.77, 0.48, 0.25)
		condition.add_theme_stylebox_override("fill", fill)
		details.add_child(condition)
	var tip_qty: int = int(payload.get("qty", item.quantity)) if item != null else 1
	card.tooltip_text = (item_text(item, tip_qty, not bool(payload.get("held_remainder", false))) if payload.has("item") else title) + "\nDoble clic: usar · Clic derecho: opciones"
	return card

func add_item_thumbnail(parent: Control, item) -> void:
	var thumbnail = preload("res://scripts/ItemThumbnail3D.gd").new()
	thumbnail.detailed_still = true
	thumbnail.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	thumbnail.ready.connect(func():
		var paths: Array = []
		var scale_value := 1.0
		var item_pelt := str(item.get_meta("pelt_species", "")) if item.has_meta("pelt_species") else ""
		if item_pelt.is_empty() and str(item.item_name).begins_with("Piel de "):
			item_pelt = str(item.item_name).trim_prefix("Piel de ").strip_edges()
		if hud.main_node != null and hud.main_node.has_method("_get_drop_model_paths"):
			paths = hud.main_node._get_drop_model_paths(item.item_name, item.item_type, item_pelt)
			scale_value = hud.main_node._get_drop_scale(item.item_name, item.item_type)
		var colors: Dictionary = hud._clothing_thumbnail_colors(item) if item.item_type == "clothing" else {"tint": Color.TRANSPARENT, "camo": Color.TRANSPARENT, "pelt": item_pelt}
		var only_mesh := "shoes" if item.item_name == "Botas survival" else ""
		if not only_mesh.is_empty():
			colors.tint = Color(0.05, 0.05, 0.05)
		thumbnail.set_model(paths, scale_value, Vector3.ZERO, 1.0, only_mesh, colors.tint, colors.camo, str(colors.get("pelt", "")), "rag" if item.item_name == "Trapos" else str(item.item_name))
		thumbnail._viewport.render_target_update_mode = SubViewport.UPDATE_ONCE
	, CONNECT_ONE_SHOT)
	parent.add_child(thumbnail)

func update_portrait() -> void:
	if player.third_person_model == null:
		return
	var held = player.get_held_item()
	var current: String = str(player.third_person_model.get_instance_id()) + str(player._equipped_slots) + player.equipped_backpack + str(player.inventory.to_array())
	current += str(held.to_dict()) if held != null else ""
	for slot in range(2):
		current += str(player.get_back_item_data(slot))
	if portrait != null and portrait_signature == current:
		return
	if portrait != null:
		portrait.queue_free()
	portrait_signature = current
	portrait = preload("res://scripts/ItemThumbnail3D.gd").new()
	portrait.detailed_still = true
	portrait.custom_minimum_size = Vector2(0, 290)
	equipment.add_child(portrait)
	portrait.mouse_filter = Control.MOUSE_FILTER_STOP
	portrait.tooltip_text = "Arrastra para girar y ver el equipo."
	portrait.gui_input.connect(_portrait_input)
	var model: Node3D = player.third_person_model.duplicate(0)
	model.process_mode = Node.PROCESS_MODE_DISABLED
	# Conserva los accesorios en tiempo real (sockets de manos/espalda,
	# attachments de rifle y overlays de caña), sin usarlos para encuadrar.
	# Solo se retiran luces y colisiones del duplicado del retrato.
	# El cuerpo, la ropa y el equipo mantienen su estado visual real.
	var removable: Array = []
	for node in model.find_children("*", "", true, false):
		if node is Light3D or node is CollisionObject3D:
			removable.append(node)
	for node in removable:
		if is_instance_valid(node) and node.get_parent() != null:
			node.get_parent().remove_child(node)
			node.free()
	portrait._model_root.add_child(model)
	model.rotation = Vector3.ZERO
	model.visible = true
	# El duplicado congela la pose que el personaje tenia al abrir el panel
	# (mitad de zancada, agachado, apuntando...). Reproduce un frame del idle
	# para que el retrato siempre salga de pie, como pide el diseño.
	var portrait_skel: Skeleton3D = player._find_skeleton(model)
	# Los IK/agarre del duplicado resuelven contra marcadores que traen la
	# transform del mundo real: desactivarlos para que la pose idle quede limpia.
	for modifier in model.find_children("*", "SkeletonModifier3D", true, false):
		(modifier as SkeletonModifier3D).active = false
	if portrait_skel != null:
		# Reset al rest pose primero: los huesos que la anim de idle no cubra
		# (dedos, cadera, overrides de IK/aiming) quedan de pie, no en la pose
		# vieja que traia el duplicado.
		portrait_skel.clear_bones_global_pose_override()
		for i in range(portrait_skel.get_bone_count()):
			var rest := portrait_skel.get_bone_rest(i)
			portrait_skel.set_bone_pose_position(i, rest.origin)
			portrait_skel.set_bone_pose_rotation(i, rest.basis.get_rotation_quaternion())
			portrait_skel.set_bone_pose_scale(i, rest.basis.get_scale())
	var portrait_ap: AnimationPlayer = null
	for node in model.find_children("*", "AnimationPlayer", true, false):
		portrait_ap = node as AnimationPlayer
		break
	if portrait_ap != null:
		var idle_name := str(player._rifle_idle_animation) if (player._has_rifle_equipped() and not str(player._rifle_idle_animation).is_empty()) else str(player.third_person_idle_animation)
		if not idle_name.is_empty() and portrait_ap.has_animation(idle_name):
			portrait_ap.play(idle_name)
			portrait_ap.seek(0.4, true)
			portrait_ap.pause()
	# Los accesorios (sombrero, mochila, sockets de manos) duplican el
	# transform que tenian al abrir el panel — con el personaje sentado
	# salen desplazados del cuerpo idle. Recolocarlos sobre el esqueleto
	# del duplicado ya posado.
	if portrait_skel != null:
		portrait_skel.force_update_all_bone_transforms()
		player._sync_posed_attachments(model, portrait_skel)
	# El rifle/M4 en mano va con WeaponOffset en top_level resuelto por IK
	# cada frame: el duplicado conserva la transform del mundo real y el arma
	# saldria fuera del encuadre. Re-sentarlo sobre la pose idle del esqueleto.
	if player.pose_rifle_for_portrait(model, portrait_skel):
		# La correa se hornea en espacio del modelo con los extremos anclados
		# a la posicion viva del arma; al re-sentar el rifle quedarian
		# flotando, asi que se ocultan en el retrato.
		for strap_name in ["ProceduralStrapMesh", "RifleSlingHardware"]:
			var strap := model.find_child(strap_name, true, false) as Node3D
			if strap != null:
				strap.visible = false
	for mesh in model.find_children("*", "MeshInstance3D", true, false):
		mesh.layers = 1
	# Los meshes del personaje son skinned: su AABB estatico esta en escala
	# centimetros y _frame_camera no sirve. El encuadre sale de la pose real
	# de los huesos del esqueleto.
	var box := AABB()
	var first_bone := true
	var skel: Skeleton3D = player._find_skeleton(model)
	if skel != null:
		for i in range(skel.get_bone_count()):
			var bone_pos: Vector3 = skel.to_global(skel.get_bone_global_pose(i).origin)
			if first_bone:
				box = AABB(bone_pos, Vector3.ZERO)
				first_bone = false
			else:
				box = box.expand(bone_pos)
	var cam: Camera3D = portrait._cam
	if first_bone:
		box = AABB(Vector3(-0.4, -0.95, -0.4), Vector3(0.8, 1.9, 0.8))
	box = box.grow(0.06)
	# El hueso de la cabeza nace en el cuello: la coronilla queda ~0.2 m arriba.
	box.size.y += 0.2
	portrait_focus = box.get_center()
	cam.size = maxf(box.size.y, 0.8)
	cam.near = 0.05
	cam.far = 20.0
	_position_portrait_camera()
	equipment.remove_child(portrait)

func _position_portrait_camera() -> void:
	var cam: Camera3D = portrait._cam
	cam.position = portrait_focus + Vector3(sin(portrait_yaw), 0.18, cos(portrait_yaw)).normalized() * 4.5
	cam.look_at(portrait_focus, Vector3.UP)
	portrait._viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func _portrait_input(event: InputEvent) -> void:
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT:
		portrait_dragging = event.pressed
		portrait.accept_event()
	elif event is InputEventMouseMotion and portrait_dragging and (event.button_mask & MOUSE_BUTTON_MASK_LEFT) != 0:
		portrait_yaw -= event.relative.x * 0.012
		_position_portrait_camera()
		portrait.accept_event()

func button(parent: Control, title: String, action: Callable) -> void:
	var control := Button.new()
	control.text = title
	control.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	control.pressed.connect(action)
	parent.add_child(control)

func _is_worn(item) -> bool:
	if item.item_type == "backpack":
		return item == player._equipped_item_for_slot("backpack")
	return not str(item.get_meta("equipped_slot", "")).is_empty()

func can_transfer(data: Dictionary, destination: String, target: Dictionary) -> bool:
	if data.has("world"):
		if not reachable(data.world):
			return false
		if destination == "hands":
			return data.world is WorldActions and data.world.can_take_in_hand()
		if destination == "equipment" or destination.begins_with("equip:"):
			return true
		return destination in Cargo.compartments(player).map(func(c): return c.id)
	if not data.has("item") or data.item == null:
		return false
	var item = data.item
	if not player.inventory.items.has(item):
		if player.get_held_item() == item:
			if destination == "ground":
				return true
			if destination in Cargo.compartments(player).map(func(c): return c.id):
				return player.inventory.get_stored_count() < player.inventory.max_slots and player.inventory.get_total_weight() + item.weight <= player.inventory.max_weight
		return false
	if item.item_type == "backpack" and destination in ["equipment", "equip:backpack"]:
		return player.can_equip_backpack(item.item_name)
	if destination.begins_with("equip:"):
		var slot := destination.trim_prefix("equip:")
		return item.item_type == "clothing" and player.CLOTHING_SLOTS.get(item.item_name, "") == slot
	if destination == "equipment":
		return (item.item_type == "clothing" and player.CLOTHING_SLOTS.has(item.item_name)) or player.can_store_item_on_back(item)
	if destination == "hands":
		return not _is_worn(item)
	if destination == "ground":
		return true
	if bool(data.get("from_hands", false)) and destination in Cargo.compartments(player).map(func(c): return c.id):
		if destination == item.cargo_location:
			return true
		return Cargo.can_move(item, destination, player.inventory, Cargo.compartments(player))
	if target.has("item") and player.inventory.items.has(target.item) and target.item != item and target.item.can_stack_with(item, true):
		return true
	return Cargo.can_move(item, destination, player.inventory, Cargo.compartments(player))

func transfer(data: Dictionary, destination: String, target: Dictionary) -> void:
	if not can_transfer(data, destination, target):
		return
	if data.has("world"):
		if destination == "hands":
			collect(data.world, true)
		elif (destination == "equipment" or destination.begins_with("equip:")) and not _is_dead_wildlife_corpse(data.world):
			if reachable(data.world):
				data.world.interact(player)
		else:
			var prev_items: Array = player.inventory.items.duplicate()
			collect(data.world)
			if destination in Cargo.compartments(player).map(func(c): return c.id):
				for added_item in player.inventory.items:
					if not prev_items.has(added_item):
						Cargo.move(added_item, destination, player.inventory, Cargo.compartments(player))
						break
	elif destination == "ground":
		if bool(data.get("from_hands", false)):
			player._drop_held_item()
		elif player.inventory.items.has(data.item):
			player.drop_inventory_item(player.inventory.items.find(data.item))
		else:
			player._drop_held_item()
	elif destination == "hands":
		player._select_held_item(player.inventory.items.find(data.item))
	elif destination == "equipment" or destination.begins_with("equip:"):
		equip(data.item)
	elif bool(data.get("from_hands", false)) and destination in Cargo.compartments(player).map(func(c): return c.id):
		if not player.inventory.items.has(data.item):
			player._store_held_item()
			var stored_idx: int = player.inventory.items.find(data.item)
			if stored_idx >= 0:
				Cargo.move(data.item, destination, player.inventory, Cargo.compartments(player))
		else:
			if data.item.quantity > 1 and destination != data.item.cargo_location:
				if player.inventory.split_stack(data.item, 1):
					Cargo.move(player.inventory.items.back(), destination, player.inventory, Cargo.compartments(player))
			elif destination != data.item.cargo_location:
				Cargo.move(data.item, destination, player.inventory, Cargo.compartments(player))
			player._store_held_item()
	elif bool(data.get("held_remainder", false)) and destination in Cargo.compartments(player).map(func(c): return c.id):
		if destination != data.item.cargo_location and data.item.quantity > 1:
			var rem_qty: int = data.item.quantity - 1
			if player.inventory.split_stack(data.item, rem_qty):
				Cargo.move(player.inventory.items.back(), destination, player.inventory, Cargo.compartments(player))
			else:
				Cargo.move(data.item, destination, player.inventory, Cargo.compartments(player))
	elif target.has("item") and target.item != data.item and target.item.can_stack_with(data.item, true):
		# Store a held source before removing its resource during merge.
		if player.get_held_item() == data.item:
			player._store_held_item()
		player.inventory.combine_stack(data.item, target.item)
	elif not Cargo.move(data.item, destination, player.inventory, Cargo.compartments(player)):
		player.notice.emit("Ese compartimento está lleno.")
	request_refresh(true)

func collect(action, in_hand := false) -> void:
	if reachable(action):
		if in_hand:
			if action is WorldActions and action.can_take_in_hand():
				action.collect(player, true)
		else:
			action.collect(player)
	request_refresh(true)

func equip(item) -> void:
	if player.get_held_item() == item and player.can_store_held_on_back():
		player.store_held_on_back()
		request_refresh(true)
		return
	if not player.inventory.items.has(item):
		return
	if item.item_type == "clothing":
		player.equip_clothing(item.item_name, item.get_meta("clothing_color", Color(0, 0, 0, 0)), item)
	elif item.item_type == "backpack":
		player.equip_inventory_backpack(item)
	elif player.can_store_item_on_back(item):
		player._select_held_item(player.inventory.items.find(item))
		player.store_held_on_back()
	request_refresh(true)

func activate(data: Dictionary) -> void:
	if data.has("world"):
		collect(data.world)
	elif data.has("item") and player.inventory.items.has(data.item):
		var item = data.item
		var is_worn := _is_worn(item)
		if item.item_type == "clothing":
			if is_worn:
				player.unequip_clothing(item.item_name)
			else:
				equip(item)
		elif item.item_type == "backpack":
			if is_worn:
				var idx_bp: int = player.inventory.items.find(item)
				if idx_bp >= 0:
					player.drop_inventory_item(idx_bp)
			else:
				equip(item)
		elif item.item_type == Optics.TYPE:
			hud.toggle_inventory()
			player._use_inventory_index(player.inventory.items.find(item))
		elif player.get_held_item() == item and item.item_type in ["food", "water", "medical"]:
			player._use_inventory_index(player.inventory.items.find(item))
			hud.toggle_inventory()
		else:
			player._select_held_item(player.inventory.items.find(item))
	request_refresh(true)

func open_split(item) -> void:
	if not player.inventory.items.has(item) or item.quantity < 2:
		return
	split_item = item
	split_dialog.title = "Separar: " + str(item.item_name)
	split_amount.max_value = item.quantity - 1
	split_amount.value = maxi(1, item.quantity / 2)
	split_dialog.popup_centered()
	split_amount.get_line_edit().grab_focus()
	split_amount.get_line_edit().select_all()

func add_action(title: String, callback: Callable) -> void:
	menu.add_item(title, actions.size())
	actions.append(callback)

func _add_recipe_actions_for(item_name: String, item_type: String) -> void:
	if item_name.is_empty():
		return
	var ground_items: Array = []
	if hud != null and hud.main_node != null and hud.main_node.has_method("get_nearby_ground_items"):
		ground_items = hud.main_node.get_nearby_ground_items(player.global_position, 5.5)
	var all_inv: Array = player.inventory.items.duplicate() if player.inventory != null else []
	var held_item = player.get_held_item() if player.has_method("get_held_item") else null
	if held_item != null and not all_inv.has(held_item):
		all_inv.append(held_item)
	for t in player.get_ground_crafting_tools():
		if t != null and not all_inv.has(t):
			all_inv.append(t)
	for recipe in Crafting.get_recipes_for_item(item_name, item_type):
		if Crafting._can_craft(recipe, player.inventory.items):
			add_action("Combinar: " + Crafting.get_recipe_label(recipe), func(): hud.toggle_inventory(); player.craft_recipe(recipe, false))
		elif Crafting.can_craft_with_ground(recipe, all_inv, ground_items):
			add_action("Combinar: " + Crafting.get_recipe_label(recipe), func(): hud.toggle_inventory(); player.craft_recipe(recipe, true))

func open_actions(data: Dictionary, position_on_screen: Vector2) -> void:
	menu.clear()
	actions.clear()
	var hand_label := GameLang.t("Coger en la mano", "Take in hand")
	if data.has("world"):
		var w_action = data.world
		if not is_instance_valid(w_action):
			return
		if w_action is WorldActions and w_action.can_eat_from_ground() and reachable(w_action):
			# Do not collect first, or re-target through the camera: the user
			# chose this particular card. It can disappear while the menu is open.
			add_action(w_action.ground_eat_label(), func():
				if reachable(w_action) and player.eat_from_ground(w_action):
					hud.toggle_inventory())
		add_action(GameLang.t("Recoger", "Pick up"), func(): collect(w_action))
		if w_action is WorldActions:
			if w_action.can_take_in_hand() and reachable(w_action):
				add_action(hand_label, func(): collect(w_action, true))
			var w_name: String = {"wood": "Tronco", "stone": "Piedra"}.get(str(w_action.action_type), str(w_action.get_meta("item_name", "")))
			var w_type: String = str(w_action.get_meta("item_type", "resource"))
			if not w_name.is_empty():
				_add_recipe_actions_for(w_name, w_type)
	elif data.has("item"):
		var item = data.item
		if not player.inventory.items.has(item):
			if player.get_held_item() == item:
				if item.item_type == "weapon_rifle" and player.has_method("_reload_rifle"):
					add_action("Recargar fusil [R]", func():
						hud.toggle_inventory()
						player._reload_rifle())
				if player.can_store_held_on_back():
					add_action("Colgar en la espalda", func(): player.store_held_on_back(); request_refresh(true))
				_add_recipe_actions_for(str(item.item_name), str(item.item_type))
				add_action("Guardar en inventario", func(): player._store_held_item())
				add_action("Soltar", func(): player._drop_held_item())
		else:
			if player.get_held_item() != item and not _is_worn(item):
				add_action(hand_label, func(): player._select_held_item(player.inventory.items.find(item)))
			if item.item_type == Optics.TYPE:
				add_action(GameLang.t("Usar prismáticos", "Use binoculars"), func(): activate({"item": item}))
			if item.item_type == "weapon_rifle" and player.has_method("_reload_rifle"):
				add_action("Recargar fusil [R]", func():
					if player.get_held_item() != item:
						player._select_held_item(player.inventory.items.find(item))
					hud.toggle_inventory()
					player._reload_rifle())
			var is_worn := _is_worn(item)
			if item.item_type in ["clothing", "backpack"] and not is_worn:
				add_action("Equipar", func(): equip(item))
			if item.item_type == "clothing" and is_worn:
				if item.item_name == GameConst.HEADLAMP_ITEM_NAME:
					add_action("Encender / apagar [L]", func(): player._toggle_flashlight(); request_refresh(true))
				add_action("Quitar prenda", func(): player.unequip_clothing(item.item_name))
			if player.get_held_item() == item:
				add_action("Guardar en inventario", func(): player._store_held_item())
			if item.item_type == "tool_torch":
				add_action("Encender / apagar", func():
					player._select_held_item(player.inventory.items.find(item))
					player._toggle_flashlight())
			if item.quantity > 1:
				add_action("Separar unidades…", func(): open_split(item))
			if player.can_store_item_on_back(item):
				add_action("Colgar en la espalda", func():
					player._select_held_item(player.inventory.items.find(item))
					player.store_held_on_back())
			if item.item_type in ["ammo","ammo_shell"]:
				add_action("Guardar cartuchos" if item.item_type=="ammo_shell" else "Cargar en el fusil", func():
					player._use_inventory_index(player.inventory.items.find(item)))
			if (item.item_type in ["weapon", "tool_axe"] or str(item.item_name) in ["Cuchillo", "Cuchillo de piedra", "Cuchillo de hueso", "Hacha", "Hacha de piedra", "Lanza", "Lanza de hueso", "Palo afilado"]) and float(item.durability) < float(item.max_durability) and player.inventory.has_item_name("Piedra", 1):
				add_action("Afilar con piedra (+40% durabilidad)", func():
					if player.inventory.consume_item_name("Piedra", 1):
						item.durability = minf(float(item.max_durability), float(item.durability) + float(item.max_durability) * 0.40)
						player.inventory.changed.emit()
						player.notice.emit("Afilas %s con una piedra." % str(item.item_name))
						request_refresh(true))
			if item.item_type in ["food", "water", "medical"]:
				add_action("Comer" if item.item_type == "food" else ("Beber" if item.item_type == "water" else "Aplicar"), func():
					var index: int = player.inventory.items.find(item)
					if index < 0:
						return
					if player._is_sailing():
						player._consume_aboard(item)
						hud.toggle_inventory()
						return
					player._select_held_item(index)
					hud.toggle_inventory()
					# One click actually consumes: route straight to the held
					# eat/drink path once the item is in the hands.
					if player.get_held_item() == item and player.hands != null and player.hands.has_item_in_hands():
						if item.item_type == "food":
							player._eat_held_item()
						elif item.item_type == "water":
							player._drink_held_item()
						else:
							player._use_inventory_index(player.inventory.items.find(item))
					else:
						player._use_inventory_index(player.inventory.items.find(item)))
			_add_recipe_actions_for(str(item.item_name), str(item.item_type))
			add_action("Soltar una unidad", func():
				var index: int = player.inventory.items.find(item)
				if index >= 0:
					player.drop_inventory_item(index))
	menu.position = Vector2i(position_on_screen)
	menu.popup()
