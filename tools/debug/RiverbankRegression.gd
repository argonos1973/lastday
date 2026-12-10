extends SceneTree
const Banks = preload("res://scripts/RiverbankDetails.gd")

class World extends Node3D:
	var blocked := false
	var river_segments_data: Array = []
	func get_river_depth_at(_pos: Vector3) -> float:
		return 1.0 if blocked else 0.0
	func _can_place_ground_vegetation(_pos: Vector3, _margin: float, _short_grass := false) -> bool:
		return true
	func _get_ground_height(pos: Vector3) -> float:
		return .3 + .2*sin(pos.x*.11) + .15*cos(pos.z*.19)

var errors := 0
func check(ok: bool, msg: String) -> void:
	if not ok:
		errors += 1
		push_error(msg)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	if DisplayServer.get_name() == "headless":
		push_error("Run with a real renderer to read MultiMesh transforms")
		quit(1)
		return
	var world := World.new()
	root.add_child(world)
	for yaw in [0.0, 48.0, 180.0]:
		var center := Vector3(150,0,-130)
		var bank := Banks.create(world, center, Vector2(30,8), yaw)
		var batches := Banks.placements(world, center, Vector2(30,8), yaw)
		var across := Vector3(sin(deg_to_rad(yaw)),0,cos(deg_to_rad(yaw)))
		var sides := [0,0]
		var placed_count := 0
		var rendered_count := 0
		for node in bank.get_children():
			var mm: MultiMesh = node.multimesh
			check(mm.mesh.get_aabb().size.x < 3.0, "Individual plants replace rigid six-metre bank shelves")
			check(node.find_children("*","CollisionObject3D",true,false).is_empty(),"Bank plants have no gameplay colliders")
			rendered_count += mm.instance_count
			for i in mm.instance_count:
				var pos: Vector3 = node.transform * mm.get_instance_transform(i).origin
				check(absf(pos.y-world._get_ground_height(pos)-.008) < .001,"Batched roots remain grounded on an uneven bank")
		for batch in batches:
			for t: Transform3D in batch:
				var side := (t.origin-center).dot(across)
				sides[0 if side < 0 else 1] += 1
				placed_count += 1
		check(sides[0] > 0 and sides[1] > 0, "Both river banks receive rooted plants")
		check(rendered_count == placed_count, "Spatial batching retains every selected plant")
		bank.free()
	var lake := Banks.create(world, Vector3.ZERO, Vector2(150,90), 0)
	var count := 0
	for batch in Banks.placements(world, Vector3.ZERO, Vector2(150,90), 0):
		for t: Transform3D in batch:
			check(absf(t.origin.y-world._get_ground_height(t.origin)-.008) < .001,"Lake roots use actual ground height")
			count += 1
	check(count > 40 and count < 500, "Lake coverage remains bounded")
	lake.free()
	for i in 12:
		world.river_segments_data.append({"reach":"headwater","center":Vector3(150+i*8,0,-130),"size":Vector2(9.4,8),"yaw":0.0})
	var course := Banks.create_course(world)
	check(course.get_child_count() < world.river_segments_data.size()*2, "Adjacent reaches share spatial batches instead of separate draw objects")
	course.free()
	world.blocked = true
	var joint := Banks.create(world, Vector3.ZERO, Vector2(30,8), 0)
	check(joint.get_child_count() == 0, "Overlapping water at a junction suppresses bank props")
	world.free()
	if errors == 0:
		print("PASS: rooted banks, rotated segments, bounded lake coverage, shared batches, open river junctions")
	print("RIVERBANK_ERRORS=",errors)
	quit(1 if errors else 0)
