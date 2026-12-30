extends RefCounted

## Leave dry runs as large flat boxes. Only tiles touched by the watercourses
## need banks or a sampled riverbed. Both physics and rendering use this bed.
const TILE := 40
const GRID := TILE + 1
const DRY_HEIGHT := 0.1
const FOREST_PLANE_Y := .003
const Course = preload("res://scripts/RiverCourse.gd")
const West = preload("res://scripts/WestTerrain.gd")
const North = preload("res://scripts/NorthTerrain.gd")
const Outflow = preload("res://scripts/NorthRiver.gd")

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
	# The original western apron is a dry slab at 0.1 m. The whole bed
	# crossing it is above that slab. Keep the mainland grid origin fixed.
	for key: Vector2i in tiles:
		if key.x < 0:
			_add_tile(world, body, Vector2(key*TILE) - Vector2.ONE*extent, tiles[key], mat, extent)
	var nx := ceili(2.0*extent/TILE)
	# Keep (0,0) at the original grid origin. Negative rows replace the
	# northern approach slab, including the partial tile at the valley seam.
	var first_row := floori((GameConst.MOUNTAIN_NORTH+extent)/TILE)
	for iz in range(first_row,ceili(float(south+extent)/TILE)):
		var top := maxf(iz*TILE-extent,GameConst.MOUNTAIN_NORTH)
		var bottom := (iz+1)*TILE-extent
		var dry_start := -1
		for ix in range(nx+1):
			var candidates: Array = tiles.get(Vector2i(ix,iz),[])
			if ix < nx and candidates.is_empty():
				if dry_start < 0: dry_start = ix
				continue
			if dry_start >= 0:
				var collision := CollisionShape3D.new()
				var box := BoxShape3D.new()
				box.size = Vector3((ix-dry_start)*TILE,2.0*DRY_HEIGHT,bottom-top)
				collision.position = Vector3((dry_start+ix)*TILE*.5-extent,0,(top+bottom)*.5)
				collision.shape = box
				body.add_child(collision)
				dry_start = -1
			if ix < nx:
				_add_tile(world,body, Vector2(ix*TILE-extent,iz*TILE-extent), candidates,mat,extent)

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
		# Continue the upstream lip across the last metre of the finer grid.
		# Otherwise the diagonal between two wet vertices cuts under the edge
		# of the water ribbon. The deeper outlet still wins at the confluence.
		var tributary: bool = s.reach == "headwater" or s.reach == "south_fork" or s.reach == "west_pass"
		var lip := Outflow.BANK_LIP if s.reach == "north_river" else (.025 if tributary else .08)
		if v.y > 0.0:
			var depth := v.y
			if s.reach != "outlet" and s.reach != "lake":
				depth = world._ford_depth_cap(Vector3(p.x,0,p.y),depth,v.z)
			if s.reach == "north_river":
				depth -= lip*smoothstep(-1.2,0.0,v.z)
			wet_floor = minf(wet_floor, v.x-depth)
		else:
			# _add_tile already blends this height over the six-metre bank.
			# Applying the weight twice pinches the approach into a sharp crest.
			bank_height = maxf(bank_height, (v.x+lip)*(1.0 if tributary else weight))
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

static func _joint_sample(x: float) -> float:
	var river := Outflow.sample(Vector2(x,GameConst.MOUNTAIN_NORTH))
	if river.is_empty() or river.edge >= Course.BANK:
		return DRY_HEIGHT
	return snappedf(Outflow.survey_height(river,DRY_HEIGHT),.01)

static func north_joint(x: float) -> float:
	var left := floorf(x/North.STEP)*North.STEP
	return lerpf(_joint_sample(left),_joint_sample(left+North.STEP),(x-left)/North.STEP)

## Match the three sloped planes in MountainRidge.draw_approaches.
static func dry_surface(p: Vector2, extent: float) -> float:
	if p.x < -extent:
		return lerpf(DRY_HEIGHT, FOREST_PLANE_Y, inverse_lerp(GameConst.WEST_SEAM, -extent, p.x))
	if p.y < -extent:
		return lerpf(DRY_HEIGHT, FOREST_PLANE_Y, inverse_lerp(GameConst.MOUNTAIN_NORTH, -extent, p.y))
	if p.y > GameConst.SOUTH_TERRAIN_END:
		return lerpf(FOREST_PLANE_Y, DRY_HEIGHT, inverse_lerp(GameConst.SOUTH_TERRAIN_END, GameConst.MOUNTAIN_SOUTH, p.y))
	return FOREST_PLANE_Y

static func _add_tile(world,body: StaticBody3D, corner: Vector2, candidates: Array, material: Material, extent: float) -> void:
	var heights := PackedFloat32Array()
	heights.resize(GRID*GRID)
	var verts := PackedVector3Array()
	var visible_heights := PackedFloat32Array()
	var uvs := PackedVector2Array()
	var colors := PackedColorArray()
	var wetness := PackedVector2Array()
	var drawn := PackedByteArray()
	var indices := PackedInt32Array()
	var trim := maxi(0,int(GameConst.MOUNTAIN_NORTH-corner.y))
	for iz in range(GRID):
		for ix in range(GRID):
			var i := iz*GRID+ix
			var p := corner + Vector2(ix,iz)
			var section := bed(world,p,candidates)
			heights[i] = lerpf(DRY_HEIGHT,section.x,section.y)
			if p.y == GameConst.MOUNTAIN_NORTH:
				heights[i] = north_joint(p.x)
				if not is_equal_approx(heights[i],DRY_HEIGHT):
					section.y = 1.0
			elif p.y > GameConst.MOUNTAIN_NORTH and p.y < GameConst.MOUNTAIN_NORTH+2*North.STEP:
				# A bend crosses the joint obliquely. The nearest section may
				# still belong to the valley even south of its last grid row.
				var river := Outflow.sample(p)
				if not river.is_empty() and river.edge < Course.BANK:
					var mix := smoothstep(0,2*North.STEP,p.y-GameConst.MOUNTAIN_NORTH)
					heights[i] = lerpf(Outflow.survey_height(river,DRY_HEIGHT),heights[i],mix)
					section.y = maxf(section.y,1.0-smoothstep(0,Course.BANK,river.edge))
			var join := 1.0-smoothstep(0,2*West.STEP,p.x-GameConst.WEST_SEAM)
			if join > 0:
				heights[i] = lerpf(heights[i],West.pass_height(p.y),join)
			# The imported beach (and its own collision) covers the mouth. Keep
			# this bed just beneath it so the visible sand is what you stand on.
			var beach := p.x >= Course.Mouth.BEACH_COVER_X and absf(p.y-Course.Mouth.Z) < Course.Mouth.BANK_WIDTH+2.0
			if beach:
				heights[i] = section.x - .01 if section.y > 0.0 and section.x < Course.Mouth.WATER_Y else -1.0
			if material == null: continue
			# The bank follows the walkable triangles. Only tuck its outer
			# fringe under the forest, not the whole slope under the roots.
			var fringe := DRY_HEIGHT - dry_surface(p, extent) + .004
			var inset := lerpf(fringe, .012, smoothstep(0.0, .20, section.y))
			var visible_y := heights[i] - inset * (1.0 - join)
			if p.y <= GameConst.MOUNTAIN_NORTH:
				visible_y = heights[i] if section.y > 0 else heights[i] - .004
			if p.x >= Course.Mouth.BEACH_COVER_X-2.0:
				var under_beach := .06*smoothstep(Course.Mouth.BEACH_COVER_X-2.0, Course.Mouth.BEACH_COVER_X, p.x)
				visible_y = lerpf(-.05,section.x,section.y)-.012-under_beach
			visible_heights.append(visible_y)
			verts.append(Vector3(ix,visible_y,iz))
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
			drawn.append(1 if section.y > 0.0 and not beach and p.x >= GameConst.WEST_SEAM else 0)
	var cs := CollisionShape3D.new()
	var shape := HeightMapShape3D.new()
	var skip := maxi(0,int(GameConst.WEST_SEAM-corner.x))
	shape.map_width = GRID-skip
	shape.map_depth = GRID-trim
	if skip == 0 and trim == 0:
		shape.map_data = heights
	else:
		var cropped := PackedFloat32Array()
		for row in range(trim,GRID):
			cropped.append_array(heights.slice(row*GRID+skip,(row+1)*GRID))
		shape.map_data = cropped
	world._river_ground_tiles[Vector2i(corner)] = heights
	cs.shape = shape
	cs.position = Vector3(corner.x+(TILE+skip)*.5,0,corner.y+(TILE+trim)*.5)
	body.add_child(cs)
	if material == null: return
	# Only wet ground and its blending rim need visible triangles. Dry
	# terrain already draws with the forest material over the rest of the tile.
	for iz in range(trim,TILE):
		for ix in range(TILE):
			var i := iz*GRID+ix
			if corner.x+ix >= GameConst.WEST_SEAM and (drawn[i] or drawn[i+1] or drawn[i+GRID] or drawn[i+GRID+1]):
				indices.append_array([i,i+1,i+GRID,i+1,i+GRID+1,i+GRID])
	if indices.is_empty(): return
	world._cover_ground.banks[Vector2i(corner)] = visible_heights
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
