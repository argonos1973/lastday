extends SceneTree

const Fixtures = preload("res://scripts/RowboatRegression.gd")
const CharacterMotions = preload("res://scripts/CharacterMotionLibrary.gd")

var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ", what)
	errors += int(not ok)

func run() -> void:
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.river_segments_data = [{"center": Vector3(250, 0.085, -307), "size": Vector2(150, 90), "yaw": 0.0}]
	# Lecho a -4.2 m: en el centro del lago la flotacion eleva al nadador hasta
	# la lamina en vez de apoyarle sobre el fondo.
	world._create_invisible_collision_box("Ground", Vector3(250, -4.35, -307), Vector3(220, 0.3, 140))
	var actor := Fixtures.TestPlayer.new()
	world.player = actor
	world.add_child(actor)
	await physics_frame
	await physics_frame

	var motions: Dictionary = CharacterMotions.install(actor)
	actor._motion_animations = motions
	check(motions.get("swim") == "motion/swim", "swim clip registered for characters")
	var player: AnimationPlayer = actor.third_person_animation_player
	check(player.has_animation("motion/swim"), "motion/swim exists in the library")
	var clip := player.get_animation("motion/swim")
	check(clip != null and clip.loop_mode == Animation.LOOP_LINEAR, "swim loops")

	actor.global_position = Vector3(250, 0.085 - 1.5, -307)
	actor._water_query_timer = 0.25
	actor._sample_wading_depth(0.0)
	check(actor.is_in_water and actor._water_depth > 0.8,
		"lake centre samples swimmable depth: %.2f" % actor._water_depth)
	check(actor._is_swimming, "swimming starts when water reaches the waist")
	actor._water_depth = 0.85
	actor._update_swimming_state()
	check(actor._is_swimming, "swimming holds through the hysteresis band")
	actor._water_depth = 0.5
	actor._update_swimming_state()
	check(not actor._is_swimming, "swimming ends when the feet stand again")
	actor._water_depth = 0.9
	actor.is_in_water = true
	actor._update_swimming_state()
	actor.is_in_water = false
	actor._water_depth = 0.0
	actor._update_swimming_state()
	check(not actor._is_swimming, "leaving the water ends swimming")

	var puppet := Fixtures.TestPlayer.new()
	world.add_child(puppet)
	puppet._motion_animations = CharacterMotions.install(puppet)
	puppet.is_puppet = true
	await physics_frame
	puppet.puppet_apply(Vector3(250, 0.085 - 1.42, -300), 0.0, "swim")
	check(puppet.third_person_animation_player.current_animation == "motion/swim",
		"remote 'swim' tag resolves to the shared clip")
	var model_y := puppet._compute_skeleton_ground_target_y()
	var expected := 0.085 - PlayerController.SWIM_BODY_DRAFT - puppet.global_position.y
	check(absf(model_y - expected) < 0.01,
		"swimming puppet body floats at the surface line: %.3f" % model_y)
	# Offline bots advance on the 20 Hz state tick, not every render frame.
	puppet.camera.make_current()
	puppet._water_query_timer = .25
	for frame in 120:
		if frame % 6 == 0:
			puppet.puppet_move(puppet.position + Vector3.RIGHT * .1, 0.)
		puppet._process(1. / 120.)
	var waves: Array = world.get_meta("water_contacts", [])
	check(waves.size() >= 2, "20 Hz movement still leaves a wake at 120 FPS")
	var count := waves.size()
	for frame in 90:
		puppet._process(1. / 120.)
	# No frame is drawn in this loop: existing slots cannot expire or be reused.
	check(waves.size() == count, "A stale swim animation does not keep displacing water")
	puppet.puppet_move(puppet.position + Vector3.BACK * 10., 0.)
	puppet._process(.05)
	for frame in 20:
		puppet.puppet_move(puppet.position + Vector3.RIGHT * .004, 0.)
		puppet._process(.05)
	check(waves.size() == count, "Teleporting within the lake and network drift leave no trail")
	for posture in ["is_sitting", "is_sleeping", "is_prone", "is_dead"]:
		puppet.set(posture, true)
		for frame in 12:
			puppet.puppet_move(puppet.position + Vector3.RIGHT * .1, 0.)
			puppet._process(.05)
		check(waves.size() == count, "No spray while " + posture)
		puppet.set(posture, false)
	# A dry-bank correction between depth samples can retain the swim clip.
	puppet._water_query_timer = 0.
	puppet.puppet_move(Vector3(0,.07,0), 0.)
	puppet._process(1. / 120.)
	for frame in 6:
		puppet.puppet_move(puppet.position + Vector3.RIGHT * .02, 0.)
		puppet._process(1. / 120.)
	check(world.get_meta("water_contacts", []).size() == count, "No wake on dry ground before the next depth sample")
	puppet.free()
	actor.free()
	await physics_frame
	await physics_frame
	var manager := SurvivorBotManager.new()
	manager.world = world
	var proxy := Node3D.new()
	world.add_child(proxy)
	var b: Dictionary = {"proxy": proxy, "bot_id": 901, "pos": Vector3(250, -1.335, -307), "rot": 0.0,
		"health": 100.0, "hunger": 95.0, "thirst": 95.0, "energy": 100.0,
		"path": [], "path_idx": 0, "path_timer": 0.0, "stuck_timer": 0.0, "_stuck_count": 0,
		"last_move_pos": Vector3(250, -1.335, -307), "has_rifle": false, "avoid_t": 0.0, "anim": "walk", "_mem": {}}
	proxy.position = b["pos"]
	for i in range(6):
		manager._move_bot_towards(b, Vector3(240, -1.335, -307), 1.0, 0.05, "walk")
	check(str(b["anim"]) == "swim", "bot swims instead of wading at waist depth")
	# y = max(lecho, lamina-1.42): jamas bajo el lecho y a ras de la superficie
	# en agua honda. En el fixture el lecho falso esta a -0.025.
	var gy_expected := manager._ground_y(proxy.position.x, proxy.position.z, proxy.position.y)
	var expected_y := maxf(gy_expected, 0.085 - 1.42)
	check(absf(proxy.position.y - expected_y) < 0.05,
		"bot floats at max(bed, surface-1.42): %.3f" % proxy.position.y)
	proxy.free()
	manager.free()
	print("SwimRegression errors=%d" % errors)
	quit(errors)
