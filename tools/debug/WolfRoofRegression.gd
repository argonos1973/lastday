extends SceneTree

class World extends "res://scripts/Main.gd":
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass
	func _exit_tree() -> void: pass

class Target extends Node3D:
	var damage := 0.0
	func apply_damage(amount: float, _source: String = "") -> void: damage += amount

class Wolf extends WildlifeController:
	func _ready() -> void: pass
	func _play_wolf_sound(_kind: String) -> void: pass
	func _clamp_flee_goal(start: Vector3, direction: Vector3, distance: float) -> Vector3:
		return start + direction * distance

var failures := 0
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var world := World.new()
	root.add_child(world)
	current_scene = world
	world._military_tent_pos = Vector3(200, 0, 200)
	world._remote_tent_pos = Vector3(-400, 0, -380)
	world._built_shelters.append({"pos": [350.0, 0.0, 350.0]})
	var positions: Array[Vector3] = [Vector3(-340, 0, 280), Vector3(250, 0, -258), world._military_tent_pos, world._remote_tent_pos, Vector3(350, 0, 350)]
	for i in range(world.HOUSE_DATA.size()):
		positions.append(world.HOUSE_DATA[i]["pos"])
		world._server_door_states["Casa abandonada %d Door" % (i + 1)] = true
	var player := Target.new()
	player.name = "Player"
	world.add_child(player)
	var wolf := Wolf.new()
	world.add_child(wolf)
	wolf.set_process(false)
	wolf.animal_type = "wolf"
	wolf._wolf_hunger = 100.0
	wolf._player = player
	for pos in positions:
		check(world._is_pos_wolf_protected(pos), "Roof must protect with open doors at %s" % pos)
		player.position = pos
		wolf.position = pos + Vector3(1, 0, 0)
		for mode in ["local", "connected", "disconnected"]:
			var proxy: bool = mode != "local"
			if proxy: player.add_to_group("net_player_proxy")
			player.set_meta("disconnected", mode == "disconnected")
			player.set_meta("proxy_health", 100.0)
			wolf._chase_cooldown = 0.0
			wolf._state = "chase_player"
			wolf._chase_target = player
			wolf._attack_cooldown = 0.0
			wolf._wolf_ai(0.016)
			check(wolf._state != "chase_player" and wolf._chase_target == null, "Roof cancels an active chase")
			check(player.damage == 0 and player.get_meta("proxy_health") == 100.0, "No damage under roof")
			if proxy: player.remove_from_group("net_player_proxy")
	check(not world._is_pos_wolf_protected(Vector3(90, 0, -90)), "Old tent location must not protect empty ground")
	check(not world._is_pos_wolf_protected(Vector3(600, 0, 600)), "Outdoors remains exposed")
	# Spawn zones are wolf sanctuaries: fresh spawns and parked offline bodies
	# must not be targetable or attackable inside the radius.
	for sz: Vector3 in world._spawn_zones:
		check(world._is_pos_wolf_protected(sz), "Spawn zone must protect at %s" % sz)
		check(world._is_pos_wolf_protected(sz + Vector3(20, 0, 20)), "Spawn zone protects its inner radius at %s" % sz)
	var exposed_zone: Vector3 = world._spawn_zones[0]
	for sz: Vector3 in world._spawn_zones:
		if sz.length() > exposed_zone.length():
			exposed_zone = sz
	var outside := exposed_zone + exposed_zone.normalized() * (world.SPAWN_WOLF_SAFE_RADIUS + 15.0)
	check(not world._is_pos_wolf_protected(outside), "Outside spawn radius stays exposed at %s" % outside)
	var safe_zone: Vector3 = world._spawn_zones[14]
	player.position = safe_zone
	player.set_meta("disconnected", true)
	player.set_meta("proxy_health", 100.0)
	player.damage = 0.0
	wolf.position = safe_zone + Vector3(2, 0, 0)
	wolf._player = player
	wolf._chase_cooldown = 0.0
	wolf._state = "chase_player"
	wolf._chase_target = player
	wolf._attack_cooldown = 0.0
	wolf._wolf_ai(0.016)
	check(wolf._state != "chase_player" and wolf._chase_target == null, "Spawn zone cancels a chase of a disconnected body")
	check(player.damage == 0.0 and player.get_meta("proxy_health") == 100.0, "No damage to a disconnected body inside spawn zone")
	# The spawn sanctuary is victim-specific: it protects loading/fresh players
	# and parked offline bodies, but it must not turn the whole village into a
	# permanent no-wolf zone for an active player.
	var village_pos: Vector3 = world._spawn_zones[0]
	check(not world._is_player_in_house(village_pos), "Village encounter is outdoors")
	for encounter_pos in [village_pos, safe_zone]:
		player.position = encounter_pos
		wolf.position = encounter_pos + Vector3(2.0, 0.0, 0.0)
		for mode in ["local", "connected", "fresh", "loading", "reconnecting", "bot", "disconnected"]:
			player.set_meta("disconnected", mode == "disconnected")
			player.set_meta("protection_timer", 5.0 if mode == "fresh" else 0.0)
			player.set_meta("has_real_pos", mode != "loading")
			player.set_meta("client_live", mode not in ["loading", "reconnecting", "bot"])
			player.set_meta("is_ai_bot", mode == "bot")
			player.set_meta("peer_id", 777)
			if mode != "local": player.add_to_group("net_player_proxy")
			wolf._is_dedicated = mode != "local"
			wolf._player = null
			wolf._resolve_player()
			check((wolf._player == player) == (mode in ["local", "connected", "bot"]),
				"Spawn target selection respects %s victim at %s" % [mode, encounter_pos])
			if mode != "local": player.remove_from_group("net_player_proxy")
		# Start a real strike, then change protection during its wind-up.
		# Only the still-active victim may take damage at contact.
		wolf._is_dedicated = false
		player.set_meta("is_ai_bot", false)
		for at_contact in ["active", "fresh", "loading", "disconnected", "roof"]:
			player.position = encounter_pos
			player.damage = 0.0
			player.set_meta("proxy_health", 100.0)
			player.set_meta("protection_timer", 0.0)
			player.set_meta("disconnected", false)
			player.set_meta("client_live", true)
			wolf._cancel_player_bite()
			wolf._player = player
			wolf._chase_cooldown = 0.0
			wolf._attack_cooldown = 0.0
			wolf._state = "patrol"
			wolf._chase_target = null
			wolf._wolf_ai(0.016)
			check(wolf._state == "chase_player" and wolf._player_bite_pending,
				"Active village player is chased and a bite starts at %s" % encounter_pos)
			check(player.damage == 0.0, "Bite does not damage before its wind-up")
			if at_contact == "fresh": player.set_meta("protection_timer", 5.0)
			if at_contact == "loading":
				player.add_to_group("net_player_proxy")
				player.set_meta("client_live", false)
			if at_contact == "disconnected":
				player.add_to_group("net_player_proxy")
				player.set_meta("disconnected", true)
			if at_contact == "roof":
				world._built_shelters.append({"pos": [encounter_pos.x, encounter_pos.y, encounter_pos.z]})
			for step in range(32):
				wolf._bite_anim_timer = maxf(0.0, wolf._bite_anim_timer - 0.016)
				wolf._wolf_ai(0.016)
			check(not wolf._player_bite_pending, "The bite reaches its contact time")
			check(player.damage == (25.0 if at_contact == "active" else 0.0)
				and player.get_meta("proxy_health") == 100.0,
				"Village bite damages only an active victim, contact state=%s" % at_contact)
			if at_contact in ["loading", "disconnected"]: player.remove_from_group("net_player_proxy")
			if at_contact == "roof": world._built_shelters.pop_back()
	world._built_shelters.clear()
	check(not world._is_pos_wolf_protected(Vector3(350, 0, 350)), "Dismantling shelter removes protection")
	for tent in [{"pos": world._military_tent_pos, "yaw": 35.0}, {"pos": world._remote_tent_pos, "yaw": 120.0}]:
		var origin: Vector3 = tent["pos"]
		var angle := deg_to_rad(float(tent["yaw"]))
		# The synthetic remote tent overlaps a spawn radius. Test shelter with
		# a live, unprotected player, just as at bite contact above.
		player.set_meta("protection_timer", 0.0)
		player.set_meta("disconnected", false)
		player.set_meta("client_live", true)
		check(world._is_wolf_victim_protected(origin + Vector3(0, 0, 5).rotated(Vector3.UP, angle), player), "Rotated tent interior protected")
		check(not world._is_wolf_victim_protected(origin + Vector3(5, 0, 0).rotated(Vector3.UP, angle), player), "Outside tent not protected")
	world.free()
	print("WOLF_ROOF_ERRORS=", failures)
	quit(1 if failures else 0)
