extends SceneTree
## Export only the real game tree meshes/materials and water/terrain resources.
## Run with the graphical renderer: headless MultiMesh readback is not supported.

const C=preload("res://scripts/CoastLandscape.gd")
const Military=preload("res://scripts/CoastMilitary.gd")
const Fixture=preload("res://scripts/RowboatRegression.gd")
const DIR="res://tools/prototypes/coast/assets/"
var copied: Dictionary={}

func copy_dependencies(path: String) -> void:
	for dependency in ResourceLoader.get_dependencies(path):
		var source:=dependency.get_slice("::",dependency.get_slice_count("::")-1)
		if copied.has(source) or not source.begins_with("res://"):
			continue
		copied[source]=true
		var target: String="res://tools/prototypes/coast/"+source.trim_prefix("res://")
		DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(target.get_base_dir()))
		assert(DirAccess.copy_absolute(source,target)==OK,"Copy "+source)
		if FileAccess.file_exists(source+".import"):
			assert(DirAccess.copy_absolute(source+".import",target+".import")==OK)
		copy_dependencies(source)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world:=Fixture.TestWorld.new()
	root.add_child(world)
	var start:=world.get_child_count()
	Military.create(world,false)
	await process_frame
	var military:=Node3D.new()
	military.name="InstalacionesMilitares"
	military.position=-Military.OFFSET
	root.add_child(military)
	while world.get_child_count()>start:
		var node:=world.get_child(start)
		world.remove_child(node)
		military.add_child(node)
	for node in military.find_children("*","",true,false):
		# Flatten the instance as well as its children, or reloading duplicates GLB meshes.
		node.scene_file_path=""
		node.owner=military
	var installation:=PackedScene.new()
	installation.pack(military)
	var err:=ResourceSaver.save(installation,DIR+"military.scn",ResourceSaver.FLAG_COMPRESS)
	military.free()
	world._load_forest_tree_pack()
	var forest:=C.preview_forest(world._forest_tree_meshes)
	var scene:=PackedScene.new()
	scene.pack(forest)
	err|=ResourceSaver.save(scene,DIR+"forest.scn",ResourceSaver.FLAG_COMPRESS)
	forest.free()
	err|=ResourceSaver.save(MaterialFactory.make_river_water_material(),DIR+"lake_water.res",
		ResourceSaver.FLAG_COMPRESS)
	err|=ResourceSaver.save(C.ground_material(),DIR+"island_ground.res",
		ResourceSaver.FLAG_COMPRESS)
	for name in ["forest.scn","lake_water.res","island_ground.res","military.scn"]:
		copy_dependencies(DIR+name)
	print("PREVIEW_EXPORT error=",err," shared_dependencies=",copied.size())
	world.queue_free()
	await process_frame
	quit(int(err!=OK))
