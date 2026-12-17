extends SceneTree

# WeatherLifecycleRegression — el ciclo de vida de la observación
# meteorológica autoritativa en NetworkManager.
#
# La observación la publica un cliente con datos reales y se renueva cada
# ~60 s mientras juega. Si el publicador se va y nadie la refresca, el mundo
# no puede quedarse congelado para siempre en esa foto (una lluvia fría real
# de diciembre seguía empapando a los bots horas después de cerrar la
# sesión): pasado el margen de silencio, el servidor vuelve al clima
# sintético y cualquier cliente puede tomar el relevo.

const NetworkManagerScript = preload("res://scripts/NetworkManager.gd")

var failures := 0

func check(ok: bool, message: String) -> void:
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		print("FAIL: ", message)

func _initialize() -> void:
	call_deferred("run")

func _obs(age_seconds: float) -> Dictionary:
	# Simula una observación aceptada hace age_seconds: pasa por el mismo
	# saneador que la red y luego retrocede su sello de tiempo.
	var clean: Dictionary = NetworkManagerScript._sanitize_weather_observation({
		"weather_code": 61, "temperature": 4.0, "rain": 1.5, "snow": 0.0,
		"cloud_cover": 0.9, "wind_speed": 12.0, "wind_direction": 220.0})
	clean["updated_at"] = Time.get_unix_time_from_system() - age_seconds
	return clean

func _pump(net: Node, seconds: float) -> void:
	# Avanza el escaneo periódico como haría el bucle principal.
	var step := 0.5
	var elapsed := 0.0
	while elapsed < seconds:
		net._process(step)
		elapsed += step

func run() -> void:
	

	# 1) Observación fresca: no caduca.
	var net: Node = NetworkManagerScript.new()
	root.add_child(net)
	net.is_host = true
	net.authoritative_weather = _obs(30.0)
	net._weather_source_peer = 77
	_pump(net, 20.0)
	check(not net.authoritative_weather.is_empty(), "observación fresca se conserva")
	check(net._weather_source_peer == 77, "publicador fresco conserva el monopolio")
	net.free()

	# 2) Observación obsoleta: caduca y libera el monopolio.
	net = NetworkManagerScript.new()
	root.add_child(net)
	net.is_host = true
	net.authoritative_weather = _obs(NetworkManagerScript.WEATHER_STALE_SECONDS + 60.0)
	net._weather_source_peer = 77
	_pump(net, 20.0)
	check(net.authoritative_weather.is_empty(), "observación obsoleta caduca")
	check(net._weather_source_peer == 0, "el publicador silencioso pierde el monopolio")
	net.free()

	# 3) Tras caducar, otro cliente puede publicar (el servidor vuelve al
	# clima real en cuanto alguien con datos frescos juega).
	net = NetworkManagerScript.new()
	root.add_child(net)
	net.is_host = true
	net.authoritative_weather = _obs(NetworkManagerScript.WEATHER_STALE_SECONDS + 60.0)
	net._weather_source_peer = 77
	_pump(net, 20.0)
	net._accept_weather_observation({
		"weather_code": 3, "temperature": 15.0, "rain": 0.0, "snow": 0.0,
		"cloud_cover": 0.5, "wind_speed": 4.0, "wind_direction": 90.0}, 88)
	check(not net.authoritative_weather.is_empty(), "nuevo publicador toma el relevo tras caducar")
	check(net._weather_source_peer == 88, "el relevo queda registrado")
	net.free()

	# 4) Mientras el publicador sigue activo, otro cliente no puede imponer
	# su clima (sin carreras entre geolocalizaciones distintas).
	net = NetworkManagerScript.new()
	root.add_child(net)
	net.is_host = true
	net.authoritative_weather = _obs(10.0)
	net._weather_source_peer = 77
	net._accept_weather_observation({
		"weather_code": 0, "temperature": 25.0, "rain": 0.0, "snow": 0.0,
		"cloud_cover": 0.1, "wind_speed": 1.0, "wind_direction": 0.0}, 88)
	check(net._weather_source_peer == 77, "un segundo cliente no desbanca al publicador activo")
	check(is_equal_approx(float(net.authoritative_weather.get("temperature", 0.0)), 4.0), "la observación activa no se sobrescribe")
	net.free()

	# 5) La desconexión del publicador libera el monopolio (comportamiento
	# ya existente: no debe romperse con la caducidad).
	net = NetworkManagerScript.new()
	root.add_child(net)
	net.is_host = true
	net.authoritative_weather = _obs(10.0)
	net._weather_source_peer = 77
	net._on_peer_disconnected(77)
	check(net._weather_source_peer == 0, "la desconexión del publicador libera el monopolio")
	check(not net.authoritative_weather.is_empty(), "la última observación sobrevive a la desconexión (gracia)")
	net.free()

	# 6) Justo en el límite todavía no caduca (sin parpadeo por redondeo).
	net = NetworkManagerScript.new()
	root.add_child(net)
	net.is_host = true
	net.authoritative_weather = _obs(NetworkManagerScript.WEATHER_STALE_SECONDS - 30.0)
	_pump(net, 20.0)
	check(not net.authoritative_weather.is_empty(), "observación dentro de la gracia se conserva")
	net.free()

	print("WeatherLifecycleRegression errors=", failures)
	quit(1 if failures > 0 else 0)
