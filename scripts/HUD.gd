extends CanvasLayer
class_name HUD

const CraftingSystemScript = preload("res://scripts/CraftingSystem.gd")
const HudIconScript = preload("res://scripts/HudIcon.gd")
const ItemThumbnail3DScript = preload("res://scripts/ItemThumbnail3D.gd")
const MilitaryJacketsScript = preload("res://scripts/MilitaryJackets.gd")
const GameLang = preload("res://scripts/GameLang.gd")

var player
var day_cycle
var main_node = null
var _damage_overlay: ColorRect = null
var _damage_shader_mat: ShaderMaterial = null
var _grade_overlay: ColorRect = null
var _grade_shader_mat: ShaderMaterial = null
var _damage_flash: float = 0.0
var _low_health_pulse: float = 0.0
var _sleep_fade: float = 0.0
# Pulso de warm-up: mostrar el overlay de grading unos frames detrás del
# overlay de carga compila la copia de pantalla ahora (~190 ms la primera
# vez) y no al cruzar el umbral de salud en combate.
var _grade_warm_frames: int = 0
var _prev_health: float = 100.0

var root: Control
var status_panel: PanelContainer
var _status_grid: GridContainer = null
var _stats_toggle_btn: Button = null
var _stats_collapsed: bool = false
var clock_panel: PanelContainer = null
var _clock_details_row: HBoxContainer = null
var _clock_toggle_btn: Button = null
var _clock_collapsed: bool = false
var inventory_panel: PanelContainer
var survival_inventory: PanelContainer
var craft_panel: PanelContainer = null
var craft_panel_visible := false
var craft_panel_items: VBoxContainer = null
var _craft_backdrop: ColorRect
var _craft_hint: PanelContainer
var _craft_hint_available := false
var _craft_hint_timer := 0.0
var _craft_materials: Label
var _craft_tool: Label
var _craft_count: Label
var inventory_grid: GridContainer
var inventory_weight_label: Label
var real_clock_label: Label
var survival_label: Label
var temp_label: Label
var hand_stats_label: Label
var _weather_timer := 0.0
var _weather_http: HTTPRequest
var _geo_http: HTTPRequest
var _real_temp := "--"
var _real_temp_parsed := -999.0
var _weather_loading := false
var _weather_retry_timer := 0.0
var _stats_refresh_timer := 0.0
var _stats_dirty := true
var _clock_refresh_timer := 0.0
var _real_weather_code := -1
var _real_rain := 0.0
var _real_snow := 0.0
var _real_cloud_cover := -1.0
var _real_wind_speed := 0.0
var _real_wind_direction := 0.0
var _real_weather_desc := ""
var _geo_lat := 41.38
var _geo_lon := 2.17
var _geo_location_name := ""
var _geo_resolved := false
var prompt_label: Label
var crosshair_dot: ColorRect
var crosshair_ring_h: ColorRect
var crosshair_ring_v: ColorRect
var _crosshair_rifle_mode := false
var _crosshair_bow_aim_mode := false
var _xh_segs: Array = []       # 4 segmentos de cruceta dinamica (t,b,l,r)
var _bow_drop_pins: Array = [] # 3 pines de caida balistica al apuntar con arco
var _xh_gap := 6.0             # separacion actual en pixeles
var _hit_marker_a: ColorRect
var _hit_marker_b: ColorRect
var _hit_marker_timer := 0.0
var notice_label: Label
var objective_label: Label
var equipment_hand_label: Label
var equipment_clothing_label: Label
var equipment_backpack_label: Label
var inventory_visible := false
var _inventory_tween: Tween
var _hand_store_button: Button
var _back_use_buttons: Array[Button] = []
var notice_timer := 0.0
var countdown_label: Label = null
var countdown_timer := 0.0
var countdown_total := 0.0
var countdown_text := ""
var status_icons := {}
var selected_slot_index := -1
var slot_action_label: Label = null
var _inv_refresh_timer := 0.0
var _inv_category_filter := "all"
var _inv_category_buttons: Dictionary = {}
var _inv_sort_mode := 0 # 0=none, 1=type, 2=name, 3=weight
var _inv_sort_button: Button = null
var _inv_tooltip: PanelContainer = null
var _inv_tooltip_label: Label = null
var _drag_source_index := -1
var _drag_visual: Control = null
var _debug_temp_timer := 0.0
var players_panel: PanelContainer = null
var players_list_box: VBoxContainer = null
var players_hint: Label = null
var players_list_visible := false
var _players_refresh_timer := 0.0
var chat_panel: PanelContainer = null
var chat_messages_box: VBoxContainer = null
var chat_target_row: HBoxContainer = null
var chat_target_scroller: ScrollContainer = null
var chat_messages_scroller: ScrollContainer = null
var chat_group_builder_box: VBoxContainer = null
var chat_group_name_input: LineEdit = null
var chat_input_row: HBoxContainer = null
var chat_input: LineEdit = null
var chat_mic_btn: Button = null
var chat_close_btn: Button = null
var voice_status_label: Label = null
var voice_status_panel: PanelContainer = null
var voice_status_dot: ColorRect = null
var chat_open := false
var voice_mic_active := false
var _voice_target_peer_id := 0
var _voice_target_group_id := ""
var _mic_player: AudioStreamPlayer = null
var _mic_capture: AudioEffectCapture = null
var _mic_out_buffer: PackedByteArray = PackedByteArray()
var _mic_Peak_accum := 0.0
var _mic_resample_phase := 0.0
var _mic_gate_tail := 0
var _voice_players: Dictionary = {} # sender_id -> AudioStreamPlayer
var _voice_playbacks: Dictionary = {} # sender_id -> AudioStreamGeneratorPlayback
var _voice_speaking_timers: Dictionary = {} # sender_id -> {"name": String, "group": String, "time": float}
const VOICE_SAMPLE_RATE := 12000.0
const VOICE_PACKET_SAMPLES := 600
var chat_group_builder_open := false
var chat_selected_group_members: Dictionary = {} # peer_id -> bool
var chat_target_peer_id := 0 # >0 = peer_id en chat 1 a 1
var chat_target_group_id := "" # != "" = group_id en chat de grupo
var _chat_conversations: Dictionary = {} # conv_key ("dm_<pid>" | "grp_<gid>") -> Array
var _chat_history: Array = [] # vista activa de la conversacion seleccionada
var _chat_fade_timer := 0.0
const CHAT_MAX_MESSAGES := 8
const CHAT_VISIBLE_SECONDS := 10.0
var _context_menu: PanelContainer = null
var _context_menu_slot_index := -1
var _context_menu_recipes: Array = []
var _context_menu_has_eat := false
var _context_menu_has_light := false
var _context_menu_has_drink := false
var _context_menu_has_cut := false
var _context_menu_has_back := false

func setup(new_player, new_day_cycle, new_main_node = null) -> void:
	# Keep the HUD above world, weather and any fullscreen scene effects.  The
	# night environment must darken the 3D world only, never the interface.
	layer = 10
	player = new_player
	day_cycle = new_day_cycle
	main_node = new_main_node
	add_to_group("hud")
	_build_ui()
	var sailing := preload("res://scripts/SailingInstruments.gd").new()
	sailing.player = player
	sailing.inventory_panel = inventory_panel
	root.add_child(sailing)
	var flight := preload("res://scripts/HelicopterInstruments.gd").new()
	flight.player = player
	flight.inventory_panel = inventory_panel
	root.add_child(flight)
	_apply_aim_layout()
	player.prompt_changed.connect(_set_prompt)
	player.notice.connect(show_notice)
	player.inventory.changed.connect(_update_inventory)
	player.inventory.condition_changed.connect(_update_inventory)
	player.stats.changed.connect(_on_stats_changed)
	_update_inventory()
	_update_stats()
	_stats_dirty = false

func _process(delta: float) -> void:
	if player == null:
		return
	_ensure_hud_visibility()
	_craft_hint_timer += delta
	if _craft_hint_timer >= 0.4:
		_craft_hint_timer = 0.0
		_update_craft_hint_state()
	_sync_craft_visibility()
	_stats_refresh_timer += delta
	if _stats_dirty and _stats_refresh_timer >= 0.10:
		_stats_refresh_timer = 0.0
		_stats_dirty = false
		_update_stats()
	_clock_refresh_timer += delta
	if _clock_refresh_timer >= 0.25:
		_clock_refresh_timer = 0.0
		_update_real_clock()
	_weather_timer += delta
	if _weather_timer >= 60.0:
		_weather_timer = 0.0
		_fetch_weather()
	if _weather_retry_timer > 0.0:
		_weather_retry_timer -= delta
		if _weather_retry_timer <= 0.0:
			_fetch_weather()
			_weather_retry_timer = 15.0
	_update_damage_overlay(delta)
	if inventory_visible:
		_inv_refresh_timer += delta
		if _inv_refresh_timer >= 0.5 and selected_slot_index < 0:
			_inv_refresh_timer = 0.0
			_update_inventory()
		_update_inv_tooltip_hover()
	if notice_timer > 0.0:
		notice_timer -= delta
		if notice_timer <= 0.0:
			notice_label.text = ""
	if countdown_timer > 0.0:
		countdown_timer -= delta
		if countdown_timer <= 0.0:
			countdown_timer = 0.0
			countdown_label.visible = false
		else:
			var remaining: int = ceili(countdown_timer)
			countdown_label.text = "%s... %ds" % [countdown_text, remaining]
	if _hit_marker_timer > 0.0:
		_hit_marker_timer -= delta
		if _hit_marker_timer <= 0.0:
			if _hit_marker_a != null:
				_hit_marker_a.visible = false
			if _hit_marker_b != null:
				_hit_marker_b.visible = false
	if players_list_visible:
		_players_refresh_timer += delta
		if _players_refresh_timer >= 0.5:
			_players_refresh_timer = 0.0
			_update_players_list()
	var multi_active := can_use_chat()
	if players_hint != null and not players_list_visible:
		players_hint.text = GameLang.t("[P] Jugadores  ·  [T / Enter] Chat  ·  [V] Micro", "[P] Players  ·  [T / Enter] Chat  ·  [V] Mic") if multi_active else GameLang.t("[P] Jugadores", "[P] Players")
	if not multi_active:
		if voice_mic_active:
			set_voice_mic_active(false)
		if chat_open:
			close_chat()
		if chat_panel != null:
			chat_panel.visible = false
		if voice_status_panel != null:
			voice_status_panel.visible = false
	else:
		_process_voice_chat(delta)
		if chat_panel != null and not chat_open:
			if _chat_fade_timer > 0.0:
				_chat_fade_timer -= delta
				chat_panel.visible = not _chat_history.is_empty()
				chat_panel.modulate.a = clampf(_chat_fade_timer / 2.0, 0.0, 1.0)
			else:
				chat_panel.visible = false

func _build_players_panel() -> void:
	var net = get_node_or_null("/root/NetworkManager")
	var is_mp: bool = net != null and net.has_method("join_game") and (net.get("is_connected") or net.get("peer") != null)
	# Tiny hint below the clock panel — multiplayer only.
	players_hint = Label.new()
	players_hint.text = GameLang.t("[P] Jugadores  ·  [T / Enter] Chat  ·  [V] Micro  ·  [Y] Info  ·  [U] Stats", "[P] Players  ·  [T / Enter] Chat  ·  [V] Mic  ·  [Y] Info  ·  [U] Stats")
	players_hint.position = Vector2(20, 54)
	players_hint.add_theme_font_size_override("font_size", 12)
	players_hint.add_theme_color_override("font_color", Color(0.6, 0.62, 0.55, 0.8))
	players_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	players_hint.visible = is_mp
	root.add_child(players_hint)

	voice_status_panel = PanelContainer.new()
	voice_status_panel.position = Vector2(18, 72)
	voice_status_panel.custom_minimum_size = Vector2(280, 30)
	voice_status_panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	voice_status_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.035, 0.045, 0.038, 0.88), Color(0.36, 0.43, 0.34, 0.72), 1))
	voice_status_panel.visible = false
	root.add_child(voice_status_panel)
	var voice_status_row := HBoxContainer.new()
	voice_status_row.add_theme_constant_override("separation", 7)
	voice_status_panel.add_child(voice_status_row)
	voice_status_dot = ColorRect.new()
	voice_status_dot.custom_minimum_size = Vector2(7, 7)
	voice_status_dot.color = Color(0.47, 0.69, 0.42)
	voice_status_dot.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	voice_status_row.add_child(voice_status_dot)
	voice_status_label = Label.new()
	voice_status_label.add_theme_font_size_override("font_size", 13)
	voice_status_label.add_theme_color_override("font_color", Color(0.84, 0.89, 0.78))
	voice_status_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	voice_status_row.add_child(voice_status_label)

	players_panel = PanelContainer.new()
	players_panel.offset_left = 18
	players_panel.offset_top = 110
	players_panel.anchor_left = 0.0
	players_panel.anchor_top = 0.0
	players_panel.anchor_right = 0.0
	players_panel.anchor_bottom = 0.0
	players_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	players_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.06, 0.07, 0.06, 0.92), Color(0.45, 0.48, 0.42, 0.7), 1))
	players_panel.visible = false
	root.add_child(players_panel)
	players_list_box = VBoxContainer.new()
	players_list_box.add_theme_constant_override("separation", 5)
	players_list_box.mouse_filter = Control.MOUSE_FILTER_STOP
	players_panel.add_child(players_list_box)

func toggle_players_list() -> void:
	var net = get_node_or_null("/root/NetworkManager")
	if net == null or not (net.get("is_connected") or net.get("peer") != null):
		return
	players_list_visible = not players_list_visible
	if players_panel != null:
		players_panel.visible = players_list_visible
	if players_hint != null:
		players_hint.visible = not players_list_visible
	if players_list_visible:
		_update_players_list()
		if can_use_chat():
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		if not chat_open and not inventory_visible and not craft_panel_visible and player != null and not player.get("is_dead"):
			Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _update_players_list() -> void:
	if players_list_box == null:
		return
	for c in players_list_box.get_children():
		c.queue_free()
	var title := Label.new()
	title.add_theme_font_size_override("font_size", 13)
	title.add_theme_color_override("font_color", Color(0.72, 0.68, 0.42))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	players_list_box.add_child(title)
	var count := 0
	var other_count := 0
	var net = get_node_or_null("/root/NetworkManager")
	if net != null:
		var my_id: int = net.get_my_id() if net.has_method("get_my_id") else -1
		var ids: Array = net.players.keys()
		ids.sort()
		for pid in ids:
			var pdata: Dictionary = net.players[pid]
			if pdata.get("offline", false):
				continue
			var pname := str(pdata.get("char_name", ""))
			if pname.is_empty():
				pname = str(pdata.get("name", GameLang.t("Jugador", "Player")))
			var dead := str(pdata.get("anim", "")).begins_with("dead")
			if int(pid) == my_id:
				var line := Label.new()
				line.text = GameLang.t("• %s (tú)%s", "• %s (you)%s") % [pname, " †" if dead else ""]
				line.add_theme_font_size_override("font_size", 15)
				line.add_theme_color_override("font_color", Color(0.5, 0.48, 0.42) if dead else Color(0.9, 0.9, 0.84))
				line.mouse_filter = Control.MOUSE_FILTER_IGNORE
				players_list_box.add_child(line)
			else:
				other_count += 1
				var target_pid := int(pid)
				var name_btn := Button.new()
				name_btn.flat = true
				name_btn.alignment = HORIZONTAL_ALIGNMENT_LEFT
				name_btn.text = "• %s%s" % [pname, " †" if dead else ""]
				name_btn.add_theme_font_size_override("font_size", 15)
				name_btn.add_theme_color_override("font_color", Color(0.5, 0.48, 0.42) if dead else Color(0.92, 0.94, 0.84))
				name_btn.add_theme_color_override("font_hover_color", Color(1.0, 0.88, 0.48))
				name_btn.pressed.connect(func():
					players_list_visible = false
					if players_panel != null:
						players_panel.visible = false
					if players_hint != null:
						players_hint.visible = true
					open_chat(target_pid)
				)
				players_list_box.add_child(name_btn)
			count += 1
	var all_groups := _all_chat_groups()
	if not all_groups.is_empty():
		var gtitle := Label.new()
		gtitle.text = GameLang.t("GRUPOS (clic para unirte / abrir)", "GROUPS (click to join / open)")
		gtitle.add_theme_font_size_override("font_size", 12)
		gtitle.add_theme_color_override("font_color", Color(0.66, 0.78, 0.56))
		players_list_box.add_child(gtitle)
		var my_id2: int = net.get_my_id() if (net != null and net.has_method("get_my_id")) else -1
		for g in all_groups:
			var gid := str(g.get("id", ""))
			var gname := str(g.get("name", GameLang.t("Grupo", "Group")))
			var members: Array = g.get("members", [])
			var joined := members.has(my_id2)
			var gbtn := Button.new()
			gbtn.flat = true
			gbtn.alignment = HORIZONTAL_ALIGNMENT_LEFT
			gbtn.text = "• 👥 %s (%d)%s" % [gname, members.size(), "" if joined else GameLang.t("  [Unirse]", "  [Join]")]
			gbtn.add_theme_font_size_override("font_size", 14)
			gbtn.add_theme_color_override("font_color", Color(0.68, 0.95, 0.78) if joined else Color(0.84, 0.88, 0.78))
			gbtn.add_theme_color_override("font_hover_color", Color(1.0, 0.90, 0.50))
			gbtn.pressed.connect(func():
				players_list_visible = false
				if players_panel != null:
					players_panel.visible = false
				if players_hint != null:
					players_hint.visible = true
				join_or_select_chat_group(gid)
			)
			players_list_box.add_child(gbtn)
	if other_count >= 1:
		var grp_btn := Button.new()
		grp_btn.text = GameLang.t("+ Crear grupo", "+ Create group")
		grp_btn.add_theme_font_size_override("font_size", 12)
		grp_btn.pressed.connect(func():
			players_list_visible = false
			if players_panel != null:
				players_panel.visible = false
			if players_hint != null:
				players_hint.visible = true
			open_chat_group_builder()
		)
		players_list_box.add_child(grp_btn)
	title.text = GameLang.t("JUGADORES (%d) — clic en nombre para chatear", "PLAYERS (%d) — click a name to chat") % count if other_count >= 1 else GameLang.t("JUGADORES (%d)", "PLAYERS (%d)") % count

func _online_players_count() -> int:
	var net = get_node_or_null("/root/NetworkManager")
	if net == null or not (net.get("is_connected") == true or net.get("peer") != null):
		return 0
	var count := 0
	var pdict: Dictionary = net.get("players") if net.get("players") is Dictionary else {}
	for pid in pdict.keys():
		var pdata = pdict[pid]
		if pdata is Dictionary and not bool(pdata.get("offline", false)):
			count += 1
	return count

func can_use_chat() -> bool:
	return _online_players_count() >= 2

func _other_online_peers() -> Array:
	var out: Array = []
	var net = get_node_or_null("/root/NetworkManager")
	if net == null:
		return out
	var my_id: int = net.get_my_id() if net.has_method("get_my_id") else -1
	var pdict: Dictionary = net.get("players") if net.get("players") is Dictionary else {}
	var ids: Array = pdict.keys()
	ids.sort()
	for pid in ids:
		if int(pid) == my_id:
			continue
		var pdata = pdict[pid]
		if pdata is Dictionary and not bool(pdata.get("offline", false)):
			var pname := str(pdata.get("char_name", ""))
			if pname.is_empty():
				pname = str(pdata.get("name", GameLang.t("Jugador_%d", "Player_%d") % int(pid)))
			out.append({"id": int(pid), "name": pname})
	return out

func _all_chat_groups() -> Array:
	var out: Array = []
	var net = get_node_or_null("/root/NetworkManager")
	if net == null:
		return out
	var gdict: Dictionary = net.get("chat_groups") if net.get("chat_groups") is Dictionary else {}
	for gid in gdict.keys():
		var ginfo = gdict[gid]
		if ginfo is Dictionary:
			out.append(ginfo)
	return out

func _my_chat_groups() -> Array:
	var out: Array = []
	var net = get_node_or_null("/root/NetworkManager")
	if net == null:
		return out
	var my_id: int = net.get_my_id() if net.has_method("get_my_id") else -1
	var gdict: Dictionary = net.get("chat_groups") if net.get("chat_groups") is Dictionary else {}
	for gid in gdict.keys():
		var ginfo = gdict[gid]
		if ginfo is Dictionary:
			var members: Array = ginfo.get("members", [])
			if members.has(my_id):
				out.append(ginfo)
	return out

func join_or_select_chat_group(group_id: String) -> void:
	if group_id.is_empty():
		return
	var net = get_node_or_null("/root/NetworkManager")
	if net != null and net.get("is_connected") == true:
		var my_id: int = net.get_my_id() if net.has_method("get_my_id") else -1
		var gdict: Dictionary = net.get("chat_groups") if net.get("chat_groups") is Dictionary else {}
		if gdict.has(group_id):
			var members: Array = gdict[group_id].get("members", [])
			if not members.has(my_id) and net.has_method("join_chat_group"):
				if net.get("is_host") == true:
					net.join_chat_group(group_id)
				else:
					net.join_chat_group.rpc_id(1, group_id)
	if not chat_open:
		open_chat(-1, group_id)
	else:
		set_chat_group(group_id)

func _active_conversation_key() -> String:
	if not chat_target_group_id.is_empty():
		return "grp_" + chat_target_group_id
	if chat_target_peer_id > 0:
		return "dm_%d" % chat_target_peer_id
	return ""

func _build_chat_panel() -> void:
	chat_panel = PanelContainer.new()
	chat_panel.anchor_left = 0.0
	chat_panel.anchor_top = 1.0
	chat_panel.anchor_right = 0.0
	chat_panel.anchor_bottom = 1.0
	chat_panel.offset_left = 18
	chat_panel.offset_top = -450
	chat_panel.offset_right = 520
	chat_panel.offset_bottom = -128
	chat_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var frame := _panel_style(Color(0.025, 0.035, 0.030, 0.94), Color(0.58, 0.57, 0.40, 0.88), 1)
	frame.set_corner_radius_all(9)
	frame.content_margin_left = 12
	frame.content_margin_right = 12
	frame.content_margin_top = 10
	frame.content_margin_bottom = 10
	chat_panel.add_theme_stylebox_override("panel", frame)
	chat_panel.visible = false
	root.add_child(chat_panel)

	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 8)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chat_panel.add_child(vbox)

	var header := HBoxContainer.new()
	header.add_theme_constant_override("separation", 8)
	vbox.add_child(header)
	var title := Label.new()
	title.text = GameLang.t("COMUNICACIONES", "COMMS")
	title.add_theme_font_size_override("font_size", 14)
	title.add_theme_color_override("font_color", Color(0.91, 0.82, 0.48))
	title.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	header.add_child(title)
	var channel_badge := Label.new()
	channel_badge.text = GameLang.t("RADIO · PRIVADO", "RADIO · PRIVATE")
	channel_badge.add_theme_font_size_override("font_size", 10)
	channel_badge.add_theme_color_override("font_color", Color(0.66, 0.76, 0.62))
	header.add_child(channel_badge)

	chat_target_scroller = ScrollContainer.new()
	chat_target_scroller.custom_minimum_size = Vector2(0, 32)
	chat_target_scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	chat_target_scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	chat_target_scroller.mouse_filter = Control.MOUSE_FILTER_STOP
	chat_target_scroller.visible = false
	vbox.add_child(chat_target_scroller)
	chat_target_row = HBoxContainer.new()
	chat_target_row.add_theme_constant_override("separation", 5)
	chat_target_row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_target_scroller.add_child(chat_target_row)

	chat_group_builder_box = VBoxContainer.new()
	chat_group_builder_box.add_theme_constant_override("separation", 4)
	chat_group_builder_box.visible = false
	vbox.add_child(chat_group_builder_box)

	chat_messages_scroller = ScrollContainer.new()
	chat_messages_scroller.custom_minimum_size = Vector2(0, 142)
	chat_messages_scroller.size_flags_vertical = Control.SIZE_EXPAND_FILL
	chat_messages_scroller.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_messages_scroller.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	chat_messages_scroller.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_AUTO
	chat_messages_scroller.mouse_filter = Control.MOUSE_FILTER_PASS
	vbox.add_child(chat_messages_scroller)
	chat_messages_box = VBoxContainer.new()
	chat_messages_box.add_theme_constant_override("separation", 5)
	chat_messages_box.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_messages_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	chat_messages_scroller.add_child(chat_messages_box)

	chat_input_row = HBoxContainer.new()
	chat_input_row.add_theme_constant_override("separation", 6)
	chat_input_row.visible = false
	vbox.add_child(chat_input_row)

	chat_input = LineEdit.new()
	chat_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	chat_input.placeholder_text = GameLang.t("Selecciona un jugador o grupo con el ratón...", "Select a player or group with the mouse...")
	chat_input.max_length = 160
	chat_input.add_theme_font_size_override("font_size", 13)
	chat_input.add_theme_color_override("font_color", Color(0.95, 0.96, 0.90))
	chat_input.add_theme_stylebox_override("normal", _panel_style(Color(0.065, 0.075, 0.065, 0.98), Color(0.36, 0.41, 0.34, 0.9), 1))
	chat_input.add_theme_stylebox_override("focus", _panel_style(Color(0.075, 0.09, 0.07, 1.0), Color(0.72, 0.66, 0.39, 1.0), 1))
	chat_input.visible = false
	chat_input.text_submitted.connect(_on_chat_submitted)
	chat_input.gui_input.connect(_on_chat_gui_input)
	chat_input_row.add_child(chat_input)

	chat_mic_btn = Button.new()
	chat_mic_btn.text = GameLang.t("🎙 HABLAR [V]", "🎙 TALK [V]")
	chat_mic_btn.add_theme_font_size_override("font_size", 11)
	chat_mic_btn.custom_minimum_size.x = 116
	_style_comms_button(chat_mic_btn, false, Color(0.76, 0.86, 0.70))
	chat_mic_btn.pressed.connect(toggle_voice_mic)
	chat_input_row.add_child(chat_mic_btn)

	chat_close_btn = Button.new()
	chat_close_btn.text = GameLang.t("CERRAR [Esc]", "CLOSE [Esc]")
	chat_close_btn.add_theme_font_size_override("font_size", 11)
	_style_comms_button(chat_close_btn, false, Color(0.82, 0.83, 0.77))
	chat_close_btn.pressed.connect(close_chat)
	chat_input_row.add_child(chat_close_btn)

func set_chat_target(peer_id: int) -> void:
	chat_target_peer_id = peer_id
	chat_target_group_id = ""
	chat_group_builder_open = false
	_refresh_chat_target_ui()
	_render_active_conversation()
	if chat_open and chat_input != null:
		chat_input.grab_focus()

func set_chat_group(group_id: String) -> void:
	chat_target_group_id = group_id
	chat_target_peer_id = 0
	chat_group_builder_open = false
	_refresh_chat_target_ui()
	_render_active_conversation()
	if chat_open and chat_input != null:
		chat_input.grab_focus()

func cycle_chat_target() -> void:
	var others := _other_online_peers()
	var groups := _my_chat_groups()
	var options: Array = []
	for entry in others:
		options.append({"type": "dm", "id": int(entry["id"])})
	for g in groups:
		options.append({"type": "grp", "id": str(g.get("id", ""))})
	if options.is_empty():
		return
	var cur_idx := -1
	for i in range(options.size()):
		var opt: Dictionary = options[i]
		if opt["type"] == "dm" and chat_target_group_id.is_empty() and int(opt["id"]) == chat_target_peer_id:
			cur_idx = i
			break
		if opt["type"] == "grp" and str(opt["id"]) == chat_target_group_id:
			cur_idx = i
			break
	var next_opt: Dictionary = options[(cur_idx + 1) % options.size()]
	if next_opt["type"] == "grp":
		set_chat_group(str(next_opt["id"]))
	else:
		set_chat_target(int(next_opt["id"]))

func open_chat_group_builder() -> void:
	if not can_use_chat():
		return
	if not chat_open:
		open_chat()
	chat_group_builder_open = true
	_refresh_chat_target_ui()
	if chat_group_name_input != null:
		chat_group_name_input.grab_focus()

func _confirm_create_chat_group() -> void:
	var gname := ""
	if chat_group_name_input != null:
		gname = chat_group_name_input.text.strip_edges()
	if gname.is_empty():
		show_notice(GameLang.t("Escribe un nombre para el grupo.", "Enter a name for the group."), 3.0)
		if chat_group_name_input != null:
			chat_group_name_input.grab_focus()
		return
	chat_group_builder_open = false
	var net = get_node_or_null("/root/NetworkManager")
	if net != null and net.get("is_connected") == true and net.has_method("create_chat_group"):
		if net.get("is_host") == true:
			var gid: String = net.create_chat_group(gname)
			if not gid.is_empty():
				set_chat_group(gid)
		else:
			net.create_chat_group.rpc_id(1, gname)
	_refresh_chat_target_ui()

func on_chat_group_synced(group_id: String, _group_name: String) -> void:
	var net = get_node_or_null("/root/NetworkManager")
	var my_id: int = net.get_my_id() if (net != null and net.has_method("get_my_id")) else -1
	var gdict: Dictionary = net.get("chat_groups") if (net != null and net.get("chat_groups") is Dictionary) else {}
	var is_member := false
	if gdict.has(group_id):
		var members: Array = gdict[group_id].get("members", [])
		is_member = members.has(my_id)
	if is_member and (chat_target_group_id.is_empty() and chat_target_peer_id <= 0):
		chat_target_group_id = group_id
	_refresh_chat_target_ui()
	_render_active_conversation()
	if players_list_visible:
		_update_players_list()

func _refresh_chat_target_ui() -> void:
	if voice_mic_active and not _voice_session_is_valid():
		set_voice_mic_active(false)
	if chat_target_row == null or chat_input == null or chat_group_builder_box == null:
		return
	var others := _other_online_peers()
	var my_groups := _my_chat_groups()
	var all_groups := _all_chat_groups()
	var net = get_node_or_null("/root/NetworkManager")
	var my_id: int = net.get_my_id() if (net != null and net.has_method("get_my_id")) else -1
	var valid_dm := false
	var target_label := ""
	for entry in others:
		if int(entry["id"]) == chat_target_peer_id:
			valid_dm = true
			target_label = str(entry["name"])
			break
	var valid_grp := false
	for g in my_groups:
		if str(g.get("id", "")) == chat_target_group_id:
			valid_grp = true
			target_label = str(g.get("name", GameLang.t("Grupo", "Group")))
			break
	if not valid_dm and not valid_grp:
		chat_target_group_id = ""
		if not others.is_empty():
			chat_target_peer_id = int(others[0]["id"])
			target_label = str(others[0]["name"])
		elif not my_groups.is_empty():
			chat_target_group_id = str(my_groups[0].get("id", ""))
			target_label = str(my_groups[0].get("name", GameLang.t("Grupo", "Group")))
		else:
			chat_target_peer_id = 0
	for c in chat_target_row.get_children():
		c.queue_free()
	var to_lbl := Label.new()
	to_lbl.text = GameLang.t("CANAL", "CHANNEL")
	to_lbl.add_theme_font_size_override("font_size", 10)
	to_lbl.add_theme_color_override("font_color", Color(0.61, 0.68, 0.56))
	chat_target_row.add_child(to_lbl)
	for entry in others:
		var pid: int = int(entry["id"])
		var pname: String = str(entry["name"])
		var pbtn := Button.new()
		var selected := (chat_target_group_id.is_empty() and chat_target_peer_id == pid)
		pbtn.text = ("● " + pname) if selected else pname
		pbtn.add_theme_font_size_override("font_size", 11)
		_style_comms_button(pbtn, selected, Color(0.91, 0.80, 0.45) if selected else Color(0.78, 0.84, 0.75))
		pbtn.pressed.connect(func(): set_chat_target(pid))
		chat_target_row.add_child(pbtn)
	for g in all_groups:
		var gid: String = str(g.get("id", ""))
		var gname: String = str(g.get("name", GameLang.t("Grupo", "Group")))
		var members: Array = g.get("members", [])
		var joined := members.has(my_id)
		var gbtn := Button.new()
		var gsel := (chat_target_group_id == gid)
		if gsel:
			gbtn.text = "● 👥 %s (%d)" % [gname, members.size()]
		elif joined:
			gbtn.text = "👥 %s (%d)" % [gname, members.size()]
		else:
			gbtn.text = GameLang.t("👥 %s [Unirse]", "👥 %s [Join]") % gname
		gbtn.add_theme_font_size_override("font_size", 11)
		_style_comms_button(gbtn, gsel, Color(0.69, 0.92, 0.70) if joined else Color(0.90, 0.78, 0.48))
		gbtn.pressed.connect(func(): join_or_select_chat_group(gid))
		chat_target_row.add_child(gbtn)
	var new_grp_btn := Button.new()
	new_grp_btn.text = GameLang.t("+ Crear grupo", "+ Create group")
	new_grp_btn.add_theme_font_size_override("font_size", 11)
	_style_comms_button(new_grp_btn, false, Color(0.84, 0.88, 0.78))
	new_grp_btn.pressed.connect(func():
		chat_group_builder_open = not chat_group_builder_open
		_refresh_chat_target_ui()
		if chat_group_builder_open and chat_group_name_input != null:
			chat_group_name_input.grab_focus()
	)
	chat_target_row.add_child(new_grp_btn)

	for c in chat_group_builder_box.get_children():
		c.queue_free()
	chat_group_builder_box.visible = chat_open and chat_group_builder_open
	if chat_group_builder_open:
		var gact_row := HBoxContainer.new()
		gact_row.add_theme_constant_override("separation", 6)
		chat_group_builder_box.add_child(gact_row)
		chat_group_name_input = LineEdit.new()
		chat_group_name_input.placeholder_text = GameLang.t("Nombre del nuevo grupo...", "New group name...")
		chat_group_name_input.max_length = 32
		chat_group_name_input.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		chat_group_name_input.add_theme_font_size_override("font_size", 12)
		chat_group_name_input.text_submitted.connect(func(_t): _confirm_create_chat_group())
		gact_row.add_child(chat_group_name_input)
		var create_btn := Button.new()
		create_btn.text = GameLang.t("Crear", "Create")
		create_btn.add_theme_font_size_override("font_size", 12)
		create_btn.pressed.connect(_confirm_create_chat_group)
		gact_row.add_child(create_btn)

	if not chat_target_group_id.is_empty():
		chat_input.placeholder_text = GameLang.t("Escribir a %s... [Enter: enviar · Esc: salir]", "Write to %s... [Enter: send · Esc: leave]") % target_label
	elif chat_target_peer_id > 0:
		chat_input.placeholder_text = GameLang.t("Escribir a %s... [Enter: enviar · Esc: salir]", "Write to %s... [Enter: send · Esc: leave]") % target_label
	else:
		chat_input.placeholder_text = GameLang.t("Selecciona un jugador o crea un grupo con el ratón...", "Select a player or create a group with the mouse...")

func open_chat(initial_target_peer_id: int = -1, initial_group_id: String = "") -> void:
	if chat_panel == null or chat_input == null:
		return
	if not can_use_chat():
		return
	if not initial_group_id.is_empty():
		chat_target_group_id = initial_group_id
		chat_target_peer_id = 0
	elif initial_target_peer_id > 0:
		chat_target_peer_id = initial_target_peer_id
		chat_target_group_id = ""
	_refresh_chat_target_ui()
	_render_active_conversation()
	chat_open = true
	_chat_fade_timer = CHAT_VISIBLE_SECONDS
	chat_panel.visible = true
	chat_panel.modulate.a = 1.0
	if chat_target_scroller != null:
		chat_target_scroller.visible = true
	if chat_input_row != null:
		chat_input_row.visible = true
	chat_input.visible = true
	chat_input.text = ""
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	chat_input.grab_focus()

func close_chat() -> void:
	if not chat_open:
		return
	chat_open = false
	chat_group_builder_open = false
	if chat_group_builder_box != null:
		chat_group_builder_box.visible = false
	if chat_target_scroller != null:
		chat_target_scroller.visible = false
	if chat_input_row != null:
		chat_input_row.visible = false
	if chat_input != null:
		chat_input.release_focus()
		chat_input.text = ""
		chat_input.visible = false
	if chat_panel != null:
		chat_panel.visible = can_use_chat() and not _chat_history.is_empty() and _chat_fade_timer > 0.0
	if not inventory_visible and not craft_panel_visible and not players_list_visible and player != null and not player.get("is_dead"):
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _on_chat_gui_input(event: InputEvent) -> void:
	if event is InputEventKey and event.pressed and not event.echo:
		if event.keycode == KEY_ESCAPE:
			close_chat()
			get_viewport().set_input_as_handled()
		elif event.keycode == KEY_TAB:
			cycle_chat_target()
			get_viewport().set_input_as_handled()

func _on_chat_submitted(new_text: String) -> void:
	var clean := new_text.strip_edges()
	var target_pid := chat_target_peer_id
	var target_gid := chat_target_group_id
	close_chat()
	if clean.is_empty():
		return
	if target_pid <= 0 and target_gid.is_empty():
		return
	var net = get_node_or_null("/root/NetworkManager")
	if net != null and net.get("is_connected") == true and net.has_method("send_chat_message"):
		if net.get("is_host") == true:
			net.send_chat_message(clean, target_pid, target_gid)
		else:
			net.send_chat_message.rpc_id(1, clean, target_pid, target_gid)

func _render_active_conversation() -> void:
	if chat_messages_box == null:
		return
	var conv_key := _active_conversation_key()
	_chat_history = (_chat_conversations.get(conv_key, []) as Array).duplicate() if _chat_conversations.has(conv_key) else []
	for c in chat_messages_box.get_children():
		c.queue_free()
	for entry in _chat_history:
		var row := HBoxContainer.new()
		row.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		row.add_theme_constant_override("separation", 0)
		var is_self := bool(entry.get("self", false))
		if is_self:
			var left_spacer := Control.new()
			left_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(left_spacer)
		var bubble := PanelContainer.new()
		bubble.size_flags_horizontal = Control.SIZE_SHRINK_END if is_self else Control.SIZE_SHRINK_BEGIN
		bubble.custom_minimum_size.x = 210
		var bubble_fill := Color(0.17, 0.20, 0.14, 0.94) if is_self else Color(0.10, 0.13, 0.12, 0.94)
		var bubble_border := Color(0.58, 0.51, 0.29, 0.72) if is_self else Color(0.32, 0.43, 0.37, 0.74)
		var bubble_style := _panel_style(bubble_fill, bubble_border, 1)
		bubble_style.set_corner_radius_all(7)
		bubble_style.content_margin_left = 9
		bubble_style.content_margin_right = 9
		bubble_style.content_margin_top = 6
		bubble_style.content_margin_bottom = 6
		bubble.add_theme_stylebox_override("panel", bubble_style)
		var bubble_box := VBoxContainer.new()
		bubble_box.add_theme_constant_override("separation", 2)
		bubble.add_child(bubble_box)
		var meta_row := HBoxContainer.new()
		meta_row.add_theme_constant_override("separation", 6)
		bubble_box.add_child(meta_row)
		var sender_lbl := Label.new()
		var sname := str(entry.get("sender", "Jugador"))
		var msg := str(entry.get("text", ""))
		var tname := str(entry.get("target", ""))
		var gid := str(entry.get("group_id", ""))
		sender_lbl.text = GameLang.t("TÚ", "YOU") if is_self else sname.to_upper()
		sender_lbl.add_theme_font_size_override("font_size", 10)
		sender_lbl.add_theme_color_override("font_color", Color(0.91, 0.78, 0.40) if is_self else (Color(0.64, 0.83, 0.68) if not gid.is_empty() else Color(0.78, 0.83, 0.74)))
		sender_lbl.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		sender_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		meta_row.add_child(sender_lbl)
		var context_lbl := Label.new()
		context_lbl.text = (GameLang.t("GRUPO · ", "GROUP · ") + (tname if not tname.is_empty() else GameLang.t("Grupo", "Group"))) if not gid.is_empty() else (GameLang.t("A ", "To ") + tname if is_self and not tname.is_empty() else "")
		context_lbl.add_theme_font_size_override("font_size", 9)
		context_lbl.add_theme_color_override("font_color", Color(0.62, 0.67, 0.58))
		context_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		meta_row.add_child(context_lbl)
		var time_lbl := Label.new()
		time_lbl.text = str(entry.get("time", ""))
		time_lbl.add_theme_font_size_override("font_size", 9)
		time_lbl.add_theme_color_override("font_color", Color(0.57, 0.60, 0.54))
		time_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		meta_row.add_child(time_lbl)
		var body_lbl := Label.new()
		body_lbl.text = msg
		body_lbl.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		body_lbl.custom_minimum_size.x = 190
		body_lbl.add_theme_font_size_override("font_size", 13)
		body_lbl.add_theme_color_override("font_color", Color(0.95, 0.95, 0.88))
		body_lbl.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bubble_box.add_child(body_lbl)
		row.add_child(bubble)
		if not is_self:
			var right_spacer := Control.new()
			right_spacer.size_flags_horizontal = Control.SIZE_EXPAND_FILL
			row.add_child(right_spacer)
		chat_messages_box.add_child(row)
	if chat_messages_scroller != null:
		call_deferred("_scroll_chat_to_bottom")

func _scroll_chat_to_bottom() -> void:
	if chat_messages_scroller != null and is_instance_valid(chat_messages_scroller):
		chat_messages_scroller.scroll_vertical = int(chat_messages_scroller.get_v_scroll_bar().max_value)

func add_chat_message(sender_name: String, text: String, is_self: bool = false, _is_private: bool = true, target_name: String = "", peer_key_id: int = 0, group_id: String = "", silent: bool = false) -> void:
	if chat_messages_box == null:
		return
	var conv_key := ""
	if not group_id.is_empty():
		conv_key = "grp_" + group_id
	elif peer_key_id > 0:
		conv_key = "dm_%d" % peer_key_id
	else:
		conv_key = _active_conversation_key()
		if conv_key.is_empty():
			conv_key = "dm_0"
	var list: Array = _chat_conversations.get(conv_key, [])
	list.append({"sender": sender_name, "text": text, "self": is_self, "target": target_name, "group_id": group_id, "time": Time.get_time_string_from_system().substr(0, 5)})
	while list.size() > CHAT_MAX_MESSAGES:
		list.pop_front()
	_chat_conversations[conv_key] = list
	# Si no estaba escribiendo en otra conversación, activar la que acaba de recibir mensaje
	if not chat_open:
		if not group_id.is_empty():
			chat_target_group_id = group_id
			chat_target_peer_id = 0
		elif peer_key_id > 0:
			chat_target_peer_id = peer_key_id
			chat_target_group_id = ""
	_render_active_conversation()
	# Mensajes silent (bots que hablan): quedan en el historial sin hacer
	# saltar la ventana — salvo en una conversacion que el jugador ya empezo:
	# la respuesta a lo que uno escribio o le dijo al bot es precisamente lo
	# que esta esperando ver. Lo no solicitado (provocaciones, ruegos ajenos)
	# sigue llegando en silencio.
	if silent:
		var conv_active := false
		for m in list:
			if bool((m as Dictionary).get("self", false)):
				conv_active = true
				break
		if not conv_active:
			return
	_chat_fade_timer = CHAT_VISIBLE_SECONDS
	if chat_panel != null and can_use_chat():
		chat_panel.visible = true
		chat_panel.modulate.a = 1.0

func _active_voice_target_label() -> String:
	if not chat_target_group_id.is_empty():
		for g in _my_chat_groups():
			if str(g.get("id", "")) == chat_target_group_id:
				return "👥 " + str(g.get("name", GameLang.t("Grupo", "Group")))
	if chat_target_peer_id > 0:
		for entry in _other_online_peers():
			if int(entry["id"]) == chat_target_peer_id:
				return str(entry["name"])
	return ""

func _ensure_mic_capture() -> void:
	if _mic_capture != null and _mic_player != null:
		return
	# CoreAudio must initialize input at boot; changing this at runtime cannot
	# create an input unit and would hide the output-only recovery state.
	if OS.get_name() != "macOS":
		ProjectSettings.set_setting("audio/driver/enable_input", true)
	var bus_name := "VoiceMicCapture"
	var bus_idx := AudioServer.get_bus_index(bus_name)
	if bus_idx < 0:
		AudioServer.add_bus()
		bus_idx = AudioServer.get_bus_count() - 1
		AudioServer.set_bus_name(bus_idx, bus_name)
	# IMPORTANTE: en Godot 4 set_bus_mute(true) salta los efectos del bus y deja
	# AudioEffectCapture en 0 frames. Mantenemos el bus sin mute para que el
	# efecto capture la onda completa y silenciamos la salida tras la captura.
	AudioServer.set_bus_mute(bus_idx, false)
	AudioServer.set_bus_volume_db(bus_idx, -80.0)
	var found_cap: AudioEffectCapture = null
	var has_silencer := false
	for i in range(AudioServer.get_bus_effect_count(bus_idx)):
		var eff := AudioServer.get_bus_effect(bus_idx, i)
		if eff is AudioEffectCapture:
			found_cap = eff as AudioEffectCapture
		elif eff is AudioEffectAmplify:
			has_silencer = true
	if found_cap == null:
		found_cap = AudioEffectCapture.new()
		# El drenaje ocurre en _process: frames largos por streaming de mundo
		# (ciudad) desbordaban 0.25 s y tiraban la voz al moverse. 1.0 s da
		# margen para hitches de ~medio segundo sin perder captura.
		found_cap.buffer_length = 1.0
		AudioServer.add_bus_effect(bus_idx, found_cap, 0)
	if not has_silencer:
		var silencer := AudioEffectAmplify.new()
		silencer.volume_db = -80.0
		AudioServer.add_bus_effect(bus_idx, silencer)
	_mic_capture = found_cap
	if _mic_player == null:
		_mic_player = AudioStreamPlayer.new()
		_mic_player.name = "VoiceMicInput"
		_mic_player.bus = bus_name
		_mic_player.stream = AudioStreamMicrophone.new()
		add_child(_mic_player)

# El bot puppet mas cercano dentro del alcance de la voz hablada (el servidor
# oye hasta 55 m; aqui se ofrece algo menos para que la respuesta llegue con
# claridad). Los bots son puppets marcados is_ai_bot en remote_players.
func _nearest_bot_in_voice_range() -> int:
	if not is_instance_valid(main_node) or not is_instance_valid(player):
		return 0
	var remote = main_node.get("remote_players")
	if remote == null or not (remote is Dictionary):
		return 0
	var best_id := 0
	var best_d := 45.0
	for pid in (remote as Dictionary).keys():
		var rp = (remote as Dictionary)[pid]
		if rp == null or not is_instance_valid(rp) or not (rp is Node3D):
			continue
		if not bool((rp as Node3D).get_meta("is_ai_bot", false)):
			continue
		var d: float = (rp as Node3D).global_position.distance_to((player as Node3D).global_position)
		if d < best_d:
			best_d = d
			best_id = int(pid)
	return best_id

func toggle_voice_mic() -> void:
	set_voice_mic_active(not voice_mic_active)

func _can_transmit_voice() -> bool:
	return (can_use_chat() and is_instance_valid(player) and not player.get("is_dead")
		and (not is_instance_valid(main_node) or not main_node.get("game_over")))

func _voice_session_is_valid() -> bool:
	return (_can_transmit_voice() and chat_target_peer_id == _voice_target_peer_id
		and chat_target_group_id == _voice_target_group_id and not _active_voice_target_label().is_empty())

func _voice_capture_unavailable_reason() -> String:
	var audio_startup := get_node_or_null("/root/AudioStartup")
	return str(audio_startup.microphone_unavailable_reason()) if audio_startup != null else ""

func set_voice_mic_active(active: bool) -> void:
	if active and not _can_transmit_voice():
		active = false
	if active and chat_target_peer_id <= 0 and chat_target_group_id.is_empty():
		# Hablarle al bot que tienes al lado sin gimnasia de menus: si no hay
		# destinatario y un superviviente esta al alcance de la voz, la
		# conversacion se abre con el mas cercano. El servidor resuelve de
		# todas formas quien oye de verdad; esto es saber a quien hablas.
		var near_bot := _nearest_bot_in_voice_range()
		if near_bot > 0:
			chat_target_peer_id = near_bot
			chat_target_group_id = ""
		else:
			_refresh_chat_target_ui()
	if active and chat_target_peer_id <= 0 and chat_target_group_id.is_empty():
		show_notice(GameLang.t("Selecciona primero un jugador o únete a un grupo en el chat.", "Select a player or join a group in the chat first."), 3.0)
		return
	if active and DisplayServer.get_name() != "headless":
		var reason := _voice_capture_unavailable_reason()
		if not reason.is_empty():
			show_notice(reason, 6.0)
			active = false
	voice_mic_active = active
	_voice_target_peer_id = chat_target_peer_id if active else 0
	_voice_target_group_id = chat_target_group_id if active else ""
	_mic_out_buffer.clear()
	_mic_Peak_accum = 0.0
	_mic_resample_phase = 0.0
	_mic_gate_tail = 0
	if voice_mic_active:
		if DisplayServer.get_name() != "headless":
			_ensure_mic_capture()
			if _mic_capture != null:
				_mic_capture.clear_buffer()
			var has_real_mic := AudioServer.get_driver_name() != "Dummy" and (OS.get_name() != "macOS" or AudioServer.get_input_device_list().size() > 1)
			if has_real_mic and _mic_player != null and not _mic_player.playing:
				_mic_player.play()
	else:
		if _mic_player != null and _mic_player.playing:
			_mic_player.stop()
		if _mic_capture != null:
			_mic_capture.clear_buffer()
	if chat_mic_btn != null:
		chat_mic_btn.text = GameLang.t("🔴 EN DIRECTO [V]", "🔴 LIVE [V]") if voice_mic_active else GameLang.t("🎙 HABLAR [V]", "🎙 TALK [V]")
		_style_comms_button(chat_mic_btn, voice_mic_active, Color(1.0, 0.58, 0.48) if voice_mic_active else Color(0.76, 0.86, 0.70))
		chat_mic_btn.tooltip_text = GameLang.t("Micrófono abierto hacia %s. Pulsa V para silenciar.", "Microphone open towards %s. Press V to mute.") % _active_voice_target_label() if voice_mic_active else GameLang.t("Mantén el micrófono cerrado hasta pulsar V. Puedes escuchar sin micrófono.", "Microphone stays muted until you press V. You can listen without a microphone.")

func _voice_gate_accepts_packet(peak: float) -> bool:
	if peak >= 0.012:
		_mic_gate_tail = 4 # 200 ms to preserve soft syllables and word endings.
		return true
	if _mic_gate_tail > 0:
		_mic_gate_tail -= 1
		return true
	return false

func _process_voice_chat(delta: float) -> void:
	# A live capture belongs to the explicitly enabled conversation. Never
	# carry it across automatic UI retargeting, disconnection or death.
	if voice_mic_active:
		if not _voice_session_is_valid():
			set_voice_mic_active(false)
			_refresh_chat_target_ui()
		elif _mic_capture != null:
			var avail := _mic_capture.get_frames_available()
			if avail > 0:
				var frames: PackedVector2Array = _mic_capture.get_buffer(avail)
				var mix_rate := maxf(AudioServer.get_mix_rate(), VOICE_SAMPLE_RATE)
				var step := mix_rate / VOICE_SAMPLE_RATE
				var f_idx := _mic_resample_phase
				while int(f_idx) < frames.size():
					var fr: Vector2 = frames[int(f_idx)]
					var mono := clampf((fr.x + fr.y) * 0.5, -1.0, 1.0)
					_mic_Peak_accum = maxf(_mic_Peak_accum, absf(mono))
					var u8 := clampi(int(round(mono * 127.0 + 128.0)), 0, 255)
					_mic_out_buffer.append(u8)
					if _mic_out_buffer.size() >= VOICE_PACKET_SAMPLES:
						if _voice_gate_accepts_packet(_mic_Peak_accum):
							_dispatch_voice_packet(_mic_out_buffer.duplicate())
						_mic_out_buffer.clear()
						_mic_Peak_accum = 0.0
					f_idx += step
				_mic_resample_phase = f_idx - frames.size()
	# Actualizar temporizadores de quién está hablando
	var expired: Array = []
	var speaking_parts: Array = []
	for sid in _voice_speaking_timers.keys():
		var info: Dictionary = _voice_speaking_timers[sid]
		var left := float(info.get("time", 0.0)) - delta
		if left <= 0.0:
			expired.append(sid)
		else:
			info["time"] = left
			_voice_speaking_timers[sid] = info
			var sname := str(info.get("name", "Jugador"))
			var gname := str(info.get("group", ""))
			speaking_parts.append(("%s [%s]" % [sname, gname]) if not gname.is_empty() else sname)
	for sid in expired:
		_voice_speaking_timers.erase(sid)
		# An empty generator otherwise keeps mixing silence indefinitely.
		var inactive: AudioStreamPlayer = _voice_players.get(sid)
		if is_instance_valid(inactive):
			inactive.stop()
		_voice_playbacks.erase(sid)
	if voice_status_label != null:
		var lines: Array = []
		var unavailable := _voice_capture_unavailable_reason()
		if voice_mic_active:
			var target_lbl := _active_voice_target_label()
			lines.append(GameLang.t("MICRÓFONO ABIERTO · %s", "MIC OPEN · %s") % target_lbl)
		elif unavailable.to_lower().contains("micrófono"):
			lines.append(GameLang.t("ESCUCHANDO · micrófono no disponible", "LISTENING · microphone unavailable"))
		elif not unavailable.is_empty():
			lines.append(GameLang.t("AUDIO NO DISPONIBLE", "AUDIO UNAVAILABLE"))
		else:
			lines.append(GameLang.t("VOZ LISTA · pulsa V para hablar", "VOICE READY · press V to talk"))
		if not speaking_parts.is_empty():
			lines.append(GameLang.t("EN CANAL: %s", "ON CHANNEL: %s") % ", ".join(PackedStringArray(speaking_parts)))
		voice_status_label.text = "\n".join(PackedStringArray(lines))
		voice_status_label.visible = can_use_chat()
		if voice_status_panel != null:
			voice_status_panel.visible = can_use_chat()
		if voice_status_dot != null:
			voice_status_dot.color = Color(0.91, 0.30, 0.23) if voice_mic_active else (Color(0.45, 0.82, 0.56) if not speaking_parts.is_empty() else Color(0.55, 0.68, 0.44))

func _dispatch_voice_packet(pcm_bytes: PackedByteArray) -> void:
	if not voice_mic_active:
		return
	if not _voice_session_is_valid():
		set_voice_mic_active(false)
		return
	if pcm_bytes.is_empty():
		return
	var target_pid := chat_target_peer_id if chat_target_group_id.is_empty() else 0
	var target_gid := chat_target_group_id
	if target_pid <= 0 and target_gid.is_empty():
		return
	var net = get_node_or_null("/root/NetworkManager")
	if net != null and net.get("is_connected") == true and net.has_method("send_voice_packet"):
		if net.get("is_host") == true:
			net.send_voice_packet(pcm_bytes, target_pid, target_gid)
		else:
			net.send_voice_packet.rpc_id(1, pcm_bytes, target_pid, target_gid)

func _exit_tree() -> void:
	if voice_mic_active or (_mic_player != null and _mic_player.playing):
		set_voice_mic_active(false)
	for sid in _voice_players.keys():
		var vp = _voice_players[sid]
		if vp is AudioStreamPlayer and is_instance_valid(vp):
			(vp as AudioStreamPlayer).stop()
	_voice_players.clear()
	for bsid in _bot_mp3_players.keys():
		var bvp = _bot_mp3_players[bsid]
		if bvp is AudioStreamPlayer and is_instance_valid(bvp):
			(bvp as AudioStreamPlayer).stop()
	_bot_mp3_players.clear()
	_voice_playbacks.clear()
	_voice_speaking_timers.clear()

var _bot_mp3_players: Dictionary = {}

# Reproduccion de voz neuronal de alta calidad (MP3 24 kHz 16-bit) emitida por
# un bot con atenuacion por distancia en el mundo 3D.
func on_bot_voice_mp3_received(sender_id: int, sender_name: String, mp3_bytes: PackedByteArray, _target_id: int = 0, _target_name: String = "") -> void:
	if mp3_bytes.is_empty() or not can_use_chat():
		return
	var net = get_node_or_null("/root/NetworkManager")
	var my_id := int(net.get_my_id()) if net != null and net.has_method("get_my_id") else -1
	if sender_id == my_id or (_target_id > 0 and _target_id != my_id):
		return
	if DisplayServer.get_name() == "headless":
		_voice_speaking_timers[sender_id] = {"name": sender_name, "group": "", "time": 2.0}
		return
	var stream := AudioStreamMP3.new()
	stream.data = mp3_bytes
	stream.loop = false
	var dur := maxf(0.8, float(stream.get_length()))
	_voice_speaking_timers[sender_id] = {"name": sender_name, "group": "", "time": dur}
	if voice_status_label != null and can_use_chat():
		voice_status_label.visible = true
	if _voice_players.has(sender_id) and is_instance_valid(_voice_players[sender_id]):
		(_voice_players[sender_id] as AudioStreamPlayer).stop()
	var mplayer: AudioStreamPlayer = _bot_mp3_players.get(sender_id)
	if mplayer == null or not is_instance_valid(mplayer):
		mplayer = AudioStreamPlayer.new()
		mplayer.name = "BotVoiceMP3_%d" % sender_id
		add_child(mplayer)
		_bot_mp3_players[sender_id] = mplayer
	var vol_db := 0.0
	var sc := get_tree().current_scene
	if sc != null and "player" in sc and "remote_players" in sc:
		var lp = sc.get("player")
		var rps = sc.get("remote_players")
		if lp is Node3D and is_instance_valid(lp) and rps is Dictionary and (rps as Dictionary).has(sender_id):
			var rp = (rps as Dictionary)[sender_id]
			if rp is Node3D and is_instance_valid(rp):
				var d := (lp as Node3D).global_position.distance_to((rp as Node3D).global_position)
				vol_db = clampf(-maxf(0.0, d - 4.0) * 0.45, -14.0, 0.0)
	mplayer.volume_db = vol_db
	mplayer.stream = stream
	mplayer.play()

func on_voice_packet_received(sender_id: int, sender_name: String, pcm_bytes: PackedByteArray, _target_id: int = 0, target_name: String = "", group_id: String = "") -> void:
	if pcm_bytes.is_empty() or pcm_bytes.size() > 1200 or not can_use_chat():
		return
	var net = get_node_or_null("/root/NetworkManager")
	var my_id := int(net.get_my_id()) if net != null and net.has_method("get_my_id") else -1
	if sender_id == my_id:
		return
	if group_id.is_empty():
		if _target_id <= 0 or _target_id != my_id:
			return
	if not group_id.is_empty():
		var in_group := false
		for g in _my_chat_groups():
			if str(g.get("id", "")) == group_id:
				in_group = true
				break
		if not in_group:
			return
	_voice_speaking_timers[sender_id] = {
		"name": sender_name,
		"group": target_name if not group_id.is_empty() else "",
		"time": 0.45
	}
	if voice_status_label != null and can_use_chat():
		voice_status_label.visible = true
	if DisplayServer.get_name() == "headless":
		return
	var vplayer: AudioStreamPlayer = _voice_players.get(sender_id)
	if vplayer == null or not is_instance_valid(vplayer):
		vplayer = AudioStreamPlayer.new()
		vplayer.name = "VoicePeer_%d" % sender_id
		var gen := AudioStreamGenerator.new()
		gen.mix_rate = VOICE_SAMPLE_RATE
		gen.buffer_length = 1.5
		vplayer.stream = gen
		add_child(vplayer)
		vplayer.play()
		_voice_players[sender_id] = vplayer
		_voice_playbacks[sender_id] = vplayer.get_stream_playback()
		vplayer.set_meta("voice_capacity", (_voice_playbacks[sender_id] as AudioStreamGeneratorPlayback).get_frames_available())
	if not vplayer.playing:
		vplayer.play()
		_voice_playbacks[sender_id] = vplayer.get_stream_playback()
		vplayer.set_meta("voice_capacity", (_voice_playbacks[sender_id] as AudioStreamGeneratorPlayback).get_frames_available())
	var playback: AudioStreamGeneratorPlayback = _voice_playbacks.get(sender_id)
	if playback == null:
		return
	var available := playback.get_frames_available()
	var capacity := int(vplayer.get_meta("voice_capacity", available))
	# A delayed burst after a frame/network stall should not make a live
	# conversation replay old speech seconds behind the other player.
	if capacity - available + pcm_bytes.size() > int(VOICE_SAMPLE_RATE * 0.30):
		vplayer.stop()
		vplayer.play()
		playback = vplayer.get_stream_playback()
		_voice_playbacks[sender_id] = playback
		vplayer.set_meta("voice_capacity", playback.get_frames_available())
	var count := mini(pcm_bytes.size(), playback.get_frames_available())
	var samples := PackedVector2Array()
	samples.resize(count)
	for i in range(count):
		var sample := clampf((float(pcm_bytes[i]) - 128.0) / 127.0, -1.0, 1.0)
		samples[i] = Vector2(sample, sample)
	playback.push_buffer(samples)

func _ensure_hud_visibility() -> void:
	# Restore the interface in case a scene transition or a fullscreen night
	# effect changed its visibility/modulation. The 3D cinematic/world lighting
	# must never hide the gameplay HUD.
	visible = true
	if root != null:
		root.visible = true
		root.modulate = Color.WHITE
		root.self_modulate = Color.WHITE
	if status_panel != null:
		status_panel.visible = true
		status_panel.modulate = Color.WHITE
	if notice_label != null and not notice_label.text.is_empty():
		notice_label.visible = true
	if inventory_visible and inventory_panel != null:
		inventory_panel.visible = true
		inventory_panel.modulate = Color(1.0, 1.0, 1.0, maxf(inventory_panel.modulate.a, 0.98))

func show_countdown(text: String, duration: float) -> void:
	countdown_text = text
	countdown_total = duration
	countdown_timer = duration
	countdown_label.visible = true
	countdown_label.text = "%s... %ds" % [text, ceili(duration)]

func hide_countdown() -> void:
	countdown_timer = 0.0
	countdown_label.visible = false

func toggle_inventory() -> void:
	if craft_panel_visible:
		craft_panel_visible = false
		craft_panel.hide()
	_close_context_menu()
	if _inventory_tween != null and _inventory_tween.is_valid():
		_inventory_tween.kill()
	inventory_visible = not inventory_visible
	_sync_craft_visibility()
	inventory_panel.modulate.a = 1.0
	if inventory_visible:
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		inventory_panel.visible = true
		objective_label.visible = false
		prompt_label.visible = false
		_update_inventory()
		inventory_panel.offset_transform_enabled = true
		var tw := create_tween()
		_inventory_tween = tw
		tw.tween_property(inventory_panel, "offset_transform_position:x", 0.0, 0.25).from(80.0).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_CUBIC)
		tw.parallel().tween_property(inventory_panel, "offset_transform_scale", Vector2.ONE, 0.25).from(Vector2(0.92, 0.92)).set_ease(Tween.EASE_OUT)
	else:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
		var tw2 := create_tween()
		_inventory_tween = tw2
		tw2.tween_property(inventory_panel, "offset_transform_position:x", 80.0, 0.2).set_ease(Tween.EASE_IN).set_trans(Tween.TRANS_CUBIC)
		tw2.parallel().tween_property(inventory_panel, "modulate:a", 0.0, 0.2)
		await tw2.finished
		inventory_panel.visible = false
		inventory_panel.modulate.a = 1.0
		inventory_panel.offset_transform_position = Vector2.ZERO
		inventory_panel.offset_transform_scale = Vector2.ONE
		objective_label.visible = true
		prompt_label.visible = true
	selected_slot_index = -1
	if slot_action_label != null:
		slot_action_label.text = ""

func _build_craft_panel() -> void:
	_craft_hint = PanelContainer.new()
	_craft_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_craft_hint.set_anchors_and_offsets_preset(Control.PRESET_BOTTOM_RIGHT)
	_craft_hint.offset_left = -288
	_craft_hint.offset_top = -66
	_craft_hint.offset_right = -24
	_craft_hint.offset_bottom = -24
	_craft_hint.add_theme_stylebox_override("panel", _panel_style(Color(0.055, 0.075, 0.065, 0.94), Color(0.36, 0.43, 0.30), 1))
	root.add_child(_craft_hint)
	var hint_row := HBoxContainer.new()
	hint_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	hint_row.add_theme_constant_override("separation", 14)
	_craft_hint.add_child(hint_row)
	_craft_label(hint_row, "[K]", 18, Color(0.78, 0.86, 0.55), false)
	_craft_label(hint_row, GameLang.t("Crafteo del suelo", "Ground crafting"), 16, Color(0.92, 0.93, 0.85), false)
	_craft_backdrop = ColorRect.new()
	_craft_backdrop.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	_craft_backdrop.color = Color(0.015, 0.025, 0.02, 0.68)
	_craft_backdrop.mouse_filter = Control.MOUSE_FILTER_STOP
	_craft_backdrop.z_index = 70
	_craft_backdrop.hide()
	root.add_child(_craft_backdrop)
	craft_panel = PanelContainer.new()
	craft_panel.z_index = 71
	craft_panel.mouse_filter = Control.MOUSE_FILTER_STOP
	var frame := _panel_style(Color(0.055, 0.075, 0.065, 0.99), Color(0.35, 0.43, 0.30), 1)
	frame.set_corner_radius_all(12)
	frame.content_margin_left = 24
	frame.content_margin_right = 24
	frame.content_margin_top = 20
	frame.content_margin_bottom = 18
	frame.shadow_color = Color(0, 0, 0, 0.55)
	frame.shadow_size = 20
	craft_panel.add_theme_stylebox_override("panel", frame)
	craft_panel.hide()
	root.add_child(craft_panel)
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 14)
	craft_panel.add_child(vbox)
	var heading := HBoxContainer.new()
	heading.add_theme_constant_override("separation", 16)
	vbox.add_child(heading)
	var titles := VBoxContainer.new()
	titles.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	heading.add_child(titles)
	_craft_label(titles, GameLang.t("SUPERVIVENCIA  /  FABRICACIÓN", "SURVIVAL  /  CRAFTING"), 11, Color(0.66, 0.75, 0.47))
	_craft_label(titles, GameLang.t("Crafteo del suelo", "Ground crafting"), 24, Color(0.94, 0.94, 0.86))
	var close := _craft_button(GameLang.t("Cerrar  [K / Esc]", "Close  [K / Esc]"))
	close.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	close.pressed.connect(toggle_craft_panel)
	heading.add_child(close)
	_craft_label(vbox, GameLang.t("Solo cuentan los materiales que estan en el suelo a menos de 5 m. Lo fabricado se queda en el suelo; el inventario no se utiliza.", "Only materials lying on the ground within 5 m count. Crafted items stay on the ground; the inventory is not used."), 12, Color(0.69, 0.75, 0.68))
	var materials_box := PanelContainer.new()
	materials_box.add_theme_stylebox_override("panel", _panel_style(Color(0.09, 0.12, 0.095), Color(0.20, 0.27, 0.19), 1))
	vbox.add_child(materials_box)
	var materials_list := VBoxContainer.new()
	materials_list.add_theme_constant_override("separation", 6)
	materials_box.add_child(materials_list)
	_craft_label(materials_list, GameLang.t("MATERIALES EN EL SUELO", "MATERIALS ON THE GROUND"), 12, Color(0.73, 0.80, 0.55))
	_craft_materials = _craft_label(materials_list, "", 14, Color(0.9, 0.91, 0.84))
	_craft_materials.max_lines_visible = 2
	_craft_tool = _craft_label(materials_list, "", 13, Color(0.69, 0.75, 0.68))
	var section := HBoxContainer.new()
	vbox.add_child(section)
	_craft_count = _craft_label(section, "", 13, Color(0.78, 0.84, 0.58))
	var refresh := _craft_button(GameLang.t("Actualizar materiales", "Refresh materials"))
	refresh.pressed.connect(_update_craft_panel)
	section.add_child(refresh)
	var scroll := ScrollContainer.new()
	scroll.horizontal_scroll_mode = ScrollContainer.SCROLL_MODE_DISABLED
	scroll.vertical_scroll_mode = ScrollContainer.SCROLL_MODE_SHOW_ALWAYS
	scroll.size_flags_vertical = Control.SIZE_EXPAND_FILL
	vbox.add_child(scroll)
	craft_panel_items = VBoxContainer.new()
	craft_panel_items.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	craft_panel_items.add_theme_constant_override("separation", 7)
	scroll.add_child(craft_panel_items)
	_craft_label(vbox, GameLang.t("Herramienta: en la mano o en el suelo · Los materiales del inventario y de la mochila no cuentan.", "Tool: in hand or on the ground · Materials in the inventory and backpack do not count."), 12, Color(0.62, 0.69, 0.61))
	root.resized.connect(_layout_craft_panel)
	_layout_craft_panel()

func _layout_craft_panel() -> void:
	if craft_panel == null:
		return
	var screen := root.size if root.size.x > 0.0 else get_viewport().get_visible_rect().size
	var panel_size := Vector2(minf(960.0, screen.x - 32.0), minf(720.0, screen.y - 40.0))
	craft_panel.size = panel_size
	craft_panel.position = (screen - panel_size) * 0.5

func _craft_label(parent: Node, text: String, font_size: int, color: Color, wrap: bool = true) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", font_size)
	label.add_theme_color_override("font_color", color)
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if wrap:
		label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
		label.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	parent.add_child(label)
	return label

func _craft_button(text: String) -> Button:
	var button := Button.new()
	button.text = text
	button.custom_minimum_size = Vector2(140, 38)
	button.add_theme_font_size_override("font_size", 14)
	button.add_theme_color_override("font_color", Color(0.92, 0.95, 0.80))
	button.add_theme_color_override("font_disabled_color", Color(0.53, 0.58, 0.52))
	for state in ["normal", "hover", "pressed", "disabled", "focus"]:
		var fill := Color(0.18, 0.25, 0.14)
		var border := Color(0.40, 0.50, 0.27)
		if state == "hover" or state == "focus":
			fill = Color(0.27, 0.36, 0.19)
			border = Color(0.70, 0.81, 0.44)
		elif state == "pressed":
			fill = Color(0.12, 0.18, 0.10)
		elif state == "disabled":
			fill = Color(0.10, 0.13, 0.11)
			border = Color(0.22, 0.27, 0.23)
		var style := _panel_style(fill, border, 1)
		style.set_corner_radius_all(6)
		button.add_theme_stylebox_override(state, style)
	return button

func _sync_craft_visibility() -> void:
	if _craft_backdrop != null:
		_craft_backdrop.visible = craft_panel_visible
	if _craft_hint != null:
		_craft_hint.visible = _craft_hint_available and not craft_panel_visible and not inventory_visible and player != null and not player.is_dead and not player.is_sleeping

func _get_player_craft_items() -> Array:
	var result: Array = []
	if player == null:
		return result
	if player.inventory != null:
		for it in player.inventory.items:
			if it != null and not result.has(it):
				result.append(it)
	for t in player.get_ground_crafting_tools():
		if t != null and not result.has(t):
			result.append(t)
	return result

func _update_craft_hint_state() -> void:
	_craft_hint_available = false
	if player == null:
		return
	var main = player.get_parent()
	if main == null or not main.has_method("get_nearby_ground_items"):
		return
	var ground_items: Array = main.get_nearby_ground_items(player.global_position, 3.0)
	if ground_items.is_empty():
		return
	var all_inv: Array = player.get_ground_crafting_tools()
	for recipe in CraftingSystemScript.RECIPES:
		if CraftingSystemScript.can_craft_with_ground(recipe, all_inv, ground_items):
			_craft_hint_available = true
			return

func toggle_craft_panel() -> void:
	if craft_panel == null:
		return
	if not craft_panel_visible and inventory_visible:
		toggle_inventory()
	craft_panel_visible = not craft_panel_visible
	if craft_panel_visible:
		_close_context_menu()
		_update_craft_panel()
		craft_panel.visible = true
		Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	else:
		craft_panel.visible = false
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	_sync_craft_visibility()

func _format_material_summary(totals: Dictionary) -> String:
	var names: Array = totals.keys()
	names.sort()
	var parts := PackedStringArray()
	for item_name in names:
		parts.append("%s ×%d" % [item_name, totals[item_name]])
	return "   ·   ".join(parts)

func _update_craft_panel() -> void:
	if craft_panel_items == null or player == null:
		return
	for child in craft_panel_items.get_children():
		craft_panel_items.remove_child(child)
		child.queue_free()
	var main = player.get_parent()
	var ground_items: Array = []
	if main != null and main.has_method("get_nearby_ground_items"):
		ground_items = main.get_nearby_ground_items(player.global_position, 5.5)
	# Crafteo del suelo: solo cuentan los materiales tirados cerca; el
	# inventario no se usa. La herramienta puede ir en la mano o en el suelo.
	var tools: Array = player.get_ground_crafting_tools()
	var inv_items: Array = tools.duplicate()  # solo la herramienta en la mano
	var tool_names: Array = []
	for t in tools:
		tool_names.append(str(t.item_name))
	for entry in ground_items:
		var gname := str(entry.name)
		if CraftingSystemScript._is_tool(gname) and float(entry.get("durability", 100.0)) > 0.0 and not tool_names.has(gname):
			tool_names.append(gname)
	var ground_totals := {}
	for entry in ground_items:
		ground_totals[entry.name] = int(ground_totals.get(entry.name, 0)) + int(entry.quantity)
	var ground_summary := _format_material_summary(ground_totals)
	_craft_materials.text = GameLang.t("En el suelo: %s", "On the ground: %s") % ground_summary if not ground_summary.is_empty() else GameLang.t("No hay materiales en el suelo.", "No materials on the ground.")
	_craft_materials.tooltip_text = _craft_materials.text
	_craft_tool.text = GameLang.t("Herramienta disponible: %s", "Tool available: %s") % tool_names[0] if not tool_names.is_empty() else GameLang.t("Sin herramienta en la mano ni en el suelo.", "No tool in hand or on the ground.")
	var recipes: Array = []
	var ready_count := 0
	for recipe in CraftingSystemScript.RECIPES:
		var relevant := false
		for input_name in recipe.inputs:
			if CraftingSystemScript._is_recipe_tool(recipe, input_name):
				continue
			for entry in ground_items:
				if CraftingSystemScript._matches_ground_input(input_name, entry):
					relevant = true
			if not relevant:
				for it in inv_items:
					if it != null and str(it.item_type) != "clothing" and CraftingSystemScript._matches_input(input_name, it):
						relevant = true
						break
		if not relevant and recipe.output.get("type", "") not in ["campfire", "shelter"]:
			continue
		var ready := CraftingSystemScript.can_craft_with_ground(recipe, inv_items, ground_items)
		recipes.append({"recipe": recipe, "ready": ready})
		if ready:
			ready_count += 1
	recipes.sort_custom(func(a, b): return a.ready and not b.ready)
	_craft_count.text = GameLang.t("%d DISPONIBLES  /  %d RECETAS", "%d AVAILABLE  /  %d RECIPES") % [ready_count, recipes.size()]
	if recipes.is_empty():
		var empty := VBoxContainer.new()
		empty.add_theme_constant_override("separation", 12)
		craft_panel_items.add_child(empty)
		_craft_label(empty, GameLang.t("Prepara tu zona de trabajo", "Prepare your work area"), 22, Color(0.85, 0.88, 0.75))
		_craft_label(empty, GameLang.t("Deja troncos, palos, piedras, trapos u otros materiales a tus pies y pulsa Actualizar materiales.", "Drop logs, sticks, stones, rags or other materials at your feet and press Refresh materials."), 16, Color(0.65, 0.73, 0.65))
		_craft_label(empty, GameLang.t("Ejemplo: 2 troncos + 1 palo = Fogata · 11 palos = Refugio · 3 piedras + 1 cuerda = Boleadoras.", "Example: 2 logs + 1 stick = Campfire · 11 sticks = Shelter · 3 stones + 1 rope = Bolas."), 14, Color(0.73, 0.80, 0.55))
	for entry in recipes:
		_build_ground_recipe_card(entry.recipe, entry.ready, inv_items, ground_items)

func _build_ground_recipe_card(recipe: Dictionary, ready: bool, tools: Array, ground_items: Array) -> void:
	var card := PanelContainer.new()
	var style := _panel_style(Color(0.09, 0.12, 0.10), Color(0.25, 0.32, 0.22) if ready else Color(0.20, 0.24, 0.21), 1)
	style.set_corner_radius_all(8)
	style.border_width_left = 4
	style.content_margin_left = 12
	style.content_margin_top = 9
	style.content_margin_bottom = 9
	style.content_margin_right = 10
	card.add_theme_stylebox_override("panel", style)
	craft_panel_items.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 12)
	card.add_child(row)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 4)
	row.add_child(details)
	_craft_label(details, "%s  ×%d" % [recipe.output.name, int(recipe.output.get("quantity", 1))], 16, Color(0.92, 0.93, 0.84))
	_craft_label(details, CraftingSystemScript.get_recipe_label(recipe), 12, Color(0.65, 0.72, 0.65))
	var ingredients := HFlowContainer.new()
	ingredients.add_theme_constant_override("h_separation", 5)
	ingredients.add_theme_constant_override("v_separation", 4)
	details.add_child(ingredients)
	for input_name in recipe.inputs:
		var needed: int = recipe.inputs[input_name]
		var have := 0
		for entry in ground_items:
			if CraftingSystemScript._matches_ground_input(input_name, entry):
				have += int(entry.quantity)
		for tool in tools:
			if CraftingSystemScript._matches_input(input_name, tool):
				have += int(tool.quantity)
		var enough := have >= needed
		var pill := PanelContainer.new()
		pill.add_theme_stylebox_override("panel", _panel_style(Color(0.13, 0.19, 0.12) if enough else Color(0.23, 0.13, 0.10), Color(0, 0, 0, 0), 0))
		ingredients.add_child(pill)
		var input_label: String = GameLang.t("Cuchillo / hacha", "Knife / axe") if input_name == "Cuchillo" else input_name
		_craft_label(pill, "%s  %d/%d" % [input_label, have, needed], 11, Color(0.77, 0.85, 0.61) if enough else Color(0.91, 0.65, 0.49), false)
	var button := _craft_button(GameLang.t("Fabricar", "Craft") if ready else GameLang.t("Faltan recursos", "Missing materials"))
	button.custom_minimum_size = Vector2(108, 30)
	button.add_theme_font_size_override("font_size", 12)
	button.disabled = not ready
	button.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	button.set_meta("recipe", recipe)
	button.tooltip_text = GameLang.t("El resultado se deja en el suelo. Las herramientas pierden durabilidad.", "The result is left on the ground. Tools lose durability.") if ready else GameLang.t("Acerca los materiales que faltan o equipa la herramienta. No se usa el inventario.", "Bring the missing materials closer or equip the tool. The inventory is not used.")
	button.pressed.connect(_on_craft_panel_recipe_pressed.bind(recipe))
	row.add_child(button)

func _on_craft_panel_recipe_pressed(recipe: Dictionary) -> void:
	if player == null or not craft_panel_visible:
		return
	call_deferred("_craft_panel_recipe", recipe)
	craft_panel_visible = false
	craft_panel.visible = false
	_sync_craft_visibility()

func _craft_panel_recipe(recipe: Dictionary) -> void:
	if not is_instance_valid(player):
		return
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	if player.has_method("craft_recipe"):
		player.craft_recipe(recipe, true)

func show_notice(text: String, duration: float = 4.0) -> void:
	notice_label.text = text
	notice_timer = duration
	notice_label.offset_transform_enabled = true
	notice_label.offset_transform_position = Vector2(0.0, -30.0)
	notice_label.modulate.a = 0.0
	var tw := create_tween()
	tw.tween_property(notice_label, "offset_transform_position:y", 0.0, 0.35).set_ease(Tween.EASE_OUT).set_trans(Tween.TRANS_BACK)
	tw.parallel().tween_property(notice_label, "modulate:a", 1.0, 0.25)

func _build_ui() -> void:
	root = Control.new()
	root.set_anchors_preset(Control.PRESET_FULL_RECT)
	root.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(root)

	_build_damage_overlay()
	_build_status_panel()
	_build_inventory_panel()
	_build_craft_panel()
	_build_center_messages()
	_build_real_clock_panel()
	_build_players_panel()
	_build_chat_panel()
	_add_shadows_recursive(root)

func _make_hud_toggle_button(initial_text: String, on_press: Callable) -> Button:
	var btn := Button.new()
	btn.text = initial_text
	btn.flat = false
	btn.focus_mode = Control.FOCUS_NONE
	btn.mouse_filter = Control.MOUSE_FILTER_STOP
	btn.custom_minimum_size = Vector2(24, 20)
	btn.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	btn.add_theme_font_size_override("font_size", 10)
	btn.add_theme_color_override("font_color", Color(0.82, 0.86, 0.74))
	var st := _panel_style(Color(0.11, 0.14, 0.10, 0.95), Color(0.45, 0.52, 0.39, 0.85), 1)
	st.set_corner_radius_all(4)
	st.content_margin_left = 5
	st.content_margin_right = 5
	st.content_margin_top = 1
	st.content_margin_bottom = 1
	btn.add_theme_stylebox_override("normal", st)
	btn.add_theme_stylebox_override("hover", st)
	btn.add_theme_stylebox_override("pressed", st)
	btn.pressed.connect(on_press)
	return btn

func _make_inline_sep() -> Label:
	var sep := Label.new()
	sep.text = "·"
	sep.add_theme_font_size_override("font_size", 13)
	sep.add_theme_color_override("font_color", Color(0.50, 0.55, 0.45, 0.85))
	sep.mouse_filter = Control.MOUSE_FILTER_IGNORE
	return sep

func _build_real_clock_panel() -> void:
	clock_panel = PanelContainer.new()
	clock_panel.position = Vector2(18, 14)
	clock_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var cstyle := _panel_style(Color(0.045, 0.055, 0.045, 0.90), Color(0.45, 0.48, 0.42, 0.72), 1)
	cstyle.set_corner_radius_all(6)
	cstyle.content_margin_left = 7
	cstyle.content_margin_right = 9
	cstyle.content_margin_top = 4
	cstyle.content_margin_bottom = 4
	clock_panel.add_theme_stylebox_override("panel", cstyle)
	root.add_child(clock_panel)

	var bar := HBoxContainer.new()
	bar.add_theme_constant_override("separation", 7)
	bar.mouse_filter = Control.MOUSE_FILTER_PASS
	clock_panel.add_child(bar)

	_clock_toggle_btn = _make_hud_toggle_button("[-]", Callable(self, "toggle_clock_panel"))
	_clock_toggle_btn.tooltip_text = GameLang.t("Ocultar / mostrar barra de información [Y]", "Hide / show info bar [Y]")
	bar.add_child(_clock_toggle_btn)

	_clock_details_row = HBoxContainer.new()
	_clock_details_row.add_theme_constant_override("separation", 7)
	_clock_details_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar.add_child(_clock_details_row)

	real_clock_label = Label.new()
	real_clock_label.add_theme_font_size_override("font_size", 13)
	real_clock_label.add_theme_color_override("font_color", Color(0.95, 0.96, 0.90))
	real_clock_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_details_row.add_child(real_clock_label)
	_clock_details_row.add_child(_make_inline_sep())

	survival_label = Label.new()
	survival_label.add_theme_font_size_override("font_size", 12)
	survival_label.add_theme_color_override("font_color", Color(0.78, 0.73, 0.45))
	survival_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_details_row.add_child(survival_label)
	_clock_details_row.add_child(_make_inline_sep())

	temp_label = Label.new()
	temp_label.add_theme_font_size_override("font_size", 12)
	temp_label.add_theme_color_override("font_color", Color(0.72, 0.77, 0.70))
	temp_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_details_row.add_child(temp_label)
	_clock_details_row.add_child(_make_inline_sep())

	hand_stats_label = Label.new()
	hand_stats_label.add_theme_font_size_override("font_size", 12)
	hand_stats_label.add_theme_color_override("font_color", Color(0.84, 0.80, 0.60))
	hand_stats_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_details_row.add_child(hand_stats_label)

	var key_hint := Label.new()
	key_hint.text = "[Y]"
	key_hint.add_theme_font_size_override("font_size", 10)
	key_hint.add_theme_color_override("font_color", Color(0.56, 0.61, 0.50, 0.85))
	key_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_clock_details_row.add_child(key_hint)

	_weather_http = HTTPRequest.new()
	_weather_http.timeout = 10.0
	add_child(_weather_http)
	_weather_http.request_completed.connect(_on_weather_received)
	_geo_http = HTTPRequest.new()
	_geo_http.timeout = 8.0
	add_child(_geo_http)
	_geo_http.request_completed.connect(_on_geo_received)
	_resolve_location()
	_weather_retry_timer = 15.0

func _resolve_location() -> void:
	if not is_instance_valid(_geo_http):
		return
	var url := "https://ipapi.co/json/"
	var err := _geo_http.request(url, [], HTTPClient.METHOD_GET, "")
	if err != OK:
		_fetch_weather()

func _on_geo_received(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var data = JSON.parse_string(body.get_string_from_utf8())
		if data is Dictionary:
			var lat = data.get("latitude")
			var lon = data.get("longitude")
			var city = data.get("city")
			if (lat is float or lat is int) and (lon is float or lon is int):
				_geo_lat = float(lat)
				_geo_lon = float(lon)
				if city is String and not city.is_empty():
					_geo_location_name = city
				_geo_resolved = true
				print("[GEO] Coordinates resolved (%.2f, %.2f)" % [_geo_lat, _geo_lon])
	_fetch_weather()

func _fetch_weather() -> void:
	if _weather_loading:
		return
	if not is_instance_valid(_weather_http):
		return
	_weather_loading = true
	var url := "https://api.open-meteo.com/v1/forecast?latitude=%.2f&longitude=%.2f&current=temperature_2m,weather_code,rain,snowfall,cloud_cover,wind_speed_10m,wind_direction_10m&timezone=auto" % [_geo_lat, _geo_lon]
	var err := _weather_http.request(url, [], HTTPClient.METHOD_GET, "")
	if err != OK:
		_weather_loading = false
		_weather_retry_timer = 15.0

func _publish_current_weather_to_network() -> void:
	var scene := get_tree().current_scene
	var network = scene.get("net") if scene != null else null
	if network != null and network.has_method("publish_weather_observation"):
		network.call("publish_weather_observation", {
			"weather_code": _real_weather_code,
			"temperature": _real_temp_parsed,
			"rain": _real_rain,
			"snow": _real_snow,
			"cloud_cover": _real_cloud_cover,
			"wind_speed": _real_wind_speed,
			"wind_direction": _real_wind_direction,
		})

func _on_weather_received(result: int, response_code: int, _headers: PackedStringArray, body: PackedByteArray) -> void:
	_weather_loading = false
	if result == HTTPRequest.RESULT_SUCCESS and response_code == 200:
		var data = JSON.parse_string(body.get_string_from_utf8())
		if data is Dictionary and data.get("current") is Dictionary:
			var current: Dictionary = data.current
			var valid := true
			for key in ["temperature_2m", "weather_code", "rain", "snowfall"]:
				var value = current.get(key)
				if not (value is float or value is int):
					valid = false
				elif not is_finite(float(value)):
					valid = false
			if valid:
				_real_temp_parsed = float(current.temperature_2m)
				_real_temp = "%.0f°C" % _real_temp_parsed
				_real_weather_code = int(current.weather_code)
				_real_weather_desc = _weather_code_to_desc(_real_weather_code)
				_real_rain = maxf(float(current.rain), 0.0)
				_real_snow = maxf(float(current.snowfall), 0.0)
				# Wind was added after the original weather request. Keep older or
				# incomplete responses valid and retain the last usable reading.
				if current.get("cloud_cover") is float or current.get("cloud_cover") is int:
					_real_cloud_cover = clampf(float(current.cloud_cover) / 100.0, 0.0, 1.0)
				if current.get("wind_speed_10m") is float or current.get("wind_speed_10m") is int:
					_real_wind_speed = maxf(float(current.wind_speed_10m), 0.0)
				if current.get("wind_direction_10m") is float or current.get("wind_direction_10m") is int:
					_real_wind_direction = fposmod(float(current.wind_direction_10m), 360.0)
				# The server selects the first registered publisher for this
				# session and relays its observation, keeping every client on
				# the same weather even when IP geolocation differs.
				_publish_current_weather_to_network()
				_weather_retry_timer = 0.0
				return
		elif data is Dictionary and data.get("current_condition") is Array and not (data.current_condition as Array).is_empty():
			var cc = (data.current_condition as Array)[0]
			if cc is Dictionary and cc.has("temp_C"):
				var t_val := float(str(cc.get("temp_C", "16")))
				if is_finite(t_val):
					_real_temp_parsed = t_val
					_real_temp = "%.0f°C" % _real_temp_parsed
					var precip := maxf(float(str(cc.get("precipMM", "0"))), 0.0)
					var cloud := clampf(float(str(cc.get("cloudcover", "45"))) / 100.0, 0.0, 1.0)
					_real_cloud_cover = cloud
					_real_rain = precip if t_val > 1.0 else 0.0
					_real_snow = precip if t_val <= 1.0 else 0.0
					_real_weather_code = 61 if _real_rain > 0.2 else (71 if _real_snow > 0.1 else (3 if cloud > 0.75 else (2 if cloud > 0.35 else 0)))
					_real_weather_desc = _weather_code_to_desc(_real_weather_code)
					_real_wind_speed = maxf(float(str(cc.get("windspeedKmph", "8"))), 0.0)
					_real_wind_direction = fposmod(float(str(cc.get("winddirDegree", "0"))), 360.0)
					_publish_current_weather_to_network()
					_weather_retry_timer = 0.0
					return
		# Si Open-Meteo responde {"error": true, "reason": "The service is overloaded"},
		# probamos inmediatamente con wttr.in para tener la temperatura real sin esperar.
		if data is Dictionary and bool(data.get("error", false)) and is_instance_valid(_weather_http) and not _weather_loading:
			_weather_loading = true
			var fallback_url := "https://wttr.in/%.2f,%.2f?format=j1" % [_geo_lat, _geo_lon]
			if _weather_http.request(fallback_url, [], HTTPClient.METHOD_GET, "") == OK:
				return
			_weather_loading = false
	# Keep the last complete observation when the service temporarily fails.
	if _real_temp_parsed == -999.0:
		_real_temp = GameLang.t("Sin datos", "No data")
	_weather_retry_timer = 15.0

func _weather_code_to_desc(code: int) -> String:
	if code == 0: return GameLang.t("Despejado", "Clear")
	if code == 1: return GameLang.t("Mayormente despejado", "Mostly clear")
	if code == 2: return GameLang.t("Parcialmente nublado", "Partly cloudy")
	if code == 3: return GameLang.t("Cubierto", "Overcast")
	if code in [45, 48]: return GameLang.t("Niebla", "Fog")
	if code in [51, 53, 55]: return GameLang.t("Llovizna", "Drizzle")
	if code in [56, 57]: return GameLang.t("Llovizna helada", "Freezing drizzle")
	if code in [61, 63, 65]: return GameLang.t("Lluvia", "Rain")
	if code in [66, 67]: return GameLang.t("Lluvia helada", "Freezing rain")
	if code in [71, 73, 75]: return GameLang.t("Nieve", "Snow")
	if code == 77: return GameLang.t("Nieve granulada", "Snow grains")
	if code in [80, 81, 82]: return GameLang.t("Aguaceros", "Showers")
	if code in [85, 86]: return GameLang.t("Aguaceros de nieve", "Snow showers")
	if code == 95: return GameLang.t("Tormenta", "Thunderstorm")
	if code in [96, 99]: return GameLang.t("Tormenta con granizo", "Thunderstorm with hail")
	return GameLang.t("Nublado", "Cloudy")

func toggle_clock_panel() -> void:
	_clock_collapsed = not _clock_collapsed
	if _clock_details_row != null:
		_clock_details_row.visible = not _clock_collapsed
	if _clock_toggle_btn != null:
		_clock_toggle_btn.text = GameLang.t("[+] Hora / Clima [Y]", "[+] Time / Weather [Y]") if _clock_collapsed else "[-]"
	if clock_panel != null:
		clock_panel.size = Vector2.ZERO
		clock_panel.reset_size()

func toggle_status_panel() -> void:
	_stats_collapsed = not _stats_collapsed
	if _status_grid != null:
		_status_grid.visible = not _stats_collapsed
	if _stats_toggle_btn != null:
		_stats_toggle_btn.text = "[+] Stats [U]" if _stats_collapsed else "[-]"
	if status_panel != null:
		status_panel.offset_right = status_panel.offset_left
		status_panel.reset_size()

func _update_real_clock() -> void:
	if real_clock_label == null or player == null or player.stats == null or day_cycle == null:
		return
	var day_num: int = player.stats.get_survival_days() + 1 if player.stats.has_method("get_survival_days") else 1
	real_clock_label.text = GameLang.t("DIA %d · %s", "DAY %d · %s") % [day_num, day_cycle.get_hour_text()]
	if survival_label != null:
		var survival_seconds: float = player.stats.survival_seconds if "survival_seconds" in player.stats else 0.0
		var total_seconds: int = int(survival_seconds)
		var hrs: int = total_seconds / 3600
		var mins: int = (total_seconds / 60) % 60
		var secs: int = total_seconds % 60
		survival_label.text = GameLang.t("Sup: %02d:%02d:%02d", "Surv: %02d:%02d:%02d") % [hrs, mins, secs]
	if temp_label != null:
		var ambient: float = _real_temp_parsed if _real_temp_parsed != -999.0 else day_cycle.get_ambient_temperature()
		var weather_text := " " + _real_weather_desc if not _real_weather_desc.is_empty() else ""
		temp_label.text = GameLang.t("Amb: %.0f°C%s · Cuerpo: %.1f°C (%s)", "Amb: %.0f°C%s · Body: %.1f°C (%s)") % [ambient, weather_text, player.stats.body_temperature, player.stats.get_thermal_state()]
	if hand_stats_label != null:
		var held_item = player.get_held_item() if player.has_method("get_held_item") else null
		var hand_str := GameLang.t("Mano: %s", "Hand: %s") % (str(held_item.item_name) if held_item != null else GameLang.t("vacía", "empty"))
		if player.has_method("get_rifle_info"):
			var has_rifle: bool = held_item != null and str(held_item.item_type) == "weapon_rifle"
			var has_vest: bool = "_equipped_slots" in player and str(player._equipped_slots.get("chaleco", "")) == "Chaleco táctico"
			if has_rifle or has_vest:
				var ri: Dictionary = player.get_rifle_info()
				var mag_cur: int = int(ri.get("magazine", 0))
				var mag_max: int = int(ri.get("mag_size", 5))
				var res_rounds: int = int(ri.get("reserve", 0))
				var mags_left: int = int(ri.get("magazines_left", int(ceil(float(res_rounds) / float(maxi(1, mag_max))))))
				if has_rifle:
					hand_str += GameLang.t(" · Carg: %d/%d · Chaleco: %d (%d) [R]", " · Mag: %d/%d · Vest: %d (%d) [R]") % [mag_cur, mag_max, mags_left, res_rounds]
				else:
					hand_str += GameLang.t(" · Chaleco: %d carg. (%d)", " · Vest: %d mags (%d)") % [mags_left, res_rounds]
			elif held_item != null and str(held_item.item_type) == "weapon_bow" and player.has_method("_count_inventory_arrows"):
				hand_str += GameLang.t(" · Flechas: %d", " · Arrows: %d") % int(player._count_inventory_arrows())
		hand_stats_label.text = hand_str

func _build_status_panel() -> void:
	status_panel = PanelContainer.new()
	status_panel.anchor_left = 0.0
	status_panel.anchor_top = 1.0
	status_panel.anchor_right = 0.0
	status_panel.anchor_bottom = 1.0
	status_panel.offset_left = 18
	status_panel.offset_top = -58
	status_panel.offset_right = 18
	status_panel.offset_bottom = -14
	status_panel.grow_horizontal = Control.GROW_DIRECTION_END
	status_panel.grow_vertical = Control.GROW_DIRECTION_BEGIN
	status_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	var frame := _panel_style(Color(0.035, 0.045, 0.038, 0.91), Color(0.43, 0.48, 0.38, 0.78), 1)
	frame.set_corner_radius_all(6)
	frame.content_margin_left = 7
	frame.content_margin_right = 8
	frame.content_margin_top = 4
	frame.content_margin_bottom = 4
	status_panel.add_theme_stylebox_override("panel", frame)
	root.add_child(status_panel)

	var line := HBoxContainer.new()
	line.add_theme_constant_override("separation", 5)
	line.mouse_filter = Control.MOUSE_FILTER_PASS
	status_panel.add_child(line)

	_stats_toggle_btn = _make_hud_toggle_button("[-]", Callable(self, "toggle_status_panel"))
	_stats_toggle_btn.tooltip_text = GameLang.t("Ocultar / mostrar barra de stats [U]", "Hide / show stats bar [U]")
	line.add_child(_stats_toggle_btn)

	var sick_badge := PanelContainer.new()
	sick_badge.visible = false
	sick_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	sick_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sick_badge.add_theme_stylebox_override("panel", _panel_style(Color(0.25, 0.055, 0.04, 0.96), Color(0.9, 0.22, 0.12), 1))
	line.add_child(sick_badge)
	var sick_text := Label.new()
	sick_text.text = GameLang.t("! ENFERMO", "! SICK")
	sick_text.add_theme_font_size_override("font_size", 9)
	sick_text.add_theme_color_override("font_color", Color(1.0, 0.69, 0.55))
	sick_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	sick_badge.add_child(sick_text)
	status_icons["sick"] = {"panel": sick_badge, "wrapper": sick_badge, "icon": null}

	var bleed_badge := PanelContainer.new()
	bleed_badge.visible = false
	bleed_badge.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	bleed_badge.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bleed_badge.add_theme_stylebox_override("panel", _panel_style(Color(0.30, 0.02, 0.02, 0.96), Color(0.95, 0.10, 0.08), 1))
	line.add_child(bleed_badge)
	var bleed_text := Label.new()
	bleed_text.text = GameLang.t("! SANGRANDO", "! BLEEDING")
	bleed_text.add_theme_font_size_override("font_size", 9)
	bleed_text.add_theme_color_override("font_color", Color(1.0, 0.62, 0.55))
	bleed_text.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bleed_badge.add_child(bleed_text)
	status_icons["bleeding"] = {"panel": bleed_badge, "wrapper": bleed_badge, "icon": null}

	var grid := GridContainer.new()
	grid.columns = 7
	grid.add_theme_constant_override("h_separation", 4)
	grid.add_theme_constant_override("v_separation", 0)
	grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	line.add_child(grid)
	_status_grid = grid
	_add_vital_icon(grid, "health", "heart", GameLang.t("SALUD", "HEALTH"))
	_add_vital_icon(grid, "blood", "blood", GameLang.t("SANGRE", "BLOOD"))
	_add_vital_icon(grid, "hunger", "apple", GameLang.t("HAMBRE", "HUNGER"))
	_add_vital_icon(grid, "thirst", "drop", GameLang.t("SED", "THIRST"))
	_add_vital_icon(grid, "temp", "thermometer", GameLang.t("CUERPO", "BODY"))
	_add_vital_icon(grid, "energy", "bolt", GameLang.t("ENERGÍA", "ENERGY"))
	_add_vital_icon(grid, "sleep", "bed", GameLang.t("SUEÑO", "SLEEP"))
	status_panel.reset_size()

func _add_vital_icon(parent: GridContainer, key: String, shape: String, label_text: String) -> void:
	var card := PanelContainer.new()
	card.custom_minimum_size = Vector2(90, 36)
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var neutral := Color(0.35, 0.39, 0.32)
	var card_style := _panel_style(Color(0.075, 0.09, 0.07, 0.96), neutral.darkened(0.45), 1)
	card_style.set_corner_radius_all(5)
	card_style.content_margin_left = 4
	card_style.content_margin_right = 4
	card_style.content_margin_top = 2
	card_style.content_margin_bottom = 2
	card.add_theme_stylebox_override("panel", card_style)
	parent.add_child(card)
	var row := HBoxContainer.new()
	row.add_theme_constant_override("separation", 4)
	row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(row)
	var icon := HudIconScript.new()
	icon.custom_minimum_size = Vector2(20, 20)
	icon.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
	icon.set_shape(shape)
	icon.set_icon_color(Color(0.85, 0.88, 0.77))
	row.add_child(icon)
	var details := VBoxContainer.new()
	details.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	details.add_theme_constant_override("separation", 0)
	details.mouse_filter = Control.MOUSE_FILTER_IGNORE
	row.add_child(details)
	var label := Label.new()
	label.text = label_text
	label.add_theme_font_size_override("font_size", 8)
	label.add_theme_color_override("font_color", Color(0.64, 0.69, 0.59))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_child(label)
	var state_hint := Label.new()
	state_hint.text = ""
	state_hint.add_theme_font_size_override("font_size", 8)
	state_hint.add_theme_color_override("font_color", Color(0.73, 0.76, 0.68))
	state_hint.mouse_filter = Control.MOUSE_FILTER_IGNORE
	details.add_child(state_hint)
	var bar_bg := Control.new()
	bar_bg.custom_minimum_size = Vector2(52, 5)
	bar_bg.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	bar_bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_bg.clip_contents = true
	var bg := PanelContainer.new()
	bg.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bg.set_anchors_preset(Control.PRESET_FULL_RECT)
	bg.add_theme_stylebox_override("panel", _panel_style(Color(0.025, 0.03, 0.025), Color(0.17, 0.19, 0.16), 1))
	bar_bg.add_child(bg)
	details.add_child(bar_bg)
	var bar_fill := ColorRect.new()
	bar_fill.mouse_filter = Control.MOUSE_FILTER_IGNORE
	bar_fill.color = Color(0.55, 0.68, 0.39)
	bar_fill.size = Vector2(56, 5)
	bar_bg.add_child(bar_fill)
	status_icons[key] = {"panel": card, "icon": icon, "wrapper": card, "bar_fill": bar_fill, "bar_bg": bar_bg, "value": state_hint}

func _tier_color(ratio: float) -> Color:
	if ratio > 0.6:
		return Color(0.32, 0.35, 0.31)
	elif ratio > 0.3:
		return Color(0.78, 0.55, 0.10)
	else:
		return Color(0.80, 0.12, 0.10)

func _temp_color(ratio: float, is_hot: bool) -> Color:
	# ratio: 0.0 = freezing (33°C), 0.514 = normal (36.6°C), 1.0 = overheating (40°C)
	if ratio > 0.45 and ratio < 0.58:
		return Color(0.32, 0.35, 0.31)
	if is_hot:
		if ratio < 0.75:
			return Color(0.90, 0.45, 0.08)
		return Color(0.95, 0.15, 0.05)
	else:
		if ratio > 0.25:
			return Color(0.15, 0.45, 0.85)
		return Color(0.05, 0.20, 0.70)

func _tier_bar_color(ratio: float) -> Color:
	if ratio > 0.6:
		return Color(0.56, 0.72, 0.39)
	elif ratio > 0.3:
		return Color(0.78, 0.55, 0.10)
	else:
		return Color(0.80, 0.12, 0.10)

func _overfull_bar_color(count: int) -> Color:
	if count >= 2:
		return Color(0.6, 0.1, 0.6)
	else:
		return Color(0.6, 0.4, 0.8)

func _set_vital_icon_color(key: String, color: Color) -> void:
	if not status_icons.has(key):
		return
	var panel := status_icons[key]["panel"] as PanelContainer
	var style := _panel_style(color.darkened(0.65), color, 1)
	style.set_corner_radius_all(5)
	style.content_margin_left = 5
	style.content_margin_right = 5
	style.content_margin_top = 3
	style.content_margin_bottom = 3
	panel.add_theme_stylebox_override("panel", style)

func _set_vital_bar(key: String, ratio: float) -> void:
	if not status_icons.has(key):
		return
	if not status_icons[key].has("bar_fill"):
		return
	var bar_fill: ColorRect = status_icons[key]["bar_fill"]
	var bar_bg: Control = status_icons[key]["bar_bg"]
	bar_fill.color = _tier_bar_color(ratio)
	var max_w: float = bar_bg.size.x
	if max_w <= 0.0:
		max_w = 52.0
	bar_fill.size.x = max_w * clamp(ratio, 0.0, 1.0)

func _set_vital_bar_color(key: String, color: Color) -> void:
	if not status_icons.has(key):
		return
	if not status_icons[key].has("bar_fill"):
		return
	var bar_fill: ColorRect = status_icons[key]["bar_fill"]
	var bar_bg: Control = status_icons[key]["bar_bg"]
	bar_fill.color = color
	var max_w: float = bar_bg.size.x
	if max_w <= 0.0:
		max_w = 52.0
	bar_fill.size.x = max_w

func _set_vital_bar_tinted(key: String, color: Color, ratio: float) -> void:
	if not status_icons.has(key) or not status_icons[key].has("bar_fill"):
		return
	var bar_fill: ColorRect = status_icons[key]["bar_fill"]
	var bar_bg: Control = status_icons[key]["bar_bg"]
	var max_w: float = bar_bg.size.x if bar_bg.size.x > 0.0 else 52.0
	bar_fill.color = color
	bar_fill.size.x = max_w * clampf(ratio, 0.0, 1.0)

func _update_status_icons() -> void:
	if player == null or player.stats == null:
		return
	var stats = player.stats
	var health_ratio: float = float(stats.health) / float(stats.max_health)
	var blood_val: float = float(stats.get("blood")) if stats.get("blood") != null else float(stats.max_stat)
	var blood_ratio: float = clampf(blood_val / float(stats.max_stat), 0.0, 1.0)
	var bleed_sev: float = float(stats.get("bleeding")) if stats.get("bleeding") != null else 0.0
	var is_bleeding: bool = bleed_sev > 0.0
	var hunger_ratio: float = float(stats.hunger) / float(stats.max_stat)
	var thirst_ratio: float = float(stats.thirst) / float(stats.max_stat)
	var temp_ratio: float = clamp((stats.body_temperature - 33.0) / 7.0, 0.0, 1.0)
	var temp_is_hot: bool = stats.body_temperature > 36.6
	var energy_ratio: float = float(stats.energy) / float(stats.max_stat)
	var sleep_ratio: float = float(stats.sleep) / float(stats.max_stat)
	_set_vital_icon_color("health", _tier_color(health_ratio))
	if is_bleeding:
		_set_vital_icon_color("blood", Color(0.88, 0.12, 0.10))
	else:
		_set_vital_icon_color("blood", _tier_color(blood_ratio))
	var hunger_overfull: bool = int(stats.overeat_count) > 0
	var thirst_overfull: bool = int(stats.overdrink_count) > 0
	if hunger_overfull:
		_set_vital_icon_color("hunger", _overfull_bar_color(int(stats.overeat_count)))
	else:
		_set_vital_icon_color("hunger", _tier_color(hunger_ratio))
	if thirst_overfull:
		_set_vital_icon_color("thirst", _overfull_bar_color(int(stats.overdrink_count)))
	else:
		_set_vital_icon_color("thirst", _tier_color(thirst_ratio))
	_set_vital_icon_color("temp", _temp_color(temp_ratio, temp_is_hot))
	_set_vital_icon_color("energy", _tier_color(energy_ratio))
	_set_vital_icon_color("sleep", _tier_color(sleep_ratio))
	if status_icons.has("sick"):
		status_icons["sick"]["wrapper"].visible = bool(stats.sick)
		_set_vital_icon_color("sick", Color(0.80, 0.12, 0.10))
	if status_icons.has("bleeding"):
		status_icons["bleeding"]["wrapper"].visible = is_bleeding
	# Update level bars
	_set_vital_bar("health", health_ratio)
	if is_bleeding:
		_set_vital_bar_tinted("blood", Color(0.90, 0.14, 0.12), blood_ratio)
	else:
		_set_vital_bar("blood", blood_ratio)
	if hunger_overfull:
		_set_vital_bar_color("hunger", _overfull_bar_color(int(stats.overeat_count)))
	else:
		_set_vital_bar("hunger", hunger_ratio)
	if thirst_overfull:
		_set_vital_bar_color("thirst", _overfull_bar_color(int(stats.overdrink_count)))
	else:
		_set_vital_bar("thirst", thirst_ratio)
	_set_vital_bar("temp", temp_ratio)
	_set_vital_bar_tinted("temp", _temp_color(temp_ratio, temp_is_hot), temp_ratio)
	_set_vital_bar("energy", energy_ratio)
	_set_vital_bar("sleep", sleep_ratio)
	_set_vital_value("health", _vital_state(health_ratio))
	if is_bleeding:
		var cuts: int = maxi(1, int(round(bleed_sev)))
		_set_vital_value("blood", (GameLang.t("SANGRANDO x%d", "BLEEDING x%d") % cuts) if cuts > 1 else GameLang.t("SANGRANDO", "BLEEDING"))
	else:
		_set_vital_value("blood", _vital_state(blood_ratio))
	_set_vital_value("hunger", _vital_state(hunger_ratio))
	_set_vital_value("thirst", _vital_state(thirst_ratio))
	_set_vital_value("temp", _temperature_state(stats.body_temperature))
	_set_vital_value("energy", _vital_state(energy_ratio))
	_set_vital_value("sleep", _vital_state(sleep_ratio))
	if status_icons.has("sick") and bool(stats.sick):
		_set_vital_bar("sick", 1.0)

func _set_vital_value(key: String, value: String) -> void:
	if status_icons.has(key) and status_icons[key].has("value"):
		(status_icons[key]["value"] as Label).text = value

func _vital_state(ratio: float) -> String:
	if ratio <= 0.20:
		return GameLang.t("CRÍTICO", "CRITICAL")
	if ratio <= 0.40:
		return GameLang.t("BAJO", "LOW")
	return GameLang.t("ESTABLE", "STABLE")

func _temperature_state(body_temperature: float) -> String:
	if body_temperature < 35.0:
		return GameLang.t("FRÍO", "COLD")
	if body_temperature > 37.5:
		return GameLang.t("CALOR", "HOT")
	return "NORMAL"

func _build_inventory_panel() -> void:
	survival_inventory = preload("res://scripts/SurvivalInventory.gd").new()
	root.add_child(survival_inventory)
	survival_inventory.setup(self)
	inventory_panel = survival_inventory
	inventory_panel.visible = inventory_visible

func _build_legacy_inventory_panel() -> void:
	inventory_panel = PanelContainer.new()
	inventory_panel.anchor_left = 0.5
	inventory_panel.anchor_top = 0.0
	inventory_panel.anchor_right = 0.5
	inventory_panel.anchor_bottom = 1.0
	inventory_panel.offset_left = -390
	inventory_panel.offset_top = 86
	inventory_panel.offset_right = 390
	inventory_panel.offset_bottom = -86
	inventory_panel.visible = inventory_visible
	inventory_panel.mouse_filter = Control.MOUSE_FILTER_PASS
	inventory_panel.add_theme_stylebox_override("panel", _panel_style(Color(0.07, 0.08, 0.07, 0.95), Color(0.50, 0.52, 0.45, 0.75), 1))
	root.add_child(inventory_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 12)
	box.mouse_filter = Control.MOUSE_FILTER_PASS
	inventory_panel.add_child(box)

	var title_row := HBoxContainer.new()
	title_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(title_row)

	var title := Label.new()
	title.text = GameLang.t("INVENTARIO", "INVENTORY")
	title.custom_minimum_size = Vector2(480, 32)
	title.add_theme_font_size_override("font_size", 24)
	title.add_theme_color_override("font_color", Color(0.86, 0.87, 0.80))
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(title)

	inventory_weight_label = Label.new()
	inventory_weight_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	inventory_weight_label.custom_minimum_size = Vector2(250, 32)
	inventory_weight_label.add_theme_font_size_override("font_size", 16)
	inventory_weight_label.add_theme_color_override("font_color", Color(0.78, 0.80, 0.72))
	inventory_weight_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	title_row.add_child(inventory_weight_label)

	var columns := HBoxContainer.new()
	columns.add_theme_constant_override("separation", 16)
	columns.mouse_filter = Control.MOUSE_FILTER_PASS
	box.add_child(columns)

	var left := VBoxContainer.new()
	left.custom_minimum_size = Vector2(250, 420)
	left.mouse_filter = Control.MOUSE_FILTER_PASS
	columns.add_child(left)
	_add_inventory_section_title(left, GameLang.t("EQUIPO", "EQUIPMENT"))
	equipment_hand_label = _add_equipment_line(left, GameLang.t("Manos", "Hands"), GameLang.t("Vacio", "Empty"))
	_hand_store_button = Button.new()
	_hand_store_button.text = GameLang.t("Guardar lo que llevo en la mano [H]", "Store what I carry in hand [H]")
	_hand_store_button.pressed.connect(func(): player._store_held_item(); _update_inventory())
	left.add_child(_hand_store_button)
	equipment_clothing_label = _add_equipment_line(left, GameLang.t("Ropa", "Clothing"), GameLang.t("Sin abrigo", "No coat"))
	equipment_backpack_label = _add_equipment_line(left, GameLang.t("Mochila", "Backpack"), GameLang.t("Sin mochila", "No backpack"))
	for back_slot in range(2):
		var back_button := Button.new()
		back_button.custom_minimum_size = Vector2(230, 38)
		back_button.add_theme_font_size_override("font_size", 12)
		back_button.pressed.connect(_on_use_back_item_pressed.bind(back_slot))
		left.add_child(back_button)
		_back_use_buttons.append(back_button)
	_add_inventory_hint(left)

	var right := VBoxContainer.new()
	right.custom_minimum_size = Vector2(480, 420)
	right.mouse_filter = Control.MOUSE_FILTER_IGNORE
	columns.add_child(right)

	# Category filter tabs
	var cat_row := HBoxContainer.new()
	cat_row.add_theme_constant_override("separation", 4)
	cat_row.mouse_filter = Control.MOUSE_FILTER_PASS
	right.add_child(cat_row)
	var categories := ["all", "food", "water", "tool", "weapon", "clothing", "resource", "medical"]
	var cat_labels := {"all": GameLang.t("Todo", "All"), "food": GameLang.t("Comida", "Food"), "water": GameLang.t("Agua", "Water"), "tool": GameLang.t("Herram.", "Tools"), "weapon": GameLang.t("Armas", "Weapons"), "clothing": GameLang.t("Ropa", "Cloth."), "resource": GameLang.t("Mat.", "Mats"), "medical": GameLang.t("Medic.", "Meds")}
	for cat in categories:
		var btn := Button.new()
		btn.text = cat_labels[cat]
		btn.add_theme_font_size_override("font_size", 12)
		btn.custom_minimum_size = Vector2(52, 24)
		btn.mouse_filter = Control.MOUSE_FILTER_STOP
		btn.toggle_mode = true
		btn.button_pressed = (cat == _inv_category_filter)
		btn.pressed.connect(_set_category_filter.bind(cat))
		cat_row.add_child(btn)
		_inv_category_buttons[cat] = btn

	# Sort button
	_inv_sort_button = Button.new()
	_inv_sort_button.text = GameLang.t("Ordenar: Tipo", "Sort: Type")
	_inv_sort_button.add_theme_font_size_override("font_size", 12)
	_inv_sort_button.custom_minimum_size = Vector2(120, 24)
	_inv_sort_button.mouse_filter = Control.MOUSE_FILTER_STOP
	_inv_sort_button.pressed.connect(_cycle_sort_mode)
	cat_row.add_child(_inv_sort_button)

	_add_inventory_section_title(right, GameLang.t("INVENTARIO", "INVENTORY"))

	inventory_grid = GridContainer.new()
	inventory_grid.columns = 5
	inventory_grid.add_theme_constant_override("h_separation", 8)
	inventory_grid.add_theme_constant_override("v_separation", 8)
	inventory_grid.mouse_filter = Control.MOUSE_FILTER_IGNORE
	right.add_child(inventory_grid)

	# Build tooltip
	_inv_tooltip = PanelContainer.new()
	_inv_tooltip.visible = false
	_inv_tooltip.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inv_tooltip.z_index = 200
	_inv_tooltip.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.05, 0.04, 0.97), Color(0.60, 0.62, 0.45, 0.90), 1))
	root.add_child(_inv_tooltip)
	_inv_tooltip_label = Label.new()
	_inv_tooltip_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_inv_tooltip_label.add_theme_font_size_override("font_size", 12)
	_inv_tooltip_label.custom_minimum_size = Vector2(180, 0)
	_inv_tooltip_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_inv_tooltip.add_child(_inv_tooltip_label)

func _add_inventory_section_title(parent: VBoxContainer, text: String) -> void:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", 15)
	label.add_theme_color_override("font_color", Color(0.56, 0.62, 0.52))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)

func _set_category_filter(cat: String) -> void:
	_inv_category_filter = cat
	for key in _inv_category_buttons:
		_inv_category_buttons[key].button_pressed = (key == cat)
	_update_inventory()

func _cycle_sort_mode() -> void:
	_inv_sort_mode = (_inv_sort_mode + 1) % 4
	var labels := [GameLang.t("Ninguno", "None"), GameLang.t("Tipo", "Type"), GameLang.t("Nombre", "Name"), GameLang.t("Peso", "Weight")]
	_inv_sort_button.text = GameLang.t("Ordenar: %s", "Sort: %s") % labels[_inv_sort_mode]
	_update_inventory()

func _get_filtered_sorted_items() -> Array:
	var filtered: Array = []
	# El item en mano tambien se muestra (con la etiqueta EN MANO): ocultarlo
	# hacia que un stack sostenido pareciera desaparecer del inventario.
	for item in player.inventory.items:
		if item == null:
			continue
		if _inv_category_filter != "all":
			var itype := str(item.item_type)
			var matched := false
			match _inv_category_filter:
				"food":
					matched = itype == "food"
				"water":
					matched = itype == "water"
				"tool":
					matched = itype.begins_with("tool") or itype == "campfire" or itype == "shelter"
				"weapon":
					matched = itype.begins_with("weapon")
				"clothing":
					matched = itype == "clothing" or itype == "backpack"
				"resource":
					matched = itype == "resource" or itype == "material" or itype == "seed" or itype == "misc" or itype == "battery"
				"medical":
					matched = itype == "medical"
				_:
					matched = true
			if not matched:
				continue
		filtered.append(item)
	if _inv_sort_mode == 0:
		return filtered
	var sorted := filtered.duplicate()
	match _inv_sort_mode:
		1:
			sorted.sort_custom(func(a, b): return str(a.item_type) < str(b.item_type))
		2:
			sorted.sort_custom(func(a, b): return str(a.item_name) < str(b.item_name))
		3:
			sorted.sort_custom(func(a, b): return float(a.weight) * int(a.quantity) > float(b.weight) * int(b.quantity))
	return sorted

func _show_inv_tooltip(item, slot_rect: Rect2) -> void:
	if item == null:
		return
	var lines: Array = []
	lines.append(item.item_name)
	lines.append(GameLang.t("Tipo: %s", "Type: %s") % str(item.item_type))
	lines.append(GameLang.t("Peso: %.2f kg (x%d = %.2f)", "Weight: %.2f kg (x%d = %.2f)") % [float(item.weight), int(item.quantity), float(item.weight) * int(item.quantity)])
	if item.has_method("durability_pct") and item.item_type != "food" and item.item_type != "water":
		var pct := int(item.durability_pct() * 100.0)
		if pct < 100:
			lines.append(GameLang.t("Durabilidad: %d%%", "Durability: %d%%") % pct)
	if (item.item_name == "Botella de agua" or item.item_name == "Botella de agua llena") and item.has_method("durability_pct"):
		lines.append(GameLang.t("Agua: %d%%", "Water: %d%%") % int(item.durability_pct() * 100.0))
	if item.item_name.begins_with("Lata de ") and item.item_name.ends_with(" abierta") and item.has_method("durability_pct"):
		lines.append(GameLang.t("Comida: %d%%", "Food: %d%%") % int(item.durability_pct() * 100.0))
	if item.has_method("is_perishable") and item.is_perishable():
		lines.append(GameLang.t("Estado: %s", "Condition: %s") % item.spoil_state_label())
	if item.has_method("get_spoilage_rate") and item.get_spoilage_rate() > 0.0:
		lines.append(GameLang.t("Caduca en ~%.0f min", "Expires in ~%.0f min") % ((100.0 - float(item.spoilage)) / float(item.get_spoilage_rate()) / 60.0))
	if item.has_method("is_wet") and item.is_wet():
		lines.append(GameLang.t("Humedad: %d%% (%s)", "Wetness: %d%% (%s)") % [int(float(item.wetness) * 100.0), item.wet_state_label()])
	if item.storage_capacity > 0:
		lines.append(GameLang.t("Almacenamiento: +%d slots", "Storage: +%d slots") % item.storage_capacity)
	_inv_tooltip_label.text = "\n".join(lines)
	_inv_tooltip.visible = true
	_inv_tooltip.position = Vector2(slot_rect.position.x + slot_rect.size.x + 6, slot_rect.position.y)
	# Keep tooltip on screen
	var screen_size := get_viewport().get_visible_rect().size
	if _inv_tooltip.position.x + _inv_tooltip.size.x > screen_size.x:
		_inv_tooltip.position.x = slot_rect.position.x - _inv_tooltip.size.x - 6
	if _inv_tooltip.position.y + _inv_tooltip.size.y > screen_size.y:
		_inv_tooltip.position.y = screen_size.y - _inv_tooltip.size.y - 4

func _hide_inv_tooltip() -> void:
	if _inv_tooltip != null:
		_inv_tooltip.visible = false

func _update_inv_tooltip_hover() -> void:
	if inventory_grid == null or _inv_tooltip == null:
		return
	if _context_menu != null:
		_hide_inv_tooltip()
		return
	var mouse_pos := get_viewport().get_mouse_position()
	var display_items: Array = _get_filtered_sorted_items()
	for i in range(inventory_grid.get_child_count()):
		var slot = inventory_grid.get_child(i)
		if slot is PanelContainer:
			var rect = slot.get_global_rect()
			if rect.has_point(mouse_pos):
				if i < display_items.size() and display_items[i] != null:
					_show_inv_tooltip(display_items[i], rect)
				else:
					_hide_inv_tooltip()
				return
	_hide_inv_tooltip()

func _add_equipment_line(parent: VBoxContainer, left_text: String, right_text: String) -> Label:
	var panel := PanelContainer.new()
	panel.custom_minimum_size = Vector2(230, 48)
	panel.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_theme_stylebox_override("panel", _panel_style(Color(0.055, 0.060, 0.055, 0.84), Color(0.22, 0.24, 0.21, 0.75), 1))
	parent.add_child(panel)
	var label := Label.new()
	label.text = "%s\n%s" % [left_text, right_text]
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(0.76, 0.78, 0.70))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	panel.add_child(label)
	return label

func _add_inventory_hint(parent: VBoxContainer) -> void:
	var label := Label.new()
	label.text = GameLang.t("Clic izq en objeto para ver opciones.\nClic der para soltar directamente.\nClic medio para mover objetos.\nTAB abre/cierra la mochila.", "Left-click an item for options.\nRight-click to drop it directly.\nMiddle-click to move items.\nTAB opens/closes the backpack.")
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 13)
	label.add_theme_color_override("font_color", Color(0.64, 0.66, 0.59))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(label)

	var craft_btn := Button.new()
	craft_btn.text = GameLang.t("Craftear Fogata (2 Troncos + 1 Palo + Cerillas)", "Craft Campfire (2 Logs + 1 Stick + Matches)")
	craft_btn.add_theme_font_size_override("font_size", 14)
	craft_btn.custom_minimum_size = Vector2(230, 36)
	craft_btn.mouse_filter = Control.MOUSE_FILTER_STOP
	craft_btn.pressed.connect(_on_craft_campfire_pressed)
	parent.add_child(craft_btn)

func _on_craft_campfire_pressed() -> void:
	if player == null or player.inventory == null:
		return
	if player.has_method("_craft_campfire"):
		player._craft_campfire()

func _build_center_messages() -> void:
	objective_label = Label.new()
	objective_label.offset_left = 18
	objective_label.offset_top = 18
	objective_label.offset_right = 458
	objective_label.offset_bottom = 72
	objective_label.anchor_left = 0.0
	objective_label.anchor_top = 0.0
	objective_label.anchor_right = 0.0
	objective_label.anchor_bottom = 0.0
	objective_label.text = ""
	objective_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	objective_label.add_theme_font_size_override("font_size", 15)
	objective_label.add_theme_color_override("font_color", Color(0.82, 0.84, 0.75))
	objective_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(objective_label)

	crosshair_ring_h = ColorRect.new()
	crosshair_ring_h.anchor_left = 0.5
	crosshair_ring_h.anchor_top = 0.5
	crosshair_ring_h.anchor_right = 0.5
	crosshair_ring_h.anchor_bottom = 0.5
	crosshair_ring_h.offset_left = -8
	crosshair_ring_h.offset_top = -1
	crosshair_ring_h.offset_right = 8
	crosshair_ring_h.offset_bottom = 1
	crosshair_ring_h.color = Color(0.86, 0.88, 0.82, 0.62)
	crosshair_ring_h.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair_ring_h.visible = false
	root.add_child(crosshair_ring_h)

	crosshair_ring_v = ColorRect.new()
	crosshair_ring_v.anchor_left = 0.5
	crosshair_ring_v.anchor_top = 0.5
	crosshair_ring_v.anchor_right = 0.5
	crosshair_ring_v.anchor_bottom = 0.5
	crosshair_ring_v.offset_left = -1
	crosshair_ring_v.offset_top = -8
	crosshair_ring_v.offset_right = 1
	crosshair_ring_v.offset_bottom = 8
	crosshair_ring_v.color = Color(0.86, 0.88, 0.82, 0.62)
	crosshair_ring_v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	crosshair_ring_v.visible = false
	root.add_child(crosshair_ring_v)

	crosshair_dot = ColorRect.new()
	crosshair_dot.anchor_left = 0.5
	crosshair_dot.anchor_top = 0.5
	crosshair_dot.anchor_right = 0.5
	crosshair_dot.anchor_bottom = 0.5
	crosshair_dot.offset_left = -2
	crosshair_dot.offset_top = -2
	crosshair_dot.offset_right = 2
	crosshair_dot.offset_bottom = 2
	crosshair_dot.color = Color(0.96, 0.94, 0.84, 0.92)
	crosshair_dot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(crosshair_dot)

	# Cruceta dinamica del rifle: 4 segmentos que se abren con la dispersion
	for i in range(4):
		var seg := ColorRect.new()
		seg.anchor_left = 0.5
		seg.anchor_top = 0.5
		seg.anchor_right = 0.5
		seg.anchor_bottom = 0.5
		seg.color = Color(0.96, 0.94, 0.84, 0.9)
		seg.mouse_filter = Control.MOUSE_FILTER_IGNORE
		seg.visible = false
		root.add_child(seg)
		_xh_segs.append(seg)
	_layout_crosshair_segments()

	# Pines de caída balística para el arco cuando se apunta (20m, 35m, 50m)
	var pin_offsets := [
		[15.0, 5.0],
		[29.0, 3.5],
		[45.0, 2.2],
	]
	for p_cfg in pin_offsets:
		var py: float = p_cfg[0]
		var half_w: float = p_cfg[1]
		var pin := ColorRect.new()
		pin.anchor_left = 0.5
		pin.anchor_top = 0.5
		pin.anchor_right = 0.5
		pin.anchor_bottom = 0.5
		pin.offset_left = -half_w
		pin.offset_right = half_w
		pin.offset_top = py - 1.0
		pin.offset_bottom = py + 1.0
		pin.color = Color(0.98, 0.86, 0.45, 0.88)
		pin.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pin.visible = false
		root.add_child(pin)
		_bow_drop_pins.append(pin)

	# Hit marker: dos barras formando una X en el centro
	for i in range(2):
		var bar := ColorRect.new()
		bar.anchor_left = 0.5
		bar.anchor_top = 0.5
		bar.anchor_right = 0.5
		bar.anchor_bottom = 0.5
		bar.offset_left = -9
		bar.offset_top = -1.25
		bar.offset_right = 9
		bar.offset_bottom = 1.25
		bar.pivot_offset = Vector2(9, 1.25)
		bar.rotation = PI / 4.0 if i == 0 else -PI / 4.0
		bar.color = Color(0.95, 0.15, 0.1, 0.95)
		bar.mouse_filter = Control.MOUSE_FILTER_IGNORE
		bar.visible = false
		root.add_child(bar)
		if i == 0:
			_hit_marker_a = bar
		else:
			_hit_marker_b = bar

	prompt_label = Label.new()
	prompt_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	prompt_label.anchor_left = 0.5
	prompt_label.anchor_top = 0.5
	prompt_label.anchor_right = 0.5
	prompt_label.anchor_bottom = 0.5
	prompt_label.offset_left = -320
	prompt_label.offset_top = 8
	prompt_label.offset_right = 320
	prompt_label.offset_bottom = 128
	prompt_label.add_theme_font_size_override("font_size", 18)
	prompt_label.add_theme_color_override("font_color", Color(0.94, 0.92, 0.82))
	prompt_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.86))
	prompt_label.add_theme_constant_override("shadow_offset_x", 1)
	prompt_label.add_theme_constant_override("shadow_offset_y", 1)
	prompt_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(prompt_label)

	notice_label = Label.new()
	notice_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	notice_label.anchor_left = 0.5
	notice_label.anchor_top = 0.0
	notice_label.anchor_right = 0.5
	notice_label.anchor_bottom = 0.0
	notice_label.offset_left = -300
	notice_label.offset_top = 52
	notice_label.offset_right = 300
	notice_label.offset_bottom = 122
	notice_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	notice_label.add_theme_font_size_override("font_size", 19)
	notice_label.add_theme_color_override("font_color", Color(0.96, 0.86, 0.66))
	notice_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	root.add_child(notice_label)

	countdown_label = Label.new()
	countdown_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	countdown_label.anchor_left = 0.5
	countdown_label.anchor_top = 0.0
	countdown_label.anchor_right = 0.5
	countdown_label.anchor_bottom = 0.0
	countdown_label.offset_left = -300
	countdown_label.offset_top = 130
	countdown_label.offset_right = 300
	countdown_label.offset_bottom = 180
	countdown_label.add_theme_font_size_override("font_size", 28)
	countdown_label.add_theme_color_override("font_color", Color(1.0, 0.85, 0.3))
	countdown_label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.86))
	countdown_label.add_theme_constant_override("shadow_offset_x", 1)
	countdown_label.add_theme_constant_override("shadow_offset_y", 1)
	countdown_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	countdown_label.visible = false
	root.add_child(countdown_label)

func _apply_aim_layout() -> void:
	# Reticles and prompt_label are anchored to the viewport centre with
	# proper offsets set in _build_ui. Setting position = Vector2.ZERO here
	# would overwrite offset_left/offset_top and break the centering, making
	# the crosshair and interaction prompt invisible/off-screen.
	# Nothing to do here — the anchors/offsets from _build_ui are correct.
	pass

func _update_stats() -> void:
	if player == null or day_cycle == null:
		return
	if player.inventory == null:
		return
	_update_status_icons()
	if _prev_health > player.stats.health + 0.1:
		_damage_flash = 1.0
		_prev_health = player.stats.health

func _on_stats_changed() -> void:
	# SurvivalStats emits every simulation tick. Mark the HUD dirty and let the
	# frame loop coalesce updates to 10 Hz, avoiding repeated Control relayouts.
	_stats_dirty = true

# Lo llama Main durante la carga: dibuja el overlay de grading `frames`
# fotogramas (valores neutros) para compilar la copia de pantalla ahora.
func warm_health_grade(frames: int = 3) -> void:
	_grade_warm_frames = frames

func _update_damage_overlay(delta: float) -> void:
	if _damage_overlay == null or player == null or player.stats == null:
		return
	_damage_flash = maxf(0.0, _damage_flash - delta * 1.6)
	var health_ratio: float = clampf(float(player.stats.health) / maxf(1.0, float(player.stats.max_health)), 0.0, 1.0)
	# DayZ-style progressive darkening + tunnel-vision vignette + desaturation as health drops.
	# Starts subtly below 80% health and intensifies toward black as health nears 0%.
	var severity: float = clampf((0.80 - health_ratio) / 0.80, 0.0, 1.0)
	var pulse := 0.0
	if severity > 0.35:
		_low_health_pulse += delta * lerpf(2.2, 4.8, severity)
		pulse = (0.5 + 0.5 * sin(_low_health_pulse)) * (severity - 0.35) * 0.22
	var sleeping_now := bool(player.get("is_sleeping"))
	_sleep_fade = move_toward(_sleep_fade, 0.55 if sleeping_now else 0.0, delta * 1.2)
	var darkness := clampf(pow(severity, 1.15) * 0.78 + pulse + _sleep_fade, 0.0, 0.94)
	var vignette := clampf(smoothstep(0.0, 1.0, severity) * 0.92 + _damage_flash * 0.35 + _sleep_fade * 0.5, 0.0, 0.98)
	if _damage_shader_mat != null:
		_damage_shader_mat.set_shader_parameter("darkness", darkness)
		_damage_shader_mat.set_shader_parameter("vignette", vignette)
		_damage_shader_mat.set_shader_parameter("hit_flash", _damage_flash)
	_damage_overlay.color = Color(0.0, 0.0, 0.0, clampf(maxf(darkness, _damage_flash * 0.45), 0.0, 0.94))
	# Desaturación + oscurecimiento progresivo al bajar de vida: lo hace el
	# overlay de grading (copia de pantalla, solo visible herido). El ajuste
	# equivalente de Environment quedó descartado porque alternar
	# adjustment_enabled recompila todos los shaders de escena en pleno combate.
	if _grade_overlay != null and _grade_shader_mat != null:
		_grade_overlay.visible = severity > 0.01 or _grade_warm_frames > 0
		if _grade_warm_frames > 0:
			_grade_warm_frames -= 1
		if _grade_overlay.visible:
			_grade_shader_mat.set_shader_parameter("sat", lerpf(1.0, 0.08, smoothstep(0.0, 0.95, severity)))
			_grade_shader_mat.set_shader_parameter("bright", lerpf(1.0, 0.52, severity * severity))

func _update_inventory() -> void:
	if survival_inventory != null:
		survival_inventory.request_refresh()
		return
	if player == null or inventory_grid == null:
		return
	_update_equipment_labels()
	for child in inventory_grid.get_children():
		inventory_grid.remove_child(child)
		child.queue_free()
	inventory_weight_label.text = GameLang.t("PESO %.1f / %.1f KG", "WEIGHT %.1f / %.1f KG") % [
		player._get_total_carry_weight() if player.has_method("_get_total_carry_weight") else player.inventory.get_total_weight(),
		player.inventory.max_weight
	]
	var display_items: Array = _get_filtered_sorted_items()
	var slot_count: int = max(player.inventory.max_slots, display_items.size())
	for i in range(slot_count):
		var item = display_items[i] if i < display_items.size() else null
		_create_inventory_slot(i, item)

func _update_equipment_labels() -> void:
	if equipment_hand_label != null:
		var hand_text := GameLang.t("Vacio", "Empty")
		var held_item = player.get_held_item()
		if _hand_store_button != null:
			_hand_store_button.disabled = held_item == null
		if held_item != null:
			hand_text = held_item.item_name
			# Mostrar municion del rifle si esta equipado
			if player.has_method("get_rifle_info") and player.has_method("_has_rifle_equipped") and player._has_rifle_equipped():
				var ri: Dictionary = player.get_rifle_info()
				var mags_left: int = int(ri.get("magazines_left", int(ceil(float(int(ri.get("reserve", 0))) / 5.0))))
				hand_text += GameLang.t("\nCargador: %d/%d · Cargadores: %d (%d balas) [R]", "\nMagazine: %d/%d · Magazines: %d (%d rounds) [R]") % [int(ri.get("magazine", 0)), int(ri.get("mag_size", 5)), mags_left, int(ri.get("reserve", 0))]
		equipment_hand_label.text = GameLang.t("Manos\n%s", "Hands\n%s") % hand_text
	if equipment_clothing_label != null:
		var parts: Array = []
		if "_equipped_slots" in player:
			for slot in player._equipped_slots:
				parts.append(str(player._equipped_slots[slot]))
		if parts.is_empty():
			var clothing_text := GameLang.t("Sin ropa", "No clothing")
			if not player.equipped_clothing.is_empty():
				clothing_text = player.equipped_clothing
			parts.append(clothing_text)
		equipment_clothing_label.text = GameLang.t("Ropa\n%s", "Clothing\n%s") % "\n".join(parts)
	if equipment_backpack_label != null:
		var backpack_text := GameLang.t("Sin mochila", "No backpack")
		if not player.equipped_backpack.is_empty():
			backpack_text = player.equipped_backpack
		var cap_text := GameLang.t("Slots: %d | Peso: %.1f/%.1f kg", "Slots: %d | Weight: %.1f/%.1f kg") % [
			player.inventory.max_slots,
			player._get_total_carry_weight() if player.has_method("_get_total_carry_weight") else player.inventory.get_total_weight(),
			player.inventory.max_weight
		]
		equipment_backpack_label.text = GameLang.t("Mochila\n%s\n%s", "Backpack\n%s\n%s") % [backpack_text, cap_text]
	_update_back_item_buttons()

func _update_back_item_buttons() -> void:
	if player == null or not player.has_method("get_back_item_data"):
		return
	for slot in range(_back_use_buttons.size()):
		var button := _back_use_buttons[slot]
		var data: Dictionary = player.get_back_item_data(slot)
		var shoulder := GameLang.t("izquierdo", "left") if slot == 0 else GameLang.t("derecho", "right")
		if data.is_empty():
			button.text = GameLang.t("Hombro %s: vacío", "Shoulder %s: empty") % shoulder
			button.disabled = true
		else:
			button.text = GameLang.t("Usar %s (%s) [J]", "Use %s (%s) [J]") % [str(data.get("name", GameLang.t("Objeto", "Item"))), shoulder]
			button.disabled = false

func _on_use_back_item_pressed(slot: int) -> void:
	if player == null or not player.has_method("use_back_item"):
		return
	if player.use_back_item(slot):
		_update_inventory()

func _create_inventory_slot(index: int, item) -> void:
	var slot := PanelContainer.new()
	slot.custom_minimum_size = Vector2(96, 86)
	slot.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var is_selected := index == selected_slot_index
	var border_color := Color(0.72, 0.74, 0.40, 0.95) if is_selected else Color(0.25, 0.27, 0.23, 0.82)
	slot.add_theme_stylebox_override("panel", _panel_style(Color(0.055, 0.060, 0.055, 0.86), border_color, 2 if is_selected else 1))
	inventory_grid.add_child(slot)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 3)
	box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	slot.add_child(box)

	var top_row := HBoxContainer.new()
	top_row.add_theme_constant_override("separation", 5)
	top_row.mouse_filter = Control.MOUSE_FILTER_IGNORE
	box.add_child(top_row)

	var slot_number := Label.new()
	slot_number.text = str(index + 1)
	slot_number.custom_minimum_size = Vector2(16, 18)
	slot_number.add_theme_font_size_override("font_size", 11)
	slot_number.add_theme_color_override("font_color", Color(0.56, 0.59, 0.52))
	slot_number.mouse_filter = Control.MOUSE_FILTER_IGNORE
	top_row.add_child(slot_number)

	var thumbnail := PanelContainer.new()
	thumbnail.custom_minimum_size = Vector2(56, 48)
	thumbnail.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var thumb_fill := Color(0.075, 0.080, 0.072, 0.86)
	var thumb_border := Color(0.22, 0.24, 0.20, 0.72)
	if item != null:
		thumb_fill = _item_thumbnail_color(item)
		thumb_border = thumb_fill.lightened(0.28)
	thumbnail.add_theme_stylebox_override("panel", _panel_style(thumb_fill, thumb_border, 1))
	top_row.add_child(thumbnail)

	if item != null:
		var model_paths: Array = []
		var model_scale: float = 1.0
		var frame_zoom: float = 1.0
		var item_pelt := str(item.get_meta("pelt_species", "")) if item.has_meta("pelt_species") else ""
		if item_pelt.is_empty() and str(item.item_name).begins_with("Piel de "):
			item_pelt = str(item.item_name).trim_prefix("Piel de ").strip_edges()
		if main_node != null and main_node.has_method("_get_drop_model_paths"):
			model_paths = main_node._get_drop_model_paths(item.item_name, item.item_type, item_pelt)
			model_scale = main_node._get_drop_scale(item.item_name, item.item_type)
		# Fishing rod is long and thin — zoom in so it fills the thumbnail
		if str(item.item_type) == "tool_fishing":
			frame_zoom = 0.35
		# Botas survival uses the full Remy model — show only the shoes mesh, painted black
		var only_mesh := ""
		var mesh_tint := Color(0, 0, 0, 0)
		var mesh_camo := Color(0, 0, 0, 0)
		var mesh_pelt := item_pelt
		if str(item.item_name) == "Botas survival":
			only_mesh = "shoes"
			mesh_tint = Color(0.05, 0.05, 0.05)
		elif str(item.item_type) == "clothing":
			# Tint the garment with the same color/material it has when worn.
			var cloth_colors := _clothing_thumbnail_colors(item)
			mesh_tint = cloth_colors["tint"]
			mesh_camo = cloth_colors["camo"]
			mesh_pelt = str(cloth_colors.get("pelt", ""))
		var proc_kind_name := "rag" if str(item.item_name) == "Trapos" else (str(item.item_name) if str(item.item_name) in ["Piedra afilada", "Cuchillo de piedra", "Cuchillo de hueso", "Boleadoras", "Lanza", "Lanza de hueso", "Palo afilado", "Flecha improvisada", "Pluma"] else "")
		if not model_paths.is_empty() or not mesh_pelt.is_empty() or not proc_kind_name.is_empty():
			var thumb3d := ItemThumbnail3DScript.new()
			thumb3d.custom_minimum_size = Vector2(48, 42)
			thumb3d.mouse_filter = Control.MOUSE_FILTER_IGNORE
			thumbnail.add_child(thumb3d)
			thumb3d.set_model(model_paths, model_scale, Vector3.ZERO, frame_zoom, only_mesh, mesh_tint, mesh_camo, mesh_pelt, str(item.item_name) if not mesh_pelt.is_empty() else proc_kind_name)
		else:
			var thumb_icon := HudIconScript.new()
			thumb_icon.custom_minimum_size = Vector2(36, 30)
			thumb_icon.mouse_filter = Control.MOUSE_FILTER_IGNORE
			thumb_icon.set_shape(_item_icon_shape(item))
			# The panel fill is already the item color — lighten the icon so it
			# reads against its own background instead of blending into it.
			thumb_icon.set_icon_color(_item_thumbnail_color(item).lightened(0.55))
			thumbnail.add_child(thumb_icon)

	var label := Label.new()
	label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	label.add_theme_font_size_override("font_size", 11)
	label.add_theme_color_override("font_color", Color(0.82, 0.84, 0.77))
	label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if item == null:
		label.text = "-"
		label.add_theme_color_override("font_color", Color(0.36, 0.38, 0.34))
	else:
		var held_label := GameLang.t("EN MANO\n", "IN HAND\n") if player != null and player.has_method("get_held_item") and player.get_held_item() == item else ""
		label.text = "%s%s\nx%d" % [held_label, item.item_name, item.quantity]
		if (item.item_name == "Botella de agua" or item.item_name == "Botella de agua llena") and item.has_method("durability_pct"):
			var wpct := int(item.durability_pct() * 100.0)
			label.text += GameLang.t("\nAgua: %d%%", "\nWater: %d%%") % wpct
			if wpct < 25:
				label.add_theme_color_override("font_color", Color(0.96, 0.40, 0.30))
			elif wpct < 50:
				label.add_theme_color_override("font_color", Color(0.92, 0.78, 0.30))
		elif item.item_name.begins_with("Lata de ") and item.item_name.ends_with(" abierta") and item.has_method("durability_pct"):
			var cpct := int(item.durability_pct() * 100.0)
			label.text += GameLang.t("\nComida: %d%%", "\nFood: %d%%") % cpct
			if cpct < 25:
				label.add_theme_color_override("font_color", Color(0.96, 0.40, 0.30))
			elif cpct < 50:
				label.add_theme_color_override("font_color", Color(0.92, 0.78, 0.30))
		elif item.has_method("durability_pct") and item.item_type != "food" and item.item_type != "water":
			var pct := int(item.durability_pct() * 100.0)
			if pct < 100:
				label.text += "\n%d%%" % pct
				if pct < 25:
					label.add_theme_color_override("font_color", Color(0.96, 0.40, 0.30))
				elif pct < 50:
					label.add_theme_color_override("font_color", Color(0.92, 0.78, 0.30))
		if item.has_method("is_perishable") and item.is_perishable():
			label.text += "\n[%s]" % item.spoil_state_label()
			label.add_theme_color_override("font_color", item.spoil_state_color())
		if item.has_method("is_wet") and item.is_wet():
			label.text += "\n[%s]" % item.wet_state_label()
			label.add_theme_color_override("font_color", item.wet_state_color())
	box.add_child(label)

func _item_thumbnail_color(item) -> Color:
	if str(item.item_type) == "clothing" and item.has_meta("clothing_color") and PlayerController.clothing_accepts_color(str(item.item_name)):
		var c: Color = item.get_meta("clothing_color")
		if c.a > 0.0:
			return c
	if item.item_name == "Naranja":
		return Color(1.0, 0.5, 0.05)
	if item.item_name == "Higo":
		return Color(0.35, 0.2, 0.08)
	if item.item_name == "Trapos":
		return Color(0.42, 0.36, 0.26)
	match str(item.item_type):
		"food":
			return Color(0.50, 0.20, 0.08)
		"water":
			return Color(0.10, 0.32, 0.52)
		"medical":
			return Color(0.62, 0.16, 0.12)
		"weapon", "weapon_rifle":
			return Color(0.32, 0.32, 0.30)
		"tool", "tool_axe", "tool_hoe", "tool_shovel", "tool_hammer", "tool_pickaxe":
			return Color(0.36, 0.27, 0.12)
		"clothing":
			return Color(0.16, 0.22, 0.12)
		"backpack":
			return Color(0.08, 0.13, 0.07)
		"resource", "material":
			return Color(0.24, 0.15, 0.07)
		"seed":
			return Color(0.22, 0.36, 0.10)
		"battery":
			return Color(0.12, 0.12, 0.10)
		"tool_spear":
			return Color(0.38, 0.26, 0.10)
		"tool_fishing":
			return Color(0.30, 0.22, 0.08)
		"tool_matches":
			return Color(0.30, 0.16, 0.06)
		"tool_torch":
			return Color(0.34, 0.20, 0.08)
		"campfire":
			return Color(0.20, 0.12, 0.04)
		"shelter":
			return Color(0.14, 0.16, 0.10)
		_:
			return Color(0.18, 0.18, 0.16)

# Mirror the character's worn-material priority so the inventory thumbnail
# shows the same color the garment has while equipped.
func _clothing_thumbnail_colors(item) -> Dictionary:
	var result := {"tint": Color(0, 0, 0, 0), "camo": Color(0, 0, 0, 0), "pelt": ""}
	var iname := str(item.item_name)
	if iname in GameConst.PELT_FUR_ITEMS and iname != "Tocado de piel animal" and item.has_meta("pelt_species"):
		var pelt_sp := str(item.get_meta("pelt_species", ""))
		if not pelt_sp.is_empty():
			result["pelt"] = pelt_sp
	if bool(item.get_meta("clothing_camo", false)):
		result["camo"] = PlayerController.SURVIVAL_CLOTHING.get(iname, {}).get("camo", Color(0.20, 0.25, 0.15))
		return result
	if iname in MaterialFactory.KHAKI_UNIFORMS:
		result["tint"] = MaterialFactory.KHAKI
		return result
	if PlayerController.SURVIVAL_CLOTHING.get(iname, {}).has("camo"):
		result["camo"] = PlayerController.SURVIVAL_CLOTHING[iname]["camo"]
		return result
	# Field jackets keep their authored materials on the character too.
	if MilitaryJacketsScript.VARIANTS.has(iname):
		return result
	if item.has_meta("clothing_color") and PlayerController.clothing_accepts_color(iname):
		var c: Color = item.get_meta("clothing_color")
		if c.a > 0.0:
			result["tint"] = c
			return result
	var cfg: Dictionary = PlayerController.SURVIVAL_CLOTHING.get(iname, {})
	if cfg.has("camo"):
		result["camo"] = cfg["camo"]
	elif cfg.has("tint"):
		result["tint"] = cfg["tint"]
	elif str(cfg.get("mesh", "")).begins_with("soldier_"):
		result["tint"] = Color(0.15, 0.18, 0.12)
	elif str(cfg.get("mesh", "")) == "cloth_hands":
		result["tint"] = Color(0.28, 0.22, 0.15)
	else:
		# Default clothing without a stored color wears the session colors.
		var gsess := get_node_or_null("/root/GameSession")
		match iname:
			"Camiseta":
				result["tint"] = gsess.selected_top_color if gsess != null else Color(0.5, 0.5, 0.5)
			"Pantalones":
				result["tint"] = gsess.selected_bottom_color if gsess != null else Color(0.3, 0.3, 0.3)
			"Zapatillas":
				result["tint"] = gsess.selected_shoes_color if gsess != null else Color(0.15, 0.15, 0.15)
	return result

func _item_icon_shape(item) -> String:
	if item.item_name == "Naranja":
		return "circle"
	if item.item_name == "Higo":
		return "pear"
	if item.item_name == "Trapos":
		return "cloth"
	match str(item.item_type):
		"food":
			return "apple"
		"water":
			return "drop"
		"medical":
			return "cross"
		"weapon", "weapon_rifle":
			return "gun"
		"tool_axe":
			return "axe"
		"tool_hammer":
			return "hammer"
		"tool_pickaxe":
			return "pickaxe"
		"tool_shovel", "tool_hoe":
			return "shovel"
		"tool_spear":
			return "spear"
		"tool_fishing":
			return "fishing"
		"tool_matches":
			return "match"
		"tool_torch":
			return "torch"
		"clothing":
			return "shirt"
		"backpack":
			return "backpack"
		"resource", "material":
			return "log"
		"seed":
			return "seed"
		"battery":
			return "battery"
		"campfire":
			return "flame"
		"shelter":
			return "tent"
		_:
			return "box"

func _set_prompt(text: String) -> void:
	prompt_label.text = text
	var active := not text.is_empty()
	var color := _get_crosshair_action_color(text, active)
	var span := 16.0
	var thickness := 0.0
	var dot_size := 4.0
	if active:
		span = 0.0
		thickness = 0.0
		dot_size = 6.0
	if text.to_lower().find("talar") >= 0:
		span = 30.0
	elif text.to_lower().find("pescar") >= 0 or text.to_lower().find("fish") >= 0:
		span = 28.0
	elif text.to_lower().find("plantar") >= 0 or text.to_lower().find("cosechar") >= 0:
		span = 26.0
	if _crosshair_rifle_mode:
		if crosshair_dot != null:
			crosshair_dot.visible = false
		if crosshair_ring_h != null:
			crosshair_ring_h.size = Vector2(16.0, 2.0)
			crosshair_ring_h.visible = true
		if crosshair_ring_v != null:
			crosshair_ring_v.size = Vector2(2.0, 16.0)
			crosshair_ring_v.visible = true
	else:
		if crosshair_ring_h != null:
			crosshair_ring_h.size = Vector2(span, thickness)
			crosshair_ring_h.visible = false
		if crosshair_ring_v != null:
			crosshair_ring_v.size = Vector2(thickness, span)
			crosshair_ring_v.visible = false
		if crosshair_dot != null:
			crosshair_dot.size = Vector2(dot_size, dot_size)
		if crosshair_dot != null:
			crosshair_dot.color = color
	if not _crosshair_rifle_mode:
		if crosshair_ring_h != null:
			crosshair_ring_h.color = Color(color.r, color.g, color.b, 0.68 if active else 0.34)
		if crosshair_ring_v != null:
			crosshair_ring_v.color = Color(color.r, color.g, color.b, 0.68 if active else 0.34)
	_apply_aim_layout()

func _get_crosshair_action_color(text: String, active: bool) -> Color:
	if not active:
		return Color(0.86, 0.88, 0.82, 0.48)
	var lower := text.to_lower()
	if lower.find("abrir puerta") >= 0 or lower.find("cerrar puerta") >= 0:
		return Color(0.50, 0.72, 1.0, 0.96)
	if lower.find("recoger") >= 0:
		return Color(0.78, 0.92, 0.48, 0.96)
	if lower.find("recolectar") >= 0 or lower.find("cosechar") >= 0:
		return Color(0.45, 0.95, 0.45, 0.96)
	if lower.find("plantar") >= 0:
		return Color(0.45, 0.82, 0.35, 0.96)
	if lower.find("pescar") >= 0 or lower.find("fish") >= 0:
		return Color(0.35, 0.72, 1.0, 0.96)
	if lower.find("talar") >= 0:
		return Color(1.0, 0.60, 0.26, 0.96)
	return Color(0.96, 0.94, 0.84, 0.96)

func _build_damage_overlay() -> void:
	_damage_overlay = ColorRect.new()
	_damage_overlay.anchor_left = 0.0
	_damage_overlay.anchor_top = 0.0
	_damage_overlay.anchor_right = 1.0
	_damage_overlay.anchor_bottom = 1.0
	_damage_overlay.offset_left = 0
	_damage_overlay.offset_top = 0
	_damage_overlay.offset_right = 0
	_damage_overlay.offset_bottom = 0
	_damage_overlay.color = Color(0.0, 0.0, 0.0, 0.0)
	_damage_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var sh := Shader.new()
	sh.code = """shader_type canvas_item;
uniform float darkness : hint_range(0.0, 1.0) = 0.0;
uniform float vignette : hint_range(0.0, 1.0) = 0.0;
uniform float hit_flash : hint_range(0.0, 1.0) = 0.0;
void fragment() {
	vec2 uv = UV * 2.0 - 1.0;
	uv.x *= 1.15;
	float dist = length(uv);
	float inner_r = mix(0.95, 0.22, vignette);
	float outer_r = mix(1.45, 0.78, vignette);
	float vig = smoothstep(inner_r, outer_r, dist) * vignette;
	float alpha = clamp(max(darkness, vig) + darkness * vig * 0.35 + hit_flash * smoothstep(0.35, 1.25, dist) * 0.45, 0.0, 0.96);
	vec3 tint = mix(vec3(0.0, 0.0, 0.0), vec3(0.18, 0.01, 0.01), hit_flash * smoothstep(0.4, 1.3, dist));
	COLOR = vec4(tint, alpha);
}
"""
	_damage_shader_mat = ShaderMaterial.new()
	_damage_shader_mat.shader = sh
	_damage_overlay.material = _damage_shader_mat
	root.add_child(_damage_overlay)
	# Grading de salud baja (desaturar + oscurecer el mundo): antes se hacía
	# con environment.adjustment_*, pero alternar adjustment_enabled crea una
	# variante nueva del shader de escena en el renderer Compatibility y su
	# compilación perezosa era el congelón de ~0.8-1 s al recibir el primer
	# impacto o morir. Este ColorRect lee el framebuffer y reescribe cada
	# pixel: mismo efecto, cero variantes de shader de escena. Solo es visible
	# mientras la salud está baja, así el coste de la copia de pantalla no se
	# paga en estado sano.
	_grade_overlay = ColorRect.new()
	_grade_overlay.anchor_left = 0.0
	_grade_overlay.anchor_top = 0.0
	_grade_overlay.anchor_right = 1.0
	_grade_overlay.anchor_bottom = 1.0
	_grade_overlay.offset_left = 0
	_grade_overlay.offset_top = 0
	_grade_overlay.offset_right = 0
	_grade_overlay.offset_bottom = 0
	_grade_overlay.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_grade_overlay.visible = false
	var gsh := Shader.new()
	gsh.code = """shader_type canvas_item;
uniform sampler2D screen_tex : hint_screen_texture, filter_nearest;
uniform float sat : hint_range(0.0, 1.0) = 1.0;
uniform float bright : hint_range(0.0, 2.0) = 1.0;
void fragment() {
	vec3 c = textureLod(screen_tex, SCREEN_UV, 0.0).rgb;
	float lum = dot(c, vec3(0.299, 0.587, 0.114));
	COLOR = vec4(mix(vec3(lum), c, sat) * bright, 1.0);
}
"""
	_grade_shader_mat = ShaderMaterial.new()
	_grade_shader_mat.shader = gsh
	_grade_overlay.material = _grade_shader_mat
	# Primer hijo de root: solo reescribe el 3D y lo dibujado antes del HUD —
	# los elementos de interfaz quedan sin gradear, igual que con
	# adjustment_* (que solo tocaba el render 3D).
	root.add_child(_grade_overlay)
	root.move_child(_grade_overlay, 0)

func _add_shadows_recursive(node: Node) -> void:
	if node is Label:
		var label := node as Label
		label.add_theme_color_override("font_shadow_color", Color(0.0, 0.0, 0.0, 0.9))
		label.add_theme_constant_override("shadow_offset_x", 1)
		label.add_theme_constant_override("shadow_offset_y", 1)
	for child in node.get_children():
		_add_shadows_recursive(child)

func _panel_style(fill: Color, border: Color, border_width: int) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = fill
	style.border_color = border
	style.set_border_width_all(border_width)
	style.set_corner_radius_all(2)
	style.content_margin_left = 10
	style.content_margin_right = 10
	style.content_margin_top = 8
	style.content_margin_bottom = 8
	return style

func _style_comms_button(button: Button, selected: bool, text_color: Color) -> void:
	button.flat = false
	button.add_theme_color_override("font_color", text_color)
	button.add_theme_color_override("font_hover_color", Color(1.0, 0.92, 0.62))
	button.add_theme_font_size_override("font_size", 11)
	var normal := _panel_style(Color(0.14, 0.16, 0.13, 0.88) if selected else Color(0.07, 0.09, 0.075, 0.88), Color(0.66, 0.58, 0.34, 0.9) if selected else Color(0.29, 0.35, 0.29, 0.75), 1)
	normal.set_corner_radius_all(5)
	normal.content_margin_left = 8
	normal.content_margin_right = 8
	normal.content_margin_top = 4
	normal.content_margin_bottom = 4
	button.add_theme_stylebox_override("normal", normal)
	var hover := normal.duplicate() as StyleBoxFlat
	hover.bg_color = Color(0.20, 0.22, 0.16, 0.98)
	hover.border_color = Color(0.77, 0.70, 0.44, 1.0)
	button.add_theme_stylebox_override("hover", hover)
	var pressed := normal.duplicate() as StyleBoxFlat
	pressed.bg_color = Color(0.22, 0.23, 0.16, 1.0)
	button.add_theme_stylebox_override("pressed", pressed)

func _update_slot_buttons() -> void:
	pass

func _handle_slot_key_input() -> void:
	pass

func _input(event: InputEvent) -> void:
	pass

func handle_slot_click(mouse_pos: Vector2, button_index: int) -> void:
	if not inventory_visible or inventory_grid == null:
		return
	if _context_menu != null:
		_close_context_menu()
		return
	var display_items: Array = _get_filtered_sorted_items()
	for i in range(inventory_grid.get_child_count()):
		var slot = inventory_grid.get_child(i)
		if slot is PanelContainer:
			var rect = slot.get_global_rect()
			if rect.has_point(mouse_pos):
				if button_index == MOUSE_BUTTON_MIDDLE:
					# Drag & drop: pick up or swap
					if _drag_source_index < 0 and i >= display_items.size() and player.get_held_item() != null:
						player._store_held_item()
						_update_inventory()
						return
					if _drag_source_index < 0:
						if i < display_items.size() and display_items[i] != null:
							_drag_source_index = i
							selected_slot_index = i
							_update_inventory()
					else:
						var src_real := _get_real_inv_index(_drag_source_index)
						var dst_real := _get_real_inv_index(i)
						if src_real >= 0 and dst_real >= 0:
							var src_item = player.inventory.items[src_real]
							var dst_item = player.inventory.items[dst_real]
							# Same stackable: drop onto it grows the stack instead
							# of swapping the two slots.
							if src_item != dst_item and dst_item != null and src_item != null and dst_item.can_stack_with(src_item, true):
								player.inventory.combine_stack(src_item, dst_item)
							else:
								player.inventory.swap_items(src_real, dst_real)
						elif src_real >= 0 and i >= display_items.size():
							# Move to empty slot (no-op since filtered view doesn't have empty slots)
							pass
						_drag_source_index = -1
						selected_slot_index = -1
						_update_inventory()
					return
				if i < display_items.size() and display_items[i] != null:
					if button_index == MOUSE_BUTTON_LEFT:
						_show_context_menu(i, rect)
					elif button_index == MOUSE_BUTTON_RIGHT:
						selected_slot_index = i
						_on_drop_pressed()
				return

func is_click_on_slot(mouse_pos: Vector2) -> bool:
	if not inventory_visible or inventory_grid == null:
		return false
	for i in range(inventory_grid.get_child_count()):
		var slot = inventory_grid.get_child(i)
		if slot is PanelContainer:
			if slot.get_global_rect().has_point(mouse_pos):
				return true
	return false

func _show_context_menu(slot_index: int, slot_rect: Rect2) -> void:
	_close_context_menu()
	selected_slot_index = slot_index
	_context_menu_slot_index = slot_index
	_context_menu_has_drink = false
	_context_menu_has_eat = false
	_context_menu_has_light = false
	_context_menu_has_cut = false
	_context_menu_has_back = false
	_context_menu = PanelContainer.new()
	_context_menu.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_context_menu.add_theme_stylebox_override("panel", _panel_style(Color(0.04, 0.05, 0.04, 0.96), Color(0.72, 0.74, 0.40, 0.95), 2))
	var vbox := VBoxContainer.new()
	vbox.add_theme_constant_override("separation", 4)
	vbox.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_context_menu.add_child(vbox)
	var display_items: Array = _get_filtered_sorted_items()
	var held_item_for_menu = player.get_held_item() if player.has_method("get_held_item") else null
	var item = held_item_for_menu if slot_index == display_items.size() and held_item_for_menu != null else (display_items[slot_index] if slot_index < display_items.size() else null)
	if item == null:
		return
	var name_label := Label.new()
	name_label.text = item.item_name
	name_label.add_theme_font_size_override("font_size", 14)
	name_label.add_theme_color_override("font_color", Color(0.90, 0.88, 0.72))
	name_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(name_label)
	var use_btn := Button.new()
	use_btn.text = GameLang.t("Usar", "Use")
	use_btn.add_theme_font_size_override("font_size", 14)
	use_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(use_btn)
	var interactive_btn := Button.new()
	interactive_btn.visible = false
	var item_is_held: bool = player.get_held_item() == item
	interactive_btn.text = GameLang.t("Guardar en inventario", "Store in inventory") if item_is_held else GameLang.t("Usar", "Use")
	interactive_btn.add_theme_font_size_override("font_size", 14)
	interactive_btn.custom_minimum_size = Vector2(220, 30)
	interactive_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(interactive_btn)
	# Add Beber button for water items
	if str(item.item_type) == "water":
		var drink_btn := Button.new()
		drink_btn.text = GameLang.t("Beber", "Drink")
		drink_btn.add_theme_font_size_override("font_size", 14)
		drink_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(drink_btn)
		_context_menu_has_drink = true
	# Add Comer button for food items
	if str(item.item_type) == "food":
		var eat_btn := Button.new()
		eat_btn.text = GameLang.t("Comer", "Eat")
		eat_btn.add_theme_font_size_override("font_size", 14)
		eat_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(eat_btn)
		_context_menu_has_eat = true
	# Add Encender button for torch when matches or 2 palos are available (only if not already lit)
	if str(item.item_type) == "tool_torch":
		var torch_already_lit: bool = item.has_meta("torch_lit") and bool(item.get_meta("torch_lit", false))
		if not torch_already_lit:
			var has_matches: bool = player.inventory.has_item_name("Cerillas")
			var has_sticks: bool = player.inventory.has_item_name("Palo", 2)
			if has_matches or has_sticks:
				var light_btn := Button.new()
				if has_matches:
					light_btn.text = GameLang.t("Encender con cerillas", "Light with matches")
				else:
					light_btn.text = GameLang.t("Encender con 2 palos (8s)", "Light with 2 sticks (8s)")
				light_btn.add_theme_font_size_override("font_size", 14)
				light_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
				vbox.add_child(light_btn)
				_context_menu_has_light = true
	# Add Cortar en trapos button only when a rag recipe actually exists for
	# this garment — otherwise the option shows but silently does nothing.
	var has_rag_recipe := false
	if str(item.item_type) == "clothing" and not CraftingSystemScript.is_rag_exempt(str(item.item_name)):
		for recipe in CraftingSystemScript.get_recipes_for_item(str(item.item_name), "clothing"):
			if recipe["inputs"].has(str(item.item_name)) and recipe["output"]["name"] == "Trapos":
				has_rag_recipe = true
				break
	if has_rag_recipe:
		var has_knife := false
		for _inv_i in player.inventory.items:
			if str(_inv_i.item_name) in ["Cuchillo", "Cuchillo de piedra", "Cuchillo de hueso", "Piedra afilada", "Hacha", "Hacha de piedra"]:
				has_knife = true
				break
		if has_knife:
			var cut_btn := Button.new()
			cut_btn.text = GameLang.t("Cortar en trapos", "Cut into rags")
			cut_btn.add_theme_font_size_override("font_size", 14)
			cut_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
			vbox.add_child(cut_btn)
			_context_menu_has_cut = true
	var can_hang := false
	if player.has_method("can_store_item_on_back"):
		can_hang = player.can_store_item_on_back(item)
	elif player.has_method("can_store_held_on_back"):
		can_hang = player.get_held_item() == item and player.can_store_held_on_back()
	if can_hang:
		var back_btn := Button.new()
		back_btn.text = GameLang.t("Guardar en espalda", "Store on back")
		back_btn.add_theme_font_size_override("font_size", 14)
		back_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
		vbox.add_child(back_btn)
		_context_menu_has_back = true
	var drop_btn := Button.new()
	drop_btn.text = GameLang.t("Soltar", "Drop")
	drop_btn.add_theme_font_size_override("font_size", 14)
	drop_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(drop_btn)
	var store_btn := Button.new()
	store_btn.text = GameLang.t("Guardar en inventario", "Store in inventory")
	store_btn.visible = false
	store_btn.custom_minimum_size = Vector2(220, 30)
	store_btn.add_theme_font_size_override("font_size", 14)
	store_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
	vbox.add_child(store_btn)
	# Add combine button if there are recipes available for this item.
	# Inventory recipes use inventory items only; ground crafting is done
	# through the [K] ground craft panel.
	var item_name := str(item.item_name)
	var item_type := str(item.item_type)
	var recipes := CraftingSystemScript.get_recipes_for_item(item_name, item_type)
	_context_menu_recipes = []
	for recipe in recipes:
		if CraftingSystemScript._can_craft(recipe, player.inventory.items):
			var recipe_label = CraftingSystemScript.get_recipe_label(recipe)
			var combine_btn := Button.new()
			combine_btn.text = GameLang.t("Combinar: %s", "Combine: %s") % recipe_label
			combine_btn.add_theme_font_size_override("font_size", 13)
			combine_btn.mouse_filter = Control.MOUSE_FILTER_IGNORE
			combine_btn.custom_minimum_size = Vector2(220, 30)
			vbox.add_child(combine_btn)
			_context_menu_recipes.append(recipe)
	_context_menu.position = Vector2(slot_rect.position.x + slot_rect.size.x + 6, slot_rect.position.y)
	_context_menu.z_index = 100
	root.add_child(_context_menu)
	_update_inventory()

func _close_context_menu() -> void:
	if _context_menu != null:
		_context_menu.queue_free()
		_context_menu = null
	_context_menu_slot_index = -1

func handle_context_menu_click(mouse_pos: Vector2, button_index: int) -> bool:
	if _context_menu == null:
		return false
	var rect = _context_menu.get_global_rect()
	if rect.has_point(mouse_pos):
		var vbox = _context_menu.get_child(0)
		# child 0 = name label, child 1 = use_btn
		# Dynamic indices based on which optional buttons exist
		var idx := 2
		var drink_index := -1
		var eat_index := -1
		var interactive_index := 2
		var back_index := -1
		idx = 3
		var light_index := -1
		if _context_menu_has_drink:
			drink_index = idx
			idx += 1
		if _context_menu_has_eat:
			eat_index = idx
			idx += 1
		if _context_menu_has_light:
			light_index = idx
			idx += 1
		var cut_index := -1
		if _context_menu_has_cut:
			cut_index = idx
			idx += 1
		if _context_menu_has_back:
			back_index = idx
			idx += 1
		var drop_index := idx
		idx += 1
		var store_index := idx
		idx += 1
		var combine_start := idx
		if button_index == MOUSE_BUTTON_LEFT:
			var use_btn = vbox.get_child(1)
			if use_btn is Button and use_btn.get_global_rect().has_point(mouse_pos):
				_on_use_pressed()
				return true
			var interactive_btn = vbox.get_child(interactive_index)
			if interactive_btn is Button and interactive_btn.get_global_rect().has_point(mouse_pos):
				var contextual_idx := _get_real_inv_index(_context_menu_slot_index)
				var contextual_item = player.inventory.items[contextual_idx] if contextual_idx >= 0 else null
				if player.get_held_item() == contextual_item:
					_on_store_pressed()
				else:
					_on_use_pressed()
				return true
			if drink_index >= 0:
				var drink_btn = vbox.get_child(drink_index)
				if drink_btn is Button and drink_btn.get_global_rect().has_point(mouse_pos):
					_on_drink_pressed()
					return true
			if eat_index >= 0:
				var eat_btn = vbox.get_child(eat_index)
				if eat_btn is Button and eat_btn.get_global_rect().has_point(mouse_pos):
					_on_eat_pressed()
					return true
			if light_index >= 0:
				var light_btn = vbox.get_child(light_index)
				if light_btn is Button and light_btn.get_global_rect().has_point(mouse_pos):
					_on_light_torch_pressed()
					return true
			if cut_index >= 0:
				var cut_btn = vbox.get_child(cut_index)
				if cut_btn is Button and cut_btn.get_global_rect().has_point(mouse_pos):
					_on_cut_clothing_pressed()
					return true
			if back_index >= 0:
				var back_btn = vbox.get_child(back_index)
				if back_btn is Button and back_btn.get_global_rect().has_point(mouse_pos):
					_on_store_back_pressed()
					return true
			var drop_btn = vbox.get_child(drop_index)
			if drop_btn is Button and drop_btn.get_global_rect().has_point(mouse_pos):
				_on_drop_pressed()
				return true
			var store_btn = vbox.get_child(store_index)
			if store_btn is Button and store_btn.get_global_rect().has_point(mouse_pos):
				_on_store_pressed()
				return true
			# Check combine buttons
			for i in range(combine_start, vbox.get_child_count()):
				var btn = vbox.get_child(i)
				if btn is Button and btn.get_global_rect().has_point(mouse_pos):
					var recipe_index := i - combine_start
					if recipe_index < _context_menu_recipes.size():
						_on_combine_pressed(_context_menu_recipes[recipe_index])
						return true
		return true
	_close_context_menu()
	return false

func _on_combine_pressed(recipe: Dictionary) -> void:
	if player == null or player.inventory == null:
		return
	# Close inventory immediately so the crafting animation is visible
	selected_slot_index = -1
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()
	if player.has_method("craft_recipe"):
		player.craft_recipe(recipe)

func _get_real_inv_index(display_index: int) -> int:
	if display_index < 0:
		return -1
	var display_items: Array = _get_filtered_sorted_items()
	if display_index >= display_items.size():
		return -1
	var target_item = display_items[display_index]
	for i in range(player.inventory.items.size()):
		if player.inventory.items[i] == target_item:
			return i
	return -1

func _on_cut_clothing_pressed() -> void:
	if player == null or player.inventory == null:
		return
	var real_idx := _get_real_inv_index(_context_menu_slot_index)
	if real_idx < 0 or real_idx >= player.inventory.items.size():
		return
	var item = player.inventory.items[real_idx]
	var item_name := str(item.item_name)
	# Find the cut recipe for this clothing item
	var recipes := CraftingSystemScript.get_recipes_for_item(item_name, str(item.item_type))
	for recipe in recipes:
		if recipe["inputs"].has(item_name) and recipe["output"]["name"] == "Trapos":
			selected_slot_index = -1
			_close_context_menu()
			if inventory_visible:
				toggle_inventory()
			if player.has_method("craft_recipe"):
				player.craft_recipe(recipe)
			return

func _on_eat_pressed() -> void:
	var real_idx := _get_real_inv_index(selected_slot_index)
	if real_idx < 0 or real_idx >= player.inventory.items.size():
		return
	var item = player.inventory.items[real_idx]
	if str(item.item_type) != "food":
		return
	# Close inventory so animation is visible
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()
	# Put food in hand and eat immediately
	var was_in_hand: bool = player.held_index == real_idx and player.hands != null and player.hands.has_item_in_hands()
	player._use_inventory_index(real_idx)
	if not was_in_hand and player.held_index == real_idx and player.has_method("_eat_held_item"):
		player._eat_held_item()
	selected_slot_index = -1

func _on_light_torch_pressed() -> void:
	var real_idx := _get_real_inv_index(selected_slot_index)
	if real_idx < 0 or real_idx >= player.inventory.items.size():
		return
	player._select_held_item(real_idx)
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()
	player._toggle_flashlight()
	selected_slot_index = -1

func _on_use_pressed() -> void:
	var real_idx := _get_real_inv_index(selected_slot_index)
	if real_idx < 0 or real_idx >= player.inventory.items.size():
		return
	var item = player.inventory.items[real_idx]
	var itype := str(item.item_type)
	# Clothing and backpacks equip directly in one step; other items go to hand first.
	if itype == "clothing":
		var _inv_color: Color = item.get_meta("clothing_color", Color(0, 0, 0, 0))
		player.equip_clothing(str(item.item_name), _inv_color, item)
	elif itype == "backpack":
		player.equip_backpack(str(item.item_name))
		player.notice.emit(GameLang.t("Te equipas %s. Puedes cargar mas.", "You equip %s. You can carry more.") % item.item_name)
	else:
		player._select_held_item(real_idx)
	selected_slot_index = -1
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()

func _on_interactive_pressed() -> void:
	var real_idx := _get_real_inv_index(selected_slot_index)
	if real_idx < 0 or real_idx >= player.inventory.items.size():
		return
	player._select_held_item(real_idx)
	player.notice.emit(GameLang.t("Tienes %s en la mano.", "You are holding %s.") % player.inventory.items[real_idx].item_name)
	selected_slot_index = -1
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()

func _on_store_back_pressed() -> void:
	var real_idx := _get_real_inv_index(_context_menu_slot_index)
	if real_idx >= 0 and player.get_held_item() != player.inventory.items[real_idx]:
		player._select_held_item(real_idx)
	if player.has_method("store_held_on_back"):
		player.store_held_on_back()
	selected_slot_index = -1
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()

func _on_drop_pressed() -> void:
	var real_idx := _get_real_inv_index(selected_slot_index)
	if real_idx < 0 or real_idx >= player.inventory.items.size():
		return
	player.drop_inventory_item(real_idx)
	selected_slot_index = -1
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()

func _on_drink_pressed() -> void:
	var real_idx := _get_real_inv_index(selected_slot_index)
	if real_idx < 0 or real_idx >= player.inventory.items.size():
		return
	var item = player.inventory.items[real_idx]
	if str(item.item_type) != "water":
		return
	if player._uses_sailing_consumption_pose():
		player._consume_aboard(item)
	else:
		player._select_held_item(real_idx)
		player._drink_held_item()
	selected_slot_index = -1
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()

func _on_store_pressed() -> void:
	if player.has_method("_store_held_item"):
		player._store_held_item()
	selected_slot_index = -1
	_close_context_menu()
	if inventory_visible:
		toggle_inventory()

func set_crosshair_rifle(active: bool) -> void:
	_crosshair_rifle_mode = active
	_update_equipment_labels()
	if crosshair_dot == null or crosshair_ring_h == null or crosshair_ring_v == null:
		return
	crosshair_dot.visible = (not active) or _crosshair_bow_aim_mode
	# Modo rifle / arco apuntando: 4 segmentos dinamicos
	crosshair_ring_h.visible = false
	crosshair_ring_v.visible = false
	for seg in _xh_segs:
		seg.visible = active or _crosshair_bow_aim_mode
	for pin in _bow_drop_pins:
		pin.visible = _crosshair_bow_aim_mode

func set_crosshair_bow_aim(active: bool, show_drop_pins: bool = true) -> void:
	_crosshair_bow_aim_mode = active
	if crosshair_dot != null:
		crosshair_dot.visible = true if active else (not _crosshair_rifle_mode)
		crosshair_dot.offset_left = -2.5 if active else -2.0
		crosshair_dot.offset_top = -2.5 if active else -2.0
		crosshair_dot.offset_right = 2.5 if active else 2.0
		crosshair_dot.offset_bottom = 2.5 if active else 2.0
		crosshair_dot.color = Color(1.0, 0.90, 0.42, 0.98) if active else Color(0.96, 0.94, 0.84, 0.92)
	for seg in _xh_segs:
		seg.visible = active or _crosshair_rifle_mode
		seg.color = Color(0.98, 0.92, 0.68, 0.94) if active else Color(0.96, 0.94, 0.84, 0.9)
	for pin in _bow_drop_pins:
		pin.visible = active and show_drop_pins

func set_crosshair_spread(gap_px: float) -> void:
	# gap_px es la distancia del centro a cada segmento, en pixeles
	_xh_gap = maxf(3.0, gap_px)
	_layout_crosshair_segments()

func _layout_crosshair_segments() -> void:
	if _xh_segs.size() < 4:
		return
	var seg_len := 11.0
	var thick := 2.0
	var g := _xh_gap
	# top
	_xh_segs[0].offset_left = -thick * 0.5
	_xh_segs[0].offset_right = thick * 0.5
	_xh_segs[0].offset_top = -g - seg_len
	_xh_segs[0].offset_bottom = -g
	# bottom
	_xh_segs[1].offset_left = -thick * 0.5
	_xh_segs[1].offset_right = thick * 0.5
	_xh_segs[1].offset_top = g
	_xh_segs[1].offset_bottom = g + seg_len
	# left
	_xh_segs[2].offset_left = -g - seg_len
	_xh_segs[2].offset_right = -g
	_xh_segs[2].offset_top = -thick * 0.5
	_xh_segs[2].offset_bottom = thick * 0.5
	# right
	_xh_segs[3].offset_left = g
	_xh_segs[3].offset_right = g + seg_len
	_xh_segs[3].offset_top = -thick * 0.5
	_xh_segs[3].offset_bottom = thick * 0.5

func show_hit_marker(lethal: bool) -> void:
	if _hit_marker_a == null or _hit_marker_b == null:
		return
	_hit_marker_timer = 0.22
	var col := Color(0.95, 0.15, 0.1, 0.95) if lethal else Color(0.92, 0.9, 0.82, 0.75)
	_hit_marker_a.color = col
	_hit_marker_b.color = col
	_hit_marker_a.visible = true
	_hit_marker_b.visible = true
	pass # print("DEBUG CROSSHAIR RIFLE: active=", active, " dot.visible=", crosshair_dot.visible, " h.visible=", crosshair_ring_h.visible, " v.visible=", crosshair_ring_v.visible, " h.pos=", crosshair_ring_h.position, " h.size=", crosshair_ring_h.size)
	_apply_aim_layout()
