extends Node3D
## Client-only. One regular patch is shared by the whole survey. Its vertices
## fetch the same RF samples in the same triangle order as HeightMapShape3D.
const West = preload("res://scripts/WestTerrain.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const Alpine = preload("res://scripts/AlpineForest.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const SURFACE := "res://assets/models/environment/west_surface.res"
const ART := "res://assets/models/environment/west_landmarks.glb"
const COAST := "res://assets/models/environment/east_coast/cay_"
const POOLS := Vector4(West.DAM.x, West.GRADE_START, West.RESERVOIR, West.TAILWATER)
const CROWN_RADIUS := 5
const LOOKAHEAD_SECONDS := 8.0
const GROVE := 64.0
var _terrain: West
var _masonry: ShaderMaterial
var _trim := {}
var _sedges: Dictionary
var _sectors: WorldStreamingManager
var _groves := {}
var _focus := Vector3.INF
var _home := Vector2i.MAX
var _leading := Vector2i.MAX
var _edge := Vector2i.ZERO

func install(world, layout: Array) -> void:
	name = "Valdebruma"
	world.add_child(self)
	_terrain = world.west_terrain
	_sectors = world.world_streaming_mgr
	_sectors.setup(self)
	_sectors.has_content = _has_content
	_sectors.preload_radius = CROWN_RADIUS
	_sectors.chunk_preloaded.connect(_populate.bind(false))
	_sectors.chunk_activated.connect(_populate.bind(true))
	_sectors.chunk_unloaded.connect(_forget)
	world._alpine_forest.mesh_for(Trees.PINE)
	var surface := load(SURFACE)
	_sedges = surface.get_meta("sedges")
	_relief(surface.get_meta("cover"))
	for lake: ArrayMesh in surface.get_meta("water"):
		var water := RiverWater.new()
		var upper := lake.get_aabb().position.y > West.TAILWATER
		water.name = "Headpond" if upper else "Tailwater"
		water.mesh = lake
		water.set_is_lake(upper)
		water.scene_reflections_enabled = false
		water.material_override = world._water_surface_material()
		world._share_river_surface(water)
		water.add_to_group("river_water")
		water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(water)
	world._river_water_cache_dirty = true
	_landmarks(layout)
	_plunge_spray()
	_lock_water(world)
	_trail(world)

func _plunge_spray() -> void:
	# One culled batch per pool. Animation stays on the GPU.
	var mist := ShaderMaterial.new()
	mist.shader = load("res://shaders/west_spray.gdshader")
	mist.set_shader_parameter("mist",MaterialFactory.forest_variation_texture())
	mist.render_priority = 1
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE
	quad.material = mist
	var rng := RandomNumberGenerator.new()
	for pool in _terrain.cascades:
		rng.seed = hash(pool)
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.use_custom_data = true
		mm.mesh = quad
		mm.instance_count = 32
		for i in mm.instance_count:
			var offset := Vector3(rng.randf_range(-.78,.78)*pool.w,0,rng.randf_range(.05,1.3))
			mm.set_instance_transform(i,Transform3D(Basis.IDENTITY,offset))
			mm.set_instance_custom_data(i,Color(rng.randf(),rng.randf(),rng.randf(),rng.randf()))
		var plume := MultiMeshInstance3D.new()
		plume.position = Vector3(pool.x,pool.y,pool.z)
		plume.multimesh = mm
		plume.custom_aabb = AABB(Vector3(-9,-2,-3),Vector3(18,10,12))
		plume.visibility_range_end = 185
		plume.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(plume)

func _lock_water(world) -> void:
	var lock = world.west_lock
	var plane := PlaneMesh.new()
	plane.size = Vector2(West.LOWER_GATE-West.UPPER_GATE,West.LOCK_WIDTH)
	# Same 4 m edge samples as the adjoining pools. Alpha .5 marks deep
	# inland water, not the legacy UV shoreline of a standalone plane.
	plane.subdivide_width = roundi(plane.size.x/West.STEP)-1
	plane.subdivide_depth = roundi(plane.size.y/West.STEP)-1
	var arrays := plane.get_mesh_arrays()
	var colors := PackedColorArray()
	colors.resize(arrays[Mesh.ARRAY_VERTEX].size())
	colors.fill(Color(.5,.5,1,.5))
	arrays[Mesh.ARRAY_COLOR] = colors
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	var water := RiverWater.new()
	water.name = "ChamberWater"
	water.position = Vector3(lock.MID,lock.level,West.LOCK_Z)
	water.mesh = mesh
	water.set_is_lake(true)
	water.scene_reflections_enabled = false
	water.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	water.material_override = world._water_surface_material()
	world._share_river_surface(water)
	water.add_to_group("river_water")
	lock.surface = water
	lock.add_child(water)

static func _patch() -> ArrayMesh:
	const SIDE := West.TILE / West.STEP + 1
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for z in SIDE:
		for x in SIDE:
			var i := points.size()
			points.append(Vector3(x * West.STEP, 0, z * West.STEP))
			normals.append(Vector3.UP)
			if x < SIDE-1 and z < SIDE-1:
				indices.append_array([i,i+1,i+SIDE, i+SIDE,i+1,i+SIDE+1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var patch := ArrayMesh.new()
	patch.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return patch

func _relief(cover: Image) -> void:
	var image := Image.create_from_data(West.NX,West.NZ,false,Image.FORMAT_RF,_terrain.heights.to_byte_array())
	var ground := MaterialFactory.make_forest_ground_material()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/west_valley.gdshader")
	mat.set_shader_parameter("survey",ImageTexture.create_from_image(image))
	mat.set_shader_parameter("cover",ImageTexture.create_from_image(cover))
	mat.set_shader_parameter("survey_origin",West.ORIGIN)
	mat.set_shader_parameter("grid_step",float(West.STEP))
	mat.set_shader_parameter("leaves",ground.get_shader_parameter("leaf_albedo"))
	mat.set_shader_parameter("soil",ground.get_shader_parameter("soil_albedo"))
	mat.set_shader_parameter("variation",ground.get_shader_parameter("variation"))
	mat.set_shader_parameter("rock",MaterialFactory.make_mountain_terrain_material().get_shader_parameter("rock_albedo"))
	mat.set_shader_parameter("gravel",MaterialFactory.load_texture(MaterialFactory.POLY_RIVER_PEBBLES_DIFF))
	var patch := _patch()
	patch.surface_set_material(0,mat)
	# Stretch only the outward axis of perimeter patches. All shared edges
	# retain 4 m samples, including the seam with the old mountain apron.
	const RIM := 12
	for x in range(-1,West.COLUMNS):
		for z in range(-1,West.ROWS+1):
			var tile := MeshInstance3D.new()
			tile.name = "Relief_%d_%d" % [x,z]
			tile.mesh = patch
			tile.scale = Vector3(RIM if x < 0 else 1, 1, RIM if z < 0 or z == West.ROWS else 1)
			tile.position = Vector3(West.ORIGIN.x + (x if x >= 0 else -RIM)*West.TILE,
				0, West.ORIGIN.y + (z if z >= 0 else -RIM)*West.TILE)
			var rim := x < 0 or z < 0 or z == West.ROWS
			tile.custom_aabb = AABB(Vector3.ZERO,Vector3(West.TILE,400 if rim else 134,West.TILE))
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			add_child(tile)

func _landmarks(layout: Array) -> void:
	_masonry = ShaderMaterial.new()
	_masonry.shader = load("res://shaders/west_masonry.gdshader")
	_masonry.set_shader_parameter("concrete",load(COAST+"concrete_floor_02_diff_4k.webp"))
	_masonry.set_shader_parameter("rust",load(COAST+"rusty_metal_03_diff_4k.webp"))
	_masonry.set_shader_parameter("timber",load(COAST+"wood_floor_deck_diff_4k.webp"))
	_masonry.set_shader_parameter("stain",MaterialFactory.forest_variation_texture())
	_masonry.set_shader_parameter("pools",POOLS)
	var source: Node3D = load(ART).instantiate()
	for item in layout:
		var label: String = item[0]
		var xf: Transform3D = item[1]
		var shell := MeshInstance3D.new()
		shell.name = label
		shell.transform = xf
		shell.mesh = source.get_node(label).mesh
		if label.begins_with("Cascade"):
			shell.material_override = MaterialFactory.make_mountain_terrain_material(true)
			shell.visibility_range_end = 1160
		else:
			shell.material_override = _masonry
		if label.ends_with("Sign"):
			shell.visibility_range_end = 260
		add_child(shell,true)
		var detail := source.get_node_or_null(label+"Trim") as MeshInstance3D
		if detail != null:
			var key := _sectors.world_to_chunk_coords(xf.origin)
			_trim.get_or_add(key,[]).append([xf,detail.mesh,label+"Trim"])
	var lock = get_parent().west_lock
	for gate: StaticBody3D in [lock.lower,lock.upper]:
		var panel := MeshInstance3D.new()
		panel.mesh = source.get_node("Sluice").mesh
		panel.material_override = _masonry
		gate.add_child(panel)
	source.free()

func follow(pos: Vector3, velocity: Vector3) -> void:
	_focus = pos
	var ahead := pos + Vector3(velocity.x,0,velocity.z).limit_length(West.TILE/LOOKAHEAD_SECONDS) * LOOKAHEAD_SECONDS
	if minf(pos.x,ahead.x) > GameConst.WEST_SEAM + 500.0:
		if _home != Vector2i.MAX:
			_home = Vector2i.MAX
			_sectors.update_player_positions([])
		return
	var home := _sectors.world_to_chunk_coords(pos)
	var leading := _sectors.world_to_chunk_coords(ahead)
	# On crossing, the manager retains the old bank for a narrow margin.
	# Revisit it when we clear that margin, not a whole sector later.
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
	return _trim.has(key) or _sedges.has(key) or (_terrain.trees.has(key) and not _terrain.trees[key].is_empty())

func _forget(key: Vector2i) -> void:
	_groves.erase(key)
	var world := get_parent()
	for site: Vector4 in _terrain.trees.get(key, PackedVector4Array()):
		world._tree_mm_slots.erase(world._tree_mm_slot_key(Vector3(site.x,site.y,site.z)))

func _populate(key: Vector2i, sector: Node3D, active: bool) -> void:
	# The distant ring needs just one draw per species. Split the same trees
	# into small groups near the player so only close crowns get full meshes.
	var world := get_parent()
	if sector.get_child_count() > 0:
		_forget(key)
		var old := sector.get_child(0)
		sector.remove_child(old)
		old.queue_free()
	var patch := Node3D.new()
	patch.name = "WestGrove"
	patch.position = -sector.position # harvest transforms use absolute world metres
	if active and _sedges.has(key):
		preload("res://scripts/RiverbankDetails.gd").create_sedges(patch,_sedges[key])
	for part: Array in _trim.get(key, []):
		var node := MeshInstance3D.new()
		node.name = part[2]
		node.mesh = part[1]
		node.transform = part[0]
		node.material_override = _masonry
		node.visibility_range_end = 475
		node.visibility_range_end_margin = 20
		patch.add_child(node, true)
	var groups := {}
	for site: Vector4 in _terrain.trees.get(key, PackedVector4Array()):
		var id := Vector3i(floori(site.x/GROVE) if active else 0, floori(site.z/GROVE) if active else 0,
			West.tree_type(site))
		groups.get_or_add(id, []).append(site)
	var changes := {}
	if world.sector_persistence_mgr != null:
		changes = world.sector_persistence_mgr.get_sector_changes(key)
	var cells := []
	var forest: Alpine = world._alpine_forest
	for id: Vector3i in groups:
		var sites: Array = groups[id]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = forest.crown_for(id.z)
		mm.instance_count = sites.size()
		var bounds := AABB()
		for i in sites.size():
			var xf := West.tree_transform(sites[i])
			var p := xf.origin
			var slot: Vector2i = world._tree_mm_slot_key(p)
			world._tree_mm_slots[slot] = [[mm,i,xf]]
			if changes.has(p):
				var progress := Growth.fraction(changes[p], world._regrowth_now())
				xf = xf.scaled_local(Vector3.ONE*maxf(.0001,smoothstep(0,1,progress)))
			elif world._hidden_tree_transforms.has(p) or world._felled_tree_positions.has(slot):
				xf = xf.scaled_local(Vector3.ONE*.0001)
			mm.set_instance_transform(i, xf)
			if active:
				bounds = AABB(p,Vector3.ZERO) if i == 0 else bounds.expand(p)
		var batch := MultiMeshInstance3D.new()
		batch.multimesh = mm
		batch.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		patch.add_child(batch)
		if active:
			cells.append([batch,bounds,forest.mesh_for(id.z),mm.mesh])
	if active:
		_groves[key] = cells
		_update_lod(cells)
	sector.add_child(patch)

func _update_lod(cells: Array) -> void:
	for cell: Array in cells:
		var node: MultiMeshInstance3D = cell[0]
		var box: AABB = cell[1]
		var distance := _focus.distance_squared_to(_focus.clamp(box.position,box.end))
		var mm := node.multimesh
		if mm.mesh == cell[3] and distance < 32*32:
			mm.mesh = cell[2]
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		elif mm.mesh == cell[2] and distance > 43*43:
			mm.mesh = cell[3]
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func _trail(world) -> void:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var row := 0
	var distance := 0.0
	var trail_points := West.TRAIL.duplicate()
	for i in range(1,20):
		var p := _terrain.road_at(GameConst.WEST_SEAM - i*West.STEP)
		trail_points.append(Vector2(p.x,p.z))
	for i in trail_points.size()-1:
		var a: Vector2 = trail_points[i]
		var b: Vector2 = trail_points[i+1]
		var side := a.direction_to(b).orthogonal()
		var count := ceili(a.distance_to(b)*2)
		for j in count+1:
			if j == 0 and i != 0:
				continue
			var pos := a.lerp(b,float(j)/count)
			if j > 0:
				distance += a.distance_to(b)/count
			var width := 1.03 + .16*sin(distance*.55) + smoothstep(320,425,distance)*2.25
			for column in 5:
				var uv := column/4.0
				var xz := pos + side * (uv*2-1) * width
				var p := Vector3(xz.x,0,xz.y)
				p.y = maxf(.1,world._get_ground_height(p)) + .018
				st.set_uv(Vector2(uv,distance))
				st.set_uv2(Vector2(GameConst.WEST_SEAM - p.x,0))
				st.set_normal(Vector3.UP)
				st.add_vertex(p)
				if row > 0 and column > 0:
					var k := row*5+column
					for offset in [-6,-5,-1,-1,-5,0]:
						st.add_index(k+offset)
			row += 1
	var trail := MeshInstance3D.new()
	trail.name = "SummitTrail"
	trail.mesh = st.commit()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/west_trail.gdshader")
	mat.set_shader_parameter("dirt", load("res://assets/textures/dirt_road/Ground038_1K-JPG_Color.jpg"))
	mat.set_shader_parameter("stain", MaterialFactory.forest_variation_texture())
	trail.material_override = mat
	trail.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(trail)
