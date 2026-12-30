extends RefCounted
class_name HighMountainZone

const Ridge = preload("res://scripts/MountainRidge.gd")
const Sierra = preload("res://scripts/MountainData.gd")
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const Sites = preload("res://scripts/FrontierSites.gd")

# Centro de la meseta militar en la cumbre Noroeste y su cota (+56 m)
const SUMMIT_CENTER := Vector2(-375.0, -375.0)
const SUMMIT_HEIGHT := 56.0
const PLATEAU_RADIUS := 38.0
const MASSIF_MIN := -510.0
const MASSIF_SPAN := 290.0
const MASSIF_STEPS := Sierra.STEPS
const GRID_STEP := MASSIF_SPAN / MASSIF_STEPS
const CELL_DIAGONAL := GRID_STEP * sqrt(2.0)
const DRY_HEIGHT := preload("res://scripts/RiverTerrain.gd").DRY_HEIGHT
const OUTCROP_LAYER := 1 << 21
const ROAD_SKIN := 0.002
const BASE_YAW_DEG := 45.0 # Mira hacia el Sureste (+X, +Z, hacia el valle central)
const BASE_ORIGIN := Vector3(SUMMIT_CENTER.x, SUMMIT_HEIGHT, SUMMIT_CENTER.y)
const BASE_BOUNDS := Rect2(-29.25, -21.45, 50.7, 42.9)
const HELIPAD_OFFSET := Vector3(-19.5, 0, -10.5)
const HELIPAD_YAW := deg_to_rad(BASE_YAW_DEG + 90.0)

# Picos secundarios que rodean la cumbre por el Norte y Oeste formando la cordillera
const PEAKS := [
	{"pos": Vector2(-462.0, -452.0), "rx": 64.0, "rz": 56.0, "h": 78.0},
	{"pos": Vector2(-368.0, -474.0), "rx": 60.0, "rz": 50.0, "h": 72.0},
	{"pos": Vector2(-478.0, -352.0), "rx": 58.0, "rz": 54.0, "h": 70.0},
	{"pos": Vector2(-288.0, -458.0), "rx": 54.0, "rz": 48.0, "h": 62.0},
	{"pos": Vector2(-458.0, -262.0), "rx": 52.0, "rz": 48.0, "h": 58.0},
]

const ROAD_START := Vector2(-252.0, -268.0)
const ROAD_END := Vector2(-350.0, -350.0)
const ROAD_HALF_W := 4.6
const ASPHALT_HALF_W := 3.5

# Puntos de control 3D (x, cota_y, z) de la carretera:
# Arranca sobre la calzada de la carretera principal Norte-Sur (término en z=-208)
# y se desvía hacia el Oeste con una curva amplia en (8, -212)->(-10, -226); cruza el
# valle hasta el pie de la montaña (-252, -268) y sube RODEANDO la montaña en espiral
# por sus laderas Sur -> Oeste -> Norte -> Este hasta entrar por la puerta Sureste
# de la Base Militar (-356, -356, cota +56 m).
const MOUNTAIN_ROAD_WAYPOINTS_3D := [
	Vector3(9.0, 0.0, -192.0),
	Vector3(9.0, 0.0, -204.0),
	Vector3(2.5, 0.0, -218.0),
	Vector3(-14.0, 0.0, -228.0),
	Vector3(-46.0, 0.0, -232.0),
	Vector3(-95.0, 0.0, -238.0),
	Vector3(-155.0, 0.0, -248.0),
	Vector3(-205.0, 0.4, -259.0),
	Vector3(-252.0, 0.8, -268.0),
	Vector3(-296.0, 5.5, -266.0),
	Vector3(-348.0, 11.5, -258.0),
	Vector3(-402.0, 18.0, -268.0),
	Vector3(-444.0, 24.5, -298.0),
	Vector3(-468.0, 31.0, -346.0),
	Vector3(-462.0, 37.0, -398.0),
	Vector3(-430.0, 42.5, -438.0),
	Vector3(-380.0, 47.0, -448.0),
	Vector3(-334.0, 51.0, -430.0),
	Vector3(-310.0, 54.0, -388.0),
	Vector3(-322.0, 55.5, -348.0),
	Vector3(-346.0, 56.0, -346.0),
	Vector3(-356.0, 56.0, -356.0),
]

static var _cached_road_3d: PackedVector3Array = PackedVector3Array()
static var _heights := Sierra.read_grid()
static var _massif_collision: ConcavePolygonShape3D
static var _collision := load(Sierra.COLLISION_PATH) as Sierra
const ROAD_CELL := 24.0
const SCULPT_RADIUS := ROAD_HALF_W + 19.5
static var _sculpt_segments := {}


static func _catmull_rom_3d(p0: Vector3, p1: Vector3, p2: Vector3, p3: Vector3, t: float) -> Vector3:
	var t2 := t * t
	var t3 := t2 * t
	return 0.5 * (
		(2.0 * p1)
		+ (-p0 + p2) * t
		+ (2.0 * p0 - 5.0 * p1 + 4.0 * p2 - p3) * t2
		+ (-p0 + 3.0 * p1 - 3.0 * p2 + p3) * t3
	)


static func get_road_polyline_3d() -> PackedVector3Array:
	if not _cached_road_3d.is_empty():
		return _cached_road_3d
	var pts := PackedVector3Array()
	var n := MOUNTAIN_ROAD_WAYPOINTS_3D.size()
	var subdiv := 8
	for i in range(n - 1):
		var p0: Vector3 = MOUNTAIN_ROAD_WAYPOINTS_3D[maxi(0, i - 1)]
		var p1: Vector3 = MOUNTAIN_ROAD_WAYPOINTS_3D[i]
		var p2: Vector3 = MOUNTAIN_ROAD_WAYPOINTS_3D[i + 1]
		var p3: Vector3 = MOUNTAIN_ROAD_WAYPOINTS_3D[mini(n - 1, i + 2)]
		for s in range(subdiv):
			if i > 0 and s == 0:
				continue
			var t := float(s) / float(subdiv)
			var q := _catmull_rom_3d(p0, p1, p2, p3, t)
			q.y = clampf(q.y, 0.0, SUMMIT_HEIGHT)
			pts.append(q)
	pts.append(MOUNTAIN_ROAD_WAYPOINTS_3D[n - 1])
	# Terrain samples depend on a road segment only inside the outer edge
	# of the sculpt mask. Preserve source order for ties at bends.
	_sculpt_segments.clear()
	for i in range(pts.size() - 1):
		var a := Vector2(pts[i].x, pts[i].z)
		var b := Vector2(pts[i + 1].x, pts[i + 1].z)
		var bounds := Rect2(a, b - a).abs().grow(SCULPT_RADIUS + 0.01)
		var first := Vector2i((bounds.position / ROAD_CELL).floor())
		var last := Vector2i((bounds.end / ROAD_CELL).floor())
		for x in range(first.x, last.x + 1):
			for z in range(first.y, last.y + 1):
				var key := Vector2i(x, z)
				if not _sculpt_segments.has(key):
					_sculpt_segments[key] = []
				_sculpt_segments[key].append(i)
	_cached_road_3d = pts
	return _cached_road_3d


const COMMS_TOWER_OFFSET := Vector3(0.0, 0.0, -10.5)
# Door frames in tower space. Local +Z points out towards the yard.
const TOWER_ROOMS := [
	{"id":"RadioRoom","pos":Vector3(-4.8,0,2.6),"yaw":-PI*.5,"half_w":1.8,"half_d":1.6,
		"gap_half":1.02,"stock":"summit_radio","item":"food","surface":Vector3(.02,1.02,-.89)},
	{"id":"Relay","pos":Vector3(5.9,0,.75),"yaw":PI*.5,"half_w":1.25,"half_d":1.45,
		"gap_half":.905,"stock":"summit_relay","item":"headlamp","surface":Vector3(.35,1.02,-.61)},
]
const WATCH_TOWER_OFFSET := Vector3(13.5, 0.0, 11.5)
const TENT_A_OFFSET := Vector3(-13.5, 0.0, 4.5)
const TENT_B_OFFSET := Vector3(13.5, 0.0, -2.5)

const LADDER_FLIGHTS_META := [
	# (flight_idx, y_bottom_local, y_top_local, angle_deg, r_shaft_max, r_top_walk, r_bot_walk, top_exit_deg_off, bot_exit_deg_off)
	[0,  0.0, 14.0,   0.0, 4.85, 5.45, 6.45,  24.0,   0.0],
	[1, 14.0, 19.5,  38.0, 4.15, 5.30, 5.45,  24.0,  22.0],
	[2, 19.5, 25.0, -32.0, 3.85, 5.10, 5.30, -24.0, -22.0],
	[3, 25.0, 31.0,  28.0, 3.40, 4.35, 5.10,  24.0,  22.0],
	[4, 31.0, 41.0, -25.0, 2.45, 3.08, 4.35, -26.0, -22.0],
	[5, 41.0, 52.0,  20.0, 1.88, 2.62, 3.08,  28.0,  24.0],
]


static func in_bounds_xz(x: float, z: float) -> bool:
	return x < -210.0 and z < -210.0


static func on_road(pos: Vector3, margin: float = 0.0) -> bool:
	if pos.x > 16.0 + margin or pos.x < -485.0 - margin or pos.z > -190.0 + margin or pos.z < -465.0 - margin:
		return false
	var p := Vector2(pos.x, pos.z)
	var r_max := ASPHALT_HALF_W + margin
	var r_max2 := r_max * r_max
	var pts := get_road_polyline_3d()
	# The sculpt index covers all ordinary road/shoulder tests, including grass.
	var candidates: Array = _sculpt_segments.get(Vector2i((p / ROAD_CELL).floor()), []) \
		if r_max <= SCULPT_RADIUS else range(pts.size() - 1)
	for i: int in candidates:
		var a3 := pts[i]
		var b3 := pts[i + 1]
		var a := Vector2(a3.x, a3.z)
		var b := Vector2(b3.x, b3.z)
		var ab := b - a
		var len2 := ab.length_squared()
		if len2 <= 0.001:
			continue
		var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		if p.distance_squared_to(a + ab * t) <= r_max2:
			return true
	return false


static func _terrain_road_info(p: Vector2) -> Vector2:
	# Distances beyond the sculpt radius have no influence on the terrain.
	var pts := get_road_polyline_3d()
	var best_d2 := 1e12
	var best_y := 0.0
	for i: int in _sculpt_segments.get(Vector2i((p / ROAD_CELL).floor()), []):
		var a3 := pts[i]
		var b3 := pts[i + 1]
		var a := Vector2(a3.x, a3.z)
		var b := Vector2(b3.x, b3.z)
		var ab := b - a
		var len2 := ab.length_squared()
		if len2 <= 0.001:
			continue
		var t := clampf((p - a).dot(ab) / len2, 0.0, 1.0)
		var d2 := p.distance_squared_to(a + ab * t)
		if d2 < best_d2:
			best_d2 = d2
			best_y = lerpf(a3.y, b3.y, t)
	return Vector2(sqrt(best_d2), best_y)


static func ground_height_at(pos: Vector3) -> float:
	if not in_bounds_xz(pos.x, pos.z):
		return 0.0
	return maxf(0.0, _massif_surface(pos.x, pos.z).y)


static func helipad_position() -> Vector3:
	return BASE_ORIGIN + HELIPAD_OFFSET.rotated(Vector3.UP, deg_to_rad(BASE_YAW_DEG))


static func _inside_military_base_compound(p: Vector2, margin: float = 1.5) -> bool:
	var local := (p - SUMMIT_CENTER).rotated(deg_to_rad(BASE_YAW_DEG))
	return BASE_BOUNDS.grow(.35 + margin).has_point(local)


static func inside_summit_shelter(pos: Vector3) -> bool:
	if pos.x >= -210.0 or pos.z >= -210.0:
		return false
	if absf(pos.y - SUMMIT_HEIGHT) > 4.2:
		return false
	var yaw_rad := deg_to_rad(BASE_YAW_DEG)
	var base_origin := Vector3(SUMMIT_CENTER.x, SUMMIT_HEIGHT, SUMMIT_CENTER.y)
	for t_i in range(2):
		var t_off: Vector3 = TENT_A_OFFSET if t_i == 0 else TENT_B_OFFSET
		var t_yaw: float = BASE_YAW_DEG + (90.0 if t_i == 0 else -90.0)
		var t_pos := base_origin + t_off.rotated(Vector3.UP, yaw_rad)
		var local_pos := (pos - t_pos).rotated(Vector3.UP, -deg_to_rad(t_yaw))
		if absf(local_pos.x) < 4.0 and absf(local_pos.z) < 5.5:
			return true
	var ct_pos := base_origin + COMMS_TOWER_OFFSET.rotated(Vector3.UP, yaw_rad)
	var tower_local := (pos - ct_pos).rotated(Vector3.UP, -yaw_rad)
	if tower_local.y >= -.15 and tower_local.y < 3.19:
		for room: Dictionary in TOWER_ROOMS:
			var p := tower_local - (room.pos as Vector3)
			if absf(p.x) < room.half_d-.09 and absf(p.z) < room.half_w-.09:
				return true
	return false


# Trees keep their broad clearance; low grass can reach the asphalt shoulder.
static func blocks_vegetation(pos: Vector3, road_margin := 5.8) -> bool:
	if on_road(pos, road_margin):
		return true
	if pos.x >= -210.0 or pos.z >= -210.0:
		return false
	var p := Vector2(pos.x, pos.z)
	if p.distance_squared_to(SUMMIT_CENTER) <= PLATEAU_RADIUS * PLATEAU_RADIUS:
		return true
	var surface := _massif_surface(pos.x, pos.z)
	return surface.y > 59.0 or Vector2(surface.x, surface.z).length_squared() > 1.15 * 1.15


static func create(world: Node3D, server_only: bool = false) -> void:
	var root := Node3D.new()
	root.name = "HighMountainZone"
	world.add_child(root)
	world.set("_high_mountain_ready", true)

	if not server_only:
		Heritage.request("sierra")
	_build_mountain_terrain_mesh(world, root, server_only)
	if not server_only:
		await world.get_tree().process_frame
		_build_mountain_road_mesh(world, root)
		await world.get_tree().process_frame
		await _build_mountain_road_verges(world)
		await world.get_tree().process_frame
	world._alpine_forest.scatter_massif(world, root, server_only)
	if not server_only:
		await world.get_tree().process_frame
	_build_mountain_rock_outcrops(world, root, server_only)
	if not server_only:
		await world.get_tree().process_frame

	_build_summit_military_base(world, root, server_only)


static func _build_mountain_road_mesh(_world: Node3D, parent: Node3D) -> void:
	# Project the road coordinates onto the actual terrain grid. Sampling a
	# separate ribbon bridges dips and cuts across the diagonals at bends.
	var poly := get_road_polyline_3d()
	var step := GRID_STEP
	var origin := Vector2.ONE * MASSIF_MIN
	var reach := ASPHALT_HALF_W + CELL_DIAGONAL
	var coords := {}
	var length := 0.0
	for i in range(poly.size() - 1):
		var a := Vector2(poly[i].x, poly[i].z)
		var b := Vector2(poly[i+1].x, poly[i+1].z)
		var axis := a.direction_to(b)
		var span := a.distance_to(b)
		var bounds := Rect2(a - origin, b - a).abs().grow(reach)
		var first := Vector2i((bounds.position / step).ceil())
		var last := Vector2i((bounds.end / step).floor())
		for z in range(first.y, last.y + 1):
			for x in range(first.x, last.x + 1):
				var key := Vector2i(x, z)
				var offset := origin + Vector2(key) * step - a
				var along := offset.dot(axis)
				var lateral := offset - axis * clampf(along, 0, span)
				var d2 := lateral.length_squared()
				if d2 <= reach * reach and (not coords.has(key) or d2 < coords[key].z):
					coords[key] = Vector3(axis.cross(offset) / ASPHALT_HALF_W, length + along, d2)
		length += span

	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	var indices := {}
	for key: Vector2i in coords:
		var p := origin + Vector2(key) * step
		var y := DRY_HEIGHT
		if key.x >= 0 and key.y >= 0 and key.x <= MASSIF_STEPS and key.y <= MASSIF_STEPS:
			y = maxf(y, _heights[key.y * (MASSIF_STEPS + 1) + key.x])
		var uv: Vector3 = coords[key]
		st.set_color(Color.BLACK)
		st.set_uv(p * 0.5)
		st.set_uv2(Vector2(uv.x, uv.y))
		indices[key] = indices.size()
		st.add_vertex(Vector3(p.x, y + ROAD_SKIN, p.y))
	for key: Vector2i in indices:
		var right: int = indices.get(key + Vector2i.RIGHT, -1)
		var down: int = indices.get(key + Vector2i.DOWN, -1)
		if right < 0 or down < 0:
			continue
		var far_corner: int = indices.get(key + Vector2i.ONE, -1)
		if far_corner >= 0:
			for index in [indices[key], right, down, right, far_corner, down]:
				st.add_index(index)

	st.generate_normals()
	var road_mi := MeshInstance3D.new()
	road_mi.name = "HighMountainRoad"
	road_mi.mesh = st.commit()
	road_mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var asphalt_mat := MaterialFactory.road_surface()
	asphalt_mat.set_shader_parameter("paved_length", length)
	road_mi.material_override = asphalt_mat
	parent.add_child(road_mi)


static func _build_mountain_road_verges(world: Node3D) -> void:
	# Márgenes de hierba como en el resto de carreteras (mismo patrón que _create_road):
	# matojos densos pegados al asfalto que se abren hacia afuera perdiendo densidad.
	var poly := get_road_polyline_3d()
	if poly.size() < 2:
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ 0x52445747 # "RDWG" — stream propio, no altera el RNG del mundo
	var grass_base := Color(0.20, 0.34, 0.12)
	var color_var := Color(0.34, 0.46, 0.16)
	var grass_depth := 8.0
	var tuft_spacing := 0.28
	var slice_start := Time.get_ticks_usec()
	for i in range(poly.size() - 1):
		var a3: Vector3 = poly[i]
		var b3: Vector3 = poly[i + 1]
		var seg2 := Vector2(b3.x - a3.x, b3.z - a3.z)
		var seg_len := seg2.length()
		if seg_len <= 0.05:
			continue
		var dir2 := seg2 / seg_len
		var across := Vector2(-dir2.y, dir2.x)
		var num_tufts := maxi(1, int(seg_len / tuft_spacing))
		for side in [-1, 1]:
			for t_i in range(num_tufts):
				# Most segments have fewer than 30 stations. Budget the whole
				# verge, not one frame per side at the start of every segment.
				if Time.get_ticks_usec() - slice_start >= 10000:
					await world.get_tree().process_frame
					slice_start = Time.get_ticks_usec()
				var t_along := (float(t_i) + 0.5) * tuft_spacing + rng.randf_range(-0.12, 0.12)
				var along2 := dir2 * t_along
				for _j in range(5):
					var t: float = pow(rng.randf(), 1.5)
					var side_f := float(side)
					var edge_x := a3.x + along2.x + across.x * side_f * (ASPHALT_HALF_W - 0.1 + t * grass_depth)
					var edge_z := a3.z + along2.y + across.y * side_f * (ASPHALT_HALF_W - 0.1 + t * grass_depth)
					var gpos := Vector3(edge_x, 0.0, edge_z)
					if world._is_on_road(gpos) or world._is_near_river(gpos, 2.0):
						continue
					gpos.y = float(world._get_exact_ground_y(edge_x, edge_z)) + 0.02
					var density_fade := 1.0 - t
					var h := rng.randf_range(0.15, 0.35) * density_fade
					var r := rng.randf_range(0.18, 0.38)
					var c := grass_base.lerp(color_var, rng.randf()).darkened(rng.randf_range(0.0, 0.12))
					world._queue_grass_instance(gpos, h, r, c)


static func _build_mountain_terrain_mesh(_world: Node3D, parent: Node3D, server_only := false) -> void:
	var body := StaticBody3D.new()
	var collision := CollisionShape3D.new()
	collision.shape = _massif_shape()
	body.add_child(collision)
	if server_only:
		body.name = "MountainFlightCollision"
		body.collision_layer = Ridge.AIRCRAFT_LAYER
		body.collision_mask = 0
		parent.add_child(body)
		return

	var mi := MeshInstance3D.new()
	mi.name = "HighMountainMassif"
	mi.mesh = Sierra.mesh()
	mi.material_override = MaterialFactory.make_mountain_terrain_material()
	body.name = "HighMountainMassifCol"
	mi.add_child(body)
	parent.add_child(mi)


# GodotPhysics height-map sweeps visit every cell under the rotor for each
# hull shape, even 50 m above it. A triangle BVH also culls by altitude.
# Share exact RF samples and diagonals, not quantized render vertices.
static func _massif_shape() -> ConcavePolygonShape3D:
	if _massif_collision != null:
		return _massif_collision
	const SIDE := MASSIF_STEPS + 1
	var points := PackedVector3Array()
	points.resize(SIDE * SIDE)
	for z in SIDE:
		for x in SIDE:
			var i := z * SIDE + x
			points[i] = Vector3(MASSIF_MIN + x * GRID_STEP, _heights[i], MASSIF_MIN + z * GRID_STEP)
	var faces := PackedVector3Array()
	faces.resize(MASSIF_STEPS * MASSIF_STEPS * 6)
	for z in MASSIF_STEPS:
		for x in MASSIF_STEPS:
			var i := z * SIDE + x
			var j := (z * MASSIF_STEPS + x) * 6
			faces[j] = points[i]
			faces[j + 1] = points[i + 1]
			faces[j + 2] = points[i + SIDE]
			faces[j + 3] = points[i + 1]
			faces[j + 4] = points[i + SIDE + 1]
			faces[j + 5] = points[i + SIDE]
	_massif_collision = ConcavePolygonShape3D.new()
	_massif_collision.backface_collision = true
	_massif_collision.set_faces(faces)
	return _massif_collision


# Altura y gradiente del triángulo renderizado. En una arista escarpada la
# función continua puede quedar metros por encima del triángulo de la malla.
static func _massif_surface(x: float, z: float) -> Vector3:
	var step := GRID_STEP
	var u := (x - MASSIF_MIN) / step
	var v := (z - MASSIF_MIN) / step
	if u < 0 or v < 0 or u >= MASSIF_STEPS or v >= MASSIF_STEPS:
		return Vector3.ZERO
	var cols := MASSIF_STEPS + 1
	var i := floori(v) * cols + floori(u)
	u -= floorf(u)
	v -= floorf(v)
	var direction := 1
	if u + v > 1.0:
		i += cols + 1
		direction = -1
		u -= 1.0
		v -= 1.0
	var h := _heights[i]
	var dx := (_heights[i + direction] - h) * direction
	var dz := (_heights[i + direction * cols] - h) * direction
	return Vector3(dx / step, h + dx * u + dz * v, dz / step)


static func _seat_outcrop(bucket: Array, pos: Vector3, surface: Vector3, mesh_radius: float,
		radius: float, rng: RandomNumberGenerator) -> bool:
	# Los GLB miden entre 2 y 10 m de ancho. Elegir el tamaño final en metros
	# evita escalar bloques ya grandes hasta que sobresalgan de la montaña.
	if on_road(pos, radius + 1.5) or _inside_military_base_compound(Vector2(pos.x, pos.z), radius):
		return false
	var slope := Vector2(surface.x, surface.z).length()
	var azimuth := atan2(surface.x, surface.z) + rng.randf_range(-0.45, 0.45)
	var basis := Basis(Vector3.UP, azimuth) * Basis(Vector3.RIGHT, -minf(atan(slope), 1.1))
	var size := radius / mesh_radius
	var height := size * rng.randf_range(0.74, 1.0)
	pos.y = surface.y - height * 0.27
	bucket.append(Transform3D(basis.scaled_local(Vector3(size, height, size)), pos))
	return true


static func build_foothill_outcrops(world: Node3D, sites: Array[Dictionary], server_only: bool) -> void:
	if sites.is_empty():
		return
	var parent := Node3D.new()
	parent.name = "FoothillOutcrops"
	world.add_child(parent)
	var buckets := []
	for i in _collision.radii.size():
		buckets.append([])
	var rng := RandomNumberGenerator.new()
	for site in sites:
		var p: Vector3 = site.pos
		p.y = world._get_ground_height(p)
		var dx: float = world._get_ground_height(p + Vector3.RIGHT) - world._get_ground_height(p - Vector3.RIGHT)
		var dz: float = world._get_ground_height(p + Vector3.BACK) - world._get_ground_height(p - Vector3.BACK)
		# Taper the blocks at the forest floor and keep the surveyed roots.
		var radius := minf(site.radius, .35 + .23 * p.y)
		while radius > .4 and world._alpine_forest.crowded(world, p, radius + .35):
			radius *= .75
		rng.seed = site.get("id", hash(Vector2(p.x, p.z)))
		var variant := rng.randi_range(0, 2) if radius > 1.4 else rng.randi_range(3, 5)
		var surface := Vector3(dx * .5, p.y, dz * .5)
		if not _seat_outcrop(buckets[variant], p, surface, _collision.radii[variant], radius, rng):
			continue
		site.pos = p
		site.radius = radius
		world._register_wildlife_blocker(p, radius)
	_install_outcrops(world, parent, buckets, server_only, true)


static func _spring_outcrops(buckets: Array) -> void:
	# The back of the spring cap rises two metres per metre upstream.
	# Follow the contour instead of projecting a ring up the cliff face.
	var head: Vector2 = preload("res://scripts/RiverCourse.gd").HEADWATER[0]
	var face := _massif_surface(head.x, head.y)
	var outward := Vector2(-face.x, -face.z).normalized()
	var contour := Vector2(outward.y, -outward.x)
	# Variant, metres across and down the bank, scale, yaw and lean.
	for spec in [[0,-3.35,.18,.54,.29,.22], [1,3.45,.38,.64,-.34,.35],
			[2,-.82,-.45,.47,-.16,.49], [0,4.7,-.7,.43,.18,.65],
			[3,-2.34,1.3,.82,.68,.05], [5,2.52,1.75,.92,-.57,.18],
			[4,-3.44,2.0,.74,.07,.06]]:
		var p := head + contour * float(spec[1]) + outward * float(spec[2])
		var scale_factor: float = spec[3]
		var y := _massif_surface(p.x, p.y).y - .26 * scale_factor
		var basis := Basis(Vector3.UP, atan2(outward.x, outward.y) + spec[4]) * Basis(Vector3.RIGHT, spec[5])
		buckets[spec[0]].append(Transform3D(basis.scaled(Vector3.ONE * scale_factor), Vector3(p.x,y,p.y)))


static func _build_mountain_rock_outcrops(world: Node3D, parent: Node3D, server_only := false) -> void:
	var mesh_rads := _collision.radii
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ 0x4D524F4B # "MROK" — stream aislado
	var buckets: Array = []
	for _i in mesh_rads.size():
		buckets.append([])

	# 1) Escarpes y peñascos flanqueando el talud de la carretera serpenteante (fuera de la calzada)
	var poly := get_road_polyline_3d()
	for i in range(6, poly.size() - 2, 3):
		var cur3: Vector3 = poly[i]
		if cur3.y < 3.5 or cur3.y > 54.0:
			continue
		var next3: Vector3 = poly[i + 1]
		var dir2 := Vector2(next3.x - cur3.x, next3.z - cur3.z).normalized()
		var across := Vector2(-dir2.y, dir2.x)
		for side in [-1.0, 1.0]:
			var side_f: float = float(side)
			if rng.randf() < 0.42:
				continue
			var off_d := ASPHALT_HALF_W + rng.randf_range(3.0, 10.5)
			var rx: float = cur3.x + across.x * side_f * off_d + rng.randf_range(-1.2, 1.2)
			var rz: float = cur3.z + across.y * side_f * off_d + rng.randf_range(-1.2, 1.2)
			var rpos := Vector3(rx, 0.0, rz)
			if _inside_military_base_compound(Vector2(rx, rz), 4.0):
				continue
			var surface := _massif_surface(rx, rz)
			if surface.y < 2.0:
				continue
			# Solo colocar afloramientos grandes en el lado interior (más alto que la calzada) o rocas medianas en el borde
			var is_uphill := surface.y >= cur3.y - 0.15
			var m_idx := rng.randi_range(0, 2 if is_uphill else mesh_rads.size() - 1)
			var radius := rng.randf_range(2.4, 5.2) if is_uphill else rng.randf_range(1.0, 2.8)
			_seat_outcrop(buckets[m_idx], rpos, surface, mesh_rads[m_idx], radius, rng)

	# 2) Riscos alpinos, contrafuertes de granito y bloques en las laderas y cumbres de los picos
	for _k in range(140):
		var ang := rng.randf_range(0.0, TAU)
		var rad := rng.randf_range(40.0, 138.0)
		var px := SUMMIT_CENTER.x + cos(ang) * rad
		var pz := SUMMIT_CENTER.y + sin(ang) * rad
		if px < -502.0 or pz < -502.0 or px > -220.0 or pz > -220.0:
			continue
		var cpos := Vector3(px, 0.0, pz)
		if on_road(cpos, 4.5) or _inside_military_base_compound(Vector2(px, pz), 5.0):
			continue
		var surface := _massif_surface(px, pz)
		var gy := surface.y
		if gy < 8.0:
			continue
		# Medir pendiente local para concentrar afloramientos en laderas empinadas y cumbres (> 52 m)
		var slope := Vector2(surface.x, surface.z).length()
		if slope < 0.34 and gy < 52.0:
			continue
		var is_crag := slope > 0.55 or gy > 55.0
		var m_idx := rng.randi_range(0, 2 if is_crag else mesh_rads.size() - 1)
		var radius := rng.randf_range(3.0, 7.6) if is_crag else rng.randf_range(1.2, 3.6)
		_seat_outcrop(buckets[m_idx], cpos, surface, mesh_rads[m_idx], radius, rng)

	_spring_outcrops(buckets)
	_install_outcrops(world, parent, buckets, server_only)


static func _install_outcrops(world: Node3D, parent: Node3D, buckets: Array, server_only: bool, dispersed := false) -> void:
	for b_i in buckets.size():
		var xforms: Array = buckets[b_i]
		if xforms.is_empty():
			continue
		_add_outcrop_collision(parent, _collision.rock_faces[b_i], xforms, b_i, Ridge.AIRCRAFT_LAYER if server_only else 1)
		if server_only:
			continue
		var rock := Sierra.rock_mesh(b_i).duplicate() as ArrayMesh
		if world.get("_cover_ground") != null:
			var bounds := rock.get_aabb()
			for xf: Transform3D in xforms:
				world._cover_ground.outcrop(xf * bounds)
		for surface in rock.get_surface_count():
			rock.surface_set_material(surface, MaterialFactory.make_mountain_terrain_material(true))
		if dispersed:
			# A single MultiMesh spanning the mainland would never be culled.
			for xf: Transform3D in xforms:
				var stone := MeshInstance3D.new()
				stone.mesh = rock
				stone.transform = xf
				stone.visibility_range_end = 240.0
				parent.add_child(stone)
			continue
		var mm := MultiMesh.new()
		mm.transform_format = MultiMesh.TRANSFORM_3D
		mm.mesh = rock
		mm.instance_count = xforms.size()
		for j in range(xforms.size()):
			mm.set_instance_transform(j, xforms[j])
		var mmi := MultiMeshInstance3D.new()
		mmi.name = "MountainRockOutcropsMM_%d" % b_i
		mmi.multimesh = mm
		mmi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_ON
		parent.add_child(mmi)


static func _add_outcrop_collision(parent: Node3D, source: PackedVector3Array, transforms: Array, variant: int, layer: int) -> void:
	# MultiMesh is visual only. Bake the same transformed triangles into one
	# static BVH per variant; no approximate boxes or non-uniform body scaling.
	var faces := PackedVector3Array()
	for placement: Transform3D in transforms:
		faces.append_array(placement * source)
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(faces)
	var body := StaticBody3D.new()
	body.name = "MountainRockCollision_%d" % variant
	# A placement ray must see only these shared triangles, not roofs,
	# trees or props which may still be streaming in on the client.
	body.collision_layer = layer | OUTCROP_LAYER
	body.collision_mask = 0
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
	parent.add_child(body)


static func spawn_summit_base_loot(world: Node3D, tmpl: Dictionary) -> void:
	# Loot militar de la cima: tiendas de la base, pie de la torre, plataforma de la
	# torre de vigilancia y nido de francotirador del piso superior de la Green Mountain.
	# Se llama desde _create_house_loot (cliente/host); IDs fijos, sin consumir RNG.
	var yaw_rad := deg_to_rad(BASE_YAW_DEG)
	var base_origin := Vector3(SUMMIT_CENTER.x, SUMMIT_HEIGHT, SUMMIT_CENTER.y)
	var floor_y := SUMMIT_HEIGHT + 0.06

	var tent_a := base_origin + TENT_A_OFFSET.rotated(Vector3.UP, yaw_rad)
	var tent_a_yaw := deg_to_rad(BASE_YAW_DEG + 90.0)
	var tent_b := base_origin + TENT_B_OFFSET.rotated(Vector3.UP, yaw_rad)
	var tent_b_yaw := deg_to_rad(BASE_YAW_DEG - 90.0)
	var ct := base_origin + COMMS_TOWER_OFFSET.rotated(Vector3.UP, yaw_rad)
	var wt := base_origin + WATCH_TOWER_OFFSET.rotated(Vector3.UP, yaw_rad)

	var put := func(id: String, key: String, pos: Vector3, fy: float) -> void:
		var d: Dictionary = (tmpl[key] as Dictionary).duplicate()
		d["id"] = id
		# pos.y debe ser la cota absoluta del suelo: la acción y _dropped_items
		# registran esta posición para alcance/interacción, no el nodo visual.
		pos.y = fy
		d["pos"] = pos
		d["floor_y"] = fy
		world._create_pickup_item(d)

	# Tienda A (mirando al Noreste): francotirador + casco + pantalones + comida
	var ta_spots := [
		["summit_tentA_loot_rifle", "rifle", Vector3(1.1, 0.0, -2.0)],
		["summit_tentA_loot_mag", "mag", Vector3(0.5, 0.0, -2.4)],
		["summit_tentA_loot_helmet", "helmet", Vector3(-1.6, 0.0, 1.6)],
		["summit_tentA_loot_pants", "pants", Vector3(1.5, 0.0, 1.4)],
		["summit_tentA_loot_food", "food", Vector3(-0.9, 0.0, 0.4)],
	]
	for s in ta_spots:
		put.call(s[0], s[1], tent_a + (s[2] as Vector3).rotated(Vector3.UP, tent_a_yaw), floor_y)

	# Tienda B (mirando al Suroeste): M4 + 2 cargadores + chaleco + mochila + comida
	var tb_spots := [
		["summit_tentB_loot_m4", "m4", Vector3(1.2, 0.0, -2.2)],
		["summit_tentB_loot_m4mag_0", "m4_mag", Vector3(0.4, 0.0, -2.5)],
		["summit_tentB_loot_m4mag_1", "m4_mag", Vector3(1.0, 0.0, -2.5)],
		["summit_tentB_loot_vest", "vest", Vector3(1.6, 0.0, -1.4)],
		["summit_tentB_loot_pack", "backpack", Vector3(1.8, 0.0, 1.8)],
		["summit_tentB_loot_food", "food", Vector3(-1.2, 0.0, 0.8)],
	]
	for s in tb_spots:
		put.call(s[0], s[1], tent_b + (s[2] as Vector3).rotated(Vector3.UP, tent_b_yaw), floor_y)

	# Pie de la torre junto a la puerta del búnker de entrada (local -X, +Z del fuste)
	var tower_local := func(p: Vector3) -> Vector3:
		return ct + p.rotated(Vector3.UP, yaw_rad)
	var foot_spots := [
		["summit_towerfoot_m4", "m4", Vector3(-7.1, 0.0, 3.4)],
		# Fuera del margen del lateral del bunker: pegado a la pared el
		# radio del actor impedia acercarse lo suficiente para recogerlo.
		["summit_towerfoot_m4mag", "m4_mag", Vector3(-7.4, 0.0, 2.6)],
		["summit_towerfoot_jacket", "jacket", Vector3(-6.9, 0.0, 4.3)],
	]
	for s in foot_spots:
		put.call(s[0], s[1], tower_local.call(s[2]), floor_y)
	for room: Dictionary in TOWER_ROOMS:
		if tmpl.has(room.item):
			var desk := Transform3D(Basis(Vector3.UP,yaw_rad+room.yaw),tower_local.call(room.pos))
			Sites.stock(world,tmpl,room.stock,room.item,desk*room.surface,desk*Vector3(0,0,.39))

	# Plataforma de la torre de vigilancia de la base (~9.4 m sobre la meseta)
	var wt_top_y := 64.45
	var wt_spots := [
		["summit_watchtower_vest", "vest", Vector3(0.9, 0.0, 0.6)],
		["summit_watchtower_food", "food", Vector3(-1.2, 0.0, -0.8)],
	]
	for s in wt_spots:
		put.call(s[0], s[1], wt + (s[2] as Vector3).rotated(Vector3.UP, yaw_rad), wt_top_y)
	if tmpl.has("headlamp"):
		put.call("summit_tentA_loot_headlamp", "headlamp", tent_a + Vector3(-1.0, 0.0, 1.9).rotated(Vector3.UP, tent_a_yaw), floor_y)
		put.call("summit_watchtower_headlamp", "headlamp", wt + Vector3(0.2, 0.0, -0.7).rotated(Vector3.UP, yaw_rad), wt_top_y)

	# Nido de francotirador del piso superior (cubierta 6, +52 m local): rifle + 2 cargadores,
	# en el lado opuesto a la escotilla de la escalera (hatch a 20° -> loot a ~200°)
	var nest_y := SUMMIT_HEIGHT + 52.06
	var nest_ang := deg_to_rad(200.0)
	var nest_center := Vector3(sin(nest_ang) * 2.45, 0.0, cos(nest_ang) * 2.45)
	var nest_spots := [
		["summit_tower_nest_rifle", "rifle", nest_center],
		["summit_tower_nest_mag_0", "mag", nest_center + Vector3(0.55, 0.0, 0.15)],
		["summit_tower_nest_mag_1", "mag", nest_center + Vector3(0.15, 0.0, 0.55)],
	]
	for s in nest_spots:
		put.call(s[0], s[1], tower_local.call(s[2]), nest_y)


static func _build_summit_military_base(world: Node3D, parent: Node3D, server_only: bool) -> void:
	var base_origin := BASE_ORIGIN
	var yaw_rad := deg_to_rad(BASE_YAW_DEG)

	# 1) Perímetro de hormigón con puerta hacia la rampa Sureste (+Z local)
	var wall_step := Camp.PITCH
	var wall_len := 4.05
	var wall_h := 1.90
	var wall_thick := 1.42
	var x_min := BASE_BOUNDS.position.x
	var x_max := BASE_BOUNDS.end.x
	var z_min := BASE_BOUNDS.position.y
	var z_max := BASE_BOUNDS.end.y
	var gate_half := 4.2
	var seg_idx := 0
	var camp: Camp
	if not server_only:
		var entry := (get_road_polyline_3d()[-1] - base_origin).rotated(Vector3.UP, -yaw_rad)
		camp = Camp.new("summit", base_origin, BASE_YAW_DEG, BASE_BOUNDS,
			Vector2(entry.x,entry.z), Vector2(0,-3.7))
		camp.reserve(Vector2(WATCH_TOWER_OFFSET.x, WATCH_TOWER_OFFSET.z), Vector2(4.2,4.2))
		camp.reserve(Vector2(COMMS_TOWER_OFFSET.x, COMMS_TOWER_OFFSET.z), Vector2(8.6,7.1))
		camp.path(Vector2(0,12), Vector2(10,11))
		camp.path(Vector2(0,-2), Vector2(-7.5,-6.8))
		var pad := Vector2(HELIPAD_OFFSET.x, HELIPAD_OFFSET.z)
		camp.reserve(pad, Vector2(9, 8))
		camp.path(Vector2(-7.5, -6.8), pad + Vector2(0, 2.12))
		Camp.add_helipad(world, "SummitHelipad", helipad_position(), HELIPAD_YAW)

	for side_i in range(2):
		var z_local: float = z_min if side_i == 0 else z_max
		var is_front := (side_i == 1)
		for bi in roundi(BASE_BOUNDS.size.x / wall_step):
			var x_cur := x_min + (float(bi) + 0.5) * wall_step
			if is_front and absf(x_cur) < gate_half:
				continue
			var wpos := base_origin + Vector3(x_cur, 0.0, z_local).rotated(Vector3.UP, yaw_rad)
			wpos.y = SUMMIT_HEIGHT
			if camp != null:
				var gate := -signi(roundi(x_cur)) if is_front and absf(x_cur) - wall_step < gate_half else 0
				camp.wall(wpos, BASE_YAW_DEG, gate)
			world._create_invisible_collision_box_rotated(
				"SummitBaseWallCol_%d" % seg_idx,
				wpos,
				Vector3(wall_len, wall_h, wall_thick),
				BASE_YAW_DEG
			)
			world._register_wildlife_blocker(wpos, 2.1)
			seg_idx += 1

	for side_x_i in range(2):
		var side_x: float = x_min if side_x_i == 0 else x_max
		var wall_yaw := BASE_YAW_DEG + 90.0
		for z_i in range(roundi(BASE_BOUNDS.size.y / wall_step) - 1):
			var z_cur := z_min + (float(z_i) + 1.0) * wall_step
			var wpos := base_origin + Vector3(side_x, 0.0, z_cur).rotated(Vector3.UP, yaw_rad)
			wpos.y = SUMMIT_HEIGHT
			if camp != null:
				camp.wall(wpos, wall_yaw, 0)
			world._create_invisible_collision_box_rotated(
				"SummitBaseWallCol_%d" % seg_idx,
				wpos,
				Vector3(wall_len, wall_h, wall_thick),
				wall_yaw
			)
			world._register_wildlife_blocker(wpos, 2.1)
			seg_idx += 1

	# 2) Torre de vigilancia militar actual en la esquina delantera junto a la entrada
	var wt_world := base_origin + WATCH_TOWER_OFFSET.rotated(Vector3.UP, yaw_rad)
	var wt_scale := Vector3(0.85, 0.85, 0.85)
	var wt_pos := Vector3(wt_world.x, SUMMIT_HEIGHT - 1.145 * wt_scale.y, wt_world.z)
	var watch_start := world.get_child_count()
	if not server_only:
		world._try_instance_external_scene(
			["res://assets/models/props/military_watch_tower.glb"],
			"SummitMilitaryWatchTower",
			wt_pos,
			wt_scale,
			Vector3(0.0, BASE_YAW_DEG, 0.0),
			false,
			0.0
		)
		if world._try_instance_external_scene(
			["res://assets/models/props/watchtower_camo_net.glb"],
			"SummitMilitaryWatchTowerCamoNet",
			wt_pos,
			wt_scale,
			Vector3(0.0, BASE_YAW_DEG, 0.0),
			false,
			0.0
		):
			world._apply_camo_net_material(world.get_node_or_null("SummitMilitaryWatchTowerCamoNet"))
	var watch_index: int = world._register_wildlife_blocker(wt_world, 4.0)
	_build_summit_watchtower_collision(world, wt_pos, wt_scale, BASE_YAW_DEG)
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.building("summit_watch",Transform3D(Basis(Vector3.UP,yaw_rad),wt_world),
			Vector3(7,13,7),5,"Olmo",world.war_damage.parts_since(world,watch_start),[watch_index])

	# 3) Tiendas militares en la explanada
	for t_i in range(2):
		var t_off: Vector3 = TENT_A_OFFSET if t_i == 0 else TENT_B_OFFSET
		var t_yaw: float = BASE_YAW_DEG + (90.0 if t_i == 0 else -90.0)
		var t_pos := base_origin + t_off.rotated(Vector3.UP, yaw_rad)
		t_pos.y = SUMMIT_HEIGHT
		var t_name := "SummitMilitaryTent_%d" % t_i
		if server_only:
			world._create_tent_shell_colliders(t_pos, t_yaw, t_name + "_Col", t_name + "_RoofCol")
		else:
			world._try_instance_external_scene(
				["res://assets/models/props/tent/tent_military.glb"],
				t_name,
				t_pos,
				Vector3.ONE * 1.5,
				Vector3(0.0, t_yaw, 0.0)
			)
			var t_node := world.get_node_or_null(t_name) as Node3D
			if t_node != null:
				camp.tent(t_node.position, t_yaw)
				world._build_military_tent_collision(t_node, t_name + "_Col", t_name + "_RoofCol")
				if world.has_method("_add_tent_interior_light"):
					world._add_tent_interior_light(t_node, t_name + "_Light")
		var t_blk: int = world._register_wildlife_blocker(t_pos, 4.5)
		world.wildlife_blockers[t_blk]["tent_open"] = true

	# 4) Torre de Comunicaciones estilo DayZ Green Mountain (68 m de altura + 6 pisos + escaleras de mano)
	var ct_pos := base_origin + COMMS_TOWER_OFFSET.rotated(Vector3.UP, yaw_rad)
	ct_pos.y = SUMMIT_HEIGHT
	_spawn_green_mountain_comms_tower(world, parent, ct_pos, BASE_YAW_DEG, server_only)
	if camp != null:
		camp.build(world, PLATEAU_RADIUS)


static func _spawn_green_mountain_comms_tower(world: Node3D, parent: Node3D, tower_pos: Vector3, yaw_deg: float, server_only: bool) -> void:
	var first := parent.get_child_count()
	var inst: Node3D
	if server_only:
		inst = Node3D.new()
	else:
		inst = (load(Sierra.TOWER_PATH) as PackedScene).instantiate()
		for mi: MeshInstance3D in inst.find_children("*", "MeshInstance3D", true, false):
			if mi.name.begins_with("Detail_"):
				mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			if mi.name.begins_with("Collision_"):
				mi.hide()
	inst.name = "GreenMountainCommsTower"
	inst.position = tower_pos
	inst.rotation_degrees = Vector3(0.0, yaw_deg, 0.0)
	var body := StaticBody3D.new()
	body.collision_layer = 1 | 4
	var shape := CollisionShape3D.new()
	shape.shape = _collision.tower
	body.add_child(shape)
	inst.add_child(body)
	parent.add_child(inst)

	# Registrar los 6 tramos de escalera de mano (ladder_volume) en coordenadas globales
	var yaw_rad := deg_to_rad(yaw_deg)
	for entry in LADDER_FLIGHTS_META:
		var f_idx: int = int(entry[0])
		var y0_local: float = float(entry[1])
		var y1_local: float = float(entry[2])
		var ang_deg: float = float(entry[3])
		var r_shaft: float = float(entry[4])
		var r_top_walk: float = float(entry[5])
		var r_bot_walk: float = float(entry[6])
		var top_deg_off: float = float(entry[7])
		var bot_deg_off: float = float(entry[8])
		var r_climb: float = r_shaft + 0.54
		var ang_local := deg_to_rad(ang_deg)
		var local_offset := Vector3(sin(ang_local) * r_climb, 0.0, cos(ang_local) * r_climb)
		var world_offset := local_offset.rotated(Vector3.UP, yaw_rad)
		var local_inward := Vector3(-sin(ang_local), 0.0, -cos(ang_local)).rotated(Vector3.UP, yaw_rad)
		var top_ang := deg_to_rad(ang_deg + top_deg_off)
		var top_local := Vector3(sin(top_ang) * r_top_walk, 0.0, cos(top_ang) * r_top_walk).rotated(Vector3.UP, yaw_rad)
		var bot_ang := deg_to_rad(ang_deg + bot_deg_off)
		var bot_local := Vector3(sin(bot_ang) * r_bot_walk, 0.0, cos(bot_ang) * r_bot_walk).rotated(Vector3.UP, yaw_rad)

		var lnode := Node3D.new()
		lnode.name = "CommsTowerLadderVolume_%d" % f_idx
		lnode.position = tower_pos + Vector3(world_offset.x, 0.5 * (y0_local + y1_local), world_offset.z)
		lnode.set_meta("ladder_bottom_y", tower_pos.y + y0_local)
		lnode.set_meta("ladder_top_y", tower_pos.y + y1_local)
		lnode.set_meta("ladder_center_xz", Vector2(tower_pos.x + world_offset.x, tower_pos.z + world_offset.z))
		lnode.set_meta("ladder_inward_dir", Vector2(local_inward.x, local_inward.z).normalized())
		lnode.set_meta("ladder_top_exit_xz", Vector2(tower_pos.x + top_local.x, tower_pos.z + top_local.z))
		lnode.set_meta("ladder_bottom_exit_xz", Vector2(tower_pos.x + bot_local.x, tower_pos.z + bot_local.z))
		lnode.add_to_group("ladder_volume")
		parent.add_child(lnode)

	# A single radius over the whole plinth also barred both open entrances.
	# Keep the full wildlife exclusion, but give walkers just the shaft and walls.
	var index: int = world._register_wildlife_blocker(tower_pos,7.8)
	world.wildlife_blockers[index].tent_open = true
	world._register_wildlife_blocker(tower_pos,3.45)
	for i in 24:
		var point := Vector3(0,0,4.63).rotated(Vector3.UP,i*TAU/24)
		var room: Dictionary = TOWER_ROOMS[0 if point.x < 0 else 1]
		if absf(point.z-room.pos.z) < room.half_w+.45:
			continue
		world._register_wildlife_blocker(inst.to_global(point),.83)
	for spec: Dictionary in TOWER_ROOMS:
		var room := Heritage.add_fittings(inst,"sierra",spec.id)
		room.transform = Transform3D(Basis(Vector3.UP,spec.yaw),spec.pos)
		var portal := spec.duplicate()
		portal.pos = room.global_position
		portal.yaw = yaw_rad+spec.yaw
		world._hut_portals.append(portal)
		if not server_only:
			Heritage.place(room,"sierra",spec.id,Vector3.ZERO,205)
		WindowGlass.install(world,room,spec.id,spec.id,room.get_node_or_null(spec.id))
	if is_instance_valid(world.get("war_damage")):
		world.war_damage.building("summit_comms",inst.global_transform,Vector3(15.4,68,15.4),10,"Horno",
			world.war_damage.parts_since(parent,first),range(index,world.wildlife_blockers.size()))


static func _build_summit_watchtower_collision(world: Node3D, tower_pos: Vector3, tower_scale: Vector3, yaw_deg: float) -> void:
	# Reutiliza la misma geometría de colisión de _build_military_watchtower_collision
	# orientada con yaw_deg para la torre de vigilancia de la cima.
	var rig := Node3D.new()
	rig.name = "SummitMilitaryWatchTowerCollision"
	rig.position = tower_pos
	rig.rotation_degrees.y = yaw_deg
	rig.scale = tower_scale
	world.add_child(rig)
	var stairs := StaticBody3D.new()
	stairs.name = "Stairs"
	stairs.collision_layer = 1
	stairs.collision_mask = 3
	stairs.add_to_group("stair_surface")
	rig.add_child(stairs)
	var solid := StaticBody3D.new()
	solid.name = "Solid"
	solid.collision_layer = 1
	solid.collision_mask = 3
	rig.add_child(solid)
	world._watchtower_ramp(stairs, Vector3(-0.30, 1.12, -2.50), Vector3(-1.90, 2.01, -2.50), 1.24)
	world._watchtower_ramp(stairs, Vector3(-2.50, 2.01, -1.90), Vector3(-2.50, 4.25, 1.90), 1.24)
	world._watchtower_ramp(stairs, Vector3(-1.90, 4.25, 2.50), Vector3(1.90, 6.49, 2.50), 1.24)
	world._watchtower_ramp(stairs, Vector3(2.50, 6.49, 1.90), Vector3(2.50, 8.73, -1.68), 1.24)
	world._watchtower_ramp(stairs, Vector3(1.90, 8.73, -2.50), Vector3(-1.92, 10.99, -2.50), 1.24)
	world._watchtower_box(solid, Vector3(-2.50, 1.93, -2.50), Vector3(1.24, 0.16, 1.24))
	world._watchtower_box(solid, Vector3(-2.50, 4.17, 2.50), Vector3(1.24, 0.16, 1.24))
	world._watchtower_box(solid, Vector3(2.50, 6.41, 2.50), Vector3(1.24, 0.16, 1.24))
	world._watchtower_box(solid, Vector3(2.50, 8.65, -2.38), Vector3(1.24, 0.16, 1.48))
	world._watchtower_box(solid, Vector3(-0.62, 10.93, 0.64), Vector3(5.08, 0.12, 4.96))
	world._watchtower_box(solid, Vector3(2.52, 10.93, 0.84), Vector3(1.24, 0.12, 4.56))
	world._watchtower_box(solid, Vector3(-2.53, 10.93, -2.48), Vector3(1.22, 0.12, 1.28))
	for sx in [-1.0, 1.0]:
		for sz in [-1.0, 1.0]:
			world._watchtower_box(solid, Vector3(2.95 * sx, 1.48, 2.95 * sz), Vector3(0.32, 0.72, 0.32))
	world._watchtower_box(solid, Vector3(0.0, 8.50, -1.84), Vector3(3.76, 13.20, 0.08))
	world._watchtower_box(solid, Vector3(-1.84, 6.40, 0.0), Vector3(0.08, 9.00, 3.76))
	world._watchtower_box(solid, Vector3(0.0, 8.50, 1.84), Vector3(3.76, 13.20, 0.08))
	world._watchtower_box(solid, Vector3(1.84, 8.50, 0.0), Vector3(0.08, 13.20, 3.76))
	world._watchtower_box(solid, Vector3(-1.75, 2.00, -3.16), Vector3(2.90, 1.80, 0.08))
	world._watchtower_box(solid, Vector3(-3.16, 6.50, 0.0), Vector3(0.08, 11.20, 6.40))
	world._watchtower_box(solid, Vector3(0.0, 8.00, 3.16), Vector3(6.40, 8.20, 0.08))
	world._watchtower_box(solid, Vector3(3.16, 9.20, 0.0), Vector3(0.08, 6.80, 6.40))
	world._watchtower_box(solid, Vector3(0.0, 10.60, -3.16), Vector3(6.40, 4.00, 0.08))
	world._watchtower_box(solid, Vector3(2.52, 11.65, -1.42), Vector3(1.24, 1.30, 0.08))
	world._watchtower_box(solid, Vector3(-1.84, 13.05, -1.25), Vector3(0.08, 4.10, 1.26))
	world._watchtower_box(solid, Vector3(-1.84, 13.05, 1.25), Vector3(0.08, 4.10, 1.26))
	world._watchtower_box(solid, Vector3(-1.84, 14.68, 0.0), Vector3(0.08, 0.84, 1.24))
	world._watchtower_box(solid, Vector3(0.0, 15.05, 0.0), Vector3(3.76, 0.16, 3.76))
