extends CanvasLayer
## One printed sheet and one local marker shared by this client's wall maps.
const Art = preload("res://scripts/FrontierWorks.gd")
const Lang = preload("res://scripts/GameLang.gd")
const PRINT := "res://assets/textures/refuge_map.webp"
const PAGE := Vector2(3840,2240)
const MARGIN := Vector2(96,120)
const NORTH_WEST := Vector2(GameConst.MOUNTAIN_WEST,GameConst.NORTH_FAR)
const GRID := Vector2(12,8)
const Status = preload("res://scripts/BuildingDamage.gd").Status
# Same status order and ink as the tactical map in coast_map_overlay.js.
const INK := [Color("45db83"),Color("ffdc48"),Color("ff8b32"),Color("ff5051"),Color("53b4ff")]
const KEY_HEIGHT := 64

class Board extends Area3D:
	signal consulted(actor)
	func interact(actor) -> void:
		consulted.emit(actor)
	func get_interaction_text(_player = null) -> String:
		return Lang.t("[F] Consultar mapa del mundo","[F] Read world map")

var _print: Texture2D
var _pin: Texture2D
var _ink := ShaderMaterial.new()
var _page := Control.new()
var _anchor: Node3D
var _metres := Vector2.INF
var _zoom := 1.0
var _pan := Vector2.ZERO
var _dragging := false

static func paper_uv(xz: Vector2) -> Vector2:
	# North is -Z. Only the 3000 x 2000 px neatline is geographic.
	var offset := (xz-NORTH_WEST).clamp(Vector2.ZERO,GRID*1000)
	return (MARGIN+offset*.25)/PAGE

func _ready() -> void:
	name = "RefugeMap"
	layer = 55
	hide()
	set_process_input(false)
	_print = load(PRINT)
	_pin = load("res://assets/textures/refuge_pin.svg")
	_ink.shader = load("res://shaders/refuge_map.gdshader")
	_ink.set_shader_parameter("print_ink",_print)
	_ink.set_shader_parameter("pin",_pin)
	add_child(_page)
	_page.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_page.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_page.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
	_page.draw.connect(_paint)
	var damage = get_parent().get("war_damage")
	if is_instance_valid(damage):
		damage.map_changed.connect(_page.queue_redraw)

func hang(parent: Node3D, at: Vector3, yaw := 0.0, width := 1.56, framed := true) -> void:
	# Reticle only: do not compete with nearby beds/loot in the proximity
	# fallback or add a solid to the player, projectile or navigation layers.
	var board := Board.new()
	board.name = "WallMap"
	board.position = at
	board.rotation.y = yaw
	board.collision_layer = 1 << 25
	board.collision_mask = 0
	board.monitoring = false
	board.monitorable = false
	board.add_to_group("refuge_maps")
	parent.add_child(board)
	var size := PAGE*(width/PAGE.x)
	if framed:
		var frame := Art.place(board,"SurveyFrame",Vector3.ZERO,PI,32)
		frame.scale = Vector3.ONE*(width/.64)
	var paper := MeshInstance3D.new()
	var sheet := QuadMesh.new()
	sheet.size = size
	sheet.material = _ink
	paper.mesh = sheet
	# A loose sheet is pinned at the supplied point. Only the glazed frame
	# has a raised backing to clear.
	paper.position.z = width*.013 if framed else 0.0
	paper.visibility_range_end = 32
	paper.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	board.add_child(paper)
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(size.x,size.y,.035)
	hit.shape = box
	hit.position.z = paper.position.z
	board.add_child(hit)
	board.consulted.connect(read.bind(board))

func read(actor, anchor: Node3D) -> void:
	if actor != get_parent().player or not is_instance_valid(actor) or actor.is_puppet \
			or actor.is_dead or actor.is_sleeping or not anchor.is_inside_tree() \
			or actor.global_position.distance_to(anchor.global_position)>4.6:
		return
	if visible:
		_close()
	_anchor = anchor
	# A falling wall parks the map for later reuse rather than freeing it.
	_anchor.tree_exiting.connect(_close)
	_zoom = 1.0
	_pan = Vector2.ZERO
	_dragging = false
	# Consume only reading controls, before the normal F/Esc/weapon bindings.
	get_parent().move_child(self,-1)
	show()
	set_process_input(true)
	_process(0)
	_page.queue_redraw()

func _close() -> void:
	hide()
	set_process_input(false)
	if is_instance_valid(_anchor) and _anchor.tree_exiting.is_connected(_close):
		_anchor.tree_exiting.disconnect(_close)
	_anchor = null

func _process(_delta: float) -> void:
	var actor = get_parent().player
	if not is_instance_valid(actor) or not actor.is_inside_tree():
		if visible:
			_close()
		return
	var p: Vector3 = actor.global_position
	if visible and (not is_instance_valid(_anchor) or not _anchor.is_visible_in_tree() \
			or actor.is_dead or actor.is_sleeping or p.distance_squared_to(_anchor.global_position)>25):
		_close()
	var xz := Vector2(p.x,p.z)
	if xz == _metres:
		return
	_metres = xz
	_ink.set_shader_parameter("here",paper_uv(xz))
	if visible:
		_page.queue_redraw()

func _input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		_close()
		if not event.is_action_pressed("interact") and event.keycode not in [KEY_ESCAPE,KEY_Z]:
			return
	elif event is InputEventMouseButton:
		if event.button_index == MOUSE_BUTTON_LEFT:
			_dragging = event.pressed
		elif event.pressed and event.button_index in [MOUSE_BUTTON_WHEEL_UP,MOUSE_BUTTON_WHEEL_DOWN]:
			var before := _zoom
			_zoom = clampf(_zoom*(1.5 if event.button_index==MOUSE_BUTTON_WHEEL_UP else 1/1.5),1.0,16.0)
			_pan = _pan*(_zoom/before) if _zoom>1. else Vector2.ZERO
			_page.queue_redraw()
		elif event.pressed:
			_close()
	elif event is InputEventMouseMotion:
		if _dragging and _zoom>1:
			_pan += event.relative
			_page.queue_redraw()
	else:
		return
	get_viewport().set_input_as_handled()

func _paint() -> void:
	if not visible:
		return
	var view := _page.size
	var area := view-Vector2(0,KEY_HEIGHT)
	var size := PAGE*minf(area.x/PAGE.x,area.y/PAGE.y)*_zoom
	var uv := paper_uv(_metres)
	var middle := (area-size)*.5
	var half := (-middle).max(Vector2.ZERO)
	var origin := (area*.5-uv*size+_pan).clamp(middle-half,middle+half)
	_page.draw_rect(Rect2(Vector2.ZERO,view),Color("101916ed"))
	_page.draw_texture_rect(_print,Rect2(origin,size),false)
	var damage = get_parent().get("war_damage")
	var counts := [0,0,0,0,0]
	if is_instance_valid(damage):
		var lots: Array = damage.map_lots()
		# At world scale adjacent lots can overlap. Keep a collapse visible
		# above the surrounding intact properties until the reader zooms in.
		for state in [Status.INTACT,Status.DAMAGED,Status.PARTIAL,Status.REBUILDING,Status.FALLEN]:
			for lot: Array in lots:
				if lot[3]!=state:
					continue
				counts[state] += 1
				var point := origin+paper_uv(Vector2(lot[1],lot[2]))*size
				var side := 10 if _zoom>=6 else (4 if state==Status.INTACT else 7)
				var work: bool = state==Status.REBUILDING and _zoom>=6
				if work:
					side = 14
				var mark := Rect2((point-Vector2.ONE*side*.5).round(),Vector2.ONE*side)
				_page.draw_rect(mark.grow(1 if side<7 else 2),Color("152523"))
				_page.draw_rect(mark,INK[state])
				if work:
					_page.draw_string(ThemeDB.fallback_font,mark.position+Vector2(0,11),str(lot[4]),
						HORIZONTAL_ALIGNMENT_CENTER,side,12,Color("102123"))
	# Keep the reader's location precise without covering the building.
	var here := origin+uv*size
	var pin := here+Vector2(0,-23)
	_page.draw_line(pin,here,Color("371919"),3.)
	_page.draw_circle(here,2.,Color("fff7de"))
	_page.draw_texture_rect(_pin,Rect2(pin-Vector2.ONE*15,Vector2.ONE*30),false)
	_page.draw_rect(Rect2(0,area.y,view.x,KEY_HEIGHT),Color("132825"))
	_key(view,counts)
	var cell := Vector2i(((_metres-NORTH_WEST)/1000).floor().clamp(Vector2.ZERO,GRID-Vector2.ONE))
	var where := Lang.t("Estás aquí","You are here")+"   %s%d    X %d   Z %d"%[
		"ABCDEFGHIJKL"[cell.x],cell.y+1,roundi(_metres.x),roundi(_metres.y)]
	var help := Lang.t("Rueda: zoom    Arrastrar: mover    [F] Cerrar","Wheel: zoom    Drag: pan    [F] Close")
	if counts[Status.REBUILDING] and view.x>=1000:
		var phases := Lang.t("1 Desescombro    2 Andamios    3 Cubierta","1 Clearing    2 Scaffolding    3 Roofing")
		_page.draw_string(ThemeDB.fallback_font,Vector2(0,view.y-12),phases,HORIZONTAL_ALIGNMENT_CENTER,
			view.x-60,14,INK[Status.REBUILDING])
	_page.draw_string(ThemeDB.fallback_font,Vector2(18,view.y-12),where,HORIZONTAL_ALIGNMENT_LEFT,-1,16,Color("ffe4ad"))
	_page.draw_string(ThemeDB.fallback_font,Vector2(0,view.y-12),help,HORIZONTAL_ALIGNMENT_RIGHT,view.x-18,15,Color("f2eed6"))

func _key(view: Vector2, counts: Array) -> void:
	var labels := ["Intact","Damaged","Partial loss","Collapsed","Rebuilding"] if Lang.is_en() else \
		["Intacto","Dañado","Destrucción parcial","Derrumbado","En reconstrucción"]
	var font := ThemeDB.fallback_font
	var width := 0.
	var sizes := []
	var height := 15 if view.x>=900 else 12
	for i in labels.size():
		labels[i] += "  %d"%counts[i]
		var span := font.get_string_size(labels[i],HORIZONTAL_ALIGNMENT_LEFT,-1,height).x+18.
		sizes.append(span)
		width += span
	var gap := minf(40.,(view.x-width-20.)/4.)
	var x := (view.x-width-gap*4.)*.5
	for i in labels.size():
		_page.draw_rect(Rect2(x,view.y-52,10,10),INK[i])
		_page.draw_string(font,Vector2(x+18,view.y-41),labels[i],HORIZONTAL_ALIGNMENT_LEFT,-1,height,Color("f2eed6"))
		x += sizes[i]+gap
