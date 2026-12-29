extends CanvasLayer
## Client-only view. The telescope looks out of the dome. Binoculars are an
## ordinary item: they follow the survivor's eyes while they stay in hand, not
## the third-person camera behind a wall.
const Lang = preload("res://scripts/GameLang.gd")
const ITEM := "Prismáticos"
const TYPE := "tool_optics"
const WEIGHT := .95
const MODEL := "res://assets/models/props/binoculars.glb"
const PICKUP_PREFIX := "optics_"
const LAYER := 1 << 25
const GLASSES := [2,4,6,8,10,12]
const TELESCOPE := [4,8,12,16,24,32,48,64]

## Only a direct reticle hit reaches these; they never compete with nearby
## beds and loot in the proximity fallback, so they join no "interactable" group.
class Fixture extends Area3D:
	var aboard: Node3D
	var extent: Vector3

	func _init(at: Vector3, size: Vector3) -> void:
		position = at
		extent = size*.5
		collision_layer = LAYER
		collision_mask = 0
		monitoring = false
		monitorable = false
		add_to_group("field_optics")
		var shape := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = size
		shape.shape = box
		add_child(shape)

	static func eye_position(actor) -> Vector3:
		var height := 1.15 if actor.is_crouching else 1.65
		if actor.is_prone or actor.is_sitting:
			height = .45 if actor.is_prone else .92
		return actor.global_position + Vector3.UP * height

	func in_reach(actor) -> bool:
		if not is_visible_in_tree() or actor.is_puppet or actor.is_dead or actor.is_sleeping \
				or actor.rowing_boat != aboard or (aboard != null and not actor._boat_standing):
			return false
		var eye := eye_position(actor)
		# Stop on the near face, before the mounting or the tabletop.
		var local := to_local(eye)
		var face: Vector3 = to_global(local.clamp(-extent,extent))
		if eye.distance_squared_to(face) > 2.25 * 2.25:
			return false
		var query := PhysicsRayQueryParameters3D.create(eye,face,1,[actor.get_rid()])
		return get_world_3d().direct_space_state.intersect_ray(query).is_empty()

	func aimed_by(actor) -> bool:
		return actor == get_tree().current_scene.get("player") and in_reach(actor) \
			and actor._get_aimed_interaction_target() == self

class Telescope extends Fixture:
	var objective: Vector3
	var bearing: float

	func _init(at: Vector3, heading: float, lens_at: Vector3) -> void:
		super(at,Vector3(2.66,3.82,2.76))
		name = "Eyepiece"
		bearing = heading
		objective = lens_at

	func get_interaction_text(_actor = null) -> String:
		return Lang.t("[F] Usar telescopio","[F] Use telescope")

	func interact(actor) -> void:
		if aimed_by(actor):
			actor.use_optics(self)

## Binoculars on a table aboard. A world pickup would stay behind when the ship
## sails, so the hull keeps them, saves them and hands them over.
class DeckPair extends Fixture:
	var slot: int

	func _init(ship: Node3D, index: int, rest: Vector3) -> void:
		super(rest+Vector3.UP*.06,Vector3(.49,.235,.42))
		name = "Glasses%d" % index
		aboard = ship
		slot = index

	func get_interaction_text(_actor = null) -> String:
		return Lang.t("Prismáticos - [F] Coger y mirar | [C] Coger","Binoculars - [F] Pick up and look | [C] Pick up") + WorldAction.hand_hint()

	func collect(actor, in_hand := false) -> void:
		if aimed_by(actor):
			aboard.use_glasses(slot,in_hand)

	func interact(actor) -> void:
		if aimed_by(actor):
			aboard.use_glasses(slot,true,true)

static func glasses() -> Item:
	return Item.create(ITEM,TYPE,WEIGHT)

## Unlike the two moving tables, a fixed desk uses the normal world loot ID,
## claim, wear and depletion paths on both the client and the server.
static func place(world, key: String, surface: Vector3, yaw: float) -> void:
	world._create_pickup_item({"id":PICKUP_PREFIX+key, "name":ITEM, "type":TYPE, "weight":WEIGHT,
		"pos":surface, "pickup_size":Vector3(.44,.22,.44), "fixed_floor":true, "floor_y":surface.y,
		"paths":[MODEL], "scale":1.0, "rot":Vector3(0,rad_to_deg(yaw),0)})

var fixed := false
var lens := Camera3D.new()
var _scale := Control.new()
var _actor
var _telescope: Telescope
var _hud: CanvasLayer
var _body_visible := false
var _yaw := 0.0
var _tilt := 0.0
var _levels: Array
var _zoom := 0

## Pass no telescope to look through the binoculars in the actor's hand.
func begin(actor, telescope: Telescope = null) -> void:
	_actor = actor
	_telescope = telescope
	fixed = telescope != null
	_levels = TELESCOPE if fixed else GLASSES
	_zoom = 0 if fixed else 2
	_tilt = .015
	if fixed:
		_yaw = telescope.global_rotation.y + telescope.bearing
	else:
		# Keep looking where the player was already looking.
		_yaw = actor.rowing_boat.global_rotation.y + actor._rowing_view_yaw if actor.rowing_boat != null else actor.global_rotation.y
		_tilt = clampf(actor._pitch,-1.0,1.2)
	_body_visible = actor.third_person_model.visible
	actor.third_person_model.hide()
	var hud = actor.get_parent().get("hud")
	if is_instance_valid(hud) and hud.visible:
		_hud = hud
		_hud.hide()
	layer = 54
	process_priority = 10
	actor.add_child(self)
	lens.near = .07
	lens.far = maxf(actor.camera.far,3800 if fixed else 2050)
	add_child(lens)
	lens.make_current()
	var mask := ColorRect.new()
	add_child(mask)
	mask.mouse_filter = Control.MOUSE_FILTER_IGNORE
	mask.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	var glass := ShaderMaterial.new()
	glass.shader = load("res://shaders/field_optics.gdshader")
	glass.set_shader_parameter("single",fixed)
	mask.material = glass
	# The vignette shader would also black out text drawn on the same item.
	add_child(_scale)
	_scale.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_scale.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_scale.draw.connect(_readout)
	_update_lens()

func close() -> void:
	set_process(false)
	hide()
	_actor._optics = null
	if lens.current:
		_actor.camera.make_current()
	if is_instance_valid(_hud):
		_hud.show()
	if is_instance_valid(_actor.third_person_model):
		_actor.third_person_model.visible = _body_visible
	queue_free()

func handle(event: InputEvent) -> void:
	if event is InputEventMouseMotion:
		var step: float = _actor.mouse_sensitivity / _levels[_zoom]
		_yaw -= event.relative.x * step
		_tilt = clampf(_tilt-event.relative.y*step,-.46 if fixed else -1.43,1.55)
		_update_lens()
		return
	var change := 0
	if event is InputEventMouseButton and event.pressed:
		match event.button_index:
			MOUSE_BUTTON_RIGHT:
				close()
				return
			MOUSE_BUTTON_WHEEL_UP: change = 1
			MOUSE_BUTTON_WHEEL_DOWN: change = -1
	elif event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_H and not fixed:
			close()
			_actor._store_held_item()
			return
		if event.is_action_pressed("interact") or event.keycode == KEY_ESCAPE:
			close()
			return
		match event.keycode:
			KEY_EQUAL, KEY_PLUS, KEY_KP_ADD: change = 1
			KEY_MINUS, KEY_KP_SUBTRACT: change = -1
	if change:
		_zoom = clampi(_zoom+change,0,_levels.size()-1)
		_update_lens()

func _process(_delta: float) -> void:
	var in_place: bool = (is_instance_valid(_telescope) and _telescope.in_reach(_actor)) if fixed else _actor.can_raise_glasses()
	if not in_place or _actor.is_dead or _actor.is_sleeping or _actor._is_swimming or _actor.is_climbing_ladder \
			or Input.mouse_mode != Input.MOUSE_MODE_CAPTURED or not lens.current:
		close()
		return
	if not fixed:
		_follow_eyes()

func _follow_eyes() -> void:
	lens.global_position = Fixture.eye_position(_actor)
	var ship: Node3D = _actor.rowing_boat
	if ship != null:
		lens.global_position = ship.to_global(ship.hull_swell * ship.to_local(lens.global_position))
		_actor._rowing_view_yaw = _yaw-ship.global_rotation.y
	else:
		_actor.rotation.y = _yaw

func _update_lens() -> void:
	lens.fov = rad_to_deg(2*atan(tan(deg_to_rad(85)*.5)/_levels[_zoom]))
	lens.rotation = Vector3(_tilt,_yaw,0)
	if fixed:
		# The rotating slit is outside the concrete drum, not inside its roof.
		lens.global_position = _telescope.objective - lens.global_basis.z * 4.9
	else:
		_follow_eyes()
	_scale.queue_redraw()

func _readout() -> void:
	var size := _scale.size
	var font := _scale.get_theme_default_font()
	var px := clampi(roundi(size.y*.023),13,26)
	var bearing := posmod(roundi(-rad_to_deg(_yaw)),360)
	var label := "%dx    %03d°    %+.1f°" % [_levels[_zoom],bearing,rad_to_deg(_tilt)]
	var tip := Lang.t("Rueda: zoom    F / Esc: salir","Wheel: zoom    F / Esc: exit")
	_scale.draw_string(font,Vector2(0,px*1.4),label,HORIZONTAL_ALIGNMENT_CENTER,size.x,px,Color("#dbe8d1"))
	_scale.draw_string(font,Vector2(0,size.y-px*.54),tip,HORIZONTAL_ALIGNMENT_CENTER,size.x,px,Color("#b2bebd"))
