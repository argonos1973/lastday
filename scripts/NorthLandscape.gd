extends Node3D
## Client-only presentation of the northern range. Physical trees are
## already indexed by NorthTerrain; this node only chooses their meshes and
## streams the small 256 m sectors independently from Valdebruma.

const North = preload("res://scripts/NorthTerrain.gd")
const Grid = preload("res://scripts/SurveyGrid.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Graphics = preload("res://scripts/GraphicsSettings.gd")
const SURFACE := "res://assets/models/environment/north_surface.res"
const CROWN_RADIUS := 2
const LOOKAHEAD_SECONDS := 8.0
const GROVE := 64.0
const FOREST_DETAIL := Vector2(180,260)
const PINE_DETAIL := Vector2(32,43)

var _terrain: North
var _stands := {}
var ground_material: ShaderMaterial
var _sectors: WorldStreamingManager
var _sedges: Dictionary
var _groves := {}
var _detailed: Dictionary[int, ArrayMesh] = {}
var _distant: Dictionary[int, ArrayMesh] = {}
var _focus := Vector3.INF
var _home := Vector2i.MAX
var _leading := Vector2i.MAX
var _edge := Vector2i.ZERO

func install(world) -> void:
	name = "NorthValley"
	world.add_child(self)
	_terrain = world.north_terrain
	_sectors = WorldStreamingManager.new()
	_sectors.name = "NorthStreaming"
	add_child(_sectors)
	_sectors.setup(self)
	_sectors.has_content = _has_content
	_sectors.preload_radius = CROWN_RADIUS
	_sectors.chunk_preloaded.connect(_populate.bind(false))
	_sectors.chunk_activated.connect(_populate.bind(true))
	_sectors.chunk_unloaded.connect(_forget)
	_prepare_trees(world)
	var surface := load(SURFACE)
	_sedges = surface.get_meta("sedges").duplicate()
	_stands = _terrain.trees.duplicate()
	_relief(surface.get_meta("cover"))
	load("res://scripts/NorthMineDetails.gd").new().build(world,surface.get_meta("mine"))
	for spec: Dictionary in surface.get_meta("water"):
		_water(world,spec)
	_trail(world)

func add_groves(stands: Dictionary, sedges: Dictionary) -> void:
	# Disjoint sector keys use the same meshes, LOD, cut slots and regrowth.
	# Never merge into the immutable terrain resources themselves.
	_stands.merge(stands)
	_sedges.merge(sedges)

func _prepare_trees(world) -> void:
	if world._forest_tree_meshes.is_empty():
		world._load_forest_tree_pack()
	for variant in [Trees.PINE,Trees.FIR,Trees.WIND_PINE]:
		_detailed[variant] = world._alpine_forest.mesh_for(variant)
		_distant[variant] = world._alpine_forest.crown_for(variant)
	for variant in [Trees.FOREST,Trees.BIRCH]:
		var entry: Dictionary = world._forest_tree_meshes[variant]
		var mesh: ArrayMesh = entry.mesh
		var leaves: ArrayMesh = entry.branch_mesh
		if leaves != null:
			# Keep trunk and foliage locked through LOD, cuts and regrowth.
			mesh = mesh.duplicate()
			mesh.shadow_mesh = null
			for i in leaves.get_surface_count():
				mesh.add_surface_from_arrays(leaves.surface_get_primitive_type(i),
					leaves.surface_get_arrays(i), [], {}, leaves.surface_get_format(i))
				mesh.surface_set_material(mesh.get_surface_count()-1, leaves.surface_get_material(i))
		_detailed[variant] = mesh
		_distant[variant] = world._alpine_forest.crown_for(variant)

func _relief(cover: Image) -> void:
	# Pack the survey and coverage masks in one texture. Height remains in R;
	# G/B/A are the former cover RGB channels. GLES3 exposes only sixteen
	# fragment image units, and one static sampler decides whether the valley
	# material links at all.
	# The two physical grids share a column. Upload it once so both sides
	# also sample each other's slopes and cover at the joint.
	var image := Image.create(North.TOTAL_NX,North.NZ,false,Image.FORMAT_RGBAF)
	for z in North.NZ:
		for x in North.TOTAL_NX:
			var mask := cover.get_pixel(x,z)
			var column := x-(North.RANGE_NX-1)
			var height := _terrain.range_heights[z*North.RANGE_NX+x] if column < 0 else _terrain.heights[z*North.NX+column]
			image.set_pixel(x,z,Color(height,mask.r,mask.g,mask.b))
	var mat := survey_material(image,North.RANGE_ORIGIN)
	var cut := North.Pass.CUT
	mat.set_shader_parameter("mine",Vector4(cut.position.x,cut.position.y,cut.end.x,cut.end.y))
	mat.set_shader_parameter("portal",Vector2(North.Pass.MOUTH.x,North.Pass.MOUTH.z))
	var base := North.Pass.Airbase.CENTER
	var half := North.Pass.Airbase.HALF
	mat.set_shader_parameter("airbase",Vector4(base.x,base.y,half.x,half.y))
	ground_material = mat
	Grid.draw_relief(self,mat,North.RANGE_ORIGIN,image.get_size(),North.TILE,420)

static func survey_material(image: Image, origin: Vector2, beach := false) -> ShaderMaterial:
	var ground := MaterialFactory.make_forest_ground_material()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/north_valley.gdshader")
	mat.set_shader_parameter("survey",ImageTexture.create_from_image(image))
	mat.set_shader_parameter("survey_origin",origin)
	mat.set_shader_parameter("grid_step",float(North.STEP))
	mat.set_shader_parameter("leaves",ground.get_shader_parameter("leaf_albedo"))
	mat.set_shader_parameter("leaf_nhr",ground.get_shader_parameter("leaf_nhr"))
	mat.set_shader_parameter("variation",ground.get_shader_parameter("variation"))
	mat.set_shader_parameter("soil",ground.get_shader_parameter("soil_albedo"))
	mat.set_shader_parameter("rock",MaterialFactory.make_mountain_terrain_material().get_shader_parameter("rock_albedo"))
	mat.set_shader_parameter("gravel",ground.get_shader_parameter("beach_albedo") if beach else MaterialFactory.load_texture(MaterialFactory.POLY_RIVER_PEBBLES_DIFF))
	return mat

func _water(world, spec: Dictionary) -> void:
	var water := RiverWater.new()
	water.name = spec.get("name","NorthWater")
	water.mesh = spec.mesh
	water.position = spec.get("origin",Vector3.ZERO)
	water.set_is_lake(bool(spec.get("lake",false)))
	water.scene_reflections_enabled = false
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.material_override = world._water_surface_material()
	world._share_river_surface(water)
	water.add_to_group("river_water")
	add_child(water)
	world._river_water_cache_dirty = true

func follow(pos: Vector3, velocity: Vector3) -> void:
	_focus = pos
	var ahead := pos + Vector3(velocity.x,0,velocity.z).limit_length(North.TILE/LOOKAHEAD_SECONDS) * LOOKAHEAD_SECONDS
	var home := _sectors.world_to_chunk_coords(pos)
	var leading := _sectors.world_to_chunk_coords(ahead)
	var offset := pos - _sectors.chunk_coords_to_world_center(home)
	var inner := _sectors.chunk_size * .5 - _sectors.hysteresis_margin
	var edge := Vector2i(signf(offset.x) if absf(offset.x) >= inner else 0,
		signf(offset.z) if absf(offset.z) >= inner else 0)
	if home != _home or leading != _leading or (_edge != Vector2i.ZERO and edge != _edge):
		_home = home
		_leading = leading
		_edge = edge
		if home == leading:
			_sectors.update_player_positions([pos])
		else:
			_sectors.update_player_positions([pos],[ahead])
	for cells: Array in _groves.values():
		_update_lod(cells)

func _has_content(key: Vector2i) -> bool:
	return _sedges.has(key) or (_stands.has(key) and not _stands[key].is_empty())

func _forget(key: Vector2i) -> void:
	_groves.erase(key)
	var world := get_parent()
	for sites: PackedVector4Array in _stands.get(key, {}).values():
		for site in sites:
			world._tree_mm_slots.erase(world._tree_mm_slot_key(Vector3(site.x,site.y,site.z)))

func _populate(key: Vector2i, sector: Node3D, active: bool) -> void:
	var world := get_parent()
	if sector.get_child_count() > 0:
		_forget(key)
		var old := sector.get_child(0)
		sector.remove_child(old)
		old.queue_free()
	var patch := Node3D.new()
	patch.name = "NorthGrove"
	patch.position = -sector.position # baked transforms use absolute world metres
	if active and _sedges.has(key):
		preload("res://scripts/RiverbankDetails.gd").create_sedges(patch,_sedges[key])
	var changes := {}
	if world.sector_persistence_mgr != null:
		changes = world.sector_persistence_mgr.get_sector_changes(key)
	var cells := []
	var stands: Dictionary = _stands.get(key,{})
	for variant: int in stands:
		var sites: PackedVector4Array = stands[variant]
		if not active:
			_batch(patch,variant,sites,changes,cells,false)
			continue
		var groups := {}
		for site in sites:
			var id := Vector2i(floori(site.x/GROVE),floori(site.z/GROVE))
			groups.get_or_add(id,PackedVector4Array()).append(site)
		for group in groups.values():
			_batch(patch,variant,group,changes,cells,true)
	if active:
		_groves[key] = cells
		_update_lod(cells)
	sector.add_child(patch)

func _batch(patch: Node3D, variant: int, sites: PackedVector4Array, changes: Dictionary, cells: Array, active: bool) -> void:
	var world := get_parent()
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = _distant[variant]
	mm.instance_count = sites.size()
	var bounds := AABB()
	for i in sites.size():
		var xf := North.tree_transform(sites[i],variant)
		var p := xf.origin
		var slot: Vector2i = world._tree_mm_slot_key(p)
		world._tree_mm_slots[slot] = [[mm,i,xf]]
		if changes.has(p):
			var progress := Growth.fraction(changes[p], world._regrowth_now())
			xf = xf.scaled_local(Vector3.ONE*maxf(.0001,smoothstep(0,1,progress)))
		elif world._hidden_tree_transforms.has(p) or world._felled_tree_positions.has(slot):
			xf = xf.scaled_local(Vector3.ONE*.0001)
		mm.set_instance_transform(i,xf)
		if active:
			bounds = AABB(p,Vector3.ZERO) if i == 0 else bounds.expand(p)
	var batch := MultiMeshInstance3D.new()
	batch.multimesh = mm
	batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	patch.add_child(batch)
	if active:
		cells.append([batch,bounds,variant])

func _update_lod(cells: Array) -> void:
	for cell: Array in cells:
		var node: MultiMeshInstance3D = cell[0]
		var box: AABB = cell[1]
		var variant: int = cell[2]
		var detail := FOREST_DETAIL if variant == Trees.FOREST else PINE_DETAIL
		var distance := _focus.distance_squared_to(_focus.clamp(box.position,box.end))
		var mm := node.multimesh
		if mm.mesh != _detailed[variant] and distance < detail.x*detail.x:
			mm.mesh = _detailed[variant]
		elif mm.mesh != _distant[variant] and distance > detail.y*detail.y:
			mm.mesh = _distant[variant]
		if distance < PINE_DETAIL.x*PINE_DETAIL.x:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		elif distance > PINE_DETAIL.y*PINE_DETAIL.y:
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

static func _trail_half_width(distance: float) -> float:
	return 1.02 + .13*sin(distance*.47) + smoothstep(640.0,735.0,distance)*1.55 \
		+ (1.0-smoothstep(0.0,42.0,distance))*2.30

static func _summit_gap(p: Vector2) -> float:
	return HighMountainZone._terrain_road_info(p).x-HighMountainZone.ASPHALT_HALF_W

func _trail(world) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points := North.APPROACH.duplicate()
	for point: Vector2 in North.TRAIL:
		if points.is_empty() or points.back().distance_squared_to(point) > .01:
			points.append(point)
	var row := 0
	var distance := 0.0
	var cuts := North.Pass.High.Grade.mouth(points[0],points[1],_trail_half_width(0),_summit_gap)
	for i in points.size()-1:
		var a: Vector2 = points[i]
		var b: Vector2 = points[i+1]
		var side := a.direction_to(b).orthogonal()
		var count := ceili(a.distance_to(b)*2.0)
		for j in count+1:
			if j == 0 and i != 0:
				continue
			var pos := a.lerp(b,float(j)/count)
			if j > 0:
				distance += a.distance_to(b)/count
			var width := _trail_half_width(distance)
			for column in 5:
				var uv := column/4.0
				var xz := pos+side*(uv*2.0-1.0)*width
				if i == 0:
					xz += a.direction_to(b)*cuts[column]*(1.0-float(j)/count)
				var p := Vector3(xz.x,0,xz.y)
				p.y = world._get_ground_height(p)+.035
				st.set_uv(Vector2(uv,distance))
				st.set_uv2(Vector2.ZERO)
				st.set_normal(Vector3.UP)
				st.add_vertex(p)
				if row > 0 and column > 0:
					var k := row*5+column
					for offset in [-6,-5,-1,-1,-5,0]:
						st.add_index(k+offset)
			row += 1
	var trail := MeshInstance3D.new()
	trail.name = "NorthTrail"
	trail.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/west_trail.gdshader")
	mat.set_shader_parameter("junction_boost",1.0)
	mat.set_shader_parameter("dirt",load("res://assets/textures/dirt_road/Ground038_1K-JPG_Color.jpg"))
	mat.set_shader_parameter("stain",MaterialFactory.forest_variation_texture())
	trail.material_override = mat
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trail)
