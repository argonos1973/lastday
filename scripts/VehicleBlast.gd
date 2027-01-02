extends RefCounted
## Server-side splash. The direct hit is resolved separately, once, even on
## a listen host with both a visible puppet and a physics-less proxy.
const Trees = preload("res://scripts/FlightTrees.gd")
const SHELL_RADIUS := 4.8
const WRECK_RADIUS := 8.0

static func _exposure(vehicle, origin: Vector3, target: Node3D, at: Vector3, radius: float) -> float:
	var d := origin.distance_to(at)
	if not is_finite(d) or d >= radius:
		return 0.0
	if d > .01:
		var query := PhysicsRayQueryParameters3D.create(origin,at,vehicle.FLIGHT_MASK)
		if vehicle.destroyed:
			query.exclude = [vehicle.get_rid()]
		query.hit_from_inside = true
		var hit := vehicle.get_world_3d().direct_space_state.intersect_ray(query) as Dictionary
		if not hit.is_empty() and hit.collider != target and (hit.collider is Trees or not target.is_ancestor_of(hit.collider)):
			return 0.0
	return 1.0-smoothstep(0.0,radius,d)

static func resolve(vehicle, origin: Vector3, source_id: int, wreck: bool, direct: Node = null) -> void:
	if not vehicle._authority or not origin.is_finite():
		return
	var world = vehicle.world
	var radius := WRECK_RADIUS if wreck else SHELL_RADIUS
	if is_instance_valid(world.get("war_damage")):
		if wreck:
			world.war_damage.blast(origin,radius)
		else:
			world.war_damage.combat_at(origin)
	var peak := 68.0 if wreck else 44.0
	var attacker = vehicle._rider_proxy(source_id) if source_id > 0 else null
	if source_id == vehicle.local_peer():
		attacker = world.player
	var excluded_id := int(direct.get_meta("peer_id",0)) if direct != null else 0
	# Resolve people before any secondary wreck can eject a previously
	# sheltered passenger into this blast. Use the host's peer list, not RIDs.
	var actors: Dictionary = world.server_proxies.duplicate()
	for offline in world.proxy_by_client_id.values():
		if is_instance_valid(offline):
			actors.get_or_add(int(offline.get_meta("peer_id",0)),offline)
	if is_instance_valid(world.player) and world.player.has_method("apply_damage"):
		actors[vehicle.local_peer()] = world.player
	for id: int in actors:
		var actor = actors[id]
		if id <= 0 or id == source_id or id == excluded_id or not is_instance_valid(actor) \
				or actor == direct or vehicle.carries(id) or actor.get_meta("proxy_dead",false):
			continue
		if origin.distance_squared_to(actor.global_position) > (radius+1)*(radius+1) or world.occupied_vehicle(id) != null:
			continue
		var low: bool = actor.get("is_prone")==true or actor.get_meta("prone",false) \
			or actor.get("is_sleeping")==true or actor.get_meta("sleeping",false)
		var at: Vector3 = actor.global_position+Vector3.UP*(.28 if low else .88)
		var amount := peak*_exposure(vehicle,origin,actor,at,radius)
		if amount > .01:
			if actor == world.player:
				world._net_apply_damage(amount,"explosion")
			else:
				world._net_damage_player(id,amount,source_id,"explosion")
	for group in ["wildlife","npc"]:
		for body in world.get_tree().get_nodes_in_group(group):
			if not body is Node3D or body == direct or not world.is_ancestor_of(body) or not body.has_method("take_damage"):
				continue
			var amount := peak*_exposure(vehicle,origin,body,body.global_position+Vector3.UP*.62,radius)
			if amount > .01:
				if group == "wildlife":
					body.take_damage(amount,false,attacker if is_instance_valid(attacker) else null)
				elif not body.is_in_group("wildlife"):
					body.take_damage(amount,false)
	for hull in world.helicopters.values()+world.ground_vehicles.values():
		if not is_instance_valid(hull) or hull == direct or hull == vehicle or hull.destroyed:
			continue
		var loss := (215.0 if wreck else 80.0)*_exposure(vehicle,origin,hull,hull.hull_center(),radius)
		if loss > .01:
			if source_id > 0:
				hull.apply_hull_damage(loss,source_id)
			else:
				hull._damage(loss)
