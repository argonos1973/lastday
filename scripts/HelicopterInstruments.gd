extends Control
## Pilot only. Keep the horizon clear and separate the timed card from telemetry.
const Lang = preload("res://scripts/GameLang.gd")
const ACCENT := Color("#ffd179")
const INK := Color("#f1f5ef")
const MUTED := Color("#b8c6c7")
var player: Node
var inventory_panel: Control
var _status := ""
var _mode := 0
var _help := 0.0
var _condition := 1.0
var _kind := ""
var _aim := Vector2.INF
var _ammo := ""
var _fuel := ""
var _low := false
var _camper := false
var _panel := StyleBoxFlat.new()
var _card := StyleBoxFlat.new()
var _key := StyleBoxFlat.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	offset_left = -322
	offset_right = -18
	offset_top = -167
	offset_bottom = 167
	_panel.bg_color = Color(.027, .047, .057, .92)
	_panel.set_corner_radius_all(7)
	_card.set_corner_radius_all(7)
	_key.set_corner_radius_all(4)
	hide()

func _process(_delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(player.rowing_boat) \
			or player._flight_view == null or player.is_dead \
			or (is_instance_valid(inventory_panel) and inventory_panel.is_visible_in_tree()):
		hide()
		return
	var help := clampf(player._boat_prompt_timer / .35, 0, 1)
	var mode: int = player._flight_view.mode
	var vehicle = player.rowing_boat
	var kind: String = vehicle.vehicle_kind
	# Both front seats can read the real panel. Keep landing and damage alerts.
	if kind == "rescue" and mode in [1, 2] and help <= 0.0 and not vehicle.landed and not vehicle.destroyed \
			and vehicle.fuel>vehicle.fuel_capacity*.15:
		hide()
		return
	var status: String = vehicle.passenger_prompt()
	var condition: float = vehicle.health / vehicle.MAX_HEALTH
	var ammo := ""
	var low: bool = vehicle.fuel <= vehicle.fuel_capacity*.15
	var label := "%d L  /  %d L" % [ceili(vehicle.fuel),vehicle.fuel_capacity]
	if vehicle.landed and vehicle.passenger==player and not vehicle.bunk:
		label = ("R  %s  %d L" % [Lang.t("Repostar","Refuel"),ceili(vehicle.fuel)]) if vehicle.at_depot() \
			else "%d L  /  R +%d L" % [ceili(vehicle.fuel),ceili(vehicle.reserve)]
	else:
		label = Lang.t("Depósito  ","Fuel  ")+label
	var aim := Vector2.INF
	if kind == "apache" and vehicle.passenger == player and not vehicle.destroyed:
		ammo = Lang.t("CAÑÓN  %03d", "CANNON  %03d") % vehicle.ammo
		if vehicle.rearming > 0:
			ammo += "   +%ds" % ceili(vehicle.REARM_SECONDS-vehicle.rearming)
		elif vehicle.ammo == 0:
			ammo += "   > LINCE"
		if vehicle.rpm >= .95 and vehicle.ammo > 0:
			aim = vehicle.reticle_position(player.camera).round()
		if vehicle.sight:
			help = 0.0
	if visible and status == _status and help == _help and mode == _mode and _condition == condition \
			and kind == _kind and ammo == _ammo and aim == _aim and label == _fuel and low == _low \
			and vehicle.camper == _camper:
		return
	_fuel = label
	_low = low
	_camper = vehicle.camper
	_kind = kind
	_aim = aim
	_ammo = ammo
	_condition = condition
	_status = status
	_help = help
	_mode = mode
	show()
	queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var truck := _kind in ["humvee","van","pickup"]
	var y := 0.0 if _help > 0 else size.y * .5 - 17
	var width := size.x if _help > 0 else 178.0
	draw_style_box(_panel, Rect2(size.x-width, y, width, 34))
	draw_string(font, Vector2(size.x-width+8, y+22), _status, HORIZONTAL_ALIGNMENT_RIGHT, width-22, 14, INK)
	var fuel_y := y-32-int(_condition<1.0)*32-int(not _ammo.is_empty())*32
	draw_style_box(_panel,Rect2(size.x-178,fuel_y,178,29))
	draw_string(font,Vector2(size.x-170,fuel_y+19),_fuel,HORIZONTAL_ALIGNMENT_CENTER,160,14,
		Color("#fd7651") if _low else MUTED)
	if _aim.is_finite():
		var centre := get_global_transform_with_canvas().affine_inverse()*_aim
		for c in [Color(0,0,0,.8),Color("#c3fa92")]:
			var thickness := 3.5 if c.r == 0 else 1.6
			draw_arc(centre,13,0,TAU,48,c,thickness,true)
			for dir in [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT]:
				draw_line(centre+dir*8,centre+dir*19,c,thickness,true)
			draw_circle(centre,thickness*.8,c)
	if not _ammo.is_empty():
		var top := y-64 if _condition < 1.0 else y-32
		draw_style_box(_panel,Rect2(size.x-178,top,178,29))
		draw_string(font,Vector2(size.x-170,top+19),_ammo,HORIZONTAL_ALIGNMENT_CENTER,160,14,ACCENT)
	if _condition < 1.0:
		draw_style_box(_panel, Rect2(size.x-width, y-32, width, 29))
		var x := size.x-width+12
		var color := Color("#fd7651") if _condition <= .35 else ACCENT
		var hull := Lang.t("Blindaje","Armour") if truck else Lang.t("Fuselaje","Hull")
		draw_string(font, Vector2(x, y-13), hull, HORIZONTAL_ALIGNMENT_LEFT, 60, 13, color)
		var bar := Rect2(x+65, y-20, width-89, 5)
		draw_rect(bar, Color("#4b5357"))
		bar.size.x *= _condition
		draw_rect(bar, color)
	if _help <= 0:
		return
	# The whole help card (including the shortcut reminder) fades out.
	var title := Lang.t("VUELO","FLIGHT") if _kind == "rescue" else _kind.to_upper()
	if _kind=="van":
		title = "CAMPER" if _camper else "SENDA"
	draw_string(font, Vector2(14,22), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ACCENT * Color(1,1,1,_help))
	var fade := Color(1, 1, 1, _help)
	_card.bg_color = _panel.bg_color * fade
	_key.bg_color = Color(1, 1, 1, .10 * _help)
	draw_style_box(_card, Rect2(0, 38, size.x, 294))
	var rows := [
		["W / S", Lang.t("Avanzar / retroceder", "Forward / reverse")],
		["A / D", Lang.t("Girar", "Turn")],
		["Q / E", Lang.t("Desplazarse de lado", "Strafe")],
		[Lang.t("Espacio / Ctrl", "Space / Ctrl"), Lang.t("Subir / bajar", "Ascend / descend")],
		["F", Lang.t("Salir en tierra", "Exit when landed")],
	]
	if truck:
		rows[2] = [Lang.t("Espacio","Space"),Lang.t("Frenar","Brake")]
		rows[3] = [Lang.t("Ratón","Mouse"),Lang.t("Mirar alrededor","Look around")]
		rows[4] = ["F",Lang.t("Salir en parado","Exit when stopped")]
	for i in rows.size():
		_row(12, 49 + i * 26, 101, rows[i][0], rows[i][1], false, fade)
	draw_line(Vector2(14,185), Vector2(size.x-14,185), Color(1,1,1,.16*_help))
	var names := [Lang.t("Piloto","Pilot"), Lang.t("Copiloto","Co-pilot"),
		Lang.t("Izquierda","Left"), Lang.t("Derecha","Right"), Lang.t("Trasera","Rear cabin"), Lang.t("Exterior","Exterior")]
	if truck:
		names[0] = Lang.t("Conductor","Driver")
		names[4] = Lang.t("Capó","Bonnet")
		if _kind=="van":
			names[2] = Lang.t("Interior","Inside")
			names[3] = Lang.t("Cama","Bed")
	for i in names.size():
		_row(12 + (i % 2)*144, 195 + floori(i*.5)*26, 26, str(i+1), names[i], _mode == i+1, fade)
	_row(12, 280, 26, "0", Lang.t("Mostrar controles", "Show controls"), false, fade)
	var hint := Lang.t("Ratón para mirar alrededor", "Move mouse to look around")
	if _kind == "apache":
		hint = Lang.t("Clic der.: apuntar  /  Izq.: disparar", "Right: aim  /  Left: fire")
	elif _kind=="van":
		hint = Lang.t("C: camperizar en FUEL / B: dormir","C: convert at FUEL / B: sleep")
	elif truck:
		hint = Lang.t("Frena antes de bajar", "Brake before getting out")
	elif not Input.get_connected_joypads().is_empty():
		hint = Lang.t("Mando: izq. mover / der. giro y altura", "Gamepad: left move / right turn and lift")
	draw_string(font, Vector2(12,319), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MUTED * fade)

func _row(x: int, y: int, w: int, label: String, description: String, active: bool, fade: Color) -> void:
	var font := ThemeDB.fallback_font
	draw_style_box(_key, Rect2(x, y, w, 22))
	draw_string(font, Vector2(x, y+16), label, HORIZONTAL_ALIGNMENT_CENTER, w, 13, ACCENT * fade)
	draw_string(font, Vector2(x+w+10,y+16), description, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, (ACCENT if active else INK) * fade)
