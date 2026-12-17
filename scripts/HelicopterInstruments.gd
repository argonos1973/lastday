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
	# Both front seats can read the real panel. Keep landing and damage alerts.
	if mode in [1, 2] and help <= 0.0 and not player.rowing_boat.landed and not player.rowing_boat.destroyed:
		hide()
		return
	var status: String = player.rowing_boat.passenger_prompt()
	var condition: float = player.rowing_boat.health / player.rowing_boat.MAX_HEALTH
	if visible and status == _status and help == _help and mode == _mode and _condition == condition:
		return
	_condition = condition
	_status = status
	_help = help
	_mode = mode
	show()
	queue_redraw()

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var y := 0.0 if _help > 0 else size.y * .5 - 17
	var width := size.x if _help > 0 else 178.0
	draw_style_box(_panel, Rect2(size.x-width, y, width, 34))
	draw_string(font, Vector2(size.x-width+8, y+22), _status, HORIZONTAL_ALIGNMENT_RIGHT, width-22, 14, INK)
	if _condition < 1.0:
		draw_style_box(_panel, Rect2(size.x-width, y-32, width, 29))
		var x := size.x-width+12
		var color := Color("#fd7651") if _condition <= .35 else ACCENT
		draw_string(font, Vector2(x, y-13), Lang.t("Fuselaje","Hull"), HORIZONTAL_ALIGNMENT_LEFT, 60, 13, color)
		var bar := Rect2(x+65, y-20, width-89, 5)
		draw_rect(bar, Color("#4b5357"))
		bar.size.x *= _condition
		draw_rect(bar, color)
	if _help <= 0:
		return
	# The whole help card (including the shortcut reminder) fades out.
	draw_string(font, Vector2(14,22), Lang.t("VUELO","FLIGHT"), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ACCENT * Color(1,1,1,_help))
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
	for i in rows.size():
		_row(12, 49 + i * 26, 101, rows[i][0], rows[i][1], false, fade)
	draw_line(Vector2(14,185), Vector2(size.x-14,185), Color(1,1,1,.16*_help))
	var names := [Lang.t("Piloto","Pilot"), Lang.t("Copiloto","Co-pilot"),
		Lang.t("Izquierda","Left"), Lang.t("Derecha","Right"), Lang.t("Trasera","Rear cabin"), Lang.t("Exterior","Exterior")]
	for i in names.size():
		_row(12 + (i % 2)*144, 195 + floori(i*.5)*26, 26, str(i+1), names[i], _mode == i+1, fade)
	_row(12, 280, 26, "0", Lang.t("Mostrar controles", "Show controls"), false, fade)
	var hint := Lang.t("Ratón para mirar alrededor", "Move mouse to look around")
	if not Input.get_connected_joypads().is_empty():
		hint = Lang.t("Mando: izq. mover / der. giro y altura", "Gamepad: left move / right turn and lift")
	draw_string(font, Vector2(12,319), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MUTED * fade)

func _row(x: int, y: int, w: int, label: String, description: String, active: bool, fade: Color) -> void:
	var font := ThemeDB.fallback_font
	draw_style_box(_key, Rect2(x, y, w, 22))
	draw_string(font, Vector2(x, y+16), label, HORIZONTAL_ALIGNMENT_CENTER, w, 13, ACCENT * fade)
	draw_string(font, Vector2(x+w+10,y+16), description, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, (ACCENT if active else INK) * fade)
