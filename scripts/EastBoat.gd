extends "res://scripts/Rowboat.gd"

const Coast = preload("res://scripts/EastCoast.gd")

# Per-boat waterline home: the pier launch uses the authored launch mesh and
# the historic berth; beach boats are rowboats moored in the shallows.
var mooring := Coast.MOORING
var rowboat_visual := false

func _ready() -> void:
	super()
	if visual:
		for m in visual.find_children("*","MeshInstance3D",true,false):
			m.visibility_range_end = 145

func _visual_model() -> PackedScene:
	return MODEL if rowboat_visual else load(Coast.DIR+"launch.glb")

func contains_hull_at(pos: Vector3, yaw: float) -> bool:
	if not Coast.BOUNDS.grow(-3).has_point(Vector2(pos.x,pos.z)):
		return false
	var heading := Vector3(sin(yaw),0,cos(yaw))
	var side := Vector3(cos(yaw),0,-sin(yaw))
	for point in [pos, pos+heading*2.35, pos-heading*2.35, pos+side, pos-side]:
		if absf(point.x-Coast.PIER.x) <= 10.25 and absf(point.z-Coast.PIER.z) <= 1.22:
			return false
		if world.get_sea_depth_at(point) < .27:
			return false
	return true

func clamp_to_lake(pos: Vector3) -> Vector3:
	return Vector3(pos.x,mooring.y,pos.z) if contains_hull(pos) else mooring

func find_exit_at(at: Vector3) -> Dictionary:
	if at.x>Coast.PIER.x+15 and world.get_sea_depth_at(at)>1.8:
		return {}
	for r in [2.4,3.5,4.4]:
		for i in 12:
			var p: Vector3 = at + Vector3.RIGHT.rotated(Vector3.UP,TAU*i/12)*r
			var hit: Dictionary = world.east_ground_hit(p)
			if hit.is_empty() or hit.normal.y < .8 or hit.position.y < Coast.WATER_Y+.015 or hit.position.y > 1.5:
				continue
			var pos: Vector3 = hit.position + Vector3.UP*.08
			if _exit_clear(pos):
				return {"position":pos}
	return {}
