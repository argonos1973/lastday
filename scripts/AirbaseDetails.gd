extends RefCounted
## Client only. Shared workshop and hangar meshes, instanced perimeter and paint.
const Site = preload("res://scripts/NorthAirbase.gd")
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Works = preload("res://scripts/FrontierWorks.gd")
const COLORS := {
	"concrete":"a19d8d", "green":"626d54", "steel":"434b47",
	"khaki":"8d815b", "black":"252c2c", "white":"ede7ce",
	"amber":"f7b835", "beacon":"ff391a", "light":"ffe6aa",
}
var _root: Node3D
var _batches := {}

func build(world, base: StaticBody3D) -> void:
	_root = Node3D.new()
	_root.name = "LinceApron"
	base.add_child(_root)
	for spec: Array in Site.structures():
		if not spec[2].is_empty():
			_box(spec[0],spec[1],spec[2])
	_perimeter()
	_control_tower()
	_motor_pool()
	for i in Site.PADS.size():
		_hangar(Site.PADS[i],i+1)
		Camp.add_helipad(world,"LincePad%d" % (i+1),Site.pad(i),0)
	Camp.add_helipad(world,"LinceVisitor",Site.VISITOR,0)
	_taxiway()
	_flush()

func _box(at: Vector3, size: Vector3, paint: String, rot := Vector3.ZERO) -> void:
	var xf := Transform3D(Basis.from_euler(rot)*Basis.from_scale(size),at)
	_batches.get_or_add(paint,[]).append(xf)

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
	for side in [-1,1]:
		for z in range(-60,61,6):
			_box(Vector3(side*88,1.58,z),Vector3(.58,3.22,.45),"steel")
		for x in range(-88,89,4):
			if side < 0 and (absf(x+56) < 7 or absf(x-32) < 7):
				continue
			_box(Vector3(x,1.58,side*60),Vector3(.41,3.22,.58),"steel")
		for y: float in [2.8,3.04]:
			_box(Vector3(side*88,y,0),Vector3(.035,.035,120),"black")
			if side > 0:
				_box(Vector3(0,y,60),Vector3(176,.035,.035),"black")
	for gate: Vector3 in Site.JUNCTIONS:
		var x := gate.x-Site.ORIGIN.x
		_mark("BASE   LINCE     /     07",Vector3(x,5.2,-60.32),.63)
		_mark("MINAS  >" if gate == Site.EAST else "<  PRESA",Vector3(x,5.2,-59.68),.63,0)
		Works.place(_root,"GuardPost",Vector3(x+9,0,-54),0,560)
		for s in [-1,1]:
			_box(Vector3(x+s*6,5.93,-60),Vector3(.29,.3,.29),"beacon")
			for y in range(5):
				_box(Vector3(x+s*6,.28+y*.46,-60),Vector3(.59,.23,.67),"amber")
	for bay: Vector2 in Site.DEPOTS:
		var p := Vector3(bay.x,0,bay.y)
		for side in [-1,1]:
			_box(p+Vector3(0,2.9,2*side),Vector3(12.08,.2,.17),"steel")
			for j in 34:
				_box(p+Vector3(j*.34-5.6,1.5,side*2),Vector3(.11,2.8,.1),"khaki")
			for j in [-1.38,-.62,.62,1.38]:
				_box(p+Vector3(side*6,1.5,j),Vector3(.12,2.64,.076),"white")
		_box(p+Vector3(3.6,2.2,2.07),Vector3(2.7,.72,.06),"green")
		_mark("ET  /  07",p+Vector3(3.6,2.2,2.11),.32,0)

func _hangar(x: int, number: int) -> void:
	var p := Vector3(x,0,Site.HANGAR_Z)
	Works.place(_root,"AircraftBay",p,0,1120)
	Works.place(_root,"BarrelRoof",p,0,1120)
	for s in [-1,1]:
		for j in 5:
			_box(p+Vector3(s*11.5,.03,-19-j*.65),Vector3(2.2,.015,.25),"amber",Vector3(0,-s*.45,0))
		_box(p+Vector3(s*13.6,8.94,-14),Vector3(.26,.32,.26),"beacon")
		_box(p+Vector3(s*9,8.21,-14.22),Vector3(8,.18,.12),"amber")
	_mark("L N C   /   0%d" % number,p+Vector3(0,7.29,-14.56),.58)
	_mark("0%d" % number,p+Vector3(0,1.91,13.74),2.65)

func _control_tower() -> void:
	var p := Vector3(Site.TOWER.x,0,Site.TOWER.y)
	Works.place(_root,"TowerCab",p,0,1370)
	Works.place(_root,"TowerCatwalk",p,0,740)
	for s in [-1,1]:
		_box(p+Vector3(-.58,8,s*3.685),Vector3(4.23,1.48,.14),"green")
		_mark("LINCE",p+Vector3(-.58,8,s*3.782),.97,0 if s>0 else PI)
	_box(p+Vector3.UP*26.73,Vector3(.42,.38,.42),"beacon")

func _motor_pool() -> void:
	var p := Vector3(Site.GARAGE.x,0,Site.GARAGE.y)
	Works.place(_root,"MotorPool",p,0,1120)
	Works.place(_root,"Sawtooth",p,0,1120)
	_mark("MOTOR    /    4 x 4",p+Vector3(0,5.21,-10.56),.54)
	for x: int in Site.PARKING:
		for side in [-1,1]:
			_box(Vector3(x+side*3,.032,24),Vector3(.13,.015,29),"white")
			_box(Vector3(x+side*3,.032,10),Vector3(1.55,.015,.13),"white")
		_box(Vector3(x,.032,40),Vector3(6,.015,.12),"amber")

func _taxiway() -> void:
	for x in range(-78,81,6):
		_box(Vector3(x,.03,-32),Vector3(3.4,.014,.16),"white")
	for gate: Vector3 in Site.JUNCTIONS:
		for z in range(-58,-38,4):
			_box(Vector3(gate.x-Site.ORIGIN.x,.03,z),Vector3(.16,.014,2.4),"white")
	for x: int in Site.PADS + [-68]:
		for side in [-1,1]:
			_box(Vector3(x+side*10,.03,0),Vector3(.16,.012,20),"white")
			_box(Vector3(x,.03,side*10),Vector3(20,.012,.16),"white")
			for dir in [-1,1]:
				_box(Vector3(x+side*10,.064,dir*10),Vector3(.35,.12,.35),"light")
		for z in [-17,17]:
			_box(Vector3(x,.032,z),Vector3(.2,.014,14),"amber")

func _flush() -> void:
	var cube := BoxMesh.new()
	var texture := load(Camp.COAST+"cay_concrete_floor_02_diff_4k.webp")
	for key: String in _batches:
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(COLORS[key])
		if key == "concrete":
			material.albedo_texture = texture
			material.albedo_color = Color(1.53,1.56,1.63)
			material.uv1_triplanar = true
			material.uv1_world_triplanar = true
			material.uv1_scale = Vector3.ONE*.2
		if key in ["beacon","light"]:
			material.emission_enabled = true
			material.emission = Color(COLORS[key])
			material.emission_energy_multiplier = 2.2
		material.roughness = .83
		var batch := MultiMesh.new()
		batch.mesh = cube
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.instance_count = _batches[key].size()
		for i in batch.instance_count:
			batch.set_instance_transform(i,_batches[key][i])
		var node := MultiMeshInstance3D.new()
		node.name = key
		node.multimesh = batch
		node.material_override = material
		node.visibility_range_end = 340 if key in ["black","white","light","amber"] else 1120
		node.visibility_range_end_margin = 35
		_root.add_child(node)
