extends RefCounted

const Bank = preload("res://scripts/CharacterFaceBank.gd")
## Rebuild with --headless --script tools/debug/BakeCharacterFaces.gd.
const PATH := "res://assets/characters/adapted/character_faces.res"
# These are the six existing wardrobe palettes. Palette data survives renames,
# legacy saves and network quantization, unlike the character's display name.
const PRESETS := [
	Color(.85,.72,.58), Color(.78,.65,.52), Color(.70,.58,.45),
	Color(.82,.68,.55), Color(.75,.62,.48), Color(.25,.18,.12)
]
static var _bank: Bank

static func bank() -> Bank:
	if not _bank:
		_bank = load(PATH) as Bank
	return _bank

static func profile(skin: Color) -> int:
	var closest := 0
	var distance := INF
	for i in PRESETS.size():
		var delta: Color = skin - PRESETS[i]
		var d := Vector3(delta.r, delta.g, delta.b).length_squared()
		if d < distance:
			distance = d
			closest = i
	return closest

static func attach(skeleton: Skeleton3D, part: String, visible: bool, idx := 0) -> MeshInstance3D:
	var source := bank()
	var mi := MeshInstance3D.new()
	mi.name = part
	mi.skeleton = NodePath("..")
	mi.skin = source.skin
	match part:
		"HeadMesh": mi.mesh = source.heads[idx]
		"BodyNoHead": mi.mesh = source.body_without_head
		"Body": mi.mesh = source.bodies[idx]
	mi.visible = visible
	skeleton.add_child(mi)
	return mi

static func fit(model: Node3D, skin_color: Color) -> void:
	var idx := profile(skin_color)
	if model == null or model.get_meta("face_index", -1) == idx:
		return
	var source := bank()
	var body := model.find_child("Body", true, false) as MeshInstance3D
	# Remy.glb uses metre-space inverse binds and the live rig uses centimetres.
	# Their full Body palettes have the same joint order, but the transforms
	# have to come from the destination skeleton.
	var rig_skin := body.skin if body != null and body.skin != null else source.skin
	if not model.has_meta("face_index"):
		# The imported separate arm/hand meshes omitted the connecting ring.
		# Use complementary subsets of the same weighted surface instead.
		var parts := {"Body_arms": source.forearms, "Body_hands": source.hands, "Tops": source.shirt}
		for part in parts:
			var mi := model.find_child(part, true, false) as MeshInstance3D
			if mi:
				mi.skin = rig_skin
				mi.mesh = parts[part]
	var head := model.find_child("HeadMesh", true, false) as MeshInstance3D
	var eyes := model.find_child("Eyes", true, false) as MeshInstance3D
	if head:
		head.mesh = source.heads[idx]
	if body:
		body.mesh = source.bodies[idx]
	if eyes:
		# The original menu eyes have a shorter joint palette than the live rig.
		eyes.skin = rig_skin
		eyes.mesh = source.eyes[idx]
	model.set_meta("face_index", idx)
	model.remove_meta("grooming_key")
