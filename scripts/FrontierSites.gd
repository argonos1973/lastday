extends RefCounted
## Solid shells are shared by all peers. Only the rendered world instances
## the detailed Blender kit. Dimensions are in metres, origins at floor level.
const Art = preload("res://scripts/FrontierWorks.gd")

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

static func cabin(world, server: bool, id: String, at: Vector3) -> void:
	var root := structure(world,id,at)
	if not server:
		Art.place(root,"TimberLodge",Vector3.ZERO)
	for side in [-1,1]:
		solid(root,Vector3(side*5,1.7,0),Vector3(.36,3.4,8.4))
		solid(root,Vector3(side*3.13,1.7,-4),Vector3(3.86,3.4,.38))
		var cot := Vector3(side*4,.5,2.08)
		solid(root,cot,Vector3(1.62,1,3.34))
		bed_at(root,cot+Vector3.UP*.53)
	solid(root,Vector3(0,1.7,4),Vector3(10,3.4,.26))
	solid(root,Vector3(0,3.19,-4),Vector3(2.5,.42,.48))
	for side in [-1,1]:
		solid(root,Vector3(side*2.76,4.4,-.15),Vector3(6,.23,9.55),0,-side*.379)
	solid(root,Vector3(-3.15,5.1,2.2),Vector3(.8,2.6,.8))

static func bed_at(root: StaticBody3D, mattress: Vector3) -> void:
	var side := signf(mattress.x)
	var bed := BedInteractable.new()
	bed.name = "CotLeft" if side < 0 else "CotRight"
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
	return absf(q.x) < 4.84 and absf(q.z) < 3.92 and q.y >= -.25 and q.y < 5.3-absf(q.x)*.4

static func provisions(world, id: String, at: Vector3, along := Vector3.BACK) -> void:
	for item in [
		["ration","Lata de comida","food",.35,32.0,world.CANNED_FOOD_LOW_MODEL,.0005],
		["bottle","Botella de plastico","misc",.1,0.0,world.PLASTIC_BOTTLE_MODEL,.02],
		["matches","Cerillas","tool_matches",.1,0.0,"res://assets/models/props/box_of_matches_north_korea_1955.glb",.0005],
	]:
		world._create_pickup_item({"id":id+"_"+item[0],"name":item[1],"type":item[2],
			"weight":item[3],"qty":4 if item[0]=="matches" else 1,"use":item[4],
			"pos":at+Vector3.UP*.035,"fixed_floor":true,"floor_y":at.y+.01,
			"paths":[item[5]],"scale":item[6],"rot":Vector3(0,25,0)})
		at += along*.78
