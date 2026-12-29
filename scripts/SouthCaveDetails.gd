extends RefCounted
## Client only. Everything below is in the same local frame as the rock.
const Caves = preload("res://scripts/SouthCaves.gd")
const Heritage = preload("res://scripts/Heritage.gd")
var cave: Caves

func build(site: Caves, world) -> void:
	cave = site
	var bed := load(world.BED_MODEL_PATH) as PackedScene
	# The stones stay put when the fuel action expires or is restored empty.
	var hearths := Node3D.new()
	hearths.name = "Hearths"
	cave.add_child(hearths)
	for id: String in Caves.CAMPS:
		var camp: Dictionary = Caves.CAMPS[id]
		var facing := PI if camp.rest.x > 0 else 0.0
		for p: Vector3 in camp.beds:
			var cot: Node3D = bed.instantiate()
			cot.position = p
			cot.rotation.y = facing
			cot.scale = Caves.COT_SCALE
			cave.add_child(cot)
			for mesh: MeshInstance3D in cot.find_children("*", "MeshInstance3D", true, false):
				mesh.visibility_range_end = 54
		var chest := Heritage.place(cave, "galeria", "Arcon", camp.chest, 54, id)
		chest.rotation.y = facing + PI * .5
		Heritage.place(hearths, "galeria", "Hogar", camp.pit, 54, camp.fire_id)
	# The six collections follow the surveyed floor and vault, with a
	# separate visibility bound for each chamber.
	for section in ["BovedaNorte", "BovedaSur", "Fuente", "Cruce", "SimaOeste", "SimaSur"]:
		Heritage.place(cave, "galeria", section, Vector3.ZERO, 78)
	# Cool, low light bounced from the mouths gives the bends a silhouette
	# without revealing the beds from outside or adding a source of heat.
	for p in [Vector3(9,2.85,-25), Vector3(-7,3.05,26)]:
		_light(p, Color("a2c7e9"), 1.35, 12)
	_light(Vector3(13.8,3.8,4.8), Color("88cae0"), 2.3, 12)
	_light(Vector3(-14,3.5,7), Color("9dc5cc"), 1.9, 12)
	# Pick out the two bends under the summits; leave the long runs dark.
	_light(Vector3(-86,4.8,13), Color("a6bebf"), .87, 11)
	_light(Vector3(-41,4.1,105), Color("99b6cf"), .95, 12)
	_entrances()

func _light(p: Vector3, tint: Color, energy: float, radius: float) -> void:
	var light := OmniLight3D.new()
	light.position = p
	light.light_color = tint
	light.light_energy = energy
	light.omni_range = radius
	light.omni_attenuation = .85
	light.light_specular = .35
	light.distance_fade_enabled = true
	light.distance_fade_begin = 42
	light.distance_fade_length = 12
	cave.add_child(light)

func _entrances() -> void:
	var cover := (load(Caves.DIR + "cave_growth.glb") as PackedScene).instantiate()
	var leaves := ShaderMaterial.new()
	leaves.shader = load("res://shaders/south_cave_ivy.gdshader")
	leaves.set_shader_parameter("atlas", load(Caves.DIR + "cave_leaves.png"))
	for plant: MeshInstance3D in cover.get_children():
		# Only the dense inner scan must keep its silhouette as far as the
		# rock. Individual leaves use an atlas and can fade much earlier.
		if plant.name.ends_with("Thicket"):
			plant.lod_bias = 128
			plant.visibility_range_end = 820
		else:
			plant.material_override = leaves
			plant.visibility_range_end = 150 if plant.name.ends_with("Ivy") else 82
		plant.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	cave.add_child(cover)
