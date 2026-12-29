extends RefCounted
## Client only. Shared workshop, hangar, perimeter and airfield fittings.
const Site = preload("res://scripts/NorthAirbase.gd")
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Works = preload("res://scripts/FrontierWorks.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const PANEL_LENGTH := 12.0
var _root: Node3D

func build(world, base: StaticBody3D) -> void:
	_root = Node3D.new()
	_root.name = "LinceApron"
	base.add_child(_root)
	_perimeter()
	_motor_pool()
	var pads := [Site.VISITOR]
	for i in Site.PADS.size():
		var bay := _hangar(Site.PADS[i],i+1)
		var glass: WindowGlass = base.get_node_or_null("Glass_lince_bay_%d"%Site.PADS[i])
		if glass:
			glass.bind_display(bay)
		var pad := Site.pad(i)
		pads.append(pad)
		Camp.add_helipad(world,"LincePad%d" % (i+1),pad,0)
	Camp.add_helipad(world,"LinceVisitor",Site.VISITOR,0)
	var corners := {}
	for pad: Vector3 in pads:
		for sx in [-1,1]:
			for sz in [-1,1]:
				var at := pad-Site.ORIGIN+Vector3(sx*10,0,sz*10)
				Heritage.place(_root,"lince","Borde",at,175).rotation.y = PI if sz>0 else 0.0
				corners[at+Vector3.UP*.13] = Color("ffe6aa")
	Site.Field.beacons(world,"LinceBeacons",Site.ORIGIN,pads,corners)

func _mark(text: String, at: Vector3, height: float, yaw := PI) -> void:
	var label := Label3D.new()
	label.text = text
	label.font_size = 96
	label.pixel_size = height/72.0
	label.modulate = Color("fff2cf")
	label.outline_size = 3
	label.position = at
	label.rotation.y = yaw
	label.visibility_range_end = 230
	label.double_sided = false
	_root.add_child(label)

func _perimeter() -> void:
	for run: Array in Site.fence_runs():
		_fence(run[0],run[1])
	for gate: Vector3 in Site.JUNCTIONS:
		var x := gate.x-Site.ORIGIN.x
		var at := Vector3(x,0,-Site.HALF.y)
		Heritage.place(_root,"lince","Portico",at,900)
		_mark("BASE   LINCE     /     07",at+Vector3(0,5.2,-.316),.58)
		_mark("MINAS  >" if gate == Site.EAST else "<  PRESA",at+Vector3(0,5.2,.316),.58,0)
		Works.place(_root,"GuardPost",Site.guard(gate),PI,560)
	for bay: Vector2 in Site.DEPOTS:
		var p := Vector3(bay.x,0,bay.y)
		Works.place(_root,"AirStore",p,PI,620)
		_mark("ET  /  07",p+Vector3(0,3.11,2.19),.22,0)

func _fence(center: Vector3, size: Vector3) -> void:
	var length := maxf(size.x,size.z)
	var count := maxi(1,roundi(length/PANEL_LENGTH))
	var span := length/count
	var panels := MultiMesh.new()
	panels.mesh = Heritage.mesh("lince","Cerramiento")
	panels.transform_format = MultiMesh.TRANSFORM_3D
	panels.instance_count = count
	var scale_x := Basis.from_scale(Vector3(span/PANEL_LENGTH,1,1))
	for i in count:
		var offset := Vector3.RIGHT*((i+.5)*span-length*.5)
		panels.set_instance_transform(i,Transform3D(scale_x,offset))
	var fence := MultiMeshInstance3D.new()
	fence.multimesh = panels
	fence.position = center-Vector3.UP*size.y*.5
	fence.rotation.y = signf(center.x)*PI*.5 if size.z>size.x else (PI if center.z<0 else 0.0)
	fence.visibility_range_end = 1120
	fence.visibility_range_end_margin = 35
	_root.add_child(fence)

func _hangar(x: int, number: int) -> MeshInstance3D:
	var p := Vector3(x,0,Site.HANGAR_Z)
	var bay := Works.place(_root,"AircraftBay",p,0,1120)
	Works.place(_root,"BarrelRoof",p,0,1120)
	for s in [-1,1]:
		Heritage.place(_root,"lince","Baliza",p+Vector3(s*12.56,10.51,-14.30),490)
	_mark("L N C   /   0%d" % number,p+Vector3(0,7.29,-14.56),.58)
	_mark("0%d" % number,p+Vector3(0,1.91,13.74),2.65)
	return bay

func _motor_pool() -> void:
	var p := Vector3(Site.GARAGE.x,0,Site.GARAGE.y)
	Works.place(_root,"MotorPool",p,0,1120)
	_mark("MOTOR    /    4 x 4",p+Vector3(0,5.21,-10.56),.54)
