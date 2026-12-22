extends SceneTree

const MainScript = preload("res://scripts/Main.gd")
const HUDScript = preload("res://scripts/HUD.gd")
const SurvivalStatsScript = preload("res://scripts/SurvivalStats.gd")
const GameLang = preload("res://scripts/GameLang.gd")

# Lifecycle tests use synthetic input, independently of hardware availability.
class TestHUD extends HUDScript:
	var mic_reason_override := ""
	func _voice_capture_unavailable_reason() -> String: return mic_reason_override

class ProbeVoiceNet extends "res://scripts/NetworkManager.gd":
	var received_voice: Array = []
	func _ready() -> void:
		super._ready()
		voice_packet_received.connect(func(sid: int, sname: String, pcm: PackedByteArray, tid: int, tname: String, gid: String):
			received_voice.append({"sender_id": sid, "sender_name": sname, "size": pcm.size(), "target_id": tid, "target_name": tname, "group_id": gid})
		)
	func _on_connected_to_server() -> void:
		is_connected = true
		var my_id := multiplayer.get_unique_id()
		players[my_id] = {"name": pending_player_name, "char_name": pending_player_name, "pos": SPAWN_POS, "rot": 0.0, "ready": true}
		_register_player.rpc_id(1, my_id, pending_player_name, client_id, _join_password)
		connection_succeeded.emit()

func _make_voice_client(scope_name: String, cid: String, pname: String) -> ProbeVoiceNet:
	var scope := Node.new()
	scope.name = scope_name
	root.add_child(scope)
	var api := MultiplayerAPI.create_default_interface()
	api.root_path = scope.get_path()
	set_multiplayer(api, scope.get_path())
	var c := ProbeVoiceNet.new()
	c.name = "NetworkManager"
	scope.add_child(c)
	c.client_id = cid
	c.pending_player_name = pname
	return c

class TestMain extends MainScript:
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void:
		pass

class DummyInventory extends Node:
	signal changed
	signal condition_changed
	var items: Array = []
	var max_weight := 25.0
	var max_slots := 8
	func get_total_weight() -> float: return 0.0
	func get_stored_count() -> int: return 0

class DummyDayCycle extends Node:
	var time_of_day := 12.0
	func get_hour_text() -> String: return "12:00"
	func get_ambient_temperature() -> float: return 20.0

class DummyPlayer extends Node3D:
	signal prompt_changed(text)
	signal notice(text)
	var is_dead := false
	var is_sleeping := false
	# El panel de instrumentos del helicoptero del HUD consulta estas
	# propiedades del jugador real en cada fotograma; el stand-in las
	# declara en reposo (sin bote, sin vista de vuelo) para ejercitar el
	# mismo camino de ocultacion sin ruido de script.
	var rowing_boat = null
	var _flight_view = null
	var inventory: DummyInventory
	var stats: SurvivalStats
	func _init() -> void:
		inventory = DummyInventory.new()
		add_child(inventory)
		stats = SurvivalStatsScript.new()
		add_child(stats)
	func get_held_item():
		return null

var failures := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error("FAIL: " + label)
	else:
		print("PASS: " + label)

# Espera activa hasta que la condicion se cumpla o se agote el limite.
# Las pausas fijas fallaban en los contenedores de validacion: con las CPUs
# limitadas el procesamiento de red llega tarde y la condicion era cierta
# unos instantes despues de comprobarla. Las comprobaciones negativas
# (lo que no debe llegar) se apoyan en que la entrega positiva del mismo
# envio ya se proceso, y conservan una pequeña ventana de asentamiento.
func _until(cond: Callable, bound := 2.5) -> bool:
	var deadline := Time.get_ticks_msec() / 1000.0 + bound
	while Time.get_ticks_msec() / 1000.0 < deadline:
		if cond.call():
			return true
		await create_timer(0.03).timeout
	return cond.call()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	# Las comprobaciones de texto son en español: el idioma de la interfaz
	# cae al locale del sistema cuando no hay configuracion, y en los
	# contenedores de validacion ese locale es ingles. Fijar espanol con
	# la via que GameLang ofrece a las regresiones hace el texto
	# determinista sin tocar el perfil real del jugador.
	GameLang.config_path = "user://chat_regression_ui.cfg"
	GameLang.save_lang("es")
	var net = root.get_node_or_null("/root/NetworkManager")
	check(net != null, "NetworkManager autoload exists")

	var world := TestMain.new()
	root.add_child(world)
	current_scene = world
	world.net = net

	var player := DummyPlayer.new()
	player.name = "Player"
	world.add_child(player)
	world.player = player

	var day_cycle := DummyDayCycle.new()
	world.add_child(day_cycle)
	world.day_cycle = day_cycle

	var hud := TestHUD.new()
	world.add_child(hud)
	world.hud = hud
	hud.setup(player, day_cycle, world)
	check(hud.chat_target_scroller != null and hud.chat_messages_scroller != null, "Chat uses a horizontal channel selector and scrollable message history")
	check(hud.voice_status_panel != null and hud.voice_status_dot != null, "Voice state has a dedicated status panel and indicator")

	# 1. Con 0 o 1 jugador conectado, el chat NO se abre ni aparece
	net.is_host = true
	net.is_connected = true
	net.is_dedicated_server = false
	net.players = {1: {"name": "Host", "char_name": "Líder"}}
	check(not hud.can_use_chat(), "Chat is disabled when only 1 player is online")
	hud.open_chat()
	check(not hud.chat_open and not hud.chat_panel.visible, "open_chat is ignored when <2 players are online")

	# 2. En [P] Jugadores, hacer clic directamente en el nombre del jugador abre el chat con él (sin botón 'Chatear' separado)
	net.players[7] = {"name": "Jugador_7", "char_name": "Remy"}
	net.players[9] = {"name": "Jugador_9", "char_name": "Alex"}
	hud.toggle_players_list()
	var remy_btn: Button = null
	var has_separate_chatear_btn := false
	for child in hud.players_list_box.get_children():
		if child is Button and (child as Button).text.find("Remy") >= 0:
			remy_btn = child as Button
		if child is Button and (child as Button).text == "Chatear":
			has_separate_chatear_btn = true
	check(remy_btn != null and not has_separate_chatear_btn, "Player name itself is the clickable button (no separate 'Chatear' button)")
	if remy_btn != null:
		remy_btn.pressed.emit()
	check(hud.chat_open and hud.chat_target_peer_id == 7, "Clicking player name directly opens 1-on-1 chat with that player")

	# 3. No existe chat público: enviar sin destinatario ni grupo es rechazado
	net.send_chat_message("Mensaje público sin destinatario", 0, "")
	check(hud._chat_conversations.is_empty(), "Public broadcast (target=0, group='') is rejected")

	# 4. Conversaciones 1-a-1 separadas al hacer clic en el nombre de cada jugador
	net.send_chat_message("Hola Remy", 7, "")
	check(hud._chat_conversations.has("dm_7") and (hud._chat_conversations["dm_7"] as Array).size() == 1, "Direct message to peer 7 stored in dm_7 conversation")
	check(hud.chat_messages_box.get_child_count() == 1 and hud.chat_messages_box.get_child(0) is HBoxContainer, "Text messages render as aligned conversation bubbles")
	hud.set_chat_target(9)
	check(hud._chat_history.is_empty(), "Switching to peer 9 shows peer 9's separate conversation")
	net.send_chat_message("Hola Alex", 9, "")
	check(hud._chat_conversations.has("dm_9") and (hud._chat_conversations["dm_9"] as Array).size() == 1, "Direct message to peer 9 stored in dm_9 conversation")

	# 4b. Un mensaje de bot (ids 901-909) NO hace saltar la ventana de chat:
	# queda guardado en su conversacion pero el panel sigue oculto — se lee
	# al abrir el chat a mano.
	hud.close_chat()
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0
	world._net_receive_chat_message(901, "Carlos", "hola, llevas comida?", 0, "", "")
	check(not hud.chat_panel.visible, "Bot text does not pop the chat window")
	check(hud._chat_conversations.has("dm_901") and str((hud._chat_conversations["dm_901"] as Array).back().get("text", "")) == "hola, llevas comida?",
		"Bot text is stored silently in its own conversation")
	# Un humano sigue haciendo saltar la ventana como antes.
	world._net_receive_chat_message(7, "Remy", "bip bup", 0, "", "")
	check(hud.chat_panel.visible, "Human text still pops the chat window")
	world._net_receive_chat_message(903, "Kael", "¿Hay alguien?", 0, "", "")
	check(hud.chat_target_peer_id == 7 and hud._chat_history.back().text == "bip bup",
		"A silent first contact cannot replace the visible human conversation")
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0

	# 4c. La respuesta del bot SI hace saltar la ventana cuando la conversacion
	# ya la empezo el jugador: convencer escribiendo exige ver la contestacion.
	# Lo que sigue en silencio es el primer contacto no solicitado (ruido de
	# provocaciones y ruegos ambientales), no la conversacion activa.
	hud.close_chat()
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0
	hud.add_chat_message("Líder", "carlos, tienes un momento?", true, true, "Carlos", 901, "")
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0
	world._net_receive_chat_message(901, "Carlos", "dime, te escucho", 0, "", "")
	check(hud.chat_panel.visible, "Bot reply in a conversation the player started pops the chat window")
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0
	# 4d. El primer contacto de OTRO bot sin conversacion sigue en silencio
	world._net_receive_chat_message(903, "Kael", "eh tu, acercate...", 0, "", "")
	check(not hud.chat_panel.visible, "Unsolicited first contact from another bot stays silent")

	# 4e. La respuesta local se genera dentro de send_chat_message y no
	# puede adelantarse al eco de la primera pregunta del jugador.
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0
	var bot_manager := SurvivorBotManager.new()
	world.add_child(bot_manager)
	world.survivor_bot_mgr = bot_manager
	bot_manager.world = world
	var bot_proxy := Node3D.new()
	world.add_child(bot_proxy)
	bot_manager.bots[904] = {"bot_id": 904, "name": "Ataulfo", "proxy": bot_proxy}
	net.players[904] = {"name": "Ataulfo", "is_ai_bot": true}
	net.send_chat_message("¿Quién eres?", 904)
	var dm904: Array = hud._chat_conversations.get("dm_904", [])
	check(dm904.size() == 2 and dm904[0].self and dm904[0].text == "¿Quién eres?"
		and not dm904[1].self and "Ataulfo" in dm904[1].text and hud.chat_panel.visible,
		"The first DM and synchronous bot reply arrive once, in conversation order")
	net.players.erase(904)
	world.survivor_bot_mgr = null
	bot_manager.queue_free()
	bot_proxy.queue_free()
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0
	world._net_receive_chat_message(901, "Carlos", "vale, voy contigo", 0, "", "")
	check(hud.chat_panel.visible, "Bot answer in an open conversation pops the window")
	hud.chat_panel.visible = false
	hud._chat_fade_timer = 0.0

	# 4f. La voz es un canal exclusivamente humano: ni el bot cercano ni el
	# lejano se auto-seleccionan jamas. Sin destinatario humano, V avisa y no abre.
	hud.close_chat()
	hud.chat_target_peer_id = 0
	hud.chat_target_group_id = ""
	var puppet902 := Node3D.new()
	puppet902.set_meta("is_ai_bot", true)
	world.add_child(puppet902)
	puppet902.global_position = player.global_position + Vector3(6.0, 0.0, 0.0)
	world.remote_players[902] = puppet902
	net.players[902] = {"name": "Carlos", "char_name": "Carlos", "is_ai_bot": true}
	hud.open_chat(902)
	check(not hud.chat_mic_btn.visible and "Carlos" in hud.chat_input.placeholder_text,
		"Bot conversations offer text instead of a talk button")
	hud.set_chat_target(7)
	check(hud.chat_mic_btn.visible, "Switching back to a human restores the talk button")
	hud.close_chat()
	hud.chat_target_peer_id = 0
	# Solo quedan bots en linea: el auto-seleccionado de chat cae en el bot
	# (el texto si puede), pero la voz se rechaza porque es un bot.
	net.players[7]["offline"] = true
	net.players[9]["offline"] = true
	hud.set_voice_mic_active(true)
	check(not hud.voice_mic_active,
		"V with only bots online never opens the mic: voice is human-only")
	net.players[7]["offline"] = false
	net.players[9]["offline"] = false
	hud.set_voice_mic_active(false)
	hud.chat_target_peer_id = 0
	hud.chat_target_group_id = ""
	# Con humanos en linea el destinatario automatico es el primer humano y la
	# voz si abre — el canal humano-humano sigue intacto.
	hud.set_voice_mic_active(true)
	check(hud.voice_mic_active and hud.chat_target_peer_id == 7 and not hud._target_is_bot(7),
		"V with humans online opens voice to the first HUMAN peer (7)")
	hud.set_voice_mic_active(false)
	# Con el bot elegido como destinatario de texto, V se rechaza con aviso:
	# el chat de texto sigue funcionando, la voz no.
	hud.chat_target_peer_id = 902
	hud.chat_target_group_id = ""
	hud.set_voice_mic_active(true)
	check(not hud.voice_mic_active,
		"V with a bot as chat target is refused: voice is human-only")
	hud.set_voice_mic_active(false)
	check(hud.chat_target_peer_id == 902,
		"The bot stays selected for TEXT chat after the voice refusal")
	world.remote_players.erase(902)
	puppet902.queue_free()
	hud.chat_target_peer_id = 0
	hud.chat_target_group_id = ""

	# 5. Crear un grupo poniendo solo el nombre del grupo; queda listado para poderse unir después
	hud.open_chat_group_builder()
	check(hud.chat_group_builder_open and hud.chat_group_name_input != null, "Group builder opens with group name input")
	hud.chat_group_name_input.text = "Patrulla Norte"
	hud._confirm_create_chat_group()
	var all_groups: Array = hud._all_chat_groups()
	check(all_groups.size() == 1 and str(all_groups[0].get("name", "")) == "Patrulla Norte", "Group created by name and listed in _all_chat_groups")
	var gid := str(all_groups[0].get("id", "")) if not all_groups.is_empty() else ""
	check(not gid.is_empty() and hud.chat_target_group_id == gid, "Newly created group is selected")

	# 6. Un grupo creado por otro jugador aparece listado y al hacer clic nos unimos a él
	net.sync_chat_group("grp_ext_1", "Supervivientes Sur", [7], ["Remy"])
	check(hud._all_chat_groups().size() == 2 and hud._my_chat_groups().size() == 1, "External group appears in listed groups before joining")
	hud.join_or_select_chat_group("grp_ext_1")
	check(hud._my_chat_groups().size() == 2 and hud.chat_target_group_id == "grp_ext_1", "Clicking listed group joins it and selects it for chat")
	net.send_chat_message("Ya me he unido al grupo", 0, "grp_ext_1")
	check(hud._chat_conversations.has("grp_grp_ext_1") and (hud._chat_conversations["grp_grp_ext_1"] as Array).size() == 1, "Joined player can send and receive messages in the group")

	# 7. Voz por micrófono: toggle_voice_mic, paquetes de voz 1-a-1 y en grupo
	hud.toggle_voice_mic()
	check(hud.voice_mic_active, "toggle_voice_mic activates microphone for active group/player")
	var sample_pkt := PackedByteArray([128, 160, 200, 90, 128])
	net.receive_voice_packet(7, "Remy", sample_pkt, 0, "Supervivientes Sur", "grp_ext_1")
	check(hud._voice_speaking_timers.has(7) and str(hud._voice_speaking_timers[7].get("group", "")) == "Supervivientes Sur", "Incoming group voice packet registers speaker and group in HUD")
	net.receive_voice_packet(9, "Alex", sample_pkt, 1, "Líder", "")
	check(hud._voice_speaking_timers.has(9) and hud._voice_speaking_timers.has(7), "Multiple speakers in group/chat can speak simultaneously without overwriting each other")
	hud._process_voice_chat(0.05)
	check(hud.voice_status_label.visible and hud.voice_status_label.text.find("Remy") >= 0 and hud.voice_status_label.text.find("Alex") >= 0, "HUD voice_status_label displays active microphone and all simultaneous speakers")
	check(hud.voice_status_panel.visible and hud.voice_status_dot.color.r > hud.voice_status_dot.color.g, "Voice panel marks the open microphone in red")
	var voices_before_invalid := hud._voice_speaking_timers.size()
	hud.on_voice_packet_received(11, "Intruso", sample_pkt, 9, "Alex", "")
	check(hud._voice_speaking_timers.size() == voices_before_invalid, "Direct voice addressed to another client is discarded")
	hud.toggle_voice_mic()
	check(not hud.voice_mic_active, "toggle_voice_mic deactivates microphone")
	hud.mic_reason_override = "No se detecta un micrófono. Puedes seguir escuchando a los demás jugadores."
	hud._process_voice_chat(0.05)
	check(not hud.voice_mic_active and hud.voice_status_label.text.find("ESCUCHANDO") >= 0, "A player without a microphone sees listen-only status")
	hud.on_voice_packet_received(7, "Remy", sample_pkt, 0, "Supervivientes Sur", "grp_ext_1")
	check(hud._voice_speaking_timers.has(7), "Listen-only players still receive voice from the group")
	hud.mic_reason_override = ""

	# 8. Salir del chat con el botón Salir [Esc]
	hud.chat_close_btn.pressed.emit()
	check(not hud.chat_open and not hud.chat_input.visible, "Close button exits chat")

	# A disappearing target must not carry the microphone into the UI fallback.
	hud.set_chat_target(7)
	hud.set_voice_mic_active(true)
	world._net_receive_chat_message(901, "Carlos", "Ya llegué al punto.", 0, "", "")
	hud._process_voice_chat(0.05)
	check(hud.voice_mic_active and hud.chat_target_peer_id == 7 and hud._chat_conversations.dm_901.back().text == "Ya llegué al punto.",
		"A delayed reply in an existing bot thread stays readable without interrupting human voice")
	hud._mic_out_buffer = sample_pkt.duplicate()
	net.players[7]["offline"] = true
	hud._process_voice_chat(0.05)
	check(not hud.voice_mic_active and hud._mic_out_buffer.is_empty(), "Disconnect mutes capture and discards pending audio")
	check(hud.chat_target_peer_id == 9, "Text chat can still fall back without transferring the microphone")
	net.players[7]["offline"] = false
	hud.set_chat_target(7)
	hud.set_voice_mic_active(true)
	net.players[7]["offline"] = true
	hud._refresh_chat_target_ui()
	check(not hud.voice_mic_active, "UI refresh before audio processing also mutes a disconnected target")
	net.players[7]["offline"] = false

	# Losing group membership and explicit conversation changes clear capture.
	hud.set_chat_group("grp_ext_1")
	hud.set_voice_mic_active(true)
	net.chat_groups["grp_ext_1"]["members"] = [7]
	hud._process_voice_chat(0.05)
	check(not hud.voice_mic_active, "Losing group membership mutes instead of falling back to a DM")
	hud.set_chat_target(7)
	hud.set_voice_mic_active(true)
	hud._mic_out_buffer = sample_pkt.duplicate()
	hud.set_chat_target(9)
	check(not hud.voice_mic_active and hud._mic_out_buffer.is_empty(), "Changing conversation discards audio captured for the previous recipient")

	# An incoming text can retarget a closed chat without refreshing its UI.
	hud.set_chat_target(7)
	hud.set_voice_mic_active(true)
	hud.add_chat_message("Alex", "Hola", false, true, "Líder", 9, "")
	hud._dispatch_voice_packet(sample_pkt)
	check(not hud.voice_mic_active, "Dispatch rejects audio after an incoming text changes the conversation")

	# Exercise stop() without opening a real microphone or touching saves.
	hud.set_chat_target(7)
	hud.set_voice_mic_active(true)
	hud._mic_player = AudioStreamPlayer.new()
	hud._mic_player.stream = AudioStreamGenerator.new()
	hud.add_child(hud._mic_player)
	hud._mic_player.play()
	hud._mic_out_buffer = sample_pkt.duplicate()
	player.is_dead = true
	hud._process_voice_chat(0.05)
	check(not hud.voice_mic_active and not hud._mic_player.playing and hud._mic_out_buffer.is_empty(), "Death stops audio input and discards pending audio")
	hud.toggle_voice_mic()
	check(not hud.voice_mic_active, "Dead player cannot restart the microphone")
	player.is_dead = false
	world.game_over = true
	hud.toggle_voice_mic()
	check(not hud.voice_mic_active, "Game-over blocks capture even before the player dead flag updates")
	world.game_over = false
	hud.set_voice_mic_active(true)
	check(hud.voice_mic_active, "A living player can explicitly enable voice again")
	world.game_over = true
	world._on_player_died() # Reentrant death path returns before save/scene work.
	check(not hud.voice_mic_active, "Death handler immediately mutes even when game-over is already set")

	hud._mic_player.stream = null
	# Let the audio server retire the stopped test playback before shutdown.
	await create_timer(0.1).timeout

	# 9. Prueba end-to-end del pipeline de Audio (AudioEffectCapture -> 12kHz PCM -> AudioStreamGeneratorPlayback)
	# Exige un driver de audio real: los contenedores de validacion arrancan
	# el juego con el driver Dummy, que no mezcla dispositivos, y alli la
	# captura no puede validarse — se anota la omision en lugar de fingirla.
	if DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() == "Dummy":
		print("SKIP: la captura de microfono exige un driver de audio real (driver Dummy activo)")
	if DisplayServer.get_name() != "headless" and AudioServer.get_driver_name() != "Dummy":
		world.game_over = false
		player.is_dead = false
		hud._mic_player.queue_free()
		hud._mic_player = null
		hud._mic_capture = null
		hud.set_process(false)
		hud.set_chat_target(7)
		hud.set_voice_mic_active(true)
		var bus_idx := AudioServer.get_bus_index("VoiceMicCapture")
		check(bus_idx >= 0 and not AudioServer.is_bus_mute(bus_idx) and AudioServer.get_bus_volume_db(bus_idx) <= -79.0, "Real audio bus VoiceMicCapture is active for effect processing and silenced at output")
		check(hud._mic_capture != null and hud._mic_player != null, "Real AudioEffectCapture and microphone player initialized")
		var dispatched_packets: Array = []
		# Inyectamos un tono sinusoidal de 440 Hz en el bus VoiceMicCapture para probar la captura real y el submuestreo a 12 kHz
		var synth := AudioStreamPlayer.new()
		synth.bus = "VoiceMicCapture"
		var sgen := AudioStreamGenerator.new()
		sgen.mix_rate = AudioServer.get_mix_rate()
		sgen.buffer_length = 0.35
		synth.stream = sgen
		hud.add_child(synth)
		synth.play()
		var spb := synth.get_stream_playback() as AudioStreamGeneratorPlayback
		var srate := AudioServer.get_mix_rate()
		# El tono se alimenta de forma sostenida durante toda la ventana: en
		# contenedores sin reloj de audio real la mezcla puede arrancar con
		# retraso, y una inyeccion unica de 0,25 s quedaba fuera de la
		# ventana de captura aunque el pipeline funcionara bien.
		var tone_idx := 0
		for i in range(int(srate * 0.25)):
			var s := sin(TAU * 440.0 * float(tone_idx) / srate) * 0.65
			spb.push_frame(Vector2(s, s))
			tone_idx += 1
		for _step in range(20):
			var free := spb.get_frames_available()
			var chunk: int = mini(free, int(srate * 0.05))
			for i in range(chunk):
				var s2 := sin(TAU * 440.0 * float(tone_idx) / srate) * 0.65
				spb.push_frame(Vector2(s2, s2))
				tone_idx += 1
			await create_timer(0.03).timeout
			if hud._mic_capture != null and hud._mic_capture.get_frames_available() > 0:
				var frames: PackedVector2Array = hud._mic_capture.get_buffer(hud._mic_capture.get_frames_available())
				var step := maxf(AudioServer.get_mix_rate(), hud.VOICE_SAMPLE_RATE) / hud.VOICE_SAMPLE_RATE
				var f_idx := 0.0
				var pkt := PackedByteArray()
				while int(f_idx) < frames.size() and pkt.size() < hud.VOICE_PACKET_SAMPLES:
					var fr: Vector2 = frames[int(f_idx)]
					var mono := clampf((fr.x + fr.y) * 0.5, -1.0, 1.0)
					pkt.append(clampi(int(round(mono * 127.0 + 128.0)), 0, 255))
					f_idx += step
				if pkt.size() >= 100:
					dispatched_packets.append(pkt)
		synth.stop()
		synth.queue_free()
		check(dispatched_packets.size() >= 1, "AudioEffectCapture captures real waveform from VoiceMicCapture bus")
		if not dispatched_packets.is_empty():
			var pkt0: PackedByteArray = dispatched_packets[0]
			var min_v := 255
			var max_v := 0
			for b in pkt0:
				min_v = mini(min_v, int(b))
				max_v = maxi(max_v, int(b))
			check(min_v < 90 and max_v > 165, "Captured 12kHz PCM packet carries real dynamic range (min=%d, max=%d)" % [min_v, max_v])
			# Ahora inyectamos ese paquete capturado en el reproductor de voz receptor
			hud.on_voice_packet_received(7, "Remy", pkt0, 1, "Líder", "")
			var rx_player: AudioStreamPlayer = hud._voice_players.get(7)
			check(rx_player != null and rx_player.playing, "Real AudioStreamGenerator player starts playing incoming voice packet")
			hud.set_voice_mic_active(false)
			for burst in range(40):
				hud.on_voice_packet_received(7, "Remy", pkt0, 1, "Líder", "")
			var playback: AudioStreamGeneratorPlayback = hud._voice_playbacks[7]
			var queued := int(rx_player.get_meta("voice_capacity")) - playback.get_frames_available()
			check(queued <= 3600, "Delayed voice bursts cannot accumulate over 300ms of latency (queued=%d capacity=%s available=%d)" % [queued,rx_player.get_meta("voice_capacity"),playback.get_frames_available()])
			hud._process_voice_chat(0.6)
			check(not rx_player.playing and not hud._voice_playbacks.has(7), "Inactive speaker stops mixing silence")
			hud.on_voice_packet_received(7, "Remy", pkt0, 1, "Líder", "")
			check(rx_player.playing and hud._voice_players[7] == rx_player, "Next phrase resumes the same player with fresh playback")
			hud._mic_gate_tail = 0
			check(not hud._voice_gate_accepts_packet(0.0), "Silence does not open voice gate")
			check(hud._voice_gate_accepts_packet(0.1), "Speech opens voice gate")
			var soft_tail := true
			for packet in range(4):
				soft_tail = hud._voice_gate_accepts_packet(0.005) and soft_tail
			check(soft_tail and not hud._voice_gate_accepts_packet(0.0), "Gate preserves 200ms of soft endings then closes")

		hud.set_voice_mic_active(false)
		await create_timer(0.1).timeout

	world.queue_free()
	await process_frame

	# 10. Prueba de red ENet real (Servidor + 3 Clientes: voz 1-a-1 y voz en grupo multi-emisor)
	net.close_connection()
	var host_ok: bool = net.host_game()
	check(host_ok, "Real ENet test server started via host_game()")
	if host_ok:
		net.is_dedicated_server = true
		net.world_ready = true
		var cli_a := _make_voice_client("VoiceCliA", "cid_va", "Remy")
		var cli_b := _make_voice_client("VoiceCliB", "cid_vb", "Alex")
		var cli_c := _make_voice_client("VoiceCliC", "cid_vc", "Sara")
		cli_a.join_game("127.0.0.1")
		cli_b.join_game("127.0.0.1")
		cli_c.join_game("127.0.0.1")
		await _until(func(): return cli_a.is_connected and cli_b.is_connected and cli_c.is_connected, 4.0)
		var id_a := cli_a.multiplayer.get_unique_id() if cli_a.is_connected else 0
		var id_b := cli_b.multiplayer.get_unique_id() if cli_b.is_connected else 0
		var id_c := cli_c.multiplayer.get_unique_id() if cli_c.is_connected else 0
		check(cli_a.is_connected and cli_b.is_connected and cli_c.is_connected, "3 real ENet clients connected and registered (%d, %d, %d)" % [id_a, id_b, id_c])

		# 10a. Voz 1 a 1 sobre ENet: Remy (A) habla con Alex (B) -> solo B recibe el audio, C no recibe nada
		var voice_dm := PackedByteArray()
		voice_dm.resize(600)
		voice_dm.fill(180)
		for attempt in 5:
			cli_a.send_voice_packet.rpc_id(1, voice_dm, id_b, "")
			if await _until(func(): return cli_b.received_voice.size() >= 1, 0.8):
				break
		check(cli_b.received_voice.size() >= 1 and int(cli_b.received_voice[0]["sender_id"]) == id_a and int(cli_b.received_voice[0]["size"]) == 600, "ENet 1-on-1 voice packet delivered from Remy to Alex")
		check(cli_c.received_voice.is_empty() and cli_a.received_voice.is_empty(), "ENet 1-on-1 voice packet is completely isolated from third-party client Sara")

		# 10b. Voz en grupo sobre ENet: Remy (A) crea el grupo 'Radio Alfa', aparece listado en B y C; Alex (B) se une, Sara (C) no se une
		cli_a.create_chat_group.rpc_id(1, "Radio Alfa")
		await _until(func(): return cli_b.chat_groups.size() == 1 and cli_c.chat_groups.size() == 1)
		check(cli_b.chat_groups.size() == 1 and cli_c.chat_groups.size() == 1, "Created group 'Radio Alfa' is broadcast and listed to all online clients")
		var radio_gid := str(cli_b.chat_groups.keys()[0])
		cli_b.join_chat_group.rpc_id(1, radio_gid)
		await _until(func(): return net.chat_groups.has(radio_gid) and (net.chat_groups[radio_gid].get("members", []) as Array).has(id_b))
		var g_members: Array = net.chat_groups[radio_gid].get("members", [])
		check(g_members.has(id_a) and g_members.has(id_b) and not g_members.has(id_c), "Alex joined 'Radio Alfa' while Sara remains outside the group")

		# Ambos miembros del grupo (Remy y Alex) hablan en el grupo -> ambos se escuchan y Sara (C) no escucha nada.
		# Los paquetes de voz son unreliable_ordered: en el loopback in-process un paquete suelto se
		# puede perder, y en un anfitrion lento la perdida deja de ser excepcional. En produccion el
		# stream manda ~20 paquetes/s y perder uno es irrelevante, asi que el envio se repite acotado
		# hasta que uno llega — lo que se verifica es la entrega, el destinatario y el aislamiento,
		# no la supervivencia de un paquete individual.
		cli_a.received_voice.clear()
		cli_b.received_voice.clear()
		cli_c.received_voice.clear()
		# Even if an old group includes a bot, only the human listener receives audio.
		net.players[id_c]["is_ai_bot"] = true
		g_members.append(id_c)
		for attempt in 5:
			cli_a.send_voice_packet.rpc_id(1, voice_dm, 0, radio_gid)
			if await _until(func(): return cli_b.received_voice.size() >= 1, 0.8):
				break
		check(cli_b.received_voice.size() >= 1 and int(cli_b.received_voice[0]["sender_id"]) == id_a and str(cli_b.received_voice[0]["group_id"]) == radio_gid, "Group member Alex receives Remy's group voice packet over ENet")
		check(cli_c.received_voice.is_empty(), "An AI member never receives group voice")
		g_members.erase(id_c)
		net.players[id_c].erase("is_ai_bot")
		for attempt in 5:
			cli_b.send_voice_packet.rpc_id(1, voice_dm, 0, radio_gid)
			if await _until(func(): return cli_a.received_voice.size() >= 1, 0.8):
				break
		check(cli_a.received_voice.size() >= 1 and int(cli_a.received_voice[0]["sender_id"]) == id_b and str(cli_a.received_voice[0]["group_id"]) == radio_gid, "Group member Remy simultaneously receives Alex's group voice packet over ENet")
		# Sara (no miembro) intenta enviar voz al grupo -> el servidor lo bloquea.
		# Comprobacion negativa: los conteos de los miembros quedan como estaban, Sara sigue en cero
		# y la ventana de asentamiento descarta que el paquete rechazado aun este en transito.
		var members_before := cli_a.received_voice.size() + cli_b.received_voice.size()
		cli_c.send_voice_packet.rpc_id(1, voice_dm, 0, radio_gid)
		await create_timer(0.5).timeout
		check(cli_c.received_voice.is_empty() and cli_a.received_voice.size() + cli_b.received_voice.size() == members_before, "Non-member Sara receives 0 voice packets and her rejected send reaches no member")
		# 10c. Voz dirigida a un superviviente IA: el servidor la descarta en silencio —
		# el canal de voz es exclusivamente humano y el bot no tiene peer real alguno.
		net.players[902] = {"name": "Carlos", "char_name": "Carlos", "is_ai_bot": true, "offline": false}
		var pre_bot := cli_a.received_voice.size() + cli_b.received_voice.size() + cli_c.received_voice.size()
		for attempt in 3:
			cli_a.send_voice_packet.rpc_id(1, voice_dm, 902, "")
		await create_timer(0.5).timeout
		check(cli_a.received_voice.size() + cli_b.received_voice.size() + cli_c.received_voice.size() == pre_bot,
			"Voice targeted at AI bot 902 is dropped by the server and reaches nobody")
		net.players.erase(902)

		for cli in [cli_a, cli_b, cli_c]:
			cli.close_connection()
			cli.get_parent().queue_free()
		net.close_connection()
		await process_frame

	print("failures=%d" % failures)
	quit(1 if failures > 0 else 0)
