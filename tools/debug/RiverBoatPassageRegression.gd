extends SceneTree
## Drives both types of oared boats from their normal moorings through the
## outlet and back with player inputs, the shipping terrain and the coast bed.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const Course = preload("res://scripts/RiverCourse.gd")
const DT := 1.0 / 30.0
var errors := 0

class TestRower extends CharacterBody3D:
	var is_dead := false

class TestNetwork extends Fixtures.TestNetwork:
	var east_boat_peers := {}

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	if not ok:
		errors += 1

func run() -> void:
	var world := Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = TestNetwork.new()
	world.net.players = {1: {"pos": Vector3.ZERO}}
	world.net.is_connected = false
	world.net.is_dedicated_server = true
	world.add_child(world.net)
	world.player = TestRower.new()
	world.add_child(world.player)
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(false)
	Coast.create(world, true)
	world._create_lake_rowboat(Course.LAKE, Course.LAKE_SIZE, 0.0)
	var all_boats: Array = world.east_boats.values() + [world.lake_rowboat]
	var hulls: Array[RID] = []
	for boat in all_boats:
		boat.set_physics_process(false)
		boat.set_process(false)
		hulls.append(boat.get_rid())
	await physics_frame
	await physics_frame
	var course: Array[Vector3] = [Course.LAKE]
	for segment: Dictionary in world.river_segments_data:
		if segment.get("reach") == "outlet":
			if course.size() == 1:
				course.append(segment.a)
			course.append(segment.b)
	check(course.size() > 2, "El lago tiene un emisario continuo")
	if course.size() <= 2:
		quit(1)
		return
	var mouth: Vector3 = course.back()
	var open_sea := mouth + Vector3.RIGHT * 24
	course.append(open_sea)
	var reverse := course.duplicate()
	reverse.reverse()
	var lake = world.lake_rowboat
	var coast = world.east_boats.east2
	coast.settle_mooring()
	for boat in [lake, coast]:
		check(boat.contains_hull(boat.global_position), "%s flota en su amarre" % boat.boat_id)
		check(not boat.contains_hull(Vector3(413, 0, -230)), "%s rechaza tierra junto al cauce" % boat.boat_id)
		check(not boat.contains_hull(Coast.PIER), "%s respeta el muelle" % boat.boat_id)
		check(not boat.contains_hull(Vector3(Coast.BOUNDS.end.x + 1, 0, mouth.z)), "%s respeta el límite marítimo" % boat.boat_id)
	var lake_home: Vector3 = lake.global_position
	if board_at_berth(lake) and row_to(lake, course, "lago → mar"):
		check(world.get_sea_depth_at(lake.global_position) > 2.0, "El bote del lago alcanza mar abierto")
		check_restore(lake)
		var to_berth := reverse.duplicate()
		to_berth.append(lake_home)
		if row_to(lake, to_berth, "mar → amarre del lago", .15):
			lake.request_action(1, "exit")
			check(lake.occupant == 0, "Se puede volver a desembarcar en el lago")
	# From its own beach berth, first put the bow into deeper coastal water.
	world.net.is_connected = true
	world.net.is_host = true
	var beach_approach := Vector3(open_sea.x, Coast.WATER_Y, coast.global_position.z)
	var to_lake: Array[Vector3] = [beach_approach]
	to_lake.append_array(reverse)
	if board_at_berth(coast) and row_to(coast, to_lake, "playa → lago"):
		check(world.get_river_depth_at(coast.global_position) > 2.0, "El bote de mar alcanza el centro del lago")
		check_restore(coast)
		row_to(coast, course, "lago → mar con el bote de playa")
	# Cross-check physics independently of the depth API, including both shores
	# of the former map seam. A surviving ground sheet would block this check.
	var min_clearance := INF
	for i in range(1, course.size()):
		var a := course[i - 1]
		var b := course[i]
		var steps := maxi(1, ceili(a.distance_to(b) / 1.5))
		for j in steps + 1:
			var p := a.lerp(b, float(j) / steps)
			var q := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 8, p - Vector3.UP * 16, 1)
			q.exclude = hulls
			var hit := world.get_world_3d().direct_space_state.intersect_ray(q)
			if hit.is_empty():
				min_clearance = -INF
			else:
				min_clearance = minf(min_clearance, world.get_river_surface_y_at(p) - hit.position.y)
	check(min_clearance >= 1.0, "Calado físico mínimo en todo el recorrido: %.2f m" % min_clearance)
	for boat in all_boats:
		boat.occupant = 0
	world.free()
	quit(1 if errors else 0)

func board_at_berth(boat) -> bool:
	var shore: Dictionary = boat.find_exit_position()
	if shore.is_empty():
		check(false, "%s carece de orilla accesible en su amarre" % boat.boat_id)
		return false
	boat.world.player.global_position = shore.position
	boat.request_action(1, "enter")
	check(boat.occupant == 1, "%s permite embarcar desde la orilla" % boat.boat_id)
	return boat.occupant == 1

func row_to(boat, points: Array[Vector3], label: String, arrival_radius := 1.0) -> bool:
	var elapsed := 0.0
	for target: Vector3 in points:
		var reached := false
		for step in 3600:
			var offset: Vector3 = target - boat.global_position
			var radius := arrival_radius if target == points.back() else 1.0
			if Vector2(offset.x, offset.z).length() < radius:
				reached = true
				break
			var diff := wrapf(atan2(offset.x, offset.z) - boat.rotation.y, -PI, PI)
			var steer := -clampf(diff * 2.2, -1.0, 1.0)
			var forward := maxf(0.0, cos(diff)) if absf(diff) < 1.1 else 0.0
			boat.accept_input(1, Vector2(steer, -forward))
			boat.simulate(DT)
			elapsed += DT
			var line: float = boat.world.get_river_surface_y_at(boat.global_position)
			if absf(boat.global_position.y + boat.FLOAT_OFFSET - line) > .02:
				check(false, "%s pierde la línea de flotación en %s" % [label, boat.global_position])
				return false
		if not reached:
			check(false, "%s encalla en %s rumbo a %s" % [label, boat.global_position, target])
			return false
	check(true, "%s remando en %.1f s" % [label, elapsed])
	return true

func check_restore(boat) -> void:
	var at: Vector3 = boat.global_position
	var saved: Dictionary = boat.save_state()
	boat.restore_state(saved)
	check(at.distance_to(boat.global_position) < .01, "%s carga su partida en la otra masa de agua" % boat.boat_id)
