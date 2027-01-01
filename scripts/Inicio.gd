extends Control

const CharacterFaces = preload("res://scripts/CharacterFaces.gd")
const NetworkManagerScript = preload("res://scripts/NetworkManager.gd")
const SaveIntegration = preload("res://scripts/InicioSaveIntegration.gd")
const GraphicsSettings = preload("res://scripts/GraphicsSettings.gd")
const GameLang = preload("res://scripts/GameLang.gd")

var _online_menu := false
var _play_requested := false
var _joining := false
var _session_ready := false
var _btn_play: Button = null
var _title_label: Label = null
var _started: bool = false
var _mode: String = ""  # "single", "host", "join"
var _net = null
var _ip_edit: LineEdit = null
var _btn_connect: Button = null
var _rejected := false
var _status_label: Label = null
var _discovery: PacketPeerUDP = null
var _discovered_ips: Array = []
var _scan_timer := 0.0
var _scan_index := 0
var _scan_probe: PacketPeerUDP = null
var _scanning := false
var _scan_subnet := "192.168.0"

# El servidor solo comunica el estado del personaje en el registro (reclaim o
# peticion de nombre): el menu revalida equipo/supervivencia/muerte
# reconectando cada pocos segundos mientras esta en reposo.
const SERVER_STATUS_INTERVAL := 30.0
# Una consulta pasiva que falla no debe esperar al intervalo completo: la red
# del contenedor tarda unos segundos en abrir la primera WSS, asi que reintenta
# rapido unas veces y luego vuelve a la cadencia normal.
const SERVER_STATUS_RETRY_DELAY := 4.0
const SERVER_STATUS_RETRY_MAX := 3
var _status_retry_pending := false
var _status_retries_left := SERVER_STATUS_RETRY_MAX
var _status_timer := 0.0
# El menu no mantiene sesion: cada consulta es una conexion transitoria que se
# cierra al recibir el estado — entre consultas no ocupa slot ni deja al
# personaje "vivo" en el mundo (queda aparcado offline, como al desconectar).
var _status_poll := false
var _closing_status := false
var _play_retry_used := false

var _char_index := 0
var _char_name_label: Label = null
var _char_title_label: Label = null
var _char_preview_anchor: Node3D = null
var _char_preview_cam: Camera3D = null
var _btn_preview_zoom: Button = null
var _btn_prev: Button = null
var _btn_next: Button = null
var _btn_enter: Button = null
var _name_panel: PanelContainer = null
var _options_panel: PanelContainer = null
var _btn_options: Button = null
var _menu_panel: PanelContainer = null
var _char_panel_node: PanelContainer = null
var _name_edit: LineEdit = null
var _name_request_pending := false
# El servidor reivindico un personaje vivo: el selector queda bloqueado sobre
# la tarjeta saved_server hasta entrar. Solo se libera en partida nueva o
# tras morir (cuando el servidor pide nombre).
var _mp_locked := false
# En un join las tarjetas guardadas (partida local y la del servidor) no son
# elegibles: un personaje nuevo nace de las tarjetas base — el reclaim fija
# saved_server por su cuenta. Se guarda la tarjeta previa para restaurarla
# si la conexion falla o se cancela.
var _prejoin_card_id := ""

# Los args de linea de comandos persisten durante todo el proceso. Este flag
# evita que volver al menu (p.ej. con Shift+Q) rearranque el juego solo.
static var _auto_launch_consumed := false

const REMY_PREVIEW_SCENE := "res://assets/characters/Remy.glb"
const PREVIEW_PORTRAIT_SIZE := Vector2i(336, 470)
const CharacterGrooming = preload("res://scripts/CharacterGrooming.gd")
var CHAR_CONFIGS := [
	{"id": "remy", "name": "Remy", "hair_style": "short", "top": Color(0.3, 0.4, 0.6), "bottom": Color(0.15, 0.12, 0.1), "shoes": Color(0.6, 0.5, 0.2), "hair": Color(0.35, 0.22, 0.12), "skin": Color(0.85, 0.72, 0.58)},
	{"id": "laura", "name": "Luis", "hair_style": "long", "top": Color(0.6, 0.2, 0.3), "bottom": Color(0.1, 0.15, 0.25), "shoes": Color(0.2, 0.2, 0.22), "hair": Color(0.08, 0.06, 0.04), "skin": Color(0.78, 0.65, 0.52)},
	{"id": "marc", "name": "Marc", "hair_style": "medium", "top": Color(0.2, 0.5, 0.3), "bottom": Color(0.35, 0.3, 0.15), "shoes": Color(0.5, 0.25, 0.15), "hair": Color(0.75, 0.6, 0.3), "skin": Color(0.7, 0.58, 0.45)},
	{"id": "elena", "name": "Edu", "hair_style": "ponytail", "top": Color(0.5, 0.45, 0.2), "bottom": Color(0.2, 0.2, 0.5), "shoes": Color(0.35, 0.15, 0.1), "hair": Color(0.65, 0.25, 0.1), "skin": Color(0.82, 0.68, 0.55)},
	{"id": "soldado", "name": "Soldado", "hair_style": "buzz", "top": "camo", "bottom": "camo", "shoes": Color(0.15, 0.12, 0.08), "hair": Color(0.05, 0.04, 0.03), "skin": Color(0.75, 0.62, 0.48)},
	{"id": "dris", "name": "Dris", "hair_style": "crop", "top": Color(0.8, 0.7, 0.6), "bottom": Color(0.3, 0.3, 0.35), "shoes": Color(0.1, 0.1, 0.12), "hair": Color(0.02, 0.02, 0.02), "skin": Color(0.25, 0.18, 0.12)},
]

func _ready() -> void:
	# Dedicated server: skip UI entirely, load the world immediately
	var net_check = get_node_or_null("/root/NetworkManager")
	if net_check != null and net_check.is_dedicated_server:
		print("[SERVER] Build ", _build_version())
		get_tree().call_deferred("change_scene_to_file", "res://scenes/Main.tscn")
		return
	# Preferencias de video guardadas: pantalla/vsync/escala aplican al arrancar.
	GraphicsSettings.apply_window()
	GraphicsSettings.apply_render_scale(get_viewport())
	if GraphicsSettings.cloud_mode():
		Engine.max_fps = GraphicsSettings.cloud_fps()
	# Medicion opt-in de combate en el cliente exportado (las plantillas release
	# ignoran --script): el runner sustituye al menu y nunca toca las partidas.
	if OS.get_cmdline_user_args().has("--combat-profile"):
		get_tree().root.add_child.call_deferred(load("res://tools/debug/CombatProfileRunner.gd").new())
		return
	if OS.get_cmdline_user_args().has("--auto-single") or OS.get_cmdline_user_args().has("--cinematic"):
		SaveIntegration.maybe_insert_saved_character(self)
	var args := OS.get_cmdline_user_args()
	if not _auto_launch_consumed and args.has("--auto-single"):
		_auto_launch_consumed = true
		# Auto-start single player after a short delay so UI is ready
		get_tree().create_timer(1.0).timeout.connect(_on_single_player)
		return
	if not _auto_launch_consumed and args.has("--cinematic"):
		_auto_launch_consumed = true
		get_tree().create_timer(1.0).timeout.connect(_on_single_player)
		return
	if not _auto_launch_consumed and args.size() >= 2 and args[0] == "--client":
		_auto_launch_consumed = true
		var ip := args[1]
		_net = get_node("/root/NetworkManager")
		_net.connection_succeeded.connect(_on_net_connected)
		_net.connection_failed.connect(_on_net_failed)
		_net.auth_rejected.connect(_on_auth_rejected)
		_net.all_players_ready.connect(_on_net_ready)
		# Cliente de linea de comandos (debug): responde el nombre solo.
		var cli_name := "Jugador"
		var ni := args.find("--name")
		if ni >= 0 and ni + 1 < args.size():
			cli_name = args[ni + 1]
			_net.pending_player_name = cli_name
		_net.player_name_required.connect(func():
			_net.submit_player_name.rpc_id(1, cli_name))
		var pw := String(args[2]) if args.size() >= 3 else ""
		if _net.join_game(ip, pw):
			pass # print("[CLIENT] Conectando a %s..." % ip)
			_mode = "join"
		else:
			pass # print("[CLIENT] Error al conectar a %s" % ip)
		return
	# Forzar ventana al frente (necesario en macOS al lanzar desde terminal)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, true)
	DisplayServer.window_set_flag(DisplayServer.WINDOW_FLAG_ALWAYS_ON_TOP, false)

	var screen_w := get_viewport().get_visible_rect().size.x
	var screen_h := get_viewport().get_visible_rect().size.y

	# Background color (dark)
	var bg := ColorRect.new()
	bg.color = Color(0.03, 0.03, 0.05)
	bg.anchors_preset = Control.PRESET_FULL_RECT
	bg.anchor_right = 1.0
	bg.anchor_bottom = 1.0
	add_child(bg)

	# Wolf forest backdrop; keep title as crisp UI text.
	var tex_rect := TextureRect.new()
	var loaded := false
	if ResourceLoader.exists("res://assets/textures/inicio_lobos.png"):
		var tex = load("res://assets/textures/inicio_lobos.png")
		if tex is Texture2D:
			tex_rect.texture = tex as Texture2D
			loaded = true
	if not loaded:
		var abs_path := ProjectSettings.globalize_path("res://assets/textures/inicio_lobos.png")
		var img := Image.load_from_file(abs_path)
		if img != null:
			tex_rect.texture = ImageTexture.create_from_image(img)
			loaded = true
	if not loaded:
		var img2 := Image.new()
		var err := img2.load_png_from_buffer(FileAccess.get_file_as_bytes("res://assets/textures/inicio_lobos.png"))
		if err == OK:
			tex_rect.texture = ImageTexture.create_from_image(img2)
			loaded = true
	tex_rect.expand_mode = TextureRect.EXPAND_FIT_WIDTH_PROPORTIONAL
	tex_rect.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	tex_rect.anchors_preset = Control.PRESET_FULL_RECT
	tex_rect.anchor_right = 1.0
	tex_rect.anchor_bottom = 1.0
	add_child(tex_rect)

	# --- Version stamp: commit hash de la build (abajo a la derecha) ---
	var ver := Label.new()
	ver.text = "v" + _build_version()
	ver.add_theme_color_override("font_color", Color(1.0, 1.0, 1.0, 0.75))
	ver.add_theme_color_override("font_shadow_color", Color(0, 0, 0, 0.8))
	ver.add_theme_constant_override("shadow_offset_x", 1)
	ver.add_theme_constant_override("shadow_offset_y", 1)
	ver.add_theme_font_size_override("font_size", 13)
	ver.anchors_preset = Control.PRESET_BOTTOM_RIGHT
	ver.anchor_left = 1.0
	ver.anchor_top = 1.0
	ver.offset_left = -140.0
	ver.offset_top = -32.0
	ver.offset_right = -14.0
	ver.offset_bottom = -10.0
	ver.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	ver.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(ver)

	# A quiet, full-screen vignette keeps the landscape and title visible.
	var shade := ColorRect.new()
	shade.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	shade.mouse_filter = Control.MOUSE_FILTER_IGNORE
	var shade_material := ShaderMaterial.new()
	var shade_shader := Shader.new()
	shade_shader.code = """shader_type canvas_item;
void fragment(){
 float bottom=smoothstep(.20,1.0,UV.y);
 float sides=pow(abs(UV.x-.5)*2.0,1.5);
 COLOR=vec4(.018,.026,.024,clamp(bottom*.24+sides*.06,0.0,.35));
}"""
	shade_material.shader = shade_shader
	shade.material = shade_material
	add_child(shade)
	move_child(shade, ver.get_index())
	var title := Label.new()
	title.text = "LAST DAY"
	title.position = Vector2(screen_w*.07,screen_h*.045)
	title.add_theme_font_size_override("font_size",70)
	title.add_theme_color_override("font_color",Color(.87,.9,.89))
	title.add_theme_color_override("font_shadow_color",Color(0,0,0,.65))
	title.add_theme_constant_override("shadow_offset_y",3)
	title.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(title)
	_title_label = title

	_menu_panel = PanelContainer.new()
	_menu_panel.custom_minimum_size = Vector2(360,0)
	_menu_panel.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	add_child(_menu_panel)
	var actions := VBoxContainer.new()
	actions.add_theme_constant_override("separation",18)
	_menu_panel.add_child(actions)
	_btn_play = Button.new()
	_btn_play.text = GameLang.t("JUGAR   →", "PLAY   →")
	_btn_play.custom_minimum_size = Vector2(360,64)
	_btn_play.add_theme_font_size_override("font_size",23)
	_btn_play.add_theme_color_override("font_color",Color(.90,.93,.92))
	_btn_play.add_theme_color_override("font_hover_color",Color(1,1,1))
	_btn_play.add_theme_stylebox_override("normal",_menu_button_style(Color(.07,.12,.17,.85)))
	_btn_play.add_theme_stylebox_override("hover",_menu_button_style(Color(.12,.19,.25,.9)))
	_btn_play.add_theme_stylebox_override("pressed",_menu_button_style(Color(.05,.09,.13,.9)))
	_btn_play.add_theme_stylebox_override("focus",_menu_button_style(Color(0,0,0,0),Color(.95,.95,.82)))
	_btn_play.pressed.connect(_on_play)
	actions.add_child(_btn_play)
	_status_label = _menu_label(actions,GameLang.t("Conectando al servidor…", "Connecting to server…"),14,Color(.74,.79,.72))
	_status_label.custom_minimum_size = Vector2(360,40)
	_status_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART

	_char_panel_node = PanelContainer.new()
	_char_panel_node.custom_minimum_size = Vector2(440,0)
	_char_panel_node.add_theme_stylebox_override("panel",StyleBoxEmpty.new())
	add_child(_char_panel_node)
	var character := VBoxContainer.new()
	character.add_theme_constant_override("separation",4)
	_char_panel_node.add_child(character)
	_char_title_label = _menu_label(character,GameLang.t("ELIGE TU SUPERVIVIENTE", "CHOOSE YOUR SURVIVOR"),13,Color(.72,.77,.67))
	_char_title_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	_char_name_label = _menu_label(character,"",32,Color(.94,.94,.87))
	_char_name_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	# Keep the full-resolution render until the card is drawn. Supersampling
	# inside a small SubViewport still handed the UI a 440x360 texture.
	var portrait := TextureRect.new()
	portrait.custom_minimum_size.y = PREVIEW_PORTRAIT_SIZE.y
	portrait.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	portrait.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	portrait.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	portrait.mouse_filter = Control.MOUSE_FILTER_STOP
	portrait.mouse_default_cursor_shape = Control.CURSOR_DRAG
	portrait.gui_input.connect(func(event: InputEvent):
		if event is InputEventMouseMotion and event.button_mask & MOUSE_BUTTON_MASK_LEFT:
			for model in _char_preview_anchor.get_children():
				if model is Node3D: model.rotate_y(event.relative.x*.008))
	character.add_child(portrait)
	var viewport := SubViewport.new()
	viewport.size = PREVIEW_PORTRAIT_SIZE * 2
	viewport.transparent_bg = true
	viewport.msaa_3d = Viewport.MSAA_4X
	portrait.add_child(viewport)
	portrait.texture = viewport.get_texture()
	var light := DirectionalLight3D.new()
	light.light_color = Color(1,.92,.80)
	light.light_energy = 1.35
	viewport.add_child(light)
	light.look_at_from_position(Vector3(2,3,3),Vector3.ZERO)
	var fill := DirectionalLight3D.new()
	fill.light_color = Color(.68,.79,1)
	fill.light_energy = .65
	viewport.add_child(fill)
	fill.look_at_from_position(Vector3(-2,1,2),Vector3.ZERO)
	# Rear studio lights keep dark fur readable against the forest backdrop
	# while the garment retains its actual color and material.
	for side in [-1, 1]:
		var rim := DirectionalLight3D.new()
		rim.light_color = Color(.90,.94,1)
		rim.light_energy = 1.1
		rim.light_specular = 0.0
		viewport.add_child(rim)
		rim.look_at_from_position(Vector3(side * 2,2,-3),Vector3.ZERO)
	_char_preview_cam = Camera3D.new()
	_char_preview_cam.fov = 42
	var studio := Environment.new()
	studio.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	studio.ambient_light_color = Color(.90,.94,1)
	studio.ambient_light_energy = .38
	_char_preview_cam.environment = studio
	viewport.add_child(_char_preview_cam)
	_char_preview_anchor = Node3D.new()
	viewport.add_child(_char_preview_anchor)
	var nav := HBoxContainer.new()
	nav.alignment = BoxContainer.ALIGNMENT_CENTER
	nav.add_theme_constant_override("separation",18)
	character.add_child(nav)
	for direction in [-1,1]:
		var button := Button.new()
		button.text = "←" if direction<0 else "→"
		button.custom_minimum_size = Vector2(56,40)
		button.add_theme_font_size_override("font_size",22)
		button.add_theme_stylebox_override("normal",_menu_button_style(Color(.07,.10,.09,.6),Color(.46,.52,.43,.6)))
		button.add_theme_stylebox_override("hover",_menu_button_style(Color(.27,.33,.23,.85)))
		if direction<0:
			_btn_prev=button
			button.pressed.connect(_on_char_prev)
		else:
			_btn_next=button
			button.pressed.connect(_on_char_next)
		nav.add_child(button)
	_btn_preview_zoom = Button.new()
	_btn_preview_zoom.toggle_mode = true
	_btn_preview_zoom.add_theme_stylebox_override("normal",_menu_button_style(Color(.07,.10,.09,.6),Color(.46,.52,.43,.6)))
	_btn_preview_zoom.add_theme_stylebox_override("pressed",_menu_button_style(Color(.18,.24,.18,.85),Color(.46,.52,.43,.6)))
	_btn_preview_zoom.add_theme_stylebox_override("hover",_menu_button_style(Color(.27,.33,.23,.85)))
	_btn_preview_zoom.toggled.connect(_frame_preview)
	nav.add_child(_btn_preview_zoom)
	nav.move_child(_btn_preview_zoom, 1)
	_frame_preview(false)
	_update_char_view()
	var win := get_window()
	if win != null and not win.size_changed.is_connected(_relayout_menu):
		win.size_changed.connect(_relayout_menu)
	_char_panel_node.minimum_size_changed.connect(_relayout_menu)
	_build_options_button()
	_build_options_panel()
	_relayout_menu()
	call_deferred("_relayout_menu")
	_online_menu = true
	call_deferred("_connect_menu_server")

func _menu_label(parent: Node, text: String, font_size: int, color: Color) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size",font_size)
	label.add_theme_color_override("font_color",color)
	parent.add_child(label)
	return label

func _menu_button_style(color: Color, border := Color(0,0,0,0)) -> StyleBoxFlat:
	var style := StyleBoxFlat.new()
	style.bg_color = color
	style.border_color = border
	style.set_border_width_all(1)
	style.set_corner_radius_all(3)
	style.content_margin_left=16
	style.content_margin_right=16
	style.content_margin_top=8
	style.content_margin_bottom=8
	return style

# Engranaje pequeño de opciones de rendimiento: esquina inferior
# izquierda; el panel se posiciona encima en _relayout_menu.
func _options_tooltip() -> String:
	if GraphicsSettings.cloud_mode():
		return GameLang.t("Idioma y créditos", "Language and credits")
	return GameLang.t("Opciones de rendimiento", "Performance options")

func _build_options_button() -> void:
	var gear := Button.new()
	gear.text = "⚙"
	gear.tooltip_text = _options_tooltip()
	gear.custom_minimum_size = Vector2(34, 30)
	gear.add_theme_font_size_override("font_size", 17)
	gear.add_theme_color_override("font_color", Color(.82,.85,.83))
	gear.add_theme_stylebox_override("normal", _menu_button_style(Color(.07,.12,.17,.7)))
	gear.add_theme_stylebox_override("hover", _menu_button_style(Color(.16,.24,.30,.85)))
	gear.add_theme_stylebox_override("pressed", _menu_button_style(Color(.05,.09,.13,.9)))
	gear.anchors_preset = Control.PRESET_BOTTOM_LEFT
	gear.anchor_top = 1.0
	gear.anchor_bottom = 1.0
	gear.offset_left = 14.0
	gear.offset_right = 48.0
	gear.offset_top = -44.0
	gear.offset_bottom = -14.0
	gear.pressed.connect(func():
		if _options_panel != null:
			_options_panel.visible = not _options_panel.visible)
	add_child(gear)
	_btn_options = gear

# Panel de opciones de rendimiento: se abre encima del engranaje de la
# esquina inferior izquierda. Pantalla/resolucion/escala/vsync aplican al
# instante; sombras y detalles se leen al entrar en partida.
func _build_options_panel() -> void:
	_options_panel = PanelContainer.new()
	_options_panel.visible = false
	_options_panel.custom_minimum_size = Vector2(292, 0)
	var bg := StyleBoxFlat.new()
	bg.bg_color = Color(0.08, 0.08, 0.12, 0.92)
	bg.border_width_left = 2
	bg.border_width_right = 2
	bg.border_width_top = 2
	bg.border_width_bottom = 2
	bg.border_color = Color(0.2, 0.2, 0.3, 0.8)
	bg.corner_radius_top_left = 12
	bg.corner_radius_top_right = 12
	bg.corner_radius_bottom_left = 12
	bg.corner_radius_bottom_right = 12
	bg.content_margin_left = 18
	bg.content_margin_right = 18
	bg.content_margin_top = 14
	bg.content_margin_bottom = 14
	_options_panel.add_theme_stylebox_override("panel", bg)
	add_child(_options_panel)

	var box := VBoxContainer.new()
	box.add_theme_constant_override("separation", 10)
	_options_panel.add_child(box)

	var title := Label.new()
	title.text = GameLang.t("IDIOMA", "LANGUAGE") if GraphicsSettings.cloud_mode() else GameLang.t("RENDIMIENTO", "PERFORMANCE")
	title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	title.add_theme_font_size_override("font_size", 16)
	title.add_theme_color_override("font_color", Color(0.9, 0.85, 0.5))
	box.add_child(title)

	if not GraphicsSettings.cloud_mode():
		_add_performance_options(box)
	_add_language_option(box)
	var credits := Button.new()
	credits.text = GameLang.t("Modelos 3D y texturas", "3D models and textures")
	credits.pressed.connect(_show_asset_credits)
	box.add_child(credits)

func _show_asset_credits() -> void:
	# Keep attribution available offline without loading models into the menu.
	var dialog := AcceptDialog.new()
	dialog.title = GameLang.t("Créditos de modelos 3D y texturas", "3D model and texture credits")
	dialog.ok_button_text = GameLang.t("Cerrar", "Close")
	var details := RichTextLabel.new()
	details.bbcode_enabled = true
	details.selection_enabled = true
	var credits: Resource = load("res://assets/models/credits.tres")
	details.text = "\n\n".join([
		credits.get_meta("text"),
		"[b]CC BY 4.0[/b]   https://creativecommons.org/licenses/by/4.0/",
		GameLang.t("Adaptaciones: escala, asientos, mandos y piezas móviles. Apache y Humvee: cañones articulados.\nJeep: malla simplificada y cristal del parabrisas añadido.",
			"Adaptations: scale, seats, controls and moving parts. Apache and Humvee: articulated guns.\nJeep: simplified mesh and added windscreen glass."),
		GameLang.t("Vega: cabina ampliada, segunda fila y cristales. Senda: techo elevado, pintura, corredera, asiento trasero, cama y cocina del Aurora adaptada.",
			"Vega: extended cab, second row and glass. Senda: raised roof, paint, sliding door, rear seat, berth and refitted Aurora galley."),
		GameLang.t("Gelliswick: casco reparado, nueva línea de flotación, cubiertas y puente funcional. Muebles, instrumentos, maquinaria y cañas: escala, montaje, simplificación y atlas de texturas.",
			"Gelliswick: repaired hull, new waterline, walkable decks and working bridge. Furniture, instruments, machinery and rods: resized, fitted and simplified meshes with texture atlases."),
		GameLang.t("Cessna: escala, pintura, cabina, flotadores, tren retráctil, hélice, mandos y superficies de vuelo articuladas.",
			"Cessna: scale, livery, cabin, floats, retractable gear, animated propeller, yokes and flight surfaces."),
		GameLang.t("Edificios: escala, recortes, simplificación, accesos, cristales, cubiertas e interiores.",
			"Buildings: resized and simplified meshes, cut openings, glazing, roof and interior refits."),
		GameLang.t("Señales, herramientas y suministros: piezas adaptadas, texturas reducidas y puntos de agarre ajustados.",
			"Signs, tools and supplies: adapted parts, reduced textures and fitted grip points."),
		GameLang.t("Vallas, tocones y troncos: tramos ajustados al terreno, escaneos simplificados y reorientados.",
			"Fences, stumps and logs: sections fitted to the terrain, scans simplified and reoriented."),
		GameLang.t("La Veta y Lince: vías, maquinaria, pórticos y luces adaptados al terreno. Cuevas: roca y vegetación adaptadas, texturas combinadas y leña separada del hogar.",
			"La Veta and Lince: refitted track, machinery, gates and lighting. Caves: fitted rock and plants, repacked textures and separated firewood from the stone ring."),
		GameLang.t("Ropa civil: prendas separadas y ajustadas al cuerpo y al esqueleto del personaje.",
			"Civilian clothing: separated garments fitted and weighted to the character rig."),
		credits.get_meta("cc0"),
	])
	dialog.add_child(details)
	add_child(dialog)
	dialog.confirmed.connect(dialog.queue_free)
	dialog.canceled.connect(dialog.queue_free)
	dialog.popup_centered_clamped(Vector2i(880,520))

func _add_performance_options(box: VBoxContainer) -> void:
	var screen_options := OptionButton.new()
	for label in GameLang.opt_list("screen"):
		screen_options.add_item(label)
	screen_options.select(1 if GraphicsSettings.fullscreen() else 0)
	screen_options.tooltip_text = GameLang.t("Ventana o pantalla completa. Aplica al instante.", "Window or fullscreen. Applies instantly.")
	box.add_child(screen_options)

	# Solo se ofrecen las resoluciones que caben en esta pantalla — cada
	# entrada del desplegable guarda su indice real en RESOLUTIONS.
	var res_options := OptionButton.new()
	var supported_res := GraphicsSettings.supported_resolution_indexes()
	var cur_res := GraphicsSettings.resolution_index()
	for i in range(supported_res.size()):
		var ri: int = supported_res[i]
		res_options.add_item(GraphicsSettings.RESOLUTION_LABELS[ri])
		res_options.set_item_metadata(i, ri)
		if ri == cur_res:
			res_options.select(i)
	res_options.disabled = GraphicsSettings.fullscreen()
	res_options.tooltip_text = GameLang.t("Resolucion de la ventana (modo ventana). Solo las que caben en esta pantalla.", "Window resolution (windowed mode). Only resolutions that fit this screen.")
	box.add_child(res_options)

	screen_options.item_selected.connect(func(index: int):
		GraphicsSettings.save_fullscreen(index == 1)
		GraphicsSettings.apply_window()
		res_options.disabled = index == 1)
	res_options.item_selected.connect(func(pos: int):
		GraphicsSettings.save_resolution_index(
			int(res_options.get_item_metadata(pos)))
		GraphicsSettings.apply_window())

	var scale_options := OptionButton.new()
	for i in range(GraphicsSettings.RENDER_SCALE_LABELS.size()):
		scale_options.add_item(GameLang.t("Escala de render: %s", "Render scale: %s") % GraphicsSettings.RENDER_SCALE_LABELS[i])
	scale_options.select(GraphicsSettings.render_scale_index())
	scale_options.tooltip_text = GameLang.t("Resolucion interna del 3D. Menos escala = mas FPS.", "Internal 3D resolution. Lower scale = more FPS.")
	scale_options.item_selected.connect(func(index: int):
		GraphicsSettings.save_render_scale_index(index)
		GraphicsSettings.apply_render_scale(get_viewport()))
	box.add_child(scale_options)

	var shadow_options := OptionButton.new()
	for label in GameLang.opt_list("shadow"):
		shadow_options.add_item(label)
	shadow_options.select(preload("res://scripts/ShadowQuality.gd").selected())
	shadow_options.tooltip_text = GameLang.t("Calidad de sombras para la próxima partida. Conserva las sombras cercanas.", "Shadow quality for the next session. Keeps near shadows.")
	shadow_options.item_selected.connect(func(index: int):
		var result := preload("res://scripts/ShadowQuality.gd").save_selection(index)
		if result != OK:
			push_warning(GameLang.t("No se pudo guardar la calidad de sombras: %s", "Could not save shadow quality: %s") % error_string(result)))
	box.add_child(shadow_options)

	var detail_options := OptionButton.new()
	for i in range(GraphicsSettings.DETAIL_LABELS.size()):
		detail_options.add_item(GameLang.opt_label("detail", i))
	detail_options.select(GraphicsSettings.detail_index())
	detail_options.tooltip_text = GameLang.t("LOD, hierba corta, salpicaduras y alcance del bosque lejano. Los arboles cercanos y la cobertura nunca cambian. Se aplica al entrar en partida.", "LOD, short grass, splashes and far-forest reach. Nearby trees and cover never change. Applies when entering a session.")
	detail_options.item_selected.connect(func(index: int):
		GraphicsSettings.save_detail_index(index))
	box.add_child(detail_options)

	var vsync_check := CheckButton.new()
	vsync_check.text = "VSync"
	vsync_check.button_pressed = GraphicsSettings.vsync()
	vsync_check.tooltip_text = GameLang.t("Sincroniza con el monitor: quita el tearing, añade algo de latencia.", "Syncs with the monitor: removes tearing, adds a bit of latency.")
	vsync_check.toggled.connect(func(on: bool):
		GraphicsSettings.save_vsync(on)
		GraphicsSettings.apply_window())

	var profile := OptionButton.new()
	for label in GameLang.opt_list("profile"):
		profile.add_item(label)
	profile.select(GraphicsSettings.profile_index())
	profile.tooltip_text = GameLang.t("Rendimiento: 720p, escala 100%, sombras y detalles bajos. No cambia VSync. Sombras al entrar en partida.", "Performance: 720p, 100% scale, low shadows and detail. Does not change VSync. Shadows apply when entering a session.")
	box.add_child(profile)
	box.move_child(profile, 1)
	profile.item_selected.connect(func(index: int):
		if index == 3:
			return
		if GraphicsSettings.apply_profile(index) != OK:
			profile.select(GraphicsSettings.profile_index())
			return
		GraphicsSettings.apply_window()
		GraphicsSettings.apply_render_scale(get_viewport())
		for pos in range(res_options.item_count):
			if int(res_options.get_item_metadata(pos)) == GraphicsSettings.resolution_index():
				res_options.select(pos)
		scale_options.select(GraphicsSettings.render_scale_index())
		shadow_options.select(preload("res://scripts/ShadowQuality.gd").selected())
		detail_options.select(GraphicsSettings.detail_index()))
	for option in [res_options, scale_options, shadow_options, detail_options]:
		option.item_selected.connect(func(_index: int): profile.select(GraphicsSettings.profile_index()))

	box.add_child(vsync_check)

func _add_language_option(box: VBoxContainer) -> void:
	var lang_options := OptionButton.new()
	for label in GameLang.opt_list("lang"):
		lang_options.add_item(label)
	lang_options.select(maxi(0, GameLang.LANGS.find(GameLang.lang())))
	lang_options.tooltip_text = GameLang.t("Idioma de la interfaz.", "Interface language.")
	lang_options.item_selected.connect(func(index: int):
		var code: String = GameLang.LANGS[index]
		if code == GameLang.lang():
			return
		if GameLang.save_lang(code) == OK:
			_retranslate()
		else:
			lang_options.select(maxi(0, GameLang.LANGS.find(GameLang.lang()))))
	box.add_child(lang_options)
	box.move_child(lang_options, 1)

# Repinta todas las cadenas visibles tras un cambio de idioma: el panel se
# reconstruye, la tarjeta guardada se regenera y el estado vuelve al mensaje
# neutro del punto en que este la conexion.
func _retranslate() -> void:
	if _btn_play != null:
		_btn_play.text = GameLang.t("JUGAR   →", "PLAY   →")
	if _btn_options != null:
		_btn_options.tooltip_text = _options_tooltip()
	if _btn_preview_zoom != null:
		_frame_preview(_btn_preview_zoom.button_pressed)
	if _char_title_label != null:
		_char_title_label.text = GameLang.t("TU SUPERVIVIENTE · SERVIDOR", "YOUR SURVIVOR · SERVER") if _mp_locked else GameLang.t("ELIGE TU SUPERVIVIENTE", "CHOOSE YOUR SURVIVOR")
	if _status_label != null:
		_status_label.text = _idle_status()
	if _name_panel != null:
		_name_panel.queue_free()
		_name_panel = null
	if _options_panel != null:
		var was_visible := _options_panel.visible
		_options_panel.queue_free()
		_options_panel = null
		_build_options_panel()
		_options_panel.visible = was_visible
	_update_char_view()
	_relayout_menu()

# Mensaje de reposo del menu en el idioma activo: lo sustituye el siguiente
# evento de red.
func _idle_status() -> String:
	if _mp_locked:
		return GameLang.t("Personaje recuperado · Listo para jugar", "Character restored · Ready to play")
	if _name_request_pending:
		return GameLang.t("Elige tu personaje y pulsa Jugar", "Choose your character and press Play")
	return GameLang.t("Conectado · Listo para jugar", "Connected · Ready to play")

# Los paneles se posicionan en píxeles: al cambiar el tamaño de la ventana
# (p.ej. pantalla completa) hay que recolocarlos. Se anclan por el borde
# INFERIOR con la altura real del panel — si se usa la posición del borde
# superior con un margen fijo, un panel más alto que ese margen se sale
# por abajo de la ventana en resoluciones bajas.
func _relayout_menu() -> void:
	# Misma convención que _ready: el rect visible del viewport (píxeles de
	# render) — win.get_size() daría puntos y rompería en HiDPI.
	var screen: Vector2 = get_viewport().get_visible_rect().size
	var ui_scale := minf(1.0,minf(screen.x/1100.0,screen.y/760.0))
	var margin := maxf(24.0,screen.x*.07)
	if _title_label != null:
		_title_label.scale = Vector2.ONE*ui_scale
		_title_label.position = Vector2(margin,screen.y*.045)
	if _menu_panel != null:
		_menu_panel.scale = Vector2.ONE*ui_scale
		_menu_panel.position = Vector2(margin,screen.y-(_menu_panel.get_combined_minimum_size().y*ui_scale)-56*ui_scale)
	if _char_panel_node != null:
		_char_panel_node.scale = Vector2.ONE*ui_scale
		var panel_size := _char_panel_node.get_combined_minimum_size() * ui_scale
		_char_panel_node.position = Vector2(screen.x-margin-panel_size.x, maxf(0.0, screen.y-panel_size.y-24*ui_scale))
	if _options_panel != null:
		var oh := _options_panel.get_combined_minimum_size().y
		_options_panel.position = Vector2(
			16.0, maxf(8.0, screen.y - oh - 80.0))
	if _name_panel != null and _name_panel.visible:
		var pw := _name_panel.custom_minimum_size.x
		_name_panel.position = Vector2(screen.x * 0.5 - pw * 0.5, screen.y * 0.5 - 90)

# Con el panel de opciones abierto, un click/toque en cualquier otro sitio
# lo cierra. El propio panel y su boton quedan fuera: el boton ya hace
# toggle por su cuenta.
func _input(event: InputEvent) -> void:
	if _options_panel == null or not _options_panel.visible:
		return
	var p := Vector2.ZERO
	if event is InputEventMouseButton and event.pressed:
		p = event.position
	elif event is InputEventScreenTouch and event.pressed:
		p = event.position
	else:
		return
	if _options_panel.get_global_rect().has_point(p):
		return
	for ob in _options_panel.find_children("*", "OptionButton", true, false):
		var pop: PopupMenu = (ob as OptionButton).get_popup()
		if pop != null and pop.visible:
			return
	if _btn_options != null and _btn_options.get_global_rect().has_point(p):
		return
	_options_panel.visible = false
	# El click solo cierra el panel: no debe activar el control que haya
	# debajo del cursor.
	get_viewport().set_input_as_handled()

func _process(_delta: float) -> void:
	if _started:
		return
	# Passive: listen for broadcast from server
	if _discovery != null:
		var count := _discovery.get_available_packet_count()
		while count > 0:
			var packet := _discovery.get_packet()
			var msg := packet.get_string_from_utf8()
			if msg.begins_with("LASTDAY_SERVER:"):
				var ip_list_str := msg.substr("LASTDAY_SERVER:".length())
				if not ip_list_str.is_empty():
					var ip_list := ip_list_str.split(",")
					if _discovered_ips.is_empty():
						_discovered_ips = ip_list
						if _ip_edit != null and not _discovered_ips.is_empty():
							_ip_edit.text = str(_discovered_ips[0])
						if _status_label != null:
							_status_label.text = GameLang.t("Servidor encontrado: %s", "Server found: %s") % str(_discovered_ips[0])
						pass # print("[DISCOVERY] Servidor encontrado: %s" % str(_discovered_ips))
			count -= 1
	# Active scan fallback: only probe local subnet when "Conectar por IP" is open
	if _ip_edit != null and _ip_edit.visible and _discovered_ips.is_empty() and not _scanning:
		_scan_timer += _delta
		if _scan_timer >= 3.0:
			_scan_timer = 0.0
			_start_active_scan()
	if _scanning:
		_process_scan(_delta)
	_tick_server_status(_delta)

# Reconexion periodica del menu: cada intervalo repite el join para que el
# servidor devuelva el estado actual del personaje. Se pausa mientras hay una
# conexion en curso, el jugador pulso Jugar o el prompt de nombre esta abierto.
func _tick_server_status(delta: float) -> void:
	if not _online_menu or _started or _play_requested or _joining or _name_request_pending:
		_status_timer = 0.0
		return
	_status_timer += delta
	if _status_timer >= SERVER_STATUS_INTERVAL:
		_status_timer = 0.0
		_connect_menu_server()

# Reintento rapido de la consulta pasiva tras un fallo: solo si el menu sigue
# en reposo — una entrada del jugador o una consulta en curso lo cancelan.
func _retry_status_probe() -> void:
	_status_retry_pending = false
	if not _online_menu or _started or _play_requested or _joining or _name_request_pending:
		return
	_connect_menu_server()

func _start_active_scan() -> void:
	_scanning = true
	_scan_index = 1
	_scan_probe = PacketPeerUDP.new()
	_scan_probe.bind(0)
	_scan_subnet = _get_local_subnet_prefix()
	pass # print("[DISCOVERY] Iniciando scan activo de red local (%s.x)..." % _scan_subnet)

func _get_local_subnet_prefix() -> String:
	for addr in IP.get_local_addresses():
		if addr.begins_with("127.") or addr.find(":") != -1:
			continue
		var parts := addr.split(".")
		if parts.size() == 4:
			return "%s.%s.%s" % [parts[0], parts[1], parts[2]]
	return "192.168.0"

func _process_scan(_delta: float) -> void:
	if not _scanning or _scan_probe == null:
		return
	# Send a few probes per frame
	for _i in range(5):
		if _scan_index > 254:
			_scanning = false
			if _scan_probe != null:
				_scan_probe.close()
				_scan_probe = null
			if _discovered_ips.is_empty():
				pass # print("[DISCOVERY] Scan completado, servidor no encontrado")
			return
		var ip := "%s.%d" % [_scan_subnet, _scan_index]
		_scan_probe.set_dest_address(ip, GameConst.DISCOVERY_PORT)
		_scan_probe.put_packet("LASTDAY_PROBE".to_utf8_buffer())
		_scan_index += 1
	# Check for responses
	var count := _scan_probe.get_available_packet_count()
	while count > 0:
		var packet := _scan_probe.get_packet()
		var msg := packet.get_string_from_utf8()
		if msg.begins_with("LASTDAY_SERVER:"):
			var ip_list_str := msg.substr("LASTDAY_SERVER:".length())
			if not ip_list_str.is_empty():
				var ip_list := ip_list_str.split(",")
				if _discovered_ips.is_empty():
					_discovered_ips = ip_list
					if _ip_edit != null and not _discovered_ips.is_empty():
						_ip_edit.text = str(_discovered_ips[0])
					if _status_label != null:
						_status_label.text = GameLang.t("Servidor encontrado: %s", "Server found: %s") % str(_discovered_ips[0])
					pass # print("[DISCOVERY] Servidor encontrado via scan: %s" % str(_discovered_ips))
				_scanning = false
				if _scan_probe != null:
					_scan_probe.close()
					_scan_probe = null
				return
		count -= 1

func _exit_tree() -> void:
	if _discovery != null:
		_discovery.close()
		_discovery = null
	if _scan_probe != null:
		_scan_probe.close()
		_scan_probe = null

func _on_single_player() -> void:
	if _started:
		return
	# Un jugador: seleccion libre — cualquier bloqueo de un join previo se
	# quita y se restaura la tarjeta que el jugador tenia elegida.
	_set_picker_locked(false)
	_mode = "single"
	_exit_join_pick()
	_apply_char_selection()
	_start_game()

func _on_host() -> void:
	if _started:
		return
	_exit_join_pick()
	_apply_char_selection()
	_net = get_node("/root/NetworkManager")
	if _net.host_game():
		_status_label.text = GameLang.t("Servidor iniciado en puerto %d", "Server started on port %d") % GameConst.GAME_PORT
		_mode = "host"
		# Give a moment for the server to be ready
		get_tree().create_timer(0.5).timeout.connect(_start_game)
	else:
		_status_label.text = GameLang.t("Error al crear servidor", "Failed to create server")

func _on_show_join() -> void:
	_ip_edit.visible = true
	_btn_connect.visible = true
	_ip_edit.grab_focus()
	if _discovery == null:
		_discovery = PacketPeerUDP.new()
		if _discovery.bind(GameConst.DISCOVERY_PORT) != OK:
			_discovery = null

func _connect_menu_server() -> void:
	if not _started and not _joining:
		_begin_join(NetworkManagerScript.OFFICIAL_SERVER_URL)

func _on_play() -> void:
	if _started: return
	if not _play_requested:
		_play_retry_used = false
	_play_requested = true
	if _session_ready:
		_maybe_start_game()
	elif not _joining:
		_connect_menu_server()

func _on_join_official() -> void:
	if _started:
		return
	_begin_join(NetworkManagerScript.OFFICIAL_SERVER_URL)

func _on_join() -> void:
	if _started:
		return
	var ip := _ip_edit.text.strip_edges()
	if ip.is_empty():
		_status_label.text = GameLang.t("Introduce una IP", "Enter an IP")
		return
	_save_ip(ip)
	_begin_join(ip)

func _begin_join(target: String) -> void:
	# Refresh de estado (menu en reposo): no toca la seleccion — si la tarjeta
	# bloqueada sigue viva el servidor la reenvia y se evita el parpadeo.
	var status_refresh := _online_menu and not _play_requested
	_status_poll = status_refresh
	_closing_status = false
	# La tarjeta elegida no se aplica todavia: si el servidor reclama un
	# personaje vivo, la seleccion queda bloqueada a ese personaje; si pide
	# nombre (personaje nuevo o muerto) se aplica la tarjeta elegida entonces.
	_net = get_node("/root/NetworkManager")
	for pair in [[_net.connection_succeeded, _on_net_connected],
		[_net.connection_failed, _on_net_failed], [_net.auth_rejected, _on_auth_rejected],
		[_net.all_players_ready, _on_net_ready], [_net.player_name_required, _on_player_name_required],
		[_net.server_character_locked, _on_server_character_locked]]:
		if not pair[0].is_connected(pair[1]): pair[0].connect(pair[1])
	_joining = true
	_session_ready = false
	_name_request_pending = false
	_status_timer = 0.0
	_rejected = false
	var pw := NetworkManagerScript.OFFICIAL_SERVER_PASSWORD if target == NetworkManagerScript.OFFICIAL_SERVER_URL else ""
	if _net.join_game(target, pw):
		_status_label.text = GameLang.t("Actualizando personaje...", "Updating character...") if status_refresh else (GameLang.t("Conectando al servidor oficial...", "Connecting to official server...") if target == NetworkManagerScript.OFFICIAL_SERVER_URL else GameLang.t("Conectando...", "Connecting..."))
		_mode = "join"
		# Con un personaje bloqueado la tarjeta se mantiene durante la
		# revalidacion: el servidor la confirma de nuevo o pide nombre (muerto)
		# y entonces _release_locked_server_card la retira — sin parpadeo.
		if not _mp_locked:
			_prejoin_card_id = str(CHAR_CONFIGS[_char_index].get("id", "")) if _char_index >= 0 and _char_index < CHAR_CONFIGS.size() else ""
			_set_picker_locked(false)
			_clamp_to_selectable_card()
	else:
		_on_net_failed()

# El servidor pide el nombre solo cuando la conexion abre un personaje nuevo:
# con un personaje vivo en el registro del servidor se entra directo con el
# nombre guardado — solo se vuelve a preguntar al morir o reiniciar.
func _on_player_name_required() -> void:
	_name_request_pending = true
	# El personaje que tenia bloqueado el picker ya no vive (murio o el mundo
	# se reinicio): la tarjeta saved_server desaparece y se elige uno nuevo.
	if _mp_locked:
		_release_locked_server_card()
	if _online_menu and not _play_requested:
		# El placeholder sin nombre sigue pidiendo nombre en cada registro —
		# la consulta puede cerrarse igualmente al resolverse.
		_status_label.text = GameLang.t("Elige tu personaje y pulsa Jugar", "Choose your character and press Play")
		return
	if not _started:
		_prompt_player_name()

func _prompt_player_name() -> void:
	if _name_panel == null:
		_name_panel = PanelContainer.new()
		var pw := 340.0
		var screen_w := get_viewport().get_visible_rect().size.x
		var screen_h := get_viewport().get_visible_rect().size.y
		_name_panel.position = Vector2(screen_w * 0.5 - pw * 0.5, screen_h * 0.5 - 90)
		_name_panel.custom_minimum_size = Vector2(pw, 0)
		var bg := StyleBoxFlat.new()
		bg.bg_color = Color(0.08, 0.08, 0.12, 0.95)
		bg.border_width_left = 2
		bg.border_width_right = 2
		bg.border_width_top = 2
		bg.border_width_bottom = 2
		bg.border_color = Color(0.2, 0.2, 0.3, 0.9)
		bg.corner_radius_top_left = 12
		bg.corner_radius_top_right = 12
		bg.corner_radius_bottom_left = 12
		bg.corner_radius_bottom_right = 12
		bg.content_margin_left = 20
		bg.content_margin_right = 20
		bg.content_margin_top = 18
		bg.content_margin_bottom = 18
		_name_panel.add_theme_stylebox_override("panel", bg)
		add_child(_name_panel)
		var vbox := VBoxContainer.new()
		vbox.add_theme_constant_override("separation", 12)
		_name_panel.add_child(vbox)
		var title := Label.new()
		title.text = GameLang.t("NOMBRE DE JUGADOR", "PLAYER NAME")
		title.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		title.add_theme_font_size_override("font_size", 18)
		title.add_theme_color_override("font_color", Color(0.9, 0.85, 0.5))
		vbox.add_child(title)
		_name_edit = LineEdit.new()
		_name_edit.placeholder_text = GameLang.t("Tu nombre...", "Your name...")
		_name_edit.max_length = 24
		_name_edit.custom_minimum_size = Vector2(280, 38)
		_name_edit.add_theme_font_size_override("font_size", 16)
		var edit_style := StyleBoxFlat.new()
		edit_style.bg_color = Color(0.05, 0.05, 0.08, 0.9)
		edit_style.border_color = Color(0.3, 0.3, 0.4)
		edit_style.border_width_left = 1
		edit_style.border_width_right = 1
		edit_style.border_width_top = 1
		edit_style.border_width_bottom = 1
		edit_style.corner_radius_top_left = 6
		edit_style.corner_radius_top_right = 6
		edit_style.corner_radius_bottom_left = 6
		edit_style.corner_radius_bottom_right = 6
		edit_style.content_margin_left = 10
		edit_style.content_margin_right = 10
		_name_edit.add_theme_stylebox_override("normal", edit_style)
		_name_edit.text_submitted.connect(func(_t): _on_name_confirmed())
		vbox.add_child(_name_edit)
		var btn_row := HBoxContainer.new()
		btn_row.alignment = BoxContainer.ALIGNMENT_CENTER
		btn_row.add_theme_constant_override("separation", 12)
		vbox.add_child(btn_row)
		var btn_style := StyleBoxFlat.new()
		btn_style.bg_color = Color(0.15, 0.2, 0.3, 0.9)
		btn_style.border_color = Color(0.3, 0.4, 0.5)
		btn_style.border_width_left = 1
		btn_style.border_width_right = 1
		btn_style.border_width_top = 1
		btn_style.border_width_bottom = 1
		btn_style.corner_radius_top_left = 8
		btn_style.corner_radius_top_right = 8
		btn_style.corner_radius_bottom_left = 8
		btn_style.corner_radius_bottom_right = 8
		var btn_go := Button.new()
		btn_go.text = GameLang.t("Entrar", "Enter")
		btn_go.custom_minimum_size = Vector2(120, 38)
		btn_go.add_theme_font_size_override("font_size", 16)
		btn_go.add_theme_stylebox_override("normal", btn_style)
		btn_go.pressed.connect(_on_name_confirmed)
		btn_row.add_child(btn_go)
		var btn_cancel := Button.new()
		btn_cancel.text = GameLang.t("Cancelar", "Cancel")
		btn_cancel.custom_minimum_size = Vector2(120, 38)
		btn_cancel.add_theme_font_size_override("font_size", 16)
		btn_cancel.add_theme_stylebox_override("normal", btn_style)
		btn_cancel.pressed.connect(func():
			_name_panel.visible = false
			_name_request_pending = false
			if _net != null:
				_net.close_connection()
				_net = null
			_mode = ""
			_joining = false
			_session_ready = false
			_play_requested = false
			_exit_join_pick()
			if _status_label != null:
				_status_label.text = GameLang.t("Conexion cancelada", "Connection cancelled"))
		btn_row.add_child(btn_cancel)
	# Prefill con el nombre del personaje seleccionado — se puede editar.
	if _char_index >= 0 and _char_index < CHAR_CONFIGS.size():
		_name_edit.text = str(CHAR_CONFIGS[_char_index].get("name", ""))
	_name_panel.visible = true
	_name_edit.grab_focus()
	_name_edit.select_all()

func _on_name_confirmed() -> void:
	var pname := _name_edit.text.strip_edges()
	if pname.is_empty():
		_name_edit.placeholder_text = GameLang.t("Escribe un nombre", "Enter a name")
		_name_edit.grab_focus()
		return
	_name_panel.visible = false
	_name_request_pending = false
	# La seleccion local se aplica aqui: para personaje nuevo/muerto vale la
	# tarjeta elegida; en reclaim con placeholder queda la del servidor.
	_apply_char_selection()
	# El nombre tecleado es el nombre del personaje en este servidor.
	var gsess := get_node_or_null("/root/GameSession")
	if gsess != null:
		gsess.set_meta("char_name", pname)
	if _net != null:
		_net.submit_player_name.rpc_id(1, pname)
	# Wait for server registration to be accepted, not only the transport handshake.
	_maybe_start_game()

func _on_auth_rejected(reason: String) -> void:
	_rejected = true
	if _status_label != null:
		_status_label.text = GameLang.t("Servidor lleno", "Server full") if reason == "full" else GameLang.t("Contraseña incorrecta", "Wrong password")

func _save_ip(ip: String) -> void:
	var cfg := ConfigFile.new()
	cfg.set_value("network", "last_ip", ip)
	cfg.save("user://last_ip.cfg")

func _load_saved_ip() -> String:
	var cfg := ConfigFile.new()
	if cfg.load("user://last_ip.cfg") == OK:
		var saved: String = cfg.get_value("network", "last_ip", "")
		if not saved.is_empty():
			return saved
	return ""

func _on_net_connected() -> void:
	_status_retries_left = SERVER_STATUS_RETRY_MAX
	if _status_label != null:
		_status_label.text = GameLang.t("Conectado, cargando...", "Connected, loading...")
	# En join el mundo solo arranca tras _sync_player_list (registro aceptado):
	# un rechazo puede tardar ~0.5 s y el guard de _start_game debe fallar.
	if _mode != "join":
		get_tree().create_timer(0.3).timeout.connect(_start_game)

# Version de la build mostrada en el inicio: en exportaciones es el commit
# escrito por tools/stamp_version.sh en version.txt (empaquetado en el pck);
# en editor/headless lee .git/HEAD directamente, sin binario git.
func _build_version() -> String:
	if FileAccess.file_exists("res://version.txt"):
		var f := FileAccess.open("res://version.txt", FileAccess.READ)
		if f != null:
			var v := f.get_as_text().strip_edges()
			if not v.is_empty():
				return v
	var git_dir := ProjectSettings.globalize_path("res://") + ".git/"
	var head := FileAccess.open(git_dir + "HEAD", FileAccess.READ)
	if head == null:
		return "dev"
	var head_text := head.get_as_text().strip_edges()
	if head_text.begins_with("ref:"):
		var ref_name := head_text.substr(4).strip_edges()
		var ref_path := git_dir + ref_name
		var rf := FileAccess.open(ref_path, FileAccess.READ)
		if rf != null:
			return rf.get_as_text().strip_edges().substr(0, 7)
		# Ref empaquetada (clones/fetch recientes): buscarla en packed-refs
		var pf := FileAccess.open(git_dir + "packed-refs", FileAccess.READ)
		if pf != null:
			while not pf.eof_reached():
				var line := pf.get_line().strip_edges()
				if line.is_empty() or line.begins_with("#") or line.begins_with("^"):
					continue
				var sp := line.split(" ", false, 1)
				if sp.size() == 2 and sp[1].strip_edges() == ref_name:
					return sp[0].substr(0, 7)
	elif head_text.length() >= 7:
		# HEAD detached: el propio archivo contiene el hash
		return head_text.substr(0, 7)
	return "dev"

func _on_net_ready() -> void:
	_session_ready = true
	_joining = false
	if _mode != "join" or _started:
		return
	if _status_label != null:
		_status_label.text = GameLang.t("Conectado!", "Connected!")
	get_tree().create_timer(0.3).timeout.connect(_maybe_start_game)

func _maybe_start_game() -> void:
	if _started or _mode != "join":
		return
	if _online_menu:
		if not _play_requested:
			if _status_label != null:
				_status_label.text = GameLang.t("Elige tu personaje y pulsa Jugar", "Choose your character and press Play") if _name_request_pending else (GameLang.t("Personaje recuperado · Listo para jugar", "Character restored · Ready to play") if _mp_locked else GameLang.t("Conectado · Listo para jugar", "Connected · Ready to play"))
			# Consulta de estado resuelta: se suelta la conexion — la tarjeta
			# bloqueada (o la ausencia de ella) ya refleja al personaje real.
			if _status_poll:
				_close_status_connection()
			return
		if not _session_ready and not _name_request_pending: return
	# Si el servidor pidio nombre (personaje nuevo) el mundo espera al prompt.
	if _name_request_pending:
		_prompt_player_name()
		return
	# Personaje reclamado: el picker ya muestra la tarjeta del servidor; el
	# mundo arranca al pulsar Entrar para que se vea el equipo que lleva.
	if _mp_locked and not _online_menu:
		if _btn_enter != null:
			_btn_enter.visible = true
		if _status_label != null:
			_status_label.text = GameLang.t("Tu personaje sigue en el servidor", "Your character is still on the server")
		return
	_start_game()

func _on_enter_locked() -> void:
	if _started or not _mp_locked:
		return
	_start_game()

# El servidor reivindico el personaje vivo de este cliente: inserta/actualiza
# la tarjeta saved_server con los datos reales de la partida, salta a ella y
# bloquea las flechas. La apariencia/equipo vienen del servidor, no del save
# local, asi el preview muestra exactamente lo que lleva puesto en juego.
func _on_server_character_locked(payload: Dictionary) -> void:
	var raw_cn := CharacterGrooming.base_name_from_identity(str(payload.get("char_name", ""))).strip_edges()
	var has_gear := not str(payload.get("equipped_clothing", "")).is_empty() or not str(payload.get("equipped_backpack", "")).is_empty() or not str(payload.get("held_item", "")).is_empty() or not (payload.get("inventory", []) as Array).is_empty()
	if (raw_cn.is_empty() or raw_cn.begins_with("Jugador_") or raw_cn.to_lower() == "superviviente") and not has_gear and not payload.has("top"):
		return
	_char_index = _upsert_server_card(payload)
	_update_char_view()
	# GameSession debe llevar el personaje del servidor: sync/restores lo usan.
	_apply_char_selection()
	_set_picker_locked(true)
	if _status_label != null and _status_label.text.begins_with("Conect"):
		_status_label.text = GameLang.t("Personaje encontrado en el servidor", "Character found on the server")
	# Si la lista ya llego antes que este aviso, respeta tambien el Entrar.
	if _mode == "join" and not _started and not _name_request_pending and _btn_enter != null and _net != null and _net.is_connected:
		_btn_enter.visible = true

# Solo colores con alpha>0 cuentan: un registro sin apariencia produce
# Color(0,0,0,0) y pintaria la tarjeta — y el personaje — de negro.
# Server colors with alpha 0 mean "no data" (record never synced appearance) —
# transparent black would paint the character pitch black. Keep the card's
# previous color when valid, else the project default. Never propagate a==0.
static func _payload_color(payload: Dictionary, key: String, existing: Variant, default_color: Color) -> Color:
	var c: Variant = payload.get(key, null)
	if c is Color and c.a > 0.0:
		return c
	if existing is Color and existing.a > 0.0:
		return existing
	return default_color

func _upsert_server_card(payload: Dictionary) -> int:
	var existing := {}
	for c in CHAR_CONFIGS:
		if str(c.get("id", "")) == "saved_server":
			existing = c
			break
	var raw_char_name := str(payload.get("char_name", ""))
	var char_name := CharacterGrooming.base_name_from_identity(raw_char_name).strip_edges()
	if char_name.is_empty() or char_name.begins_with("Jugador_") or char_name.to_lower() == "superviviente":
		var ex_name := str(existing.get("name", "")).strip_edges()
		if not ex_name.is_empty() and ex_name.to_lower() != "superviviente" and not ex_name.begins_with("Jugador_"):
			char_name = ex_name
		else:
			char_name = "Remy"
			for bc in CHAR_CONFIGS:
				if not _is_mp_save_card(bc):
					char_name = str(bc.get("name", "Remy"))
					break
	var h_style := str(payload.get("hair_style", ""))
	if h_style.is_empty():
		h_style = CharacterGrooming.style_for(raw_char_name if not raw_char_name.is_empty() else char_name)
	var cfg := {
		"id": "saved_server",
		"name": char_name,
		"hair_style": h_style,
		"top": _payload_color(payload, "top", existing.get("top"), Color(0.5, 0.5, 0.5)),
		"bottom": _payload_color(payload, "bottom", existing.get("bottom"), Color(0.3, 0.3, 0.3)),
		"shoes": _payload_color(payload, "shoes", existing.get("shoes"), Color(0.15, 0.15, 0.15)),
		"hair": _payload_color(payload, "hair", existing.get("hair"), Color(0.2, 0.15, 0.1)),
		"skin": _payload_color(payload, "skin", existing.get("skin"), Color(0.8, 0.7, 0.6)),
		"top_camo": bool(payload.get("top_camo", existing.get("top_camo", false))),
		"bottom_camo": bool(payload.get("bottom_camo", existing.get("bottom_camo", false))),
		"is_saved": true,
		"is_server_save": true,
		"server_pd": {
			"clothing": str(payload.get("equipped_clothing", "")),
			"backpack": str(payload.get("equipped_backpack", "")),
			"held_item": str(payload.get("held_item", "")),
			"inventory": payload.get("inventory", []),
			"beard_stage": int(payload.get("beard_stage", 0)),
			"extra": {"stats_extra": {"survival_seconds": float(payload.get("survival_seconds", 0.0))}},
		},
	}
	for i in range(CHAR_CONFIGS.size()):
		if str(CHAR_CONFIGS[i].get("id", "")) == "saved_server":
			CHAR_CONFIGS[i] = cfg
			return i
	CHAR_CONFIGS.push_front(cfg)
	return 0

func _set_picker_locked(locked: bool) -> void:
	_mp_locked = locked
	if _btn_prev != null:
		_btn_prev.disabled = locked
		_btn_prev.visible = not locked
	if _btn_next != null:
		_btn_next.disabled = locked
		_btn_next.visible = not locked
	if _char_title_label != null:
		_char_title_label.text = GameLang.t("TU SUPERVIVIENTE · SERVIDOR", "YOUR SURVIVOR · SERVER") if locked else GameLang.t("ELIGE TU SUPERVIVIENTE", "CHOOSE YOUR SURVIVOR")
	if not locked and _btn_enter != null:
		_btn_enter.visible = false

# Cierre de una consulta de estado: no es un fallo — se traga el
# connection_failed que el cierre local pueda generar y deja la tarjeta tal
# como quedo (bloqueada si sigue viva, libre si pidio nombre).
func _close_status_connection() -> void:
	if _net == null:
		return
	_status_poll = false
	_closing_status = true
	_joining = false
	_session_ready = false
	_name_request_pending = false
	var n = _net
	_net = null
	n.close_connection()

func _on_net_failed() -> void:
	if _closing_status:
		# El cierre deliberado de una consulta de estado puede emitir mas de una
		# señal de fallo (server_disconnected + connection_failed tardio por la
		# pila WSS): se tragan todas — solo _begin_join rearma los fallos reales.
		return
	var passive := _status_poll and not _play_requested and not _rejected
	var retry := _online_menu and _play_requested and _joining and not _play_retry_used and not _rejected
	_status_poll = false
	_joining = false
	_session_ready = false
	_name_request_pending = false
	if _name_panel != null: _name_panel.hide()
	_net = null
	if passive:
		_status_label.text = GameLang.t("Pulsa Jugar para comprobar la conexión.", "Press Play to check the connection.")
		if _status_retries_left > 0 and not _status_retry_pending:
			_status_retries_left -= 1
			_status_retry_pending = true
			get_tree().create_timer(SERVER_STATUS_RETRY_DELAY).timeout.connect(_retry_status_probe)
		return
	if retry:
		_play_retry_used = true
		_joining = true
		_status_label.text = GameLang.t("Reintentando la conexión al mundo...", "Reconnecting to the world...")
		get_tree().create_timer(1.0).timeout.connect(_retry_play_connection)
		return
	_play_requested = false
	if _status_label != null and not _rejected:
		_status_label.text = GameLang.t("Servidor no disponible. Pulsa Jugar para reintentar.", "Server unavailable. Press Play to retry.")
	_set_picker_locked(false)
	_mode = ""
	_exit_join_pick()

func _retry_play_connection() -> void:
	if _play_requested and _joining and not _started and _net == null:
		_joining = false
		_connect_menu_server()

func _start_game() -> void:
	if _started:
		return
	# A join that never connected (dead server or it died during the wait) must
	# not enter the world as if it were single-player — it would load and
	# overwrite savegame.json (open doors, drops) with the local save.
	if _mode == "join" and (_net == null or not _net.is_connected):
		if _status_label != null and not _rejected:
			_status_label.text = GameLang.t("Fallo de conexion", "Connection failed")
		return
	_started = true
	# A non-saved character starts a fresh game: drop the old save so it can
	# never be restored over the new run or linger as a stale "Continuar" slot.
	# Cinematic mode only stages a showcase — it must never touch the save.
	var gsess := get_node_or_null("/root/GameSession")
	var sgm := get_node_or_null("/root/SaveGameManager")
	var is_cinematic := OS.get_cmdline_user_args().has("--cinematic")
	if not is_cinematic and gsess != null and sgm != null:
		# The server-save card belongs to multiplayer; picking it for a local run
		# must not wipe the single-player save.
		var cid := String(gsess.selected_character_id)
		# Only a fresh single-player run may drop the local save; joining or
		# hosting a server never touches savegame.json.
		if _mode == "single" and cid != "saved" and cid != "saved_server" and sgm.has_save():
			sgm.delete_save()
		# Hosting with any other character starts a fresh server world.
		if _mode == "host" and cid != "saved_server" and sgm.has_server_save():
			sgm.delete_server_save()
	get_tree().change_scene_to_file("res://scenes/Main.tscn")

func _apply_char_selection() -> void:
	var gs := get_node_or_null("/root/GameState")
	if gs != null:
		gs.select_character(0)
	var gsess := get_node_or_null("/root/GameSession")
	if gsess != null and _char_index >= 0 and _char_index < CHAR_CONFIGS.size():
		var cfg: Dictionary = CHAR_CONFIGS[_char_index]
		gsess.selected_character_id = cfg["id"]
		var top_val: Variant = cfg["top"]
		var bottom_val: Variant = cfg["bottom"]
		if top_val is String and top_val == "camo":
			gsess.selected_top_color = Color(0.2, 0.25, 0.12)
			gsess.set_meta("top_camo", true)
		else:
			gsess.selected_top_color = top_val as Color
			gsess.set_meta("top_camo", false)
		if bottom_val is String and bottom_val == "camo":
			gsess.selected_bottom_color = Color(0.2, 0.25, 0.12)
			gsess.set_meta("bottom_camo", true)
		else:
			gsess.selected_bottom_color = bottom_val as Color
			gsess.set_meta("bottom_camo", false)
		gsess.selected_shoes_color = cfg["shoes"]
		gsess.selected_hair_color = cfg["hair"]
		gsess.selected_skin_color = cfg["skin"]
		var raw_name := String(cfg["name"])
		gsess.set_meta("char_name", CharacterGrooming.base_name_from_identity(raw_name))
		var hstyle := String(cfg.get("hair_style", CharacterGrooming.style_for(raw_name if not raw_name.is_empty() else String(cfg.get("id", "")))))
		gsess.set_meta("hair_style", hstyle)
		SaveIntegration.apply_saved_camo(gsess, cfg)

# En modo join solo se elige personaje nuevo: las tarjetas guardadas
# ("saved" partida local y "saved_server") no se ofrecen. En cualquier otro
# modo (menu, host, un jugador) todas las tarjetas son elegibles.
func _is_mp_save_card(cfg: Dictionary) -> bool:
	var cid := str(cfg.get("id", ""))
	return cid == "saved" or cid == "saved_server"

func _card_selectable(cfg: Dictionary) -> bool:
	return _mode != "join" or not _is_mp_save_card(cfg)

func _clamp_to_selectable_card() -> void:
	var n := CHAR_CONFIGS.size()
	for i in range(n):
		var idx := (_char_index + i) % n
		if _card_selectable(CHAR_CONFIGS[idx]):
			_char_index = idx
			_update_char_view()
			return

func _restore_prejoin_card() -> void:
	if _prejoin_card_id.is_empty():
		return
	for i in range(CHAR_CONFIGS.size()):
		if str(CHAR_CONFIGS[i].get("id", "")) == _prejoin_card_id:
			_char_index = i
			break
	_prejoin_card_id = ""

# Un reclaim que pide nombre significa que el personaje bloqueado murio: se
# retira saved_server y el picker cae en una tarjeta elegible para el join.
func _release_locked_server_card() -> void:
	_set_picker_locked(false)
	for i in range(CHAR_CONFIGS.size() - 1, -1, -1):
		if str(CHAR_CONFIGS[i].get("id", "")) == "saved_server":
			CHAR_CONFIGS.remove_at(i)
	_char_index = clampi(_char_index, 0, CHAR_CONFIGS.size() - 1)
	_clamp_to_selectable_card()

func _exit_join_pick() -> void:
	# La tarjeta saved_server solo existe mientras el servidor la tiene
	# reclamada: al salir del join sin entrar se retira para que nunca quede
	# como "partida" seleccionable.
	for i in range(CHAR_CONFIGS.size() - 1, -1, -1):
		if str(CHAR_CONFIGS[i].get("id", "")) == "saved_server":
			CHAR_CONFIGS.remove_at(i)
	_restore_prejoin_card()
	_char_index = clampi(_char_index, 0, CHAR_CONFIGS.size() - 1)
	_update_char_view()

func _on_char_next() -> void:
	if _mp_locked:
		return
	var n := CHAR_CONFIGS.size()
	for _i in range(n):
		_char_index = (_char_index + 1) % n
		if _card_selectable(CHAR_CONFIGS[_char_index]):
			break
	_update_char_view()

func _on_char_prev() -> void:
	if _mp_locked:
		return
	var n := CHAR_CONFIGS.size()
	for _i in range(n):
		_char_index = (_char_index - 1 + n) % n
		if _card_selectable(CHAR_CONFIGS[_char_index]):
			break
	_update_char_view()

func _update_char_view() -> void:
	_char_index = clampi(_char_index, 0, CHAR_CONFIGS.size() - 1)
	var cfg: Dictionary = CHAR_CONFIGS[_char_index]
	if _char_name_label != null:
		_char_name_label.text = String(cfg.get("name", "?"))
	SaveIntegration.update_saved_info(self, cfg)
	if _char_preview_anchor == null:
		return
	for child in _char_preview_anchor.get_children():
		child.queue_free()
	var model_path := REMY_PREVIEW_SCENE
	if cfg.get("is_saved", false):
		model_path = GameConst.PLAYER_MODEL
	var packed := load(model_path)
	if packed is PackedScene:
		var instance := (packed as PackedScene).instantiate()
		if instance is Node3D:
			var model := instance as Node3D
			model.position = Vector3.ZERO
			# Idle.fbx turns the upper torso to the side. Start facing the
			# portrait camera, still allowing the player to drag to rotate.
			model.rotation_degrees = Vector3(0.0, 13.0, 0.0)
			model.scale = Vector3.ONE
			_char_preview_anchor.add_child(model)
			CharacterFaces.fit(model, cfg.get("skin", Color(0.8, 0.7, 0.6)))
			if cfg.get("is_saved", false):
				_apply_preview_colors(model, cfg)
				SaveIntegration.apply_saved_equipment_preview(model, cfg)
				_apply_preview_grooming(model, cfg)
				_fit_char_preview(model, true)
				_play_preview_animation(model)
			else:
				_apply_preview_colors(model, cfg, true)
				_apply_preview_grooming(model, cfg)
				_fit_char_preview(model, false)
				_play_preview_animation(model)

const PREVIEW_IDLE_SCENE := "res://assets/animations/Idle.fbx"
static var _preview_idle_anim: Animation = null
# Rest rotations del esqueleto fuente (Idle.fbx): el rig FBX liga con otros
# ejes que los GLB y las rotaciones absolutas tuerce la pose (cabeza girada).
static var _preview_idle_rest: Dictionary = {}

func _load_preview_idle_animation() -> Animation:
	if _preview_idle_anim != null:
		return _preview_idle_anim
	var packed := load(PREVIEW_IDLE_SCENE)
	if not (packed is PackedScene):
		return null
	var inst := (packed as PackedScene).instantiate()
	var player := _find_animation_player(inst)
	if player == null:
		inst.free()
		return null
	var src_skel := SaveIntegration._find_skeleton(inst)
	if src_skel != null:
		for i in range(src_skel.get_bone_count()):
			_preview_idle_rest[src_skel.get_bone_name(i)] = src_skel.get_bone_rest(i).basis.get_rotation_quaternion()
	var best: Animation = null
	for anim_name in player.get_animation_list():
		var a := player.get_animation(anim_name)
		if a != null and (best == null or a.length > best.length):
			best = a
	if best != null:
		_preview_idle_anim = best
	inst.free()
	return _preview_idle_anim

func _play_preview_animation(model: Node3D) -> void:
	# Idle.fbx del proyecto retargetado al esqueleto del modelo — las rigs del
	# menu son Mixamo como el clip, asi que basta resolver el nombre del hueso.
	var src := _load_preview_idle_animation()
	var skel := SaveIntegration._find_skeleton(model)
	if src != null and skel != null:
		var player := _find_animation_player(model)
		if player == null:
			player = AnimationPlayer.new()
			player.name = "PreviewAnimPlayer"
			model.add_child(player)
			player.root_node = player.get_path_to(model)
		var anim := src.duplicate(true)
		anim.loop_mode = Animation.LOOP_LINEAR
		_retarget_preview_animation(anim, model, player, skel)
		# The idle leans forward. The head has no animation tracks in this
		# preview, so one rest-relative correction is enough for both rigs.
		var head := skel.find_bone(_resolve_preview_bone(skel, "mixamorig_Head"))
		if head >= 0:
			var rest := skel.get_bone_rest(head).basis.get_rotation_quaternion()
			skel.set_bone_pose_rotation(head, rest * Quaternion(Vector3.RIGHT, deg_to_rad(-12.0)))
		var lib := player.get_animation_library("preview") if player.has_animation_library("preview") else null
		if lib == null:
			lib = AnimationLibrary.new()
			player.add_animation_library("preview", lib)
		if lib.has_animation("idle"):
			lib.remove_animation("idle")
		lib.add_animation("idle", anim)
		player.play("preview/idle")
		return
	var anim_player := _find_animation_player(model)
	if anim_player != null:
		var anims := anim_player.get_animation_list()
		var chosen := ""
		for anim_name in anims:
			if anim_name.find("idle") >= 0 or anim_name.find("Idle") >= 0 or anim_name.find("IDLE") >= 0:
				chosen = anim_name
				break
		if chosen.is_empty() and anims.size() > 0:
			chosen = anims[0]
		if not chosen.is_empty():
			anim_player.play(chosen)

# Reapunta las pistas del clip a la ruta real del esqueleto del modelo y
# descarta posiciones/escalas: player_with_clothes liga en centimetros y Remy
# en metros — solo las rotaciones son seguras entre rigs.
func _retarget_preview_animation(anim: Animation, model: Node, player: AnimationPlayer, skel: Skeleton3D) -> void:
	var anim_root: Node = player.get_node_or_null(player.root_node)
	if anim_root == null:
		anim_root = model
	var skel_path := str(anim_root.get_path_to(skel))
	for t in range(anim.get_track_count() - 1, -1, -1):
		var path_text := str(anim.track_get_path(t))
		var colon := path_text.find(":")
		if colon < 0:
			anim.remove_track(t)
			continue
		var src_bone := path_text.substr(colon + 1)
		var bone := _resolve_preview_bone(skel, src_bone)
		# La toma mixamo_com lleva un gesto de "mirar alrededor" en cuello y
		# cabeza — para el menu el personaje debe mirar al frente siempre.
		if bone.is_empty() or anim.track_get_type(t) != Animation.TYPE_ROTATION_3D or bone.find("Head") >= 0 or bone.find("Neck") >= 0:
			anim.remove_track(t)
			continue
		anim.track_set_path(t, NodePath("%s:%s" % [skel_path, bone]))
		# Compensa el rest pose distinto del rig fuente (misma formula que
		# PlayerController._retarget_rotation_tracks): new = tgt*src^-1*old.
		var src_rest: Quaternion = _preview_idle_rest.get(src_bone, Quaternion.IDENTITY)
		var tgt_idx := skel.find_bone(bone)
		var tgt_rest := skel.get_bone_rest(tgt_idx).basis.get_rotation_quaternion()
		var offset := tgt_rest * src_rest.inverse()
		if offset == Quaternion.IDENTITY:
			continue
		for k in range(anim.track_get_key_count(t)):
			var rot: Quaternion = anim.track_get_key_value(t, k)
			anim.track_set_key_value(t, k, offset * rot)

func _resolve_preview_bone(skel: Skeleton3D, name_in: String) -> String:
	var candidates: Array = [name_in]
	if name_in.begins_with("mixamorig:"):
		candidates.append("mixamorig_" + name_in.substr("mixamorig:".length()))
	elif name_in.begins_with("mixamorig_"):
		candidates.append("mixamorig:" + name_in.substr("mixamorig_".length()))
	var digit_index := name_in.find("mixamorig")
	if digit_index >= 0:
		var after := name_in.substr(digit_index + "mixamorig".length())
		var d_end := 0
		while d_end < after.length() and after[d_end] >= '0' and after[d_end] <= '9':
			d_end += 1
		if d_end > 0 and d_end < after.length() and after[d_end] == '_':
			var bare := after.substr(d_end + 1)
			candidates.append("mixamorig_" + bare)
			candidates.append("mixamorig:" + bare)
	for candidate in candidates:
		if skel.find_bone(candidate) != -1:
			return candidate
	return ""

func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for c in root.get_children():
		var result := _find_animation_player(c)
		if result != null:
			return result
	return null

func _frame_preview(close_up: bool) -> void:
	# Both rigs are fitted to the same height by _fit_char_preview.
	var focus := Vector3(0, .62, 0) if close_up else Vector3.ZERO
	var distance := 1.10 if close_up else 3.0
	_char_preview_cam.look_at_from_position(focus + Vector3.BACK * distance, focus)
	_btn_preview_zoom.text = GameLang.t("Cuerpo entero", "Full body") if close_up else GameLang.t("Ver rostro", "View face")

func _fit_char_preview(model: Node3D, is_saved: bool = false) -> void:
	await get_tree().process_frame
	if not is_instance_valid(model):
		return
	if is_saved:
		_hide_export_helpers(model)
		var smeshes: Array = []
		_collect_meshes(model, smeshes)
		var smin_y := 999999.0
		var smax_y := -999999.0
		for mi2 in smeshes:
			if not is_instance_valid(mi2):
				continue
			var mesh2: MeshInstance3D = mi2 as MeshInstance3D
			if not mesh2.visible:
				continue
			# Skip meshes from gloves source
			if mesh2.get_parent() != null and mesh2.get_parent().get_parent() != null:
				var gp = mesh2.get_parent().get_parent()
				if gp is Node3D and gp.name == "PreviewGlovesSrc":
					continue
			# Skip cloth_hands (gloves mesh reparented to main skeleton)
			if mesh2.name.to_lower() == "cloth_hands":
				continue
			# Skip preview accessories (hat, backpack, knife) — their AABBs
			# are in a different local space and would corrupt the height calc
			if SaveIntegration._is_accessory_mesh(mesh2):
				continue
			# Skip phantom meshes (animation targets with zero scale)
			if mesh2.name.find("default") >= 0:
				continue
			var raw_aabb: AABB = mesh2.get_aabb()
			smin_y = min(smin_y, raw_aabb.position.y)
			smax_y = max(smax_y, raw_aabb.end.y)
		if smin_y < 999999.0 and smax_y > -999999.0:
			var raw_height := smax_y - smin_y
			if raw_height > 0.01:
				var s := 1.9 / raw_height
				model.scale = Vector3.ONE * s
				var mid_y := (smin_y + smax_y) * 0.5
				model.position.y = -mid_y * s
		return
	var meshes: Array = []
	_collect_meshes(model, meshes)
	var min_y := 999999.0
	var max_y := -999999.0
	for mi in meshes:
		if not is_instance_valid(mi):
			continue
		var mesh: MeshInstance3D = mi as MeshInstance3D
		if not mesh.visible:
			continue
		var aabb: AABB = mesh.get_aabb()
		var world_aabb: AABB = mesh.global_transform * aabb
		min_y = min(min_y, world_aabb.position.y)
		max_y = max(max_y, world_aabb.end.y)
	if min_y < 999999.0 and max_y > -999999.0:
		var height := max_y - min_y
		if height > 0.01:
			var s := 1.9 / height
			model.scale = Vector3.ONE * s
			await get_tree().process_frame
			if not is_instance_valid(model):
				return
			min_y = 999999.0
			max_y = -999999.0
			for mi2 in meshes:
				if not is_instance_valid(mi2):
					continue
				var mesh2: MeshInstance3D = mi2 as MeshInstance3D
				if not mesh2.visible:
					continue
				var aabb2: AABB = mesh2.get_aabb()
				var world_aabb2: AABB = mesh2.global_transform * aabb2
				min_y = min(min_y, world_aabb2.position.y)
				max_y = max(max_y, world_aabb2.end.y)
			if min_y < 999999.0:
				var mid_y := (min_y + max_y) * 0.5
				model.position.y = -mid_y

func _collect_meshes(root: Node, result: Array) -> void:
	if root is MeshInstance3D:
		result.append(root)
	for c in root.get_children():
		_collect_meshes(c, result)

func _hide_export_helpers(root: Node) -> void:
	var nl := root.name.to_lower()
	if nl == "cube" or nl.find("placeholder") >= 0 or nl.find("floor") >= 0:
		if root is Node3D:
			(root as Node3D).visible = false
	for c in root.get_children():
		_hide_export_helpers(c)

func _apply_preview_colors(model: Node3D, cfg: Dictionary, meter_units := false) -> void:
	# Remy.glb binds in metres; player_with_clothes.glb binds in centimetres.
	# The garment grow values are tuned in cm, so meter models get 0.01.
	var us := 0.01 if meter_units else 1.0
	var top_val: Variant = cfg.get("top", Color(0.5, 0.5, 0.5))
	var bottom_val: Variant = cfg.get("bottom", Color(0.3, 0.3, 0.3))
	var shoes_color: Color = cfg.get("shoes", Color(0.15, 0.15, 0.15))
	var skin_color: Color = cfg.get("skin", Color(0.8, 0.7, 0.6))
	var camo_tex := _make_camo_texture()
	var meshes: Array = []
	_collect_meshes(model, meshes)
	for mi in meshes:
		var mesh_inst := mi as MeshInstance3D
		var name_lower := mesh_inst.name.to_lower()
		var cloth_kind := MaterialFactory.clothing_kind_for_mesh(mesh_inst.name)
		if name_lower.find("hair") < 0 and not cloth_kind.is_empty():
			if name_lower.find("shoes") >= 0:
				mesh_inst.material_override = MaterialFactory.make_clothing_material("shoes", shoes_color, -999.0, us)
			elif name_lower.find("bottoms") >= 0:
				if bottom_val is String and bottom_val == "camo":
					mesh_inst.material_override = _camo_material(camo_tex, cloth_kind, us)
				else:
					mesh_inst.material_override = MaterialFactory.make_clothing_material("bottom", bottom_val as Color, -999.0, us)
			elif name_lower.find("tops") >= 0:
				if top_val is String and top_val == "camo":
					mesh_inst.material_override = _camo_material(camo_tex, cloth_kind, us)
				else:
					mesh_inst.material_override = MaterialFactory.make_clothing_material("top", top_val as Color, -999.0, us)
			elif name_lower.find("cloth_") >= 0:
				mesh_inst.material_override = MaterialFactory.make_clothing_material(cloth_kind, Color(0.05, 0.05, 0.05), -999.0, us)
			else:
				mesh_inst.material_override = MaterialFactory.make_clothing_material(cloth_kind, Color(0.2, 0.25, 0.12), -999.0, us)
			continue
		# Remy's face and skin share the Body atlas. Eyes, lashes and hair
		# keep their authored inputs for CharacterGrooming; saved characters
		# get their skin tint when the equipment pass chooses the body parts.
		if name_lower == "body":
			var original := mesh_inst.get_active_material(0) as StandardMaterial3D
			var mat := original.duplicate() as StandardMaterial3D if original else StandardMaterial3D.new()
			mat.albedo_color = MaterialFactory.skin_tint(skin_color)
			MaterialFactory.skin_detail(mat)
			mesh_inst.material_override = mat

func _apply_preview_grooming(model: Node3D, cfg: Dictionary) -> void:
	var hair_color: Color = cfg.get("hair", Color(0.2, 0.15, 0.1))
	var preview_style := CharacterGrooming.style_for(str(cfg.get("hair_style", cfg.get("id", cfg.get("name", "")))))
	var preview_stage := 0
	if cfg.get("is_saved", false):
		var saved_pd: Dictionary = SaveIntegration._saved_player_data(self, cfg)
		preview_stage = CharacterGrooming.beard_stage(SaveIntegration._survival_seconds(saved_pd))
		if saved_pd.has("beard_stage"):
			preview_stage = max(preview_stage, int(saved_pd["beard_stage"]))
		var saved_hs := str(saved_pd.get("hair_style", cfg.get("hair_style", "")))
		var saved_cn := str(saved_pd.get("char_name", cfg.get("name", "")))
		if not saved_hs.is_empty():
			preview_style = CharacterGrooming.style_for(saved_hs)
		elif not saved_cn.is_empty():
			preview_style = CharacterGrooming.style_for(saved_cn)
		if not saved_cn.is_empty():
			preview_stage = max(preview_stage, CharacterGrooming.stage_from_identity(saved_cn, SaveIntegration._survival_seconds(saved_pd)))
	CharacterGrooming.apply(model, preview_style, hair_color, preview_stage)
	var beard_mi := model.find_child("GrowingBeard", true, false) as MeshInstance3D
	if beard_mi != null and beard_mi.has_meta("headwear_original_visible"):
		beard_mi.set_meta("headwear_original_visible", preview_stage > 0)
		beard_mi.visible = false

func _camo_material(camo_tex: Texture2D, kind: String, unit_scale: float = 1.0) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_texture = camo_tex
	mat.albedo_color = Color.WHITE
	mat.roughness = 0.8
	MaterialFactory.cloth_detail(mat, kind if not kind.is_empty() else "denim", unit_scale)
	return mat

func _make_camo_texture() -> Texture2D:
	return MaterialFactory.make_camo_texture()
