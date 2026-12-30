extends Node3D
## The standing parts can have unrelated parents (e.g. a door, its house
## and the ivy), but they share one surveyed footprint and one save ID.
const Sites = preload("res://scripts/FrontierSites.gd")
const Village = preload("res://scripts/LasTejeras.gd")
var bounds: AABB
var footprint: AABB
var _profile: String
var _parts: Array
var _blockers: Array
var _shared: StaticBody3D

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

func collapse(_live: bool) -> void:
	var damage := get_parent()
	var world = damage.world
	var id: String = get_meta(&"war_site")
	remove_meta(&"war_site")
	if _shared:
		_shared.get_meta(&"war_lots").erase(self)
		# Include the new jambs left by windows that were shot out earlier.
		for child in _shared.get_children():
			if child is CollisionShape3D and contains(child.global_position):
				child.disabled = true
				child.queue_free()
	for part in _parts:
		if is_instance_valid(part) and part is Node3D:
			_retire(part,world)
	_parts.clear()
	for index in _blockers:
		var blocker: Dictionary = world.wildlife_blockers[index]
		world._index_wildlife_blocker(index,false)
		if blocker.has("house_bounds"):
			blocker.door = null
			blocker.erase("breach")
	if id == "city_watch":
		world._watchtower_climb = []
	world._control_towers = world._control_towers.filter(func(route): return route.id != id)
	world._hut_portals = world._hut_portals.filter(func(portal): return not contains(portal.pos))
	if world.south_sites != null:
		var galleries: Array = world.south_sites.galleries
		for route in galleries.duplicate():
			if contains(route.points[0]):
				galleries.erase(route)
	var rubble := Sites.structure(world,"Ruin_"+id,global_position)
	rubble.global_basis = global_basis
	_install_debris(rubble,damage)
	_settle_supplies(damage,id,rubble)
	if world.south_nav != null:
		world.south_nav.refresh_yard(footprint)
	if world.west_nav != null and id.begins_with("west_"):
		world.west_nav.clear_building(footprint,world.wildlife_blockers)
	if world._tamed_coast_navigation != null:
		world._tamed_coast_navigation.invalidate_island(global_position)
	if is_instance_valid(world.survivor_bot_mgr) and world.survivor_bot_mgr.has_method("invalidate_building_index"):
		world.survivor_bot_mgr.invalidate_building_index(self)
	_reopen_ground(world)

func _retire(part: Node3D, world) -> void:
	var actor = world.player
	if is_instance_valid(actor) and actor.get("is_sleeping_on_bed"):
		var beds := part.find_children("*","BedInteractable",true,false)
		if part is BedInteractable:
			beds.append(part)
		for bed in beds:
			if actor.global_position.distance_to(bed.bed_position)<.2:
				actor.stop_sleep()
				break
	var bodies := part.find_children("*","CollisionObject3D",true,false)
	if part is CollisionObject3D:
		bodies.append(part)
	for body in bodies:
		body.collision_layer = 0
		body.collision_mask = 0
		if body is WindowGlass:
			world.war_damage.shattered.erase(body.site)
		elif body is Door:
			world._server_door_states.erase(str(body.name))
	part.hide()
	part.queue_free()

func _install_debris(rubble: StaticBody3D, damage) -> void:
	# Use the corresponding Blender markers and mesh together. Scale box
	# dimensions, not the physics body, including the turned wall sections.
	var lot: Dictionary = Village.LAYOUT.get_meta("lots")[_profile]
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
	world.invalidate_wall_routes({"pos":global_position,"house_bounds":area.grow(-3.5),
		"barn_door_always_open":true,"cleared_cells":cleared})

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
		if survey:
			var action: WorldAction = world.world_actions_by_id.get(drop.id)
			if not is_instance_valid(action) or action.depleted or not contains(action.global_position):
				continue
			var slot := _landing(world,to_local(action.global_position),obstacles,used)
			used.append(slot)
			var point := to_global(Vector3(slot.x,0,slot.y))
			point.y = world._placement_ground_y(point)+.07
			positions[drop.id] = [point.x,point.y,point.z]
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
