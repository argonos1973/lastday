extends SceneTree
## Use the actual GLB pivots and audio mixer, without a saved game or a listener.
const Fixture = preload("res://scripts/RowboatRegression.gd")
const Rescue = preload("res://scripts/RescueHelicopter.gd")
const Attack = preload("res://scripts/Apache.gd")
const Truck = preload("res://scripts/Humvee.gd")
const SeaAudio = preload("res://scripts/SeaAmbience.gd")
var errors := 0

func _initialize() -> void:
	call_deferred("run")

func check(ok: bool, label: String) -> void:
	print("PASS " if ok else "FAIL ",label)
	errors += int(not ok)

func run() -> void:
	var world := Fixture.TestWorld.new()
	root.add_child(world)
	current_scene = world
	world.player = Fixture.TestPlayer.new()
	world.add_child(world.player)
	world.player.camera.make_current()
	root.audio_listener_enable_3d = true
	var rescue := Rescue.new()
	var apache := Attack.new()
	var truck := Truck.new()
	for vehicle in [rescue,apache,truck]:
		world.add_child(vehicle)
		vehicle.set_physics_process(false)
		vehicle.set_process(false)
	for heli in [rescue,apache]:
		_test_rotors(heli)
	await _test_mix(world,rescue,apache,truck)
	world._scene_quitting = true
	world.free()
	await create_timer(.2).timeout
	print("ROTOR errors=",errors)
	quit(int(errors>0))

func _test_rotors(heli: Rescue) -> void:
	var label := heli.vehicle_kind+" "
	var main := heli._main_rotor
	var tail := heli._tail_rotor
	var tail_count := 4 if heli is Attack else 2
	heli.occupant = 2 # no pilot puppet on this observer yet
	heli.landed = false
	heli.rpm = 1
	var losses := []
	for fps in [12.0,15.0,20.0,24.0,30.0,60.0,90.0,120.0,32*4/TAU,102*tail_count/TAU]:
		for i in 12:
			var a := main.basis.x
			var b := tail.basis.y
			heli._process(1.0/fps)
			var da := a.signed_angle_to(main.basis.x,Vector3.UP)
			var db := b.signed_angle_to(tail.basis.y,Vector3.RIGHT)
			# A forward turn past half the blade pitch reads as reverse motion.
			if da < .03 or da >= PI/4 or db < .03 or db >= PI/tail_count:
				losses.append([snappedf(fps,.01),snappedf(da,.01),snappedf(db,.01)])
				break
	check(losses.is_empty(),label+"forward motion at variable frame rates, bad [fps,main,tail]="+str(losses))
	heli.rpm = .65
	var old := main.basis
	heli._process(.05)
	check(not main.basis.is_equal_approx(old),label+"autorotation")
	heli.rpm = 0
	old = main.basis
	heli._process(.05)
	check(not main.basis.is_equal_approx(old),label+"airborne before first RPM sample")
	heli.landed = true
	heli.occupant = 0
	old = main.basis
	var old_tail := tail.basis
	heli._process(.05)
	check(main.basis.is_equal_approx(old) and tail.basis.is_equal_approx(old_tail) and not heli._engine.playing,
		label+"parked rotors stop")

func _test_mix(world: Node, rescue: Rescue, apache: Rescue, truck: Truck) -> void:
	var audio := AudioSystem.new()
	world.add_child(audio)
	audio.set_process(false)
	audio.player = world.player
	audio._create_players()
	var sea := SeaAudio.new()
	world.add_child(sea)
	sea.set_process(false)
	var bus := AudioServer.get_bus_index(audio.wind_player.bus)
	check(bus>0 and sea._offshore.bus==audio.wind_player.bus and sea._player.bus==audio.rain_player.bus
		and audio.forest_player.bus==audio.river_player.bus and audio.animal_call_player.bus==audio.wind_player.bus,
		"Weather, sea, forest, water and animals share a separate outdoor mix")
	if bus<=0:
		return
	var meter := AudioEffectCapture.new()
	meter.buffer_length = 1
	var slot := AudioServer.get_bus_effect_count(0)
	AudioServer.add_bus_effect(0,meter)
	await process_frame
	await process_frame
	audio.wind_player.stream = load(AudioSystem.WIND_PATHS[0])
	audio.wind_player.volume_db = -5
	audio.wind_player.play()
	var outside := await _level(meter)
	for heli in [rescue,apache]:
		heli.occupant = 2
		heli.landed = false
		audio._process(.05)
		check(not AudioServer.is_bus_mute(bus),"An aircraft overhead does not mute a walker")
		heli.crew[0] = 1
		heli._sync_crew()
		audio._process(.05)
		var cabin := await _level(meter)
		check(outside>.0001 and cabin<.00001 and AudioServer.is_bus_mute(bus),"Passenger does not hear wind")
		heli.rpm = 1
		heli._process(.05)
		audio._process(.05)
		var riding := await _level(meter)
		check(AudioServer.is_bus_mute(bus) and riding>.0001,"Passenger hears the running rotor over the isolated mix")
		heli.crew[0] = 0
		heli._sync_crew()
		heli.occupant = 1
		world.player.begin_rowing(heli)
		heli._process(.05)
		audio._process(.05)
		var powered := await _level(meter)
		print("MIX ",heli.vehicle_kind," wind=",outside," cabin_wind=",cabin," passenger=",riding," pilot=",powered)
		check(AudioServer.is_bus_mute(bus) and powered>.0001 and not AudioServer.is_bus_mute(0),
			"Pilot hears rotor, not ambience; Master stays untouched")
		heli._engine.stop()
		world.player.end_rowing(Vector3.ZERO)
		audio._process(.05)
		check(not AudioServer.is_bus_mute(bus) and await _level(meter)>.0001,"Outside mix returns after exit")
	truck.occupant = 1
	world.player.rowing_boat = truck
	audio._process(.05)
	check(not AudioServer.is_bus_mute(bus),"Driving does not apply helicopter isolation")
	world.player.rowing_boat = apache
	audio._process(.05)
	audio.free()
	check(not AudioServer.is_bus_mute(bus),"Closing a world in flight releases the outdoor mix")
	AudioServer.remove_bus_effect(0,slot)

func _level(meter: AudioEffectCapture) -> float:
	# Sample mixer time, not the first long frame after the GLBs load.
	await create_timer(.1).timeout
	meter.clear_buffer()
	var deadline := Time.get_ticks_msec()+1000
	while meter.get_frames_available()<4096 and Time.get_ticks_msec()<deadline:
		await process_frame
	check(meter.get_frames_available()>=4096,"Mixer produced samples")
	var peak := 0.0
	for pair in meter.get_buffer(meter.get_frames_available()):
		peak = maxf(peak,pair.length())
	return peak
