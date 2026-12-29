extends SceneTree
const WorldTest = preload("res://tools/debug/NaturalGroundCoverRegression.gd")
const Cover = preload("res://scripts/ForestFloorCover.gd")
const Flight = preload("res://scripts/FlightTrees.gd")
var errors := 0
func check(ok: bool,label: String) -> void:
	if not ok: errors += 1
	print("PASS " if ok else "FAIL ",label)
func _initialize() -> void: call_deferred("run")
func run() -> void:
	var world := WorldTest.TestWorld.new()
	root.add_child(world)
	world.river_segments_data = [{"center":Vector3.ZERO,"size":Vector2(20,10),"yaw":0.0}]
	var image: Image = world._make_water_channel_mask().get_image()
	# The northern approach adds rows above the old square mainland.
	var pixel := world.MAP_EXTENT * 2.0 / image.get_width()
	var x := image.get_width() / 2
	var z := image.get_height() - x
	var center := image.get_pixel(x, z)
	var near_bank := image.get_pixel(x, z + int(7.0/pixel))
	var far_bank := image.get_pixel(x, z + int(9.0/pixel))
	var dry := image.get_pixel(x, z + int(12.0/pixel))
	check(center.r>.9 and near_bank.r<.1,"Water cutout remains separate from wet soil")
	check(near_bank.g>far_bank.g and far_bank.g>dry.g and dry.g==0.0,"Bank dampness decreases gradually")
	var cover := Cover.new()
	world._forest_floor_cover = cover
	cover.setup(world)
	var mat := preload("res://scripts/MaterialFactory.gd").make_forest_ground_material()
	var span: Vector2 = mat.get_shader_parameter("canopy_span")
	var spacing := span / Vector2(cover.image.get_size())
	check(spacing.x <= .5 and spacing.y <= .5 and span.x < 128 and span.y < 128, "Local canopy has sub-metre detail")
	var trunk := Vector3(-1587.1,27.25,202.96)
	for p: Vector3 in [Vector3(100,0,100),Vector3(-160,0,1080),trunk]:
		world._register_tree_in_grid({"pos":p, "variant_idx": Flight.PINE if p == trunk else Flight.FOREST,
			"tree_scale":8.1 if p == trunk else 1.0})
		cover.update_focus(world,p)
		var minimum: Vector2 = mat.get_shader_parameter("canopy_minimum")
		var tree_pixel := Vector2i((Vector2(p.x,p.z)-minimum)/spacing)
		var crown := cover.image.get_pixelv(tree_pixel)
		check(crown.a > .9 and (crown.g if p == trunk else crown.r) > .9 and cover.image.get_pixel(0,0).a == 0,
			"Canopy follows the local trees and their species at "+str(p))
	var initial := cover.image.get_data()
	cover.update_focus(world,trunk + Vector3(9.22,0,-2.34))
	var shift := Vector2i(((cover.centre-Vector2(trunk.x,trunk.z).snapped(spacing))/spacing).round())
	var overlap := Rect2i(48,48,96,96)
	var moved := cover.image.get_region(Rect2i(overlap.position-shift,overlap.size))
	cover.update_focus(world,trunk)
	check(moved.get_data() == cover.image.get_region(overlap).get_data(), "Refreshing the window does not slide litter underfoot")
	world._remove_felled_tree_collision(trunk)
	cover.update_focus(world,trunk)
	check(cover.image.is_invisible(), "A stationary camera sees the canopy open after a cut")
	world._restore_felled_tree_collision(trunk)
	cover.update_focus(world,trunk)
	check(initial == cover.image.get_data(), "Regrowth restores the original canopy")
	# At the edge of a clearing the three nearby crowns shed litter, but
	# neither trunk contact nor a solid canopy should reach the open centre.
	var clearing := Vector3(140,0,100)
	for side: Vector3 in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD]:
		world._register_tree_in_grid({"pos":clearing+side*8.0,"variant_idx":Flight.FOREST})
	cover.update_focus(world,clearing)
	var middle := cover.image.get_size()/2
	var fringe := cover.image.get_pixelv(middle)
	check(fringe.a > .06 and fringe.a < .34 and fringe.b == 0.0, "Soil detail fades through gaps between crowns")
	check(cover.image.get_pixelv(middle+Vector2i(0,36)).a == 0.0, "Litter does not cover open fields")
	var cycle := preload("res://scripts/DayNightCycle.gd").new()
	cycle.sun = DirectionalLight3D.new()
	cycle.world_environment = WorldEnvironment.new()
	cycle.world_environment.environment = Environment.new()
	cycle.time_of_day = 12.0
	cycle._update_lighting()
	check(cycle.world_environment.environment.fog_density>0.0 and cycle.world_environment.environment.fog_density<.001,"Clear-weather aerial perspective stays subtle")
	cycle.weather_fog_density = .008
	cycle._update_lighting()
	check(is_equal_approx(cycle.world_environment.environment.fog_density,.008),"Weather fog takes precedence")
	cycle.sun.free()
	cycle.world_environment.free()
	cycle.free()
	world.queue_free()
	await process_frame
	print("FOREST_ECOLOGY errors=",errors)
	quit(0 if errors==0 else 1)
