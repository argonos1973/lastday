extends RefCounted
## Only the solid export and the usual world actions exist on a server.
## The corresponding visual shells and fittings use these same transforms.
const West = preload("res://scripts/WestTerrain.gd")
const Lock = preload("res://scripts/WestLock.gd")
const Skiff = preload("res://scripts/WestBoat.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const PHYSICS := "res://assets/models/environment/west_landmarks_physics.glb"
const PLACES := {
	"Dam": West.DAM, "Hall": West.HALL, "Power": West.POWER, "Mill": West.MILL,
	"Landing": West.LANDING, "Belfry": West.BELFRY, "Steps": West.STEPS, "Pier": West.PIER,
}
const SIGNS := [
	["ValleySign", Vector2(-403.7,-264.5), PI],
	["ValleySign", Vector2(-493,-21), PI*.38],
	["MillSign", Vector2(-1809,178), PI*.36],
	["TurbineSign", Vector2(-3115,409), PI*.42],
	["ValleySign", Vector2(-3673,414), PI*.32],
	["LaunchSign", Vector2(-4474,539), PI*.30],
]
const PUMP := Vector3(-9,0,5)
const ROOFS := {
	West.MILL: AABB(Vector3(-13,0,-30), Vector3(26,6.8,20)),
	West.HALL: AABB(Vector3(-12,0,-27), Vector3(24,12,40)),
	West.POWER: AABB(Vector3(-6.7,0,-24), Vector3(13.4,4,11)),
	West.LANDING: AABB(Vector3(-21.7,0,-24), Vector3(13.4,4,11)),
}
const STRENGTH := {"Hall":14, "Mill":10, "Power":8, "Landing":7}

static func inside(p: Vector3) -> bool:
	for origin: Vector3 in ROOFS:
		if ROOFS[origin].grow(.1).has_point(p-origin):
			return true
	return false

static func structures() -> Array:
	var result := []
	for label: String in PLACES:
		result.append([label, Transform3D(Basis.IDENTITY, PLACES[label])])
	for quay: Vector3 in West.QUAYS:
		result.append(["Quay", Transform3D(Basis.IDENTITY, quay)])
	return result

static func placements(world) -> Array:
	var result := structures()
	var terrain: West = world.west_terrain
	for i in terrain.cascades.size():
		var p := terrain.cascades[i]
		result.append(["Cascade%d" % i, Transform3D(Basis.IDENTITY,Vector3(p.x,p.y,p.z))])
	for signpost in SIGNS:
		var xz: Vector2 = signpost[1]
		var pos := Vector3(xz.x,0,xz.y)
		pos.y = world._get_ground_height(pos)
		result.append([signpost[0], Transform3D(Basis(Vector3.UP,signpost[2]), pos)])
	return result

static func solids(parent: Node3D, layout: Array, chamber: Lock = null) -> void:
	var source: Node3D = load(PHYSICS).instantiate()
	var shell := Node3D.new()
	shell.name = "WestStructures"
	parent.add_child(shell)
	for item in layout:
		var body := source.get_node(item[0]).duplicate() as StaticBody3D
		body.transform = item[1]
		for shape: CollisionShape3D in body.get_children():
			shape.shape.backface_collision = true
		shell.add_child(body, true)
		if item[0] in ["Hall","Power","Landing"]:
			WindowGlass.install(parent,body,"west_"+item[0],item[0],null)
		if item[0] in ["Power", "Landing", "Mill"]:
			Heritage.add_fittings(body,"valle",item[0])
		if STRENGTH.has(item[0]) and is_instance_valid(parent.get("war_damage")):
			# The landmark origin is the approach, not the centre of the hall.
			var room: AABB = ROOFS[body.position]
			var center := body.position+room.get_center()*Vector3(1,0,1)
			parent.war_damage.building("west_"+item[0],Transform3D(Basis.IDENTITY,center),
				Vector3(room.size.x+2,22,room.size.z+2),STRENGTH[item[0]],"Venta",[body])
	if chamber != null:
		chamber.install(parent,source.get_node("Sluice"))
	source.free()

static func populate(world, server: bool) -> Array:
	var layout := placements(world)
	world.west_lock = Lock.new()
	solids(world, layout, world.west_lock)
	var terrain: West = world.west_terrain
	for tree in terrain.fruit_trees:
		world._create_fruit_tree(Vector3(tree.x,tree.y,tree.z),int(tree.w))
	for pool in terrain.cascades:
		for side: int in [-1,1]:
			world._register_wildlife_blocker(Vector3(pool.x+side*(pool.w+3),0,pool.z-2),5.2)
	for id: String in West.PORTS:
		var boat := Skiff.new()
		boat.name = id.to_pascal_case()
		boat.boat_id = id
		boat.mooring = West.berth(West.PORTS[id]) - Vector3.UP*boat.FLOAT_OFFSET
		boat.position = boat.mooring
		boat.rotation.y = PI
		world.east_boats[id] = boat
		world.add_child(boat)
	for key: String in ["Mill", "Power", "Landing"]:
		var site: Vector3 = PLACES[key]
		Supplies.hand_pump(world, server, key, site + PUMP, "west_pump_")
		if not server:
			preload("res://scripts/MilitaryCamp.gd").add_helipad(world, key+"Apron", site + West.PAD, 0.0)
		var bench := site + Vector3(-2,.90,-15.5)
		if key == "Mill":
			bench.z += 3.5
		elif key == "Landing":
			bench.x -= 15
		_supplies(world, key, bench)
	_supplies(world, "Hall", West.HALL + Vector3(8,.04,-7))
	return layout

static func _supplies(world, key: String, p: Vector3) -> void:
	var gear := {"name":"Botella de plastico", "type":"misc", "weight":.1,
		"paths":[world.PLASTIC_BOTTLE_MODEL], "scale":.02}
	if key == "Mill":
		gear = {"name":"Hacha", "type":"tool_axe", "weight":1.2,
			"paths":["res://assets/models/props/simple_axe.glb"], "scale":1.2, "rot":Vector3(0,80,0)}
	elif key == "Landing":
		gear = {"name":"Ca\u00f1a de pescar", "type":"tool_fishing", "weight":.6,
			"paths":["res://assets/models/props/cana_de_pescar.glb"], "scale":1.0, "rot":Vector3(82,90,0)}
	for item: Dictionary in [gear, {"name":"Lata de comida", "type":"food", "weight":.35,
			"paths":[world.CANNED_FOOD_LOW_MODEL], "scale":.0005, "use":32.0}]:
		var food: bool = item.type == "food"
		item.merge({"id":"west_%s_%s" % [key, "food" if food else "gear"], "qty":1, "use":0.0,
			"fixed_floor":true, "floor_y":p.y+.01, "pos":p+Vector3(.99 if food else -.36,.06,0)})
		world._create_pickup_item(item)
