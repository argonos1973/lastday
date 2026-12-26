extends RefCounted
## Refuge and hand-placed resources of the first northern valley. Collision
## exists on the HP as well; scanned art is client-only.

const North = preload("res://scripts/NorthTerrain.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const High = Pass.High
const Sites = High.Sites
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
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
	if world.has_node("NorthMine"):
		_mining_route(world,server)
		_high_route(world,server)
		Pass.Airbase.install(world,server)
		for gate: Vector3 in Pass.Airbase.JUNCTIONS:
			_install_marker(world,server,"LinceSign",gate+Vector3(7,0,14),180,
				[["BASE LINCE",1.68],["HELIPUERTO",1.30]])
		var depot := Pass.Airbase.ORIGIN + Vector3(65,.035,38)
		for item: Dictionary in [
			{"id":"lince_ration","name":"Lata de comida","type":"food","weight":.35,"use":32.0,
				"paths":[world.CANNED_FOOD_LOW_MODEL],"scale":.0005,"pos":depot+Vector3.RIGHT},
			{"id":"lince_bottle","name":"Botella de plastico","type":"misc","weight":.1,"use":0.0,
				"paths":[world.PLASTIC_BOTTLE_MODEL],"scale":.02,"pos":depot+Vector3.LEFT},
		]:
			item.merge({"qty":1,"rot":Vector3.ZERO,"fixed_floor":true,"floor_y":Pass.Airbase.ORIGIN.y+.01})
			world._create_pickup_item(item)

static func _high_route(world, server: bool) -> void:
	for i in High.BENCHES.size():
		var stop: Vector3 = High.BENCHES[i]
		var at := stop+High.HUT_OFFSET
		var key := "sierra_%d" % (i+1)
		Sites.cabin(world,server,"ForestLodge%d" % (i+1),at)
		Sites.provisions(world,key,at+Vector3(2,0,-1))
		Supplies.hand_pump(world,server,key,stop+High.PUMP_OFFSET,"north_pump_")
		var timber := Sites.structure(world,"TimberRack%d" % (i+1),stop+Vector3(9,0,13))
		Sites.solid(timber,Vector3(0,.81,0),Vector3(2.25,1.62,5.5))
		if not server:
			Sites.Art.place(timber,"TimberRack",Vector3.ZERO,0,350)
	for branch: Array in [High.LAKE,High.RIDGE,High.LINCE,High.WEST]:
		_install_marker(world,server,"UpperPassSign",branch[0]+Vector3(4,0,-6),0,
			[["ALTA SIERRA",1.68],["OBSERVATORIO",1.30]])
	_install_marker(world,server,"LookoutSign",High.LOOKOUT[0]+Vector3(6,0,-5),0,[["MIRADOR",1.68]])
	_install_marker(world,server,"SummitPost",High.LOOKOUT[-1]+Vector3(-2,0,-2),0,[["PENA ALTA",1.68],["159 m",1.30]])
	var station := Sites.structure(world,"Observatory",High.OBSERVATORY)
	for i in 16:
		var yaw := i*PI/8
		var wall := Vector3(0,2.9,-8).rotated(Vector3.UP,yaw)
		if i == 0:
			Sites.solid(station,wall+Vector3.UP*1.6,Vector3(3.25,2.6,.35))
		else:
			Sites.solid(station,wall,Vector3(3.25,5.8,.35),yaw)
	Sites.solid(station,Vector3(0,1,5.85),Vector3(4.37,2,1.05))
	for spec in [[5.76,.93,8.4],[6.69,3.5,6.82],[10.19,2.7,4.67],[12.89,8.15,.84]]:
		var roof := CylinderShape3D.new()
		roof.radius = spec[2]
		roof.height = spec[1]
		var collider := CollisionShape3D.new()
		collider.position.y = spec[0]+spec[1]*.5
		collider.shape = roof
		station.add_child(collider)
	Sites.provisions(world,"observatory",High.OBSERVATORY+Vector3(-3,0,1))
	Supplies.hand_pump(world,server,"observatory",High.STATION_PUMP,"north_pump_")
	if not server:
		Sites.Art.place(station,"WeatherStation",Vector3.ZERO,0,1900)
		Camp.add_helipad(world,"ObservatoryPad",High.LANDING,0)

static func _mining_route(world, server: bool) -> void:
	var rock: StaticBody3D = world.get_node("NorthMine")
	for x: float in [-Pass.PORTAL,Pass.PORTAL]:
		for z: int in Pass.FRAMES:
			for side in [-1,1]:
				_support(rock,Vector3(x+side*1.95,1.54,z),Pass.POST)
			_support(rock,Vector3(x,3.2,z),Pass.HEADER)
	_support(rock,Pass.CART,Pass.CART_SIZE)
	world._register_wildlife_blocker(Pass.MINE+Pass.CART,1.34)
	for key: String in Pass.PUMPS:
		var p: Vector2 = Pass.PUMPS[key]
		Supplies.hand_pump(world,server,key,Vector3(p.x,world.north_terrain.height(p.x,p.y),p.y),"north_pump_")
	_install_marker(world,server,"LakePassSign",Vector3(-535,0,-1227),-60,[["<  MINAS",1.68],["LAGO  >",1.30]])
	_install_marker(world,server,"MinePassSign",Pass.MINE+Vector3(4,0,29),-40,[["<  PRESA",1.68],["LAGO  >",1.30]])
	_install_marker(world,server,"DamPassSign",Vector3(Pass.ROAD.x+3,0,5),0,[["MINAS",1.68],["LAGO NORTE",1.30]])
	_install_marker(world,server,"CoastForkSign",Vector3(448,0,-663),-65,[["<  COLLADO",1.68],["PLAYA  >",1.30]])
	# Standard, individually claimed pickups. Don't advance a mainland loot
	# stream or manufacture duplicate equipment when a sector is reloaded.
	for item in [
		["lamp",GameConst.HEADLAMP_ITEM_NAME,"clothing",.22,0.0,Vector3(Pass.PORTAL-1.35,0,5)],
		["helmet","Casco militar","clothing",.9,.05,Vector3(Pass.PORTAL-1.35,0,6)],
		["boots","Botas de montaña","clothing",.9,.16,Vector3(-Pass.PORTAL+1.35,0,5)],
		["pick","Pico","tool_pickaxe",1.35,0.0,Vector3(-Pass.PORTAL+1.35,0,6.4)],
		["ration","Lata de comida","food",.35,32.0,Vector3(1,0,-Pass.DEEP+1.2)],
		["bottle","Botella de plastico","misc",.1,0.0,Vector3(-1,0,-Pass.DEEP+1.2)],
		["stone","Piedra","resource",.45,0.0,Vector3(0,0,-Pass.DEEP-1.35)],
	]:
		var pos: Vector3 = Pass.MINE+item[5]
		pos.y = world._get_ground_height(pos)+.03
		var flat: bool = item[0] in ["boots","pick"]
		var paths: Array = world._get_drop_model_paths(item[1],item[2])
		var scale: float = world._get_drop_scale(item[1],item[2])
		world._create_pickup_item({"id":"north_mine_"+item[0],"name":item[1],"type":item[2],"weight":item[3],
			"qty":4 if item[0]=="stone" else 1,"use":item[4],"paths":paths,"scale":scale,
			"rot":Vector3(90 if flat else 0,24,0),"pos":pos,"color":Color.TRANSPARENT})

static func _support(body: StaticBody3D, pos: Vector3, size: Vector3) -> void:
	var shape := BoxShape3D.new()
	shape.size = size
	var collider := CollisionShape3D.new()
	collider.position = pos
	collider.shape = shape
	body.add_child(collider)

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
	world._create_invisible_collision_box(label+"Post",pos,Vector3(.18,2.15,.18))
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
