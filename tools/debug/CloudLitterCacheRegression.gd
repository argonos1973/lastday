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
	var trees := [Vector3(150,0,150), Vector3(179,0,148), Vector3(163,1,167)]
	var world := World.new()
	root.add_child(world)
	var key := Cache.layout_key(world, trees, 72)
	var rng_state := world._world_rng.state
	await Litter.build(world, trees)
	var original := Baker.buffers_from(world)
	check(not original.is_empty() and world.placements == 216, "Missing cache uses the generator at full density")
	check(Cache.write_cells(path, key, original) == OK, "Bake stores native transform and color buffers")
	world.free()
	world = World.new()
	root.add_child(world)
	world._world_rng.state = rng_state
	await Litter.build(world, trees)
	check(world.placements == 0 and Baker.buffers_from(world) == original, "Hit must bypass placement and reproduce every leaf")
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
	await Litter.build(world, trees)
	check(world.placements == 216 and Baker.buffers_from(world) == original, "Damaged cache falls back without partially duplicated leaves")
	world.free()
	print("CLOUD_LITTER_CACHE cells=", original.size(), " errors=", failures)
	quit(0 if failures == 0 else 1)
