extends SceneTree

class TestWorld extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

class TestPlayer extends "res://scripts/PlayerController.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
		set_process_input(false)
	func _apply_character_colors() -> void:
		pass
	func restore_held_item(_item_name: String, _index: int = -1, _item_data: Dictionary = {}) -> void:
		pass

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var player := TestPlayer.new()
	root.add_child(player)
	var failures := 0
	var net := root.get_node("NetworkManager")
	var home := Vector3(-4485, 53.4, 560)
	var newer := Vector3(-1850, 22, 180)
	for stage in ["roster", "menu", "loading"]:
		var world := TestWorld.new()
		world.net = net
		world._mp_session = true
		net.players[net.get_my_id()] = {"pos": home}
		if stage != "roster":
			net.set_client_spawn_pos(home)
		root.add_child(world)
		current_scene = world
		if stage == "loading":
			net.set_client_spawn_pos(newer)
		var start := world._initial_player_position()
		var expected := newer if stage == "loading" else home
		world.player = player
		player.position = start
		world._apply_pending_restore()
		if start != expected or player.position != expected or world._has_received_spawn_pos != (stage != "roster"):
			failures += 1
			push_error("Incorrect initial sector or movement sync during " + stage)
		current_scene = null
		world.free()
	net.players.clear()
	for position in [Vector3(9, 0.5, 6), Vector3(-120, 4, 85), Vector3(258, 2, -264), Vector3(-4485, 53.4, 560)]:
		player.velocity = Vector3(1, -8, 2)
		SaveGameHooks.apply_saved_player_data(player, {"pos": [position.x, position.y, position.z], "rot": 0.75})
		if not player.global_position.is_equal_approx(position):
			failures += 1
			push_error("Saved position overwritten: expected %s, got %s" % [position, player.global_position])
		if player.velocity != Vector3.ZERO or not is_equal_approx(player.rotation.y, 0.75):
			failures += 1
			push_error("Restore must reset velocity and preserve rotation")
	player.free()
	if failures == 0:
		print("PASS: saved positions preserved without modifying player save files")
	quit(1 if failures else 0)
