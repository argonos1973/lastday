extends Node3D
## Client-only. One regular patch is shared by the whole survey. Its vertices
## fetch the same RF samples in the same triangle order as HeightMapShape3D.
const West = preload("res://scripts/WestTerrain.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const Graphics = preload("res://scripts/GraphicsSettings.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const BUILDINGS := ["Hall", "Power", "Mill", "Landing", "Belfry"]
const SURFACE := "res://assets/models/environment/west_surface.res"
const ART := "res://assets/models/environment/west_landmarks.glb"
const COAST := "res://assets/models/environment/east_coast/cay_"
const POOLS := Vector4(West.DAM.x, West.GRADE_START, West.RESERVOIR, West.TAILWATER)
const CROWN_RADIUS := 5
const LOOKAHEAD_SECONDS := 8.0
const GROVE := 64.0
const FOREST_DETAIL := Vector2(180,260)
const PINE_DETAIL := Vector2(32,43)
var _terrain: West
var ground_material: ShaderMaterial
var _masonry: ShaderMaterial
var _trim := {}
var _sedges: Dictionary
var _sectors: WorldStreamingManager
var _groves := {}
var _detailed: Dictionary[int, ArrayMesh] = {}
var _distant: Dictionary[int, ArrayMesh] = {}
var _focus := Vector3.INF
var _home := Vector2i.MAX
var _leading := Vector2i.MAX
var _edge := Vector2i.ZERO

func install(world, layout: Array) -> void:
	Heritage.request("valle")
	Heritage.request("presa")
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
	_prepare_trees(world)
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
			# Carry trunk and foliage in one slot through LOD, cuts and growth.
			# Preserve the imported vertex format, including compressed UVs.
			mesh = mesh.duplicate()
			mesh.shadow_mesh = null
			for i in leaves.get_surface_count():
				mesh.add_surface_from_arrays(leaves.surface_get_primitive_type(i),
					leaves.surface_get_arrays(i), [], {}, leaves.surface_get_format(i))
				mesh.surface_set_material(mesh.get_surface_count()-1, leaves.surface_get_material(i))
		_detailed[variant] = mesh
		_distant[variant] = world._alpine_forest.crown_for(variant)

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

func _relief(cover: Image) -> void:
	# Pack the survey and coverage masks in one texture. Height remains in R;
	# G/B/A are the former cover RGB channels. GLES3 exposes only sixteen
	# fragment image units, and one static sampler decides whether the valley
	# material links at all.
	var image := Image.create(West.NX,West.NZ,false,Image.FORMAT_RGBAF)
	for z in West.NZ:
		for x in West.NX:
			var mask := cover.get_pixel(x,z)
			image.set_pixel(x,z,Color(_terrain.heights[z*West.NX+x],mask.r,mask.g,mask.b))
	var ground := MaterialFactory.make_forest_ground_material()
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/west_valley.gdshader")
	mat.set_shader_parameter("survey",ImageTexture.create_from_image(image))
	mat.set_shader_parameter("survey_origin",West.ORIGIN)
	mat.set_shader_parameter("grid_step",float(West.STEP))
	mat.set_shader_parameter("leaves",ground.get_shader_parameter("leaf_albedo"))
	mat.set_shader_parameter("leaf_nhr",ground.get_shader_parameter("leaf_nhr"))
	mat.set_shader_parameter("variation",ground.get_shader_parameter("variation"))
	ground_material = mat
	mat.set_shader_parameter("soil",ground.get_shader_parameter("soil_albedo"))
	mat.set_shader_parameter("rock",MaterialFactory.make_mountain_terrain_material().get_shader_parameter("rock_albedo"))
	mat.set_shader_parameter("gravel",MaterialFactory.load_texture(MaterialFactory.POLY_RIVER_PEBBLES_DIFF))
	West.Survey.draw_relief(self,mat,West.ORIGIN,Vector2i(West.NX,West.LIVE_NZ),West.TILE,134)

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
		var trim: Mesh
		var finish: Material
		if label == "Dam":
			shell.mesh = Heritage.mesh("presa",label)
			trim = Heritage.mesh("presa","DamTrim")
			_spillway(shell)
		elif label in BUILDINGS:
			shell.mesh = Heritage.mesh("valle",label)
			trim = Heritage.mesh("valle",label+"Trim")
		else:
			shell.mesh = source.get_node(label).mesh
			if label.begins_with("Cascade"):
				shell.material_override = MaterialFactory.make_mountain_terrain_material(true)
				shell.visibility_range_end = 1160
			else:
				shell.material_override = _masonry
			var detail := source.get_node_or_null(label+"Trim") as MeshInstance3D
			if detail != null:
				trim = detail.mesh
				finish = _masonry
		if label.ends_with("Sign"):
			shell.visibility_range_end = 260
		add_child(shell,true)
		if label in ["Hall","Power","Landing"]:
			var glass: WindowGlass = get_parent().get_node_or_null("WestStructures/"+label+"/Glass_west_"+label)
			if glass:
				glass.bind_display(shell)
		if label in BUILDINGS and is_instance_valid(get_parent().get("war_damage")):
			get_parent().war_damage.attach("west_"+label,shell)
		if trim != null:
			var key := _sectors.world_to_chunk_coords(xf.origin)
			_trim.get_or_add(key,[]).append([xf,trim,label+"Trim",finish])
	var lock = get_parent().west_lock
	for gate: StaticBody3D in [lock.lower,lock.upper]:
		Heritage.place(gate,"presa","Sluice")
	source.free()

func _spillway(dam: MeshInstance3D) -> void:
	# Both chutes share an animated photographic atlas. The lock and the
	# navigable pools keep their own levels and water material.
	var flow := Heritage.place(dam,"presa","Spillway")
	var atlas := flow.mesh.surface_get_material(0) as BaseMaterial3D
	var material := ShaderMaterial.new()
	material.shader = load("res://shaders/west_spillway.gdshader")
	material.set_shader_parameter("rapids",atlas.albedo_texture)
	material.render_priority = 1
	flow.material_override = material
	flow.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF

func follow(pos: Vector3, velocity: Vector3) -> void:
	_focus = pos
	var ahead := pos + Vector3(velocity.x,0,velocity.z).limit_length(West.TILE/LOOKAHEAD_SECONDS) * LOOKAHEAD_SECONDS
	# Keep the same horizon as the mainland canopy, including on a return
	# flight. Only distant crowns are needed until a sector becomes active.
	var radii: Vector2 = get_parent().forest_visibility_radii(Graphics.visibility_detail_factor(),pos.y)
	if minf(pos.x,ahead.x) > GameConst.WEST_SEAM + minf(radii.y,CROWN_RADIUS*West.TILE):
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
	for sites: PackedVector4Array in _terrain.trees.get(key, {}).values():
		for site in sites:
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
		var label := str(part[2]).trim_suffix("Trim")
		var building := get_node_or_null(label) if label in BUILDINGS else null
		if label in BUILDINGS and (building == null or building.is_queued_for_deletion()):
			continue
		var node := MeshInstance3D.new()
		node.name = part[2]
		node.mesh = part[1]
		node.transform = part[0]
		node.material_override = part[3]
		node.visibility_range_end = 475
		node.visibility_range_end_margin = 20
		patch.add_child(node, true)
		if building != null:
			building.tree_exiting.connect(node.queue_free)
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
		var xf := West.tree_transform(sites[i],variant)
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
	return 1.03 + .16*sin(distance*.55) + smoothstep(320,425,distance)*2.25

static func on_summit_trail(p: Vector3, margin: float) -> bool:
	# WestTerrain.on_road covers the survey, not the winding mainland descent.
	var pad := West.ROAD_WIDTH + margin
	if p.x <= GameConst.WEST_SEAM or p.x > West.TRAIL[0].x + pad \
			or p.z < West.TRAIL[0].y - pad or p.z > West.PASS.z + pad:
		return false
	var point := Vector2(p.x,p.z)
	var distance := 0.0
	for i in range(1,West.TRAIL.size()):
		var a: Vector2 = West.TRAIL[i-1]
		var b: Vector2 = West.TRAIL[i]
		var closest := Geometry2D.get_closest_point_to_segment(point,a,b)
		var gap := point.distance_to(closest)
		if gap <= pad and gap <= _trail_half_width(distance + a.distance_to(closest)) + margin:
			return true
		distance += a.distance_to(b)
	return false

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
			var width := _trail_half_width(distance)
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
