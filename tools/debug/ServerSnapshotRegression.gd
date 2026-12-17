extends SceneTree

class TestWorld extends "res://scripts/Main.gd":
	func _ready():
		set_process(false)
		set_physics_process(false)

class CaptureSave extends Node:
	var gate := Semaphore.new()
	var captured := {}
	var players := {}
	func save_server_game(world: Dictionary, people: Dictionary) -> bool:
		if captured.is_empty():
			gate.wait()
		captured = world.duplicate(true)
		players = people.duplicate(true)
		return true

func _initialize(): call_deferred("run")
func run():
	# Swap the persistence service with a gated in-memory writer. No save files.
	var original := root.get_node("SaveGameManager")
	root.remove_child(original)
	var capture := CaptureSave.new()
	capture.name = "SaveGameManager"
	root.add_child(capture)
	var world := TestWorld.new()
	root.add_child(world)
	world._built_shelters = [{"id": "snapshot_shelter", "pos": Vector3.ZERO, "contents": [{"quantity": 3}]}]
	world._dropped_items = [{"id": "snapshot_bag", "pos": Vector3.ZERO, "contents": [{"quantity": 2}]}]
	world._save_server_world()
	world._built_shelters[0]["contents"][0]["quantity"] = 99
	world._dropped_items[0]["contents"].clear()
	capture.gate.post()
	world._wait_pending_server_save()
	var ok: bool = capture.captured["built_shelters"][0]["contents"][0]["quantity"] == 3
	ok = ok and capture.captured["dropped_items"][0]["contents"].size() == 1
	if not ok:
		push_error("Worker snapshot shared nested world data")

	# Exit the scene with an undispatched save, without the console stop path.
	# Actors and boats have distinct local and world positions until teardown.
	world.net = {"is_host": true, "is_dedicated_server": true, "is_connected": true, "players": {}}
	world.position = Vector3(10, 0, 20)
	var proxy := Node3D.new()
	world.add_child(proxy)
	proxy.set_meta("client_id", "fixture")
	world.server_proxies[42] = proxy
	var boat := preload("res://scripts/Rowboat.gd").new()
	world.add_child(boat)
	world.lake_rowboat = boat
	world._server_save_next_msec = Time.get_ticks_msec() + 60000
	world._save_server_world()
	proxy.position = Vector3(3, 2, -4)
	boat.position = Vector3(7, 0, -11)
	world.free()
	var saved_boat: Dictionary = capture.captured.get("rowboat", {})
	if capture.players.get("fixture", {}).get("pos", []) != [13.0, 2.0, 16.0] \
			or saved_boat.get("x") != 17.0 or saved_boat.get("z") != 9.0:
		push_error("Scene exit lost the final player or boat position")
		ok = false
	capture.free()
	root.add_child(original)
	print("ServerSnapshotRegression: ", "ALL PASS" if ok else "FAIL")
	quit(0 if ok else 1)
