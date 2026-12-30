extends Node3D
## One shared lock per world, independent of the visible sector. The stroke
## runs both ways: close the entrance, change level, then open the exit.
const West = preload("res://scripts/WestTerrain.gd")
const Lang = preload("res://scripts/GameLang.gd")
const GATE_TIME := 2.0
const FILL_TIME := 16.0
const STROKE := GATE_TIME * 2 + FILL_TIME
const MID := (West.UPPER_GATE + West.LOWER_GATE) * .5
const HALF_LENGTH := (West.LOWER_GATE - West.UPPER_GATE) * .5
const CALL_RANGE := 17.0
const CLEARANCE := 4.2

var lower: StaticBody3D
var upper: StaticBody3D
var surface: RiverWater
var level := West.TAILWATER
var phase := 0.0
var target := 0.0
var _releasing := false
var _sync_timer := 0.0
var _world

func install(world, gate: StaticBody3D) -> void:
	_world = world
	name = "WestLock"
	process_physics_priority = -1
	lower = gate.duplicate()
	upper = gate.duplicate()
	for body: StaticBody3D in [lower,upper]:
		body.name = "Lower" if body == lower else "Upper"
		body.position = Vector3(West.LOWER_GATE if body == lower else West.UPPER_GATE,0,West.LOCK_Z)
		add_child(body)
	pose()
	world.add_child(self)

func pose() -> void:
	level = lerpf(West.TAILWATER,West.RESERVOIR,smoothstep(GATE_TIME,STROKE-GATE_TIME,phase))
	lower.position.y = level + lerpf(-2,1.6,smoothstep(0,GATE_TIME,phase))
	upper.position.y = West.RESERVOIR + lerpf(1.6,-2,smoothstep(STROKE-GATE_TIME,STROKE,phase))
	if surface != null:
		surface.position.y = level

func blocked(point: Vector3) -> bool:
	if absf(point.x-MID) > HALF_LENGTH+1.25 or absf(point.z-West.LOCK_Z) > West.LOCK_WIDTH*.5:
		return false
	return (absf(point.x-West.UPPER_GATE) < 1.25 and phase != STROKE) \
		or (absf(point.x-West.LOWER_GATE) < 1.25 and phase != 0.0)

func moving() -> bool:
	return phase != target

func _in_range(p: Vector3) -> bool:
	return absf(p.x-MID) <= HALF_LENGTH + CALL_RANGE and absf(p.z-West.LOCK_Z) < West.LOCK_WIDTH*.5

func guidance(p: Vector3) -> String:
	if not _in_range(p):
		return ""
	if West.in_lock(p):
		if moving():
			return Lang.t("Esclusa: subiendo", "Lock: rising") if target == STROKE else Lang.t("Esclusa: bajando", "Lock: lowering")
		return Lang.t("Esclusa: salida abierta", "Lock: exit open") if _releasing else Lang.t("Rema hasta el centro de la esclusa", "Row to the centre of the lock")
	if moving() or (p.x >= West.LOWER_GATE) != (phase == 0):
		return Lang.t("Esclusa: espera a que se abra la compuerta", "Lock: wait for the gate to open")
	return Lang.t("Esclusa abierta: rema hasta el centro", "Lock open: row to the centre")

func _call(boats: Array) -> void:
	var inside := false
	var centred := false
	var low_call := false
	var high_call := false
	for boat in boats:
		if not is_instance_valid(boat) or boat.destroyed:
			continue
		var p: Vector3 = boat.position
		if not _in_range(p):
			continue
		# Never start a stroke through a bow or a stern, even unoccupied.
		if (phase == 0 and absf(p.x-West.LOWER_GATE) < CLEARANCE) \
				or (phase == STROKE and absf(p.x-West.UPPER_GATE) < CLEARANCE):
			return
		# A disconnected rower leaves a floating, unclaimed hull. Carry it
		# with the chamber but don't let it latch the lock against future calls.
		if boat.occupant == 0:
			continue
		if West.in_lock(p):
			inside = true
			centred = centred or absf(p.x-MID) < 5.5
		else:
			low_call = low_call or p.x >= West.LOWER_GATE
			high_call = high_call or p.x <= West.UPPER_GATE
	if not inside:
		_releasing = false
		if low_call != high_call:
			target = STROKE if high_call else 0.0
	elif centred and not _releasing:
		_releasing = true
		target = STROKE - phase

func _physics_process(delta: float) -> void:
	if not _world.net.is_host and SaveGameHooks.is_multiplayer_world(_world):
		if moving():
			phase = move_toward(phase,target,delta)
			pose()
		return
	var boats: Array = _world.east_boats.values()
	boats.append(_world.lake_rowboat)
	var starting := not moving()
	if starting:
		var was_releasing := _releasing
		_call(boats)
		if not moving() and was_releasing == _releasing:
			return
	phase = move_toward(phase,target,delta)
	pose()
	for boat in boats:
		if is_instance_valid(boat) and not boat.destroyed and West.in_lock(boat.position):
			boat.position.y = level - boat.FLOAT_OFFSET
			if not moving() and boat.occupant == 0:
				boat._send_state()
	if not _world.net.is_connected:
		return
	_sync_timer -= delta
	if starting or not moving() or _sync_timer <= 0:
		_sync_timer = .5
		for id in _world.net.west_boat_peers:
			if _world.net.peer_alive(id):
				send_snapshot(id)

func send_snapshot(id: int) -> void:
	sync_phase.rpc_id(id,phase,target == STROKE,_releasing)

@rpc("authority","reliable")
func sync_phase(progress: float, high: bool, releasing: bool) -> void:
	_releasing = releasing
	phase = clampf(progress,0,STROKE)
	target = STROKE if high else 0.0
	pose()

func save_state() -> Dictionary:
	return {"phase":phase, "high":target == STROKE, "releasing":_releasing}

func restore_state(state: Dictionary) -> void:
	sync_phase(float(state.get("phase",0)),bool(state.get("high",false)),bool(state.get("releasing",false)))
