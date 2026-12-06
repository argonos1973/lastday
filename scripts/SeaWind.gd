extends RefCounted
## Sea-level wind shared by the sailboat physics (authority), the sea surface
## and the sailing audio (presentation). The base reading is the session's
## authoritative weather (Open-Meteo km/h + meteorological degrees, i.e. the
## direction the wind blows FROM, clockwise from north = -Z, east = +X).
##
## Gameplay clamps it into a sailable band: a calm day still carries a light
## breeze so a sailor is never stranded, and a storm is capped so a crossing
## stays controllable. Gusts and small direction wobbles are deterministic
## functions of time; only the authority's values drive the boat, so peers
## that disagree by a few percent merely see slightly different whitecaps.
const MIN_SAIL_SPEED := 4.2   # m/s (~8 kn): light but sailable breeze
const MAX_SAIL_SPEED := 12.0  # m/s (~23 kn): strong breeze, still manageable
const DEFAULT_FROM := 235.0   # prevailing south-westerly when no reading exists
const DIRECTION_EASE := 25.0  # s: a new weather reading veers the wind gradually

## Regression hook: a reading (m/s, degrees-from) that replaces the weather,
## and steady=true drops gusts and wobble for exact physics checks.
static var test_reading := Vector2(-1.0, 0.0)
static var steady := false
static var _smooth_from := NAN
static var _smooth_speed := NAN
static var _smooth_clock := -1.0

static func seconds() -> float:
	return Time.get_ticks_msec() * .001

## Raw reading: x = speed (m/s), y = direction the wind comes from (degrees).
static func reading(world) -> Vector2:
	if test_reading.x >= 0.0:
		return test_reading
	if world == null:
		return Vector2(0.0, DEFAULT_FROM)
	var net = world.get("net")
	if net != null and bool(net.get("is_connected")):
		var weather = net.get("authoritative_weather")
		if weather is Dictionary and not weather.is_empty():
			return Vector2(float(weather.get("wind_speed", 0.0)) / 3.6,
				float(weather.get("wind_direction", DEFAULT_FROM)))
		return Vector2(0.0, DEFAULT_FROM)
	var hud = world.get("hud")
	if hud != null and hud.get("_real_weather_code") != null and int(hud.get("_real_weather_code")) >= 0:
		return Vector2(float(hud.get("_real_wind_speed")) / 3.6, float(hud.get("_real_wind_direction")))
	return Vector2(0.0, DEFAULT_FROM)

## Mean sailing wind after the gameplay clamp and the slow direction ease:
## x = speed (m/s), y = direction it comes from (degrees).
static func mean(world, t: float) -> Vector2:
	var raw := reading(world)
	var speed := clampf(raw.x, MIN_SAIL_SPEED, MAX_SAIL_SPEED)
	if steady:
		return Vector2(speed, fposmod(raw.y, 360.0))
	if is_nan(_smooth_from) or _smooth_clock < 0.0 or t < _smooth_clock or t - _smooth_clock > 30.0:
		_smooth_from = raw.y
		_smooth_speed = speed
	elif t > _smooth_clock:
		var k := 1.0 - exp(-(t - _smooth_clock) / DIRECTION_EASE)
		_smooth_from = rad_to_deg(lerp_angle(deg_to_rad(_smooth_from), deg_to_rad(raw.y), k))
		_smooth_speed = lerpf(_smooth_speed, speed, k)
	_smooth_clock = t
	return Vector2(_smooth_speed, fposmod(_smooth_from, 360.0))

static func gust(t: float) -> float:
	if steady:
		return 1.0
	return 1.0 + .15 * sin(t * .21 + 1.3) + .08 * sin(t * .57 + .4) + .05 * sin(t * 1.37 + 2.1)

## Horizontal air velocity (the direction the air moves, m/s) at time t.
static func velocity(world, t: float) -> Vector3:
	var base := mean(world, t)
	var wobble := 0.0 if steady else 6.0 * sin(t * .083) + 3.0 * sin(t * .29 + 2.0)
	var from := deg_to_rad(base.y + wobble)
	return Vector3(-sin(from), 0.0, cos(from)) * base.x * gust(t)

## Unit vector pointing to where the wind comes from.
static func from_direction(world, t: float) -> Vector3:
	var v := velocity(world, t)
	return -v.normalized() if v.length_squared() > .0001 else Vector3.FORWARD

## 0 (glassy) .. 1 (strong breeze): drives swell height, chop and whitecaps.
static func sea_state(world, t: float) -> float:
	return clampf((mean(world, t).x - 2.5) / 10.0, 0.0, 1.0)
