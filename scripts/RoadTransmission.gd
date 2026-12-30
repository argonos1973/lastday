extends RefCounted
## Longitudinal motion in m/s. Only the driver on the authority engages
## gears; a passenger sees the gear and engine speed from that simulation.
const REDLINE := [.19, .37, .57, .79, 1.0]
const PULL := [1.0, .94, .82, .68, .54]
const REVERSE := 3.6
const BRAKE := 8.5
const REAR_BRAKE := 4.6
const SHIFT_TIME := .26
const DIRECTION_HOLD := .38
var top_speed: float
var acceleration: float
var gear := 1
var manual := false
var pedal := 0.0
var wheel_grip := Vector4.ONE # FL, FR, RL, RR, from the last supported pose
var _clutch := 0.0
var _hold := 0.0

func _init(limit: float, thrust: float) -> void:
	top_speed = limit
	acceleration = thrust

func reset() -> void:
	gear = 1
	manual = false
	pedal = 0.0
	_clutch = 0.0
	_hold = 0.0

func label() -> String:
	var number := str(gear) if gear > 0 else ("R" if gear < 0 else "N")
	return ("MAN " if manual else "AUTO ") + number

func _limit() -> float:
	return top_speed * REDLINE[gear-1] if gear > 0 else REVERSE

func _engage(next: int) -> void:
	gear = next
	_clutch = SHIFT_TIME
	_hold = 0.0

## M toggles the selector, Q/E step through R, N and the five forward gears.
func select(step: int, speed: float) -> bool:
	if step == 0:
		manual = not manual
		_hold = 0.0
		if not manual and gear == 0:
			gear = -1 if speed < 0 else 1
		return true
	var next := gear + step
	if not manual or absi(step) != 1 or _clutch > 0 or next < -1 or next > REDLINE.size():
		return false
	if next <= 0 and not is_zero_approx(speed):
		return false
	if next > 0 and speed > top_speed * REDLINE[next-1]:
		return false # A downshift must never force an instant speed change.
	_engage(next)
	return true

func _automatic(speed: float, axis: float, delta: float) -> void:
	if gear > 1 and speed < top_speed * REDLINE[gear-2] * .65:
		# Braking hard can cross several ratios during a single clutch cycle.
		while gear > 1 and speed < top_speed * REDLINE[gear-2] * .65:
			gear -= 1
		_engage(gear)
	elif gear > 0 and gear < REDLINE.size() and _clutch <= 0 and axis > 0 and speed >= _limit() * .88:
		_engage(gear+1)
	if is_zero_approx(speed) and axis * gear < 0:
		_hold += delta
		if _hold >= DIRECTION_HOLD:
			_engage(-1 if axis < 0 else 1)
	else:
		_hold = 0.0

func braking(axis: float, brake: bool) -> bool:
	# An opposite pedal brakes before engaging reverse. In manual S is
	# always the brake, even in R. Observers use this same rule for skids.
	return brake or (axis < 0 if manual else axis * gear < 0)

## Permanent 4x4: transfer unused torque across both differentials. A single
## loaded tyre can take up to 40% of the engine pull, never all of it.
func drive_fraction() -> float:
	var front := wheel_grip.x + wheel_grip.y
	var rear := wheel_grip.z + wheel_grip.w
	return minf(1.0, .4 * (front + rear))

func advance(speed: float, axis: float, brake: bool, running: bool, delta: float, speed_limit := INF, handbrake := false) -> float:
	_clutch = maxf(0, _clutch-delta)
	if not manual:
		_automatic(speed, axis if running and not brake and not handbrake else 0.0, delta)
	if braking(axis,brake):
		pedal = 0.0
		return move_toward(speed, 0.0, BRAKE * delta)
	if handbrake:
		pedal = 0.0
		return move_toward(speed, 0.0, REAR_BRAKE * delta)
	var demand := absf(axis) if running else 0.0
	pedal = move_toward(pedal, demand, delta * 2.3) if demand > pedal else demand
	if speed > speed_limit:
		# Water drag slows the car progressively, even with the clutch open.
		return move_toward(speed, speed_limit, 6.0 * delta)
	if gear == 0 or _clutch > 0:
		return move_toward(speed, 0.0, .36 * delta)
	if pedal == 0:
		return move_toward(speed, 0.0, (1.8 if gear <= 2 else 1.15) * delta)
	var cap := minf(_limit(),speed_limit)
	var target := minf(cap, top_speed * demand) if gear > 0 else -REVERSE * demand
	var pull: float = acceleration * PULL[gear-1] if gear > 0 else 1.55
	var rate := pull * pedal * drive_fraction() if absf(speed) < absf(target) else 2.4
	return move_toward(speed, target, rate * delta)

func revs(speed: float) -> float:
	if gear == 0:
		return .26 + .68 * pedal
	if _clutch > 0:
		return .32
	return .26 + .72 * clampf(absf(speed) / _limit(), 0.0, 1.0)
