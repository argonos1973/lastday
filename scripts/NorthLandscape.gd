extends Node3D
## Client-only presentation of the first northern valley. Physical trees are
## already indexed by NorthTerrain; this node only chooses their meshes and
## streams the small 256 m sectors independently from Valdebruma.

const North = preload("res://scripts/NorthTerrain.gd")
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
var ground_material: ShaderMaterial
var _sectors: WorldStreamingManager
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
	_relief(surface.get_meta("cover"))
	for spec: Dictionary in surface.get_meta("water"):
		_water(world,spec)
	_trail(world)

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

static func _patch(x_steps: int, z_steps: int) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var row := x_steps+1
	for z in z_steps+1:
		for x in x_steps+1:
			var i := points.size()
			points.append(Vector3(x * float(North.TILE)/x_steps, 0, z * float(North.TILE)/z_steps))
			normals.append(Vector3.UP)
			if x < x_steps and z < z_steps:
				indices.append_array([i,i+1,i+row, i+row,i+1,i+row+1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var patch := ArrayMesh.new()
	patch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return patch

func _relief(cover: Image) -> void:
	# Pack the survey and coverage masks in one texture. Height remains in R;
	# G/B/A are the former cover RGB channels. GLES3 exposes only sixteen
	# fragment image units, and one static sampler decides whether the valley
	# material links at all.
	var image := Image.create(North.NX,North.NZ,false,Image.FORMAT_RGBAF)
	for z in North.NZ:
		for x in North.NX:
			var mask := cover.get_pixel(x,z)
			image.set_pixel(x,z,Color(_terrain.heights[z*North.NX+x],mask.r,mask.g,mask.b))
	var ground := MaterialFactory.make_forest_ground_material()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/north_valley.gdshader")
	mat.set_shader_parameter("survey",ImageTexture.create_from_image(image))
	mat.set_shader_parameter("survey_origin",North.ORIGIN)
	mat.set_shader_parameter("grid_step",float(North.STEP))
	mat.set_shader_parameter("leaves",ground.get_shader_parameter("leaf_albedo"))
	mat.set_shader_parameter("leaf_nhr",ground.get_shader_parameter("leaf_nhr"))
	mat.set_shader_parameter("variation",ground.get_shader_parameter("variation"))
	mat.set_shader_parameter("soil",ground.get_shader_parameter("soil_albedo"))
	mat.set_shader_parameter("rock",MaterialFactory.make_mountain_terrain_material().get_shader_parameter("rock_albedo"))
	mat.set_shader_parameter("gravel",MaterialFactory.load_texture(MaterialFactory.POLY_RIVER_PEBBLES_DIFF))
	ground_material = mat
	var patch := _patch(North.TILE/North.STEP,North.TILE/North.STEP)
	# A perimeter tile covers ten survey tiles. Give its stretched axis the
	# same nominal 10 m resolution; 40 m noise samples otherwise alias into
	# white needles instead of a continuous massif. The interior keeps the
	# physical 4 m sampling and its original vertex budget.
	var rim_x := _patch(256,North.TILE/North.STEP)
	var rim_z := _patch(North.TILE/North.STEP,256)
	var rim_corner := _patch(256,256)
	for mesh in [patch,rim_x,rim_z,rim_corner]:
		mesh.surface_set_material(0,mat)
	# Extend west and the far north as a coarse backdrop. The eastern side is
	# real surveyed coastal terrain now, not a decorative wall. There is no
	# south rim: the last surveyed row is the walkable join with the old map.
	const RIM := 10
	for x in range(-1,North.COLUMNS):
		for z in range(-1,North.ROWS):
			var tile := MeshInstance3D.new()
			tile.name = "Relief_%d_%d" % [x,z]
			var side_rim := x < 0 or x == North.COLUMNS
			var far_rim := z < 0
			tile.mesh = rim_corner if side_rim and far_rim else rim_x if side_rim else rim_z if far_rim else patch
			tile.scale = Vector3(RIM if x < 0 or x == North.COLUMNS else 1,1,RIM if z < 0 else 1)
			tile.position = Vector3(North.ORIGIN.x + (x if x >= 0 else -RIM)*North.TILE,
				0,North.ORIGIN.y + (z if z >= 0 else -RIM)*North.TILE)
			tile.custom_aabb = AABB(Vector3.ZERO,Vector3(North.TILE,420,North.TILE))
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(tile)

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
	return _terrain.trees.has(key) and not _terrain.trees[key].is_empty()

func _forget(key: Vector2i) -> void:
	_groves.erase(key)
	var world := get_parent()
	for sites: PackedVector4Array in _terrain.trees.get(key, {}).values():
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
	var changes := {}
	if world.sector_persistence_mgr != null:
		changes = world.sector_persistence_mgr.get_sector_changes(key)
	var cells := []
	var stands: Dictionary = _terrain.trees.get(key,{})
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

func _trail(world) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var points := North.APPROACH.duplicate()
	for point: Vector2 in North.TRAIL:
		if points.is_empty() or points.back().distance_squared_to(point) > .01:
			points.append(point)
	var row := 0
	var distance := 0.0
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
