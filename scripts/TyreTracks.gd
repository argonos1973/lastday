extends MultiMeshInstance3D
## One circular buffer per rendered world, not one node per impression.
const LIMIT := 768
const SECONDS := 18.
var _clock := 0.
var _last := 0.
var _cursor := 0
var _ink: ShaderMaterial

static func for_world(world: Node):
	var tracks := world.get_node_or_null("TyreTracks")
	if tracks == null:
		tracks = new()
		tracks.name = "TyreTracks"
		world.add_child(tracks)
	return tracks

func _ready() -> void:
	top_level = true
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_ink = ShaderMaterial.new()
	_ink.shader = load("res://shaders/tyre_track.gdshader")
	_ink.set_shader_parameter("grain",load("res://shaders/wave_field.png"))
	material_override = _ink
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.use_custom_data = true
	multimesh.mesh = PlaneMesh.new()
	multimesh.instance_count = LIMIT
	multimesh.visible_instance_count = 0

func stamp(a: Vector3, b: Vector3, up: Vector3, width: float, slip: float, paved: bool) -> void:
	var along := a.direction_to(b)
	var side := up.cross(along).normalized()
	var span := a.distance_to(b)+.018
	var axes := Basis(side*width*.5,along.cross(side),along*span*.5)
	multimesh.set_instance_transform(_cursor,Transform3D(axes,(a+b)*.5+up*.008))
	multimesh.set_instance_custom_data(_cursor,Color(_clock,span,slip,float(paved)))
	_cursor = (_cursor+1)%LIMIT
	if multimesh.visible_instance_count < LIMIT:
		multimesh.visible_instance_count += 1
	_last = _clock
	set_process(true)

func _process(delta: float) -> void:
	_clock += delta
	_ink.set_shader_parameter("expires",_clock-SECONDS)
	if _clock-_last > SECONDS:
		multimesh.visible_instance_count = 0
		_clock = 0.
		_cursor = 0
		set_process(false)
