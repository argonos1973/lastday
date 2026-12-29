extends SceneTree
## Camarote del Aurora frente al clima: la lluvia no debe mojar dentro,
## la caseta debe contar como refugio térmico y la cocina encendida calienta.
## Cubre camarote/pozo/ abierto, durmientes en literas, bañistas fuera del
## casco y el reparto de calor de la cocina durante la cocción.

const Fixture = preload("res://tools/debug/EastCoastRegression.gd")

var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ", label)
	errors += int(not ok)

func finish_station(ship) -> void:
	for child in ship.get_children():
		if child is Timer and not child.is_stopped():
			child.timeout.emit()
	await process_frame

func rain_tick(world, seconds := 2.0) -> void:
	world._weather_effect_timer = seconds
	world._tick_weather(0.1)

func place_aboard(actor, ship, local_pos: Vector3) -> void:
	actor.global_position = ship.to_global(local_pos)

func run() -> void:
	var world := Fixture.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixture.Fixtures.TestNetwork.new()
	world.net.is_connected = false
	world.net.is_dedicated_server = false
	world.add_child(world.net)
	var ship := preload("res://scripts/LargeSailboat.gd").new()
	world.add_child(ship)
	world.east_boats["eastlarge"] = ship
	ship.set_process(false)
	ship.set_physics_process(false)
	ship.anchored = true
	var actor = preload("res://tools/debug/SailboatRegression.gd").VisualPlayer.new()
	world.add_child(actor)
	world.player = actor
	ship.occupant = 1
	ship.passenger = actor
	actor.begin_rowing(ship)
	ship.occupant_standing = true
	var day := DayNightCycle.new()
	world.day_cycle = day
	world.add_child(day)
	day.set_process(false)
	var hud := preload("res://scripts/HUD.gd").new()
	world.add_child(hud)
	world.hud = hud
	hud.setup(actor, day, world)
	hud.set_process(false)
	await physics_frame
	await physics_frame

	# Lluvia intensa local (sin red): la observación la publica el propio HUD.
	hud._real_weather_code = 61
	hud._real_rain = 5.0
	hud._real_snow = 0.0
	hud._real_cloud_cover = 0.95

	var galley_local: Vector3 = ship.GALLEY_POS
	var helm_local := Vector3(0.0, 1.5, -4.0)
	var bunk_local: Vector3 = ship.BUNK_POS[0]
	var bow_local := Vector3(0.0, 1.6, 7.5)
	check(ship.is_sheltered(galley_local), "El puesto de la cocina está dentro del camarote")
	check(not ship.is_sheltered(helm_local), "El puesto del timón queda a la intemperie")
	check(ship.is_sheltered(bunk_local + Vector3(0, 0.4, 0)), "La litera está dentro del camarote")

	# --- A. Mojarse con lluvia: dentro del camarote no, en el pozo sí.
	place_aboard(actor, ship, galley_local)
	actor.wetness = 0.0
	actor.stats.wetness = 0.0
	for i in range(3):
		rain_tick(world)
	check(not actor._rain_wetting and actor.wetness <= 0.001,
		"Bajo lluvia intensa la ropa no se moja dentro del camarote")

	place_aboard(actor, ship, helm_local)
	actor.wetness = 0.0
	actor.stats.wetness = 0.0
	for i in range(3):
		rain_tick(world)
	check(actor._rain_wetting and actor.wetness > 0.05,
		"En el pozo de gobierno la lluvia sí empapa")

	# El bañista junto al casco no se beneficia del camarote: no está a bordo.
	var water_pos: Vector3 = ship.to_global(galley_local)
	actor.rowing_boat = null
	actor.global_position = water_pos
	actor.wetness = 0.0
	actor.stats.wetness = 0.0
	for i in range(3):
		rain_tick(world)
	check(actor._rain_wetting,
		"Quien no está a bordo se moja aunque coincida con la columna del camarote")
	actor.begin_rowing(ship)
	ship.occupant = 1
	ship.occupant_standing = true

	# Durmiente en litera: posición dentro del camarote, protegido.
	place_aboard(actor, ship, bunk_local + Vector3(0, 0.4, 0))
	actor.wetness = 0.0
	actor.stats.wetness = 0.0
	for i in range(3):
		rain_tick(world)
	check(not actor._rain_wetting,
		"El durmiente en la litera no se moja con la lluvia")

	# En cubierta por delante del camarote sí llueve.
	place_aboard(actor, ship, bow_local)
	for i in range(3):
		rain_tick(world)
	check(actor._rain_wetting,
		"En la proa descubierta la lluvia sigue mojando")

	# --- B. La caseta cuenta como refugio térmico en el tick de stats.
	check(world.has_method("_player_aboard_weather_cover"),
		"Main expone la consulta de refugio a bordo")
	if world.has_method("_player_aboard_weather_cover"):
		place_aboard(actor, ship, galley_local)
		var cover_in: bool = world._player_aboard_weather_cover()
		place_aboard(actor, ship, helm_local)
		var cover_helm: bool = world._player_aboard_weather_cover()
		check(cover_in and not cover_helm,
			"El refugio térmico distingue camarote y pozo")

	# --- C. La cocina encendida aporta calor dentro del camarote.
	check(ship.has_method("galley_heat_at"),
		"El Aurora expone el calor de su cocina")
	check(world.has_method("_apply_galley_heat_effect"),
		"Main aplica el calor de la cocina al personaje")
	if not (ship.has_method("galley_heat_at") and world.has_method("_apply_galley_heat_effect")):
		print("CruiserClimateRegression errors=%d" % errors)
		quit(1)
		return

	# Cocina apagada: sin calor.
	place_aboard(actor, ship, galley_local)
	actor.stats.body_temperature = 35.5
	for i in range(20):
		world._apply_galley_heat_effect(actor, 0.1)
	check(is_equal_approx(actor.stats.body_temperature, 35.5),
		"Con la cocina apagada no hay aporte de calor")

	# Encender la cocina con un pez crudo. El cocinero se coloca en el pasillo
	# junto a los fogones; el interior de la encimera no es caminable.
	var cook_local := Vector3(.10, ship.CABIN_SOLE, 1.7)
	actor.inventory.add_item(preload("res://scripts/Item.gd").create("Pez crudo", "food", .55, 1, 24.0))
	ship._stand_offset = cook_local
	actor._boat_local_offset = Vector2(cook_local.x, cook_local.z)
	place_aboard(actor, ship, cook_local)
	check(ship.use_galley(1), "La cocina acepta el pez crudo junto a los fogones")
	check(ship._station_action == "galley", "Los fogones quedan encendidos durante la cocción")

	var heat_factor: float = ship.galley_heat_at(actor.global_position) if ship.has_method("galley_heat_at") else 0.0
	check(heat_factor > 0.5, "Junto a los fogones el factor de calor es alto: %.2f" % heat_factor)
	actor.stats.body_temperature = 35.5
	for i in range(20):
		world._apply_galley_heat_effect(actor, 0.1)
	check(actor.stats.body_temperature > 35.55,
		"Cocinando, el cuerpo gana temperatura dentro del camarote")

	# El calor tiene techo: nunca sobrepasa el límite de la estufa.
	actor.stats.body_temperature = 37.9
	for i in range(30):
		world._apply_galley_heat_effect(actor, 0.1)
	check(actor.stats.body_temperature <= 38.0,
		"El calor de la cocina queda acotado: %.2f" % actor.stats.body_temperature)

	# En el pozo, fuera del camarote, la cocina no calienta.
	place_aboard(actor, ship, helm_local)
	actor.stats.body_temperature = 35.5
	for i in range(20):
		world._apply_galley_heat_effect(actor, 0.1)
	check(is_equal_approx(actor.stats.body_temperature, 35.5),
		"En el pozo no llega el calor de la cocina")

	# La litera de proa recibe algo de calor (aire del camarote).
	place_aboard(actor, ship, bunk_local + Vector3(0, 0.4, 0))
	var bunk_heat: float = ship.galley_heat_at(actor.global_position)
	check(bunk_heat > 0.05 and bunk_heat < heat_factor,
		"En la litera llega parte del calor: %.2f" % bunk_heat)

	# Al terminar la cocción se apagan los fogones.
	place_aboard(actor, ship, galley_local)
	await finish_station(ship)
	check(ship.galley_heat_at(actor.global_position) <= 0.0,
		"Terminada la cocción la cocina deja de calentar")

	print("CruiserClimateRegression errors=%d" % errors)
	quit(int(errors > 0))
