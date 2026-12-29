extends RefCounted
## Individually grounded riparian plants, batched across adjacent reaches.
const Mouth = preload("res://scripts/RiverMouth.gd")
const Mountain = preload("res://scripts/HighMountainZone.gd")
const ASSETS := ["riparian_sedge", "riparian_willow"]
const GRASS_TINTS := [
	Color(.68,.83,.72), Color(.87,1.0,.80),
	Color(1.0,.94,.64), Color(.78,.93,1.0),
]
static var _meshes: Array = []
static var _meshes_loaded := false

static func _load_meshes() -> void:
	if _meshes_loaded:
		return
	_meshes_loaded = true
	_meshes.resize(ASSETS.size())
	for variant in ASSETS.size():
		var scene: PackedScene = load(GameConst.RIVERBANK_DIR + ASSETS[variant] + ".glb")
		if scene == null:
			continue
		var source := scene.instantiate()
		var parts := source.find_children("*", "MeshInstance3D", true, false)
		if not parts.is_empty():
			_meshes[variant] = (parts[0] as MeshInstance3D).mesh
			var photo := _meshes[variant].surface_get_material(0) as BaseMaterial3D
			var foliage := ShaderMaterial.new()
			foliage.shader = load("res://shaders/riparian_foliage.gdshader")
			foliage.set_shader_parameter("pigment", photo.albedo_texture)
			_meshes[variant].surface_set_material(0, foliage)
		source.free()

static func _can_plant(world: Node3D, pos: Vector3) -> bool:
	if Mouth.sand_weight(pos.x,pos.z) > .35 \
			or float(world.call("get_river_depth_at",pos)) > .02 \
			or not bool(world.call("_can_place_ground_vegetation",pos,-1.0)):
		return false
	if world.has_method("_is_on_road") and bool(world.call("_is_on_road",pos)):
		return false
	return true

static func _on_bank(pos: Vector3, water_y: float) -> bool:
	if not Mountain.in_bounds_xz(pos.x, pos.z):
		return true
	var rock := Mountain._massif_surface(pos.x, pos.z)
	return pos.y < water_y + .55 and Vector2(rock.x, rock.z).length_squared() < .65 * .65

static func placements(world: Node3D, center: Vector3, size: Vector2, yaw: float, include_grass := true) -> Array:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash([center, size, yaw])
	var along := Vector3(cos(deg_to_rad(yaw)), 0, -sin(deg_to_rad(yaw)))
	var across := Vector3(sin(deg_to_rad(yaw)), 0, cos(deg_to_rad(yaw)))
	var batches: Array = [[], []]
	var lake := size.x >= 60.0
	var rx := size.x * .43
	var rz := size.y * .43
	var perimeter := PI * (3.0 * (rx + rz) - sqrt((3.0 * rx + rz) * (rx + 3.0 * rz)))
	var count := ceili(perimeter / 5.7) if lake else maxi(1, ceili(size.x / 5.8))
	for side in ([1.0] if lake else [-1.0, 1.0]):
		for i in range(count):
			var pos: Vector3
			var outward: Vector3
			if lake:
				var theta := TAU * float(i) / float(count)
				outward = (along * (cos(theta) / rx) + across * (sin(theta) / rz)).normalized()
				pos = center + along * (cos(theta) * rx) + across * (sin(theta) * rz)
			else:
				outward = across * float(side)
				pos = center + along * (float(i + .5) * size.x / count - size.x * .5) + outward * (size.y * .5 + .12)
			# Shrubs keep a separate, sparse layout. Their IDs and positions
			# never depend on the density or rendering of the tall grass.
			var plant_count := rng.randi_range(3,8) if rng.randf() < .8 else 0
			for plant in range(plant_count):
				var root_pos := pos + Vector3.UP.cross(outward) * rng.randf_range(-2.8,2.8) + outward * rng.randf_range(1.0,5.8)
				if not _can_plant(world,root_pos):
					continue
				root_pos.y = float(world.call("_get_ground_height",root_pos)) + .008
				var shrub := plant == 0 and rng.randf() < .7
				var scale := rng.randf_range(.75,1.20) if shrub else rng.randf_range(.55,1.05)
				var plant_basis := Basis(Vector3.UP,rng.randf()*TAU).scaled(Vector3.ONE*scale)
				# Filter after the draws to leave the remaining willow IDs intact.
				if (shrub or (lake and include_grass)) and _on_bank(root_pos,center.y):
					batches[1 if shrub else 0].append(Transform3D(plant_basis,root_pos))
	if not lake and include_grass:
		var grass_rng := RandomNumberGenerator.new()
		grass_rng.seed = hash([center,size,yaw,61421])
		var stations := maxi(1,ceili(size.x/1.25))
		# Loose groups and small gaps break up the bank. Short and medium
		# tufts predominate, with occasional tall growth beside the water.
		for side in [-1.0,1.0]:
			for i in stations:
				for row in 5:
					var distance := (i+.5)*size.x/stations-size.x*.5+grass_rng.randf_range(-.42,.42)
					var station := center+along*distance
					var density := .80+.14*sin(station.x*.17+station.z*.11)
					if station.x < -490:
						# Open patches between the willows, as on the survey side.
						density *= smoothstep(-.96,.48,sin(station.x*.21+side*2.7)+.55*sin(station.x*.58))
					if grass_rng.randf() > density*(.70 if row == 4 else 1.0):
						continue
					var fringe := .45+.48*sin(station.x*.13+station.z*.11)+.24*sin(station.z*.37-station.x*.09)
					var offset := .70+row*1.05+grass_rng.randf_range(-.32,.32)+float(row)/4.0*fringe
					var pos: Vector3 = center+along*distance+across*side*(size.y*.5+offset)
					if not _can_plant(world,pos):
						continue
					pos.y = float(world.call("_get_ground_height",pos))+.008
					var width := grass_rng.randf_range(.75,1.12)
					var growth := grass_rng.randf()
					var tall := grass_rng.randf_range(.32,.54) if growth < .40 else (
						grass_rng.randf_range(.55,.84) if growth < .85 else grass_rng.randf_range(.90,1.16))
					tall *= 1.0-.22*pow(float(row)/4.0,3.0)
					var basis := Basis(Vector3.UP,grass_rng.randf()*TAU).scaled(Vector3(width,tall,width))
					if _on_bank(pos,center.y):
						batches[0].append(Transform3D(basis,pos))
	return batches

static func create(world: Node3D, center: Vector3, size: Vector2, yaw: float) -> Node3D:
	return _build_batches(world, placements(world,center,size,yaw))

static func create_course(world, course: Array = []) -> Node3D:
	var batches: Array = [[], []]
	for segment: Dictionary in (world.river_segments_data if course.is_empty() else course):
		if segment.reach == "outlet" and segment.a.x >= Mouth.SURFACE_SEAM_X-.01:
			continue
		var placed := placements(world,segment.center,segment.size,segment.yaw)
		batches[0].append_array(placed[0])
	return _build_batches(world,batches)

static func _bank_transform(site: Vector4, sedge: bool) -> Transform3D:
	var width := .82 + site.w*.28 if sedge else site.w
	var basis := Basis(Vector3.UP,fposmod(site.x*11.7+site.z*23.2,TAU)).scaled(Vector3(width,site.w,width))
	return Transform3D(basis,Vector3(site.x,site.y,site.z))

static func create_sedges(parent: Node3D, sites: PackedVector4Array) -> void:
	var clumps := []
	for site in sites:
		clumps.append(_bank_transform(site,true))
	_build_batches(parent,[clumps,[]])

## Shared gameplay pass, called on clients and dedicated servers after the
## terrain/road/house layout exists. Cutting uses the ordinary fell_bush action.
static func create_harvestable_bushes(world, dedicated: bool, course: Array = [], surveyed := PackedVector4Array()) -> Node3D:
	var plants := []
	for segment: Dictionary in (world.river_segments_data if course.is_empty() else course):
		if segment.reach == "outlet" and segment.a.x >= Mouth.SURFACE_SEAM_X-.01:
			continue
		plants.append_array(placements(world,segment.center,segment.size,segment.yaw,false)[1])
	for site in surveyed:
		plants.append(_bank_transform(site,false))
	var transforms := []
	for transform: Transform3D in plants:
		var pos := transform.origin
		var id := "fell_bush_river_%d_%d" % [roundi(pos.x*10.0),roundi(pos.z*10.0)]
		if world.world_actions_by_id.has(id) or world.is_action_depleted(id) or world._in_pass_cut(pos,.3):
			continue
		if pos.x > GameConst.WEST_SEAM:
			# A sampled bank triangle may extend beyond the analytical band.
			pos.y = world._placement_ground_y(pos)
			pos = world._harvest_site(pos, false, true) + Vector3.UP * .008
			transform.origin = pos
		var action = world._create_world_action(id,"fell_bush","Arbusto",pos,
			Vector3(1.4,1.2,1.4),Color(.08,.14,.05),false,false)
		action.set_meta("visual_name","" if dedicated else "RiverbankBush_"+id)
		transforms.append(transform)
	return null if dedicated else _build_batches(world,[[],transforms],true)

static func _build_batches(world, batches: Array, harvestable := false) -> Node3D:
	_load_meshes()
	# Survey sectors pass a plain Node3D and their baked root heights. The
	# mainland bed has a separate visible rim below its walking triangles.
	var fit_bank: bool = world.has_method("_cover_surface_y") and world._cover_ground != null
	var root := Node3D.new()
	root.name = "ReferenceRiverbanksShrubs" if harvestable else "ReferenceRiverbanks"
	world.add_child(root)
	for variant in ASSETS.size():
		if batches[variant].is_empty() or _meshes[variant] == null:
			continue
		var cells := {}
		for transform: Transform3D in batches[variant]:
			if fit_bank and not harvestable:
				var root_pos := transform.origin
				if world._cover_ground.reserved(root_pos):
					continue
				root_pos.y = world._cover_surface_y(root_pos, root_pos.y)
				if world._cover_ground.obstruction(root_pos) > root_pos.y or world._cover_ground.bare_rock(world, root_pos):
					continue
				if world._cover_ground.mainland(root_pos):
					transform.origin.y = root_pos.y + world._cover_ground.ROOT_LIFT
			var cell := Vector2i(floori(transform.origin.x/48.0),floori(transform.origin.z/48.0))
			if not cells.has(cell):
				cells[cell] = []
			cells[cell].append(transform)
		for cell: Vector2i in cells:
			var origin := Vector3((cell.x+.5)*48.0,0,(cell.y+.5)*48.0)
			var multi := MultiMesh.new()
			multi.transform_format = MultiMesh.TRANSFORM_3D
			multi.use_colors = variant == 0
			multi.mesh = _meshes[variant]
			multi.instance_count = cells[cell].size()
			var node := MultiMeshInstance3D.new()
			for i in range(multi.instance_count):
				var visual: Transform3D = cells[cell][i]
				var site := visual.origin
				if fit_bank and harvestable and world._cover_ground.mainland(site):
					visual.origin.y = world._cover_surface_y(site) + world._cover_ground.ROOT_LIFT
				var local := visual
				local.origin -= origin
				multi.set_instance_transform(i,local)
				if variant == 0:
					var tone := posmod(hash(site),GRASS_TINTS.size())
					multi.set_instance_color(i,GRASS_TINTS[tone])
				elif harvestable:
					world._bush_mm_entries[world._bush_pos_key(site)] = {
						"mmis":[node], "inst":i, "t":visual, "pos":site,
						"path":GameConst.RIVERBANK_DIR+ASSETS[1]+".glb"}
			node.name = "BankVariant%d_%d_%d" % [variant,cell.x,cell.y]
			node.position = origin
			node.multimesh = multi
			node.visibility_range_end = 110.0
			node.visibility_range_end_margin = 15.0
			node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			root.add_child(node)
	return root
