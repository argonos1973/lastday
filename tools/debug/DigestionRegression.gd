extends SceneTree

# Regression: digestion differs by food — meat/fish satiate longest, canned
# stew middling, mushrooms/fruit briefly; stomach state survives save/load.

var failures := 0

func check(ok: bool, msg: String) -> void:
	if ok:
		print("PASS: ", msg)
	else:
		failures += 1
		print("FAIL: ", msg)

func fed_stats(food: String, portion := 1.0) -> SurvivalStats:
	var st := SurvivalStats.new()
	st.hunger = 100.0
	st.add_food_to_stomach(food, portion)
	return st

func hunger_after(st: SurvivalStats, seconds: float) -> float:
	var t := 0.0
	while t < seconds:
		st.tick(0.5, false, 20.0, false, 0.0, false, false, false)
		t += 0.5
	return st.hunger

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	# Clasificacion coherente con lo que pide el diseno.
	var meat := SurvivalStats.food_digestion("Carne asada en palo")
	var fish := SurvivalStats.food_digestion("Pescado asado")
	var stew := SurvivalStats.food_digestion("Lata de guiso abierta")
	var mush := SurvivalStats.food_digestion("Seta amanita")
	var fruit := SurvivalStats.food_digestion("Naranja")
	check(float(meat["rate"]) < float(stew["rate"]) and float(stew["rate"]) < float(mush["rate"]),
		"digestion speed ordered: meat < stew < mushroom")
	check(float(meat["bulk"]) > float(stew["bulk"]) and float(stew["bulk"]) > float(fruit["bulk"]),
		"stomach fill ordered: meat > stew > fruit")
	check(fish == meat or (float(fish["rate"]) == float(meat["rate"]) and float(fish["bulk"]) == float(meat["bulk"])),
		"fish digests as slowly as meat")

	# Hambre en reposo tras 5 minutos con cada comida: la carne apenas pierde,
	# la seta ya deja caer el hambre casi al ritmo normal.
	var h_meat := hunger_after(fed_stats("Carne asada en palo"), 300.0)
	var h_stew := hunger_after(fed_stats("Lata de guiso abierta", 0.5), 300.0)
	var h_mush := hunger_after(fed_stats("Seta amanita"), 300.0)
	check(h_meat > h_stew and h_stew > h_mush,
		"after 5 min: meat %.1f > stew %.1f > mushroom %.1f" % [h_meat, h_stew, h_mush])
	check(h_meat > 97.0, "meat still satiating at 5 min (%.1f)" % h_meat)

	# A los 30 minutos la carne sigue protegiendo; la seta hace mucho que paso.
	var h_meat30 := hunger_after(fed_stats("Carne asada en palo"), 1800.0)
	var h_mush30 := hunger_after(fed_stats("Seta amanita"), 1800.0)
	check(h_meat30 - h_mush30 > 20.0,
		"meat still protects at 30 min while mushroom long gone (%.1f vs %.1f)" % [h_meat30, h_mush30])

	# El ritmo ponderado no se reinicia al comer algo ligero encima del guiso.
	var st2 := SurvivalStats.new()
	st2.add_food_to_stomach("Carne asada en palo")
	var rate_after_meat := st2.stomach_rate
	st2.add_food_to_stomach("Naranja")
	check(st2.stomach_rate < 0.02 and st2.stomach_rate >= rate_after_meat,
		"fruit on top of meat does not reset digestion (rate %.4f)" % st2.stomach_rate)

	# Capacidad del estomago limitada.
	var st3 := SurvivalStats.new()
	for i in 5:
		st3.add_food_to_stomach("Carne asada en palo")
	check(st3.stomach <= SurvivalStats.STOMACH_CAPACITY + 0.01, "stomach capped at capacity")

	# El hambre cae normal a estomago vacio (sin comer nada).
	var st4 := SurvivalStats.new()
	st4.hunger = 100.0
	var before := st4.hunger
	hunger_after(st4, 300.0)
	check(before - st4.hunger > 5.0, "without eating, hunger decays normally")

	# Persistencia.
	var st5 := SurvivalStats.new()
	st5.add_food_to_stomach("Lata de guiso abierta")
	var d := st5.to_dict()
	var st6 := SurvivalStats.new()
	st6.from_dict(d)
	check(absf(st6.stomach - st5.stomach) < 0.01 and absf(st6.stomach_rate - st5.stomach_rate) < 0.001,
		"stomach state survives save/load")

	if failures == 0:
		print("DigestionRegression: ALL PASS")
	else:
		print("DigestionRegression: %d FAILURES" % failures)
	quit(1 if failures > 0 else 0)
