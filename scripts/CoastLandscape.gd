extends RefCounted
## Shared, baked terrain for the production coast and the isolated preview.
## Tree meshes, fish, and water materials are supplied by the game's own systems.

const DATA = preload("res://assets/models/environment/east_coast/islands.tres")
const WATER_Y := .265

# The mainland waterline is irregular: a sum of sines shifts the whole
# cross-shore profile east/west with z. The identical formula is baked into
# the Blender shore mesh and into the map overlay, so it must stay in sync.
static func shore_shift(z: float) -> float:
	var w := 5.2*sin(z*0.011+1.3) + 3.1*sin(z*0.024+4.2) + 1.8*sin(z*0.047+0.6)
	# On the longer beaches the three sines can peak together. Ease their
	# amplitude down so the southern swash stays east of the x=500 slab.
	var outer := smoothstep(1140.0,1180.0,z)+smoothstep(1408.0,1540.0,-z)
	w = (0.7-0.3*outer)*w + 3.0
	# North of the established beach the coast bends eastwards to make room
	# for the vegetated mountain front. The smoothstep is exactly zero at the
	# old Z=-500 seam, so the existing pier, boats and estuary do not move.
	var northward := 300.0*smoothstep(0.0,908.0,-500.0-z)
	# The pier and its berth keep the historic waterline.
	return (w+northward) * smoothstep(18.0, 55.0, absf(z-690.0))
const Fish = preload("res://scripts/FishController.gd")
const Water = preload("res://scripts/RiverWater.gd")
static var _data: Dictionary = {}
const FIELD_CELL := 128.0
static var _field_tiles := {}

static var _ground_material: ShaderMaterial = null
static var _mainland_material: ShaderMaterial = null
static var _dressing_material: StandardMaterial3D = null

static func mainland_sand_weight(pos: Vector3) -> float:
	# Same world-space fringe as forest_ground.gdshader; vegetation follows
	# its sand fingers instead of ending at a fixed X or another contour.
	var inland := pos.x - 500.0 - shore_shift(pos.z)
	var edge := -18.0 + 4.0*sin(pos.z*.037+.8) + 2.5*sin(pos.z*.109+2.4)
	var fingers := 1.2*sin(pos.x*.43+pos.z*.19)*sin(pos.z*.31-pos.x*.17)
	return smoothstep(-8.0,7.0,inland-edge+fingers)

static func mainland_ground_material() -> ShaderMaterial:
	if _mainland_material == null:
		# The standalone art study has no production MaterialFactory.
		_mainland_material = load("res://scripts/MaterialFactory.gd").make_forest_ground_material().duplicate()
		_mainland_material.set_shader_parameter("coastal_transition", true)
		_mainland_material.set_shader_parameter("coastal_mesh", true)
	return _mainland_material

static func apply_shore_textures(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("sand_texture",load("res://assets/external/polyhaven/aerial_beach_01/textures/aerial_beach_01_diff_2k.jpg"))
	mat.set_shader_parameter("sand_normal",load("res://assets/external/polyhaven/aerial_beach_01/textures/aerial_beach_01_nor_gl_2k.jpg"))
	mat.set_shader_parameter("soil_texture",load("res://assets/textures/dirt_road/Ground038_1K-JPG_Color.jpg"))

static func ground_material() -> ShaderMaterial:
	# Only the standalone coast study uses the original Blender material.
	if _ground_material != null:
		return _ground_material
	var mat:=ShaderMaterial.new()
	mat.shader=load("res://shaders/coast_ground.gdshader")
	apply_shore_textures(mat)
	mat.set_shader_parameter("forest_texture",load("res://assets/external/polyhaven/forest_leaves_02/textures/forest_leaves_02_diffuse_2k.jpg"))
	mat.set_shader_parameter("forest_normal",load("res://assets/external/polyhaven/forest_leaves_02/textures/forest_leaves_02_nor_gl_2k.jpg"))
	mat.set_shader_parameter("soil_normal",load("res://assets/textures/dirt_road/Ground038_1K-JPG_NormalGL.jpg"))
	# Keep this material self-contained for the standalone coastal study.
	var noise:=FastNoiseLite.new()
	noise.seed=1337
	noise.frequency=.035
	noise.fractal_octaves=3
	var variation:=NoiseTexture2D.new()
	variation.width=256
	variation.height=256
	variation.seamless=true
	variation.noise=noise
	mat.set_shader_parameter("variation",variation)
	mat.set_shader_parameter("rock_texture",load("res://assets/external/polyhaven/rock_07/textures/rock_07_diff_4k.jpg"))
	_ground_material=mat
	return mat

static func dressing_material() -> StandardMaterial3D:
	if _dressing_material != null:
		return _dressing_material
	var mat:=StandardMaterial3D.new()
	mat.vertex_color_use_as_albedo=true
	mat.vertex_color_is_srgb=false
	mat.cull_mode=BaseMaterial3D.CULL_DISABLED
	mat.roughness=.92
	mat.specular_mode=BaseMaterial3D.SPECULAR_DISABLED
	_dressing_material=mat
	return mat

static func rock_material() -> StandardMaterial3D:
	var mat:=StandardMaterial3D.new()
	mat.albedo_texture=load("res://assets/external/polyhaven/rock_07/textures/rock_07_diff_4k.jpg")
	mat.albedo_color=Color(.68,.70,.65)
	mat.roughness=.96
	return mat

static func seabed(bounds: Rect2) -> MeshInstance3D:
	var bed:=MeshInstance3D.new()
	bed.name="CoastalBed"
	var plane:=PlaneMesh.new()
	plane.size=bounds.size
	bed.mesh=plane
	bed.position=Vector3(bounds.get_center().x,-6.0,bounds.get_center().y)
	var material:=StandardMaterial3D.new()
	material.albedo_texture=load("res://assets/external/polyhaven/ganges_river_pebbles/textures/ganges_river_pebbles_diff_4k.jpg")
	material.uv1_scale=Vector3(bounds.size.x/3,bounds.size.y/3,1)
	material.albedo_color=Color(.27,.30,.26)
	material.roughness=1
	bed.material_override=material
	bed.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return bed

static func data() -> Dictionary:
	if _data.is_empty():
		_data = JSON.parse_string(DATA.get_meta("json"))
		# The separate Blender study also uses this script, without the game.
		# Keep its survey order (loot IDs), but sample the Terrain3D bake in game.
		var library := "res://scripts/MountainRidge.gd"
		if ResourceLoader.exists(library):
			var ridge := load(library)
			for field: Dictionary in _data.fields:
				if field.name == "Faro del Oeste":
					continue
				var grid: Image = ridge.grid_for(field.name)
				assert(grid.get_size() == Vector2i(field.nx, field.nz))
				field.heights = Array(grid.get_data().to_float32_array())
		# Keep overlapping shelves in survey order, but do not scan every
		# island for every hull sample, shoreline ray or blade of grass.
		for field: Dictionary in _data.fields:
			var end: Vector2 = Vector2(field.x,field.z)+Vector2(field.nx-1,field.nz-1)*field.step
			for x in range(floori(field.x/FIELD_CELL),floori(end.x/FIELD_CELL)+1):
				for z in range(floori(field.z/FIELD_CELL),floori(end.y/FIELD_CELL)+1):
					var key := Vector2i(x,z)
					if not _field_tiles.has(key):
						_field_tiles[key] = []
					_field_tiles[key].append(field)
	return _data

static func height_at(pos: Vector3, offset := Vector3.ZERO) -> float:
	return _sample_field(pos,offset,"heights",-6.0)

static func wear_at(pos: Vector3, offset := Vector3.ZERO) -> float:
	return _sample_field(pos,offset,"wear",0.0)/255.0

static func _sample_field(pos: Vector3, offset: Vector3, channel: String, empty: float) -> float:
	var p := pos-offset
	var highest:=empty
	if _data.is_empty():
		data()
	var key := Vector2i(floori(p.x/FIELD_CELL),floori(p.z/FIELD_CELL))
	if not _field_tiles.has(key):
		return empty
	for field: Dictionary in _field_tiles[key]:
		if not field.has(channel):
			continue
		var x := (p.x-float(field.x))/float(field.step)
		var z := (p.z-float(field.z))/float(field.step)
		var nx := int(field.nx)
		if x<0 or z<0 or x>=nx-1 or z>=int(field.nz)-1:
			continue
		var i := floori(z)*nx+floori(x)
		var fx := x-floorf(x)
		var fz := z-floorf(z)
		var h: Array = field[channel]
		# The source mesh is triangulated before export. Interpolate that same
		# diagonal so feet, shore tests and the cached water depth agree.
		if fx >= fz:
			highest=maxf(highest,float(h[i])*(1-fx)+float(h[i+1])*(fx-fz)+float(h[i+nx+1])*fz)
		else:
			highest=maxf(highest,float(h[i])*(1-fz)+float(h[i+nx])*(fz-fx)+float(h[i+nx+1])*fx)
	# Padded seabed patches overlap between islands. Match the highest
	# physical surface instead of letting an earlier patch hide another shore.
	return highest

static func trees(east_only := true) -> Array:
	var result: Array = []
	for spec: Dictionary in data().trees:
		if not east_only or str(spec.island)!="Faro del Oeste":
			result.append(spec)
	return result

static func tree_transform(spec: Dictionary, offset := Vector3.ZERO) -> Transform3D:
	var p: Array = spec.pos
	# Blender selected trunks on the continuous profile, not the triangles.
	var origin := Vector3(float(p[0]), 0.0, float(p[2])) + offset
	origin.y = height_at(origin, offset) + offset.y
	return Transform3D(Basis.from_euler(Vector3(-PI/2,0,float(spec.yaw))).scaled(Vector3.ONE*float(spec.scale)),
		origin)

static func preview_forest(entries: Array, east_only := false) -> Node3D:
	var root := Node3D.new()
	root.name = "BosqueDelMundo"
	var cells := {}
	for spec: Dictionary in trees(east_only):
		var t := tree_transform(spec)
		var key := Vector3i(floori(t.origin.x/40),floori(t.origin.z/40),int(spec.variant))
		if not cells.has(key):
			cells[key]=[]
		cells[key].append(t)
	for key: Vector3i in cells:
		for mesh_key in ["mesh","branch_mesh"]:
			var mesh: Mesh = entries[key.z].get(mesh_key)
			if mesh==null:
				continue
			var mm := MultiMesh.new()
			mm.transform_format = MultiMesh.TRANSFORM_3D
			mm.mesh = mesh
			mm.instance_count = cells[key].size()
			var mi := MultiMeshInstance3D.new()
			mi.position = Vector3(key.x*40,0,key.y*40)
			for i in mm.instance_count:
				var t: Transform3D = cells[key][i]
				t.origin-=mi.position
				mm.set_instance_transform(i,t)
			mi.multimesh=mm
			mi.visibility_range_end=500
			root.add_child(mi)
			mi.owner=root
	return root

static func water(bounds: Rect2, depth: Callable, material: Material) -> MeshInstance3D:
	var water_node := Water.new()
	water_node.name="CoastalWater"
	var nx := ceili(bounds.size.x/8)+1
	var nz := ceili(bounds.size.y/8)+1
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var uvs := PackedVector2Array()
	var indices := PackedInt32Array()
	var origin := Vector3(bounds.get_center().x,WATER_Y,bounds.get_center().y)
	for z in nz:
		for x in nx:
			var p := Vector3(lerpf(bounds.position.x,bounds.end.x,float(x)/(nx-1)),WATER_Y,
				lerpf(bounds.position.y,bounds.end.y,float(z)/(nz-1)))
			vertices.append(p-origin)
			normals.append(Vector3.UP)
			# Encode actual shore depth in the lake shader's existing radial UV
			# convention. No radial lake mask, shader fork or depth-buffer fetch.
			var wet := clampf(float(depth.call(p))/3.0,0.0,1.0)
			uvs.append(Vector2(1.0-wet*.5,.5))
			if x<nx-1 and z<nz-1:
				var a:=z*nx+x
				indices.append_array(PackedInt32Array([a,a+1,a+nx,a+1,a+nx+1,a+nx]))
	var arrays: Array=[]
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX]=vertices
	arrays[Mesh.ARRAY_NORMAL]=normals
	arrays[Mesh.ARRAY_TEX_UV]=uvs
	arrays[Mesh.ARRAY_INDEX]=indices
	var mesh:=ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	water_node.mesh=mesh
	water_node.position=origin
	water_node.material_override=material
	water_node.scene_reflections_enabled=false
	# Exclude the sea from the inland lake's reflection mask as well.
	water_node.layers=1<<16
	water_node.set_is_lake(true)
	water_node.add_to_group("river_water")
	water_node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return water_node

static func add_horizon(water_node: MeshInstance3D, bounds: Rect2, outer: Rect2) -> void:
	# The horizon shares the animated wave material and sky lighting of the
	# near water, without capturing island trees or buildings in either surface.
	var surface:=SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var inner: Array[Vector2]=[bounds.position,Vector2(bounds.end.x,bounds.position.y),bounds.end,Vector2(bounds.position.x,bounds.end.y)]
	var rim: Array[Vector2]=[outer.position,Vector2(outer.end.x,outer.position.y),outer.end,Vector2(outer.position.x,outer.end.y)]
	for i in 4:
		var j:=(i+1)%4
		for p: Vector2 in [inner[i],rim[i],inner[j],inner[j],rim[i],rim[j]]:
			surface.set_normal(Vector3.UP)
			surface.set_uv(Vector2(.5,.5))
			surface.add_vertex(Vector3(p.x,WATER_Y,p.y)-water_node.position)
	var horizon:=MeshInstance3D.new()
	horizon.name="SeaHorizon"
	horizon.mesh=surface.commit()
	horizon.material_override=water_node.material_override
	horizon.layers=water_node.layers
	horizon.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water_node.add_child(horizon)

static func fish_specs(offset: Vector3, depth: Callable, east_only := true) -> Array:
	var rng:=RandomNumberGenerator.new()
	rng.seed=0xC0A57F15
	var result: Array=[]
	# Near the two landings, then distributed around the individual island shelves.
	var centres := [Vector3(515,WATER_Y,698)] if east_only else [Vector3(34,WATER_Y,18),Vector3(-34,WATER_Y,-20)]
	if east_only:
		for z in range(-450,350,160):
			centres.append(Vector3(515,WATER_Y,z))
		# The curved northern coast keeps the same 14 m offshore berth as the
		# historic beach, but its x coordinate must follow the shared waterline.
		for z in range(-1400,-500,160):
			centres.append(Vector3(515+shore_shift(z),WATER_Y,z))
	for centre: Vector3 in centres:
		for i in 20:
			var p:=centre+Vector3(rng.randf_range(-3,3),0,rng.randf_range(-2,2))
			if float(depth.call(p))>.6:
				result.append(_fish_spec(p,rng,result.size()))
	for field: Dictionary in data().fields:
		if east_only and str(field.name)=="Faro del Oeste":
			continue
		var count:=0
		for attempt in 2500:
			var i:=rng.randi_range(0,field.heights.size()-1)
			if float(field.heights[i])< -2.4 or float(field.heights[i])> -.7:
				continue
			var p:=Vector3(float(field.x)+(i%int(field.nx))*float(field.step),WATER_Y,
				float(field.z)+floorf(float(i)/int(field.nx))*float(field.step))+offset
			var safe:=true
			for d in [Vector3.RIGHT*2,Vector3.LEFT*2,Vector3.FORWARD,Vector3.BACK]:
				if float(depth.call(p+d))<.45:
					safe=false
			if safe:
				result.append(_fish_spec(p,rng,result.size()))
				count+=1
			if count>=32:
				break
	return result

static func _fish_spec(p: Vector3, rng: RandomNumberGenerator, index: int) -> Dictionary:
	p.y=WATER_Y-.15
	return {"center":p,"along":Vector3.RIGHT,"across":Vector3.BACK,"length":rng.randf_range(1.2,2.4),
		"width":.65,"seed":rng.randi(),"species":index%3}

static func add_fish(parent: Node, specs: Array) -> void:
	for spec: Dictionary in specs:
		var fish:=Fish.new()
		fish.name="CoastalFish"
		fish.setup(spec.center,spec.along,spec.across,spec.length,spec.width,spec.seed,spec.species)
		fish.add_to_group("coastal_fish")
		parent.add_child(fish)
