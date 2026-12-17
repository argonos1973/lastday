extends SceneTree
## Test the imported barn and the dedicated shell with the player's real capsule.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const ORIGIN := Vector3(45, 0, 120)

class World extends Fixtures.TestWorld:
	func _exit_tree() -> void: pass
	func _create_barn_grass(_origin: Vector3, _w: float, _d: float, _y: float) -> void: pass

class Walker extends Fixtures.TestPlayer:
	func _ready() -> void:
		super()
		_create_body()

var errors := 0
var checks := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(message)

func _run() -> void:
	for dedicated in [true, false]:
		var world := World.new()
		root.add_child(world)
		current_scene = world
		world.net = Fixtures.TestNetwork.new()
		world.net.is_connected = false
		world.net.is_dedicated_server = dedicated
		world.add_child(world.net)
		world._create_invisible_collision_box("Field", ORIGIN - Vector3.UP, Vector3(40, 1, 40))
		if dedicated:
			world._register_server_house_blockers()
			world._create_barn_shell_colliders(ORIGIN)
			_check(world.find_children("*", "VisualInstance3D", true, false).is_empty()
				and not ResourceLoader.has_cached(world.BARN_MODEL), "Dedicated shell loads no barn art")
		else:
			world._create_barn(ORIGIN)
			var model := world.get_node("OldWoodenBarn") as Node3D
			var box := NodeUtils.compute_node_world_aabb(model)
			_check(absf(box.size.x - 8.0) < .001 and absf(box.get_center().x - ORIGIN.x) < .001
				and absf(box.get_center().z - ORIGIN.z) < .001, "Original barn scale and pivot")
		await physics_frame
		await physics_frame
		var barn := {}
		for blocker in world.wildlife_blockers:
			if blocker.has("back_door_x") and blocker.house_bounds.has_point(Vector2(ORIGIN.x, ORIGIN.z)):
				barn = blocker
		_check(not barn.is_empty(), "Navigation knows the barn")
		if not barn.is_empty():
			_check_gates(world, barn)
			var walker := Walker.new()
			world.add_child(walker)
			world.player = walker
			walker.stats.set_process(false)
			for direction in [-1, 1]:
				await _walk(walker, barn, direction)
		world.free()
		await process_frame
	print("BARN checks=", checks, " errors=", errors)
	quit(1 if errors else 0)

func _check_gates(world: World, barn: Dictionary) -> void:
	var manager := SurvivorBotManager.new()
	manager.world = world
	var space := world.get_world_3d().direct_space_state
	var bounds: Rect2 = barn.house_bounds
	for back in [false, true]:
		var z := bounds.end.y if back else bounds.position.y
		var x: float = barn.back_door_x if back else barn.front_door_x
		var half: float = (barn.back_door_w if back else barn.front_door_w) * .5
		for offset in [-half - .08, -half + .08, 0, half - .08, half + .08]:
			var p := Vector3(x + offset, 1.3, z)
			var a := p + Vector3.FORWARD * .7
			var b := p - Vector3.FORWARD * .7
			var blocked := absf(offset) > half
			for pair in [[a, b], [b, a]]:
				var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pair[0], pair[1], 5))
				_check(hit.is_empty() != blocked, "Physical jamb at %s blocked=%s" % [p, blocked])
			_check(manager._wall_between(a, b) == blocked, "Bot jamb at %s blocked=%s" % [p, blocked])
	var left := ORIGIN + Vector3(-.74, 1.3, -9)
	_check(not manager._wall_between(left + Vector3.FORWARD, left + Vector3.BACK), "Second front bay is open")
	var roof := space.intersect_ray(PhysicsRayQueryParameters3D.create(ORIGIN + Vector3.UP * 12, ORIGIN, 4))
	_check(not roof.is_empty() and roof.collider == world.get_node("BarnRoof"), "Roof over the aisle")
	manager.free()

func _walk(actor: Walker, barn: Dictionary, direction: int) -> void:
	var bounds: Rect2 = barn.house_bounds
	var route := [Vector3(barn.front_door_x, .05, bounds.position.y - 2),
		Vector3(barn.front_door_x, .05, bounds.position.y + 3),
		Vector3(barn.back_door_x, .05, bounds.end.y - 2),
		Vector3(barn.back_door_x, .05, bounds.end.y + 2)]
	if direction < 0:
		route.reverse()
	actor.position = route[0]
	actor.velocity = Vector3.ZERO
	var waypoint := 1
	Input.action_press("move_forward")
	for tick in 720:
		await physics_frame
		var heading: Vector3 = route[waypoint] - actor.position
		actor.rotation.y = atan2(-heading.x, -heading.z)
		actor._physics_process_impl(1.0 / 60.0)
		if Vector2(heading.x, heading.z).length() < .22:
			waypoint += 1
			if waypoint == route.size():
				break
	Input.action_release("move_forward")
	_check(waypoint == route.size(), "Player blocked walking %d at %s" % [direction, actor.position])
