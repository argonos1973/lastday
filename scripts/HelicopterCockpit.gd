extends RefCounted
## Seat coordinates in the rendered airframe. Only the local pilot owns a view.
const HELP_SECONDS := 7.0
const EXTERIOR := 6
const CYCLIC_YAW := 33.0
const SEATS := [
	Vector3(.43, 2.09, -1.096), Vector3(-.49, 1.98, -1.01),
	Vector3(-.41, 1.84, .09), Vector3(.41, 1.84, .09), Vector3(-.07, 1.98, .40)
]
# Yaw, pitch and vertical FOV in degrees. Looking down on the right helps land.
const ANGLES := [
	Vector3(0, -25.5, 88), Vector3(-24, -15, 76),
	Vector3(84, -16, 78), Vector3(-93, -24, 78), Vector3(0, -10, 72)
]

# The animation and the rider use the same hinges, in the rendered airframe's
# local space. No IK or mesh transforms are needed by the flight simulation.
class Linkage:
	var _stick: Node3D
	var _copilot: Node3D
	var _collective: Node3D
	var _left: Node3D
	var _right: Node3D
	var _pedal_z: float
	var _grip: Vector3
	var _front_grip: Vector3
	var _lift: Vector3
	var _axes := Vector4.ZERO

	func _init(model: Node3D) -> void:
		_stick = model.get_node("Cyclic")
		_copilot = model.get_node("CopilotCyclic")
		_collective = model.get_node("Collective")
		_left = model.get_node("PedalLeft")
		_right = model.get_node("PedalRight")
		_pedal_z = _left.position.z
		_grip = _stick.get_node("StickGrip").position
		var front := _copilot.get_node_or_null("CopilotGrip") as Node3D
		_front_grip = front.position if front else _grip
		_lift = _collective.get_node("LiftGrip").position

	func drive(target: Vector4, delta: float) -> void:
		if _axes == target:
			return
		_axes = _axes.lerp(target, 1.0-exp(-delta*20.0))
		if delta <= 0 or _axes.distance_squared_to(target) < .000001:
			_axes = target
		# A turn banks a little; lateral translation uses the full stick travel.
		var bank := clampf(_axes.z - _axes.y*.38, -1, 1)
		_stick.basis = Basis.from_euler(Vector3(-.15*_axes.x, 0, -.15*bank))
		_copilot.basis = _stick.basis
		_collective.rotation.x = .20*_axes.w
		_left.position.z = _pedal_z - .059*_axes.y
		_right.position.z = _pedal_z + .059*_axes.y

	func rider_pose(seat: Vector3) -> Dictionary:
		var frame := _stick.basis * Basis(Vector3.UP, deg_to_rad(CYCLIC_YAW))
		# Follow the reclined seat back so a bulky jacket clears the cyclic at full aft.
		var backrest := Basis(Vector3.RIGHT, .10) * Basis(Vector3.UP, PI)
		return {"clip":"CrewPort", "t":0.0, "helm":true,
			"seat":Transform3D(backrest, seat), "hip_lift":0.0,
			"right":_stick.transform * _grip, "right_axis":frame.y, "right_palm":-frame.x, "cyclic":true,
			"left":_collective.transform * _lift, "left_axis":_collective.basis.x, "left_palm":-_collective.basis.y,
			"left_foot_pole":seat+Vector3(-.27,.45,-.55), "right_foot_pole":seat+Vector3(.48,.39,-.55),
			"left_foot":_left.position, "right_foot":_right.position}

	# The front station of the tandem Apache has a shorter stick.
	func copilot_pose(seat: Vector3) -> Dictionary:
		var frame := _copilot.basis * Basis(Vector3.UP, deg_to_rad(CYCLIC_YAW))
		var backrest := Basis(Vector3.RIGHT, .10) * Basis(Vector3.UP, PI)
		return {"clip":"CrewPort", "t":0.0, "helm":false,
			"seat":Transform3D(backrest, seat), "hip_lift":0.0,
			"right":_copilot.transform * _front_grip, "right_axis":frame.y, "right_palm":-frame.x, "cyclic":true,
			"left_foot":seat+Vector3(.15, -.26, -.73), "right_foot":seat+Vector3(-.19, -.26, -.73)}

var mode := EXTERIOR
var _look := Vector2.ZERO
var _near: float
var _fov: float
var _seats := SEATS
var _angles := ANGLES

func _init(camera: Camera3D, vehicle: Node3D = null) -> void:
	_near = camera.near
	_fov = camera.fov
	if vehicle != null:
		_seats = vehicle.view_seats
		_angles = vehicle.view_angles

func select(camera: Camera3D, number: int) -> void:
	mode = number
	_look = Vector2.ZERO
	restore_lens(camera)

func restore_lens(camera: Camera3D) -> void:
	if mode == EXTERIOR:
		camera.near = _near
		camera.fov = _fov
	else:
		camera.near = .255 if mode == 1 else .045
		camera.fov = _angles[mode-1].z

func move_look(motion: Vector2) -> void:
	_look.x = clampf(_look.x - motion.x, -1.35, 1.35)
	_look.y = clampf(_look.y - motion.y, -.92, .95)

func apply(camera: Camera3D, airframe: Transform3D) -> void:
	var angles: Vector3 = _angles[mode-1]
	var eye: Vector3 = _seats[mode-1]
	var lower := -1.48
	if mode == 1:
		# Lean towards the glazing for a side check instead of turning the
		# near plane down through the pilot's shoulder and seat.
		var turn := smoothstep(.45, 1.26, absf(_look.x))
		# Small glances only rotate the camera. Lean forward to see the footwell.
		eye.z -= .052 * smoothstep(.11, .19, -_look.y)
		eye += Vector3(-signf(_look.x)*.225, 0, -.255) * turn
		lower = lerpf(-.60, -.89, turn)
	var pitch := clampf(deg_to_rad(angles.y) + _look.y, lower, 1.48)
	var rotation := Basis.from_euler(Vector3(pitch, deg_to_rad(angles.x) + _look.x, 0))
	camera.global_transform = airframe * Transform3D(rotation, eye)

# The pilot's fingers wrap around two 52 mm handles. The transferred
# hand skin is offset from the Mixamo joints, so place the weighted centres of
# the phalanges around the cylinder. Keep the standard pose for other rigs.
const FINGER_HEIGHT := {"Index": .032, "Middle": .005, "Ring": -.021, "Pinky": -.045}
const WRAP := [Vector3(.040,0,.002), Vector3(.012,0,-.040), Vector3(-.028,0,-.029), Vector3(-.039,0,.008)]
const THUMB := [Vector3(.036,.043,.09), Vector3(.004,.042,.054), Vector3(-.028,.037,.036), Vector3(-.043,.023,.005)]

static func grip_control(skel: Skeleton3D, hand: int, rig: Dictionary, grip: Transform3D) -> void:
	if not rig.has("pivots"):
		return
	if not rig.has("cyclic"):
		var chain := []
		for root in skel.get_bone_children(hand):
			var digit := skel.get_bone_name(root).get_slice("Hand", 1).trim_suffix("1")
			if not FINGER_HEIGHT.has(digit) and digit != "Thumb":
				continue
			var path := THUMB if digit == "Thumb" else WRAP
			var offset := Vector3.UP * float(FINGER_HEIGHT.get(digit, 0.0))
			var bone: int = root
			for i in 3:
				var kids := skel.get_bone_children(bone)
				if kids.is_empty() or not rig.pivots.has(bone):
					break
				var axis := skel.get_bone_rest(kids[0]).origin
				if axis.is_zero_approx():
					break
				var centre: Vector3 = rig.pivots[bone] + axis * .5
				chain.append([bone, axis, centre, path[i+1]-path[i], offset+path[i].lerp(path[i+1], .5)])
				bone = kids[0]
		rig.cyclic = chain
	for link in rig.cyclic:
		var segment := skel.get_bone_global_pose(link[0])
		var axis: Vector3 = segment.basis * link[1]
		var direction: Vector3 = grip.basis * link[3]
		segment.basis = Basis(Quaternion(axis.normalized(), direction.normalized())) * segment.basis
		segment.origin = grip * link[4] - segment.basis * link[2]
		skel.set_bone_global_pose(link[0], segment)
