extends SceneTree
## Crowded-world fallback selection: distant props must not affect reach,
## tree-order ties, facing, height or the line-of-sight check.
class Meter extends InteractionRaycast:
	var scans := 0
	func _refresh_props(tree: SceneTree, count: int) -> void:
		scans += 1
		super(tree, count)

var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)
func target(parent: Node3D, at: Vector3) -> Node3D:
	var node := Node3D.new()
	parent.add_child(node)
	node.position = at
	node.add_to_group("interactable")
	return node
func run() -> void:
	var world := Node3D.new()
	root.add_child(world)
	var player := CharacterBody3D.new()
	world.add_child(player)
	var ray := Meter.new()
	player.add_child(ray)
	# Nested distant doors/beds, like the persistent city interior anchors.
	for i in 1200:
		var branch := Node3D.new()
		world.add_child(branch)
		target(branch, Vector3(80 + i % 40, 0, -80 - i / 40))
	# A city street without nearby trees must not scan the forest every prompt.
	for i in 2400:
		var tree := WorldAction.new()
		tree.action_type = "fell_tree"
		tree.position = Vector3(100 + i % 60, 0, -100 - i / 60)
		tree.add_to_group("interactable")
		world.add_child(tree)
	var first := target(world, Vector3(0, 0, -.4))
	var last := target(world, Vector3(0, 0, -.4))
	target(world, Vector3(0, 3.9, -.1))
	target(world, Vector3(0, 0, .2))
	check(ray._find_nearest_interactable(player) == first, "equal-distance tie keeps tree order")
	first.free()
	check(ray._find_nearest_interactable(player) == last, "cached freed target is safely skipped")
	last.remove_from_group("interactable")
	var replacement := target(world, Vector3(0, 0, -.4))
	check(ray._find_nearest_interactable(player) == replacement, "same-size group replacement is visible immediately")
	replacement.free()
	last.add_to_group("interactable")
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(2, 2, .1)
	shape.shape = box
	wall.add_child(shape)
	world.add_child(wall)
	wall.position = Vector3(0, 1, -.2)
	await physics_frame
	await physics_frame
	check(ray._find_nearest_interactable(player) == null, "wall blocks nearby fallback interaction")
	wall.free()
	last.free()
	var wide := Area3D.new()
	var wide_shape := CollisionShape3D.new()
	var wide_box := BoxShape3D.new()
	wide_box.size = Vector3(6, 1, 6)
	wide_shape.shape = wide_box
	wide.add_child(wide_shape)
	world.add_child(wide)
	wide.position = Vector3(0, 0, -3)
	wide.add_to_group("interactable")
	await physics_frame
	check(ray._find_nearest_interactable(player) == wide, "large furniture keeps its padded reach")
	var scans := ray.scans
	for i in 1016:
		var fruit := WorldAction.new()
		fruit.setup("fruit_%d" % i, "eat_food", "Higo", Vector3.ONE, Color.WHITE, false, false)
		fruit.position = Vector3(110 + i % 30, 0, -110 - i / 30)
		world.add_child(fruit)
		if i % 40 == 0:
			ray._find_nearest_interactable(player)
			fruit.mark_depleted()
	var started := Time.get_ticks_usec()
	for i in 100:
		check(ray._find_nearest_interactable(player) == wide, "stable selection with 1200 distant props")
	var elapsed := Time.get_ticks_usec() - started
	check(ray.scans == scans, "streaming and depleting 1016 food actions never rescans the interaction group")
	var shelter := WorldAction.new()
	world.add_child(shelter)
	shelter.setup("shelter_fallback", "shelter", "Refugio", Vector3(2.0, 1.5, 3.0), Color.WHITE, true, false)
	shelter.global_position = Vector3(0, 0, -1.4)
	await physics_frame
	check(ray._find_nearest_interactable(player) == shelter, "nearby shelter enters fallback selection")
	wide.position.z = -30
	shelter.mark_depleted()
	check(not WorldAction.get_nearby_interactables(player.position).has(shelter), "depleted shelter leaves wide candidates")
	var new_prop := target(world, Vector3(0, 0, -.15))
	check(ray._find_nearest_interactable(player) == new_prop, "depletion cannot mask a new prop in the same frame")
	new_prop.free()
	shelter.free()
	wide.free()
	var sapling := WorldAction.new()
	sapling.action_type = "fell_tree"
	sapling.position = Vector3(90, 0, -90)
	sapling.add_to_group("interactable")
	world.add_child(sapling)
	sapling.position = Vector3(0, 0, -1.8)
	check(ray._find_nearest_interactable(player) == sapling, "tree moved into reach is available in the same tick")
	sapling.position = Vector3(90, 0, -90)
	check(ray._find_nearest_interactable(player) == null, "tree moved out of reach leaves the cell")
	# Cross the z=0 cell edge: the centre is beyond the nominal reach, but
	# the near face of the food's box is in range. Inventory still uses 2 m.
	player.position = Vector3(0, 0, 3.7)
	ray.interaction_distance = 3.5
	var food := WorldAction.new()
	world.add_child(food)
	food.setup("meal", "eat_food", "Manzana", Vector3.ONE, Color.WHITE, false, false)
	food.position = Vector3(0, 0, -0.2)
	check(ray._find_nearest_interactable(player) == food, "food retains box reach across cells")
	check(not WorldAction.get_nearby_interactables(player.position).has(food), "inventory does not scan distant food cells")
	food.position = Vector3(0, 0, 2)
	check(WorldAction.get_nearby_interactables(player.position).has(food), "moved food enters inventory range")
	food.position = Vector3(0, 0, -90)
	check(not WorldAction.get_nearby_interactables(player.position, 5.5).has(food), "distant food leaves crafting candidates")
	food.action_type = "pickup_item"
	food.position = Vector3(0, 0, 2)
	check(WorldAction.get_nearby_interactables(player.position).count(food) == 1, "changing type leaves no stale food entry")
	food.action_type = "eat_food"
	food.mark_depleted()
	food.position = player.position
	check(not WorldAction.get_nearby_interactables(player.position).has(food), "moving a depleted pile cannot reindex it")
	food.free()
	var platter := WorldAction.new()
	world.add_child(platter)
	platter.setup("wide_meal", "eat_food", "Comida", Vector3(6, 1, 6), Color.WHITE, false, false)
	platter.position = Vector3(0, 0, -2.5)
	check(ray._find_nearest_interactable(player) == platter, "oversized food keeps its full box reach")
	platter.free()
	await _table(world, player, ray)
	await _orchard(world, player, ray)
	print("INTERACTION_RAYCAST failures=", failures, " mean_query_ms=", elapsed / 100000.0, " scans=", ray.scans)
	world.free()
	quit(1 if failures else 0)

func _table(world: Node3D, player: CharacterBody3D, ray: Meter) -> void:
	player.position = Vector3(20, 0, 20)
	var camera := Camera3D.new()
	player.add_child(camera)
	camera.position = PlayerController.THIRD_PERSON_CAMERA_POS
	var supplies: Array[WorldAction] = []
	for id in ["bottle", "bandage"]:
		var item := WorldAction.new()
		item.setup(id, "pickup_item", id, Vector3(.54, .39, .54), Color.WHITE, false, false)
		item.disable_collision()
		item.position = player.position + Vector3(.78 * supplies.size(), .96, -1.3)
		world.add_child(item)
		supplies.append(item)
	var bandage := supplies[1]
	camera.look_at(bandage.position + Vector3.UP * .1)
	await physics_frame
	check(ray.get_aimed_interactable(player, camera) == bandage and ray.get_interactable(player, camera) == bandage,
		"The third-person reticle selects the bandage, not the nearer bottle")
	player.position.z += .55
	camera.look_at(bandage.position + Vector3.UP * .1)
	check(ray.get_aimed_interactable(player, camera) == null, "The extended camera trace cannot collect beyond two metres")
	for item in supplies:
		item.free()
	camera.free()

func _orchard(world: Node3D, player: CharacterBody3D, ray: Meter) -> void:
	player.position = Vector3(-1851.69, 23, 194.43)
	player.rotation.y = PI
	var camera := Camera3D.new()
	player.add_child(camera)
	camera.position = Vector3(0, 2.8, 6.5)
	var tree := WorldAction.new()
	tree.setup("pick_fruit_test", "pick_fruit", "Naranjo", Vector3(1.35, 3.2, 1.35), Color.WHITE, true, false)
	tree.disable_collision()
	tree.position = player.position + Vector3.BACK * 2.4
	world.add_child(tree)
	camera.look_at(tree.position + Vector3.UP * 1.6)
	await physics_frame
	await physics_frame
	check(ray.get_interactable(player, camera) == tree, "the third-person camera can target a nearby fruit tree")
	camera.look_at(tree.position + Vector3.UP * 2.9)
	check(ray.get_aimed_interactable(player, camera) == tree, "looking up the trunk works too")
	camera.look_at(tree.position + Vector3.RIGHT * 3)
	check(ray.get_interactable(player, camera) == null, "an off-axis fruit tree does not steal the prompt")
	var mushroom := WorldAction.new()
	mushroom.setup("mushroom_test", "eat_food", "Seta", Vector3.ONE * .2, Color.WHITE, false, false)
	mushroom.disable_collision()
	mushroom.position = player.position + Vector3(1.1, 0, 1.6)
	world.add_child(mushroom)
	camera.look_at(mushroom.position + Vector3.UP * .1)
	await physics_frame
	check(ray.get_aimed_interactable(player, camera) == mushroom, "the reticle identifies the exact mushroom at the player's feet")
	mushroom.position = player.position + Vector3.FORWARD
	camera.look_at(mushroom.position + Vector3.UP * .1)
	await physics_frame
	check(ray.get_interactable(player, camera) == null, "a mushroom between the camera and the player's back is not in front of them")
	mushroom.free()
	camera.look_at(tree.position + Vector3.UP * 2.9)
	var wall := StaticBody3D.new()
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(3, 2.2, .1)
	shape.shape = box
	wall.add_child(shape)
	wall.position = player.position + Vector3(0, 1.1, 1.2)
	world.add_child(wall)
	await physics_frame
	check(ray.get_interactable(player, camera) == null, "seeing over a wall does not allow harvesting through it")
	wall.free()
	player.position.z -= 2.1
	camera.position.z = 1.0
	camera.look_at(tree.position + Vector3.UP * 1.6)
	await physics_frame
	check(ray.get_interactable(player, camera) == null, "a shortened boom cannot extend the player's reach")
