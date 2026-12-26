extends SceneTree
# Rifle hit regression: point-blank shots must not whiff. The muzzle ray can
# start inside the victim's hitbox at ~1 m — PhysicsRayQueryParameters3D
# skips colliders containing the origin unless hit_from_inside is set. Also
# covers head/body location damage: headshot notices differ from body hits
# and rifle hits trigger the shot-received reaction, not the melee flinch.
# Run:
#   work/godot4.7/Godot.app/Contents/MacOS/Godot --headless --path . --script tools/debug/RifleHitRegression.gd

class TestWorld extends Node3D:
	# _hit_marker reaches for current_scene.hud — stub it to keep output clean.
	var hud = null

class LocalVictim extends PlayerController:
	func _ready() -> void: pass
	func _process(_delta: float) -> void: pass
	func _physics_process(_delta: float) -> void: pass

var failures := 0

func check(cond: bool, msg: String) -> void:
	if cond:
		print("OK: " + msg)
	else:
		failures += 1
		print("FAIL: " + msg)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var PlayerScript := preload("res://scripts/PlayerController.gd")
	var world := TestWorld.new()
	root.add_child(world)
	current_scene = world

	var puppet = PlayerScript.new()
	puppet.is_puppet = true
	world.add_child(puppet)
	puppet.setup_as_puppet()

	var body_area: Area3D = null
	var head_area: Area3D = null
	for n in puppet.find_children("*", "Area3D", true, false):
		if n.name == "BodyHitbox":
			body_area = n
		elif n.name == "HeadHitbox":
			head_area = n
	check(body_area != null, "puppet has a BodyHitbox")
	check(head_area != null, "puppet has a HeadHitbox")

	var space: PhysicsDirectSpaceState3D = world.get_world_3d().direct_space_state
	if body_area != null:
		# A ray whose origin sits inside the body capsule — the point-blank
		# case that whiffed before hit_from_inside was set on the shot ray.
		var inside_origin: Vector3 = body_area.global_position + Vector3(0.0, 0.8, 0.0)
		var q_no := PhysicsRayQueryParameters3D.create(inside_origin, inside_origin + Vector3.FORWARD * 2.0, 5)
		q_no.collide_with_areas = true
		var r_no := space.intersect_ray(q_no)
		var q_yes := PhysicsRayQueryParameters3D.create(inside_origin, inside_origin + Vector3.FORWARD * 2.0, 5)
		q_yes.collide_with_areas = true
		q_yes.hit_from_inside = true
		var r_yes := space.intersect_ray(q_yes)
		check(r_no.is_empty(), "inside-origin ray whiffs without hit_from_inside (the old bug)")
		check(not r_yes.is_empty() and r_yes.get("collider") == body_area,
			"inside-origin ray registers the hitbox with hit_from_inside")

	# --- Location damage through the real _apply_rifle_damage path ---
	var shooter = PlayerScript.new()
	world.add_child(shooter)
	var notices: Array[String] = []
	shooter.notice.connect(func(m: String) -> void: notices.append(m))

	if body_area != null:
		shooter._apply_rifle_damage(body_area, body_area.global_position, 1.0)
		check("¡Impacto al jugador!" in notices, "body hit reports '¡Impacto al jugador!'")
		check(puppet.third_person_action_animation.is_empty(),
			"unconfirmed client-side hit does not fake a victim reaction before server validation")
		puppet._play_shot_reaction() # same callback the server's reliable hit event invokes
		check(puppet.third_person_action_animation == puppet.third_person_shot_animation,
			"server-confirmed rifle hit plays the shot-received reaction on the victim")
	if head_area != null:
		notices.clear()
		shooter._apply_rifle_damage(head_area, head_area.global_position, 1.0)
		check("¡Disparo en la cabeza!" in notices, "head hit reports '¡Disparo en la cabeza!'")

	await check_local_firearm_hits(world, shooter)
	# Let the audio driver mix the two queued hit sounds before tearing down the world.
	await create_timer(.2).timeout
	world.free()
	await process_frame
	if failures == 0:
		print("PASS: rifle point-blank and location damage verified")
	quit(1 if failures else 0)

func check_local_firearm_hits(world: Node3D, shooter: PlayerController) -> void:
	var victim := LocalVictim.new()
	victim.stats = SurvivalStats.new()
	victim.add_child(victim.stats)
	victim.inventory = Inventory.new()
	victim.add_child(victim.inventory)
	victim.collision_layer = 0
	victim.collision_mask = 0
	world.add_child(victim)
	victim.position = Vector3(4, 0, 0)
	var body := Area3D.new()
	body.name = "BodyHitbox"
	body.collision_layer = 4
	body.collision_mask = 0
	body.monitoring = false
	var collision := CollisionShape3D.new()
	var shape := BoxShape3D.new()
	shape.size = Vector3(0.5, 1.0, 0.5)
	collision.shape = shape
	body.add_child(collision)
	victim.add_child(body)
	body.position.y = 1.1
	await physics_frame
	await physics_frame
	var before := PlayerController._bullet_holes.size()
	var contacted := [false]
	shooter._launch_rifle_projectile(Vector3(4, 1.1, -3), Vector3.BACK, Vector3.ZERO, [], false, true)
	var projectile := world.get_child(world.get_child_count() - 1)
	projectile.impact.connect(func(collider, _point: Vector3, _distance: float, _normal: Vector3):
		contacted[0] = collider == body)
	for frame in 6:
		await physics_frame
	check(contacted[0], "remote visual bullet physically reaches the local body hitbox")
	check(PlayerController._bullet_holes.size() == before,
		"local body hit leaves no permanent wall mark on the character")
	shooter._spawn_bullet_impact(body.global_position, Vector3.FORWARD, body)
	check(PlayerController._bullet_holes.size() == before,
		"surface impact entry point also rejects a living character's child hitbox")
	var wall := StaticBody3D.new()
	world.add_child(wall)
	before = PlayerController._bullet_holes.size()
	shooter._spawn_bullet_impact(Vector3(8, 1, 0), Vector3.FORWARD, wall)
	check(PlayerController._bullet_holes.size() == before + 1, "ordinary wall impacts still leave a bullet mark")
	for weapon in ["rifle", "m4"]:
		victim.stats.health = 100.0
		victim.stats.blood = 100.0
		victim.stats.bleeding = 0.0
		victim.apply_damage(20.0, weapon)
		check(victim.stats.health == 80.0 and victim.stats.bleeding > 0.0,
			weapon + " hit applies immediate damage and opens a bleeding wound")
		victim.stats.tick(3.0, false, 22.0, true)
		check(victim.stats.blood < 100.0 and victim.stats.health <= 80.0,
			weapon + " wound loses blood and blocks health regeneration")
		var restored := SurvivalStats.new()
		restored.from_dict(victim.stats.to_dict())
		check(restored.bleeding > 0.0 and restored.blood == victim.stats.blood,
			weapon + " wound and blood survive the normal save payload")
		restored.free()
		var bandage = Item.create("Venda", "medical", 0.1, 1, 15.0)
		victim.inventory.items.append(bandage)
		victim.inventory.use_index(victim.inventory.items.find(bandage), victim.stats)
		check(victim.stats.bleeding == 0.0 and not victim.inventory.items.has(bandage),
			weapon + " wound stops bleeding after consuming a real bandage")
