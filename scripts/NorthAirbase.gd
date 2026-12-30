extends RefCounted
## Lince occupies a bench south of the mine road. Coordinates on the apron
## are relative to the centre pad; the two road junctions are world positions.
const Field = preload("res://scripts/Airfield.gd")
const Sites = Field.Sites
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

static func guard(gate: Vector3) -> Vector3:
	return Vector3(gate.x-ORIGIN.x+9,0,-54)

static func access_paths() -> Array:
	# Footpaths only. Tie the new doorways to existing apron junctions, not
	# to the nearest road sample on the other side of a wall.
	var lines := []
	for gate: Vector3 in JUNCTIONS:
		var post := guard(gate)
		lines.append([Vector2(gate.x,CENTER.y+CROSSING),CENTER+Vector2(post.x,CROSSING),
			CENTER+Vector2(post.x,post.z+4),CENTER+Vector2(post.x,post.z)])
	for bay: Vector2 in DEPOTS:
		lines.append([CENTER+Vector2(-56 if bay.x<0 else 52,CROSSING),
			CENTER+Vector2(bay.x,CROSSING),CENTER+bay,CENTER+bay+Vector2.RIGHT*4])
	return lines

static func sheltered(p: Vector3) -> bool:
	if not inside(p.x,p.z):
		return false
	if Field.in_tower(p-CONTROL) or Field.in_tents(p,TENTS):
		return true
	var q := p-ORIGIN
	if q.y < -.5 or q.y > HANGAR_H:
		return false
	if q.z < CROSSING:
		for gate: Vector3 in JUNCTIONS:
			var d := (q-guard(gate)).abs()
			if d.x < 2.38 and d.z < 2.35 and d.y < 3.23:
				return true
		for bay: Vector2 in DEPOTS:
			var d := (Vector2(q.x,q.z)-bay).abs()
			if d.x < 5.9 and d.y < 1.9 and q.y < 3.28:
				return true
		return false
	if absf(q.z-HANGAR_Z) > HANGAR_HALF.y:
		return false
	for x: int in PADS:
		if absf(q.x-x) < HANGAR_HALF.x:
			return true
	return absf(q.x-GARAGE.x) <= 11 and absf(q.z-GARAGE.y) <= 10 and q.y < 5

static func _solid(pos: Vector3, size: Vector3) -> void:
	_structures.append([pos,size])
	if pos.y-size.y*.5 < 2.0:
		var span := Vector2(size.x,size.z)
		_footprints.append(Rect2(Vector2(pos.x,pos.z)-span*.5,span))

static func _gatehouse(p: Vector3, store: bool) -> void:
	# Both models face the apron (+Z). Only the two jambs occupy the front wall.
	var w := 6.0 if store else 2.5
	var d := 2.0 if store else 2.5
	var gap := 1.65 if store else 1.16
	for side in [-1,1]:
		_solid(p+Vector3(side*w,1.62,0),Vector3(.26,3.24,2*d))
		_solid(p+Vector3(side*(w+gap)*.5,1.5,d),Vector3(w-gap,3,.29))
	_solid(p+Vector3(0,1.62,-d),Vector3(2*w,3.24,.3))
	_solid(p+Vector3(0,3.12,d),Vector3(2*w,.26,.32))
	_solid(p+Vector3.UP*3.33,Vector3(2*w+.25,.2,2*d+.25))
	if store:
		_solid(p+Vector3(4.62,.48,-1.24),Vector3(2.36,.96,1.1))
		_solid(p+Vector3(-4.5,.65,-1.11),Vector3(1.67,1.3,.85))
	else:
		_solid(p+Vector3(1.68,.36,-1.04),Vector3(.84,.73,1.78))
		_solid(p+Vector3(-1.53,.22,-1.67),Vector3(1.04,.45,.58))

static func stock(world, kit: Dictionary) -> void:
	for i in JUNCTIONS.size():
		var at := ORIGIN+guard(JUNCTIONS[i])
		Sites.stock(world,kit,"lince_guard_%d"%i,["medical","water"][i],at+Vector3(1.47,.73,-.72),at)
	for i in DEPOTS.size():
		var bay: Vector2 = DEPOTS[i]
		var at := ORIGIN+Vector3(bay.x,0,bay.y)
		Sites.stock(world,kit,"lince_store_%d"%i,["food","headlamp"][i],at+Vector3(3.88,.96,-.88),at+Vector3.RIGHT*4)
	for i in PADS.size():
		var at := pad(i)+Vector3.BACK*(HANGAR_Z+4.26)
		Sites.stock(world,kit,"lince_bay_%d"%i,["water","medical","food"][i],at+Vector3(12,1.19,0),at+Vector3.RIGHT*10.8)
	Sites.stock(world,kit,"lince_control","water",CONTROL+Vector3(.86,Field.LEVEL,-3.35))

## End each run at the gateposts. The scanned panels and the continuous
## physics walls must leave exactly the same two openings.
static func fence_runs() -> Array:
	var runs := []
	for side in [-1,1]:
		runs.append([Vector3(side*HALF.x,1.35,0),Vector3(.38,2.7,HALF.y*2)])
	runs.append([Vector3(0,1.35,HALF.y),Vector3(HALF.x*2,2.7,.38)])
	var left := -HALF.x
	for gate: Vector3 in [WEST,EAST]:
		var x := gate.x-ORIGIN.x
		runs.append([Vector3((left+x-GATE_HALF)*.5,1.35,-HALF.y),Vector3(x-GATE_HALF-left,2.7,.38)])
		left = x+GATE_HALF
	runs.append([Vector3((left+HALF.x)*.5,1.35,-HALF.y),Vector3(HALF.x-left,2.7,.38)])
	return runs

## The dedicated server, pedestrian guide and client all use these walls.
## In particular no box closes the door of a hangar or crosses the taxiway.
static func structures() -> Array:
	if not _structures.is_empty():
		return _structures
	for run: Array in fence_runs():
		_solid(run[0],run[1])
	for gate: Vector3 in [WEST,EAST]:
		var x := gate.x-ORIGIN.x
		for side in [-1,1]:
			_solid(Vector3(x+side*GATE_HALF,2.6,-HALF.y),Vector3(.56,5.2,.65))
		_solid(Vector3(x,5.2,-HALF.y),Vector3(GATE_HALF*2+1,1.2,.6))
		_gatehouse(guard(gate),false)
	for x: int in PADS:
		for side in [-1,1]:
			_solid(Vector3(x+side*HANGAR_HALF.x,HANGAR_H*.5,HANGAR_Z),Vector3(.42,HANGAR_H,28))
			_solid(Vector3(x+side*12,3.5,25),Vector3(4,7,.56))
		_solid(Vector3(x,4.25,53),Vector3(28,HANGAR_H,.46))
		_solid(Vector3(x,7.7,25),Vector3(28,1.6,.65))
		_solid(Vector3(x,8.6,HANGAR_Z),Vector3(29,.36,29))
		for fitting: Array in Sites.bay_fittings(true):
			_solid(Vector3(x,0,HANGAR_Z)+fitting[0],fitting[1])
	for side in [-1,1]:
		_solid(Vector3(GARAGE.x+side*11,2.5,GARAGE.y),Vector3(.38,5,20))
	_solid(Vector3(GARAGE.x,2.5,48),Vector3(22,5,.38))
	_solid(Vector3(GARAGE.x,5.2,GARAGE.y),Vector3(23,.5,21))
	for fitting: Array in Sites.bay_fittings(false):
		_solid(Vector3(GARAGE.x,0,GARAGE.y)+fitting[0],fitting[1])
	for bay: Vector2 in DEPOTS:
		_gatehouse(Vector3(bay.x,0,bay.y),true)
	return _structures

static func blocked(p: Vector3, margin: float) -> bool:
	if not cleared(p.x,p.z,absf(margin)+1):
		return false
	if _structures.is_empty():
		structures()
	var point := Vector2(p.x,p.z)-CENTER
	for rect: Rect2 in _footprints:
		if rect.grow(maxf(margin,-.12)).has_point(point):
			return true
	return false

static func roof_collision(base: StaticBody3D, center: Vector3, barrel: bool, scale_factor := Vector3.ONE) -> void:
	# The warehouse has a raised central clerestory and two lower side aisles.
	var points := PackedVector3Array()
	for side in [-1,1]:
		if barrel:
			for i in range(17):
				var a := PI*(i/16.0-.5)
				points.append(Vector3(14.46*sin(a),8.76+3.59*cos(a),side*14.46))
		else:
			for profile: Vector2 in [Vector2(-7,5.31),Vector2(-7,8),Vector2(0,8.65),Vector2(7,8),Vector2(7,5.31)]:
				points.append(Vector3(profile.x,profile.y,10.36*side)*scale_factor)
			var wing := Vector3(9.24*side,5.70,0)*scale_factor
			Sites.box_shape(base,center+wing,Vector3(4.64,.68,20.72)*scale_factor,Vector3(0,0,-side*.15))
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
		WindowGlass.install(world,base,"lince_bay_%d"%x,"AircraftBay",null,Vector3(x,0,HANGAR_Z))
	roof_collision(base,Vector3(GARAGE.x,0,GARAGE.y),false)
	for bay: Vector2 in DEPOTS:
		roof_collision(base,Vector3(bay.x,0,bay.y),false,Vector3(.545,.605,.2))
	for gate: Vector3 in JUNCTIONS:
		for side in [-1,1]:
			Sites.box_shape(base,guard(gate)+Vector3(0,3.81,side*1.39),Vector3(5.62,.16,3.06),Vector3(side*.37,0,0))
	Field.control(world,server,CONTROL,true)
	Field.lince_yard(world,server,ORIGIN)
	Field.supplies(world,server,TENTS,true)
	if not server:
		load("res://scripts/AirbaseDetails.gd").new().build(world,base)
	if is_instance_valid(world.get("war_damage")):
		for x in PADS:
			_lot(world,base,"lince_bay_%d"%x,Vector2(x,HANGAR_Z),Vector3(30,13,30),8)
		_lot(world,base,"lince_motor",GARAGE,Vector3(23.5,9,21.5),7)
		for i in JUNCTIONS.size():
			var post := guard(JUNCTIONS[i])
			_lot(world,base,"lince_guard_%d"%i,Vector2(post.x,post.z),Vector3(6,5,6),4)
		for i in DEPOTS.size():
			_lot(world,base,"lince_store_%d"%i,DEPOTS[i],Vector3(13,6,5),5)

static func _lot(world, base: StaticBody3D, id: String, at: Vector2, size: Vector3, hits: int) -> void:
	var center := Vector3(at.x,0,at.y)
	var parts := []
	var glass := base.get_node_or_null("Glass_"+id)
	if glass:
		parts.append(glass)
	var art := base.get_node_or_null("LinceApron")
	if art:
		var box := AABB(center-Vector3(size.x,0,size.z)*.5,size)
		for part in art.get_children():
			if (part is MeshInstance3D or part is Label3D) and box.has_point(part.position):
				parts.append(part)
	world.war_damage.building(id,base.transform.translated_local(center),size,hits,
		"Venta" if size.x>10 else "Olmo",parts,[],base)
