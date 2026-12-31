extends Node
class_name DayNightCycle

const Astronomy = preload("res://scripts/CelestialSystem.gd")

signal time_changed
signal night_started

@export var day_length_seconds := 86400.0
@export var fixed_time := false
var time_of_day := 12.0
var last_was_night := false
var sun: DirectionalLight3D
var weather_darkness := 0.0
var weather_cloud_cover := 0.0
var weather_fog_density := 0.0
var lightning_intensity := 0.0
var world_environment: WorldEnvironment
var sky_access_at: Callable
var sky_position := Astronomy.new()
var star_visibility := 0.0
var moon_visibility := 0.0
var moonlight := 0.0

var _network: Node
var _civil_date := -INF
var _zero_utc := 0.0
var _lighting_update_accum := 999.0
var _sunrise := 6.0
var _sunset := 21.0
var _solar_noon := 13.5
var _sky_access := 1.0
var _direct_energy := 0.0
var _ambient_energy := 0.0
var _fog_density := 0.0

func _ready() -> void:
	_network = get_node_or_null("/root/NetworkManager")
	_sync_clock(_now())
	_update_lighting()

func _now() -> float:
	return _network.world_unix_time() if _network != null else Time.get_unix_time_from_system()

func _sync_clock(unix: float) -> void:
	var offset := Astronomy.utc_offset(unix)
	var date := floorf((unix+offset)/86400.0)*86400.0
	if fixed_time:
		offset = Astronomy.utc_offset(date+time_of_day*3600.0-offset)
	_zero_utc = date-offset
	if not fixed_time:
		time_of_day = (unix-_zero_utc)/3600.0
	if date == _civil_date:
		return
	_civil_date = date
	var events := Astronomy.solar_day(date)
	_solar_noon = events.noon
	_sunrise = events.rise
	_sunset = events.set
	# The same civil twilight boundaries drive the bots, HUD and sky.
	GameConst.DAWN_START = events.dawn
	GameConst.NIGHT_END = events.dawn
	GameConst.SUNRISE_END = events.morning
	GameConst.PREP_START = _sunset - 2.0
	GameConst.DUSK_START = events.dusk
	GameConst.NIGHT_START = events.night

func _process(delta: float) -> void:
	_lighting_update_accum += delta
	if _lighting_update_accum < GameConst.LIGHTING_UPDATE_INTERVAL:
		if sun and sky_access_at.is_valid():
			var access := _camera_sky_access()
			if _sky_access != access:
				_apply_sky_access(access)
		return
	_lighting_update_accum = 0.0
	if not fixed_time:
		_sync_clock(_now())
	var night := is_night()
	if night and not last_was_night:
		night_started.emit()
	last_was_night = night
	_update_lighting()
	time_changed.emit()

func is_night() -> bool:
	return is_night_at(time_of_day)

static func is_night_at(t: float) -> bool:
	return t < GameConst.NIGHT_END or t >= GameConst.NIGHT_START

func get_day_amount() -> float:
	return get_day_amount_at(time_of_day)

static func get_day_amount_at(t: float) -> float:
	var sunrise_start := GameConst.DAWN_START
	var sunrise_end := GameConst.SUNRISE_END
	var sunset_start := GameConst.DUSK_START
	var sunset_end := GameConst.NIGHT_START
	if t < sunrise_start or t >= sunset_end:
		return 0.0
	elif t < sunrise_end:
		return smoothstep(sunrise_start, sunrise_end, t)
	elif t < sunset_start:
		return 1.0
	else:
		return 1.0 - smoothstep(sunset_start, sunset_end, t)

# Luz ambiente real (0..1): la curva solar atenuada por la meteorologia. Una
# tormenta adelanta la oscuridad del crepusculo pero no convierte el mediodia
# en noche.
static func light_amount_at(t: float, darkness: float = 0.0) -> float:
	return get_day_amount_at(t) * (1.0 - clampf(darkness, 0.0, 1.0) * 0.5)

func get_light_amount() -> float:
	return light_amount_at(time_of_day, weather_darkness)

# Oscuro de verdad: noche de reloj o luz insuficiente para moverse sin
# antorcha (final del crepusculo, primera luz del alba, tormenta al atardecer).
static func is_dark_at(t: float, darkness: float = 0.0) -> bool:
	return is_night_at(t) or light_amount_at(t, darkness) < GameConst.DARK_LIGHT

func is_dark() -> bool:
	return is_dark_at(time_of_day, weather_darkness)

# Fase del dia: "night" | "dawn" | "day" | "prep" | "dusk".
static func phase_at(t: float) -> String:
	if is_night_at(t):
		return "night"
	if t < GameConst.SUNRISE_END:
		return "dawn"
	if t >= GameConst.DUSK_START:
		return "dusk"
	if t >= GameConst.PREP_START:
		return "prep"
	return "day"

func get_phase() -> String:
	return phase_at(time_of_day)

func get_cold_factor() -> float:
	return get_ambient_temperature()

func get_ambient_temperature() -> float:
	var day_amount: float = get_day_amount()
	# Curva térmica templada realista (6 °C de noche .. 18-19 °C al mediodía),
	# evitando el antiguo tope de 35 °C cuando Open-Meteo no está disponible.
	var noon_warmth := maxf(0.0, cos((time_of_day - _solar_noon) * PI / 12.0))
	return lerpf(6.0, 16.0, day_amount) + 3.0 * day_amount * noon_warmth

func get_hour_text() -> String:
	var minutes := floori(time_of_day*60.0+.0000001)
	return "%02d:%02d" % [floori(minutes/60.0), minutes%60]

func skip_to_morning() -> void:
	if fixed_time:
		time_of_day = 12.0
	else:
		time_of_day = GameConst.SUNRISE_END + 0.3
	last_was_night = false
	_update_lighting()
	time_changed.emit()

func _camera_sky_access() -> float:
	if not sky_access_at.is_valid() or not is_inside_tree():
		return 1.0
	var camera := get_viewport().get_camera_3d()
	return sky_access_at.call(camera.global_position) if camera else 1.0

# The yard stays visible up the ramp after the diffuse light has faded.
# Do not darken player lights or resample the sky every time the camera moves.
func _apply_sky_access(access: float) -> void:
	_sky_access = access
	sun.light_energy = _direct_energy * access
	sun.shadow_enabled = sun.light_energy > .002 and sun.basis.z.y > 0.0
	if world_environment == null or world_environment.environment == null:
		return
	var env := world_environment.environment
	var diffuse := access * access * access
	env.ambient_light_energy = _ambient_energy * diffuse
	env.background_energy_multiplier = access
	env.fog_density = _fog_density * diffuse

func _update_lighting() -> void:
	sky_position.update(_zero_utc+time_of_day*3600.0)
	var elevation := sky_position.sun_altitude
	var cloud := clampf(weather_cloud_cover,0,1)
	var darkness := clampf(weather_darkness,0,1)
	var moon_y := sky_position.moon_direction.y
	var clear := (1.0-smoothstep(.74,.94,cloud))*(1.0-smoothstep(.001,.006,weather_fog_density))
	var moon_up := smoothstep(-sky_position.moon_radius,sky_position.moon_radius,moon_y)
	var lit := sky_position.illumination
	# A quarter Moon gives much less than half the light of a full Moon.
	moonlight = pow(lit,2.8)*smoothstep(0,.52,moon_y)*clear*(1.0-cloud*.75)
	moonlight *= 1.0-smoothstep(-6.0,-.833,elevation)
	moon_visibility = moon_up*clear*smoothstep(.001,.008,lit)
	star_visibility = clear*(1.0-smoothstep(-15,-4,elevation))*(1.0-.78*moonlight)
	if sun == null:
		return
	var day_amount: float = get_day_amount()
	var sun_height := smoothstep(0.0, 48.0, elevation)
	var golden_hour := (1.0 - smoothstep(4.0, 26.0, elevation)) * day_amount
	# Reuse one shadow atlas. A sunset below the horizon may still colour
	# the clouds, but cannot cast direct light or a second set of shadows.
	var solar := smoothstep(-.833,2.5,elevation)
	var tint := Color(1,.66,.39).lerp(Color(1,.96,.90),sun_height)
	if moonlight > 0.0:
		sun.basis = Basis.looking_at(-sky_position.moon_direction)
		sun.light_color = Color(.72,.82,1.0)
		_direct_energy = .052*moonlight
	else:
		sun.basis = Basis.looking_at(-sky_position.sun_direction)
		sun.light_color = tint
		_direct_energy = solar*lerpf(.30,1.45,sun_height)*(1.0-darkness)
	var twilight := smoothstep(-14,-1,elevation)*(1.0-smoothstep(0,10,elevation))
	var ambient := .15 + .09*moonlight + .10*twilight
	_ambient_energy = lerpf(ambient,lerpf(.40,.53,cloud),day_amount)*(1.0-darkness*.6)+lightning_intensity
	_fog_density = maxf(weather_fog_density,lerpf(.00004,.00025,day_amount))
	_apply_sky_access(_camera_sky_access())
	if world_environment == null or world_environment.environment == null:
		return
	var env := world_environment.environment
	var night_ambient := Color(.22,.29,.41).lerp(Color(.31,.39,.52),moonlight)
	env.ambient_light_color = night_ambient.lerp(Color(.72,.81,.94).lerp(Color(.88,.89,.91),cloud),day_amount)
	var night_fog := Color(.042,.067,.105).lerp(Color(.11,.16,.22),moonlight)
	env.fog_light_color = night_fog.lerp(Color(.62,.70,.74).lerp(Color(.78,.61,.47),golden_hour*.35),day_amount)
	env.fog_enabled = true
	env.volumetric_fog_enabled = false
	if not env.sky or not env.sky.sky_material is ShaderMaterial:
		return
	var sm := env.sky.sky_material as ShaderMaterial
	sm.set_shader_parameter("day_cycle",day_amount)
	sm.set_shader_parameter("lightning_intensity",lightning_intensity)
	sm.set_shader_parameter("sun_direction",sky_position.sun_direction)
	sm.set_shader_parameter("sun_tint",tint)
	sm.set_shader_parameter("twilight",twilight)
	sm.set_shader_parameter("sky_to_j2000",sky_position.sky_to_j2000)
	sm.set_shader_parameter("star_visibility",star_visibility)
	sm.set_shader_parameter("moon_frame",sky_position.moon_frame)
	sm.set_shader_parameter("moon_radius",sky_position.moon_radius)
	sm.set_shader_parameter("moon_light",sky_position.moon_light)
	sm.set_shader_parameter("moon_visibility",moon_visibility)
	sm.set_shader_parameter("moon_cloud_illumination",moonlight)
	sm.set_shader_parameter("sky_horizon_color",Color(.78,.90,1.0).lerp(Color(1.0,.69,.43),golden_hour*.45))
	sm.set_shader_parameter("ground_energy",lerpf(.025,1.0,day_amount))

func to_dict() -> Dictionary:
	return {"time_of_day": time_of_day}

func from_dict(data: Dictionary) -> void:
	last_was_night = is_night()
	_update_lighting()
