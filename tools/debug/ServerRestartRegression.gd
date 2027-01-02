extends SceneTree

const Optics = preload("res://scripts/FieldOptics.gd")
const Site = preload("res://scripts/construction/Site.gd")
const Building = preload("res://tools/debug/ConstructionRegression.gd")

# Exercise the real dedicated boot and shutdown paths without a listener,
# a stdin thread, or access to an existing world's saves and stop flag.

class World extends "res://scripts/Main.gd":
	const Truck = preload("res://scripts/Humvee.gd")
	const Damage = preload("res://scripts/WarDamage.gd")
	const VILLAGE_PROVISIONS := 5*3
	var preloaded := false
	var orchard_id := ""
	const FIGS := {"id": "kitchen", "name": "Higo", "type": "food", "weight": .1,
		"qty": 3, "use": 12.0, "static_loot": true, "pos": Vector3(2, 0, 3)}
	const STONES := {"id": "north_mine_stone", "name": "Piedra", "type": "resource",
		"weight": .45, "qty": 4, "pos": Vector3(-2322, 16, -1300)}
	const PACK := {"id": "summit_tentB_loot_pack", "name": "Mochila militar", "type": "backpack",
		"weight": 1.8, "qty": 1, "static_loot": true, "pos": Vector3(-367, 56, -384)}
	const DESK := Vector3(42, 1.2, 21)
	const REMOTE := "remote_tent_backpack_0"
	func _setup_server_console() -> void:
		_cleanup_stale_stop_flag()
	func _create_map() -> void:
		set_process(false)
		preloaded = is_action_depleted("loot_fake_1") and _server_saved_players.has("cid_x")
		_create_pickup_item(FIGS)
		_create_pickup_item(STONES)
		_create_pickup_item(PACK)
		Optics.place(self, "terrace", DESK, 0.0)
		_create_backpack_pickup(REMOTE, Vector3(202, .1, 435))
		_create_backpack_pickup("small_backpack_pickup_0", Vector3(3, .1, 2))
		_register_vehicle(Truck.new(),ground_vehicles,"humvee_1",Vector3(37,.1,78),0)
		_register_vehicle(CivilVehicle.new(true),ground_vehicles,"senda_1",Vector3(49,.1,78),0)
		_register_vehicle(Willys.new(),ground_vehicles,"jeep_1",Vector3(61,.1,78),0)
		_register_vehicle(CivilVehicle.new(),ground_vehicles,"vega_1",Vector3(73,.1,78),0)
		_register_vehicle(Cessna.new(),helicopters,Cessna.ID,Cessna.STAND,PI*.5)
		war_damage = Damage.new()
		add_child(war_damage)
		_install_construction()
		_register_server_house_blockers()
		for h in _HOUSE_SHELL_LAYOUT.slice(0,2):
			_create_house(Vector3(h[2],0,h[3]),h[0],h[1],h[4],h[5],h[6],true)
		south_terrain = load(SouthTerrain.FILE)
		south_sites = SouthSites.new()
		south_sites._village.install(self,true)
		west_terrain = load(WestTerrain.FILE)
		for tree in west_terrain.fruit_trees:
			var p := Vector3(tree.x, tree.y, tree.z)
			if tree.w == 1 and p.distance_to(WestTerrain.MILL) < 30.0:
				_create_fruit_tree(p, 1)
				orchard_id = "pick_fruit_%d" % _tree_slot_id(p)
				break

class Replica extends "res://scripts/Main.gd":
	func _ready() -> void: set_process(false)
	func _save_world_change_silent() -> void: pass

var failures := 0
var _flag_path := ""

func check(ok: bool, message: String) -> void:
	if ok:
		print("PASS: ", message)
	else:
		failures += 1
		push_error("FAIL: " + message)

func _initialize() -> void:
	call_deferred("run")

func _write_flag(text: String) -> void:
	var f := FileAccess.open(_flag_path, FileAccess.WRITE)
	if f == null:
		check(false, "can write isolated stop flag")
		return
	f.store_string(text)
	f.close()

func _check_map_condition(world: World, net) -> void:
	var id := Optics.PICKUP_PREFIX + "terrace"
	var changes := world._world_state_drops().filter(func(d): return d.id in [id, World.FIGS.id])
	check(changes.size() == 2, "Rain and spoilage reach new arrivals without consuming a portion")
	var pair := world._item_from_pickup(world.world_actions_by_id[id])
	check(is_equal_approx(pair.wetness, .46) and world.world_actions_by_id[id].position == World.DESK,
		"Map binoculars keep their wetness on the authored desk")
	for local in [false, true]:
		var visitor := Replica.new()
		visitor.net = net
		root.add_child(visitor)
		Optics.place(visitor, "terrace", World.DESK, 0.0)
		visitor._create_pickup_item(World.FIGS)
		if local:
			var data := SaveGameHooks.collect_world_data(world)
			var drops: Array = data.dropped_items.filter(func(d): return d.id in [id, World.FIGS.id])
			SaveGameHooks.apply_saved_world_data(visitor, {"dropped_items": JSON.parse_string(JSON.stringify(drops))})
		else:
			visitor._net_sync_world_state([], changes, [], [], [])
		visitor._weather_target = {"rain": 0.0, "snow": 0.0}
		visitor._update_loot_wear()
		var glasses := visitor._item_from_pickup(visitor.world_actions_by_id[id])
		var figs := visitor._item_from_pickup(visitor.world_actions_by_id.kitchen)
		check(visitor._dropped_items.size() == 2 and is_equal_approx(glasses.wetness, .42)
			and is_equal_approx(figs.spoilage, 65.25) and figs.quantity == 3,
			"Drying and decay resume from the saved condition on " + ("local load" if local else "late join"))
		visitor.free()

func _board_at_sea(world: World) -> Transform3D:
	var plane: World.Cessna = world.helicopters[World.Cessna.ID]
	plane.restore_state({"afloat":true,"pos":[620,-.295,625],"yaw":.51,"health":417,"fuel":62.5,"reserve":8.5})
	check(plane.landed and plane.afloat,"Amphibian parked off the coast")
	for id in [51,52]:
		var door := plane.to_global(World.Cessna.DOORS[id-51])
		var cid := "aviator%d"%id
		world.net.players[id] = {"client_id":cid,"pos":door,"last_seen":Time.get_ticks_msec()}
		world._spawn_server_proxy(id,door)
		var proxy: Node3D = world.server_proxies[id]
		proxy.set_meta("client_id",cid)
		proxy.set_meta("reconnecting",false)
		proxy.set_meta("saved_health",id+19)
		proxy.set_meta("proxy_health",id+19)
		proxy.set_meta("saved_inventory",[Item.create("Piedra","resource",.45,id-48).to_dict()])
		check(plane.try_board(id),"Board before server shutdown: "+cid)
	return plane.global_transform

func _check_mooring(world: World, berth: Transform3D) -> void:
	var plane: World.Cessna = world.helicopters[World.Cessna.ID]
	# The first authority tick must not eject a pilot with an offline ID.
	plane._physics_process(1.0/60.0)
	var saved := world._collect_server_players()
	check(plane.global_transform.is_equal_approx(berth) and plane.landed and plane.afloat and not plane.gear_down
		and plane.health==417 and plane.fuel==62.5 and plane.reserve==8.5 and plane.rpm==0,
		"Dedicated restart retains mooring, engine, damage and tanks")
	for id in [51,52]:
		var cid := "aviator%d"%id
		var data: Dictionary = saved.get(cid,{})
		var peer := plane.occupant if id==51 else int(plane.crew[0])
		check(peer < -1 and world.occupied_vehicle(peer)==plane and data.get("health")==id+19
			and data.inventory.size()==1 and data.inventory[0].name=="Piedra" and data.inventory[0].quantity==id-48
			and data.sailboat.boat_id==plane.boat_id and data.sailboat.seat==id-52
			and World.Cessna._saved_vector(data.pos).distance_to(plane.rider_position(peer))<.01,
			"Offline pilot and passenger keep distinct seats, HP and inventory: "+cid)

func _plant_gates(world: World) -> Array:
	var site = world.construction
	var ids := []
	for mode in ["Dial","Lock",""]:
		var at := Vector3(174+ids.size()*6,.1,149)
		var posts: Dictionary = site.create("Stakes",at,0.)
		posts.merge({"owner":"cid_x","crew":[]})
		posts.mask = 3
		site.put(posts)
		var gate: Dictionary = site.create("Gate",at,0.)
		gate.base = posts.id
		if mode:
			site.access.fit_lock(gate,mode,"cid_x","0194")
		site.put(gate)
		ids.append(gate.id)
		if mode=="Lock":
			site.access.drop_key(gate,"cid_x",at+Vector3.BACK*2)
		else:
			for i in (1 if mode else 3):
				site.impact(gate.id,"cannon")
	return ids

func _check_gates(world: World, ids: Array) -> void:
	var site = world.construction
	check(site.rows.has_all(ids) and site.rows.values().filter(func(r): return r.kind in ["Gate","Stakes","Key"]).size()==7 and site.view==null,
		"Dedicated shutdown writes the gates, the loose copy and the supports without loading artwork")
	if not site.rows.has_all(ids): return
	var actor := Node3D.new()
	world.add_child(actor)
	actor.set_meta("client_id","cid_x")
	var dial: Dictionary = site.rows[ids[0]]
	actor.position = dial.pos + Vector3.BACK*2
	check(dial.hp==300 and not dial.open and not site.access.toggle(actor,dial,"").is_empty()
		and site.access.toggle(actor,dial,"0194").is_empty(),"The damaged gate still requires the original four digits after restart")
	var lock: Dictionary = site.rows[ids[1]]
	actor.position = lock.pos + Vector3.BACK*2
	var copies: Array = site.rows.values().filter(func(part): return part.kind=="Key" and part.door==lock.id)
	check(copies.size()==1 and site.access.key_count(lock,"cid_x")==1 and site.access.toggle(actor,lock,"").is_empty(),
		"One original key in the ring and the other on the ground after restart")
	var broken: Dictionary = site.rows[ids[2]]
	check(broken.hp==0 and site.bodies[broken.id].shapes.is_empty() and not site.obstacles.blocks.has(broken.id),
		"The breach is walkable on the first server tick")
	actor.free()

func _cabin(world: World) -> String:
	var site: Site = world.construction
	var base := Building.furnished_cabin(site,Vector3(166,.3,159))
	var bed := site.rules.find(base.id,"Bed",0,2)
	var stove := site.rules.find(base.id,"Stove",0,3)
	check(not bed.is_empty() and not stove.is_empty(),"Furnish a rotated cabin before shutdown")
	if bed.is_empty() or stove.is_empty(): return ""
	for id in [53,54]:
		var p: Vector3 = Site.Book.anchor(bed) if id==53 else base.pos
		var cid := "resident" if id==53 else "cook"
		world.net.players[id] = {"client_id":cid,"pos":p,"last_seen":Time.get_ticks_msec(),"sleeping":id==53}
		world._spawn_server_proxy(id,p)
		var proxy: Node3D = world.server_proxies[id]
		proxy.set_meta("client_id",cid)
		proxy.set_meta("client_live",true)
		proxy.set_meta("reconnecting",false)
		proxy.set_meta("saved_sleeping",id==53)
		proxy.set_meta("saved_health",82.)
		proxy.set_meta("saved_inventory",[Item.create("Pez crudo","food",.55,2,24.).to_dict()])
	var order := {"op":"Cook","target":stove.id,"rev":stove.rev,"slot":0}
	site.work.start(54,order,1)
	if site.work.jobs.has(54):
		site.work.jobs[54].due = 0
		site.work.tick()
	site.work.start(54,order,2)
	check(site.pans.has(stove.id),"Shut down while cooking the second fish")
	return base.id

func _check_cabin(world: World, id: String) -> void:
	var site: Site = world.construction
	var bed := site.rules.find(id,"Bed",0,2)
	var stove := site.rules.find(id,"Stove",0,3)
	if bed.is_empty() or stove.is_empty():
		check(false,"Missing cabin furniture after shutdown")
		return
	var sleeper: Dictionary = world._server_saved_players.resident
	var cook: Dictionary = world._server_saved_players.cook
	check(sleeper.sleeping and world._entry_position(sleeper).distance_to(Site.Book.anchor(bed))<.01
		and site.rules.bed_busy(bed) and not site.rules.removal_error(bed).is_empty(),
		"An offline sleeper still occupies the saved bed after restart")
	check(cook.inventory.size()==2 and cook.inventory[0].quantity==1 and cook.inventory[0].name=="Pez crudo"
		and cook.inventory[1].name=="Pez cocinado" and cook.inventory[1].quantity==1 and cook.extra.stats_extra.hot_food_charges==2
		and site.pans.is_empty() and site.work.jobs.is_empty() and not ResourceLoader.has_cached("res://assets/models/environment/heritage/hogar.glb"),
		"The stove is cold after restart; one raw fish and one hot meal survive without loading meshes")

func run() -> void:
	var sgm = root.get_node_or_null("/root/SaveGameManager")
	var net = root.get_node_or_null("/root/NetworkManager")
	if sgm == null or net == null or net.peer != null:
		push_error("Run as an isolated SceneTree test without a connection")
		quit(1)
		return
	var profile := "ServerRestart-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()]
	for suffix in ["", ".linuxbsd", ".windows"]:
		ProjectSettings.set_setting("application/config/custom_user_dir_name" + suffix, profile)
	var directory := OS.get_user_data_dir()
	_flag_path = ProjectSettings.globalize_path(World.SERVER_STOP_FLAG)
	if directory.get_file() != profile or _flag_path.get_base_dir() != directory or DirAccess.make_dir_absolute(directory) != OK:
		push_error("Expected a new, private user:// directory")
		quit(1)
		return
	net.is_dedicated_server = true
	net.is_host = true
	net.is_connected = true
	var deadline := int(Time.get_unix_time_from_system()) + 3600
	# An older map has no summit record yet, a duplicated remote template,
	# and a collected pickup that must not be reintroduced by generation.
	var remote := {"id": World.REMOTE, "type": "backpack", "name": "Mochila pequena",
		"static_loot": true, "pos": [202, .1, 435]}
	var stash_old := [{"name": "Palo", "type": "resource", "quantity": 2}]
	var state := {
		"open_doors": ["Casa abandonada 1 Door", "Casa abandonada 3 Door"],
		"dropped_items": [{"id": "drop_old_1", "name": "Mochila", "type": "backpack", "pos": [1.0, 0.4, 2.0]},
			World.FIGS.merged({"pos": [2, 0, 3], "spoilage": 64.0}, true),
			{"id": Optics.PICKUP_PREFIX + "terrace", "type": Optics.TYPE, "static_loot": true,
				"wetness": .46, "pos": [0, 0, 0]}, remote.merged({"contents": stash_old}), remote],
		"picked_up_loot_ids": ["small_backpack_pickup_0"],
		"depleted_action_ids": ["loot_fake_1", "mushroom_7", "fell_tree_42"],
		"legit_cut_trees": ["fell_tree_42"],
		"tree_regrow": {"fell_tree_42": {"pos": [-320, 14, -275], "until": deadline}},
		"built_campfires": [{"id": "cf_1", "pos": [5.0, 0.0, 5.0]}]
	}
	var legacy := {"version": 1, "world": state, "players": {"cid_x": {"pos": [0, 0, 0], "health": 83}}}
	if not sgm._write_save_atomic(sgm.SERVER_TEMP_PATH, sgm.SERVER_SAVE_PATH, sgm.SERVER_BACKUP_PATH, legacy):
		push_error("Cannot create fixture in empty profile")
		quit(1)
		return
	var original := FileAccess.get_sha256(sgm.SERVER_SAVE_PATH)
	var world := World.new()
	root.add_child(world)
	check(world.preloaded and world._world_resources_ready, "players and loot load before map generation")
	check(not original.is_empty() and FileAccess.get_sha256(sgm.SERVER_SAVE_PATH) == original, "boot preserves the save")
	check(world._server_door_states.size() == 2 and world._server_door_states.get(state.open_doors[0], false), "open doors restored")
	var changes := world._world_state_drops()
	_check_map_condition(world, net)
	check(world._dropped_items.size() == 6 + World.VILLAGE_PROVISIONS and changes.size() == 4 and changes.any(func(d): return d.id == "drop_old_1")
		and world._dropped_items.any(func(d): return d.id == World.PACK.id)
		and not world.world_actions_by_id.has("small_backpack_pickup_0"), "legacy boot keeps new static loot but not depleted loot")
	var remote_cargo: Array = world.world_actions_by_id[World.REMOTE].get_meta("contents", [])
	# JSON parses numbers as floats; compare the units, not the Variant types.
	check(remote_cargo.size() == 1 and remote_cargo[0].name == "Palo" and remote_cargo[0].type == "resource"
		and remote_cargo[0].quantity == 2 and changes.any(func(d): return d.id == World.REMOTE and d.get("contents") == remote_cargo),
		"legacy tent contents survive a duplicate empty template and reach a late joiner")
	check(world.is_action_depleted("mushroom_7") and world.is_action_depleted("fell_tree_42"), "depleted resources restored")
	check(world._built_campfires.size() == 1 and world._built_campfires[0].id == "cf_1", "campfire restored")

	# --- Stop flag semantics ---
	var my_pid := OS.get_process_id()
	var other_pid := 4000000000 # impossibly high PID

	check(world._consume_server_stop_flag() == false, "no flag -> no stop")

	_write_flag("%d\n" % my_pid)
	check(world._consume_server_stop_flag() == true, "flag naming my PID -> stop")
	check(not FileAccess.file_exists(_flag_path), "consumed flag file removed")

	_write_flag("%d\n" % other_pid)
	check(world._consume_server_stop_flag() == false, "flag naming another PID -> ignored")
	check(FileAccess.file_exists(_flag_path), "flag for another PID is left in place (not eaten)")

	_write_flag("%d\n%d\n" % [other_pid, my_pid])
	check(world._consume_server_stop_flag() == true, "multi-PID flag containing mine -> stop")
	check(FileAccess.file_exists(_flag_path) and FileAccess.get_file_as_string(_flag_path).strip_edges() == str(other_pid),
		"my PID removed from flag, other PID kept")

	_write_flag("")
	check(world._consume_server_stop_flag() == true, "empty flag -> legacy kill-all honored")
	check(not FileAccess.file_exists(_flag_path), "empty flag removed after consume")

	_write_flag("not-a-pid")
	check(world._consume_server_stop_flag() == true, "unparseable flag -> kill-all honored")

	# Stale flag (>30 s) targeting another PID gets cleaned up.
	_write_flag("%d\n" % other_pid)
	OS.execute("touch", ["-t", "200001010000.00", _flag_path])
	check(world._consume_server_stop_flag() == false, "stale flag for dead PID -> ignored")
	check(not FileAccess.file_exists(_flag_path), "stale flag for dead PID removed")

	# Boot cleanup keeps a fresh flag (it may be a pending stop for a live server).
	_write_flag("%d\n" % other_pid)
	world._cleanup_stale_stop_flag()
	check(FileAccess.file_exists(_flag_path), "fresh flag for another PID survives boot cleanup")

	# Process a real stop before the next autosave. SceneTree.quit takes
	# effect at the end of the frame; inspect the drained writer immediately.
	world._server_door_states[state.open_doors[0]] = false
	world._server_save_next_msec = Time.get_ticks_msec() + 60000
	var truck: World.Truck = world.ground_vehicles.humvee_1
	truck.ammo = 93
	truck.headlights = true
	truck.hold_from_dict({"items":[Item.create("Tronco","resource",1.2,3).to_dict()]})
	check(truck.set_camo(true) and not truck.headlights,"Cover loaded vehicle before shutdown")
	var van: World.Truck = world.ground_vehicles.senda_1
	van.headlights = true
	van.camper = false
	van.hold_from_dict({"items":[Item.create("Palo","resource",.3,4).to_dict()]})
	world.ground_vehicles.jeep_1.hold_from_dict({"items":[Item.create("Piedra","resource",.5,2).to_dict()]})
	world.ground_vehicles.vega_1.headlights = true
	world.ground_vehicles.vega_1.hold_from_dict({"items":[Item.create("Piedra","resource",.5,82).to_dict()]})
	var facade: StaticBody3D = world.get_node("TejerasBotica")
	var impact := facade.to_global(Vector3(0,3,5.69))
	var shelf: Vector3 = world.world_actions_by_id.tejeras_olmo_ration.global_position
	world.war_damage.wear("tejeras_olmo",500)
	var start: float = world.war_damage.buildings.repairs.tejeras_olmo
	check(world.war_damage.recover(start+10801.),"Enter the clearing phase before shutdown")
	var landing: Vector3 = world.world_actions_by_id.tejeras_olmo_ration.global_position
	check(world.war_damage.rearm("lince",27)==27,"Partial belt before shutdown")
	var refill: float = world.war_damage.magazines.stores.lince[1]
	world.war_damage.wear("tejeras_botica",4*World.Damage.ROUND_DAMAGE,facade.to_global(Vector3(0,3,-5.69)))
	world.war_damage.wear("tejeras_botica",2*World.Damage.ROUND_DAMAGE,impact)
	world.war_damage.strike(facade,impact,facade.basis.z)
	world.war_damage.wear("house_1_breach",World.Damage.ROUND_DAMAGE * 3)
	world.war_damage.wear("house_2_breach",World.Damage.ROUND_DAMAGE * 2)
	world.war_damage.shatter("house_1",0,world.war_damage.glazing.house_1.global_position)
	var scattered: Dictionary = world.war_damage.debris.duplicate(true)
	var fig := world.orchard_id
	check(world._harvest_fruit(fig) and not world._harvest_fruit(fig), "the mill fig tree has only one ripe crop")
	var ripe_at: float = world.world_actions_by_id[fig].get_meta("fruit_ready_time")
	var sowing := Vector3(-1850, 23.02, 211)
	var bed_id := world._crop_id_for_pos(sowing)
	world._track_dropped_item({"id":"seed_mill", "name":"Semillas", "type":"seed", "pos":sowing, "qty":1})
	check(world._sow_bed(world.world_actions_by_id.seed_mill), "Sow on the western survey by the sawmill")
	world._planted_crops.back().growth = 210.0
	check(world._net_world_action_completed("", [], "crop_watered", sowing), "water before shutdown")
	var wet_until: float = world._planted_crops.back().watered_until
	# Disconnect immediately after putting the half can into a map-generated
	# backpack, before the next periodic inventory snapshot can fix the record.
	var camper := Node3D.new()
	world.add_child(camper)
	camper.position = World.PACK.pos
	camper.set_meta("client_id", "camper")
	world.server_proxies[41] = camper
	var tin := Item.create("Lata de guiso abierta", "food", .2, 1, 20) as Item
	var full := tin.to_dict()
	tin.durability = 50
	camper.set_meta("saved_inventory", [tin.to_dict(), full])
	world._net_backpack_store(41, World.PACK.id, tin.to_dict())
	world.server_proxies.erase(41)
	camper.free()
	var pit := Vector3(5, 0, 5)
	var hut := Vector3(16, .1, 10)
	var stash := [{"name": "Palo", "type": "resource", "quantity": 3}]
	check(world._apply_ground_craft_state(World.STONES.id, 2, 100), "craft with half the mine stock")
	check(world._apply_ground_craft_state("kitchen", 2, 100, 0, true)
		and world._net_item_dropped("tin", "Lata de guiso abierta", "food", .2, 1, 20, hut)
		and world._apply_ground_craft_state("tin", 1, 50, 0, true), "one fig and half a can consumed before shutdown")
	check(world._net_campfire_lit("cf_1", "flame", pit), "a restored pit can be lit")
	world._spawn_player_shelter_with_id("hut", hut, .5, true, true)
	world._set_backpack_entry_contents("hut", stash)
	check(world._net_item_dropped("torch", "Antorcha", "tool_torch", .3, 1, 0, hut, Color.WHITE, 0, [], 0, false, "", true, 120),
		"a lit torch can be placed without a renderer")
	var torch_tip: Vector3 = world.torch_fire_positions.front() if not world.torch_fire_positions.is_empty() else Vector3.INF
	world.campfire_fire_timers.flame = Time.get_ticks_msec() + 32000
	world.campfire_fire_timers.torch = Time.get_ticks_msec() + 12000
	world._save_world_change_silent()
	check(world._server_save_dirty, "a change is pending when the stop is requested")
	var desk := Vector3(42, .1, 18)
	check(world._net_item_dropped("last_drop", Optics.ITEM, Optics.TYPE, Optics.WEIGHT, 1, 0, desk,
		Color.TRANSPARENT, 0, [], .38, false, "", false, 63, 100), "Drop worn binoculars after the autosave")
	var berth := _board_at_sea(world)
	var gates := _plant_gates(world)
	var cabin := _cabin(world)
	_write_flag("%d\n" % my_pid)
	world._server_stop_check = 2.0
	world._process(0.0)
	check(world._server_shutdown_started and not FileAccess.file_exists(_flag_path), "stop request reached shutdown")
	check(not world._server_save_dirty and world._server_save_task < 0, "shutdown drained the save worker")
	check(FileAccess.get_sha256(sgm.SERVER_BACKUP_PATH) == original, "final save backs up the previous snapshot")
	world.free()
	for id in [51,52,53,54]:
		net.players.erase(id)
	var restarted := World.new()
	root.add_child(restarted)
	_check_mooring(restarted,berth)
	_check_gates(restarted,gates)
	_check_cabin(restarted,cabin)
	check(restarted.preloaded and restarted._server_saved_players.get("cid_x", {}).get("health") == 83,
		"offline player survives final save and restart")
	check(restarted._planted_crops.size() == 1 and restarted._planted_crops[0].id == bed_id
		and restarted._entry_position(restarted._planted_crops[0]).is_equal_approx(sowing)
		and restarted.is_action_depleted("seed_mill") and not restarted.world_actions_by_id.has("seed_mill")
		and restarted._planted_crops[0].growth >= 210.0 and not restarted.world_actions_by_id.has(bed_id)
		and absf(restarted._planted_crops[0].watered_until - wet_until) < .001
		and restarted._net_world_action_completed("", [], "crop_harvested", sowing)
		and restarted._planted_crops[0].crop_state == "empty",
		"restart keeps the planted bed, water deadline and harvest ID without a visual")
	check(restarted._server_door_states.size() == 1 and restarted._server_door_states.has(state.open_doors[1]),
		"last door change survives restart")
	truck = restarted.ground_vehicles.humvee_1
	check(truck.camo and not truck.headlights and truck.ammo==93 and is_equal_approx(truck.hold_weight(),3.6) and truck._net_cover==null,
		"The covered Humvee, cargo and ammunition survive a disk save and dedicated restart")
	van = restarted.ground_vehicles.senda_1
	check(not van.camper and van.headlights and van._lamps==null and is_equal_approx(van.hold_weight(),1.2),
		"The folded bed, headlights and separate Senda cargo survive the actual shutdown")
	var jeep: World.Truck = restarted.ground_vehicles.jeep_1
	var vega: World.Truck = restarted.ground_vehicles.vega_1
	check(not jeep.headlights and vega.headlights and jeep.hold_weight()==1 and vega.hold_weight()==41,
		"Jeep and Vega keep independent headlight states and quantities of the same item")
	facade = restarted.get_node("TejerasBotica")
	check(scattered.has_all(["house_1_breach","tejeras_olmo"]) and restarted.war_damage.debris==scattered
		and restarted.war_damage._demolition==null,"Grounded rubble survives an actual dedicated shutdown without render nodes")
	check(restarted.war_damage.is_ruined("tejeras_olmo") and not restarted._is_player_in_house(restarted.get_node("TejerasOlmo").position)
		and restarted.world_actions_by_id.tejeras_olmo_ration.global_position.distance_to(landing)<.01
		and restarted.war_damage.buildings.stages.get("tejeras_olmo")==1
		and absf(restarted.war_damage.buildings.repairs.tejeras_olmo-start)<.01,
		"The cleared ruin keeps unclaimed supplies and the original server deadline")
	check(restarted.war_damage.stock("lince")==93 and absf(restarted.war_damage.magazines.stores.lince[1]-refill)<.01,
		"Restart does not reset the base magazine or postpone its refill")
	check(restarted._is_player_in_house(facade.position) and restarted.war_damage.marks.size()==1
		and restarted.war_damage.marks[0][0].distance_to(impact)<.01,"The pharmacy retains its scar in a different lot")
	restarted.war_damage.strike(facade,impact,facade.basis.z)
	check(restarted._is_player_in_house(facade.position) and restarted.war_damage._wear.tejeras_botica==336.,
		"Both supports failed, but Olmo still occupies the only destruction slot")
	restarted.war_damage.buildings.repairs.tejeras_olmo -= 43200.
	restarted.war_damage.recover(restarted.war_damage._now()+601.)
	check(not restarted.war_damage.is_ruined("tejeras_olmo")
		and restarted.world_actions_by_id.tejeras_olmo_ration.global_position.distance_to(shelf)<.01,
		"Original shelf restored, quota available")
	restarted.war_damage.strike(facade,impact,facade.basis.z)
	check(not restarted._is_player_in_house(facade.position) and restarted.war_damage.marks.is_empty(),
		"Next hit completes the collapse after restart and reopening")
	var breached := restarted.get_node("house_1_breach")
	var worn := restarted.get_node("house_2_breach")
	check(breached._blocker.has("breach") and breached._shapes.front().shape is ConcavePolygonShape3D
		and restarted.war_damage.glazing.house_1.broken.has(0) and not worn._blocker.has("breach")
		and not restarted.has_node("Collapse"),"Restart keeps independent masonry and window openings, silently")
	restarted.war_damage.wear("house_2_breach",World.Damage.ROUND_DAMAGE)
	check(worn._blocker.has("breach"),"Partial damage survived: the third round opens the second house")
	var harvest := restarted._dropped_items.filter(func(d): return str(d.id).begins_with("fruit_"))
	check(harvest.size() == 2 and harvest.all(func(d): return d.name == "Higo" and restarted.world_actions_by_id.has(d.id))
		and absf(restarted.world_actions_by_id[fig].get_meta("fruit_ready_time") - ripe_at) < .001
		and not restarted._harvest_fruit(fig), "restart keeps both fallen figs edible without resetting the tree")
	check(restarted._dropped_items.size() == 9 + World.VILLAGE_PROVISIONS + harvest.size() and restarted._dropped_items.any(func(d): return d.id == "last_drop"),
		"drop made after autosave survives restart")
	var picker := Node3D.new()
	restarted.add_child(picker)
	picker.position = desk + Vector3.RIGHT
	picker.set_meta("saved_inventory", [])
	restarted.server_proxies[42] = picker
	check(restarted._claim_world_pickup("last_drop", 42) and restarted._net_item_picked_up("last_drop", 42, true),
		"A player can take the loose binoculars in hand after a dedicated restart")
	var recovered: Array = picker.get_meta("saved_inventory")
	check(recovered.size() == 1 and recovered[0].name == Optics.ITEM and recovered[0].durability == 63
		and is_equal_approx(recovered[0].wetness, .38) and picker.get_meta("saved_held_idx", -1) == 0
		and picker.get_meta("saved_held_item", "") == Optics.ITEM and restarted.is_action_depleted("last_drop")
		and not restarted._world_state_drops().any(func(d): return d.id == "last_drop"),
		"The hand, condition and depletion agree before the next inventory sync")
	restarted.server_proxies.erase(42)
	picker.free()
	check(restarted.world_actions_by_id[World.REMOTE].get_meta("contents", []) == remote_cargo,
		"the migrated stash survives a second boot")
	var pack_id: String = World.PACK.id
	var stored: Array = restarted.world_actions_by_id[pack_id].get_meta("contents", [])
	check(stored.size() == 1 and stored[0].durability == 50, "the summit backpack reopens with the saved half can")
	var reclaimed := restarted._match_proxy_to_client(84, "camper")
	var outside: Array = restarted.server_proxies[84].get_meta("saved_inventory", [])
	check(reclaimed and outside.size() == 1 and outside[0].name == full.name and outside[0].quantity == 1
		and outside[0].durability == full.durability and outside[0].max_durability == full.max_durability,
		"reconnecting on a new peer restores only the full can outside the bag")
	var visitor := Replica.new()
	visitor.net = net
	root.add_child(visitor)
	visitor._create_pickup_item(World.PACK)
	visitor._create_backpack_pickup(World.REMOTE, Vector3(202, .1, 435))
	var packs := restarted._world_state_drops().filter(func(d): return d.id in [pack_id, World.REMOTE])
	for replay in 2:
		visitor._net_sync_world_state([], packs, [], [], [])
	var visible: Array = visitor.world_actions_by_id[pack_id].get_meta("contents", [])
	check(packs.size() == 2 and visible.size() == 1 and visible[0].durability == 50 and visitor._dropped_items.size() == 2
		and visitor.world_actions_by_id[World.REMOTE].get_meta("contents", []) == remote_cargo,
		"replayed late joins restore both stashes without spawning extra bags")
	visitor._create_pickup_item(World.STONES)
	visitor._net_sync_world_state([], restarted._world_state_drops().filter(func(d): return d.id == World.STONES.id), [], [], [])
	check(restarted.world_actions_by_id[World.STONES.id].get_meta("item_quantity") == 2
		and visitor.world_actions_by_id[World.STONES.id].get_meta("item_quantity") == 2,
		"The mine stock must not refill on restart or late join")
	visitor.free()
	var meals := restarted._world_state_drops().filter(func(d): return d.id in ["kitchen", "tin"])
	check(restarted.world_actions_by_id.kitchen.get_meta("item_quantity") == 2 and meals.size() == 2
		and meals.any(func(d): return d.id == "kitchen" and d.qty == 2)
		and meals.any(func(d): return d.id == "tin" and d.qty == 1 and d.durability == 50),
		"restart and late join retain both portions, including the regenerated kitchen stack")
	check(not restarted._apply_ground_craft_state("tin", 1, 100, 0, true)
		and restarted._apply_ground_craft_state("tin", 0, 0, 0, true)
		and not restarted._apply_ground_craft_state("tin", 0, 0, 0, true)
		and restarted.is_action_depleted("tin") and not restarted._world_state_drops().any(func(d): return d.id == "tin"),
		"the last half cannot refill or be eaten twice after a data-only restart")
	var bots := SurvivorBotManager.new()
	bots.world = restarted
	check(bots._is_near_any_lit_campfire(pit, 1.0) and restarted.campfire_positions.size() == 1,
		"bots find the restored fire by its live cooking action")
	check(torch_tip.is_finite() and restarted.torch_fire_positions == [torch_tip] and restarted.get_lit_campfire_positions().size() == 2,
		"both heat sources return at their original positions")
	var shelter = restarted.world_actions_by_id.get("hut")
	var contents: Array = shelter.get_meta("contents", []) if is_instance_valid(shelter) else []
	check(contents.size() == 1 and contents[0].name == "Palo" and contents[0].quantity == 3
		and shelter.position.is_equal_approx(hut) and is_equal_approx(shelter.rotation.y, .5)
		and restarted._built_shelters.size() == 1 and restarted._built_shelters[0].contents == contents
		and restarted._is_near_pelt_lined_shelter(hut) and restarted._is_near_camo_covered_shelter(hut)
		and not restarted._net_shelter_dismantled("hut"),
		"the shelter still protects its occupants and holds its stash")
	var saved := SaveGameHooks.collect_world_data(restarted)
	var left: Dictionary = saved.campfire_fire_timers
	check(int(left.get("flame", 0)) in range(29000, 32001) and int(left.get("torch", 0)) in range(9000, 12001),
		"restart restores remaining time, not a full burn")
	var torches: Array = restarted._world_state_drops().filter(func(d): return d.id == "torch")
	check(torches.size() == 1 and torches[0].lit and torches[0].durability > 18 and torches[0].durability <= 24
		and torches[0].max_durability == 600 and bots._loot_entry_item_dict(torches[0]).durability <= 24
		and saved.dropped_items.any(func(d): return d.id == "torch" and d.lit and d.durability <= 24),
		"saved, replicated and bot pickup fuel matches the remaining 12 seconds")
	var replica := Replica.new()
	replica.net = net
	root.add_child(replica)
	var snapshot := restarted._resource_regrowth_state()
	snapshot.received_msec = Time.get_ticks_msec() - 4000
	for repeat in 2:
		replica._net_sync_world_state([], torches, saved.built_campfires, saved.lit_campfires, [], saved.built_shelters, [], snapshot)
	check(replica.world_actions_by_id.size() == 3 and replica._built_campfires.size() == 1
		and replica._lit_campfires.size() == 1 and replica._built_shelters.size() == 1
		and replica.get_lit_campfire_positions().size() == 2, "replaying a buffered snapshot does not duplicate builds or heat")
	var proxy := Node3D.new()
	replica.add_child(proxy)
	proxy.position = hut
	proxy.set_meta("saved_inventory", [])
	replica.server_proxies[42] = proxy
	check(replica._net_item_picked_up("torch", 42), "the torch is collectible after a buffered restore")
	var pickup: Array = proxy.get_meta("saved_inventory")
	check(pickup.size() == 1 and pickup[0].get("torch_lit", false) and pickup[0].durability > 10 and pickup[0].durability <= 16
		and pickup[0].max_durability == 600 and replica.torch_fire_positions.is_empty()
		and replica.get_lit_campfire_positions().size() == 1, "pickup saves only the remaining fuel after four seconds of loading")
	replica.free()
	check(restarted.find_children("*", "VisualInstance3D", true, false).is_empty()
		and restarted.find_children("*", "AudioStreamPlayer3D", true, false).is_empty(), "restoring structures needs no presentation nodes")
	# WMO 65 must drive the actual dedicated weather path, without a HUD.
	# A long interval makes the normal chance of extinguishing deterministic.
	net.authoritative_weather = {"weather_code": 65, "rain": 0.0, "snow": 0.0, "cloud_cover": 1.0}
	restarted._tick_weather(8.0)
	check(not bots._is_near_any_lit_campfire(pit, 1.0) and restarted._lit_campfires.is_empty()
		and not restarted.campfire_fire_timers.has("flame") and restarted.torch_fire_positions == [torch_tip]
		and restarted._net_campfire_lit("cf_1", "second", pit), "rain leaves a reusable pit without a stale timer and spares the sheltered torch")
	net.authoritative_weather.clear()
	restarted.campfire_fire_timers.torch = 0
	restarted._tick_campfire_fires()
	check(restarted.torch_fire_positions.is_empty() and bots._is_near_any_lit_campfire(pit, 1.0)
		and restarted._dropped_items.any(func(d): return d.id == "torch" and not d.lit and d.durability == 0.0),
		"a spent torch stays out without extinguishing the pit")
	restarted.campfire_fire_timers.second = 0
	restarted._tick_campfire_fires()
	check(restarted._built_campfires.is_empty() and restarted._lit_campfires.is_empty()
		and restarted.campfire_fire_timers.is_empty() and restarted.campfire_positions.is_empty()
		and not restarted.world_actions_by_id.has("cf_1") and restarted.get_lit_campfire_positions().is_empty(),
		"burnout removes the pit and all warmth")
	bots.free()
	restarted._wait_pending_server_save()
	var cycle: Dictionary = restarted._tree_regrow.get("fell_tree_42", {})
	check(cycle.get("until") == deadline and cycle.get("pos") == Vector3(-320, 14, -275),
		"restart preserves regrowth position and deadline")
	check(not sgm.has_save(), "no single-player save created")
	restarted.free()
	sgm.delete_server_save()
	DirAccess.remove_absolute(directory.path_join("saves"))
	DirAccess.remove_absolute(directory)

	if failures == 0:
		print("ALL PASS")
	quit(1 if failures > 0 else 0)
