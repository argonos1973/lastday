class_name WorldStreamingManager
extends Node

## Gestor Central de Streaming por Sectores (Chunks) para Mundo Abierto en Godot 4
## Trabajo por fotograma, histéresis, multijugador y reciclado de nodos.

signal chunk_preloaded(chunk_coords: Vector2i, sector_node: Node3D)
signal chunk_activated(chunk_coords: Vector2i, sector_node: Node3D)
signal chunk_deactivated(chunk_coords: Vector2i)
signal chunk_unloaded(chunk_coords: Vector2i)

@export_group("Configuración de Sectores")
@export var chunk_size: float = 256.0
@export var active_radius: int = 1 # 3x3 cuadrícula alrededor de cada jugador
@export var preload_radius: int = 2 # 5x5 cuadrícula
@export var hysteresis_margin: float = 16.0 # Margen anti-oscilación en metros

@export_group("Rendimiento por Fotograma")
@export var max_instantiates_per_frame: int = 2
@export var max_unloads_per_frame: int = 2
@export var work_budget_usec := 1600
var has_content: Callable

# Estado de sectores
enum SectorState { UNLOADED, PRELOADING, PRELOADED, ACTIVATING, ACTIVE }

class SectorInfo:
	var coords: Vector2i
	var state: SectorState = SectorState.UNLOADED
	var node: Node3D = null
	var target: SectorState
	var priority := INF

var _sectors: Dictionary = {} # Vector2i -> SectorInfo

# Colas de procesamiento por fotograma
var _load_queue: Array[Vector2i] = []
var _unload_queue: Array[Vector2i] = []

# Pool de nodos reciclables
var _sector_pool: Array[Node3D] = []

# Referencia a Main / Mundo
var _world_node: Node3D = null
var _home := Vector2i.MAX
var _leading := Vector2i.MAX
var _edge := Vector2i.ZERO
var _overview := Rect2i()

func _ready() -> void:
	name = "WorldStreamingManager"

func _exit_tree() -> void:
	# Recycled sectors were detached from the world before entering the pool.
	for sector in _sector_pool:
		sector.free()
	_sector_pool.clear()

func setup(world_node: Node3D) -> void:
	_world_node = world_node

# Camera 9 looks straight down. Its footprint at sea level includes the
# whole hillside, also when zooming out without crossing a sector edge.
static func overhead_half_size(camera: Camera3D) -> Vector2:
	var eye := camera.global_position
	var corner := camera.project_position(Vector2.ZERO, maxf(camera.near, eye.y)) - eye
	return Vector2(corner.x, corner.z).abs()

func follow_view(pos: Vector3, ahead: Vector3, aerial: Camera3D = null) -> void:
	var home := world_to_chunk_coords(pos)
	var leading := world_to_chunk_coords(ahead)
	# Revisit a crossing when the old bank clears the hysteresis margin.
	var offset := pos - chunk_coords_to_world_center(home)
	var inner := chunk_size * .5 - hysteresis_margin
	var edge := Vector2i(signf(offset.x) if absf(offset.x) >= inner else 0,
		signf(offset.z) if absf(offset.z) >= inner else 0)
	var overview := Rect2i()
	if aerial != null:
		var center := world_to_chunk_coords(aerial.global_position)
		# Leave half a tile for panning between focus updates.
		var radius := Vector2i((overhead_half_size(aerial) / chunk_size + Vector2(.5,.5)).ceil())
		overview = Rect2i(center - radius, radius * 2 + Vector2i.ONE)
	if home == _home and leading == _leading and (_edge == Vector2i.ZERO or edge == _edge) and overview == _overview:
		return
	var predicted: Array[Vector3] = []
	if home != leading:
		predicted.append(ahead)
	update_player_positions([pos], predicted, overview)
	_home = home
	_leading = leading
	_edge = edge

func stop_following() -> void:
	if _home != Vector2i.MAX:
		update_player_positions([])

func update_player_positions(positions: Array[Vector3], predicted: Array[Vector3] = [], overview := Rect2i()) -> void:
	# A camera cut or course reversal invalidates both queues. Never run a
	# stale unload against a sector the player has already re-entered.
	_home = Vector2i.MAX
	_overview = overview
	_load_queue.clear()
	_unload_queue.clear()
	for info: SectorInfo in _sectors.values():
		info.target = SectorState.UNLOADED
		info.priority = INF
	for pos in positions:
		_request_neighborhood(pos, false)
	for pos in predicted:
		_request_neighborhood(pos, true)
	if overview.has_area():
		# Request only crown batches under the lens. Keep the character's
		# active sectors intact so returning on foot never exposes bare trunks.
		var center := overview.get_center()
		_request_neighborhood(chunk_coords_to_world_center(center), true, center - overview.position)
	for coords: Vector2i in _sectors.keys():
		var info: SectorInfo = _sectors[coords]
		if info.target < info.state:
			var center := chunk_coords_to_world_center(coords)
			var radius := active_radius if info.state == SectorState.ACTIVE else preload_radius
			var threshold := (radius + .5)*chunk_size + hysteresis_margin
			for pos in positions:
				if maxf(absf(pos.x-center.x),absf(pos.z-center.z)) <= threshold:
					info.target = info.state
					break
		if info.target == SectorState.UNLOADED:
			if info.node == null:
				_sectors.erase(coords)
			else:
				_unload_queue.append(coords)
		elif info.target != info.state:
			_load_queue.append(coords)
	_load_queue.sort_custom(_nearer)

func _nearer(a: Vector2i, b: Vector2i) -> bool:
	return _sectors[a].priority < _sectors[b].priority

func _request_neighborhood(pos: Vector3, lookahead: bool, radius := Vector2i.ZERO) -> void:
	var home := world_to_chunk_coords(pos)
	if radius == Vector2i.ZERO:
		radius = Vector2i.ONE * preload_radius
	for dx in range(-radius.x,radius.x+1):
		for dz in range(-radius.y,radius.y+1):
			var coords := home + Vector2i(dx,dz)
			if has_content.is_valid() and not has_content.call(coords):
				continue
			var info: SectorInfo = _sectors.get(coords)
			if info == null:
				info = SectorInfo.new()
				info.coords = coords
				_sectors[coords] = info
			if not lookahead and maxi(absi(dx),absi(dz)) <= active_radius:
				info.target = SectorState.ACTIVE
			elif info.target == SectorState.UNLOADED:
				info.target = SectorState.PRELOADED
			var center := chunk_coords_to_world_center(coords)
			var dist := Vector2(center.x-pos.x,center.z-pos.z).length()
			info.priority = minf(info.priority, dist + (chunk_size if lookahead else 0.0))

func world_to_chunk_coords(pos: Vector3) -> Vector2i:
	var cx := int(floor((pos.x + chunk_size * 0.5) / chunk_size))
	var cz := int(floor((pos.z + chunk_size * 0.5) / chunk_size))
	return Vector2i(cx, cz)

func chunk_coords_to_world_center(coords: Vector2i) -> Vector3:
	return Vector3(coords.x * chunk_size, 0.0, coords.y * chunk_size)

func get_sector_state(coords: Vector2i) -> SectorState:
	if _sectors.has(coords):
		var info: SectorInfo = _sectors[coords]
		return info.state
	return SectorState.UNLOADED

func _process(_delta: float) -> void:
	if _load_queue.is_empty() and _unload_queue.is_empty():
		return
	var started := Time.get_ticks_usec()
	var deadline := started + work_budget_usec
	# A high pan exposes a whole row of cheap crown batches at once. Let
	# them use spare capacity without raising the per-frame time budget.
	var burst := 3 if _overview.has_area() else 1
	for i in max_instantiates_per_frame * burst:
		if _load_queue.is_empty() or (i > 0 and Time.get_ticks_usec() >= deadline):
			break
		var coords: Vector2i = _load_queue.pop_front()
		var info: SectorInfo = _sectors[coords]
		if info.node == null:
			info.node = _create_or_recycle_sector_node(coords)
			_world_node.add_child(info.node)
		elif info.state == SectorState.ACTIVE:
			chunk_deactivated.emit(coords)
		if info.target == SectorState.ACTIVE:
			info.state = SectorState.ACTIVATING
			chunk_activated.emit(coords,info.node)
		else:
			info.state = SectorState.PRELOADING
			chunk_preloaded.emit(coords,info.node)
		info.state = info.target
	for i in max_unloads_per_frame * burst:
		if _unload_queue.is_empty() or (i > 0 and Time.get_ticks_usec() >= deadline):
			break
		var coords: Vector2i = _unload_queue.pop_front()
		var info: SectorInfo = _sectors[coords]
		if info.state == SectorState.ACTIVE:
			chunk_deactivated.emit(coords)
		chunk_unloaded.emit(coords)
		_world_node.remove_child(info.node)
		_recycle_sector_node(info.node)
		_sectors.erase(coords)
	if CombatProf.enabled: CombatProf.mark("main.sector_work", started)

func _create_or_recycle_sector_node(coords: Vector2i) -> Node3D:
	var node: Node3D = null
	if not _sector_pool.is_empty():
		node = _sector_pool.pop_back()
		node.visible = true
	else:
		node = Node3D.new()
	
	node.name = "Sector_%d_%d" % [coords.x, coords.y]
	node.position = chunk_coords_to_world_center(coords)
	return node

func _recycle_sector_node(node: Node3D) -> void:
	# Limpiar hijos dinámicos antes de devolver al pool
	for child in node.get_children():
		node.remove_child(child)
		child.queue_free()
	node.visible = false
	if _sector_pool.size() < 30: # Limite del pool
		_sector_pool.append(node)
	else:
		node.queue_free()

func get_debug_info() -> Dictionary:
	var active_count := 0
	var preloaded_count := 0
	for info in _sectors.values():
		if info.state == SectorState.ACTIVE:
			active_count += 1
		elif info.state == SectorState.PRELOADED:
			preloaded_count += 1
	
	return {
		"total_registered": _sectors.size(),
		"active_sectors": active_count,
		"preloaded_sectors": preloaded_count,
		"queued_loads": _load_queue.size(),
		"queued_unloads": _unload_queue.size(),
		"pool_size": _sector_pool.size(),
		"chunk_size": chunk_size
	}
