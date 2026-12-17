extends SceneTree
## One-time survey of the pre-Terrain3D mainland (0b2a8654). Like Reference.gd,
## run against the imported game, never the result of an earlier sculpt.

class Survey extends "res://scripts/Main.gd":
	var sites := PackedVector3Array()

	func _ready() -> void:
		set_process(false)
		set_physics_process(false)

	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass
	func _create_wildlife() -> void: pass

	func _append_forest_tree(batches: Array, positions: Array, variant: int, xf: Transform3D, data_only: bool) -> void:
		# Eligibility uses the one-metre grade even for rejected candidates.
		# Moving that grade can change which trunk owns a persistent ID.
		if xf.origin.y > .05:
			sites.append(xf.origin)
		super(batches, positions, variant, xf, data_only)

	func _create_forest(data_only := false) -> void:
		sites.append_array(_alpine_forest.foothills)
		await super(data_only)

func _initialize() -> void:
	call_deferred("_survey")

func _survey() -> void:
	var args := OS.get_cmdline_user_args()
	if args.size() != 1 or not args[0].is_absolute_path() or FileAccess.file_exists(args[0]):
		push_error("Supply a new, absolute RidgeReference.res path")
		quit(1)
		return
	var world := Survey.new()
	world.net = root.get_node("NetworkManager")
	world.net.is_dedicated_server = true
	world.net.is_host = true
	root.add_child(world)
	current_scene = world
	seed(GameConst.WORLD_SEED)
	world._world_rng.seed = GameConst.WORLD_SEED
	world._terrain_rng.seed = world.TERRAIN_SEED
	world.nav = world._new_nav_pathfinding()
	world.world_streaming_mgr = WorldStreamingManager.new()
	world.add_child(world.world_streaming_mgr)
	world.world_streaming_mgr.setup(world)
	world.sector_persistence_mgr = SectorPersistenceManager.new()
	world.add_child(world.sector_persistence_mgr)
	world.survivor_bot_mgr = Node.new()
	world.add_child(world.survivor_bot_mgr)
	await world._create_map()
	for action in world.world_actions_by_id.values():
		world.sites.append(action.global_position)
	for hill: Dictionary in world._generated_hills:
		if hill.cells not in [12, 38]:
			push_error("Use the original survey, not baked terrain")
			quit(1)
			return
		hill.sites = PackedVector2Array()
	var count := 0
	for p in world.sites:
		var cell := Vector2i((Vector2(p.x, p.z) / world._HILL_CELL).floor())
		for index: int in world._hill_grid.get(cell, []):
			var hill: Dictionary = world._generated_hills[index]
			if hill.cells == 38 and world._hill_surface_height(hill, p.x, p.z) > 0:
				hill.sites.append(Vector2(p.x, p.z))
				count += 1
	var survey := Resource.new()
	survey.set_meta("hills", world._generated_hills)
	var err := ResourceSaver.save(survey, args[0], ResourceSaver.FLAG_COMPRESS)
	print("RIDGE_REFERENCE hills=", world._generated_hills.size(), " sites=", count, " ", error_string(err))
	world.net.is_dedicated_server = false
	world.net.is_host = false
	world.free()
	quit(int(err != OK))
