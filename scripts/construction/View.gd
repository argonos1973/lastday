extends Node3D
## Loaded on graphical peers only. Preview and live pieces share the same
## library meshes; the preview never edits a shared surface material.
const Art = preload("res://scripts/Heritage.gd")
const Book = preload("res://scripts/construction/Catalog.gd")
const Galley = preload("res://scripts/Galley.gd")
const DoorAudio = preload("res://scripts/Door.gd")
const TOOL_CLIPS := {
	"axe": ["res://assets/audio/construction/axe.wav", 0., 52.],
	"handsaw": ["res://assets/audio/construction/handsaw.wav", -6., 32.],
	"hammer": ["res://assets/audio/construction/hammer.wav", -3., 42.],
	"fittings": ["res://assets/audio/construction/fittings.wav", 1., 28.],
	"pickaxe": [AudioSystem.PICKAXE_STRIKES, -5., 42.],
}
var _tools := {}

func _ready() -> void:
	set_process(false)

func tool(worker: int, cue: String, at: Vector3, length: int, left: int) -> void:
	stop_tool(worker)
	if left<=0 or not TOOL_CLIPS.has(cue):
		return
	var end := Time.get_ticks_msec()+left
	_tools[worker] = {"cue":cue,"at":at,"start":end-length,"end":end,"voice":null}
	set_process(true)

func stop_tool(worker: int) -> void:
	if not _tools.has(worker):
		return
	var voice: AudioStreamPlayer3D = _tools[worker].voice
	if is_instance_valid(voice):
		voice.stop()
		voice.queue_free()
	_tools.erase(worker)
	set_process(not _tools.is_empty())

func stop_tools() -> void:
	for worker in _tools.keys():
		stop_tool(worker)

func _process(_delta: float) -> void:
	var site = get_parent()
	var listener = site.world.player
	if (site.networked and not site.world.net.is_connected) or (is_instance_valid(listener) and listener.is_dead):
		stop_tools()
		return
	var now := Time.get_ticks_msec()
	for worker in _tools.keys():
		var job: Dictionary = _tools[worker]
		if now>=job.end:
			stop_tool(worker)
			continue
		# Keep just the clock until the listener comes within earshot.
		if job.voice!=null or not is_instance_valid(listener):
			continue
		var clip: Array = TOOL_CLIPS[job.cue]
		if listener.global_position.distance_to(job.at)>clip[2]:
			continue
		var stream := load(clip[0]) as AudioStreamWAV
		if stream==null or stream.get_length()<=0.:
			stop_tool(worker)
			continue
		var voice := AudioStreamPlayer3D.new()
		voice.bus = AudioSystem.exterior_bus()
		voice.unit_size = 3.5
		voice.max_db = -3.
		voice.volume_db = clip[1]
		voice.max_distance = clip[2]
		if job.cue=="pickaxe":
			# The five-second mining interaction still needs its one-shot.
			stream = stream.duplicate()
			stream.loop_end = roundi(stream.mix_rate*stream.get_length())
			stream.loop_mode = AudioStreamWAV.LOOP_FORWARD
		voice.stream = stream
		add_child(voice)
		voice.global_position = job.at
		voice.play(fmod((now-job.start)*.001,stream.get_length()))
		job.voice = voice

func rack(parent: Node3D, kind: String) -> Node3D:
	return Art.place(parent,"construccion",Book.RACKS[kind],Vector3.ZERO,160)

func secure(parent: Node3D, center: Vector3, log_: bool) -> void:
	var stock := "Log" if log_ else "Stock"
	var foot := center-Vector3.UP*.19
	Art.place(parent,"construccion",stock,foot,160)
	Art.place(parent,"construccion",stock+"Straps",foot,85)

func draw(parent: Node3D, row: Dictionary, tint: Material = null) -> Node3D:
	var root := Node3D.new()
	parent.add_child(root)
	for entry in Book.mounts(row):
		var small: bool = row.kind in ["Load","Key"] or entry[0] in ["Lock","Dial","Split","Splinters"]
		var fitted: bool = entry[0] in Book.FITTED
		var part := Art.place(root,"hogar" if fitted else "construccion",entry[0],Vector3.ZERO,65 if small or fitted else 650)
		part.transform = Book.swing(row,entry)
		if tint != null:
			part.material_override = tint
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root

func pan(visual: Node3D, lit: bool, fish: bool, local: bool) -> void:
	var previous := visual.get_node_or_null("Meal")
	if previous != null:
		if previous.has_node("CloseUp") and previous.get_node("CloseUp").current:
			get_parent().world.player.camera.make_current()
		visual.remove_child(previous)
		previous.queue_free()
	if not lit:
		return
	var meal := Node3D.new()
	meal.name = "Meal"
	visual.add_child(meal)
	Art.place(meal,"hogar","Burner",Vector3.ZERO,45)
	var socket := Book.fixture("Stove")
	if fish:
		var food := Galley.fish_model(meal)
		food.position = socket + Vector3.UP*.073
		food.rotation = Vector3(0,-1.22,PI*.5)
		food.scale *= .84
		food.show()
	else:
		Art.place(meal,"hogar","Steak",Vector3.ZERO,45)
	if local and is_instance_valid(get_parent().world.player.camera):
		var lens := Camera3D.new()
		lens.name = "CloseUp"
		meal.add_child(lens)
		lens.position = socket+Vector3(.28,.72,.42)
		lens.look_at(meal.to_global(socket+Vector3(.09,.05,0)))
		lens.make_current()

func sound(parent: Node3D, at: Vector3, path: String, start: float, db: float, seconds := 0.) -> void:
	var player := AudioStreamPlayer3D.new()
	player.bus = AudioSystem.exterior_bus()
	player.unit_size = 6
	player.max_distance = 38
	player.max_db = -3
	player.volume_db = db
	player.stream = load(path)
	parent.add_child(player)
	player.global_position = at
	player.finished.connect(player.queue_free)
	player.play(start)
	if seconds > 0:
		var fade := player.create_tween()
		fade.tween_interval(seconds)
		fade.tween_property(player,"volume_db",-45.,.18)
		fade.tween_callback(player.queue_free)

func transition(assembly, previous: Dictionary) -> void:
	var current: Dictionary = assembly.row
	var point := Book.anchor(current)
	if current.hp == 0 and previous.hp > 0:
		if current.kind == "StoneWall":
			sound(assembly.site,point,"res://assets/audio/wall_break.wav",0,-6)
		else:
			# Just the dry wood snap, not the falling crown or a house collapse.
			sound(assembly.site,point,"res://assets/audio/tree_fall_small.wav",0,-3,.66)
		var player = assembly.site.world.player
		if is_instance_valid(player) and player.has_method("_spawn_impact_chips"):
			player._spawn_impact_chips(point,assembly.basis.z,Color(.46,.31,.18),false)
	elif (current.kind in Book.HINGED or current.get("split",false)) and previous.get("open",false) != current.open:
		var swing: Tween = assembly.create_tween()
		swing.set_parallel().set_trans(Tween.TRANS_SINE).set_ease(Tween.EASE_OUT)
		var mounts := Book.mounts(current)
		for i in mounts.size():
			var mesh: Node3D = assembly.visual.get_child(i)
			mesh.transform = Book.swing(previous,mounts[i])
			swing.tween_property(mesh,"transform",Book.swing(current,mounts[i]),.28)
		if current.kind == "Screen":
			return
		if current.open:
			sound(assembly.site,point,DoorAudio.DOOR_OPEN_SOUND,DoorAudio.DOOR_OPEN_START_SECONDS,7)
		else:
			sound(assembly.site,point,DoorAudio.DOOR_CLOSE_SOUND,DoorAudio.DOOR_CLOSE_START_SECONDS,5)
