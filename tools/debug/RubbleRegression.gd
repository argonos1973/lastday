extends "res://tools/debug/WallSectionRegression.gd"
## A rendered district: compare the actual instance transforms after flight
## against a cold world restored from a save made while the roof was falling.
const Truck = preload("res://scripts/Humvee.gd")
const Civil = preload("res://scripts/CivilVehicle.gd")
const Jeep = preload("res://scripts/Willys.gd")
const Graphics = preload("res://scripts/GraphicsSettings.gd")
const BLOCK := "city_02"
const LOWER := BLOCK+"_breach"
const UPPER := BLOCK+"_upper"
const EYE := Vector3(3,2.16,650)
const TARGET := Vector3(23,3.7,663)
var _frames := PackedInt64Array()
var _previous := 0
var _pipelines := 0
var _meter: AudioEffectCapture

class Viewer extends Node3D:
	var third_person_model: Node3D

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("RubbleRegression reads GPU instance transforms; use a real renderer")
		quit(1)
		return
	for arg in OS.get_cmdline_user_args():
		if arg.begins_with("--preview-output="):
			output = arg.get_slice("=",1)
			DirAccess.make_dir_recursive_absolute(output)
	var full := "--world" in OS.get_cmdline_user_args()
	await _load_district(full)
	var gun: Truck
	if full:
		gun = world.ground_vehicles.humvee_1
	else:
		gun = Truck.new()
		world._register_vehicle(gun,world.ground_vehicles,"humvee_range",Vector3(48,0,1090),0.)
	gun.set_physics_process(false)
	root.audio_listener_enable_3d = true
	var damage: Damage = world.war_damage
	if full:
		await world._prepare_world_entry_render()
	else:
		await damage.warm_impact(camera)
	var slots: Array = world.get_meta(&"cannon_impacts",[]).duplicate()
	check(damage.debris.is_empty() and not slots.is_empty() and slots.all(
		func(slot): return not slot.visible and not slot.is_processing() and not slot._sound.playing),
		"No live strike during preparation")
	for i in 60:
		await process_frame
	await _capture("fachada")
	if "--mix" in OS.get_cmdline_user_args():
		check(AudioServer.get_driver_name()!="Dummy","Use an audio device for --mix")
		_meter = AudioEffectCapture.new()
		# Capture the entire collapse, not just its first two seconds.
		_meter.buffer_length = 10.
		AudioServer.add_bus_effect(0,_meter)
	_pipelines = RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION)
	RenderingServer.frame_post_draw.connect(_sample)
	await create_timer(2.).timeout
	_report("intact")
	await _fire(gun,LOWER,4)
	var active := slots.filter(func(slot): return slot.is_processing())
	check(not active.is_empty() and active.all(func(slot):
		return slot._sound.stream.resource_path.ends_with("/shell_burst.wav")),
		"Masonry takes shell bursts, not the sound of hitting armour")
	await create_timer(3.3).timeout
	_report("breach")
	var first := _poses(LOWER)
	check(first.size()==18 and damage.is_ruined(LOWER),"Fallen ground-floor pier")
	await _fire(gun,UPPER,3)
	await create_timer(3.5).timeout
	_report("upper")
	var upper := _poses(UPPER)
	check(upper.size()==18 and damage.is_ruined(UPPER),"Fallen upper pier")
	await _capture("brechas")
	# The two openings share the west pier. Hit the north and south walls
	# as well; a shot into the original opening must not fell the building.
	await _other_walls(gun)
	var state: Dictionary = JSON.parse_string(JSON.stringify(damage.save_state()))
	var start := _poses(BLOCK)
	var fracture := world.get_node_or_null("Collapse/Fracture")
	check(fracture and fracture.find_children("*","MeshInstance3D",true,false).size()>=4,
		"The standing facade falls in sections on the live client")
	await create_timer(.58).timeout
	check(start!=_poses(BLOCK),"Thrown masonry travels before coming to rest")
	if not output.is_empty():
		await _capture("derrumbe")
		_previous = 0
	await create_timer(7.).timeout
	_report("collapse")
	RenderingServer.frame_post_draw.disconnect(_sample)
	if _meter:
		AudioServer.remove_bus_effect(0,AudioServer.get_bus_effect_count(0)-1)
	var roof := _poses(BLOCK)
	check(roof.size()==51 and roof!=start and _poses(LOWER)==first and _poses(UPPER)==upper,
		"Both fields stay fixed through the final collapse")
	check(not world.has_node("Collapse") and damage._demolition._sources.keys()==[BLOCK],
		"Dust is gone, only the main fire remains")
	check(slots==world.get_meta(&"cannon_impacts") and slots.all(
		func(slot): return not slot.visible and not slot.is_processing() and not slot._sound.playing),
		"Short bursts reuse and release the prepared effects, not the rubble")
	await _capture("calzada")
	await _capture("barrio",Vector3(7,23,640),Vector3(21,1,663))
	var road := 0
	for t: Transform3D in roof+upper+first:
		if absf(t.origin.x-9.)<2.7 and absf(t.origin.z-663.)<10.:
			road += 1
	check(road>0,"Debris landed in the driving lane")
	await _traffic()
	damage._demolition._process(Damage.RUIN_SMOKE+1.)
	await _capture("frio")
	check(roof==_poses(BLOCK),"Extinguishing the fire leaves the rubble in place")
	world.free()
	await process_frame
	await _load_district(full)
	for event: Array in state.smoke.values():
		event[3] -= Damage.RUIN_SMOKE+1.
	damage = world.war_damage
	damage.restore_state(state)
	await _capture("recarga")
	check(roof==_poses(BLOCK) and first==_poses(LOWER) and upper==_poses(UPPER),
		"Identical positions, rotations and scales on cold JSON reload")
	check(damage._demolition._sources.is_empty() and not world.has_node("Collapse") and damage._dust.is_empty(),
		"An old save does not replay the impact or rekindle the fire")
	check(damage._demolition.find_children("*","CollisionObject3D",true,false).is_empty(),
		"Small fragments never add a physics obstacle")
	print("RUBBLE pieces=",roof.size()+first.size()+upper.size()," road=",road,
		" wire_bytes=",var_to_bytes(damage.debris).size()," failures=",failures)
	world.free()
	await process_frame
	quit(int(failures>0))

func _load_district(full: bool) -> void:
	# This fixture bypasses Main._ready. Match the street camera and the
	# selected viewport profile rather than drawing 4 km at editor defaults.
	Graphics.apply_render_scale(root)
	Graphics.apply_detail(root)
	if full:
		world = await generate_world(World.new(),false,true)
		world.survivor_bot_mgr = null
		world.day_cycle.fixed_time = true
		world.day_cycle.time_of_day = 12
		world.day_cycle._update_lighting()
		camera = Camera3D.new()
		world.add_child(camera)
		camera.make_current()
		world.player = Viewer.new()
		world.add_child(world.player)
		world.player.position = EYE
	else:
		world = await _districts(false)
	world.day_cycle.set_process(false)
	camera.far = 500.
	camera.fov = 52
	camera.position = EYE
	camera.look_at(TARGET)
	if full:
		world._update_forest_visibility()
		world._update_grass_visibility()
		world._update_shadow_proximity()
		await world._prepare_world_entry_details()
	print("RUBBLE_VIEW ",Graphics.effective_snapshot(root)," far=",camera.far)
	world.war_damage.rubble_mesh("Olmo")

func _sample() -> void:
	var now := Time.get_ticks_usec()
	if _previous:
		_frames.append(now-_previous)
	_previous = now

func _report(phase: String) -> void:
	var sum := 0
	var slow := 0
	for t in _frames:
		sum += t
		slow += int(t>50000)
	_frames.sort()
	var n := _frames.size()
	var pipelines := RenderingServer.get_rendering_info(RenderingServer.RENDERING_INFO_PIPELINE_COMPILATIONS_SPECIALIZATION)
	if n:
		print("FRAMES %s n=%d fps=%.2f p95_ms=%.2f max_ms=%.2f over_50_ms=%d pipelines=%d" % [
			phase,n,n*1000000./sum,_frames[int(n*.95)]*.001,_frames[-1]*.001,slow,pipelines-_pipelines])
	_pipelines = pipelines
	_frames.clear()
	if _meter:
		var samples := _meter.get_buffer(_meter.get_frames_available())
		var peak := 0.
		for frame in samples:
			peak = maxf(peak,maxf(absf(frame.x),absf(frame.y)))
		print("RUBBLE_MIX ",AudioServer.get_driver_name()," ",phase," frames=",samples.size()," peak=",peak)
		check(_meter.get_discarded_frames()==0 and samples.size()>8192 and (phase=="intact" or peak>.01 and peak<1.),
			"Complete mix with audible hits and no clipping: "+phase)
		_meter.clear_buffer()

func _fire(gun: Truck, id: String, rounds: int) -> void:
	var bay: Section = world.war_damage._sites[id].root
	# Separate audio readback and pose comparisons from timing, but include
	# the very first frame of every burst, even when using --mix.
	await RenderingServer.frame_post_draw
	_frames.clear()
	for i in rounds:
		await physics_frame
		var hit := _ray(bay,Vector3(0,1.55,.15))
		if hit.is_empty():
			check(false,"No remaining target: "+id)
			return
		var begin := Time.get_ticks_usec()
		gun._contact(hit.collider,hit.position,45,hit.normal,901,null,-hit.normal)
		print("STRIKE ",id," round=",i+1," cpu_us=",Time.get_ticks_usec()-begin)
		if i<rounds-1:
			await create_timer(gun.SHOT_INTERVAL).timeout

func _other_walls(gun: Truck) -> void:
	var lot: Damage.Ruin = world.war_damage._sites[BLOCK].root
	for side in [Vector3.FORWARD,Vector3.BACK]:
		var point := lot.to_global(Vector3(0 if side.z<0 else -4.608,1.4,0))
		var probe := PhysicsRayQueryParameters3D.create(point+side*8,point,5)
		var hits := 3 if side.z<0 else 2
		for i in hits:
			await physics_frame
			var hit := world.get_world_3d().direct_space_state.intersect_ray(probe)
			if hit.is_empty():
				check(false,"Missing second or third bearing wall")
				return
			gun._contact(hit.collider,hit.position,45,hit.normal,901,null,-hit.normal)
			if side.z>0 and i==hits-1:
				break
			check(not world.war_damage.is_ruined(BLOCK),"Block holds until the last support")
			await create_timer(gun.SHOT_INTERVAL).timeout

func _poses(id: String) -> Array[Transform3D]:
	var result: Array[Transform3D] = []
	var field: Node3D = world.war_damage._demolition.get_node_or_null("Debris_"+id)
	if field:
		for node: MultiMeshInstance3D in field.get_children():
			for i in node.multimesh.instance_count:
				result.append(node.global_transform*node.multimesh.get_instance_transform(i))
	return result

func _traffic() -> void:
	for car: Truck in [Jeep.new(),Truck.new(),Civil.new(true),Civil.new()]:
		world._register_vehicle(car,world.ground_vehicles,car.vehicle_kind,Vector3(9,0,676),0.)
		car.set_physics_process(false)
		car.occupant = 1
		await physics_frame
		car.accept_input(1,Vector4(1,0,0,0))
		for i in 510:
			car.simulate(1./60.)
			if car.position.z<650:
				break
		check(car.position.z<650 and car.health==car.MAX_HEALTH,"Clear lane: "+car.vehicle_kind+" "+str(car.position))
		print("TRAFFIC ",car.vehicle_kind," m=",676.-car.position.z," hp=",car.health)
		world.ground_vehicles.erase(car.boat_id)
		car.free()

func _capture(label: String, at := EYE, target := TARGET) -> void:
	camera.position = at
	camera.look_at(target)
	for i in 6:
		await RenderingServer.frame_post_draw
	if not output.is_empty():
		check(root.get_texture().get_image().save_png(output.path_join(label+".png"))==OK,label)
