extends RefCounted
## Geometry only, baked by tools/blender/refine_military_boots.py on the
## original joint palette. Keep each wearer's skin, materials and skeleton.
const FIT := "res://assets/characters/adapted/military_boots_fit.glb"
const PICKUP := "res://assets/characters/adapted/pickup_military_boots_fit.glb"
const PICKUP_SCALE := 0.55
const ORIGINAL := &"before_military_boots"
static var _meshes := {}

static func prepare() -> void:
	if not _meshes.is_empty():
		return
	var source := (load(FIT) as PackedScene).instantiate()
	for part: MeshInstance3D in source.find_children("*", "MeshInstance3D", true, false):
		_meshes[part.name] = part.mesh
	source.free()

static func fit(model: Node3D) -> void:
	if model == null:
		return
	var boots := model.find_child("military_boots", true, false) as MeshInstance3D
	if boots == null:
		return
	# Only dress this skeleton, never the hidden animation donors.
	var rig := boots.get_parent()
	var feet := rig.get_node_or_null("Desnudo_feet") as MeshInstance3D
	var bare := feet != null and feet.visible
	var tall := false
	for name in ["military_boots", "autumn_boots", "cloth_feet"]:
		var pair := rig.get_node_or_null(name) as MeshInstance3D
		if pair != null:
			_swap(pair, pair.visible)
			tall = tall or pair.visible
	var uniform := rig.get_node_or_null("soldier_legs") as MeshInstance3D
	_swap(feet, bare)
	for calf in ["Body_legs", "Desnudo_legs"]:
		_swap(rig.get_node_or_null(calf), tall or bare)
	for trousers in ["cargo_kneepad_pants", "autumn_pants"]:
		_swap(rig.get_node_or_null(trousers), tall)
	if uniform != null and uniform.visible:
		# Only the military pair wears the full-width hem over the shaft.
		var hem := &"soldier_legs"
		if not boots.visible:
			var shoes := rig.get_node_or_null("Shoes") as MeshInstance3D
			hem = &"soldier_legs_loose" if bare or (shoes != null and shoes.visible) else &"soldier_legs_tucked"
		_swap(uniform, true, hem)

static func _swap(part: MeshInstance3D, fitted: bool, variant: StringName = &"") -> void:
	if part == null or part.mesh == null:
		return
	if not fitted:
		if part.has_meta(ORIGINAL):
			var original: Array = part.get_meta(ORIGINAL)
			part.mesh = original[0]
			part.set_surface_override_material(0, original[1])
			part.remove_meta(ORIGINAL)
		return
	prepare()
	var mesh: Mesh = _meshes[part.name if variant.is_empty() else variant]
	if part.mesh == mesh:
		return
	var surface := part.get_surface_override_material(0)
	if not part.has_meta(ORIGINAL):
		part.set_meta(ORIGINAL, [part.mesh, surface])
	var material := surface if surface else part.mesh.surface_get_material(0)
	part.mesh = mesh
	part.set_surface_override_material(0, material)
