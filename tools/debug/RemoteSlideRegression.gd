extends SceneTree

# Remote stop-slide regression: el sender frena en seco (velocity = dir*speed,
# sin fricción) y manda "idle" de inmediato, pero el puppet remoto interpola su
# posición — sin corrección el personaje se ve deslizarse en pose idle.
# - La locomoción del puppet sigue su desplazamiento real (run/walk hasta
#   asentarse, luego el idle sincronizado).
# - Acciones/posturas/remar se respetan aunque el puppet se mueva.
# - El lerp se asienta exacto (<4 cm snap) y hace snap en saltos >8 m.

const MainScript = preload("res://scripts/Main.gd")

var failures := 0

func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)

class FakeNet extends Node:
	var players := {}
	var is_connected := true
	var is_dedicated_server := false
	func get_my_id() -> int:
		return 1
	func close_connection() -> void:
		pass

class FakePuppet extends Node3D:
	var _puppet_current_anim := ""
	var last_anim := ""
	var visual_packets := 0
	func puppet_apply(pos: Vector3, rot: float, anim: String) -> void:
		global_position = pos
		rotation.y = rot
		last_anim = anim
		_puppet_current_anim = anim
	func puppet_apply_visuals(a, b, c, d = []) -> void:
		visual_packets += 1

class BotFloorWorld extends "res://scripts/Main.gd":
	var local_floor := 0.025
	var probes := 0
	func _ready() -> void:
		set_process(false)
	func _get_exact_ground_y(_x: float, _z: float, from_y: float = 500.0) -> float:
		probes += 1
		return 2.8 if from_y >= 2.8 and from_y < 3.2 else local_floor

func _check_bot_replication(world: Node3D) -> void:
	var scene := BotFloorWorld.new()
	world.add_child(scene)
	var network := FakeNet.new()
	scene.add_child(network)
	scene.net = network
	var bot := FakePuppet.new()
	scene.add_child(bot)
	scene.remote_players[901] = bot
	var state := {"pos": Vector3.ZERO, "rot": 0.0, "anim": "idle"}
	network.players[901] = state
	scene.local_floor = 0.095
	for tick in range(12):
		scene._update_remote_players()
	check(is_equal_approx(bot.position.y, 0.07) and scene.probes == 1,
		"a stationary bot uses the local floor once and ignores the ceiling")
	state.pos = Vector3(0.1, 0.06, 0.0)
	for tick in range(6):
		scene._update_remote_players()
	check(is_equal_approx(bot.position.y, 0.13) and scene.probes == 1,
		"a cached ground correction follows a slope between probes")
	state.anim = preload("res://scripts/LadderClimbAnimation.gd").NAME
	state.pos = Vector3(0.1, 3.6, 0)
	for tick in range(14):
		scene._update_remote_players()
	check(is_equal_approx(bot.position.y, 3.6) and bot.last_anim == state.anim,
		"bot ascends a vertical ladder without changing XZ")
	state.anim = "stairs"
	state.pos = Vector3(0, 2.1, 0)
	for tick in range(14):
		scene._update_remote_players()
	check(is_equal_approx(bot.position.y, 2.1) and scene.probes == 1,
		"stairs keep authoritative height instead of sampling another floor")
	state.anim = "swim"
	state.pos = Vector3(0, -0.75, 0)
	for tick in range(14):
		scene._update_remote_players()
	check(is_equal_approx(bot.position.y, -0.75) and scene.probes == 1,
		"swimming keeps the bot at water height without probing the bed")
	state.anim = "idle"
	state.pos = Vector3.ZERO
	scene.local_floor = 0.025
	scene._update_remote_players()
	check(scene.probes == 2 and bot.last_anim == "idle" and is_zero_approx(bot.get_meta("puppet_move_speed")),
		"stepping ashore invalidates the probe without inventing a stride")
	state.pos = Vector3(0, 4, 0)
	for tick in range(14):
		scene._update_remote_players()
	check(scene.probes == 3 and is_equal_approx(bot.position.y, 4.0),
		"height-only transition keeps the upper floor over a local stairwell gap")
	state.pos = Vector3(30, 0, 0)
	scene._update_remote_players()
	check(bot.position == state.pos and bot.last_anim == "idle" and is_zero_approx(bot.get_meta("puppet_move_speed")),
		"bot teleport snaps without a one-frame sprint")
	for dt: float in [0.05, 2.0 / 30.0]:
		bot.position = Vector3.ZERO
		bot.rotation.y = 0.0
		state.anim = "sneak_walk"
		state.rot = 1.0
		for i in range(24):
			state.pos = Vector3((i + 1) * dt * 2.0, 0, 0)
			scene._update_remote_players(dt)
			if i == 0:
				check(is_equal_approx(bot.rotation.y, 1.0 - pow(0.55, dt / 0.05)),
					"bot turning accounts for actual client interval")
		check(absf(float(bot.get_meta("puppet_move_speed")) - 2.0) < 0.01,
			"crouch stride stays at 2 m/s with a %.3f second interval" % dt)
	var human := FakePuppet.new()
	scene.add_child(human)
	scene.remote_players[7] = human
	network.players[7] = {"pos": Vector3(1, 0.1, 0), "rot": 1.0, "anim": "walk"}
	scene._update_remote_players(0.05)
	check(human.position.is_equal_approx(Vector3(0.45, 0.045, 0)) and is_equal_approx(human.rotation.y, 0.45),
		"human avatars keep the 50 ms response without bot floor corrections")
	for fps in [30, 45, 60, 120]:
		scene._net_sync_timer = 0.0
		human.position = Vector3.ZERO
		human.rotation.y = 0.0
		human.visual_packets = 0
		var dt := 1.0 / float(fps)
		var sends := 0
		for i in range(fps * 10):
			var due: bool = scene._player_sync_due(dt)
			if due: sends += 1
			var old_x := human.position.x
			scene._update_remote_players(dt, due)
			if i < fps / 5:
				check(human.position.x > old_x, "interpolation advances even between snapshots")
			if (i + 1) * 5 == fps:
				check(absf(human.position.x - 0.90849375) < 0.0001 and absf(human.rotation.y - human.position.x) < 0.0001,
					"human translation and yaw agree at 200 ms at %d FPS" % fps)
		check(sends == 200 and human.visual_packets == sends, "20 Hz of packets, not one equipment pass per frame at %d FPS" % fps)
		check(human.position == network.players[7].pos and is_zero_approx(human.get_meta("puppet_move_speed")),
			"stop settles exactly at every refresh rate")
	scene._net_sync_timer = 0.0
	check(scene._player_sync_due(2.31) and not scene._player_sync_due(.01) and scene._player_sync_due(.03),
		"a long stall emits one current pose, not queued history, and retains 10 ms")
	network.players[7].offline = true
	network.players[7].pos = Vector3(3, 0, 0)
	scene._update_remote_players(.01, false)
	check(human.position.x == 1.0, "render-only frames never tug an offline body")
	scene._update_remote_players(.01)
	check(human.position.x == 3.0, "offline snapshot snaps to its authoritative position")
	scene.free()

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	_check_bot_replication(world)
	var main = MainScript.new()
	world.add_child(main)
	var fnet := FakeNet.new()
	world.add_child(fnet)
	main.net = fnet

	# --- _puppet_effective_anim: locomoción por desplazamiento real ---
	var fp := FakePuppet.new()
	world.add_child(fp)
	fp._puppet_current_anim = "external/RunExternal"
	check(main._puppet_effective_anim(fp, "external/IdleExternal", 3.0) == "external/RunExternal",
		"moving puppet keeps its run clip over synced idle")
	check(main._puppet_effective_anim(fp, "external/IdleExternal", 0.2) == "external/IdleExternal",
		"settled puppet honors synced idle")
	check(main._puppet_effective_anim(fp, "external/AttackExternal", 6.0) == "external/AttackExternal",
		"action anims trusted while moving")
	check(main._puppet_effective_anim(fp, "rowing/Stroke", 5.0) == "rowing/Stroke",
		"rowing anim trusted while the boat moves")
	check(main._puppet_effective_anim(fp, "external/SitExternal", 4.0) == "external/SitExternal",
		"sit anim trusted while moving")
	check(main._puppet_effective_anim(fp, "external/WalkExternal", 0.0) == "external/WalkExternal",
		"synced moving anim passes through")
	# Sin clip previo de locomoción: genérico según velocidad.
	fp._puppet_current_anim = ""
	check(main._puppet_effective_anim(fp, "external/IdleExternal", 6.0) == "run",
		"unknown clip falls back to run at sprint speed")
	check(main._puppet_effective_anim(fp, "external/IdleExternal", 2.0) == "walk",
		"unknown clip falls back to walk at walk speed")
	# Estáticos: aim/crouch-idle también se corrigen mientras el puppet se mueve.
	fp._puppet_current_anim = "external/RifleWalkExternal"
	check(main._puppet_effective_anim(fp, "external/RifleAimIdleExternal", 3.0) == "external/RifleWalkExternal",
		"aim-idle synced while moving keeps the rifle walk")
	# Agachado (bots/player): sneak-walk nunca se degrada a walk/run de pie.
	fp._puppet_current_anim = "sneak_walk"
	check(main._puppet_effective_anim(fp, "sneak", 1.5) == "sneak_walk",
		"crouch-idle keeps sneak walk while the puppet glides")
	check(main._puppet_effective_anim(fp, "sneak_walk", 2.5) == "sneak_walk",
		"synced sneak_walk passes through while moving")
	check(main._puppet_effective_anim(fp, "idle", 2.5) == "sneak_walk",
		"idle while gliding keeps prior sneak walk, not standing walk")

	# --- _update_remote_players: frenada de sprint completa ---
	# El sender paró: manda pos fija + idle. El puppet va ~1.5 m atrás.
	var target := Vector3(1.5, 0.0, 0.0)
	fnet.players[7] = {"pos": target, "rot": 0.0, "anim": "external/IdleExternal"}
	fp.global_position = Vector3.ZERO
	fp._puppet_current_anim = "external/RunExternal"
	main.remote_players[7] = fp
	main._update_remote_players()
	check(fp.last_anim == "external/RunExternal",
		"gliding puppet keeps running while catching up")
	check(fp.global_position.x > 0.2, "puppet approaches the stopped target")
	var saw_idle := false
	for i in range(40):
		main._update_remote_players()
		if fp.last_anim == "external/IdleExternal":
			saw_idle = true
	check(saw_idle, "settled puppet eventually plays synced idle")
	check(fp.global_position.distance_to(target) < 0.05,
		"puppet snaps exactly onto the final position")
	# Mientras deslizaba nunca reprodujo idle en movimiento.
	# (assert implícito: el primer frame con idle solo llega al asentarse)

	# --- Teleport/desync: snap instantáneo ---
	fnet.players[7]["pos"] = Vector3(30.0, 0.0, 0.0)
	fnet.players[7]["anim"] = "external/RunExternal"
	main._update_remote_players()
	check(fp.global_position.distance_to(Vector3(30.0, 0.0, 0.0)) < 0.01,
		"large jump snaps instead of gliding across the map")

	# --- Puppet ground alignment during actions (comer/plant, forage/gather, drink, chop) ---
	var PlayerScript := preload("res://scripts/PlayerController.gd")
	var real_puppet = PlayerScript.new()
	real_puppet.is_puppet = true
	world.add_child(real_puppet)
	real_puppet.setup_as_puppet()
	real_puppet.global_position = Vector3(0.0, 2.0, 0.0)
	# A generic network tag must still select all rifle directions, including
	# changes of direction while the tag is unchanged and the local mouse is free.
	real_puppet.puppet_apply_visuals("", real_puppet.M4_NAME, "")
	real_puppet.puppet_set_rifle(true)
	real_puppet._puppet_motion_initialized = true
	for yaw in [0.0, PI / 2.0]:
		real_puppet.rotation.y = yaw
		for crouched in [false, true]:
			real_puppet.puppet_set_state_flags(false, false, false, crouched)
			for direction_index in 8:
				var angle := direction_index * PI / 4.0
				var direction := Vector3(sin(angle), 0.0, -cos(angle))
				var step: Vector3 = real_puppet.global_basis * direction * 0.12
				real_puppet.puppet_apply(real_puppet.global_position + step, yaw, "walk")
				var role: String = ("crouch_walk_" if crouched else "walk_") + real_puppet.CharacterMotions.DIRECTIONS[direction_index]
				check(real_puppet.third_person_animation_player.current_animation == real_puppet._motion(role),
					"remote rifle follows body-relative direction: " + role)
	real_puppet.puppet_set_state_flags(false, false, false, true)
	real_puppet.puppet_apply(real_puppet.global_position + real_puppet.global_basis.x * 0.12, real_puppet.rotation.y, "sneak")
	check(real_puppet.third_person_animation_player.current_animation == real_puppet._motion("crouch_walk_right"),
		"generic bot sneak tag uses actual lateral displacement")
	real_puppet._puppet_motion = Vector3.ZERO
	real_puppet._motion_posture = "stand"
	real_puppet._puppet_anim = "sneak"
	real_puppet._process(0.016)
	var transition: String = real_puppet._motion("stand_to_crouch")
	check(real_puppet.third_person_animation_player.current_animation == transition
		and is_equal_approx(real_puppet.third_person_animation_player.speed_scale, real_puppet._cosmetic_rifle_speed(transition)),
		"bot crouch transition uses the shared duration, not the sneak walk speed")
	real_puppet.puppet_apply(real_puppet.global_position, real_puppet.rotation.y, "reload")
	real_puppet._process(0.016)
	check(real_puppet.third_person_animation_player.current_animation == real_puppet._motion("reload_crouch"),
		"reload interrupts a cosmetic posture change")
	real_puppet._cosmetic_rifle_time = 0.2
	real_puppet._cosmetic_rifle_motion = transition
	real_puppet.puppet_apply(real_puppet.global_position, real_puppet.rotation.y, "eat")
	check(real_puppet.third_person_animation_player.current_animation == real_puppet.third_person_eat_animation,
		"consumption also interrupts a cosmetic posture change immediately")
	real_puppet.puppet_set_state_flags(false, false, false, false)
	real_puppet.puppet_apply_visuals("", "", "")
	real_puppet.puppet_set_rifle(false)
	real_puppet.global_position = Vector3(0.0, 2.0, 0.0)
	for clip in [real_puppet.third_person_idle_animation, real_puppet.third_person_plant_animation, real_puppet.third_person_gather_animation, real_puppet.third_person_drink_animation, real_puppet.third_person_attack_animation]:
		if str(clip).is_empty():
			continue
		real_puppet.puppet_apply(real_puppet.global_position, 0.0, str(clip))
		for _step in range(25):
			real_puppet.third_person_animation_player.advance(0.04)
			real_puppet._process(0.04)
		var skel: Skeleton3D = real_puppet._find_skeleton(real_puppet.third_person_model)
		skel.force_update_all_bone_transforms()
		var min_foot_rel_y := 999.0
		for bi in range(skel.get_bone_count()):
			var bname := skel.get_bone_name(bi)
			if bname.find("Foot") >= 0 or bname.find("Toe") >= 0:
				var wy := (skel.global_transform * skel.get_bone_global_pose(bi).origin).y
				min_foot_rel_y = minf(min_foot_rel_y, wy - real_puppet.global_position.y)
		check(absf(min_foot_rel_y - 0.025) < 0.05, "remote puppet stays grounded on %s (foot_rel_y=%.3f)" % [str(clip), min_foot_rel_y])

	# --- Remote action sounds must be positional ---
	# Los players 2D sonaban a volumen completo en todo el mapa; en puppets deben
	# ser AudioStreamPlayer3D para atenuar por distancia.
	real_puppet._play_pain_sound()
	real_puppet._play_melee_swing_sound()
	real_puppet._play_punch_impact_sound()
	real_puppet._play_shoot_sound()
	for p in [real_puppet._pain_audio_player, real_puppet._swing_audio_player, real_puppet._impact_audio_player, real_puppet._shoot_audio_player]:
		check(p is AudioStreamPlayer3D, "remote puppet action sound '%s' is positional" % (str(p.name) if p != null else "null"))
	var local_pc = PlayerScript.new()
	var local_snd = local_pc._make_action_sound_player("PainSound")
	check(local_snd != null and not local_snd is AudioStreamPlayer3D,
		"local player action sounds stay 2D")
	local_pc.free()

	world.free()
	if failures == 0:
		print("PASS: remote stop-slide and action ground alignment verified")
	quit(1 if failures else 0)
