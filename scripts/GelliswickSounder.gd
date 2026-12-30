extends MeshInstance3D
## Bow-facing depth profile. Only sample the actual seabed near a local watch.
const Lang = preload("res://scripts/GameLang.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const CYAN := Color("#6ce1f7")
const GOLD := Color("#ffce69")
const SCALE := Color("#85a6b9")
const STEP := 2.0
const SAMPLES := 21

var _screen := SubViewport.new()
var _face := Control.new()
var _depths := PackedFloat32Array()
var _heading := 0
var _speed := 0.0
var _draft := 0.0
var _delay := 0.0

func _ready() -> void:
	_screen.size = Vector2i(600,280)
	_screen.disable_3d = true
	_screen.gui_disable_input = true
	_screen.render_target_update_mode = SubViewport.UPDATE_DISABLED
	add_child(_screen)
	_screen.add_child(_face)
	_face.draw.connect(_paint)
	var glass := StandardMaterial3D.new()
	glass.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	glass.albedo_texture = _screen.get_texture()
	var panel := QuadMesh.new()
	panel.size = Vector2(1.073,.503)
	panel.material = glass
	mesh = panel
	rotation.y = PI
	visible = false
	_depths.resize(SAMPLES)

func refresh(ship, delta: float, dimmed: bool) -> void:
	_delay -= delta
	if _delay > 0:
		return
	var camera := get_viewport().get_camera_3d()
	visible = camera != null and camera.global_position.distance_squared_to(global_position) < 12*12 \
		and camera.is_position_in_frustum(global_position)
	if not visible:
		return
	_delay = .25
	mesh.material.albedo_color = Color(.50,.54,.55) if dimmed else Color.WHITE
	_heading = ship.heading_degrees()
	_speed = ship.velocity.dot(ship.global_basis.z) * GameConst.MPS_TO_KNOTS
	_draft = ship.DRAFT
	for i in SAMPLES:
		var at: Vector3 = ship.global_position + ship.global_basis.z * (i * STEP)
		_depths[i] = 0.0 if Coast.pier_hull_blocked(at) else ship.world.get_sea_depth_at(at)
	_face.queue_redraw()
	_screen.render_target_update_mode = SubViewport.UPDATE_ONCE

func _label(x: int, y: int, text: String, points: int, colour: Color) -> void:
	_face.draw_string(ThemeDB.fallback_font, Vector2(x,y), text, HORIZONTAL_ALIGNMENT_LEFT, -1, points, colour)

func _paint() -> void:
	_face.draw_rect(Rect2(0,0,600,280),Color("#07141f"))
	_face.draw_rect(Rect2(0,0,600,54),Color("#10334a"))
	_label(15,39,"HDG  %03d°" % _heading,34,CYAN)
	_label(404,39,"%+.1f kn" % _speed,34,Color.WHITE)
	_label(16,99,Lang.t("SONDA","DEPTH"),26,SCALE)
	_label(12,171,"%.1f" % _depths[0],70,GOLD if _depths[0] <= _draft else Color.WHITE)
	_label(136,168,"m",26,CYAN)
	_label(235,38,Lang.t("PROA","AHEAD")+" 40 m",24,SCALE)
	var scale_y := 16.0
	var trace := PackedVector2Array()
	for i in SAMPLES:
		var x := 201.0 + i * 18.6
		var y := 73.0 + scale_y * minf(_depths[i],8)
		_face.draw_rect(Rect2(x-9,73,19,y-73),Color("#0c4760"))
		_face.draw_rect(Rect2(x-9,y,19,242-y),Color("#753b29"))
		trace.append(Vector2(x,y))
	for i in range(0,9,2):
		var y := 73 + i*scale_y
		_face.draw_line(Vector2(193,y),Vector2(582,y),Color(1,1,1,.25),1.5)
		_label(196,y+8,str(i),20,Color.WHITE)
	_face.draw_polyline(trace,GOLD,5,true)
	var keel := 73 + _draft*scale_y
	_face.draw_dashed_line(Vector2(220,keel),Vector2(581,keel),Color("#ff7970"),3,10)
	for i in range(1,5):
		_label(264+(i-1)*93,269,str(i*10),20,SCALE)
