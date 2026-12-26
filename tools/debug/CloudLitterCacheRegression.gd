extends SceneTree
## Real renderer: compare every generated MultiMesh buffer across a miss and a
## hit, then exercise incompatible and damaged sidecars without touching saves.
const Litter := preload("res://scripts/ForestLeafLitter.gd")
const Cache := preload("res://scripts/CloudLitterCache.gd")
const Baker := preload("res://tools/debug/BakeCloudLitter.gd")

class World extends "res://tools/debug/NaturalGroundCoverRegression.gd".TestWorld:
	var placements := 0
	func _can_place_ground_vegetation(pos: Vector3, margin := .8, short_grass := false) -> bool:
		placements += 1
		return super._can_place_ground_vegetation(pos, margin, short_grass)

var failures := 0
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
func _initialize() -> void: call_deferred("run")

func _nearby(world: World, trees: Array, focus: Vector3) -> Dictionary:
	await world._prepare_leaf_litter(trees)
	check(world.placements == 0 and Baker.buffers_from(world).is_empty(), "Entry waits for the actual spawn")
	var stream := world._leaf_litter
	stream.update_focus(focus, 100)
	for step in 200:
		if not stream.has_visible_pending():
			break
		await process_frame
		stream.update_focus(focus, 1000)
	check(not stream.has_visible_pending(), "Visible cells must finish")
	return Baker.buffers_from(world)

func run() -> void:
	if not Litter.Graphics.cloud_mode() or DisplayServer.get_name() == "headless":
		push_error("Use a real renderer with -- --cloud-mode --cloud-vegetation-density=1")
		quit(1)
		return
	var path := OS.get_environment("LD_CLOUD_LITTER_CACHE")
	if path.is_empty() or FileAccess.file_exists(path):
		push_error("Supply a new LD_CLOUD_LITTER_CACHE test path")
		quit(1)
		return
	var trees := [Vector3(150,0,150), Vector3(179,0,148), Vector3(162,1,150)]
	var focus: Vector3 = trees[0]
	var world := World.new()
	root.add_child(world)
	var rng_state := world._world_rng.state
	var original := await _nearby(world, trees, focus)
	check(not original.is_empty() and world.placements == 216, "Missing cache uses the generator at full density")
	check(world._world_rng.state == rng_state, "Streaming must not advance gameplay RNG")
	world.free()
	world = World.new()
	root.add_child(world)
	trees.append(Vector3(-220,0,-220))
	var key := Cache.layout_key(world, trees, 72)
	await Litter.build(world, trees)
	var baked := Baker.buffers_from(world)
	check(baked.size() > original.size() and world.placements == 288, "Only the baker builds the distant grove")
	var window := Baker.BakeWorld.entry_window(trees, 2)
	var partial := Baker.buffers_from(world, window)
	check(window.end.x == 160 and partial.size() == 1, "Keep the complete entry cell, not the outer part of its neighbour's crown")
	check(Cache.write_cells(path, key, baked) == OK, "Bake stores native transform and color buffers")
	world.free()
	world = World.new()
	root.add_child(world)
	world._world_rng.state = rng_state
	var cached := await _nearby(world, trees, focus)
	check(world.placements == 0 and cached == original, "Hit must bypass placement and reproduce every nearby leaf")
	world._leaf_litter.update_focus(trees.back(), 10000)
	await process_frame
	var distant := Baker.buffers_from(world)
	for cell in original:
		baked.erase(cell)
	check(distant == baked and world.placements == 0, "Travel releases old cells and uses the distant cached buffers")
	check(world._world_rng.state == rng_state, "Cache hit must not advance gameplay RNG")
	check(Cache.read_cells(path, Cache.layout_key(world, trees, 36)).is_empty(), "Density mismatch rejects the bake")
	check(Cache.read_cells(path, Cache.layout_key(world, [Vector3(151,0,150)], 72)).is_empty(), "Different forest rejects the bake")
	world.HOUSE_FOOTPRINTS.append({"origin":Vector3(150,0,150), "w":12, "d":8})
	check(Cache.read_cells(path, Cache.layout_key(world, trees, 72)).is_empty(), "Changed exclusion footprint rejects the bake")
	var file := FileAccess.open(path, FileAccess.READ_WRITE)
	file.seek_end(-1)
	var last := file.get_8()
	file.seek_end(-1)
	file.store_8(last ^ 1)
	file.close()
	check(Cache.read_cells(path, key).is_empty(), "Checksum rejects a damaged payload before applying any cell")
	world.free()
	world = World.new()
	root.add_child(world)
	var fallback := await _nearby(world, trees, focus)
	check(world.placements == 216 and fallback == original, "Damaged cache falls back without building distant cells")
	world.free()
	# An entry cache can cover only part of a grove. One crown can feed
	# both a cached cell and a neighbouring cell generated during travel.
	var mixed_path := path + ".mixed"
	check(Cache.write_cells(mixed_path, key, partial) == OK, "Write partial entry cache")
	OS.set_environment("LD_CLOUD_LITTER_CACHE", mixed_path)
	world = World.new()
	root.add_child(world)
	var mixed := await _nearby(world, trees, focus)
	check(mixed == original and world.placements > 0 and world.placements < 216, "Only missing cells are generated, with identical buffers")
	world._leaf_litter.update_focus(trees.back(), 100000)
	await process_frame
	check(Baker.buffers_from(world) == distant, "Travel beyond the cache keeps every leaf")
	world._leaf_litter.update_focus(focus, 100000)
	await process_frame
	check(Baker.buffers_from(world) == original, "Returning across the cache edge never duplicates a leaf")
	world.free()
	OS.set_environment("LD_CLOUD_LITTER_CACHE", path)
	print("CLOUD_LITTER_CACHE cells=", original.size(), " errors=", failures)
	quit(0 if failures == 0 else 1)
