extends SceneTree
## Run in an imported preview with the production GLBs. Copy only the collision
## branches, never scene references, materials or render geometry.
const Physics = preload("res://scripts/StructurePhysics.gd")
const City = preload("res://scripts/CityBlock.gd")
const Streets = preload("res://scripts/CityStreetscape.gd")
const Bed = preload("res://scripts/BedInteractable.gd")

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass

var data := Physics.new()
var shared := {}

func _initialize() -> void:
	call_deferred("_run")

func _copy(source: Node3D, parent: Node3D, shell: Node3D, model: String) -> void:
	if source is Door:
		return
	var node: Node3D
	if source is CollisionShape3D:
		var collider := CollisionShape3D.new()
		# Sixteen residences reuse the same four sets of solid triangles.
		var shape := (source as CollisionShape3D).shape
		if shape is ConcavePolygonShape3D:
			var key := model + "/" + str(source.get_parent().name)
			if shared.has(key):
				assert(shared[key].get_faces() == shape.get_faces())
			else:
				shared[key] = shape
			shape = shared[key]
		collider.shape = shape
		node = collider
	elif source is StaticBody3D:
		var body := StaticBody3D.new()
		body.collision_layer = source.collision_layer
		body.collision_mask = source.collision_mask
		for group in ["stair_surface", "prop_collision"]:
			if source.is_in_group(group):
				body.add_to_group(group, true)
		node = body
	elif source is Bed:
		var bed := Bed.new()
		bed.bed_position = source.bed_position
		node = bed
	elif source.get_child_count() > 0:
		node = Node3D.new()
	else:
		return
	if not str(source.name).begins_with("@"):
		node.name = source.name
	node.transform = source.transform
	parent.add_child(node, true)
	node.owner = shell
	for child in source.get_children():
		if child is Node3D:
			_copy(child, node, shell, model)
	if node.get_child_count() == 0 and not node is CollisionShape3D:
		node.free()

func _pack(id: String, source: Node3D, model: String) -> void:
	var shell := Node3D.new()
	shell.name = source.name
	for child in source.get_children():
		if child is Node3D:
			_copy(child, shell, shell, model)
	var scene := PackedScene.new()
	var result := scene.pack(shell)
	assert(result == OK and shell.get_child_count() > 0)
	data.shells[id] = scene
	shell.free()

func _run() -> void:
	var path := OS.get_cmdline_user_args()[-1]
	if not path.is_absolute_path() or FileAccess.file_exists(path):
		push_error("Pass a new absolute .res output path")
		quit(1)
		return
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	root.add_child(world)
	current_scene = world
	var district := City.new()
	district.position = world.CityExpansion.CENTER
	world.add_child(district)
	for i in City.BUILDINGS.size():
		var building := district.bake_contact_model(i)
		_pack(City.BUILDINGS[i].id, building, City.asset_path(i))
	Streets.create(world, false)
	for id in ["CityClockTower", "DistrictPlaza"]:
		_pack(id, world.get_node(id), id)
	data.pavement_faces = world.get_node("DistrictPavements").multimesh.mesh.get_faces()
	world.free()
	var result := ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)
	print("STRUCTURES shells=", data.shells.size(), " shared=", shared.size(), " pavement=", data.pavement_faces.size(), " ", error_string(result))
	quit(0 if result == OK else 1)
