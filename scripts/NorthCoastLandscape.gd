extends Node3D
## Client-only presentation of the mountainous northern coast. Physics and
## harvest identity live in NorthCoastTerrain; this node streams the same
## immutable tree sectors and draws one analytic relief sheet.

const Coast = preload("res://scripts/NorthCoastTerrain.gd")
const Growth = preload("res://scripts/TreeRegrowth.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const SURFACE := "res://assets/models/environment/north_coast_surface.res"
const CROWN_RADIUS := 2
const LOOKAHEAD_SECONDS := 8.0
const GROVE := 64.0
const FOREST_DETAIL := Vector2(180,260)
const PINE_DETAIL := Vector2(32,43)
const RIM_STEPS := Coast.Survey.RIM_STEPS
const RIM_PITCH := Coast.Survey.RIM_PITCH

var _terrain: Coast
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
	name = "NorthCoast"
	world.add_child(self)
	_terrain = world.north_coast_terrain
	_sectors = WorldStreamingManager.new()
	_sectors.name = "NorthCoastStreaming"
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
			mesh = mesh.duplicate()
			mesh.shadow_mesh = null
			for i in leaves.get_surface_count():
				mesh.add_surface_from_arrays(leaves.surface_get_primitive_type(i),
					leaves.surface_get_arrays(i), [], {}, leaves.surface_get_format(i))
				mesh.surface_set_material(mesh.get_surface_count()-1, leaves.surface_get_material(i))
		_detailed[variant] = mesh
		_distant[variant] = world._alpine_forest.crown_for(variant)

func _relief(cover: Image) -> void:
	var image := Image.create(Coast.NX,Coast.NZ,false,Image.FORMAT_RGBAF)
	for z in Coast.NZ:
		for x in Coast.NX:
			var mask := cover.get_pixel(x,z)
			image.set_pixel(x,z,Color(_terrain.heights[z*Coast.NX+x],mask.r,mask.g,mask.b))
	var mat := preload("res://scripts/NorthLandscape.gd").survey_material(image,Coast.ORIGIN,true)
	mat.set_shader_parameter("shore_cut",1.0)
	ground_material = mat

	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var xsteps := Coast.NX-1
	var zsteps := Coast.NZ-1
	# Continue the outermost row at the exact 10 m pitch of NorthLandscape's
	# northern apron. Without this return the massif ends in mid-air at x=384.
	var noise := FastNoiseLite.new()
	noise.seed = GameConst.WORLD_SEED ^ 0x43415045
	noise.frequency = .011
	noise.fractal_octaves = 4
	for z in range(-RIM_STEPS,Coast.NZ):
		for x in Coast.NX:
			var p := Vector3(x*Coast.STEP,0,z*(RIM_PITCH if z<0 else Coast.STEP))
			if z < 0:
				p.y = _headland(p.x+Coast.ORIGIN.x,-p.z,noise)
			elif z == 0:
				p.y = _terrain.heights[x]
			vertices.append(p)
			normals.append(Vector3.UP)
			if x < xsteps and z < zsteps:
				var i := (z+RIM_STEPS)*Coast.NX+x
				indices.append_array([i,i+1,i+Coast.NX,i+Coast.NX,i+1,i+Coast.NX+1])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	mesh.surface_set_material(0,mat)
	var relief := MeshInstance3D.new()
	relief.name = "NorthCoastRelief"
	relief.mesh = mesh
	relief.position = Vector3(Coast.ORIGIN.x,0,Coast.ORIGIN.y)
	relief.custom_aabb = AABB(Vector3(0,-6,-RIM_STEPS*RIM_PITCH),
		Vector3(Coast.END.x-Coast.ORIGIN.x,560,Coast.END.y-Coast.ORIGIN.y+RIM_STEPS*RIM_PITCH))
	relief.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	add_child(relief)
	_headland_woods(relief,vertices,noise)

# Beyond the northern wall the horizon already carries the sea. Bend the
# last beach into it instead of extruding a straight, bare survey column.
func _headland(x: float, distance: float, noise: FastNoiseLite) -> float:
	var t := smoothstep(0,340,distance)
	var shift := Coast.inland_edge(Coast.ORIGIN.y-distance)-Coast.inland_edge(Coast.ORIGIN.y)
	shift += t*(-84+62*sin(distance*.009)+26*sin(distance*.024))
	var inland := Coast.inland_edge(Coast.ORIGIN.y)-x+shift
	var base := _terrain.height(x-shift,Coast.ORIGIN.y)
	var rough := noise.get_noise_2d(x,distance)
	var rise := t*smoothstep(0,320,inland)*(138+63*rough+42*sin(distance*.014+x*.007))
	# Unlike the playable swash mesh the horizon extends under the whole
	# headland. Keep the back of the berm above it, not a second waterline.
	var dune := .45+.23*rough+.055*(inland+7)
	var beach := smoothstep(0,16,distance)*(1.-smoothstep(3,22,inland))
	return lerpf(base,maxf(base,dune),beach)+rise-smoothstep(18,42,-inland)*4

func _headland_woods(relief: MeshInstance3D, vertices: PackedVector3Array, noise: FastNoiseLite) -> void:
	# Crown impostors only, rooted on the actual triangles outside the fence.
	# The first 64 m across blend into the shader on the adjoining west tile.
	var rng := RandomNumberGenerator.new()
	rng.seed = noise.seed
	var stands := {}
	for row in range(1,90):
		for x in range(16,Coast.NX-1):
			var i := (RIM_STEPS-row)*Coast.NX+x
			var p := vertices[i]
			var cover := noise.get_noise_2d(p.x*.55+400,p.z*.55)
			var density := .16+.64*smoothstep(-.33,.31,cover)
			if rng.randf() > density*(1.-smoothstep(210,890,-p.z))*smoothstep(64,124,p.x):
				continue
			var u := rng.randf()
			var v := rng.randf()
			if u+v <= 1:
				p += (vertices[i+1]-p)*u+(vertices[i+Coast.NX]-p)*v
			else:
				p = vertices[i+Coast.NX+1]
				p += (vertices[i+Coast.NX]-p)*(1-u)+(vertices[i+1]-p)*(1-v)
			var grade := Vector2(vertices[i+1].y-vertices[i].y,(vertices[i+Coast.NX].y-vertices[i].y)*.4).length() / Coast.STEP
			if p.y < 1.4+2.8*absf(cover) or p.y > 162+cover*81 or grade > 1.04:
				continue
			var variant := Trees.FIR if rng.randf()<.58 else Trees.PINE
			if rng.randf() < .45*smoothstep(25,106,p.y):
				variant = Trees.WIND_PINE
			var basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*rng.randf_range(6.7,14.8))
			stands.get_or_add(variant,[]).append(Transform3D(basis,p))
	var woods := Node3D.new()
	woods.name = "HeadlandWoods"
	relief.add_child(woods)
	for variant: int in stands:
		var trees: Array = stands[variant]
		var crowns := MultiMeshInstance3D.new()
		crowns.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		crowns.multimesh = MultiMesh.new()
		crowns.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		crowns.multimesh.mesh = _distant[variant]
		crowns.multimesh.instance_count = trees.size()
		for i in trees.size():
			crowns.multimesh.set_instance_transform(i,trees[i])
		woods.add_child(crowns)

func follow(pos: Vector3, velocity: Vector3) -> void:
	_focus = pos
	var ahead := pos + Vector3(velocity.x,0,velocity.z).limit_length(Coast.TILE/LOOKAHEAD_SECONDS) * LOOKAHEAD_SECONDS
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
	patch.name = "NorthCoastGrove"
	patch.position = -sector.position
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
		var xf := Coast.tree_transform(sites[i],variant)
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
