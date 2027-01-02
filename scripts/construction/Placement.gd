extends CanvasLayer
## Local choices only. A ghost has no bodies and an accepted order does not
## change the scene until the host publishes the finished part.
const Book = preload("res://scripts/construction/Catalog.gd")
const Assembly = preload("res://scripts/construction/Assembly.gd")
const Access = preload("res://scripts/construction/Access.gd")
const Lang = preload("res://scripts/GameLang.gd")
const INK := Color(.94,.94,.86)
const LIME := Color(.73,.83,.5)
const MUTED := Color(.69,.75,.68)
const WARN := Color(.99,.72,.4)
var site
var world
var actor
var hud
var panel: PanelContainer
var list: VBoxContainer
var detail: VBoxContainer
var tab := 0
var selected := ""
var pin: LineEdit
var ghost: Node3D
var guide: Label
var payload: Label
var _box_route: Label
var _box_warning: Label
var _box_button: Button
var tint := StandardMaterial3D.new()
var order := {}
var turn := 0
var side := 0
var level := 0
var distance := 3.
var sites := []
var index := 0
var _refresh_in := 0.
var _mesh_key := ""

func _ready() -> void:
	layer = 14
	site = get_parent()
	world = site.world
	actor = world.player
	hud = world.hud
	tint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	tint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	set_process(false)

func _label(parent: Node, text: String, size := 15, color := INK) -> Label:
	return hud._craft_label(parent,text,size,color)

func _button(parent: Node, title: String, callback: Callable, current := false) -> Button:
	var btn: Button = hud._craft_button(title)
	btn.pressed.connect(callback)
	btn.custom_minimum_size.x = 0
	btn.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	if current:
		btn.add_theme_stylebox_override("normal",btn.get_theme_stylebox("hover"))
	parent.add_child(btn)
	return btn

func _box(parent: Node, margin := 10) -> VBoxContainer:
	var col := VBoxContainer.new()
	col.add_theme_constant_override("separation",margin)
	col.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(col)
	return col

func _scroll(parent: Control, width := 0.) -> VBoxContainer:
	var scroll := ScrollContainer.new()
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	if width>0:
		scroll.custom_minimum_size.x = width
	else:
		scroll.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(scroll)
	return _box(scroll,6)

func _window(width: float, height: float, modal := true) -> VBoxContainer:
	close(false)
	var screen := get_viewport().get_visible_rect().size
	panel = PanelContainer.new()
	var frame: StyleBoxFlat = hud._panel_style(Color(.057,.084,.066,.98),Color(.36,.46,.26),1)
	frame.set_content_margin_all(20)
	panel.add_theme_stylebox_override("panel",frame)
	panel.size = Vector2(minf(screen.x-24,width),minf(screen.y-30,height))
	panel.position = (screen-panel.size)*.5 if modal else Vector2(24,100)
	add_child(panel)
	if modal:
		actor.set_meta("construction_modal",true)
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	actor._fire_button_held = false
	set_process(true)
	return _box(panel)

func close(recapture := true) -> void:
	if is_instance_valid(pin):
		pin.clear()
		pin.release_focus()
	pin = null
	payload = null
	_box_route = null
	_box_warning = null
	_box_button = null
	if is_instance_valid(panel):
		panel.hide()
		panel.queue_free()
	panel = null
	if is_instance_valid(ghost):
		ghost.hide()
		ghost.queue_free()
	ghost = null
	_mesh_key = ""
	order = {}
	if is_instance_valid(actor):
		actor.remove_meta("construction_modal")
		actor.remove_meta("construction_preview")
		if recapture:
			actor._capture_mouse()
	set_process(false)

func handle(event: InputEvent) -> bool:
	if not is_instance_valid(actor) or actor.is_dead:
		return false
	var pressed: bool = event is InputEventKey and event.pressed and not event.echo
	# Keep K on the same order even while the server is acknowledging it.
	if site._working or site._inventory_locked:
		if pressed and event.keycode == KEY_K:
			site.cancel()
		return not event is InputEventMouseMotion
	var rope := str(actor.get_meta("construction_tow",""))
	if not rope.is_empty():
		if pressed and event.keycode == KEY_F and site.rows.has(rope):
			site.interact(site.rows[rope])
		return not event is InputEventMouseMotion
	# Q works with sprint held. In a preview Q/E still change bays.
	var shortcut := pressed and event.is_action_pressed("toggle_construction",false,true)
	if is_instance_valid(panel):
		if pressed and (event.keycode in [KEY_F6,KEY_K] or (shortcut and not is_instance_valid(ghost))):
			close()
			return true
		if is_instance_valid(ghost):
			if event is InputEventMouseMotion:
				return false
			if pressed:
				match event.keycode:
					KEY_R:
						turn = (turn+1)%24
						side = (side+1)%4
					KEY_Q,KEY_E:
						index = posmod(index+(-1 if event.keycode==KEY_Q else 1),maxi(1,sites.size()))
					KEY_ENTER,KEY_KP_ENTER:
						_update_ghost(true)
						return true
			if event is InputEventMouseButton and event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
				var step := 1 if event.button_index==MOUSE_BUTTON_WHEEL_UP else -1
				if selected in Book.ROOTS:
					distance = clampf(distance+step*.25,1.75,3.5)
				else:
					level = clampi(level+step,0,2)
			_refresh_in = 0
			return true
		# Pass typing to the focused PIN field, not to chat or quick slots.
		if is_instance_valid(pin) and pressed and event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
			_submit_code()
			return true
		if is_instance_valid(_box_button) and pressed and event.keycode in [KEY_ENTER,KEY_KP_ENTER]:
			_take_box()
			return true
		if event is InputEventKey:
			if not is_instance_valid(pin) or not pin.has_focus():
				return true
			# F may be the very keystroke which opened this dialog. Do not
			# insert it, open chat, or let Tab bring up the inventory.
			return not ((event.unicode>=48 and event.unicode<=57) or event.keycode in
				[KEY_BACKSPACE,KEY_DELETE,KEY_LEFT,KEY_RIGHT,KEY_HOME,KEY_END])
		return false
	if not shortcut or is_instance_valid(actor.rowing_boat) or actor.is_sleeping or hud.chat_open \
			or hud.inventory_visible or hud.players_list_visible or world._loot_panel!=null \
			or world._wolf_menu!=null or world.has_node("ShelterPlacement"):
		return false
	if world._backpack_panel!=null:
		if not is_instance_valid(world._backpack_action) or world._backpack_action.action_type!="vehicle_trunk" or not site.fit(actor):
			return false
		open_cargo()
	elif site.supplies.trunk(actor)!=null:
		_page(Book.SECTIONS.size())
	else:
		if site.supplies.box_in_reach(actor.global_position):
			tab = 0
			selected = "Tools"
		open()
	return true

func _process(delta: float) -> void:
	if not is_instance_valid(actor) or actor.is_dead or not is_instance_valid(hud):
		close()
		return
	if is_instance_valid(ghost):
		_refresh_in -= delta
		if _refresh_in<=0.:
			_update_ghost()
	elif is_instance_valid(payload):
		_refresh_in -= delta
		if _refresh_in<=0.:
			_refresh_in = .3
			var vehicle = site.supplies.trunk(actor)
			if vehicle == null:
				close()
				return
			_show_payload(vehicle)
			if is_instance_valid(_box_button):
				_show_boxes()
	elif is_instance_valid(_box_route):
		_refresh_in -= delta
		if _refresh_in <= 0.:
			_refresh_in = .5
			_show_boxes()

func open_cargo() -> void:
	world._close_backpack_ui()
	_page(Book.SECTIONS.size())

func open() -> void:
	if actor.is_sitting or actor.is_prone:
		actor.notice.emit(Lang.t("Da un paso para levantarte y pulsa Q.","Take a step to stand up, then press Q."))
		return
	if not site.fit(actor) or actor.is_performing_interruptible_action() or site._pending or actor._g_holding or actor._optics != null:
		actor.notice.emit(Lang.t("Ponte en pie y termina la acción actual.","Stand up and finish your current action."))
		return
	if hud.craft_panel_visible:
		hud.toggle_craft_panel(false)
	var col := _window(944,594)
	var heading := HBoxContainer.new()
	col.add_child(heading)
	var title := _box(heading,3)
	title.size_flags_stretch_ratio = 4.
	_label(title,Lang.t("VALDEBRUMA   /   CUADERNO DE OBRA","VALDEBRUMA   /   FIELD MANUAL"),12,LIME)
	_label(title,Lang.t("Construcción", "Construction"),26)
	_button(heading,Lang.t("Cerrar  [Q]","Close  [Q]"),close)
	var nav := HBoxContainer.new()
	col.add_child(nav)
	var names := [Lang.t("Materiales","Materials"),Lang.t("Casa","House"),Lang.t("Atalaya","Watchtower"),
		Lang.t("Cerca y redes","Fence & nets"),Lang.t("Cierres y obra","Locks & repairs"),Lang.t("Carga y llaves","Cargo & keys")]
	for i in names.size():
		_button(nav,names[i],_page.bind(i),tab==i)
	col.add_child(HSeparator.new())
	var pair := HBoxContainer.new()
	pair.size_flags_vertical = Control.SIZE_EXPAND_FILL
	pair.add_theme_constant_override("separation",22)
	col.add_child(pair)
	list = _scroll(pair,minf(310.,panel.size.x*.38))
	detail = _scroll(pair)
	if tab==Book.SECTIONS.size():
		_cargo()
	else:
		var group: Array = Book.SECTIONS[tab]
		if selected not in group:
			selected = group[0]
		for op in group:
			var btn := _button(list,Book.title(op),_select.bind(op))
			btn.name = op
			btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
		_select(selected)
	col.add_child(HSeparator.new())
	_label(col,Lang.t("F   Enganchar / soltar     ·     K   Cerrar o cancelar     ·     Solo se gasta material al terminar.",
		"F   Haul / release     ·     K   Close or cancel     ·     Supplies are only spent on completion."),13,MUTED)

func _page(i: int) -> void:
	tab = i
	open()

func _near() -> Array:
	var parts := []
	for part in site.rows.values():
		if not part.has("cargo") and actor.global_position.distance_to(part.pos)<9.5 and site.rules.alive(part):
			parts.append(part)
	parts.sort_custom(func(a,b): return actor.global_position.distance_squared_to(Book.anchor(a))<actor.global_position.distance_squared_to(Book.anchor(b)))
	return parts

func _select(op: String) -> void:
	selected = op
	_box_route = null
	_box_warning = null
	_box_button = null
	for btn in list.get_children():
		btn.modulate = Color.WHITE if btn.name==op else Color(.83,.86,.79)
		btn.text = ("   >    " if btn.name==op else "         ")+Book.title(str(btn.name))
	for child in detail.get_children():
		detail.remove_child(child)
		child.queue_free()
	var recipe: Array = Book.RECIPES[op]
	_label(detail,Book.title(op),22)
	if op=="Tools":
		_box_controls()
		_label(detail,Lang.t("Ponte de pie a menos de 8 m. La caja queda a tus pies, no en la mochila. Con las manos libres, pulsa F para arrastrarla.",
			"Stand within 8 m. The toolbox appears at your feet, not in your pack. With empty hands, press F to haul it."),15)
		detail.add_child(HSeparator.new())
		_label(detail,Book.list(Book.STOCK),14,LIME)
		_label(detail,Lang.t("Ciudad, La Veta, La Ferrera y Aserradero · Reposición: 30 min.",
			"Ciudad, La Veta, La Ferrera and Aserradero · Restock: 30 min."),13,MUTED)
		return
	var price: Dictionary = {} if op=="Repair" else recipe[3]
	var span := Lang.t(" por apoyo"," per post") if op in Book.GROUND else ""
	_label(detail,("%d s" % recipe[2])+("     /     "+Book.list(price)+span if not price.is_empty() else ""),15,LIME)
	var notes := [
		Lang.t("Deja la caja en el suelo junto al tajo. Corta las trozas con su serrucho (30 s), en un banco (20 s) o en el aserradero (10 s).",
			"Leave the box on the ground near your work. Saw a log with its handsaw (30 s), at a bench (20 s) or at the mill (10 s)."),
		Lang.t("Cimiento de cuatro apoyos → suelo → pilares y vigas. Cierra cada cara por separado. El marco recibe una hoja; añade el cierre después. Elige Ampliar para compartir apoyos.",
			"Four footings → floor → posts and beams. Close each side separately. Hang a door in its frame before adding a lock. Extend to share footings."),
		Lang.t("Refuerza tres caras por planta. Plataforma con hueco para la escala o maciza para la escalera exterior. Abre la trampilla con F. Sube o baja con las flechas.",
			"Brace three sides per level. Use a hatch platform for a ladder, a solid deck for exterior stairs. Open the hatch with F, then use the up and down arrows."),
		Lang.t("Postes → empalizada → portón. La tela se sujeta a los pilares, la cerca, las hojas o la cubierta. Oculta la silueta, pero no para disparos. El toldo protege de la lluvia.",
			"Posts → palisade → gate. Clip nets to posts, gates, fences or roofs. They conceal your silhouette but will not stop fire. The fly also sheds rain."),
		Lang.t("La cerradura trae dos llaves. El candado pide cuatro cifras. La puerta vuelve a bloquearse cada vez que la cierras. No hay llave maestra.",
			"The lock comes with two keys. The combination lock takes four digits. Closing the door locks it again. There is no master key.")]
	var note: String = notes[tab]
	match op:
		"Straps":
			note = Lang.t("Cierra la puerta o el portón. La chapa duplica la resistencia restante y reduce el daño de las balas y los perdigones. El cañón sigue haciendo el mismo daño.",
				"Close the door or gate. Plating doubles remaining strength and reduces bullet and pellet damage. Cannon damage stays the same.")
		"Repair":
			note = Lang.t("Recupera hasta un 20 % de la resistencia máxima. Si ya hay una brecha, monta una pieza nueva.",
				"Restore up to 20% of full strength. Replace a broken part instead.")
		"Recover":
			note = Lang.t("Recoge una tela por cada red, pantalla o toldo. Si no cabe en el inventario, queda a tus pies.",
				"Recover one net per screen, fly or roof cover. If your pack is full, it drops at your feet.")
		"Crate":
			note = Lang.t("24 huecos. F o K para abrirlo. No tiene cerradura propia: protege los accesos y aléjalo de ventanas abiertas.",
				"24 slots. Open with F or K. It has no lock of its own: secure the entrances and keep it away from open windows.")
		"Roof","Jamb":
			note = Lang.t("La casa incluye cama y cocina. Deja libre la pared del fondo y la de las bisagras. Pon el arcón en el otro lateral.",
				"Bed and galley included. Leave the far wall and hinge side clear. Fit a chest on the opposite side.")
		"Bed":
			note = Lang.t("Incluida en la casa. Para montarla después, elige una pared bajo el tejado con R. F para dormir, D para despertar.",
				"Included with the house. To fit it later, select a wall under the roof with R. F to sleep, D to wake.")
		"Stove":
			note = Lang.t("Incluida en la casa. R elige una pared bajo el tejado. Mira la sartén y pulsa C o F: una ración de pescado o carne en 10 s. K cancela.",
				"Included with the house. Choose a wall under the roof with R. Aim at the pan and press C or F: one fish or meat portion in 10 s. K cancels.")
	_label(detail,note,14,MUTED)
	detail.add_child(HSeparator.new())
	if op in Book.UPGRADES:
		_targets(op)
		return
	var total := {}
	for lot in site.supplies.sources(actor,actor.global_position,true):
		site.supplies.add(total,lot.stock)
	_label(detail,Lang.t("A PIE DE OBRA   /   4,5 m","ON SITE   /   4.5 m"),12,LIME)
	_label(detail,Book.list(total) if not total.is_empty() else Lang.t("No hay cargas cercanas.","No nearby loads."),14)
	if op in site.rules.SKINS:
		if total.get("N",0)>0:
			_label(detail,Lang.t("Se usará una tela del suelo.","A net on the ground will be used."),14,LIME)
		elif world._player_has_camo_net(actor):
			_label(detail,Lang.t("Llevas la tela necesaria.","You are carrying the required net."),14,LIME)
		else:
			_label(detail,Lang.t("Trae una tela contigo o déjala a pie de obra.","Carry a net or leave it on site."),14,WARN)
	if op in Book.SUPPLY:
		var req := {"op":op}
		if op == "Fell":
			req.target = site.supplies.tree_near(actor)
			_label(detail,Lang.t("Hacha de acero · árbol adulto · 2 trozas de 120 kg.", "Steel axe · mature tree · two 120 kg logs."),14)
		if op=="Quarry":
			_label(detail,_directions(site.supplies.closest(actor.global_position,true)),17)
			_label(detail,Lang.t("Pico · 4 mampuestos y 4 piedras por extracción (61,8 kg).","Pickaxe · 4 blocks and 4 stones per cut (61.8 kg)."),14)
		var plan: Dictionary = site.work.preview(actor,req)
		if not plan.error.is_empty():
			_label(detail,plan.error,15,WARN)
		_button(detail,Lang.t("Trabajar","Start work")+"   /   %d s"%plan.seconds,_send.bind(req))
	else:
		_button(detail,Lang.t("Presentar pieza","Preview part"),preview.bind(op))

func _box_controls() -> void:
	_box_route = _label(detail,"",17,LIME)
	var title := Lang.t("[Intro]   Recoger caja","[Enter]   Collect toolbox")
	_box_button = _button(detail,title+"   /   %d s"%Book.RECIPES.Tools[2],_take_box)
	_box_warning = _label(detail,"",15,WARN)
	_show_boxes()

func _take_box() -> void:
	_show_boxes()
	if not _box_button.disabled:
		_send({"op":"Tools"})

func _show_boxes() -> void:
	# Another player can take a box while the manual stays open. Update
	# the labels in place so the button and scroll position stay put.
	var p: Vector3 = actor.global_position
	var nearest: Dictionary = site.supplies.next_box(p)
	_box_route.text = site.supplies.box_wait() if nearest.is_empty() else _directions(nearest)
	var local: bool = site.supplies.closest(p,false).distance <= site.supplies.YARD_REACH
	_box_warning.text = site.box_warning() if local else ""
	_box_warning.visible = not _box_warning.text.is_empty()
	_box_button.disabled = not local or _box_warning.visible

func _directions(nearest: Dictionary) -> String:
	var offset: Vector3 = actor.to_local(nearest.pos)
	var angle := roundi(rad_to_deg(atan2(offset.x,-offset.z)))
	var bearing := ""
	if Vector2(offset.x,offset.z).length()>1.:
		var turn_to := Lang.t("derecha","right") if angle>0 else Lang.t("izquierda","left")
		bearing = "   ·   "+(Lang.t("de frente","straight ahead") if absi(angle)<5 else "%d° %s" % [absi(angle),turn_to])
	return "%s   /   %d m%s" % [nearest.id,ceili(nearest.distance),bearing]

func _targets(op: String) -> void:
	var found := false
	for part in _near():
		if part.kind in ["Load","Key"] or not site.can_build(actor,site.bases.get(part.base,{})):
			continue
		if op not in ["Repair","Recover"] and not site.owns(actor,site.bases[part.base]):
			continue
		if (op in ["Lock","Dial","Straps"] and part.kind not in Book.DOORS) or (op=="Gate" and part.kind!="Fence") \
				or (op in ["Lock","Dial"] and not part.mode.is_empty()) or (op=="Straps" and part.steel) \
				or (op=="Recover" and part.kind not in site.rules.SKINS) or (op=="Repair" and part.hp>=Book.max_hp(part)):
			continue
		if not site.rules.within(actor,part):
			continue
		var req := {"op":op,"target":part.id,"rev":part.rev}
		var info := "%s    /    %s" % [part.id,Book.part_title(part)]
		if part.hp>0:
			info += "   ·   %d/%d"%[part.hp,Book.max_hp(part)]
		if op=="Repair":
			info += "\n"+Book.list(Book.repair_cost(part))
		_button(detail,info,_choose.bind(req))
		found = true
	if not found:
		_label(detail,Lang.t("No hay piezas compatibles a tu alcance.","No suitable parts within reach."),15,WARN)

func _choose(req: Dictionary) -> void:
	if not site.rows.has(req.target) or site.rows[req.target].rev != req.rev:
		open()
		return
	if req.op=="Dial":
		code(req)
		return
	if req.op=="Dismantle":
		var col := _window(460,206)
		_label(col,Lang.t("¿Desmontar %s?","Dismantle %s?")%Book.part_title(site.rows[req.target]),19)
		_label(col,Lang.t("Se recupera hasta el 70 % de la madera y la piedra. Se pierde el cierre.","Recover up to 70% of timber and stone. The lock is lost."),14,WARN)
		_button(col,Lang.t("Desmontar","Dismantle"),_send.bind(req))
		_button(col,Lang.t("Volver","Back"),open)
		return
	_send(req)

func _show_payload(vehicle) -> void:
	var free: int = vehicle.trunk_item_slots()-vehicle.hold_items.size()
	payload.text = Lang.t("Capacidad libre: %.1f kg · %d huecos","Available payload: %.1f kg · %d slots") % [vehicle.hold_free_weight(),free]
	var slots := Book.rack_slots(vehicle.vehicle_kind)
	if not slots.is_empty():
		payload.text += Lang.t(" · Baca %d/%d"," · Rack %d/%d") % [vehicle.timber_slots.size(),slots.size()]

func _cargo() -> void:
	_label(list,Lang.t("LLAVERO","KEYRING"),14,LIME)
	var keys := false
	for part in site.rows.values():
		var n: int = site.key_count(part)
		if n>0:
			keys = true
			_button(list,Lang.t("%s  ×%d   /   Soltar una","%s  ×%d   /   Drop one")%[part.id,n],
				_send.bind({"op":"DropKey","target":part.id,"rev":part.rev}))
	if not keys:
		_label(list,Lang.t("No llevas llaves.","No keys carried."),14,MUTED)
	_label(list,Lang.t("EQUIPO DE OBRA","WORK CREW"),14,LIME)
	_label(list,Lang.t("Da o retira permiso al compañero más cercano. No da acceso a la cerradura.",
		"Allow or revoke building for the nearest teammate. This never unlocks a door."),13,MUTED)
	var guest := _guest()
	if guest:
		for root in _near():
			if root.kind in Book.ROOTS and site.owns(actor,root):
				_button(list,"%s   /   %s"%[root.id,world.net.players[guest].name],
					_send.bind({"op":"Crew","target":root.id,"rev":root.rev,"peer":guest}))
	var vehicle = site.supplies.trunk(actor)
	if vehicle != null and site.supplies.box_in_reach(actor.global_position):
		_box_controls()
	_label(detail,Lang.t("ACOPIOS Y TRANSPORTE","SUPPLIES & TRANSPORT"),14,LIME)
	_label(detail,Lang.t("Manos libres: F engancha o suelta el trineo. Carga detrás del vehículo parado. Para izar, deja el acopio a 1 m del lado abierto y sube al borde.",
		"Hands free: F takes or drops the skid. Load at the rear of a parked vehicle. To hoist, leave supplies 1 m outside an open side and climb to that edge."),14,MUTED)
	if vehicle != null:
		# Ordinary luggage is private until this peer requests the trunk.
		vehicle.open_trunk()
		payload = _label(detail,"",16)
		_show_payload(vehicle)
		for part in site.supplies.cargo(vehicle.boat_id):
			_button(detail,Lang.t("Descargar   /   ","Unload   /   ")+Book.list(part.stock),
				_send.bind({"op":"Unload","target":part.id,"rev":part.rev}))
	for part in _near():
		if part.kind=="Key":
			_button(detail,site.prompt(part),_send.bind({"op":"TakeKey","target":part.id,"rev":part.rev}))
		elif part.kind=="Load" and not part.carrier:
			var lift: Dictionary = site.supplies.hoist(actor,part)
			if not lift.is_empty():
				_button(detail,Book.title("Hoist")+"   /   "+Book.list(part.stock),
					_send.bind({"op":"Hoist","base":lift.base,"target":part.id,"rev":part.rev}))
				continue
			if not site.rules.within(actor,part,2.8):
				continue
			_label(detail,"%s    ·    %.1f kg    /    %s"%[part.id,Book.weight(part.stock),Book.list(part.stock)],14)
			var pair := HBoxContainer.new()
			detail.add_child(pair)
			_button(pair,Lang.t("Arrastrar","Haul"),_send.bind({"op":"Tow","target":part.id,"rev":part.rev}))
			if vehicle!=null:
				_button(pair,Lang.t("Cargar","Load"),_send.bind({"op":"Load","target":part.id,"rev":part.rev}))

func _guest() -> int:
	var nearest := 4.
	var result := 0
	if site.networked:
		for peer in world.net.players:
			var entry: Dictionary = world.net.players[peer]
			if peer<=0 or peer==site.local_peer() or entry.get("offline",false) or entry.get("is_ai_bot",false):
				continue
			var d: float = actor.global_position.distance_to(entry.get("pos",Vector3.INF))
			if d<nearest:
				nearest = d
				result = peer
	return result

func code(req: Dictionary) -> void:
	var col := _window(436,282)
	order = req
	_label(col,Lang.t("CANDADO   /   ","COMBINATION   /   ")+req.target,13,LIME)
	_label(col,Lang.t("Elige cuatro cifras","Choose four digits") if req.op=="Dial" else Lang.t("Introduce el código","Enter the code"),22)
	pin = LineEdit.new()
	pin.secret = true
	pin.max_length = 4
	pin.context_menu_enabled = false
	pin.virtual_keyboard_type = LineEdit.KEYBOARD_TYPE_NUMBER
	pin.alignment = HORIZONTAL_ALIGNMENT_CENTER
	pin.add_theme_font_size_override("font_size",30)
	col.add_child(pin)
	_label(col,Lang.t("Al cerrar se bloquea de nuevo.","Closing the door locks it again."),14,MUTED)
	_button(col,Lang.t("Instalar candado","Install lock") if req.op=="Dial" else Lang.t("Abrir  [Intro]","Open  [Enter]"),_submit_code)
	_button(col,Lang.t("Cancelar  [K]","Cancel  [K]"),close)
	pin.grab_focus()

func _submit_code() -> void:
	if not is_instance_valid(pin) or not Access.valid_pin(pin.text):
		if is_instance_valid(pin):
			pin.clear()
			pin.placeholder_text = "0000 - 9999"
			pin.grab_focus()
		return
	var req := order.duplicate()
	req.pin = pin.text
	_send(req)

func _send(req: Dictionary) -> void:
	close()
	site.request(req)

func preview(op: String) -> void:
	selected = op
	var col := _window(562,146,false)
	_label(col,Book.title(op),19,LIME)
	guide = _label(col,"",14)
	actor.set_meta("construction_preview",true)
	sites = []
	for part in _near():
		if part.kind in Book.ROOTS and site.can_build(actor,part):
			sites.append(part.id)
	index = 0
	turn = posmod(roundi(actor.rotation.y/(PI/12.)),24)
	side = 0
	level = 0
	ghost = Node3D.new()
	site.add_child(ghost)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_update_ghost()

func _update_ghost(confirm := false) -> void:
	_refresh_in = .12
	var req := {"op":selected,"level":level,"side":side}
	var keys := Lang.t("R  lado  ·  Q/E  vano  ·  rueda  planta","R  edge  ·  Q/E  bay  ·  wheel  level")
	if selected in Book.ROOTS:
		req.point = actor.global_position-actor.global_basis.z*distance
		req.turn = turn
		keys = Lang.t("R  girar 15°  ·  rueda  distancia","R  rotate 15°  ·  wheel  distance")
	elif not sites.is_empty():
		req.base = sites[index]
	var plan: Dictionary = site.work.preview(actor,req)
	var ok: bool = plan.error.is_empty()
	if confirm and ok:
		_send(req)
		return
	var part: Dictionary = plan.get("part",{})
	ghost.visible = not part.is_empty() and (req.has("point") or req.has("base")) and part.pos.is_finite()
	if ghost.visible:
		var key := str([part.kind,part.level,part.mask,part.get("fence",false),part.get("split",false),part.open])
		if _mesh_key!=key:
			for item in ghost.get_children():
				item.queue_free()
			site.view.draw(ghost,part,tint)
			_mesh_key = key
		ghost.transform = Assembly.pose(part)
	tint.albedo_color = Color(.4,.98,.54,.55) if ok else (Color(1,.69,.18,.56) if plan.get("missing",false) else Color(.96,.22,.13,.48))
	var where := "%s   ·   +%.2f m   /   "%[req.base,level*Book.RISE] if req.has("base") else ""
	var cost := Lang.t("Incluida en la casa","Included with the house") if selected in Book.FITTED else Book.list(plan.cost)
	guide.text = where+(cost if ok else plan.error)+"\n"+keys+"\n"+Lang.t("Intro  construir   ·   K  cancelar","Enter  build   ·   K  cancel")
