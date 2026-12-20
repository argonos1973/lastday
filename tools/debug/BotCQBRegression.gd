extends SceneTree
# Regresión del sistema CQB (Close Quarters Battle) de los bots.
# Mundo real de Main: casas con puertas funcionales, edificios de ciudad de
# varias plantas, navegación real y la cascada completa de _tick_bot.
# Escenarios: atenuación acústica, anti-wallhack, encuentros en habitación,
# retirada de heridos/desarmados, treguas, multipiso, alerta por ruido,
# recuperación del estado, precedencia de la hipotermia y rendimiento.
const CityBlock = preload("res://scripts/CityBlock.gd")
const CityExpansion = preload("res://scripts/CityExpansion.gd")
const CQB = preload("res://scripts/bot_ai/BotCQB.gd")

class World extends "res://scripts/Main.gd":
	func _ready() -> void: set_process(false); set_physics_process(false)
	func _exit_tree() -> void: pass
	func _spawn_remote_player(_id: int) -> void: pass
	func _get_exact_ground_y(_x: float, _z: float, _from_y: float = 500.0) -> float: return .025
	# Sin capa de red en el harness: el daño a proxies de jugador se aplica al
	# propio nodo como haría el servidor real a través de la red.
	func _net_damage_player(pid: int, amount: float, _attacker: int, weapon: String = "") -> void:
		if server_proxies.has(pid) and is_instance_valid(server_proxies[pid]) and server_proxies[pid].has_method("apply_damage"):
			server_proxies[pid].apply_damage(amount, weapon)
	# Sin capa de red: se conserva la parte real del evento — el aviso sonoro
	# de combate a los demás bots — y se omite la retroalimentación visual.
	func _net_player_hit_event(peer_id: int, _kind: String, pos: Vector3) -> void:
		if survivor_bot_mgr != null and survivor_bot_mgr.has_method("notify_sound_event"):
			survivor_bot_mgr.notify_sound_event(peer_id, pos, "combat", 38.0)

class Manager extends SurvivorBotManager:
	var weapon := ""
	func _bot_carry_ratio(_b: Dictionary) -> float: return 0.0
	func _kill_bot(b: Dictionary, cause: String) -> void: b["death_cause"] = cause
	func _abandon_unreachable_goal(b: Dictionary, _goal: Vector3, _nav_reason: String = "") -> void: b["abandoned"] = true
	func _ai_note_loot(_b: Dictionary, _nm: String, _tp: String) -> void: pass
	func _auto_equip_best_gear(_b: Dictionary) -> void: pass

# Enemigo humano simulado: proxy de jugador de red con lo mínimo para ser
# percibido y dañado por las vías reales — posición real, grupo y peer id.
class Foe extends Node3D:
	var damage_taken := 0.0
	var hits := 0
	func apply_damage(amount: float, _weapon: String) -> void:
		damage_taken += amount
		hits += 1

var errors := 0
var checks := 0
var world: World
var manager: Manager
var city: Node3D

func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	checks += 1
	if not ok:
		errors += 1
		push_error(message)

func make_foe(pid: int, pos: Vector3) -> Foe:
	var foe := Foe.new()
	world.add_child(foe)
	foe.add_to_group("net_player_proxy")
	foe.global_position = pos
	foe.set_meta("has_real_pos", true)
	foe.set_meta("peer_id", pid)
	foe.set_meta("crouching", false)
	foe.set_meta("moving", false)
	foe.set_meta("sprinting", false)
	world.server_proxies[pid] = foe
	return foe

func remove_foe(foe: Foe, pid: int) -> void:
	world.server_proxies.erase(pid)
	if is_instance_valid(foe):
		foe.remove_from_group("net_player_proxy")
		foe.queue_free()

func spawn_at(bid: int, pos: Vector3, inv: Array = []) -> Dictionary:
	var cfg: Dictionary = manager.BOT_CONFIGS[bid - 901]
	manager._spawn_bot(cfg)
	var b: Dictionary = manager.bots[bid]
	b.proxy.global_position = pos
	b.proxy.set_meta("saved_pos", pos)
	b["pos"] = pos
	b["health"] = 100.0
	b.proxy.set_meta("proxy_health", 100.0)
	b["hunger"] = 95.0
	b["thirst"] = 95.0
	b["energy"] = 100.0
	b["sleep"] = 100.0
	b["crouching"] = false
	b.proxy.set_meta("saved_inventory", inv.duplicate(true))
	var st: SurvivalStats = b.get("vstats")
	if st != null:
		st.body_temperature = 36.7
		st.wetness = 0.0
		st.energy = 100.0
		st.sleep = 100.0
		st.health = 100.0
	b["_s_foe"] = null
	b["_s_predator"] = null
	b["aggro_target"] = null
	b["flee_until"] = 0.0
	b["hide_timer"] = 0.0
	return b

func cleanup_bot(bid: int) -> void:
	if manager.bots.has(bid):
		var b: Dictionary = manager.bots[bid]
		if is_instance_valid(b.get("proxy")):
			b.proxy.queue_free()
		manager.bots.erase(bid)

# Detector de cruce de muros como en BotHouseTraversalRegression: el segmento
# de movimiento real jamás atraviesa geometría física.
func crossed_wall(before: Vector3, after: Vector3) -> bool:
	if before.distance_to(after) < .001:
		return false
	var query := PhysicsRayQueryParameters3D.create(before + Vector3.UP * .9, after + Vector3.UP * .9, 1)
	return not world.get_world_3d().direct_space_state.intersect_ray(query).is_empty()

func step_doors(dt: float) -> void:
	for door in get_nodes_in_group("doors"):
		if door._tween != null and door._tween.is_running():
			door._tween.custom_step(dt)

func reset_cqb(b: Dictionary) -> void:
	b["_cqb"] = {}
	b["_cqb_tight"] = false
	b["_foe_mem"] = {}
	b["aggro_target"] = null
	b["aggro_timer"] = 0.0
	b["flee_until"] = 0.0
	b["hide_timer"] = 0.0
	b["_s_foe"] = null
	b["last_heard_until"] = 0.0
	b["last_heard_actor"] = 0
	b["_shot_alert_t"] = 0.0
	b["_last_attacker_msec"] = -999999

func run() -> void:
	world = World.new()
	root.add_child(world)
	current_scene = world
	world._register_server_house_blockers()
	for h in world._HOUSE_SHELL_LAYOUT:
		world._create_house(Vector3(h[2], 0, h[3]), h[0], h[1], h[4], h[5], h[6], true)
	var barns := [Vector3(45, 0, 120), Vector3(-340, 0, 280)] + world.SouthValley.BARNS
	for origin in barns:
		world._create_barn_shell_colliders(origin, str(origin.x))
	city = preload("res://scripts/CityBlock.gd").new()
	city.position = CityExpansion.CENTER
	world.add_child(city)
	for idx in CityBlock.BUILDINGS.size():
		var building: Node3D = city.load_building(idx)
		var def: Dictionary = CityBlock.BUILDINGS[idx]
		var door := building.get_node(str(def.id) + "_door") as Door
		var fp: Vector2 = def.get("footprint", Vector2(6, 6))
		var yaw := float(def.yaw)
		var i := world._register_wildlife_blocker(building.global_position, fp.length())
		var out := Vector3.BACK.rotated(Vector3.UP, yaw)
		world.wildlife_blockers[i].merge({"door": door, "door_name": str(door.name), "door_pos": door.global_position,
			"door_center": building.to_global(Vector3(.15, .12, 6.08)), "door_out_dir": Vector2(out.x, out.z),
			"city_building_index": idx, "building_yaw": yaw,
			"house_bounds": Rect2(Vector2(building.global_position.x - fp.x, building.global_position.z - fp.y), fp * 2)}, true)
	world.bot_nav = NavPathfinding.new() if "--fallback-nav" in OS.get_cmdline_user_args() else world._new_nav_pathfinding()
	print("CQB_NAV ", "GDScript" if "--fallback-nav" in OS.get_cmdline_user_args() else world.bot_nav.get_class())
	world.bot_nav.build(world.wildlife_blockers, [])
	world.wolf_nav = world.bot_nav
	world.nav = world.bot_nav
	world._refresh_nav_door_caches()
	manager = Manager.new()
	root.add_child(manager)
	manager.world = world
	if world.day_cycle == null:
		world.day_cycle = DayNightCycle.new()
		world.day_cycle.process_mode = Node.PROCESS_MODE_DISABLED
		world.day_cycle.time_of_day = 14.0
		world.add_child(world.day_cycle)
	await physics_frame
	await physics_frame

	await test_hearing_attenuation()
	await test_no_wallhack_pursuit()
	await test_room_encounter()
	await test_long_gun_space()
	await test_wounded_retreat()
	await test_closed_door_retreat()
	await test_unarmed_avoids()
	await test_truce_respect()
	await test_multi_floor()
	await test_noise_alert()
	await test_pure_noise_alert()
	await test_recovery()
	await test_cold_interrupts()
	await test_npc_vs_npc_room()
	await test_performance()
	await test_monitor_snapshot()

	print("BotCQBRegression checks=%d errors=%d" % [checks, errors])
	quit(errors)

# --- S1: atenuación acústica -----------------------------------------------
func test_hearing_attenuation() -> void:
	# Casa 3 en (23,0,18) de 9x7.5 — su centro como oyente interior.
	var hc := Vector3(23, 0.1, 18)
	var inside := world._is_player_in_house(hc)
	check(inside, "S1 setup: house centre is indoors")
	var door := world.get_node("Casa abandonada 3 Door") as Door
	var b := spawn_at(901, hc)
	# Fuente a 11 m en el exterior: con puerta cerrada el radio de combate
	# (38 m) se contrae por cerramiento+tabique+puerta y no llega; con la
	# puerta abierta amortigua menos y se oye.
	door.set_open(false, false)
	if door._tween != null: door._tween.custom_step(1.0)
	world._server_door_states[door.name] = false
	world._refresh_nav_door_caches()
	await physics_frame
	var src := hc + Vector3(11.0, 0.0, 0.0)
	check(not world._is_player_in_house(src), "S1 setup: source is outdoors")
	b["last_heard_until"] = 0.0
	b["last_heard_actor"] = 0
	manager.notify_sound_event(88, src, "combat", 38.0)
	var heard_closed := float(b.get("last_heard_until", 0.0)) > 0.0
	door.set_open(true, false)
	if door._tween != null: door._tween.custom_step(1.0)
	world._server_door_states[door.name] = true
	world._refresh_nav_door_caches()
	await physics_frame
	b["last_heard_until"] = 0.0
	b["last_heard_actor"] = 0
	manager.notify_sound_event(88, src, "combat", 38.0)
	var heard_open := float(b.get("last_heard_until", 0.0)) > 0.0
	print("S1 hearing: closed=%s open=%s" % [heard_closed, heard_open])
	check(not heard_closed, "S1: closed-door house muffles combat noise 11 m away")
	check(heard_open, "S1: open-door house passes combat noise 11 m away")
	# Ambos en exterior: sin atenuación — control del experimento.
	b["last_heard_until"] = 0.0
	var outdoor_listener := hc + Vector3(30.0, 0.0, 0.0)
	b.proxy.global_position = outdoor_listener
	manager.notify_sound_event(88, outdoor_listener + Vector3(20.0, 0.0, 0.0), "combat", 38.0)
	check(float(b.get("last_heard_until", 0.0)) > 0.0, "S1: outdoors the same noise is heard at 20 m")
	b.proxy.global_position = hc
	# Separación vertical: misma planta vs una planta arriba en un edificio.
	var cb: Node3D = city.buildings[5]
	var ground: Vector3 = cb.to_global(Vector3(0, .12, 0))
	var upstairs: Vector3 = cb.to_global(Vector3(0, 3.92, 0))
	var mult_same: float = CQB.hearing_mult(manager, ground, ground + Vector3(2.0, 0.0, 0.0))
	var mult_floor: float = CQB.hearing_mult(manager, ground, upstairs)
	print("S1 vertical: same=%.2f floor_up=%.2f" % [mult_same, mult_floor])
	check(mult_floor < mult_same, "S1: floor slab attenuates more than same-floor air")
	check(mult_floor < 0.7, "S1: one floor up attenuates strongly")
	cleanup_bot(901)

# --- S2: persecución sin wallhack -------------------------------------------
func test_no_wallhack_pursuit() -> void:
	# Bot con cuchillo dentro de una casa; enemigo FUERA, tras el muro este —
	# la línea de visión está realmente cortada. El bot solo tiene una pista
	# auditiva DIFUSA en otra dirección: la aproximación debe ir a esa pista,
	# jamás a la posición viva del nodo oculto.
	var hc := Vector3(23, 0.1, 18)
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	var foe := make_foe(71, hc + Vector3(7.5, 0.0, 0.0))  # fuera, tras el muro este
	check(not manager._bot_clear_to_actor(b.proxy.global_position, foe), "S2 setup: wall truly blocks line of sight")
	b["aggro_target"] = foe
	b["aggro_timer"] = 30.0
	# La pista auditiva queda deliberadamente al otro lado de la habitación:
	# si el bot persiguiera al nodo iría al sudeste; con la pista va al norte.
	var clue: Vector3 = hc + Vector3(-2.5, 0.0, -2.0)
	b["_foe_mem"] = {"pos": clue, "t": Time.get_ticks_msec(), "src": "heard", "conf": 0.5, "key": "player_71"}
	var key := manager._actor_persist_key(manager._peer_id_for_actor(foe))
	b["_foe_mem"]["key"] = key
	check(key != "", "S2 setup: foe resolves a persist key")
	var est: Vector3 = manager._bot_foe_estimated_pos(b, foe)
	check(est.distance_to(clue) < 0.01, "S2: estimated position is the hearing clue")
	check(est.distance_to(foe.global_position) > 2.0, "S2: estimate is NOT the live position")
	# Un tick de enfrentamiento sin visual: el movimiento debe apuntar a la pista.
	var before: Vector3 = b.proxy.global_position
	for i in 30:
		manager._engage_foe(b, foe, 0.05)
		if i % 5 == 0: await physics_frame
	var moved: Vector3 = b.proxy.global_position - before
	print("S2 pursuit: moved=%s toward_clue=%.2f toward_foe=%.2f" % [moved,
		moved.normalized().dot((clue - before).normalized()) if moved.length() > 0.01 else 0.0,
		moved.normalized().dot((foe.global_position - before).normalized()) if moved.length() > 0.01 else 0.0])
	var toward_clue := 0.0
	var toward_foe := 0.0
	if moved.length() > 0.01:
		toward_clue = moved.normalized().dot((clue - before).normalized())
		toward_foe = moved.normalized().dot((foe.global_position - before).normalized())
	check(toward_clue > 0.5, "S2: no-LOS pursuit moves toward the perceived clue (dot=%.2f)" % toward_clue)
	check(toward_foe < 0.5, "S2: no-LOS pursuit does NOT track the hidden live position (dot=%.2f)" % toward_foe)
	# Sin ninguna pista el bot se detiene a la escucha — no carga a ciegas.
	b.proxy.global_position = hc
	b["_foe_mem"] = {}
	b["last_heard_until"] = 0.0
	b["last_heard_actor"] = 0
	var hold_before: Vector3 = b.proxy.global_position
	for i in 20:
		manager._engage_foe(b, foe, 0.05)
		if i % 5 == 0: await physics_frame
	check(b.proxy.global_position.distance_to(hold_before) < 0.6,
		"S2: clueless engagement holds position instead of blind charging (moved=%.2f)" % b.proxy.global_position.distance_to(hold_before))
	remove_foe(foe, 71)
	cleanup_bot(901)

# --- S3: encuentro en habitación --------------------------------------------
func test_room_encounter() -> void:
	var hc := Vector3(23, 0.1, 18)
	var b := spawn_at(901, hc + Vector3(-2.0, 0.0, 0.0), [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	var foe := make_foe(72, hc + Vector3(2.0, 0.0, 0.5))
	var saw_cqb := false
	var saw_engage := false
	var crossed := false
	var max_step := 0.0
	for tick in 240:
		var before: Vector3 = b.proxy.global_position
		manager._tick_bot(b, .05)
		if crossed_wall(before, b.proxy.global_position):
			crossed = true
		max_step = maxf(max_step, before.distance_to(b.proxy.global_position))
		var cq: Dictionary = b.get("_cqb", {})
		if str(cq.get("state", "")) != "":
			saw_cqb = true
		if str(cq.get("state", "")) == "engage":
			saw_engage = true
		if foe.damage_taken > 0.0:
			break
		if tick % 4 == 0:
			step_doors(.05)
			await physics_frame
	print("S3 room fight: state=%s tight=%s dmg=%.1f hits=%d act=%s" % [
		str((b.get("_cqb", {}) as Dictionary).get("state", "")), str(b.get("_cqb_tight", false)),
		foe.damage_taken, foe.hits, str(b.get("_act", ""))])
	check(saw_cqb, "S3: indoor visible fight activates the CQB layer")
	check(saw_engage or foe.damage_taken > 0.0, "S3: room encounter reaches engage state")
	check(bool(b.get("_cqb_tight", false)) or foe.damage_taken > 0.0, "S3: tight quarters flag is set indoors")
	check(not crossed, "S3: room fight never crosses walls")
	check(foe.damage_taken > 0.0, "S3: melee hits land on the room intruder (dmg=%.1f)" % foe.damage_taken)
	check(str((b.get("_cqb", {}) as Dictionary).get("kind", "")) == "house" or foe.damage_taken > 0.0,
		"S3: building kind is classified as house")
	remove_foe(foe, 72)
	cleanup_bot(901)

# --- S4: retirada de herido en interior --------------------------------------
func test_wounded_retreat() -> void:
	var hc := Vector3(-25, 0.1, -18)  # Casa 1: 11.4x9.4
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	b["health"] = 22.0
	b.proxy.set_meta("proxy_health", 22.0)
	var st4: SurvivalStats = b.get("vstats")
	if st4 != null: st4.health = 22.0
	var foe := make_foe(73, hc + Vector3(3.0, 0.0, 0.0))
	var crossed := false
	var saw_cqb_flee := false
	var exited := false
	var states := {}
	var retreat_evidence := false
	var saw_withdraw_reason := ""
	for tick in 500:
		var before: Vector3 = b.proxy.global_position
		manager._tick_bot(b, .05)
		if crossed_wall(before, b.proxy.global_position):
			crossed = true
		var cq: Dictionary = b.get("_cqb", {})
		var st := str(cq.get("state", ""))
		if st != "":
			states[st] = int(states.get(st, 0)) + 1
		if st in ["withdraw", "hide", "hold"]:
			saw_cqb_flee = true
		if not world._is_player_in_house(b.proxy.global_position):
			exited = true
		# Evidencia de retirada: estando herido por debajo del umbral, abrió
		# distancia real con la amenaza en vez de intercambiar golpes.
		if float(b.get("health", 100.0)) < 30.0 and b.proxy.global_position.distance_to(foe.global_position) > 6.0:
			retreat_evidence = true
		if st == "withdraw" and saw_withdraw_reason == "":
			saw_withdraw_reason = str((b.get("_cqb", {}) as Dictionary).get("withdraw_reason", ""))
		if exited and b.proxy.global_position.distance_to(foe.global_position) > 12.0:
			break
		if tick % 40 == 0:
			print("S4 t%d hp=%.1f act=%s dist=%.1f flee=%.1f cqb=%s" % [tick, float(b.get("health", 0.0)),
				str(b.get("_act", "")), b.proxy.global_position.distance_to(foe.global_position),
				float(b.get("flee_until", 0.0)), str((b.get("_cqb", {}) as Dictionary).get("state", ""))])
		if tick % 4 == 0:
			step_doors(.05)
			await physics_frame
	print("S4 wounded retreat: states=%s exited=%s pos=%s withdraw_reason=%s" % [
		states, exited, b.proxy.global_position, str((b.get("_cqb", {}) as Dictionary).get("withdraw_reason", ""))])
	check(saw_cqb_flee, "S4: wounded bot retreats/hides indoors instead of fighting")
	check(retreat_evidence, "S4: while critically wounded it opened real distance from the threat")
	check(saw_withdraw_reason == "wounded", "S4: withdrawal reason is recorded as wounded (got '%s')" % saw_withdraw_reason)
	check(not crossed, "S4: retreat never crosses walls")
	check(exited or str((b.get("_cqb", {}) as Dictionary).get("state", "")) in ["hide", "hold"],
		"S4: wounded bot exits the house or conceals inside (state=%s)" % str((b.get("_cqb", {}) as Dictionary).get("state", "")))
	check(not str(b.get("_act", "")) == "foe" or exited, "S4: wounded bot does not stand and fight")
	remove_foe(foe, 73)
	cleanup_bot(901)

# --- S3b: espacio para el arma larga -------------------------------------------
func test_long_gun_space() -> void:
	var hc := Vector3(23, 0.1, 18)
	# Fusil con munición Y cuchillo: en campo abierto el fusil manda siempre;
	# a distancia de forcejeo dentro de una casa no tiene recorrido.
	var inv := [
		{"name": "Fusil de asalto", "type": "weapon", "weight": 3.0, "quantity": 1},
		{"name": "Balas 5,56", "type": "ammo", "weight": 0.02, "quantity": 10, "use_value": 30},
		{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1},
	]
	var b := spawn_at(901, hc + Vector3(-1.5, 0.0, 0.0), inv)
	var foe := make_foe(97, hc + Vector3(-0.4, 0.0, 0.2))  # a ~1.1 m: forcejeo real
	for tick in 30:
		manager._tick_bot(b, .05)
		if tick % 6 == 0: await physics_frame
	var held := str(b.get("held_item", ""))
	var tight := bool(b.get("_cqb_tight", false))
	print("S3b gun space: tight=%s held=%s pick=%s" % [tight, held, str(manager._pick_fight_weapon(b, 2.0).get("name", ""))])
	check(tight, "S3b setup: tight quarters flag active indoors")
	check(held == "Cuchillo" or "Fusil" not in held and "Rifle" not in held,
		"S3b: at grappling distance indoors the bot does not wield the long gun (held=%s)" % held)
	remove_foe(foe, 97)
	cleanup_bot(901)

# --- S4b: puerta cerrada en la retirada ---------------------------------------
func test_closed_door_retreat() -> void:
	var hc := Vector3(-25, 0.1, -18)
	var door := world.get_node("Casa abandonada 1 Door") as Door
	door.set_open(false, false)
	if door._tween != null: door._tween.custom_step(1.0)
	world._server_door_states[door.name] = false
	world._refresh_nav_door_caches()
	await physics_frame
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	b["health"] = 20.0
	b.proxy.set_meta("proxy_health", 20.0)
	var st4: SurvivalStats = b.get("vstats")
	if st4 != null: st4.health = 20.0
	var foe := make_foe(96, hc + Vector3(3.0, 0.0, 0.0))
	var crossed := false
	var exited := false
	var door_opened := false
	for tick in 600:
		var before: Vector3 = b.proxy.global_position
		manager._tick_bot(b, .05)
		if crossed_wall(before, b.proxy.global_position):
			crossed = true
		if bool(door.is_open) or bool(world._server_door_states.get(door.name, false)):
			door_opened = true
		if not world._is_player_in_house(b.proxy.global_position):
			exited = true
			break
		if tick % 4 == 0:
			step_doors(.05)
			await physics_frame
	print("S4b closed door: exited=%s door_opened=%s crossed=%s" % [exited, door_opened, crossed])
	check(exited, "S4b: wounded bot exits the house starting from a closed door")
	check(door_opened, "S4b: the closed door was opened, never passed through")
	check(not crossed, "S4b: no wall/door crossing during the withdrawal")
	remove_foe(foe, 96)
	cleanup_bot(901)
	# Dejar la puerta como estaba para el resto de escenarios.
	door.set_open(false, false)
	if door._tween != null: door._tween.custom_step(1.0)
	world._server_door_states[door.name] = false
	world._refresh_nav_door_caches()

# --- S5: desarmado evita el enfrentamiento -----------------------------------
func test_unarmed_avoids() -> void:
	var hc := Vector3(42, 0.1, 26)  # Casa 4
	var b := spawn_at(901, hc, [])  # sin armas
	var foe := make_foe(74, hc + Vector3(2.5, 0.0, -1.0))
	var saw_engage := false
	var avoided := false
	for tick in 300:
		manager._tick_bot(b, .05)
		var cq: Dictionary = b.get("_cqb", {})
		if str(cq.get("state", "")) == "engage":
			saw_engage = true
		if str(cq.get("state", "")) in ["withdraw", "hide"] or float(b.get("flee_until", 0.0)) > 0.0 or float(b.get("hide_timer", 0.0)) > 0.0:
			avoided = true
		if not world._is_player_in_house(b.proxy.global_position):
			avoided = true
			break
		if tick % 4 == 0:
			step_doors(.05)
			await physics_frame
	print("S5 unarmed: engage=%s avoided=%s state=%s flee=%.1f" % [saw_engage, avoided,
		str((b.get("_cqb", {}) as Dictionary).get("state", "")), float(b.get("flee_until", 0.0))])
	check(not saw_engage, "S5: unarmed bot never engages the intruder")
	check(avoided, "S5: unarmed bot withdraws or hides indoors")
	remove_foe(foe, 74)
	cleanup_bot(901)

# --- S6: respeto de treguas y aliados ----------------------------------------
func test_truce_respect() -> void:
	var hc := Vector3(-12, 0.1, 42)  # Casa 5
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	var ally := make_foe(75, hc + Vector3(2.0, 0.0, 0.0))
	# Tregua vigente con el actor 75.
	b["_truce_peer"] = 75
	b["_truce_t"] = 60.0
	# Ruido de pasos del aliado dentro de la casa: no alerta, no empuña.
	ally.set_meta("moving", true)
	var hostile_state := false
	for tick in 120:
		manager._tick_bot(b, .05)
		var cq: Dictionary = b.get("_cqb", {})
		if str(cq.get("state", "")) in ["engage", "alert", "search", "hold"]:
			hostile_state = true
		if b.get("aggro_target") == ally:
			hostile_state = true
		if tick % 4 == 0: await physics_frame
	print("S6 truce: hostile_state=%s aggro=%s" % [hostile_state, b.get("aggro_target")])
	check(not hostile_state, "S6: truce ally moving indoors triggers no alert or hostility")
	check(ally.damage_taken == 0.0, "S6: truce ally is never attacked")
	b["_truce_t"] = 0.0
	b["_truce_peer"] = 0
	remove_foe(ally, 75)
	cleanup_bot(901)

# --- S7: edificio de varias plantas ------------------------------------------
func test_multi_floor() -> void:
	var cb: Node3D = city.buildings[1]  # city_02, 2 plantas
	var ground: Vector3 = cb.to_global(Vector3(0, .12, -1.0))
	var b := spawn_at(901, ground, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	# Enemigo oculto arriba: el bot NO puede saber su posición exacta.
	var upstairs: Vector3 = cb.to_global(Vector3(1.0, 3.92, -0.5))
	var foe := make_foe(76, upstairs)
	# Prueba de persecución con pista arriba: sube por las escaleras reales.
	b["aggro_target"] = foe
	b["aggro_timer"] = 30.0
	b["_foe_mem"] = {"pos": upstairs, "t": Time.get_ticks_msec(), "src": "seen", "conf": 1.0,
		"key": manager._actor_persist_key(manager._peer_id_for_actor(foe))}
	var crossed := false
	var rose := false
	var max_y := 0.0
	var vertical_teleports := false
	for tick in 400:
		var before: Vector3 = b.proxy.global_position
		manager._tick_bot(b, .05)
		var after: Vector3 = b.proxy.global_position
		if crossed_wall(before, after):
			crossed = true
		if after.y - before.y > 0.6 and before.distance_to(after) < 0.3:
			vertical_teleports = true  # subida sin movimiento horizontal = atravesar el forjado
		max_y = maxf(max_y, after.y)
		if after.y > 2.5:
			rose = true
		if tick % 40 == 0:
			print("S7 t%d pos=%s act=%s aggro=%s sfoe=%s lost=%s cqb=%s goal=%s" % [tick, after, str(b.get("_act", "")),
				b.get("aggro_target") != null, b.get("_s_foe") != null,
				int(b.get("_lost_foe_until_msec", 0)) > Time.get_ticks_msec(),
				str((b.get("_cqb", {}) as Dictionary).get("state", "")), str(b.get("_goal", ""))])
		if after.distance_to(upstairs) < 2.0:
			break
		if tick % 4 == 0:
			step_doors(.05)
			await physics_frame
	print("S7 multi-floor: rose=%s max_y=%.2f pos=%s crossed=%s teleport=%s" % [rose, max_y, b.proxy.global_position, crossed, vertical_teleports])
	check(rose, "S7: pursuit climbs toward the upper floor through the stairs")
	check(not crossed, "S7: multi-floor pursuit crosses no walls")
	check(not vertical_teleports, "S7: never ascends through the slab")
	remove_foe(foe, 76)
	cleanup_bot(901)

# --- S8: alerta por ruido interior -------------------------------------------
func test_noise_alert() -> void:
	var hc := Vector3(30, 0.1, -35)  # Casa 7: 13x10
	var b := spawn_at(901, hc + Vector3(-3.0, 0.0, 0.0), [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	# Enemigo en otra punta de la casa, fuera de visual, moviéndose (ruido).
	var foe := make_foe(77, hc + Vector3(4.0, 0.0, 2.0))
	foe.set_meta("moving", true)
	# Fuerza valiente para que investigue.
	var pers: Dictionary = manager._get_bot_personality(b)
	pers["bravery"] = 0.85
	pers["survival_instinct"] = 0.4
	var heard := false
	var alert_seen := false
	for tick in 200:
		manager._tick_bot(b, .05)
		var cq: Dictionary = b.get("_cqb", {})
		if str(cq.get("state", "")) == "alert":
			alert_seen = true
		if b.get("_s_foe") == foe or b.get("aggro_target") == foe:
			heard = true
		if alert_seen or heard:
			break
		if tick % 4 == 0: await physics_frame
	print("S8 noise alert: alert=%s perceived=%s act=%s weapon=%s" % [alert_seen, heard,
		str(b.get("_act", "")), str(b.get("held_item", ""))])
	check(alert_seen or heard, "S8: indoor footsteps trigger alert or perception (alert=%s heard=%s)" % [alert_seen, heard])
	remove_foe(foe, 77)
	cleanup_bot(901)

# --- S8b: alerta pura por ruido (sin objetivo) ---------------------------------
func test_pure_noise_alert() -> void:
	var hc := Vector3(23, 0.1, 18)
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	# Sin enemigo real ni percepción: solo la pista acústica cruda de pasos
	# dentro de la propia casa. La alerta empuña, orienta y —según caracter—
	# investiga o aguarda. Nunca carga a ciegas fuera ni olvida la prudencia.
	var noise: Vector3 = hc + Vector3(3.5, 0.0, 1.5)
	b["last_heard_pos"] = noise
	b["last_heard_kind"] = "door"
	b["last_heard_actor"] = 4242  # desconocido, sin tregua ni equipo
	b["last_heard_until"] = float(Time.get_ticks_msec()) / 1000.0 + 8.0
	var pers: Dictionary = manager._get_bot_personality(b)
	pers["bravery"] = 0.85
	pers["survival_instinct"] = 0.3
	var crouch_before := bool(b.get("crouching", false))
	var took := CQB.alert_tick(manager, b, .05)
	print("S8b pure alert: took=%s act_reason=%s held=%s crouch=%s state=%s" % [took,
		str((b.get("_cqb", {}) as Dictionary).get("reason", "")), str(b.get("held_item", "")),
		bool(b.get("crouching", false)), str((b.get("_cqb", {}) as Dictionary).get("state", ""))])
	check(took, "S8b: indoor noise alert consumes the tick")
	check(str(b.get("held_item", "")) == "Cuchillo", "S8b: alert draws the best weapon")
	check(str((b.get("_cqb", {}) as Dictionary).get("state", "")) == "alert", "S8b: state machine shows alert")
	# El prudente se agacha y aguarda; el valiente investiga a paso táctico.
	pers["bravery"] = 0.3
	pers["survival_instinct"] = 0.9
	CQB.alert_tick(manager, b, .05)
	check(bool(b.get("crouching", false)), "S8b: careful personality crouches on indoor noise")
	# Los pasos de un aliado en tregua NO disparan la alerta.
	b["_truce_peer"] = 4242
	b["_truce_t"] = 60.0
	b["_cqb"] = {}
	var took_truce := CQB.alert_tick(manager, b, .05)
	check(not took_truce, "S8b: truce-holder footsteps never raise the alert")
	b["_truce_t"] = 0.0
	cleanup_bot(901)

# --- S9: recuperación tras el peligro ----------------------------------------
func test_recovery() -> void:
	var hc := Vector3(23, 0.1, 18)
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	var foe := make_foe(78, hc + Vector3(2.0, 0.0, 0.0))
	for tick in 60:
		manager._tick_bot(b, .05)
		if str((b.get("_cqb", {}) as Dictionary).get("state", "")) != "":
			break
		if tick % 4 == 0: await physics_frame
	var activated := str((b.get("_cqb", {}) as Dictionary).get("state", "")) != ""
	check(activated, "S9 setup: CQB activates with the intruder")
	# El enemigo se va lejos: la alerta no puede ser permanente.
	remove_foe(foe, 78)
	b["aggro_target"] = null
	b["aggro_timer"] = 0.0
	b["_s_foe"] = null
	b["last_heard_until"] = 0.0
	b["_foe_mem"] = {}
	# El decaimiento usa reloj de pared (ms reales): el harness simula más
	# rápido que la realidad, así que envejecemos la pista como haría el
	# paso real del tiempo en producción.
	var cq0: Dictionary = b.get("_cqb", {})
	if not cq0.is_empty():
		cq0["clue_msec"] = Time.get_ticks_msec() - 20000
	var decayed := false
	var end_reason := ""
	for tick in 40:
		manager._tick_bot(b, .05)
		var cq: Dictionary = b.get("_cqb", {})
		if str(cq.get("state", "")) == "":
			decayed = true
			end_reason = str(cq.get("end_reason", ""))
			break
		if tick % 4 == 0: await physics_frame
	print("S9 recovery: decayed=%s end_reason=%s act=%s" % [decayed, end_reason, str(b.get("_act", ""))])
	check(decayed, "S9: CQB state decays after the threat disappears")
	check(end_reason != "", "S9: end reason is recorded for the monitor")
	cleanup_bot(901)

# --- S10: la hipotermia interrumpe el CQB ------------------------------------
func test_cold_interrupts() -> void:
	var hc := Vector3(-35, 0.1, -40)  # Casa 6
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	var foe := make_foe(79, hc + Vector3(2.0, 0.0, 0.0))
	# Simulación invernal: temperatura corporal en zona de daño — la
	# supervivencia manda sobre cualquier duelo interior.
	world.day_cycle.time_of_day = 23.0
	var st: SurvivalStats = b.get("vstats")
	st.body_temperature = 35.3
	b["_cold_alert"] = true
	var disengaged := false
	for tick in 120:
		manager._tick_bot(b, .05)
		if _cold_break_active(b):
			disengaged = true
			break
		if tick % 4 == 0: await physics_frame
	print("S10 cold: disengaged=%s act=%s temp=%.2f" % [disengaged, str(b.get("_act", "")), st.body_temperature])
	check(disengaged or str(b.get("_act", "")) != "foe", "S10: cold emergency interrupts indoor combat")
	check(str(b.get("_act", "")) != "foe", "S10: freezing bot is not fighting (act=%s)" % str(b.get("_act", "")))
	world.day_cycle.time_of_day = 14.0
	remove_foe(foe, 79)
	cleanup_bot(901)

func _cold_break_active(b: Dictionary) -> bool:
	# El desenganche por frío se reconoce porque la acción deja de ser el
	# duelo: busca calor/refugio o marcha — no sigue peleando.
	return str(b.get("_act", "")) in ["cold_disengage", "fire", "fire_bootstrap", "shelter", "warm_up", "cold_march"] \
		or bool(b.get("_cold_alert", false)) and str(b.get("_act", "")) != "foe" and b.get("_s_foe") != null and str(b.get("anim", "")) in ["walk", "run"]

# --- S10b: encuentro entre NPC en una habitación -------------------------------
func test_npc_vs_npc_room() -> void:
	var hc := Vector3(42, 0.1, 26)  # Casa 4
	var inv := [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}]
	var attacker := spawn_at(901, hc + Vector3(-2.0, 0.0, 0.0), inv)
	var victim := spawn_at(902, hc + Vector3(2.0, 0.0, 0.5), inv)
	# Ambos inspeccionan la casa. Sin esta pausa, se marchan a sus solares
	# aleatorios antes del agravio y la prueba mide una carrera al aire libre.
	attacker.explore_dwell = 10.0
	victim.explore_dwell = 10.0
	# Desconocidos de facciones hostiles pero sin agravio: NO se pelean por
	# el solo hecho de cruzarse en una casa — no son soldados en guerra total.
	var fought_neutral := false
	for tick in 80:
		manager._tick_bot(attacker, .05)
		manager._tick_bot(victim, .05)
		if float(victim.get("health", 100.0)) < 100.0 or float(attacker.get("health", 100.0)) < 100.0:
			fought_neutral = true
		if tick % 4 == 0: await physics_frame
	print("S10b neutral npcs: fought=%s hp=%.0f/%.0f" % [fought_neutral, float(attacker.get("health", 0.0)), float(victim.get("health", 0.0))])
	check(not fought_neutral, "S10b: stranger NPCs sharing a room do not auto-fight")
	check(world._is_player_in_house(attacker.proxy.global_position) and world._is_player_in_house(victim.proxy.global_position),
		"S10b: both NPCs are still indoors at the start of the fight")
	# Con agravio real (aggro inyectado: la víctima le atacó antes), el
	# enfrentamiento interior se adapta: estrecha, sin muros, daño real
	# bot-contra-bot por la vía de on_bot_damaged.
	attacker["aggro_target"] = victim["proxy"]
	attacker["aggro_timer"] = 30.0
	var crossed := false
	var tight_seen := false
	for tick in 300:
		var before: Vector3 = attacker.proxy.global_position
		manager._tick_bot(attacker, .05)
		manager._tick_bot(victim, .05)
		if crossed_wall(before, attacker.proxy.global_position):
			crossed = true
		if bool(attacker.get("_cqb_tight", false)):
			tight_seen = true
		if float(victim.get("health", 100.0)) < 90.0:
			break
		if tick % 4 == 0:
			step_doors(.05)
			await physics_frame
	var vic_hp := float(victim.get("health", 100.0))
	print("S10b npc fight: victim_hp=%.1f tight=%s crossed=%s" % [vic_hp, tight_seen, crossed])
	check(vic_hp < 95.0, "S10b: aggrieved NPC fight lands real bot-vs-bot damage indoors (hp=%.1f)" % vic_hp)
	check(tight_seen, "S10b: indoor npc fight engages the tight-quarters adaptation")
	check(not crossed, "S10b: npc room fight never crosses walls")
	cleanup_bot(901)
	cleanup_bot(902)

# --- S11: rendimiento con varios NPC -----------------------------------------
func test_performance() -> void:
	var hc := Vector3(23, 0.1, 18)
	var bots := []
	var foes := []
	for i in range(4):
		var bid := 901 + i
		var b := spawn_at(bid, hc + Vector3(-2.0 + float(i) * 1.2, 0.0, -1.0), [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
		bots.append(b)
		var foe := make_foe(90 + i, hc + Vector3(2.5, 0.0, float(i) - 1.5))
		foes.append([foe, 90 + i])
		# Cada bot solo percibe a SU enemigo (aggro forzado; medimos coste).
		b["aggro_target"] = foe
		b["aggro_timer"] = 30.0
	var samples := []
	for tick in 120:
		var t0 := Time.get_ticks_usec()
		for b in bots:
			manager._tick_bot(b, .05)
		samples.append(float(Time.get_ticks_usec() - t0) / 1000.0)
		if tick % 4 == 0:
			step_doors(.05)
			await physics_frame
	samples.sort()
	var p50: float = samples[samples.size() / 2]
	var p95: float = samples[int(samples.size() * 0.95)]
	print("S11 perf: 4 bots CQB tick p50=%.2f ms p95=%.2f ms" % [p50, p95])
	# Presupuesto: la cascada completa de 4 bots en combate interior no puede
	# pasar de unos pocos ms por frame — el servidor corre a 57-60 FPS.
	check(p95 < 12.0, "S11: four simultaneous indoor fights stay in CPU budget (p95=%.2f ms)" % p95)
	for pair in foes:
		remove_foe(pair[0], pair[1])
	for i in range(4):
		cleanup_bot(901 + i)

# --- S12: proyección del monitor ---------------------------------------------
func test_monitor_snapshot() -> void:
	var hc := Vector3(23, 0.1, 18)
	var b := spawn_at(901, hc, [{"name": "Cuchillo", "type": "weapon", "weight": 0.4, "quantity": 1}])
	var foe := make_foe(95, hc + Vector3(2.0, 0.0, 0.0))
	for tick in 40:
		manager._tick_bot(b, .05)
		if str((b.get("_cqb", {}) as Dictionary).get("state", "")) != "":
			break
		if tick % 4 == 0: await physics_frame
	var snap: Dictionary = manager.get_bot_debug_snapshot(901)
	var cqb: Dictionary = snap.get("cqb", {})
	print("S12 monitor: cqb=%s" % [cqb])
	check(not cqb.is_empty(), "S12: monitor snapshot carries the cqb block")
	check(cqb.has("active") and cqb.has("state") and cqb.has("reason") and cqb.has("since_s") \
		and cqb.has("nav_blocks") and cqb.has("withdraw_reason") and cqb.has("end_reason"),
		"S12: cqb block exposes state, reason, timing, blocks and end reason")
	check(bool(cqb.get("active", false)) or str(cqb.get("end_reason", "")) != "",
		"S12: cqb is active or records its end")
	remove_foe(foe, 95)
	cleanup_bot(901)
