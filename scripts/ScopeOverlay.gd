extends Control

const GameLang = preload("res://scripts/GameLang.gd")
const Pump = preload("res://scripts/Shotgun.gd")

# Telescopic scope overlay. Masks the screen corners with black leaving a
# clear circular view in the center, and draws a reticle (crosshair + dot).
# Also shows wind direction/strength and breath hold status.

var scope_color := Color(0.0, 0.0, 0.0, 1.0)
var reticle_color := Color(0.0, 0.0, 0.0, 0.85)
var center_dot_color := Color(0.85, 0.0, 0.0, 0.95)
var _wind_label: Label = null
var _breath_label: Label = null
var _flash := 0.0   # destello del fogonazo visible a traves de la mira
var _hud_update_accum := 0.0
var _scope_fov := 15.0
var _magnification := 4.0
var _iron_sights := false
var _sight_item := ""
var _ads_viewport_container: SubViewportContainer = null
var _ads_viewport: SubViewport = null
var _ads_gun_rig: Node3D = null
var _ads_flash_light: OmniLight3D = null
var _ads_pump: Node3D = null
var _ads_recoil := 0.0

func prepare_m4(profile: Dictionary) -> void:
	set_process(false)
	_apply_profile(profile)
	# UPDATE_ONCE also renders a hidden viewport. Loading the GLBs alone
	# leaves the first material and MSAA draws on the first right click.
	_ads_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func set_aim_active(active: bool) -> void:
	set_process(active)
	visible = active
	if active:
		_sync_from_player()
		_on_vp_size_changed()
	else:
		_ads_viewport.render_target_update_mode = SubViewport.UPDATE_DISABLED
		_flash = 0.0
		_ads_recoil = 0.0
		_ads_gun_rig.transform = Transform3D.IDENTITY
		_ads_flash_light.light_energy = 0.0
		_hud_update_accum = 0.0
		_wind_label.text = ""
		_breath_label.text = ""

# Only the weapon is static. The live world, wind, ammo and breath indicators
# keep updating independently. The shotgun pump has its own animated tween.
func _refresh_m4_view() -> void:
	if _sight_item == PlayerController.M4_NAME and is_visible_in_tree():
		_ads_viewport.render_target_update_mode = SubViewport.UPDATE_ONCE

func muzzle_flash() -> void:
	_flash = 1.0
	_ads_recoil = 1.0
	if is_instance_valid(_ads_pump):
		Pump.animate_pump(_ads_pump)
	if _ads_flash_light != null and is_instance_valid(_ads_flash_light):
		_ads_flash_light.light_energy = 5.5
	_refresh_m4_view()
	queue_redraw()

func _sync_from_player() -> void:
	var scene := get_tree().current_scene if get_tree() != null else null
	if scene == null:
		return
	var player = scene.get_node_or_null("Player")
	if player != null and is_instance_valid(player) and player.has_method("get_rifle_info"):
		_apply_profile(player.get_rifle_info())

func _apply_profile(ri: Dictionary) -> void:
	_scope_fov = float(ri.get("scope_fov", 15.0))
	_magnification = float(ri.get("magnification", 4.0))
	_iron_sights = bool(ri.get("iron_sights", false))
	var item := str(ri.get("name", "")) if _iron_sights else ""
	if item == _sight_item:
		return
	_sight_item = item
	if is_instance_valid(_ads_viewport_container):
		_ads_viewport_container.hide()
		_ads_viewport_container.queue_free()
		_ads_viewport_container = null
		_ads_viewport = null
		_ads_gun_rig = null
		_ads_flash_light = null
		_ads_pump = null
		_flash = 0.0
		_ads_recoil = 0.0
	_ensure_ads_viewport()
	queue_redraw()

func _ready() -> void:
	set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	get_viewport().size_changed.connect(_on_vp_size_changed)
	if visible:
		_sync_from_player()
	# Wind indicator label
	_wind_label = Label.new()
	_wind_label.name = "WindIndicator"
	_wind_label.set_anchors_preset(Control.PRESET_TOP_RIGHT)
	_wind_label.offset_left = -410.0
	_wind_label.offset_top = 20.0
	_wind_label.offset_right = -10.0
	_wind_label.offset_bottom = 60.0
	_wind_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_wind_label.add_theme_color_override("font_color", Color(0.9, 0.85, 0.6, 0.9))
	_wind_label.add_theme_font_size_override("font_size", 14)
	add_child(_wind_label)
	# Breath hold status label
	_breath_label = Label.new()
	_breath_label.name = "BreathStatus"
	_breath_label.set_anchors_preset(Control.PRESET_BOTTOM_RIGHT)
	_breath_label.offset_left = -120.0
	_breath_label.offset_top = -40.0
	_breath_label.offset_right = -10.0
	_breath_label.offset_bottom = -10.0
	_breath_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_breath_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7, 0.9))
	_breath_label.add_theme_font_size_override("font_size", 13)
	add_child(_breath_label)

func _process(_delta: float) -> void:
	if _flash > 0.0 or _ads_recoil > 0.0:
		_flash = maxf(0.0, _flash - _delta * 7.0)
		var pump_shot := _sight_item == Pump.NAME
		_ads_recoil = maxf(0.0, _ads_recoil - _delta * (8.0 if pump_shot else 11.0))
		if _ads_gun_rig != null and is_instance_valid(_ads_gun_rig):
			_ads_gun_rig.position = Vector3(0.0, -0.008 if pump_shot else -0.005, -0.07 if pump_shot else -0.042) * _ads_recoil
			_ads_gun_rig.rotation_degrees = Vector3((-2.0 if pump_shot else -0.65) * _ads_recoil, 0.0, 0.0)
		if _ads_flash_light != null and is_instance_valid(_ads_flash_light):
			_ads_flash_light.light_energy = 5.5 * _flash
		_refresh_m4_view()
		queue_redraw()
	_hud_update_accum += _delta
	var refresh_hud := _hud_update_accum >= 0.10
	if refresh_hud:
		_hud_update_accum = 0.0
	if not refresh_hud:
		return
	var cur_scene := get_tree().current_scene if get_tree() != null else null
	if cur_scene == null:
		return
	var player = cur_scene.get_node_or_null("Player")
	if player == null or not is_instance_valid(player):
		return
	if not player.has_method("get_wind_info"):
		return
	var wind: Dictionary = player.get_wind_info()
	var strength: float = wind.get("strength", 0.0)
	var dir: Vector3 = wind.get("direction", Vector3.ZERO)
	# Convert wind direction to compass bearing
	var bearing := rad_to_deg(atan2(dir.x, dir.z))
	if bearing < 0.0:
		bearing += 360.0
	var compass: String = "N"
	if bearing < 22.5 or bearing >= 337.5:
		compass = "N"
	elif bearing < 67.5:
		compass = "NE"
	elif bearing < 112.5:
		compass = "E"
	elif bearing < 157.5:
		compass = "SE"
	elif bearing < 202.5:
		compass = "S"
	elif bearing < 247.5:
		compass = "SW"
	elif bearing < 292.5:
		compass = "W"
	else:
		compass = "NW"
	var wind_text := "Viento: %.1f m/s %s" % [strength, compass]
	if player.has_method("get_rifle_info"):
		var ri: Dictionary = player.get_rifle_info()
		_apply_profile(ri)
		var zoom_label := "%.0f× · Cero %d m · Rueda: aumentos · Alt+rueda: distancia\n" % [_magnification,int(ri.get("zero_range",100.0))]
		if _sight_item == Pump.NAME:
			zoom_label = GameLang.t("Escopeta de corredera · Mira abierta\n", "Pump shotgun · Open sight\n")
		elif _iron_sights:
			zoom_label = "Punto de mira · Cero 100 m\n"
		elif bool(ri.get("zoom_fixed", false)):
			zoom_label = "%.0f× fija · Cero 100 m\n" % _magnification
		wind_text = zoom_label + wind_text
		queue_redraw()
		var mags_left: int = int(ri.get("magazines_left", 0))
		if _sight_item == Pump.NAME:
			wind_text+="\nCartuchos: %d/%d · Reserva: %d [R]"%[int(ri.magazine),int(ri.mag_size),int(ri.reserve)]
		else:
			wind_text += "\nMunición: %d/%d · Cargadores: %d (%d) [R]" % [int(ri.get("magazine", 0)), int(ri.get("mag_size", 5)), mags_left, int(ri.get("reserve", 0))]
	if _wind_label != null:
		_wind_label.text = wind_text
	# Breath hold status
	if player.has_method("_is_breath_held"):
		pass
	if player.get("_breath_hold_active") == true:
		var hold_t: float = player.get("_breath_hold_timer")
		var remaining := maxf(0.0, PlayerController.BREATH_HOLD_DURATION - hold_t)
		_breath_label.text = "Aguantando: %.1fs" % remaining
		_breath_label.add_theme_color_override("font_color", Color(0.7, 0.85, 0.7, 0.9))
	elif player.get("_breath_hold_recover") > 0.0:
		_breath_label.text = "Recuperando..."
		_breath_label.add_theme_color_override("font_color", Color(0.85, 0.6, 0.6, 0.9))
	else:
		_breath_label.text = "Shift: aguantar"

func _on_vp_size_changed() -> void:
	if not is_visible_in_tree():
		return
	_ensure_ads_viewport()
	# Showing a SubViewportContainer switches its viewport back to UPDATE_ALWAYS.
	_refresh_m4_view()
	queue_redraw()

func _ensure_ads_viewport() -> void:
	if _sight_item.is_empty():
		return
	var vp_sz := get_viewport_rect().size
	if vp_sz.x < 2.0 or vp_sz.y < 2.0:
		vp_sz = Vector2(1280.0, 720.0)
	if _ads_viewport_container != null and is_instance_valid(_ads_viewport_container):
		_ads_viewport_container.visible = true
		_ads_viewport_container.size = vp_sz
		return
	_ads_viewport_container = SubViewportContainer.new()
	_ads_viewport_container.name = "AdsViewportContainer"
	_ads_viewport_container.set_anchors_preset(Control.PRESET_TOP_LEFT)
	_ads_viewport_container.size = vp_sz
	_ads_viewport_container.stretch = true
	_ads_viewport_container.mouse_filter = Control.MOUSE_FILTER_IGNORE
	# Below this Control's own _draw so the blurred iron-sight overlay paints
	# on top of the 3D view (compatibility renderer has no real DOF).
	_ads_viewport_container.z_index = -1
	add_child(_ads_viewport_container)
	move_child(_ads_viewport_container, 0)

	_ads_viewport = SubViewport.new()
	_ads_viewport.name = "AdsViewport"
	_ads_viewport.size = Vector2i(int(vp_sz.x), int(vp_sz.y))
	_ads_viewport.transparent_bg = true
	_ads_viewport.own_world_3d = true
	_ads_viewport.msaa_3d = Viewport.MSAA_4X
	_ads_viewport.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	_ads_viewport_container.add_child(_ads_viewport)

	var root3d := Node3D.new()
	root3d.name = "AdsRoot3D"
	_ads_viewport.add_child(root3d)

	var ads_env := WorldEnvironment.new()
	var env := Environment.new()
	env.background_mode = Environment.BG_CLEAR_COLOR
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.88, 0.90, 0.95)
	env.ambient_light_energy = 0.55
	ads_env.environment = env
	root3d.add_child(ads_env)

	# Key + rim directional lights for realistic anodized gunmetal speculars
	var key_light := DirectionalLight3D.new()
	key_light.rotation_degrees = Vector3(-48.0, 28.0, 0.0)
	key_light.light_color = Color(1.0, 0.97, 0.92)
	key_light.light_energy = 1.05
	root3d.add_child(key_light)

	var rim_light := DirectionalLight3D.new()
	rim_light.rotation_degrees = Vector3(-22.0, -145.0, 0.0)
	rim_light.light_color = Color(0.75, 0.82, 0.95)
	rim_light.light_energy = 0.75
	root3d.add_child(rim_light)

	# Soft fill from the shooter's side so the sights are readable
	var fill_light := OmniLight3D.new()
	fill_light.position = Vector3(0.0, 0.72, -0.55)
	fill_light.light_color = Color(1.0, 0.98, 0.95)
	fill_light.light_energy = 0.5
	fill_light.omni_range = 1.6
	root3d.add_child(fill_light)

	_ads_gun_rig = Node3D.new()
	root3d.add_child(_ads_gun_rig)
	if _sight_item == Pump.NAME:
		_build_pump_view(root3d)
	elif _sight_item == PlayerController.M4_NAME:
		_build_m4_view(root3d)

func _build_pump_view(root3d: Node3D) -> void:
	_ads_gun_rig.name = "PumpAdsRig"
	var prop := (load(Pump.MODEL) as PackedScene).instantiate() as Node3D
	_ads_gun_rig.add_child(prop)
	_ads_pump = prop.find_child("pump", true, false)
	var cam := Camera3D.new()
	cam.name = "AdsCamera3D"
	cam.near = 0.02
	cam.fov = 40.0
	root3d.add_child(cam)
	cam.look_at_from_position(Pump.ADS_EYE, Pump.SIGHT_TIP, Vector3.UP)
	_ads_flash_light = OmniLight3D.new()
	_ads_flash_light.light_color = Color(1.0, 0.72, 0.32)
	_ads_flash_light.light_energy = 0.0
	_ads_flash_light.omni_range = 1.3
	_ads_gun_rig.add_child(_ads_flash_light)
	_ads_flash_light.position = prop.find_child("muzzle", true, false).position

func _build_m4_view(root3d: Node3D) -> void:
	_ads_gun_rig.name = "M4AdsRig"
	# Scale the internal M4 hierarchy by 10x so vertices live in normal meter
	# units (~1.8 m long) instead of 0.01x centimeters (avoids near-clip plane culling).
	var gun_scale_root := Node3D.new()
	gun_scale_root.name = "GunScaleRoot"
	gun_scale_root.scale = Vector3.ONE * 10.0
	_ads_gun_rig.add_child(gun_scale_root)

	var m4_scene := load("res://assets/models/weapons/m4_carbine_rifle.glb") as PackedScene
	if m4_scene != null:
		var m4_inst := m4_scene.instantiate() as Node3D
		if m4_inst != null:
			for node in m4_inst.find_children("*", "MeshInstance3D", true, false):
				var mi := node as MeshInstance3D
				if "Bullets" in str(mi.name) or "Iron_Sight" in str(mi.name) or "Reloader" in str(mi.name) or "Stock" in str(mi.name) or "Butt" in str(mi.name) or "Handle" in str(mi.name):
					mi.visible = false
				if mi.mesh != null:
					for s_idx in range(mi.mesh.get_surface_count()):
						var mat := mi.get_active_material(s_idx) as StandardMaterial3D
						if mat != null:
							var m_dup := mat.duplicate() as StandardMaterial3D
							m_dup.metallic = minf(mat.metallic, 0.45)
							m_dup.albedo_color = mat.albedo_color * Color(.65,.67,.70,1)
							m_dup.roughness = 0.48
							mi.set_surface_override_material(s_idx, m_dup)
			gun_scale_root.add_child(m4_inst)

	# Real A2 rear-sight package (countersunk peep disc + stem, open U-ears,
	# cradle housing, knurled windage drum, Picatinny clamp + front A2 post
	# and wings) authored in the rifle's own coordinate space by
	# tools/blender/make_m4_rear_sight_v2.py — drops in at scale 1.
	var sight_scene := load("res://assets/models/weapons/m4_rear_sight.glb") as PackedScene
	if sight_scene != null:
		var sight := sight_scene.instantiate() as Node3D
		if sight != null:
			var sight_mat := StandardMaterial3D.new()
			sight_mat.albedo_color = Color(0.15, 0.16, 0.175)
			sight_mat.metallic = 0.55
			sight_mat.roughness = 0.42
			for node in sight.find_children("*", "MeshInstance3D", true, false):
				var smi := node as MeshInstance3D
				smi.material_override = sight_mat
			gun_scale_root.add_child(sight)

	# Warm muzzle flash light ahead of the front sight base
	_ads_flash_light = OmniLight3D.new()
	_ads_flash_light.position = Vector3(0.0, 0.060, 0.085)
	_ads_flash_light.light_color = Color(1.0, 0.72, 0.32)
	_ads_flash_light.light_energy = 0.0
	_ads_flash_light.omni_range = 3.0
	gun_scale_root.add_child(_ads_flash_light)

	# First-person camera ON the M4's real sight line: eye ~12.5 cm behind
	# the rear aperture, looking straight through it to the tip of the A2
	# front post (y=0.0621, z=0.0445 in model units, x10 here), so the front
	# post tip projects to the exact screen center.
	var cam := Camera3D.new()
	cam.name = "AdsCamera3D"
	cam.near = 0.02
	cam.far = 20.0
	cam.fov = 26.0
	root3d.add_child(cam)
	var cam_pos := Vector3(0.0, 0.582, -0.555)
	var target_pos := Vector3(0.0, 0.582, 0.445)
	cam.look_at_from_position(cam_pos, target_pos, Vector3.UP)

func _draw_iron_sights(vp_size: Vector2, center: Vector2) -> void:
	# The transparent viewport draws the equipped prop; this layer only adds the vignette.
	var h := minf(vp_size.x, vp_size.y)
	var vig_r := vp_size.length() * 0.46
	for i in range(6):
		var t := float(i) / 5.0
		var r := vig_r + t * h * 0.22
		draw_arc(center, r, 0.0, TAU, 96, Color(0.0, 0.0, 0.0, 0.06 * (t + 0.3)), h * 0.09, true)
	if _flash > 0.0:
		for i in range(3):
			var t := float(i) / 3.0
			draw_circle(center + Vector2(0.0, h * 0.02), h * (0.04 + t * 0.08) * _flash, Color(1.0, 0.78, 0.36, 0.14 * _flash * (1.0 - t)))

func _draw() -> void:
	var vp_size := get_viewport_rect().size
	var center := vp_size * 0.5
	if _iron_sights:
		_draw_iron_sights(vp_size, center)
		return
	var radius: float = min(vp_size.x, vp_size.y) * 0.4
	# Mask the area outside the circle by drawing a very thick ring that
	# reaches beyond the screen corners. The inside of the ring stays clear.
	var screen_diag: float = vp_size.length()
	var ring_width: float = screen_diag
	draw_arc(center, radius + ring_width * 0.5, 0.0, TAU, 128, scope_color, ring_width, true)
	# Thin dark rim just inside the clear circle to suggest the scope tube.
	draw_arc(center, radius, 0.0, TAU, 128, Color(0.0, 0.0, 0.0, 0.9), 4.0, true)
	# Crosshair lines (clipped to the circle radius).
	draw_line(Vector2(center.x, center.y - radius), Vector2(center.x, center.y + radius), reticle_color, 1.5, true)
	draw_line(Vector2(center.x - radius, center.y), Vector2(center.x + radius, center.y), reticle_color, 1.5, true)
	# Center aim dot.
	draw_circle(center, 1.3, center_dot_color)
	# Destello del fogonazo: brillo calido en la parte baja del visor
	if _flash > 0.0:
		var glow_pos := center + Vector2(0.0, radius * 0.45)
		for i in range(4):
			var t := float(i) / 4.0
			var gr := radius * (0.18 + t * 0.4) * _flash
			var ga := 0.12 * _flash * (1.0 - t)
			draw_circle(glow_pos, gr, Color(1.0, 0.8, 0.45, ga))
	# First-focal-plane reticle: ticks subtend 1 mrad at every zoom.
	var pixels_per_mrad := vp_size.y * .5 / tan(deg_to_rad(_scope_fov)*.5) * .001
	for i in range(1, 11):
		var offset := i*pixels_per_mrad
		if offset > radius*.88: break
		var half_tick := 5.0 if i%5==0 else 2.5
		for side in [-1,1]:
			draw_line(center+Vector2(offset*side,-half_tick),center+Vector2(offset*side,half_tick),reticle_color,1.0,true)
			draw_line(center+Vector2(-half_tick,offset*side),center+Vector2(half_tick,offset*side),reticle_color,1.0,true)
	# Soft inner edge around the lens, without tinting the aiming area.
	for i in range(8):
		draw_arc(center,radius-i*1.8,0,TAU,128,Color(0,0,0,.24*(1.0-i/8.0)),2.0,true)
