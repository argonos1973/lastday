extends SceneTree
## No map, connection or save. Uses the real mixer and skeleton. To also
## profile twelve avatars run with a renderer, --fixed-fps 60 -- --profile.
## Add --full-rate for an unbudgeted control with the same camera and actors.
const Actor = preload("res://scripts/PlayerController.gd")
const DT := 1.0 / 60.0

class World extends Node3D:
	var hud = null

var errors := 0
var mixed := 0
var poses := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	if not ok:
		push_error(message)
		errors += 1
	else:
		print("PASS ", message)

func _create_avatar(world: Node3D, peer: int) -> Node3D:
	var actor := Actor.new()
	actor.is_puppet = true
	actor.set_meta("peer_id", peer)
	actor.set_meta("is_ai_bot", peer % 2 == 0)
	world.add_child(actor)
	actor.setup_as_puppet()
	actor.puppet_apply_visuals("Camiseta,Pantalones,Zapatillas", "", "Mochila" if peer % 2 else "")
	actor.third_person_animation_player.mixer_applied.connect(func(): mixed += 1)
	actor._spine_skeleton.skeleton_updated.connect(func(): poses += 1)
	return actor

func _run() -> void:
	root.size = Vector2i(1050, 620)
	var world := World.new()
	root.add_child(world)
	current_scene = world
	var camera := Camera3D.new()
	world.add_child(camera)
	camera.position.y = 1.4
	camera.make_current()
	if "--profile" in OS.get_cmdline_user_args():
		await _profile(world)
	else:
		_check_budget(world, camera)
	world.free()
	await process_frame
	print("PUPPET_POSE_ERRORS=", errors)
	quit(1 if errors else 0)

func _check_budget(world: Node3D, camera: Camera3D) -> void:
	# Synchronous ticks. Godot will resume normal idle callbacks only when
	# control returns to the SceneTree; no hardware frame rate dependency.
	var actor = _create_avatar(world, 902)
	var mixer: AnimationPlayer = actor.third_person_animation_player
	var rig: Skeleton3D = actor._spine_skeleton
	actor.puppet_apply(Vector3(0, 0, 65), 0.0, "walk")
	_check(actor._puppet_pose_interval() == .10, "Behind camera uses the off-screen cadence")
	mixed = 0
	var follows := true
	for frame in 19:
		var pos := Vector3(.1 * int(frame / 3), 0, 65)
		if frame % 3 == 0:
			actor.puppet_apply(pos, .25, "walk")
		actor._process(DT)
		follows = follows and actor.position == pos and is_equal_approx(actor.rotation.y, .25)
	_check(follows, "Network positions and rotations arrive even between two pose evaluations")
	_check(mixed > 1 and mixed <= 5, "Off-screen actor evaluates only a few of the 19 frames")
	_check(rig.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_MANUAL, "Modifiers follow the mixer")
	actor.puppet_apply(Vector3(0, 0, -8), 0, "walk")
	actor._process(DT)
	_check(mixer.callback_mode_process == AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_IDLE and
			rig.modifier_callback_mode_process == Skeleton3D.MODIFIER_CALLBACK_MODE_PROCESS_IDLE,
			"Close actors immediately resume both idle callbacks")
	_check(absf(mixer.current_animation_position - 19.0 * DT * 1.08) < .001,
			"All elapsed walking time restored exactly once")
	actor.puppet_apply(Vector3(0, 0, -160), 0, "walk")
	camera.fov = 75
	_check(actor._puppet_pose_interval() > 0.0, "Small projected figures use reduced update rates")
	camera.fov = 2
	_check(actor._puppet_pose_interval() == 0.0, "Zoom restores full rate without moving camera")
	camera.fov = 75
	actor.puppet_apply(Vector3(0, 0, 65), 0, "walk")
	for i in 4:
		actor._process(DT)
	actor.puppet_apply(actor.position, 0, "run")
	actor._process(DT)
	_check(absf(mixer.current_animation_position - DT * 1.24) < .001, "A new clip never inherits elapsed time from the previous one")
	actor.third_person_action_timer = .25
	actor._process(DT)
	_check(actor._puppet_pose_period == 0.0 and is_equal_approx(actor.third_person_action_timer, .25 - DT), "One-shot action and timer run at full rate")
	actor.third_person_action_timer = 0.0
	actor.remove_meta("peer_id")
	_check(actor._puppet_pose_interval() == 0.0, "Preview and warmup rigs are exempt")

func _profile(world: Node3D) -> void:
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	var actors := []
	var full_rate := "--full-rate" in OS.get_cmdline_user_args()
	for i in 12:
		var actor = _create_avatar(world, 902 + i)
		if full_rate:
			actor.remove_meta("peer_id")
		actor.puppet_apply(Vector3(i - 5.5, 0, 45), 0, "walk" if i % 2 else "run")
		actors.append(actor)
	for view in ["behind", "far", "near"]:
		for actor in actors:
			actor.position.z = -12.0 if view == "near" else (-155.0 if view == "far" else 45.0)
		for frame in 36:
			await process_frame
		mixed = 0
		poses = 0
		var samples := PackedInt64Array()
		var last := Time.get_ticks_usec()
		for frame in 180:
			if frame % 3 == 0:
				for i in actors.size():
					var actor = actors[i]
					actor.puppet_apply(actor.position - Vector3(0, 0, .025), 0, "walk" if i % 2 else "run")
			await process_frame
			var now := Time.get_ticks_usec()
			samples.append(now - last)
			last = now
		samples.sort()
		print("REMOTE_PROFILE ", view, " full_rate=", full_rate, " mixed=", mixed, " poses=", poses,
			" median_us=", samples[90], " p95_us=", samples[171],
			" primitives=", int(Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME)))
