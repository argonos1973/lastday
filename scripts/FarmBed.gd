extends MeshInstance3D
## One fixed frame and one replaceable planting, both in the same Blender space.
const Art = preload("res://scripts/Heritage.gd")
const STAGES := ["Brote", "Plantel", "Cuajado", "Cosecha", "Marchito"]
const KIT := "huerta"
const PATH := Art.DIR + KIT + ".glb"
const DISTANCE := 95.0

static var _moist_soil: StandardMaterial3D
var _soil := -1
var _wet := false
var plants := MeshInstance3D.new()

func setup(world: Node) -> void:
	name = "FarmBed"
	mesh = Art.mesh(KIT, "Bancal")
	visibility_range_end = DISTANCE
	visibility_range_end_margin = 5.0
	plants.name = "Vegetables"
	plants.visibility_range_end = DISTANCE
	plants.visibility_range_end_margin = 5.0
	add_child(plants)
	for i in mesh.get_surface_count():
		var material := mesh.surface_get_material(i) as StandardMaterial3D
		if material != null and material.resource_name == "Barbecho":
			_soil = i
			if not _moist_soil:
				_moist_soil = material.duplicate()
				_moist_soil.albedo_color = Color(.72, .68, .64)
				_moist_soil.roughness = .66
			break
	if world != null and world.has_method("_get_ground_height"):
		_fit_to_soil(world)

func _fit_to_soil(world: Node) -> void:
	# Sample the visible earth, not the player capsule's support or a roof.
	# Shear the root plane only: stakes stay upright and the imported meshes,
	# shadow geometry and all distance LODs remain shared across plots.
	var anchor := global_position
	var grade := Transform3D.IDENTITY
	for x in [-.9, 0., .9]:
		for z in [-.9, 0., .9]:
			var p := anchor + Vector3(x, 0, z)
			var y: float = world._get_ground_height(p)
			if world.has_method("_cover_surface_y"):
				y = world._cover_surface_y(p, y)
			var rise := y - anchor.y
			grade.origin.y += rise / 9.0
			grade.basis.x.y += rise * x / (6.0 * .9 * .9)
			grade.basis.z.y += rise * z / (6.0 * .9 * .9)
	transform = grade

func set_stage(stage: int) -> void:
	plants.mesh = Art.mesh(KIT, STAGES[stage]) if stage >= 0 else null

func set_wet(wet: bool) -> void:
	if _wet == wet or _soil < 0:
		return
	_wet = wet
	set_surface_override_material(_soil, _moist_soil if wet else null)
