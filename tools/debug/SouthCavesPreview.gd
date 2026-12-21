extends "res://tools/debug/RiverMouthPreview.gd"
## Use --client-visuals --noon for full-world captures. Add --fires to
## inspect both lit camps, --sleepers for scale or --fast for a small fixture.
const Caves = preload("res://scripts/SouthCaves.gd")
const Sailing = preload("res://tools/debug/SailboatRegression.gd")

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
	var eye_fov := 85.0
	if world.player is PlayerController:
		# The estuary preview's 2.4 km far plane draws the distant city
		# through the southern cliff, unlike the normal on-foot camera.
		camera.far = world.player.camera.far
		eye_fov = world.player.camera.fov
	if "--sleepers" in OS.get_cmdline_user_args():
		for i in [0,3]:
			var actor := Sailing.VisualPlayer.new()
			world.add_child(actor)
			actor.third_person_model.show()
			actor.stats.sleep = 25
			actor.start_sleep(world.south_caves.beds[i].bed_position, true)
			actor.third_person_animation_player.advance(.4)
			actor.third_person_animation_player.seek(1.25, true)
			actor._physics_process(.1)
			actor.third_person_animation_player.pause()
		camera.make_current()
	if "--fires" in OS.get_cmdline_user_args():
		for pit in world._built_campfires:
			if Caves.prepared_fire(pit.id):
				world._net_campfire_lit(pit.id, pit.id + "_lit", pit.pos)
	var at := Caves.ORIGIN
	return [
		["panorama", at + Vector3(64,21,-17), at, 58.0],
		["cordillera", at + Vector3(60,99,96), at + Vector3(-50,0,40), 69.0],
		["norte", at + Vector3(8,1.65,-43), at + Vector3(11.2,1.8,-24), 65.0],
		["sur", at + Vector3(-6,1.8,44), at + Vector3(-10,2,22), 65.0],
		["norte-juego", at + Vector3(10.8,1.68,-41.5), at + Vector3(9.7,2.15,-34), eye_fov],
		["sur-juego", at + Vector3(-8.9,1.68,42), at + Vector3(-8,2.15,34), eye_fov],
		["norte-cerca", at + Vector3(10,1.75,-38.6), at + Vector3(10,2,-31), 72.0],
		["sur-cerca", at + Vector3(-8,1.75,39.2), at + Vector3(-8,2,31), 72.0],
		["norte-lado", at + Vector3(.5,1.7,-39), at + Vector3(10,2,-33), 62.0],
		["sur-lado", at + Vector3(1,2.1,40), at + Vector3(-8,2,33), 62.0],
		["norte-oblicua", at + Vector3(14,1.65,-41.5), at + Vector3(9,2,-34), 61.0],
		["sur-oblicua", at + Vector3(-11,1.65,43), at + Vector3(-7,2,35), 61.0],
		["umbral", at + Vector3(10,1.7,-29), at + Vector3(10,2,-36), 68.0],
		["umbral-sur", at + Vector3(-8,1.7,29), at + Vector3(-8,2,36), 68.0],
		["galeria", at + Vector3(10,2,-26), at + Vector3(3,1.75,-19), 72.0],
		["salon", at + Vector3(3.6,1.7,-14), at + Vector3(-2.3,1.75,-4.3), 74.0],
		["campamento", at + Vector3(.3,2.05,-10.3), at + Vector3(-5,.8,-8), 62.0],
		["cama", at + Vector3(-3,3.4,-7.6), at + Vector3(-4.65,.75,-10), 55.0],
		["cama-sur", at + Vector3(2,3.4,19.7), at + Vector3(4.15,.7,22), 55.0],
		["oeste", at + Vector3(-10,1.9,-.5), at + Vector3(-13,1.1,7), 68.0],
		["este", at + Vector3(12,1.85,11), at + Vector3(12,1.1,4), 70.0],
		["fondo", at + Vector3(6,2.1,16), at + Vector3(-2,1.45,19), 76.0],
		["bajo-oeste", at + Vector3(-79,1.7,11), at + Vector3(-88,2.2,10), 70.0],
		["bajo-sur", at + Vector3(-36,1.7,97), at + Vector3(-44,2.2,106), 70.0],
		["tunel", at + Vector3(-40,1.7,10), at + Vector3(-56,1.8,6), 74.0],
	]
