extends SceneTree
# Repro de aceptacion B1/B2:
# 1. Un bot con atasco previo de muro (_stuck_count alto) que llega a la orilla
#    NO abandona por "deep_water" en el primer tick — los contadores son independientes.
# 2. Un bot 2 ticks seguidos ante agua profunda SI dispara rodeo/abandono por agua.
# 3. Antes de build(), find_path devuelve [] y el bot espera parado sin vetar el objetivo.

const NavPathfinding = preload("res://scripts/NavPathfinding.gd")

class Village extends "res://scripts/Main.gd":
	func _ready() -> void: pass
	func _exit_tree() -> void: pass
	func _save_world_change_silent() -> void: pass
	func get_river_depth_at(pos: Vector3) -> float:
		# Agua profunda al este de x=100, seca al oeste.
		return 3.0 if pos.x > 100.0 else 0.0

var failures := 0
func _initialize() -> void: call_deferred("run")
func check(ok: bool, message: String) -> void:
	if not ok:
		failures += 1
		push_error(message)
	else:
		print("PASS: " + message)

func make_bot(actor: Node3D, pos: Vector3) -> Dictionary:
	actor.position = pos
	return {"bot_id": 990, "proxy": actor, "pos": pos, "rot": 0.0,
		"health": 100.0, "hunger": 95.0, "thirst": 95.0, "energy": 100.0, "sleep": 100.0,
		"path": [], "path_idx": 0, "path_timer": 0.0, "stuck_timer": 0.0, "_stuck_count": 0,
		"_water_block_count": 0, "last_move_pos": pos, "has_rifle": false, "avoid_t": 0.0,
		"avoid_sign": 1.0, "anim": "walk", "_mem": {}, "macro_timer": 0.0, "macro_pos": pos,
		"strafe_dir": 1.0}

func run() -> void:
	var manager := SurvivorBotManager.new()
	root.add_child(manager)
	var village := Village.new()
	root.add_child(village)
	manager.world = village
	var actor := Node3D.new()
	village.add_child(actor)

	# --- B2: malla sin construir ---
	var nav := NavPathfinding.new()
	check(nav.find_path(Vector3(90,0,90), Vector3(120,0,90)).is_empty(),
		"B2: find_path sin build() devuelve [] (no [goal])")
	village.bot_nav = nav  # sin build()
	var goal := Vector3(120, 0, 90)
	var start := Vector3(80, 0, 90)
	var b2 := make_bot(actor, start)
	for i in 12:
		manager._move_bot_towards(b2, goal, 3.8, 0.05, "walk")
	check(actor.position.distance_to(start) < 0.01,
		"B2: sin malla construida el bot espera parado (no camina en recta): pos=%s" % actor.position)
	check((b2.get("_unreachable", []) as Array).is_empty(),
		"B2: sin malla construida no se veta el objetivo como inalcanzable")

	# --- B1a: atasco previo de muro NO contamina el contador de agua ---
	village.bot_nav = null  # movimiento directo, sin nav
	var b1 := make_bot(actor, Vector3(99.0, 0, 90))
	b1["_stuck_count"] = 1  # una ventana de 2 s atascado contra un muro, ya cumplida
	var edge_goal := Vector3(120, 0, 90)
	# Primer tick de parada en la orilla: con el contador compartido antiguo
	# esto habria abandonado al instante (1+1>=2).
	manager._move_bot_towards(b1, edge_goal, 3.8, 0.05, "walk")
	check(int(b1.get("_water_block_count", 0)) == 1,
		"B1: primer tick en la orilla incrementa solo _water_block_count (=%d)" % int(b1.get("_water_block_count", 0)))
	check((b1.get("_unreachable", []) as Array).is_empty(),
		"B1: atasco previo de muro no abandona por deep_water en el primer tick")
	check(int(b1.get("_stuck_count", 0)) == 1,
		"B1: el contador de ventana no lo toca la logica de agua (=%d)" % int(b1.get("_stuck_count", 0)))

	# --- B1b: segundo tick seguido en la orilla SI dispara rodeo/abandono ---
	manager._move_bot_towards(b1, edge_goal, 3.8, 0.05, "walk")
	manager._move_bot_towards(b1, edge_goal, 3.8, 0.05, "walk")
	var veto_a := false
	for entry in b1.get("_unreachable", []):
		if entry is Dictionary and Vector2((entry.pos as Vector3).x - edge_goal.x, (entry.pos as Vector3).z - edge_goal.z).length() < 1.0:
			veto_a = true
	check(veto_a, "B1: dos ticks seguidos ante agua vetan el objetivo correcto A")
	var b4 := make_bot(actor, Vector3(99.0, 0, 90))
	manager._move_bot_towards(b4, edge_goal, 3.8, 0.05, "walk")
	check(int(b4.get("_water_block_count", 0)) == 1, "B1: primer bloqueo hacia A (count=1)")
	var goal_b := Vector3(135, 0, 95)
	manager._move_bot_towards(b4, goal_b, 3.8, 0.05, "walk")
	check(int(b4.get("_water_block_count", 0)) == 1 and (b4.get("_unreachable", []) as Array).is_empty(),
		"B1: el primer intento hacia B no hereda el veto de A (count=%d vetos=%d)" % [int(b4.get("_water_block_count", 0)), (b4.get("_unreachable", []) as Array).size()])
	manager._move_bot_towards(b4, goal_b, 3.8, 0.05, "walk")
	manager._move_bot_towards(b4, goal_b, 3.8, 0.05, "walk")
	var veto_b := false
	for entry in b4.get("_unreachable", []):
		if entry is Dictionary and Vector2((entry.pos as Vector3).x - goal_b.x, (entry.pos as Vector3).z - goal_b.z).length() < 1.0:
			veto_b = true
	check(veto_b, "B1: el segundo intento seguido hacia B si veta B")

	# --- B1c: bot sin atascos que se aleja de la orilla resetea el contador de agua ---
	var b3 := make_bot(actor, Vector3(99.0, 0, 90))
	manager._move_bot_towards(b3, edge_goal, 3.8, 0.05, "walk")
	check(int(b3.get("_water_block_count", 0)) == 1, "B1: contador de agua a 1 tras primer bloqueo")
	# Objetivo tierra adentro: el bot se aleja del agua y el contador vuelve a 0.
	manager._move_bot_towards(b3, Vector3(60, 0, 90), 3.8, 0.05, "walk")
	check(int(b3.get("_water_block_count", 0)) == 0,
		"B1: alejarse de la orilla resetea _water_block_count (=%d)" % int(b3.get("_water_block_count", 0)))

	village.free()
	print("StuckWaterSeparationRepro failures=%d" % failures)
	quit(1 if failures > 0 else 0)
