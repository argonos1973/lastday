extends SceneTree
## Re-measure village interiors after changing a GLB. Use --legacy only for
## the one-time migration, in an imported copy with the old grass generator.
const Placement = preload("res://scripts/WorldPlacement.gd")

class World extends "res://scripts/Main.gd":
	var shrubs: Array
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass
	func _create_wildlife() -> void: pass
	func _create_survival_objectives() -> void:
		shrubs = _pending_bushes.duplicate()
		super()

func _initialize() -> void:
	call_deferred("_run")

func _run() -> void:
	var args := OS.get_cmdline_user_args()
	var path := args[-1]
	if not path.is_absolute_path() or FileAccess.file_exists(path):
		push_error("Pass a new absolute .res output path")
		quit(1)
		return
	var world := World.new()
	world.net = root.get_node("NetworkManager")
	root.add_child(world)
	current_scene = world
	world._world_rng.seed = GameConst.WORLD_SEED
	world._terrain_rng.seed = world.TERRAIN_SEED
	var data: Placement
	if "--legacy" in args:
		if not world.has_method("_create_bush"):
			push_error("Use the pre-migration client for the original placements")
			quit(1)
			return
		data = Placement.new()
		world.nav = world._new_nav_pathfinding()
		world.world_streaming_mgr = WorldStreamingManager.new()
		world.add_child(world.world_streaming_mgr)
		world.world_streaming_mgr.setup(world)
		world.sector_persistence_mgr = SectorPersistenceManager.new()
		world.add_child(world.sector_persistence_mgr)
		world.survivor_bot_mgr = Node.new()
		world.add_child(world.survivor_bot_mgr)
		world._create_environment()
		world._create_day_night()
		await world._create_map()
		await physics_frame
		_migrate(world, data)
	else:
		data = load("res://assets/models/environment/world_placement.res").duplicate(true)
		for h in world._HOUSE_SHELL_LAYOUT:
			world._create_house_interior(Vector3(h[2], 0, h[3]), h[0], h[1], h[4], h[5], h[6])
	data.furniture.clear()
	for h in world._HOUSE_SHELL_LAYOUT:
		var rects: Array[Rect2] = []
		for suffix in [" Bed", " Furniture", " Fridge", " Toilet", " Sink", " Stove", " SinkCabinet"]:
			var node := world.get_node(String(h[0]) + suffix)
			var bounds := NodeUtils.compute_node_world_aabb(node)
			rects.append(Rect2(bounds.position.x - h[2], bounds.position.z - h[3], bounds.size.x, bounds.size.z))
		data.furniture[h[1]] = rects
	var district := world.CityExpansion.BLOCK.new()
	world.add_child(district)
	district.position = world.CityExpansion.CENTER
	data.city_furniture.clear()
	for i in district.BUILDINGS.size():
		var building := district.load_building(i)
		data.city_furniture[district.BUILDINGS[i].id] = district.loot_obstacles(building, i)
	world.free()
	var result := ResourceSaver.save(data, path, ResourceSaver.FLAG_COMPRESS)
	print("PLACEMENT shrubs=", data.shrub_ids.size(), " interiors=", data.furniture.size(), " city=", data.city_furniture.size(), " ", error_string(result))
	quit(0 if result == OK else 1)

func _migrate(world: World, data: Placement) -> void:
	var ids := {}
	var space := world.get_world_3d().direct_space_state
	var aliases := 0
	var granite := 0
	for shrub: Dictionary in world.shrubs:
		var pos: Vector3 = shrub.pos
		var id := absi(roundi(pos.x) * 73856093 ^ roundi(pos.z) * 19349663)
		# The last writer is the one recorded in saves and in the network index.
		if world.world_actions_by_id["fell_bush_%d" % id].position != pos:
			id = (1 << 40) | ((roundi(pos.x * 1000) & 0xfffff) << 20) | (roundi(pos.z * 1000) & 0xfffff)
			aliases += 1
		assert(not ids.has(id))
		ids[id] = true
		var model := world.REAL_BUSH_MODELS.find(shrub.path)
		assert(model >= 0 and model < 256)
		var xf: Transform3D = shrub.t
		xf.origin = Vector3(pos.x, 0, pos.z)
		# Lake granite has no server mesh. Keep its contact, not the old
		# double height offset. All other roots follow the live terrain.
		var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(pos + Vector3.UP * 8, pos, 1))
		var node: Node = hit.get("collider")
		while node != null and node != world:
			if node.is_in_group("lake_granite"):
				xf.origin.y = hit.position.y
				granite += 1
				break
			node = node.get_parent()
		data.shrub_roots.append(xf)
		data.shrub_models.append(model)
		data.shrub_ids.append(id)
	print("MIGRATION aliases=", aliases, " granite=", granite)
