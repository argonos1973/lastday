extends RefCounted

const DIR := "res://assets/models/environment/east_coast/"
const Landscape = preload("res://scripts/CoastLandscape.gd")
const Military = preload("res://scripts/CoastMilitary.gd")
const STATION := Vector3(25, 0, 630)
const DOOR := STATION + Vector3(-1.1,.15,4.4)
const PIER := Vector3(509,0,690)
const LANDSCAPE_OFFSET := Vector3(510,0,684)
const CAY := Vector3(800,0,690)
const SALT_ISLAND := Vector3(940,0,529)
const MOORING := Vector3(516,.065,693.0)
const BOUNDS := Rect2(500,350,550,550)
const WATER_Y := .265
# Additional query-only bit: characters, dropped items and hulls cannot turn
# open water into a temporary landing surface. Bodies retain layer 1 for feet.
const BED_LAYER := 1 << 20
const SAMPLE := "Muestra de escopeta"
const SHELLS := "Cartuchos de corredera"
const SHELL_TYPE := "ammo_shell"

static func item_model(item_name: String) -> String:
	match item_name:
		SAMPLE: return DIR + "exhibit.glb"
		SHELLS: return DIR + "shell_box.glb"
	return ""

static func station_contains(pos: Vector3, margin := 0.0) -> bool:
	return absf(pos.x-STATION.x) <= 7+margin and absf(pos.z-STATION.z) <= 4.5+margin

static func install_part(world, name_: String, origin: Vector3, server: bool, distance: float) -> void:
	for suffix in ["_physics",""]:
		if server and suffix.is_empty():
			continue
		var part: Node3D = load(DIR + name_ + suffix + ".glb").instantiate()
		part.position = origin
		world.add_child(part)
		if suffix == "_physics" and name_ != "station":
			for body in part.find_children("*","StaticBody3D",true,false):
				body.collision_layer |= BED_LAYER
		if suffix.is_empty():
			for m in part.find_children("*","MeshInstance3D",true,false):
				m.visibility_range_end = 45 if str(m.name).begins_with("Interior") else distance
				if name_ in ["cay","salt_island"] and not str(m.name).ends_with("Details"):
					m.material_override=Landscape.ground_material()
				elif name_ in ["cay","salt_island"]:
					m.material_override=Landscape.rock_material()

static func create(world, server: bool) -> void:
	install_part(world,"station",STATION-Vector3.UP*.85,server,180)
	install_part(world,"pier",PIER-Vector3(28,.15,13),server,160)
	install_part(world,"cay",LANDSCAPE_OFFSET,server,650)
	install_part(world,"salt_island",LANDSCAPE_OFFSET,server,650)
	Military.create(world,server)
	var door := Door.new()
	door.name = "litoral_07_door"
	door.position = DOOR
	world.add_child(door)
	door.setup("Puerta de la comisaria",Vector3(2.2,2.5,.13),Color.DARK_SLATE_GRAY,-95,"",true)
	if not server:
		var leaf: Node3D = load(DIR+"door.glb").instantiate()
		door.add_child(leaf)
		for m in leaf.find_children("*","MeshInstance3D",true,false):
			m.visibility_range_end = 120
	var idx: int = world._register_wildlife_blocker(STATION,9)
	world.wildlife_blockers[idx].merge({"door":door,"door_name":str(door.name),"door_pos":DOOR,
		"door_center":STATION+Vector3(0,.15,4.4),"door_out_dir":Vector2.DOWN,
		"house_bounds":Rect2(STATION.x-7,STATION.z-4.5,14,9)},true)
	# Physical salt-water bed and a continuous apron from the old ground plane.
	var centre := BOUNDS.get_center()
	world._create_invisible_collision_box("EastSeabed",Vector3(centre.x,-6.4,centre.y),
		Vector3(BOUNDS.size.x,.4,BOUNDS.size.y),1|BED_LAYER)
	var bank := SurfaceTool.new()
	bank.begin(Mesh.PRIMITIVE_TRIANGLES)
	for section in [[492.0,.11,500.0,.56],[500.0,.56,512.0,-2.0],[512.0,-2.0,526.0,-6.0]]:
		var a := Vector3(section[0],section[1],BOUNDS.position.y)
		var b := Vector3(section[2],section[3],BOUNDS.position.y)
		var span := Vector3.BACK*BOUNDS.size.y
		for point in [a,b,a+span,a+span,b,b+span]:
			bank.set_normal(span.cross(b-a).normalized())
			bank.set_color(Color(0,0,clampf((.65-point.y)/.8,0,1),1))
			bank.add_vertex(point)
	var mi := MeshInstance3D.new()
	mi.mesh = bank.commit()
	world.add_child(mi)
	mi.create_trimesh_collision()
	mi.get_child(0).collision_layer |= BED_LAYER
	if server:
		mi.hide()
	else:
		mi.visibility_range_end = 180
		mi.material_override=Landscape.ground_material()
		world.add_child(Landscape.seabed(BOUNDS))
		var water:=Landscape.water(BOUNDS,Callable(EastCoastDepth,"depth"),MaterialFactory.make_river_water_material())
		world.add_child(water)
		Landscape.add_horizon(water,BOUNDS,Rect2(500,-8000,8000,16000))
		Landscape.add_fish(world,Landscape.fish_specs(LANDSCAPE_OFFSET,Callable(EastCoastDepth,"depth")))
	# Contain foot travel at the edge of the new seabed, not across the entrance.
	for wall in [[Vector3(BOUNDS.end.x,-6.4,centre.y),Vector3(.4,12,BOUNDS.size.y)],
			[Vector3(centre.x,-6.4,BOUNDS.position.y),Vector3(BOUNDS.size.x,12,.4)],
			[Vector3(centre.x,-6.4,BOUNDS.end.y),Vector3(BOUNDS.size.x,12,.4)]]:
		world._create_invisible_collision_box("SeaLimit",wall[0],wall[1])
	var boat = load("res://scripts/EastBoat.gd").new()
	boat.name = "EastLaunch"
	boat.boat_id = "east"
	boat.position = MOORING
	boat.rotation.y = PI/2
	world.east_rowboat = boat
	world.add_child(boat)
	_create_saltwater_actions(world)
	for def in [["litoral_07_sample",SAMPLE,"collectible",1.0,1,Vector3(4.25,1.22,-.65)],
			["litoral_07_shells",SHELLS,SHELL_TYPE,.07,4,Vector3(3.1,1.22,-.65)]]:
		world._create_pickup_item({"id":def[0],"name":def[1],"type":def[2],"weight":def[3],"qty":def[4],
			"pos":STATION+def[5],"floor_y":1.21,"paths":[item_model(def[1])],"scale":1.0,
			"rot":Vector3(0,90,90) if def[1]==SAMPLE else Vector3.ZERO})
		var visual = world.get_node_or_null("Pickup_"+def[0])
		if visual:
			for m in visual.find_children("*","MeshInstance3D",true,false):
				m.visibility_range_end = 20

# A pure sampler is available during generation, before physics has registered
# the imported collision shapes. It never marks the sea as drinking water.
class EastCoastDepth:
	static func depth(pos: Vector3) -> float:
		return maxf(0,WATER_Y-ground_height(pos))
	static func ground_height(pos: Vector3) -> float:
		var floor_y:=Landscape.height_at(pos,LANDSCAPE_OFFSET)
		if pos.x>=492 and pos.x<=500:
			floor_y=maxf(floor_y,lerpf(.11,.56,(pos.x-492)/8))
		elif pos.x>500 and pos.x<526:
			floor_y=maxf(floor_y,lerpf(.56,-2,(pos.x-500)/12) if pos.x<512 else lerpf(-2,-6,(pos.x-512)/14))
		return floor_y

static func append_forest(world, batches: Array, positions: Array) -> void:
	for spec: Dictionary in Landscape.trees():
		var t:=Landscape.tree_transform(spec,LANDSCAPE_OFFSET)
		var variant:=int(spec.variant)
		batches[variant].append(t)
		positions.append(t.origin)
		var tree_id:=absi(roundi(t.origin.x)*73856093 ^ roundi(t.origin.z)*19349663)
		world._register_tree_in_grid({"pos":t.origin,"id":tree_id,"visual_name":"Tree_%d"%tree_id,
			"active":false,"multimesh":true,"variant_idx":variant,"mm_transform":t})

static func _create_saltwater_actions(world) -> void:
	var points: Array=[]
	for z in range(355,897,6):
		points.append(Vector3(503.3,WATER_Y,z))
	for field: Dictionary in Landscape.data().fields:
		if str(field.name)=="Faro del Oeste":
			continue
		for i in field.heights.size():
			var h:=float(field.heights[i])
			if h<-.25 or h>.28:
				continue
			var p:=Vector3(field.x+(i%int(field.nx))*field.step,WATER_Y,
				field.z+floorf(float(i)/int(field.nx))*field.step)+LANDSCAPE_OFFSET
			var near:=false
			for other: Vector3 in points:
				if p.distance_squared_to(other)<5.5*5.5:
					near=true
					break
			if not near:
				points.append(p)
	for i in points.size():
		var action=world._create_world_action("coast_seawater_%d"%i,"drink_seawater","Agua del mar",
			points[i],Vector3(5,.5,5),Color(0,0,0,0),true,false)
		action.set_meta("water_reach",3.5)
		action.set_meta("drink_source","del mar")
