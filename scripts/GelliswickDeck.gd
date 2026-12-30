extends RefCounted
## The GLB and these unscaled local boxes are produced together in Blender.
## A walker follows the next tread from its own feet, never the topmost roof.
const LAYOUT = preload("res://assets/models/props/gelliswick_deck.tres")
const DECK := 2.10
const CABINS := 5.60
const BRIDGE := 9.10
const HELM := Vector3(0, BRIDGE, 6.94)
const WHEEL := Vector3(0, BRIDGE+1.34, 7.45)
const GATE_Z := -10.05
const GATE_X := 6.65
const STEP := .26
const CLEARANCE := .34
const HEADROOM := 2.72

var floors: Array[AABB] = []
var solids: Array[AABB] = []
var rod_racks: PackedVector3Array = LAYOUT.get_meta("rod_racks")
var galley: Vector3 = LAYOUT.get_meta("galley")
var _blocked: Array[AABB] = []
var _camera: Array[AABB] = []

func _init() -> void:
	# Binary exports keep the AABBs but lose the array type in resource metadata.
	floors.assign(LAYOUT.get_meta("floors"))
	solids.assign(LAYOUT.get_meta("solids"))
	for box in solids:
		# Inflate once for the footprint and the visible (not shrunken) avatar.
		_blocked.append(AABB(box.position - Vector3(CLEARANCE, HEADROOM, CLEARANCE),
			box.size + Vector3(2*CLEARANCE, HEADROOM-.07, 2*CLEARANCE)))
	for box: AABB in floors + solids:
		_camera.append(box.grow(.105))

func _support(at: Vector2, previous: float) -> Vector3:
	var surface := -INF
	for box in floors:
		if absf(box.end.y-previous) <= STEP and at.x >= box.position.x and at.x <= box.end.x \
				and at.y >= box.position.z-.0001 and at.y <= box.end.z+.0001:
			surface = maxf(surface, box.end.y)
	if surface == -INF or absf(at.x) > 5.84:
		return Vector3.INF
	var p := Vector3(at.x, surface, at.y)
	for box in _blocked:
		if box.has_point(p):
			return Vector3.INF
	return p

func supported(feet: Vector3) -> bool:
	return feet.is_finite() and absf(_support(Vector2(feet.x, feet.z), feet.y).y-feet.y) < .012

func walk(feet: Vector3, target: Vector2) -> Vector3:
	if not feet.is_finite() or not target.is_finite():
		return feet
	var travel := target-Vector2(feet.x,feet.z)
	if travel.is_zero_approx() or travel.length_squared() > 40.0*40.0:
		return feet
	# Sweep even a coalesced network step. A rejected diagonal can slide
	# along the bulkhead, but cannot skip a riser or cut through a locker.
	var samples := ceili(travel.length()/.115)
	var d := travel/float(samples)
	for i in samples:
		var here := Vector2(feet.x,feet.z)
		var p := _support(here+d, feet.y)
		if not p.is_finite() and d.x != 0.0 and d.y != 0.0:
			p = _support(here+Vector2(d.x,0), feet.y)
			if not p.is_finite():
				p = _support(here+Vector2(0,d.y), feet.y)
		if not p.is_finite():
			break
		feet = p
	return feet

func camera_position(eye: Vector3, desired: Vector3) -> Vector3:
	var lens := desired
	for box in _camera:
		if box.has_point(eye):
			return eye
		var hit = box.intersects_segment(eye, lens)
		if hit is Vector3:
			lens = hit.move_toward(eye,.045)
	return lens

## Fit the curled sleep pose along the aisle or the slope of the companionway.
## Only the rendered pose shifts away from walls. Wake at the exact footprint.
func rest_pose(feet: Vector3) -> Dictionary:
	var origin := Vector2(feet.x, feet.z)
	var centre := feet
	var frame := Basis.IDENTITY
	var longest := 0.0
	for axis: Vector2 in [Vector2.DOWN, Vector2.RIGHT, Vector2(.707, .707), Vector2(.707, -.707)]:
		var a := walk(feet, origin-axis*1.58)
		var b := walk(feet, origin+axis*1.58)
		var span := a.distance_to(b)
		if span <= longest:
			continue
		longest = span
		centre = (a+b)*.5
		frame = Basis.looking_at(a-b, Vector3.UP)
		if span >= 3.15:
			break
	var focus := centre + Vector3.UP*.42
	var eye := focus
	for offset: Vector3 in [Vector3(2.85, 2.32, -.85), Vector3(-2.85, 2.32, -.85),
			Vector3(.28, 2.72, -2.12), Vector3(.28, 2.72, 2.12)]:
		var lens := camera_position(focus, focus + frame*offset)
		if lens.distance_squared_to(focus) > eye.distance_squared_to(focus):
			eye = lens
	if eye.distance_to(focus) < .1:
		eye = feet + Vector3(.05, 2.28, -.24)
	return {"bunk": true, "deck_rest": true, "at": feet, "bunk_eye": eye, "bunk_focus": focus,
		"seat": Transform3D(frame, centre + frame*Vector3(-.37,.045,.035))}

static func gate(feet: Vector3) -> bool:
	return absf(feet.y-DECK)<.05 and absf(feet.x)>4.65 and absf(feet.z-GATE_Z)<1.08

static func shelter(feet: Vector3) -> bool:
	if not feet.is_finite() or feet.y < DECK-.05 or feet.y >= 12.44 or absf(feet.x)>=4.24 or feet.z >= 10.34:
		return false
	return feet.z > (-1.7 if feet.y >= BRIDGE-.05 else -4.04)
