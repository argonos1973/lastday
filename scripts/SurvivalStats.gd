extends Node
class_name SurvivalStats

signal changed
signal died

const HEAT_DAMAGE_TEMP := 37.8
const HOT_FOOD_BONUS := 2.5

@export var max_health := 100.0
@export var max_stat := 100.0
var health := 100.0
var hunger := 78.0
var thirst := 70.0
var energy := 85.0
var sleep := 100.0
var body_temperature := 36.6
# Nivel de sangre (0-100) y heridas sangrantes estilo DayZ: cada mordisco/golpe
# apila severidad; mientras sangras baja la barra de Sangre (no coagula solo) y
# al vaciarse drena Salud. Vendado y bien alimentado/hidratado regenera Sangre.
var blood := 100.0
var bleeding := 0.0
var warmth_bonus := 0.0
var heat_protection_bonus := 0.0
var heat_retention_bonus := 0.0
var wetness := 0.0
# Diagnostics for the last tick: thermal_target includes activity and hot food;
# thermal_rest_target is the same environment at rest, used by bots to judge
# whether a roof alone can really recover them or must be combined with fire.
var thermal_target := 36.6
var thermal_rest_target := 36.6
# Estomago: la comida ingerida pasa a digerirse poco a poco y mientras quede
# contenido el hambre apenas baja — asi una lata de guiso o una pieza de carne
# sostienen mucho mas que una seta o una fruta. stomach es el volumen actual y
# stomach_rate el ritmo de digestion ponderado de lo que contiene.
var stomach := 0.0
var stomach_rate := 0.02
var sick := false
var sick_timer := 0.0
var dead := false
var feet_wound := 0.0
var hot_food_charges := 0
var hot_food_temp_bonus := 0.0
var survival_seconds := 0.0
var overeat_count := 0
var overdrink_count := 0

# El mundo corre en tiempo real: la noche dura horas reales, asi que hambre y
# sed no pueden consumirse al ritmo diurno — dormir bien en refugio no deberia
# costar mas que una cena contundente, y ni asi un jugador/bot podria reunir
# las ~15 piezas de carne que exigia el drenaje antiguo cada noche.
const NIGHT_DRAIN_MULT := 0.2

var hunger_decay := 0.12
var thirst_decay := 0.10
var energy_decay := 0.06
var sleep_decay := 0.08
var cold_decay := 0.012

func add_hot_food(charges: int) -> void:
	hot_food_charges = max(hot_food_charges, charges)
	hot_food_temp_bonus = HOT_FOOD_BONUS
	changed.emit()

const STOMACH_CAPACITY := 30.0
const SATIATION_BULK := 15.0
const SATIATION_DISCOUNT := .85

# Digestion por tipo de alimento: {bulk, rate} — bulk es lo que llena el
# estomago por racion y rate lo rapido que se vacia (unidades/segundo). La
# carne y el pescado son lo que mas dura; luego los guisos de lata; las setas
# y la fruta pasan en un par de minutos.
static func food_digestion(nm: String) -> Dictionary:
	var base := nm.trim_suffix(" abierta")
	if base.contains("Carne asada") or base.contains("Pescado asado") or base == "Carne seca" 			or base.contains("cocinado") or base.contains("asado"):
		return {"bulk": 22.0, "rate": 0.011}
	if base.begins_with("Carne cruda") or base.begins_with("Pescado crudo"):
		return {"bulk": 14.0, "rate": 0.012}
	if base.begins_with("Lata de ") or base.contains("guiso") or base.contains("Guiso") or base.contains("estofado"):
		return {"bulk": 16.0, "rate": 0.015}
	if base.begins_with("Seta"):
		return {"bulk": 4.0, "rate": 0.045}
	if base in ["Naranja", "Higo", "Uvas", "Manzana", "Baya", "Bayas", "Moras"] or base.contains("fruta"):
		return {"bulk": 5.0, "rate": 0.04}
	return {"bulk": 8.0, "rate": 0.025}

func add_food_to_stomach(nm: String, portion: float = 1.0) -> void:
	if dead or portion <= 0.0:
		return
	var dig := food_digestion(nm)
	var bulk: float = float(dig["bulk"]) * portion
	var rate: float = float(dig["rate"])
	# El ritmo de digestion es la media ponderada del contenido: el estofado
	# de hace una hora no desaparece por comerte una mora encima.
	stomach_rate = (stomach_rate * stomach + rate * bulk) / maxf(0.01, stomach + bulk)
	stomach = minf(STOMACH_CAPACITY, stomach + bulk)
	changed.emit()

# Factor de vaciado del hambre segun lo lleno que este el estomago: con la
# digestion en curso el cuerpo apenas pierde saciedad; a estomago vacio el
# hambre cae a su ritmo normal.
func satiation_factor() -> float:
	return 1.0 - SATIATION_DISCOUNT * minf(1.0, stomach / SATIATION_BULK)

## Integral of the hunger discount as a meal digests. Used for planning,
## never as a substitute for actually eating the carried food.
static func satiated_seconds(bulk: float, rate: float) -> float:
	var taper := minf(bulk,SATIATION_BULK)
	return SATIATION_DISCOUNT * (bulk-taper + .5*taper*taper/SATIATION_BULK) / maxf(.001,rate)

func consume_food(value: float) -> void:
	if dead:
		return
	hunger = min(max_stat, hunger + value)
	changed.emit()

func consume_water(value: float) -> void:
	if dead:
		return
	thirst = min(max_stat, thirst + value)
	changed.emit()

func tick(delta: float, sprinting: bool, ambient_temperature: float, sheltered: bool, warmth := 0.0, night := false, moving := false, sleeping := false, carry_ratio := 0.0, jumping := false, on_bed := false, sun_exposure := 1.0, wind_speed := 0.0, resting := false) -> void:
	if dead or delta <= 0.0:
		return
	if not is_finite(ambient_temperature):
		ambient_temperature = 20.0
	survival_seconds += delta
	# Descansar despierto (sentado, parapetado) gasta menos que la actividad
	# normal; dormir sigue siendo lo mas economico.
	var sleep_factor := 0.3 if sleeping else (0.55 if resting else 1.0)
	var sprint_multiplier := 3.0 if sprinting else 1.0
	var move_multiplier := 2.0 if moving else 1.0
	if sleeping:
		sprint_multiplier = 1.0
		move_multiplier = 1.0
	# Sheltered (under roof): reduced exertion, less calorie/water loss
	var shelter_factor := 0.7 if sheltered else 1.0
	# High body temperature increases thirst drain (sweating)
	var temp_thirst_mult := 1.0
	if body_temperature > 37.0:
		temp_thirst_mult = 1.0 + (body_temperature - 37.0) * 0.5
	# Extreme cold increases hunger drain (body burns calories to stay warm)
	var temp_hunger_mult := 1.0
	if body_temperature < 36.0:
		temp_hunger_mult = 1.0 + (36.0 - body_temperature) * 0.3
	var night_drain := NIGHT_DRAIN_MULT if night else 1.0
	if stomach > 0.0:
		stomach = maxf(0.0, stomach - stomach_rate * delta)
	hunger = max(0.0, hunger - hunger_decay * delta * move_multiplier * sprint_multiplier * 0.5 * sleep_factor * shelter_factor * temp_hunger_mult * night_drain * satiation_factor())
	if hunger < max_stat - 10.0:
		overeat_count = 0
	thirst = max(0.0, thirst - thirst_decay * delta * sprint_multiplier * move_multiplier * sleep_factor * shelter_factor * temp_thirst_mult * night_drain)
	if thirst < max_stat - 10.0:
		overdrink_count = 0
	energy = max(0.0, energy - energy_decay * delta * sprint_multiplier * move_multiplier * sleep_factor * (1.0 + carry_ratio * 8.0))
	# Sleep decay increases with: low energy (fatigue), high body temp (heat), night time.
	# Never drain sleep while the player is actively sleeping.
	if not sleeping:
		var sleep_mult := 1.25 if sprinting else 1.0
		if energy < 30.0:
			sleep_mult *= 1.5
		if body_temperature > 37.5:
			sleep_mult *= 1.4
		if night:
			sleep_mult *= 3.0
		sleep = max(0.0, sleep - sleep_decay * delta * sleep_mult * sleep_factor)

	# Wet clothes dry faster when it's warm, slower when cold
	var dry_rate: float = 0.012 + max(0.0, (ambient_temperature - 10.0)) * 0.004
	wetness = max(0.0, wetness - delta * dry_rate)

	var protection: float = clamp(warmth + warmth_bonus, 0.0, 3.0)
	# Outdoor equilibrium is lower than the sheltered core temperature. This
	# makes a mild 21°C environment visibly affect the character instead of
	# leaving the body fixed at 36.6-37°C until the weather becomes extreme.
	var target_temperature := 36.1
	# Ambient temperature effect: cool air starts exchanging heat below 22°C.
	if ambient_temperature < 22.0:
		target_temperature -= (22.0 - ambient_temperature) * (0.08 / (1.0 + protection))
	# Hot ambient: above 26°C starts heating the body; clothing retains body heat
	# so undressing helps cool down in warm weather and lowers heat stress.
	if ambient_temperature > 26.0:
		var heat_retention: float = clampf(0.75 + heat_retention_bonus + warmth_bonus * 0.25, 0.3, 2.5)
		var heat_reduction: float = 1.0 - clamp(heat_protection_bonus, 0.0, 0.8)
		target_temperature += (ambient_temperature - 26.0) * 0.16 * heat_retention * heat_reduction
	# Gameplay cooling curve: wet clothing loses more heat in cooler air.
	# Mildly damp chill — soaked at ~18°C only reaches the mild damage tier;
	# deep hypothermia needs genuinely cold air or full soak without shelter.
	if wetness > 0.05:
		var wet_cooling: float = clampf((36.6 - ambient_temperature) * 0.05, 0.0, 2.0)
		target_temperature -= wetness * wet_cooling * (1.0 - protection * 0.3)
	# Wind increases heat loss in cool air, especially with wet clothing.
	if not sheltered and ambient_temperature < 18.0:
		target_temperature -= minf(maxf(wind_speed, 0.0), 20.0) * 0.05 * (1.0 + wetness) / (1.0 + protection)
	# Physical activity raises body temperature. Keep the rest equilibrium
	# separately: a roof that only looks warm because the actor just finished
	# running must not be mistaken for a roof that warms someone sitting still.
	var base_target_temperature := target_temperature
	if not sleeping:
		if moving:
			target_temperature += 0.4
		if sprinting:
			target_temperature += 0.8
		if jumping:
			target_temperature += 0.5
	# Sun exposure during daytime raises body temperature when not sheltered.
	# At a mild 21°C it is a small contribution; the previous fixed +0.6°C
	# made the body appear stuck near 37°C even in cool weather.
	if not night and not sheltered:
		var sun_air_factor := clampf((ambient_temperature - 8.0) / 24.0, 0.0, 1.0)
		target_temperature += 0.35 * clampf(sun_exposure, 0.0, 1.0) * sun_air_factor

	if sheltered:
		# Under a roof: warm up gradually towards comfortable temperature
		# Shelter moderates exchange without making outdoor extremes harmless.
		if target_temperature < 36.6:
			target_temperature = lerp(target_temperature, 36.6, 0.5)
		else:
			target_temperature = lerp(target_temperature, 36.6, 0.2)
		thermal_rest_target = lerp(base_target_temperature, 36.6, 0.5 if base_target_temperature < 36.6 else 0.2)
		# Dry off faster when sheltered (no rain)
		wetness = maxf(0.0, wetness - delta * 0.05)
	else:
		thermal_rest_target = base_target_temperature
	# Hot food bonus: increases body temp, decays over time
	if hot_food_charges > 0:
		target_temperature += hot_food_temp_bonus
		hot_food_temp_bonus = max(0.0, hot_food_temp_bonus - delta * 0.08)
		if hot_food_temp_bonus <= 0.01:
			hot_food_charges = 0
	# React in seconds rather than taking several minutes to acknowledge a
	# change in ambient conditions. Cooling runs at half the warming rate:
	# hypothermia takes minutes to develop (time to dress, seek shelter or
	# light a fire) while a fire still warms you at the old readable pace.
	thermal_target = target_temperature
	var exchange_rate := 0.05 if target_temperature >= body_temperature else 0.025
	body_temperature = lerpf(body_temperature, clampf(target_temperature, 30.0, 43.0), 1.0 - exp(-delta * exchange_rate))

	if hunger <= 0.0:
		health = max(0.0, health - 2.0 * delta)
	if thirst <= 0.0:
		health = max(0.0, health - 2.5 * delta)
	# Daño por agotamiento extremo de sueño: solo cuando no está durmiendo y el
	# sueño cae por debajo del umbral crítico (<10%), de forma progresiva y
	# moderada como el hambre/sed, en vez de drenar vida desde el 50%.
	if not sleeping:
		if sleep <= 0.0:
			health = max(0.0, health - 1.5 * delta)
		elif sleep < 10.0:
			var t := smoothstep(0.0, 10.0, sleep)
			var sleep_damage: float = lerp(1.5, 0.0, t)
			health = max(0.0, health - sleep_damage * delta)
	# Health damage starts when temp color changes from white (deviation >= 1.2°C).
	# Cold drains at half the heat rate: hypothermia grinds you down over
	# minutes (~2/s deep, ~0.5/s mild) while heat stroke stays lethal fast.
	if body_temperature < 35.4:
		health = max(0.0, health - 0.5 * delta)
	if body_temperature < 34.5:
		health = max(0.0, health - 1.5 * delta)
	if body_temperature > HEAT_DAMAGE_TEMP:
		health = max(0.0, health - 1.0 * delta)
	if body_temperature > 39.0:
		health = max(0.0, health - 3.0 * delta)

	if sick:
		sick_timer -= delta
		if sick_timer <= 0.0:
			sick = false
		health = max(0.0, health - 1.0 * delta)
	if bleeding > 0.0:
		blood = max(0.0, blood - bleeding * 0.45 * delta)
	elif blood < max_stat and not sick and hunger > 40.0 and thirst > 40.0 and body_temperature >= 35.4 and body_temperature < 37.8:
		var blood_regen: float = 0.45
		if hunger > 60.0 and thirst > 60.0:
			blood_regen = 0.9
		if sleeping:
			blood_regen *= (2.0 if on_bed else 1.5)
		blood = min(max_stat, blood + blood_regen * delta)
	if blood <= 0.0:
		health = max(0.0, health - maxf(2.0, bleeding * 0.8) * delta)
	# Passive slow health regen when not suffering any critical condition.
	# health > 0.0: regenerating before the death check below would resurrect
	# a player killed by external damage (wolf hits) every tick, making them
	# immortal at 0 HP while fed and rested.
	if health > 0.0 and not sick and bleeding <= 0.0 and blood >= 50.0 and hunger > 0.0 and thirst > 0.0 and (sleep > 20.0 or sleeping) and body_temperature >= 35.4 and body_temperature < 37.8 and health < max_health:
		var regen_rate: float = 0.5
		if hunger > 60.0 and thirst > 60.0:
			regen_rate = 1.2
		if sleeping:
			regen_rate *= (2.2 if on_bed else 1.5)
		health = min(max_health, health + regen_rate * delta)
	changed.emit()
	if health <= 0.0 and not dead:
		dead = true
		died.emit()

static func wound_severity(cause: String, damage := 40.0) -> float:
	if cause == "runover":
		# A slow bump bruises; only harder strikes open a bleeding wound.
		return clampf((damage - 20.0) / 60.0, 0.0, 1.0)
	if cause in ["rifle", "m4", "apache", "explosion"]:
		# Pellets arrive individually through the rifle damage route. A small
		# pellet wound must not bleed as much as a full-power rifle hit.
		return clampf(damage / 40.0, 0.0, 1.5)
	if cause == "bear_bite":
		return 1.5
	return 1.0 if cause == "melee" or cause.ends_with("_bite") else 0.0

func apply_bleeding(amount: float) -> void:
	if dead or amount <= 0.0:
		return
	bleeding = minf(5.0, bleeding + amount)
	changed.emit()

func stop_bleeding() -> bool:
	if bleeding <= 0.0:
		return false
	bleeding = 0.0
	changed.emit()
	return true

func apply_external_heat(amount: float, target_limit: float) -> void:
	if dead or amount <= 0.0 or body_temperature >= target_limit:
		return
	body_temperature = minf(target_limit, body_temperature + amount)

# Gameplay severity, shared by locomotion and the HUD.
func get_thermal_stress() -> float:
	return clampf(maxf((36.0 - body_temperature) / 2.0, (body_temperature - 37.3) / 2.0), 0.0, 1.0)

func get_thermal_speed_multiplier() -> float:
	return lerpf(1.0, 0.6, get_thermal_stress())

func get_thermal_recovery_multiplier() -> float:
	return lerpf(1.0, 0.2, get_thermal_stress())

func get_thermal_state() -> String:
	if body_temperature < 34.5:
		return "Frío extremo"
	if body_temperature < 36.0:
		return "Frío"
	if body_temperature > 39.0:
		return "Calor extremo"
	if body_temperature > 37.3:
		return "Calor"
	return "Confortable"

func rest(hours: float) -> void:
	if dead:
		return
	sleep = min(max_stat, sleep + 18.0 * hours)
	energy = min(max_stat, energy + 16.0 * hours)
	body_temperature = move_toward(body_temperature, 36.6, maxf(hours, 0.0) * 0.4)
	hunger = max(0.0, hunger - 3.0 * hours)
	thirst = max(0.0, thirst - 5.0 * hours)
	if hunger > 0.0 and thirst > 0.0:
		health = min(max_health, health + 5.0 * hours)
	changed.emit()

func do_sleep(hours: float, on_bed: bool = false) -> void:
	if dead:
		return
	var sleep_gain := 7.0 if on_bed else 5.0
	var energy_gain := 5.5 if on_bed else 3.8
	sleep = min(max_stat, sleep + sleep_gain * hours)
	energy = min(max_stat, energy + energy_gain * hours)
	feet_wound = max(0.0, feet_wound - 30.0 * hours)
	# Heal while sleeping under the same restrictions as passive regen: not
	# sick, body temperature inside the safe band, fed and hydrated.
	if hunger > 0.0 and thirst > 0.0 and health > 0.0 and not sick and bleeding <= 0.0 and body_temperature >= 35.4 and body_temperature < 37.8:
		var blood_sleep_gain := (10.0 if on_bed else 6.5)
		blood = min(max_stat, blood + blood_sleep_gain * hours)
		if blood >= 50.0:
			var heal_rate := (8.0 if sleep >= max_stat else (4.0 if on_bed else 2.2))
			health = min(max_health, health + heal_rate * hours)
	changed.emit()

func get_survival_days() -> int:
	return int(survival_seconds / 86400.0)

func get_survival_time_text() -> String:
	var total_hours := int(survival_seconds / 3600.0)
	var days := total_hours / 24
	var hours := total_hours % 24
	var minutes := int(fmod(survival_seconds, 3600.0) / 60.0)
	if days > 0:
		return "Dia %d - %02d:%02d" % [days + 1, hours, minutes]
	return "Dia 1 - %02d:%02d" % [hours, minutes]

func get_sick(duration: float) -> void:
	# No aplicar reduccion de stats si ya esta enfermo (evita doble penalizacion)
	var was_sick := sick
	sick = true
	sick_timer = max(sick_timer, duration)
	if not was_sick:
		hunger *= 0.5
		thirst *= 0.5
		health *= 0.5
	changed.emit()

func equip_warmth(value: float) -> void:
	warmth_bonus = value
	changed.emit()

func equip_heat_protection(value: float) -> void:
	heat_protection_bonus = value
	changed.emit()

func to_dict() -> Dictionary:
	return {
		"health": health,
		"blood": blood,
		"bleeding": bleeding,
		"hunger": hunger,
		"thirst": thirst,
		"body_temperature": body_temperature,
		"energy": energy,
		"sleep": sleep,
		"warmth_bonus": warmth_bonus,
		"heat_protection_bonus": heat_protection_bonus,
		"wetness": wetness,
		"sick": sick,
		"sick_timer": sick_timer,
		"hot_food_charges": hot_food_charges,
		"hot_food_temp_bonus": hot_food_temp_bonus,
		"survival_seconds": survival_seconds,
		"overeat_count": overeat_count,
		"stomach": stomach,
		"stomach_rate": stomach_rate,
		"overdrink_count": overdrink_count,
		"feet_wound": feet_wound,
		"dead": dead
	}

func from_dict(data: Dictionary) -> void:
	health = float(data.get("health", health))
	blood = clampf(float(data.get("blood", blood)), 0.0, max_stat)
	bleeding = clampf(float(data.get("bleeding", bleeding)), 0.0, 5.0)
	hunger = float(data.get("hunger", hunger))
	thirst = float(data.get("thirst", thirst))
	body_temperature = float(data.get("body_temperature", body_temperature))
	energy = float(data.get("energy", energy))
	sleep = float(data.get("sleep", sleep))
	warmth_bonus = float(data.get("warmth_bonus", warmth_bonus))
	heat_protection_bonus = float(data.get("heat_protection_bonus", heat_protection_bonus))
	wetness = float(data.get("wetness", wetness))
	sick = bool(data.get("sick", false))
	sick_timer = float(data.get("sick_timer", 0.0))
	hot_food_charges = int(data.get("hot_food_charges", 0))
	hot_food_temp_bonus = float(data.get("hot_food_temp_bonus", 0.0))
	survival_seconds = float(data.get("survival_seconds", 0.0))
	overeat_count = int(data.get("overeat_count", 0))
	stomach = float(data.get("stomach", 0.0))
	stomach_rate = float(data.get("stomach_rate", 0.02))
	overdrink_count = int(data.get("overdrink_count", 0))
	feet_wound = float(data.get("feet_wound", 0.0))
	dead = bool(data.get("dead", health <= 0.0))
	changed.emit()
