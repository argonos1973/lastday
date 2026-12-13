extends RefCounted
## Seat coordinates in the rendered airframe. Only the local pilot owns a view.
const HELP_SECONDS := 7.0
const EXTERIOR := 6
const CYCLIC_YAW := 20.0
const SEATS := [
	Vector3(.43, 1.97, -1.14), Vector3(-.53, 1.94, -.98),
	Vector3(-.56, 1.91, .12), Vector3(.56, 1.91, .12), Vector3(-.07, 1.88, .22)
]
# Yaw, pitch and vertical FOV in degrees. Looking down on the right helps land.
const ANGLES := [
	Vector3(0, -18, 90), Vector3(-36, -14, 80),
	Vector3(78, -15, 70), Vector3(-96, -26, 74), Vector3(0, -9, 73)
]

var mode := EXTERIOR
var _look := Vector2.ZERO
var _near: float
var _fov: float

func _init(camera: Camera3D) -> void:
	_near = camera.near
	_fov = camera.fov

func select(camera: Camera3D, number: int) -> void:
	mode = number
	_look = Vector2.ZERO
	if mode == EXTERIOR:
		camera.near = _near
		camera.fov = _fov
	else:
		camera.near = .255 if mode == 1 else .045
		camera.fov = ANGLES[mode-1].z

func move_look(motion: Vector2) -> void:
	_look.x = clampf(_look.x - motion.x, -1.35, 1.35)
	_look.y = clampf(_look.y - motion.y, -.92, .95)

func apply(camera: Camera3D, airframe: Transform3D) -> void:
	var angles: Vector3 = ANGLES[mode-1]
	# In the pilot's seat, stop at the lap before the near plane cuts through
	# the torso. Looking out the side window still allows a near-vertical view.
	var lower := lerpf(-.66, -1.48, smoothstep(.40, 1.22, absf(_look.x))) if mode == 1 else -1.48
	var pitch := clampf(deg_to_rad(angles.y) + _look.y, lower, 1.48)
	var rotation := Basis.from_euler(Vector3(pitch, deg_to_rad(angles.x) + _look.x, 0))
	camera.global_transform = airframe * Transform3D(rotation, SEATS[mode-1])

# The pilot's fingers wrap around a 52 mm vertical handle. The transferred
# hand skin is offset from the Mixamo joints, so place the weighted centres of
# the phalanges around the cylinder. Keep the standard pose for other rigs.
const FINGER_HEIGHT := {"Index": .032, "Middle": .005, "Ring": -.021, "Pinky": -.045}
const WRAP := [Vector3(.040,0,.002), Vector3(.012,0,-.040), Vector3(-.028,0,-.029), Vector3(-.039,0,.008)]
const THUMB := [Vector3(.036,.043,.09), Vector3(.004,.042,.054), Vector3(-.028,.037,.036), Vector3(-.043,.023,.005)]

static func grip_cyclic(skel: Skeleton3D, hand: int, rig: Dictionary, grip: Transform3D) -> void:
	if not rig.has("pivots"):
		return
	if not rig.has("cyclic"):
		var chain := []
		for root in skel.get_bone_children(hand):
			var digit := skel.get_bone_name(root).get_slice("RightHand", 1).trim_suffix("1")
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
