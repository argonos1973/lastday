extends Node3D
## Floating wooden marker buoy riding the coastal swell. Visual only: no
## collision, no world action, never spawned on the dedicated server.
const Swell = preload("res://scripts/SeaSwell.gd")

var anchor := Vector3.ZERO
var visual: Node3D = null

func _process(_delta: float) -> void:
	if visual == null:
		return
	var t := Swell.seconds()
	visual.transform = Swell.pose(anchor, global_basis, t, .85, Swell.wind_scale(get_tree().current_scene, t))
