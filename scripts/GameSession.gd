extends Node

const GraphicsSettings = preload("res://scripts/GraphicsSettings.gd")

var selected_character_id: String = ""
var selected_character_scene: PackedScene
var selected_clothing_color: Color = Color(0.5, 0.5, 0.5)
var selected_top_color: Color = Color(0.5, 0.5, 0.5)
var selected_bottom_color: Color = Color(0.3, 0.3, 0.3)
var selected_shoes_color: Color = Color(0.15, 0.15, 0.15)
var selected_hair_color: Color = Color(0.2, 0.15, 0.1)
var selected_skin_color: Color = Color(0.8, 0.7, 0.6)
var _render_suspended := false
var _root_update_mode: RenderingServer.ViewportUpdateMode
var _shared_sky: Sky
var _sky_mode: Sky.ProcessMode
var _sky_size: Sky.RadianceSize
var _normal_scale: float

func _ready() -> void:
	var marker := OS.get_environment("LD_CLOUD_IDLE_FILE")
	var shared := OS.get_environment("LD_CLOUD_SHARED_FILE")
	if (marker.is_empty() and shared.is_empty()) or not GraphicsSettings.cloud_mode() or DisplayServer.get_name() == "headless":
		return
	if OS.has_feature("dedicated_server") or get_node("/root/NetworkManager").is_dedicated_server:
		return
	var timer := Timer.new()
	timer.process_mode = Node.PROCESS_MODE_ALWAYS
	timer.wait_time = 0.2
	timer.timeout.connect(_update_stream_rendering.bind(marker, shared))
	add_child(timer)
	timer.start()

func _update_stream_rendering(marker: String, shared: String) -> void:
	# Loading awaits frame_post_draw. Never park it halfway through warmup.
	# Only stop drawing: the physics, survival and network clocks stay live.
	var scene := get_tree().current_scene
	var idle := not marker.is_empty() and is_instance_valid(scene) and not scene.has_node("LoadingOverlay") and FileAccess.file_exists(marker)
	if not idle and not shared.is_empty():
		_update_gpu_budget(scene if FileAccess.file_exists(shared) else null)
	if idle == _render_suspended:
		return
	_render_suspended = idle
	# Godot 4.7 can still draw offscreen to flush pending Vulkan resources.
	# Suppress the world pass too, then restore the window's original mode.
	var viewport := get_tree().root.get_viewport_rid()
	if idle:
		_root_update_mode = RenderingServer.viewport_get_update_mode(viewport)
	RenderingServer.viewport_set_update_mode(viewport, RenderingServer.VIEWPORT_UPDATE_DISABLED if idle else _root_update_mode)
	RenderingServer.render_loop_enabled = not idle

func _update_gpu_budget(scene: Node) -> void:
	var world := scene.get_node_or_null("WorldEnvironment") as WorldEnvironment if scene != null else null
	var sky := world.environment.sky if world != null and world.environment != null else null
	if sky == _shared_sky:
		return
	var viewport := get_viewport()
	if _shared_sky != null:
		_shared_sky.radiance_size = _sky_size
		_shared_sky.process_mode = _sky_mode
		viewport.scaling_3d_scale = _normal_scale
	_shared_sky = sky
	if sky == null:
		return
	# Only the reflected sky and the 3D pass get cheaper. The window, HUD,
	# visible sky shader, draw distances and simulation keep their settings.
	_sky_mode = sky.process_mode
	_sky_size = sky.radiance_size
	_normal_scale = viewport.scaling_3d_scale
	sky.process_mode = Sky.PROCESS_MODE_INCREMENTAL
	sky.radiance_size = Sky.RADIANCE_SIZE_64
	viewport.scaling_3d_scale = minf(_normal_scale, .85)

func select_character(definition: CharacterDefinition) -> void:
	if definition == null:
		selected_character_id = ""
		selected_character_scene = null
		return
	selected_character_id = definition.character_id
	selected_character_scene = definition.character_scene
	selected_clothing_color = definition.top_color
	selected_top_color = definition.top_color
	selected_bottom_color = definition.bottom_color
	selected_shoes_color = definition.shoes_color
	selected_hair_color = definition.hair_color
	selected_skin_color = definition.skin_color

func has_selection() -> bool:
	return not selected_character_id.is_empty()
