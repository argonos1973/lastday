extends SceneTree
## Integration checks use both real terrain paths in one physics space.
const Mountain = preload("res://scripts/HighMountainZone.gd")
const Ridge = preload("res://scripts/MountainRidge.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Banks = preload("res://scripts/RiverbankDetails.gd")

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass
	func _create_grass_clump(_pos: Vector3, _height: float, _color: Color, _rng: RandomNumberGenerator = null) -> void: pass
	func _create_giant_mountain_boulder(_pos: Vector3, _scale: Vector3, _cave: bool) -> void: pass
	func _scatter_forest_grass(_p: Vector3) -> void: pass
	func _queue_grass_instance(_p: Vector3, _h: float, _r: float, _c: Color) -> void: pass
	func _build_forest_understory_multimeshes(_p: Array) -> void: pass

var errors := 0

func _initialize() -> void:
	call_deferred("_run")

func _check(ok: bool, detail: String) -> void:
	if not ok:
		if errors < 6:
			push_error(detail)
		errors += 1

func _world(dedicated: bool) -> World:
	var world := World.new()
	world.net = {"is_dedicated_server": dedicated}
	root.add_child(world)
	world._world_rng.seed = GameConst.WORLD_SEED
	world._terrain_rng.seed = world.TERRAIN_SEED
	world._road_segments = world._generate_road_segments()
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(false)
	world._create_mountain_backdrop()
	await world._create_rocky_foothills()
	await world._create_forest(dedicated)
	world._high_mountain_ready = true
	Mountain._build_mountain_terrain_mesh(world, world, dedicated)
	world._alpine_forest.scatter_massif(world, world, dedicated)
	return world

func _run() -> void:
	var server := await _world(true)
	_check(not ResourceLoader.has_cached(Mountain.Sierra.DIR + "massif.res"), "Server loaded the visual mesh")
	var client := await _world(false)
	await physics_frame
	await physics_frame
	_check(client._terrain_rng.state == server._terrain_rng.state, "Terrain RNG diverged")
	_check(client._generated_hills == server._generated_hills, "Hills diverged")
	_check_bake(client.get_node("HighMountainMassif").mesh)
	_plateau()
	_road(client, server)
	_spring(client, server)
	_trees(client, server)
	client.free()
	server.free()
	print("NORTHWEST errors=", errors)
	quit(1 if errors else 0)

func _check_bake(mesh: ArrayMesh) -> void:
	var surface := mesh.surface_get_arrays(0)
	var vertices: PackedVector3Array = surface[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = surface[Mesh.ARRAY_INDEX]
	var heights := Mountain._heights
	var side := Mountain.MASSIF_STEPS + 1
	_check(heights.size() == side * side, "Missing terrain samples")
	# ImporterMesh drops unused skirt vertices and reorders the rest.
	var grid := PackedInt32Array()
	for p: Vector3 in vertices:
		var x := roundi(p.x - Mountain.MASSIF_MIN)
		var z := roundi(p.z - Mountain.MASSIF_MIN)
		var i := z * side + x
		if p != Vector3(Mountain.MASSIF_MIN + x, heights[i], Mountain.MASSIF_MIN + z):
			_check(false, "Mismatched terrain pair at " + str(p))
			return
		grid.append(i)
	var cursor := 0
	for i in range(side, heights.size()):
		if i % side == 0 or maxf(maxf(heights[i], heights[i-1]), maxf(heights[i-side], heights[i-side-1])) <= 0:
			continue
		for corner in [i-side-1, i-side, i-1, i-side, i, i-1]:
			if cursor >= indices.size() or grid[indices[cursor]] != corner:
				_check(false, "Mesh and collision use different triangles in cell " + str(i))
				return
			cursor += 1
	_check(cursor == indices.size(), "Unmatched terrain triangles")
	print("BAKE vertices=", vertices.size(), " triangles=", cursor / 3)

func _plateau() -> void:
	var count := 0
	for j in range(-76, 77):
		for i in range(-76, 77):
			var offset := Vector2(i, j) * 0.5
			if offset.length_squared() > Mountain.PLATEAU_RADIUS * Mountain.PLATEAU_RADIUS:
				continue
			var p := Mountain.SUMMIT_CENTER + offset
			_check(Mountain.ground_height_at(Vector3(p.x, 0, p.y)) == 56, "Plateau height at " + str(p))
			count += 1
	print("PLATEAU samples=", count, " errors=", errors)

func _road(client: World, server: World) -> void:
	Mountain._build_mountain_road_mesh(client, client)
	var faces: PackedVector3Array = client.get_node("HighMountainRoad").mesh.get_faces()
	var space := client.get_world_3d().direct_space_state
	var minimum := INF
	var maximum := -INF
	var low := Vector3.ZERO
	var high := Vector3.ZERO
	var delta := 0.0
	var probes := 0
	for i in range(0, faces.size(), 3):
		var a := faces[i]
		var b := faces[i+1]
		var c := faces[i+2]
		for p: Vector3 in [a, (a+b+c)/3, (b+c)/2]:
			var y := server._get_exact_ground_y(p.x, p.z)
			var q := PhysicsRayQueryParameters3D.create(p+Vector3.UP*10, p-Vector3.UP*10, 1)
			var ground := space.intersect_ray(q)
			q.collision_mask = Ridge.AIRCRAFT_LAYER
			var flight := space.intersect_ray(q)
			# The flat valley has a separate 0.1 m floor on both peers. Compare
			# the airborne and analytical mountain surfaces wherever they emerge.
			if y > 0.1:
				_check(not ground.is_empty() and not flight.is_empty(), "Missing road collision " + str(p))
				for hit: Dictionary in [ground, flight]:
					if not hit.is_empty():
						delta = maxf(delta, absf(y - hit.position.y))
			_check(not ground.is_empty(), "Missing pavement support at " + str(p))
			var gap := p.y - (ground.get("position", Vector3.ZERO) as Vector3).y
			if gap < minimum:
				minimum = gap
				low = p
			if gap > maximum:
				maximum = gap
				high = p
			probes += 1
	print("ROAD probes=", probes, " gap_min=", minimum, " at=", low, " gap_max=", maximum,
		" at=", high, " ground_delta=", delta)
	_check(probes > 10000 and delta < 0.005, "Road, terrain and flight must share a surface")
	_check(minimum > .001 and maximum < .003, "Pavement cuts into or floats off the terrain")

func _spring(client: World, server: World) -> void:
	var spring: Dictionary = client.river_segments_data[0]
	_check(spring.spring and spring.potable, "Missing drinkable northwest source")
	var forward := Vector3(spring.axis.x, 0, spring.axis.y).normalized()
	var space := client.get_world_3d().direct_space_state
	var wet := 0
	for i in range(-8, 33):
		var p: Vector3 = spring.a + forward * (i * .25)
		var ray := PhysicsRayQueryParameters3D.create(p + Vector3.UP * 12, p - Vector3.UP * 5, 1)
		var hit := space.intersect_ray(ray)
		var floor_y := server._get_ground_height(p)
		_check(not hit.is_empty() and absf(hit.position.y - floor_y) < .005, "Spring bed diverged at " + str(p))
		var depth := client.get_river_depth_at(p)
		var current := client.get_river_current_at(p)
		_check(depth == server.get_river_depth_at(p) and current == server.get_river_current_at(p), "Spring water diverged")
		if depth > 0.0:
			wet += 1
			var water_y := client.get_river_surface_y_at(p)
			_check(current.dot(forward) > 0.0 and absf(water_y - floor_y - depth) < .02, "Disconnected flow at " + str(p))
		else:
			_check(wet == 0 and current.is_zero_approx() and floor_y >= spring.a.y, "Current in rock or dry break at " + str(p))
	_check(wet >= 28 and wet < 33, "Water does not start at the rock lip")
	var plants := Banks.placements(client, spring.center, spring.size, spring.yaw)
	_check(not plants[0].is_empty(), "Bare spring banks")
	for group: Array in plants:
		for plant: Transform3D in group:
			var p := plant.origin
			_check(client.get_river_depth_at(p) <= .02 and p.y < spring.a.y + .55
				and absf(p.y - server._get_ground_height(p)) < .025, "Wet or suspended root at " + str(p))
	print("SPRING probes=41 wet=", wet, " plants=", plants[0].size() + plants[1].size(), " errors=", errors)

func _trees(client: World, server: World) -> void:
	var count := 0
	var alpine := 0
	var harvest: Dictionary = {}
	var extra: Dictionary = client.get_meta(Trees.EXTRA)
	# Both the harvestable trees and the unpickable clusters block flight.
	var crowns := {}
	for group: Dictionary in [server._tree_grid, server.get_meta(Trees.EXTRA)]:
		for entries: Array in group.values():
			for entry: Dictionary in entries:
				var pos: Vector3 = entry.pos
				if Mountain.in_bounds_xz(pos.x, pos.z):
					crowns[pos] = entry
	for group: Dictionary in [client._tree_grid, extra]:
		for entries: Array in group.values():
			for entry: Dictionary in entries:
				var pos: Vector3 = entry.pos
				if not Mountain.in_bounds_xz(pos.x, pos.z):
					continue
				var p := Vector2(pos.x, pos.z)
				_check(not Mountain.on_road(pos, 1.0) and p.distance_to(Mountain.SUMMIT_CENTER) > Mountain.PLATEAU_RADIUS,
					"Tree in protected corridor " + str(pos))
				_check(pos.y <= 59 and absf(pos.y - server._get_ground_height(pos)) < 0.005, "Tree root " + str(pos))
				var crown: Dictionary = crowns.get(pos, {})
				var scale: float = entry.mm_transform.basis.x.length() if entry.has("mm_transform") else entry.tree_scale
				_check(crown.get("variant_idx", -1) == entry.variant_idx and is_equal_approx(crown.get("tree_scale", -1), scale),
					"Missing or different crown at " + str(pos))
				crowns.erase(pos)
				if entry.get("multimesh", false):
					count += 1
					var key: Vector2i = client._tree_mm_slot_key(pos)
					var matches := false
					for slot: Array in client._tree_mm_slots.get(key, []):
						if (slot[2] as Transform3D).origin.is_equal_approx(pos):
							matches = true
					_check(matches, "Missing trunk transform at " + str(pos))
					if pos.y > 15 and client._tree_entries_by_id.get(entry.id) == entry:
						harvest = entry
				else:
					alpine += 1
	_check(crowns.is_empty(), "Extra server crowns: " + str(crowns.keys().slice(0, 3)))
	_check(count > 0 and alpine > 100 and not harvest.is_empty(), "Insufficient hillside forest")
	if not harvest.is_empty():
		var action := "fell_tree_%d" % harvest.id
		_check(server._tree_entry_for_action(action).get("pos") == harvest.pos, "Harvest registration diverged")
		client._hide_multimesh_tree_at(harvest.pos)
		client._remove_felled_tree_collision(harvest.pos)
		_check(client._felled_tree_positions.has(client._tree_mm_slot_key(harvest.pos)), "Cut trunk still solid")
		client._restore_felled_tree_collision(harvest.pos)
		client._show_multimesh_tree_at(harvest.pos)
		_check(not client._felled_tree_positions.has(client._tree_mm_slot_key(harvest.pos)), "Regrowth failed")
	print("FOREST interactive=", count, " extra=", alpine, " errors=", errors)
