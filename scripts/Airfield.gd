extends RefCounted
## Fixed airport furnishings. The solids are exported beside the Blender
## meshes so the server never has to load a model or a presentation shader.
const Sites = preload("res://scripts/FrontierSites.gd")
const Lights = preload("res://scripts/MarineLights.gd")
const Lang = preload("res://scripts/GameLang.gd")
const KIT = preload("res://assets/models/environment/airfields_layout.tres")
const LEVEL := 15.2
const FREIGHT := Vector3(-123,0,92)
const STOCK := [
	["m4","m4_mag","vest","rifle","mag","helmet"],
	["backpack","headlamp","camonet","food","water","medical"],
]

static func in_tents(p: Vector3, sites: Array) -> bool:
	for site: Vector3 in sites:
		var q := p-site
		if absf(q.x)<4.47 and absf(q.z)<5.94 and q.y>=-.25 and q.y<4.61-.38*absf(q.x):
			return true
	return false

static func supplies(world, server: bool, sites: Array, lince: bool) -> void:
	for i in sites.size():
		var first: int = world.wildlife_blockers.size()
		var root := _part(world,server,"FieldSupply",sites[i],0.0 if lince else PI)
		root.name = ("Lince" if lince else "Vega")+"Supply"+str(i)
		if is_instance_valid(world.get("war_damage")):
			world.war_damage.building(str(root.name),root.transform,Vector3(9,5,12),5,"Olmo",
				[root],range(first,world.wildlife_blockers.size()))
		if server:
			continue
		world.refuge_map.hang(root,Vector3(0,1.69,-5.927),0,1.48,false)
		var title := Lang.t("ARMERIA","ARMOURY") if i == 0 else Lang.t("INTENDENCIA","SUPPLIES")
		Sites.lettering(root,title,Vector3(0,4.02,6.275),.376,0)
		for side in [-1,1]:
			Sites.lettering(root,("L" if lince else "V")+"0"+str(i+1),Vector3(side*3.34,2.13,6.153),.53,0)
		world._add_tent_interior_light(root,"SupplyLight")
		var light: OmniLight3D = root.get_node("SupplyLight")
		light.position.y = 3.1
		light.light_energy = 2.45
		light.distance_fade_enabled = true
		light.distance_fade_begin = 58
		light.distance_fade_length = 25

static func stock(world, sites: Array, lince: bool, templates: Dictionary) -> void:
	for i in sites.size():
		var prefix := "airfield_%s_%s_loot_" % ["lince" if lince else "vega","arms" if i==0 else "kit"]
		for slot in STOCK[i].size():
			var key: String = STOCK[i][slot]
			var item: Dictionary = templates[key].duplicate()
			var offset := Vector3(-2.52 if slot<3 else 2.52,0,-3.32+2.48*(slot%3))
			var p: Vector3 = sites[i]+(offset if lince else -offset)
			item.merge({"id":prefix+key,"pos":p+Vector3.UP*.97,"fixed_floor":true,"floor_y":p.y+.911},true)
			if key in ["m4","rifle","mag","m4_mag"]:
				# Both imported rifles are long along Z. Rest on the side, not the sights.
				item.merge({"flat":false,"rot":Vector3(0,-14 if slot<3 else 14,90)},true)
			if key in ["vest","helmet","backpack"]:
				item.merge({"color":Color(.18,.22,.13),"camo":true},true)
			world._create_pickup_item(item)

static func in_tower(q: Vector3) -> bool:
	if q.y < -.25 or q.y > 19.08:
		return false
	if q.y >= LEVEL-.18:
		return absf(q.x)<6.32 and absf(q.z)<6.32
	return absf(q.x)<3.53 and absf(q.z)<4.42

static func _fit(root: StaticBody3D, model: String, server: bool, distance: float,
		floor_body: StaticBody3D = null) -> void:
	var mullions: StaticBody3D
	if model=="ControlHouse" and is_instance_valid(root.get_parent().get("war_damage")):
		mullions = StaticBody3D.new()
		mullions.name = "Mullions"
		mullions.collision_mask = 0
		mullions.add_to_group("airfield_tower")
		root.add_child(mullions)
	for box: Array in KIT.get_meta("solids")[model]:
		var angles: Vector3 = box[3]
		if mullions and not is_zero_approx(angles.x):
			# A rectangular cut in the sloping windshield would also cut
			# the diverging posts. Match the nine beams in create_airfields.
			var frame := Basis.from_euler(angles)
			for j in range(-4,5):
				var rise := Vector2(j*.155,3.04)
				var tilt := Basis(Vector3.FORWARD,atan2(rise.x,rise.y))
				Sites.box_shape(mullions,box[1]+frame.x*(j*1.6445),
					Vector3(.104,rise.length(),.104),(frame*tilt).get_euler())
		elif box[0] == "wall":
			Sites.solid(root,box[1],box[2],angles.y,angles.z,angles.x)
		else:
			# Keep landings and ramps out of the prop exclusion list. A drop
			# from the gallery must hit this level, not the ground outside.
			var size: Vector3 = box[2]
			if box[0] == "deck":
				# Overlap each ramp by 5 mm. Flush box edges can round apart
				# in world space and a floor ray then hits the flight below.
				size.z += .01
			Sites.box_shape(floor_body,box[1],size,angles)
	if not server:
		Sites.Art.place(root,model,Vector3.ZERO,0,distance)

static func _part(world, server: bool, model: String, at: Vector3, yaw := 0.0, distance := 615.0) -> StaticBody3D:
	var root := Sites.structure(world,model,at)
	root.rotation.y = yaw
	_fit(root,model,server,distance)
	return root

static func _night(root: Node3D, clock: DayNightCycle) -> Node3D:
	var rig := Lights.new()
	root.add_child(rig)
	if clock != null:
		clock.time_changed.connect(rig._refresh.bind(clock))
		rig._refresh(clock)
	return rig

static func _control_route(root: StaticBody3D) -> Dictionary:
	# Follow the top edges of the exported ramps. Turning at an edge rather
	# than the middle of the landing would cut across the central wall.
	var points := [Vector3(0,0,-8),Vector3(0,0,-3.05)]
	for box: Array in KIT.get_meta("solids").Switchback:
		if box[0] != "step":
			continue
		var basis := Basis.from_euler(box[3])
		var middle: Vector3 = box[1]+basis.y*box[2].y*.5
		var rise := basis.z*signf(basis.z.y)*float(box[2].z)*.5
		var landing := Vector3.BACK*signf(rise.z)*1.2
		points.append_array([middle-rise-landing,middle-rise,middle+rise,middle+rise+landing])
	points.append(Vector3(0,LEVEL,-3.3))
	for i in points.size():
		points[i] = root.to_global(points[i])
	var entry := AABB(root.to_global(Vector3(-1,-.3,-7.8)),Vector3.ZERO).expand(root.to_global(Vector3(1,.3,-4)))
	return {"id":str(root.name),"center":root.global_position,"points":points,"entry":entry}

static func control(world, server: bool, at: Vector3, lince: bool) -> void:
	var first: int = world.wildlife_blockers.size()
	var root := Sites.structure(world,"LinceControl" if lince else "VegaControl",at)
	root.rotation.y = 0.0 if lince else PI
	root.add_to_group("airfield_tower")
	world._control_towers.append(_control_route(root))
	var floors := StaticBody3D.new()
	floors.name = "Floors"
	floors.collision_mask = 0
	floors.add_to_group("airfield_tower")
	floors.add_to_group("stair_surface")
	root.add_child(floors)
	_fit(root,"ControlHouse",server,1700,floors)
	_fit(root,"Switchback",server,240,floors)
	var windows := WindowGlass.install(world,root,str(root.name),"ControlHouse",root.get_node_or_null("ControlHouse"))
	if windows:
		windows.add_to_group("airfield_tower")
	var parts := [root]
	for spec in [[Vector3(0,LEVEL,-5.34),0.0],[Vector3(-5.36,LEVEL,.14),PI*.5]]:
		var desk := _part(world,server,"ApproachConsole",root.to_global(spec[0]),root.rotation.y+spec[1],165)
		desk.add_to_group("airfield_tower")
		parts.append(desk)
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.building(str(root.name),root.transform,Vector3(13.6,28,13.6),9,"Horno",
			parts,range(first,world.wildlife_blockers.size()))
	if server:
		return
	var code := "LINCE" if lince else "LA VEGA"
	Sites.lettering(root,code+"   /   TWR",Vector3(0,3.88,-4.76),.38,PI)
	for side in [-1,1]:
		Sites.lettering(root,code,Vector3(0,15.68,6.46*side),.68,PI if side<0 else 0.)
		Sites.lettering(root,code,Vector3(6.46*side,15.68,0),.68,side*PI*.5)
	for i in 4:
		Sites.lettering(root,"%02d   >" % (i+1),Vector3(-3.34,1.64+3.8*i,-2.79),.43,PI*.5)
	var sweep := Sites.Art.place(root,"AirRadar",Vector3.UP*22.38,0,1100)
	sweep.create_tween().set_loops().tween_property(sweep,"rotation:y",TAU,5.4).as_relative()
	var lamps := _night(root,world.day_cycle)
	for s in [-1,1]:
		lamps.add_child(Lights.halo(Vector3(s*5.6,27.48,5.42),Lights.PORT,.23))
		lamps.add_child(Lights.flood(Vector3(0,18.86,s*3.71),Vector3(0,LEVEL,s*4.85),7,2.0))
	for i in 4:
		var light := Vector3(0,3.42+3.8*i,-2.68)
		lamps.add_child(Lights.flood(light,light+Vector3(0,-2,2),5.2,2.7))
	lamps.add_child(Lights.flood(Vector3(0,3.09,-5.32),Vector3(0,.6,-6),7,3.2))

static func _flood(world, server: bool, at: Vector3, yaw: float) -> void:
	var rig := _part(world,server,"ApronFlood",at,yaw,940)
	if not server:
		# Keep the whole apron lit on final approach, not just the nearest mast.
		var beam := Lights.flood(Vector3(0,13.65,-.57),Vector3(0,0,-12),38,6.5)
		beam.distance_fade_begin = 245
		beam.distance_fade_length = 110
		_night(rig,world.day_cycle).add_child(beam)

static func lince_yard(world, server: bool, origin: Vector3) -> void:
	_part(world,server,"WindCone",origin+Vector3(-82,0,-51))
	_part(world,server,"AirFreight",origin+Vector3(80,0,-14),PI*.5,235)
	for p in [Vector3(-30,0,-43),Vector3(-7,0,-49),Vector3(16,0,-51),Vector3(79,0,23)]:
		_part(world,server,"AirFreight",origin+p,.17,235)
	for x in [-18,18]:
		_flood(world,server,origin+Vector3(x,0,29),0)
	for x in [-81,82]:
		_flood(world,server,origin+Vector3(x,0,-26),signf(x)*2.4)

static func vega_yard(world, server: bool, field: Vector3, terminal: StaticBody3D) -> void:
	_fit(terminal,"VegaGates",server,1200)
	# Keep the stand and the two taxiway bends free of static bodies.
	for p in [Vector3(-144,0,75),Vector3(-156,0,47),Vector3(-127,0,52),Vector3(127,0,45),Vector3(154,0,61)]:
		_part(world,server,"AirFreight",field+p,-.12,230)
	var lobby := _night(terminal,world.day_cycle) if not server else null
	for s in [-1,1]:
		_part(world,server,"WindCone",field+Vector3(s*243,0,109),s*.65,900)
		_flood(world,server,terminal.position+Vector3(s*32,0,-21),-s*.52)
		_flood(world,server,terminal.position+Vector3(s*32,0,22),PI+s*.52)
		if not server:
			Sites.lettering(terminal,"L A    V E G A",Vector3(0,11,15.66*s),1.63,PI if s<0 else 0.)
			lobby.add_child(Lights.flood(Vector3(0,4.42,s*15),Vector3(0,0,s*17),13,4.1))
			for x in [-15,15]:
				lobby.add_child(Lights.flood(Vector3(x,7.51,s*6),Vector3(x,.2,s*5),16,3.2))
			for side in [-1,1]:
				var text := "01   /   CHECK-IN" if side*s < 0 else Lang.t("02   /   EMBARQUE","02   /   BOARDING")
				Sites.lettering(terminal,text,Vector3(side*17,7.24,s*12.4),.64,PI if s<0 else 0.)
	for x in [-217,-115,101,208]:
		_flood(world,server,field+Vector3(x,0,-37),PI)

## Flush approach, edge and turn-off lighting in one draw. No second runway
## surface, per-lamp shadows, or physics objects across the landing line.
static func runway_lights(world, runway: Vector3, strip: Vector2, pad: Vector3) -> void:
	var points := {}
	for s in [-1,1]:
		for x in range(-int(strip.x),int(strip.x)+1,30):
			points[Vector3(x,.18,s*(strip.y+.42))] = Color("ffdf96") if abs(x)>strip.x-240 else Color("fcf7df")
		for z in range(-18,19,3):
			points[Vector3(s*strip.x,.16,z)] = Color("40ff90")
			points[Vector3(s*(strip.x+4),.16,z)] = Color("ff3621")
		for z in range(-90,-23,12):
			for edge in [-9,9]:
				points[Vector3(s*204+edge,.2,z)] = Color("429fff")
	for x in range(-570,571,30):
		points[Vector3(x,.14,0)] = Color("fcf7df")
	beacons(world,"VegaBeacons",runway,[pad],points)

static func beacons(world, label: String, origin: Vector3, pads: Array, points := {}) -> void:
	# At flight distances the green lenses in coast_helipad are subpixel.
	# Put the approach halos directly over those twelve flush lights.
	for pad: Vector3 in pads:
		for side in [-1,1]:
			for offset in [-2.32,0.,2.32]:
				points[pad-origin+Vector3(6.1*side,.1,offset)] = Color("40ff90")
				points[pad-origin+Vector3(offset,.1,6.1*side)] = Color("40ff90")
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	mm.mesh = QuadMesh.new()
	mm.instance_count = points.size()
	var i := 0
	for p: Vector3 in points:
		mm.set_instance_transform(i,Transform3D(Basis.IDENTITY,p))
		mm.set_instance_color(i,points[p])
		i += 1
	var lens := MultiMeshInstance3D.new()
	lens.name = label
	lens.position = origin
	lens.multimesh = mm
	lens.extra_cull_margin = 18
	lens.visibility_range_end = 1650
	lens.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/runway_lamp.gdshader")
	lens.material_override = mat
	_night(world,world.day_cycle).add_child(lens)
