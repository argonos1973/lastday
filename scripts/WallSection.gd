extends Node3D
## One surveyed bay per lot. Collision, damage bounds and the bot crossing
## use the same local frame even when a city block faces the other street.
const Art = preload("res://scripts/Heritage.gd")
const Cut = preload("res://scripts/WallCut.gd")
const PHYSICS := Art.DIR + "breach_physics.res"
const SKINS := Art.DIR + "breach_skins.res"
const CITY_SHELL := "Solid_Building/Solid_Building_col/CollisionShape3D"
static var _plans := {}
static var _skins := {}
var building_id: String
var _plan: Dictionary
var _blocker: Dictionary
var _shapes: Array
var _panels: Dictionary
var _growth: Array

static func warm(holder: Node3D) -> void:
	if _skins.is_empty():
		_skins = load(SKINS).get_meta("parts")
	for rim in ["Mamposteria","Medianera"]:
		for suffix in ["","Restos"]:
			Art.place(holder,"brechas",rim+suffix).scale = Vector3.ONE*.33

static func house(world, id: String, origin: Vector3, lot, blocker: Dictionary, growth: Array) -> void:
	var key := "Casa%02d" % id.trim_prefix("house_").to_int()
	var bay := new()
	world.add_child(bay)
	bay._install(world, id, key, origin, blocker, lot.wall, lot.panels, growth, 126.)

static func city(world, building: Node3D, index: int, blocker: Dictionary, server: bool) -> void:
	var key := "Finca%02d" % (index % 4 + 1)
	var panels := {}
	var growth := []
	if not server:
		panels[key] = building.get_node(key)
		growth = building.find_children("Decals_*", "MeshInstance3D", false, false)
	var bay := new()
	building.add_child(bay)
	bay._install(world, str(building.name), key, Vector3.ZERO, blocker,
		[building.get_node(CITY_SHELL)], panels, growth, 168.)

func _install(world, id: String, key: String, origin: Vector3, blocker: Dictionary,
		shapes: Array, panels: Dictionary, growth: Array, strength: float) -> void:
	if _plans.is_empty():
		_plans = load(PHYSICS).get_meta("parts")
	_plan = _plans[key]
	_shapes = shapes
	_panels = panels
	_growth = growth
	_blocker = blocker
	building_id = id
	name = id + "_breach"
	position = origin + _plan.pose.origin
	var half: float = _plan.hole.size.z * .5
	set_meta(&"war_reach", half)
	# Only a survivor actually next to the collapsing masonry is struck.
	set_meta(&"war_bounds", AABB(Vector3(-.95,-.4,-half), Vector3(1.9,3.5,half*2.)))
	for shape: CollisionShape3D in _shapes:
		shape.get_parent().set_meta(&"wall_section", self)
	world.war_damage.register(str(name), self, strength, _open.bind(world))

func takes_hit(point: Vector3, normal: Vector3) -> bool:
	var at := to_local(point)
	# The city shell also owns floors, stairs and the other three facades.
	return absf(normal.dot(global_basis.x)) > .5 and absf(at.x) < .36 \
		and at.y > .13 and at.y < 2.93 and absf(at.z) < _plan.hole.size.z * .5

func _open(_live: bool, world) -> void:
	var lot := global_transform.translated_local(-_plan.pose.origin)
	for shape: CollisionShape3D in _shapes:
		var body := shape.get_parent()
		body.remove_meta(&"wall_section")
		# Repeated decals on this collider get automatic names from Godot.
		for mark in body.get_children():
			if mark is MeshInstance3D and mark.has_node("BulletHoleCore") and takes_hit(mark.global_position, mark.global_basis.z):
				mark.queue_free()
		if shape == _shapes.front():
			shape.global_transform = lot
			shape.shape = _plan.shape
		else:
			shape.disabled = true
	if not _blocker.is_empty():
		var out := -global_basis.x
		var half: float = .60 * _plan.pose.basis.z.length() - GameConst.CHARACTER_RADIUS
		_blocker["breach"] = {"center":global_position, "out":out, "half":half,
			"edge":3 if out.x < 0 else 1, "at":global_position.z, "local_z":_plan.pose.origin.z}
		world.invalidate_wall_routes()
	if not _panels.is_empty():
		_show_damage(lot)

func _show_damage(lot: Transform3D) -> void:
	if _skins.is_empty():
		_skins = load(SKINS).get_meta("parts")
	for key in _panels:
		var panel: MeshInstance3D = _panels[key]
		var replacement: ArrayMesh = _skins[key]
		var materials := []
		for slot: int in replacement.get_meta(&"slots"):
			materials.append(panel.get_active_material(slot))
		panel.mesh = replacement
		for i in materials.size():
			panel.set_surface_override_material(i, materials[i])
	for decal: MeshInstance3D in _growth:
		var hole: AABB = decal.global_transform.affine_inverse() * lot * _plan.hole
		if decal.get_aabb().intersects(hole):
			decal.mesh = Cut.mesh(decal.mesh, hole)
	for suffix in ["", "Restos"]:
		var rubble := Art.place(self, "brechas", _plan.rim + suffix, Vector3.ZERO, 0 if suffix == "" else 90)
		rubble.basis = _plan.pose.basis
