extends RefCounted
## Vehicle motion uses solid boxes. Only firearms need the actual openings
## and the seated bodies behind them. All distances here are in hull space.
const COVER = preload("res://assets/models/environment/vehicle_cover.res")
const HEAD := Vector3(-.014,.995,.13)
const CHEST := Vector3(0,.43,.115)
static var _trees := {}

class Rider:
	var vehicle: Node3D
	var id: int
	var head: bool

	func actor() -> Node3D:
		var proxy: Node3D = vehicle._rider_proxy(id)
		return proxy if is_instance_valid(proxy) else vehicle._actor(id)

## Replace only occupied collision envelopes near this frame's flight. A
## stationary car can become occupied (or empty) while a bullet is in flight.
static func along(world: Node, a: Vector3, b: Vector3, ignore: Array[RID]) -> Array:
	var cabins := []
	for craft in world.get_tree().get_nodes_in_group(&"vehicle_hull"):
		if craft.get_parent()!=world or craft.destroyed or not craft.collision_layer \
				or not (craft.occupant or craft._crew_count()) or ignore.has(craft.get_rid()):
			continue
		var center: Vector3 = craft.hull_center()
		var radius := 6.0 if craft.road_vehicle else 16.0
		if center.distance_squared_to(Geometry3D.get_closest_point_to_segment(center,a,b)) > radius*radius:
			continue
		cabins.append(new(craft))
		ignore.append(craft.get_rid())
		if is_instance_valid(craft._glazing):
			ignore.append(craft._glazing.get_rid())
	return cabins

## The scope and the projectile need the same first surface. Otherwise
## close shots converge on the outside of the collision box, not the rider.
static func trace(space: PhysicsDirectSpaceState3D, query: PhysicsRayQueryParameters3D, cabins: Array, ignored: Array[RID]) -> Dictionary:
	var hit := space.intersect_ray(query)
	while not hit.is_empty():
		var body: Node = hit.collider
		var trigger := body is Area3D and not "hitbox" in str(body.name).to_lower()
		if not trigger and not _seated_hitbox(body,cabins):
			break
		ignored.append(hit.rid)
		query.exclude = ignored
		hit = space.intersect_ray(query)
	for cabin in cabins:
		var contact: Dictionary = cabin.intersect(query.from,hit.get("position",query.to))
		if not contact.is_empty():
			hit = contact
	return hit

static func _seated_hitbox(node: Node, cabins: Array) -> bool:
	if cabins.is_empty():
		return false
	# An avatar can have a body capsule and extra hitboxes under its rig.
	while node:
		if node is Node3D and (node.has_method("begin_rowing") or node.is_in_group("net_player_proxy")):
			for cabin in cabins:
				if cabin.carries_actor(node):
					return true
			return false
		node = node.get_parent()
	return false

static func prepare(kind: String) -> void:
	if _trees.has(kind):
		return
	var parts := [kind]
	if kind=="van":
		parts.append_array(["Camper","SlidingDoor","Galley"])
	elif kind=="humvee":
		parts.append_array(["TurretRing","CannonMount"])
	elif kind=="cessna":
		parts.append("CessnaGear")
	for part in parts:
		if COVER.has_meta(part):
			var tree := TriangleMesh.new()
			tree.create_from_faces(COVER.get_meta(part))
			_trees[part] = tree

var vehicle: Node3D
var _parts := {}
var _zones := {}

func _init(body: Node3D) -> void:
	vehicle = body
	_parts[body.vehicle_kind] = Transform3D.IDENTITY
	if body.vehicle_kind=="van":
		_parts.SlidingDoor = Transform3D(Basis.IDENTITY,-body.door_offset())
		if body.camper:
			_parts.Camper = Transform3D.IDENTITY
			_parts.Galley = Transform3D.IDENTITY
	elif body.vehicle_kind=="humvee":
		var ring := Transform3D(Basis(Vector3.UP,body.aim.x),body.RING*body.UNIT)
		var mount := ring*Transform3D(Basis(Vector3.RIGHT,body.aim.y),body.TRUNNION*body.UNIT)
		_parts.TurretRing = ring.inverse()
		_parts.CannonMount = mount.inverse()
	elif body.vehicle_kind=="cessna" and body.gear_down:
		_parts.CessnaGear = Transform3D.IDENTITY
	for seat in range(-1,body.crew.size()):
		var id: int = body.occupant if seat<0 else body.crew[seat]
		if id==0:
			continue
		var hip: Vector3 = body._pilot_seat if seat<0 else body._passenger_seats[seat]
		# Offsets measured on the CrewPort, StandingHelm and sleeping rigs.
		if body.vehicle_kind=="humvee" and seat==body.GUNNER:
			var turn: Transform3D = _parts.TurretRing.inverse()
			_zones[id] = [turn*Vector3(0,.82,-.03),turn*Vector3(0,.28,.22)]
		elif body.vehicle_kind=="van" and body.is_sleeping_aboard(id):
			_zones[id] = [Vector3(-.62,2.30,2.79),Vector3(-.90,2.33,2.20)]
		else:
			var chair := Transform3D(Basis(Vector3.UP,PI) if body.vehicle_kind=="van" and body.in_camper(id) else Basis.IDENTITY,hip)
			_zones[id] = [chair*HEAD,chair*CHEST,chair*Vector3(0,0,-.22)]

func carries_actor(actor: Node3D) -> bool:
	if actor == vehicle.world.get("player"):
		return _zones.has(vehicle.local_peer())
	return _zones.has(actor.get_meta("peer_id",0))

## Bot sight and bullets use the same panels and the same nearest occupant.
## Prefer the upper chest; behind a high sill only a head may be visible.
func visible_target(id: int, eye: Vector3) -> Vector3:
	if not _zones.has(id):
		return Vector3.INF
	var zones: Array = _zones[id]
	var points := [zones[1],zones[0]]
	if zones.size()==3:
		points = [zones[1]+Vector3.UP*.22,zones[0]+Vector3.FORWARD*.06,zones[1]+Vector3.UP*.32]
	for point: Vector3 in points:
		var goal := vehicle.to_global(point)
		var contact = intersect(eye,goal).get("collider")
		if contact is Rider and contact.id==id:
			return goal
	return Vector3.INF

func intersect(start: Vector3, end: Vector3) -> Dictionary:
	var a := vehicle.to_local(start)
	var b := vehicle.to_local(end)
	var result := {}
	for part in _parts:
		var inv: Transform3D = _parts[part]
		var hit := (_trees[part] as TriangleMesh).intersect_segment(inv*a,inv*b)
		if not hit.is_empty():
			var pose := inv.inverse()
			b = pose*hit.position
			result = {"collider":vehicle,"position":vehicle.to_global(b),"normal":vehicle.global_basis*pose.basis*hit.normal,"panel":true}
	# With riders aboard trace() skips the entire physics hull, including
	# the movable lumber. Test only the occupied slots, not the whole roof.
	if vehicle.vehicle_kind in ["pickup","van"]:
		for col: CollisionShape3D in vehicle.timber_slots.values():
			var planes := Geometry3D.build_box_planes(col.shape.size*.5)
			var hit := Geometry3D.segment_intersects_convex(a-col.position,b-col.position,planes)
			if not hit.is_empty():
				b = col.position+hit[0]
				result = {"collider":vehicle,"position":vehicle.to_global(b),"normal":vehicle.global_basis*hit[1],"panel":true}
	for id: int in _zones:
		var zones: Array = _zones[id]
		for i in zones.size():
			var center: Vector3 = zones[i]
			var size := Vector3(.19,.205,.19)
			if i==1:
				size = Vector3(.32,.24,.51) if vehicle.vehicle_kind=="van" and vehicle.is_sleeping_aboard(id) else Vector3(.34,.42,.23)
			elif i==2:
				size = Vector3(.28,.18,.39)
			var cut := Geometry3D.segment_intersects_sphere((a-center)/size,(b-center)/size,Vector3.ZERO,1.0)
			if cut.is_empty():
				continue
			var rider := Rider.new()
			rider.vehicle = vehicle
			rider.id = id
			rider.head = i==0
			b = center+cut[0]*size
			result = {"collider":rider,"position":vehicle.to_global(b),"normal":vehicle.global_basis*(cut[1]/size).normalized()}
	return result
