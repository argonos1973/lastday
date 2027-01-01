extends "res://tools/debug/ServerWorldRegression.gd"
## Exercise native input, real game meshes and collisions without a save or network.
## --quick skips the landscape. --preview-output=<directory> saves rendered frames.
const Site = preload("res://scripts/construction/Site.gd")
const Book = Site.Book
const Lang = preload("res://scripts/GameLang.gd")
const Building = preload("res://tools/debug/ConstructionRegression.gd")
const MEADOW := Vector3(164.5552,.1,169.6671)
const FRONT := MEADOW+Vector3.BACK*3
const GATE := MEADOW+Vector3(7,0,4)
const TOWER := MEADOW-Vector3.RIGHT*7
const STAIRS := TOWER+Vector3.BACK*9.
var world: World
var actor: PlayerController
var site: Site
var ui
var lens: Camera3D
var output := ""
var result := ""
var quick := false

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("ConstructionClientRegression needs a renderer")
		quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.trim_prefix("--preview-output=")
			DirAccess.make_dir_recursive_absolute(output)
		if arg=="--quick":
			quick = true
	world = World.new()
	if quick:
		root.add_child(world)
		current_scene = world
		world._create_environment()
		world._create_day_night()
		world._install_construction()
		var floor_y := world._placement_ground_y(MEADOW)
		world._create_invisible_collision_box("Ground",Vector3(MEADOW.x,floor_y-1,MEADOW.z),Vector3(40,1,40))
		world._register_vehicle(Building.Civil.new(),world.ground_vehicles,"vega_1",MEADOW+Vector3.RIGHT*15.,0.)
		world._register_vehicle(Building.Civil.new(true),world.ground_vehicles,"senda_1",MEADOW+Vector3.LEFT*15.,0.)
	else:
		await generate_world(world,false,true)
		world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 10.5
	world.day_cycle._update_lighting()
	site = world.construction
	site.completed.connect(func(error): result = error)
	actor = PlayerController.new()
	actor.position = FRONT
	world.player = actor
	world.add_child(actor)
	actor.set_physics_process(false)
	actor.stats.set_process(false)
	lens = Camera3D.new()
	lens.far = 1250
	world.add_child(lens)
	if not quick:
		world._update_forest_visibility()
		world._update_forest_collision()
		world._update_grass_visibility()
		world._update_shadow_proximity()
	world._mp_session = true # The HUD must not start a location lookup.
	world._create_hud()
	world._mp_session = false
	site.enable_ui()
	ui = site.ui
	root.grab_focus()
	await create_timer(.25).timeout
	await _skid()
	if not failures:
		await _build_house()
	if not failures:
		await _gate()
	if not failures:
		await _tower()
	if not failures:
		await _breach()
	if not failures:
		await _stairs()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	world.queue_free()
	for i in 4: await process_frame
	print("CONSTRUCTION_CLIENT_ERRORS=",failures)
	quit(int(failures>0))

func _key(code: int, unicode := 0) -> void:
	for down in [true,false]:
		var event := InputEventKey.new()
		event.keycode = code
		event.physical_keycode = code
		event.pressed = down
		event.unicode = unicode if down else 0
		Input.parse_input_event(event)
	await process_frame
	await process_frame

func _click(text: String, parent: Node = null) -> void:
	# A new container still reports its own origin for every button until
	# layout runs. Saving a screenshot must not be what makes the click work.
	await RenderingServer.frame_post_draw
	if parent==null:
		parent = ui.panel
	if is_instance_valid(parent):
		for btn in parent.find_children("*","Button",true,false):
			if not btn.visible or not btn.text.contains(text):
				continue
			var scroll = btn.get_parent().get_parent()
			if scroll is ScrollContainer:
				scroll.ensure_control_visible(btn)
				await process_frame
			var point: Vector2 = root.get_final_transform()*btn.get_global_rect().get_center()
			var motion := InputEventMouseMotion.new()
			motion.position = point
			motion.global_position = point
			Input.parse_input_event(motion)
			for down in [true,false]:
				var click := InputEventMouseButton.new()
				click.position = point
				click.global_position = point
				click.button_index = MOUSE_BUTTON_LEFT
				click.pressed = down
				Input.parse_input_event(click)
			await process_frame
			await process_frame
			await process_frame
			return
	check(false,"Missing button: "+text)

func _frame(label: String) -> void:
	if output.is_empty(): return
	for i in 5: await process_frame
	await RenderingServer.frame_post_draw
	check(root.get_texture().get_image().save_png(output.path_join(label+".png"))==OK,"Save "+label)

func _view(label: String, from: Vector3, to: Vector3, angle := 36.) -> void:
	lens.make_current()
	lens.position = from
	lens.look_at(to)
	lens.fov = angle
	if not quick:
		world._update_forest_visibility()
		world._update_grass_visibility()
		world._update_near_ground_cover()
	await _frame(label)

func _aim(at: Vector3) -> void:
	actor.camera.make_current()
	actor.camera.position = Vector3(.8,2.28,2.5)
	actor.camera.look_at(at)
	actor._update_interaction_prompt()

func _supplies(at: Vector3) -> void:
	site.supplies.load_at(at,Book.STOCK,0.)
	for i in 4: site.supplies.load_at(at,{"M":4,"P":4},0.)
	for i in 11: site.supplies.load_at(at,{"V":2,"T":4},0.)
	for i in 6: site.supplies.load_at(at,{"T":16},0.)
	for i in 2: site.supplies.load_at(at,{"J":2,"R":1},0.)
	site.commit()

func _tidy() -> void:
	for row in site.rows.values():
		if row.kind=="Load": site.erase(row.id)
	site.commit()

func _finish() -> void:
	if site.work.jobs.has(1):
		site.work.jobs[1].due = 0
		site.work.tick()

func _make(op: String, base: Dictionary, side := 0, level := 0) -> bool:
	var req := {"op":op,"base":base.id,"level":level,"side":side}
	if op in Book.UPGRADES:
		req = {"op":op,"target":base.id,"rev":base.rev}
	result = "No response"
	site.request(req)
	_finish()
	check(result.is_empty(),"%s / %s %d:%d %s"%[base.id,op,level,side,result])
	return result.is_empty()

func _skid() -> void:
	site.supplies.load_at(FRONT+Vector3.FORWARD*1.6,{"X":1},0.)
	var lot: Dictionary = site.rows.values().front()
	await physics_frame
	await physics_frame
	_aim(lot.pos+Vector3.UP*.22)
	await _key(KEY_F,102)
	check(lot.carrier==1 and actor._building_busy(),"One F takes the skid without releasing it on the same input")
	await _key(KEY_F,102)
	check(lot.carrier==0 and not actor._building_busy(),"The next F parks it")
	if not failures:
		await _tailgate(lot)
	_tidy()

func _tailgate(lot: Dictionary) -> void:
	var vega = world.ground_vehicles.vega_1
	var parking: Transform3D = vega.global_transform
	vega.set_physics_process(false)
	vega.global_transform = Transform3D(Basis(Vector3.UP,PI),FRONT+Vector3.BACK*4.8)
	await physics_frame
	# Browsers can reserve F6. Reach the long cargo from the normal trunk too.
	await _key(KEY_K)
	await _frame("maletero")
	await _click(Lang.t("Carga de obra","Building supplies"),world._backpack_panel)
	check(world._backpack_panel==null and is_instance_valid(ui.payload),"K opens building cargo at the tailgate")
	if failures: return
	await _click(Lang.t("Cargar","Load"))
	check(lot.get("cargo")==vega.boat_id and site.bodies[lot.id].visual==null and vega._rack!=null \
		and vega.timber_slots[lot.id].has_node("LogStraps"),"Loading from the manual ties the log on the Vega")
	if failures: return
	await _key(KEY_F6)
	check(is_instance_valid(ui.payload) and ui.payload.text.contains("280.0 kg") and ui.payload.text.contains("39"),
		"One secured log leaves 280 kg and 39 slots on the Vega")
	await _frame("carga")
	await _key(KEY_ESCAPE)
	var bundles := []
	for stock in [{"V":2},{"T":8}]:
		site.supplies.load_at(FRONT+Vector3.RIGHT,stock,0.)
		var extra: Dictionary = site.rows.values().back()
		site.request({"op":"Load","target":extra.id,"rev":extra.rev})
		bundles.append(extra)
	check(vega.timber_slots.size()==3 and vega.hold_free_weight()==140.,
		"A log, two beams and eight planks ride on three separate supports")
	world.hud.set_process(false)
	world.hud.hide()
	await _view("vega",vega.position+Vector3(-6,5,-9),vega.position+Vector3(0,1.8,-.3),30)
	world.hud.show()
	world.hud.set_process(true)
	for extra in bundles:
		site.request({"op":"Unload","target":extra.id,"rev":extra.rev})
		site.erase(extra.id)
	await _key(KEY_F6)
	await _click(Lang.t("Descargar","Unload"))
	check(not lot.has("cargo") and lot.pos==actor.position and is_instance_valid(site.bodies[lot.id].visual) and vega._rack==null,
		"Unloading restores one visible log at the tailgate")
	var staging: Transform3D = vega.global_transform
	vega.global_transform = parking
	vega.set_physics_process(true)
	var senda = world.ground_vehicles.senda_1
	parking = senda.global_transform
	senda.set_physics_process(false)
	senda.global_transform = staging
	await physics_frame
	site.supplies.load_at(FRONT+Vector3.RIGHT,{"T":8},0.)
	var boards: Dictionary = site.rows.values().back()
	for row in [lot,boards]:
		site.request({"op":"Load","target":row.id,"rev":row.rev})
	check(senda.timber_slots.size()==2 and senda.timber_slots[boards.id].has_node("StockStraps") and senda.camper,
		"Log and planks sit above the deployed camper")
	world.hud.set_process(false)
	world.hud.hide()
	await _view("senda",senda.position+Vector3(-7,6,-9),senda.position+Vector3(0,1.91,-.3),31)
	world.hud.show()
	world.hud.set_process(true)
	for row in [lot,boards]:
		site.request({"op":"Unload","target":row.id,"rev":row.rev})
	check(senda.timber_slots.is_empty() and senda._rack==null,"No ghost rack after unloading the Senda")
	senda.global_transform = parking
	senda.set_physics_process(true)

# Feed the mapped keys to the real player physics, not a direct position change.
func _move(key: Key, frames: int, goal := Vector3.INF) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = true
	Input.parse_input_event(event)
	Input.flush_buffered_events()
	for i in frames:
		await physics_frame
		if goal.is_finite():
			var dir := goal-actor.position
			if Vector2(dir.x,dir.z).length()<.075: break
			actor.rotation.y = atan2(-dir.x,-dir.z)
		actor._physics_process_impl(1./60.)
	var release := event.duplicate() as InputEventKey
	release.pressed = false
	Input.parse_input_event(release)
	Input.flush_buffered_events()
	# Physics is driven manually here. Let the player process the release
	# before starting a job, just as it would on the next tick in the game.
	await physics_frame
	actor._physics_process_impl(1./60.)

func _build_house() -> void:
	actor.position = FRONT
	actor.rotation = Vector3.ZERO
	_aim(MEADOW+Vector3.UP*.5)
	_supplies(FRONT+Vector3.RIGHT*2.45)
	await _key(KEY_K)
	await _click("[F6]",world.hud.craft_panel)
	check(is_instance_valid(ui.panel) and not world.hud.craft_panel_visible,"K to the construction manual")
	if failures: return
	await _click(Lang.t("Materiales","Materials"))
	await _frame("materiales")
	await _click(Lang.t("Casa","House"))
	await _frame("cuaderno")
	check(ui.selected=="Foot" and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE,"Select stone footings in the real HUD")
	if failures: return
	await _click(Lang.t("Presentar pieza","Preview part"))
	check(is_instance_valid(ui.ghost) and actor.has_meta("construction_preview"),"Preview the actual stonework")
	if failures: return
	await _key(KEY_R)
	check(ui.turn==1,"R rotates by one increment")
	await _key(KEY_ESCAPE)
	check(not actor._building_busy() and site.bases.is_empty(),"Escape leaves no ghost, work or structure")
	await _key(KEY_F6)
	await _click(Lang.t("Presentar pieza","Preview part"))
	await _frame("replanteo")
	if is_instance_valid(ui.guide): print("LAYOUT ",ui.guide.text)
	await _key(KEY_ENTER)
	check(site.work.jobs.has(1) and actor.has_meta("construction_work") and world.hud.countdown_label.visible,
		"Enter starts a timed build")
	if failures: return
	_finish()
	var first: Dictionary = site.bases.values().front()
	if not _make("Floor",first) or not _make("Frame",first): return
	actor.position = FRONT+Vector3.RIGHT*3.
	_supplies(actor.position+Vector3.RIGHT)
	if not _make("Extend",first,1): return
	var second: Dictionary = site.bases.values().back()
	if not _make("Floor",second) or not _make("Frame",second): return
	var frame: Dictionary = site.rules.find(second.id,"Frame")
	check(site.bodies[second.id].shapes.size()==2 and site.bodies[frame.id].shapes.size()==5
		and frame.spent.V==5,"Shared sill: charge only two new piers, two posts and three beams")
	actor.position = first.pos
	_supplies(first.pos)
	if not _make("Wall",first,3) or not _make("Window",first,2) or not _make("Shutter",first,2): return
	if not _make("Roof",first) or not _make("Jamb",first) or not _make("Threshold",first): return
	actor.position = second.pos
	_supplies(second.pos)
	if not _make("Window",second) or not _make("Wall",second,2) or not _make("Wall",second,1): return
	if not _make("Roof",second) or not _make("Crate",second,2): return
	actor.position = FRONT
	if not _make("Leaf",first): return
	var door := site.rules.find(first.id,"Leaf")
	_aim(Book.anchor(door))
	await _key(KEY_F6)
	await _click(Lang.t("Cierres y obra","Locks & repairs"))
	await _click(Book.title("Dial"))
	await _click(door.id+" ")
	if failures: return
	await _pin()
	_finish()
	check(door.mode=="Dial" and not door.open,"Fitting a combination lock never opens the door")
	if failures: return
	_tidy()
	await physics_frame
	await physics_frame
	var chest := site.rules.find(second.id,"Crate",0,2)
	actor.position = second.pos+Vector3.BACK*.63
	_aim(chest.pos+Vector3.UP*.38)
	await _key(KEY_K)
	check(world._backpack_action==site.chests["work_"+chest.id] and is_instance_valid(world._backpack_panel),
		"K reaches the chest inside the locked cabin")
	if failures: return
	await _key(KEY_ESCAPE)
	await _key(KEY_F,102)
	check(world._backpack_action==site.chests["work_"+chest.id],"F opens the same chest")
	if failures: return
	await _key(KEY_K)
	check(world._backpack_panel==null,"K closes the chest")
	actor.position = FRONT
	_aim(Book.anchor(door))
	check(actor._get_aimed_interaction_target()==site.bodies[door.id].get_child(0),"The reticle hits the oak door")
	await _move(KEY_UP,38)
	check(actor.position.z>first.pos.z+1.85 and actor.position.z<first.pos.z+2.1,"The locked front door actually stops the player on the steps")
	actor.position = FRONT
	_aim(Book.anchor(door))
	await _key(KEY_F,102)
	await _pin("codigo")
	check(door.open and not world.hud.chat_open and not actor._building_busy(),"F and the real PIN field open the door")
	if failures: return
	world.hud.set_process(false)
	world.hud.hide()
	await create_timer(.4).timeout
	await _view("entrada",MEADOW+Vector3(2.9,1.7,5),MEADOW+Vector3(.3,1.47,1.25),41)
	await _move(KEY_UP,46)
	check(actor.position.z<first.pos.z+.6 and absf(actor.position.y-first.pos.y)<.18,"Walk over the entry steps and through the opening")
	await _move(KEY_DOWN,46)
	check(actor.position.z>first.pos.z+2.65,"Walk back outside")
	actor.position = FRONT
	_aim(Book.anchor(door))
	await _key(KEY_F,102)
	check(not door.open,"F closes the open leaf from outside")
	actor.position = FRONT+Vector3.LEFT*1.72
	await create_timer(.4).timeout
	await _view("casa",MEADOW+Vector3(9,4,10),MEADOW+Vector3(1.5,1.68,0),30)
	actor.position = second.pos
	actor.inventory.items.append(Item.create("Tela de camuflaje","material",.8,2))
	if not _make("Veil",second) or not _make("Screen",second,1): return
	check(not actor.inventory.has_item_name("Tela de camuflaje") and site.rules.enclosed(first.pos)==false,
		"Two nets, one per attachment; the open window still lets air in")
	await _view("redes",MEADOW+Vector3(7,5.6,6.7),MEADOW+Vector3(2,2.15,0),38)
	for net in [site.rules.find(second.id,"Veil"),site.rules.find(second.id,"Screen",0,1)]:
		if not _make("Recover",net): return
	check(actor.inventory.has_item_name("Tela de camuflaje"),"Recovered netting can be used on another structure")

func _pin(label := "") -> void:
	check(is_instance_valid(ui.pin) and ui.pin.text.is_empty(),"The PIN field starts empty")
	if failures: return
	actor._notification(Node.NOTIFICATION_WM_WINDOW_FOCUS_IN)
	await _key(KEY_T,116)
	await _key(KEY_TAB)
	check(not world.hud.inventory_visible and not world.hud.chat_open and ui.pin.text.is_empty()
		and Input.mouse_mode==Input.MOUSE_MODE_VISIBLE,"No inventory, game keys or chat while entering a code")
	if failures: return
	for digit in [0,9,3,7]:
		await _key(KEY_0+digit,48+digit)
	check(ui.pin.secret and ui.pin.text=="0937" and not actor._aerial_camera and not actor._left_camera,
		"Four masked digits, no debug camera or quick slot")
	if not label.is_empty(): await _frame(label)
	await _key(KEY_ENTER)

func _gate() -> void:
	actor.position = GATE+Vector3.BACK*2.1
	_supplies(actor.position)
	site.request({"op":"Stakes","point":GATE})
	_finish()
	if not result.is_empty():
		check(false,"Fence posts: "+result)
		return
	var base: Dictionary = site.bases.values().back()
	if not _make("Fence",base): return
	var gate := site.rules.find(base.id,"Fence")
	if not _make("Gate",gate) or not _make("Lock",gate) or not _make("Straps",gate): return
	site.impact(gate.id,PlayerController.RIFLE_NAME)
	await _key(KEY_F6)
	await _click(Lang.t("Cierres y obra","Locks & repairs"))
	await _click(Book.title("Repair"))
	await _frame("reparar")
	await _click(gate.id+" ",ui.detail)
	if failures: return
	_finish()
	check(gate.hp==1080 and site.key_count(gate)==2,"Repair the selected plated gate without replacing its lock")
	if failures: return
	actor.inventory.add_item(Item.create("Tela de camuflaje","material",.8))
	_tidy()
	await physics_frame
	await _view("cerrojo",GATE+Vector3(-1,1.52,1.45),GATE+Vector3(-.05,1.05,0),35)
	if not _make("Screen",base): return
	await _view("camuflaje",GATE+Vector3(-2.9,1.56,4.8),GATE+Vector3(0,1.05,0),31)
	_aim(Book.anchor(gate))
	await _key(KEY_F,102)
	check(gate.open and site.key_count(gate)==2,"F uses the key through the net")
	if failures: return
	actor.position += Vector3.LEFT*2.7
	await create_timer(.4).timeout
	await _view("porton",GATE+Vector3(4.28,2.5,6.6),GATE+Vector3(0,1,-.35),31)

func _tower() -> void:
	actor.position = TOWER+Vector3.BACK*3
	_supplies(actor.position)
	site.request({"op":"Foot","point":TOWER})
	_finish()
	if not result.is_empty():
		check(false,"Tower footings: "+result)
		return
	var base: Dictionary = site.bases.values().back()
	if not _make("Floor",base): return
	for level in 3:
		actor.position = base.pos+Vector3(1.,Book.RISE*level,.03)
		_supplies(actor.position)
		if not _make("Frame",base,0,level): return
		if level==2: break
		for side in [1,2,3]:
			if not _make("Brace",base,side,level): return
		for op in ["Loft","Ladder","Hatch"]:
			if not _make(op,base,0,level): return
	actor.position = base.pos+Vector3.UP*5.4
	for side in 4:
		if not _make("Parapet",base,side,2): return
	if not _make("Fly",base,0,2) or not _make("Screen",base,0,2): return
	_tidy()
	await _view("atalaya",TOWER+Vector3(-7,5.1,12.4),TOWER+Vector3(.65,4.27,0),39)
	await _view("puesto",TOWER+Vector3(4.9,7.62,5.3),TOWER+Vector3(0,7.07,0),32)
	var hatch := site.rules.find(base.id,"Hatch",1)
	actor.position = base.pos+Vector3(-1,5.4,0)
	await physics_frame
	_aim(Book.anchor(hatch))
	var handle = actor._get_interaction_target()
	result = "No request"
	await _key(KEY_F,102)
	if not hatch.open:
		print("HATCH target=",handle," expected=",site.bodies[hatch.id].get_child(0),
			" reachable=",site.rules.within(actor,hatch,2.65)," clear=",site.rules.can_swing(hatch)," result=",result)
	check(hatch.open,"F opens the upper hatch from the side board")
	await create_timer(.4).timeout
	await _view("trampilla",TOWER+Vector3(.95,8,1.2),TOWER+Vector3(.0,5.58,.0),47)
	await _view("conjunto",MEADOW+Vector3(1.5,6.6,13.5),MEADOW+Vector3(.15,3.42,0),44)
	await _move(KEY_DOWN,54)
	check(absf(actor.position.y-base.pos.y-Book.RISE)<.18,"Down arrow descends to the intermediate landing")
	_aim(Book.anchor(hatch))
	await _key(KEY_F,102)
	check(not hatch.open,"F can close the upper hatch from below")
	_aim(Book.anchor(hatch))
	await _key(KEY_F,102)
	check(hatch.open,"F opens a hatch 2.7 m above the feet")
	actor.position = base.pos+Vector3(0,Book.RISE,.15)
	await _move(KEY_UP,54)
	check(absf(actor.position.y-base.pos.y-Book.RISE*2)<.18,"Up arrow climbs through the open hatch")

func _breach() -> void:
	var door := site.rules.find(site.bases.values()[0].id,"Leaf")
	actor.position = FRONT+Vector3.LEFT*1.68
	for i in 2:
		site.impact(door.id,"cannon")
	await create_timer(.6).timeout
	check(door.hp==0 and site.bodies[door.id].shapes.is_empty() and not site.bodies[door.id].visual.get_children().is_empty(),
		"The breached opening has splinters but no lock or collision")
	await _view("brecha",MEADOW+Vector3(2.3,1.5,5.5),MEADOW+Vector3(.3,1.23,1.23),39)

func _stairs() -> void:
	actor.position = STAIRS+Vector3.BACK*3
	_supplies(actor.position)
	site.request({"op":"Foot","point":STAIRS})
	_finish()
	check(result.is_empty(),"Stair tower footings: "+result)
	if failures: return
	var base: Dictionary = site.bases.values().back()
	if not _make("Floor",base): return
	for level in 2:
		actor.position = base.pos+Vector3.UP*level*Book.RISE
		for i in 2: _supplies(actor.position)
		if not _make("Frame",base,0,level): return
		for side in [1,2,3]:
			if not _make("Brace",base,side,level): return
		if not _make("Deck",base,0,level) or not _make("Flights",base,0,level): return
	_tidy()
	site.supplies.load_at(STAIRS+Vector3(.3,0,-2.42),{"V":2},0.)
	var lot: Dictionary = site.rows.values().back()
	actor.position = STAIRS+Vector3(-2.9,0,2.15)
	actor.velocity = Vector3.ZERO
	await physics_frame
	await _view("escalera",STAIRS+Vector3(-5,4.6,8.2),STAIRS+Vector3(0,3.1,2.65),61)
	await _view("empalme",STAIRS+Vector3(-4,3.3,7.3),STAIRS+Vector3(-.76,2.94,5.01),43)
	var route := Building.stair_route(base.pos,actor.position)
	var health: float = actor.stats.health
	for i in route.size():
		var target: Vector3 = route[i]
		await _move(KEY_UP,170,target)
		check(actor.position.distance_to(target)<.18 and actor.is_on_floor() and actor.stats.health==health,
			"Walk %s on stairs, got %s"%[target-base.pos,actor.position-base.pos])
		if failures: return
		if i==9:
			await _view("descansillo",STAIRS+Vector3(-5,9.5,8.5),STAIRS+Vector3(0,5.17,2.7),54)
			var edge: Vector3 = base.pos+Vector3(.6,5.4,-.96)
			await _move(KEY_UP,80,edge)
			await _key(KEY_F6)
			await _click(Lang.t("Carga y llaves","Cargo & keys"))
			await _click(Book.title("Hoist"))
			_finish()
			check(absf(lot.pos.y-base.pos.y-5.4)<.01,"Hoist the same beams to the lookout: "+result)
			if failures: return
			await _move(KEY_UP,80,target)
	print("STAIRS_OK ground -> 5.40 m -> ground, hoisted ",Book.weight(lot.stock)," kg, hp=",actor.stats.health)
