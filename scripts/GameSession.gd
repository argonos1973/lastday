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

func _ready() -> void:
	var marker := OS.get_environment("LD_CLOUD_IDLE_FILE")
	if marker.is_empty() or not GraphicsSettings.cloud_mode() or DisplayServer.get_name() == "headless":
		return
	if OS.has_feature("dedicated_server") or get_node("/root/NetworkManager").is_dedicated_server:
		return
	var timer := Timer.new()
	timer.process_mode = Node.PROCESS_MODE_ALWAYS
	timer.wait_time = 0.2
	timer.timeout.connect(_update_stream_rendering.bind(marker))
	add_child(timer)
	timer.start()

func _update_stream_rendering(marker: String) -> void:
	# Loading awaits frame_post_draw. Never park it halfway through warmup.
	# Only stop drawing: the physics, survival and network clocks stay live.
	var scene := get_tree().current_scene
	var idle := is_instance_valid(scene) and not scene.has_node("LoadingOverlay") and FileAccess.file_exists(marker)
	if idle == _render_suspended:
		return
	_render_suspended = idle
	RenderingServer.render_loop_enabled = not idle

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
