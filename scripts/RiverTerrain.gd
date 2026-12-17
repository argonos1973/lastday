extends RefCounted

## Leave dry runs as large flat boxes. Only tiles touched by the watercourses
## need banks or a sampled riverbed. Both physics and rendering use this bed.
const TILE := 40
const GRID := TILE + 1
const DRY_HEIGHT := 0.1
const Course = preload("res://scripts/RiverCourse.gd")

static func build(world, render: bool, extent: int, south: int) -> void:
	world._river_ground_tiles.clear()
	var tiles := {}
	for s: Dictionary in world.river_segments_data:
		var center := Vector2(s.center.x,s.center.z)
		var radius: Vector2
		if s.reach == "lake":
			radius = s.size*.425 + Vector2.ONE*8.0
		else:
			radius = .5*Vector2(s.axis).abs()+Vector2.ONE*(maxf(s.wa,s.wb)+Course.BANK+2.0)
		var lo := Vector2i(((center-radius+Vector2.ONE*extent)/TILE).floor())
		var hi := Vector2i(((center+radius+Vector2.ONE*extent)/TILE).floor())
		for iz in range(lo.y,hi.y+1):
			for ix in range(lo.x,hi.x+1):
				var key := Vector2i(ix,iz)
				if not tiles.has(key): tiles[key] = []
				tiles[key].append(s)
	var body := StaticBody3D.new()
	body.name = "GroundCollision"
	body.collision_mask = 3
	world.add_child(body)
	var mat: ShaderMaterial
	if render:
		mat = ShaderMaterial.new()
		mat.shader = load("res://shaders/river_bed.gdshader")
		mat.set_shader_parameter("pebble_texture", load("res://assets/external/polyhaven/ganges_river_pebbles/textures/ganges_river_pebbles_diff_4k.jpg"))
		var woodland := preload("res://scripts/MaterialFactory.gd").make_forest_ground_material()
		for pair in [["bank_soil","soil_albedo"],["bank_leaves","leaf_albedo"],["bank_variation","variation"]]:
			mat.set_shader_parameter(pair[0],woodland.get_shader_parameter(pair[1]))
		# The estuary bed borrows the beach's own sand so both surfaces meet unseen.
		var beach: ShaderMaterial = preload("res://scripts/CoastLandscape.gd").ground_material()
		for key in ["sand_texture", "sand_normal", "sand_gain"]:
			mat.set_shader_parameter(key, beach.get_shader_parameter(key))
	var nx := ceili(2.0*extent/TILE)
	for iz in range(ceili(float(south+extent)/TILE)):
		var dry_start := -1
		for ix in range(nx+1):
			var candidates: Array = tiles.get(Vector2i(ix,iz),[])
			if ix < nx and candidates.is_empty():
				if dry_start < 0: dry_start = ix
				continue
			if dry_start >= 0:
				var collision := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3((ix-dry_start)*TILE,2.0*DRY_HEIGHT,TILE)
				collision.position = Vector3((dry_start+ix)*TILE*.5-extent,0,(iz+.5)*TILE-extent)
				collision.shape = box
				body.add_child(collision)
				dry_start = -1
			if ix < nx:
				_add_tile(world,body, Vector2(ix*TILE-extent,iz*TILE-extent), candidates,mat)

## x = elevation, y = influence. The deepest overlapping bed opens both
## lake shores and confluences, eliminating ridges underneath the boat.
static func bed(world, p: Vector2, candidates: Array, indexed := false) -> Vector2:
	var wet_floor := INF
	var bank_height := 0.0
	var influence := 0.0
	for entry in candidates:
		var s: Dictionary = world.river_segments_data[entry] if indexed else entry
		if not s.has("reach"): continue
		var v := Course.sample(s,p)
		if v.z > Course.BANK: continue
		var weight := 1.0-smoothstep(0.0,Course.BANK,v.z)
		influence = maxf(influence,weight)
		if v.y > 0.0:
			var depth := v.y
			if s.reach != "outlet" and s.reach != "lake" and depth > world.FORD_DEPTH:
				depth = world._ford_depth_cap(Vector3(p.x,0,p.y),depth)
			wet_floor = minf(wet_floor, v.x-depth)
		else:
			bank_height = maxf(bank_height, weight*(v.x+.08))
	return Vector2(wet_floor if wet_floor != INF else bank_height,influence)

## Sample the actual collision triangles. Analytic ford edges can change depth
## inside a grid cell; using them directly makes server-driven actors jump.
static func surface_height(tiles: Dictionary, p: Vector2, extent: float) -> float:
	var corner := Vector2i(((p+Vector2.ONE*extent)/TILE).floor())*TILE-Vector2i.ONE*int(extent)
	var heights: PackedFloat32Array = tiles.get(corner,PackedFloat32Array())
	if heights.is_empty():
		return -INF
	var local := p-Vector2(corner)
	var cell := Vector2i(local.floor())
	var fraction := local-Vector2(cell)
	var i := cell.y*GRID+cell.x
	if fraction.x+fraction.y <= 1.0:
		return heights[i]+fraction.x*(heights[i+1]-heights[i])+fraction.y*(heights[i+GRID]-heights[i])
	return heights[i+GRID+1]+(1.0-fraction.x)*(heights[i+GRID]-heights[i+GRID+1]) \
		+(1.0-fraction.y)*(heights[i+1]-heights[i+GRID+1])

static func _add_tile(world,body: StaticBody3D, corner: Vector2, candidates: Array, material: Material) -> void:
	var heights := PackedFloat32Array()
	heights.resize(GRID*GRID)
	var verts := PackedVector3Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var wetness := PackedVector2Array()
	var drawn := PackedByteArray()
	var indices := PackedInt32Array()
	for iz in range(GRID):
		for ix in range(GRID):
			var i := iz*GRID+ix
			var p := corner + Vector2(ix,iz)
			var section := bed(world,p,candidates)
			heights[i] = lerpf(DRY_HEIGHT,section.x,section.y)
			# The imported beach (and its own collision) covers the mouth. Keep
			# this bed just beneath it so the visible sand is what you stand on.
			var beach := p.x >= Course.Mouth.BEACH_COVER_X
			if beach:
				heights[i] = section.x - .01 if section.y > 0.0 and section.x < Course.Mouth.WATER_Y else -1.0
			if material == null: continue
			var under_beach := .06*smoothstep(Course.Mouth.BEACH_COVER_X-2.0, Course.Mouth.BEACH_COVER_X, p.x)
			verts.append(Vector3(ix,lerpf(-.05,section.x,section.y)-.012-under_beach,iz))
			# Fine gravel rather than a three-metre enlargement of the scan.
			uvs.append(p)
			var tint := Color(.58,.56,.44).lerp(Color(.13,.15,.13),smoothstep(-.05,2.4,-section.x))
			tint.a = Course.Mouth.sand_weight(p.x, p.y)
			colors.append(tint)
			# The same wet/dry edge controls earthy banks inland and sand at sea.
			var edge := INF
			for s: Dictionary in candidates:
				if s.has("reach"):
					edge = minf(edge, Course.sample(s, p).z)
			var wet := Course.Mouth.bank_wetness(edge)
			wetness.append(Vector2(wet, section.y))
			drawn.append(1 if section.y > 0.0 and not beach else 0)
	var cs := CollisionShape3D.new()
	var shape := HeightMapShape3D.new()
	shape.map_width = GRID
	shape.map_depth = GRID
	shape.map_data = heights
	world._river_ground_tiles[Vector2i(corner)] = heights
	cs.shape = shape
	cs.position = Vector3(corner.x+TILE*.5,0,corner.y+TILE*.5)
	body.add_child(cs)
	if material == null: return
	# Only wet ground and its blending rim need visible triangles. Dry
	# terrain already draws with the forest material over the rest of the tile.
	for iz in range(TILE):
		for ix in range(TILE):
			var i := iz*GRID+ix
			if drawn[i] or drawn[i+1] or drawn[i+GRID] or drawn[i+GRID+1]:
				indices.append_array([i,i+1,i+GRID,i+1,i+GRID+1,i+GRID])
	if indices.is_empty(): return
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	for i in range(verts.size()):
		surface.set_color(colors[i])
		surface.set_uv(uvs[i])
		surface.set_uv2(wetness[i])
		surface.add_vertex(verts[i])
	for i in indices: surface.add_index(i)
	surface.generate_normals()
	var visible_bed := MeshInstance3D.new()
	visible_bed.name = "RiverBed"
	visible_bed.position = Vector3(corner.x,0,corner.y)
	visible_bed.mesh = surface.commit()
	visible_bed.material_override = material
	visible_bed.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	# Far beyond this the surface above is a grazing mirror that hides the bed.
	visible_bed.visibility_range_end = 320.0
	visible_bed.visibility_range_end_margin = 30.0
	body.add_child(visible_bed)
