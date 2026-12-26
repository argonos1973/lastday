extends SceneTree
## Read the baked northern survey, not a second approximation of the valley.
const North = preload("res://scripts/NorthTerrain.gd")
const Coast = preload("res://scripts/NorthCoastTerrain.gd")
const River = preload("res://scripts/NorthRiver.gd")
const Course = preload("res://scripts/RiverCourse.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")

func xz(p) -> Array:
	return [snappedf(p.x, .1), snappedf(p.z, .1)]

func contours(terrain: North, level: float, stride: int) -> Array:
	var pitch := North.STEP * stride
	var size := Vector2i(roundi((North.END.x-North.ORIGIN.x)/pitch), roundi((North.END.y-North.ORIGIN.y)/pitch))
	var mask := BitMap.new()
	mask.create(size)
	for z in size.y:
		for x in size.x:
			if terrain.heights[z * stride * North.NX + x * stride] >= level:
				mask.set_bit(x,z,true)
	var rings := []
	for poly in mask.opaque_to_polygons(Rect2i(Vector2i.ZERO,size),1.1):
		var ring := []
		for p: Vector2 in poly:
			var pos := North.ORIGIN + p*pitch
			ring.append([int(pos.x), int(pos.y)])
		if ring.size() >= 3:
			rings.append(ring)
	return rings

func walking_trail() -> Array:
	var line := []
	var started := false
	for p: Vector2 in North.APPROACH:
		if p.y <= -493.0:
			started = true
		if started:
			line.append([p.x,p.y])
	for p: Vector2 in North.TRAIL:
		if line.is_empty() or Vector2(line.back()[0],line.back()[1]).distance_squared_to(p) > .01:
			line.append([p.x,p.y])
	return line

func coastal_trails() -> Array:
	var lines := []
	for line: Array in CoastTrail.LINES:
		var row := []
		for p: Vector2 in line:
			row.append([p.x,p.y])
		lines.append(row)
	return lines

func lake_outline() -> Array:
	var ring := []
	for i in 96:
		var angle := TAU*i/96.0
		var edge := 1.0 + .11*sin(angle*3.0+1.7) + .065*sin(angle*7.0-.4) + .04*cos(angle*5.0+2.1)
		ring.append([snappedf(North.LAKE_CENTER.x+cos(angle)*North.LAKE_RADII.x*edge,.1),
			snappedf(North.LAKE_CENTER.y+sin(angle)*North.LAKE_RADII.y*edge,.1)])
	return ring


func relief_grid(terrain: North, coastal: Coast) -> Dictionary:
	var pitch := North.STEP * 4
	var cols := int((Coast.END.x-North.ORIGIN.x)/pitch)+1
	var hrows := int((North.END.y-North.ORIGIN.y)/pitch)+1
	var south_rows := int((-480.0-North.ORIGIN.y)/pitch)+1
	var heights := []
	var forest := []
	for z in hrows:
		var row := []
		for x in cols:
			var wx: float = North.ORIGIN.x+x*pitch
			var wz: float = North.ORIGIN.y+z*pitch
			var p := Vector3(wx,0,wz)
			var h := 0.0
			if wx < Coast.ORIGIN.x:
				h = terrain.height(wx,wz)
			elif Coast.survey_contains(p):
				h = coastal.height(wx,wz)
			row.append(snappedf(h,.5))
		heights.append(row)
	for z in south_rows:
		var row := []
		row.resize(cols)
		row.fill(0)
		forest.append(row)
	for source in [terrain.trees,coastal.trees]:
		for sector: Dictionary in source.values():
			for packed in sector.values():
				for site: Vector4 in packed:
					var cx := floori((site.x-North.ORIGIN.x)/pitch)
					var cz := floori((site.z-North.ORIGIN.y)/pitch)
					if cx >= 0 and cx < cols and cz >= 0 and cz < south_rows:
						forest[cz][cx] = mini(forest[cz][cx]+1,15)
	return {"step":pitch,"origin":[North.ORIGIN.x,North.ORIGIN.y],"heights":heights,"forest":forest}

func outflow_line() -> Array:
	var line := []
	for section: Dictionary in River.segments():
		if line.is_empty():
			line.append([snappedf(section.a.x,.1),snappedf(section.a.z,.1)])
		line.append([snappedf(section.b.x,.1),snappedf(section.b.z,.1)])
	# Continue down the existing outlet so the monitor shows the physical
	# continuity all the way to the sea instead of a tributary ending in space.
	for section: Dictionary in Course.segments():
		if section.get("reach") != "outlet" or section.b.x < 437.0:
			continue
		var end := [snappedf(section.b.x,.1),snappedf(section.b.z,.1)]
		if line.is_empty() or end != line.back():
			line.append(end)
	return line

func _initialize() -> void:
	var terrain := load(North.FILE) as North
	var coastal := load(Coast.FILE) as Coast
	var ridges := []
	for level in [60,100,140,180]:
		ridges.append(contours(terrain,level,4))
	var survey := {
		"bounds":[North.ORIGIN.x,North.ORIGIN.y,Coast.END.x,North.END.y],
		"ridges":ridges,
		"trail":walking_trail(),
		"coast_trails":coastal_trails(),
		"lake":lake_outline(),
		"river":outflow_line(),
		"refuge":[North.REFUGE.x,North.REFUGE.y],
		"landing":[North.LANDING.x,North.LANDING.y],
		"label":[North.REFUGE.x+80,North.REFUGE.y+40],
		"relief":relief_grid(terrain,coastal),
	}
	print("NORTH_MAP=",JSON.stringify(survey))
	quit()
