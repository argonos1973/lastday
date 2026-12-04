extends SceneTree
## Real coastal colliders, boat simulation, wolf AI and in-memory saves.
const Fixtures = preload("res://scripts/RowboatRegression.gd")
const CoastTest = preload("res://tools/debug/EastCoastRegression.gd")
const Coast = preload("res://scripts/EastCoast.gd")
const Travel = preload("res://scripts/bot_ai/BotBoatTravel.gd")
const MotionTest = preload("res://tools/debug/TamedWolfMotionRegression.gd")

var errors := 0
var world: Node3D
var actor: Node3D
var wolf: WildlifeController
var preview := false
var camera: Camera3D
var output_dir := "res://build/tmp/lobo-bote"

func _initialize() -> void: call_deferred("run")

func check(ok: bool, label_: String) -> void:
	print("PASS " if ok else "FAIL ", label_)
	errors += int(not ok)

func reset_requests(boat) -> void:
	boat._request_times.clear()

func run() -> void:
	preview = "--preview" in OS.get_cmdline_user_args()
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output_dir = arg.trim_prefix("--preview-output=")
	world = CoastTest.CoastWorld.new()
	root.add_child(world)
	current_scene = world
	world.net = Fixtures.TestNetwork.new()
	world.add_child(world.net)
	world.net.is_connected = false
	world.river_segments_data = [{"center": Vector3(250,.085,-307), "size": Vector2(150,90), "yaw": 0.0}]
	world._create_invisible_collision_box("Mainland", Vector3(0,-.1,200), Vector3(1000,.2,1400))
	Coast.create(world, not preview)
	world._create_lake_rowboat(Vector3(250,.085,-307), Vector2(150,90), 0)
	actor = Fixtures.PlayerScript.new() if preview else Fixtures.TestPlayer.new()
	actor.name = "Player"
	world.player = actor
	world.add_child(actor)
	actor.set_process(false)
	actor.set_physics_process(false)
	actor.set_process_input(false)
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	wolf = MotionTest.Animal.new()
	wolf.name = "BoatWolf"
	world.add_child(wolf)
	wolf.setup("wolf", [Vector3(480,0,690), Vector3(478,0,692)])
	wolf.tamed_to = "local"
	wolf._owner_node = actor
	wolf._wolf_hunger = 100
	wolf._orders_cease = true
	var boats: Array = [world.lake_rowboat]
	boats.append_array(world.east_boats.values())
	for boat in boats:
		boat.set_process(false)
		boat.set_physics_process(false)
	await physics_frame
	await physics_frame
	if preview:
		root.size = Vector2i(1280,720)
		world._create_environment()
		await Coast.append_ground_cover(world)
		await world._flush_grass_batches()
		camera = Camera3D.new()
		world.add_child(camera)
		camera.current = true
		camera.fov = 52

	for boat in boats:
		if boat.has_method("settle_mooring"):
			boat.settle_mooring()
		var shore: Dictionary = boat.find_exit_position()
		check(not shore.is_empty(), "Amarre con tierra firme: " + boat.boat_id)
		if shore.is_empty():
			continue
		actor.global_position = shore.position
		wolf.global_position = boat.companion_shore_position(shore.position)
		wolf._follow_mode = "stay"
		reset_requests(boat)
		boat.request_action(1, "enter")
		check(boat.occupant == 1 and boat.companion_id.is_empty() and wolf.riding_boat == null,
			"Quieto deja al lobo en tierra: " + boat.boat_id)
		reset_requests(boat)
		boat.request_action(1, "exit")
		wolf._follow_mode = "follow"
		wolf.tamed_to = "99"
		reset_requests(boat)
		boat.request_action(1, "enter")
		check(boat.companion_id.is_empty(), "No embarca el lobo de otro jugador: " + boat.boat_id)
		reset_requests(boat)
		boat.request_action(1, "exit")
		wolf.tamed_to = "local"
		wolf._owner_node = actor
		reset_requests(boat)
		boat.request_action(1, "enter")
		check(boat.companion == wolf and wolf.riding_boat == boat,
			"El lobo sube automaticamente: " + boat.boat_id)
		if wolf.riding_boat != boat:
			print("BOARD_DIAG shore=", shore.position, " wolf=", wolf.position,
				"allowed=", wolf._is_position_allowed(shore.position))
		wolf._process_body(.1)
		boat._process(.1)
		check(wolf.current_anim_keyword == "sit", "Lobo sentado a bordo: " + boat.boat_id)
		if preview and boat.boat_id in ["lake","east","east2"]:
			await shot("a-bordo-" + boat.boat_id, boat.global_position)
		reset_requests(boat)
		boat.request_action(1, "exit")
		check(wolf.riding_boat == null and boat.companion_id.is_empty()
			and wolf.position.distance_to(actor.position) < 2.0 and boat._companion_dry(wolf.position),
			"Salida automatica en seco junto al dueno: " + boat.boat_id)

	# Sail with real hull checks, not a teleport to the destination.
	for spec in [["east",Coast.CAY,1],["east2",Coast.NORTH_ISLAND,3],["east4",Coast.SALT_ISLAND,2]]:
		await crossing(world.east_boats[spec[0]], spec[1], spec[2])
	check_not_sailing(world.east_boats["east2"])
	world._scene_quitting = true
	world.free()
	await process_frame
	print("WOLF_BOAT_ERRORS=", errors)
	quit(int(errors > 0))

func crossing(boat, destination: Vector3, island: int) -> void:
	var home: Vector3 = boat.position
	var home_yaw: float = boat.rotation.y
	var shore: Dictionary = boat.find_exit_position()
	if shore.is_empty():
		check(false, "La travesia empieza en un amarre seco")
		return
	actor.position = shore.position
	wolf.position = boat.companion_shore_position(shore.position)
	wolf._follow_mode = "follow"
	reset_requests(boat)
	boat.request_action(1, "enter")
	var planner := Travel.new()
	var trip := {"mode":"visit", "returning":false, "destination":destination}
	check(planner._plan(boat, trip), "Ruta real a la isla %d" % island)
	if not trip.has("path"):
		return
	var hunger_before := wolf._wolf_hunger
	var attached := true
	var elapsed := 0.0
	var index := 0
	while elapsed < 700 and index < trip.path.size():
		var target: Vector3 = trip.path[index]
		var delta_pos: Vector3 = target - boat.global_position
		var distance := Vector2(delta_pos.x,delta_pos.z).length()
		var threshold := .025 if index == trip.path.size()-1 else 1.8
		if distance < threshold:
			index += 1
			continue
		var yaw := atan2(delta_pos.x,delta_pos.z)
		var error := wrapf(yaw-boat.rotation.y,-PI,PI)
		var drive := minf(1.0,distance/8.0) if index == trip.path.size()-1 else 1.0
		var input := Vector2(-clampf(error*2.5,-1,1), -drive if absf(error)<.45 else 0.0)
		boat.accept_input(1,input)
		boat.simulate(.05)
		boat._sync_passenger()
		wolf._process_body(.05)
		boat._sync_companion()
		var hull: Node3D = boat.visual if is_instance_valid(boat.visual) else boat
		attached = attached and wolf.riding_boat == boat and wolf.current_anim_keyword == "sit" \
			and wolf.position.distance_to(hull.to_global(boat.COMPANION_SEAT)) < .001
		elapsed += .05
		if int(elapsed*20) % 200 == 0:
			await physics_frame
	check(index == trip.path.size(), "La barca completa la travesia a la isla %d (%.1f s)" % [island,elapsed])
	print("LANDING_DIAG island=", island, " boat=", boat.position, " yaw=", boat.rotation.y,
		" planned=", trip.landing, " exit=", boat.find_exit_position(), " wolf=", wolf.position,
		" index=", index, "/", trip.path.size())
	check(attached and wolf._wolf_hunger < hunger_before, "Lobo estable en cubierta, con hambre real durante el viaje")
	var save: Dictionary = Fixtures.SaveHooks.collect_world_data(world)
	var saved_wolf: Dictionary = save.tamed_wildlife[0]
	var saved_pos := Vector3(saved_wolf.pos[0],saved_wolf.pos[1],saved_wolf.pos[2])
	check(save.east_boats[boat.boat_id].get("wolf") == "BoatWolf" and boat._companion_dry(saved_pos),
		"Guardado conserva vinculo y una orilla segura para reinicio")
	# Exercise both restore paths without reading/writing any real save.
	var saved_boat: Dictionary = save.east_boats[boat.boat_id]
	boat.exit_position = boat.return_position
	boat._release_passenger()
	Fixtures.SaveHooks._apply_tamed_wildlife_entry(wolf,saved_wolf)
	boat.restore_state(saved_boat)
	check(boat.occupant == 0 and wolf.riding_boat == null and boat._companion_dry(wolf.position),
		"Reinicio dedicado deja al companero en la orilla, no en el fondo del mar")
	boat.restore_state(saved_boat,actor)
	boat._sync_companion()
	check(boat.companion == wolf and wolf.riding_boat == boat and actor.rowing_boat == boat,
		"Cargar una partida local a bordo restaura al dueno y al lobo")
	if preview:
		await shot("llegada-isla-%d" % island, boat.position)
	reset_requests(boat)
	boat.request_action(1,"exit")
	print("EXIT_DIAG occupant=", boat.occupant, " actor=", actor.position,
		" wolf=", wolf.position, " island=", Travel.Navigation.island_at(wolf.position),
		" dry=", boat._companion_dry(wolf.position), " allowed=", wolf._is_position_allowed(wolf.position))
	check(boat.occupant == 0 and wolf.riding_boat == null and wolf._follow_mode == "follow"
		and Travel.Navigation.island_at(wolf.position) == island and boat._companion_dry(wolf.position),
		"El lobo desembarca en la isla y sigue vinculado")
	if preview:
		await shot("desembarco-isla-%d" % island, actor.position)
	if boat.occupant != 0:
		boat.exit_position = trip.landing.shore
		boat._release_passenger()
		boat.position = home
		boat.rotation.y = home_yaw
		return
	var landing := wolf.position
	var inland := actor.position.move_toward(destination,10.0)
	inland.y = world._get_exact_ground_y(inland.x,inland.z)
	actor.position = inland
	var max_step := 0.0
	for i in 360:
		var before := wolf.position
		wolf._process_body(1.0/60)
		max_step = maxf(max_step,before.distance_to(wolf.position))
	check(wolf.position.distance_to(actor.position) < 5.0 and wolf.position.distance_to(landing) > 4.0
		and max_step < .5 and boat._companion_dry(wolf.position),
		"Camina realmente detras del dueno por la isla, sin volver al continente")
	if preview:
		await shot("siguiendo-isla-%d" % island, actor.position.lerp(wolf.position,.5))
	var before_release := wolf.position
	wolf._go_wild()
	wolf._move_towards(before_release+Vector3.RIGHT,2.0,.1,4.0)
	check(wolf.position.x > 600 and wolf.position.distance_to(before_release) < .4
		and not world.is_wolf_allowed_at(boat.position),
		"Perder el vinculo no devuelve al lobo al continente ni le permite caminar por el mar")
	wolf.tamed_to = "local"
	wolf._owner_node = actor
	# Restore this fixture's berth; production movement above is all simulated.
	boat.position = home
	boat.rotation.y = home_yaw

func check_not_sailing(boat) -> void:
	var shore: Dictionary = boat.find_exit_position()
	actor.position = shore.position
	wolf.position = actor.position + Vector3.LEFT*18
	wolf.position.y = world._get_exact_ground_y(wolf.position.x,wolf.position.z)
	wolf._owner_node = actor
	wolf._follow_mode = "follow"
	reset_requests(boat)
	boat.request_action(1,"enter")
	check(wolf.riding_boat == null, "No teletransporta un lobo lejano al embarcar")
	for i in 1100:
		boat.accept_input(1,Vector2.UP)
		boat.simulate(.05)
	boat._sync_passenger()
	var before := wolf.position
	for i in 120:
		wolf._process_body(1.0/60)
	check(wolf.position.distance_to(before) < 12 and boat._companion_dry(wolf.position),
		"El lobo que quedo atras no aparece en mar abierto por catch-up")
	boat.exit_position = boat.return_position
	boat._release_passenger()
	actor.position = Coast.NORTH_ISLAND
	wolf._owner_node = actor
	for i in 120:
		wolf._process_body(1.0/60)
	check(wolf.position.x < 510 and boat._companion_dry(wolf.position),
		"El lobo no cruza a otra isla sin haber viajado")

func shot(label_: String, target: Vector3) -> void:
	camera.position = target + Vector3(7,4.5,7)
	camera.look_at(target + Vector3.UP*.75)
	world._update_grass_visibility()
	for i in 20:
		if is_instance_valid(actor.rowing_boat):
			actor.update_rowing_pose(actor.rowing_boat.rowing_time)
		else:
			actor._update_third_person_animation(false,1.0/30.0)
		wolf._animation_player.advance(1.0/30.0)
		await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output_dir+"/"+label_+".png")
	print("PREVIEW ", label_)
