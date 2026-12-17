extends Resource
## Persistent placements that used to exist only as a side effect of drawing
## the lake, meadows and village interiors. No meshes or materials on the server.
@export var shrub_ids := PackedInt64Array()
@export var shrub_roots: Array[Transform3D] = []
@export var shrub_models := PackedByteArray()
@export var furniture: Dictionary = {} # floor plan -> local XZ footprints
@export var city_furniture: Dictionary = {} # building ID -> floor -> local XZ footprints
