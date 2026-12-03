extends SceneTree
## Windowed: Godot --path . --script tools/debug/ShotgunPresentationPreview.gd -- --out=/absolute/path
## Uses the real local equipment, skeleton modifier and ADS CanvasLayer, not a substitute sight camera.

const Storage = preload("res://tools/debug/RifleStorageRegression.gd")
const Pump = preload("res://scripts/Shotgun.gd")
var actor := Storage.Actor.new()
var world := Storage.World.new()
var view := Camera3D.new()
var out := "res://build/tmp/bombeo"
var clipper: AnimationPlayer
var skel: Skeleton3D
var failures := 0
var record_motion := false

func _initialize() -> void:
	call_deferred("run")

func capture(label: String) -> void:
	await process_frame
	await RenderingServer.frame_post_draw
	var err := root.get_texture().get_image().save_png(out.path_join(label + ".png"))
	if err != OK:
		push_error("Capture %s: %s" % [label, error_string(err)])
		failures += 1

func shot(label: String, focus: Vector3, from: Vector3, height: float) -> void:
	view.size = height
	view.look_at_from_position(focus + from.normalized() * 4.0, focus, Vector3.UP)
	view.make_current()
	await capture(label)

func pose(role: String, phase := 0.35, aiming := false) -> void:
	var clip := actor._rifle_fire_animation if role == "fire_stand" else actor._motion(role)
	if role == "unarmed_idle":
		clip = actor.third_person_idle_animation
	if clip.is_empty() or not clipper.has_animation(clip):
		push_error("Missing preview pose: " + role)
		failures += 1
		return
	actor.is_crouching = role.begins_with("crouch")
	actor.is_prone = role.begins_with("prone")
	actor.is_sprinting = role.begins_with("run")
	actor._is_aiming = aiming
	clipper.play(clip, 0.0)
	clipper.speed_scale = 0.0
	clipper.seek(clipper.get_animation(clip).length * phase, true)
	actor._update_puppet_ground_alignment(1.0)
	for frame in 4:
		clipper.advance(0.0)
		actor._update_rifle_visuals(1.0 / 30.0)
		await process_frame

func bone(suffix: String) -> Vector3:
	return skel.to_global(skel.get_bone_global_pose(skel.find_bone("mixamorig_" + suffix)).origin)

func views(prefix: String) -> void:
	var neck := bone("Neck")
	var upper := neck + Vector3(0.0, -0.20, -0.38)
	var right := actor._rifle_weapon_offset.to_global(actor._rg_right_knuckle)
	var left := actor._rifle_weapon_offset.to_global(actor._rg_left_knuckle)
	await shot(prefix + "-frente", upper, Vector3(0, 0.08, -1), 1.50)
	await shot(prefix + "-perfil", upper, Vector3(1, 0.05, 0), 1.50)
	await shot(prefix + "-reverso", upper, Vector3(-1, 0.10, -0.05), 1.50)
	await shot(prefix + "-tres-cuartos", upper - Vector3.UP * 0.05, Vector3(0.65, 0.20, -1), 1.65)
	await shot(prefix + "-hombro", upper, Vector3(0.47, 0.33, 1), 1.15)
	await shot(prefix + "-desde-arriba", upper, Vector3(0.05, 1, 0.12), 1.35)
	await shot(prefix + "-mano-derecha", right, Vector3(0.65, 0.28, -0.9), 0.50)
	await shot(prefix + "-mano-izquierda", left, Vector3(-0.9, -0.12, -0.5), 0.48)
	await shot(prefix + "-cuerpo-perfil", (bone("Head") + bone("LeftFoot")) * 0.5, Vector3(1, 0.08, -0.08), 2.85)

func motion_preview() -> void:
	var directory := out.path_join("movimiento")
	DirAccess.make_dir_recursive_absolute(directory)
	var label := Label.new()
	label.position = Vector2(22, 18)
	label.add_theme_font_size_override("font_size", 22)
	label.add_theme_constant_override("outline_size", 5)
	label.add_theme_color_override("font_outline_color", Color("#182025"))
	root.add_child(label)
	var frame_index := 0
	for segment in [
		["stand_idle", "En las manos", 45, false, 2.85],
		["walk_forward", "Caminar", 60, false, 2.85],
		["run_forward", "Correr", 60, false, 2.85],
		["stand_aim_idle", "Apuntar", 60, true, 1.65],
		["fire_stand", "Gesto de disparo y corredera", 60, true, 1.65],
		["reload_stand", "Recarga", 66, false, 1.65],
		["crouch_idle", "Agachado", 45, false, 2.50],
		["prone_idle", "Tumbado", 45, false, 2.20],
	]:
		var role: String = segment[0]
		label.text = segment[1]
		actor._is_firing = role == "fire_stand"
		await pose(role, 0.0, segment[3])
		var clip: Animation = clipper.get_animation(clipper.current_animation)
		var cycle: Tween
		for frame in int(segment[2]):
			if actor._is_firing and frame % 30 == 0:
				Pump.cycle(actor)
				cycle = actor._rifle_model.find_child("pump", true, false).get_meta("pump_tween")
				cycle.pause()
			if cycle != null and cycle.is_valid():
				cycle.custom_step(1.0 / 30.0)
			clipper.seek(fmod(float(frame) / 30.0, clip.length), true)
			actor._update_puppet_ground_alignment(1.0 / 30.0)
			actor._update_rifle_visuals(1.0 / 30.0)
			var focus := (bone("Head") + bone("LeftFoot")) * 0.5
			if float(segment[4]) < 2.0:
				focus = (actor._rifle_muzzle.global_position + actor._rifle_stock_ref.global_position) * 0.5 + Vector3.UP * 0.12
			view.size = segment[4]
			view.look_at_from_position(focus + Vector3(3.5, 0.9, -2), focus)
			view.make_current()
			await process_frame
			await RenderingServer.frame_post_draw
			if root.get_texture().get_image().save_png(directory.path_join("motion_%04d.png" % frame_index)) != OK:
				failures += 1
			frame_index += 1
	actor._is_firing = false
	label.free()
	print("MOTION frames=", frame_index, " fps=30")

func equip(item_name: String) -> bool:
	var slot := actor._find_free_back_slot()
	if slot < 0 or not actor.receive_pickup_item(Item.create(item_name, "weapon_rifle", 3.0)) \
			or not actor.use_back_item(slot) or actor._held_rifle_name() != item_name:
		push_error("Cannot equip " + item_name)
		failures += 1
		return false
	return true

func ads(label: String) -> void:
	actor._is_aiming = false
	actor.camera.make_current()
	actor._toggle_aim()
	if not is_instance_valid(actor._scope_overlay):
		push_error("Missing real ADS overlay: " + label)
		failures += 1
		return
	await create_timer(0.25).timeout
	await capture(label)
	print("ADS ", label, " model=", actor._mounted_rifle_item, " overlay=", is_instance_valid(actor._scope_overlay))
	actor._toggle_aim()
	view.make_current()
	await process_frame

func portrait() -> void:
	var panel := preload("res://scripts/SurvivalInventory.gd").new()
	panel.player = actor
	panel.equipment = VBoxContainer.new()
	panel.add_child(panel.equipment)
	world.add_child(panel)
	panel.set_process(false)
	panel.size = Vector2(420, 360)
	panel.update_portrait()
	panel.equipment.add_child(panel.portrait)
	for frame in 4:
		await process_frame
	panel._position_portrait_camera()
	await RenderingServer.frame_post_draw
	if panel.portrait._viewport.get_texture().get_image().save_png(out.path_join("inventario.png")) != OK:
		failures += 1
	panel.free()

func stage() -> void:
	var env := WorldEnvironment.new()
	env.environment = Environment.new()
	env.environment.background_mode = Environment.BG_COLOR
	env.environment.background_color = Color("#67777b")
	env.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color = Color("#e0edff")
	env.environment.ambient_light_energy = 0.85
	world.add_child(env)
	var key := DirectionalLight3D.new()
	key.rotation_degrees = Vector3(-52, -140, 0)
	key.light_energy = 1.05
	key.shadow_enabled = true
	world.add_child(key)
	var rim := DirectionalLight3D.new()
	rim.rotation_degrees = Vector3(-35, 30, 0)
	rim.light_color = Color("#ffddbf")
	rim.light_energy = 0.45
	world.add_child(rim)
	var floor_mesh := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(120, 120)
	floor_mesh.mesh = plane
	var floor_mat := StandardMaterial3D.new()
	floor_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	floor_mat.albedo_color = Color("#526367")
	floor_mesh.material_override = floor_mat
	world.add_child(floor_mesh)

func run() -> void:
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--out="):
			out = arg.trim_prefix("--out=")
		if arg == "--motion":
			record_motion = true
	if DisplayServer.get_name() == "headless" or DirAccess.make_dir_recursive_absolute(out) != OK:
		push_error("This preview needs a window and a writable output directory")
		quit(1)
		return
	root.size = Vector2i(1280, 720)
	root.add_child(world)
	current_scene = world
	stage()
	world.add_child(view)
	view.projection = Camera3D.PROJECTION_ORTHOGONAL
	actor.name = "Player"
	world.add_child(actor)
	actor.stats = SurvivalStats.new()
	actor.add_child(actor.stats)
	actor.inventory = Inventory.new()
	actor.add_child(actor.inventory)
	actor.hands = PlayerHands.new()
	actor.add_child(actor.hands)
	actor.setup_as_puppet()
	actor.is_puppet = false
	actor.inventory.changed.connect(actor._on_inventory_changed)
	for clothing in ["Camiseta", "Pantalones", "Zapatos"]:
		actor.equip_clothing(clothing)
	clipper = actor.third_person_animation_player
	skel = actor._find_skeleton(actor.third_person_model)
	actor.camera = Camera3D.new()
	actor.add_child(actor.camera)
	actor.camera.position = Vector3(0, 1.65, 0)
	view.make_current()
	var model: Node3D = load(Pump.MODEL).instantiate()
	world.add_child(model)
	model.position = Vector3(3, 0.8, 0)
	actor.hide()
	await shot("objeto", model.position + Vector3(0, 0, 0.17), Vector3(1, 0.28, 0.13), 0.78)
	actor.show()
	model.free()
	if not equip(Pump.NAME):
		quit(1)
		return
	await pose("stand_idle")
	await portrait()
	await shot("cuerpo-entero", (bone("Head") + bone("LeftFoot")) * 0.5, Vector3(0.58, 0.12, -1), 2.85)
	await views("equipada")
	await pose("stand_aim_idle", 0.35, true)
	await views("apuntando")
	print("HOLD stock_to_right_arm=", actor._rifle_stock_ref.global_position.distance_to(bone("RightArm")))
	for role in ["walk_forward", "run_forward", "crouch_idle", "prone_idle"]:
		await pose(role, 0.42)
		var focus := (bone("Head") + bone("LeftFoot")) * 0.5
		await shot(role, focus, Vector3(0.9, 0.25, -0.8), 2.65 if not actor.is_prone else 2.20)
	await pose("stand_aim_idle", 0.35, true)
	Pump.cycle(actor)
	var pump: Node3D = actor._rifle_model.find_child("pump", true, false)
	var tween: Tween = pump.get_meta("pump_tween")
	tween.pause()
	tween.custom_step(0.35)
	await shot("corredera", actor._rifle_weapon_offset.to_global(actor._rg_left_knuckle), Vector3(1, 0.12, -0.4), 0.65)
	tween.custom_step(1.0)
	actor._is_firing = true
	await pose("fire_stand", 0.30)
	await shot("gesto-disparo", bone("Neck") + Vector3(0, -0.15, -0.26), Vector3(1, 0.12, -0.35), 1.32)
	actor._is_firing = false
	await pose("reload_stand", 0.46)
	await shot("recarga", bone("Neck") + Vector3(0, -0.27, -0.17), Vector3(0.8, 0.26, -1), 1.45)
	if record_motion:
		await motion_preview()
	actor.equip_clothing("Guantes militares")
	await pose("stand_aim_idle", 0.35, true)
	await shot("con-guantes", bone("Neck") + Vector3(0, -0.2, -0.38), Vector3(0.8, 0.2, -1), 1.65)
	actor.unequip_clothing("Guantes militares")
	await pose("stand_idle")
	var station: Node3D = load("res://assets/models/environment/east_coast/station.glb").instantiate()
	station.position = Vector3(2, 0, -24)
	station.rotation.y = 0.24
	world.add_child(station)
	await ads("vista-jugador")
	station.hide()
	actor.store_held_on_back()
	await pose("unarmed_idle")
	await shot("espalda", bone("Spine2"), Vector3(0.45, 0.12, 1), 1.80)
	actor.use_back_item(0)
	station.show()
	for pair in [[actor.M4_NAME, "control-m4"], [actor.RIFLE_NAME, "control-telescopica"]]:
		if not equip(pair[0]):
			break
		await ads(pair[1])
	print("SHOTGUN_PRESENTATION errors=", failures, " output=", out)
	quit(int(failures > 0))
