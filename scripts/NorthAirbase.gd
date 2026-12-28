extends RefCounted
## Lince occupies a bench south of the mine road. Coordinates on the apron
## are relative to the centre pad; the two road junctions are world positions.
const Field = preload("res://scripts/Airfield.gd")
const ORIGIN := Vector3(-2448,94,-944)
const CENTER := Vector2(ORIGIN.x,ORIGIN.z)
const HALF := Vector2(88,60)
const EAST := Vector3(-2416,85,-1072)
const WEST := Vector3(-2504,93,-1144)
const JUNCTIONS := [EAST,WEST]
const PADS := [-36,0,36]
const VISITOR := ORIGIN + Vector3(-68,0,0)
const PARKING := [60,70]
const GATE_HALF := 6.0
const CROSSING := -32.0
const GARAGE := Vector2(65,38)
const TOWER := Vector2(-70,38)
const CONTROL := ORIGIN+Vector3(TOWER.x,0,TOWER.y)
const DEPOTS := [Vector2(-72,-44),Vector2(69,-48)]
const TENTS := [ORIGIN+Vector3(-18,0,-48),ORIGIN+Vector3(4,0,-48)]
const HANGAR_HALF := Vector2(14,14)
const HANGAR_Z := 39.0
const PARK_POS_Z := 12.0
const HANGAR_H := 8.5
const APACHE_DOOR := Vector3(2.24,0,-2.71)
static var _structures: Array = []
static var _footprints: Array[Rect2] = []

static func paths() -> Array:
	var a := Vector2(EAST.x,ORIGIN.z+CROSSING)
	var b := Vector2(WEST.x,a.y)
	var c := CENTER+Vector2(52,CROSSING)
	var d := CENTER+Vector2(52,18)
	var e := Vector2(WEST.x,d.y)
	var service := [d]
	var spurs := []
	var crossing := [Vector2(EAST.x,EAST.z),a]
	for tent: Vector3 in [TENTS[1],TENTS[0]]:
		var junction := Vector2(tent.x,a.y)
		crossing.append(junction)
		spurs.append([junction,Vector2(tent.x,tent.z),Vector2(tent.x,tent.z-3.4)])
	for i in range(PADS.size()-1,-1,-1):
		var turn := CENTER+Vector2(PADS[i]+8,18)
		service.append(turn)
		spurs.append([turn,CENTER+Vector2(PADS[i]+8,APACHE_DOOR.z),CENTER+Vector2(PADS[i]+APACHE_DOOR.x,APACHE_DOOR.z)])
		spurs.append([turn,CENTER+Vector2(PADS[i]+8,HANGAR_Z)])
	return [
		crossing+[b,Vector2(WEST.x,WEST.z)],
		[a,c]+service+[e,b],
		[d,CENTER+Vector2(GARAGE.x,18),CENTER+GARAGE],
		[e,CENTER+Vector2(-68,18),CENTER+Vector2(-68,9)],
	] + spurs

static func inside(x: float, z: float, margin := 0.0) -> bool:
	return absf(x-ORIGIN.x) <= HALF.x+margin and absf(z-ORIGIN.z) <= HALF.y+margin

static func cleared(x: float, z: float, margin := 0.0) -> bool:
	if absf(x-ORIGIN.x) > HALF.x+margin:
		return false
	if inside(x,z,margin):
		return true
	if z < ORIGIN.z:
		for gate: Vector3 in JUNCTIONS:
			if z >= gate.z-margin and absf(x-gate.x) <= 4.0+margin:
				return true
	return false

static func grade(x: float, z: float, natural: float, trail_distance: float) -> float:
	var d := (Vector2(x,z)-CENTER).abs()-HALF
	var outside := Vector2(maxf(d.x,0),maxf(d.y,0)).length()
	# Preserve the pass itself, including its switchback above the east gate.
	var weight := (1.0-smoothstep(5,46,outside))*smoothstep(6,20,trail_distance)
	var h := lerpf(natural,ORIGIN.y,weight)
	if z < ORIGIN.z-HALF.y-4:
		for gate: Vector3 in JUNCTIONS:
			var along := z-gate.z
			if along < 0 or absf(x-gate.x) >= 20:
				continue
			var slope := smoothstep(gate.z,ORIGIN.z-HALF.y-4,z)
			var bench := lerpf(gate.y,ORIGIN.y,slope)
			var blend := smoothstep(0,12,along)*(1.0-smoothstep(6,20,absf(x-gate.x)))
			h = lerpf(h,bench,blend)
	return h

static func pad(index: int) -> Vector3:
	return ORIGIN+Vector3(PADS[index],0,0)

static func parking(index: int) -> Vector3:
	return ORIGIN+Vector3(PARKING[index],0,PARK_POS_Z)

static func sheltered(p: Vector3) -> bool:
	if Field.in_tower(p-CONTROL) or Field.in_tents(p,TENTS):
		return true
	var q := p-ORIGIN
	if absf(q.x) > HALF.x or q.y < -.5 or q.y > HANGAR_H or absf(q.z-HANGAR_Z) > HANGAR_HALF.y:
		return false
	for x: int in PADS:
		if absf(q.x-x) < HANGAR_HALF.x:
			return true
	return absf(q.x-GARAGE.x) <= 11 and absf(q.z-GARAGE.y) <= 10 and q.y < 5

## A finish draws a perimeter box. The other solids sit inside Blender models.
static func _solid(pos: Vector3, size: Vector3, finish := "") -> void:
	_structures.append([pos,size,finish])
	if pos.y-size.y*.5 < 2.0:
		var span := Vector2(size.x,size.z)
		_footprints.append(Rect2(Vector2(pos.x,pos.z)-span*.5,span))

## The dedicated server, pedestrian guide and client all use these walls.
## In particular no box closes the door of a hangar or crosses the taxiway.
static func structures() -> Array:
	if not _structures.is_empty():
		return _structures
	for side in [-1,1]:
		_solid(Vector3(side*HALF.x,1.35,0),Vector3(.38,2.7,HALF.y*2),"concrete")
	_solid(Vector3(0,1.35,HALF.y),Vector3(HALF.x*2,2.7,.38),"concrete")
	var left := -HALF.x
	for gate: Vector3 in [WEST,EAST]:
		var x := gate.x-ORIGIN.x
		_solid(Vector3((left+x-GATE_HALF)*.5,1.35,-HALF.y),Vector3(x-GATE_HALF-left,2.7,.38),"concrete")
		for side in [-1,1]:
			_solid(Vector3(x+side*GATE_HALF,2.6,-HALF.y),Vector3(.56,5.2,.65),"steel")
		_solid(Vector3(x,5.2,-HALF.y),Vector3(GATE_HALF*2+1,1.2,.6),"green")
		_solid(Vector3(x+9,1.55,-54),Vector3(5,3.1,5))
		left = x+GATE_HALF
	_solid(Vector3((left+HALF.x)*.5,1.35,-HALF.y),Vector3(HALF.x-left,2.7,.38),"concrete")
	for x: int in PADS:
		for side in [-1,1]:
			_solid(Vector3(x+side*HANGAR_HALF.x,HANGAR_H*.5,HANGAR_Z),Vector3(.42,HANGAR_H,28))
			_solid(Vector3(x+side*12,3.5,25),Vector3(4,7,.56))
		_solid(Vector3(x,4.25,53),Vector3(28,HANGAR_H,.46))
		_solid(Vector3(x,7.7,25),Vector3(28,1.6,.65))
		_solid(Vector3(x,8.6,HANGAR_Z),Vector3(29,.36,29))
	for side in [-1,1]:
		_solid(Vector3(GARAGE.x+side*11,2.5,GARAGE.y),Vector3(.38,5,20))
	_solid(Vector3(GARAGE.x,2.5,48),Vector3(22,5,.38))
	_solid(Vector3(GARAGE.x,5.2,GARAGE.y),Vector3(23,.5,21))
	for bay: Vector2 in DEPOTS:
		_solid(Vector3(bay.x,1.5,bay.y),Vector3(12,3,4),"khaki")
	return _structures

static func blocked(p: Vector3, margin: float) -> bool:
	if not cleared(p.x,p.z,absf(margin)+1):
		return false
	if _structures.is_empty():
		structures()
	var point := Vector2(p.x,p.z)-CENTER
	for rect: Rect2 in _footprints:
		if rect.grow(maxf(margin,-.15)).has_point(point):
			return true
	return false

static func roof_collision(base: StaticBody3D, center: Vector3, barrel: bool) -> void:
	# Use one solid convex prism above the ceiling instead of loading render
	# meshes into the dedicated world. No extra floor in the hangar.
	var points := PackedVector3Array()
	for side in [-1,1]:
		if barrel:
			for i in range(17):
				var a := PI*(i/16.0-.5)
				points.append(Vector3(14.46*sin(a),8.76+3.59*cos(a),side*14.46))
		else:
			for z in [-10.37,10.36]:
				points.append(Vector3(11.51*side,5.33,z))
			for z in [-4.77,9.05]:
				points.append(Vector3(11.51*side,7.53,z))
	var hull := ConvexPolygonShape3D.new()
	hull.points = points
	var shape := CollisionShape3D.new()
	shape.position = center
	shape.shape = hull
	base.add_child(shape)

static func install(world, server: bool) -> void:
	var base := StaticBody3D.new()
	base.name = "BaseLince"
	base.position = ORIGIN
	base.collision_mask = 0
	base.add_to_group("prop_collision")
	world.add_child(base)
	for spec: Array in structures():
		var box := BoxShape3D.new()
		box.size = spec[1]
		var shape := CollisionShape3D.new()
		shape.position = spec[0]
		shape.shape = box
		base.add_child(shape)
	for x in PADS:
		roof_collision(base,Vector3(x,0,HANGAR_Z),true)
	roof_collision(base,Vector3(GARAGE.x,0,GARAGE.y),false)
	Field.control(world,server,CONTROL,true)
	Field.lince_yard(world,server,ORIGIN)
	Field.supplies(world,server,TENTS,true)
	if not server:
		load("res://scripts/AirbaseDetails.gd").new().build(world,base)
