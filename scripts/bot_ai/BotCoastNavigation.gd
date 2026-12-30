extends RefCounted
## Separate small coastal graphs; the mainland's native navigation is unchanged.
const Coast=preload("res://scripts/EastCoast.gd")
const River = preload("res://scripts/bot_ai/BotRiverPassage.gd")
var river := River.new()
# The ocean now spans 46 km2. Match the sea mesh offshore; the berth
# approach and the final landing still sample the full hull at metre scale.
const SEA_CELL:=8.0
const HULL_CLEARANCE:=3.2
## Sea graphs keyed by quantized requirements:
## a 15 m cruiser cannot pivot where a rowboat barely floats, so every draft
## class gets its own solid map instead of sharing the .32 m rowing floor.
var _sea_grids: Dictionary={}
var _islands: Dictionary={}
var _open_sea_cache: Dictionary={}

# The shore and the mainland now end at the same Z. Reject points beyond
# the last row before a zero depth outside the map looks like dry ground.
static func in_world(pos: Vector3) -> bool:
	return pos.x > -Coast.BOUNDS.position.x and pos.x < Coast.BOUNDS.end.x \
		and pos.z > Coast.BOUNDS.position.y and pos.z < Coast.BOUNDS.end.y

static func island_at(pos: Vector3) -> int:
	if not pos.is_finite() or pos.x<600:
		return 0
	if Coast.Landscape.height_at(pos,Coast.LANDSCAPE_OFFSET)<Coast.WATER_Y-.05:
		return 0
	var best := -1
	var best_dist := INF
	for i in Coast.ISLANDS.size():
		var c: Vector3 = Coast.ISLANDS[i]
		var d := Vector2(pos.x-c.x,pos.z-c.z).length_squared()
		var reach: float = Coast.ISLAND_REACH[i]
		# The islands are finite landing authorities, not a partition of every
		# dry/eastern cell. Without a radius an isolated sandbar or future
		# mainland shelf could be assigned to the wrong island graph forever.
		if d <= reach*reach and d < best_dist:
			best_dist = d
			best = i+1
	return best

func prepare(world) -> void:
	_build_sea()
	# Build each hull class during loading, not on the first bot's boarding tick.
	if world.get("east_boats") is Dictionary:
		for boat in world.east_boats.values():
			if is_instance_valid(boat) and boat.boat_id != "eastfish" and boat.has_method("nav_requirements"):
				var req: Vector2 = boat.nav_requirements()
				_build_sea(req.x, req.y)
	for island in range(Coast.ISLANDS.size()+1):
		island_nav(world,island)

class IslandNav extends NavPathfinding:
	var origin:=Vector3.ZERO
	var coastal_depth: Callable
	func world_to_grid(pos: Vector3) -> Vector2i:
		return super(pos-origin)
	func grid_to_world(cell: Vector2i) -> Vector3:
		return super(cell)+origin
	func _block_river_cells(_segments: Array, _road_test: Callable = Callable()) -> void:
		for x in _grid_size:
			for z in _grid_size_z:
				var cell:=Vector2i(x,z)
				var p:=grid_to_world(cell)
				if coastal_depth.is_valid():
					if float(coastal_depth.call(p))>.02:
						_grid[cell]=true
					continue
				var h:=Coast.Landscape.height_at(p,Coast.LANDSCAPE_OFFSET)
				if h<Coast.WATER_Y+.06:
					_grid[cell]=true

func invalidate_island(pos: Vector3) -> void:
	if pos.x >= 600:
		_islands.erase(island_at(pos))

func island_nav(world, island: int) -> NavPathfinding:
	if _islands.has(island):
		return _islands[island]
	var nav:=IslandNav.new()
	# Island id 1..N maps to Coast.ISLANDS[id-1]; grid size follows land size.
	const GRIDS := {1:Vector2i(144,100),2:Vector2i(100,80),3:Vector2i(130,110),
		4:Vector2i(190,130),5:Vector2i(145,110),6:Vector2i(160,120),7:Vector2i(190,130),
		8:Vector2i(152,116),9:Vector2i(174,132),10:Vector2i(180,146),11:Vector2i(160,120)}
	if island>=1 and island<=Coast.ISLANDS.size():
		nav.origin=Coast.ISLANDS[island-1]
		var g: Vector2i=GRIDS[island]
		nav._grid_size=g.x
		nav._grid_size_z=g.y
	if island==0:
		nav.origin=Vector3(480,0,Coast.BOUNDS.get_center().y)
		nav._grid_size=80
		nav._grid_size_z=ceili(Coast.BOUNDS.size.y*.5)+12
		nav.coastal_depth=func(p: Vector3) -> float:
			if not in_world(p):
				return INF
			return maxf(world.get_sea_walk_depth_at(p),world.get_river_depth_at(p))
	nav._z_offset=nav._grid_size_z/2
	var blockers: Array=[]
	var tents:=Coast.Military.tents()
	for blocker: Dictionary in world.wildlife_blockers:
		if blocker.get("retired",false):
			continue
		var relative: Vector3=blocker.pos-nav.origin
		if absf(relative.x)>nav._grid_size+12 or absf(relative.z)>nav._grid_size_z+12:
			continue
		var tent_shell:=false
		if bool(blocker.get("tent_open",false)):
			tent_shell=(blocker.pos as Vector3).distance_squared_to(Coast.Military.DEPOT.pos)<.1
			for tent: Dictionary in tents:
				if (tent.pos as Vector3).distance_squared_to(blocker.pos)<.1:
					tent_shell=true
					break
		if island > Coast.INNER.size():
			# A lodge's narrow wall can lie between two 2 m grid centres.
			# Dilate on the graph only, leaving the centre of the doorway open.
			blockers.append({"pos":blocker.pos,"radius":float(blocker.radius)+.66})
		elif not tent_shell:
			blockers.append(blocker)
	nav.build(blockers,[])
	_islands[island]=nav
	return nav

func _safe_water(pos: Vector3, draft: float, clearance: float) -> bool:
	if not Coast.BOUNDS.grow(-clearance).has_point(Vector2(pos.x,pos.z)):
		return false
	for i in 9:
		var p:=pos if i==8 else pos+Vector3.RIGHT.rotated(Vector3.UP,i*TAU/8)*clearance
		if Coast.EastCoastDepth.depth(p)<draft:
			return false
		if p.x>=499.0 and p.x<=516.0 and p.z>=682.5 and p.z<=696.9:
			return false
	return true

static func _draft_key(draft: float, clearance: float) -> String:
	return "%d:%d" % [roundi(draft*100.0), roundi(clearance*100.0)]

func _build_sea(draft := .32, clearance := HULL_CLEARANCE) -> AStarGrid2D:
	var key := _draft_key(draft, clearance)
	if _sea_grids.has(key):
		return _sea_grids[key]
	var grid:=AStarGrid2D.new()
	grid.offset=Coast.BOUNDS.position+Vector2.ONE*SEA_CELL*.5
	var interior:=Coast.BOUNDS.grow(-clearance)
	var start:=Vector2i(((interior.position-grid.offset)/SEA_CELL).ceil())
	var end:=Vector2i(((interior.end-grid.offset)/SEA_CELL).ceil())
	grid.region=Rect2i(start,end-start)
	grid.cell_size=Vector2.ONE*SEA_CELL
	grid.diagonal_mode=AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.default_estimate_heuristic=AStarGrid2D.HEURISTIC_OCTILE
	grid.update()
	# Only the mainland shelf and the padded island heightfields can be
	# shallow. Everywhere else the bed is 6 m down by construction, so the
	# open sea needs no depth samples however far the rectangle extends.
	var margin:=clearance+SEA_CELL
	var shallows: Array[Rect2]=[Rect2(Coast.BOUNDS.position,Vector2(40.0,Coast.BOUNDS.size.y)).grow(margin)]
	# Reserve the working berth even when the trawler is out. A shortcut can
	# pass half a cell closer to the quay than the centre of its grid square.
	var port := Coast.SALINAS_RAMP.merge(Coast.SALINAS_HEAD).merge(Coast.FISHING_BERTH).grow(clearance+SEA_CELL*.5)
	shallows.append(port)
	# The northern mountain front pushes the beach as much as 300 m east of
	# the historic x=500 coastline. Sample that whole curved shelf; treating it
	# as automatically deep would route hulls across dry slopes.
	shallows.append(Rect2(Coast.BOUNDS.position,Vector2(340.0,-500.0-Coast.BOUNDS.position.y)).grow(margin))
	for field: Dictionary in Coast.Landscape.data().fields:
		shallows.append(Rect2(Vector2(float(field.x)+Coast.LANDSCAPE_OFFSET.x,float(field.z)+Coast.LANDSCAPE_OFFSET.z),
			Vector2((int(field.nx)-1)*float(field.step),(int(field.nz)-1)*float(field.step))).grow(margin))
	for area: Rect2 in shallows:
		var lo:=Vector2i(((area.position-grid.offset)/SEA_CELL).ceil()).max(start)
		var hi:=Vector2i(((area.end-grid.offset)/SEA_CELL).ceil()).min(end)
		for x in range(lo.x,hi.x):
			for z in range(lo.y,hi.y):
				var cell:=Vector2i(x,z)
				var p:=grid.get_point_position(cell)
				if port.has_point(p) or not _safe_water(Vector3(p.x,0,p.y),draft,clearance):
					grid.set_point_solid(cell)
	_sea_grids[key]=grid
	return grid

func _wet_cell(pos: Vector3, grid: AStarGrid2D) -> Vector2i:
	var c:=Vector2i(((Vector2(pos.x,pos.z)-grid.offset)/SEA_CELL).round())
	for r in range(11):
		var best:=Vector2i(-1,-1)
		var distance:=INF
		for x in range(c.x-r,c.x+r+1):
			for z in range(c.y-r,c.y+r+1):
				var cell:=Vector2i(x,z)
				if not grid.region.has_point(cell) or grid.is_point_solid(cell):
					continue
				var d: float=grid.get_point_position(cell).distance_squared_to(Vector2(pos.x,pos.z))
				if d<distance:
					best=cell
					distance=d
		if best.x>=0:
			return best
	return Vector2i(-1,-1)

func _water_line_clear(a: Vector2, b: Vector2, grid: AStarGrid2D) -> bool:
	var steps:=maxi(1,ceili(a.distance_to(b)/(SEA_CELL*.5)))
	var prev:=Vector2i(((a-grid.offset)/SEA_CELL).round())
	for i in range(steps+1):
		var c:=Vector2i(((a.lerp(b,float(i)/steps)-grid.offset)/SEA_CELL).round())
		if not grid.region.has_point(c) or grid.is_point_solid(c):
			return false
		# The shortcut must obey the same corner rule as the A* search.
		if c.x!=prev.x and c.y!=prev.y and (grid.is_point_solid(Vector2i(c.x,prev.y)) \
				or grid.is_point_solid(Vector2i(prev.x,c.y))):
			return false
		prev=c
	return true

## draft/clearance select the vessel's graph: the default is the rowing floor,
## a deep keel routes around the shallow coves it physically cannot swing in.
func sea_path(start: Vector3, goal: Vector3, draft := .32, clearance := HULL_CLEARANCE) -> Array:
	var inland_start := start.x < Coast.BOUNDS.position.x
	var inland_goal := goal.x < Coast.BOUNDS.position.x
	if not inland_start and not inland_goal:
		return _open_sea_path(start, goal, draft, clearance)
	var points := river.channel()
	var first := river.station(start) if inland_start else points.size() - 1
	var last := river.station(goal) if inland_goal else points.size() - 1
	if first < 0 or last < 0:
		return []
	var path: Array = []
	if not inland_start:
		path = _open_sea_path(start, points.back(), draft, clearance)
		if path.is_empty():
			return []
	var step := 1 if last >= first else -1
	for i in range(first, last + step, step):
		path.append(points[i])
	if not inland_goal:
		var coast_leg := _open_sea_path(points.back(), goal, draft, clearance)
		if coast_leg.is_empty():
			return []
		path.append_array(coast_leg)
	return path

func _open_sea_path(start: Vector3, goal: Vector3, draft := .32, clearance := HULL_CLEARANCE) -> Array:
	var grid:=_build_sea(draft, clearance)
	var a:=_wet_cell(start, grid)
	var b:=_wet_cell(goal, grid)
	if a.x<0 or b.x<0:
		return []
	# The sea graph and bathymetry are static during a session. Boats ask for
	# the same berth/island corridors repeatedly. Cache by wet endpoint cell.
	var key := "%s|%d:%d>%d:%d" % [_draft_key(draft, clearance),a.x,a.y,b.x,b.y]
	if _open_sea_cache.has(key):
		return (_open_sea_cache[key] as Array).duplicate()
	var raw:=grid.get_point_path(a,b)
	var result: Array=[]
	var i:=0
	while i<raw.size():
		result.append(Vector3(raw[i].x,Coast.MOORING.y,raw[i].y))
		if i+1==raw.size():
			break
		# Test the whole leg first, then shorten to a verified shortcut.
		# A multi-kilometre straight crossing needs just one visibility scan.
		var near:=i+1
		var far:=raw.size()-1
		if _water_line_clear(raw[i],raw[far],grid):
			i=far
			continue
		while far-near>1:
			var mid: int = (near+far)/2
			if _water_line_clear(raw[i],raw[mid],grid):
				near=mid
			else:
				far=mid
		i=near
	if _open_sea_cache.size()>256:
		_open_sea_cache.clear()
	_open_sea_cache[key]=result.duplicate()
	return result
