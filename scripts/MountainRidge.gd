extends RefCounted
## Mainland ridges and foothills. The dedicated server reuses the height
## samples for flight collision without creating render meshes or materials.

const HALF_SPAN := 1.2
const SKIRT := -0.18
const AIRCRAFT_LAYER := 1 << 22

static func build(pos: Vector3, radius_x: float, radius_z: float, height: float, yaw: float, backdrop: bool) -> Dictionary:
	var rocky := backdrop or height >= 9.5
	var cells := 38 if rocky else 12
	var step := Vector2(radius_x, radius_z) * (2.0 * HALF_SPAN / cells)
	var noise := FastNoiseLite.new()
	noise.seed = roundi(pos.x * 131.0) ^ (roundi(pos.z * 257.0) << 8) ^ roundi(height * 97.0)
	noise.noise_type = FastNoiseLite.TYPE_SIMPLEX_SMOOTH
	noise.frequency = 1.0
	noise.fractal_octaves = 3
	noise.fractal_gain = 0.43
	var heights := PackedFloat32Array()
	heights.resize((cells + 1) * (cells + 1))
	heights.fill(SKIRT)
	var amplitude := height * (1.85 if backdrop else 1.0)
	var length_bias := noise.get_noise_2d(8.13, 9.5) * 0.21
	var lee := noise.get_noise_2d(-7.74, 3.8) * 0.39
	for z in range(1, cells):
		var v := HALF_SPAN * (2.0 * z / cells - 1.0)
		for x in range(1, cells):
			var u := HALF_SPAN * (2.0 * x / cells - 1.0)
			var radius := sqrt(u * u + v * v)
			if radius >= 1.17:
				continue
			# Break the circular contour into shoulders and drainage gullies,
			# tapering to a low apron where the forest meets the rock.
			var fold := noise.get_noise_2d(u * 1.9 + 3.7, v * 1.55)
			var d := radius * (1.0 + fold * (0.18 if rocky else 0.11))
			if d >= 1.0:
				continue
			var profile := 1.0 - smoothstep(0.0, 1.0, d)
			if rocky:
				# A broken crest running along the ridge instead of a single
				# vertex with a fan of identical conical faces.
				var spur := absf(v + lee + fold * 0.32)
				var crest := 1.0 - smoothstep(0.03, 0.6, spur)
				var spine := 1.0 - smoothstep(0.24, 0.85, absf(u + length_bias))
				var ribs := absf(noise.get_noise_2d(u * 3.6 + 8.0 + v * lee, v * 1.6))
				var scree := noise.get_noise_2d(u * 7.5, v * 5.0 + 1.7)
				var relief := (0.32 - ribs) * 0.38 + scree * 0.105 + fold * 0.15
				var apron := lerpf(profile, 1.0 - d, 0.38)
				profile = apron * 0.61 + (crest * spine * 0.39 + relief) * (1.0 - smoothstep(0.3, 0.95, d))
			heights[z * (cells + 1) + x] = maxf(SKIRT, profile * amplitude + SKIRT * smoothstep(0.76, 1.0, d))
	return {"pos": pos, "radius_x": radius_x, "radius_z": radius_z, "height": height,
		"yaw_rad": yaw, "backdrop": backdrop, "cells": cells, "step": step,
		"rotation": Vector2(cos(yaw), sin(yaw)), "heights": heights}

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

## HeightMapShape3D splits each quad along the same diagonal as mesh_for.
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

static func mesh_for(hill: Dictionary) -> ArrayMesh:
	var h: PackedFloat32Array = hill.heights
	var step: Vector2 = hill.step
	var cells: int = hill.cells
	var side := cells + 1
	var verts := PackedVector3Array()
	var normals := PackedVector3Array()
	var colors := PackedColorArray()
	var indices := PackedInt32Array()
	verts.resize(h.size())
	normals.resize(h.size())
	colors.resize(h.size())
	for z in side:
		for x in side:
			var i := z * side + x
			verts[i] = Vector3((x - cells * 0.5) * step.x, h[i], (z - cells * 0.5) * step.y)
			var left := h[i - 1] if x else SKIRT
			var right := h[i + 1] if x < cells else SKIRT
			var north := h[i - side] if z else SKIRT
			var south := h[i + side] if z < cells else SKIRT
			normals[i] = Vector3((left - right) / (2.0 * step.x), 1.0, (north - south) / (2.0 * step.y)).normalized()
			var hollow := (left + right + north + south - h[i] * 4.0) / (step.x + step.y)
			var ao := clampf(0.93 - hollow * 0.45, 0.42, 1.0)
			colors[i] = Color(ao, ao, ao, 1.0)
			if x == cells or z == cells:
				continue
			var j := i + side
			if maxf(maxf(h[i], h[i + 1]), maxf(h[j], h[j + 1])) <= 0.0:
				continue
			indices.append_array(PackedInt32Array([i, i + 1, j, i + 1, j + 1, j]))
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = verts
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_COLOR] = colors
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh
