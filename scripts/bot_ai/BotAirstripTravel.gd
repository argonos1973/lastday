extends RefCounted
## A fixed-wing trip joins two surveyed strips. The pilot commands the same
## throttle, rudder and elevator as a player; never set transforms or velocity.
const Cessna = preload("res://scripts/Cessna.gd")
const Roads = Cessna.Roads
const TAXI := 5.5
const FINAL := 26.0
const ALTITUDE := 104.0
const MIN_FUEL := 47.0

static func connects(at: Vector3, goal: Vector3) -> bool:
	return (at.distance_to(Cessna.STAND)<16 and goal.distance_to(Roads.GRASS_STAND)<138) \
		or (at.distance_to(Roads.GRASS_STAND)<16 and goal.distance_to(Cessna.STAND)<235)

static func begin(plane: Cessna, trip: Dictionary, goal: Vector3) -> bool:
	if not connects(plane.position,goal):
		return false
	var east := plane.position.x < goal.x
	trip.site = Roads.GRASS_STAND if east else Cessna.STAND
	trip.stage = "taxi"
	trip.stage_age = 0.0
	trip.leg = 0
	trip.stopped = 0.0
	return true

static func _course(plane: Cessna, target: Vector3, speed: float, lift := 0.0) -> void:
	var local := plane.to_local(target)
	var steering := atan2(-local.x,-local.z)
	var v := Vector2(plane.velocity.x,plane.velocity.z).length()
	var throttle := clampf((speed-v)*1.1,-1,1)
	if speed > 0 and plane.on_wheels and v<12 and plane.test_move(plane.global_transform,-plane.global_basis.z*(1.5+v*v/(2*Cessna.BRAKE))):
		throttle = -1.0
	plane.accept_input(plane.occupant,Vector4(throttle,steering*2.6,0,lift))

static func _taxi(plane: Cessna, trip: Dictionary, legs: Array, parking: bool) -> void:
	var next: Vector3 = legs[trip.leg]
	var gap := next.distance_to(plane.position)
	if trip.leg < legs.size()-1:
		# At taxi speed the nosewheel needs another half second to turn in.
		if gap<9.4:
			trip.leg += 1
			next = legs[trip.leg]
		_course(plane,next,TAXI)
	elif not parking:
		_course(plane,next,TAXI)
		if gap<7:
			trip.leg = 0
			trip.stage = "takeoff"
			trip.stage_age = 0.0
	else:
		var speed := plane.velocity.length()
		_course(plane,next,0.0 if gap<.7+speed*speed/(2*Cessna.BRAKE) else minf(TAXI,gap*1.5))
		if plane.landed and gap<1.5:
			trip.stage = "park"
			trip.stage_age = 0.0

static func fly(plane: Cessna, trip: Dictionary, delta: float) -> bool:
	var pos := plane.global_position
	var east: bool = trip.site == Roads.GRASS_STAND
	var from := Roads.RUNWAY if east else Roads.GRASS_RUNWAY
	var to := Roads.GRASS_RUNWAY if east else Roads.RUNWAY
	var along := Vector3.RIGHT if east else Vector3.LEFT
	var speed := Vector2(plane.velocity.x,plane.velocity.z).length()
	trip.stopped = float(trip.stopped)+delta if speed < .25 else 0.0
	if trip.stopped>8 or trip.stage_age>190:
		return false
	match trip.stage:
		"taxi":
			var departure := from+Vector3.LEFT*(204 if east else 32)
			var turn := departure
			turn.z = Cessna.STAND.z if east else Roads.GRASS_STAND.z
			_taxi(plane,trip,[turn,departure,departure+along*25],false)
		"takeoff":
			_course(plane,from+along*800,Cessna.CRUISE,1)
			if pos.y>ALTITUDE-7:
				trip.stage = "cruise"
				trip.stage_age = 0.0
		"cruise":
			# Turn onto final before descending over the trees at either end.
			var gate := to-along*(935 if east else 1210)
			var lift := clampf((ALTITUDE-pos.y)*.09-plane.velocity.y*.045,-.7,1)
			_course(plane,gate,36,lift)
			if Vector2(pos.x-gate.x,pos.z-gate.z).length()<125:
				trip.stage = "final"
				trip.stage_age = 0.0
		"final":
			var aim := to-along*(159 if east else 401)
			var distance := (aim-pos).dot(along)
			var height := clampf(distance*.126,0,ALTITUDE-to.y)
			var sink := -speed*.126 if height>1.4 else -1.25
			var descent := clampf(sink+(to.y+height-pos.y)*.62,-Cessna.SINK,Cessna.CLIMB)
			var target := Vector3(pos.x,to.y,to.z)+along*90
			_course(plane,target,FINAL,descent/(Cessna.SINK if descent<0 else Cessna.CLIMB))
			if plane.on_wheels:
				trip.stage = "rollout"
				trip.stage_age = 0.0
		"rollout":
			var turnoff := to+Vector3.RIGHT*(32 if east else 204)
			var turn := turnoff
			turn.z = trip.site.z
			_taxi(plane,trip,[turnoff,turn,trip.site],true)
		_:
			return false
	return true
