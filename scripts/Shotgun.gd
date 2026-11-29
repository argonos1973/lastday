extends RefCounted
## Shared weapon data and deterministic pellet pattern for local, remote and bot shots.
const NAME := "Escopeta de corredera"
const LEGACY_NAME := "Muestra de escopeta"
const MODEL := "res://assets/models/environment/east_coast/exhibit.glb"
const SHELLS := "Cartuchos de corredera"
const CAPACITY := 5
const PELLETS := 8
const DAMAGE := 10.0
const SPEED := 380.0
const RANGE := 70.0
const INSERT_TIME := .75
const GUNS := ["Fusil de asalto","Rifle francotirador",NAME]

static func is_shell(name_: String) -> bool:
	return name_==SHELLS

static func pellet_directions(direction: Vector3) -> Array[Vector3]:
	var forward:=direction.normalized()
	var side:=forward.cross(Vector3.UP).normalized()
	if side.length_squared()<.1:
		side=Vector3.RIGHT
	var up:=side.cross(forward).normalized()
	var result: Array[Vector3]=[]
	for i in PELLETS:
		var angle:=i*2.3999632297
		var radius:=tan(deg_to_rad(2.5))*sqrt(float(i)/(PELLETS-1))
		result.append((forward+(side*cos(angle)+up*sin(angle))*radius).normalized())
	return result

static func grips(actor) -> void:
	# Source is measured in metres, turned so the muzzle points along -Z.
	actor._rg_eye=Vector3(0,.077,-.07)
	actor._rg_right_knuckle=Vector3(.018,-.005,-.03)
	actor._rg_left_knuckle=Vector3(.024,.004,-.445)
	actor._rg_left_thumb=Vector3(-.024,.035,-.450)
	actor._rg_right_grip=Vector3(.018,-.01,-.055)
	actor._rg_left_grip=Vector3(-.02,.025,-.445)

static func cycle(actor) -> void:
	if not is_instance_valid(actor._rifle_model):
		return
	var pump:=actor._rifle_model.find_child("pump",true,false) as Node3D
	if pump==null:
		return
	var rest: Vector3=pump.get_meta("pump_rest",pump.position)
	pump.set_meta("pump_rest",rest)
	var tween: Tween=pump.get_meta("pump_tween") if pump.has_meta("pump_tween") else null
	if tween!=null and tween.is_valid():
		tween.kill()
	pump.position=rest
	tween=actor.create_tween()
	pump.set_meta("pump_tween",tween)
	tween.tween_interval(.18)
	tween.tween_property(pump,"position",rest-Vector3.BACK*.085,.17)
	tween.parallel().tween_method(func(offset: float): pump_hand(actor,offset),0.0,.085,.17)
	tween.tween_property(pump,"position",rest,.2)
	tween.parallel().tween_method(func(offset: float): pump_hand(actor,offset),.085,0.0,.2)

static func pump_hand(actor, offset: float) -> void:
	if actor._mounted_rifle_item!=NAME: return
	actor._rg_left_knuckle=Vector3(.024,.004,-.445+offset)
	actor._rg_left_thumb=Vector3(-.024,.035,-.450+offset)
	if is_instance_valid(actor._rifle_left_hand_grip):
		actor._rifle_left_hand_grip.position=Vector3(-.02,.025,-.445+offset)
