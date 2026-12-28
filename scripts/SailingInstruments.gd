extends Control
## Local sailing instruments: apparent wind, speed, heel, and sheet guidance.
## A rider reads the vessel's synchronized state; this control never steers it.
const Lang = preload("res://scripts/GameLang.gd")
var player: Node
var inventory_panel: Control
var status: Dictionary = {}
var _hidden_by_player := false
var _timer := 0.0

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	offset_left = -318
	offset_right = -16
	offset_top = -92
	offset_bottom = 92
	visible = false

func toggle_panel() -> void:
	_hidden_by_player = not _hidden_by_player
	_timer = 0.0

func _process(delta: float) -> void:
	if _hidden_by_player or (is_instance_valid(inventory_panel) and inventory_panel.is_visible_in_tree()):
		hide()
		_timer = 0.0
		return
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = .1
	var boat = player.get("rowing_boat") if is_instance_valid(player) else null
	visible = is_instance_valid(boat) and boat.has_method("sailing_status")
	if visible:
		status = boat.sailing_status()
		var height := 128 + 19 * (status.deck_controls as PackedStringArray).size() if status.has("deck_controls") else 184
		offset_top = -height * .5
		offset_bottom = height * .5
		queue_redraw()

func _draw() -> void:
	if status.is_empty():
		return
	draw_style_box(_panel_style(), Rect2(Vector2.ZERO, size))
	var font := ThemeDB.fallback_font
	var ink := Color(.88, .94, .96)
	if status.get("motor", false):
		_draw_motor(font, ink)
		_draw_deck_controls(font, ink)
		return
	var center := Vector2(49, 49)
	draw_arc(center, 33, 0, TAU, 48, Color(.48, .65, .71), 1.2, true)
	var no_go := PackedVector2Array([center])
	for i in range(-35, 36, 5):
		no_go.append(center + Vector2(sin(deg_to_rad(i)), -cos(deg_to_rad(i))) * 32)
	draw_colored_polygon(no_go, Color(.7, .27, .2, .28))
	draw_colored_polygon(PackedVector2Array([
		center + Vector2(0, -18), center + Vector2(-5, 10),
		center + Vector2(0, 6), center + Vector2(5, 10)]), ink)
	var awa := float(status.awa)
	var from := Vector2(-sin(awa), -cos(awa))
	var across := Vector2(-from.y, from.x)
	draw_line(center + from * 38, center + from * 23, Color("#eac56d"), 2, true)
	draw_colored_polygon(PackedVector2Array([
		center + from * 19, center + from * 27 + across * 4,
		center + from * 27 - across * 4]), Color("#eac56d"))
	draw_string(font, Vector2(94, 28), "%.1f kn" % (float(status.speed) * GameConst.MPS_TO_KNOTS),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 23, ink)
	if status.has("heading"):
		draw_string(font, Vector2(184, 27), "%03d°" % status.heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 17, Color("#ffdc8d"))
	draw_string(font, Vector2(192, 25), Lang.t("0: ocultar", "0: hide"),
		HORIZONTAL_ALIGNMENT_RIGHT, size.x - 204, 12, Color(.65, .78, .82))
	draw_string(font, Vector2(94, 49), Lang.t("Viento aparente %.1f kn", "Apparent wind %.1f kn") %
		(float(status.aws) * GameConst.MPS_TO_KNOTS), HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
	draw_string(font, Vector2(94, 69), Lang.t("Escora %.0f° · Escota %.0f%%", "Heel %.0f° · Sheet %.0f%%") %
		[absf(rad_to_deg(float(status.heel))), (1.0 - float(status.sheet)) * 100],
		HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
	var advice := Lang.t("Velas con presión", "Sails drawing")
	match str(status.trim):
		"luffing": advice = Lang.t("Las velas flamean: caza o cambia de rumbo", "Sails luffing: sheet in or turn away")
		"overtrimmed": advice = Lang.t("Afloja un poco la escota", "Ease the sheet a little")
		"stowed": advice = Lang.t("Velas recogidas", "Sails stowed")
	draw_string(font, Vector2(12, 99), advice, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, Color("#eac56d"))
	if status.has("deck_controls"):
		_draw_deck_controls(font, ink)
		return
	var controls := Lang.t("Pasajero · E: tomar el timón libre", "Crew · E: take the free helm")
	if bool(status.helm):
		controls = Lang.t("←/→: timón · ↑/↓: escota · R: automático", "←/→: steer · ↑/↓: sheet · R: auto trim")
	draw_string(font, Vector2(12, 122), controls, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, ink)
	var auto := Lang.t("Automático activado", "Auto trim on") if bool(status.autotrim) else Lang.t("Trimado manual", "Manual trim")
	if bool(status.helm):
		auto += Lang.t(" · E: ceder el timón", " · E: give up the helm")
	draw_string(font, Vector2(12, 145), auto,
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(.65, .78, .82))
	draw_string(font, Vector2(12, 168), Lang.t("F: bajar junto a la orilla", "F: leave near shore"),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 12, Color(.65, .78, .82))

func _draw_deck_controls(font: Font, ink: Color) -> void:
	var y := 123.0
	for text: String in status.deck_controls:
		draw_string(font, Vector2(12, y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, 12, ink)
		y += 19.0

func _draw_motor(font: Font, ink: Color) -> void:
	var brass := Color("#ffcf79")
	var center := Vector2(46, 44)
	var heading := deg_to_rad(float(status.heading))
	draw_arc(center, 32, 0, TAU, 48, Color("#709ba9"), 1.1, true)
	for i in 36:
		var tick := Vector2.UP.rotated(i*TAU/36.0-heading)
		draw_line(center+tick*(23 if i%9 == 0 else 28), center+tick*32, brass if i==0 else ink, 1.2)
	draw_string(font, center+Vector2(-16,6), "%03d°" % status.heading, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
	draw_colored_polygon(PackedVector2Array([Vector2(40,6), Vector2(52,6), Vector2(46,16)]), brass)
	draw_string(font, Vector2(94,22), "GELLISWICK", HORIZONTAL_ALIGNMENT_LEFT, -1, 14, brass)
	draw_string(font, Vector2(192,22), Lang.t("0: ocultar","0: hide"), HORIZONTAL_ALIGNMENT_RIGHT, size.x-204, 12, ink)
	draw_string(font, Vector2(94,50), "%.1f kn" % (float(status.speed)*GameConst.MPS_TO_KNOTS),
		HORIZONTAL_ALIGNMENT_LEFT, -1, 23, ink)
	var gear := Lang.t("Avante", "Ahead") if status.speed > .08 else Lang.t("Parado", "Stopped")
	if status.anchored:
		gear = Lang.t("Fondeado", "Anchored")
	elif status.astern:
		gear = Lang.t("Atrás", "Astern")
	draw_string(font, Vector2(190,49), gear, HORIZONTAL_ALIGNMENT_LEFT, -1, 15, brass)
	draw_string(font, Vector2(94,71), Lang.t("Sonda  %.1f m", "Depth  %.1f m") % status.depth, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ink)
	var advice: String = status.advice
	var width := font.get_string_size(advice, HORIZONTAL_ALIGNMENT_LEFT, -1, 13).x
	var points := mini(13, floori(13*(size.x-24)/maxf(1,width)))
	draw_string(font, Vector2(12,99), advice, HORIZONTAL_ALIGNMENT_LEFT, -1, points, brass)

func _panel_style() -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = Color(.025, .055, .07, .87)
	style.set_corner_radius_all(8)
	return style
