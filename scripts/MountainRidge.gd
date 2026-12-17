extends RefCounted
## Terrain3D stamps are keyed by surveyed X/Z (island name on the coast).
## Keep the visual library out of the dedicated server, including at preload.

const HALF_SPAN := 1.2
const AIRCRAFT_LAYER := 1 << 22
const DIR := "res://assets/models/environment/mountains/"
static var _terrain: Resource
static var _visuals: Resource

static func _data() -> Resource:
	if _terrain == null:
		_terrain = load(DIR + "heights.res")
	return _terrain

static func grid_for(key: Variant) -> Image:
	var image: Image = _data().get_meta("grids")[key]
	assert(image.get_format() == Image.FORMAT_RF)
	return image

static func island_shape(key: String) -> ConcavePolygonShape3D:
	return _data().get_meta("island_floors")[key]

static func mesh_for(key: Variant) -> ArrayMesh:
	if _visuals == null:
		_visuals = load(DIR + "meshes.res")
	return _visuals.get_meta("meshes")[key]

static func build(pos: Vector3, radius_x: float, radius_z: float, height: float, yaw: float, backdrop: bool) -> Dictionary:
	var key := Vector2i(roundi(pos.x), roundi(pos.z))
	var sizes: Dictionary = _data().get_meta("sizes")
	var size := Vector3(radius_x, height, radius_z)
	# The protected paths and roots belong to this exact survey. Never
	# substitute a similar peak when the layout and the bake disagree.
	if not sizes.has(key) or not size.is_equal_approx(sizes[key]):
		push_error("Missing or stale Terrain3D survey at %s; rebuild the ranges" % key)
		return {}
	var image := grid_for(key)
	var cells := image.get_width() - 1
	assert(image.get_height() == cells + 1)
	var step := Vector2(radius_x, radius_z) * (2.0 * HALF_SPAN / cells)
	return {"key": key, "pos": pos, "radius_x": radius_x, "radius_z": radius_z, "height": height,
		"yaw_rad": yaw, "backdrop": backdrop, "cells": cells, "step": step,
		"rotation": Vector2(cos(yaw), sin(yaw)), "heights": image.get_data().to_float32_array()}

static func surface_height(hill: Dictionary, x: float, z: float) -> float:
	var pos: Vector3 = hill.pos
	var rot: Vector2 = hill.rotation
	var step: Vector2 = hill.step
	var cells: int = hill.cells
	var dx := x - pos.x
	var dz := z - pos.z
	# Inverse of the mesh's Godot Y rotation, including non-circular footprints.
	var u := (dx * rot.x - dz * rot.y) / step.x + cells * 0.5
	var v := (dx * rot.y + dz * rot.x) / step.y + cells * 0.5
	if u < 0.0 or v < 0.0 or u >= cells or v >= cells:
		return 0.0
	var h: PackedFloat32Array = hill.heights
	var i := floori(v) * (cells + 1) + floori(u)
	var j := i + cells + 1
	u -= floor(u)
	v -= floor(v)
	# Interpolate on the very triangle used for collision, not a bilinear
	# approximation that cuts through the ridgeline at cell diagonals.
	if u + v <= 1.0:
		return maxf(0.0, pos.y + h[i] + u * (h[i + 1] - h[i]) + v * (h[j] - h[i]))
	return maxf(0.0, pos.y + h[j + 1] + (1.0 - u) * (h[j] - h[j + 1]) + (1.0 - v) * (h[i + 1] - h[j + 1]))

## HeightMapShape3D splits each quad along the same diagonal as the bake.
## Keep these shapes separate from the existing ground queries made by AI.
static func add_flight_surface(parent: Node3D, center: Vector3, yaw: float, spacing: Vector2, side: int, heights: PackedFloat32Array) -> void:
	var body := parent.get_node_or_null("MountainFlightCollision") as StaticBody3D
	if body == null:
		body = StaticBody3D.new()
		body.name = "MountainFlightCollision"
		body.collision_layer = AIRCRAFT_LAYER
		body.collision_mask = 0
		parent.add_child(body)
	add_height_map(body, center, yaw, spacing, side, heights)

static func add_height_map(body: StaticBody3D, center: Vector3, yaw: float, spacing: Vector2, side: int, heights: PackedFloat32Array) -> void:
	var surface := HeightMapShape3D.new()
	surface.map_width = side
	surface.map_depth = side
	surface.map_data = heights
	var collision := CollisionShape3D.new()
	collision.shape = surface
	collision.position = center
	collision.rotation.y = yaw
	collision.scale = Vector3(spacing.x, 1.0, spacing.y)
	body.add_child(collision)
