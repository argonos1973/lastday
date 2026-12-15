extends RefCounted
## The bottle rides the left palm; the food take uses the right. All offsets
## are in model space, before the character's scale and the vessel's swell.

const LIPS := Vector3(0, .020, .230)
const BOTTLE_RIM := Vector3(-13.98, 29.27, -1.61)
const BOTTLE_GRIP := Vector3(-14.88, 16.9, -1.88)
const BOTTLE_SCALE := .016
const CURL := {
	"Index": Vector3(54, 44, 40),
	"Middle": Vector3(50, 42, 41),
	"Ring": Vector3(37, 43, 40),
	"Pinky": Vector3(20, 41, 39),
}

var hand: int
var left: bool
var offset: Vector3
var _reach: float
var _bite_height: float
var _digits := {}
var _spine := -1

func _init(actor, drinking: bool, reach: float, radius: float, bite_height := 0.0) -> void:
	left = drinking
	hand = actor._left_hand_bone_idx if left else actor._hand_bone_idx
	_reach = reach
	_bite_height = bite_height
	var skel: Skeleton3D = actor._hand_skeleton
	_spine = skel.find_bone(actor._resolve_mixamo_bone_name(skel, "mixamorig_Spine"))
	var rig: Dictionary = actor._grip_rig_for(skel, hand, left)
	if not rig.has("middle"):
		offset = Vector3(0, .24, radius + .03)
		return
	# Only the transferred skin has displaced joint centres. Applying those
	# pivots to Body_hands pushes its fingers sideways off the palm.
	var skin: MeshInstance3D = actor._find_mesh_in_third_person("Desnudo_hands")
	var transferred := skin != null and skin.visible
	var wrist := skel.get_bone_global_rest(hand)
	var to_model: Basis = actor.third_person_model.global_basis.inverse() * skel.global_basis * wrist.basis
	var middle: Vector3 = rig.knuckle if transferred else skel.get_bone_rest(rig.middle).origin
	offset = middle * to_model.get_scale() + Vector3(0, -.035, radius + .031)
	var close := clampf(.072 / radius, .67, 1.48)
	var small := 1.0 - smoothstep(.025, .105, radius)
	var side := -1.0 if left else 1.0
	var thumb := [
		Vector3(side * (.16 + .46 * small), .24, .95),
		Vector3(-side * .20 * small, .58 + .36 * small, .81 - .42 * small),
		Vector3(-side * (.31 + .21 * small), .85, .34 - .59 * small),
	]
	var thumb_basis := Basis.IDENTITY
	for joint in rig.fingers:
		var index: int = joint[0]
		var digit := skel.get_bone_name(index).get_slice("Hand", 1)
		var depth := int(digit.right(1)) - 1
		var rest := skel.get_bone_rest(index)
		var pose := rest
		if digit.begins_with("Thumb"):
			# Oppose the fingers across the cylinder rather than closing a fist.
			var direction: Vector3 = thumb[depth]
			var base := thumb_basis * rest.basis
			var aim := Basis(Quaternion(base.y.normalized(), direction.normalized())) * base
			pose.basis = thumb_basis.inverse() * aim
			thumb_basis = aim
		else:
			var bend: Vector3 = CURL[digit.left(-1)]
			pose.basis = rest.basis * Basis(Vector3.RIGHT, deg_to_rad(bend[depth] * close))
		if transferred:
			var pivot: Vector3 = joint[4]
			pose.origin += rest.basis * pivot - pose.basis * pivot
		_digits[index] = pose

func socket(wrist_in_model: Transform3D) -> Transform3D:
	return wrist_in_model.orthonormalized().translated_local(offset)

static func mouth(actor, skel: Skeleton3D) -> Transform3D:
	# Mixamo's head has a tilted rest axis. Apply the animated delta to the
	# model's +Z face, not to a fixed world-space "up".
	var index: int = actor._head_bone_idx
	var head := skel.get_bone_global_pose(index)
	var bind := skel.global_basis * skel.get_bone_global_rest(index).basis
	var face: Basis = skel.global_basis * head.basis * bind.inverse() * actor.third_person_model.global_basis
	return Transform3D(face.orthonormalized(), skel.to_global(head.origin) + face * LIPS)

func apply(actor, skel: Skeleton3D, time: float, constrained: bool, prop: Node3D) -> void:
	var prone: bool = constrained and actor.is_prone
	var crouched: bool = constrained and actor.is_crouching and not actor.is_sitting and not prone
	var sailing: bool = constrained and actor._sailing_contact_pose.has("helm")
	var weight := 1.0
	if constrained and time >= 0.0:
		var duration: float = actor._drink_animation_length if left else 2.0
		var change := .65 if left else (.48 if crouched else .30)
		weight = smoothstep(0, change, time) * smoothstep(0, change, duration - time)
	# Release the wheel or rail before taking the item. Keep the same visual
	# attached for the whole gesture, including the reverse handoff.
	var grasp := smoothstep(0, .55, weight) if sailing else 1.0
	prop.visible = grasp >= 1.0
	for bone: int in _digits:
		var joint: Transform3D = _digits[bone]
		if grasp < 1.0:
			joint = skel.get_bone_pose(bone).interpolate_with(joint, grasp)
		skel.set_bone_pose(bone, joint)
	if time < 0.0 or actor._head_bone_idx < 0:
		return
	var start: float = actor.DRINK_SIP_START if left else actor.EAT_BITE_START
	var end: float = actor.DRINK_SIP_END if left else .90
	var lift := smoothstep(start - (1.25 if left else .49), start, time) \
		* (1.0 - smoothstep(end, end + (1.15 if left else .46), time))
	if not constrained:
		weight = lift
	if weight <= 0.0 and not prone:
		return
	var body: Basis = actor.third_person_model.global_basis.orthonormalized()
	var scale: float = actor.third_person_model.global_basis.get_scale().y
	var seated_sailor: bool = sailing and not actor._sailing_contact_pose.get("standing_helm", false)
	if prone and _spine >= 0:
		_brace_prone(actor, skel, body, weight)
	elif seated_sailor and _spine >= 0:
		# Hiking leans the spine back inside the seated clip, independently of
		# the hull's heel. Carry the hand in front of that moving chest.
		var hip := skel.get_bone_global_pose(skel.get_bone_parent(_spine)).origin
		var torso := skel.global_basis * (skel.get_bone_global_pose(actor._head_bone_idx).origin - hip)
		var lean := minf(0.0, atan2(torso.dot(body.z), torso.dot(body.y)))
		body = body * Basis(Vector3.RIGHT, lean)
	var face := mouth(actor, skel)
	var sip := smoothstep(start, end, time)
	if constrained:
		# A seated sailor looks along the course, often over a shoulder. Turn
		# towards the cup for the sip without disturbing the seat or the feet.
		var nod := lerpf(.06, -.24, sip) if left else .12
		var turn := (-.64 if crouched else -.36) if not left and (prone or crouched) else 0.0
		var facing := face.basis.slerp(body * Basis(Vector3.UP, turn) * Basis(Vector3.RIGHT, nod), lift * .90)
		var head := skel.get_bone_global_pose(actor._head_bone_idx)
		head.basis = skel.global_basis.inverse() * facing * face.basis.inverse() * skel.global_basis * head.basis
		skel.set_bone_global_pose(actor._head_bone_idx, head)
		face = mouth(actor, skel)
	# Take the bite from the upper edge, approaching obliquely so the knuckles
	# clear the nose without bending the wrist back over the forearm.
	var tilt := lerpf(.17, -.05, sip) if left else (.34 if crouched else .13)
	var axis := face.basis * Basis(Vector3.UP, 0.0 if left else .23) * Basis(Vector3.RIGHT, tilt)
	var centre := face.origin + (axis.z * _reach - axis.y * _bite_height) * scale
	var side := 1.0 if left else -1.0
	if constrained:
		var home := Vector3(side * .18, -.83, .55)
		if prone:
			home = Vector3(side * .33, -.36, .40)
		elif crouched and not left:
			home = Vector3(-.42, -.60, .18)
		elif actor.is_sitting:
			home = Vector3(side * .26, -.54, .50)
		elif seated_sailor:
			# Lift clear of the thigh and round the hip when leaving the rail.
			home.y = -.66
			if not actor._sailing_contact_pose.helm:
				home.x += side * .95 * (1.0 - weight)
		var low := skel.to_global(skel.get_bone_global_pose(actor._head_bone_idx).origin) + body * home * scale
		var arc := .05 if prone or crouched else .12
		centre = low.lerp(centre, lift) + body.z * (arc * sin(PI * lift) * scale)
		axis = (body * Basis(Vector3.RIGHT, 1.05 if prone else 1.45)).slerp(axis, lift)
	# X spans the palm, Y runs to the knuckles, Z points into the grip.
	var across := axis.z * side
	var fingers := axis.y.rotated(axis.z, .50 if left else -.34)
	var palm := Basis(across, fingers, across.cross(fingers))
	_reach_with_arm(actor, skel, centre - palm * offset * scale, palm, weight)

func _brace_prone(actor, skel: Skeleton3D, body: Basis, weight: float) -> void:
	# Raising the chest alone lifts both elbows and the empty hand. Plant the
	# other forearm alongside the body, using the same support plane as the hips.
	var axes := (skel.global_basis.inverse() * body).orthonormalized()
	var chest := skel.get_bone_global_pose(_spine)
	chest.basis = Basis(axes.x, -.11 - .21 * weight) * chest.basis
	skel.set_bone_global_pose(_spine, chest)
	var brace: int = actor._hand_bone_idx if left else actor._left_hand_bone_idx
	var fore := skel.get_bone_parent(brace)
	var upper := skel.get_bone_parent(fore)
	var shoulder := skel.get_bone_global_pose(upper).origin
	var hip := skel.get_bone_global_pose(skel.get_bone_parent(_spine)).origin
	var joint := skel.get_bone_global_rest(fore).origin
	var a := joint.distance_to(skel.get_bone_global_rest(upper).origin)
	var b := joint.distance_to(skel.get_bone_global_rest(brace).origin)
	var drop := minf(a, (shoulder - hip).dot(axes.y) + .07 / skel.global_basis.get_scale().y)
	var side := -1.0 if left else 1.0
	var elbow := axes * Vector3(.6 * side, 0, .8) * sqrt(maxf(0, a*a - drop*drop)) - axes.y * drop
	var wrist := shoulder + elbow + axes * Vector3(-side * .54, .07, 1).normalized() * b
	actor._solve_arm_chain(skel, upper, fore, brace, wrist, Vector3.ZERO, elbow)
	for index: int in [brace, hand]:
		skel.set_bone_pose_rotation(index, skel.get_bone_rest(index).basis.get_rotation_quaternion())

func _reach_with_arm(actor, skel: Skeleton3D, wrist: Vector3, palm: Basis, weight: float) -> void:
	var fore := skel.get_bone_parent(hand)
	var upper := skel.get_bone_parent(fore)
	var inverse := skel.global_transform.affine_inverse()
	var target := inverse * wrist
	var direction := (target - skel.get_bone_global_pose(upper).origin).normalized()
	var basis := (inverse.basis * palm).orthonormalized()
	# Pick the elbow on the same side as the grip. A fixed out/down pole
	# twists the wrist when the bottle turns from upright to horizontal.
	var pole := -basis.y.slide(direction) + direction.cross(basis.z) * (1.0 if left else -1.0)
	var old := [skel.get_bone_pose(upper), skel.get_bone_pose(fore), skel.get_bone_pose(hand)]
	actor._solve_arm_chain(skel, upper, fore, hand, target, Vector3.ZERO, pole)
	var pose := skel.get_bone_global_pose(hand)
	pose.basis = basis.scaled_local(pose.basis.get_scale())
	skel.set_bone_global_pose(hand, pose)
	# Blend local joints, not world positions: the bones retain their length
	# all the way from the authored take (or the wheel) to mouth contact.
	if weight < 1.0:
		var chain := [upper, fore, hand]
		for i in chain.size():
			skel.set_bone_pose(chain[i], old[i].interpolate_with(skel.get_bone_pose(chain[i]), weight))
