extends Node3D
class_name BirdController

const FLIGHT_HEIGHT_MIN := 40.0
const FLIGHT_HEIGHT_MAX := 70.0
const AI_LOD_CULL := 500.0
const Coast = preload("res://scripts/EastCoast.gd")
const North = preload("res://scripts/NorthTerrain.gd")
const South = preload("res://scripts/SouthTerrain.gd")
# Los pajaros vuelan por todo el mapa. El paseo erratico se queda sobre tierra
# y las islas cercanas; solo el destino insular y el limite duro llegan hasta
# el extremo del mar abierto (Coast.BOUNDS), para alcanzar la isla del faro.
const RANGE_X_MIN := -440.0
const RANGE_X_MAX := 1000.0
const ISLAND_X_MAX := Coast.BOUNDS.position.x + Coast.BOUNDS.size.x - 50.0
const BOUND_X_MIN := -480.0
const BOUND_X_MAX := Coast.BOUNDS.position.x + Coast.BOUNDS.size.x - 5.0
const WEST_RANGE := Vector2(GameConst.MOUNTAIN_WEST+80, GameConst.WEST_SEAM-80)
const NORTH_X_RANGE := Vector2(GameConst.NORTH_WEST+48.0, GameConst.NORTH_EAST-48.0)
const NORTH_Z_RANGE := Vector2(GameConst.NORTH_FAR+48.0, GameConst.MOUNTAIN_NORTH-18.0)
const MARSH_X := Vector2(South.WETLAND.position.x,South.WETLAND.end.x)
const MARSH_Z := Vector2(South.WETLAND.position.y,South.WETLAND.end.y)

# Boids parameters
const BOIDS_SEPARATION_RADIUS := 6.0
const BOIDS_ALIGNMENT_RADIUS := 15.0
const BOIDS_COHESION_RADIUS := 20.0
const BOIDS_SEPARATION_WEIGHT := 3.0
const BOIDS_ALIGNMENT_WEIGHT := 1.5
const BOIDS_COHESION_WEIGHT := 1.0
const BOIDS_PATH_WEIGHT := 1.2
const BOIDS_NEIGHBOR_UPDATE_INTERVAL := 0.3
const BOIDS_MAX_SPEED := 8.0
const BOIDS_MIN_SPEED := 3.0
const BOIDS_MAX_FORCE := 4.0

var animal_type := "bird"
var patrol_points: Array = []
var _flock_bounds := Vector2(BOUND_X_MIN,BOUND_X_MAX)
var _flock_z_bounds := Vector2(-GameConst.WORLD_LIMIT,GameConst.WORLD_LIMIT_Z)
var target_index := 0
var move_speed := 5.0
var _wing_phase := 0.0
var _wing_speed := 12.0
var _left_wing: MeshInstance3D = null
var _right_wing: MeshInstance3D = null
var _body_mesh: MeshInstance3D = null
var _bird_root: Node3D = null
var _player: Node3D = null
var _resolve_player_timer := 0.0
var _ai_lod_timer := 0.0
var _target_height := 25.0
var _idle_timer := 0.0
var _idle_cooldown := 8.0
var _is_perched := false
var _perch_timer := 0.0
var _perch_object: Node3D = null
var _is_dead := false
var _gutted := false
var _butchering := false
var _landed := false
var is_puppet := false
var _network_motion = preload("res://scripts/AnimalNetworkMotion.gd").new()
var health := 25.0
var current_anim_keyword := "fly"
var _flee_timer := 0.0
var _flee_origin := Vector3.ZERO
var _corpse_age := 0.0
var _flies_attached := false
var _use_external_model := false

# Drinking states
enum DrinkState { FLYING, DESCENDING, DRINKING, ASCENDING, FISHING }
var _drink_state := DrinkState.FLYING
var _drink_cooldown := 60.0
var _drink_target := Vector3.ZERO
var _drink_timer := 0.0
var _saved_height := 50.0
var _drink_approach_pos := Vector3.ZERO
var _drink_approach_dir := Vector3.ZERO
var _is_fishing := false
var _has_fish := false
var _fish_mesh: MeshInstance3D = null
var _fish_eat_timer := 0.0
var _animation_player: AnimationPlayer = null
static var _scene_cache: Dictionary = {}
static var _audio_cache: Dictionary = {}

# Boids state
var flock_id := 0
var _flock_neighbors: Array = []
var _neighbor_update_timer := 0.0
var _velocity := Vector3.ZERO
var _route_generation := 0

const BIRD_MODEL_PATH := "res://assets/external/bird/simple_bird.glb"
const BIRD_TARGET_HEIGHT := 0.6

func _ready() -> void:
	add_to_group("birds")
	add_to_group("wildlife")
	_build_bird()
	_build_hitbox()

func _build_bird() -> void:
	# Dedicated server: skip model loading — only AI state and position matter
	var net_node := get_node_or_null("/root/NetworkManager")
	if net_node != null and net_node.is_dedicated_server:
		return
	if _try_load_external_model():
		_use_external_model = true
		_set_visibility_range(_bird_root, 600.0)
		_apply_visible_material_override(_bird_root)
		return
	_build_primitive_bird()
	_set_visibility_range(_bird_root, 600.0)

func _try_load_external_model() -> bool:
	var node := _load_external_node3d(BIRD_MODEL_PATH)
	if node == null:
		return false
	node.name = "ExternalBirdModel"
	node.rotation_degrees = Vector3.ZERO
	add_child(node)
	_normalize_model_height(node, BIRD_TARGET_HEIGHT)
	node.visible = true
	_bird_root = node
	_animation_player = _find_animation_player(node)
	if _animation_player != null:
		_play_fly_animation()
	return true

func _build_primitive_bird() -> void:
	_bird_root = Node3D.new()
	_bird_root.name = "BirdModel"
	_bird_root.scale = Vector3(0.4, 0.4, 0.4)
	add_child(_bird_root)

	var body_color := Color(0.2, 0.15, 0.1)
	var wing_color := Color(0.15, 0.12, 0.08)

	var body_mesh := SphereMesh.new()
	body_mesh.radius = 0.35
	body_mesh.height = 1.0
	_body_mesh = MeshInstance3D.new()
	_body_mesh.name = "BirdBody"
	_body_mesh.mesh = body_mesh
	_body_mesh.material_override = _make_material(body_color)
	_body_mesh.scale = Vector3(1.0, 1.0, 1.6)
	_bird_root.add_child(_body_mesh)

	var head_mesh := SphereMesh.new()
	head_mesh.radius = 0.22
	head_mesh.height = 0.44
	var head := MeshInstance3D.new()
	head.name = "BirdHead"
	head.mesh = head_mesh
	head.material_override = _make_material(body_color)
	head.position = Vector3(0, 0.12, 0.6)
	_bird_root.add_child(head)

	var beak_mesh := CylinderMesh.new()
	beak_mesh.top_radius = 0.0
	beak_mesh.bottom_radius = 0.08
	beak_mesh.height = 0.2
	var beak := MeshInstance3D.new()
	beak.name = "BirdBeak"
	beak.mesh = beak_mesh
	beak.material_override = _make_material(Color(0.9, 0.7, 0.2))
	beak.position = Vector3(0, 0.1, 0.85)
	beak.rotation_degrees.x = 90.0
	_bird_root.add_child(beak)

	var tail_mesh := CylinderMesh.new()
	tail_mesh.top_radius = 0.0
	tail_mesh.bottom_radius = 0.18
	tail_mesh.height = 0.5
	var tail := MeshInstance3D.new()
	tail.name = "BirdTail"
	tail.mesh = tail_mesh
	tail.material_override = _make_material(wing_color)
	tail.position = Vector3(0, 0.06, -0.6)
	tail.rotation_degrees.x = -90.0
	_bird_root.add_child(tail)

	var wing_mesh := BoxMesh.new()
	wing_mesh.size = Vector3(1.4, 0.05, 0.5)

	_left_wing = MeshInstance3D.new()
	_left_wing.name = "BirdWingLeft"
	_left_wing.mesh = wing_mesh
	_left_wing.material_override = _make_material(wing_color)
	var left_pivot := Node3D.new()
	left_pivot.name = "LeftWingPivot"
	left_pivot.position = Vector3(-0.2, 0.1, 0.0)
	_bird_root.add_child(left_pivot)
	_left_wing.position = Vector3(-0.6, 0.0, 0.0)
	left_pivot.add_child(_left_wing)

	_right_wing = MeshInstance3D.new()
	_right_wing.name = "BirdWingRight"
	_right_wing.mesh = wing_mesh
	_right_wing.material_override = _make_material(wing_color)
	var right_pivot := Node3D.new()
	right_pivot.name = "RightWingPivot"
	right_pivot.position = Vector3(0.2, 0.1, 0.0)
	_bird_root.add_child(right_pivot)
	_right_wing.position = Vector3(0.6, 0.0, 0.0)
	right_pivot.add_child(_right_wing)

func _make_material(color: Color) -> StandardMaterial3D:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = color
	mat.roughness = 0.9
	mat.metallic = 0.0
	return mat

func _apply_visible_material_override(root: Node) -> void:
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(0.2, 0.15, 0.1)
	mat.roughness = 0.7
	mat.metallic = 0.0
	var meshes: Array = []
	_collect_mesh_instances(root, meshes)
	for mi in meshes:
		(mi as MeshInstance3D).material_override = mat

func _set_visibility_range(node: Node, distance: float) -> void:
	return

func setup(points: Array, offset := Vector3.ZERO) -> void:
	patrol_points = points.duplicate()
	if patrol_points.is_empty():
		patrol_points = [Vector3.ZERO, Vector3(20, 25, 20)]
	if South.contains(patrol_points[0]):
		_flock_bounds = MARSH_X
		_flock_z_bounds = MARSH_Z
	elif North.contains(patrol_points[0]):
		_flock_bounds = NORTH_X_RANGE
		_flock_z_bounds = NORTH_Z_RANGE
	elif patrol_points[0].x <= GameConst.WEST_SEAM:
		_flock_bounds = Vector2(GameConst.MOUNTAIN_WEST, GameConst.WEST_SEAM)
		_flock_z_bounds = Vector2(-GameConst.WORLD_LIMIT,GameConst.WORLD_LIMIT_Z)
	else:
		_flock_bounds = Vector2(BOUND_X_MIN, BOUND_X_MAX)
		_flock_z_bounds = Vector2(Coast.BOUNDS.position.y,Coast.BOUNDS.end.y)
	_target_height = randf_range(FLIGHT_HEIGHT_MIN, FLIGHT_HEIGHT_MAX)
	# Formation spacing belongs to the birds, not to the shared waypoints.
	global_position = patrol_points[0] + offset
	global_position.y = _flight_base_y(global_position.x, global_position.z) + _target_height
	target_index = 1 if patrol_points.size() > 1 else 0
	move_speed = randf_range(4.0, 7.0)
	_wing_speed = randf_range(10.0, 16.0)
	_idle_cooldown = randf_range(6.0, 16.0)
	_velocity = Vector3.FORWARD * move_speed

func set_flock_id(id: int) -> void:
	flock_id = id

func _process(delta: float) -> void:
	if is_puppet:
		_network_motion.advance(self, delta)
		if not _is_dead:
			_wing_phase += delta * _wing_speed
			_animate_wings()
		return
	if _is_dead:
		_update_falling(delta)
		return
	if _flee_timer > 0.0:
		_flee_timer -= delta
		var away := (global_position - _flee_origin).normalized()
		away.y = 0.4
		_velocity = _velocity.move_toward(away.normalized() * 12.0, delta * 8.0)
		_advance_flight(delta)
		global_position.y = maxf(global_position.y, _flight_base_y(global_position.x, global_position.z) + 1.0)
		rotation.y = lerp_angle(rotation.y, atan2(_velocity.x, _velocity.z), minf(delta * 4.0, 1.0))
		_wing_phase += delta * _wing_speed * 1.3
		_animate_wings()
		return
	if patrol_points.size() < 2:
		return
	if _player == null or not is_instance_valid(_player):
		_resolve_player_timer += delta
		if _resolve_player_timer >= 1.0:
			_resolve_player_timer = 0.0
			_resolve_player()
	if _player != null and is_instance_valid(_player):
		var dist := global_position.distance_to(_player.global_position)
		if dist < 12.0:
			flee_from_gunshot(_player.global_position, 12.0)
		if dist > AI_LOD_CULL:
			_wing_phase += delta * _wing_speed
			_animate_wings()
			return
	if _is_perched:
		_perch_timer -= delta
		_wing_phase += delta * 3.0
		_animate_wings()
		if _perch_timer <= 0.0:
			_is_perched = false
			_target_height = randf_range(FLIGHT_HEIGHT_MIN, FLIGHT_HEIGHT_MAX)
		return

	# Drinking state machine
	if _drink_state != DrinkState.FLYING:
		_process_drink_state(delta)
		_wing_phase += delta * _wing_speed
		_animate_wings()
		_update_fish_eat(delta)
		return
	_update_fish_eat(delta)

	_drink_cooldown -= delta
	# Only attempt to descend to lake occasionally; most of the time birds fly freely
	if _drink_cooldown <= 0.0 and randf() < 0.3 and _try_start_drinking():
		return
	_drink_cooldown = maxf(_drink_cooldown, 0.0)

	# Update flock neighbors periodically
	_neighbor_update_timer += delta
	if _neighbor_update_timer >= BOIDS_NEIGHBOR_UPDATE_INTERVAL:
		_neighbor_update_timer = 0.0
		_update_flock_neighbors()

	# Compute boids steering forces
	var separation := _compute_separation()
	var alignment := _compute_alignment()
	var cohesion := _compute_cohesion()
	var path_force := _compute_path_force()

	# World boundary force
	var boundary_force := _compute_boundary_force()

	# Two close birds can reinforce an initial heading away from the route
	# indefinitely. Limit their combined steering, not just each component.
	var flock_force := separation * BOIDS_SEPARATION_WEIGHT + alignment * BOIDS_ALIGNMENT_WEIGHT \
		+ cohesion * BOIDS_COHESION_WEIGHT
	var acceleration := flock_force.limit_length(BOIDS_MAX_FORCE)
	acceleration += path_force * BOIDS_PATH_WEIGHT
	acceleration += boundary_force

	# Apply acceleration to velocity
	_velocity += acceleration * delta

	# Clamp speed
	var speed := _velocity.length()
	if speed > BOIDS_MAX_SPEED:
		_velocity = _velocity.normalized() * BOIDS_MAX_SPEED
	elif speed < BOIDS_MIN_SPEED:
		if speed > 0.001:
			_velocity = _velocity.normalized() * BOIDS_MIN_SPEED
		else:
			_velocity = Vector3.FORWARD * BOIDS_MIN_SPEED

	# Move
	_advance_flight(delta)

	# Smooth turn toward velocity direction
	var target_yaw := atan2(_velocity.x, _velocity.z)
	var turn := wrapf(target_yaw - rotation.y, -PI, PI)
	rotation.z = lerp_angle(rotation.z, clampf(-turn * 0.5, -0.5, 0.5), minf(delta * 3.0, 1.0))
	rotation.y = lerp_angle(rotation.y, target_yaw, minf(delta * 4.0, 1.0))

	# Maintain altitude
	var current_ground_y := _flight_base_y(global_position.x, global_position.z)
	var desired_y := current_ground_y + _target_height
	global_position.y = maxf(current_ground_y+1, lerpf(global_position.y, desired_y, delta * 0.8))

	# Check waypoint reached
	var target: Vector3 = patrol_points[target_index]
	var flat_dist := sqrt(pow(target.x - global_position.x, 2) + pow(target.z - global_position.z, 2))
	if flat_dist < 5.0:
		target_index += 1
		if target_index >= patrol_points.size():
			_regenerate_route()
			target_index = 0
		_target_height = randf_range(FLIGHT_HEIGHT_MIN, FLIGHT_HEIGHT_MAX)

	# Animate wings
	_wing_phase += delta * _wing_speed
	_animate_wings()

# Punto de vuelo junto a una de las islas del este: centro insular con jitter,
# recortado al mar abierto para no salir del mundo visible.
static func island_waypoint(rng: RandomNumberGenerator) -> Vector3:
	var isl: Vector3 = Coast.ISLANDS[rng.randi_range(0, Coast.ISLANDS.size() - 1)]
	var angle := rng.randf_range(0.0, TAU)
	var radius := rng.randf_range(15.0, 100.0)
	var p := isl + Vector3(cos(angle) * radius, 0.0, sin(angle) * radius)
	p.x = clampf(p.x, RANGE_X_MIN + 500.0, ISLAND_X_MAX)
	p.z = clampf(p.z,Coast.BOUNDS.position.y+40,Coast.BOUNDS.end.y-40)
	return p

static func western_waypoint(rng: RandomNumberGenerator) -> Vector3:
	return Vector3(rng.randf_range(WEST_RANGE.x,WEST_RANGE.y),0,rng.randf_range(-300,1050))

static func northern_waypoint(rng: RandomNumberGenerator) -> Vector3:
	return Vector3(rng.randf_range(NORTH_X_RANGE.x,NORTH_X_RANGE.y),0,rng.randf_range(NORTH_Z_RANGE.x,NORTH_Z_RANGE.y))

# Circuito completo de bandada: primer destino lejano (mitad de las veces en las
# islas, para cruzar el mar en el primer vuelo), paseo erratico con corredor x
# ampliado al mar y visitas insulares inyectadas a lo largo del circuito.
static func build_flock_route(rng: RandomNumberGenerator, start: Vector3, spawning := false) -> Array:
	var allowed := func(_p: Vector3) -> bool: return true
	if South.contains(start):
		return WildlifeRoutes.build_roaming_route(rng,start,36,130.0,310.0,allowed,true,MARSH_X,MARSH_Z)
	if North.contains(start):
		# A northern flock stays inside the valley rim; the ordinary bird
		# circuit never crosses the new far-north rectangle.
		return WildlifeRoutes.build_roaming_route(rng, start, 36, 110.0, 220.0, allowed, true, NORTH_X_RANGE, NORTH_Z_RANGE)
	if start.x <= GameConst.WEST_SEAM:
		# A western flock starts at its actual roost, not at a distant island.
		return WildlifeRoutes.build_roaming_route(rng, start, 36, 150.0, 300.0, allowed, true, WEST_RANGE)
	var far: Vector3
	if rng.randf() < 0.5:
		far = island_waypoint(rng)
	else:
		var far_angle := rng.randf_range(0.0, TAU)
		far = Vector3(cos(far_angle), 0.0, sin(far_angle)) * rng.randf_range(380.0, 460.0)
		far.x = clampf(far.x, RANGE_X_MIN, RANGE_X_MAX)
		far.z = clampf(far.z, -GameConst.WORLD_LIMIT + 40.0, GameConst.WORLD_LIMIT_Z - 20.0)
	var route: Array = [far]
	# Start the walk at the shared destination, not at each bird's position.
	route.append_array(WildlifeRoutes.build_roaming_route(rng, far, 36, 150.0, 300.0, allowed, false, Vector2(RANGE_X_MIN, RANGE_X_MAX)))
	var inject_at := rng.randi_range(4, 8)
	while inject_at < route.size():
		route[inject_at] = island_waypoint(rng)
		inject_at += rng.randi_range(9, 13)
	# The distant island is the first destination, not the birthplace.
	if spawning:
		route.push_front(start)
	return route

# Al completar el circuito la bandada genera una ruta nueva. La semilla depende
# solo de flock_id y de la generacion, asi todos los miembros calculan los mismos
# waypoints y la bandada no se dispersa. El primer waypoint es un punto lejano
# del borde del mapa para que el vuelo cruce zonas nuevas en cada ciclo.
func _regenerate_route() -> void:
	_route_generation += 1
	var rng := RandomNumberGenerator.new()
	rng.seed = int(flock_id) * 73856093 + _route_generation * 19349663
	var start: Vector3 = patrol_points[0] if not patrol_points.is_empty() else global_position
	if South.contains(start):
		start = Vector3(rng.randf_range(MARSH_X.x,MARSH_X.y),0,rng.randf_range(MARSH_Z.x,MARSH_Z.y))
	elif North.contains(start):
		start = northern_waypoint(rng)
	elif start.x <= GameConst.WEST_SEAM:
		# The two birds have different initial offsets, but one shared route.
		start = western_waypoint(rng)
	patrol_points = build_flock_route(rng, start)

func _try_start_drinking() -> bool:
	if _flock_bounds.y == GameConst.WEST_SEAM:
		# The fishing sequence is tied to the lowland lake at sea level.
		_drink_cooldown = 120.0
		return false
	var scene := get_tree().current_scene
	if scene == null:
		return false
	var segments: Array = []
	if scene.get("river_segments_data") != null:
		segments = scene.river_segments_data
	elif scene.has_method("get_river_segments_for_minimap"):
		segments = scene.get_river_segments_for_minimap()
	if segments.is_empty():
		return false
	# Find nearest lake segment within reasonable distance (lake only, not rivers)
	var best_pos := Vector3.ZERO
	var best_dist := 600.0
	for seg in segments:
		var size: Vector2 = seg["size"]
		if size.x < 60.0:
			continue
		var center: Vector3 = seg["center"]
		var flat_d := sqrt(pow(center.x - global_position.x, 2) + pow(center.z - global_position.z, 2))
		if flat_d < best_dist:
			best_dist = flat_d
			var yaw: float = deg_to_rad(float(seg["yaw"]))
			var along := Vector3(cos(yaw), 0.0, -sin(yaw))
			var across := Vector3(sin(yaw), 0.0, cos(yaw))
			# Descender cerca del centro del lago (pequeno jitter para que no todos caigan
			# en el mismo punto exacto), en vez de un borde
			var center_jitter := along * randf_range(-size.x * 0.08, size.x * 0.08) + across * randf_range(-size.y * 0.08, size.y * 0.08)
			best_pos = center + center_jitter
			best_pos.y = 0.5
	if best_dist >= 600.0:
		_drink_cooldown = randf_range(60.0, 120.0)
		return false
	_drink_target = best_pos
	_is_fishing = randf() < 0.4
	if _is_fishing:
		_drink_state = DrinkState.FISHING
	else:
		_drink_state = DrinkState.DESCENDING
	_saved_height = _target_height
	_drink_approach_pos = global_position
	var approach_flat := Vector3(_drink_target.x - global_position.x, 0.0, _drink_target.z - global_position.z)
	_drink_approach_dir = approach_flat.normalized() if approach_flat.length() > 0.01 else Vector3.FORWARD
	return true

func _process_drink_state(delta: float) -> void:
	match _drink_state:
		DrinkState.DESCENDING:
			var flat_dir := Vector3(_drink_target.x - global_position.x, 0.0, _drink_target.z - global_position.z)
			var flat_dist := flat_dir.length()
			if flat_dist > 1.5:
				var horizontal_vel := flat_dir.normalized() * move_speed * 0.5
				global_position.x += horizontal_vel.x * delta
				global_position.z += horizontal_vel.z * delta
				var target_yaw := atan2(horizontal_vel.x, horizontal_vel.z)
				rotation.y = lerp_angle(rotation.y, target_yaw, delta * 3.0)
			# Descender gradualmente, casi tocando el agua con las patas
			var water_y := 0.5
			var target_y := water_y + 0.04
			if flat_dist < 8.0:
				target_y = water_y + 0.02
			if flat_dist < 3.0:
				target_y = water_y + 0.01
			if flat_dist > 8.0:
				target_y = maxf(target_y + minf(flat_dist * 0.25, 30.0), _get_ground_y(global_position.x, global_position.z) + 2.0)
			global_position.y = move_toward(global_position.y, target_y, delta * 3.0)
			# Alas mas lentas al aproximarse
			_wing_speed = lerp(_wing_speed, 5.0, delta * 2.0)
			if flat_dist < 2.0 and abs(global_position.y - target_y) < 0.2:
				_drink_state = DrinkState.DRINKING
				_drink_timer = randf_range(4.0, 9.0)
				_wing_speed = 2.0
		DrinkState.DRINKING:
			_drink_timer -= delta
			# Quedarse a ras de agua con ligero balanceo
			var bob := sin(_drink_timer * 2.0) * 0.04
			global_position.y = lerp(global_position.y, 0.51 + bob, delta * 3.0)
			if _drink_timer <= 0.0:
				_drink_state = DrinkState.ASCENDING
				_drink_timer = 0.0
				_wing_speed = lerp(_wing_speed, 8.0, 0.3)
		DrinkState.FISHING:
			var flat_dir_f := Vector3(_drink_target.x - global_position.x, 0.0, _drink_target.z - global_position.z)
			var flat_dist_f := flat_dir_f.length()
			if flat_dist_f > 1.5:
				var horizontal_vel := flat_dir_f.normalized() * move_speed * 0.6
				global_position.x += horizontal_vel.x * delta
				global_position.z += horizontal_vel.z * delta
				var target_yaw := atan2(horizontal_vel.x, horizontal_vel.z)
				rotation.y = lerp_angle(rotation.y, target_yaw, delta * 3.0)
			# Descender rapido para cazar, casi tocando el agua
			var water_y_f := 0.5
			var target_y_f := water_y_f + 0.03
			if flat_dist_f < 5.0:
				target_y_f = water_y_f + 0.015
			if flat_dist_f < 2.0:
				target_y_f = water_y_f + 0.005
			if flat_dist_f > 5.0:
				target_y_f = maxf(target_y_f + minf(flat_dist_f * 0.3, 30.0), _get_ground_y(global_position.x, global_position.z) + 2.0)
			global_position.y = move_toward(global_position.y, target_y_f, delta * 5.0)
			_wing_speed = lerp(_wing_speed, 3.0, delta * 3.0)
			# Al tocar el agua, atrapar el pez
			if flat_dist_f < 2.0 and abs(global_position.y - target_y_f) < 0.15:
				_create_fish_in_talons()
				_drink_state = DrinkState.ASCENDING
				_drink_timer = 0.0
				_wing_speed = lerp(_wing_speed, 10.0, 0.5)
		DrinkState.ASCENDING:
			_drink_timer += delta
			var ground_y := _get_ground_y(global_position.x, global_position.z)
			var target_y_a := ground_y + _saved_height
			# Ascender muy lentamente en vertical, mas rapido en horizontal
			# para seguir la misma trayectoria diagonal de llegada
			var height_diff := target_y_a - global_position.y
			var climb_rate := clamp(height_diff * 0.15, 1.5, 6.0)
			global_position.y += climb_rate * delta
			# Moverse en la misma direccion de aproximacion (no dar la vuelta)
			var ascend_dir := _drink_approach_dir
			global_position.x += ascend_dir.x * move_speed * 0.7 * delta
			global_position.z += ascend_dir.z * move_speed * 0.7 * delta
			var target_yaw_a := atan2(ascend_dir.x, ascend_dir.z)
			rotation.y = lerp_angle(rotation.y, target_yaw_a, delta * 2.0)
			_wing_speed = lerp(_wing_speed, 10.0, delta * 1.0)
			# Solo volver a volar cuando este bastante alto
			if global_position.y >= target_y_a - 2.0:
				_drink_state = DrinkState.FLYING
				_target_height = _saved_height
				_drink_cooldown = randf_range(90.0, 180.0)
				_wing_speed = randf_range(10.0, 16.0)
				# Re-inicializar velocidad en direccion de vuelo
				var fwd := Vector3.FORWARD.rotated(Vector3.UP, rotation.y)
				_velocity = fwd * move_speed
				# Si lleva un pez, programar su desaparicion (se lo come)
				if _has_fish:
					_fish_eat_timer = randf_range(15.0, 30.0)

func _create_fish_in_talons() -> void:
	_remove_fish_from_talons()
	_has_fish = true
	_fish_eat_timer = 30.0
	# A dedicated bird still eats its catch but has no model to own a mesh.
	if not is_instance_valid(_bird_root):
		return
	_fish_mesh = FishController.Loader.new().load_node3d(
		FishController.MODEL_PATHS[0], FishController.COLORS[0]) as MeshInstance3D
	if _fish_mesh == null:
		return
	_fish_mesh.name = "CaughtFish"
	var box := _fish_mesh.get_aabb()
	# The imported bird's feet are at the origin after height normalization.
	_fish_mesh.scale = Vector3.ONE * (.22 / maxf(.001, box.size.z * _bird_root.scale.z))
	_fish_mesh.position = (Vector3.DOWN*.025 - _bird_root.position) / _bird_root.scale - box.get_center()*_fish_mesh.scale
	_fish_mesh.visibility_range_end = FishController.VISUAL_DISTANCE
	_bird_root.add_child(_fish_mesh)

func _remove_fish_from_talons() -> void:
	if _fish_mesh != null and is_instance_valid(_fish_mesh):
		_fish_mesh.queue_free()
	_fish_mesh = null
	_has_fish = false

func _update_fish_eat(delta: float) -> void:
	if not _has_fish:
		return
	_fish_eat_timer -= delta
	if _fish_eat_timer <= 0.0:
		_remove_fish_from_talons()

func _update_flock_neighbors() -> void:
	_flock_neighbors.clear()
	for node in get_tree().get_nodes_in_group("birds"):
		if node == self:
			continue
		if not is_instance_valid(node) or node.is_queued_for_deletion():
			continue
		if not (node is BirdController):
			continue
		var other := node as BirdController
		if other._is_dead or other.flock_id != flock_id:
			continue
		if not is_instance_valid(other):
			continue
		_flock_neighbors.append(other)

func _compute_separation() -> Vector3:
	var steer := Vector3.ZERO
	var count := 0
	for other in _flock_neighbors:
		if not is_instance_valid(other) or other.is_queued_for_deletion():
			continue
		var o := other as BirdController
		if o == null or o._is_dead:
			continue
		var diff := global_position - o.global_position
		var d := diff.length()
		if d > 0.001 and d < BOIDS_SEPARATION_RADIUS:
			steer += diff.normalized() / d
			count += 1
	if count > 0:
		steer /= count
		if steer.length() > 0.001:
			steer = steer.normalized() * BOIDS_MAX_SPEED - _velocity
			if steer.length() > BOIDS_MAX_FORCE:
				steer = steer.normalized() * BOIDS_MAX_FORCE
	return steer

func _compute_alignment() -> Vector3:
	var sum := Vector3.ZERO
	var count := 0
	for other in _flock_neighbors:
		if not is_instance_valid(other) or other.is_queued_for_deletion():
			continue
		var o := other as BirdController
		if o == null or o._is_dead:
			continue
		var d := global_position.distance_to(o.global_position)
		if d < BOIDS_ALIGNMENT_RADIUS:
			sum += o._velocity
			count += 1
	if count > 0:
		sum /= count
		if sum.length() > 0.001:
			sum = sum.normalized() * BOIDS_MAX_SPEED - _velocity
			if sum.length() > BOIDS_MAX_FORCE:
				sum = sum.normalized() * BOIDS_MAX_FORCE
	return sum

func _compute_cohesion() -> Vector3:
	var center := Vector3.ZERO
	var count := 0
	for other in _flock_neighbors:
		if not is_instance_valid(other) or other.is_queued_for_deletion():
			continue
		var o := other as BirdController
		if o == null or o._is_dead:
			continue
		var d := global_position.distance_to(o.global_position)
		if d < BOIDS_COHESION_RADIUS:
			center += o.global_position
			count += 1
	if count > 0:
		center /= count
		var desired := center - global_position
		if desired.length() > 0.001:
			desired = desired.normalized() * BOIDS_MAX_SPEED - _velocity
			if desired.length() > BOIDS_MAX_FORCE:
				desired = desired.normalized() * BOIDS_MAX_FORCE
			return desired
	return Vector3.ZERO

func _compute_path_force() -> Vector3:
	var target: Vector3 = patrol_points[target_index]
	var ground_y := _flight_base_y(target.x, target.z)
	var target_pos := Vector3(target.x, ground_y + _target_height, target.z)
	var desired := target_pos - global_position
	if desired.length() > 0.001:
		desired = desired.normalized() * BOIDS_MAX_SPEED
		var steer := desired - _velocity
		if steer.length() > BOIDS_MAX_FORCE:
			steer = steer.normalized() * BOIDS_MAX_FORCE
		return steer
	return Vector3.ZERO

func _advance_flight(delta: float) -> void:
	# Gunshot flight bypasses steering, but must respect the same hard rim.
	var p := global_position + _velocity * delta
	p.x = clampf(p.x,_flock_bounds.x,_flock_bounds.y)
	p.z = clampf(p.z,_flock_z_bounds.x,_flock_z_bounds.y)
	global_position = p

func _compute_boundary_force() -> Vector3:
	var margin := 40.0
	var steer := Vector3.ZERO
	var left := _flock_bounds.x
	var right := _flock_bounds.y
	if global_position.x > right - margin:
		steer.x = -(global_position.x - (right - margin)) / margin * BOIDS_MAX_FORCE
	elif global_position.x < left + margin:
		steer.x = (left + margin - global_position.x) / margin * BOIDS_MAX_FORCE
	if global_position.z > _flock_z_bounds.y - margin:
		steer.z = -(global_position.z - (_flock_z_bounds.y - margin)) / margin * BOIDS_MAX_FORCE
	elif global_position.z < _flock_z_bounds.x + margin:
		steer.z = (_flock_z_bounds.x + margin - global_position.z) / margin * BOIDS_MAX_FORCE
	return steer

func _animate_wings() -> void:
	if _use_external_model and _animation_player != null:
		return
	var flap := sin(_wing_phase)
	if _left_wing != null and _left_wing.get_parent() != null:
		_left_wing.get_parent().rotation_degrees.x = flap * 35.0
	if _right_wing != null and _right_wing.get_parent() != null:
		_right_wing.get_parent().rotation_degrees.x = flap * 35.0

func _try_perch() -> bool:
	if randf() > 0.15:
		return false
	var scene := get_tree().current_scene
	if scene == null:
		return false
	var best_pos := Vector3.ZERO
	var best_found := false
	var search_radius := 15.0
	for node in get_tree().get_nodes_in_group("world_action_visual"):
		if not (node is Node3D):
			continue
		var n3d := node as Node3D
		var flat_dist := sqrt(pow(n3d.global_position.x - global_position.x, 2) + pow(n3d.global_position.z - global_position.z, 2))
		if flat_dist < search_radius:
			var perch_y := n3d.global_position.y + 3.0
			best_pos = Vector3(n3d.global_position.x, perch_y, n3d.global_position.z)
			best_found = true
			break
	if not best_found:
		return false
	global_position = best_pos
	_is_perched = true
	_perch_timer = randf_range(5.0, 15.0)
	rotation.y = randf_range(0, TAU)
	return true

func _resolve_player() -> void:
	var scene := get_tree().current_scene
	if scene == null:
		return
	if scene.has_node("PlayerController"):
		_player = scene.get_node("PlayerController")
	elif scene.get("player") != null and is_instance_valid(scene.get("player")):
		_player = scene.get("player")

# Referencia de altura de vuelo: sobre el mar el fondo queda varios metros por
# debajo del agua; sin este recorte los pajaros bajarian el vuelo al cruzarla.
func _flight_base_y(x: float, z: float) -> float:
	if x <= GameConst.WEST_SEAM or South.WETLAND.has_point(Vector2(x,z)):
		var scene := get_tree().current_scene
		if scene != null and scene.has_method("get_river_surface_y_at"):
			return maxf(_get_ground_y(x,z),scene.get_river_surface_y_at(Vector3(x,0,z)))
	return maxf(_get_ground_y(x, z), Coast.WATER_Y)

func _get_ground_y(x: float, z: float) -> float:
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("_get_exact_ground_y"):
		return float(scene.call("_get_exact_ground_y", x, z))
	elif scene != null and scene.has_method("_get_ground_height"):
		return float(scene.call("_get_ground_height", Vector3(x, 0, z)))
	return 0.0

func _load_external_node3d(path: String) -> Node3D:
	if _scene_cache.has(path):
		var cached = _scene_cache[path]
		if cached is PackedScene:
			return (cached as PackedScene).instantiate() as Node3D
		elif cached is Node3D:
			return (cached as Node3D).duplicate(Node.DUPLICATE_GROUPS | Node.DUPLICATE_SCRIPTS | Node.DUPLICATE_USE_INSTANTIATION) as Node3D
	var instance: Node = null
	if ResourceLoader.exists(path):
		var loaded = load(path)
		if loaded is PackedScene:
			instance = (loaded as PackedScene).instantiate()
			_scene_cache[path] = loaded
	if instance == null and (path.get_extension().to_lower() == "gltf" or path.get_extension().to_lower() == "glb"):
		instance = _load_gltf_node3d(path)
		if instance != null:
			_scene_cache[path] = instance
	if instance is Node3D:
		return instance as Node3D
	if instance != null:
		instance.queue_free()
	return null

func _load_gltf_node3d(path: String) -> Node3D:
	var disk_path := ProjectSettings.globalize_path(path) if path.begins_with("res://") else path
	if not FileAccess.file_exists(disk_path):
		return null
	var document := GLTFDocument.new()
	var state := GLTFState.new()
	var error := document.append_from_file(disk_path, state)
	if error != OK:
		return null
	var generated_scene := document.generate_scene(state)
	if generated_scene is Node3D:
		return generated_scene as Node3D
	if generated_scene != null:
		generated_scene.queue_free()
	return null

func _normalize_model_height(node: Node3D, target_height: float) -> void:
	var aabb := _baked_aabb_local(node)
	if aabb.size.y <= 0.001:
		return
	var factor: float = target_height / aabb.size.y
	var bottom_rel: float = aabb.position.y
	node.scale = Vector3.ONE * factor
	node.position.y -= bottom_rel * factor

func _baked_aabb_local(root: Node) -> AABB:
	var meshes: Array = []
	_collect_mesh_instances(root, meshes)
	var combined := AABB()
	var has_any := false
	for mesh_node in meshes:
		var mi := mesh_node as MeshInstance3D
		if mi.mesh == null:
			continue
		var raw := mi.get_aabb()
		if not has_any:
			combined = raw
			has_any = true
		else:
			combined = combined.merge(raw)
	return combined

func _collect_mesh_instances(root: Node, result: Array) -> void:
	if root is MeshInstance3D:
		result.append(root)
	for child in root.get_children():
		_collect_mesh_instances(child, result)

func _find_animation_player(root: Node) -> AnimationPlayer:
	if root is AnimationPlayer:
		return root as AnimationPlayer
	for child in root.get_children():
		var found := _find_animation_player(child)
		if found != null:
			return found
	return null

func _play_fly_animation() -> void:
	if _animation_player == null:
		return
	var chosen := ""
	var any_fallback := ""
	for animation_name in _animation_player.get_animation_list():
		var animation := _animation_player.get_animation(animation_name)
		if animation != null:
			animation.loop_mode = Animation.LOOP_LINEAR
		var lower := animation_name.to_lower()
		if lower.find("fly") >= 0 or lower.find("flap") >= 0 or lower.find("soar") >= 0 or lower.find("glide") >= 0:
			chosen = animation_name
			break
		if any_fallback.is_empty():
			any_fallback = animation_name
	if chosen.is_empty():
		chosen = any_fallback
	if not chosen.is_empty():
		_animation_player.play(chosen)

func _build_hitbox() -> void:
	var body := Area3D.new()
	body.name = "BodyHitbox"
	body.collision_layer = 1
	body.collision_mask = 0
	body.monitorable = true
	body.monitoring = false
	var shape := CollisionShape3D.new()
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.35
	capsule.height = 1.0
	shape.shape = capsule
	shape.rotation.x = PI / 2.0
	shape.position.y = 0.3
	body.add_child(shape)
	add_child(body)

func flee_from_gunshot(origin: Vector3, radius: float) -> void:
	if _is_dead or is_puppet or global_position.distance_to(origin) > radius:
		return
	_flee_origin = origin
	_flee_timer = 6.0
	_is_perched = false
	_drink_state = DrinkState.FLYING
	_drink_cooldown = 60.0

func take_damage(amount: float, from_knife: bool = false) -> void:
	if _is_dead or amount <= 0.0:
		return
	if is_puppet:
		var net_node := get_node_or_null("/root/NetworkManager")
		if net_node != null:
			net_node.damage_animal.rpc_id(1, name, amount, from_knife)
		return
	health = maxf(0.0, health - amount)
	_spawn_hit_feedback()
	if health > 0.0:
		return
	_is_dead = true
	current_anim_keyword = "fall"
	_is_perched = false
	_remove_fish_from_talons()
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("_note_wildlife_death"):
		scene._note_wildlife_death("bird", global_position)
	if _animation_player != null:
		_animation_player.stop()

func _spawn_hit_feedback() -> void:
	var net_node := get_node_or_null("/root/NetworkManager")
	if net_node != null and net_node.is_dedicated_server:
		return
	# Blood splatter: reuse the player's improved effect when available
	var scene := get_tree().current_scene
	var player_node := scene.get_node_or_null("Player") if scene != null else null
	if player_node != null and player_node.has_method("_spawn_blood_splatter"):
		player_node._spawn_blood_splatter(global_position)
	else:
		var drops := GPUParticles3D.new()
		drops.amount = 20
		drops.lifetime = 0.6
		drops.explosiveness = 1.0
		drops.randomness = 0.9
		drops.one_shot = true
		var mat := ParticleProcessMaterial.new()
		mat.spread = 70.0
		mat.initial_velocity_min = 2.0
		mat.initial_velocity_max = 5.0
		mat.gravity = Vector3(0, -18.0, 0)
		mat.color = Color(0.45, 0.01, 0.01, 1.0)
		drops.process_material = mat
		var quad := QuadMesh.new()
		quad.size = Vector2(0.04, 0.04)
		var qmat := StandardMaterial3D.new()
		qmat.albedo_color = Color(0.45, 0.01, 0.01, 1.0)
		qmat.billboard_mode = BaseMaterial3D.BILLBOARD_ENABLED
		qmat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		qmat.vertex_color_use_as_albedo = true
		quad.material = qmat
		drops.draw_pass_1 = quad
		scene.add_child(drops)
		drops.global_position = global_position
		drops.emitting = true
		drops.finished.connect(drops.queue_free)
	# Distress squawk if close enough to hear
	var dist := 999.0
	if player_node != null and player_node is Node3D:
		dist = global_position.distance_to((player_node as Node3D).global_position)
	if dist > 18.0:
		return
	var path := "res://assets/audio/pajaro_herido.wav"
	var stream: AudioStream = _audio_cache.get(path, null)
	if stream == null:
		if ResourceLoader.exists(path):
			stream = load(path)
		if stream == null:
			var disk_path := ProjectSettings.globalize_path(path)
			if FileAccess.file_exists(disk_path):
				stream = AudioStreamWAV.load_from_file(disk_path)
		if stream != null:
			_audio_cache[path] = stream
	if stream == null:
		return
	var player := AudioStreamPlayer3D.new()
	player.bus = AudioSystem.exterior_bus()
	player.stream = stream
	player.volume_db = -4.0 - (dist / 18.0) * 10.0
	player.pitch_scale = randf_range(0.9, 1.2)
	add_child(player)
	player.play()
	player.finished.connect(player.queue_free)

func _update_falling(delta: float) -> void:
	_corpse_age += delta
	if _corpse_age > 45.0 and not _flies_attached:
		# Moscas sobre el cadaver; el enjambre se libera con el pajaro
		_flies_attached = true
		var _net := get_node_or_null("/root/NetworkManager")
		if _net == null or not _net.is_dedicated_server:
			var swarm := FlySwarm.new()
			swarm.name = "FlySwarm"
			swarm.position = Vector3(0.0, 0.25, 0.0)
			add_child(swarm)
	if _corpse_age > 300.0:
		queue_free()
		return
	if _landed:
		return
	var ground := _get_ground_y(global_position.x, global_position.z) + 0.12
	var displacement := _velocity * delta + Vector3.DOWN * 4.905 * delta * delta
	_velocity += Vector3.DOWN * 9.81 * delta
	_velocity *= exp(-0.15 * delta)
	var query := PhysicsRayQueryParameters3D.create(global_position, global_position + displacement)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	global_position += displacement
	rotation.z += delta * 2.0
	if not hit.is_empty() or global_position.y <= ground:
		if not hit.is_empty():
			global_position = hit.position + hit.normal * 0.12
		else:
			global_position.y = ground
		_land_corpse()

func _land_corpse() -> void:
	_landed = true
	_velocity = Vector3.ZERO
	rotation.z = PI / 2.0
	current_anim_keyword = "dead"
	add_to_group("interactable")

func _has_butchering_tool(player: Node) -> bool:
	if not is_instance_valid(player):
		return false
	var inv = player.get("inventory")
	if inv == null:
		return false
	for item in inv.items:
		if item != null and (item.item_type in ["weapon", "tool_axe"] or item.item_name in ["Cuchillo", "Cuchillo de piedra", "Cuchillo de hueso", "Piedra afilada", "Hacha", "Hacha de piedra"]) and not item.is_broken():
			return true
	return false

func get_interaction_text(player = null) -> String:
	if not _landed or _gutted:
		return ""
	return "[F] Desplumar y obtener carne del pajaro" if _has_butchering_tool(player) else "Necesitas cuchillo o hacha para aprovechar el pajaro"

func interact(player: Node) -> void:
	if not _is_dead or not _landed or _gutted or _butchering or not _has_butchering_tool(player):
		return
	if player.global_position.distance_to(global_position) > 5.0:
		return
	_butchering = true
	var net_node := get_node_or_null("/root/NetworkManager")
	if net_node != null and net_node.is_connected:
		var net_scene := get_tree().current_scene
		if net_scene != null and net_scene.has_method("_play_actor_action"):
			net_scene._play_actor_action(player, "plant", 3.0)
			if net_scene.get("hud") != null and net_scene.hud.has_method("show_countdown"):
				net_scene.hud.show_countdown("Desplumando ave", 3.0)
		if is_puppet:
			net_node.gut_animal.rpc_id(1, name, false)
		else:
			get_tree().current_scene._net_gut_animal(str(name), net_node.get_my_id(), false)
		return
	var scene := get_tree().current_scene
	if scene != null and scene.has_method("_play_actor_action"):
		scene._play_actor_action(player, "plant", 3.0)
		if scene.get("hud") != null and scene.hud.has_method("show_countdown"):
			scene.hud.show_countdown("Desplumando ave", 3.0)
	await get_tree().create_timer(3.0).timeout
	if scene == null or not is_instance_valid(scene) or not is_instance_valid(self):
		return
	_gutted = true
	_butchering = false
	if scene.has_method("_spawn_ground_pickup"):
		scene._spawn_ground_pickup("Carne cruda de ave", "food", global_position, 0.3, 1, 15.0, "bird_meat_%d" % get_instance_id(), "bird_meat_raw")
		scene._spawn_ground_pickup("Piel de ave", "resource", global_position + Vector3(0.18, 0.0, 0.12), 0.65, 1, 0.0, "bird_hide_%d" % get_instance_id())
		scene._spawn_ground_pickup("Pluma", "resource", global_position + Vector3(-0.18, 0.0, 0.14), 0.02, 3, 0.0, "bird_feathers_%d" % get_instance_id())
	queue_free()

func puppet_apply(pos: Vector3, yaw: float, dead: bool, gutted: bool, landed: bool) -> void:
	_network_motion.push(self, pos, yaw, landed and not _landed)
	_is_dead = dead
	_gutted = gutted
	if dead and _animation_player != null:
		_animation_player.stop()
	if landed and not _landed:
		_land_corpse()
