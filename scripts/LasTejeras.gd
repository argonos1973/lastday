extends RefCounted
## The GLB and the physics-only manifest are two exports of the same Blender
## scene. Keep even the ruined walls in lot coordinates on both peers.
const Roads = preload("res://scripts/SouthRoutes.gd")
const Sites = preload("res://scripts/FrontierSites.gd")
const Supplies = preload("res://scripts/CoastSupplies.gd")
const Lights = preload("res://scripts/MarineLights.gd")
const Heritage = preload("res://scripts/Heritage.gd")
const LAYOUT = preload("res://assets/models/environment/village/las_tejeras_layout.tres")
const MODEL := "res://assets/models/environment/village/las_tejeras.glb"
const CENTER := Roads.TEJERAS
var _rooms := {}

func inside(p: Vector3) -> bool:
	if Roads.terrace(p.x,p.z,CENTER,Roads.GREEN)>0:
		return false
	for body: StaticBody3D in _rooms:
		if _rooms[body].has_point(body.to_local(p)):
			return true
	return false

func install(world, server: bool) -> void:
	var art: Node3D
	if not server:
		art = load(MODEL).instantiate()
		art.name = "LasTejeras"
		art.position = CENTER
		for part: MeshInstance3D in art.find_children("*","MeshInstance3D",true,false):
			Heritage.share_maps(part.mesh)
			part.visibility_range_end = 128 if str(part.name).begins_with("Mueble_") else 920
			part.visibility_range_end_margin = 10
		world.add_child(art)
		world.war_damage.cache_rubble(art)
	var lots: Dictionary = LAYOUT.get_meta("lots")
	for key: String in lots:
		var lot: Dictionary = lots[key]
		var body := Sites.structure(world,"Tejeras"+key,CENTER+lot.at)
		body.rotation.y = lot.yaw
		var first: int = world.wildlife_blockers.size()
		_walls(body,lot.solid)
		var end: int = world.wildlife_blockers.size()
		var intact: Node3D
		var ruin: Node3D
		if art != null:
			intact = art.get_node(key)
			if lot.strength:
				ruin = intact.get_node(key+"Ruin")
				ruin.hide()
				intact = intact.get_node(key+"House")
			if world.day_cycle != null:
				_lanterns(intact,lot.lamp,world.day_cycle)
		if not lot.strength:
			continue
		for bed: Vector3 in lot.bed:
			Sites.bed_at(body,bed)
		if not server and not lot.bed.is_empty():
			# Olmo and Botica both have a glazed rear bay and a free side wall.
			world.refuge_map.hang(body,Vector3(lot.room.position.x+.08,1.73,-.36),PI*.5,1.36)
		var id := "tejeras_"+key.to_lower()
		WindowGlass.install(world,body,id,key,intact)
		Sites.provisions(world,id,body.to_global(lot.supply)+Vector3.UP*.03,body.basis.z)
		_rooms[body] = lot.room
		body.set_meta(&"war_bounds",lot.room)
		body.set_meta(&"war_reach",maxf(lot.room.size.x,lot.room.size.z)*.5)
		world.war_damage.register(id,body,lot.strength,
			_collapse.bind(body,lot.debris,first,end,intact,ruin),[intact] if intact else [])
	Supplies.hand_pump(world,server,"tejeras",CENTER+lots.Plaza.pump,"south_pump_")
	world._create_fruit_tree(CENTER+lots.Plaza.fig,1,true)
	world._create_fruit_tree(CENTER+lots.Plaza.orange,0,true)
	world._create_fruit_tree(CENTER+lots.Plaza.orchard,0,true)

func _walls(body: StaticBody3D, boxes: Array) -> void:
	for box: Array in boxes:
		var rotation: Vector3 = box[2]
		Sites.solid(body,box[0],box[1],rotation.y,rotation.z,rotation.x)

func _collapse(_live: bool, body: StaticBody3D, debris: Array, first: int, end: int,
		intact: Node3D, ruin: Node3D) -> void:
	var world := body.get_parent()
	_rooms.erase(body)
	body.remove_meta(&"war_site")
	if intact != null:
		intact.hide()
		ruin.show()
	for child in body.get_children():
		if child is BedInteractable:
			var actor = world.player
			if is_instance_valid(actor) and actor.get("is_sleeping_on_bed") and actor.global_position.distance_to(child.bed_position)<.2:
				actor.stop_sleep()
		child.queue_free()
	for idx in range(first,end):
		world._index_wildlife_blocker(idx,false)
	_walls(body,debris)
	if world.south_nav != null:
		world.south_nav.refresh_tejeras()

func _lanterns(parent: Node3D, sockets: Array, clock: DayNightCycle) -> void:
	var lights := Lights.new()
	lights.name = "Lanterns"
	parent.add_child(lights)
	for p: Vector3 in sockets:
		lights.add_child(Lights.halo(p,Color(1,.64,.26),.25))
		lights.add_child(Lights.flood(p+Vector3.DOWN*.25,p+Vector3.DOWN,8,3.4))
	clock.time_changed.connect(lights._refresh.bind(clock))
	lights._refresh(clock)
