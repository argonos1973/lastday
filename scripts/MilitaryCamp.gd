extends RefCounted
## Presentation only. Coordinates in the site plan are metres in its rotated
## XZ frame. The perimeter builders still own every collision and blocker.

const KIT := "res://assets/models/environment/field_camp/"
const COAST := "res://assets/models/environment/east_coast/"
const DIRT := "res://assets/textures/dirt_road/Ground038_1K-JPG_"
const Graphics = preload("res://scripts/GraphicsSettings.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const Understory = preload("res://scripts/ForestUnderstory.gd")
const PLATES := {"summit": 0, "city": 4, "field": 8, "remote": 12, "cay_base": 16, "salt_camp": 24}
const PITCH := 3.9
const GROUNDSHEET := Rect2(-4.36, -6.45, 8.72, 10.45)

static var _meshes := {}
var _site: String
var _frame: Transform3D
var _bounds: Rect2
var _lane: Vector4
var _gate_width := 0.0
var _meadow_radius := 0.0
var _paths: Array[Vector4] = []
var _clear: Array[Rect2] = []
var _beds: Array[Vector2] = []
var _growth := {}
var _panels: Array[Transform3D] = []
var _gates: Array[Transform3D] = []
var _tents: Array[Transform3D] = []
var _boards: Array[Transform3D] = []
var _finish: ShaderMaterial

func _init(site: String, origin: Vector3, yaw: float, bounds: Rect2, entry: Vector2, end: Vector2) -> void:
	_site = site
	_frame = Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), origin)
	_bounds = bounds
	_lane = Vector4(entry.x, entry.y, end.x, end.y)
	if _meshes.is_empty():
		var pack := (load(KIT + "field_camp.glb") as PackedScene).instantiate()
		for part: MeshInstance3D in pack.get_children():
			_meshes[str(part.name)] = part.mesh
		pack.free()
	_finish = ShaderMaterial.new()
	_finish.shader = load("res://shaders/field_camp.gdshader")
	_finish.set_shader_parameter("first_plate", float(PLATES[site]))
	_finish.set_shader_parameter("plates", load(KIT + "plates.png"))
	_finish.set_shader_parameter("concrete", load(COAST + "cay_concrete_floor_02_diff_4k.webp"))
	_finish.set_shader_parameter("oxidation", load(COAST + "cay_rusty_metal_03_diff_4k.webp"))
	_finish.set_shader_parameter("grain", load("res://assets/textures/overgrowth/village_wood_albedo.png"))
	_finish.set_shader_parameter("moss", load("res://assets/textures/overgrowth/village_base_moss_albedo.png"))
	_finish.set_shader_parameter("relief", load("res://assets/models/props/military_comms_tower_GM_concrete_rib_Normal.png"))

static func outpost(world: Node3D, site: String, tent: Node3D, floor_y: float) -> void:
	var origin := tent.position
	origin.y = floor_y
	var camp = new(site, origin, tent.rotation_degrees.y, Rect2(-7,-8,14,16), Vector2(0,11), Vector2.ZERO)
	camp.tent(tent.position, tent.rotation_degrees.y)
	camp.path(Vector2(0,8), Vector2(0,11))
	camp.build(world)

func wall(pos: Vector3, yaw: float, gate_side: int, pitch := PITCH) -> void:
	var basis := Basis(Vector3.UP, deg_to_rad(yaw)).scaled_local(Vector3(pitch / PITCH, 1, 1))
	var xf := Transform3D(basis, pos)
	_panels.append(xf)
	if gate_side != 0:
		var local := _frame.affine_inverse() * pos
		_gate_width = _distance(Vector2(local.x,local.z), _lane) - pitch * .5
		if gate_side < 0:
			xf.basis = xf.basis.rotated(Vector3.UP, PI)
		_gates.append(xf)

## All three sites have level walking terrain. Only paint the apron, without
## adding a second collision plane across the skids or the cabin doors.
static func add_helipad(world: Node3D, label: String, pos: Vector3, yaw: float) -> void:
	var pad := MeshInstance3D.new()
	pad.name = label
	var apron := PlaneMesh.new()
	apron.size = Vector2(13.5, 13.5)
	pad.mesh = apron
	pad.position = pos + Vector3.UP * .015
	pad.rotation.y = yaw
	pad.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	pad.visibility_range_end = 640
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/coast_helipad.gdshader")
	mat.set_shader_parameter("concrete", load(COAST + "cay_concrete_floor_02_diff_4k.webp"))
	mat.set_shader_parameter("dirt", load(DIRT + "Color.jpg"))
	pad.material_override = mat
	world.add_child(pad)
	world._camp_helipads.append(Vector2(pos.x, pos.z))

func reserve(center: Vector2, half_size: Vector2) -> void:
	_clear.append(Rect2(center - half_size, half_size * 2.0))

func reserve_world(rect: Rect2) -> void:
	# Island clearances are axis-aligned in the world and so are their bases.
	rect.position -= Vector2(_frame.origin.x, _frame.origin.z)
	if _bounds.grow(6.0).intersects(rect):
		_clear.append(rect)

func path(a: Vector2, b: Vector2) -> void:
	if not a.is_equal_approx(b):
		_paths.append(Vector4(a.x, a.y, b.x, b.y))

func tent(pos: Vector3, yaw: float, boards := true) -> void:
	var xf := Transform3D(Basis(Vector3.UP, deg_to_rad(yaw)), pos)
	_tents.append(xf)
	# Only the top of the duckboard sits above the yard.
	xf.origin.y = _frame.origin.y - .024
	if boards:
		_boards.append(xf)
	var local := _frame.affine_inverse() * xf
	var center := Vector2(local.origin.x, local.origin.z)
	var front := Vector2(local.basis.z.x, local.basis.z.z)
	reserve(center, front.abs() * 1.5 + Vector2.ONE * 4.9)
	var porch := center + front * 8.6
	path(center, porch)
	path(porch, Geometry2D.get_closest_point_to_segment(porch, Vector2(_lane.x,_lane.y), Vector2(_lane.z,_lane.w)))
	for side: int in [-1, 1]:
		var flank := front.orthogonal() * side
		_beds.append(center + flank * 5.65 - front * 2.8)
		_beds.append(center + flank * 5.45 + front * 3.0)
		_beds.append(center + flank * 3.15 + front * 7.1)
		if _site in ["field", "remote"]:
			_beds.append(center + flank * 6.9 - front * 1.2)
			_beds.append(center + flank * 6.8 + front * 4.4)
			_beds.append(center + flank * 3.8 + front * (9.0 + side))
			_beds.append(center + flank * 2.8 - front * 7.9)

func _wall_ends() -> Array[Transform3D]:
	var ends: Array[Transform3D] = []
	for sx: int in [-1, 1]:
		for sz: int in [-1, 1]:
			var side := Vector2(sx, sz)
			var corner := _bounds.get_center() + side * _bounds.size * .5
			if _site != "summit":
				var p := corner - side * .26
				ends.append(_frame.translated_local(Vector3(p.x, 0, p.y)))
				continue
			# The side walls stop half a panel short. Finish the two ends
			# separately, inside their colliders, and keep the gap walkable.
			var end_z := corner.y - sz * PITCH * .5
			ends.append(_frame.translated_local(Vector3(corner.x - sx * .55, 0, corner.y)))
			ends.append(_frame.translated_local(Vector3(corner.x, 0, end_z - sz * .55)))
			var foot := Vector2(corner.x, end_z + sz * .66)
			path(foot - Vector2(sx * 3, 0), foot + Vector2(sx * 2.5, 0))
	return ends

func build(world: Node3D, meadow_radius := 0.0) -> void:
	_meadow_radius = meadow_radius
	world._camp_tents.append_array(_tents)
	for tent: Transform3D in _tents:
		world.refuge_map.hang(world,tent*Vector3(0,1.90,-5.808),tent.basis.get_euler().y,3.0,false)
		var office := Heritage.place(world,"sierra","CampOffice",tent.origin,72)
		office.transform = tent
		preload("res://scripts/FieldOptics.gd").mount(office,Vector3(-1.652,.524,-5.414),PI+.165)
	if not _panels.is_empty():
		# Keep the original reference panel's pivot for footing probes. Every
		# physical wall still has its own named body, but they draw together.
		var label := str({"summit": "SummitBaseWall_0", "city": "MilitaryBaseWall_0"}.get(_site, "CoastWalls_" + _site))
		_batch(world, label, _meshes.Panel, _finish, _panels, 300, true)
		_batch(world, "CampPier_" + _site, _meshes.Pier, _finish, _wall_ends(), 300, true)
	_batch(world, "CampGate_" + _site, _meshes.Portal, _finish, _gates, 190)
	_batch(world, "CampBadge_" + _site, _meshes.Badge, _finish, _tents, 105)
	_batch(world, "CampSteps_" + _site, _meshes.Duckboard, _finish, _boards, 85)
	_plant(world)
	_yard(world)

## Some meadow patches precede the tents. Mask both the queued tufts and
## streamed detail in the same surface grid, after all gameplay RNG draws.
static func mask_grass(surface: Dictionary, cell: float, tents: Array[Transform3D], pads: Array[Vector2]) -> void:
	for center in pads:
		var radius := 8.6 # Octagonal apron, plus wind-blown blade reach.
		for z in range(floori((center.y - radius) / cell), ceili((center.y + radius) / cell)):
			for x in range(floori((center.x - radius) / cell), ceili((center.x + radius) / cell)):
				if center.distance_squared_to(Vector2(x + .5, z + .5) * cell) < radius * radius:
					surface[Vector2i(x, z)] = INF
	var floor_area := GROUNDSHEET.grow(1.5) # Allow for bent blades and wind.
	var approach := Rect2(-1.9, GROUNDSHEET.end.y, 3.8, 7.6)
	for tent in tents:
		var frame := Transform2D(-tent.basis.get_euler().y, Vector2(tent.origin.x, tent.origin.z))
		var bounds := frame * floor_area.merge(approach)
		var inverse := frame.affine_inverse()
		for z in range(floori(bounds.position.y / cell), ceili(bounds.end.y / cell)):
			for x in range(floori(bounds.position.x / cell), ceili(bounds.end.x / cell)):
				var p := inverse * (Vector2(x + .5, z + .5) * cell)
				if floor_area.has_point(p) or approach.has_point(p):
					surface[Vector2i(x, z)] = INF

func _batch(world: Node3D, label: String, mesh: Mesh, material: Material, placements: Array[Transform3D],
		distance: float, shadows := false) -> void:
	if placements.is_empty():
		return
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = placements.size()
	var pivot := placements[0] if mesh == _meshes.Panel else _frame
	var inverse := pivot.affine_inverse()
	for i in placements.size():
		mm.set_instance_transform(i, inverse * placements[i])
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.transform = pivot
	node.multimesh = mm
	node.material_override = material
	node.visibility_range_end = distance
	if not shadows:
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	world.add_child(node)

static func _distance(p: Vector2, segment: Vector4) -> float:
	return p.distance_to(Geometry2D.get_closest_point_to_segment(p, Vector2(segment.x,segment.y), Vector2(segment.z,segment.w)))

func _footpath(p: Vector2) -> float:
	var d := INF
	for segment in _paths:
		d = minf(d, _distance(p, segment))
	return d

func _border(p: Vector2) -> float:
	var edge := (p - _bounds.get_center()).abs() - _bounds.size * .5
	return maxf(edge.x, edge.y)

func _can_grow(p: Vector2, radius: float) -> bool:
	var edge := _border(p)
	if _meadow_radius > 0.0:
		if p.length() + radius > _meadow_radius:
			return false
	elif edge > 3.0:
		return false
	var lane := _distance(p, _lane)
	if _gate_width > 0.0:
		if absf(edge) < .68 + radius * .4 or lane < 3.25 + radius:
			return false
		if edge > -2.5 and lane < _gate_width + radius:
			return false
	if lane < 2.0 + radius or _footpath(p) < 1.55 + radius:
		return false
	for rect in _clear:
		if rect.grow(radius).has_point(p):
			return false
	return true

func _soil(world: Node3D, p: Vector2) -> Vector3:
	var pos := _frame * Vector3(p.x, 0, p.y)
	# Islands and the plateau have exact triangular heightfields. The dry
	# mainland also needs the flat walking tiles above the leaf-litter plane.
	if _site in ["field", "remote", "city"]:
		pos.y = world._placement_ground_y(pos)
	else:
		pos.y = world._get_ground_height(pos)
	return pos

func _alpine_beds(rng: RandomNumberGenerator) -> void:
	_beds.append_array([Vector2(-7.9,23.2), Vector2(7.8,23.3), Vector2(-5.6,25.5),
		Vector2(5.8,26.1), Vector2(-6.8,17.8), Vector2(-12.6,13.6), Vector2(6.5,15.9),
		Vector2(6.4,6.3), Vector2(-13.6,-7.1), Vector2(12.8,-11.6),
		Vector2(-5.5,1.2), Vector2(6.5,2.1), Vector2(-9.5,11.5), Vector2(8.0,-13.4)])
	# The protected ring is for trees. Keep low colonies on the exposed
	# shelf, in broken sweeps with gaps rather than a second wall of bushes.
	for i in 105:
		var center := Vector2.from_angle(i * 2.39996) * rng.randf_range(24.5, _meadow_radius - 1.0)
		if _border(center) < 3.1:
			continue
		_beds.append(center)
		if rng.randf() < .55:
			_beds.append(center + Vector2(rng.randf_range(1.4,3.4),rng.randf_range(-1.3,1.3)))

func _plant(world: Node3D) -> void:
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ _site.hash()
	var alpine := _site == "summit"
	var coastal := _site in ["salt_camp", "cay_base"]
	var quality := Graphics.vegetation_density_factor() * clampf(Graphics.detail_factor(), .5, 1.0)
	# Broken colonies on both sides of the wall, not a hedge of evenly
	# spaced plants. The tent flanks above also supply the unwalled posts.
	if _gate_width > 0.0:
		for axis in 2:
			for side in [-1, 1]:
				var distance := rng.randf_range(.2, 2.0)
				while distance < _bounds.size[axis]:
					var p := _bounds.get_center()
					p[axis] = _bounds.position[axis] + distance
					p[1-axis] += side * (_bounds.size[1-axis] * .5 + rng.randf_range(1.1, 2.1))
					_beds.append(p)
					p[1-axis] -= side * rng.randf_range(2.9, 4.6)
					if rng.randf() < .68:
						_beds.append(p)
					distance += rng.randf_range(2.0, 5.9)
	if alpine:
		_alpine_beds(rng)
	var grass: Array[Transform3D] = []
	var shrubs: Array[Transform3D] = []
	var chips: Array[Transform3D] = []
	for center in _beds:
		var outside := alpine and _border(center) > 2.5
		var spread := rng.randf_range(1.55, 3.55) if outside else rng.randf_range(.88, 2.18)
		var yaw := rng.randf() * TAU
		var count := rng.randi_range(12, 25)
		var vigor := rng.randf_range(.72, 1.25)
		for j in count:
			var shrub := j == 0 and rng.randf() < (.51 if outside else .76)
			var stone := not shrub and rng.randf() < (.075 if alpine else .045)
			var r := sqrt(rng.randf()) * spread if j > 0 else 0.0
			var p := center + (Vector2.from_angle(j * 2.4) * Vector2(r, r*.63)).rotated(yaw)
			var size := rng.randf_range(.60,1.21) * (1.0 - .36 * r / spread) * vigor
			var basis := Basis(Vector3.UP, rng.randf() * TAU)
			var width := rng.randf_range(.63,1.14)
			var radius := (1.12 if shrub else (.46 if stone else width * .59)) * size
			if rng.randf() > (sqrt(quality) if shrub else quality) or not _can_grow(p, radius):
				continue
			var root := _soil(world, p)
			if absf(root.y - _frame.origin.y) > .09 or world._is_near_road(root, radius + .15) or world._is_near_river(root, 1.0):
				continue
			if alpine and _border(p) > 2.0 and world._above_soil(root):
				continue
			if shrub:
				var scale := Vector3(1.32,.84,1.11) if alpine else Vector3(1.22,.84,1.18)
				scale *= size
				scale.y = minf(scale.y, .98)
				shrubs.append(Transform3D(basis.scaled_local(scale), root))
			elif stone:
				chips.append(Transform3D(basis.scaled_local(Vector3(.63,.48,.64) * size), root))
			else:
				var height := .54 if alpine else (.61 if coastal else .55)
				grass.append(Transform3D(basis.scaled_local(Vector3(width*.56,height,width*.46) * size), root))
			# Deposit a little humus on the same metre grid as the gravel.
			var cell := Vector2i(p.round())
			_growth[cell] = minf(1.0, _growth.get(cell, 0.0) + (.94 if shrub else .21) * size)
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/camp_grass.gdshader")
	var tuft := Understory.grass(2 if alpine else (4 if coastal else 0))
	var photo := tuft.surface_get_material(0) as BaseMaterial3D
	mat.set_shader_parameter("shoots", photo.albedo_texture)
	mat.set_shader_parameter("leaf", Color("87954f") if alpine else (Color("999550") if coastal else Color("738c3e")))
	_batch(world, "CampTuft_" + _site, tuft, mat, grass, 100)
	var stone := MaterialFactory.make_shore_stone_material()
	_batch(world, "CampScree_" + _site, _meshes.Scree, stone, chips, 80)
	if alpine:
		world._alpine_forest.add_ground_junipers(world, shrubs)
	else:
		var kind := "Rosette" if coastal else "Bramble"
		if not _meshes.has(kind):
			_meshes[kind] = Understory.mesh("Roseta" if coastal else "Ribazo")
		var foliage := Understory.foliage(_meshes[kind])
		_batch(world, "Camp" + kind + "_" + _site, _meshes[kind], foliage, shrubs, 100)

func _yard(world: Node3D) -> void:
	# Interpolate traffic and contact masks on a metre grid. No extra texture
	# lookups or per-tent distance tests on the rest of the world's terrain.
	var outpost := _gates.is_empty()
	var mainland := _site in ["field", "remote", "city"]
	var area := _bounds.grow(5.0 if mainland else 2.0)
	if _meadow_radius > 0.0:
		area = Rect2(-Vector2.ONE * _meadow_radius, Vector2.ONE * _meadow_radius * 2.0)
	var steps := Vector2i(area.size.ceil())
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for row in steps.y + 1:
		for col in steps.x + 1:
			var p := area.position + area.size * Vector2(col, row) / Vector2(steps)
			var border := _border(p)
			var contact := 0.0 if outpost else 1.0 - smoothstep(.6, 2.1, absf(border))
			var pos := _soil(world, p)
			var y := pos.y - _frame.origin.y + .006
			# Only feather past the last possible root, never under it.
			if mainland:
				y -= maxf(0.0, pos.y - .003) * smoothstep(3.1, 5.0, border)
			var shoulder := smoothstep(.1, 1.8, world._pavement_edge(pos)) if _meadow_radius > 0.0 else 1.0
			st.set_color(Color(contact,_growth.get(Vector2i(p.round()),0.0),shoulder))
			st.set_uv(p)
			st.set_uv2(Vector2(border, _footpath(p)))
			st.set_normal(Vector3.UP)
			st.add_vertex(Vector3(p.x, y, p.y))
			if row < steps.y and col < steps.x:
				var i := row * (steps.x + 1) + col
				for offset in [0, 1, steps.x+1, 1, steps.x+2, steps.x+1]:
					st.add_index(i + offset)
	# Draw the groundsheets last in the same transparent pass. The canvas has
	# an asymmetric footprint. Stay flush with the actual floor under the loot.
	var start := (steps.x + 1) * (steps.y + 1)
	for tent_xf in _tents:
		var local := _frame.affine_inverse() * tent_xf
		local.origin.y = .001
		st.set_color(Color(0,0,0,0))
		for corner in [GROUNDSHEET.position, Vector2(GROUNDSHEET.end.x, GROUNDSHEET.position.y),
				Vector2(GROUNDSHEET.position.x, GROUNDSHEET.end.y), GROUNDSHEET.end]:
			st.set_uv(corner)
			st.add_vertex(local * Vector3(corner.x, 0, corner.y))
		for offset in [0,1,2,1,3,2]:
			st.add_index(start + offset)
		start += 4
	var mat := ShaderMaterial.new()
	mat.shader = load("res://shaders/camp_ground.gdshader")
	mat.set_shader_parameter("lane", _lane)
	mat.set_shader_parameter("gate_width", _gate_width)
	mat.set_shader_parameter("outpost", outpost)
	mat.set_shader_parameter("meadow_radius", _meadow_radius)
	mat.set_shader_parameter("mainland", mainland)
	mat.set_shader_parameter("turf", load(MaterialFactory.POLY_ROCKY_TERRAIN_DIFF))
	mat.set_shader_parameter("concrete", _finish.get_shader_parameter("concrete"))
	mat.set_shader_parameter("dirt", load(DIRT + "Color.jpg"))
	mat.set_shader_parameter("relief", load(DIRT + "NormalGL.jpg"))
	mat.set_shader_parameter("gravel", load(MaterialFactory.POLY_RIVER_PEBBLES_DIFF))
	mat.set_shader_parameter("variation", MaterialFactory.forest_variation_texture())
	var surface := MeshInstance3D.new()
	surface.name = "CampGround_" + _site
	surface.transform = _frame
	surface.mesh = st.commit()
	surface.material_override = mat
	surface.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	surface.visibility_range_end = 360
	world.add_child(surface)
