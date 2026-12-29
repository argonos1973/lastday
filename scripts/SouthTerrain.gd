extends Resource
## Physical southern survey. The old 2 m mainland navigation grid still
## terminates at the farms; this resource owns the dry and flooded ground beyond.
const FILE := "res://assets/models/environment/south_terrain.res"
const SURFACE := "res://assets/models/environment/south_surface.res"
const Grid = preload("res://scripts/SurveyGrid.gd")
const Roads = preload("res://scripts/SouthRoutes.gd")
const STEP := Grid.STEP
const TILE := 256
const ORIGIN := Vector2(GameConst.MOUNTAIN_WEST,GameConst.MOUNTAIN_SOUTH)
const END := Vector2(500,GameConst.SOUTH_FAR)
const NX := int((END.x-ORIGIN.x)/STEP)+1
const NZ := int((END.y-ORIGIN.y)/STEP)+1
const WATER := 5.0
const WETLAND := Rect2(-2440,3112,2352,1792)

@export var heights := PackedFloat32Array()
@export var trees: Dictionary[Vector2i, Dictionary] = {}
@export var willows := PackedVector4Array()

static func contains(p: Vector3) -> bool:
	return p.z >= ORIGIN.y and p.z <= END.y and p.x >= ORIGIN.x and p.x <= END.x

func height(x: float, z: float) -> float:
	return Grid.sample(heights,NX,ORIGIN,x,z)

func install_floor(world: Node3D) -> void:
	assert(heights.size() == NX*NZ)
	# A single 6 km heightmap rounds rays just west of a cell edge onto
	# the next cell in shape-local space. Keep wheel contacts local, with
	# one shared row and column of the original survey at every join.
	const CELLS := 128
	for z in range(0,NZ-1,CELLS):
		for x in range(0,NX-1,CELLS):
			var width := mini(CELLS+1,NX-x)
			var patch := PackedFloat32Array()
			for row in range(z,mini(z+CELLS+1,NZ)):
				var start := row*NX+x
				patch.append_array(heights.slice(start,start+width))
			Grid.install(world,"SouthernPlainsFloor_%d_%d"%[x,z],patch,width,ORIGIN+Vector2(x,z)*STEP)

func depth(p: Vector3) -> float:
	if not WETLAND.has_point(Vector2(p.x,p.z)):
		return 0
	return maxf(0,WATER-height(p.x,p.z))

func near_water(p: Vector3, margin: float) -> bool:
	if not WETLAND.grow(margin).has_point(Vector2(p.x,p.z)):
		return false
	if depth(p) > 0:
		return true
	for offset in [Vector3.LEFT,Vector3.RIGHT,Vector3.FORWARD,Vector3.BACK]:
		if depth(p+offset*margin) > 0:
			return true
	return false

func water_hit(origin: Vector3, end: Vector3) -> Vector3:
	if origin.y <= WATER or end.y > WATER:
		return Vector3.INF
	var p := origin.lerp(end,inverse_lerp(origin.y,end.y,WATER))
	return p if depth(p) > .02 else Vector3.INF

func slope_at(x: float, z: float) -> float:
	return Vector2(height(x+2,z)-height(x-2,z),height(x,z+2)-height(x,z-2)).length()*.25

func allows_cover(p: Vector3, margin := 0.0) -> bool:
	if p.x > 470 or Roads.shoulder(p) <= margin or Roads.yard_distance(p.x,p.z)<1+margin:
		return false
	if Roads.terrace(p.x,p.z,Roads.TEJERAS,Roads.GREEN) < margin or Roads.grass_clearance(p.x,p.z) < margin:
		return false
	var stop := Roads.stop_near(p.x,p.z)
	if stop.is_finite() and Roads.terrace(p.x,p.z,stop,Vector2(24,24)) < margin:
		return false
	return not near_water(p,maxf(.8,margin)) and slope_at(p.x,p.z) < .83
