extends RefCounted
## Deterministic island compounds, using the mainland's original military assets.
const Landscape=preload("res://scripts/CoastLandscape.gd")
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
			_helipad(world,site.origin+Vector3(20,.025,0))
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

static func _visual(world, file: String, name_: String, pos: Vector3, scale: Vector3, yaw: float, distance: float) -> void:
	if world._try_instance_external_scene([PROPS+file],name_,pos,scale,Vector3(0,yaw,0),false,0):
		var node: Node3D=world.get_node_or_null(name_)
		for mesh in node.find_children("*","MeshInstance3D",true,false):
			mesh.visibility_range_end=distance

static func _perimeter(world, site: Dictionary, server: bool) -> void:
	var segments: Array=[]
	for axis in 2:
		var half_length: float=site.half_x if axis==0 else site.half_z
		var half_cross: float=site.half_z if axis==0 else site.half_x
		var count:=ceili(half_length*2/3.9)
		var step:=half_length*2/count
		for side in [-1.0,1.0]:
			for i in count:
				var along: float=-half_length+(i+.5)*step
				# Large base: gates face both beaches. Small camp opens south.
				var gate: bool=axis==1 if str(site.id)=="cay_base" else axis==0 and side>0
				if gate and absf(along)<5.0:
					continue
				segments.append({"p":site.origin+(Vector3(along,0,side*half_cross) if axis==0
					else Vector3(side*half_cross,0,along)),"yaw":0.0 if axis==0 else 90.0,"length":step+.12})
	var mesh_batches: Dictionary={}
	var model: Node3D=null
	if not server:
		model=load(PROPS+"concrete_barricade.glb").instantiate()
	for i in segments.size():
		var s: Dictionary=segments[i]
		world._create_invisible_collision_box_rotated("CoastWall_"+str(site.id)+"_%d"%i,
			s.p,Vector3(s.length,1.9,1.42),s.yaw)
		world._register_wildlife_blocker(s.p,float(s.length)*.5+.4)
		if model!=null:
			var placement:=Transform3D(Basis(Vector3.UP,deg_to_rad(s.yaw)).scaled(Vector3.ONE*2.2),s.p)
			for mi: MeshInstance3D in model.find_children("*","MeshInstance3D",true,false):
				var relative:=Transform3D.IDENTITY
				var cursor: Node3D=mi
				while cursor!=model:
					relative=cursor.transform*relative
					cursor=cursor.get_parent()
				if not mesh_batches.has(mi.mesh):
					mesh_batches[mi.mesh]=[]
				mesh_batches[mi.mesh].append(placement*relative)
	if model!=null:
		model.free()
	for mesh: Mesh in mesh_batches:
		var mm:=MultiMesh.new()
		mm.transform_format=MultiMesh.TRANSFORM_3D
		mm.mesh=mesh
		mm.instance_count=mesh_batches[mesh].size()
		for i in mm.instance_count:
			mm.set_instance_transform(i,mesh_batches[mesh][i])
		var instance:=MultiMeshInstance3D.new()
		instance.name="CoastWalls_"+str(site.id)
		instance.multimesh=mm
		instance.visibility_range_end=300
		world.add_child(instance)

static func _helipad(world, pos: Vector3) -> void:
	var mark: Node3D=load("res://assets/models/environment/east_coast/helipad.glb").instantiate()
	mark.position=pos
	world.add_child(mark)
	for mesh in mark.find_children("*","MeshInstance3D",true,false):
		mesh.visibility_range_end=160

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
	# Depot shelves: alternating canned food and full water bottles.
	for i in depot_pool.size():
		var local:=Vector3(-2.4+float(i%5)*1.2,0,-1.4+floorf(float(i)/5)*2.4)
		_put(world,"coast_depot_loot_%d"%i,depot_pool[i],
			DEPOT.pos+local.rotated(Vector3.UP,deg_to_rad(float(DEPOT.yaw))))
	# Knives and axes across the camps, the depot and the northern island.
	var tool_spots: Array=[]
	if not tools.is_empty():
		for spec in [["knife",Vector3(784.6,4.2,697.8)],["axe",Vector3(787.4,4.2,702.6)],
				["knife",Vector3(769,0,662)],["axe",Vector3(807,4.2,696)],
				["knife",Vector3(936,0,524)],["axe",Vector3(944,0,535)],
				["knife",Vector3(756,0,-292)],["axe",Vector3(765,0,-310)]]:
			var p: Vector3=spec[1]
			if p.y<3.0:
				p.y=Landscape.height_at(p,OFFSET)
			tool_spots.append({"pos":p,"template":tools[str(spec[0])]})
	for i in tool_spots.size():
		var s: Dictionary=tool_spots[i]
		_put(world,"coast_tool_%d"%i,s.template,s.pos)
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
		positions.append(Vector3(497+Landscape.shore_shift(z),0,z))
	for i in positions.size():
		var p: Vector3=positions[i]
		p.y=world._get_ground_height(p)
		_put(world,"coast_beach_loot_%d"%i,beach_pool[rng.randi_range(0,beach_pool.size()-1)],p)

static func _put(world, id: String, template: Dictionary, pos: Vector3) -> void:
	var item:=template.duplicate(true)
	item["id"]=id
	item["pos"]=pos+Vector3.UP*.06
	item["floor_y"]=pos.y+.06
	world._create_pickup_item(item)
