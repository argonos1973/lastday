extends RefCounted
## Client-only fit-out of the two adits. The rock and load-bearing timber
## already have colliders on both peers; the rails are flush with the floor.
const Pass = preload("res://scripts/NorthPass.gd")
const Caves = preload("res://scripts/SouthCaves.gd")
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Lang = preload("res://scripts/GameLang.gd")

var _site: StaticBody3D
var _timber := []
var _iron := []
var _paint := []
var _bulbs := []

func build(world, mesh: ArrayMesh) -> void:
	_site = world.get_node("NorthMine")
	var stone := MeshInstance3D.new()
	stone.name = "Tejo"
	stone.mesh = mesh
	stone.material_override = Caves.stone_material(world,Vector2(0,-Pass.DEEP))
	stone.lod_bias = .4
	stone.visibility_range_end = 800
	stone.visibility_range_end_margin = 50
	_site.add_child(stone)
	Camp.add_helipad(world,"NorthMineApron",Pass.LANDING,0)
	for x: float in [Pass.PORTAL,-Pass.PORTAL]:
		for z: int in Pass.FRAMES:
			for side in [-1,1]:
				var foot := Vector3(x+side*1.95,0,z)
				_box(_timber,foot+Vector3.UP*1.54,Pass.POST)
				_box(_iron,foot+Vector3.UP*.18,Vector3(.32,.36,.32))
				_box(_timber,foot+Vector3(-side*.39,2.68,0),Vector3(1.22,.19,.19),Basis(Vector3.BACK,-side*PI*.25))
				_box(_paint,foot+Vector3.UP*1.5,Vector3(.27,.11,.27))
			_box(_timber,Vector3(x,3.2,z),Pass.HEADER)
		_rails(world,x)
		_nameplate(x,Lang.t("LA VETA","THE VEIN") if x>0 else Lang.t("EL PINAR","PINE DRIFT"))
		_lantern(Vector3(x,2.82,1.3))
		_lantern(Vector3(x,2.82,-17))
		_lantern(Vector3(x,2.82,-35))
		# Wall-mounted lamps pick out the turns towards the opposite portal.
		var corner := Vector3(x*.62,2.2,-Pass.DEEP-2.15)
		_box(_iron,corner+Vector3(0,.2,-.4),Vector3(.12,.09,1.05))
		_lantern(corner)
	_box(_iron,Vector3(0,4.75,-Pass.DEEP),Vector3(.045,2.5,.045))
	_lantern(Vector3(0,3.4,-Pass.DEEP))
	_cart()
	var wood := MaterialFactory.make_textured_material("mine_beams","res://assets/textures/overgrowth/village_wood_albedo.png",
		Color(.3,.19,.12),Vector3(1,2,1)).duplicate() as StandardMaterial3D
	wood.albedo_color = Color(.62,.48,.37)
	var iron := StandardMaterial3D.new()
	iron.albedo_color = Color(.21,.18,.155)
	iron.roughness = .68
	iron.metallic = .55
	var glow := StandardMaterial3D.new()
	glow.emission_enabled = true
	glow.emission = Color(1,.55,.17)
	glow.emission_energy_multiplier = 2.0
	_batch("PitProps",_timber,wood)
	_batch("NarrowGauge",_iron,iron)
	_batch("Ochre",_paint,MaterialFactory.make_material(Color(.88,.52,.095),true))
	_batch("SafetyLamps",_bulbs,glow)

func _rails(world, x: float) -> void:
	var end := 18 if x>0 else 8
	for z in range(-39,end):
		var p := Vector3(x,0,z)
		p.y = world.north_terrain.height(Pass.MINE.x+x,Pass.MINE.z+z)-Pass.MINE.y
		_box(_timber,p+Vector3.UP*.018,Vector3(1.48,.064,.18))
		for side in [-1,1]:
			_box(_iron,p+Vector3(side*.47,.065,.5),Vector3(.06,.065,1.01))

func _lantern(p: Vector3) -> void:
	_box(_iron,p+Vector3.UP*.145,Vector3(.28,.12,.26))
	_box(_bulbs,p,Vector3(.17,.2,.16))
	var light := OmniLight3D.new()
	light.position = p
	light.light_color = Color(1,.65,.32)
	light.light_energy = 1.25
	light.omni_range = 9.5
	light.distance_fade_enabled = true
	light.distance_fade_begin = 55
	_site.add_child(light)

func _nameplate(x: float, title: String) -> void:
	_box(_timber,Vector3(x,3.54,1.12),Vector3(3.55,.68,.14))
	_box(_paint,Vector3(x,3.82,1.2),Vector3(3.48,.045,.04))
	var label := Label3D.new()
	label.text = title
	label.modulate = Color(1,.84,.52)
	label.font_size = 72
	label.pixel_size = .006
	label.position = Vector3(x,3.51,1.21)
	label.visibility_range_end = 65
	_site.add_child(label)

func _cart() -> void:
	var center := Pass.CART
	_box(_iron,center+Vector3.DOWN*.31,Vector3(1.2,.21,1.85))
	for side in [-1,1]:
		_box(_iron,center+Vector3(0,.21,side*.92),Vector3(1.5,.94,.08))
		_box(_iron,center+Vector3(.66*side,.21,0),Vector3(.09,.96,1.84),Basis(Vector3.BACK,-side*.18))
		_box(_paint,center+Vector3(.73*side,.6,0),Vector3(.11,.085,1.94))
		for wheel in [-1,1]:
			var axle := CylinderMesh.new()
			axle.top_radius = .205
			axle.bottom_radius = .205
			axle.height = .12
			axle.radial_segments = 12
			var node := MeshInstance3D.new()
			node.mesh = axle
			node.position = center+Vector3(side*.51,-.48,wheel*.62)
			node.rotation.z = PI*.5
			node.material_override = MaterialFactory.make_material(Color(.125,.10,.08),true)
			node.visibility_range_end = 60
			_site.add_child(node)

func _box(group: Array, p: Vector3, size: Vector3, rotation := Basis.IDENTITY) -> void:
	group.append(Transform3D(rotation.scaled_local(size),p))

func _batch(label: String, group: Array, material: Material) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = BoxMesh.new()
	mm.instance_count = group.size()
	for i in group.size():
		mm.set_instance_transform(i,group[i])
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = mm
	node.material_override = material
	node.visibility_range_end = 150
	node.visibility_range_end_margin = 12
	_site.add_child(node)
