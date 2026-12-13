extends Node3D
## The authored lighthouse shares the coast's terrain, interactions, and loot.
const Landscape = preload("res://scripts/CoastLandscape.gd")
const DIR := "res://assets/models/environment/east_coast/"
const OFFSET := Vector3(510, 0, 684)
const SITE := Vector2(1601, 107)
const GALLERY_Y := 21.68
const HUT_SHIFT := Vector3(-1.6, 0, 0)
const BED := Vector3(-8.125, .83, 1.275) + HUT_SHIFT
const HUT := Rect2(-9.4 + HUT_SHIFT.x, -1, 4.8, 6.0)
const CLEARANCE := Rect2(-12, -5, 17, 12)
const VIEW_DISTANCE := 1700.0
const BEACON_SHADER = preload("res://shaders/coast_beacon.gdshader")
const BEAM_LENGTH := 165.0
var _sweep: Node3D
var _light: SpotLight3D
var _porch: SpotLight3D
var _lens: StandardMaterial3D
var _beam_material := ShaderMaterial.new()
var _halo_material := ShaderMaterial.new()
var _power := -1.0

static func origin() -> Vector3:
	var p := Vector3(SITE.x, 0, SITE.y)
	p.y = Landscape.height_at(p, OFFSET)
	return p

static func inside_shelter(pos: Vector3) -> bool:
	var p := pos - origin()
	if p.y < -.2:
		return false
	return (HUT.grow(-.2).has_point(Vector2(p.x, p.z)) and p.y < 2.88) \
		or (Vector2(p.x, p.z).length() < 2.9 and p.y < GALLERY_Y + 3.2)

static func clearance() -> Rect2:
	return Rect2(SITE + CLEARANCE.position, CLEARANCE.size)

static func create(world, server: bool) -> void:
	var base := origin()
	var shell: Node3D = load(DIR + "lighthouse_physics.glb").instantiate()
	shell.name = "LighthouseCollision"
	shell.position = base
	world.add_child(shell)
	for body: StaticBody3D in shell.find_children("*", "StaticBody3D", true, false):
		body.collision_layer = 1 | 16
		if str(body.name).begins_with("LighthouseStairs"):
			body.add_to_group("stair_surface")
	for shape: CollisionShape3D in shell.find_children("*", "CollisionShape3D", true, false):
		if shape.shape is ConcavePolygonShape3D:
			shape.shape.backface_collision = true
	# The tower is an exterior obstacle for island pathfinding. The keeper's
	# walls leave the same southern doorway and central aisle as the mesh.
	world._register_wildlife_blocker(base, 3.5)
	var hut_origin := base + HUT_SHIFT
	for x in [-9.4, -4.6]:
		for z in [-.5, 1.0, 2.5, 4.0, 4.8]:
			world._register_wildlife_blocker(hut_origin + Vector3(x, 0, z), .45)
	for x in [-8.8, -7.0, -5.2]:
		world._register_wildlife_blocker(hut_origin + Vector3(x, 0, -1), .5)
	for x in [-8.8, -5.2]:
		world._register_wildlife_blocker(hut_origin + Vector3(x, 0, 5), .5)
	var bed := BedInteractable.new()
	bed.name = "LighthouseKeeperBed"
	bed.position = base + BED
	bed.bed_position = bed.position
	var shape := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = Vector3(1.35, 1.15, 2.35)
	shape.shape = box
	bed.add_child(shape)
	world.add_child(bed)
	if server:
		return
	var display: Node3D = load(DIR + "lighthouse.glb").instantiate()
	display.name = "Lighthouse"
	display.position = base
	world.add_child(display)
	for mesh: MeshInstance3D in display.find_children("*", "MeshInstance3D", true, false):
		mesh.visibility_range_end = VIEW_DISTANCE
		mesh.visibility_range_end_margin = 60.0
		if mesh.name == &"LighthouseExterior":
			for i in mesh.mesh.get_surface_count():
				var wall := mesh.get_active_material(i) as StandardMaterial3D
				if not wall or wall.resource_name not in ["LighthouseLime", "LighthouseOxide"]:
					continue
				var worn := ShaderMaterial.new()
				worn.shader = preload("res://shaders/coast_masonry.gdshader")
				worn.set_shader_parameter("plaster", wall.albedo_texture)
				worn.set_shader_parameter("weathering", Landscape.ground_material().get_shader_parameter("variation"))
				mesh.set_surface_override_material(i, worn)
		elif mesh.name == &"LighthouseSteps":
			mesh.visibility_range_end = 110.0
			mesh.visibility_range_end_margin = 12.0
	var beacon: Node3D = load("res://scripts/CoastLighthouse.gd").new()
	beacon.name = "LighthouseBeacon"
	beacon.position = base + Vector3(0, GALLERY_Y + 1.8, 0)
	var lens := display.find_child("LighthouseLens", true, false) as MeshInstance3D
	if lens and lens.get_active_material(0) is StandardMaterial3D:
		lens.material_override = lens.get_active_material(0).duplicate()
		beacon._lens = lens.material_override
		beacon._lens.emission_enabled = true
		beacon._lens.emission = Color(1.0,.82,.49)
	world.add_child(beacon)

static func loot_approach(id: String, pos: Vector3) -> Vector3:
	if id.begins_with("coast_lighthouse_loot_"):
		return origin() + HUT_SHIFT + Vector3(-6.8, .08, 1.0 if pos.z < SITE.y + 2 else 3.5)
	return pos

static func spawn_loot(world, templates: Dictionary) -> void:
	var base := origin() + HUT_SHIFT
	var goods := [
		["food", Vector3(-5.55, .9, -.25)],
		["water", Vector3(-5.05, .9, .05)],
		["knife", Vector3(-5.45, .9, .65)],
		["food", Vector3(-5.65, .70, 3.85)],
		["medical", Vector3(-5.2, .70, 3.9)],
		["headlamp", Vector3(-5.5, .70, 4.1)],
	]
	for i in goods.size():
		var item: Dictionary = (templates[goods[i][0]] as Dictionary).duplicate(true)
		item["id"] = "coast_lighthouse_loot_%d" % i
		item["pos"] = base + (goods[i][1] as Vector3)
		item["floor_y"] = item.pos.y
		item["fixed_floor"] = true
		world._create_pickup_item(item)

func _ready() -> void:
	_sweep = Node3D.new()
	add_child(_sweep)
	_sweep.rotation.x = -.095
	_light = SpotLight3D.new()
	_light.light_color = Color(1.0, .83, .54)
	_light.spot_range = BEAM_LENGTH
	_light.spot_angle = 5.0
	_light.shadow_enabled = false
	_sweep.add_child(_light)
	_porch = SpotLight3D.new()
	_porch.position = HUT_SHIFT + Vector3(-8.39,1.83-GALLERY_Y-1.8,5.45)
	_porch.rotation.x = -PI*.5
	_porch.light_color = Color(1.0,.73,.40)
	_porch.spot_range = 3.6
	_porch.spot_angle = 67.0
	_porch.distance_fade_enabled = true
	_porch.distance_fade_begin = 70.0
	_porch.distance_fade_length = 22.0
	add_child(_porch)
	# Two small additive meshes also work in the compatibility renderer.
	var beam := MeshInstance3D.new()
	var cone := CylinderMesh.new()
	cone.top_radius = .5
	cone.bottom_radius = 14.5
	cone.height = BEAM_LENGTH
	cone.radial_segments = 32
	cone.cap_bottom = false
	cone.cap_top = false
	beam.mesh = cone
	beam.position.z = -BEAM_LENGTH*.5
	beam.rotation.x = PI*.5
	_beam_material.shader = BEACON_SHADER
	_beam_material.set_shader_parameter("beam_length", BEAM_LENGTH)
	beam.material_override = _beam_material
	var halo := MeshInstance3D.new()
	halo.mesh = QuadMesh.new()
	_halo_material.shader = BEACON_SHADER
	_halo_material.set_shader_parameter("halo", true)
	halo.material_override = _halo_material
	halo.extra_cull_margin = 18.0
	for mesh in [beam,halo]:
		mesh.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		mesh.visibility_range_end = VIEW_DISTANCE
		_sweep.add_child(mesh)
	_process(0.0)

func _process(delta: float) -> void:
	var day = get_parent().get("day_cycle")
	var power := 0.0 if day == null else 1.0 - smoothstep(.08, .73, day.get_day_amount())
	if not is_equal_approx(_power, power):
		_power = power
		_sweep.visible = power > .001
		_light.light_energy = 4.0 * power
		_porch.visible = _sweep.visible
		_porch.light_energy = 2.3 * power
		_beam_material.set_shader_parameter("power",power)
		_halo_material.set_shader_parameter("power",power)
		if _lens:
			_lens.emission_energy_multiplier = 5.0 * power
	if _sweep.visible:
		_sweep.rotation.y = fmod(_sweep.rotation.y + delta * .4, TAU)
