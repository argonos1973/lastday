extends Resource
## Geometry-only snapshots of the imported city. Doors are always live nodes
## made by the normal building code; the static shapes have no GLB dependency.
const PATH := "res://assets/models/environment/structure_physics.res"

@export var shells: Dictionary = {}
@export var pavement_faces := PackedVector3Array()

func instantiate(id: String) -> Node3D:
	return (shells[id] as PackedScene).instantiate() as Node3D
