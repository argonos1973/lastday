extends SceneTree
## Use real bot perception, combat ticks and projectiles against the production
## helicopter. The arena only removes map generation and save writes.
const Fixture = preload("res://tools/debug/BotUnderFireRegression.gd")
const Network = preload("res://scripts/RowboatRegression.gd").TestNetwork
const H = preload("res://scripts/RescueHelicopter.gd")

class Arena extends Fixture.CombatWorld:
	var trees_block := false
	func raycast_distant_props(_from: Vector3, to: Vector3) -> Dictionary:
		return {"position":to} if trees_block else {}

var errors := 0
func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	errors += int(not ok)

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	seed(9281)
	var arena := Arena.new()
	root.add_child(arena)
	current_scene = arena
	arena.net = Network.new()
	arena.net.is_connected = false
	arena.net.is_dedicated_server = true
	arena.add_child(arena.net)
	var mgr := Fixture.FireManager.new()
	arena.add_child(mgr)
	mgr.set_process(false)
	mgr.world = arena
	var proxy := Node3D.new()
	arena.add_child(proxy)
	proxy.set_meta("saved_inventory", [{"name":PlayerController.RIFLE_NAME,"type":"weapon_rifle","quantity":1,"durability":100.0}])
	proxy.set_meta("bot_gun_ammo", {"initialized":true,"magazine":5,"reserve":15})
	var b := {"proxy":proxy,"bot_id":903,"faction":"hostile","health":100.0,"energy":100.0,
		"anim":"idle","rot":0.0,"held_item":PlayerController.RIFLE_NAME,"shoot_cooldown":0.0,
		"attack_cooldown":0.0,"path":[],"path_idx":0,"path_timer":0.0,"stuck_timer":0.0,
		"_stuck_count":0,"last_move_pos":Vector3.ZERO,"strafe_timer":0.0,"strafe_dir":1.0,
		"_mem":{"personality":{},"stats":{}}}
	mgr.bots[903] = b
	var craft := H.new()
	craft.boat_id = H.CITY_ID
	arena.helicopters[craft.boat_id] = craft
	craft.position = Vector3(0,8,-20)
	arena.add_child(craft)
	craft.set_physics_process(false)
	craft.set_process(false)
	craft.landed = false
	var pilot := Node3D.new()
	arena.add_child(pilot)
	pilot.position = craft.pilot_position()
	pilot.set_meta("has_real_pos",true)
	pilot.set_meta("peer_id", 2)
	arena.server_proxies[2] = pilot
	pilot.add_to_group("net_player_proxy")
	await physics_frame
	await physics_frame
	check(mgr._find_combat_foe(b) == null, "An empty aircraft is only cover")
	craft.occupant = 2
	check(mgr._find_combat_foe(b) == pilot and mgr._bot_target_torso(pilot) == craft.hull_center(),
		"An occupied aircraft is visible but its pilot owns the relationship")
	arena.trees_block = true
	check(mgr._find_combat_foe(b) == null, "Analytical scenery blocks detection")
	arena.trees_block = false
	b["_truce_peer"] = 2
	b["_truce_t"] = 30.0
	check(mgr._find_combat_foe(b) == null, "No action while a ceasefire is active")
	b["_truce_t"] = 0.0
	b["team_leader_id"] = 2
	check(mgr._find_combat_foe(b) == null, "A pilot in the same team is protected")
	b["team_leader_id"] = 0
	b["faction"] = "friendly"
	check(mgr._find_combat_foe(b) == null, "Friendly pilots are not acquired")
	b["faction"] = "hostile"
	var wall := StaticBody3D.new()
	wall.position = Vector3(0,4,-10)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(15,14,1)
	shape.shape = box
	wall.add_child(shape)
	arena.add_child(wall)
	await physics_frame
	await physics_frame
	check(mgr._find_combat_foe(b) == null and not mgr._bot_fire_rifle_round(b, pilot, 48.0, PlayerController.RIFLE_NAME),
		"Physical cover blocks detection and release")
	wall.queue_free()
	await physics_frame
	await physics_frame
	# Change seats or declare peace between launch and contact. A projectile
	# already in flight cannot hurt the empty craft or a protected occupant.
	var initial := craft.health
	for empty in [true, false]:
		var origin := proxy.position + Vector3.UP
		mgr._bot_launch_projectile(b, origin, origin.direction_to(craft.hull_center()), PlayerController.RIFLE_NAME,
			PlayerController.RIFLE_MUZZLE_SPEED, PlayerController.RIFLE_RANGE, 48, false, "rifle")
		if empty:
			craft.occupant = 0
		else:
			b["_truce_t"] = 20.0
		for i in 6:
			await physics_frame
		check(craft.health == initial, "Occupant and truce rechecked at impact, empty=%s" % empty)
		craft.occupant = 2
		b["_truce_t"] = 0.0
	for tick in 100:
		mgr._bot_aim_decay(b, .05)
		mgr._engage_foe(b, pilot, .05)
		await physics_frame
		if craft.health < initial:
			break
	check(arena.shots == 1 and craft.health < initial and craft.health >= initial - 48.0,
		"Regular combat reaches the aircraft and counts a physical hit once")
	pilot.remove_from_group("net_player_proxy")
	arena.server_proxies.clear()
	arena.player = pilot
	craft.occupant = 1
	check(mgr._find_combat_foe(b) == pilot, "Local solo pilot uses the same visibility rule")
	# The server checks the attacker's reach. One bystander is connected
	# (in both registries), the other only has a persistent body.
	arena.server_proxies[b.bot_id] = proxy
	for id in [3,4]:
		var body := Node3D.new()
		arena.add_child(body)
		body.position = craft.hull_center()+Vector3(4 if id==3 else -4,-.88,0)
		body.set_meta("peer_id",id)
		arena.proxy_by_client_id[str(id)] = body
		if id==3:
			arena.server_proxies[id] = body
	# Finish the same undamaged-at-spawn vehicle using the station duty
	# branch. Ammo, cooldown and reload all come from the normal bot loop.
	b["_overwatch"] = {"post":proxy.global_position}
	var reloaded := false
	for tick in 600:
		b.shoot_cooldown = maxf(0, b.shoot_cooldown - 0.1)
		mgr._bot_aim_decay(b, .1)
		mgr._bot_tick_gun_reload(b, .1)
		mgr._bot_overwatch_fight(b, pilot, .1)
		reloaded = reloaded or b.get("gun_reloading", false)
		await physics_frame
		if craft.destroyed:
			break
	check(craft.health == 0.0 and reloaded and arena.shots > 5, "Successive physical hits deplete the full hull")
	check(craft.destroyed and mgr._find_combat_foe(b) == null, "Lethal hit releases the target while the wreck falls")
	# Halfway through the eight-metre radius, a single blast deals 34 HP.
	for id in [3,4]:
		var body: Node3D = arena.proxy_by_client_id[str(id)]
		check(is_equal_approx(body.get_meta("proxy_health",100.0),66.0) and body.get_meta("saved_health",100.0)==body.get_meta("proxy_health"),
			"Wreck damages and persists bystander %d exactly once" % id)
	mgr.bots.clear()
	arena.queue_free()
	await process_frame
	print("HelicopterBotRegression errors=", errors)
	quit(1 if errors else 0)
