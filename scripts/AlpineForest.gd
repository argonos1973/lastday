extends RefCounted
## Shared placement for the massif and mainland ridges. The forest pack keeps
## its two original indices and RNG stream; alpine variants never enter it.

const Mountain = preload("res://scripts/HighMountainZone.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const West = preload("res://scripts/WestTerrain.gd")
const North = preload("res://scripts/NorthTerrain.gd")
const JUNIPER := 6
const MODELS := {Trees.PINE: "Pine", Trees.WIND_PINE: "WindPine", Trees.FIR: "Fir", JUNIPER: "Juniper"}
const ASSETS := "res://assets/models/environment/pines/"
const WEST_CROWNS := "res://assets/models/environment/west_crowns.png"
const TIMBERLINE := 48.0
const MAX_SLOPE := 1.15
const CROWN_CENTER := .45
const DETAIL_EXIT := 42.0

var foothills := PackedVector3Array()
var heights: Dictionary[Vector3, float] = {}
var ground_normals: Dictionary[Vector3, Vector3] = {}
var pending_actions: Array[Dictionary] = []
var _meshes: Dictionary[int, ArrayMesh] = {}
var _crowns: Dictionary[int, ArrayMesh] = {}
var lod_cells: Array[Dictionary] = []
var _batches := {}
var _groves := FastNoiseLite.new()

static func crown_width(variant: int) -> float:
	return 1.86 if variant == JUNIPER else 1.16

static func trunk_radius(height: float) -> float:
	return maxf(.065, height * .022)

func _init() -> void:
	_groves.seed = GameConst.WORLD_SEED ^ 0x475256
	_groves.frequency = .038
	_groves.fractal_octaves = 2

# Collect before the ordinary MultiMeshes, interaction index and collision
# cells are built. At this point the northwest ground collider does not exist.
func replace(world, pos: Vector3, trunks: Array, data_only: bool) -> bool:
	if Mountain.blocks_vegetation(pos):
		return true
	var surface := Mountain._massif_surface(pos.x, pos.z)
	if surface.y > 0.0 and surface.y >= pos.y:
		pos.y = surface.y
		_plant(world, pos, surface, trunks, true, data_only)
		return true
	var hill: Dictionary = world._alpine_ridge_at(pos)
	if hill.is_empty():
		return false
	var dx: float = world._get_ground_height(pos + Vector3.RIGHT) - world._get_ground_height(pos - Vector3.RIGHT)
	var dz: float = world._get_ground_height(pos + Vector3.BACK) - world._get_ground_height(pos - Vector3.BACK)
	var peak: float = hill.height * (1.85 if hill.backdrop else 1.0)
	_plant(world, pos, Vector3(dx * .5, pos.y, dz * .5), trunks, true, data_only, pos.y / peak)
	return true

func crowded(world, pos: Vector3, spacing: float) -> bool:
	var key: Vector2i = world._tree_grid_key(pos)
	for cells: Dictionary in [world._tree_grid, world.get_meta(Trees.EXTRA, {})]:
		for x in range(key.x - 1, key.x + 2):
			for z in range(key.y - 1, key.y + 2):
				for entry in cells.get(Vector2i(x, z), []):
					if Vector2(pos.x - entry.pos.x, pos.z - entry.pos.z).length_squared() < spacing * spacing:
						return true
	return false

func _plant(world, pos: Vector3, surface: Vector3, trunks: Array, harvest: bool, data_only: bool, local_rise := 0.0) -> void:
	if North.route_clears_vegetation(pos):
		return
	var slope := Vector2(surface.x, surface.z).length()
	if slope > MAX_SLOPE or pos.y > 59 or world._is_inside_river_band(pos, 2.0):
		return
	if world._is_near_road(pos, 2.4) or world._is_near_house(pos, 3.0) or world._is_in_no_grass_area(pos, .65):
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2(pos.x, pos.z)) ^ GameConst.WORLD_SEED
	var patch := _groves.get_noise_2d(pos.x, pos.z)
	var exposure := clampf(maxf(pos.y / TIMBERLINE, local_rise), 0.0, 1.0)
	var shelter := 1.0 - smoothstep(.54, MAX_SLOPE, slope)
	var density := (1.0 - smoothstep(.38, 1.0, exposure)) * shelter
	var pine := rng.randf() < density * clampf(1.22 + patch * 1.60, .12, 1.0)
	if not pine or crowded(world, pos, lerpf(2.45, 4.75, exposure)):
		# Low spreading juniper in pockets of soil; not a harvestable or
		# helicopter obstacle, and never a render allocation on the server.
		if not data_only and rng.randf() < (.36 + patch) * (1.0 - smoothstep(44, 59, pos.y)):
			var normal := Vector3(-surface.x, 1, -surface.z).normalized()
			var basis := Basis(Quaternion(Vector3.UP, normal)) * Basis(Vector3.UP, rng.randf() * TAU)
			var size := rng.randf_range(.30, .67) * (1.0 - .35 * exposure)
			var spread := Vector3(rng.randf_range(1.1, 1.62), rng.randf_range(.62, .94), rng.randf_range(.8, 1.1))
			_queue(JUNIPER, Transform3D(basis.scaled_local(spread * size), pos))
		return
	var species := rng.randf() + patch * .22
	var variant := Trees.WIND_PINE if species < .08 + exposure * .55 else Trees.PINE
	if species > .48 + exposure * .40:
		variant = Trees.FIR
	var height := rng.randf_range(.68, 1.0) * lerpf(5.5, 1.7, exposure)
	var xf := Transform3D(Basis(Vector3.UP, rng.randf() * TAU).scaled(Vector3.ONE * height), pos)
	if harvest:
		world._register_batched_tree(variant, xf)
		if not data_only:
			ground_normals[pos] = Vector3(-surface.x, 1, -surface.z).normalized()
	else:
		var tree := Trees.register_extra(world, pos, variant, height)
		tree.id = world._tree_slot_id(pos)
		if not data_only:
			tree.mm_transform = xf
		world._register_tree_action(tree)
	trunks.append(pos)
	heights[pos] = height
	if not data_only:
		_queue(variant, xf)

func index_harvest(world) -> void:
	for tree in pending_actions:
		world._index_tree_action(tree, true)
	pending_actions.clear()

func scatter_pass(world, server_only: bool) -> Array:
	# Keep the original pass saplings and their harvest IDs. Infill only
	# after both forests and these small conifers occupy the shared grid.
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ 0x50415353
	var trunks := []
	for i in 1850:
		var p := Vector3(rng.randf_range(GameConst.WEST_SEAM + .1,-490),0,rng.randf_range(-188,204))
		if world.west_terrain.on_road(p,2.5) or _groves.get_noise_2d(p.x,p.z) < -.19:
			continue
		p.y = world._get_ground_height(p)
		if p.y > Mountain.DRY_HEIGHT + .01:
			continue
		_plant(world,p,Vector3.UP*p.y,trunks,true,server_only)
	index_harvest(world)
	var batches := []
	for i in maxi(2, world._forest_tree_meshes.size()):
		batches.append([])
	_fill_apron(world,trunks,batches,server_only)
	index_harvest(world)
	if not server_only:
		world._append_forest_multimeshes(batches)
		world._create_forest_collision(trunks)
	return trunks

func _fill_apron(world, trunks: Array, batches: Array, server_only: bool) -> void:
	var rng := RandomNumberGenerator.new()
	var woods := West.woodland_noise()
	# Overlap the original planting limit by ten metres, not a wildlife clamp.
	var end: float = -world.MAP_EXTENT * .98 + 10.0
	for z in range(int(GameConst.MOUNTAIN_NORTH),int(GameConst.MOUNTAIN_SOUTH),West.STEP):
		for x in range(int(GameConst.WEST_SEAM),int(end),West.STEP):
			rng.seed = hash(Vector2i(x,z)) ^ GameConst.WORLD_SEED
			var p := Vector3(x+rng.randf_range(.05,West.STEP-.05),0,z+rng.randf_range(.05,West.STEP-.05))
			var edge := minf(p.z-GameConst.MOUNTAIN_NORTH,GameConst.MOUNTAIN_SOUTH-p.z)
			if edge < 2.0:
				continue
			# Continue the western stands, thinning towards the older, shorter
			# forest. Vary the transition distance rather than planting a row.
			var patch := woods.get_noise_2d(p.x,p.z) + .42*_groves.get_noise_2d(p.x,p.z)
			var east := smoothstep(GameConst.WEST_SEAM,end,p.x + 52*patch)
			var density := lerpf(.72,.18,east) * lerpf(.16,1.0,smoothstep(-.59,.07,patch))
			if rng.randf() > density or crowded(world,p,West.ROOT_SPACING):
				continue
			if world._is_near_road(p,4.0) or world._is_inside_river_band(p,West.Course.BANK) \
					or world._is_near_house(p,3.0) or world._is_in_no_grass_area(p,1.0) \
					or world._is_near_wildlife_blocker(p,.6) or Mountain.blocks_vegetation(p):
				continue
			p.y = world._get_ground_height(p)
			var dx: float = world._get_ground_height(p+Vector3.RIGHT)-world._get_ground_height(p-Vector3.RIGHT)
			var dz: float = world._get_ground_height(p+Vector3.BACK)-world._get_ground_height(p-Vector3.BACK)
			var slope := Vector2(dx,dz).length()*.5
			if slope > .85 or p.y > TIMBERLINE:
				continue
			var exposure := smoothstep(.18,.8,slope + p.y/TIMBERLINE)
			var variant := Trees.FOREST
			var scale := lerpf(.78,1.45,pow(rng.randf(),.65)) * lerpf(1.0,.84,east)
			if rng.randf() < lerpf(.23,1.0,exposure):
				variant = Trees.WIND_PINE if rng.randf() < .15+exposure*.6 else (Trees.PINE if rng.randf() < .64 else Trees.FIR)
				scale = rng.randf_range(7.2,13.8)*lerpf(1.0,.48,exposure)
			elif rng.randf() < Trees.BIRCH_WEIGHT:
				variant = Trees.BIRCH
			var xf := West.tree_transform(Vector4(p.x,p.y,p.z,scale),variant)
			world._register_batched_tree(variant,xf,true)
			heights[p] = scale * Trees.TOP[variant]
			if not server_only:
				trunks.append(p)
				ground_normals[p] = Vector3(-dx,2,-dz).normalized()
				if variant < Trees.PINE:
					batches[variant].append(xf)
				else:
					_queue(variant,xf)

func scatter_massif(world, parent: Node3D, server_only: bool) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ 0x4D544E
	var trunks := []
	# Append a second pass only on the intermediate slopes. Its candidates
	# cannot move any previous ground, harvest or flight placements.
	const FIRST_PASS := 6800
	for i in FIRST_PASS + 4200:
		var x := rng.randf_range(-490.0, -220.0)
		var z := rng.randf_range(-490.0, -220.0)
		var surface := Mountain._massif_surface(x, z)
		if surface.y < 1.0 or surface.y > 59.0:
			continue
		if i >= FIRST_PASS and (surface.y < 14.0 or surface.y > 42.0):
			continue
		var p := Vector3(x, surface.y, z)
		if Mountain.blocks_vegetation(p) or world._get_ground_height(p) > p.y + .001:
			continue
		_plant(world, p, surface, trunks, false, server_only)
	if not server_only:
		flush(world, parent)
		world._create_forest_collision(trunks)

func _queue(variant: int, xf: Transform3D) -> void:
	if not _batches.has(variant):
		_batches[variant] = []
	_batches[variant].append(xf)

func mesh_for(variant: int) -> ArrayMesh:
	if _meshes.is_empty():
		var pack := (load(ASSETS + "alpine_pines.glb") as PackedScene).instantiate()
		var material := ShaderMaterial.new()
		material.shader = load("res://shaders/alpine_pine.gdshader")
		material.set_shader_parameter("atlas", load(ASSETS + "alpine_sprays.png"))
		material.set_shader_parameter("relief", load(ASSETS + "alpine_normals.png"))
		var distant := ShaderMaterial.new()
		distant.shader = material.shader
		distant.set_shader_parameter("atlas", load(ASSETS + "alpine_crowns.png"))
		distant.set_shader_parameter("distant", true)
		var row := 0
		for id in MODELS:
			var mesh: ArrayMesh = pack.get_node(MODELS[id]).mesh.duplicate()
			mesh.surface_set_material(0, material)
			_meshes[id] = mesh
			_crowns[id] = _juniper_crown(material) if id == JUNIPER else projected_crown(id, row, distant)
			row += 1
		pack.free()
	return _meshes[variant]

func crown_for(variant: int) -> ArrayMesh:
	if _crowns.has(variant):
		return _crowns[variant]
	if variant < Trees.PINE:
		# The two forests share the same Z-up pack, including at flight LOD.
		var material := ShaderMaterial.new()
		material.shader = load("res://shaders/alpine_pine.gdshader")
		material.set_shader_parameter("atlas", load(WEST_CROWNS))
		material.set_shader_parameter("distant", true)
		material.set_shader_parameter("pack_height", Trees.TOP[variant])
		_crowns[variant] = projected_crown(variant, variant, material)
	else:
		mesh_for(variant)
	return _crowns[variant]

# The squat shrubs are seen from above as often as from the side. Overlap
# sprays from the juniper tile in three whorls instead of crossing silhouettes.
static func _juniper_crown(material: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var index := 0
	for tier in 3:
		for i in 16:
			var angle := i * TAU / 16.0 + tier * 2.4
			var outward := Vector3(cos(angle), 0, sin(angle))
			var across := outward.cross(Vector3.UP)
			var base := Vector3.UP * (.12 * tier - .04)
			var reach := .64 + .083 * sin(i * 3.7 + tier) - .09 * tier
			var tip := outward * reach + Vector3.UP * (.43 + .24 * tier + .089 * cos(i * 2.4 + tier))
			var wing := across.rotated(base.direction_to(tip), sin(i * 2.1 + tier) * 1.0) * .27
			for uv: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
				st.set_uv(Vector2(.670, .670) + uv * .324)
				st.set_uv2(Vector2.ONE)
				st.set_normal((Vector3.UP + outward).normalized())
				st.add_vertex(tip.lerp(base, uv.y) + wing * (2.0 * uv.x - 1.0))
			for offset in [0, 1, 2, 0, 2, 3]:
				st.add_index(index + offset)
			index += 4
	st.generate_tangents()
	return st.commit()

# Match the three side projections and overhead view in BakeAlpineCrowns.
# Crop the vertical cards at the real tip so both LODs have the same height.
static func projected_crown(variant: int, row: int, material: Material) -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(material)
	var span := crown_width(variant)
	var pack := variant < Trees.PINE
	var atlas_size := Vector2(4,2 if pack else 4)
	var axis := Basis(Vector3.RIGHT,PI*.5) if pack else Basis.IDENTITY
	var height: float = Trees.TOP[variant]
	for i in 4:
		var overhead := i == 3
		var normal := Vector3.UP if overhead else Vector3.BACK.rotated(Vector3.UP, i * PI / 3.0)
		var right := Vector3.RIGHT if overhead else Vector3.UP.cross(normal)
		for corner: Vector2 in [Vector2.ZERO, Vector2.RIGHT, Vector2.ONE, Vector2.DOWN]:
			var uv := corner
			var p := right * (corner.x - .5) * span
			if overhead:
				p += Vector3(0, CROWN_CENTER, (corner.y - .5) * span)
			else:
				p.y = lerpf(1.0, -.09, corner.y)
				uv.y = .5 + (CROWN_CENTER - p.y) / span
			st.set_uv((Vector2(i, row) + uv) / atlas_size)
			st.set_normal(axis*normal)
			st.add_vertex(axis*p*height)
		for index in [0, 1, 2, 0, 2, 3]:
			st.add_index(i * 4 + index)
	st.generate_tangents()
	return st.commit()

func update_detail(focus: Vector3, cells: Array[Dictionary]) -> void:
	# Swap only the mesh. Felling and growth own the transforms in these
	# exact MultiMesh slots, even while a player is looking away.
	for cell in cells:
		var mm: MultiMesh = cell.mm
		var bounds: AABB = cell.bounds
		var distance_sq := focus.distance_squared_to(focus.clamp(bounds.position, bounds.end))
		if mm.mesh == cell.near_mesh:
			if distance_sq > cell.exit_sq:
				mm.mesh = cell.far_mesh
		elif distance_sq < cell.enter_sq:
			mm.mesh = cell.near_mesh

func flush(world, parent: Node3D) -> void:
	for variant: int in _batches:
		_draw_cells(world, parent, variant, _batches[variant])
	_batches.clear()

func add_ground_junipers(world, transforms: Array[Transform3D]) -> void:
	_draw_cells(world, world, JUNIPER, transforms, true)

func _draw_cells(world, parent: Node3D, variant: int, transforms: Array, ground_cover := false) -> void:
	var shrubs := variant == JUNIPER
	var cells: Array = world._spatial_instance_batches(transforms, 22.0 if ground_cover else 40.0, 512)
	for i in cells.size():
		var cell: Array = cells[i]
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = mesh_for(variant)
		mm.instance_count = cell.size()
		var bounds := AABB(transforms[cell[0]].origin, Vector3.ZERO)
		var tall := false
		for j in cell.size():
			var xf: Transform3D = transforms[cell[j]]
			tall = tall or xf.basis.y.length_squared() > 6.0 * 6.0
			mm.set_instance_transform(j, xf)
			bounds = bounds.expand(xf.origin)
			if not shrubs:
				var key: Vector2i = world._tree_mm_slot_key(xf.origin)
				world._tree_mm_slots.get_or_add(key, []).append([mm, j, xf])
		lod_cells.append({"mm": mm, "bounds": bounds, "near_mesh": mm.mesh, "far_mesh": _crowns[variant],
			"enter_sq": 12 * 12 if shrubs else 32 * 32, "exit_sq": 18 * 18 if shrubs else DETAIL_EXIT * DETAIL_EXIT})
		var node := MultiMeshInstance3D.new()
		node.name = ("MountainJuniperMM_" if shrubs else "MountainAlpineForestMM_") + "%d_%d" % [variant, i]
		node.multimesh = mm
		# Full-size conifers follow the same horizon as the neighbouring
		# mainland crowns. Keep the shorter range for alpine scrub and saplings.
		if not tall:
			node.visibility_range_end = 160.0 if shrubs else 390.0
			node.visibility_range_end_margin = 12.0
		if ground_cover:
			node.name = "CampJuniper_summit_%d" % i
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		parent.add_child(node)
		if not ground_cover:
			world._forest_multimesh_nodes.append(node)
			world._forest_multimesh_centers.append(bounds.get_center())
			world._forest_multimesh_radii.append(Vector2(bounds.size.x, bounds.size.z).length() * .5)
