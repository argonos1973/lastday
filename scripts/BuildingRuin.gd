extends Node3D
## The standing parts can have unrelated parents (e.g. a door, its house
## and the ivy), but they share one surveyed footprint and one save ID.
const Sites = preload("res://scripts/FrontierSites.gd")
const Village = preload("res://scripts/LasTejeras.gd")
const Art = preload("res://scripts/Heritage.gd")
const WORKS = preload("res://assets/models/environment/heritage/reparacion_layout.tres")
var bounds: AABB
var footprint: AABB
var _profile: String
var _parts: Array
var _blockers: Array
var _shared: StaticBody3D
var _disabled: Array[CollisionShape3D] = []
var _parked := []
var _doors := {}
var _tower := []
var _controls := []
var _portals := []
var _galleries := []
var _passage := {}
var _rubble: StaticBody3D
var _stones := []
var _works := {}
var _village: StaticBody3D
var _rooms: Dictionary
var _intact: Node3D
var _ruin: Node3D
var sockets := {}
var _approaches := {}

func setup(id: String, pose: Transform3D, size: Vector3, profile: String,
		parts: Array, blockers: Array, shared: StaticBody3D) -> void:
	name = id
	transform = pose
	bounds = AABB(Vector3(-size.x*.5,-.5,-size.z*.5),size+Vector3.UP)
	footprint = pose*bounds
	set_meta(&"war_bounds",bounds)
	set_meta(&"war_reach",maxf(size.x,size.z)*.5)
	_profile = profile
	_parts = []
	_blockers = blockers
	_shared = shared
	for part in parts:
		attach(part)
	if shared:
		# One body owns the entire Lince apron. Never tag the fence or
		# another hangar as part of the building that was actually struck.
		var lots: Array = shared.get_meta(&"war_lots",[])
		lots.append(self)
		shared.set_meta(&"war_lots",lots)

func attach(part: Node3D) -> void:
	_parts.append(part)
	if not part.has_meta(&"war_site"):
		part.set_meta(&"war_site",str(name))

func contains(point: Vector3) -> bool:
	return footprint.has_point(point) and bounds.has_point(to_local(point))

func village(body: StaticBody3D, rooms: Dictionary, intact: Node3D, ruin: Node3D, room: AABB) -> void:
	_village = body
	_rooms = rooms
	_intact = intact
	_ruin = ruin
	bounds = room
	footprint = global_transform*bounds
	set_meta(&"war_bounds",bounds)

func _notification(what: int) -> void:
	if what==NOTIFICATION_PREDELETE:
		# Parked nodes have no tree owner. A world change must release them
		# even if this particular building was never rebuilt.
		for pair in _parked:
			if is_instance_valid(pair[1]):
				pair[1].free()
		if is_instance_valid(_rubble) and not _rubble.get_parent():
			_rubble.free()
		for entry in _works.values():
			if is_instance_valid(entry.body) and not entry.body.get_parent():
				entry.body.free()

func collapse(_live: bool) -> void:
	var damage := get_parent()
	var world = damage.world
	var id: String = get_meta(&"war_site")
	if _shared:
		_shared.get_meta(&"war_lots").erase(self)
		for child in _shared.get_children():
			if child is CollisionShape3D and not child.disabled and contains(child.global_position):
				_disabled.append(child)
				child.disabled = true
	if _village:
		_rooms.erase(_village)
		if _intact:
			_intact.hide()
			_ruin.show()
		# Keep the stable Tejeras body path, including on a cold load.
		for part in _village.get_children():
			if part is Node3D:
				park(part,world)
	else:
		for part in _parts:
			if is_instance_valid(part) and part.is_inside_tree():
				park(part,world)
	for index in _blockers:
		var blocker: Dictionary = world.wildlife_blockers[index]
		world._index_wildlife_blocker(index,false)
		if blocker.has("house_bounds"):
			_doors[index] = blocker.get("door")
			blocker.door = null
			blocker.erase("breach")
	if id == "city_watch":
		_tower = world._watchtower_climb
		world._watchtower_climb = []
	_controls = world._control_towers.filter(func(route): return route.id == id)
	for route in _controls:
		world._control_towers.erase(route)
	_portals = world._hut_portals.filter(func(portal): return contains(portal.pos))
	for portal in _portals:
		world._hut_portals.erase(portal)
	if world.south_sites != null:
		var galleries: Array = world.south_sites.galleries
		for route in galleries.duplicate():
			if contains(route.points[0]):
				_galleries.append(route)
				galleries.erase(route)
	if not _rubble:
		var first: int = world.wildlife_blockers.size()
		_rubble = Sites.structure(world,"Ruin_"+id,global_position)
		_rubble.set_meta(&"war_site",id)
		_rubble.global_basis = global_basis
		_install_debris(_rubble,damage)
		_stones = range(first,world.wildlife_blockers.size())
	else:
		world.add_child(_rubble)
		for index in _stones:
			world._index_wildlife_blocker(index,true)
	_settle_supplies(damage,id,_rubble)
	_navigation(world,true)

func _clear_rubble(world) -> void:
	if not _rubble.is_inside_tree():
		return
	world.remove_child(_rubble)
	if _ruin:
		_ruin.hide()
	for index in _stones:
		world._index_wildlife_blocker(index,false)

## The two construction kits and their roof layers are fixed Blender groups.
## Fit the footprint once, using the same transform for art and physics.
func rebuild(phase: int) -> void:
	if phase<2:
		return
	var damage := get_parent()
	var world = damage.world
	_clear_rubble(world)
	var wide := bounds.size.x>=17. and bounds.size.z>=12.
	var kit := "Nave" if wide else "Patio"
	var span := Vector3(19.1,1.,13.9) if wide else Vector3(9.1,1.,8.25)
	var fit := (bounds.size/span).min(Vector3(1.55,1.,1.55))
	fit.y = clampf(minf(fit.x,fit.z),.75,1.3)
	var offset := Vector3(bounds.get_center().x,0,bounds.get_center().z-.83*fit.z)
	for layer in range(2,phase+1):
		if _works.has(layer):
			var entry: Dictionary = _works[layer]
			if not entry.body.is_inside_tree():
				world.add_child(entry.body)
				for index in entry.indices:
					world._index_wildlife_blocker(index,true)
			continue
		var key := kit if layer==2 else kit+"Cubierta"
		var body := Sites.structure(world,key+"_"+str(name),to_global(offset))
		body.global_basis = global_basis
		body.set_meta(&"war_site",str(name))
		var first: int = world.wildlife_blockers.size()
		for marker: Array in WORKS.get_meta("lots")[key]:
			Sites.solid(body,marker[1]*fit,marker[2]*fit)
		if damage._canvas:
			Art.place(body,"reparacion",key,Vector3.ZERO,680.).scale = fit
		_works[layer] = {"body":body,"indices":range(first,world.wildlife_blockers.size())}
	_navigation(world,true)

func restore() -> void:
	var world = get_parent().world
	_clear_rubble(world)
	for entry in _works.values():
		if entry.body.is_inside_tree():
			world.remove_child(entry.body)
			for index in entry.indices:
				world._index_wildlife_blocker(index,false)
	if _shared:
		_shared.get_meta(&"war_lots").append(self)
		for shape in _disabled:
			shape.disabled = false
		_disabled.clear()
	for pair in _parked:
		pair[0].add_child(pair[1])
	_parked.clear()
	if _village:
		_rooms[_village] = bounds
		if _intact:
			_ruin.hide()
			_intact.show()
	for index in _blockers:
		if _doors.has(index):
			world.wildlife_blockers[index].door = _doors[index]
		world._index_wildlife_blocker(index,true)
	if not _tower.is_empty():
		world._watchtower_climb = _tower
	world._control_towers.append_array(_controls)
	world._hut_portals.append_array(_portals)
	if not _galleries.is_empty():
		world.south_sites.galleries.append_array(_galleries)
		_galleries.clear()
	_navigation(world,false)
	for id in _approaches:
		var item = world.world_actions_by_id.get(id)
		if is_instance_valid(item) and not item.depleted:
			item.set_meta(&"bot_approach",_approaches[id])
	_approaches.clear()
	sockets.clear()

func _navigation(world, fallen: bool) -> void:
	if not _passage.is_empty():
		world._ruin_passages.erase(_passage)
		_passage = {}
	if fallen:
		_reopen_ground(world)
	else:
		world.invalidate_wall_routes()
	if world.south_nav != null:
		if _village:
			world.south_nav.refresh_tejeras()
		else:
			world.south_nav.refresh_yard(footprint)
	if world.west_nav != null and str(name).begins_with("west_"):
		world.west_nav.update_building(footprint,world.wildlife_blockers,fallen)
	if world._tamed_coast_navigation != null:
		world._tamed_coast_navigation.invalidate_island(global_position)
	if is_instance_valid(world.survivor_bot_mgr) and world.survivor_bot_mgr.has_method("invalidate_building_index"):
		world.survivor_bot_mgr.invalidate_building_index(self)

func park(part: Node3D, world) -> void:
	var actor = world.player
	if is_instance_valid(actor) and actor.get("is_sleeping_on_bed"):
		var beds := part.find_children("*","BedInteractable",true,false)
		if part is BedInteractable:
			beds.append(part)
		for bed in beds:
			if actor.global_position.distance_to(bed.bed_position)<.2:
				actor.stop_sleep()
				break
	var doors := part.find_children("*","Door",true,false)
	if part is Door:
		doors.append(part)
	for door: Door in doors:
		world._server_door_states.erase(str(door.name))
		if door._tween:
			door._tween.kill()
		door.is_open = false
		door.rotation_degrees.y = door.closed_yaw
	for mark in part.find_children("BulletHoleCore","MeshInstance3D",true,false):
		mark.get_parent().queue_free()
	# Removing the actual nodes also removes their groups, physics RIDs and
	# interaction hooks. The same nodes return, with no second loot pass.
	_parked.append([part.get_parent(),part])
	part.get_parent().remove_child(part)

func _install_debris(rubble: StaticBody3D, damage) -> void:
	# Use the corresponding Blender markers and mesh together. Scale box
	# dimensions, not the physics body, including the turned wall sections.
	var lot: Dictionary = Village.LAYOUT.get_meta("lots")[_profile]
	if _village:
		for marker: Array in lot.debris:
			var angles: Vector3 = marker[2]
			Sites.solid(rubble,marker[0],marker[1],angles.y,angles.z,angles.x)
		return
	var size: Vector3 = lot.room.size
	var fit := Vector3((bounds.size.x-.6)/size.x,1.,(bounds.size.z-.6)/size.z)
	fit.y = clampf(minf(fit.x,fit.z),.55,1.35)
	for marker: Array in lot.debris:
		var axis := Basis.from_euler(marker[2])
		var x := axis.x*fit
		var scale_box := Vector3(x.length(),fit.y,(axis.z*fit).length())
		Sites.solid(rubble,marker[0]*fit,marker[1]*scale_box,atan2(-x.z,x.x))
	if damage._canvas != null:
		var display := MeshInstance3D.new()
		display.name = "Debris"
		display.mesh = damage.rubble_mesh(_profile)
		display.scale = fit
		display.visibility_range_end = 920
		rubble.add_child(display)

func _reopen_ground(world) -> void:
	# Native and script navigators share the 2 m mainland grid. Rasterise
	# the change once; never run a full movement probe per cell per door poll.
	var grid = world.bot_nav
	var at := Vector2(global_position.x,global_position.z)
	if grid == null or _blockers.is_empty() or absf(at.x)>GameConst.WORLD_LIMIT+20 \
			or at.y < -520 or at.y > GameConst.SOUTH_TERRAIN_END+20:
		return
	var cleared := {}
	var area := Rect2(at,Vector2.ZERO)
	for index in _blockers:
		area = area.merge(_stamp(grid,world.wildlife_blockers[index],cleared,true))
	for index in world.bot_blocker_indices_at(global_position):
		_stamp(grid,world.wildlife_blockers[index],cleared,false,area)
	# Feed the existing permanent-passage overlay, not a fake gameplay door.
	_passage = {"pos":global_position,"house_bounds":area.grow(-3.5),
		"barn_door_always_open":true,"cleared_cells":cleared}
	world.invalidate_wall_routes(_passage)

static func _stamp(grid, blocker: Dictionary, cells: Dictionary, open: bool, clip := Rect2()) -> Rect2:
	var p: Vector3 = blocker.pos
	var center := Vector2(p.x,p.z)
	var radius: float = blocker.radius + (0. if open else .35)
	var rect: Rect2 = blocker.house_bounds.grow(3.5) if blocker.has("house_bounds") \
		else Rect2(center,Vector2.ZERO).grow(radius)
	if not open and not clip.grow(2).intersects(rect):
		return rect
	var low: Vector2i = grid.world_to_grid(Vector3(rect.position.x,0,rect.position.y))
	var high: Vector2i = grid.world_to_grid(Vector3(rect.end.x,0,rect.end.y))
	for x in range(low.x,high.x+1):
		for z in range(low.y,high.y+1):
			var point: Vector3 = grid.grid_to_world(Vector2i(x,z))
			if not blocker.has("house_bounds") and center.distance_squared_to(Vector2(point.x,point.z))>radius*radius:
				continue
			if open:
				cells[point] = true
			else:
				cells.erase(point)
	return rect

func _landing(world, origin: Vector3, obstacles: Array[Transform2D], used: PackedVector2Array) -> Vector2:
	var half := Vector2(bounds.size.x,bounds.size.z)*.5-Vector2.ONE*.32
	var start := Vector2(origin.x,origin.z).clamp(-half,half)
	var fallback := Vector2.ZERO
	var best_gap := -1.
	var pitch := .36 if minf(half.x,half.y)<2. else .72
	# Test every wall again after moving. Projecting off one slab can push a
	# pickup back through the previous one, especially at a rotated corner.
	for ring in range(ceili(half.length()*2/pitch)+1):
		var count := maxi(1,ring*6)
		for step in count:
			var p := start+Vector2.from_angle(TAU*step/count)*(pitch*ring)
			if absf(p.x)>half.x or absf(p.y)>half.y:
				continue
			var clear := true
			for inverse in obstacles:
				var q := (inverse*p).abs()
				if q.x<1 and q.y<1:
					clear = false
					break
			if not clear:
				continue
			var gap := INF
			for previous in used:
				gap = minf(gap,p.distance_squared_to(previous))
			# The navigation footprint includes posts and nearby obstacles
			# outside the local debris boxes.
			if gap <= best_gap or world.is_bot_blocked_at(to_global(Vector3(p.x,0,p.y)),.3):
				continue
			if gap >= .68*.68:
				return p
			best_gap = gap
			fallback = p
	return fallback

func _settle_supplies(damage, id: String, rubble: StaticBody3D) -> void:
	var world = damage.world
	var survey: bool = damage._authority and not damage.landings.has(id)
	var positions: Dictionary = damage.landings.get_or_add(id,{})
	var obstacles: Array[Transform2D] = []
	var used := PackedVector2Array()
	if survey:
		# A full metre of padding on both sides of a 4 m hut would close
		# the aisle. Keep enough space for a survivor even in that footprint.
		var margin := clampf(minf(bounds.size.x,bounds.size.z)*.12,GameConst.CHARACTER_RADIUS+.1,.86)
		for shape in rubble.get_children():
			if not shape is CollisionShape3D:
				continue
			var extent: Vector3 = shape.shape.size*.5+Vector3(margin,0,margin)
			var xf := Transform2D(-shape.rotation.y,Vector2(shape.position.x,shape.position.z))
			obstacles.append(xf.scaled_local(Vector2(extent.x,extent.z)).affine_inverse())
	for drop: Dictionary in world._dropped_items:
		var action: WorldAction = world.world_actions_by_id.get(drop.id)
		if not is_instance_valid(action) or action.depleted:
			continue
		if drop.get("static_loot",false) and (positions.has(drop.id) or contains(action.global_position)):
			sockets[drop.id] = action.global_position
			if action.has_meta(&"bot_approach"):
				_approaches[drop.id] = action.get_meta(&"bot_approach")
		if survey:
			if not contains(action.global_position):
				continue
			var slot := _landing(world,to_local(action.global_position),obstacles,used)
			used.append(slot)
			var point := to_global(Vector3(slot.x,0,slot.y))
			point.y = world._placement_ground_y(point)+.07
			positions[drop.id] = [point.x,point.y,point.z]
	move_items(world,positions)

## Plan the entire move before closing a wall. A blocked perimeter postpones
## the repair; it must not delete a backpack, bury it or empty its contents.
func repair_positions(world, section: Node3D, positions: Dictionary, final := true) -> bool:
	var used := PackedVector3Array()
	var relocate := []
	var bounds_local: AABB = section.get_meta(&"war_bounds")
	for drop: Dictionary in world._dropped_items:
		var action: WorldAction = world.world_actions_by_id.get(drop.id)
		if not is_instance_valid(action) or action.depleted:
			continue
		var p := action.global_position
		if not footprint.grow(9.).has_point(p):
			continue
		if final and section==self and sockets.has(drop.id):
			var socket: Vector3 = sockets[drop.id]
			positions[drop.id] = [socket.x,socket.y,socket.z]
		elif bounds_local.grow(.38).has_point(section.to_local(p)):
			relocate.append(drop.id)
		else:
			used.append(p)
	if relocate.is_empty():
		return true
	var probe := PhysicsShapeQueryParameters3D.new()
	probe.collision_mask = 5
	var box := BoxShape3D.new()
	box.size = Vector3(.8,1.6,.8)
	probe.shape = box
	var space := get_world_3d().direct_space_state
	var half := bounds.size*.5
	# Start at the front, then try the other sides. Do not move any item
	# farther away than the adjacent verge.
	for ring in range(2,7):
		for side: Vector3 in [Vector3.BACK,Vector3.RIGHT,Vector3.LEFT,Vector3.FORWARD]:
			var tangent := side.cross(Vector3.UP)
			var span := floori((tangent*half).length())
			for i in span*2+1:
				var step := ceili(i*.5)*(-1 if i%2 else 1)
				var p := to_global(bounds.get_center()+side*(half+Vector3.ONE*ring)+tangent*step)
				p.y = world._placement_ground_y(p)+.07
				if used.size() and _crowded(p,used):
					continue
				if world.is_bot_blocked_at(p,.45) or world._is_water_drop_position(p):
					continue
				probe.transform = Transform3D(Basis.IDENTITY,p+Vector3.UP*.88)
				if not space.intersect_shape(probe,1).is_empty():
					continue
				positions[relocate.pop_back()] = [p.x,p.y,p.z]
				used.append(p)
				if relocate.is_empty():
					return true
	return false

static func _crowded(p: Vector3, used: PackedVector3Array) -> bool:
	for previous in used:
		if p.distance_squared_to(previous)<.7:
			return true
	return false

static func move_items(world, positions: Dictionary) -> void:
	if positions.is_empty():
		return
	for drop: Dictionary in world._dropped_items:
		if positions.has(drop.id):
			drop.pos = positions[drop.id]
	# Dynamic drops on observers can have an action but no local save record.
	# Never recreate a collected item, even if the snapshot predates pickup.
	for key in positions:
		var action: WorldAction = world.world_actions_by_id.get(key)
		if not is_instance_valid(action) or action.depleted:
			continue
		var xyz: Array = positions[key]
		var point := Vector3(xyz[0],xyz[1],xyz[2])
		var shift := point-action.global_position
		action.global_position = point
		action.remove_meta(&"bot_approach")
		var visual := str(action.get_meta("visual_name",""))
		if not visual.is_empty() and world.has_node(visual):
			var item: Node3D = world.get_node(visual)
			item.global_position += shift
			world._snap_node_bottom_to_y(item,point.y-.065)
