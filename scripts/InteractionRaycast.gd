extends RayCast3D
class_name InteractionRaycast

const FlightTrees = preload("res://scripts/FlightTrees.gd")
const FieldOptics = preload("res://scripts/FieldOptics.gd")

@export var interaction_distance := 0.5:
	set(value):
		interaction_distance = max(0.05, value)
		target_position = Vector3(0.0, 0.0, -interaction_distance)

# In third person the camera is behind the player, so this trace only finds what
# is under the reticle. The final pickup distance is still checked against the
# player and limited by interaction_distance.
@export var camera_trace_distance := 7.0

var _cached_interactables: Array = []
var _other_count := -1

func _ready() -> void:
	target_position = Vector3(0.0, 0.0, -interaction_distance)
	collide_with_areas = true
	collide_with_bodies = true

func get_interactable(player: Node3D, camera: Camera3D, screen_offset := Vector2.ZERO):
	var collider: Object = _get_collider_from_camera(player, camera, screen_offset)
	if collider != null:
		var target: Object = _find_interactable_owner(collider)
		if target != null and within_reach(player, target, interaction_distance):
			return target
	# Fallback: find nearest interactable within interaction distance
	return _find_nearest_interactable(player)

# Same camera-trace lookup as get_interactable but WITHOUT the proximity
# fallback: callers that need "what is under the reticle" (e.g. the K container
# key) must not steal focus from an object the player is not looking at.
func get_aimed_interactable(player: Node3D, camera: Camera3D, screen_offset := Vector2.ZERO):
	var collider: Object = _get_collider_from_camera(player, camera, screen_offset)
	if collider == null:
		return null
	var target: Object = _find_interactable_owner(collider)
	if target != null and within_reach(player, target, interaction_distance):
		return target
	return null

func get_default_text(target, player = null) -> String:
	if target != null and target.has_method("get_interaction_text"):
		return str(target.call("get_interaction_text", player))
	if target != null:
		return "Pulsa F para interactuar"
	return ""

func _get_collider_from_camera(player: Node3D, camera: Camera3D, screen_offset: Vector2) -> Object:
	if camera == null or camera.get_world_3d() == null:
		return null
	var viewport: Viewport = camera.get_viewport()
	if viewport == null:
		return null
	var aim_point: Vector2 = viewport.get_visible_rect().size * 0.5 + screen_offset
	var origin: Vector3 = camera.project_ray_origin(aim_point)
	var direction := camera.project_ray_normal(aim_point)
	# The third-person boom alone can use up the normal seven-metre trace.
	# Foraging and water need the sight line to reach beyond the player.
	var distance := maxf(camera_trace_distance, origin.distance_to(player.global_position) + interaction_distance)
	var end := origin + direction * distance
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(origin, end)
	query.collide_with_areas = true
	query.collide_with_bodies = true
	var exclude_rids: Array[RID] = [player.get_rid()]
	_collect_child_collision_rids(player, exclude_rids)
	query.exclude = exclude_rids
	var vessel = player.get("rowing_boat")
	if is_instance_valid(vessel) and vessel.has_meta(&"field_glasses"):
		# Camera and deck art ride the swell, but tables and triggers belong
		# to the level collision hull. Test both in that frame.
		var unroll: Transform3D = vessel.global_transform * vessel.hull_swell.affine_inverse() * vessel.global_transform.affine_inverse()
		var deck := PhysicsRayQueryParameters3D.create(unroll*origin,unroll*end,1 | FieldOptics.LAYER,exclude_rids)
		deck.collide_with_areas = true
		var lens = camera.get_world_3d().direct_space_state.intersect_ray(deck).get("collider")
		if lens is FieldOptics.Fixture:
			return lens
		query.collision_mask &= ~FieldOptics.LAYER
	var result := _interaction_hit(camera.get_world_3d().direct_space_state, query)
	var world := player.get_tree().current_scene
	if direction.y < 0.0 and world != null and world.has_method("west_water_target"):
		# Stop at the first solid, including a rock or a pier over the water.
		var water: WorldAction = world.west_water_target(player,origin,result.get("position",end),interaction_distance)
		if water != null:
			return water
	var hit: Object = result.get("collider")
	if hit is FieldOptics.Fixture:
		return hit # The normal boom is already 6.5 m long. Check reach from the eyes.
	if hit != null and hit.has_method("construction_in_reach"):
		return hit # Measure from the builder, not the third-person camera.
	if hit is WorldAction and hit.action_type in ["pick_fruit", "eat_food"]:
		if not faces_forage(player.global_position, hit.global_position, -player.global_basis.z):
			return null
		return hit if has_line_of_sight(player, hit) else null
	if hit != null and origin.distance_to(result.position) > camera_trace_distance:
		# The boom must not turn an aimed, reachable pickup into a nearest-item
		# search. Both callers still apply the two-metre limit from the player.
		if hit is WorldAction and hit.action_type in ["pickup_item", "mine_vein"]:
			return hit if has_line_of_sight(player, hit) else null
		# The third-person boom alone can put a reachable water trigger past
		# seven metres. Measure to the hit, not to the long box's centre.
		if hit is WorldAction and hit.action_type == "drink_water" \
				and player.global_position.distance_to(result.position) <= interaction_distance \
				and hit.water_interaction_error(player).is_empty():
			return hit
		return null
	return hit

static func _interaction_hit(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D) -> Dictionary:
	# Each nearby aircraft streams a second canopy over the solid trunk.
	# Ignore only those bodies: the flight layer also contains rocks and terrain.
	var hit := space.intersect_ray(query)
	while not hit.is_empty() and hit.collider is FlightTrees:
		var ignored := query.exclude
		ignored.append(hit.rid)
		query.exclude = ignored
		hit = space.intersect_ray(query)
	return hit

func _find_interactable_owner(node: Object) -> Object:
	var cursor: Object = node
	while cursor != null:
		if cursor.is_in_group("interactable") or cursor.has_method("interact"):
			return cursor
		cursor = cursor.get_parent() if cursor is Node else null
	return null

static func _collect_child_collision_rids(node: Node, rids: Array[RID]) -> void:
	for child in node.find_children("*", "CollisionObject3D", true, false):
		rids.append((child as CollisionObject3D).get_rid())

static func within_reach(player: Node3D, target: Object, distance: float) -> bool:
	if player == null or not target is Node3D:
		return false
	if target is FieldOptics.Fixture:
		return target.in_reach(player)
	if target.has_method("construction_in_reach"):
		return target.construction_in_reach(player)
	var target_pos := (target as Node3D).global_position
	var player_pos := player.global_position
	if absf(target_pos.y - player_pos.y) > 2.0:
		return false
	if target is WorldAction and target.action_type in ["pickup_item", "mine_vein"]:
		var reach := minf(distance, 2.0)
		return player_pos.distance_squared_to(target_pos) <= reach * reach
	var flat_distance_squared := Vector2(player_pos.x, player_pos.z).distance_squared_to(Vector2(target_pos.x, target_pos.z))
	# árboles y arbustos requieren estar muy cerca
	if target is WorldAction:
		var wa := target as WorldAction
		if wa.action_type == "fell_tree":
			return flat_distance_squared <= 4.0
		elif wa.action_type == "fell_bush":
			return flat_distance_squared <= 2.25
	if target is Node and bool((target as Node).get_meta("is_ai_bot", false)):
		return flat_distance_squared <= 14.0
	var reach_padding := 0.0
	if target is CollisionObject3D:
		for child in (target as Node).get_children():
			if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
				var box := (child as CollisionShape3D).shape as BoxShape3D
				reach_padding = max(reach_padding, max(box.size.x, box.size.z) * 0.5)
	var padded_reach := distance + reach_padding
	return flat_distance_squared <= padded_reach * padded_reach

func _refresh_props(tree: SceneTree, count: int) -> void:
	_other_count = count
	_cached_interactables.clear()
	for node in tree.get_nodes_in_group("interactable"):
		# A bed or hotplate beside the door should not capture a blind F.
		if not node is WorldAction and not node.is_in_group("aim_only"):
			_cached_interactables.append(node)

func _nearby_props(player: Node3D) -> Array:
	# Streaming a WorldAction changes both counts together. Do not sort and
	# copy thousands of indexed actions to rediscover the same doors and beds.
	var tree := player.get_tree()
	var count := tree.get_node_count_in_group("interactable") - tree.get_node_count_in_group("world_actions")
	if count != _other_count:
		_refresh_props(tree, count)
	var nearby := []
	for node in _cached_interactables:
		# A prop may also have been replaced without changing the count.
		if not is_instance_valid(node) or not node.is_inside_tree() or not node.is_in_group("interactable"):
			_refresh_props(tree, count)
			return _nearby_props(player)
		if node is Node3D and within_reach(player, node, interaction_distance):
			nearby.append(node)
	return nearby

func _find_nearest_interactable(player: Node3D) -> Object:
	if player == null or player.get_tree() == null:
		return null
	var player_pos := player.global_position
	var candidates := _nearby_props(player)
	for action in WorldAction.get_nearby_interactables(player_pos, 2.0, interaction_distance):
		if action.is_in_group("interactable") and within_reach(player, action, interaction_distance):
			candidates.append(action)
	# Tree-order comparisons walk ancestors. Sorting every distant bed, door
	# and container in the city at 10 Hz cost several milliseconds per prompt.
	# Preserve the same tie order, but only sort candidates within actual reach.
	candidates.sort_custom(func(a: Node, b: Node): return b.is_greater_than(a))
	var best: Object = null
	var best_dist := 999.0
	for node in candidates:
		if node is WorldAction:
			var wa := node as WorldAction
			if wa.depleted and not wa.repeatable:
				continue
			# F opens the lens. Only an aimed pickup should change the camera.
			if wa.action_type == "pickup_item" and wa.get_meta("item_type", "") == FieldOptics.TYPE:
				continue
			# Only use fallback for choppable objects and pickup items
			if wa.action_type not in ["fell_tree", "fell_bush", "cut_log", "mine_vein", "pickup_item", "eat_food", "light_campfire", "cook", "gut_wolf", "shelter", "cave_cache"]:
				continue
		var node_pos := (node as Node3D).global_position
		var dx := player_pos.x - node_pos.x
		var dz := player_pos.z - node_pos.z
		var flat_dist := sqrt(dx * dx + dz * dz)
		var reach := 0.0
		var max_dist := interaction_distance
		if node is CollisionObject3D:
			for child in (node as Node).get_children():
				if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
					var box := (child as CollisionShape3D).shape as BoxShape3D
					reach = max(reach, max(box.size.x, box.size.z) * 0.5)
		if node is WorldAction:
			var wa2 := node as WorldAction
			if wa2.action_type == "fell_tree":
				max_dist = 2.0
			elif wa2.action_type == "fell_bush":
				max_dist = 1.5
		var total_dist := flat_dist - reach
		if total_dist < max_dist and total_dist < best_dist:
			# Los árboles talables tienen la colisión deshabilitada, así que
			# el raycast de línea de visión pasa a través de ellos pero puede
			# chocar con otros árboles del bosque denso. Se omite la comprobación
			# para árboles y arbustos: si el jugador está bastante cerca, basta.
			if node is WorldAction:
				var wa3 := node as WorldAction
				if wa3.action_type == "fell_tree" or wa3.action_type == "fell_bush" or wa3.action_type == "cut_log":
					# Verificar que el jugador está mirando hacia el árbol
					var dir_to_node := (node_pos - player_pos).normalized()
					dir_to_node.y = 0.0
					var player_forward := -player.global_transform.basis.z
					player_forward.y = 0.0
					player_forward = player_forward.normalized()
					if player_forward.dot(dir_to_node) < 0.6:
						continue
					best_dist = total_dist
					best = node
					continue
			if not node.has_method("construction_in_reach") and not has_line_of_sight(player, node):
				continue
			var dir_to_node2 := (node_pos - player_pos)
			dir_to_node2.y = 0.0
			if dir_to_node2.length() > 0.2:
				dir_to_node2 = dir_to_node2.normalized()
				var player_forward2 := -player.global_transform.basis.z
				player_forward2.y = 0.0
				player_forward2 = player_forward2.normalized()
				if player_forward2.dot(dir_to_node2) < 0.3:
					continue
			best_dist = total_dist
			best = node
	return best

static func faces_forage(origin: Vector3, target: Vector3, forward: Vector3) -> bool:
	# The camera can see behind the player. Allow food directly at their feet.
	var offset := target - origin
	offset.y = 0.0
	return forward.is_finite() and (offset.length_squared() <= .2 * .2 or forward.dot(offset) >= 0.0)

static func has_line_of_sight(player: Node3D, target: Node3D) -> bool:
	var space_state := player.get_world_3d().direct_space_state
	if space_state == null:
		return true
	var from: Vector3 = player.global_position + Vector3(0, 1.0, 0)
	var to: Vector3 = target.global_position + Vector3(0, 1.0, 0)
	# Test the trunk at arm height, not the top of its tall collision box.
	if target is CollisionObject3D and not (target is WorldAction and target.action_type == "pick_fruit"):
		for child in (target as Node).get_children():
			if child is CollisionShape3D and (child as CollisionShape3D).shape is BoxShape3D:
				var col := child as CollisionShape3D
				var box := col.shape as BoxShape3D
				to = target.global_position + col.position + Vector3(0, box.size.y * 0.5, 0)
				break
	var query: PhysicsRayQueryParameters3D = PhysicsRayQueryParameters3D.create(from, to)
	query.collide_with_areas = false
	query.collide_with_bodies = true
	# The reticle needs pickup boxes, but a neighbouring item's trigger
	# is not a wall between the player's hand and the chosen item.
	if target is WorldAction and target.action_type in WorldAction.HAND_PICKUPS:
		query.collision_mask &= ~WorldAction.INTERACTION_LAYER
	# The dedicated server represents a player with a plain Node3D.
	var exclude_rids: Array[RID] = []
	if player is CollisionObject3D:
		exclude_rids.append(player.get_rid())
	_collect_child_collision_rids(player, exclude_rids)
	if target is CollisionObject3D:
		exclude_rids.append((target as CollisionObject3D).get_rid())
		_collect_child_collision_rids(target, exclude_rids)
	query.exclude = exclude_rids
	return _interaction_hit(space_state, query).is_empty()
