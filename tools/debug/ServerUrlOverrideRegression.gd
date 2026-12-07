extends SceneTree

# Verifica el override de la URL del servidor oficial y el bind LAN:
# - por defecto la URL oficial es el wss público vía Cloudflare
# - LD_SERVER_URL la sustituye (las sesiones cloud la usan para ir por LAN)
# - solo se aceptan valores ws:// o wss:// (uno malformado no debe romper el cliente)
# - lanzado con `--server-url ws://...` la var estática ya nace sustituida
# Ejecutar dos veces: sin argumentos y con `--server-url ws://192.0.2.1:8081`.

func _init() -> void:
	var failures: Array = []
	var nm = load("res://scripts/NetworkManager.gd")

	# Estado inicial del entorno de pruebas.
	var prev := OS.get_environment("LD_SERVER_URL")

	OS.set_environment("LD_SERVER_URL", "")
	var url: String = nm.OFFICIAL_SERVER_URL
	var cli := false
	for src in [OS.get_cmdline_args(), OS.get_cmdline_user_args()]:
		if src.find("--server-url") >= 0:
			cli = true
	if not cli and url != "wss://servidor.cronicasdesupervivencia.com":
		failures.append("sin override la URL debe ser el wss público, es %s" % url)
	if cli and url != "ws://192.0.2.1:8081":
		failures.append("con --server-url la var estática debe ser el override, es %s" % url)

	# LD_SERVER_URL acepta ws:// y wss://. Estas comprobaciones solo aplican sin
	# --server-url en la línea de comandos: el argumento explícito de un arranque
	# siempre tiene prioridad sobre el entorno.
	if not cli:
		OS.set_environment("LD_SERVER_URL", "ws://192.168.1.23:8081")
		if nm._load_official_url() != "ws://192.168.1.23:8081":
			failures.append("LD_SERVER_URL ws:// no aplicado: %s" % nm._load_official_url())
		OS.set_environment("LD_SERVER_URL", "wss://ejemplo.lan/ws")
		if nm._load_official_url() != "wss://ejemplo.lan/ws":
			failures.append("LD_SERVER_URL wss:// no aplicado: %s" % nm._load_official_url())

		# Valores malformados no sustituyen: un cliente roto sería peor que el rodeo.
		for bad in ["", "192.168.1.23:8081", "http://x", "  ftp://x  "]:
			OS.set_environment("LD_SERVER_URL", bad)
			if nm._load_official_url() != "wss://servidor.cronicasdesupervivencia.com":
				failures.append("valor malformado '%s' no debe aplicarse" % bad)
	else:
		# Con CLI presente, el entorno no puede ganar: prioridad del arranque explícito.
		OS.set_environment("LD_SERVER_URL", "ws://192.168.1.23:8081")
		if nm._load_official_url() != "ws://192.0.2.1:8081":
			failures.append("--server-url debe tener prioridad sobre LD_SERVER_URL")

	# --server-url tiene prioridad sobre el entorno cuando ambos existen: lo
	# cubre el arranque con cli; aquí solo se restaura el entorno original.
	OS.set_environment("LD_SERVER_URL", prev)

	# Parseo de argumentos con valor: _arg_value encuentra la bandera y devuelve
	# el siguiente token, tanto en args de engine como de usuario.
	var inst = nm.new()
	if inst._arg_value("--server-bind-no-existe") != "":
		failures.append("_arg_value de bandera ausente debe ser vacío")
	inst.free()

	if failures.is_empty():
		print("SERVER_URL_OVERRIDE_OK")
	else:
		for f in failures:
			printerr("FAIL: ", f)
	quit(1 if failures else 0)
