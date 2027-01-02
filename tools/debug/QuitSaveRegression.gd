extends SceneTree
## Exercise the live countdown, death timer and window-close notification.
## The menu transition is the only part of the exit path we intercept.

class World extends "res://scripts/Main.gd":
	var returns := 0
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _return_to_inicio() -> void:
		returns += 1

class Actor extends "res://scripts/PlayerController.gd":
	func _create_body() -> void: pass
	func _capture_mouse() -> void: pass

class Notice extends RefCounted:
	var countdown_label = null
	func set_voice_mic_active(_active: bool) -> void: pass
	func show_notice(_message: String) -> void: pass

var failures := 0
var saves

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
	print("PASS: " if ok else "FAIL: ", label)

func _world() -> World:
	var world := World.new()
	root.add_child(world)
	current_scene = world
	world.position = Vector3(10, 0, 20)
	world.player = Actor.new()
	world.add_child(world.player)
	world.player.set_physics_process(false)
	world.player.set_process(false)
	return world

func _key(key: Key, shift := false) -> void:
	for down in [true, false]:
		var event := InputEventKey.new()
		event.pressed = down
		event.keycode = key
		event.shift_pressed = shift
		Input.parse_input_event(event)
	Input.flush_buffered_events()

func _files() -> Array:
	var result := []
	for path in [saves.SAVE_PATH, saves.BACKUP_PATH, saves.TEMP_PATH, SaveSystem.SAVE_PATH]:
		result.append(FileAccess.get_file_as_bytes(path) if FileAccess.file_exists(path) else null)
	return result

func run() -> void:
	saves = root.get_node("SaveGameManager")
	var net = root.get_node("NetworkManager")
	var profile := "QuitSave-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	for suffix in ["", ".linuxbsd", ".windows"]:
		ProjectSettings.set_setting("application/config/custom_user_dir_name" + suffix, profile)
	var directory := OS.get_user_data_dir()
	if net.peer != null or directory.get_file() != profile or ProjectSettings.globalize_path(saves.SAVE_DIR).trim_suffix("/").get_base_dir() != directory or DirAccess.make_dir_absolute(directory) != OK:
		push_error("Expected a new isolated profile without a connection")
		quit(1)
		return
	var legacy := FileAccess.open(SaveSystem.SAVE_PATH, FileAccess.WRITE)
	legacy.store_string("legacy sentinel")
	legacy.close()
	check(saves.save_game({"id": "previous"}, {}) and saves.save_game({"id": "local"}, {}), "private local and backup fixtures")
	var original := _files()
	var world := _world()
	SaveGameHooks.maybe_load_saved_game(world, world.player)
	_key(KEY_Q)
	_key(KEY_Q, true)
	check(not world._quit_active and not world.player.is_sitting, "Neither Q nor sprint-Q can log out")
	_key(KEY_PERIOD, true)
	check(not world._quit_active, "Modified punctuation cannot start logout")
	_key(KEY_PERIOD)
	await process_frame
	await process_frame
	check(world._quit_active and world.player.is_sitting and _files() == original, "starting logout with period writes nothing")
	_key(KEY_ESCAPE)
	check(not world._quit_active and not world.player.is_sitting and world.returns == 0 and _files() == original,
		"Escape restores standing and preserves the save and backup byte for byte")
	world.player.is_sitting = true
	_key(KEY_PERIOD)
	_key(KEY_K)
	check(not world._quit_active and world.player.is_sitting, "K preserves an existing seat")
	world.player.is_sitting = false
	_key(KEY_PERIOD)
	_key(KEY_PERIOD)
	check(not world._quit_active and not world.player.is_sitting, "Period also cancels without Escape")
	_key(KEY_PERIOD)
	await process_frame
	world.player.position = Vector3(3, 2, -4)
	world._process(5.1)
	saves.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(world.returns == 1 and saves.load_game().player.get("pos") == [13.0, 2.0, 16.0], "a confirmed retry saves the final live position")
	check(_files()[1] == original[0], "a second close notification cannot rotate the backup twice")
	world.free()

	world = _world()
	SaveGameHooks.maybe_load_saved_game(world, world.player)
	original = _files()
	_key(KEY_PERIOD)
	await process_frame
	await process_frame
	_key(KEY_ESCAPE)
	world.player.position = Vector3(-8, 1, 5)
	saves.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(saves.load_game().player.get("pos") == [2.0, 1.0, 25.0] and _files()[1] == original[0], "window close still saves after cancelling the countdown")
	world.free()

	# The transport can be gone before the death notice finishes. Neither
	# close_connection() nor the delayed callback may turn this into local death.
	original = _files()
	world = _world()
	world.net = net
	world._mp_session = true
	net.is_host = true
	net.is_connected = true
	world.hud = Notice.new()
	world.player.is_dead = true
	world._on_player_died()
	net.close_connection()
	saves.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	await create_timer(3.2).timeout
	check(world.returns == 1 and _files() == original, "disconnect during the death notice preserves all local files")
	world.free()

	world = _world()
	world.net = net
	world._mp_session = true
	net.connection_failed.connect(world._on_net_connection_lost)
	_key(KEY_PERIOD)
	world.hud = Notice.new()
	world.player.is_dead = true
	world._on_player_died()
	net._on_server_disconnected()
	_key(KEY_ESCAPE)
	await process_frame
	await process_frame
	check(world._scene_quitting and world.returns == 1, "losing the server during logout cannot leave a playable disconnected world")
	await create_timer(3.2).timeout
	check(world.returns == 1 and _files() == original, "overlapping death and shutdown return once without touching local progress")
	world.free()

	world = _world()
	SaveGameHooks.maybe_load_saved_game(world, world.player)
	world.player.is_dead = true
	await world._on_player_died()
	saves.notification(Node.NOTIFICATION_WM_CLOSE_REQUEST)
	check(world.returns == 1 and not saves.has_save() and not FileAccess.file_exists(SaveSystem.SAVE_PATH), "only an actual single-player death clears the test run")
	world.free()
	print("QUIT_SAVE failures=", failures)
	quit(1 if failures else 0)
