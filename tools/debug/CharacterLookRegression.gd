extends SceneTree
# Controlled portraits of the actual skinned player, with the six menu palettes.
# Run with -- --preview to save each shot in build/tmp/retrato.
class Actor extends "res://scripts/PlayerController.gd":
	func _ready(): pass
	func _physics_process(_d): pass
	func _process(_d): pass
const CharacterGrooming=preload("res://scripts/CharacterGrooming.gd")
const DIR = "res://build/tmp/retrato/"
var failures := 0

func _initialize():
	run.call_deferred()

func check(ok: bool, message: String):
	if not ok:
		printerr("FAIL ",message)
		failures += 1

func check_arm_skin(actor: Actor, prefix: String, skin_color: Color) -> void:
	# The refinement GLB contains geometry only. Its surface overrides retain
	# the original atlas underneath the per-character material_override.
	var arm := actor._find_mesh_in_third_person(prefix + "_arms")
	var hand := actor._find_mesh_in_third_person(prefix + "_hands")
	var original := hand.get_surface_override_material(0) as StandardMaterial3D
	if original == null:
		original = hand.mesh.surface_get_material(0) as StandardMaterial3D
	var mat := arm.get_active_material(0) as StandardMaterial3D
	check(arm.visible and hand.visible, prefix + " arms and hands visible")
	check(original != null and mat != null and mat.albedo_texture != null and mat.albedo_texture == original.albedo_texture
		and mat.normal_enabled and mat.normal_texture == original.normal_texture
		and mat.albedo_color == MaterialFactory.skin_tint(skin_color)
		and mat == hand.get_active_material(0), prefix + " arms retain hand atlas, normal and skin tint")

func check_wrists(actor: Actor, prefix: String) -> void:
	# Both sides of the cut must share a ring in bind space *and* the
	# weights that move it. Otherwise a posed wrist can open up again.
	var arm := actor._find_mesh_in_third_person(prefix + "_arms")
	var hand := actor._find_mesh_in_third_person(prefix + "_hands")
	check(arm.skin == hand.skin, prefix + " one wrist rig")
	var edges := {}
	var shared := [0, 0]
	for part in [arm, hand]:
		var arr: Array = part.mesh.surface_get_arrays(0)
		var vertices: PackedVector3Array = arr[Mesh.ARRAY_VERTEX]
		for i in vertices.size():
			var v := vertices[i]
			if absf(absf(v.x)-1.46) > .09:
				continue
			var bind := [arr[Mesh.ARRAY_BONES].slice(4*i,4*i+4), arr[Mesh.ARRAY_WEIGHTS].slice(4*i,4*i+4)]
			if part == arm:
				edges[v] = bind
			elif edges.has(v):
				check(edges[v] == bind, prefix + " wrist weights match")
				shared[int(v.x>0)] += 1
	check(shared[0] >= 8 and shared[1] >= 8, prefix + " closed wrist seams")
	print("WRIST_SHARED ",prefix," ",shared)

func check_picker() -> void:
	var model := (load("res://assets/characters/Remy.glb") as PackedScene).instantiate()
	var body := model.find_child("Body", true, false) as MeshInstance3D
	var picker_skin := body.skin
	var faces := preload("res://scripts/CharacterFaces.gd")
	for color in faces.PRESETS:
		faces.fit(model, color)
		for part in ["Body", "Eyes", "Tops"]:
			var mi := model.find_child(part, true, false) as MeshInstance3D
			check(mi.skin == picker_skin, part+" retains the metre-space rig")
	model.free()

func run():
	var args := OS.get_cmdline_user_args()
	var render := "--preview" in args
	var tag := "look"
	for arg in args:
		if arg.begins_with("--tag="): tag=arg.trim_prefix("--tag=")
	DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(DIR))
	var stage := Node3D.new()
	root.add_child(stage)
	current_scene=stage
	var actor:= Actor.new()
	stage.add_child(actor)
	actor.stats=preload("res://scripts/SurvivalStats.gd").new()
	actor.add_child(actor.stats)
	actor.inventory=preload("res://scripts/Inventory.gd").new()
	actor.add_child(actor.inventory)
	var start:=Time.get_ticks_usec()
	actor.setup_as_puppet()
	actor.set_process(false)
	print("SETUP_MS ",(Time.get_ticks_usec()-start)*.001)
	actor.equip_clothing("Camiseta")
	actor.equip_clothing("Pantalones")
	actor.equip_clothing("Zapatillas")
	actor.third_person_model.visible=true
	var main:=DirectionalLight3D.new()
	main.rotation_degrees=Vector3(-37,147,0)
	main.light_color=Color(1,.94,.87)
	main.light_energy=1.0
	main.shadow_enabled=true
	main.directional_shadow_max_distance=8.0
	stage.add_child(main)
	var env:=WorldEnvironment.new()
	env.environment=Environment.new()
	env.environment.background_mode=Environment.BG_COLOR
	env.environment.background_color=Color(.13,.17,.19)
	env.environment.ambient_light_source=Environment.AMBIENT_SOURCE_COLOR
	env.environment.ambient_light_color=Color(.83,.9,1.)
	env.environment.ambient_light_energy=.56
	stage.add_child(env)
	var cam:=Camera3D.new()
	stage.add_child(cam)
	cam.fov=27
	cam.make_current()
	root.msaa_3d=Viewport.MSAA_4X
	var ap:=actor.third_person_animation_player
	var skel:=actor._find_skeleton(actor.third_person_model)
	ap.play(actor.third_person_idle_animation,0)
	ap.advance(.4)
	ap.pause()
	var center:=skel.global_transform*skel.get_bone_global_pose(skel.find_bone("mixamorig_Head")).origin+Vector3(0,.098,0)
	var menu:=preload("res://scripts/Inicio.gd").new()
	var cfgs:Array=menu.CHAR_CONFIGS
	menu.free()
	var variants := {}
	var faces := preload("res://scripts/CharacterFaces.gd").bank()
	check_picker()
	for i in cfgs.size():
		var cfg: Dictionary = cfgs[i]
		if "--one" in args and cfg.id != "remy": continue
		var identity:=CharacterGrooming.encode_identity(cfg.name, cfg.hair_style, 0)
		var top:Color=cfg.top if cfg.top is Color else Color.WHITE
		var bottom:Color=cfg.bottom if cfg.bottom is Color else Color.WHITE
		actor.puppet_apply_appearance(identity,top,bottom,cfg.shoes,cfg.hair,cfg.skin,cfg.top is String,cfg.bottom is String)
		await process_frame
		var head := actor._head_mesh
		var eyes := actor.third_person_model.find_child("Eyes", true, false) as MeshInstance3D
		check(head.visible and head.get_node_or_null(head.skeleton)==skel, "head bound to player")
		check(head.mesh == faces.heads[i] and eyes.mesh == faces.eyes[i], "profile matches selector")
		check(head.skin == faces.skin and eyes.skin == head.skin, "compatible joint palettes")
		var arr := head.mesh.surface_get_arrays(0)
		var count: int = arr[Mesh.ARRAY_VERTEX].size()
		check(arr[Mesh.ARRAY_TANGENT].size()==count*4 and arr[Mesh.ARRAY_COLOR].size()==count, "shading attributes")
		check(arr[Mesh.ARRAY_BONES].size()==count*4 and arr[Mesh.ARRAY_WEIGHTS].size()==count*4, "skinning attributes")
		var key := hash(arr[Mesh.ARRAY_VERTEX])
		check(not variants.has(key), "distinct facial geometry")
		variants[key] = cfg.id
		var mat := head.material_override
		var hair := actor.third_person_model.find_child("Hair",true,false) as MeshInstance3D
		var hair_mat := hair.material_override
		actor.puppet_apply_appearance(identity,top,bottom,cfg.shoes,cfg.hair,cfg.skin,cfg.top is String,cfg.bottom is String)
		check(head.material_override==mat and hair.material_override==hair_mat, "repeat snapshot keeps skin and hair")
		check_arm_skin(actor, "Body", cfg.skin)
		if cfg.id=="remy":
			check_wrists(actor, "Body")
			check_wrists(actor, "Desnudo")
			var probe:=Actor.new()
			stage.add_child(probe)
			probe.third_person_model=Node3D.new()
			probe.add_child(probe.third_person_model)
			probe.third_person_model.add_child(Skeleton3D.new())
			var times: Array[int]=[]
			for trial in 12:
				start=Time.get_ticks_usec()
				probe._add_head_mesh()
				times.append(Time.get_ticks_usec()-start)
				check(probe._head_mesh != head and probe._head_mesh.mesh == head.mesh, "shared mesh, independent instance")
				probe._full_body_mesh.free()
				probe._head_mesh.free()
				probe._body_no_head_mesh.free()
			times.sort()
			print("HEAD_US ",times)
			probe.free()
		actor.unequip_clothing("Zapatillas")
		actor.equip_clothing("Botas militares")
		check_arm_skin(actor, "Desnudo", cfg.skin)
		if render and "--body" in args:
			await capture(cam,center-Vector3(0,.56,0),Vector3(.4,.055,-3.3),tag+"-arms-"+cfg.id)
		actor.unequip_clothing("Botas militares")
		actor.equip_clothing("Zapatillas")
		if render:
			await capture(cam,center,Vector3(.22,.015,-.96),tag+"-"+cfg.id)
			if "--body" in args:
				await capture(cam,center-Vector3(0,1.14,0),Vector3(1.33,.12,-6.32),tag+"-body-"+cfg.id)
				await capture(cam,center-Vector3(0,.115,0),Vector3(-.84,.025,-1.20),tag+"-side-"+cfg.id)
				identity = CharacterGrooming.encode_identity(cfg.name, cfg.hair_style, 4)
				actor.puppet_apply_appearance(identity,top,bottom,cfg.shoes,cfg.hair,cfg.skin,cfg.top is String,cfg.bottom is String)
				await capture(cam,center-Vector3(0,.068,0),Vector3(.28,.025,-1.25),tag+"-beard-"+cfg.id)
	# Use the local player's appearance path with the same rig and a fresh tint.
	actor.is_puppet = false
	actor._apply_character_colors()
	check_arm_skin(actor, "Body", actor._char_skin_color)
	actor.unequip_clothing("Zapatillas")
	check_arm_skin(actor, "Desnudo", actor._char_skin_color)
	check(variants.size() == (1 if "--one" in args else cfgs.size()), "all palettes checked")
	print("CHARACTER_LOOK profiles=",variants.size()," failures=",failures)
	stage.queue_free()
	await process_frame
	quit(1 if failures>0 else 0)

func capture(cam: Camera3D, target: Vector3, offset: Vector3, filename: String) -> void:
	cam.position = target + offset
	cam.look_at(target)
	for i in 4: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(DIR+filename+".png")==OK,"portrait")
