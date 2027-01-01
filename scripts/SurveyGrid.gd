extends RefCounted
## A four-metre survey with the same NE-SW diagonal in the sampler, physics
## and render patch. The final sector of a region need not be a whole tile.
const STEP := 4
# Five complete 256 m sectors cover the 1280 m flight horizon from either tile edge.
const CROWN_RADIUS := 5
const RIM_STEPS := 256
const RIM_PITCH := 10
const Trees = preload("res://scripts/FlightTrees.gd")

static func tree_transform(site: Vector4, variant: int) -> Transform3D:
	var basis := Basis(Vector3.UP,fposmod(site.x*12.31+site.z*5.71,TAU))
	if variant < Trees.PINE:
		basis *= Basis(Vector3.RIGHT,-PI*.5)
	return Transform3D(basis.scaled(Vector3.ONE*site.w),Vector3(site.x,site.y,site.z))

static func index_stands(world, server: bool, trees: Dictionary) -> void:
	var trunks := []
	for sector: Dictionary in trees.values():
		for variant: int in sector:
			for site: Vector4 in sector[variant]:
				var xf := tree_transform(site,variant)
				world._register_batched_tree(variant,xf,true)
				world._alpine_forest.heights[xf.origin] = site.w*Trees.TOP[variant]
				if not server:
					trunks.append(xf.origin)
	world._alpine_forest.index_harvest(world)
	if not server:
		world._create_forest_collision(trunks)

static func sample(grid: PackedFloat32Array, width: int, origin: Vector2, x: float, z: float) -> float:
	var u := clampf((x-origin.x)/STEP,0,width-1)
	var v := clampf((z-origin.y)/STEP,0,grid.size()/width-1)
	var ix := mini(floori(u),width-2)
	var iz := mini(floori(v),grid.size()/width-2)
	var i := iz*width+ix
	u -= ix
	v -= iz
	if u+v <= 1:
		return grid[i]+u*(grid[i+1]-grid[i])+v*(grid[i+width]-grid[i])
	i += width+1
	return grid[i]+(1-u)*(grid[i-1]-grid[i])+(1-v)*(grid[i-width]-grid[i])

static func install(world: Node3D, label: String, heights: PackedFloat32Array, width: int, origin: Vector2) -> void:
	var rows := heights.size()/width
	assert(rows > 1 and heights.size() == width*rows)
	var body := StaticBody3D.new()
	body.name = label
	body.collision_mask = 3
	var surface := HeightMapShape3D.new()
	surface.map_width = width
	surface.map_depth = rows
	surface.map_data = heights
	var shape := CollisionShape3D.new()
	shape.shape = surface
	shape.scale = Vector3(STEP,1,STEP)
	shape.position = Vector3(origin.x+(width-1)*STEP*.5,0,origin.y+(rows-1)*STEP*.5)
	body.add_child(shape)
	world.add_child(body)

## All three mainland surveys reach the western edge. Their extensions must
## match vertex for vertex across both joins, including partial end tiles.
static func draw_relief(parent: Node3D, material: ShaderMaterial, origin: Vector2,
		samples: Vector2i, tile_size: int, height_bound: float) -> void:
	var cells := samples-Vector2i.ONE
	var span := tile_size/STEP
	var nx := ceili(float(cells.x)/span)
	var nz := ceili(float(cells.y)/span)
	var north := origin.y == GameConst.NORTH_FAR
	var south := origin.y+cells.y*STEP == GameConst.SOUTH_FAR
	var patches := {}
	for x in range(-1,nx):
		for z in range(-1 if north else 0,nz+int(south)):
			var rim_z := z < 0 or z == nz
			var size := Vector2i(RIM_STEPS if x < 0 else mini(span,cells.x-x*span),
				RIM_STEPS if rim_z else mini(span,cells.y-z*span))
			if not patches.has(size):
				var mesh := patch(size.x,size.y)
				mesh.surface_set_material(0,material)
				patches[size] = mesh
			var tile := MeshInstance3D.new()
			tile.name = "Relief_%d_%d" % [x,z]
			tile.mesh = patches[size]
			var stretch := float(RIM_PITCH)/STEP
			tile.scale = Vector3(stretch if x < 0 else 1,1,stretch if rim_z else 1)
			tile.position = Vector3(origin.x+(-RIM_STEPS*RIM_PITCH if x < 0 else x*tile_size),0,
				origin.y+(-RIM_STEPS*RIM_PITCH if z < 0 else mini(z*tile_size,cells.y*STEP)))
			var height := 420.0 if x < 0 or rim_z else height_bound
			tile.custom_aabb = AABB(Vector3(0,-6,0),Vector3(size.x*STEP,height+6,size.y*STEP))
			tile.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			parent.add_child(tile)

static func patch(cols: int, rows: int) -> ArrayMesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for z in rows+1:
		for x in cols+1:
			var i := points.size()
			points.append(Vector3(x*STEP,0,z*STEP))
			normals.append(Vector3.UP)
			if x < cols and z < rows:
				indices.append_array([i,i+1,i+cols+1,i+cols+1,i+1,i+cols+2])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
	return mesh
