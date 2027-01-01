extends "res://tools/debug/ServerWorldRegression.gd"
## Use --preview-output=<directory> with a renderer for the two tower views.
## The same swept projectiles and probes run in the physics-only world.
const Field = preload("res://scripts/Airfield.gd")
const Damage = preload("res://scripts/WarDamage.gd")
const MASK := WindowGlass.LAYER | 5
var camera: Camera3D
var output := ""
var hits := []

func run() -> void:
	var dedicated := DisplayServer.get_name()=="headless"
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.get_slice("=",1)
			DirAccess.make_dir_recursive_absolute(output)
	var world := await generate_world(World.new(),dedicated,not dedicated)
	world.survivor_bot_mgr = null
	for craft in world.ground_vehicles.values()+world.helicopters.values()+world.east_boats.values():
		craft.set_physics_process(false)
	var damage: Damage = world.war_damage
	var count := 0
	for glass: WindowGlass in damage.glazing.values():
		count += glass.plan.panes.size()
		if dedicated:
			check(not glass._panel,"No display on the server: "+glass.site)
		elif is_instance_valid(glass._panel):
			var panel := glass._panel
			# Waves move the displayed boat, never the authoritative hull.
			var origin: Vector3 = world.east_boats.eastfish.visual.global_position if glass.site=="eastfish" else glass.global_position
			check(panel.global_position.distance_to(origin)<.05
				and glass.plan.surface<panel.mesh.get_surface_count(),"Window fit: "+glass.site)
		else:
			check(false,"Missing display: "+glass.site)
	print("WINDOWS ",count," panes in ",damage.glazing.size()," assemblies")
	if not dedicated:
		camera = Camera3D.new()
		world.add_child(camera)
		camera.make_current()
		world.day_cycle.fixed_time = true
		world.day_cycle.time_of_day = 12
		world.day_cycle._update_lighting()
	var control: WindowGlass = damage.glazing.VegaControl
	var other: WindowGlass = damage.glazing.LinceControl
	var desk := Vector3(.83,17.44,-6.56)
	var right := Vector3(2.45,17.44,-6.56)
	var post := Vector3(1.638,17.44,-6.56)
	if camera:
		camera.global_position = control.to_global(Vector3(1.25,17.35,-2.84))
		camera.look_at(control.to_global(Vector3(1.25,17.1,-6.56)))
		await _capture("Antes")
	await _shoot(control,post,Vector3.FORWARD,0)
	await _shoot(control,desk,Vector3.FORWARD,1)
	if camera:
		var sound := world.get_node_or_null("ShatteringGlass") as AudioStreamPlayer3D
		check(sound!=null and sound.playing and sound.stream.resource_path==WindowGlass.SOUND
			and sound.global_position.distance_to(control.to_global(desk))<.2,"One spatial recording at the impact")
		check(other._remaining==null and other._panel.get_surface_override_material(other.plan.surface)==null,
			"Sharing the tower mesh never breaks Lince")
		await _capture("Impacto")
	check(not _blocked(control,desk,Vector3.FORWARD) and _blocked(control,right,Vector3.FORWARD)
		and _blocked(control,post,Vector3.FORWARD),"Clear shot through one panel; intact bar and neighbour")
	check(other.broken.is_empty() and _blocked(other,desk,Vector3.FORWARD),"The second tower remains solid")
	await _shoot(control,Vector3(.52,5.41,-4.41),Vector3.BACK,2)
	if camera:
		await _capture("Despues")
		check(control._remaining.mesh.get_faces().size()==54*6,"Only the two struck panes are gone")
	await _shoot(other,right,Vector3.BACK,1)
	await _shoot(damage.glazing.house_1,Vector3(-2.52,2.59,-4.7),Vector3.BACK,1)
	await _shoot(damage.glazing.house_1_door,Vector3(.97,2.66,0),Vector3.FORWARD,1)
	await _shoot(damage.glazing.tejeras_botica,Vector3(-4.8,2.38,-5.41),Vector3.BACK,1)
	await _shoot(damage.glazing.VegaTerminal,Vector3(8.05,2.42,-12),Vector3.BACK,1)
	await _shoot(damage.glazing.Hangar1,Vector3(14,6.5,1.46),Vector3.LEFT,1)
	await _shoot(damage.glazing.west_Power,Vector3(3.87,1.89,-13),Vector3.FORWARD,1)
	await _shoot(damage.glazing.west_Hall,Vector3(-11.86,6.14,-25.51),Vector3.RIGHT,1)
	await _shoot(damage.glazing.RadioRoom,Vector3(-1.8,1.78,.1),Vector3.RIGHT,1)
	await _shoot(damage.glazing.faro,Vector3(-4.6,1.84,2),Vector3.LEFT,1)
	await _shoot(damage.glazing.ferrera_1,Vector3(-16.78,2.12,-5.98),Vector3.RIGHT,1)
	await _shoot(damage.glazing.eastfish,Vector3(3.9,11.2,3.47),Vector3.LEFT,1)
	await _shoot(damage.glazing.vega_1,Vector3(1.24,2.16,-.48),Vector3.LEFT,1)
	await _shoot(damage.glazing.humvee_1,Vector3(-.63,2.19,-1.05),Vector3.BACK,1)
	await _shoot(damage.glazing.senda_1,Vector3(-1.38,2.58,-1.02),Vector3.RIGHT,1)
	await _shoot(damage.glazing.jeep_1,Vector3(.36,2.04,-.14),Vector3.BACK,1)
	await _shoot(damage.glazing.cessna_1,Vector3(-.67,3.05,-.42),Vector3.RIGHT,1)
	await _reload(world,desk,right,dedicated)
	if dedicated:
		check_presentation(world,"glass")
	world.free()
	await process_frame
	print("GLASS_FAILURES=",failures)
	quit(int(failures>0))

func _capture(label: String) -> void:
	if output.is_empty():
		return
	for i in 3:
		await process_frame
	await RenderingServer.frame_post_draw
	root.get_texture().get_image().save_png(output.path_join(label+".png"))

func _blocked(glass: WindowGlass, point: Vector3, direction: Vector3, mask := MASK) -> bool:
	var ray := PhysicsRayQueryParameters3D.create(glass.to_global(point-direction*.54),glass.to_global(point+direction*.54),mask)
	return not glass.get_world_3d().direct_space_state.intersect_ray(ray).is_empty()

func _shoot(glass: WindowGlass, point: Vector3, direction: Vector3, expected: int) -> void:
	var label := glass.site+" "+str(point)
	hits.clear()
	check(_blocked(glass,point,direction),"Solid before: "+label)
	PlayerController.launch_firearm_projectiles(current_scene,glass.to_global(point-direction*.88),
		glass.global_basis*direction,Vector3.ZERO,[],PlayerController.M4_NAME,
		func(body,p,_d,_n): hits.append([body,p]))
	for i in 3:
		await physics_frame
	check(hits.size()==1 and glass.broken.size()==expected,"Impact: %s %s %s"%[label,hits,glass.broken])
	if expected:
		var mask := WindowGlass.LAYER if glass._hull else MASK
		check(not _blocked(glass,point,direction,mask),"No invisible sheet left: "+label)
		if glass._hull:
			check(not hits.is_empty() and hits[0][0]==glass.get_parent(),"Keep vehicle damage: "+label)
		if glass._panel:
			check(glass._remaining!=null and glass._panel.get_surface_override_material(glass.plan.surface)!=null,
				"Local glass surface changed: "+label)
	print("SHOT ",label," hit=",hits," gone=",glass.broken.keys())

func _reload(world: World, hole: Vector3, intact: Vector3, dedicated: bool) -> void:
	var state: Dictionary = JSON.parse_string(JSON.stringify(world.war_damage.save_state()))
	var copy := World.new()
	copy.net = world.net
	root.add_child(copy)
	copy.war_damage = Damage.new()
	copy.add_child(copy.war_damage)
	copy.war_damage.restore_state(state)
	Field.control(copy,dedicated,Vector3(-200,200,0),false)
	await physics_frame
	await physics_frame
	var tower: WindowGlass = copy.war_damage.glazing.VegaControl
	check(not _blocked(tower,hole,Vector3.FORWARD) and _blocked(tower,intact,Vector3.FORWARD),
		"JSON reload before tower registration preserves just the opening")
	check(not copy.has_node("ShatteringGlass"),"Restoring is silent")
	copy.free()
