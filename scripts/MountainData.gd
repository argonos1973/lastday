extends Resource
## Terrain3D is an authoring tool. Physics and gameplay use just the RF grid
## and the untextured collision geometry baked from the granite and tower.
const STEPS := 290
const DIR := "res://assets/models/environment/northwest/"
const COLLISION_PATH := "res://assets/models/environment/northwest/collision.res"
const TOWER_PATH := "res://assets/models/props/military_comms_tower.glb"
const ROCKS := ["lake_outcrop_0", "lake_outcrop_1", "lake_outcrop_2",
	"lake_boulder_0", "lake_boulder_1", "lake_boulder_2"]
# Only the first six variants have mountain scatter radii.
const SHORE_ROCKS := ROCKS + ["lake_slab_0", "lake_slab_1", "lake_slab_2"]

@export var rock_faces: Array[PackedVector3Array] = []
@export var radii := PackedFloat32Array()
@export var tower: ConcavePolygonShape3D

static func read_grid() -> PackedFloat32Array:
	var image := load(DIR + "heights.res") as Image
	assert(image.get_format() == Image.FORMAT_RF and image.get_size() == Vector2i.ONE * (STEPS + 1))
	return image.get_data().to_float32_array()

static func mesh() -> ArrayMesh:
	return load(DIR + "massif.res") as ArrayMesh

static func rock_mesh(index: int) -> ArrayMesh:
	var scene := load(GameConst.LAKE_DIR + SHORE_ROCKS[index] + ".glb") as PackedScene
	var source := scene.instantiate()
	var part := source.find_children("*", "MeshInstance3D", true, false)[0] as MeshInstance3D
	var rock := part.mesh as ArrayMesh
	source.free()
	return rock

func shore_shape(path: String) -> ConcavePolygonShape3D:
	var index := SHORE_ROCKS.find(path.get_file().get_basename())
	assert(index >= 0 and index < rock_faces.size(), "Rebuild granite collision for " + path)
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(rock_faces[index])
	return shape
