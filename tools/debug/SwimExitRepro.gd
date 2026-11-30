extends SceneTree

const Fixtures = preload("res://scripts/RowboatRegression.gd")
const C = preload("res://scripts/EastCoast.gd")
class CoastWorld extends Fixtures.TestWorld:
	pass

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world := CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.add_child(world.net)
	world.net.is_connected = false
	world.net.is_dedicated_server = true
	world._create_invisible_collision_box("OldGround", Vector3(0,-.1,300), Vector3(1000,.2,1400))
	C.create(world, true)
	await physics_frame
	await physics_frame

	var player = Fixtures.TestPlayer.new()
	world.add_child(player)
	player.stats.set_process(false)
	# Start at deep water off the beach at z=120 (east3 mooring zone, depth >3m).
	var z := 120.0
	player.position = Vector3(540, 0.0, z)
	for i in 80:
		await physics_frame
		player._sample_wading_depth(0.25)
		player._update_water_sink(0.016)
	# Now "swim" toward shore (-x): simulate the buoyancy each physics step.
	var log_t := 0.0
	var t := 0.0
	for i in 4000:
		await physics_frame
		var delta := 0.016
		t += delta
		player._sample_wading_depth(delta)
		player._update_water_sink(delta)
		# Buoyancy like the physics branch:
		if player._is_swimming:
			var sy: float = player._swim_surface_y()
			var dy: float = (sy - player.SWIM_SUBMERGED) - player.global_position.y
			player.velocity = Vector3(-1.2, clampf(dy * 4.0, -3.5, 3.5), 0)
		elif player.is_in_water or not player.is_on_floor():
			player.velocity = Vector3(-1.2, -4.0, 0)
		else:
			player.velocity = Vector3(-1.2, -1.0, 0)
		player.move_and_slide()
		log_t += delta
		if log_t >= 1.0:
			log_t = 0.0
			print("t=", snappedf(t,0.1), " x=", snappedf(player.position.x,0.01), " y=", snappedf(player.position.y,0.01),
				" depth=", snappedf(player._water_depth,0.01), " in_water=", player.is_in_water,
				" swim=", player._is_swimming, " floor=", player.is_on_floor())
		if player.position.x < 490 or not player.is_in_water and not player._is_swimming and player.is_on_floor():
			break
	print("FINAL x=", player.position.x, " swim=", player._is_swimming, " depth=", player._water_depth, " in_water=", player.is_in_water)
	quit(0)
