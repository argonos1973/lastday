extends MeshInstance3D
## Both instrument faces share one unlit texture. The GLB's centre stack covers
## the gap between them. Only the pilot's interior cameras need a live panel.
const Lang = preload("res://scripts/GameLang.gd")
const FACE := Vector2i(1400, 276)
const HORIZON := Vector2(1100, 159)
const RADIUS := 86.0
const INK := Color("#09171b")
const RIM := Color("#395054")
const WHITE := Color("#edf8ed")
const MINT := Color("#80efc5")
const GOLD := Color("#ffbd56")
const ALERT := Color("#ff6546")

var heading := 0
var altitude := 0
var tandem := false
var piston := false
var _afloat := false
var _wheels_down := true
var _speed := 0
var _climb := 0.0
var _rotor := 0.0
var _condition := 1.0
var _fuel := 1.0
var _attitude := Vector3.ZERO
var _screen := SubViewport.new()
var _ink := Control.new()

func _ready() -> void:
	_screen.size = Vector2i(FACE.x,426) if piston else FACE
	_screen.disable_3d = true
	_screen.gui_disable_input = true
	_screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_screen)
	_screen.add_child(_ink)
	_ink.draw.connect(_paint)
	var panel := QuadMesh.new()
	panel.size = Vector2(FACE) * (.00064 if tandem else .001)
	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR
	glass.albedo_texture = _screen.get_texture()
	if piston:
		# Both G1000 bezels use the same render target. The left seat
		# faces the horizon, with engine instruments across the radio stack.
		_ink.position.y = 75
		panel.size = Vector2(.234,.166)
		panel.center_offset.x = -.17995
		glass.uv1_scale.x = 600.0/FACE.x
		glass.uv1_offset.x = 800.0/FACE.x
		var right := MeshInstance3D.new()
		right.mesh = panel
		right.position.x = .3599
		right.material_override = glass.duplicate()
		right.material_override.uv1_offset.x = 0.0
		right.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(right)
	panel.material = glass
	mesh = panel
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# A short, warm wash from the ceiling brings out the bezels, harness and hands.
	var lamps := [Vector3(0,4.03,-1.87),Vector3(0,3.51,-3.89)] if tandem else \
		[Vector3(0,2.14,-1.12),Vector3(0,2.14,.12)]
	if piston:
		lamps = [get_parent().position+Vector3(.065,.41,.64)]
	for position: Vector3 in lamps:
		var lamp := OmniLight3D.new()
		lamp.position = get_parent().transform.affine_inverse() * position
		lamp.light_color = Color("#ffe7cb")
		lamp.light_energy = .55
		lamp.light_specular = .35
		lamp.omni_range = 1.67
		add_child(lamp)

func refresh(aircraft) -> void:
	if piston:
		_afloat = aircraft.afloat
		_wheels_down = aircraft.gear_down
	heading = posmod(roundi(-rad_to_deg(aircraft.global_rotation.y)), 360)
	altitude = roundi(aircraft.global_position.y)
	_speed = roundi(Vector2(aircraft.velocity.x, aircraft.velocity.z).length() * 3.6)
	_climb = aircraft.velocity.y
	_rotor = aircraft.rpm
	_condition = aircraft.health / aircraft.MAX_HEALTH
	_fuel = aircraft.fuel / aircraft.fuel_capacity
	_attitude = aircraft.hull_swell.basis.get_euler()
	_ink.queue_redraw()
	_screen.render_target_update_mode = SubViewport.UPDATE_ONCE

func _label(centre: Vector2, value: String, size_px: int, colour: Color = WHITE) -> void:
	_ink.draw_string(ThemeDB.fallback_font, centre + Vector2(-110, size_px*.35), value,
		HORIZONTAL_ALIGNMENT_CENTER, 220, size_px, colour)

func _paint() -> void:
	_ink.draw_rect(Rect2(-_ink.position, _screen.size), INK)
	var hull_colour := ALERT if _condition <= .35 else (GOLD if _condition <= .70 else MINT)
	if piston:
		var gear := Lang.t("RUEDAS","WHEELS") if _wheels_down else Lang.t("TREN ARRIBA","GEAR UP")
		if _afloat:
			gear = Lang.t("FLOTADORES","FLOATS")
		_label(Vector2(151,-39), "CESSNA 172", 34, MINT)
		_label(Vector2(445,-39), gear, 32, Color("#76cfff") if _afloat else GOLD)
		_label(Vector2(1100,-39), "HDG", 30, MINT)
		_ink.draw_rect(Rect2(30,295,540*_fuel,19), ALERT if _fuel<.15 else MINT)
		_ink.draw_rect(Rect2(30,295,540,19), WHITE, false, 2)
		_label(Vector2(1100,303), "V/S  %+.1f m/s" % _climb, 34, MINT)
		_gauge(104, "RPM", _rotor, str(roundi(_rotor*2400)), MINT)
	else:
		_gauge(104, "ROTOR", _rotor, "%d%%" % roundi(_rotor*100), MINT if _rotor >= .95 else GOLD)
	_gauge(300, "m/s", .5 + _climb/20, "%+.1f" % _climb, WHITE)
	_gauge(496, Lang.t("FUSELAJE", "HULL"), _condition, "%d%%" % ceili(_condition*100), hull_colour)
	_label(Vector2(300,249), "FUEL %d%%" % ceili(_fuel*100), 26, ALERT if _fuel<.15 else MINT)
	for x in [201, 399]:
		_ink.draw_line(Vector2(x, 28), Vector2(x, 245), RIM, 2)
	# A heading tape above the attitude indicator. Carry the numeric readouts
	# high and outboard, clear of the pilot's knees and the moving cyclic.
	for degree in range(heading-35, heading+36):
		if degree % 5 != 0:
			continue
		var x := 1100 + (degree-heading)*8
		if absi(x-1100) < 88 or absi(x-1100) > 265:
			continue
		_ink.draw_line(Vector2(x, 48), Vector2(x, 62), MINT, 3)
		if degree % 10 == 0:
			_label(Vector2(x, 26), "%03d" % posmod(degree, 360), 26)
	_ink.draw_rect(Rect2(1024, 3, 152, 58), RIM)
	_label(Vector2(1100, 31), "%03d\u00b0" % heading, 45, GOLD)
	_horizon()
	for x in [895, 1304]:
		_ink.draw_rect(Rect2(x-81, 100, 162, 85), Color("#152e33"))
		_ink.draw_line(Vector2(x-81, 100), Vector2(x+81, 100), MINT, 3)
	_label(Vector2(895, 141), str(_speed), 62)
	_label(Vector2(895, 211), "km/h", 34, MINT)
	_label(Vector2(1304, 141), str(altitude), 62)
	_label(Vector2(1304, 211), "ALT  m", 34, MINT)

func _gauge(x: float, title: String, level: float, value: String, colour: Color) -> void:
	var p := Vector2(x, 121)
	var start := PI*.8
	var sweep := PI*1.4
	var angle := start + sweep*clampf(level, 0, 1)
	_ink.draw_arc(p, 78, start, start+sweep, 56, RIM, 12, true)
	_ink.draw_arc(p, 78, start, angle, 56, colour, 9, true)
	for i in 13:
		var v := Vector2.from_angle(start+sweep*i/12)
		_ink.draw_line(p+v*66, p+v*(52 if i%3 == 0 else 59), WHITE, 3)
	_ink.draw_line(p, p+Vector2.from_angle(angle)*64, GOLD, 6, true)
	_ink.draw_circle(p, 9, WHITE)
	_label(p+Vector2(0, 58), title, 24, colour)
	_label(p+Vector2(0, 102), value, 45)

func _horizon() -> void:
	var y := clampf(_attitude.x*227, -60, 60)
	var edge := asin(y/RADIUS)
	_ink.draw_set_transform(HORIZON, _attitude.z)
	_ink.draw_circle(Vector2.ZERO, RADIUS, Color("#28648a"))
	var ground := PackedVector2Array()
	for i in 33:
		ground.append(Vector2.from_angle(lerpf(edge, PI-edge, i/32.0))*RADIUS)
	_ink.draw_colored_polygon(ground, Color("#805335"))
	_ink.draw_line(ground[0], ground[-1], WHITE, 4, true)
	for i: int in [-2, -1, 1, 2]:
		var h := y+i*20
		if absf(h) < 74:
			var w := 34 if i%2 == 0 else 15
			_ink.draw_line(Vector2(-w, h), Vector2(w, h), WHITE, 3, true)
	_ink.draw_set_transform(HORIZON)
	_ink.draw_arc(Vector2.ZERO, RADIUS, 0, TAU, 64, RIM, 5, true)
	_ink.draw_polyline(PackedVector2Array([Vector2(-78, 0), Vector2(-28, 0), Vector2(-14, 13),
		Vector2(0, 0), Vector2(14, 13), Vector2(28, 0), Vector2(78, 0)]), GOLD, 7, true)
	_ink.draw_set_transform(Vector2.ZERO)
