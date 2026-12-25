extends SceneTree
## Read the baked northern survey, not a second approximation of the valley.
const North = preload("res://scripts/NorthTerrain.gd")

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

func lake_outline() -> Array:
	var ring := []
	for i in 96:
		var angle := TAU*i/96.0
		var edge := 1.0 + .11*sin(angle*3.0+1.7) + .065*sin(angle*7.0-.4) + .04*cos(angle*5.0+2.1)
		ring.append([snappedf(North.LAKE_CENTER.x+cos(angle)*North.LAKE_RADII.x*edge,.1),
			snappedf(North.LAKE_CENTER.y+sin(angle)*North.LAKE_RADII.y*edge,.1)])
	return ring


func relief_grid(terrain: North) -> Dictionary:
	var pitch := North.STEP * 4
	var cols := int((North.END.x-North.ORIGIN.x)/pitch)+1
	var hrows := int((North.END.y-North.ORIGIN.y)/pitch)+1
	var south_rows := int((-480.0-North.ORIGIN.y)/pitch)+1
	var heights := []
	var forest := []
	for z in hrows:
		var row := []
		for x in cols:
			row.append(snappedf(terrain.heights[z*4*North.NX+x*4],.5))
		heights.append(row)
	for z in south_rows:
		var row := []
		row.resize(cols)
		row.fill(0)
		forest.append(row)
	for sector: Dictionary in terrain.trees.values():
		for packed in sector.values():
			for site: Vector4 in packed:
				var cx := floori((site.x-North.ORIGIN.x)/pitch)
				var cz := floori((site.z-North.ORIGIN.y)/pitch)
				if cx >= 0 and cx < cols and cz >= 0 and cz < south_rows:
					forest[cz][cx] = mini(forest[cz][cx]+1,15)
	return {"step":pitch,"origin":[North.ORIGIN.x,North.ORIGIN.y],"heights":heights,"forest":forest}

func _initialize() -> void:
	var terrain := load(North.FILE) as North
	var ridges := []
	for level in [60,100,140,180]:
		ridges.append(contours(terrain,level,4))
	var survey := {
		"bounds":[North.ORIGIN.x,North.ORIGIN.y,North.END.x,North.END.y],
		"ridges":ridges,
		"trail":walking_trail(),
		"lake":lake_outline(),
		"refuge":[North.REFUGE.x,North.REFUGE.y],
		"landing":[North.LANDING.x,North.LANDING.y],
		"label":[North.REFUGE.x+80,North.REFUGE.y+40],
		"relief":relief_grid(terrain),
	}
	print("NORTH_MAP=",JSON.stringify(survey))
	quit()
