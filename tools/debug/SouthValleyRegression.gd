extends SceneTree
## Exercise the same home/loot/fruit and terrain functions as the actual map.
const Valley = preload("res://scripts/SouthValley.gd")
const Roads = preload("res://scripts/SouthRoutes.gd")
const Coast = preload("res://scripts/CoastLandscape.gd")
const City = preload("res://scripts/CityExpansion.gd")
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const Sailing = preload("res://tools/debug/SailboatRegression.gd")

class ValleyWorld extends Fixtures.TestWorld:
	var items := {}
	func _create_pickup_item(data: Dictionary) -> void:
		if str(data.id).begins_with("valley_"):
			items[data.id] = data
	func _create_backpack_pickup(_id: String, _pos: Vector3) -> void:
		pass

var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, what: String) -> void:
	print("PASS " if ok else "FAIL ",what)
	errors += int(not ok)

func run() -> void:
	var world := ValleyWorld.new()
	root.add_child(world)
	world.net = Sailing.SailNetwork.new()
	world.add_child(world.net)
	world._world_rng.seed = GameConst.WORLD_SEED
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(false)
	Valley.build_relief(world)
	check(world._generated_hills.size() >= 15, "landforms: %d" % world._generated_hills.size())
	Valley.build_road(world)
	var bad := 0
	for path in Valley.paths():
		for p in path:
			var point := Vector3(p.x,0,p.y)
			if not world._is_on_road(point) or world.get_river_depth_at(point) > .0 or world._get_ground_height(point) > .05:
				bad += 1
	check(bad == 0, "dry road samples at grade, invalid=%d" % bad)
	var links := true
	for x in [9,73]:
		for z in range(816,830):
			links = links and City.on_road(Vector3(x,0,z))
	check(links, "both city exits continuous")
	world._register_server_house_blockers()
	for h in Valley.HOMES:
		world._create_house(h.pos, h.label, h.id, h.w, h.d, h.h, true)
		var door: String = h.label + " Door"
		check(world._find_blocker_by_door_name(door) != -1 and world._server_door_position(door).is_finite()
			and world._is_player_in_house(h.pos) and world.has_node(door), "enterable, sheltered " + door)
	for i in Valley.BARNS.size():
		world._create_barn_shell_colliders(Valley.BARNS[i], "_Valley%d" % i)
		check(world._is_player_in_house(Valley.BARNS[i]), "barn shelter %d" % i)
	Valley.plant_groves(world)
	var fruits := {}
	var harvest_sites := {}
	for action in world.world_actions_by_id.values():
		if action.action_type == "pick_fruit":
			harvest_sites[action.action_id] = action.position
			var kind: String = action.get_meta("fruit_type_name")
			fruits[kind] = fruits.get(kind,0) + 1
	check(fruits.get("Naranja",0) + fruits.get("Higo",0) == 30 and fruits.size() == 2, "harvestable groves: " + str(fruits))
	world._create_house_loot()
	var types := {}
	for item in world.items.values():
		types[item.type] = true
		check(world._is_player_in_house(item.pos), "%s in shelter" % item.id)
	check(world.items.size() == 16 and types.has("food"), "16 supplies " + str(types.keys()))
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED + 36004
	world._forest_tree_meshes = [{"height":20.45},{"height":9.77}]
	var positions := []
	await world._append_southern_growth([[],[]],positions,rng,true,true)
	var encroach := 0
	for pos: Vector3 in positions:
		if Valley.on_road(pos,2.4) or Roads.farm_spur(pos,2.4) or Valley.farm_clearing(pos) or Coast.mainland_sand_weight(pos) > .27:
			encroach += 1
	check(positions.size()>900 and encroach == 0, "trees=%d conflicts=%d" % [positions.size(), encroach])
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	for pt in [Vector3(-119,0,975),Vector3(109,0,1046), Vector3(-2,0,1166)]:
		var ray := PhysicsRayQueryParameters3D.create(pt + Vector3.UP*70,pt - Vector3.UP,1)
		check(not space.intersect_ray(ray).is_empty(),"walkable land " + str(pt))
	for z in [901, 970, 1040, 1140, 1178]:
		var beach_ray := PhysicsRayQueryParameters3D.create(Vector3(497,1.1,z),Vector3(510,1.1,z),1)
		check(space.intersect_ray(beach_ray).is_empty(), "open approach to the beach at z=%d" % z)
	for to in [Vector3(GameConst.MOUNTAIN_WEST-10,68,970),Vector3(0,68,GameConst.SOUTH_FAR+10)]:
		var from := Vector3(0,to.y,970)
		var ray := PhysicsRayQueryParameters3D.create(from,to,1)
		var edge := space.intersect_ray(ray)
		check(not edge.is_empty() and (edge.position.x < GameConst.MOUNTAIN_WEST+1 or edge.position.z > GameConst.SOUTH_FAR-1),"outer boundary beyond ridges " + str(to))
	var navs: Array = [NavPathfinding.new()]
	if ClassDB.class_exists("LastDayNav"):
		navs.append(ClassDB.instantiate("LastDayNav"))
	for nav in navs:
		nav.build(world.wildlife_blockers,[])
		var target := Vector3(26,0,1110)
		var route: Array = nav.find_path(Vector3(9,0,816),target)
		check(not route.is_empty() and route.back().distance_to(target)<3, "city to valley via " + nav.get_class())
	world.queue_free()
	await process_frame
	var client := ValleyWorld.new()
	root.add_child(client)
	client.net = Sailing.SailNetwork.new()
	client.net.is_dedicated_server = false
	client.add_child(client.net)
	# Without a watercourse the fixture skips even the dry slab's 10 cm height.
	client.river_segments_data = client._default_river_segments()
	client._create_river_ground(false)
	await physics_frame
	var seed_before: int = client._world_rng.state
	await Valley.build_farms(client)
	check(seed_before == client._world_rng.state, "construction preserves existing world RNG")
	for i in Valley.HOMES.size():
		var name: String = Valley.HOMES[i].label
		check(client.has_node(name+" BedInteractable") and client.has_node(name+" Furniture")
			and client.has_node(name+" Door") and client.has_node("OldWoodenBarn_Valley%d"%i), name+" has a bed, furniture, door and barn")
	Valley.plant_groves(client)
	var client_sites := {}
	for action in client.world_actions_by_id.values():
		if action.action_type == "pick_fruit":
			client_sites[action.action_id] = action.position
	check(client_sites == harvest_sites, "fruit IDs and harvest points match the server")
	client.queue_free()
	await process_frame
	print("SouthValleyRegression errors=",errors)
	quit(int(errors>0))
