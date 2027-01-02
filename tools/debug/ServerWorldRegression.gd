extends SceneTree
## Run in a fresh process: the resource cache is shared by all worlds.
## Use the real map and animals, without a listener, save files or bot services.

class World extends "res://scripts/Main.gd":
	func _ready() -> void:
		set_process(false)
		set_physics_process(false)
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass
	func _new_nav_pathfinding():
		return NavPathfinding.new() if "--fallback-nav" in OS.get_cmdline_user_args() else super()

var failures := 0

func _initialize() -> void:
	# The dedicated export opens a listener in NetworkManager._ready(), even
	# under --script. Close it after startup, before tests supply their own peers.
	if OS.has_feature("dedicated_server"):
		root.get_node("NetworkManager").call_deferred("close_connection")
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	if not ok:
		failures += 1
		push_error(label)

func check_ground_fleet(world: World) -> void:
	var fleet := ["humvee_1", "humvee_2", "jeep_1", "jeep_2", "jeep_3", "jeep_4", "senda_1", "senda_2",
		"senda_3", "senda_4", "vega_1", "vega_2", "vega_3", "vega_4", "vega_5"]
	check(world.ground_vehicles.size() == fleet.size() and world.ground_vehicles.has_all(fleet), "Fifteen ground vehicles with stable IDs")
	# The workshop is inside the ring but not part of the street parking list.
	var city_cars := {}
	for car in world.ground_vehicles.values():
		var offset: Vector3 = car.global_position - world.CityExpansion.CENTER
		if world.CityExpansion.ROAD_RING.has_point(Vector2(offset.x, offset.z)):
			city_cars[car.boat_id] = Vector2(car.global_position.x, car.global_position.z)
	check(city_cars == {"jeep_2": Vector2(-1.5, 648.5), "senda_1": Vector2(111, 784)},
		"Only the northern Jeep and workshop Senda start in Ciudad: " + str(city_cars))

func check_garden_soil(world: World) -> void:
	# Include open yards deliberately kept bare by the wild vegetation passes.
	for xz: Vector2 in [Vector2(-50,42), Vector2(32,728), Vector2(74,1038), Vector2(-510,-1218),
			Vector2(444,-1280), Vector2(-1850,211), Vector2(-4499,557), Vector2(240,1990),
			Vector2(-1456,2484), Vector2(-1276,3424), Vector2(-2612,4114), Vector2(312,4708), Vector2(782,650)]:
		var p := Vector3(xz.x, 0, xz.y)
		p.y = world._placement_ground_y(p) + .02
		var error := world._farm_placement_error(p)
		check(error.is_empty(), "Open garden soil at %s: %s" % [p, error])
	for p: Vector3 in [world.RiverCourse.LAKE, Vector3(-552,0,-1135), Vector3(670,0,405),
			Vector3(-25,0,-18), Vector3(9,0,680), world.SouthRoutes.PRAIRIE,
			world.SouthRoutes.RUNWAY, world.SouthRoutes.GRASS_RUNWAY, world.SouthRoutes.GRASS_STAND,
			world.WestTerrain.DAM, world.NorthPass.MINE, world.fuel_sites.taller, Vector3(801,4.2,680)]:
		p.y = world._placement_ground_y(p) + .02
		check(not world._farm_placement_error(p).is_empty(), "Water, buildings and roads reject crops at " + str(p))
	var at := Vector3(-1276, 6.42, 3424)
	check(not world._farm_placement_error(at + Vector3.UP * 3).is_empty(), "Roof height is not garden soil")
	world._track_dropped_item({"id":"garden_pouch", "name":"Semillas", "type":"resource", "pos":at, "qty":3})
	var pouch: WorldAction = world.world_actions_by_id.garden_pouch
	check(world._sow_bed(pouch) and not world._sow_bed(pouch) and pouch.get_meta("item_quantity") == 2
		and world._world_state_drops().any(func(d): return d.id == "garden_pouch" and d.qty == 2)
		and not world._farm_placement_error(at + Vector3(1.8,0,1.8)).is_empty(),
		"One seed spent in Junquera, no overlap even at a corner or on replay")

func check_presentation(world: World, phase: String) -> void:
	var visuals := world.find_children("*", "VisualInstance3D", true, false)
	var sounds := world.find_children("*", "AudioStreamPlayer3D", true, false)
	sounds.append_array(world.find_children("*", "AudioStreamPlayer", true, false))
	var cached := []
	for folder in ["res://shaders", "res://scripts"]:
		for file in DirAccess.get_files_at(folder):
			if file.ends_with(".gdshader") and ResourceLoader.has_cached(folder.path_join(file)):
				cached.append(file)
	for path in world.SHORE_DRIFTWOOD + world.SHORE_FLATSTONES + world.SHORE_PEBBLES \
			+ world.LAKE_GRANITE_BOULDERS + world.LAKE_GRANITE_OUTCROPS + world.LAKE_GRANITE_SLABS \
			+ [world.SouthCaves.SURFACE, world.BED_MODEL_PATH]:
		if ResourceLoader.has_cached(path):
			cached.append(path)
	for file in ["assets/models/props/rowboat_animated.glb", "assets/models/props/sloop_details.glb",
			"assets/models/environment/heritage/brechas.glb", "assets/models/environment/heritage/breach_skins.res",
			"assets/models/environment/heritage/reparacion.glb",
			"scripts/DemolitionFX.gd", "scripts/CannonImpactFX.gd", "scripts/ShipwreckFX.gd",
			"shaders/falling_masonry.gdshader", "shaders/battle_smoke.gdshader",
			"assets/models/props/cruiser_details.glb", "assets/models/props/sloop_deckhouse.glb",
			"assets/models/props/sailboat.glb", "assets/models/props/rescue_helicopter.glb",
			"assets/models/props/gelliswick.glb", "assets/models/props/binoculars.glb", "assets/models/environment/east_coast/salinas_pier.glb",
			"assets/models/props/cana_de_pescar.glb", "scripts/GelliswickSounder.gd",
			"assets/models/props/apache.glb", "assets/models/props/humvee.glb",
			"assets/models/props/cessna_172.glb", "assets/models/props/camo_cessna.glb", "assets/audio/cessna_engine.wav",
			"scripts/CessnaGear.gd", "assets/models/props/wreck_cessna.glb",
			"scripts/construction/Placement.gd", "scripts/construction/View.gd", "assets/models/environment/heritage/construccion.glb",
			"assets/audio/construction/axe.wav", "assets/audio/construction/handsaw.wav",
			"assets/audio/construction/hammer.wav", "assets/audio/construction/fittings.wav",
			"scripts/RowboatWake.gd", "assets/audio/sailing/hull_rush_loop.wav",
			"assets/models/props/vega.glb", "assets/models/props/senda.glb", "assets/models/props/jeep.glb",
			"assets/models/environment/frontier_works.glb",
			"assets/models/environment/heritage/mercado.glb", "assets/models/environment/heritage/botiquin.glb",
			"assets/models/environment/heritage/conservas.glb",
			"assets/audio/glass_shatter.wav", "assets/models/props/glass_chip.obj",
			"assets/models/environment/heritage/caserio.glb", "assets/models/environment/heritage/portal.glb",
			"assets/models/environment/heritage/senderos.glb", "assets/models/environment/heritage/utensilios.glb",
			"assets/models/environment/heritage/monte.glb", "assets/models/environment/heritage/sotobosque.glb",
			"assets/models/environment/heritage/tronco.glb", "assets/models/environment/heritage/prado.glb",
			"assets/models/environment/heritage/huerta.glb", "scripts/FarmBed.gd", "shaders/orchard_crown.gdshader",
			"assets/models/environment/heritage/galeria.glb", "assets/models/environment/heritage/lince.glb",
			"scripts/SouthCaveDetails.gd", "assets/models/environment/cave_growth.glb",
			"assets/models/environment/cave_leaves.png", "assets/models/environment/east_coast/hand_pump.glb",
			"assets/models/props/shore/riparian_sedge.glb", "assets/models/props/shore/riparian_willow.glb",
			"assets/models/environment/heritage/distrito.glb", "assets/models/environment/heritage/valle.glb",
			"assets/models/environment/heritage/litoral.glb", "assets/models/environment/heritage/sierra.glb",
			"assets/textures/refuge_map.webp", "assets/textures/refuge_pin.svg",
			"assets/textures/sky/stars_j2000.webp", "assets/textures/sky/lroc_near_side.webp",
			"addons/TCA_Weather_System/shaders/weather_system_sky.gdshader",
			"assets/models/environment/airfields.glb",
			"assets/models/environment/la_veta.glb", "scripts/NorthMineDetails.gd",
			"assets/models/environment/village/las_tejeras.glb",
			"assets/models/props/camo_apache.glb", "assets/models/props/camo_humvee.glb",
			"assets/audio/tree_fall.wav", "assets/audio/tree_fall_small.wav", "assets/audio/pickaxe.wav",
			"assets/audio/wall_break.wav", "assets/audio/building_collapse.wav", "assets/audio/shell_burst.wav",
			"assets/audio/apache_cannon.wav", "assets/audio/humvee_engine.wav",
			"assets/audio/tyre_squeal.wav", "assets/audio/tyre_scrub.wav", "assets/audio/tyre_splash.wav",
			"assets/audio/vehicle_blast.wav", "assets/textures/blast_cloud.png",
			"assets/audio/ship_blast.wav", "assets/audio/sailing/wave_slap_1.wav",
			"assets/audio/shell_impact.wav", "assets/audio/shell_water.wav", "assets/textures/fuel_burst.png",
			"assets/models/props/realistic_campfire.glb", "assets/models/props/branch_shelter.glb",
			"assets/animations/torch_stick.glb", "assets/audio/moscas.wav", "assets/audio/helicopter_rotor.wav",
			"assets/audio/helicopter_impact.wav", "assets/animations/third_person_animations.res",
			"assets/models/environment/northwest/massif.res", "assets/models/environment/mountains/meshes.res",
			"assets/models/environment/west_landmarks.glb", "assets/models/environment/west_surface.res",
			"assets/models/environment/heritage/presa.glb", "shaders/west_spillway.gdshader",
			"assets/models/environment/north_surface.res", "assets/models/environment/north_coast_surface.res",
			"assets/models/environment/south_surface.res",
			"assets/models/environment/pines/alpine_pines.glb",
			"assets/models/environment/field_camp/field_camp.glb", "assets/models/environment/field_camp/plates.png",
			"assets/models/props/military_comms_tower.glb", "assets/external/buildings/old_wooden_barn_house_4.glb",
			"shaders/wave_field.png", "shaders/water_foam.tres"]:
		if ResourceLoader.has_cached("res://" + file):
			cached.append(file)
	print("DEDICATED ", phase, " visuals=", visuals.size(), " sounds=", sounds.size(), " cached=", cached)
	check(visuals.is_empty() and sounds.is_empty() and cached.is_empty(), phase + ": server loaded presentation resources")

func generate_world(world: World = World.new(), dedicated := true, visual_environment := false) -> World:
	var network := root.get_node("NetworkManager")
	network.is_dedicated_server = dedicated
	network.is_host = true
	world.net = network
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
	if visual_environment and not dedicated:
		world._create_environment()
		world._create_day_night()
	await world._create_map()
	await physics_frame
	await physics_frame
	return world

func run() -> void:
	var world := World.new()
	# The HP preloads cuts before either forest exists. These two saved roots
	# straddle the join: a visible sapling must not be a full rotor obstacle.
	var cuts := [Vector3(-639.206,.1,550.793), Vector3(-646.511,.125,551.417)]
	var now := Time.get_unix_time_from_system()
	for p: Vector3 in cuts:
		var id := "fell_tree_%d" % world._tree_slot_id(p)
		world._depleted_action_ids.append(id)
		world._legit_cut_trees.append(id)
		world.TreeRegrowth.start(world, id, p, now - world.TreeRegrowth.GROW_SECONDS * .5)
	await generate_world(world)
	for p: Vector3 in cuts:
		var id := "fell_tree_%d" % world._tree_slot_id(p)
		var tree := world._tree_entry_for_action(id)
		check(not tree.is_empty() and tree.pos.distance_to(p) < .005, "Saved tree lost its ID at " + str(p))
		check(world._felled_tree_positions.has(world._tree_mm_slot_key(p)), "Cut tree blocks flight after restart at " + str(p))
	world.TreeRegrowth.tick(world, now + world.TreeRegrowth.GROW_SECONDS, true)
	for p: Vector3 in cuts:
		check(not world._felled_tree_positions.has(world._tree_mm_slot_key(p)), "Regrown tree lost collision at " + str(p))
	var network := world.net as Node
	var animals := get_nodes_in_group("wildlife")
	var collisions := world.find_children("*", "CollisionShape3D", true, false)
	print("DEDICATED actions=", world.world_actions_by_id.size(), " trees=", world._tree_entries_by_id.size(),
		" animals=", animals.size(), " collisions=", collisions.size(), " boats=", world.east_boats.keys())
	check(world.nav.is_built() and world.bot_nav.is_built() and not collisions.is_empty(), "Missing navigation or collisions")
	check(not animals.is_empty() and world.world_actions_by_id.has("mushroom_617"), "Missing wildlife or harvestables")
	for cell: Array in world._tree_grid.values():
		for tree: Dictionary in cell:
			if tree.has("id"):
				check(world._tree_entries_by_id.get(tree.id, {}).get("pos") == tree.pos, "Tree lost ownership of its ID")
	check(world.helicopters.size() == 7 and world.helicopters.has("cessna_1"), "Missing aircraft")
	check_ground_fleet(world)
	check_garden_soil(world)
	var crop := world._plant_crop(Vector3(74,.1,1038), "ready", 450.0)
	check(not crop.is_empty() and world._planted_crops.back().id == crop
		and not world.world_actions_by_id.has(crop) and not world.Heritage._kits.has("huerta"),
		"Dedicated plots keep the crop record without client art")
	for vehicle in [world.lake_rowboat] + world.east_boats.values() + world.helicopters.values() + world.ground_vehicles.values():
		check(is_instance_valid(vehicle) and not vehicle.get_shape_owners().is_empty(), "Vehicle without physics")
	check_presentation(world, "map")

	var pos := Vector3(26, .1, 36)
	check(world._net_campfire_built("pit", pos) and world._net_campfire_lit("pit", "flame", pos), "Fire must light")
	world._spawn_player_shelter_with_id("hut", pos + Vector3.RIGHT * 4, .5, true, true)
	world._spawn_placed_torch("torch", pos + Vector3.BACK * 4, 120, true)
	check(world.world_actions_by_id.has("hut") and world._built_shelters[0].pelt_lined
		and world.campfire_positions.size() == 1 and world.torch_fire_positions.size() == 1, "Shelter and heat remain active")
	var deer := world._create_wildlife_animal("deer", [pos])
	check(deer._is_near_lit_campfire(pos, 1.0), "Wildlife senses the fire without a light")
	deer._is_dead = true
	deer._rot_timer = 250.0
	deer._process_body(1.0)
	check(deer._rot_timer < 250.0, "Corpse simulation must still run")
	var bird := get_first_node_in_group("birds") as BirdController
	check(is_instance_valid(bird), "Missing birds")
	if bird != null:
		bird._create_fish_in_talons()
		check(bird._has_fish and bird._fish_mesh == null, "A dedicated catch does not allocate an orphan mesh")
		bird._update_fish_eat(31.0)
		check(not bird._has_fish, "The bird still eats its catch")
	world._net_item_dropped("meat", "Carne cruda", "food", .3, 1, 15, pos)
	for drop in world._dropped_items:
		if drop.id == "meat":
			drop.spoilage = 100.0
	world._update_loot_wear()
	check(world.world_actions_by_id.get("meat") != null and world.world_actions_by_id.meat.get_meta("item_spoilage") == 100.0,
		"Meat still spoils without a swarm")
	check_presentation(world, "active")
	world.campfire_fire_timers.flame = 0
	world._tick_campfire_fires()
	check(not deer._is_near_lit_campfire(pos, 1.0) and world.torch_fire_positions.size() == 1, "Only the expired fire stops heating")
	world.free()
	network.is_dedicated_server = false
	network.is_host = false
	await process_frame
	print("ServerWorldRegression failures=", failures)
	quit(1 if failures else 0)
