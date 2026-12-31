extends RefCounted
## The same sweep handles a local CharacterBody and the server's shapeless
## survivors. Never use an interpolated puppet as a second target.
const PARKING_SPEED := 1.5
const RADIUS := GameConst.CHARACTER_RADIUS
var panels: Array[AABB] = []
var strength := 0.0
var _touching := {}

static func bodies(world: Node) -> Array[RID]:
	var result: Array[RID] = []
	if world.player is PhysicsBody3D:
		result.append(world.player.get_rid())
	for npc in world.get_tree().get_nodes_in_group("npc"):
		if npc is PhysicsBody3D and world.is_ancestor_of(npc):
			result.append(npc.get_rid())
	return result

func reset() -> void:
	_touching.clear()
	strength = 0.0

static func people_near(car) -> Array:
	var world: Node = car.world
	var by_peer: Dictionary = world.server_proxies.duplicate()
	for proxy in world.proxy_by_client_id.values():
		if is_instance_valid(proxy):
			by_peer.get_or_add(int(proxy.get_meta("peer_id",0)),proxy)
	if is_instance_valid(world.player) and world.player.has_method("apply_damage"):
		by_peer[car.local_peer()] = world.player
	var people := by_peer.values()
	for npc in world.get_tree().get_nodes_in_group("npc"):
		if world.is_ancestor_of(npc) and npc.has_method("take_damage"):
			people.append(npc)
	return people

static func _height(actor: Node) -> float:
	if actor.get("is_prone")==true or actor.get("is_sleeping")==true \
			or actor.get_meta("prone",actor.get_meta("saved_prone",false)) or actor.get_meta("saved_sleeping",false):
		# Include the shoulders of a prone survivor under a low bumper.
		return .55
	return GameConst.character_height(false,actor.get("is_sitting")==true or actor.get_meta("saved_sitting",false),
		actor.get("is_crouching")==true or actor.get_meta("crouching",actor.get_meta("saved_crouching",false)))

## Sweep each physical bumper, wheel and body panel relative to the walker's
## feet. A tangential pass or backing out of an overlap has no closing speed.
func _closing_distance(a: Vector3, b: Vector3, height: float) -> float:
	var best := INF
	var closing := 0.0
	for box in panels:
		var bounds := AABB(box.position-Vector3(RADIUS,height,RADIUS),
			box.size+Vector3(2*RADIUS,height-GameConst.CHARACTER_FOOT_CLEARANCE,2*RADIUS))
		var entry = bounds.intersects_segment(a,b)
		if entry == null:
			continue
		var p: Vector3 = entry
		var nearest := p.clamp(box.position,box.end)
		var normal := Vector2(p.x-nearest.x,p.z-nearest.z)
		var step := Vector2(a.x-b.x,a.z-b.z)
		if normal.length_squared() > RADIUS*RADIUS+.00001:
			# Rounded corners: the square outside the radius isn't a hit.
			var start := Vector2(a.x-nearest.x,a.z-nearest.z)
			var fraction := Geometry2D.segment_intersects_circle(start,start-step,Vector2.ZERO,RADIUS)
			if fraction < 0:
				continue
			normal = start-step*fraction
			p = a.lerp(b,fraction)
		var incoming := step.dot(normal.normalized())
		var distance := a.distance_squared_to(p)
		if incoming > .00001 and distance < best:
			closing = incoming
			best = distance
	return closing

## Deflect a survivor past the nearest wing. Check the entire path, not just
## the landing: if pinned against a wall the car must stop instead.
static func _landing(car, actor: Node3D, motion: Vector3, people: Array) -> Vector3:
	var feet := actor.global_position
	var side: Vector3 = car.global_basis.x.slide(Vector3.UP).normalized()
	var across: float = side.dot(feet-car.global_position)
	if across < 0:
		side = -side
	var forward := motion.slide(Vector3.UP).normalized()
	var exclude: Array[RID] = [car.get_rid()]
	if actor is PhysicsBody3D:
		exclude.append(actor.get_rid())
	var space := actor.get_world_3d().direct_space_state
	var capsule := CapsuleShape3D.new()
	capsule.radius = RADIUS
	capsule.height = GameConst.character_height()
	var clearance := PhysicsShapeQueryParameters3D.new()
	clearance.shape = capsule
	clearance.exclude = exclude
	clearance.collision_mask = car.collision_mask
	var center := Vector3.UP*(capsule.height*.5+.085)
	for flank: float in [1.0,-1.0]:
		var shift: float = car._half_size.x*car.UNIT+.68-flank*absf(across)
		var point := feet+side*flank*shift+forward*.85
		if point.distance_squared_to(feet)>3.25*3.25:
			continue
		var ray := PhysicsRayQueryParameters3D.create(point+Vector3.UP,point-Vector3.UP,car.collision_mask,exclude)
		var floor_hit := space.intersect_ray(ray)
		if floor_hit.is_empty() or not floor_hit.collider is StaticBody3D or floor_hit.normal.y < .8 \
				or floor_hit.collider.is_in_group("water_boats") or car._water_level(floor_hit.position)-floor_hit.position.y > car.WADING_DEPTH:
			continue
		point = floor_hit.position-Vector3.UP*GameConst.CHARACTER_FOOT_CLEARANCE
		if people.any(func(other): return other != actor and is_instance_valid(other) and other.global_position.distance_squared_to(point)<.8*.8):
			continue
		clearance.transform.origin = feet+center
		clearance.motion = point-feet
		if space.cast_motion(clearance)[0] < 1.0:
			continue
		clearance.transform.origin = point+center
		clearance.motion = Vector3.ZERO
		if space.intersect_shape(clearance,1).is_empty():
			return point
	return Vector3.INF

static func _strike(car, actor: Node3D, id: int, amount: float, landing: Vector3) -> void:
	var world: Node = car.world
	if landing.is_finite():
		actor.global_position = landing
	if actor == world.player:
		if actor.stats.health <= amount:
			world._net_death_attribution(world._attacker_display_name(car.occupant),"runover")
			if world.survivor_bot_mgr != null:
				world.survivor_bot_mgr._credit_survivor_kill(car.occupant,"kills_player")
		world._net_apply_damage(amount,"runover")
		if car._networked:
			world.net._broadcast_player_hit(id,"runover",actor.global_position)
		return
	if actor.is_in_group("npc"):
		actor.take_damage(amount,false)
		return
	var state: Dictionary = world.net.players.get(id,{})
	state["pos"] = actor.global_position
	state["anim"] = "idle"
	state["is_aiming"] = false
	actor.set_meta("saved_pos",actor.global_position)
	for flag in ["sleeping","sitting","prone","crouching"]:
		state[flag] = false
		actor.set_meta(flag,false)
		actor.set_meta("saved_"+flag,false)
	world._net_damage_player(id,amount,car.occupant,"runover")

func advance(car, next: Transform3D, delta: float) -> bool:
	var motion: Vector3 = next.origin-car.global_position
	var reach := 6.0+motion.length()
	var people := people_near(car)
	var touching := {}
	var clear := true
	for actor in people:
		if not is_instance_valid(actor) or actor.get_meta("proxy_dead",false) or actor.get("is_dead")==true \
				or actor.get_meta("reconnecting",false) or actor.global_position.distance_squared_to(car.global_position)>reach*reach:
			continue
		if not actor.get_meta("client_live",true) and not (actor.get_meta("disconnected",false) and actor.get_meta("has_real_pos",false)):
			continue
		var id: int = car.local_peer() if actor == car.world.player else int(actor.get_meta("peer_id",0))
		if car.carries(id) or is_instance_valid(actor.get("rowing_boat")) \
				or car.world.occupied_vehicle(id) != null or car.world.occupied_boat(id) != null:
			continue
		var old: Vector3 = car.to_local(actor.global_position)
		var key: int = actor.get_instance_id()
		# One contact lasts until the body has cleared the whole vehicle,
		# even across the gaps between the wheels or a change of peer ID.
		if _touching.has(key) and absf(old.x)<car._half_size.x*car.UNIT+1.1 and absf(old.z)<car._half_size.y*car.UNIT+1.1:
			touching[key] = _touching[key]
		var approach := _closing_distance(old,next.inverse()*actor.global_position,_height(actor))
		if approach == 0:
			continue
		if touching.has(key):
			clear = clear and not touching[key]
			continue
		var speed := approach/delta
		if speed < PARKING_SPEED or car.occupant <= 0:
			clear = false
			continue
		var amount := minf(100,roundf(speed*(2.0+speed*.5)))
		var hp: float = actor.stats.health if actor == car.world.player else actor.get_meta("proxy_health",100.0)
		if actor is NPCController:
			hp = actor.health
		var landing := _landing(car,actor,motion,people) if hp>amount else Vector3.INF
		var pinned := hp>amount and not landing.is_finite()
		touching[key] = pinned
		clear = clear and not pinned
		_strike(car,actor,id,amount,landing)
		strength = maxf(strength,clampf(speed/22.0,.16,.72))
	_touching = touching
	return clear
