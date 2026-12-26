extends RefCounted
## Terrain3D stamps are keyed by surveyed X/Z (island name on the coast).
## Keep the visual library out of the dedicated server, including at preload.

const HALF_SPAN := 1.2
const AIRCRAFT_LAYER := 1 << 22
const DIR := "res://assets/models/environment/mountains/"
static var _terrain: Resource
static var _visuals: Resource

# Fill the ground under and between the surveyed peaks. Do not resize the
# original grid: its origin indexes the carved riverbed and the water mask.
static func approaches(extent: float, south: float, horizon := 0.0) -> Array[Rect2]:
	var west := GameConst.WEST_SEAM
	var north := GameConst.MOUNTAIN_NORTH - horizon
	var end := GameConst.MOUNTAIN_SOUTH + horizon
	return [
		Rect2(west, north, -extent - west, end - north),
		Rect2(-extent, north, 2.0 * extent, -extent - north),
		Rect2(-extent, south, 2.0 * extent, end - south),
	]

static func build_approaches(world, extent: float, south: float, floor_y: float) -> void:
	var strips := approaches(extent, south)
	for i in strips.size():
		var strip := strips[i]
		var mid := strip.get_center()
		world._create_invisible_collision_box("MountainGround%d" % i, Vector3(mid.x, -floor_y, mid.y),
			Vector3(strip.size.x, 2.0 * floor_y, strip.size.y))
	# Only close the two short eastern ends. The entire beach between them
	# remains open, including the old southern edge of the valley.
	var west := GameConst.MOUNTAIN_WEST
	var north := GameConst.MOUNTAIN_NORTH
	var end := GameConst.MOUNTAIN_SOUTH
	# Open exactly the surveyed mouth of the first northern valley. Every
	# other approach keeps the old wall; the valley's own outer rim is closed
	# by the last three segments so nobody can walk or fly into unbuilt ground.
	var corners := [
		[Vector2(extent, -extent), Vector2(extent, north)],
		[Vector2(extent, north), Vector2(GameConst.NORTH_EAST, north)],
		[Vector2(GameConst.NORTH_WEST, north), Vector2(west, north)],
		[Vector2(west, north), Vector2(west, end)],
		[Vector2(west, end), Vector2(extent, end)],
		[Vector2(extent, end), Vector2(extent, south)],
		[Vector2(GameConst.NORTH_WEST, north), Vector2(GameConst.NORTH_WEST, GameConst.NORTH_FAR)],
		# The eastern rim is no longer a wall: the surveyed coastal mountains
		# continue beyond it. Only the outer northern perimeter remains closed,
		# now extended across that coastal survey until the sea boundary takes over.
		[Vector2(GameConst.NORTH_WEST, GameConst.NORTH_FAR), Vector2(840.0, GameConst.NORTH_FAR)],
	]
	for i in range(corners.size()):
		var mid: Vector2 = (corners[i][0] + corners[i][1]) * .5
		var span: Vector2 = (corners[i][1] - corners[i][0]).abs()
		# The first northern valley rises to 225 m at its outer rim. The old
		# 190 m wall was enough for the 56 m massif, but here its top would be a
		# walkable shortcut into unbuilt ground. Keep the mouth itself unchanged.
		var height := 500.0 if i >= 6 else (190.0 if mid.x < 0 or mid.y <= north+1.0 else 70.0)
		world._create_invisible_collision_box("MountainLimit%d" % (i+1), Vector3(mid.x, -1, mid.y),
			Vector3(span.x + .5, height, span.y + .5))

static func _outside_north_valley(strip: Rect2) -> Array[Rect2]:
	# The decorative apron predates the first valley and is a single flat plane.
	# Where the surveyed mountain now exists, that plane slices through the new
	# cliffs as enormous straight shards. Carve only the visual strips; the
	# physical fallback still comes from the original unsplit rectangles.
	var valley := Rect2(GameConst.NORTH_WEST,-100000.0,
		840.0-GameConst.NORTH_WEST,100000.0+GameConst.MOUNTAIN_NORTH)
	if not strip.intersects(valley):
		return [strip]
	var left := maxf(strip.position.x,valley.position.x)
	var right := minf(strip.end.x,valley.end.x)
	var top := maxf(strip.position.y,valley.position.y)
	var bottom := minf(strip.end.y,valley.end.y)
	var pieces: Array[Rect2] = []
	if top > strip.position.y:
		pieces.append(Rect2(strip.position.x,strip.position.y,strip.size.x,top-strip.position.y))
	if bottom < strip.end.y:
		pieces.append(Rect2(strip.position.x,bottom,strip.size.x,strip.end.y-bottom))
	if left > strip.position.x:
		pieces.append(Rect2(strip.position.x,top,left-strip.position.x,bottom-top))
	if right < strip.end.x:
		pieces.append(Rect2(right,top,strip.end.x-right,bottom-top))
	return pieces

static func draw_approaches(world, extent: float, south: float, material: Material, y: float) -> void:
	# Continue the same world-space soil past the outer fence so a player
	# looking back from a summit never sees a cut edge against the sky.
	var pieces := []
	var strips := approaches(extent, south, 2500.0)
	for i in strips.size():
		for strip: Rect2 in _outside_north_valley(strips[i]):
			pieces.append([strip,i])
	for i in pieces.size():
		var strip: Rect2 = pieces[i][0]
		var source: int = pieces[i][1]
		var mid := strip.get_center()
		var terrain := MeshInstance3D.new()
		terrain.name = "MountainApproach%d" % i
		var plane := PlaneMesh.new()
		plane.size = strip.size
		terrain.mesh = plane
		terrain.position = Vector3(mid.x, y, mid.y)
		if source == 0:
			# Meet the exact dry survey edge, then descend to the original
			# forest plane. A vertical gap here shows the sky at grazing angles.
			var rise := preload("res://scripts/RiverTerrain.gd").DRY_HEIGHT - y
			terrain.position.y += rise*.5
			terrain.rotation.z = -atan2(rise,strip.size.x)
			plane.size.x = Vector2(strip.size.x,rise).length()
		terrain.material_override = material
		terrain.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(terrain)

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
