extends RefCounted
## Deterministic island compounds, using the mainland's original military assets.
const Landscape=preload("res://scripts/CoastLandscape.gd")
const Mouth=preload("res://scripts/RiverMouth.gd")
const Camp=preload("res://scripts/MilitaryCamp.gd")
const Supplies=preload("res://scripts/CoastSupplies.gd")
const OFFSET:=Vector3(510,0,684)
const PROPS:="res://assets/models/props/"

static func sites() -> Array:
	var result: Array=[]
	for site: Dictionary in Landscape.data().get("military",[]):
		var s:=site.duplicate()
		s["origin"]=Vector3(float(s.x),float(s.height),float(s.z))+OFFSET
		result.append(s)
	return result

# Supply depot inside the big cay's base yard (walls are an authored Blender
# mesh in the island GLB): two shelf rows of food and drink plus tools.
const DEPOT := {"pos": Vector3(786,4.2,700), "yaw": 0.0}
const TOOL_SPOTS := [
	["knife",DEPOT.pos+Vector3(2.95,.77,-1.75)],["axe",DEPOT.pos+Vector3(2.95,.77,-1.2)],
	["knife",Vector3(769,0,664)],["axe",Vector3(807,4.2,696)],
	["knife",Vector3(936,0,524)],["axe",Vector3(944,0,535)],
	["knife",Vector3(756,0,-292)],["axe",Vector3(765,0,-310)],
]

# Ground level of the existing flat apron, facing the eastern gate.
const HELIPAD := Vector3(820, 4.2, 690)
const HELIPAD_YAW := -PI / 2.0
const HELIPAD_CLEARANCE := Rect2(HELIPAD.x - 10.0, HELIPAD.z - 10.0, 20.0, 20.0)

static var _cover_clearances: Array[Rect2]=[]

static func ground_cover_clearances() -> Array[Rect2]:
	if not _cover_clearances.is_empty():
		return _cover_clearances
	for tent: Dictionary in tents():
		_cover_clearances.append(Rect2(Vector2(tent.pos.x-4.8,tent.pos.z-6.3),Vector2(9.6,12.6)))
	_cover_clearances.append(Rect2(Vector2(DEPOT.pos.x-4.1,DEPOT.pos.z-3.1),Vector2(8.2,6.2)))
	for site: Dictionary in sites():
		var large:=str(site.id)=="cay_base"
		# The baked wear fades beyond the wall. Keep the island grass and
		# the close-up detail off the approach as well as the gate itself.
		var center:=Vector2(site.origin.x,site.origin.z)
		if large:
			var lane:=Vector2(site.half_x+6,3.6)
			_cover_clearances.append(Rect2(center-lane,lane*2))
		else:
			_cover_clearances.append(Rect2(center-Vector2(3.6,0),Vector2(7.2,site.half_z+6)))
		for i in 2:
			var corner:=Vector2(-site.half_x+7 if i==0 else site.half_x-7,
				site.half_z-7 if i==0 or not large else -site.half_z+7)
			_cover_clearances.append(Rect2(Vector2(site.origin.x,site.origin.z)+corner-Vector2.ONE*3.6,Vector2.ONE*7.2))
		if large:
			_cover_clearances.append(HELIPAD_CLEARANCE)
	return _cover_clearances

static func loot_approach(id: String, pos: Vector3) -> Vector3:
	if id.begins_with("coast_lighthouse_loot_"):
		return preload("res://scripts/CoastLighthouse.gd").loot_approach(id, pos)
	# Reach shelves from the clear aisle instead of trying to stand on the
	# item's support. Ordinary ground pickups keep their existing target.
	if id.begins_with("coast_depot_loot_"):
		return Vector3(pos.x,DEPOT.pos.y+.02,DEPOT.pos.z+.9)
	if id in ["coast_tool_0","coast_tool_1"]:
		return DEPOT.pos+Vector3(2.0,.02,-1.48)
	return pos

static func tents() -> Array:
	var result: Array=[]
	for site: Dictionary in sites():
		var large:=str(site.id)=="cay_base"
		for i in site.get("tents",[]).size():
			var p: Array=site.tents[i]
			result.append({"id":str(site.id)+"_tent_%d"%i,"pos":site.origin+Vector3(p[0],p[1],p[2]),
				"yaw":float(p[3]),"large":large,"index":i})
	return result

static func inside_shelter(pos: Vector3) -> bool:
	var depot_local: Vector3=pos-DEPOT.pos
	if absf(depot_local.x)<3.5 and absf(depot_local.z)<2.45 and depot_local.y>=-.2 and depot_local.y<3.0:
		return true
	for tent: Dictionary in tents():
		var p: Vector3=(pos-tent.pos).rotated(Vector3.UP,-deg_to_rad(tent.yaw))
		if absf(p.x)<4.1 and absf(p.z)<5.6 and p.y>=-.2 and p.y<3.4:
			return true
	return false

static func create(world, server: bool) -> void:
	for site: Dictionary in sites():
		_perimeter(world,site,server)
		var large:=str(site.id)=="cay_base"
		for i in 2:
			var corner:=Vector3(-site.half_x+7 if i==0 else site.half_x-7,0,
				site.half_z-7 if i==0 or not large else -site.half_z+7)
			var p: Vector3=site.origin+corner
			var scale:=Vector3.ONE*.85
			var base:=p-Vector3.UP*(1.145*.85)
			var name_:="CoastTower_"+str(site.id)+"_%d"%i
			if not server:
				_visual(world,"military_watch_tower.glb",name_,base,scale,0,260)
				_visual(world,"watchtower_camo_net.glb",name_+"Net",base,scale,0,180)
				world._apply_camo_net_material(world.get_node_or_null(name_+"Net"))
			HighMountainZone._build_summit_watchtower_collision(world,base,scale,0.0)
			var blocker: int=world._register_wildlife_blocker(p,3.3)
			world.wildlife_blockers[blocker]["tent_open"]=true
		if large and not server:
			_helipad(world)
	for tent: Dictionary in tents():
		var name_:="CoastTent_"+str(tent.id)
		if not server:
			_visual(world,"tent/tent_military.glb",name_,tent.pos,Vector3.ONE*1.5,tent.yaw,220)
			var node: Node3D=world.get_node_or_null(name_)
			if node!=null:
				world._remove_collision_from_node(node)
				world._add_tent_interior_light(node,name_+"Light")
		world._create_tent_shell_colliders(tent.pos,tent.yaw,name_+"Walls",name_+"Roof")
		var idx: int=world._register_wildlife_blocker(tent.pos,4.5)
		world.wildlife_blockers[idx]["tent_open"]=true
		# Existing footsteps/roof queries use the same named groups as city tents.
		world.HOUSE_FOOTPRINTS.append({"origin":tent.pos,"w":9.0,"d":12.0})
	# The depot shed has an open front, so it registers like the open tents.
	var di: int=world._register_wildlife_blocker(DEPOT.pos,4.6)
	world.wildlife_blockers[di]["tent_open"]=true
	if not server:
		var lamp:=OmniLight3D.new()
		lamp.name="DepotInteriorLight"
		lamp.position=DEPOT.pos+Vector3(0,2.35,1.85)
		lamp.light_color=Color(1.0,.83,.64)
		lamp.light_energy=.8
		lamp.omni_range=7.0
		lamp.distance_fade_enabled=true
		lamp.distance_fade_begin=45
		lamp.distance_fade_length=20
		world.add_child(lamp)

static func _visual(world, file: String, name_: String, pos: Vector3, scale: Vector3, yaw: float, distance: float) -> void:
	if world._try_instance_external_scene([PROPS+file],name_,pos,scale,Vector3(0,yaw,0),false,0):
		var node: Node3D=world.get_node_or_null(name_)
		for mesh in node.find_children("*","MeshInstance3D",true,false):
			mesh.visibility_range_end=distance

static func _perimeter(world, site: Dictionary, server: bool) -> void:
	var large:=str(site.id)=="cay_base"
	var camp: Camp
	if not server:
		var half:=Vector2(site.half_x,site.half_z)
		var entry:=Vector2(-half.x-2,0) if large else Vector2(0,half.y+2)
		var end:=-entry if large else Vector2(0,1.5)
		camp=Camp.new(site.id,site.origin,0,Rect2(-half,half*2),entry,end)
		for rect in ground_cover_clearances():
			camp.reserve_world(rect)
		for rect in Supplies.clearances():
			camp.reserve_world(rect)
		for spot in TOOL_SPOTS:
			var p: Vector3=spot[1]
			camp.reserve_world(Rect2(Vector2(p.x,p.z)-Vector2.ONE*1.25,Vector2.ONE*2.5))
		for t in site.tents:
			var pos: Vector3=site.origin+Vector3(t[0],t[1],t[2])
			var porch:=pos+Vector3(0,0,7).rotated(Vector3.UP,deg_to_rad(t[3]))
			camp.tent(pos,t[3],not HELIPAD_CLEARANCE.grow(1).has_point(Vector2(porch.x,porch.z)))
		if large:
			var depot: Vector3=DEPOT.pos-site.origin
			camp.path(Vector2(depot.x,0),Vector2(depot.x,depot.z-2))
			var pump: Vector2=Supplies.PUMPS.cay-Vector2(site.origin.x,site.origin.z)
			camp.path(Vector2(pump.x,0),pump)
			camp.path(Vector2(-37,0),Vector2(-37,21))
			camp.path(Vector2(37,0),Vector2(37,-21))
		else:
			camp.path(Vector2(-15,10),Vector2(15,10))
	var index:=0
	for axis in 2:
		var half_length: float=site.half_x if axis==0 else site.half_z
		var half_cross: float=site.half_z if axis==0 else site.half_x
		var count:=ceili(half_length*2/3.9)
		var step:=half_length*2/count
		for side in [-1.0,1.0]:
			for i in count:
				var along: float=-half_length+(i+.5)*step
				# Large base: gates face both beaches. Small camp opens south.
				var gate: bool=axis==1 if large else axis==0 and side>0
				if gate and absf(along)<5.0:
					continue
				var pos: Vector3=site.origin+(Vector3(along,0,side*half_cross) if axis==0
					else Vector3(side*half_cross,0,along))
				var yaw:=0.0 if axis==0 else 90.0
				world._create_invisible_collision_box_rotated("CoastWall_"+str(site.id)+"_%d"%index,
					pos,Vector3(step+.12,1.9,1.42),yaw)
				world._register_wildlife_blocker(pos,(step+.12)*.5+.4)
				if camp!=null:
					var towards:=0
					if gate and absf(along)-step<5.0:
						towards=1 if (along<0)==(axis==0) else -1
					camp.wall(pos,yaw,towards,step)
				index+=1
	if camp!=null:
		camp.build(world)

static func _helipad(world) -> void:
	# The baked terrain supplies the flat collision plane on both peers. Keep
	# the concrete and its markings in one draw, flush with the walking surface.
	var pad := MeshInstance3D.new()
	pad.name = "CayoHelipad"
	var apron := PlaneMesh.new()
	# The nearest guy ropes of the two tents are pegged at ±6.85 m.
	apron.size = Vector2(13.5,13.5)
	pad.mesh = apron
	pad.position = HELIPAD + Vector3.UP * .015
	pad.rotation.y = HELIPAD_YAW
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pad.visibility_range_end = 640
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/coast_helipad.gdshader")
	mat.set_shader_parameter("concrete", load("res://assets/models/environment/east_coast/cay_concrete_floor_02_diff_4k.webp"))
	mat.set_shader_parameter("dirt", load("res://assets/textures/dirt_road/Ground038_1K-JPG_Color.jpg"))
	pad.material_override = mat
	world.add_child(pad)

static func spawn_loot(world, templates: Dictionary, beach_pool: Array, depot_pool: Array = [], tools: Dictionary = {}) -> void:
	for tent: Dictionary in tents():
		var weapons: Array=["m4","m4_mag","m4_mag","vest","food","backpack"] if int(tent.index)%2==0 \
			else ["rifle","mag","helmet","pants","food","jacket"]
		if tent.large and int(tent.index)>=2:
			weapons=["food","jacket","pants","backpack","helmet","headlamp"]
		for i in weapons.size():
			var local:=Vector3(-2.8+(i%3)*2.5,0,-3.5+floorf(float(i)/3)*6.0)
			var template: Dictionary=templates[weapons[i]]
			if weapons[i] in ["vest","helmet","backpack"]:
				template=template.duplicate()
				template.merge({"tint":Color(.18,.22,.13),"color":Color(.18,.22,.13),"camo":true},true)
			_put(world,"coast_"+str(tent.id)+"_loot_%d"%i,template,
				tent.pos+local.rotated(Vector3.UP,deg_to_rad(tent.yaw)))
		# Cada tienda guarda además el otro sistema de fusil y dos cargadores.
		# Los ids se añaden al final para no renumerar el botín existente.
		var extra_keys: Array=["rifle","mag","mag"] if int(tent.index)%2==0 else ["m4","m4_mag","m4_mag"]
		var extra_locals: Array=[Vector3(3.15,0,-1.7),Vector3(2.75,0,-.25),Vector3(2.75,0,.55)]
		for extra_i in extra_keys.size():
			_put(world,"coast_"+str(tent.id)+"_loot_%d"%(weapons.size()+extra_i),templates[extra_keys[extra_i]],
				tent.pos+extra_locals[extra_i].rotated(Vector3.UP,deg_to_rad(tent.yaw)))
	# Depot shelves: alternating canned food and full water bottles.
	for i in depot_pool.size():
		var rack:=floori(float(i%8)/2.0)
		var local:=Vector3(-2.7+rack*1.8+(-.22 if i%2==0 else .22),
			.60 if i<8 else 1.10,1.92)
		var supply: Dictionary=depot_pool[i].duplicate()
		# The bottles fit between the half-metre shelf levels.
		if str(supply.get("type",""))=="water":
			supply["scale"]=float(supply.get("scale",.42))*.60
		_put(world,"coast_depot_loot_%d"%i,supply,
			DEPOT.pos+local.rotated(Vector3.UP,deg_to_rad(float(DEPOT.yaw))),true)
	# Knives and axes across the camps, the depot and the northern island.
	var tool_spots: Array=[]
	if not tools.is_empty():
		for spec in TOOL_SPOTS:
			var p: Vector3=spec[1]
			if p.y<3.0:
				p.y=Landscape.height_at(p,OFFSET)
			tool_spots.append({"pos":p,"template":tools[str(spec[0])]})
	for i in tool_spots.size():
		var s: Dictionary=tool_spots[i]
		_put(world,"coast_tool_%d"%i,s.template,s.pos,i<2)
	# Stable source pool ordering and isolated RNG: existing inland loot is not rerolled.
	var rng:=RandomNumberGenerator.new()
	rng.seed=0xC0A57B34
	var positions: Array=[]
	for z in range(385,870,30):
		positions.append(Vector3(497+Landscape.shore_shift(z),0,z))
	for field: Dictionary in Landscape.data().fields:
		if field.name=="Faro del Oeste":
			continue
		for i in field.heights.size():
			var y:=float(field.heights[i])
			if y<.65 or y>1.25 or i%7!=0:
				continue
			var p:=Vector3(field.x+(i%int(field.nx))*field.step,y,field.z+floorf(float(i)/int(field.nx))*field.step)+OFFSET
			var crowded:=false
			for other: Vector3 in positions:
				if p.distance_squared_to(other)<14*14:
					crowded=true
					break
			if not crowded:
				positions.append(p)
	# Append northern loot so the original beach/island IDs remain stable.
	for z in range(-475,355,30):
		# Keep the numbered slot at the estuary, on the bank rather than
		# two metres underwater in the centre of the outlet.
		var bank_z := Mouth.Z + Mouth.BANK_WIDTH if absf(z-Mouth.Z) < Mouth.BANK_WIDTH else float(z)
		positions.append(Vector3(497+Landscape.shore_shift(bank_z),0,bank_z))
	for i in positions.size():
		var p: Vector3=positions[i]
		p.y=world._get_ground_height(p)
		_put(world,"coast_beach_loot_%d"%i,beach_pool[rng.randi_range(0,beach_pool.size()-1)],p)

static func _put(world, id: String, template: Dictionary, pos: Vector3, fixed_floor:=false) -> void:
	var item:=template.duplicate(true)
	item["id"]=id
	item["pos"]=pos+Vector3.UP*.06
	item["floor_y"]=pos.y+.06
	if fixed_floor:
		item["fixed_floor"]=true
	world._create_pickup_item(item)
