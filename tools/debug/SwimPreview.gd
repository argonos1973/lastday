extends SceneTree
# Vista aislada del crawl retargetado: puppet real + motion/swim a varios
# tiempos del ciclo. Uso:
#   Godot --path . --script tools/debug/SwimPreview.gd
class Actor extends "res://scripts/PlayerController.gd":
	func _ready(): pass
	func _process(_delta): pass
	func _physics_process(_delta): pass
class World extends "res://scripts/Main.gd":
	func _ready(): set_process(false); set_physics_process(false)
	func _exit_tree(): pass
	func _save_world_change_silent(): pass
const CharacterMotionLibrary = preload("res://scripts/CharacterMotionLibrary.gd")
func _initialize(): call_deferred("run")
func run():
	root.size = Vector2i(960, 720)
	var world := World.new()
	root.add_child(world)
	current_scene = world
	var actor := Actor.new()
	world.add_child(actor)
	actor.stats = SurvivalStats.new()
	actor.add_child(actor.stats)
	actor.stats.set_process(false)
	actor.setup_as_puppet()
	actor._motion_animations = CharacterMotionLibrary.install(actor)
	var ap: AnimationPlayer = actor.third_person_animation_player
	ap.callback_mode_process = AnimationMixer.ANIMATION_CALLBACK_MODE_PROCESS_MANUAL
	var environment := WorldEnvironment.new()
	environment.environment = Environment.new()
	environment.environment.background_mode = Environment.BG_COLOR
	environment.environment.background_color = Color("#14202e")
	environment.environment.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	environment.environment.ambient_light_color = Color("#eef4ff")
	environment.environment.ambient_light_energy = 0.75
	world.add_child(environment)
	var light := DirectionalLight3D.new()
	light.rotation_degrees = Vector3(-35, -25, 0)
	light.shadow_enabled = true
	world.add_child(light)
	# Lamina de agua translucida a ras del plano del cuerpo nadando.
	var water := MeshInstance3D.new()
	var plane := PlaneMesh.new()
	plane.size = Vector2(10, 10)
	water.mesh = plane
	var wm := StandardMaterial3D.new()
	wm.albedo_color = Color(0.13, 0.34, 0.46, 0.62)
	wm.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	wm.roughness = 0.25
	water.material_override = wm
	water.position.y = 0.02
	world.add_child(water)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	camera.size = 3.0
	world.add_child(camera)
	var directory := "res://build/tmp/swim_preview"
	DirAccess.make_dir_recursive_absolute(directory)
	ap.play("motion/swim")
	var clip := ap.get_animation("motion/swim")
	var errors := 0
	var worst := Vector3.ZERO
	for shot in range(4):
		var t := clip.length * float(shot) / 4.0
		ap.seek(t, true)
		# Modelo a la altura de nado: cadera algo sumergida bajo la lamina.
		var skel: Skeleton3D = actor._find_skeleton(actor.third_person_model)
		skel.force_update_all_bone_transforms()
		var hips_i := skel.find_bone(actor._resolve_mixamo_bone_name(skel, "mixamorig:Hips"))
		var head_i := skel.find_bone(actor._resolve_mixamo_bone_name(skel, "mixamorig:Head"))
		var lfoot_i := skel.find_bone(actor._resolve_mixamo_bone_name(skel, "mixamorig:LeftFoot"))
		var hips := (skel.global_transform * skel.get_bone_global_pose(hips_i)).origin
		var head := (skel.global_transform * skel.get_bone_global_pose(head_i)).origin
		var foot := (skel.global_transform * skel.get_bone_global_pose(lfoot_i)).origin
		var lean := (head - hips).normalized().dot(Vector3.UP)
		print("t=%.2f hips=%s head=%s foot=%s vert_lean=%.2f" % [t, hips, head, foot, lean])
		worst = Vector3(minf(worst.x, hips.y), minf(worst.y, head.y), minf(worst.z, foot.y))
		camera.position = Vector3(2.6, 1.6, -3.4)
		camera.look_at(Vector3(0, 0.9, 0))
		camera.make_current()
		await process_frame
		await process_frame
		root.get_texture().get_image().save_png("%s/swim_%d.png" % [directory, shot])
	# El crawl retargetado debe tumbar el tronco: cabeza por encima de cadera
	# casi horizontal (lean chico), no de pie (lean ~1).
	var lean0 := 1.0
	ap.seek(0.1, true)
	var skel2: Skeleton3D = actor._find_skeleton(actor.third_person_model)
	skel2.force_update_all_bone_transforms()
	var hips2 := (skel2.global_transform * skel2.get_bone_global_pose(skel2.find_bone(actor._resolve_mixamo_bone_name(skel2, "mixamorig:Hips")))).origin
	var head2 := (skel2.global_transform * skel2.get_bone_global_pose(skel2.find_bone(actor._resolve_mixamo_bone_name(skel2, "mixamorig:Head")))).origin
	lean0 = absf((head2 - hips2).normalized().dot(Vector3.UP))
	print("CHECK lean=", lean0)
	print("SwimPreview errors=%d" % errors)
	quit(errors)
