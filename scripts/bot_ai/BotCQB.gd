extends RefCounted
## Capa de combate en espacios cerrados (CQB) sobre la cascada reactiva existente.
##
## No es un segundo planificador ni un motor de navegación: modula velocidad,
## postura, distancias de enfrentamiento y objetivos de movimiento cuando el
## bot o su amenaza están dentro de un edificio, reutilizando la cobertura
## balística, la inteligencia de enemigos, los waypoints de interior y la
## retirada del SurvivorBotManager. Fuera de edificios no cuesta nada: la
## relevancia se evalúa con sondeos analíticos cacheados.
##
## Estados (b["_cqb"]["state"]):
##   ""        inactivo — sin coste ni efecto
##   alert     amenaza percibida dentro (oída/comunicada/disparo) sin contacto visual
##   engage    contacto visual en interior — enfrentamiento adaptado
##   search    desplazamiento metódico hacia la última posición conocida interior
##   withdraw  ruptura de contacto hacia el exterior por rutas válidas
##   hide      ocultación interior en silencio (desarmado/herido/prudente)
##   hold      defensa de una posición interior cubierta (valiente, acorralado)
##
## El estado se reevalúa cada tick con histéresis corta: nunca queda clavado.
## Las emergencias vitales no se tocan aquí — la cascada de _tick_bot ya las
## resuelve ANTES de llegar al combate (frío, sangrado, agua, depredadores),
## así que interrumpen el CQB de forma natural. Los planes estratégicos se
## suspenden solos porque la activación de CQB implica las mismas señales
## (enemigo percibido, huida, ocultación) que BotInterruptionManager ya lee.

const ST_INACTIVE := ""
const ST_ALERT := "alert"
const ST_ENGAGE := "engage"
const ST_SEARCH := "search"
const ST_WITHDRAW := "withdraw"
const ST_HIDE := "hide"
const ST_HOLD := "hold"

# Cadencia del sondeo interior (analítico, sin raycasts): 2 Hz es de sobra
# para la envolvente; las decisiones finas las siguen gobernando los raycasts
# de visión ya existentes en la cascada de combate.
const PROBE_SEC := 0.5
# Sin pistas frescas durante este tiempo el estado se disuelve solo — no hay
# alertas permanentes. La personalidad lo escala (el agresivo insiste más).
const CLUE_FADE_SEC := 6.0
# Distancia a la que un edificio ocupado por la amenaza "arrastra" al bot que
# está fuera: dentro de ese anillo el combate es de cercanías aunque el bot
# aún no haya entrado.
const DRAG_RANGE := 26.0
# Velocidades interiores: avance deliberado en espacio no controlado,
# persecución con contacto visual, retirada con miedo.
const ADVANCE_SPEED := 3.2
const VISUAL_SPEED := 5.6
const WITHDRAW_SPEED := 5.0
# Amplitud del paso lateral de combate en estancias — en campo abierto es 2.4.
const TIGHT_STEP := 1.05
# Por debajo de esta distancia un fusil largo no se puede manejar: melee.
const LONG_GUN_MIN_SPACE := 2.1

static func st(b: Dictionary) -> Dictionary:
	var c: Dictionary = b.get("_cqb", {})
	if c.is_empty():
		c = {"state": ST_INACTIVE, "since_msec": 0, "reason": "", "threat_key": "",
			"end_reason": "", "end_msec": 0, "nav_blocks": 0, "withdraw_reason": "",
			"kind": "", "clue_msec": 0, "probe_t": 0.0, "probe": {}}
		b["_cqb"] = c
	return c

static func active(b: Dictionary) -> bool:
	return str((b.get("_cqb", {}) as Dictionary).get("state", ST_INACTIVE)) != ST_INACTIVE

# Sondeo interior cacheado: dentro/fuera, tipo de estructura y si es estrecha.
# Todo es analítico (rectas, Rect2, listas de bloqueos) — cero raycasts.
static func probe(mgr, b: Dictionary) -> Dictionary:
	var c := st(b)
	var now := float(Time.get_ticks_msec()) / 1000.0
	var cached: Dictionary = c.get("probe", {})
	var proxy: Node3D = b.get("proxy")
	# La caché muere por tiempo Y por desplazamiento: un bot que cruza un
	# vano o reaparece en otro sitio no puede heredar el "dentro" de donde
	# estaba antes — medio metro de movimiento invalida el sondeo.
	if not cached.is_empty() and now - float(c.get("probe_t", 0.0)) < PROBE_SEC and proxy != null and is_instance_valid(proxy) 			and proxy.global_position.distance_to(c.get("probe_pos", Vector3.INF)) < 0.6:
		return cached
	var out := {"inside": false, "kind": "", "tight": false, "multi_floor": false}
	if proxy != null and is_instance_valid(proxy):
		var pos: Vector3 = proxy.global_position
		out = probe_at(mgr, pos)
		c["probe_pos"] = pos
	c["probe"] = out
	c["probe_t"] = now
	c["kind"] = str(out.get("kind", ""))
	return out

static func probe_at(mgr, pos: Vector3) -> Dictionary:
	var out := {"inside": false, "kind": "", "tight": false, "multi_floor": false}
	if not mgr._is_in_any_building_3d(pos):
		return out
	out["inside"] = true
	out["tight"] = true
	if mgr._find_city_building_for_pos(pos, 0.35) >= 0:
		out["kind"] = "city"
		out["multi_floor"] = true
	elif mgr._is_in_clock_tower(pos, 0.35):
		out["kind"] = "tower"
		out["multi_floor"] = true
	elif not mgr._bot_tower_at(pos).is_empty():
		out["kind"] = "watchtower"
	elif preload("res://scripts/EastCoast.gd").station_contains(pos, 0.2):
		out["kind"] = "station"
	elif not mgr._bot_tent_at(pos, 0.05).is_empty():
		out["kind"] = "tent"
	else:
		out["kind"] = "house"
	return out

# ¿Es relevante el CQB para este enfrentamiento? El bot dentro, o la amenaza
# dentro y el bot en el anillo de arrastre (asaltando o asediando el edificio).
static func relevance(mgr, b: Dictionary, threat_pos: Vector3) -> bool:
	var pr := probe(mgr, b)
	if bool(pr.get("inside", false)):
		return true
	if threat_pos == Vector3.INF:
		return false
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy):
		return false
	if proxy.global_position.distance_to(threat_pos) > DRAG_RANGE:
		return false
	return bool(probe_at(mgr, threat_pos).get("inside", false))

static func _begin(b: Dictionary, state: String, reason: String, threat_key: String) -> void:
	var c := st(b)
	if str(c.get("state", ST_INACTIVE)) == state and str(c.get("threat_key", "")) == threat_key:
		c["clue_msec"] = Time.get_ticks_msec()
		return
	if str(c.get("state", ST_INACTIVE)) == ST_INACTIVE:
		c["since_msec"] = Time.get_ticks_msec()
		c["reason"] = reason
		c["nav_blocks"] = 0
		c["withdraw_reason"] = ""
	c["state"] = state
	c["threat_key"] = threat_key
	c["clue_msec"] = Time.get_ticks_msec()

static func end(mgr, b: Dictionary, reason: String) -> void:
	var c: Dictionary = b.get("_cqb", {})
	if c.is_empty() or str(c.get("state", ST_INACTIVE)) == ST_INACTIVE:
		return
	var prev_state := str(c.get("state", ST_INACTIVE))
	c["end_reason"] = reason
	c["end_msec"] = Time.get_ticks_msec()
	c["state"] = ST_INACTIVE
	c["threat_key"] = ""
	c.erase("hide_goal")
	c.erase("hide_goal_until")
	c.erase("exit_goal")
	c.erase("exit_goal_until")
	var proxy: Node3D = b.get("proxy")
	if proxy != null and is_instance_valid(proxy) and mgr != null and mgr.has_method("record_bot_event"):
		mgr.record_bot_event(int(b.get("bot_id", 0)), "cqb_end", "", str(c.get("kind", "")), proxy.global_position, "%s/%s" % [reason, prev_state])
	b["_cqb_tight"] = false

# Decaimiento por tick: sin pistas frescas el estado muere solo. Lo llaman los
# temporizadores de _tick_bot — barato, una comparación.
static func decay(mgr, b: Dictionary, delta: float) -> void:
	var c: Dictionary = b.get("_cqb", {})
	if c.is_empty() or str(c.get("state", ST_INACTIVE)) == ST_INACTIVE:
		return
	var pers: Dictionary = mgr._get_bot_personality(b)
	var fade := CLUE_FADE_SEC * (0.8 + float(pers.get("aggression", 0.3)) * 1.4 + float(pers.get("bravery", 0.5)) * 0.5)
	if float(Time.get_ticks_msec() - int(c.get("clue_msec", 0))) / 1000.0 > fade:
		end(mgr, b, "threat_faded")
		return
	# Salir del edificio sin contacto visual cierra la capa: fuera manda la
	# lógica de campo abierto. La retirada en curso sí continúa hasta pisar
	# fuera — es su objetivo.
	var state := str(c.get("state", ST_INACTIVE))
	if state != ST_WITHDRAW:
		var pr: Dictionary = c.get("probe", {})
		if not bool(pr.get("inside", false)) and state in [ST_ALERT, ST_SEARCH, ST_HIDE, ST_HOLD]:
			var foe: Node3D = mgr._sensed_node(b, "_s_foe")
			if foe == null:
				end(mgr, b, "exited_building")

# ---------------------------------------------------------------------------
# Percepción acústica realista
# ---------------------------------------------------------------------------

# Atenuación de sonido entre dos posiciones: muros exteriores, tabiques,
# puertas cerradas y losas entre plantas. Analítico y barato — se evalúa por
# evento sonoro o por escaneo de sentidos (~5 Hz), nunca por frame.
static func hearing_mult(mgr, a: Vector3, bp: Vector3) -> float:
	var a_in: bool = mgr._is_in_any_building_3d(a)
	var b_in: bool = mgr._is_in_any_building_3d(bp)
	if not a_in and not b_in:
		return 1.0
	var mult := 1.0
	if a_in and b_in:
		# Mismo edificio o edificios distintos: si el test de muros cruza,
		# hay al menos un tabique/cerramiento en el camino.
		if mgr._wall_between(a, bp):
			mult *= 0.5
	else:
		# Cruce de envolvente interior/exterior: el cerramiento corta mucho,
		# y más si la puerta de la vivienda está cerrada.
		mult *= 0.45
		if mgr._wall_between(a, bp):
			mult *= 0.75
		if closed_door_muffle(mgr, a if a_in else bp):
			mult *= 0.7
	# Losas entre plantas: cada 3.6 m de separación vertical dentro de
	# edificios amortigua fuerte (madera/vigas, no aire libre).
	var floors := absf(a.y - bp.y) / 3.6
	if floors >= 0.6 and (a_in or b_in):
		mult *= pow(0.5, minf(floors, 2.5))
	return clampf(mult, 0.08, 1.0)

# La puerta cerrada de una casa del pueblo o edificio de ciudad amortigua lo
# que entra y sale por ella. Solo se evalúa para el punto interior del par.
static func closed_door_muffle(mgr, inside_pos: Vector3) -> bool:
	var world = mgr.world
	if world == null:
		return false
	var cb: int = mgr._find_city_building_for_pos(inside_pos, 0.4)
	if cb >= 0:
		return not mgr._is_city_building_door_open(cb, Vector3.INF)
	if "wildlife_blockers" in world:
		for blk in world.wildlife_blockers:
			if not (blk is Dictionary) or not (blk as Dictionary).has("house_bounds") \
					or int((blk as Dictionary).get("city_building_index", -1)) >= 0:
				continue
			var hb: Rect2 = (blk as Dictionary)["house_bounds"]
			if hb.grow(0.3).has_point(Vector2(inside_pos.x, inside_pos.z)):
				if world.has_method("_check_door_open"):
					return not bool(world._check_door_open((blk as Dictionary).get("door", null), blk))
				return not bool((blk as Dictionary).get("door_open", false))
	return false

# Radio efectivo de escucha: el radio base del evento/sentido multiplicado
# por la atenuación del camino. Lo usan notify_sound_event y la escucha
# continua de pasos.
static func effective_radius(mgr, listener: Vector3, source: Vector3, base: float) -> float:
	return base * hearing_mult(mgr, listener, source)

# ---------------------------------------------------------------------------
# Movimiento y postura interiores
# ---------------------------------------------------------------------------

# Paso lateral de combate acotado a la estancia: el valor de campo abierto
# (2.4 m) atraviesa paredes y muebles en una casa de 7-9 m.
static func combat_step_amplitude(b: Dictionary) -> float:
	return TIGHT_STEP if bool(b.get("_cqb_tight", false)) else 2.4

# Velocidad de avance/pursuit en interior: deliberada sin contacto visual
# (espacio no controlado), rápida con el enemigo a la vista en la estancia.
static func advance_speed(b: Dictionary, has_visual: bool) -> float:
	return VISUAL_SPEED if has_visual else ADVANCE_SPEED

# ¿Se puede manejar un arma larga aquí? Por debajo de LONG_GUN_MIN_SPACE un
# fusil no tiene recorrido: el cuerpo a cuerpo es la opción realista.
static func long_gun_fits(dist: float) -> bool:
	return dist >= LONG_GUN_MIN_SPACE

# Objetivo de salida para la retirada interior: un punto fuera del edificio
# en la dirección contraria a la amenaza. _move_bot_towards lo enruta por
# puertas/escaleras reales con la lógica de waypoints ya existente — aquí no
# se navega, solo se elige el destino. Histéresis: conservar la salida elegida
# mientras siga siendo válida evita la oscilación de decisiones.
static func withdraw_goal(mgr, b: Dictionary, threat_pos: Vector3) -> Vector3:
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy):
		return Vector3.INF
	var c := st(b)
	var cur := proxy.global_position
	var prev: Vector3 = c.get("exit_goal", Vector3.INF)
	if prev != Vector3.INF and Time.get_ticks_msec() < int(c.get("exit_goal_until", 0)) \
			and not mgr._is_goal_blacklisted(b, prev):
		return prev
	var away := cur - threat_pos
	away.y = 0.0
	if away.length_squared() < 0.01:
		away = Vector3.FORWARD
	away = away.normalized()
	# Candidatos: huida directa y dos desviaciones — la puerta puede quedar
	# tras un tabique en cualquiera de las tres; la primera alcanzable gana.
	var best := Vector3.INF
	for ang in [0.0, 0.7, -0.7]:
		var dir := away.rotated(Vector3.UP, ang)
		var cand := cur + dir * 14.0
		cand.y = mgr._ground_y(cand.x, cand.z, cur.y)
		if absf(cand.y - cur.y) > 2.2:
			continue
		if mgr._is_goal_blacklisted(b, cand):
			continue
		best = cand
		break
	if best == Vector3.INF:
		best = cur + away * 14.0
	c["exit_goal"] = best
	c["exit_goal_until"] = Time.get_ticks_msec() + 4000
	return best

# Escondite interior acotado al edificio: como la cobertura balística pero
# rechazando posiciones fuera de la envolvente (esconderse "detrás del muro"
# no puede ser salir de la casa). Devuelve INF si no hay rincón válido.
static func hide_spot(mgr, b: Dictionary, threat_pos: Vector3) -> Vector3:
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy):
		return Vector3.INF
	var origin := proxy.global_position
	var away := origin - threat_pos
	away.y = 0.0
	away = away.normalized() if away.length_squared() > 0.01 else Vector3.RIGHT
	for radius in [1.6, 2.6, 3.8]:
		for angle in [0.0, 0.6, -0.6, 1.2, -1.2, 1.8, -1.8, PI]:
			var point: Vector3 = origin + away.rotated(Vector3.UP, angle) * radius
			point.y = mgr._ground_y(point.x, point.z, origin.y)
			if absf(point.y - origin.y) > 0.9 or mgr._is_goal_blacklisted(b, point):
				continue
			# Debe seguir dentro del edificio y romper la línea con la amenaza.
			if not mgr._is_in_any_building_3d(point):
				continue
			if mgr._is_step_blocked(origin, point) or mgr._has_clear_shot(threat_pos, point):
				continue
			return point
	return Vector3.INF

# Posición de defensa interior (hold): cubierta respecto a la aproximación de
# la amenaza pero dentro del edificio, con la línea rota solo desde la pista,
# no necesariamente lejos. Reutiliza el escondite — la diferencia es de
# actitud (arma lista, sin huida), no de geometría.
static func hold_spot(mgr, b: Dictionary, threat_pos: Vector3) -> Vector3:
	return hide_spot(mgr, b, threat_pos)

# ¿La amenaza corta el camino a la salida? Si está entre el bot y el exterior
# la retirada lo cruzaría — entonces toca ocultarse o defenderse.
static func threat_blocks_exit(mgr, b: Dictionary, threat_pos: Vector3) -> bool:
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy):
		return false
	var cur := proxy.global_position
	var to_threat := threat_pos - cur
	to_threat.y = 0.0
	var exit_goal := withdraw_goal(mgr, b, threat_pos)
	if exit_goal == Vector3.INF:
		return false
	var to_exit := exit_goal - cur
	to_exit.y = 0.0
	if to_threat.length_squared() < 0.01 or to_exit.length_squared() < 0.01:
		return false
	# Amenaza en el semicírculo de salida y más cerca que la propia salida.
	return to_threat.normalized().dot(to_exit.normalized()) > 0.35 \
		and to_threat.length() < to_exit.length() + 2.0

# ---------------------------------------------------------------------------
# Máquina de estados — llamadas desde la cascada de combate del manager
# ---------------------------------------------------------------------------

# Anotación de activación desde el escaneo de sentidos: deja constancia de la
# fuente de percepción para el monitor aunque el tick de movimiento aún no
# haya corrido. No mueve nada.
static func note_threat(b: Dictionary, src: String, threat_key: String) -> void:
	var c := st(b)
	c["clue_msec"] = Time.get_ticks_msec()
	if str(c.get("state", ST_INACTIVE)) == ST_INACTIVE:
		c["since_msec"] = Time.get_ticks_msec()
		c["reason"] = src
		c["state"] = ST_ALERT
		c["threat_key"] = threat_key
		c["nav_blocks"] = 0

# Enfrentamiento con enemigo percibido en interior. Devuelve true cuando la
# capa toma el tick (siempre que sea relevante); el disparo/punteria siguen
# siendo los de _engage_foe — aquí se decide postura, ritmo y objetivo de
# movimiento.
static func engagement_tick(mgr, b: Dictionary, foe: Node3D, delta: float) -> bool:
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy) or foe == null or not is_instance_valid(foe):
		return false
	var fpos: Vector3 = foe.global_position
	if not relevance(mgr, b, fpos):
		# Combate de campo abierto: ninguna cota interior puede quedar pegada.
		b["_cqb_tight"] = false
		return false
	var key: String = mgr._actor_persist_key(mgr._peer_id_for_actor(foe))
	var vis: bool = mgr._bot_clear_to_actor(proxy.global_position, foe)
	var pr := probe(mgr, b)
	b["_cqb_tight"] = bool(pr.get("tight", false))
	var c := st(b)
	if bool(pr.get("inside", false)):
		c["kind"] = str(pr.get("kind", ""))
	c["clue_msec"] = Time.get_ticks_msec()

	# Marcaje del estado: el movimiento fino lo ejecuta _engage_foe con las
	# cotas que aquí se activan. Con visual es enfrentamiento; sin visual es
	# aproximación a la última posición conocida (jamás la posición viva del
	# nodo — la lectura de pista dentro de _engage_foe lo garantiza).
	if vis:
		_begin(b, ST_ENGAGE, "seen", key)
	else:
		_begin(b, ST_SEARCH, str(c.get("reason", "heard")) if str(c.get("state", "")) != ST_INACTIVE else "heard", key)
	return true

# Retirada interior adaptada: sustituye a la serpentina de campo abierto.
# Fuera del edificio devuelve false y la evasión normal retoma el mando.
static func withdraw_tick(mgr, b: Dictionary, threat_pos: Vector3, delta: float, reason: String) -> bool:
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy):
		return false
	var pr := probe(mgr, b)
	var inside := bool(pr.get("inside", false))
	# Fuera del edificio la retirada es de campo abierto: aquí solo se cubre
	# la fuga interior — cruzar el umbral es su meta, no su punto de partida.
	if not inside:
		if str((b.get("_cqb", {}) as Dictionary).get("state", "")) == ST_WITHDRAW:
			end(mgr, b, "exited_building")
		return false
	var key := str((b.get("_cqb", {}) as Dictionary).get("threat_key", ""))
	_begin(b, ST_WITHDRAW, str((b.get("_cqb", {}) as Dictionary).get("reason", "seen")) if key != "" else "seen", key)
	var c := st(b)
	if str(c.get("withdraw_reason", "")).is_empty():
		c["withdraw_reason"] = reason
	b["crouching"] = false
	proxy.set_meta("crouching", false)
	var goal := withdraw_goal(mgr, b, threat_pos)
	if goal == Vector3.INF:
		return false
	mgr._move_bot_towards(b, goal, WITHDRAW_SPEED, delta, "run")
	# Ya fuera del edificio: la capa se cierra y la evasión de campo abierto
	# (serpentina) retoma el mando en el próximo tick.
	if not mgr._is_in_any_building_3d(proxy.global_position):
		end(mgr, b, "exited_building")
	return true

# Ocultación o defensa interior para quien no puede/no debe huir: el herido,
# el desarmado o el prudente. Devuelve true si toma el tick.
static func conceal_tick(mgr, b: Dictionary, threat_pos: Vector3, delta: float, brave_stand: bool) -> bool:
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy):
		return false
	if not bool(probe(mgr, b).get("inside", false)):
		return false
	var key := str((b.get("_cqb", {}) as Dictionary).get("threat_key", ""))
	# El escondite se cachea unos segundos: barrer 24 candidatos con raycast
	# cada tick es la consulta física más cara de la capa, y un superviviente
	# agazapado no cambia de rincón cada décima de segundo.
	var c0 := st(b)
	var spot: Vector3 = c0.get("hide_goal", Vector3.INF)
	var cached_ok: bool = spot != Vector3.INF and Time.get_ticks_msec() < int(c0.get("hide_goal_until", 0)) 		and not mgr._is_goal_blacklisted(b, spot) and mgr._is_in_any_building_3d(spot) 		and not mgr._has_clear_shot(threat_pos, spot)
	if not cached_ok:
		spot = (hold_spot(mgr, b, threat_pos) if brave_stand else hide_spot(mgr, b, threat_pos))
		if spot != Vector3.INF:
			c0["hide_goal"] = spot
			c0["hide_goal_until"] = Time.get_ticks_msec() + 3500
	if spot == Vector3.INF:
		return false
	_begin(b, ST_HOLD if brave_stand else ST_HIDE, "cornered" if brave_stand else "unarmed", key)
	if proxy.global_position.distance_to(spot) > 0.5:
		b["crouching"] = false
		mgr._move_bot_towards(b, spot, ADVANCE_SPEED, delta, "walk")
	else:
		b["crouching"] = true
		proxy.set_meta("crouching", true)
		mgr._stop_bot_motion(b)
		# La luz delata: linterna y antorcha apagadas como en la vigía nocturna.
		b["flashlight_on"] = false
		b["torch_lit"] = false
		proxy.set_meta("flashlight_on", false)
		proxy.set_meta("torch_lit", false)
	mgr._bot_face_combat_point(b, threat_pos, delta)
	return true

# Alerta sin contacto visual: ruido interior (pasos, puerta, pelea) o pista
# comunicada. Arma en mano, postura según personalidad, orientación a la pista
# y aproximación lenta solo si la valentía y las circunstancias la justifican.
# Devuelve false si no hay nada que hacer y la cascada sigue su curso.
static func alert_tick(mgr, b: Dictionary, delta: float) -> bool:
	var proxy: Node3D = b.get("proxy")
	if proxy == null or not is_instance_valid(proxy):
		return false
	if not bool(probe(mgr, b).get("inside", false)):
		return false
	var now_s := float(Time.get_ticks_msec()) / 1000.0
	var clue: Vector3 = b.get("last_heard_pos", Vector3.INF)
	var fresh := clue != Vector3.INF and float(b.get("last_heard_until", 0.0)) > now_s
	# Los aliados y la tregua vigente no son una amenaza: sus pasos dentro de
	# casa no empuñan el arma de nadie. La ficha de inteligencia (mem) ya va
	# filtrada por hostilidad en origen — solo la pista acústica cruda hay
	# que cribarla aquí.
	var heard_actor := int(b.get("last_heard_actor", 0))
	if fresh and heard_actor > 0:
		var is_friend: bool = heard_actor == int(b.get("team_leader_id", 0)) or heard_actor in mgr._bot_team_ids(b) \
			or (heard_actor == int(b.get("_truce_peer", 0)) and float(b.get("_truce_t", 0.0)) > 0.0)
		if is_friend:
			fresh = false
	var fm: Dictionary = b.get("_foe_mem", {})
	var mem_pos: Vector3 = fm.get("pos", Vector3.INF)
	var mem_fresh := mem_pos != Vector3.INF and Time.get_ticks_msec() - int(fm.get("t", 0)) < 12000
	if not fresh and not mem_fresh:
		return false
	var point := mem_pos if mem_fresh else clue
	# Solo amenazas interiores o en el umbral: un ruido del bosque no activa CQB.
	if not probe_at(mgr, point).get("inside", false) and proxy.global_position.distance_to(point) > 10.0:
		return false
	var threat_key := str(fm.get("key", ""))
	var src := str(fm.get("src", "heard")) if mem_fresh else "heard"
	_begin(b, ST_ALERT, src, threat_key)
	var pers: Dictionary = mgr._get_bot_personality(b)
	var weapon: String = mgr._best_weapon_name(proxy)
	if not weapon.is_empty():
		b["held_item"] = weapon
		b["has_rifle"] = PlayerController._is_rifle_item_name(weapon)
		proxy.set_meta("saved_held_item", weapon)
	b["sitting"] = false
	b["sleeping"] = false
	b["is_aiming"] = false
	var careful := float(pers.get("survival_instinct", 0.7)) > float(pers.get("bravery", 0.5)) * 0.9
	b["crouching"] = careful
	proxy.set_meta("crouching", careful)
	var dist := proxy.global_position.distance_to(point)
	# El valiente investiga; el prudente espera orientado. Nadie carga a ciegas.
	if not careful and dist > 4.0 and not weapon.is_empty():
		mgr._move_bot_towards(b, point, ADVANCE_SPEED, delta, "walk")
		mgr._bot_face_combat_point(b, point, delta)
	else:
		mgr._stop_bot_motion(b)
		mgr._bot_face_combat_point(b, point, delta)
	return true

# Proyección para el monitor web: estado, motivo, fuente, tiempos y bloqueos.
static func snapshot(b: Dictionary) -> Dictionary:
	var c: Dictionary = b.get("_cqb", {})
	if c.is_empty():
		return {"active": false}
	var state := str(c.get("state", ST_INACTIVE))
	var now := Time.get_ticks_msec()
	var out := {
		"active": state != ST_INACTIVE,
		"state": state,
		"reason": str(c.get("reason", "")),
		"threat_key": str(c.get("threat_key", "")),
		"kind": str(c.get("kind", "")),
		"since_s": maxi(0, now - int(c.get("since_msec", now))) / 1000,
		"nav_blocks": int(c.get("nav_blocks", 0)),
		"withdraw_reason": str(c.get("withdraw_reason", "")),
		"end_reason": str(c.get("end_reason", "")),
		"end_s": maxi(0, now - int(c.get("end_msec", now))) / 1000 if int(c.get("end_msec", 0)) > 0 else 0,
	}
	# Fuente de percepción vigente: la de la ficha de inteligencia si existe.
	var fm: Dictionary = b.get("_foe_mem", {})
	if not fm.is_empty():
		out["perception_src"] = str(fm.get("src", ""))
	return out
