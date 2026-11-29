extends SceneTree
const S=preload("res://scripts/Shotgun.gd")
const Storage=preload("res://tools/debug/RifleStorageRegression.gd")
const Grip=preload("res://tools/debug/RifleGripRegression.gd")
const BotTests=preload("res://tools/debug/BotGunAmmoRegression.gd")
const Projectile=preload("res://scripts/RifleProjectile.gd")
class Actor extends Storage.Actor:
	func _create_scope_overlay() -> void: pass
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
func run() -> void:
	root.size=Vector2i(960,540)
	var world:=Storage.World.new()
	root.add_child(world)
	current_scene=world
	var actor:=Actor.new()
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
	var legacy=Item.from_dict({"name":S.LEGACY_NAME,"type":"collectible","quantity":1,"weight":1.0})
	check(legacy.item_name==S.NAME and legacy.item_type=="weapon_rifle","La muestra guardada migra a escopeta equipable")
	check(actor.receive_pickup_item(legacy) and actor.use_back_item(0),"Recoger, colgar y equipar en manos")
	check(actor._has_rifle_equipped() and is_instance_valid(actor._rifle_root) and actor._loaded_rounds()==0,
		"Modelo real equipado, sin cartuchos inventados")
	var skel: Skeleton3D=actor._find_skeleton(actor.third_person_model)
	var bounds:=actor._hierarchy_local_aabb(actor._rifle_root)
	var length: float=bounds.size.z*actor._rifle_root.global_basis.get_scale().z
	check(length>1.0 and length<1.2,"Longitud fisica de la escopeta en metros: "+str(length))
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
	actor.is_crouching=false
	actor.is_prone=false
	actor._is_aiming=false
	actor.camera=Camera3D.new()
	actor.add_child(actor.camera)
	actor.camera.position=Vector3(0,1.65,0)
	actor.camera.make_current()
	actor._toggle_aim()
	check(actor._is_aiming and actor.get_rifle_info().iron_sights and actor.camera.fov<actor._camera_fov,"Apuntado con mira abierta y zoom propio")
	actor._toggle_aim()
	actor.inventory.add_item(Item.create(S.SHELLS,"ammo_shell",.07,4))
	actor._rifle_reserve_ammo=13
	actor._m4_reserve_ammo=21
	await actor._reload_rifle()
	check(actor._shotgun_magazine==4 and actor._shotgun_reserve==0 and not actor.inventory.has_item_name(S.SHELLS),
		"Recarga cuatro cartuchos fisicos uno a uno")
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
	var count:=0
	for node in world.get_children():
		if node is Projectile: count+=1
	check(actor._shotgun_magazine==before-1 and count==S.PELLETS,"Un disparo consume un cartucho y lanza ocho perdigones")
	actor._shoot_rifle()
	check(actor._shotgun_magazine==before-1,"La corredera impide repetir antes del ciclo")
	for i in 15: await physics_frame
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
	actor.stats.free()
	world.free()
	print("ShotgunRegression errors=",errors)
	quit(int(errors>0))
