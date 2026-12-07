extends MeshInstance3D
class_name RiverWater

const Swell = preload("res://scripts/SeaSwell.gd")
const BoatMask = preload("res://scripts/BoatWaterMask.gd")
var open_sea := false
var river_mouth_seam := Vector3.ZERO
var sea_surface: Swell.SurfaceSampler
var _time := 0.0
var _material: Material
var _night_amount := 0.0
var _is_lake := false
var shared_channel_material := false
var updates_channel_hulls := false
# Configure before entering the tree. Wave animation and sky lighting do not
# depend on a cubemap capture of the surrounding scene.
var scene_reflections_enabled := true
var _reflection: ReflectionProbe
var _reflection_timer := 0.0
var _captured_night_amount := 0.0
var _cloud_darkness := 0.0
var _captured_cloud_darkness := 0.0
var _reflection_dirty := false
static var _next_capture_msec := 0

func set_is_lake(value: bool) -> void:
	_is_lake = value

## Running-water look for channel meshes; legacy river materials also keep it
## in the still-water uniforms.
static func configure_running_water(material: ShaderMaterial) -> void:
	material.set_shader_parameter("river_water_color", Color(0.042, 0.088, 0.078))
	material.set_shader_parameter("river_normal_scale", 0.48)
	material.set_shader_parameter("river_roughness_scale", 0.14)
	material.set_shader_parameter("river_wave_height", .045)
	material.set_shader_parameter("river_flow_speed", .48)
	material.set_shader_parameter("river_mirror_strength", 0.35)

# Generated reaches only draw with the shared surface material; the sea (or a
# legacy standalone segment) owns its uniforms.
func _owns_material_settings() -> bool:
	return open_sea or not shared_channel_material

func _ready() -> void:
	# Hull presentation runs at 100. Mask the same transform that is drawn.
	process_priority = 110
	if material_override != null:
		_material = material_override if shared_channel_material else material_override.duplicate()
		material_override = _material
	if _is_lake and scene_reflections_enabled:
		layers = 1 << 19
		_reflection = ReflectionProbe.new()
		_reflection.name = "LakeReflection"
		var bounds := mesh.get_aabb().size
		_reflection.size = Vector3(bounds.x + 100.0, 100.0, bounds.z + 100.0)
		_reflection.position.y = 1.5
		_reflection.max_distance = maxf(bounds.x, bounds.z) + 100.0
		# Exclude grass, water and moving objects from the cached cubemap.
		_reflection.cull_mask = 0xFFFFF & ~((1 << 19) | (1 << 18) | (1 << 17) | (1 << 16))
		_reflection.reflection_mask = 1 << 19
		_reflection.mesh_lod_threshold = 8.0
		_reflection.box_projection = false
		_reflection.enable_shadows = false
		_reflection.intensity = 0.58
		_reflection.ambient_mode = ReflectionProbe.AMBIENT_DISABLED
		_reflection.update_mode = ReflectionProbe.UPDATE_ONCE
		add_child(_reflection)
		# Keep the cached capture fixed even if the water node is repositioned.
		var capture_transform := _reflection.global_transform
		_reflection.top_level = true
		_reflection.global_transform = capture_transform
		_captured_night_amount = _night_amount
		_captured_cloud_darkness = _cloud_darkness
	if _material is ShaderMaterial and not _owns_material_settings():
		_update_mirror()
		set_process(updates_channel_hulls)
		return
	if _is_lake and _material is ShaderMaterial:
		_material.set_shader_parameter("use_foam", false)
		_material.set_shader_parameter("normal_scale", 0.24)
		_material.set_shader_parameter("roughness_scale", 0.12)
		_material.set_shader_parameter("water_color", Color(0.024, 0.068, 0.075))
	if _material is ShaderMaterial:
		if open_sea:
			_material.set_shader_parameter("river_mouth_seam", river_mouth_seam)
			_material.set_shader_parameter("shallow_strength", 1.0)
			sea_surface = Swell.SurfaceSampler.new(mesh,global_transform)
			sea_surface.wave_scale = Swell.configure(_material, get_tree().current_scene)
		_material.set_shader_parameter("use_river_flow", not _is_lake)
		_material.set_shader_parameter("wave_height", .026 if _is_lake else .045)
		_material.set_shader_parameter("flow_speed", .35 if _is_lake else .48)
		_material.set_shader_parameter("beers_law", 1.0 if _is_lake else 1.0)
		if not _is_lake:
			_material.set_shader_parameter("normal_scale", 0.48)
			_material.set_shader_parameter("roughness_scale", 0.14)
			_material.set_shader_parameter("water_color", Color(0.042, 0.088, 0.078))
			_material.set_shader_parameter("use_foam", true)
			configure_running_water(_material)
		_material.set_shader_parameter("night_amount", _night_amount)
	_update_mirror()
	# Shader TIME already animates river flow. Only legacy UV animation and
	# lake reflection maintenance need a CPU callback.
	set_process(updates_channel_hulls or open_sea or _reflection != null or _material is StandardMaterial3D)

func _process(delta: float) -> void:
	_time += delta
	if (updates_channel_hulls or open_sea or _is_lake) and _material is ShaderMaterial:
		# The sea and the reaches can share one material: upload once per frame.
		var frame := Engine.get_process_frames()
		if int(_material.get_meta("boat_mask_frame", -1)) != frame:
			_material.set_meta("boat_mask_frame", frame)
			BoatMask.apply(_material, get_tree().get_nodes_in_group("water_boats"))
	if open_sea and _material is ShaderMaterial:
		sea_surface.wave_scale = Swell.configure(_material, get_tree().current_scene)
	if _reflection != null:
		_reflection_timer += delta
		var camera := get_viewport().get_camera_3d()
		var lighting_changed := absf(_night_amount - _captured_night_amount) >= 0.1 or absf(_cloud_darkness - _captured_cloud_darkness) >= 0.1
		if (_reflection_dirty or (_reflection_timer > 30.0 and lighting_changed)) and Time.get_ticks_msec() >= _next_capture_msec and camera != null and global_position.distance_to(camera.global_position) < _reflection.max_distance:
			if CombatProf.enabled:
				CombatProf.event("water.reflection_capture")
			_reflection_timer = 0.0
			_reflection_dirty = false
			_captured_night_amount = _night_amount
			_captured_cloud_darkness = _cloud_darkness
			_next_capture_msec = Time.get_ticks_msec() + 2000
			# A tiny alternating movement explicitly invalidates a cached probe.
			_reflection.global_position.y += 0.001 if _reflection.get_meta("raised", false) == false else -0.001
			_reflection.set_meta("raised", not _reflection.get_meta("raised", false))
	# Waves belong to the shader; moving whole segments separates their seams.
	if _material is StandardMaterial3D:
		var standard := _material as StandardMaterial3D
		standard.uv1_offset.x = fmod(_time * 0.055, 1.0)
		standard.uv1_offset.y = fmod(_time * 0.025, 1.0)

func request_reflection_refresh() -> void:
	# World generation completes after the water exists. Capture the completed
	# forest once, when a camera approaches; don't poll geometry every frame.
	_reflection_dirty = true

func set_night_amount(value: float, cloud_darkness := 0.0) -> void:
	var next_cloud := clampf(cloud_darkness, 0.0, 1.0)
	var next_amount := clampf(value, 0.0, 1.0)
	if is_equal_approx(next_amount, _night_amount) and is_equal_approx(next_cloud, _cloud_darkness):
		return
	_cloud_darkness = next_cloud
	_night_amount = next_amount
	if _material is ShaderMaterial:
		(_material as ShaderMaterial).set_shader_parameter("night_amount", _night_amount)
	_update_mirror()

# Reflejo tipo espejo: el color reflejado sigue el ciclo dia/noche, y en el lago
# (agua mas calma) el efecto es mas intenso que en los rios (mas turbulentos)
func _update_mirror() -> void:
	if not (_material is ShaderMaterial):
		return
	var mat := _material as ShaderMaterial
	var day_amount: float = 1.0 - _night_amount
	var mirror_col: Color = Color(0.02, 0.03, 0.05).lerp(Color(0.62, 0.78, 0.97), day_amount)
	mirror_col = mirror_col.lerp(Color(.29,.32,.34) * day_amount + Color(.009,.012,.016) * (1.0-day_amount), _cloud_darkness)
	mat.set_shader_parameter("mirror_color", mirror_col)
	if _owns_material_settings():
		mat.set_shader_parameter("mirror_strength", 0.38 if _is_lake else 0.35)
