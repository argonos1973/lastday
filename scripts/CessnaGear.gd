extends RefCounted
## The client moves the four wheels and their oleos separately. The floats
## follow the same displaced triangles as the boats; the host parks at mean level.
const Sea = preload("res://scripts/SeaSwell.gd")
const Contact = preload("res://scripts/WaterContact.gd")
const Course = preload("res://scripts/RiverCourse.gd")
var _wheels: Array[Node3D]
var _legs: Array[Node3D]
var _rudders: Node3D
var _retraction := 0.0
var _rush := AudioStreamPlayer3D.new()
var _spray_wait := 0.0
var _wake: MeshInstance3D
var _sea: Sea.SurfaceSampler
var _seconds := 0.0

func _init(plane) -> void:
	var model: Node3D = plane._visual
	_wheels = [model.get_node("MainWheels"),model.get_node("NoseWheel")]
	_legs = [model.get_node("MainGear"),model.get_node("BowGear")]
	_rudders = model.get_node("WaterRudders")
	_rudders.rotation.x = -1.35
	_wake = load("res://scripts/RowboatWake.gd").new()
	_wake.name = "FloatWake"
	_wake.float_track = plane.TRACK
	_wake.surface_height = _sea_height
	plane.add_child(_wake)
	_rush.name = "FloatWash"
	_rush.bus = AudioSystem.exterior_bus()
	var loop := load("res://assets/audio/sailing/hull_rush_loop.wav").duplicate() as AudioStreamWAV
	loop.loop_mode = AudioStreamWAV.LOOP_FORWARD
	loop.loop_end = int(loop.get_length()*loop.mix_rate)
	_rush.stream = loop
	_rush.unit_size = 5
	_rush.max_distance = 80
	_rush.max_db = -6
	plane.add_child(_rush)

func advance(plane, speed: float, rudder: float, delta: float) -> void:
	var target := 0.0 if plane.gear_down else 1.0
	var forward: float = -plane.global_basis.z.dot(plane.velocity)
	_retraction = target if plane.landed else move_toward(_retraction,target,delta*1.55)
	for i in 2:
		var radius := .269 if i==0 else .202
		_wheels[i].position.y = radius+_retraction*plane.GEAR_TRAVEL
		_legs[i].position.y = _wheels[i].position.y
		if plane.on_wheels:
			_wheels[i].rotate_x(-forward*delta/radius)
	var raised := smoothstep(3,9,speed) if plane.afloat else 1.0
	_rudders.rotation.x = move_toward(_rudders.rotation.x,-1.35*raised,delta*3.5)
	for blade: Node3D in _rudders.get_children():
		blade.rotation.y = .55*rudder*(1-raised)
	var wet: bool = plane.afloat and not plane.destroyed and forward>.35
	var strength := clampf(speed/22,.08,1)
	if wet or not _wake.samples.is_empty():
		_seconds = Sea.seconds()
		var stern: Vector3 = plane.to_global(Vector3(0,plane.waterline(speed)+.02,lerpf(2.3,.51,smoothstep(4,19,speed))))
		_wake.advance(delta,stern,plane.global_basis.x,strength if wet else 0.0,plane.landed and not plane.afloat)
	if not wet:
		_spray_wait = 0.0
		_rush.stop()
		return
	_rush.volume_db = lerpf(-25,-6,strength)
	_rush.pitch_scale = lerpf(.8,1.2,strength)
	if not _rush.playing:
		_rush.play()
	_spray_wait -= delta
	if _spray_wait > 0:
		return
	_spray_wait = Contact.TYRE_INTERVAL
	for side: int in [-1,1]:
		var point: Vector3 = plane.to_global(Vector3(side*plane.TRACK,plane.waterline(speed),.34))
		var jet: Vector3 = plane.global_basis*Vector3(side*1.7,0,2.1)*strength
		Contact.splash(plane.world,point,strength,jet,Contact.Source.TYRE,plane)

func _sea_height(p: Vector3) -> float:
	if _sea:
		var y := _sea.height_at(p,_seconds)
		if is_finite(y):
			return y
	return Course.SEA_Y

func swell(plane, seconds: float) -> Transform3D:
	var at: Vector3 = plane.global_position
	if not Sea.BOUNDS.has_point(Vector2(at.x,at.z)):
		return Transform3D.IDENTITY
	if not _sea:
		var water := plane.world.get_node_or_null("CoastalWater") as RiverWater
		_sea = water.sea_surface if water else null
	if not _sea:
		return Sea.pose(at,plane.global_basis,seconds,1.0,Sea.wind_scale(plane.world,seconds))
	var across: Vector3 = plane.global_basis.x*plane.TRACK
	var along: Vector3 = plane.global_basis.z*2.35
	var port := _sea.height_at(at-across,seconds)
	var starboard := _sea.height_at(at+across,seconds)
	var bow := _sea.height_at(at-along,seconds)
	var stern := _sea.height_at(at+along,seconds)
	var height := (port+starboard+bow+stern)*.25
	if not is_finite(height):
		return Transform3D.IDENTITY
	var up := Vector3((port-starboard)/(2.0*plane.TRACK),1,(bow-stern)/4.7).normalized()
	return Transform3D(Basis(Quaternion(Vector3.UP,up)),Vector3.UP*(height-Course.SEA_Y))
