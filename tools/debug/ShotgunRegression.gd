extends SceneTree
const S=preload("res://scripts/Shotgun.gd")
const Storage=preload("res://tools/debug/RifleStorageRegression.gd")
const Grip=preload("res://tools/debug/RifleGripRegression.gd")
const BotTests=preload("res://tools/debug/BotGunAmmoRegression.gd")
const Projectile=preload("res://scripts/RifleProjectile.gd")
class Actor extends Storage.Actor:
	func _report_local_rifle_shot(_a: Vector3,_b: Vector3,_c: Vector3) -> void: pass
class Target extends StaticBody3D:
	var damage:=0.0
	var _is_dead:=false
	func take_damage(amount: float,_unused: bool) -> void: damage+=amount
var errors:=0
func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	errors+=int(not ok)
func _initialize() -> void: call_deferred("run")
func visible_gun_length(actor) -> float:
	for node in actor.third_person_model.find_children("*", "Node3D", true, false):
		if node.has_node("FrontSightBead") and node.is_visible_in_tree():
			return actor._hierarchy_local_aabb(node).size.z * node.global_basis.get_scale().z
	return 0.0
func run() -> void:
	root.size=Vector2i(960,540)
	var world:=Storage.World.new()
	root.add_child(world)
	current_scene=world
	var actor:=Actor.new()
	actor.name = "Player"
	world.add_child(actor)
	actor.stats=SurvivalStats.new()
	actor.inventory=Inventory.new()
	actor.add_child(actor.inventory)
	actor.hands=PlayerHands.new()
	actor.add_child(actor.hands)
	actor.setup_as_puppet()
	actor.is_puppet=false
	actor.inventory.changed.connect(actor._on_inventory_changed)
	actor.equip_clothing("Camiseta")
	actor.equip_clothing("Pantalones")
	# CharacterFaces supplies an already joined wrist, without a pump mesh swap.
	var body_hand:=actor._find_mesh_in_third_person("Body_hands")
	var original_mesh:=body_hand.mesh
	var original_skin:=body_hand.skin
	var legacy=Item.from_dict({"name":S.LEGACY_NAME,"type":"collectible","quantity":1,"weight":1.0})
	check(legacy.item_name==S.NAME and legacy.item_type=="weapon_rifle","La muestra guardada migra a escopeta equipable")
	check(actor.receive_pickup_item(legacy) and actor.use_back_item(0),"Recoger, colgar y equipar en manos")
	check(actor._has_rifle_equipped() and is_instance_valid(actor._rifle_root) and actor._loaded_rounds()==0,
		"Modelo real equipado, sin cartuchos inventados")
	var skel: Skeleton3D=actor._find_skeleton(actor.third_person_model)
	var bounds:=actor._hierarchy_local_aabb(actor._rifle_root)
	var length: float=bounds.size.z*actor._rifle_root.global_basis.get_scale().z
	check(absf(length-S.LENGTH)<0.005 and length>1.40 and length<1.48,
		"Longitud proporcionada al personaje de 2.5 m: "+str(length))
	var dropped: Node3D=load(S.MODEL).instantiate()
	world.add_child(dropped)
	var drops=load("res://scripts/Main.gd").new()
	var ground_length: float=actor._hierarchy_local_aabb(dropped).size.z*drops._get_drop_scale(S.NAME,"weapon_rifle")
	check(absf(ground_length-length)<0.005,"El modelo del suelo conserva el tamano al equiparlo")
	dropped.free()
	drops.free()
	var clipper: AnimationPlayer=actor.third_person_animation_player
	var worst:=0.0
	for role in ["stand_idle","walk_forward","run_forward","crouch_idle","prone_idle","stand_aim_idle"]:
		var clip:=actor._motion(role)
		check(not clip.is_empty() and clipper.has_animation(clip),"Postura disponible: "+role)
		if clip.is_empty(): continue
		actor.is_crouching=role.begins_with("crouch")
		actor.is_prone=role.begins_with("prone")
		actor._is_aiming=role.contains("aim")
		clipper.play(clip,0)
		for frame in 20:
			clipper.advance(.016)
			skel.force_update_all_bone_transforms()
			actor._update_rifle_ik(skel,.016)
			actor._on_skeleton_updated()
			skel.force_update_all_bone_transforms()
			for side in ["Left","Right"]:
				var marker: Vector3=actor._rg_left_knuckle if side=="Left" else actor._rg_right_knuckle
				var distance:=Grip.hand_contact(actor,skel,side).distance_to(actor._rifle_weapon_offset.global_transform*marker)
				worst=maxf(worst,distance)
		check(worst<.035,"Manos en agarres reales: "+role+" max="+str(worst))
	var visible_hand:=S.hand_mesh(actor)
	for left in [false,true]:
		var hand:=skel.find_bone("mixamorig_"+("Left" if left else "Right")+"Hand")
		check(actor._grip_rig_for(skel,hand,left).get("source_mesh")==visible_hand.mesh,
			"El agarre mide la malla visible "+String(visible_hand.name))
	var shoulder := skel.to_global(skel.get_bone_global_pose(actor._ik_right_upper_arm_idx).origin)
	check(shoulder.distance_to(actor._rifle_stock_ref.global_position) < 0.12,
		"La culata queda junto al hombro, no anclada al visor de un rifle")
	check(actor._rifle_model.to_local(actor._strap_barrel_marker.global_position).z > 0.52 and
		actor._rifle_model.to_local(actor._strap_stock_marker.global_position).z < -0.20,
		"La correa no intercambia los extremos del modelo")
	actor.is_crouching=false
	actor.is_prone=false
	actor._is_aiming=false
	actor.camera=Camera3D.new()
	actor.add_child(actor.camera)
	actor.camera.position=Vector3(0,1.65,0)
	actor.camera.make_current()
	actor._toggle_aim()
	check(actor._is_aiming and actor.get_rifle_info().iron_sights and actor.camera.fov<actor._camera_fov,"Apuntado con mira abierta y zoom propio")
	var overlay = actor._scope_overlay
	var ads_model := overlay.find_child("pump", true, false) as Node3D
	check(ads_model != null and overlay.find_child("M4AdsRig", true, false) == null and
		overlay._ads_gun_rig.get_child(0).scene_file_path == S.MODEL,
		"La vista del jugador dibuja el GLB de la corredera, no las piezas del M4")
	var bead:=overlay.find_child("FrontSightBead",true,false) as MeshInstance3D
	var sight_camera: Camera3D=overlay._ads_viewport.get_camera_3d()
	check(bead!=null and sight_camera!=null and
		sight_camera.unproject_position(bead.global_position).distance_to(Vector2(overlay._ads_viewport.size)*0.5)<0.5,
		"El grano delantero real coincide con el centro de apuntado")
	check(S.hand_mesh(actor)==visible_hand,"Ocultar el cuerpo en ADS no cambia la piel seleccionada")
	actor._toggle_aim()
	var pump := actor._rifle_model.find_child("pump", true, false) as Node3D
	var rest := pump.position
	var offhand := pump.get_node("grip_offhand") as Node3D
	var left_in_pump := offhand.to_local(actor._rifle_weapon_offset.to_global(actor._rg_left_knuckle))
	S.cycle(actor)
	var cycle: Tween = pump.get_meta("pump_tween")
	cycle.pause()
	cycle.custom_step(0.35)
	check(pump.position.distance_to(rest) > 0.08 and offhand.to_local(actor._rifle_weapon_offset.to_global(actor._rg_left_knuckle)).distance_to(left_in_pump) < 0.001,
		"La mano izquierda viaja con la pieza animada")
	check(actor.store_held_on_back(),"Se puede colgar durante la animacion")
	check(absf(visible_gun_length(actor)-length)<0.005,"La escopeta conserva su longitud en la espalda")
	check(body_hand.mesh==original_mesh and body_hand.skin==original_skin,
		"Guardar el arma restaura la malla original del personaje")
	check(actor.use_back_item(0),"Se puede volver a equipar durante la animacion")
	pump = actor._rifle_model.find_child("pump", true, false)
	check(pump.position.distance_to(rest) < 0.001 and actor._rifle_left_hand_grip.position.distance_to(S.LEFT_GRIP) < 0.001,
		"Volver a equipar restaura el modelo y la mano juntos")
	actor.inventory.add_item(Item.create(S.SHELLS,"ammo_shell",.07,4))
	actor._rifle_reserve_ammo=13
	actor._m4_reserve_ammo=21
	await actor._reload_rifle()
	check(actor._shotgun_magazine==4 and actor._shotgun_reserve==0 and not actor.inventory.has_item_name(S.SHELLS),
		"Recarga cuatro cartuchos fisicos uno a uno")
	check(not is_instance_valid(actor._shotgun_pump_audio),
		"Guardar y reequipar cancela el sonido pendiente de la corredera anterior")
	check(actor._reload_audio_player.stream.resource_path == S.INSERT_SOUND,
		"La insercion reproduce su grabacion propia")
	check(actor._rifle_reserve_ammo==13 and actor._m4_reserve_ammo==21,"Calibres M4 y francotirador intactos")
	var saved:=actor.rifle_ammo_state()
	actor._shotgun_magazine=0
	actor.restore_shotgun_ammo(saved)
	check(actor._shotgun_magazine==4,"Persistencia de tubo y reserva")
	var target:=Target.new()
	var shape:=CollisionShape3D.new()
	var box:=BoxShape3D.new()
	box.size=Vector3(4,4,.3)
	shape.shape=box
	target.add_child(shape)
	world.add_child(target)
	target.add_to_group("npc")
	target.position=Vector3(0,1.65,-10)
	await physics_frame
	await physics_frame
	var before:=actor._shotgun_magazine
	actor._shoot_rifle()
	check(actor._shoot_audio_player.stream.resource_path == S.FIRE_SOUND,
		"El disparo de escopeta utiliza su grabacion propia")
	var count:=0
	for node in world.get_children():
		if node is Projectile: count+=1
	check(actor._shotgun_magazine==before-1 and count==S.PELLETS,"Un disparo consume un cartucho y lanza ocho perdigones")
	actor._shoot_rifle()
	check(actor._shotgun_magazine==before-1,"La corredera impide repetir antes del ciclo")
	for i in 15: await physics_frame
	check(is_instance_valid(actor._shotgun_pump_audio) and actor._shotgun_pump_audio.stream.resource_path == S.PUMP_SOUND,
		"La corredera reproduce su sonido tras el disparo")
	check(target.damage>20 and target.damage<=80,"Perdigones fisicos impactan y pierden energia con distancia: "+str(target.damage))
	target.damage=0
	var wall:=StaticBody3D.new()
	var wall_shape:=CollisionShape3D.new()
	wall_shape.shape=box
	wall.add_child(wall_shape)
	world.add_child(wall)
	wall.position=Vector3(0,1.65,-5)
	await physics_frame
	actor._launch_rifle_projectile(Vector3(0,1.65,0),Vector3.FORWARD,Vector3.ZERO,[],true)
	for i in 15: await physics_frame
	check(target.damage==0,"La pared detiene todos los perdigones")
	check(actor.store_held_on_back() and actor.use_back_item(0) and actor._shotgun_magazine==3,
		"Guardar y recuperar de la espalda conserva cartuchos")
	actor.inventory.add_item(Item.create(S.SHELLS,"ammo_shell",.07,3))
	actor._reload_rifle()
	await create_timer(S.INSERT_TIME+.15).timeout
	actor.cancel_active_action()
	await create_timer(.1).timeout
	check(actor._shotgun_magazine==4 and actor.inventory.has_item_name(S.SHELLS,2),
		"Cancelar recarga conserva el cartucho insertado y los dos pendientes")
	actor.equip_clothing("Guantes militares")
	var gloves:=S.hand_mesh(actor)
	check(gloves.name=="cloth_hands" and actor._grip_rig_for(skel,actor._ik_rh_idx,false).get("source_mesh")==gloves.mesh,
		"Cambiar guantes invalida los pivotes de la piel anterior")
	actor.unequip_clothing("Guantes militares")
	actor.is_puppet=true
	actor._has_rifle=true
	actor.puppet_apply_visuals("",S.NAME,"")
	check(actor._puppet_held==S.NAME and actor._mounted_rifle_item==S.NAME,"La replica remota no sustituye la escopeta por un M4")
	var bot_world:=BotTests.TestWorld.new()
	root.add_child(bot_world)
	var manager:=SurvivorBotManager.new()
	manager.world=bot_world
	var proxy:=Node3D.new()
	bot_world.add_child(proxy)
	proxy.set_meta("saved_inventory",[legacy.to_dict(),Item.create(S.SHELLS,"ammo_shell",.07,4).to_dict()])
	var b: Dictionary={"proxy":proxy,"bot_id":901,"health":100.0,"energy":100.0,"held_item":S.NAME,
		"anim":"idle","_mem":{},"pos":Vector3.ZERO}
	var ammo:=manager._bot_gun_ammo(proxy)
	check(manager._best_weapon_name(proxy)==S.NAME and manager._bot_gun_loaded(ammo,S.NAME)==0,
		"El bot elige su escopeta con cartuchos reales, sin dotacion gratis")
	check(manager._bot_start_gun_reload(b,S.NAME),"El bot inicia recarga")
	for i in 5: manager._bot_tick_gun_reload(b,S.INSERT_TIME+.01)
	ammo=manager._bot_gun_ammo(proxy)
	check(manager._bot_gun_loaded(ammo,S.NAME)==4 and manager._bot_item_count(proxy,S.SHELLS)==0,
		"El bot consume los cuatro cartuchos y conserva otros calibres")
	check(manager._bot_gun_prepare_shot(b,S.NAME) and manager._bot_gun_loaded(manager._bot_gun_ammo(proxy),S.NAME)==3,
		"El bot consume solo un cartucho por disparo")
	manager.free()
	bot_world.free()
	if is_instance_valid(actor._shoot_audio_player):
		actor._shoot_audio_player.stop()
		actor._shoot_audio_player.stream = null
		await create_timer(0.1).timeout
	actor.stats.free()
	world.free()
	print("ShotgunRegression errors=",errors)
	quit(int(errors>0))
