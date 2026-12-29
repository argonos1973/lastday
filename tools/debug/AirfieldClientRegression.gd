extends "res://tools/debug/NorthValleyClientRegression.gd"
## Inspect the imported kit rather than another copy of the physics boxes.
const Base = Pass.Airbase
const Vega = preload("res://scripts/SouthSites.gd")

func run() -> void:
	if DisplayServer.get_name()=="headless":
		push_error("AirfieldClientRegression requires a renderer")
		quit(1)
		return
	var out := _preview_output()
	if not out.is_empty():
		DirAccess.make_dir_recursive_absolute(out)
	var world := await generate_world(World.new(),false,true)
	world.survivor_bot_mgr = null
	world.day_cycle.fixed_time = true
	world.day_cycle.time_of_day = 12
	world.day_cycle._update_lighting()
	var camera := Camera3D.new()
	camera.far = 3000
	camera.position = Base.ORIGIN+Vector3(79,63,-110)
	world.add_child(camera)
	camera.look_at(Base.ORIGIN)
	camera.make_current()
	world.player = camera
	for id in ["LinceControl","VegaControl"]:
		await _stairs(world,world.get_node(id))
	var count := 0
	for id: String in world.world_actions_by_id:
		if id.begins_with("airfield_"):
			count += 1
			check(world.has_node("Pickup_"+id),"Visible supply "+id)
			var node := world.get_node_or_null("Pickup_"+id) as Node3D
			if node:
				var bounds := AABB(Vector3.INF,Vector3.ZERO)
				for mesh: MeshInstance3D in node.find_children("*","MeshInstance3D",true,false):
					if mesh.visible:
						var part := mesh.global_transform*mesh.get_aabb()
						bounds = bounds.merge(part) if bounds.position.is_finite() else part
				var pos: Vector3 = world.world_actions_by_id[id].position
				var offset := bounds.get_center()-pos
				check(absf(offset.x)<.04 and absf(offset.z)<.04 and absf(bounds.position.y-pos.y+.059)<.018,
					"Supply rests on its chest: "+id+" offset="+str(offset))
				if id.ends_with("loot_m4") or id.ends_with("loot_rifle"):
					check(bounds.size.y<.19 and bounds.size.z>1.0,"Rifle lies flat: "+id)
	check(count==24,"Both pairs of tents are stocked")
	for heading in ["09","27"]:
		var number: Label3D = world.get_node("SouthernPlains/Runway"+heading)
		var inbound := number.global_position.direction_to(Vega.Roads.RUNWAY)
		check(number.global_basis.y.normalized().dot(inbound)>.99,"Read "+heading+" from the approach, not on departure")
	var runway := world.find_child("VegaBeacons",true,false) as MultiMeshInstance3D
	var pads := world.find_child("LinceBeacons",true,false) as MultiMeshInstance3D
	for night in [false,true]:
		world.day_cycle.time_of_day = 23 if night else 12
		world.day_cycle._update_lighting()
		world.day_cycle.time_changed.emit()
		check(runway != null and runway.is_visible_in_tree()==night,"Runway lamps follow the airport clock")
		check(pads != null and pads.is_visible_in_tree()==night,"Landing lights follow the airbase clock")
		if out.is_empty():
			continue
		var views := [
			["lince",Base.ORIGIN,Vector3(79,63,-110),Vector3(0,1,0)],
			["torre",Base.CONTROL,Vector3(14,4,-26),Vector3(0,10,0)],
			["escalera",Base.CONTROL,Vector3(-1.4,1.68,-4.03),Vector3(-1.5,2.8,1.8)],
			["control",Base.CONTROL,Vector3(2.93,17.21,-2.08),Vector3(-.55,16.79,-6.5)],
			["visor",Base.CONTROL,Vector3(-4.14,17.6,-4.26),Vector3(25,4,-36)],
			["campamento",Base.TENTS[0],Vector3(-10,4.7,19),Vector3(6,1,-2)],
			["armeria",Base.TENTS[0],Vector3(.27,2.21,5.75),Vector3(0,1.35,-2.68)],
			["municion",Base.TENTS[0],Vector3(-1.28,2.07,-2.4),Vector3(-2.49,.94,-3.21)],
			["vega",Vega.FIELD,Vector3(-156,96,212),Vector3(-26,0,10)],
			["terminal",Vega.TERMINAL,Vector3(-29,4.51,-46),Vector3(0,5,0)],
			["avion",Vega.FIELD+Base.Field.FREIGHT,Vector3(-10,3.1,9),Vector3(0,1.75,0)],
			["aproximacion",Vega.Roads.RUNWAY,Vector3(-702,30,-14),Vector3(-280,0,-10)],
			["pista-27",Vega.Roads.RUNWAY,Vector3(652,38,0),Vector3(486,0,0)],
			["vega-torre",Vega.TOWER,Vector3(16,3.3,26),Vector3(0,10,0)],
			["vega-control",Vega.TOWER,Vector3(1.94,17.45,3),Vector3(0,16.46,6.45)],
			["tiendas-vega",Vega.TENTS[0],Vector3(13,4.2,-23),Vector3(-7,1.5,-1.6)],
			["intendencia",Vega.TENTS[1],Vector3(.02,1.94,-4.8),Vector3(0,1.42,1.9)],
			["mochila",Vega.TENTS[1],Vector3(.93,1.85,1.98),Vector3(2.52,1.13,3.32)],
		]
		for view in views:
			if night and not view[0] in ["torre","escalera","armeria","vega-control","aproximacion","terminal","lince","vega"]:
				continue
			var p: Vector3 = view[1]+view[2]
			world._north_landscape.follow(p,Vector3.ZERO)
			await _drain_sectors(world._north_landscape._sectors)
			await _capture(world,camera,out,view[0]+("-noche" if night else ""),p,view[1]+view[3],8)
	print("AIRFIELD_CLIENT failures=",failures)
	quit(int(failures>0))

func _stairs(world: World, tower: StaticBody3D) -> void:
	var art := StaticBody3D.new()
	art.collision_layer = 1 << 26
	art.collision_mask = 0
	for part in ["ControlHouse","Switchback"]:
		var shape := CollisionShape3D.new()
		shape.shape = tower.get_node(part).mesh.create_trimesh_shape()
		art.add_child(shape)
	tower.add_child(art)
	await physics_frame
	await physics_frame
	var space := world.get_world_3d().direct_space_state
	var worst := 0.0
	for i in 80:
		var s := 1 if i%20<10 else -1
		var p := tower.to_global(Vector3(-1.65*s,(i+.5)*.19,s*(-1.85+(.5+i%10)*.37)))
		for layer in [1,art.collision_layer]:
			var hit := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*.3,p+Vector3.DOWN*.3,layer))
			worst = maxf(worst,absf(hit.get("position",Vector3.INF).y-p.y))
			var lintel := space.intersect_ray(PhysicsRayQueryParameters3D.create(p+Vector3.UP*.27,p+Vector3.UP*2.75,layer))
			check(lintel.is_empty(),"Stairwell headroom "+str(p))
	check(worst<.035,"All tread centres match the walking planes: "+str(worst))
	print("TREADS ",tower.name," max deviation=",worst)
	art.free()
