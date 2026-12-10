extends RefCounted
## Shared weapon data and deterministic pellet pattern for local, remote and bot shots.
const NAME := "Escopeta de corredera"
const LEGACY_NAME := "Muestra de escopeta"
const MODEL := "res://assets/models/weapons/pump_shotgun.tscn"
const PRESENTATION_SCALE := 1.38
const LENGTH := 1.0434 * PRESENTATION_SCALE
const SIGHT_TIP := Vector3(0, 0.06525, 0.672)
const ADS_EYE := Vector3(0, 0.095, -0.26)
const FIRE_SOUND := "res://assets/audio/shotgun_fire.wav"
const PUMP_SOUND := "res://assets/audio/shotgun_pump.wav"
const INSERT_SOUND := "res://assets/audio/shotgun_insert.wav"
const SHELLS := "Cartuchos de corredera"
const CAPACITY := 5
const PELLETS := 8
const DAMAGE := 10.0
const SPEED := 380.0
const RANGE := 70.0
const INSERT_TIME := .75
const GUNS := ["Fusil de asalto","Rifle francotirador",NAME]
const STOCK := Vector3(0, -0.03, 0.354)
const LEFT_KNUCKLE := Vector3(0.031, 0.005, -0.425)
const LEFT_THUMB := Vector3(-0.025, 0.035, -0.455)
const LEFT_GRIP := Vector3(-0.021, 0.015, -0.425)
static var _hand_skin := {}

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
	# Contacts are in the mounted prop's space (the GLB is turned around).
	# Its wooden neck is angled, unlike the separate handle on the other props.
	actor._rg_eye=Vector3(0,.077,-.07)
	actor._rg_right_knuckle = Vector3(0.040, 0.015, 0.0)
	actor._rg_right_fingers = Vector3(-0.199, 0.381, -0.903)
	actor._rg_right_palm = Vector3(-0.75, -0.65, -0.11)
	actor._rg_right_grip = Vector3(0.018, 0.012, 0.010)
	actor._rg_left_fingers = Vector3(0.744, 0.203, -0.637)
	actor._rg_left_palm = Vector3(-0.310, 0.949, -0.060)
	actor._rg_left_curl = 1.0
	actor._rg_left_knuckle = LEFT_KNUCKLE
	actor._rg_left_thumb = LEFT_THUMB
	actor._rg_left_grip = LEFT_GRIP

static func fit_hand_rig(actor, skel: Skeleton3D, hand: int, left: bool, rig: Dictionary) -> void:
	# The skin was transferred from a differently proportioned hand. The raw
	# bone origins do not coincide with its MCP/PIP/DIP joints. Measure those
	# from the visible phalanges, rather than closing an empty skeleton fist.
	var mesh := hand_mesh(actor)
	if mesh == null or mesh.skin == null:
		return
	var centers := {}
	var counts := {}
	var prefix := "mixamorig_" + ("Left" if left else "Right") + "Hand"
	var centroids := preload("res://scripts/SkinnedHandGeometry.gd").centroids(mesh.mesh)
	for bind in centroids:
		var name_ := String(mesh.skin.get_bind_name(bind))
		if not name_.begins_with(prefix) or name_ == prefix:
			continue
		var b := skel.find_bone(name_)
		if b < 0:
			continue
		var count: int = centroids[bind][1]
		var p: Vector3 = skel.get_bone_global_rest(b) * mesh.skin.get_bind_pose(bind) * (centroids[bind][0] as Vector3)
		centers[b] = (centers.get(b, Vector3.ZERO) as Vector3) + p * count
		counts[b] = int(counts.get(b, 0)) + count
	for b in centers:
		centers[b] /= counts[b]
	var middle: int = rig.middle
	var mid2 := skel.find_bone(prefix + "Middle2")
	var index := skel.find_bone(prefix + "Index1")
	var pinky := skel.find_bone(prefix + "Pinky1")
	if not centers.has(middle) or not centers.has(mid2) or not centers.has(index) or not centers.has(pinky):
		return
	var forward: Vector3 = (centers[mid2] - centers[middle]).normalized()
	var across: Vector3 = (centers[index] - centers[pinky]).normalized()
	var palm := forward.cross(across).normalized() * (1.0 if left else -1.0)
	var hand_rest := skel.get_bone_global_rest(hand)
	rig.frame = actor._anatomical_frame(hand_rest.basis.inverse() * forward, hand_rest.basis.inverse() * palm)
	var pivots: Dictionary = rig.pivots.duplicate()
	var fingers: Array = []
	var fitted_digits: Array[String] = []
	var closed := [75.0, 70.0, 45.0] if left else [65.0, 65.0, 45.0]
	var curls := {"Thumb": [25.0, 20.0, 10.0], "Index": closed if left else [25.0, 30.0, 10.0],
		"Middle": closed, "Ring": closed, "Pinky": closed}
	for key in curls:
		var complete_chain := true
		for j in 3:
			complete_chain = complete_chain and centers.has(skel.find_bone(prefix + key + str(j + 1)))
		if not complete_chain:
			# Some glove skins do not weight every phalanx. Retain the existing
			# anatomical pose for those digits rather than inventing a joint.
			for entry in rig.fingers:
				if skel.get_bone_name(entry[0]).contains(key):
					fingers.append(entry)
			continue
		fitted_digits.append(key)
		for j in 3:
			var b := skel.find_bone(prefix + key + str(j + 1))
			if not centers.has(b):
				continue
			var next := skel.find_bone(prefix + key + str(mini(j + 2, 3)))
			var previous := skel.find_bone(prefix + key + str(maxi(j, 1)))
			var dir: Vector3 = (centers[next] - centers[b]) if j < 2 else (centers[b] - centers[previous])
			var joint: Vector3 = centers[b] - dir * 0.5 if j == 0 else (centers[b] + centers[previous]) * 0.5
			var rest := skel.get_bone_global_rest(b)
			var pivot := rest.affine_inverse() * joint
			pivots[b] = pivot
			var axis := dir.cross(palm)
			if key == "Thumb" and j == 0:
				axis = dir.cross((centers[middle] as Vector3) - joint)
			fingers.append([b, (rest.basis.inverse() * axis).normalized(), skel.get_bone_rest(b).basis,
				deg_to_rad(curls[key][j]), pivot])
	rig.pivots = pivots
	rig.fingers = fingers
	rig.middle_pivot = pivots[middle]
	rig.knuckle = hand_rest.affine_inverse() * (skel.get_bone_global_rest(middle) * pivots[middle])
	rig.digits = []
	for key in ["Thumb"] if left else ["Thumb", "Index", "Middle", "Ring", "Pinky"]:
		var last := skel.find_bone(prefix + key + "3")
		if key in fitted_digits:
			rig.digits.append({"name": key, "root": skel.find_bone(prefix + key + "1"),
				"middle": skel.find_bone(prefix + key + "2"), "last": last,
				"pad": skel.get_bone_global_rest(last).affine_inverse() * centers[last]})

static func hand_mesh(actor) -> MeshInstance3D:
	for name_ in ["cloth_hands", "Body_hands", "Desnudo_hands"]:
		var mesh: MeshInstance3D = actor._find_mesh_in_third_person(name_)
		if mesh != null and mesh.visible:
			return mesh
	return null

static func pose_digits(actor, skel: Skeleton3D, rig: Dictionary, knuckle: Vector3, fingers: Vector3, palm: Vector3, left: bool) -> void:
	if not rig.has("digits"):
		return
	var profile: Basis = actor._anatomical_frame(actor._rg_left_fingers if left else actor._rg_right_fingers,
		actor._rg_left_palm if left else actor._rg_right_palm)
	var contact: Vector3 = actor._rg_left_knuckle if left else actor._rg_right_knuckle
	# The support thumb follows the fore-end; the firing index follows the
	# trigger guard. Hand-space targets also work in portraits and reloads.
	var scale: float = actor._rifle_weapon_scale()
	var frame: Basis = actor._anatomical_frame(fingers, palm)
	for digit: Dictionary in rig.digits:
		var target: Vector3 = actor._rg_left_thumb if left else Vector3(-0.015, 0.038, 0.015)
		var pole := Vector3.UP
		if digit.name == "Index":
			target = Vector3(0.008, -0.012, -0.078) if actor._is_aiming or actor._is_firing else Vector3(0.028, 0.012, -0.075)
			pole = Vector3.RIGHT
		elif digit.name == "Middle":
			target = Vector3(-0.024, -0.025, 0.032)
			pole = Vector3.DOWN
		elif digit.name == "Ring":
			target = Vector3(-0.020, -0.038, 0.060)
			pole = Vector3.DOWN
		elif digit.name == "Pinky":
			target = Vector3(-0.012, -0.052, 0.085)
			pole = Vector3.DOWN
		target = knuckle + frame * (profile.inverse() * (target - contact)) * scale
		var base_pose := skel.get_bone_global_pose(digit.root)
		var pivot: Vector3 = rig.pivots[digit.root]
		var origin := base_pose * pivot
		var pad: Vector3 = skel.get_bone_global_pose(digit.last) * digit.pad
		if not left:
			_fit_digit(skel, rig, digit, target, frame * (profile.inverse() * pole))
			continue
		var turn := Quaternion((pad - origin).normalized(), (target - origin).normalized())
		var basis := (Basis(turn) * base_pose.basis).orthonormalized()
		skel.set_bone_global_pose(digit.root, Transform3D(basis, origin - basis * pivot))

static func _fit_digit(skel: Skeleton3D, rig: Dictionary, digit: Dictionary, target: Vector3, pole: Vector3) -> void:
	# Reach the wooden neck/trigger with a finger pad, preserving both lengths.
	# The pole keeps the three gripping fingers below the stock instead of
	# driving their tips through the wood to satisfy a marker.
	var first := skel.get_bone_global_pose(digit.root)
	var second := skel.get_bone_global_pose(digit.middle)
	var root_pivot: Vector3 = rig.pivots[digit.root]
	var mid_pivot: Vector3 = rig.pivots[digit.middle]
	var start := first * root_pivot
	var joint := second * mid_pivot
	var pad: Vector3 = skel.get_bone_global_pose(digit.last) * digit.pad
	var a := start.distance_to(joint)
	var b := joint.distance_to(pad)
	if a < 0.001 or b < 0.001:
		return
	var direction := (target - start).normalized()
	var distance := clampf(start.distance_to(target), absf(a - b) + 0.001, (a + b) * 0.999)
	target = start + direction * distance
	var along := (a * a - b * b + distance * distance) / (2.0 * distance)
	var outward := pole.slide(direction).normalized()
	if outward.length_squared() < 0.1:
		outward = (joint - start).slide(direction).normalized()
	var bend := start + direction * along + outward * sqrt(maxf(0.0, a * a - along * along))
	var turn := Quaternion((joint - start).normalized(), (bend - start).normalized())
	var basis := (Basis(turn) * first.basis).orthonormalized()
	skel.set_bone_global_pose(digit.root, Transform3D(basis, start - basis * root_pivot))
	second = skel.get_bone_global_pose(digit.middle)
	joint = second * mid_pivot
	pad = skel.get_bone_global_pose(digit.last) * digit.pad
	turn = Quaternion((pad - joint).normalized(), (target - joint).normalized())
	basis = (Basis(turn) * second.basis).orthonormalized()
	skel.set_bone_global_pose(digit.middle, Transform3D(basis, joint - basis * mid_pivot))

static func fit_wrists(actor, enabled: bool) -> void:
	# A skinned strip joins the visible Body hands to their matching arms.
	# It keeps both original edge weights and therefore stays closed in motion.
	var mesh: MeshInstance3D = actor._find_mesh_in_third_person("Body_hands")
	if mesh == null or mesh.skin == null:
		return
	if enabled and not mesh.visible:
		return
	if not mesh.has_meta("pump_original_hand"):
		if not enabled or not mesh.mesh.resource_path.begins_with("res://assets/characters/adapted/player_with_clothes.glb"):
			return
		mesh.set_meta("pump_original_hand", [mesh.mesh, mesh.skin, mesh.material_override])
	var original: Array = mesh.get_meta("pump_original_hand")
	if not enabled:
		mesh.mesh = original[0]
		mesh.skin = original[1]
		mesh.material_override = original[2]
		return
	prepare_hands()
	var material := mesh.get_active_material(0)
	mesh.mesh = _hand_skin.mesh
	mesh.skin = _hand_skin.skin
	mesh.material_override = material

static func prepare_hands() -> void:
	if not _hand_skin.is_empty():
		return
	var source: Node3D = load("res://assets/characters/adapted/shotgun_hands.glb").instantiate()
	var hand := source.find_child("Body_hands", true, false) as MeshInstance3D
	_hand_skin = {"mesh": hand.mesh, "skin": hand.skin}
	preload("res://scripts/SkinnedHandGeometry.gd").centroids(hand.mesh)
	source.free()

static func cycle(actor) -> void:
	if actor.is_inside_tree():
		var selection: int = actor._held_selection_revision
		actor.get_tree().create_timer(0.18).timeout.connect(func():
			if is_instance_valid(actor) and not actor.is_dead and actor._held_selection_revision == selection \
					and actor._held_rifle_name() == NAME:
				actor._play_shotgun_pump_sound())
	if not is_instance_valid(actor._rifle_model):
		return
	var pump := actor._rifle_model.find_child("pump", true, false) as Node3D
	animate_pump(pump, func(offset: float): pump_hand(actor, offset))

static func reset_pump(pump: Node3D) -> void:
	if not is_instance_valid(pump) or not pump.has_meta("pump_rest"):
		return
	var tween := pump.get_meta("pump_tween") as Tween
	if tween != null and tween.is_valid():
		tween.kill()
	pump.position = pump.get_meta("pump_rest")

static func animate_pump(pump: Node3D, move_hand := Callable()) -> void:
	if not is_instance_valid(pump):
		return
	reset_pump(pump)
	var rest := pump.position
	var move := func(offset: float):
		pump.position = rest + Vector3.FORWARD * offset
		if move_hand.is_valid():
			move_hand.call(offset)
	var tween := pump.create_tween()
	pump.set_meta("pump_rest", rest)
	pump.set_meta("pump_tween", tween)
	move.call(0.0)
	tween.tween_interval(0.18)
	tween.tween_method(move, 0.0, 0.085, 0.17)
	tween.tween_method(move, 0.085, 0.0, 0.20)

static func pump_hand(actor, offset: float) -> void:
	if actor._mounted_rifle_item!=NAME: return
	actor._rg_left_knuckle = LEFT_KNUCKLE + Vector3.BACK * offset
	actor._rg_left_thumb = LEFT_THUMB + Vector3.BACK * offset
	if is_instance_valid(actor._rifle_left_hand_grip):
		actor._rifle_left_hand_grip.position = LEFT_GRIP + Vector3.BACK * offset
