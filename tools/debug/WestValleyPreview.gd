extends "res://tools/debug/RiverMouthPreview.gd"
## -- --client-visuals --noon --preview-output=<dir> [--fast] [--measure]
const West = preload("res://scripts/WestTerrain.gd")
const Sites = preload("res://scripts/WestSites.gd")
const Landscape = preload("res://scripts/WestLandscape.gd")

func _shots() -> Array:
	return [
		["barca-salto", Vector3(-1074,0,-148), Vector3(-1068,13,-190), 64.0],
		["barca-cascadas", Vector3(-1378,0,47), Vector3(-1390,11,15), 63.0],
		["barca-poza", Vector3(-2252,0,73), Vector3(-2264,18,27), 57.0],
		["salto", Vector3(-1055,5.3,-146), Vector3(-1069,15,-190), 60.0],
		["salto-orilla", Vector3(-1081,6.4,-169), Vector3(-1068,14,-189), 70.0],
		["salto-cima", Vector3(-993,97,-84), Vector3(-1070,20,-207), 57.0],
		["cascadas", Vector3(-1369,6.85,53), Vector3(-1389,13,14), 61.0],
		["arroyos", Vector3(-1454,112,77), Vector3(-1392,24,-41), 65.0],
		["poza", Vector3(-2234,11.1,77), Vector3(-2263,20,27), 58.0],
		["manantial", Vector3(-2313,58,-169), Vector3(-2295,44,-137), 70.0],
		["esclusa", Vector3(-3599,26,104), Vector3(-3655,24,112), 58.0],
		["esclusa-arriba", Vector3(-3706,50.7,110), Vector3(-3670,50,112), 57.0],
		["esclusa-abajo", Vector3(-3620,12,113), Vector3(-3654,16,112), 62.0],
		["embarcadero-central", Vector3(-3552,16,210), Vector3(-3573,13,238), 59.0],
		["embarcadero-molino", Vector3(-1869,10.2,106), Vector3(-1873,9,82), 73.0],
		["rio-aserradero", Vector3(-1734,119,84), Vector3(-1930,13,123), 68.0],
		["meandros", Vector3(-2510,137,160), Vector3(-3063,15,85), 64.0],
		["garganta", Vector3(-1134,42,-168), Vector3(-1229,2,-63), 63.0],
		["union-oeste", Vector3(-672,16,-46), Vector3(-630,1.6,-28), 57.0],
		["union-barca", Vector3(-645,2.96,-27.2), Vector3(-627,1.9,-29), 68.0],
		["vado-cima", Vector3(-478,5,-43), Vector3(-466,1.4,-39), 65.0],
		["bifurcacion", Vector3(-313,39,-154), Vector3(-293,1,-171), 62.0],
		["presa", Vector3(-3478,121,353), Vector3(-3750,37,161), 55.0],
		["aliviadero", Vector3(-3569,32,196), Vector3(-3684,35,187), 61.0],
		["compuertas", Vector3(-3637,66,209), Vector3(-3669,49,183), 46.0],
		["caseta", Vector3(-3682.4,55.05,249), Vector3(-3676,56,230), 52.0],
		["barca-esclusa", Vector3(-3645,12,111), Vector3(-3668,17,112), 63.0],
		["coronacion", Vector3(-3681,54.65,282), Vector3(-3682,54.2,178), 67.0],
		["turbinas", Vector3(-3594,16.1,290), Vector3(-3606,17.4,274), 64.0],
		["san-miguel", Vector3(-4387,99,448), Vector3(-4489,48,328), 51.0],
		["campanario", Vector3(-4453,58,395), Vector3(-4477,57,347), 58.0],
		["muelle", Vector3(-4488,51.55,450), Vector3(-4475,55,354), 58.0],
		["aserradero", Vector3(-1804,45,228), Vector3(-1848,28,163), 54.0],
		["molino", Vector3(-1847,25,193), Vector3(-1841,26,168), 63.0],
		["pista", Vector3(-2135,41,199), Vector3(-2200,35,269), 65.0],
		["bosque", Vector3(-1621,98,182), Vector3(-1934,32,176), 63.0],
		["embalse", Vector3(-3216,145,258), Vector3(-3910,52,169), 49.0],
		["escalera", Vector3(-386,5.4,-224), Vector3(-404,9.5,-244), 62.0],
		["senda", Vector3(-470,1.8,-10), Vector3(-514,2,-13), 62.0],
	]

func _shot(label: String, pos: Vector3, target: Vector3, fov: float) -> void:
	if not label.begins_with("barca-"):
		await super(label,pos,target,fov)
		return
	var skiff: Sites.Skiff = world.east_boats.west_mill
	var berth := skiff.transform
	var bow := Vector3(target.x-pos.x,0,target.z-pos.z).normalized()
	skiff.rotation.y = atan2(bow.x,bow.z)
	skiff.position = skiff._float_at(pos)
	if not skiff.contains_hull(skiff.position):
		push_error("Skiff cannot see %s from dry ground: %s" % [label,skiff.position])
	else:
		var eye := skiff.position - bow*2.75 + Vector3.UP*1.79
		await super(label,eye,target,fov)
	skiff.transform = berth

func _fast_world() -> void:
	world = Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.net.is_connected = false
	world.add_child(world.net)
	world._create_environment()
	world.river_segments_data = world._default_river_segments()
	var pass_reaches := West.Course.west_pass(world.river_segments_data)
	world.river_segments_data = world.river_segments_data + pass_reaches
	world._create_river_ground(true)
	world.world_streaming_mgr = WorldStreamingManager.new()
	world.add_child(world.world_streaming_mgr)
	world.world_streaming_mgr.setup(world)
	world.sector_persistence_mgr = SectorPersistenceManager.new()
	world.add_child(world.sector_persistence_mgr)
	world.west_terrain = load(West.FILE)
	world.west_terrain.install_floor(world)
	world.west_terrain.index_trees(world,false)
	world._draw_channels(pass_reaches)
	const Banks = preload("res://scripts/RiverbankDetails.gd")
	Banks.create_course(world,pass_reaches)
	Banks.create_harvestable_bushes(world,false,pass_reaches,world.west_terrain.willows)
	world._west_landscape = Landscape.new()
	world._west_landscape.install(world, Sites.populate(world,false))
	world.player = Node3D.new()
	world.add_child(world.player)
	await physics_frame

func _settle_view(pos: Vector3, target: Vector3, fov: float) -> void:
	_hide_overlays()
	camera.global_position = pos
	camera.far = 3600
	camera.look_at(target)
	camera.fov = fov
	world.player.global_position = pos
	world._update_render_sectors()
	world._update_forest_visibility()
	for i in 180:
		await RenderingServer.frame_post_draw
		if i > 18 and world.world_streaming_mgr.get_debug_info().queued_loads == 0:
			break
