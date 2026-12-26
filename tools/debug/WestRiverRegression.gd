extends "res://tools/debug/ServerWorldRegression.gd"
## Headless, isolated, full-size map. Row by steering the actual skiff; also
## raycast the route independently of the depth queries used by the boat.
const River = preload("res://scripts/bot_ai/BotRiverPassage.gd")
const West = River.West
const Course = River.Course
const Passage = preload("res://tools/debug/RiverBoatPassageRegression.gd")
const DT := 1.0/30.0
var world: World
var lifts := 0
var restored := false

func run() -> void:
	world = await generate_world()
	world.survivor_bot_mgr.free()
	world.survivor_bot_mgr = null
	world.player = Passage.TestRower.new()
	world.add_child(world.player)
	world.west_lock.set_physics_process(false)
	var hulls: Array[RID] = [world.player.get_rid()]
	for boat in [world.lake_rowboat] + world.east_boats.values():
		boat.set_physics_process(false)
		boat.set_process(false)
		hulls.append(boat.get_rid())
	_docks()
	_tributaries(hulls)
	await _gates(false)
	var path := River.western_channel(world.west_terrain)
	path.append_array(River.new().channel().slice(1))
	path.append(path.back()+Vector3.RIGHT*24)
	_clearance(path,hulls)
	var boat = world.east_boats.east2
	boat.settle_mooring()
	var shore: Dictionary = boat.find_exit_position()
	check(not shore.is_empty(),"Beach departure")
	if not shore.is_empty():
		world.player.position = shore.position
		boat.request_action(1,"enter")
		check(boat.occupant == 1,"Board the coastal rowboat")
		var approach := Vector3(path.back().x,Course.SEA_Y,boat.position.z)
		var home: Vector3 = boat.position
		var upstream := path.duplicate()
		upstream.reverse()
		upstream.push_front(approach)
		upstream.append(West.berth(West.PIER,-1))
		if _row(boat,upstream,"coast to flooded village"):
			await _gates(true)
			check(_disembark(boat) and absf(world.player.position.y-West.PIER.y) < .2,"Dry exit at San Miguel")
			_board(boat)
			path.append(approach)
			path.append(home)
			if _row(boat,path,"village to beach"):
				await _gates(false)
				check(_disembark(boat) and world.player.position.distance_to(shore.position) < 6,"Back on the original beach")
	check(lifts == 2, "Both strokes must continue through a saved game")
	boat.occupant = 0
	_empty_call()
	world.free()
	await process_frame
	print("WEST_RIVER_ERRORS=",failures)
	quit(int(failures != 0))

func _tributaries(exclude: Array[RID]) -> void:
	var terrain := world.west_terrain
	var space := world.get_world_3d().direct_space_state
	check(terrain.tributaries.size() == 3, "Three spring-fed channels must reach the gorge")
	for rows in terrain.tributaries:
		var last := INF
		var worst := 0.0
		var jump := 0.0
		var current := 0.0
		var missed := 0
		var leaks := 0
		var banks := 0
		for i in range(1, rows.size()):
			var row := rows[i]
			jump = maxf(jump,rows[i-1].y-row.y)
			for j in 8:
				var point := rows[i-1].lerp(row,(j+1)/8.0)
				var p := Vector3(point.x,West.water_level(point.x)+point.y,point.z)
				var depth := world.get_river_depth_at(p)
				var level := world.get_river_surface_y_at(p)
				var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*4,p-Vector3.UP*10,1)
				ray.exclude = exclude
				var hit := space.intersect_ray(ray)
				if hit.is_empty() or depth < .05 or level > last+.01 or absf(level-p.y) > .01:
					if missed < 3:
						print("WEST broken stream at ",p," depth=",depth," level=",level," previous=",last)
					missed += 1
				else:
					worst = maxf(worst,absf(level-depth-hit.position.y))
				last = level
				if point.y > 1.0:
					current = maxf(current,world.get_river_current_at(p).z)
					if world.east_boats.east2.contains_hull_at(p,0):
						missed += 1
				if point.y > .05:
					for side: int in [-1,1]:
						var edge := p + Vector3.RIGHT*side*(point.w+3*West.STEP-.1)
						if terrain.depth(edge) > .01 or not _bank_contact(p,edge,exclude):
							leaks += 1
						banks += 1
		var mouth := rows[-1]
		var river := terrain.section_at(mouth.x)
		check(jump > 8 and current > .5 and missed == 0 and worst < .005,
			"Continuous moving water over the physical bed, not a boat ramp")
		check(absf(last-river.y) < .001 and absf(mouth.z-river.z) < river.w,
			"Tributary must meet the navigable channel at the same height")
		check(banks > 0 and leaks == 0, "Raised water must end inside the banks, not in mid-air")
		print("WEST tributary mouth=",mouth.x," fall_m=",jump," samples=",(rows.size()-1)*8,
			" missed=",missed," banks=",banks," leaks=",leaks," bed_error_m=",worst)

func _bank_contact(wet: Vector3, dry: Vector3, exclude: Array[RID]) -> bool:
	# The creek is a clipped heightfield, not a ribbon ending at row.w.
	# Find the actual shoreline and check the solid side, including rock faces.
	var terrain := world.west_terrain
	for i in 10:
		var mid := wet.lerp(dry,.5)
		if terrain.depth(mid) > 0.0:
			wet = mid
		else:
			dry = mid
	var level := terrain.surface_y(dry.x,dry.z)
	if not is_finite(level):
		return false
	var top := Vector3(dry.x,level,dry.z)
	var ray := PhysicsRayQueryParameters3D.create(top+Vector3.UP*10,top-Vector3.UP*2,1)
	ray.exclude = exclude
	var hit := world.get_world_3d().direct_space_state.intersect_ray(ray)
	return not hit.is_empty() and hit.position.y >= level-.005

func _empty_call() -> void:
	var lock := world.west_lock
	var idle = world.east_boats.west_hall
	var caller = world.east_boats.west_village
	# The previous rower went offline. Don't close on the empty stern, but
	# allow a fresh call from the reservoir once it clears the gate.
	idle.position = Vector3(West.LOWER_GATE-2,West.TAILWATER-.2,West.LOCK_Z)
	caller.position = Vector3(West.UPPER_GATE-10,West.RESERVOIR-.2,West.LOCK_Z)
	caller.occupant = 1
	lock._physics_process(DT)
	check(not lock.moving(), "Do not lower a gate through a stationary hull")
	idle.position.x = lock.MID
	lock._physics_process(DT)
	check(lock.moving() and not caller.passenger_prompt().is_empty(), "An empty hull must not strand a caller")
	lock._physics_process(lock.STROKE)
	check(lock.level == West.RESERVOIR and absf(idle.position.y+idle.FLOAT_OFFSET-lock.level) < .001,
		"Empty boats float during the automatic call")
	caller.occupant = 0

func _board(boat) -> void:
	boat._request_times.clear()
	boat.request_action(1,"enter")
	check(boat.occupant == 1,"Reboard " + str(boat.boat_id))

func _disembark(boat) -> bool:
	boat._request_times.clear()
	boat.request_action(1,"exit")
	if boat.occupant != 0:
		return false
	world.player.position = boat.exit_position
	return GameConst.wading_depth(world,boat.exit_position,world.get_river_depth_at(boat.exit_position)) == 0

func _docks() -> void:
	for id: String in West.PORTS:
		var boat = world.east_boats[id]
		var exit: Dictionary = boat.find_exit_position()
		check(boat.contains_hull(boat.position) and not exit.is_empty(),"Landing missing at "+id)
		if exit.is_empty():
			continue
		world.player.position = exit.position
		check(not boat.contains_hull(exit.position) and West.deck_height(exit.position) != -INF, "Cannot row through "+id)
		_board(boat)
		check(_disembark(boat),"Dry boards at "+id)
		print("WEST dock ",id," at ",boat.position," -> ",world.player.position)

func _gates(high: bool) -> void:
	# The accelerated crossing executes thousands of ticks in one frame.
	# Let the physics server commit the Blender panels before probing them.
	await physics_frame
	await physics_frame
	var boat = world.lake_rowboat
	for gate in [West.UPPER_GATE,West.LOWER_GATE]:
		var p := Vector3(gate,world.west_lock.level,West.LOCK_Z)
		var open: bool = (gate == West.UPPER_GATE) == high
		var ray := PhysicsRayQueryParameters3D.create(p-Vector3.RIGHT*1.6,p+Vector3.RIGHT*1.6,1)
		check(world.get_world_3d().direct_space_state.intersect_ray(ray).is_empty() == open,"Physical gate at "+str(gate))
		check(boat.contains_hull_at(p,PI*.5) == open,"Hull clearance at "+str(gate))

func _restore(boat) -> void:
	var save := SaveGameHooks.collect_world_data(world)
	var data: Dictionary = JSON.parse_string(JSON.stringify({"west_lock":save.west_lock,"east_boats":{boat.boat_id:save.east_boats[boat.boat_id]}}))
	var before: Vector3 = boat.position
	world.west_lock.restore_state({})
	boat.occupant = 0
	boat.position = boat.mooring
	SaveGameHooks.restore_boats(world,data,world.player,boat.boat_id)
	check(boat.position.distance_to(before) < .005 and boat.occupant == 1 and world.west_lock.moving(),
		"Restart while afloat must restore the chamber before the vessel")
	print("WEST lock restart ",before," -> ",boat.position," level=",world.west_lock.level)
	lifts += 1

func _clearance(path: Array[Vector3], exclude: Array[RID]) -> void:
	var space := world.get_world_3d().direct_space_state
	var low := INF
	var length := 0.0
	var samples := 0
	var bad := 0
	for i in range(1,path.size()):
		var a := path[i-1]
		var b := path[i]
		if a.x < West.UPPER_GATE and b.x > West.LOWER_GATE:
			# The gate and moving chamber are checked during both strokes.
			continue
		check(b.y <= a.y+.001,"Uphill reach at " + str(b))
		length += a.distance_to(b)
		var steps := ceili(a.distance_to(b)/.8)
		for j in steps:
			var p := a.lerp(b,float(j)/steps)
			var line := world.get_river_surface_y_at(p)
			var ray := PhysicsRayQueryParameters3D.create(p+Vector3.UP*2.45,p-Vector3.UP*80,1)
			ray.exclude = exclude
			var hit := space.intersect_ray(ray)
			var draft: float = line-hit.position.y if not hit.is_empty() else -INF
			low = minf(low,draft)
			samples += 1
			if absf(p.y-line) > .055 or draft < .27 or world.west_terrain.hull_blocked(p):
				if bad < 12:
					print("WEST obstruction ",p," water=",line," draft=",draft," body=",hit.collider.name if not hit.is_empty() else "none")
				bad += 1
	print("WEST water length_m=",length," samples=",samples," min_draft=",low," blocked=",bad)
	check(bad == 0 and length > 4900, "Physical clearance between the village and sea")

func _row(boat, points: Array[Vector3], leg: String) -> bool:
	var elapsed := 0.0
	var worst := 0.0
	restored = false
	for p in points:
		var limit: float = boat.position.distance_to(p)/2.0 + 42.0
		var t := 0.0
		var stop: bool = p == points.back()
		while Vector2(p.x-boat.position.x,p.z-boat.position.z).length() > (.48 if stop else 1.05):
			var offset: Vector3 = p-boat.position
			var angle := wrapf(atan2(offset.x,offset.z)-boat.rotation.y,-PI,PI)
			var paddle := maxf(0,cos(angle)) if absf(angle) < 1.1 else 0.0
			if stop:
				paddle *= minf(1,Vector2(offset.x,offset.z).length()/4)
			boat.accept_input(1,Vector2(-clampf(angle*2.2,-1,1),-paddle))
			world.west_lock._physics_process(DT)
			boat.simulate(DT)
			if West.in_lock(boat.position) and world.west_lock.level > 26 and world.west_lock.level < 32:
				if not restored:
					for x in [West.UPPER_GATE,West.LOWER_GATE]:
						check(not boat.contains_hull_at(Vector3(x,0,West.LOCK_Z),PI*.5),"Both gates hold during transfer")
					_restore(boat)
					restored = true
			worst = maxf(worst,absf(boat.position.y+boat.FLOAT_OFFSET-world.get_river_surface_y_at(boat.position)))
			elapsed += DT
			t += DT
			if t > limit or worst > .02 or boat.occupant != 1:
				check(false,"%s stranded at %s -> %s, line error %.3f" % [leg,boat.position,p,worst])
				return false
	print("WEST ",leg," seconds=",elapsed," line_error=",worst," arrived=",boat.position)
	return true
