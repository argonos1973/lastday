extends "res://tools/debug/RiverMouthPreview.gd"
## Use --client-visuals --noon for full-world captures. Add --fires to
## inspect both lit camps or --fast for a material/fixture-only preview.
const Caves = preload("res://scripts/SouthCaves.gd")

func _fast_world() -> void:
	world = Fixtures.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.net.is_connected = false
	world.add_child(world.net)
	world._create_environment()
	world.river_segments_data = world._default_river_segments()
	world._create_river_ground(true)
	world._create_leafy_floor_ground()
	world.south_caves = Caves.new()
	world.south_caves.setup(world, false)
	world.player = Node3D.new()
	world.add_child(world.player)

func _shots() -> Array:
	if "--fires" in OS.get_cmdline_user_args():
		for pit in world._built_campfires:
			if Caves.prepared_fire(pit.id):
				world._net_campfire_lit(pit.id, pit.id + "_lit", pit.pos)
	var at := Caves.ORIGIN
	return [
		["panorama", at + Vector3(64,21,-17), at, 58.0],
		["norte", at + Vector3(8,1.65,-43), at + Vector3(11.2,1.8,-24), 65.0],
		["sur", at + Vector3(-6,1.8,44), at + Vector3(-10,2,22), 65.0],
		["galeria", at + Vector3(10,2,-26), at + Vector3(3,1.75,-19), 72.0],
		["salon", at + Vector3(3.6,1.7,-14), at + Vector3(-2.3,1.75,-4.3), 74.0],
		["campamento", at + Vector3(-.3,1.55,-9.8), at + Vector3(-5.4,.78,-8), 62.0],
		["oeste", at + Vector3(-10,1.9,-.5), at + Vector3(-13,1.1,7), 68.0],
		["este", at + Vector3(12,1.85,11), at + Vector3(12,1.1,4), 70.0],
		["fondo", at + Vector3(6,2.1,16), at + Vector3(-2,1.45,19), 76.0],
	]
