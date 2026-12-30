extends MeshInstance3D
class_name RiverWater

const Swell = preload("res://scripts/SeaSwell.gd")
const BoatMask = preload("res://scripts/BoatWaterMask.gd")
const Wash = preload("res://scripts/RotorWash.gd")
const WATER_LAYER := 1 << 19
var open_sea := false
var river_mouth_seam := Vector3.ZERO
var sea_surface: Swell.SurfaceSampler
var _wash: Wash
var _sea_drift := Vector2.ZERO
var _underwater: MeshInstance3D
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

## Flow changes the ripple direction, not the colour or reflective response.
static func configure_running_water(material: ShaderMaterial) -> void:
	material.set_shader_parameter("river_normal_scale", 0.40)
	material.set_shader_parameter("river_flow_speed", .48)

# Generated reaches only draw with the shared surface material; the sea (or a
# legacy standalone segment) owns its uniforms.
func _owns_material_settings() -> bool:
	return open_sea or not shared_channel_material

func _ready() -> void:
	# Hull presentation runs at 100. Mask the same transform that is drawn.
	process_priority = 110
	# The cached lake reflection must also illuminate its adjoining channel.
	layers = WATER_LAYER
	if material_override != null:
		_material = material_override if shared_channel_material else material_override.duplicate()
		material_override = _material
	if _is_lake and scene_reflections_enabled:
		_reflection = ReflectionProbe.new()
		_reflection.name = "LakeReflection"
		var bounds := mesh.get_aabb().size
		_reflection.size = Vector3(bounds.x + 100.0, 100.0, bounds.z + 100.0)
		_reflection.position.y = 1.5
		_reflection.max_distance = maxf(bounds.x, bounds.z) + 100.0
		# Exclude grass, water and moving objects from the cached cubemap.
		_reflection.cull_mask = 0xFFFFF & ~((1 << 19) | (1 << 18) | (1 << 17) | (1 << 16))
		_reflection.reflection_mask = WATER_LAYER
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
		set_process(updates_channel_hulls or _reflection != null)
		return
	if _material is ShaderMaterial:
		if open_sea:
			_material.set_shader_parameter("river_mouth_seam", river_mouth_seam)
			_material.set_shader_parameter("shallow_strength", 1.0)
			sea_surface = Swell.SurfaceSampler.new(mesh,global_transform)
			_wash = Wash.new()
			sea_surface.wave_scale = Swell.configure(_material, get_tree().current_scene)
		_material.set_shader_parameter("use_river_flow", not _is_lake)
		_material.set_shader_parameter("flow_speed", .35 if _is_lake else .48)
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
			BoatMask.apply(_material, get_tree().get_nodes_in_group("water_boats"), true)
	if open_sea and _material is ShaderMaterial:
		sea_surface.wave_scale = Swell.configure(_material, get_tree().current_scene)
		_wash.update(self,_material,sea_surface)
		# Integrate the current wind instead of rotating distant islands' UVs
		# about (0,0) on every gust. Only the sea owner advances the material.
		var wind: Vector2 = _material.get_shader_parameter("sea_wind")
		var state: float = _material.get_shader_parameter("sea_state")
		var travel := wind * lerpf(.42, 1.65, state) * minf(delta, .25)
		# All sea_drift coefficients in water.gdshader repeat after 100 m.
		_sea_drift = (_sea_drift + travel).posmod(100.0)
		_material.set_shader_parameter("sea_drift", _sea_drift)
		_update_submersion()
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

# Only the sea owner checks the camera, never the individual river chunks.
# The headpond and mountain springs have their own local water levels.
func _update_submersion() -> void:
	var camera := get_viewport().get_camera_3d()
	var world := get_parent()
	var depth := 0.0
	if camera != null and (camera.global_position.y < 1.7 or camera.global_position.x <= GameConst.WEST_SEAM):
		var eye := camera.global_position
		if Swell.BOUNDS.has_point(Vector2(eye.x, eye.z)):
			var height := sea_surface.height_at(eye, Swell.seconds())
			if height > eye.y and world.has_method("get_sea_depth_at") and world.get_sea_depth_at(eye) > 0.0:
				depth = height - eye.y
		elif world.has_method("get_river_surface_y_at"):
			var height: float = world.get_river_surface_y_at(eye)
			if height > eye.y and world.has_method("get_river_depth_at") and world.get_river_depth_at(eye) > 0.0:
				depth = height - eye.y
	if depth <= .005:
		if _underwater != null:
			_underwater.visible = false
		return
	if _underwater == null:
		var quad := QuadMesh.new()
		quad.size = Vector2(2, 2)
		var scatter := ShaderMaterial.new()
		scatter.shader = load("res://shaders/underwater_scatter.gdshader")
		scatter.set_shader_parameter("wave_field", _material.get_shader_parameter("wave_field"))
		scatter.render_priority = 5
		_underwater = MeshInstance3D.new()
		_underwater.name = "UnderwaterScatter"
		_underwater.mesh = quad
		_underwater.material_override = scatter
		_underwater.layers = WATER_LAYER
		_underwater.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		_underwater.extra_cull_margin = 2.0
		add_child(_underwater)
	_underwater.visible = true
	_underwater.global_position = camera.global_position
	var mat := _underwater.material_override as ShaderMaterial
	var sun := world.get_node_or_null("Sun") as DirectionalLight3D
	mat.set_shader_parameter("submersion", depth)
	mat.set_shader_parameter("sun_direction", sun.global_basis.z if sun != null else Vector3.UP)
	mat.set_shader_parameter("daylight", (1.0 - _night_amount) * (1.0 - .78 * _cloud_darkness))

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

# Reflected light follows the same weather and daylight across all water.
func _update_mirror() -> void:
	if not (_material is ShaderMaterial):
		return
	var mat := _material as ShaderMaterial
	var day_amount: float = 1.0 - _night_amount
	var mirror_col: Color = Color(0.02, 0.03, 0.05).lerp(Color(0.62, 0.78, 0.97), day_amount)
	mirror_col = mirror_col.lerp(Color(.29,.32,.34) * day_amount + Color(.009,.012,.016) * (1.0-day_amount), _cloud_darkness)
	mat.set_shader_parameter("mirror_color", mirror_col)
