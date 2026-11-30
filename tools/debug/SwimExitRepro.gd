extends SceneTree

# Drives the REAL PlayerController physics (capsule, buoyancy branch, water
# sampling) from open sea onto the beach and back, logging the swim state.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const C = preload("res://scripts/EastCoast.gd")
class CoastWorld extends Fixtures.TestWorld:
	pass
class Swimmer extends Fixtures.TestPlayer:
	func _ready() -> void:
		super()
		_create_body()

var errors := 0
func check(ok: bool, what: String) -> void:
	print(("PASS " if ok else "FAIL ") + what)
	if not ok: errors += 1

func _initialize() -> void:
	call_deferred("run")

func leg(player, world, z: float, label: String) -> void:
	player.global_position = Vector3(532, C.WATER_Y - 1.42, z)
	player.velocity = Vector3.ZERO
	player.rotation.y = PI / 2   # forward (-Z local) points to -X: toward the beach
	player._water_query_timer = 0.25
	Input.action_press("move_forward")
	var swam := false
	var exit_x := 0.0
	var exit_depth := 0.0
	var stuck_low := 0.0
	var log_t := 0.0
	for i in 3600:
		await physics_frame
		player._physics_process_impl(1.0 / 60.0)
		if player._is_swimming:
			swam = true
		elif swam and exit_x == 0.0:
			exit_x = player.global_position.x
			exit_depth = player._water_depth
		# Feet buried under the real bed = body dragging through the sand.
		var hit: Dictionary = world.east_ground_hit(player.global_position)
		if not hit.is_empty():
			stuck_low = maxf(stuck_low, hit.position.y - player.global_position.y)
		log_t += 1.0 / 60.0
		if log_t >= 2.0:
			log_t = 0.0
			print("  ", label, " x=", snappedf(player.global_position.x, .01), " y=", snappedf(player.global_position.y, .01),
				" depth=", snappedf(player._water_depth, .01), " swim=", player._is_swimming, " floor=", player.is_on_floor())
		if player.global_position.x < 497.0 + C.shore_shift(z):
			break
	Input.action_release("move_forward")
	var p: Vector3 = player.global_position
	var ground: Dictionary = world.east_ground_hit(p)
	check(swam, label + ": swims in open water")
	check(not player._is_swimming and not player.is_in_water, label + ": dry and standing on the beach (x=%.1f depth=%.2f)" % [p.x, player._water_depth])
	check(exit_depth > 0.5 and exit_depth <= 0.9, label + ": swim ends as feet reach the bed (depth %.2f at x=%.1f)" % [exit_depth, exit_x])
	check(not ground.is_empty() and absf(p.y - ground.position.y) < 0.12, label + ": feet on the sand (y=%.2f ground=%.2f)" % [p.y, ground.get("position", Vector3.ZERO).y])
	check(stuck_low < 0.1, label + ": never sinks below the bed (max %.2f m)" % stuck_low)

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
	var player := Swimmer.new()
	world.add_child(player)
	world.player = player
	player.stats.set_process(false)
	for z in [329.0, 300.0, -330.0, 144.0, 742.0, 20.0, 870.0, -470.0]:
		await leg(player, world, z, "z=%d" % z)
	print("SwimExitRepro errors=", errors)
	quit(1 if errors else 0)
