extends Node3D
## Surveyed bays share the lot frame. Only the ground floor opens a bot route.
const Art = preload("res://scripts/Heritage.gd")
const Cut = preload("res://scripts/WallCut.gd")
const PHYSICS := Art.DIR + "breach_physics.res"
const SKINS := Art.DIR + "breach_skins.res"
const CITY_SHELL := "Solid_Building/Solid_Building_col/CollisionShape3D"
const LOWER := 1
const UPPER := 2
const ROOF := 4
const PARTITION := 8
const DIVIDER := 16
const EXTENSIONS := {LOWER:"_breach",UPPER:"_upper",ROOF:"_roof",PARTITION:"_partition",DIVIDER:"_divider"}
static var _plans := {}
static var _skins := {}
var building_id: String
var bit: int
var _key: String
var _plan: Dictionary
var _blocker: Dictionary
var _shapes: Array
var _shell: Shell

## The original shape resources and material overrides belong to this lot.
## Re-select the combination after *either* a new hit or an independent repair.
class Shell:
	var mask := 0
	var originals := {}
	var panels := {}
	var decals := {}
	var inserts := []

	func _init(shapes: Array, displays: Dictionary, growth: Dictionary) -> void:
		for shape: CollisionShape3D in shapes:
			originals[shape] = [shape.shape,shape.transform,shape.disabled]
		for key in displays:
			var panel: MeshInstance3D = displays[key]
			var materials := []
			var overrides := []
			for i in panel.mesh.get_surface_count():
				materials.append(panel.get_active_material(i))
				overrides.append(panel.get_surface_override_material(i))
			panels[key] = [panel,panel.mesh,materials,overrides]
		for decal in growth:
			decals[decal] = [decal.mesh,growth[decal]]

static func warm(holder: Node3D) -> void:
	if _skins.is_empty():
		_skins = load(SKINS).get_meta("parts")
	for rim in ["Mamposteria","Medianera"]:
		for suffix in ["","Restos"]:
			Art.place(holder,"brechas",rim+suffix).scale = Vector3.ONE*.33

static func fragment(key: String) -> ArrayMesh:
	if _skins.is_empty():
		_skins = load(SKINS).get_meta("parts")
	var piece: ArrayMesh = _skins[key]
	if piece.surface_get_material(0) == null:
		var pile := Art.mesh("brechas","MamposteriaRestos")
		piece.surface_set_material(0,pile.surface_get_material(piece.get_meta(&"slot")))
	return piece

# Clipping the site's ivy reads back the mesh. Do that while assembling
# the lot, never while rendering a hit, and share both orders of damage.
static func _prepare_growth(key: String, lot: Transform3D, decals: Array) -> Dictionary:
	if _plans.is_empty():
		_plans = load(PHYSICS).get_meta("parts")
	var cuts := {}
	for decal: MeshInstance3D in decals:
		var local := decal.global_transform.affine_inverse()*lot
		var variants := {}
		for suffix in ["","_upper"]:
			if not _plans.has(key+suffix):
				continue
			var hole: AABB = local*_plans[key+suffix].hole
			if not decal.get_aabb().intersects(hole):
				continue
			variants[suffix] = Cut.mesh(decal.mesh,hole)
			variants["_both"] = Cut.mesh(variants[""],hole) if suffix=="_upper" and variants.has("") else variants[suffix]
		if not variants.is_empty():
			cuts[decal] = variants
	return cuts

static func house(world, id: String, origin: Vector3, lot, blocker: Dictionary, growth: Array) -> void:
	var key := "Casa%02d" % id.trim_prefix("house_").to_int()
	var cuts := _prepare_growth(key,Transform3D(Basis.IDENTITY,origin),growth)
	var bay := new()
	world.add_child(bay)
	bay._install(world,id,key,origin,blocker,Shell.new(lot.wall,lot.panels,cuts),LOWER,126.)
	var roof := new()
	world.add_child(roof)
	var tiles := key.replace("Casa","Techo")
	roof._install(world,id,tiles,origin,{},Shell.new([lot.roof],{tiles:lot.tiles} if lot.tiles else {},{}),ROOF,126.)

static func city(world, building: Node3D, index: int, blocker: Dictionary, server: bool) -> void:
	var key := "Finca%02d" % (index % 4 + 1)
	var panels := {}
	var growth := []
	if not server:
		panels[key] = building.get_node(key)
		growth = building.find_children("Decals_*", "MeshInstance3D", false, false)
	var cuts := _prepare_growth(key,building.global_transform,growth)
	var shell := Shell.new([building.get_node(CITY_SHELL)],panels,cuts)
	for section: int in EXTENSIONS:
		var bay := new()
		building.add_child(bay)
		var strength := 168. if section==LOWER else (84. if section in [PARTITION,DIVIDER] else 126.)
		bay._install(world,str(building.name),key,Vector3.ZERO,blocker,shell,section,strength)

func _install(world, id: String, key: String, origin: Vector3, blocker: Dictionary,
		shell: Shell, section: int, strength: float) -> void:
	bit = section
	_key = key
	var tag := "_upper" if bit==UPPER else ""
	if bit>=ROOF and key.begins_with("Finca"):
		tag = "_%d"%bit
	_plan = _plans[key+tag]
	_shell = shell
	_shapes = shell.originals.keys()
	_blocker = blocker
	building_id = id
	name = id + EXTENSIONS[bit]
	position = origin + _plan.pose.origin
	var half: float = _plan.hole.size.z * .5
	set_meta(&"war_reach", maxf(half,_plan.hole.size.x*.5))
	# Only a survivor actually next to the collapsing masonry is struck.
	var bounds := AABB(Vector3(-.95,-.4,-half), Vector3(1.9,3.5,half*2.))
	if bit>=ROOF:
		bounds = AABB(_plan.hole.position-_plan.pose.origin,_plan.hole.size).grow(.24)
	set_meta(&"war_bounds",bounds)
	for shape: CollisionShape3D in _shapes:
		var body := shape.get_parent()
		var bays: Array = body.get_meta(&"wall_section",[])
		bays.append(self)
		body.set_meta(&"wall_section",bays)
	world.war_damage.register(str(name), self, strength, _open.bind(world))

func takes_hit(point: Vector3, normal: Vector3) -> bool:
	var at := to_local(point)
	if bit>=ROOF:
		var axis := global_basis.y if bit==ROOF else global_basis.z
		return absf(normal.dot(axis))>.5 and _plan.hole.has_point(at+_plan.pose.origin)
	# The city shell also owns floors, stairs and the other three facades.
	return absf(normal.dot(global_basis.x)) > .5 and absf(at.x) < .36 \
		and at.y > .13 and at.y < 2.93 and absf(at.z) < _plan.hole.size.z * .5

func entered_through(point: Vector3, travel: Vector3) -> bool:
	# The surveyed bays face local -X, even on a rotated city block.
	var at := to_local(point)
	var path := global_basis.inverse()*travel
	if at.x<=.36 or path.x<=at.x:
		return false
	var crossing := at-path*(at.x/path.x)
	return _plan.hole.has_point(_plan.pose.origin+crossing)

func exposed(point: Vector3) -> bool:
	var at := to_local(point)
	var floor_y: float = -3.9 if _key.begins_with("Finca") else -_plan.pose.origin.y-.15
	return at.y>=floor_y and absf(at.x)<_plan.hole.size.x*.5 and absf(at.z)<_plan.hole.size.z*.5

func _open(_live: bool, world) -> void:
	for shape: CollisionShape3D in _shapes:
		var body := shape.get_parent()
		# Repeated decals on this collider get automatic names from Godot.
		for mark in body.get_children():
			if mark is MeshInstance3D and mark.has_node("BulletHoleCore") and takes_hit(mark.global_position, mark.global_basis.z):
				mark.queue_free()
	_select(_shell.mask | bit)
	if bit==LOWER and not _blocker.is_empty():
		var out := -global_basis.x
		var half: float = .60 * _plan.pose.basis.z.length() - GameConst.CHARACTER_RADIUS
		_blocker["breach"] = {"center":global_position, "out":out, "half":half,
			"edge":3 if out.x < 0 else 1, "at":global_position.z, "local_z":_plan.pose.origin.z}
		world.invalidate_wall_routes()
	if not _shell.panels.is_empty() and not _plan.rim.is_empty():
		for suffix in ([""] if bit==UPPER else ["","Restos"]):
			var rubble := Art.place(self,"brechas",_plan.rim+suffix,Vector3.ZERO,0 if suffix=="" else 90)
			rubble.basis = _plan.pose.basis

func repair(world) -> void:
	if not (_shell.mask & bit):
		return
	_select(_shell.mask & ~bit)
	if bit==LOWER and _blocker.erase("breach"):
		world.invalidate_wall_routes()
	for rubble in get_children():
		rubble.free()

func _select(mask: int) -> void:
	_shell.mask = mask
	for insert in _shell.inserts:
		insert.free()
	_shell.inserts.clear()
	var lot := global_transform.translated_local(-_plan.pose.origin)
	var city := _key.begins_with("Finca")
	var variant: String = ["_base","","_upper","_both"][mask & 3] if city else ""
	for shape: CollisionShape3D in _shapes:
		if not mask:
			var initial: Array = _shell.originals[shape]
			shape.shape = initial[0]
			shape.transform = initial[1]
			shape.disabled = initial[2]
		elif shape == _shapes.front():
			shape.global_transform = lot
			shape.shape = _plans[_key+variant].shape
		else:
			shape.disabled = true
	if not _shell.panels.is_empty():
		_show_damage(variant)
	if not city or not mask:
		return
	# All variants of the city shell have sockets for the same three
	# inserts. An undamaged building still uses just its original one mesh.
	for piece: int in [ROOF,PARTITION,DIVIDER]:
		if mask & piece:
			continue
		var key := _key+"_%d"%piece
		var body := CollisionShape3D.new()
		body.shape = _plans[key].shape
		_shapes.front().get_parent().add_child(body)
		body.global_transform = lot
		_shell.inserts.append(body)
		if _shell.panels.has(_key):
			var panel := MeshInstance3D.new()
			_shell.panels[_key][0].add_child(panel)
			_replace(panel,_skins[key],_shell.panels[_key][2])
			_shell.inserts.append(panel)

func _show_damage(variant: String) -> void:
	if _skins.is_empty():
		_skins = load(SKINS).get_meta("parts")
	for key in _shell.panels:
		var original: Array = _shell.panels[key]
		var panel: MeshInstance3D = original[0]
		if _shell.mask:
			_replace(panel,_skins[key+variant],original[2])
		else:
			panel.mesh = original[1]
			for i in original[3].size():
				panel.set_surface_override_material(i,original[3][i])
	for decal: MeshInstance3D in _shell.decals:
		var original: Array = _shell.decals[decal]
		decal.mesh = original[1].get(variant,original[0]) if _shell.mask else original[0]

static func _replace(panel: MeshInstance3D, mesh: Mesh, materials: Array) -> void:
	panel.mesh = mesh
	var slots: PackedInt32Array = mesh.get_meta(&"slots")
	for i in slots.size():
		panel.set_surface_override_material(i,materials[slots[i]])
