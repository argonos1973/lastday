extends SceneTree
## Read the shipped terrain, not a second approximation of the terrain bake.
const West = preload("res://scripts/WestTerrain.gd")
const Course = preload("res://scripts/RiverCourse.gd")
const Relief = preload("res://tools/web/MapRelief.gd")

func xz(p) -> Array:
	return [snappedf(p.x, .1), snappedf(p.z, .1)]

func path(points) -> Array:
	var line := []
	for p in points:
		line.append(xz(p))
	return line

func contours(terrain: West, level: float, stride: int, reservoir := false) -> Array:
	var pitch := West.STEP * stride
	var end := West.DAM.x if reservoir else GameConst.WEST_SEAM
	var size := Vector2i(roundi((end-West.ORIGIN.x)/pitch), roundi((GameConst.MOUNTAIN_SOUTH-West.ORIGIN.y)/pitch))
	var mask := BitMap.new()
	mask.create(size)
	for z in size.y:
		for x in size.x:
			var h := terrain.heights[z * stride * West.NX + x * stride]
			if (h < level) == reservoir:
				mask.set_bit(x,z,true)
	var rings := []
	for poly in mask.opaque_to_polygons(Rect2i(Vector2i.ZERO,size),1.1):
		var ring := []
		for p: Vector2 in poly:
			var pos := West.ORIGIN + p*pitch
			ring.append([int(pos.x), int(minf(pos.y, GameConst.MOUNTAIN_SOUTH))])
		if ring.size() >= 3:
			rings.append(ring)
	return rings

func channel(rows: PackedVector4Array, offset: Vector2) -> Array:
	var banks := [[],[]]
	for p in rows:
		var side := Vector2(p.x,p.z) + offset*p.w
		var other := Vector2(p.x,p.z) - offset*p.w
		banks[0].append([side.x,side.y])
		banks[1].append([other.x,other.y])
	return banks

func inland() -> Dictionary:
	# Include the northern heightfield's rows as well as the mainland bed.
	var course := Course.water_segments()
	var reaches := {}
	for s: Dictionary in course + Course.west_pass(course):
		if s.reach == "lake":
			continue
		if not reaches.has(s.reach):
			reaches[s.reach] = [[],[]]
		for bank in 2:
			var line: Array = reaches[s.reach][bank]
			var signum := 1 if bank == 0 else -1
			if line.is_empty():
				line.append(xz(s.a + Vector3(s.normal_a.x,0,s.normal_a.y)*s.wa*signum))
			line.append(xz(s.b + Vector3(s.normal_b.x,0,s.normal_b.y)*s.wb*signum))
	return reaches

func _initialize() -> void:
	var terrain := load(West.FILE) as West
	var service := []
	for x in range(int(West.JUNCTION.x),int(West.HALL.x)-1,-West.STEP):
		service.append(xz(West.service_road(x)))
	var trail := [xz(West.STEPS+Vector3.FORWARD*4),xz(West.STEPS),xz(West.STEPS+Vector3.BACK*24)]
	for p: Vector2 in West.TRAIL:
		trail.append([p.x,p.y])
	var streams := []
	for rows in terrain.tributaries:
		streams.append(channel(rows,Vector2.RIGHT))
	var ridges := []
	for level in [40,65,90,115]:
		ridges.append(contours(terrain,level,4))
	var survey := {
		"relief":Relief.sample(West.ORIGIN,Vector2(GameConst.WEST_SEAM,GameConst.MOUNTAIN_SOUTH),
			West.STEP*4,terrain.height,[terrain.trees]),
		"ridges":ridges, "reservoir":contours(terrain,West.RESERVOIR,1,true),
		"river":channel(terrain.river,Vector2.DOWN), "streams":streams, "falls":path(terrain.cascades),
		"channels":inland(), "lake":xz(Course.LAKE)+[Course.LAKE_SIZE.x*.425,Course.LAKE_SIZE.y*.425],
		"road":path(terrain.road), "service":service, "trail":trail,
		"summitRoad":path(HighMountainZone.get_road_polyline_3d()),
		"ford":[Course.PASS_FORD.x,Course.PASS_FORD.y],
		"dam":xz(West.DAM), "lock":[West.UPPER_GATE,West.LOCK_Z,West.LOWER_GATE,West.LOCK_WIDTH],
		"village":xz(West.BELFRY), "landing":xz(West.LANDING),
		"mill":xz(West.MILL), "hall":xz(West.HALL), "power":xz(West.POWER),
		"piers":path([West.MILL_QUAY,West.HALL_QUAY,West.PIER]),
		"pads":path([West.MILL+West.PAD,West.POWER+West.PAD,West.LANDING+West.PAD])
	}
	print("WEST_MAP=",JSON.stringify(survey))
	quit()
