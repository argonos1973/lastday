extends RefCounted
## Loaded on graphical peers only. Preview and live pieces share the same
## library meshes; the preview never edits a shared surface material.
const Art = preload("res://scripts/Heritage.gd")
const Book = preload("res://scripts/construction/Catalog.gd")
const DoorAudio = preload("res://scripts/Door.gd")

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
		var part := Art.place(root,"construccion",entry[0],Vector3.ZERO,65 if small else 650)
		part.transform = Book.swing(row,entry)
		if tint != null:
			part.material_override = tint
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	return root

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
