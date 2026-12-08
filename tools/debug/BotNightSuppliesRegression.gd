extends SceneTree
class Arena extends Node3D:
 var _built_campfires: Array = []
 var _lit_campfires: Array = []
 var world_actions_by_id: Dictionary = {}
 var net = null
 var reject_build := false
 var reject_light := false
 # Franja de rio simulada: x en [100,110] es agua sombreada para las pruebas
 # de fogata en el agua (igual que get_river_depth_at del mundo real).
 func get_river_depth_at(pos): return 1.0 if pos.x >= 100.0 and pos.x <= 110.0 else 0.0
 func _net_campfire_built(id, pos, _pid):
  if reject_build: return false
  _built_campfires.append({"id":id,"pos":pos})
  world_actions_by_id[id] = {"position": pos}
  return true
 func _net_campfire_lit(id, name, pos, _pid):
  if reject_light: return false
  if not world_actions_by_id.has(id): return false
  for lc in _lit_campfires:
   if str(lc.get("id","")) == id:
    lc["fire_name"] = name; lc["pos"] = pos; return true
  _lit_campfires.append({"id":id,"fire_name":name,"pos":pos})
  return true
class Manager extends "res://scripts/SurvivorBotManager.gd":
 func _is_world_night() -> bool: return true
 func _bot_try_craft_named(_b: Dictionary, _delta: float, _wanted: Array, _protect: bool) -> bool: return false
 func _find_nearby_campfire_spot(_b: Dictionary, origin: Vector3) -> Vector3: return origin + Vector3(1,0,0)
var errors := 0
func check(ok: bool, label: String):
 if not ok:
  errors += 1
  push_error(label)
func _initialize(): call_deferred("run")
func finish_fire(manager, b: Dictionary) -> void:
 for i in range(36):
  manager._ensure_bot_campfire_lit(b, 0.25)
  if manager._bot_own_fire_lit(b): return
func test_shared_fire() -> void:
 var world := Arena.new()
 root.add_child(world)
 var mgr := Manager.new()
 world.add_child(mgr)
 mgr.world = world
 var kit := [{"name":"Tronco","quantity":2},{"name":"Palo","quantity":1},{"name":"Cerillas","quantity":1,"durability":4.0}]
 var a := Node3D.new()
 var z := Node3D.new()
 world.add_child(a)
 world.add_child(z)
 z.position = Vector3(10,0,0)
 a.set_meta("saved_inventory", kit.duplicate(true))
 z.set_meta("saved_inventory", kit.duplicate(true))
 var owner := {"proxy":a,"bot_id":901,"hunger":30.0,"thirst":30.0}
 var guest := {"proxy":z,"bot_id":902,"hunger":30.0,"thirst":30.0,"path":[],"path_idx":0,"path_timer":0.0,
  "rot":0.0,"anim":"idle","_stuck_count":0,"stuck_timer":0.0,"shelter_pos":Vector3.INF}
 guest["team_leader_id"] = 901
 mgr.bots = {901:owner,902:guest}
 mgr._bot_prepare_night_supplies(owner,0.1)
 var outsider := {"proxy":z,"bot_id":903}
 check(mgr._bot_needs_campfire(outsider), "a stranger in the dark does not know about an unlit pit nine metres away")
 mgr._bot_prepare_night_supplies(guest,0.1)
 check(world._built_campfires.size() == 1 and world._lit_campfires.is_empty() and mgr._bot_item_count(z,"Tronco") == 2
  and z.position.x < 10.0, "a teammate heads to the announced pit instead of building a second one")
 for i in 25:
  mgr._bot_prepare_night_supplies(guest,0.1)
  if z.position.distance_to(Vector3(1,0,0)) < 3.5: break
 mgr._bot_prepare_night_supplies(guest,0.1)
 check(world._lit_campfires.is_empty() and guest.get("_fire_ignition",{}).is_empty(),
  "only one teammate tends the pending ignition")
 # The builder leaves before striking the match. The other survivor can
 # finish without owning the campsite or needing a second construction kit.
 a.position = Vector3(60,0,0)
 for i in 16: mgr._bot_prepare_night_supplies(guest,0.1)
 check(world._lit_campfires.size() == 1 and world._lit_campfires[0].id == owner.campfire_id
  and str(guest.get("campfire_id","")).is_empty() and float(z.get_meta("saved_inventory")[-1].durability) == 3.0,
  "guest lights the builder's pit with one real match without claiming it")
 z.position = Vector3(20,0,0)
 z.set_meta("saved_inventory", kit.duplicate(true))
 var arrival := guest.duplicate()
 arrival["campfire_id"] = ""
 arrival["campfire_pos"] = Vector3.INF
 world._lit_campfires[0]["pos"] = [1,0,0] # Saved world representation.
 for i in 55: mgr._bot_prepare_night_supplies(arrival,0.1)
 check(world._built_campfires.size() == 1 and z.position.distance_to(Vector3(1,0,0)) <= 12.0
  and z.get_meta("saved_inventory") == kit, "new arrival walks into shared firelight without spending wood or matches")
 # Two *already built* cold pits: if the first one lights while another
 # camper is rubbing sticks, the second ignition must not spend supplies.
 world._lit_campfires.clear()
 z.position = Vector3(4,0,0)
 world._net_campfire_built("older_pit",z.position,0)
 arrival["campfire_id"] = "older_pit"
 arrival["campfire_pos"] = z.position
 mgr._ensure_bot_campfire_lit(arrival,1.4)
 world._net_campfire_lit(owner.campfire_id,"lit_first",owner.campfire_pos,0)
 mgr._ensure_bot_campfire_lit(arrival,0.2)
 check(world._lit_campfires.size() == 1 and z.get_meta("saved_inventory") == kit,
  "a nearby flame cancels redundant ignition even at the last moment")
 # Fire across the river cannot save this side; dry ground is still usable.
 z.position = Vector3(96,0,0)
 z.set_meta("saved_inventory", kit.duplicate(true))
 world._net_campfire_built("far_bank",Vector3(113,0,0),0)
 world._net_campfire_lit("far_bank","river_fire",Vector3(113,0,0),0)
 var cold := SurvivalStats.new()
 cold.body_temperature = 34.5
 arrival["vstats"] = cold
 check(not mgr._bot_camp_fire_standoff(arrival,0.1) and mgr._bot_try_cold_rescue(arrival,0.1)
  and mgr._bot_item_count(z,"Tronco") == 0 and arrival.campfire_pos.distance_to(z.position) < 3.5,
  "unusable fire across water does not veto a local emergency camp")
 cold.free()
 world.free()
func run():
 test_shared_fire()
 var world := Arena.new()
 root.add_child(world)
 current_scene = world
 var manager := Manager.new()
 world.add_child(manager)
 manager.world = world
 var proxy := Node3D.new()
 world.add_child(proxy)
 proxy.set_meta("saved_inventory", [])
 var b := {"proxy":proxy,"bot_id":901,"hunger":30.0,"thirst":30.0,"campfire_id":"","campfire_pos":Vector3.INF}
 check(manager._bot_prepare_night_supplies(b,.1), "cannot leave without light or materials")
 check(not manager._bot_supply_goal_lit(b,Vector3(3,0,0)), "dark goal rejected even nearby")
 var equipped := b.duplicate()
 equipped.clothing = "Casco militar,Linterna frontal"
 equipped.held_item = "Cuchillo"
 check(not manager._bot_prepare_night_supplies(equipped,.1) and equipped.flashlight_on and equipped.held_item == "Cuchillo", "worn headlamp lights night travel without using hands")
 check(not manager._bot_supply_goal_allowed(b,Vector3(30,0,0)), "non-lethal hunger keeps the dark travel ban")
 proxy.set_meta("saved_inventory", [{"name":"Palo","quantity":2},{"name":"Piedra","quantity":2}])
 var old_recipe := (proxy.get_meta("saved_inventory") as Array).duplicate(true)
 check(not manager._bot_build_and_light_campfire(b, Vector3(1,0,0)), "sticks and stones cannot replace logs")
 check(proxy.get_meta("saved_inventory") == old_recipe and world._lit_campfires.is_empty(), "rejected recipe changes neither inventory nor world")
 proxy.set_meta("saved_inventory", [{"name":"Tronco","quantity":2},{"name":"Palo","quantity":1},{"name":"Piedra","quantity":2}])
 check(manager._bot_prepare_night_supplies(b,.1), "build a fire using inventory")
 check(world._lit_campfires.is_empty() and manager._bot_item_count(proxy,"Tronco") == 0 and manager._bot_item_count(proxy,"Palo") == 0 and manager._bot_item_count(proxy,"Piedra") == 2, "building consumes two logs and one stick but cannot ignite for free")
 check(not manager._ensure_bot_campfire_lit(b, 20.0), "no ignition materials means no fire regardless of elapsed time")
 proxy.set_meta("saved_inventory", [{"name":"Palo","quantity":2},{"name":"Piedra","quantity":2}])
 manager._ensure_bot_campfire_lit(b, 7.9)
 check(world._lit_campfires.is_empty() and manager._bot_item_count(proxy,"Palo") == 2, "friction must finish before consuming sticks")
 manager._ensure_bot_campfire_lit(b, 0.11)
 check(world._lit_campfires.size() == 1 and manager._bot_item_count(proxy,"Palo") == 0, "eight seconds of friction consume exactly two additional sticks")
 check(manager._bot_supply_goal_lit(b,Vector3(8,0,0)), "nearby food/water within firelight allowed")
 check(not manager._bot_supply_goal_lit(b,Vector3(25,0,0)), "distant supplies without torch rejected")
 manager._bot_prepare_night_supplies(b,.1)
 check(world._lit_campfires.size() == 1, "reuse existing fire")
 proxy.set_meta("saved_inventory", [{"name":"Carne ensartada","quantity":1}])
 check(manager._bot_try_cook_meat(b,.1), "hungry bot cooks carried meat at nearby fire")
 check(manager._bot_item_count(proxy,"Carne asada en palo") == 1, "cooking yields edible meat")
 world._lit_campfires.clear()
 check(not manager._bot_supply_goal_lit(b,Vector3(8,0,0)), "extinguished fire grants no light")
 proxy.set_meta("saved_inventory", [{"name":"Antorcha","quantity":1},{"name":"Cerillas","quantity":1}])
 check(not manager._bot_prepare_night_supplies(b,.1) and b.torch_lit and b.held_item == "Antorcha", "torch equipped and lit before departure")
 check(manager._bot_supply_goal_lit(b,Vector3(100,0,0)), "torch allows distant supplies")
 # --- Emergencia letal: burbuja de 6 m anclada como ultimo recurso ---
 proxy.set_meta("saved_inventory", [])
 proxy.global_position = Vector3(50,0,50)
 var b2 := {"proxy":proxy,"bot_id":902,"hunger":13.0,"thirst":30.0,"campfire_id":"","campfire_pos":Vector3.INF}
 check(not manager._bot_prepare_night_supplies(b2,.1) and b2.has("_night_emergency_origin"),
   "emergency anchors the six-metre bubble instead of freezing")
 check(b2["_night_emergency_origin"] == Vector3(50,0,50), "anchor fixed where the emergency began")
 check(manager._bot_supply_goal_allowed(b2,Vector3(54,0,50)), "emergency allows supplies inside the bubble")
 # Urgencia letal: la meta dirigida a 10 m (rio conocido, seta del escaneo)
 # ya no esta vetada por la oscuridad — quedarse quieto es morir seguro.
 check(manager._bot_supply_goal_allowed(b2,Vector3(60,0,50)), "lethal emergency reaches the directed supply 10m out")
 check(manager._bot_supply_goal_allowed(b2,Vector3(180,0,50)), "lethal emergency reaches a far known source")
 check(not manager._bot_supply_goal_allowed(b2,Vector3(240,0,50)), "but not a 190m odyssey beyond reach")
 proxy.global_position = Vector3(55,0,50)
 manager._bot_prepare_night_supplies(b2,.1)
 check(b2["_night_emergency_origin"] == Vector3(50,0,50), "anchor does not drift with the bot")
 proxy.global_position = Vector3(56.4,0,50)
 check(manager._bot_supply_goal_allowed(b2,Vector3(55.9,0,50)), "nudged bot can re-enter via a nearby in-bubble goal")
 proxy.global_position = Vector3(70,0,50)
 check(manager._bot_supply_goal_allowed(b2,Vector3(55.9,0,50)), "far-nudged lethal bot still reaches the directed goal")
 check(not manager._bot_supply_goal_allowed(b2,Vector3(240,0,50)), "far-nudged lethal bot still cannot reach beyond radius")
 # La expedicion se abandona cuando el riesgo supera sus posibilidades:
 # escondido de una amenaza no cruza el campo a la vista (la burbuja si).
 proxy.global_position = Vector3(50,0,50)
 b2["hide_timer"] = 5.0
 check(not manager._bot_supply_goal_allowed(b2,Vector3(180,0,50)), "hiding aborts the far lethal expedition")
 check(manager._bot_supply_goal_allowed(b2,Vector3(54,0,50)), "but the 6m bubble still works while hiding")
 b2["hide_timer"] = 0.0
 # Sueño letal: solo un trago a tiro — caminar 150 m muriendo de
 # agotamiento no llega; el colapso frena el desgaste y despierta al borde.
 var st_nap := SurvivalStats.new()
 st_nap.sleep = 6.0
 b2["vstats"] = st_nap
 check(manager._bot_supply_goal_allowed(b2,Vector3(70,0,50)), "lethal-sleep bot still reaches a 20m drink")
 check(not manager._bot_supply_goal_allowed(b2,Vector3(180,0,50)), "lethal-sleep bot abandons the 130m odyssey")
 st_nap.sleep = 30.0
 check(manager._bot_supply_goal_allowed(b2,Vector3(180,0,50)), "rested lethal bot reaches the far source again")
 b2.erase("vstats")
 st_nap.free()
 # Antorcha: libera el ancla.
 proxy.global_position = Vector3(50,0,50)
 proxy.set_meta("saved_inventory", [{"name":"Antorcha","quantity":1},{"name":"Cerillas","quantity":1}])
 check(not manager._bot_prepare_night_supplies(b2,.1) and not b2.has("_night_emergency_origin"),
   "torch clears the emergency anchor")
 # Bot iluminado tambien ancla su burbuja de emergencia (sin asimetria lit/unlit).
 proxy.set_meta("saved_inventory", [])
 proxy.global_position = Vector3(0,0,0)
 world._lit_campfires = [{"id":"f1","pos":Vector3(10,0,0)}]
 var b3 := {"proxy":proxy,"bot_id":903,"hunger":12.0,"thirst":30.0,"campfire_id":"","campfire_pos":Vector3.INF}
 manager._bot_prepare_night_supplies(b3,.1)
 check(b3.has("_night_emergency_origin"), "lit-position emergency also anchors a bubble")
 check(manager._bot_supply_goal_allowed(b3,Vector3(-5,0,0)), "lit bot may grab the 5m-out supply when starving")
 # La vuelta a casa: refugio propio o fogata encendida sin necesidad de luz propia.
 world._lit_campfires = []
 proxy.global_position = Vector3(0,0,0)
 var b4 := {"proxy":proxy,"bot_id":904,"hunger":30.0,"thirst":30.0,"campfire_id":"","campfire_pos":Vector3.INF,
   "shelter_id":"","shelter_pos":Vector3.INF,"sitting":false,"anim":"idle","path_timer":0.0,"rot":0.0,"path":[],"_path_goal":Vector3.INF,
   "path_idx":0,"_stuck_count":0,"stuck_timer":0.0}
 check(not manager._bot_night_home_walk(b4,.1), "no refuge means no home walk")
 world._lit_campfires = [{"id":"f2","pos":Vector3(25,0,0)}]
 world.world_actions_by_id["f2"] = {"position":Vector3(25,0,0)}
 check(manager._bot_night_home_walk(b4,.1) and str(b4.get("_act","")) == "rest", "lit campfire pulls the home walk")
 var night_stats := SurvivalStats.new()
 b4.vstats = night_stats
 b4.shelter_id = "distant_home"
 b4.shelter_pos = Vector3(-190,0,0)
 night_stats.body_temperature = 34.8
 var before_heat := proxy.global_position
 check(manager._bot_night_home_walk(b4,.1) and proxy.global_position.x > before_heat.x,
   "hypothermic bot walks to nearby fire, not distant home in opposite direction")
 night_stats.body_temperature = 36.7
 night_stats.sleep = 3.0
 check(manager._bot_night_home_walk(b4,.1) and bool(b4.get("sleeping",false)),
   "exhausted bot with reserves naps instead of walking to distant home")
 b4.erase("vstats")
 night_stats.free()
 proxy.set_meta("saved_inventory", [])
 # Old camp references must not prevent a new local fire or overwrite it.
 for invalid_pos in [Vector3.INF, Vector3(200,0,200)]:
  proxy.global_position = Vector3(100,0,100)
  world._lit_campfires = [{"id":"old_camp","pos":Vector3(200,0,200)}]
  proxy.set_meta("saved_inventory", [{"name":"Tronco","quantity":2},{"name":"Palo","quantity":1},{"name":"Cerillas","quantity":1,"durability":10.0}])
  var replacement := {"proxy":proxy,"bot_id":905,"hunger":30.0,"thirst":30.0,"campfire_id":"old_camp","campfire_pos":invalid_pos}
  check(manager._bot_prepare_night_supplies(replacement,.1), "invalid or distant camp permits a new local fire")
  finish_fire(manager, replacement)
  check(replacement.campfire_id != "old_camp" and world._lit_campfires.size() == 2 and world._lit_campfires[0].pos == Vector3(200,0,200), "new camp has distinct identity and preserves old fire")
 # Fogata fantasma: el fuego expira (5 min) y su objeto desaparece, pero la
 # entrada de _lit_campfires sobrevive — el bot debe invalidarla, limpiar
 # su referencia y, con materiales, levantar otra de verdad.
 proxy.global_position = Vector3(0,0,0)
 world._lit_campfires = []
 world.world_actions_by_id = {}
 proxy.set_meta("saved_inventory", [{"name":"Tronco","quantity":4},{"name":"Palo","quantity":2},{"name":"Cerillas","quantity":1,"durability":10.0}])
 var b5 := {"proxy":proxy,"bot_id":906,"hunger":30.0,"thirst":30.0,"campfire_id":"","campfire_pos":Vector3.INF}
 check(manager._bot_prepare_night_supplies(b5,.1), "builds a real campfire")
 finish_fire(manager, b5)
 check(world._lit_campfires.size() == 1, "campfire registered as lit")
 var dead_id: String = b5["campfire_id"]
 world.world_actions_by_id.erase(dead_id)  # el fuego expira: el objeto ya no existe
 check(not manager._bot_supply_goal_lit(b5, Vector3(3,0,0)), "ghost campfire gives no light")
 check(manager._bot_prepare_night_supplies(b5,.1), "ghost reference cleared and a new fire is built")
 finish_fire(manager, b5)
 check(b5["campfire_id"] != "" and world.world_actions_by_id.has(b5["campfire_id"]) and world._lit_campfires.size() == 1,
  "new real campfire lit; the ghost is gone")
 # Sin materiales: la referencia muerta se limpia igual y no levanta otra.
 world._lit_campfires = []
 proxy.set_meta("saved_inventory", [])
 var b6 := {"proxy":proxy,"bot_id":907,"hunger":30.0,"thirst":30.0,"campfire_id":"cf_dead","campfire_pos":Vector3(2,0,0),
  "shelter_id":"","shelter_pos":Vector3.INF,"sitting":false,"anim":"idle","path_timer":0.0,"rot":0.0,"path":[],"_path_goal":Vector3.INF,
  "path_idx":0,"_stuck_count":0,"stuck_timer":0.0}
 check(manager._bot_prepare_night_supplies(b6,.1), "no materials -> holds position (need_light)")
 check(b6["campfire_id"] == "" and b6["campfire_pos"] == Vector3.INF, "dead campfire reference is cleaned")
 # Hipotermia sin refugio ni luz: la ronda nocturna queda cancelada —
 # patrullar a la intemperie muriendo de frio es pura exposicion.
 proxy.set_meta("saved_inventory", [])
 var st_cold := SurvivalStats.new()
 st_cold.body_temperature = 34.9
 var b7 := {"proxy":proxy,"bot_id":908,"vstats":st_cold,"hunger":80.0,"thirst":80.0,
  "aggro_target":null,"hide_timer":0.0,"_night_wander":{"idle_t":25.0},"camp_spot":Vector3.INF}
 check(not manager._bot_night_sentry_wander(b7,.2), "freezing bot does not patrol in the dark")
 st_cold.body_temperature = 36.6
 check(manager._bot_is_freezing(b7) == false, "sanity: 36.6 is not freezing")
 st_cold.free()
 # --- Veto temporal de fogata inalcanzable: no atrae al buscador de
 # calor, pero caduca y no aplica si ya estas dentro del anillo ---
 world._lit_campfires = [{"id":"fv1","pos":Vector3(6,0,0)},{"id":"fv2","pos":Vector3(60,0,0)}]
 world.world_actions_by_id = {"fv1":{"position":Vector3(6,0,0)},"fv2":{"position":Vector3(60,0,0)}}
 proxy.global_position = Vector3(0,0,0)
 var b8 := {"proxy":proxy,"bot_id":909}
 check(manager._nearest_lit_campfire_pos(proxy.global_position, 80.0) == Vector3(6,0,0), "unvetoed call sees the near fire")
 manager._bot_veto_fire(b8, Vector3(6,0,0))
 check(manager._nearest_lit_campfire_pos(proxy.global_position, 80.0, b8) == Vector3(60,0,0), "vetoed fire skipped, alternative found")
 check(manager._bot_fire_vetoed(b8, Vector3(6,0,0)), "veto holds at distance")
 proxy.global_position = Vector3(5,0,0)
 check(not manager._bot_fire_vetoed(b8, Vector3(6,0,0)), "veto ignored when already inside the ring")
 proxy.global_position = Vector3(0,0,0)
 # --- Nunca una fogata dentro del agua: punto en el rio se reubica a suelo
 # seco si el anillo lo permite, y rodeado de agua no gasta material ---
 world._lit_campfires.clear()
 world._built_campfires.clear()
 world.world_actions_by_id.clear()
 proxy.global_position = Vector3(99,0,0)
 proxy.set_meta("saved_inventory", [{"name":"Tronco","quantity":2},{"name":"Palo","quantity":1}])
 var b9 := {"proxy":proxy,"bot_id":910,"campfire_id":"","campfire_pos":Vector3.INF}
 check(manager._bot_build_and_light_campfire(b9, Vector3(100.5,0,0)), "fire next to the river relocates to dry land")
 check(b9["campfire_pos"].x < 100.0, "relocated fire lands outside the water band")
 check(world.world_actions_by_id.has(b9["campfire_id"]), "relocated fire actually exists in the world")
 proxy.set_meta("saved_inventory", [{"name":"Tronco","quantity":2},{"name":"Palo","quantity":1}])
 var b10 := {"proxy":proxy,"bot_id":911,"campfire_id":"","campfire_pos":Vector3.INF}
 check(not manager._bot_build_and_light_campfire(b10, Vector3(105.0,0,0)), "fully surrounded by water -> build refused")
 check(b10["campfire_id"] == "", "refused build leaves no phantom campfire id")
 check(manager._bot_item_count(proxy,"Tronco") == 2 and manager._bot_item_count(proxy,"Palo") == 1,
   "refused build does not consume materials")
 world.reject_build = true
 proxy.global_position = Vector3.ZERO
 check(not manager._bot_build_and_light_campfire(b10, Vector3.ZERO), "authoritative world can reject a dry placement")
 check(manager._bot_item_count(proxy,"Tronco") == 2 and manager._bot_item_count(proxy,"Palo") == 1 and b10.campfire_id == "",
   "authoritative rejection preserves materials and creates no phantom fire")
 world.reject_build = false
 world._lit_campfires.clear()
 world.world_actions_by_id = {"ignite":{"position":Vector3(2,0,0)}}
 var ignition := {"proxy":proxy,"bot_id":912,"campfire_id":"ignite","campfire_pos":Vector3(2,0,0)}
 proxy.set_meta("saved_inventory", [{"name":"Cerillas","quantity":1,"durability":3.0}])
 manager._ensure_bot_campfire_lit(ignition, 1.4)
 check(world._lit_campfires.is_empty(), "matches need 1.5 seconds")
 ignition["flinch_timer"] = 0.3
 check(not manager._ensure_bot_campfire_lit(ignition, 1.0) and float(proxy.get_meta("saved_inventory")[0].durability) == 3.0,
  "damage cancels ignition without spending a match")
 ignition["flinch_timer"] = 0.0
 manager._ensure_bot_campfire_lit(ignition, 1.4)
 check(world._lit_campfires.is_empty(), "interrupted ignition starts from zero")
 proxy.position = Vector3(22,0,0)
 check(not manager._ensure_bot_campfire_lit(ignition, 5.0), "no remote ignition")
 proxy.position = Vector3.ZERO
 manager._ensure_bot_campfire_lit(ignition, 1.5)
 check(world._lit_campfires.size() == 1 and float(proxy.get_meta("saved_inventory")[0].durability) == 2.0,
  "completed match ignition spends one charge")
 manager._ensure_bot_campfire_lit(ignition, 10.0)
 check(float(proxy.get_meta("saved_inventory")[0].durability) == 2.0, "already lit fire costs nothing")
 world._lit_campfires.clear()
 proxy.set_meta("saved_inventory", [{"name":"Cerillas","quantity":1,"durability":0.0}])
 check(not manager._ensure_bot_campfire_lit(ignition, 10.0) and world._lit_campfires.is_empty(), "spent matches cannot relight a fire")
 proxy.set_meta("saved_inventory", [{"name":"Palo","quantity":2}])
 manager._ensure_bot_campfire_lit(ignition, 7.0)
 ignition["sleeping"] = true
 check(not manager._ensure_bot_campfire_lit(ignition, 2.0), "sleep interrupts ignition")
 ignition["sleeping"] = false
 manager._ensure_bot_campfire_lit(ignition, 7.0)
 proxy.position = Vector3(0.5,0,0)
 check(not manager._ensure_bot_campfire_lit(ignition, 2.0), "moving interrupts ignition even within reach")
 proxy.position = Vector3.ZERO
 manager._ensure_bot_campfire_lit(ignition, 7.0)
 proxy.set_meta("saved_inventory", [{"name":"Palo","quantity":1}])
 check(not manager._ensure_bot_campfire_lit(ignition, 2.0) and world._lit_campfires.is_empty(), "lost ingredients are revalidated at completion")
 proxy.set_meta("saved_inventory", [{"name":"Palo","quantity":2}])
 world.reject_light = true
 check(not manager._ensure_bot_campfire_lit(ignition, 8.0) and manager._bot_item_count(proxy, "Palo") == 2 and ignition.campfire_id == "ignite",
  "world rejection keeps ignition materials and the unlit camp")
 world.reject_light = false
 proxy.set_meta("saved_inventory", [{"name":"Carne ensartada","quantity":1},{"name":"Cerillas","quantity":1,"durability":2.0},{"name":"Antorcha","quantity":1}])
 ignition["torch_lit"] = true
 ignition["hunger"] = 20.0
 check(not manager._bot_cook_meat_at_fire(ignition), "an unlit camp cannot cook")
 check(manager._bot_try_cook_meat(ignition, 0.1) and manager._bot_item_count(proxy, "Carne ensartada") == 1,
  "personal torch light cannot replace campfire heat while ignition is pending")
 manager._ensure_bot_campfire_lit(ignition, 1.5)
 check(manager._bot_cook_meat_at_fire(ignition) and manager._bot_item_count(proxy, "Carne asada en palo") == 1,
  "cooking resumes once the campfire really burns")
 world.free()
 print("BotNightSuppliesRegression errors=",errors)
 quit(1 if errors else 0)
