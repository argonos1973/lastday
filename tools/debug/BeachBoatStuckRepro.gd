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
	world._create_invisible_collision_box("OldGround", Vector3(0,-.1,C.BOUNDS.get_center().y),
		Vector3(2*world.MAP_EXTENT,.2,C.BOUNDS.size.y))
	C.create(world, true)
	await physics_frame
	await physics_frame
	for id in ["east"] + C.BEACH_BOATS.keys():
		var boat = world.east_boats[id]
		var start: Vector3 = boat.position
		var ok: bool = boat.contains_hull(start)
		print("BOAT ", id, " pos=", start, " contains_hull=", ok," dry_exit=",boat.find_exit_position()," shore_x=",C.shore_x(start.z))
		# Sample the 5 hull points' depths at spawn.
		var yaw: float = boat.rotation.y
		var heading := Vector3(sin(yaw), 0, cos(yaw))
		var side := Vector3(cos(yaw), 0, -sin(yaw))
		for point in [start, start+heading*2.35, start-heading*2.35, start+side, start-side]:
			print("   p=", point, " depth=", world.get_sea_depth_at(point))
		boat.occupant = 42
		for i in 400:
			boat.accept_input(42, Vector2.UP)
			boat.simulate(0.025)
		print("   FWD 400 -> ", boat.position, " moved=", boat.position.distance_to(start), " speed=", boat.speed)
		# Back to start, try reverse.
		boat.position = start
		boat.speed = 0.0
		for i in 400:
			boat.accept_input(42, Vector2.DOWN)
			boat.simulate(0.025)
		print("   REV 400 -> ", boat.position, " moved=", boat.position.distance_to(start))
		boat.position = start
		boat.speed = 0.0
		# Turn left/right in place.
		var yaw0: float = boat.rotation.y
		for i in 200:
			boat.accept_input(42, Vector2.RIGHT)
			boat.simulate(0.025)
		print("   TURN 200 yaw: ", yaw0, " -> ", boat.rotation.y, " pos=", boat.position)
		boat.occupant = 0
	print("DONE")
	quit(0)
