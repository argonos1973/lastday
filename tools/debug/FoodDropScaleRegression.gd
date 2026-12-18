extends SceneTree

# Exercise both freshly spawned pickups and the visuals recreated from a
# network/save entry. Measure the actual imported meshes, not just node.scale.
const Bounds = preload("res://scripts/NodeUtils.gd")
const Food = preload("res://scripts/Item.gd")
const Recipes = preload("res://scripts/GameConst.gd")

class TestWorld extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

	func _exit_tree() -> void:
		pass

var failures := 0
var drops := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, label: String) -> void:
	if not ok:
		print("FAIL: ", label)
		failures += 1

func _run() -> void:
	var world := TestWorld.new()
	root.add_child(world)
	seed(20261208)
	var models := {
		"Lata de guiso": "canned_food_low.glb",
		"Lata de guiso abierta": "canned_food_low.glb",
		"Lata de comida": "canned_food_low.glb",
		"Lata de atun": "food_can_415g.glb",
		"Lata de atun abierta": "food_can_415g.glb",
		"Bayas silvestres": "farm_berries.glb",
		"Carne humana": "cc0_-_raw_meat_4.glb",
		"Carne asada": "skewer_meat.tscn",
		"Comida desconocida": "",
	}
	for recipe in Recipes.COOKED_MEAT.values():
		models[recipe[0]] = "skewer_meat.tscn"
	for item in Food.PERISHABLE_FOODS:
		var paths := world._get_drop_model_paths(item, "food")
		_check(not paths.is_empty() and not paths.has(world.CANNED_FOOD_LOW_MODEL)
			and not paths.has(world.FOOD_CAN_415G_MODEL), item + " needs a non-can model")
	for item in models:
		for source in ["ground", "network", "snapshot"]:
			_check_drop(world, item, models[item], source)
	print("FoodDropScaleRegression drops=%d failures=%d" % [drops, failures])
	world.free()
	quit(1 if failures else 0)

func _check_drop(world: TestWorld, item: String, model: String, source: String) -> void:
	drops += 1
	var id := "food_%d" % drops
	var pos := Vector3(-16.69, 0.0558, 31.42)
	var label := item + " " + source
	match source:
		"ground":
			world._spawn_ground_pickup(item, "food", pos, 0.3, 1, 12.0, id)
		"network":
			_check(world._net_item_dropped(id, item, "food", 0.3, 1, 12.0, pos), label + " rejected")
		"snapshot":
			var entry := {"id": id, "name": item, "type": "food", "weight": 0.3,
				"qty": 1, "use": 12.0, "pos": [pos.x, pos.y, pos.z]}
			world._net_sync_world_state([], [entry], [], [], [])
	var action = world.world_actions_by_id.get(id)
	_check(is_instance_valid(action) and action.get_meta("item_name", "") == item, label + " action")
	var ready := not item.begins_with("Lata de ") or item.ends_with(" abierta")
	_check(is_instance_valid(action) and action.can_eat_from_ground() == ready, label + " direct meal availability")
	var visual := world.get_node_or_null("Pickup_" + id) as Node3D
	_check(visual != null, label + " missing visual")
	if visual == null:
		return
	var size := Bounds.compute_node_world_aabb(visual).size
	var extent := size[size.max_axis_index()]
	print(label, " model=", visual.scene_file_path.get_file(), " size=", size)
	_check(visual.scene_file_path.get_file() == model, label + " wrong model")
	_check(extent > 0.01 and extent < 1.0, label + " implausible size")
