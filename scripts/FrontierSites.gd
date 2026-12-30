extends RefCounted
## Solid shells are shared by all peers. Only the rendered world instances
## the detailed Blender kit. Dimensions are in metres, origins at floor level.
const Art = preload("res://scripts/FrontierWorks.gd")
const Stock = preload("res://scripts/SiteStock.gd")

static func structure(world, label: String, origin: Vector3) -> StaticBody3D:
	var root := StaticBody3D.new()
	root.name = label
	root.position = origin
	root.collision_mask = 0
	root.add_to_group("prop_collision")
	world.add_child(root)
	return root

static func lettering(root: Node3D, text: String, at: Vector3, size: float, yaw: float, distance := 265.0) -> void:
	var board := Label3D.new()
	board.text = text
	board.position = at
	board.rotation.y = yaw
	board.font_size = 88
	board.pixel_size = size/64
	board.modulate = Color("fff0ce")
	board.outline_size = 3
	board.visibility_range_end = distance
	board.double_sided = false
	root.add_child(board)

static func box_shape(root: StaticBody3D, center: Vector3, size: Vector3, angles := Vector3.ZERO) -> void:
	var box := BoxShape3D.new()
	box.size = size
	var shape := CollisionShape3D.new()
	shape.shape = box
	shape.position = center
	shape.rotation = angles
	root.add_child(shape)

static func solid(root: StaticBody3D, center: Vector3, size: Vector3, yaw := 0.0, roll := 0.0, pitch := 0.0) -> void:
	box_shape(root,center,size,Vector3(pitch,yaw,roll))
	if center.y-size.y*.5 > 2.1:
		return
	# Reserve walls, not whole buildings. A circular blocker at the origin
	# would bar the doorway and let marked beds become unreachable.
	var world := root.get_parent()
	var axis := Vector3.RIGHT if size.x >= size.z else Vector3.BACK
	var r := maxf(.46,minf(size.x,size.z)*.5)
	var length := maxf(0,maxf(size.x,size.z)-2*r)
	var n := maxi(1,ceili(length/(1.65*r)))
	for i in n+1:
		var point := center+axis.rotated(Vector3.UP,yaw)*length*(float(i)/n-.5)
		world._register_wildlife_blocker(root.to_global(point),r)
		if length == 0:
			break

static func cabin(world, server: bool, id: String, at: Vector3, model := "TimberLodge") -> void:
	var first: int = world.wildlife_blockers.size()
	var root := structure(world,id,at)
	if not server:
		Art.place(root,model,Vector3.ZERO)
		if model == "PineHouse":
			# All three rear bays are windows. Use the pier beside the right cot.
			world.refuge_map.hang(root,Vector3(4.69,1.82,-.17),-PI*.5,1.32)
		else:
			world.refuge_map.hang(root,Vector3(.28,1.67,3.63),PI)
	for side in [-1,1]:
		solid(root,Vector3(side*5,1.7,0),Vector3(.36,3.4,8.4))
		solid(root,Vector3(side*3.13,1.7,-4),Vector3(3.86,3.4,.38))
		var cot := Vector3(side*4,.5,2.08)
		solid(root,cot,Vector3(1.62,1,3.34))
		bed_at(root,cot+Vector3.UP*.53)
	solid(root,Vector3(0,1.7,4),Vector3(10,3.4,.26))
	solid(root,Vector3(0,3.19,-4),Vector3(2.5,.42,.48))
	if model == "PineHouse":
		box_shape(root,Vector3(0,3.43,0),Vector3(10,.12,8))
	# Both fitted roofs run along X, unlike the old end-on blockout.
	for side in [-1,1]:
		solid(root,Vector3(0,4.42,side*2.19),Vector3(10.95,.23,4.95),0,0,side*.46)
	solid(root,Vector3(-3.15,5.1,2.2),Vector3(.8,2.6,.8))
	solid(root,Vector3(-3.86,.46,-1.8),Vector3(1.09,.92,2.28))
	solid(root,Vector3(-2.94,.48,-1.94),Vector3(.55,.96,.45))
	solid(root,Vector3(4.08,.28,-2.82),Vector3(1.22,.55,.64))
	WindowGlass.install(world,root,id,model,root.get_node_or_null(model))
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.building(id,root.transform,Vector3(10.6,7,8.6),5,"Olmo",
			[root],range(first,world.wildlife_blockers.size()))

static func bed_at(root: StaticBody3D, mattress: Vector3, label := "") -> void:
	var side := signf(mattress.x)
	var bed := BedInteractable.new()
	bed.name = label if not label.is_empty() else ("CotLeft" if side < 0 else "CotRight")
	bed.position = mattress
	# The sleeping clip is off-centre and angled. Opposite headboards
	# keep both the animation root and the camera on the aisle side.
	bed.bed_position = root.to_global(mattress+Vector3(-side*.49,.07,side*.09))
	bed.sleep_yaw = root.rotation.y-side*PI*.5-deg_to_rad(12)
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.72,.75,3.44)
	shape.shape = box
	bed.add_child(shape)
	root.add_child(bed)

static func inside_cabin(p: Vector3, at: Vector3) -> bool:
	var q := p-at
	return absf(q.x) < 4.84 and absf(q.z) < 3.92 and q.y >= -.25 and q.y < 5.33-absf(q.z)*.5

static func stock(world, templates: Dictionary, id: String, key: String, surface: Vector3,
		aisle := Vector3.INF) -> void:
	# A fixed socket; never consume the village loot RNG or use a node index as the save key.
	var item: Dictionary = templates[key].duplicate()
	item.merge({"id":"frontier_"+id,"pos":surface+Vector3.UP*.06,
		"fixed_floor":true,"floor_y":surface.y+.004},true)
	world._create_pickup_item(item)
	if aisle.is_finite() and world.world_actions_by_id.has(item.id):
		world.world_actions_by_id[item.id].set_meta(&"bot_approach",aisle)

static func bay_fittings(hangar: bool) -> Array:
	# The workbenches and packing crates are outside both vehicle lanes.
	if hangar:
		return [[Vector3(12.36,.81,7.36),Vector3(1,1.62,2.02)],
			[Vector3(11.07,.4,7.36),Vector3(.95,.8,1.85)],
			[Vector3(12.5,.59,4.26),Vector3(1.4,1.18,2.93)]]
	return [[Vector3(-9.79,.6,-1.7),Vector3(1.4,1.2,2.96)],
		[Vector3(-9.79,.62,1.1),Vector3(.93,1.24,1.55)],
		[Vector3(5.94,.42,8.88),Vector3(1.97,.84,1.02)]]

static func provisions(world, id: String, at: Vector3, along := Vector3.BACK) -> void:
	Stock.provisions(world,id,at,along)
