extends RefCounted
## Client-side fittings, in the same unscaled, heeling frame as the deckhouse.

const GLINT = preload("res://shaders/aurora_lantern.gdshader")
const WARM := Color(1.0, .78, .51)
const DIAL_RANGE := 32.0

var _cabin: Node3D
var _navigation: Node3D
var _rocker: Node3D
var _opal: StandardMaterial3D
var _pilot: StandardMaterial3D
var _lenses: Array[StandardMaterial3D] = []
var _panel: Node3D
var _log: Node3D
var _wind: Node3D
var _heel: Node3D
var _compass: Node3D
var _binnacle: Node3D
var _speed_display: Label3D
var _wind_display: Label3D
var _course_display: Label3D
var _refresh := 0.0
var _close_up := false
var _obstruction: Node3D
var _layers: Dictionary[GeometryInstance3D, int] = {}

func mount(visual: Node3D) -> bool:
	var deck := visual.find_child("Deckhouse", true, false) as MeshInstance3D
	if deck == null or deck.mesh == null:
		return false
	var fittings := deck.get_parent() as Node3D
	_rocker = fittings.get_node_or_null("CabinSwitch")
	_panel = fittings.get_node_or_null("PanelPrint")
	_log = fittings.get_node_or_null("LogNeedle")
	_wind = fittings.get_node_or_null("WindNeedle")
	_heel = fittings.get_node_or_null("HeelNeedle")
	_compass = fittings.get_node_or_null("CompassCard")
	_binnacle = fittings.get_node_or_null("HelmCard")
	var dials := [_panel, _log, _wind, _heel, _compass, _binnacle, fittings.get_node_or_null("HelmIndex")]
	# The finish pass already made all these materials private to this boat.
	for i in deck.mesh.get_surface_count():
		var material := deck.mesh.surface_get_material(i)
		if material == null:
			continue
		match material.resource_name:
			"Opal glass": _opal = deck.get_active_material(i)
			"Nav pilot": _pilot = deck.get_active_material(i)
	if _opal == null or _pilot == null or _rocker == null or dials.has(null):
		return false
	_opal.emission = WARM
	_opal.emission_energy_multiplier = 2.0
	_pilot.emission = Color(.13, 1.0, .58)
	_cabin = Node3D.new()
	_navigation = Node3D.new()
	_cabin.name = "CabinLights"
	_navigation.name = "PositionLights"
	fittings.add_child(_cabin)
	fittings.add_child(_navigation)
	_light(_cabin, Vector3(0, 3.26, 1.72), WARM, 3.35, .78)
	_light(_cabin, Vector3(0, 3.09, 3.98), WARM, 3.15, .68)
	_lantern(fittings.get_node_or_null("PortLens"), Color(1.0, .035, .015))
	_lantern(fittings.get_node_or_null("StarboardLens"), Color(.035, 1.0, .29))
	_lantern(fittings.get_node_or_null("SternLens"), Color(1.0, .96, .88))
	for part: MeshInstance3D in dials:
		part.visibility_range_end = DIAL_RANGE
	_speed_display = _display(fittings, "BoatSpeed", Vector2(-.45, 2.702))
	_wind_display = _display(fittings, "ApparentWind", Vector2(-.95, 2.702))
	_course_display = _display(fittings, "Heading", Vector2(-.70, 2.025))
	_course_display.pixel_size = .00079
	_course_display.modulate = Color("#ffdc8d")
	visual.tree_exiting.connect(_clear_obstruction)
	return true

func _light(parent: Node3D, at: Vector3, color: Color, reach: float, power: float) -> void:
	var light := OmniLight3D.new()
	light.position = at
	light.light_color = color
	light.light_energy = power
	light.omni_range = reach
	light.distance_fade_enabled = true
	light.distance_fade_begin = 45.0
	light.distance_fade_length = 20.0
	parent.add_child(light)

func _lantern(lens: MeshInstance3D, color: Color) -> void:
	if lens == null:
		return
	var glass := lens.get_active_material(0) as StandardMaterial3D
	if glass == null:
		return
	glass.emission = color
	glass.emission_energy_multiplier = 2.8
	_lenses.append(glass)
	_light(_navigation, lens.position, color, 1.12, .85)
	var flare := ShaderMaterial.new()
	flare.shader = GLINT
	flare.set_shader_parameter("tint", color)
	flare.set_shader_parameter("mount", Vector2(lens.position.x, lens.position.z))
	var halo := MeshInstance3D.new()
	halo.mesh = QuadMesh.new()
	halo.material_override = flare
	halo.position = lens.position
	halo.extra_cull_margin = 6.0
	halo.layers = lens.layers
	halo.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	halo.visibility_range_end = 420.0
	_navigation.add_child(halo)

func cabin(on: bool) -> void:
	_cabin.visible = on
	_opal.emission_enabled = on
	_rocker.rotation.x = .25 if on else -.25

func navigation(on: bool) -> void:
	_navigation.visible = on
	_pilot.emission_enabled = on
	for glass in _lenses:
		glass.emission_enabled = on

func _display(fittings: Node3D, label: String, at: Vector2) -> Label3D:
	var screen := Label3D.new()
	screen.name = label
	screen.position = Vector3(at.x, at.y, .632)
	screen.rotation.y = PI
	screen.font_size = 96
	screen.pixel_size = .00092
	screen.modulate = Color("#9af6df")
	screen.outline_size = 0
	screen.double_sided = false
	screen.layers = 1 << 17
	screen.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	screen.visibility_range_end = DIAL_RANGE
	fittings.add_child(screen)
	return screen

func readings(delta: float, boat) -> void:
	# The skipper is the only rider who can walk between the lens and the
	# panel. Exclude their meshes locally, not their lights or pose updates.
	var model: Node3D = null
	if _close_up and boat.occupant_standing and is_instance_valid(boat.passenger):
		var feet: Vector3 = boat.to_local(boat.passenger.global_position)
		if feet.z > -1.1 and feet.z < 1.05:
			model = boat.passenger.third_person_model
	_close_up = false
	if model != _obstruction:
		_clear_obstruction()
		_obstruction = model
		if model != null:
			for part: GeometryInstance3D in model.find_children("*", "GeometryInstance3D", true, false):
				_layers[part] = part.layers
				part.layers = 0
	var camera := _panel.get_viewport().get_camera_3d()
	if camera != null and camera.global_position.distance_squared_to(_panel.global_position) > DIAL_RANGE * DIAL_RANGE:
		_refresh = 0.0
		return
	var knots: float = boat.velocity.length() * GameConst.MPS_TO_KNOTS
	# Looking forward from the wheel, clockwise on the panel is +Z rotation.
	# Wind angles are positive to port. Both compass cards turn under a fixed index.
	_log.rotation.z = deg_to_rad(lerpf(-135.0, 135.0, clampf(knots / 14.0, 0.0, 1.0)))
	_wind.rotation.z = -boat.awa
	_heel.rotation.z = boat.heel
	var heading: float = boat.compass_heading()
	_compass.rotation.z = -heading
	_binnacle.rotation.y = heading
	_refresh -= delta
	if _refresh <= 0.0:
		_refresh = .1
		_speed_display.text = "%.1f kn" % knots
		_wind_display.text = "%.1f kn" % (boat.aws * GameConst.MPS_TO_KNOTS)
		_course_display.text = "HDG %03d\u00b0" % boat.heading_degrees()

func _clear_obstruction() -> void:
	for part in _layers:
		if is_instance_valid(part):
			part.layers = _layers[part]
	_layers.clear()
	_obstruction = null

func frame(camera: Camera3D) -> void:
	_close_up = camera.current
	var distance := .87 / tan(deg_to_rad(camera.fov) * .5)
	camera.global_position = _panel.to_global(Vector3.FORWARD * distance)
	camera.look_at(_panel.global_position, _panel.global_basis.y)
