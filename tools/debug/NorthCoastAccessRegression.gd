extends "res://tools/debug/ServerWorldRegression.gd"
## Proves that the eastern rim is a real walkable continuation: the signed
## coastal footpath starts on the existing Cima-lake trail, crosses the low
## pass, reaches dry sand and climbs the vegetated mountain flank.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")

class Walker extends Fixtures.TestPlayer:
	func _ready() -> void:
		super()
		_create_body()
	func _sync_held_item() -> void:
		if hands != null:
			hands.current_item = get_held_item()
	func play_action_animation(_action: String, _duration := 1.1): pass
	func _play_consumption_audio(_drink: bool, _duration: float, _serial: int): pass
	func _play_bottle_fill_audio(_duration: float, _serial: int): pass
	func _stop_consumption_audio(): pass

func dense_line(line: Array, step := 4.0) -> Array:
	var result := []
	for i in range(1,line.size()):
		var a: Vector2 = line[i-1]
		var b: Vector2 = line[i]
		var length := a.distance_to(b)
		var pieces := maxi(1,ceili(length/step))
		if result.is_empty():
			result.append(Vector3(a.x,0,a.y))
		for j in range(1,pieces+1):
			var p := a.lerp(b,float(j)/pieces)
			result.append(Vector3(p.x,0,p.y))
	return result

func summit_route() -> Array:
	var beach: Array = CoastTrail.LINES[0]
	var junction := -1
	for i in beach.size():
		if (beach[i] as Vector2) == Vector2(448,-660):
			junction = i
			break
	assert(junction > 0)
	var line: Array = beach.slice(0,junction+1)
	line.append_array((CoastTrail.LINES[1] as Array).slice(1))
	return dense_line(line)

func run() -> void:
	var world: World = await generate_world()
	await physics_frame
	var beach := dense_line(CoastTrail.LINES[0])
	var summit := summit_route()
	check(beach.size() > 120 and summit.size() > 240,
		"Coastal access path is continuous from the existing trail to beach and high collado")
	var max_swash := 0.0
	for p: Vector3 in beach:
		if p.x >= 508.0:
			max_swash = maxf(max_swash,world.get_sea_walk_depth_at(p))
	print("NORTH_COAST_SWASH max=",max_swash)
	check(max_swash <= .32,
		"Beach approach never requires more than knee-deep swash (max=%.3f)" % max_swash)
	await walk_route(world,beach,"beach")
	beach.reverse()
	await walk_route(world,beach,"beach_return")
	await walk_route(world,summit,"summit")
	summit.reverse()
	await walk_route(world,summit,"summit_return")
	print("NORTH_COAST_ACCESS failures=",failures)
	quit(1 if failures else 0)

func walk_route(world: World, route: Array, label: String) -> void:
	var actor := Walker.new()
	world.add_child(actor)
	actor.stats.set_process(false)
	actor.position = route.front()
	actor.position.y = world._get_exact_ground_y(actor.position.x,actor.position.z)+.03
	actor.velocity = Vector3.ZERO
	actor.walk_speed = 6.0
	await physics_frame
	await physics_frame
	var waypoint := 1
	var blocked_ticks := 0
	var max_step := 0.0
	var highest := -INF
	Input.action_press("move_forward")
	for tick in 7000:
		var heading: Vector3 = route[waypoint]-actor.position
		heading.y = 0
		actor.rotation.y = atan2(-heading.x,-heading.z)
		for substep in 4:
			var before := actor.position.y
			actor._physics_process_impl(1.0/60.0)
			max_step = maxf(max_step,absf(actor.position.y-before))
		await physics_frame
		highest = maxf(highest,actor.position.y)
		if Vector2(actor.position.x-route[waypoint].x,actor.position.z-route[waypoint].z).length() < .75:
			waypoint += 1
			if waypoint == route.size():
				break
		elif tick % 180 == 179 and actor.velocity.length_squared() < .04:
			blocked_ticks += 1
	Input.action_release("move_forward")
	var end: Vector3 = route.back()
	var flat_end := Vector2(actor.position.x-end.x,actor.position.z-end.z).length()
	print("NORTH_COAST_WALK ",label," pos=",actor.position," target=",end," waypoint=",waypoint,"/",route.size(),
		" blocked=",blocked_ticks," step=",max_step," highest=",highest)
	check(waypoint == route.size() and flat_end < .9,
		"Player walks the northern coastal "+label+" route")
	check(blocked_ticks <= 2 and max_step < .48,
		"Northern coastal "+label+" route has no wall or impossible step")
	if label == "summit":
		check(highest > 115.0,"Coastal mountain route climbs into the high vegetated terrain")
	else:
		check(world.get_sea_walk_depth_at(Vector3(548,0,-680)) > 1.0,
			"Beach route ends beside real northern sea water")
	actor.free()
	await process_frame
