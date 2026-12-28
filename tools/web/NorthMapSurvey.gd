extends SceneTree
## Read the baked northern survey, not a second approximation of the valley.
const North = preload("res://scripts/NorthTerrain.gd")
const Coast = preload("res://scripts/NorthCoastTerrain.gd")
const River = preload("res://scripts/NorthRiver.gd")
const Course = preload("res://scripts/RiverCourse.gd")
const CoastTrail = preload("res://scripts/NorthCoastTrail.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const Base = Pass.Airbase
const High = Pass.High
const Relief = preload("res://tools/web/MapRelief.gd")

func high_trails() -> Dictionary:
	var huts := []
	var pumps := [xz(High.STATION_PUMP)]
	for p: Vector3 in High.BENCHES:
		huts.append(xz(p+High.HUT_OFFSET))
		pumps.append(xz(p+High.PUMP_OFFSET))
	return {"trails":High.guide().paths.map(path),"huts":huts,"pumps":pumps,
		"lookout":xz(High.LOOKOUT[-1]),"observatory":xz(High.OBSERVATORY),"pad":xz(High.LANDING)}

func airbase() -> Dictionary:
	var pads := [xz(Base.VISITOR)]
	var hangars := []
	var parking := []
	for i in Base.PADS.size():
		pads.append(xz(Base.pad(i)))
		hangars.append(xz(Base.pad(i)+Vector3(0,0,Base.HANGAR_Z)))
	for i in Base.PARKING.size():
		parking.append(xz(Base.parking(i)))
	var corners := path([Base.CENTER-Base.HALF,Base.CENTER+Base.HALF])
	return {"site":xz(Base.ORIGIN),"corners":corners,"gates":Base.JUNCTIONS.map(xz),
		"roads":Base.paths().slice(0,3).map(path),"pads":pads,"hangars":hangars,"parking":parking,
		"tower":xz(Base.CONTROL),"tents":Base.TENTS.map(xz),"garage":path([Base.CENTER+Base.GARAGE])[0]}

func mine(routes: Array) -> Dictionary:
	var levels := []
	var headings := []
	for level: Vector3 in Pass.LEVELS:
		levels.append(xz(Pass.MINE+level)+[level.y])
	for drive: Array in Pass.HEADINGS:
		headings.append(path(Pass.galleries(drive)))
	return {"site":xz(Pass.MOUTH),"landing":xz(Pass.LANDING),"access":path(routes[3]),
		"approach":path(routes[2]),"galleries":path(Pass.galleries()),"headings":headings,"levels":levels}

func xz(p) -> Array:
	return [snappedf(p.x, .1), snappedf(p.z, .1)]

func path(points: Array) -> Array:
	var line := []
	for p: Vector2 in points:
		line.append([p.x,p.y])
	return line

func contours(relief: Dictionary, level: float) -> Array:
	var size := Vector2i(relief.heights[0].size()-1,relief.heights.size()-1)
	var mask := BitMap.new()
	mask.create(size)
	for z in size.y:
		for x in size.x:
			if relief.heights[z][x] >= level:
				mask.set_bit(x,z,true)
	var rings := []
	for poly in mask.opaque_to_polygons(Rect2i(Vector2i.ZERO,size),1.1):
		var ring := []
		for p: Vector2 in poly:
			var pos: Vector2 = North.RANGE_ORIGIN + p*relief.step
			ring.append([int(pos.x), int(pos.y)])
		if ring.size() >= 3:
			rings.append(ring)
	return rings

func ford(trail: Array) -> Array:
	for s: Dictionary in River.segments():
		if s.along_b < River.FORD_START or s.along_a > River.FORD_END:
			continue
		for i in range(1,trail.size()):
			var point = Geometry2D.segment_intersects_segment(trail[i-1],trail[i],
				Vector2(s.a.x,s.a.z),Vector2(s.b.x,s.b.z))
			if point != null:
				return [snappedf(point.x,.1),snappedf(point.y,.1)]
	return []

func lake_outline() -> Array:
	var ring := []
	for i in 96:
		var p := North.lake_rim(TAU*i/96.0)
		ring.append([snappedf(p.x,.1),snappedf(p.y,.1)])
	return ring


func relief_grid(terrain: North, coastal: Coast) -> Dictionary:
	# Eight metres divides both the mountain tiles and the 456 m coast.
	# With sixteen the final half-cell shifted the relief under the trails.
	var height := func(x: float, z: float) -> float:
		if x < Coast.ORIGIN.x:
			return terrain.height(x,z)
		return coastal.height(x,z) if Coast.survey_contains(Vector3(x,0,z)) else 0.0
	return Relief.sample(North.RANGE_ORIGIN, Vector2(Coast.END.x,North.END.y),
		North.STEP*2, height, [terrain.trees,coastal.trees])

func outflow_line() -> Array:
	var line := []
	for section: Dictionary in River.segments():
		if line.is_empty():
			line.append(xz(section.a))
		line.append(xz(section.b))
	# Continue down the existing outlet so the monitor shows the physical
	# continuity all the way to the sea instead of a tributary ending in space.
	for section: Dictionary in Course.segments():
		if section.get("reach") != "outlet" or section.b.x < River.POINTS[-1].x:
			continue
		var end := xz(section.b)
		if end != line.back():
			line.append(end)
	return line

func _initialize() -> void:
	var terrain := load(North.FILE) as North
	var coastal := load(Coast.FILE) as Coast
	var relief := relief_grid(terrain,coastal)
	var ridges := []
	for level in [60,100,140,180]:
		ridges.append(contours(relief,level))
	var trail := North.APPROACH + North.TRAIL.slice(1)
	var routes := Pass.paths()
	var survey := {
		"bounds":[North.RANGE_ORIGIN.x,North.RANGE_ORIGIN.y,Coast.END.x,North.END.y],
		# Preserve the close view of Cima, the lake and the outflow.
		"valley_bounds":[North.ORIGIN.x,-1408,Coast.END.x,North.END.y],
		"high":high_trails(),
		"ridges":ridges,
		"trail":path(trail),
		"coast_trails":CoastTrail.LINES.map(path),
		"pass":path(routes[0]+routes[1].slice(1)),
		"airbase":airbase(),
		"mine":mine(routes),
		"pumps":path(Pass.PUMPS.values()),
		"lake":lake_outline(),
		"lake_center":[North.LAKE_CENTER.x,North.LAKE_CENTER.y],
		"river":outflow_line(),
		"ford":ford(trail),
		"refuge":[North.REFUGE.x,North.REFUGE.y],
		"landing":[North.LANDING.x,North.LANDING.y],
		"relief":relief,
	}
	print("NORTH_MAP=",JSON.stringify(survey))
	quit()
