extends RefCounted
## The scans fade out by 26 m, leaving room for a 12 m camera orbit and
## movement between updates inside this local window.
const West = preload("res://scripts/WestTerrain.gd")
const Flight = preload("res://scripts/FlightTrees.gd")
const OVERLAP := 96.0
const WINDOW := 96.0
const RESOLUTION := 192
const PIXEL := WINDOW / RESOLUTION
const REFRESH_DISTANCE := 8.0
const FRINGE := 5.0
const MAX_CROWN := 9.0 + FRINGE

var image: Image
var texture: ImageTexture
var _stamps := {}
var minimum := Vector2.ZERO
var centre := Vector2.INF
var _materials: Array[ShaderMaterial] = []

static func extend_apron(terrain: West, trees: Array) -> void:
	# Fade the mainland floor into the baked survey. Only read the first
	# column of sectors, never index all of Valdebruma for loose leaves.
	for key: Vector2i in terrain.trees:
		if (key.x+.5)*West.TILE < GameConst.WEST_SEAM-OVERLAP:
			continue
		for stand: PackedVector4Array in terrain.trees[key].values():
			for site: Vector4 in stand:
				var depth := GameConst.WEST_SEAM-site.x
				if depth < OVERLAP * (.25 + .75 * (hash(site) & 65535) / 65535.0):
					trees.append(Vector3(site.x,site.y,site.z))

func setup(world: Node3D) -> void:
	image = Image.create_empty(RESOLUTION,RESOLUTION,false,Image.FORMAT_RGBA8)
	image.fill(Color(0,0,0,0))
	texture = ImageTexture.create_from_image(image)
	register_material(MaterialFactory.make_forest_ground_material())
	register_material(MaterialFactory.make_mountain_terrain_material())
	register_material(world.Coast.Landscape.mainland_ground_material())
	register_material(world.Coast._island_material)
	register_material(world._cached_leafy_material)
	var south := world.get_node_or_null("SouthernTerrain") as MeshInstance3D
	if south != null:
		register_material(south.material_override)
	if world._west_landscape != null:
		register_material(world._west_landscape.ground_material)
	if world._north_landscape != null:
		register_material(world._north_landscape.ground_material)
	if world._north_coast_landscape != null:
		register_material(world._north_coast_landscape.ground_material)
	if world._south_landscape != null:
		register_material(world._south_landscape.ground_material)

func register_material(material: Material) -> void:
	if not material is ShaderMaterial or material in _materials:
		return
	var shader_material := material as ShaderMaterial
	_materials.append(shader_material)
	var ground := MaterialFactory.make_forest_ground_material()
	for param in ["floor_albedo", "floor_nhr"]:
		shader_material.set_shader_parameter(param,ground.get_shader_parameter(param))
	shader_material.set_shader_parameter("canopy_mask",texture)
	shader_material.set_shader_parameter("canopy_span",Vector2(WINDOW,WINDOW))
	shader_material.set_shader_parameter("canopy_minimum",minimum)
	shader_material.set_shader_parameter("canopy_enabled",true)

func tree_changed(world: Node3D, pos: Vector3) -> void:
	var offset := (Vector2(pos.x,pos.z) - centre).abs()
	if maxf(offset.x,offset.y) < WINDOW*.5 + MAX_CROWN:
		centre = Vector2.INF
	if is_instance_valid(world._forest_floor_detail):
		world._forest_floor_detail.tree_changed(pos)

func update_focus(world: Node3D, pos: Vector3) -> void:
	var focus := Vector2(pos.x,pos.z)
	if not focus.is_finite() or centre.distance_squared_to(focus) < REFRESH_DISTANCE * REFRESH_DISTANCE:
		return
	# Snap the moving window to world texels. Otherwise every leaf-shaped
	# contact patch would crawl over the terrain while walking.
	centre = (focus / PIXEL).round() * PIXEL
	minimum = centre - Vector2.ONE*(WINDOW*.5)
	image.fill(Color(0,0,0,0))
	var margin := Vector2.ONE * MAX_CROWN
	for entry: Dictionary in nearby_trees(world, minimum - margin, minimum + Vector2.ONE * WINDOW + margin):
		if not world._felled_tree_positions.has(world._tree_mm_slot_key(entry.pos)):
			_stamp(entry)
	texture.update(image)
	for material: ShaderMaterial in _materials:
		material.set_shader_parameter("canopy_minimum",minimum)

static func nearby_trees(world: Node3D, low: Vector2, high: Vector2) -> Array:
	var first: Vector2i = world._tree_grid_key(Vector3(low.x,0,low.y))
	var last: Vector2i = world._tree_grid_key(Vector3(high.x,0,high.y))
	var entries := []
	# The flight index contains only trees without a harvest entry.
	for cells: Dictionary in [world._tree_grid, world.get_meta(Flight.EXTRA, {})]:
		for x in range(first.x,last.x+1):
			for z in range(first.y,last.y+1):
				for entry: Dictionary in cells.get(Vector2i(x,z), []):
					var pos: Vector3 = entry.pos
					if pos.x < low.x or pos.x >= high.x or pos.z < low.y or pos.z >= high.y:
						continue
					entries.append(entry)
	return entries

static func tree_height(entry: Dictionary, variant: int) -> float:
	var size := float(entry.get("tree_scale",1.0))
	if entry.has("mm_transform"):
		size = (entry.mm_transform as Transform3D).basis.x.length()
	return size * Flight.TOP[variant]

func _stamp(entry: Dictionary) -> void:
	var pos: Vector3 = entry.pos
	var variant := int(entry.get("variant_idx", Flight.FOREST))
	var conifer := variant >= Flight.PINE
	var radius := 6.4 * clampf(tree_height(entry,variant)/12.0,.65,1.3)
	if variant == Flight.BIRCH:
		radius *= .72
	elif conifer:
		radius *= .88
	var pixels := roundi(radius / PIXEL)
	var key := Vector2i(pixels, int(conifer))
	var stamp: Image = _stamps.get(key)
	if stamp == null:
		stamp = _make_stamp(pixels,conifer)
		_stamps[key] = stamp
	var centre_pixel := Vector2i(((Vector2(pos.x,pos.z)-minimum)/PIXEL).round())
	image.blend_rect(stamp,Rect2i(Vector2i.ZERO,stamp.get_size()),centre_pixel-stamp.get_size()/2)

func _make_stamp(radius: int, conifer: bool) -> Image:
	# Blend the falloff, not a full-strength disc. R/G give the local species
	# mix, B is soil contact at the trunk, and A is total canopy cover.
	var extent := radius + roundi(FRINGE / PIXEL)
	var diameter := extent * 2
	var stamp := Image.create_empty(diameter,diameter,false,Image.FORMAT_RGBA8)
	var mid := Vector2.ONE * (extent - .5)
	for z in diameter:
		for x in diameter:
			var distance := Vector2(x,z).distance_to(mid)
			var d := distance / radius
			var cover := pow(maxf(0.0, 1.0 - d*d), 2.8)
			# Weak fringes overlap in small gaps between trees, without
			# extending the contact shadow or carpeting open meadows.
			cover = maxf(cover, .13 * (1.0 - smoothstep(radius*.6,extent,distance)))
			var contact := 1.0 - smoothstep(.05,.26,d)
			stamp.set_pixel(x,z,Color(0.0 if conifer else 1.0,1.0 if conifer else 0.0,contact,cover))
	return stamp
