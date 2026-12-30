extends RefCounted
## Refuge and hand-placed resources of the first northern valley. Collision
## exists on the HP as well; scanned art is client-only.

const North = preload("res://scripts/NorthTerrain.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const High = Pass.High
const Sites = High.Sites
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const Optics = preload("res://scripts/FieldOptics.gd")
const MINE_KIT = preload("res://assets/models/environment/la_veta_layout.tres")
const VEIN_PREFIX := "north_mine_vein_"
const PILE_PREFIX := "north_mine_pile_"
const HUT := "res://assets/external/realistic/root_glb/hiking_hut_-_scan.glb"
const HUT_POS := Vector3(-526.0,0.0,-1238.0)
const HUT_YAW := 118.0
# Surveyed shoulders: valley, refuge, pass, Lince, coast and high lodges.
const STARTS := [
	Vector3(-134,6,-754), Vector3(-311,30,-971), Vector3(-507,50,-1234),
	Vector3(-1377,70,-963), Vector3(-2192,76,-1010), Vector3(-2410,93,-1021),
	Vector3(-3035,83,-998), Vector3(-3674,66,-689), Vector3(499,43,-796),
	Vector3(-1254,112,-1886), Vector3(-3059,105,-2023), Vector3(-4737,94,-1963),
	Vector3(-5482,108,-2198),
]

static func refuge_center() -> Vector3:
	return Vector3(North.REFUGE.x,0,North.REFUGE.y)


static func inside_refuge(p: Vector3, ground_y: float) -> bool:
	return inside_hut((p-HUT_POS).rotated(Vector3.UP,-deg_to_rad(HUT_YAW)),p.y-ground_y)

static func inside_hut(local: Vector3, height: float) -> bool:
	if height < -.35 or height > 4.9:
		return false
	if local.x < -2.15 or local.x > 1.0:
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
		# The gate and the coastal climb are hundreds of metres from a stream.
		for key: String in ["lince_gate","coast_climb"]:
			var p := Vector3(-2408,0,-1032) if key == "lince_gate" else Vector3(500,0,-785)
			p.y = world._get_ground_height(p)
			Supplies.hand_pump(world,server,key,p,"north_pump_")
			p.x += 1.8
			p.y = world._get_ground_height(p)
			Sites.provisions(world,key,p)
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
	var first: int = world.wildlife_blockers.size()
	var station := Sites.structure(world,"Observatory",High.OBSERVATORY)
	for i in 16:
		var yaw := i*PI/8
		var wall := Vector3(0,2.9,-8).rotated(Vector3.UP,yaw)
		if i == 0:
			Sites.solid(station,wall+Vector3.UP*1.6,Vector3(3.25,2.6,.35))
		else:
			Sites.solid(station,wall,Vector3(3.25,5.8,.35),yaw)
	Sites.solid(station,Vector3(-1.313,.964,5.873),Vector3(1.733,1.89,1.05))
	Sites.solid(station,Vector3(.871,.566,5.873),Vector3(2.61,1.107,1.036))
	Heritage.add_fittings(station,"sierra","Telescope")
	for spec in [[5.76,.93,8.4],[6.69,3.5,6.82],[10.19,2.7,4.67],[12.89,8.15,.84]]:
		var roof := CylinderShape3D.new()
		roof.radius = spec[2]
		roof.height = spec[1]
		var collider := CollisionShape3D.new()
		collider.position.y = spec[0]+spec[1]*.5
		collider.shape = roof
		station.add_child(collider)
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.building("Observatory",station.transform,Vector3(17,22,17),10,"Ermita",
			[station],range(first,world.wildlife_blockers.size()))
	Sites.provisions(world,"observatory",High.OBSERVATORY+Vector3(-3,0,1))
	Optics.place(world,"observatory",station.to_global(Vector3(1.325,1.12,5.684)),.11)
	Supplies.hand_pump(world,server,"observatory",High.STATION_PUMP,"north_pump_")
	if not server:
		Sites.Art.place(station,"WeatherStation",Vector3.ZERO,0,1900)
		Heritage.place(station,"sierra","Drum",Vector3.ZERO,245)
		Heritage.place(station,"sierra","Telescope",Vector3.ZERO,105)
		station.add_child(Optics.Telescope.new(Vector3(2.51,1.91,1.48),-1.54,station.global_position+Vector3.UP*12.66))
		Camp.add_helipad(world,"ObservatoryPad",High.LANDING,0)

static func is_mine_stock(id: String) -> bool:
	return id == "north_mine_stone" or id.begins_with(PILE_PREFIX)

static func _mining_route(world, server: bool) -> void:
	var rock: StaticBody3D = world.get_node("NorthMine")
	for drive: Array in Pass.DRIVES:
		for frame in Pass.sets(drive):
			_mine_part(rock,server,"PitSet",frame)
	for p: Vector3 in Pass.BENCHES:
		_mine_part(rock,server,"PitChest",Transform3D(Basis.IDENTITY,p))
	for siding: Array in Pass.SIDINGS:
		_mine_part(rock,server,"OreTub",Transform3D(Basis.looking_at(siding[2]),siding[1]))
	# Keep the clear line of the tracks through each junction. Machinery
	# occupies sidings, not the walking line or the mouth of a side drive.
	for part in [
		["PitHead",Pass.HEADFRAME,0.0],
		["VentStation",Vector3(32.4,0,3.6),-.24],
		["PitScree",Vector3(16.3,0,2.7),.12],
		["PitScree",Vector3(-24,0,2.5),.19],
		["PitWinch",Pass.LEVELS[0]+Vector3(0,0,-5.1),0.0],
		["VentStation",Pass.FACES[0]+Vector3(4.2,0,.85),-1.816],
		["OreChute",Pass.LEVELS[1]+Vector3(-2.55,0,4.5),PI],
		["PitWinch",Pass.FACES[1]+Vector3(-3.55,0,-2.0),1.04],
		["PitScree",Pass.FACES[1]+Vector3(1.4,0,-3.95),-.29],
		["VentStation",Pass.LEVELS[2]+Vector3(5,0,0),-PI*.5],
		["PitScree",Pass.LEVELS[2]+Vector3(3.5,0,-4.9),-.59],
		["PitWinch",Pass.FACES[2]+Vector3(2.4,0,-3.25),-.7],
		["PitScree",Pass.FACES[2]+Vector3(-2.8,0,-2.95),.71],
		["OreChute",Pass.FACES[3]+Vector3(0,0,-3.48),0.0],
		["PitScree",Pass.FACES[3]+Vector3(3.46,0,-2.85),-.83],
	]:
		_mine_part(rock,server,part[0],Transform3D(Basis(Vector3.UP,part[2]),part[1]))
	for i in Pass.FACES.size():
		var id := VEIN_PREFIX+str(i+1)
		if world.is_action_depleted(id):
			continue
		var frame := rock.global_transform*Pass.vein_frame(i)
		var vein: WorldAction = world._create_world_action(id,"mine_vein","Veta de piedra",
			frame.origin,Vector3(1.96,2.04,.54),Color.TRANSPARENT,false,false)
		vein.global_basis = frame.basis
		vein.collision_layer = 3
		if not server:
			vein._mesh_instance = Sites.Art.place(vein,"PitVein",Vector3.ZERO,0,88)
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
		["lamp",GameConst.HEADLAMP_ITEM_NAME,"clothing",.22,0.0,Pass.BENCHES[0]+Vector3.LEFT*.72],
		["helmet","Casco militar","clothing",.9,.05,Pass.BENCHES[0]+Vector3.RIGHT*.72],
		["boots","Botas de montaña","clothing",.9,.16,Pass.BENCHES[1]+Vector3.LEFT*.83],
		["pick","Pico","tool_pickaxe",1.35,0.0,Pass.BENCHES[1]+Vector3.RIGHT*.63],
		["ration","Lata de comida","food",.35,32.0,Pass.BENCHES[2]+Vector3.LEFT*.65],
		["bottle","Botella de plastico","misc",.1,0.0,Pass.BENCHES[2]+Vector3.RIGHT*.65],
		["stone","Piedra","resource",.45,0.0,Pass.FACES[3]+Vector3(0,0,1.85)],
	]:
		var pos: Vector3 = Pass.MINE+item[5]
		var surface: float = world._get_ground_height(pos)+(.008 if item[0]=="stone" else .994)
		pos.y = surface+.05
		var flat: bool = item[0] in ["boots","pick"]
		var paths: Array = world._get_drop_model_paths(item[1],item[2])
		var scale: float = world._get_drop_scale(item[1],item[2])
		world._create_pickup_item({"id":"north_mine_"+item[0],"name":item[1],"type":item[2],"weight":item[3],
			"qty":4 if item[0]=="stone" else 1,"use":item[4],"paths":paths,"scale":scale,
			"fixed_floor":true,"floor_y":surface,
			"rot":Vector3(90 if flat else 0,82 if item[0]=="pick" else 24,0),"pos":pos,"color":Color.TRANSPARENT})

static func _mine_part(rock: StaticBody3D, server: bool, model: String, frame: Transform3D) -> void:
	for box: Array in MINE_KIT.get_meta("solids")[model]:
		Sites.box_shape(rock,frame*box[1],box[2],(frame.basis*Basis.from_euler(box[3])).get_euler())
	if frame.origin.z>1:
		var world := rock.get_parent()
		if model=="PitChest":
			for x in [-1,0,1]:
				world._register_wildlife_blocker(rock.to_global(frame*Vector3(x,0,0)),.62)
		else:
			var radius := 4.1 if model=="PitHead" else (1.34 if model=="OreTub" else 1.85)
			world._register_wildlife_blocker(rock.to_global(frame.origin),radius)
	if not server:
		var part := Sites.Art.place(rock,model,frame.origin,0,980 if model=="PitHead" else 155)
		part.basis = frame.basis

static func _rotated(pos: Vector3, local: Vector3, yaw: float) -> Vector3:
	return pos + Vector3(local.x,0,local.z).rotated(Vector3.UP,deg_to_rad(yaw)) + Vector3.UP*local.y


static func _sloped_roof_shell(world, body_name: String, pos: Vector3, yaw: float) -> void:
	# A capsule cannot lean with the scanned A-frame. Two zero-thickness sloped
	# shells keep the survivor inside the real triangular roof instead of using
	# vertical invisible walls that either clip the scan or waste its interior.
	var x0 := -2.2
	var x1 := 1.15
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
	Heritage.place(marker,"senderos","LookoutPost" if specs.size()==1 else "Fingerpost",Vector3.ZERO,190)
	for spec in specs:
		var front := str(spec[0]).replace("<","←").replace(">","→")
		# Both faces point at the same turn, not the same side of the screen.
		var rear := front.replace("→","←") if "→" in front else front.replace("←","→")
		for side in [1,-1]:
			var text := Label3D.new()
			text.text = front if side==1 else rear
			text.font_size = 52
			var width := ThemeDB.fallback_font.get_string_size(text.text,HORIZONTAL_ALIGNMENT_LEFT,-1,text.font_size).x
			text.pixel_size = minf(.0041,1.44/width)
			text.double_sided = false
			text.modulate = Color(.93,.86,.68)
			text.outline_size = 2
			text.outline_modulate = Color(.055,.035,.018)
			text.position = Vector3(0,spec[1],side*.155)
			text.rotation.y = PI if side<0 else 0.0
			text.visibility_range_end = 85
			marker.add_child(text)

static func hut_shell(world, label: String, pos: Vector3, yaw: float, radius: float) -> void:
	var first: int = world.get_child_count()
	# Both lakes use the same scan. The opening faces local -X and the
	# interior ends at the timber back wall, not the outer roof overhang.
	_box(world,label+"BackGable",pos,Vector3(1.13,0,0),Vector3(.2,3,3.8),yaw)
	_sloped_roof_shell(world,label+"RoofShell",pos,yaw)
	_box(world,label+"DoorLeft",pos,Vector3(-2.0,0,-1.57),Vector3(.24,2.8,1.05),yaw)
	_box(world,label+"DoorRight",pos,Vector3(-2.0,0,1.57),Vector3(.24,2.8,1.05),yaw)
	_box(world,label+"Roof",pos,Vector3(-.5,2.84,0),Vector3(3.45,.18,2.24),yaw)
	var idx: int = world._register_wildlife_blocker(pos,radius)
	world.wildlife_blockers[idx].tent_open = true
	world._hut_portals.append({"id":label,"pos":_rotated(pos,Vector3.LEFT*.5,yaw),
		"yaw":deg_to_rad(yaw-90),"half_w":1.95,"half_d":1.58,"gap_half":.95})
	if is_instance_valid(world.get("war_damage")):
		var pose := Transform3D(Basis(Vector3.UP,deg_to_rad(yaw)),_rotated(pos,Vector3.LEFT*.5,yaw))
		world.war_damage.building(label,pose,Vector3(4.1,4,4.5),4,"Olmo",world.war_damage.parts_since(world,first),[idx])

static func hut_chart(world, pos: Vector3, yaw: float, id: String) -> void:
	# The planks above the horizontal brace are recessed by the frame depth.
	var first: int = world.get_child_count()
	world.refuge_map.hang(world,_rotated(pos,Vector3(1.023,1.83,0),yaw),deg_to_rad(yaw-90),1.1)
	if is_instance_valid(world.get("war_damage")):
		for part in world.war_damage.parts_since(world,first):
			world.war_damage.attach(id,part)

static func _install_hut(world, server: bool) -> void:
	var pos := HUT_POS
	pos.y = world._get_ground_height(pos)
	hut_shell(world,"NorthRefuge",pos,HUT_YAW,4.6)
	if server:
		return
	hut_chart(world,pos,HUT_YAW,"NorthRefuge")
	# The ground apron of the scan sits 21 cm below its planked floor.
	if world._try_instance_external_scene([HUT],"NorthRefugeHut",pos-Vector3.UP*.21,Vector3.ONE*1.5,Vector3(0,HUT_YAW,0),true,0.0):
		var hut: Node = world.get_node_or_null("NorthRefugeHut")
		if hut is Node3D:
			world._disable_emission_recursive(hut)
			world._remove_collision_from_node(hut)
			world._generate_lods_for_node(hut)
			if is_instance_valid(world.get("war_damage")):
				world.war_damage.attach("NorthRefuge",hut)

static func _supplies(world) -> void:
	var pos := HUT_POS
	pos.y = world._get_ground_height(pos)
	var items := [
		{"id":"north_refuge_axe","name":"Hacha","type":"tool_axe","weight":1.2,"qty":1,"use":0.0,
			"paths":["res://assets/models/props/simple_axe.glb"],"scale":1.2,"rot":Vector3(0,45,0),
			"pos":_rotated(pos,Vector3(.14,.03,.62),HUT_YAW),"color":Color(.10,.095,.07)},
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
			"paths":[GameConst.LOG_MODEL],"scale":.65,"rot":Vector3(0,95+i*30,0),
			"pos":log_pos,"color":Color(.25,.15,.06)})
