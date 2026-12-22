extends RefCounted
## Low curled leaves supplement the canopy texture at walking distance.
const Cache := preload("res://scripts/CloudLitterCache.gd")
const Graphics := preload("res://scripts/GraphicsSettings.gd")

# Only the offline baker and small reference scenes need all cells at once.
static func build(world: Node3D, trees: Array) -> void:
	var batches := await _place_clusters(world, trees, _cluster_count())
	var mesh := _leaf_mesh()
	var material := _leaf_material()
	var distance := _draw_distance()
	var slice_start := Time.get_ticks_usec()
	for key: Vector2i in batches:
		if Time.get_ticks_usec()-slice_start >= 10000:
			await world.get_tree().process_frame
			slice_start=Time.get_ticks_usec()
		_add_batch(world,key,mesh,material,distance,batches[key])

static func _add_batch(world: Node3D, key: Vector2i, mesh: Mesh, material: ShaderMaterial, distance: float,
		instances: Array, buffer := PackedFloat32Array()) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.name="ForestLeafLitter_%s_%s"%[key.x,key.y]
	node.position=Vector3((key.x+.5)*CELL,0,(key.y+.5)*CELL)
	node.multimesh=MultiMesh.new()
	node.multimesh.transform_format=MultiMesh.TRANSFORM_3D
	node.multimesh.use_colors=true
	node.multimesh.mesh=mesh
	if not buffer.is_empty():
		node.multimesh.instance_count = buffer.size() / Cache.FLOATS_PER_INSTANCE
		node.multimesh.buffer = buffer
	else:
		node.multimesh.instance_count=instances.size()
		for i in instances.size():
			var transform: Transform3D=instances[i][0]
			transform.origin-=node.position
			node.multimesh.set_instance_transform(i,transform)
			node.multimesh.set_instance_color(i,instances[i][1])
	node.material_override=material
	node.cast_shadow=GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.visibility_range_end=distance
	world.add_child(node)
	return node

static func _leaf_mesh() -> ArrayMesh:
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	# Five broadleaf silhouettes (beach, oak, birch, aspen, linden-like)
	# cycle through the seven leaves of each cluster so every cluster mixes
	# shapes like real leaf litter. Local space: z+ is the tip, z- the stem.
	var outlines := [
		[Vector3(0,.004,-.115),Vector3(.026,.008,-.07),Vector3(.05,.012,-.01),Vector3(.042,.015,.05),Vector3(0,.018,.118),Vector3(-.042,.015,.05),Vector3(-.05,.012,-.01),Vector3(-.026,.008,-.07)],
		[Vector3(0,.005,-.105),Vector3(.032,.009,-.075),Vector3(.055,.013,-.025),Vector3(.052,.016,.03),Vector3(.032,.019,.085),Vector3(0,.02,.118),Vector3(-.032,.019,.085),Vector3(-.052,.016,.03),Vector3(-.055,.013,-.025),Vector3(-.032,.009,-.075)],
		[Vector3(0,.004,-.11),Vector3(.035,.008,-.085),Vector3(.062,.011,-.045),Vector3(.038,.014,-.015),Vector3(.065,.017,.025),Vector3(.04,.02,.06),Vector3(0,.021,.115),Vector3(-.04,.02,.06),Vector3(-.065,.017,.025),Vector3(-.038,.014,-.015),Vector3(-.062,.011,-.045),Vector3(-.035,.008,-.085)],
		[Vector3(0,.004,-.10),Vector3(.048,.009,-.055),Vector3(.06,.013,.005),Vector3(.028,.017,.095),Vector3(0,.019,.115),Vector3(-.028,.017,.095),Vector3(-.06,.013,.005),Vector3(-.048,.009,-.055)],
		[Vector3(0,.004,-.12),Vector3(.018,.007,-.08),Vector3(.03,.011,-.02),Vector3(.026,.015,.04),Vector3(0,.018,.12),Vector3(-.026,.015,.04),Vector3(-.03,.011,-.02),Vector3(-.018,.007,-.08)]
	]
	# Per-outline UV bounds so the procedural veins fit every silhouette.
	var uv_bounds: Array = []
	for o: Array in outlines:
		var minx := INF
		var maxx := -INF
		var minz := INF
		var maxz := -INF
		for p: Vector3 in o:
			minx = minf(minx, p.x)
			maxx = maxf(maxx, p.x)
			minz = minf(minz, p.z)
			maxz = maxf(maxz, p.z)
		uv_bounds.append([minx, maxx, minz, maxz])
	# Dried broadleaf tones cycle through the seven leaves of each cluster:
	# every cluster mixes dark umber, chestnut, straw, olive and russet like
	# real litter under the game's broadleaf trees. Vertex colors multiply
	# the per-instance tint, so clusters still vary in overall warmth.
	var leaf_tones := [
		Color(.34,.19,.09),Color(.50,.32,.14),Color(.60,.47,.23),
		Color(.42,.40,.18),Color(.56,.28,.11),Color(.64,.54,.32)
	]
	# Seven overlapping leaves per instance give a readable bed without seven
	# times as many terrain probes or instance transforms.
	for leaf in range(7):
		var outline: Array = outlines[leaf % outlines.size()]
		var bounds: Array = uv_bounds[leaf % outlines.size()]
		var angle := float(leaf)*2.399963
		var offset := Vector3(cos(angle),0,sin(angle))*.18*sqrt(float(leaf)/6.0)
		# Per-leaf yaw plus a small deterministic tilt so litter is not flat.
		var leaf_basis := Basis.from_euler(Vector3(sin(float(leaf)*2.13)*.28,angle,cos(float(leaf)*1.71)*.28))
		var leaf_scale := .60 + .42*float((leaf*37)%11)/10.0
		var lift := Vector3.UP*float(leaf%3)*.003
		var tone: Color = leaf_tones[leaf % leaf_tones.size()]*(.90+.10*float((leaf*13)%5)/4.0)
		for i in range(outline.size()):
			var a: Vector3 = outline[i]
			var b: Vector3 = outline[(i+1)%outline.size()]
			for raw: Vector3 in [Vector3(0,.02,0),b,a]:
				var u := clampf((raw.x-bounds[0])/(bounds[1]-bounds[0]),0.0,1.0)
				var v := clampf((raw.z-bounds[2])/(bounds[3]-bounds[2]),0.0,1.0)
				st.set_uv(Vector2(u,v))
				st.set_color(tone)
				st.add_vertex(leaf_basis*(raw*leaf_scale)+offset+lift)
	st.generate_normals()
	st.index()
	return st.commit()

static func _leaf_material() -> ShaderMaterial:
	var shader := Shader.new()
	shader.code = """shader_type spatial;
render_mode cull_disabled;
varying vec4 tint;
void vertex(){
 tint=COLOR;
 if (!OUTPUT_IS_SRGB) tint.rgb*=tint.rgb;
}
void fragment(){
 float vein=1.0-smoothstep(.012,.035,abs(UV.x-.5));
 float ribs=pow(max(0.0,cos((UV.y-abs(UV.x-.5)*.65)*85.0)),16.0);
 ALBEDO=tint.rgb*mix(.75,1.15,UV.y)+vec3(.06,.035,.012)*(vein+ribs*.3);
 ROUGHNESS=.94;
}
"""
	var material := ShaderMaterial.new()
	material.shader = shader
	return material

# Only 55 m of curled leaves are visible. Index each source against every
# 16 m cell its 4 m crown can reach, preserving the original tree order.
# The continuous forest floor texture still covers the entire map.
const CELL := 16.0
const CROWN := 4.0
const VISIBLE := 55.0
# Include half a cell diagonal, up to 12 m of camera orbit and the 6 m
# between focus refreshes. The extra 24 m are prepared while travelling.
const WARM_RADIUS := 85.0
const PREFETCH_RADIUS := WARM_RADIUS + 24.0
const RELEASE_RADIUS := PREFETCH_RADIUS + 24.0

var _world: Node3D
var _mesh: ArrayMesh
var _material: ShaderMaterial
var _clusters: int
var _distance: float
var _cached := false
var _sources := {}
var _resident := {}
var _pending: Array[Vector2i] = []
var _centre := Vector2.INF
var _previous_focus := Vector2.INF
var _placement: Placement
var _current := Vector2i.MAX
var _tree_index := 0
var _candidate_index := 0
var _rng := RandomNumberGenerator.new()

static func _cluster_count() -> int:
	return maxi(1, roundi(72.0 * Graphics.vegetation_density_factor()))

static func _draw_distance() -> float:
	return Graphics.cloud_arg_float("--cloud-litter-distance", 32.0, 15.0, VISIBLE) if Graphics.cloud_mode() else VISIBLE

static func _cell(x: float, z: float) -> Vector2i:
	return Vector2i(floori(x / CELL), floori(z / CELL))

func setup(world: Node3D, trees: Array) -> void:
	_world = world
	_mesh = _leaf_mesh()
	_material = _leaf_material()
	_clusters = _cluster_count()
	_distance = _draw_distance()
	# A sidecar supplies native buffers instead of source trees. Neither
	# path should create thousands of distant nodes before the first frame.
	if Graphics.cloud_mode():
		var path := OS.get_environment("LD_CLOUD_LITTER_CACHE")
		if path.is_empty():
			path = OS.get_executable_path().get_base_dir().path_join(Cache.FILE_NAME)
		if FileAccess.file_exists(path):
			_sources = Cache.read_cells(path, Cache.layout_key(world, trees, _clusters))
			if not _sources.is_empty():
				_cached = true
				print("[LITTER] cache hit cells=", _sources.size())
				return
			push_warning("[LITTER] Incompatible cache; streaming nearby cells")
	_placement = Placement.new(world, true)
	for tree: Vector3 in trees:
		var low := _cell(tree.x-CROWN, tree.z-CROWN)
		var high := _cell(tree.x+CROWN, tree.z+CROWN)
		for x in range(low.x,high.x+1):
			for z in range(low.y,high.y+1):
				var key := Vector2i(x,z)
				if not _sources.has(key):
					_sources[key] = []
				_sources[key].append(tree)

func _distance_squared(key: Vector2i) -> float:
	return _centre.distance_squared_to((Vector2(key)+Vector2(.5,.5))*CELL)

func _refresh(centre: Vector2) -> void:
	_centre = centre
	# Don't keep collecting RIDs of unloaded tree colliders and actors.
	if _placement != null and not _placement.excluded.is_empty():
		_placement.excluded.clear()
		_placement.query.exclude = _placement.excluded
	for key: Vector2i in _resident.keys():
		if _distance_squared(key) > RELEASE_RADIUS*RELEASE_RADIUS:
			if is_instance_valid(_resident[key]):
				_resident[key].queue_free()
			_resident.erase(key)
	_pending.clear()
	var origin := _cell(centre.x,centre.y)
	var steps := ceili(PREFETCH_RADIUS/CELL)
	for x in range(origin.x-steps,origin.x+steps+1):
		for z in range(origin.y-steps,origin.y+steps+1):
			var key := Vector2i(x,z)
			if _sources.has(key) and not _resident.has(key) and _distance_squared(key) <= PREFETCH_RADIUS*PREFETCH_RADIUS:
				_pending.append(key)
	_pending.sort_custom(func(a: Vector2i,b: Vector2i) -> bool: return _distance_squared(a) > _distance_squared(b))

func has_visible_pending() -> bool:
	return not _pending.is_empty() and _distance_squared(_pending.back()) <= WARM_RADIUS*WARM_RADIUS

func update_focus(focus: Vector3, budget_us := 0) -> void:
	var point := Vector2(focus.x,focus.z)
	if not point.is_finite():
		return
	# At 6 m/s the camera moves 0.2 m per frame at 30 FPS, or 0.6 m at
	# 10 FPS. Keep the work per metre similar without a spike on teleports.
	var stride := point.distance_to(_previous_focus)
	_previous_focus = point
	var moved := point.distance_squared_to(_centre) >= 36.0
	if not moved and _pending.is_empty():
		return
	if budget_us <= 0:
		budget_us = roundi(clampf(stride*6000.0,1200.0,3600.0))
	var deadline := Time.get_ticks_usec() + budget_us
	if moved:
		_refresh(point)
	# A dense cell may span many frames. Resume the exact RNG draw on the
	# next tick. A teleport can discard partial work without attaching it.
	while not _pending.is_empty() and Time.get_ticks_usec() < deadline:
		var key: Vector2i = _pending.back()
		if _cached:
			_resident[key] = _add_batch(_world, key, _mesh, _material, _distance, [], _sources[key])
			_pending.pop_back()
			continue
		if _current != key:
			_current = key
			_tree_index = 0
			_candidate_index = 0
			_placement.instances.clear()
		var sources: Array = _sources[key]
		while _tree_index < sources.size():
			var tree: Vector3 = sources[_tree_index]
			if _candidate_index == 0:
				_rng.seed = hash(tree)^0x1EAFF
			while _candidate_index < _clusters:
				if _candidate_index % 4 == 0 and Time.get_ticks_usec() >= deadline:
					return
				_placement.sample(_world,tree,_rng,key)
				_candidate_index += 1
			_tree_index += 1
			_candidate_index = 0
		var instances := _placement.instances
		_resident[key] = null if instances.is_empty() else _add_batch(_world,key,_mesh,_material,_distance,instances)
		_pending.pop_back()
		_current = Vector2i.MAX

# The reference and streaming paths share all seven draws and ground tests.
static func _place_clusters(world: Node3D, trees: Array, cluster_count: int) -> Dictionary:
	var placement := Placement.new(world, false)
	var slice_start := Time.get_ticks_usec()
	var rng := RandomNumberGenerator.new()
	for tree: Vector3 in trees:
		if Time.get_ticks_usec()-slice_start >= 10000:
			await world.get_tree().process_frame
			slice_start=Time.get_ticks_usec()
		rng.seed=hash(tree)^0x1EAFF
		for i in range(cluster_count):
			placement.sample(world,tree,rng,Vector2i.MAX)
	return placement.batches

class Placement:
	var analytic := Graphics.cloud_mode()
	var query := PhysicsRayQueryParameters3D.new()
	var supports := {}
	var streaming: bool
	var excluded: Array[RID] = []
	var batches := {}
	var instances := []

	func _init(world: Node3D, deferred_sampling: bool) -> void:
		streaming = deferred_sampling
		if analytic:
			return
		query.collision_mask = 1
		if streaming:
			# Keep the original static surfaces. Newly spawned characters,
			# dropped loot, shelters and nearby tree colliders must never lift
			# a regenerated leaf onto a moving body, a roof or a tree trunk.
			for body: StaticBody3D in world.find_children("*","StaticBody3D",true,false):
				if body.collision_layer & 1 and not body.is_in_group("prop_collision"):
					supports[body.get_rid()] = true
		else:
			for prop in world.get_tree().get_nodes_in_group("prop_collision"):
				if prop is CollisionObject3D:
					excluded.append(prop.get_rid())
			query.exclude = excluded

	func sample(world: Node3D, tree: Vector3, rng: RandomNumberGenerator, cell: Vector2i) -> void:
		var angle := rng.randf_range(0,TAU)
		var pos := tree+Vector3(cos(angle),0,sin(angle))*rng.randf_range(.3,CROWN)
		var yaw := rng.randf_range(0,TAU)
		var scale_value := rng.randf_range(.65,1.3)
		var color := Color(rng.randf_range(.86,1.0),rng.randf_range(.82,1.0),rng.randf_range(.76,1.0))
		var key := Vector2i(floori(pos.x/CELL),floori(pos.z/CELL))
		if streaming and key != cell:
			return
		if not world._can_place_forest_floor(pos):
			return
		var ground: float = world._get_ground_height(pos)
		var hit := {}
		if not analytic:
			query.from = Vector3(pos.x,ground+35,pos.z)
			query.to = Vector3(pos.x,ground-35,pos.z)
			var space := world.get_world_3d().direct_space_state
			hit = space.intersect_ray(query)
			while streaming and not hit.is_empty() and not supports.has(hit.rid):
				excluded.append(hit.rid)
				query.exclude = excluded
				hit = space.intersect_ray(query)
		var normal: Vector3
		if not hit.is_empty():
			pos.y = world._cover_surface_y(pos,hit.position.y) + .018
			normal = hit.normal
		else:
			# Cloud sessions and isolated previews without a physics surface.
			pos.y = world._cover_surface_y(pos,ground) + .018
			var dx: float = (world._get_ground_height(pos+Vector3(.15,0,0))-world._get_ground_height(pos-Vector3(.15,0,0)))/.3
			var dz: float = (world._get_ground_height(pos+Vector3(0,0,.15))-world._get_ground_height(pos-Vector3(0,0,.15)))/.3
			normal = Vector3(-dx,1,-dz).normalized()
		if normal.y < .64:
			return
		var basis := Basis(Quaternion(Vector3.UP,normal))*Basis(Vector3.UP,yaw)
		if not streaming:
			if not batches.has(key):
				batches[key] = []
			instances = batches[key]
		instances.append([Transform3D(basis.scaled(Vector3.ONE*scale_value),pos),color])
