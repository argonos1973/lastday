extends Node3D
## Close-range scanned forest-floor detail. Decorative only: no collision,
## saved state, network state or gameplay random stream.
const Flight = preload("res://scripts/FlightTrees.gd")
const West = preload("res://scripts/WestTerrain.gd")
const HighMountain = preload("res://scripts/HighMountainZone.gd")
const Cover = preload("res://scripts/ForestFloorCover.gd")
const Litter = preload("res://scripts/ForestLeafLitter.gd")

const CELL := Litter.CELL
const RADIUS := 1
const MARGIN := 6.0
const POOL_MAX := 40
const BUILD_USEC := 1200
const ASSET_ROOT := "res://assets/external/polyhaven/forest_floor/"
const SCAN_ASSETS := {
	"pine_roots": {
		"path": ASSET_ROOT + "pine_roots.glb",
		"embed": .027,
		"tone": Vector3(2.18, 1.94, 1.78),
	},
	"dry_branches": {
		"path": ASSET_ROOT + "dry_branches_medium_01.glb",
		"embed": -.034,
		"tone": Vector3(1.46, 1.32, 1.22),
	},
	"moss_rocks": {
		"path": ASSET_ROOT + "rock_moss_set_02.glb",
		"embed": .144,
		"tone": Vector3(1.27, 1.33, 1.14),
	},
}
const ROCK_TYPES := ["rock_moss_set_02_rock08", "rock_moss_set_02_rock09", "rock_moss_set_02_rock12"]
const SCAN_TYPES := {
	"pine_roots_a": true, "pine_roots_b": true,
	"dry_branches_medium_01_b": true, "dry_branches_medium_01_c": true,
	"rock_moss_set_02_rock08": true, "rock_moss_set_02_rock09": true, "rock_moss_set_02_rock12": true,
}

var world: Node3D
var chunks: Dictionary = {}
var _forage_cells := {}
var pending: Array[Vector2i] = []
var job: Dictionary = {}
var meshes: Dictionary = {}
var materials: Dictionary = {}
var _radii := {}
var last_cell := Vector2i.MAX
var last_quality := -1.0
var _pool: Array[MultiMeshInstance3D] = []

func setup(source: Node3D) -> void:
	world = source
	# Reserve the original sites, not the set of pickups still visible on
	# each visit. Only choppable trunks need detail at the action itself.
	for action in world.world_actions_by_id.values():
		if is_instance_valid(action) and action.action_type != "fell_tree":
			_forage_cells.get_or_add(West.forage_cell(action.position), []).append(action.position)
	for p: Vector3 in world._spawn_zones:
		_forage_cells.get_or_add(West.forage_cell(p), []).append(p)
	for entry: Dictionary in world._mushroom_regrow.values():
		_forage_cells.get_or_add(West.forage_cell(entry.pos), []).append(entry.pos)
	_build_library()
	for type: String in meshes:
		var box: AABB = meshes[type].get_aabb()
		var extent := box.position.abs().max(box.end.abs())
		_radii[type] = Vector2(extent.x, extent.z).length()

func tree_changed(p: Vector3) -> void:
	# Keep the old batch visible until its replacement is complete. A cut
	# must not briefly clear a whole cell of ferns and stones.
	var point := Vector2(p.x, p.z)
	for key: Vector2i in chunks:
		if not pending.has(key) and Rect2(Vector2(key) * CELL, Vector2.ONE * CELL).grow(MARGIN).has_point(point):
			pending.push_front(key)
	if not job.is_empty() and Rect2(Vector2(job.key) * CELL, Vector2.ONE * CELL).grow(MARGIN).has_point(point):
		job.clear()

func update_focus(focus: Vector3, quality: float) -> void:
	if not focus.is_finite():
		return
	var q := clampf(quality, .25, 1.0)
	var cell := Vector2i(floori(focus.x / CELL), floori(focus.z / CELL))
	var rebuild := not is_equal_approx(q, last_quality)
	if rebuild or cell != last_cell:
		last_quality = q
		last_cell = cell
		_plan(cell, rebuild)
	_process_pending(BUILD_USEC)

func _plan(cell: Vector2i, rebuild: bool) -> void:
	var keys: Array[Vector2i] = []
	for x in range(cell.x - RADIUS, cell.x + RADIUS + 1):
		for z in range(cell.y - RADIUS, cell.y + RADIUS + 1):
			keys.append(Vector2i(x, z))
	keys.sort_custom(func(a: Vector2i, b: Vector2i) -> bool:
		return Vector2(a - cell).length_squared() < Vector2(b - cell).length_squared()
	)
	var wanted := {}
	for key: Vector2i in keys:
		wanted[key] = true
	for key: Vector2i in chunks.keys():
		if not wanted.has(key):
			_release_chunk(chunks[key])
			chunks.erase(key)
	var refresh := pending
	pending = []
	for key: Vector2i in keys:
		if rebuild or not chunks.has(key) or refresh.has(key):
			pending.append(key)
	if rebuild or (not job.is_empty() and not pending.has(job.key)):
		job.clear()

func _process_pending(budget_usec: int) -> void:
	var started := Time.get_ticks_usec()
	while Time.get_ticks_usec() - started < budget_usec:
		if job.is_empty():
			if pending.is_empty():
				return
			_start_job(pending[0])
		if not _process_job_slice():
			_finish_job()
		if job.is_empty() and pending.is_empty():
			return

func _start_job(key: Vector2i) -> void:
	var minimum := Vector2(key.x * CELL - MARGIN, key.y * CELL - MARGIN)
	var maximum := minimum + Vector2.ONE * (CELL + MARGIN * 2.0)
	var first := West.forage_cell(Vector3(minimum.x, 0, minimum.y))
	var last := West.forage_cell(Vector3(maximum.x, 0, maximum.y))
	var sites := PackedVector2Array()
	var bounds := Rect2(minimum, maximum - minimum)
	var sources := [_forage_cells]
	# The survey also reserves western mushrooms while unloaded or regrowing.
	if world.west_terrain != null:
		sources.append(world.west_terrain.mushrooms)
	for map: Dictionary in sources:
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				for site: Vector3 in map.get(Vector2i(x,z), []):
					var point := Vector2(site.x, site.z)
					if bounds.has_point(point):
						sites.append(point)
	var entries := Cover.nearby_trees(world, minimum, maximum)
	var trunks := PackedVector2Array()
	for tree: Dictionary in entries:
		trunks.append(Vector2(tree.pos.x, tree.pos.z))
	job = {
		"key": key,
		"entries": entries,
		"trunks": trunks,
		"index": 0,
		"groups": {},
		"sites": sites,
	}

func _process_job_slice() -> bool:
	var entries: Array = job.entries
	if job.index >= entries.size():
		return false
	_process_tree(entries[job.index])
	job.index += 1
	return true

func _finish_job() -> void:
	var key: Vector2i = job.key
	if chunks.has(key):
		_release_chunk(chunks[key])
	var nodes: Array = []
	var cell_centre := Vector3((float(key.x) + .5) * CELL, 0.0, (float(key.y) + .5) * CELL)
	for group_key: String in job.groups:
		var instances: Array = job.groups[group_key]
		var type := group_key.trim_suffix("#west")
		var node := _acquire_node()
		node.name = "FloorDetail_%s_%d_%d" % [group_key.replace("#", "_"), key.x, key.y]
		node.position = cell_centre
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = meshes[type]
		mm.use_colors = type == "curled"
		mm.instance_count = instances.size()
		for i in instances.size():
			var local: Transform3D = instances[i][0]
			local.origin -= cell_centre
			mm.set_instance_transform(i, local)
			if mm.use_colors:
				mm.set_instance_color(i, instances[i][1])
		node.multimesh = mm
		if materials.has(type):
			node.material_override = materials[type]["west" if group_key.ends_with("#west") else "flat"]
		node.visible = true
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		node.visibility_range_end = 28.0
		nodes.append(node)
	chunks[key] = nodes
	pending.erase(key)
	job.clear()

func _acquire_node() -> MultiMeshInstance3D:
	if not _pool.is_empty():
		return _pool.pop_back()
	var node := MultiMeshInstance3D.new()
	add_child(node)
	return node

func _release_chunk(nodes: Array) -> void:
	for node: MultiMeshInstance3D in nodes:
		node.visible = false
		node.multimesh = null
		node.material_override = null
		if _pool.size() < POOL_MAX:
			_pool.append(node)
		else:
			node.queue_free()

func _inside_cell(p: Vector3, key: Vector2i) -> bool:
	var x0 := key.x * CELL
	var z0 := key.y * CELL
	return p.x >= x0 and p.x < x0 + CELL and p.z >= z0 and p.z < z0 + CELL

func _process_tree(entry: Dictionary) -> void:
	var p: Vector3 = entry.pos
	var variant := int(entry.get("variant_idx", Flight.FOREST))
	var pine := variant >= Flight.PINE
	var height := Cover.tree_height(entry, variant)
	if height < 3.0 or variant == 2:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2(p.x, p.z)) ^ 0xF1005
	var yaw := rng.randf_range(0.0, TAU)

	# Both scans have their thick end on +X. B forks off-centre. Bury
	# those ends in the trunk and spread the fine ends across the slope.
	if pine or rng.randf() < smoothstep(4.5, 13.0, height) * .72:
		var felled: bool = world._felled_tree_positions.has(world._tree_mm_slot_key(p))
		var count := 2 + int(height > 10.0 and rng.randf() < .54)
		for i in count:
			var angle := yaw + i * 2.4 + rng.randf_range(-.34, .34)
			var fork := rng.randf() < .47
			var size := rng.randf_range(.94, 1.27) * clampf(height / 9.6, .52, 1.26)
			if felled:
				continue # keep the remaining per-tree draws identical
			var offset := Vector3(-.48, 0, .14) if fork else Vector3(-.54, 0, -.01)
			var mid := p + offset.rotated(Vector3.UP, angle) * size
			_place("pine_roots_b" if fork else "pine_roots_a", mid, angle, size)

	for i in rng.randi_range(0, 3):
		var branch := p + _offset(rng, .75, 4.35)
		var type := "dry_branches_medium_01_b" if rng.randf() < .5 else "dry_branches_medium_01_c"
		_place(type, branch, rng.randf_range(0, TAU), rng.randf_range(.54, 1.12))

	# Small colonies share a damp spot with mossy stones. Leave open ground
	# between colonies instead of scattering single plants at equal density.
	for spot_index in rng.randi_range(2, 4):
		var spot := p + _offset(rng, .9, 3.8)
		if rng.randf() < (.50 if pine else .60):
			for i in rng.randi_range(4, 8):
				var plant := spot + _offset(rng, .08, 1.1)
				_place("fern%d" % rng.randi_range(0, 1), plant, rng.randf_range(0, TAU), rng.randf_range(.60, 1.64), -.012)
		if rng.randf() < .35:
			var size := rng.randf_range(.24, .49)
			for i in rng.randi_range(2, 5):
				var stone := spot + _offset(rng, 0, .76)
				var rock: String = ROCK_TYPES[rng.randi_range(0, ROCK_TYPES.size() - 1)]
				_place(rock, stone, rng.randf_range(0, TAU), size if i == 0 else size * rng.randf_range(.21, .73))

	# The old forest already has streamed litter. Only extend it past the
	# apron, in windrows rather than a uniform ring of loose leaves.
	if p.x < GameConst.WEST_SEAM:
		for drift in rng.randi_range(1, 2 if pine else 4):
			var centre := p + _offset(rng, .52, 3.35)
			for i in rng.randi_range(4, 9):
				var leaf := centre + _offset(rng, 0, .8)
				var tint := Color(.89, .86, .70) * rng.randf_range(.59, 1.12)
				tint.a = 1.0
				_place("curled", leaf, rng.randf_range(0, TAU), rng.randf_range(.68, 1.36), .018, tint)

func _offset(rng: RandomNumberGenerator, low: float, high: float) -> Vector3:
	return Vector3.RIGHT.rotated(Vector3.UP, rng.randf_range(0.0, TAU)) * rng.randf_range(low, high)

func _available(p: Vector3, radius: float, bulky: bool) -> bool:
	if not world._can_place_forest_floor(p, radius) or world._in_pass_cut(p, radius):
		return false
	if HighMountain.blocks_vegetation(p, radius) or (p.x > GameConst.WEST_SEAM and radius > .5 and world._is_near_road(p, radius)):
		return false
	if world._inside_city_base(p, radius) or world.SouthValley.on_road(p, radius) or world.SouthValley.farm_clearing(p):
		return false
	if p.x > 460.0 and p.x <= world.MAP_EXTENT and world.Coast.Landscape.mainland_sand_weight(p) > .27:
		return false
	var clearance := .42 + radius
	var point := Vector2(p.x, p.z)
	if world.Coast.BOUNDS.has_point(point) and not world._can_place_ground_vegetation(p, .8, true):
		return false
	for item: Vector2 in job.sites:
		if point.distance_squared_to(item) < clearance * clearance:
			return false
	if bulky:
		# Leave the flare of nearby trunks exposed, even if a colony belongs
		# to a different tree across a cell boundary.
		clearance = 1.0 + radius
		for trunk: Vector2 in job.trunks:
			if point.distance_squared_to(trunk) < clearance * clearance:
				return false
	return true

func _place(type: String, p: Vector3, rotation: float, size: float, lift := 0.0, tint := Color.WHITE) -> void:
	if not _inside_cell(p, job.key) or not meshes.has(type):
		return
	# Cull after drawing the complete candidate. Lower presets keep a
	# subset of the exact same positions, including across cell boundaries.
	if last_quality < 1.0 and (hash(p) & 65535) > 65535.0 * last_quality:
		return
	var fern := type.begins_with("fern")
	if not _available(p, _radii[type] * size, fern or type.begins_with("rock_")):
		return
	var ground := _surface_y(p)
	if is_instance_valid(world._near_ground_cover):
		var cell := Vector2i((Vector2(p.x, p.z) / world.LAKE_ROCK_GRID).floor())
		if world._near_ground_cover.grass_surface.get(cell, -INF) > ground + .04:
			return
	var scan_west := materials.has(type) and world._west_landscape != null and West.contains(p)
	var group_type := type + ("#west" if scan_west else "")
	var basis := Basis(Vector3.UP, rotation)
	if not scan_west and not fern:
		var step := .12 if type == "curled" else .38
		var dx := _surface_y(p + Vector3.RIGHT * step) - _surface_y(p - Vector3.RIGHT * step)
		var dz := _surface_y(p + Vector3.BACK * step) - _surface_y(p - Vector3.BACK * step)
		var normal := Vector3(-dx, step * 2.0, -dz).normalized()
		if normal.y < .72:
			return
		basis = Basis(Quaternion(Vector3.UP, normal)) * basis
	var transform := Transform3D(basis.scaled(Vector3.ONE * size), Vector3(p.x, ground + lift, p.z))
	job.groups.get_or_add(group_type, []).append([transform, tint])

func _surface_y(p: Vector3) -> float:
	# Never probe dynamic colliders: a player or dropped log must not lift
	# a regenerated root off the terrain.
	return world._cover_surface_y(p, world._get_ground_height(p))

func _build_library() -> void:
	var scan_shader: Shader = load("res://shaders/forest_floor_scan.gdshader")
	for asset: String in SCAN_ASSETS:
		var def: Dictionary = SCAN_ASSETS[asset]
		var packed := load(def.path) as PackedScene
		if packed == null:
			push_warning("Forest floor scan missing: " + def.path)
			continue
		var scene := packed.instantiate()
		for instance: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
			var type := str(instance.name)
			if not SCAN_TYPES.has(type):
				continue
			var mesh := instance.mesh
			if mesh == null or mesh.get_surface_count() != 1:
				continue
			var old := instance.get_active_material(0) as StandardMaterial3D
			if old == null:
				continue
			var flat := ShaderMaterial.new()
			flat.shader = scan_shader
			flat.set_shader_parameter("wood", old.albedo_texture)
			flat.set_shader_parameter("relief", old.normal_texture)
			flat.set_shader_parameter("embed", def.embed)
			flat.set_shader_parameter("tone", def.tone)
			meshes[type] = mesh
			materials[type] = {"flat": flat}
			if world._west_landscape != null:
				var western := flat.duplicate() as ShaderMaterial
				var ground: ShaderMaterial = world._west_landscape.ground_material
				for param in ["survey", "survey_origin", "grid_step"]:
					western.set_shader_parameter(param, ground.get_shader_parameter(param))
				western.set_shader_parameter("conform_to_survey", true)
				materials[type].west = western
		scene.free()
	_build_card_meshes()

func _build_card_meshes() -> void:
	var card_shader: Shader = load("res://shaders/forest_floor_card.gdshader")
	var fern_material := ShaderMaterial.new()
	fern_material.shader = card_shader
	fern_material.set_shader_parameter("leaf_card", load(ASSET_ROOT + "fern_atlas.webp"))
	meshes["fern0"] = _make_fern(0, fern_material)
	meshes["fern1"] = _make_fern(1, fern_material)
	meshes["curled"] = Litter.leaf_mesh()

func _make_fern(shape: int, mat: Material) -> ArrayMesh:
	var rng := RandomNumberGenerator.new()
	rng.seed = shape + 1801
	var strips := [Rect2(.085, .11, .15, .84), Rect2(.31, .02, .147, .751), Rect2(.715, .101, .126, .80)]
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	st.set_material(mat)
	for f in (10 if shape == 0 else 7):
		var rect: Rect2 = strips[rng.randi_range(0, 2)]
		var yaw := f * 2.39996 + rng.randf_range(-.22, .22)
		var ray := Vector3(cos(yaw), 0, sin(yaw))
		var side := ray.cross(Vector3.UP)
		var reach := rng.randf_range(.24, .42) if f < 6 else rng.randf_range(.12, .23)
		var tip := rng.randf_range(.05, .19) if f < 6 else rng.randf_range(.21, .34)
		var length := Vector2(reach, tip).length()
		var arch := rng.randf_range(.065, .155)
		var roll := rng.randf_range(-.43, .43)
		var pigment := Color(.99, 1.16, .87).lerp(Color(1.45, 1.46, .82), rng.randf())
		for j in 5:
			for uv: Vector2 in [Vector2(0, 0), Vector2(0, 1), Vector2(1, 1), Vector2(0, 0), Vector2(1, 1), Vector2(1, 0)]:
				var t := (j + uv.y) / 5.0
				var l := (uv.x - .5) * length * .255
				var center := ray * (.013 + reach * pow(t, 1.23)) + Vector3.UP * (tip * t + arch * sin(t * PI))
				st.set_color(pigment * lerpf(.41, 1.28, smoothstep(.0, .75, t)))
				st.set_normal((Vector3.UP - (tip + arch * PI * cos(t * PI)) * ray - side * roll).normalized())
				st.set_uv(rect.position + rect.size * Vector2(uv.x, 1.0 - t))
				st.add_vertex(center + side * l + Vector3.UP * (l * roll))
	st.index()
	return st.commit()
