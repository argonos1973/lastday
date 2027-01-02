extends RefCounted
## What a cannon round does to the scenery. The authority resolves it once;
## clients only play the fall and draw the scars they receive.
const Trees = preload("res://scripts/FlightTrees.gd")
const FX = preload("res://scripts/HelicopterDamageFX.gd")
const FELL_RADIUS := 2.2
const SPLINTERS := [Vector3(1.0,.06,.3),Vector3(-.8,.06,-.6)]
const LYING_SECONDS := 45.0
const MAX_LYING := 24
# Solid mass of each species: radius and height, before the tree's own scale.
# Leaves outside it let the round through to whatever stands behind.
const CROWNS := {
	Trees.FOREST: [Vector2(.33,0),Vector2(1.75,3),Vector2(1.15,8),Vector2(.1,12.48)],
	Trees.BIRCH: [Vector2(.25,0),Vector2(.6,3.2),Vector2(.5,5.1),Vector2(.1,5.86)],
	Trees.FRUIT: [Vector2(.25,0),Vector2(1.62,2.3),Vector2(1.2,3.4),Vector2(.26,4)],
	Trees.PINE: [Vector2(.025,0),Vector2(.15,.18),Vector2(.11,.68),Vector2(.02,1)],
	Trees.WIND_PINE: [Vector2(.024,0),Vector2(.16,.24),Vector2(.12,.65),Vector2(.03,1)],
	Trees.FIR: [Vector2(.022,0),Vector2(.15,.17),Vector2(.09,.58),Vector2(.02,1)],
}

static func tree_scale(tree: Dictionary) -> float:
	if tree.has("mm_transform"):
		return (tree.mm_transform as Transform3D).basis.x.length()
	return float(tree.get("tree_scale",1.0))

static func crown_radius(tree: Dictionary, height: float) -> float:
	var rings: Array = CROWNS.get(int(tree.get("variant_idx",0)),[])
	var size := tree_scale(tree)
	var h := height/size
	for i in range(1,rings.size()):
		if h >= rings[i-1].y and h <= rings[i].y:
			return size*lerpf(rings[i-1].x,rings[i].x,inverse_lerp(rings[i-1].y,rings[i].y,h))
	return 0.0

static func _cells(world: Node, low: Vector3, high: Vector3) -> Array:
	var found := []
	if not world.has_method("_tree_grid_key"):
		return found
	var first: Vector2i = world._tree_grid_key(low)
	var last: Vector2i = world._tree_grid_key(high)
	var felled: Dictionary = world._felled_tree_positions
	for cells: Dictionary in [world._tree_grid,world.get_meta(Trees.EXTRA,{})]:
		for x in range(first.x,last.x+1):
			for z in range(first.y,last.y+1):
				for tree: Dictionary in cells.get(Vector2i(x,z),[]):
					if CROWNS.has(int(tree.get("variant_idx",0))) and not felled.has(world._tree_mm_slot_key(tree.pos)):
						found.append(tree)
	return found

## The walking collider stops at the sole. Only sweep the gun against the
## deckhouse, spars and actual triangular sail area, not a box of empty sky.
static func rig_contact(from: Vector3, to: Vector3, world: Node, contact := {}) -> Vector3:
	var fleet = world.get("east_boats")
	if not fleet is Dictionary:
		return to
	for id in ["eastsail", "eastlarge"]:
		var hull = fleet.get(id)
		if not is_instance_valid(hull) or hull.destroyed:
			continue
		var near := Geometry3D.get_closest_point_to_segment(hull.global_position, from, to)
		if near.distance_squared_to(hull.global_position) > 20.0*20.0:
			continue
		var hit := _rig_hit(hull, from, to)
		if hit.is_finite():
			to = hit
			contact["collider"] = hull
			contact["position"] = hit
			contact["normal"] = (from-hit).normalized()
	return to

static func _rig_hit(hull, from: Vector3, to: Vector3) -> Vector3:
	var cruiser: bool = hull.boat_id == "eastlarge"
	var scale: Vector3 = hull.HULL_SCALE if cruiser else Vector3.ONE
	var start: Vector3 = hull.to_local(from)
	var end: Vector3 = hull.to_local(to)
	var nearest := Vector3.INF
	if cruiser:
		var roof = AABB(Vector3(-1.42,1.2,.68),Vector3(2.84,2.62,4.43)).intersects_segment(start,end)
		if roof != null:
			end = roof
			nearest = roof / scale
	start /= scale
	end /= scale
	var mast = AABB(Vector3(-.07,.99,1.18),Vector3(.14,8.63,.14)).intersects_segment(start,end)
	if mast != null:
		nearest = mast
		end = mast
	# Same pivots and stow directions as sail.gdshader: the main drops
	# onto the boom, the jib rolls in along its inclined forestay.
	for jib in [false,true]:
		var stay := Basis(Vector3.RIGHT,-.3356) if jib else Basis.IDENTITY
		var pivot := Vector3(0,1.22,3.58) if jib else Vector3(0,1.95,1.18)
		if cruiser:
			pivot += stay.y * (1.15 if jib else .66)
			stay.y *= .86 if jib else .92
		var rig := stay * Basis(Vector3.UP,-hull.jib if jib else -hull.boom)
		var tack := pivot + rig * (Vector3(0,.16,-.05) if jib else Vector3(0,.06,-.07))
		var head := tack + rig.y * (6.39 if jib else lerpf(.2,7.24,hull.hoist))
		var clew: Vector3 = tack + rig * (Vector3(0,.84,-2.25)*hull.hoist if jib else Vector3(0,0,-3.21))
		var panel = Geometry3D.segment_intersects_triangle(start,end,tack,head,clew)
		if panel != null:
			nearest = panel
			end = panel
	return hull.to_global(nearest*scale) if nearest.is_finite() else Vector3.INF

static func overhead_on_path(from: Vector3, to: Vector3, world: Node) -> Dictionary:
	var hit := crown_on_path(from,to,world)
	rig_contact(from,hit.get("position",to),world,hit)
	return hit

## First crown on a straight sweep. Physics only knows the trunks close to a
## walker and the crowns around an aircraft, not the forest being shelled.
static func crown_on_path(from: Vector3, to: Vector3, world: Node) -> Dictionary:
	var path := to-from
	var length := path.length()
	if length < .001 or not is_instance_valid(world):
		return {}
	var margin := Vector3(3.2,0,3.2)
	var best := length+.001
	var struck := {}
	for tree: Dictionary in _cells(world,from.min(to)-margin,from.max(to)+margin):
		var root: Vector3 = tree.pos
		if minf(from.y,to.y) > root.y+20 or maxf(from.y,to.y) < root.y:
			continue
		var flat := Vector2(path.x,path.z)
		var offset := Vector2(root.x-from.x,root.z-from.z)
		var closest := clampf(offset.dot(flat)/maxf(flat.length_squared(),.0001),0,1)
		if (offset-flat*closest).length_squared() > 9.0:
			continue
		var d := 0.0
		while d < best:
			var p := from+path*(d/length)
			if Vector2(p.x-root.x,p.z-root.z).length() < crown_radius(tree,p.y-root.y):
				best = d
				struck = {"position":p,"normal":-path/length,"collider":world,"tree":tree}
				break
			d += .3
	return struck

static func trees_near(world: Node, point: Vector3, radius: float) -> Array:
	var reach := Vector3(radius,0,radius)
	return _cells(world,point-reach,point+reach).filter(func(tree):
		var root: Vector3 = tree.pos
		return Vector2(root.x-point.x,root.z-point.z).length() <= radius and point.y > root.y-1.5 and point.y < root.y+4.5)

static func _tree_at(world: Node, point: Vector3) -> Dictionary:
	var best := INF
	var nearest := {}
	for tree: Dictionary in _cells(world,point-Vector3(4,0,4),point+Vector3(4,0,4)):
		var root: Vector3 = tree.pos
		var gap := Vector2(root.x-point.x,root.z-point.z).length()-maxf(.6,crown_radius(tree,point.y-root.y))
		if gap < minf(best,.9) and point.y > root.y-.5:
			best = gap
			nearest = tree
	return nearest

static func resolve(vehicle, collider, point: Vector3, normal: Vector3, direction: Vector3, distance: float) -> void:
	var world: Node = vehicle.world
	if collider is Node and collider.has_method("construction_hit"):
		collider.construction_hit("cannon")
		return
	if direction.is_zero_approx():
		direction = -normal
	var tree := {}
	if collider is Node and collider.has_meta(&"forest_tree_id"):
		tree = world._tree_entries_by_id.get(collider.get_meta(&"forest_tree_id"),{})
	elif collider == world or collider is Trees \
			or (collider is WorldAction and collider.action_type == "pick_fruit") \
			or (collider is Node and str(collider.name).begins_with("ForestCol")):
		tree = _tree_at(world,point)
	if not tree.is_empty():
		topple(vehicle,tree,direction)
	for other in trees_near(world,point,FELL_RADIUS):
		# A trunk just behind a wall must not fall from blast on the far face.
		var ray := PhysicsRayQueryParameters3D.create(point+normal*.045,other.pos+Vector3.UP,5)
		var wall := vehicle.get_world_3d().direct_space_state.intersect_ray(ray) as Dictionary
		if not wall.is_empty() and wall.collider != other.get("fruit") \
				and wall.collider.get_meta(&"forest_tree_id",-1) != other.id and not str(wall.collider.name).begins_with("ForestCol"):
			continue
		topple(vehicle,other,(other.pos-point) if Vector2(other.pos.x-point.x,other.pos.z-point.z).length() > .3 else direction)
	var damage = world.get("war_damage")
	if tree.is_empty() and is_instance_valid(damage) and collider is Node3D:
		damage.strike(collider,point,normal,direction*distance)

static func topple(vehicle, tree: Dictionary, direction: Vector3) -> bool:
	var world: Node = vehicle.world
	var root: Vector3 = tree.pos
	var id := "fell_tree_%d" % int(tree.get("id",world._tree_slot_id(root)))
	if world.is_action_depleted(id) or world._tree_entry_for_action(id).is_empty():
		return false
	direction.y = 0
	direction = direction.normalized() if direction.length_squared() > .0001 else Vector3.FORWARD
	vehicle.send_fall(root,direction)
	if not world._fell_tree(id,root,SPLINTERS):
		return false
	save_soon(world)
	return true

## A burst can fell several trees a second. Write the world once afterwards.
static func save_soon(world: Node) -> void:
	if world.has_meta(&"strike_save") or not world.has_method("_save_world_change_silent"):
		return
	world.set_meta(&"strike_save",true)
	await world.get_tree().create_timer(1.5).timeout
	if is_instance_valid(world) and world.is_inside_tree():
		world.remove_meta(&"strike_save")
		world._save_world_change_silent()

static func animate_fall(world: Node, root: Vector3, direction: Vector3) -> void:
	if world.get("net") != null and world.net.is_dedicated_server:
		return
	var trees := trees_near(world,root+Vector3.UP,.25)
	if trees.is_empty():
		return
	var tree: Dictionary = trees[0]
	var label := "FallenTree_%d" % (Time.get_ticks_usec()&0xffffff)
	if tree.has("fruit"):
		var original := world.get_node_or_null(tree.fruit.get_meta("visual_name")) as Node3D
		if original == null:
			return
		var falling := original.duplicate(0)
		falling.name = label
		world.add_child(falling)
	else:
		world._create_individual_tree_visual(label,root,int(tree.get("variant_idx",-1)),tree.get("mm_transform",Transform3D.IDENTITY))
	var trunk := world.get_node_or_null(NodePath(label)) as Node3D
	if trunk == null:
		return
	trunk.remove_from_group("world_action_visual")
	trunk.add_to_group("fallen_trees")
	var lying := world.get_tree().get_nodes_in_group("fallen_trees")
	if lying.size() > MAX_LYING:
		lying[0].queue_free()
	# Rest the trunk on the slope it falls across, not on a level plane.
	var height: float = Trees.TOP[clampi(int(tree.get("variant_idx",0)),0,Trees.TOP.size()-1)]*tree_scale(tree)
	var tip := root+direction*height*.7
	var rise: float = world._get_ground_height(tip)-root.y if world.has_method("_get_ground_height") else 0.0
	var angle := PI*.5-atan2(rise+.35,height*.7)
	var axis := Vector3.UP.cross(direction).normalized()
	var upright := trunk.transform
	var pivot := Transform3D(Basis.IDENTITY,root)
	var lean := func(a: float) -> void:
		if is_instance_valid(trunk):
			trunk.transform = pivot*Transform3D(Basis(axis,a),Vector3.ZERO)*pivot.affine_inverse()*upright
	var seconds := clampf(.95+height*.075,1.1,2.1)
	var fall := trunk.create_tween()
	fall.tween_method(lean,0.0,angle,seconds).set_trans(Tween.TRANS_CUBIC).set_ease(Tween.EASE_IN)
	_fall_sound(world,root+Vector3.UP*2,seconds,fall)
	fall.tween_method(lean,angle,angle-.05,.12)
	fall.tween_method(lean,angle-.05,angle,.16)
	fall.tween_interval(LYING_SECONDS)
	fall.tween_property(trunk,"position:y",trunk.position.y-1.6,4.0)
	fall.tween_callback(trunk.queue_free)

static func _fall_sound(world: Node, at: Vector3, seconds: float, fall: Tween) -> void:
	var eye := world.get_viewport().get_camera_3d()
	var distance := eye.global_position.distance_to(at) if eye else 0.
	if distance >= 260.:
		return
	var small := seconds < 1.5
	var sound := AudioStreamPlayer3D.new()
	sound.bus = FX.strike_bus()
	sound.stream = FX._recording(FX.SMALL_TREE if small else FX.TREE)
	sound.unit_size = 16.
	sound.max_distance = 260.
	sound.max_db = -3.
	# Match the recorded ground contact to the tween. A few milliseconds of
	# spread keep identical neighbours in one blast from summing in phase.
	var spread := lerpf(-.012,.012,float(hash(at)%1009)/1009.)
	sound.pitch_scale = (1.29 if small else 1.76)/(seconds+spread)
	world.add_child(sound)
	sound.global_position = at
	sound.finished.connect(sound.queue_free)
	# A cold stump or log mesh can stall the frame past the sound's arrival.
	var travel := distance/343.
	sound.create_tween().tween_callback(func():
		var late := maxf(0.,fall.get_total_elapsed_time()-travel)
		sound.play(late*sound.pitch_scale)
	).set_delay(travel)
