extends RefCounted
## Refuge and hand-placed resources of the first northern valley. Collision
## exists on the HP as well; scanned art is client-only.

const North = preload("res://scripts/NorthTerrain.gd")
const HUT := "res://assets/external/realistic/root_glb/hiking_hut_-_scan.glb"
const HUT_POS := Vector3(-526.0,0.0,-1238.0)
const HUT_YAW := 118.0

static func refuge_center() -> Vector3:
	return Vector3(North.REFUGE.x,0,North.REFUGE.y)


static func inside_refuge(p: Vector3, ground_y: float) -> bool:
	var local := (p-HUT_POS).rotated(Vector3.UP,-deg_to_rad(HUT_YAW))
	var height := p.y-ground_y
	if height < -.35 or height > 4.9:
		return false
	if local.x < -2.15 or local.x > 1.75:
		return false
	# The open gable is still the same roof: use the triangular section rather
	# than a square that would count rain cover outside the sloping scan.
	var half_width := maxf(.35,2.32*(1.0-maxf(height,0.0)/4.9))
	return absf(local.z) < half_width

static func populate(world, server: bool) -> void:
	for tree: Vector4 in world.north_terrain.fruit_trees:
		world._create_fruit_tree(Vector3(tree.x,tree.y,tree.z),int(tree.w))
	_install_hut(world,server)
	_install_trail_marker(world,server)
	_install_coast_trail_marker(world,server)
	_supplies(world)

static func _rotated(pos: Vector3, local: Vector3, yaw: float) -> Vector3:
	return pos + Vector3(local.x,0,local.z).rotated(Vector3.UP,deg_to_rad(yaw)) + Vector3.UP*local.y


static func _sloped_roof_shell(world, body_name: String, pos: Vector3, yaw: float) -> void:
	# A capsule cannot lean with the scanned A-frame. Two zero-thickness sloped
	# shells keep the survivor inside the real triangular roof instead of using
	# vertical invisible walls that either clip the scan or waste its interior.
	var x0 := -2.2
	var x1 := 1.8
	var eave := 2.38
	var ridge_z := .04
	var ridge_y := 4.92
	var verts := PackedVector3Array()
	for side: float in [-1.0,1.0]:
		var z0: float = eave*side
		var z1: float = ridge_z*side
		var quad := [
			Vector3(x0,0,z0),Vector3(x1,0,z0),Vector3(x1,ridge_y,z1),
			Vector3(x0,0,z0),Vector3(x1,ridge_y,z1),Vector3(x0,ridge_y,z1),
		]
		verts.append_array(quad)
	var body := StaticBody3D.new()
	body.name = body_name
	body.position = pos
	body.rotation_degrees.y = yaw
	body.collision_layer = 1
	body.collision_mask = 3
	var collision := CollisionShape3D.new()
	var shape := ConcavePolygonShape3D.new()
	shape.set_faces(verts)
	shape.backface_collision = true
	collision.shape = shape
	body.add_child(collision)
	world.add_child(body)

static func _box(world, label: String, pos: Vector3, local: Vector3, size: Vector3, yaw: float) -> void:
	var body: StaticBody3D = world._create_invisible_collision_box_rotated(label,_rotated(pos,local,yaw),size,yaw)
	body.add_to_group("prop_collision")


static func _install_trail_marker(world, server: bool) -> void:
	_install_marker(world,server,"NorthTrailMarker",Vector3(-151.8,0,-250.6),31.0,[["LAGO  →",1.68],["←  CIMA",1.30]])

static func _install_coast_trail_marker(world, server: bool) -> void:
	_install_marker(world,server,"NorthCoastTrailMarker",Vector3(-111.8,0,-656.4),-72.0,[["COSTA  →",1.68],["←  LAGO",1.30]])

static func _install_marker(world, server: bool, label: String, pos: Vector3, yaw: float, specs: Array) -> void:
	pos.y = world._get_ground_height(pos)
	world._create_invisible_collision_box(label+"Post",pos+Vector3.UP*1.075,Vector3(.18,2.15,.18))
	if server:
		return
	var marker := Node3D.new()
	marker.name = label
	marker.position = pos
	marker.rotation_degrees.y = yaw
	world.add_child(marker)
	var wood := MaterialFactory.make_material(Color(.20,.115,.055),true)
	var paint := MaterialFactory.make_material(Color(.72,.62,.38),true)
	var post_mesh := BoxMesh.new()
	post_mesh.size = Vector3(.16,2.15,.16)
	var post := MeshInstance3D.new()
	post.mesh = post_mesh
	post.position.y = 1.075
	post.material_override = wood
	marker.add_child(post)
	for spec in specs:
		var board_mesh := BoxMesh.new()
		board_mesh.size = Vector3(1.66,.29,.07)
		var board := MeshInstance3D.new()
		board.mesh = board_mesh
		board.position.y = spec[1]
		board.material_override = wood
		marker.add_child(board)
		var stripe_mesh := BoxMesh.new()
		stripe_mesh.size = Vector3(1.52,.025,.074)
		var stripe := MeshInstance3D.new()
		stripe.mesh = stripe_mesh
		stripe.position = Vector3(0,spec[1]+.105,.002)
		stripe.material_override = paint
		marker.add_child(stripe)
		var text := Label3D.new()
		text.text = spec[0]
		text.font_size = 52
		text.pixel_size = .0045
		text.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
		text.vertical_alignment = VERTICAL_ALIGNMENT_CENTER
		text.double_sided = true
		text.shaded = false
		text.modulate = Color(.93,.82,.52)
		text.outline_size = 5
		text.outline_modulate = Color(.055,.035,.018)
		text.position = Vector3(0,spec[1],.038)
		marker.add_child(text)

static func _install_hut(world, server: bool) -> void:
	var pos := HUT_POS
	pos.y = world._get_ground_height(pos)
	# The scan is an elongated A-frame whose open gable faces local -X.
	# Its sloping long sides run along X; the rear gable is the solid +X end.
	_box(world,"NorthRefugeBackGable",pos,Vector3(2.0,0,0),Vector3(.24,2.8,3.8),HUT_YAW)
	_sloped_roof_shell(world,"NorthRefugeRoofShell",pos,HUT_YAW)
	_box(world,"NorthRefugeDoorLeft",pos,Vector3(-2.0,0,-1.57),Vector3(.24,2.8,1.05),HUT_YAW)
	_box(world,"NorthRefugeDoorRight",pos,Vector3(-2.0,0,1.57),Vector3(.24,2.8,1.05),HUT_YAW)
	_box(world,"NorthRefugeRoof",pos,Vector3(0,2.72,0),Vector3(4.55,.34,4.25),HUT_YAW)
	world._register_wildlife_blocker(pos,4.6)
	if server:
		return
	if world._try_instance_external_scene([HUT],"NorthRefugeHut",pos,Vector3.ONE*1.5,Vector3(0,HUT_YAW,0),true,0.0):
		var hut: Node = world.get_node_or_null("NorthRefugeHut")
		if hut is Node3D:
			world._disable_emission_recursive(hut)
			world._remove_collision_from_node(hut)
			world._generate_lods_for_node(hut)

static func _supplies(world) -> void:
	var pos := HUT_POS
	pos.y = world._get_ground_height(pos)
	var items := [
		{"id":"north_refuge_axe","name":"Hacha","type":"tool_axe","weight":1.2,"qty":1,"use":0.0,
			"paths":["res://assets/models/props/simple_axe.glb"],"scale":1.2,"rot":Vector3(0,45,0),
			"pos":_rotated(pos,Vector3(.65,.03,-.55),HUT_YAW),"color":Color(.10,.095,.07)},
		{"id":"north_refuge_matches","name":"Cerillas","type":"tool_matches","weight":.1,"qty":10,"use":0.0,
			"paths":["res://assets/models/props/box_of_matches_north_korea_1955.glb"],"scale":.0005,"rot":Vector3.ZERO,
			"pos":_rotated(pos,Vector3(-.45,.03,-.72),HUT_YAW),"color":Color(.3,.2,.1)},
		{"id":"north_refuge_food","name":"Lata de comida","type":"food","weight":.35,"qty":1,"use":32.0,
			"paths":[world.CANNED_FOOD_LOW_MODEL],"scale":.0005,"rot":Vector3(0,90,0),
			"pos":_rotated(pos,Vector3(.1,.03,-.95),HUT_YAW),"color":Color(.6,.4,.2)},
		{"id":"north_refuge_bottle","name":"Botella de plastico","type":"misc","weight":.1,"qty":1,"use":0.0,
			"paths":[world.PLASTIC_BOTTLE_MODEL],"scale":.02,"rot":Vector3(0,20,0),
			"pos":_rotated(pos,Vector3(-.85,.03,-.25),HUT_YAW),"color":Color(.15,.18,.20)},
	]
	for item: Dictionary in items:
		world._create_pickup_item(item)
	# Small dry wood reserve outside the door. These are ordinary pickups,
	# so multiplayer claims, depletion and world saves use the stock path.
	for i in 3:
		var stick_pos := _rotated(pos,Vector3(-1.1+i*.28,.025,2.65+(i%2)*.16),HUT_YAW)
		world._create_pickup_item({"id":"north_refuge_stick_%d"%i,"name":"Palo","type":"material","weight":.3,"qty":1,"use":0.0,
			"paths":["res://assets/models/props/wood_stick.glb"],"scale":0.28,"rot":Vector3(0,20+i*55,0),
			"pos":stick_pos,"color":Color(.25,.15,.06)})
	for i in 2:
		var log_pos := _rotated(pos,Vector3(1.25+i*.42,.04,2.55-i*.12),HUT_YAW)
		world._create_pickup_item({"id":"north_refuge_log_%d"%i,"name":"Tronco","type":"resource","weight":1.2,"qty":1,"use":0.0,
			"paths":["res://assets/external/kenney_survival_kit/Models/GLB format/tree-log-small.glb"],"scale":1.0,"rot":Vector3(0,95+i*30,0),
			"pos":log_pos,"color":Color(.25,.15,.06)})
