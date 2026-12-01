extends RefCounted
## Local circulation for the Blender station. Only the two physical stair
## flights connect floors; room links require both clearance and floor support.
const Coast=preload("res://scripts/EastCoast.gd")
const FLOOR_Y=[.15,3.95,7.75]
const FLIGHTS=[
	[Vector3(-6.14,.15,3.15),Vector3(-6.14,3.95,-3.15)],
	[Vector3(-4.83,3.95,3.15),Vector3(-4.83,7.75,-3.15)]]

static func clear(space: PhysicsDirectSpaceState3D, a: Vector3, b: Vector3) -> bool:
	var side: Vector3=(b-a).cross(Vector3.UP).normalized()*.32
	for offset in [Vector3.ZERO,side,-side]:
		for height in [.3,.85,1.5]:
			var q:=PhysicsRayQueryParameters3D.create(a+offset+Vector3.UP*height,b+offset+Vector3.UP*height,1)
			if not space.intersect_ray(q).is_empty():
				return false
	var steps:=maxi(1,ceili(a.distance_to(b)/.45))
	for i in range(steps+1):
		var p:=a.lerp(b,float(i)/steps)
		var q:=PhysicsRayQueryParameters3D.create(p+Vector3.UP*.22,p-Vector3.UP*.30,1)
		if space.intersect_ray(q).is_empty():
			return false
	return true

static func on_flight(p: Vector3, flight: Array) -> bool:
	var a: Vector3=flight[0]
	var b: Vector3=flight[1]
	if absf(p.x-a.x)>.48 or p.z>3.4 or p.z< -3.4:
		return false
	return absf(p.y-lerpf(a.y,b.y,clampf((3.15-p.z)/6.3,0,1)))<.35

static func path(world: Node3D, from: Vector3, to: Vector3) -> Array:
	var space:=world.get_world_3d().direct_space_state
	var points: Array[Vector3]=[]
	# Each floor's circulation stays outside the furniture and east offices.
	for y: float in FLOOR_Y:
		for xz in [Vector2(-6.14,3.9),Vector2(-6.14,-3.9),
				Vector2(-4.83,3.9),Vector2(-4.83,-3.9),
				Vector2(-3.4,3.9),Vector2(-3.4,-3.9),Vector2(0,3),
				Vector2(0,-2),Vector2(0,-3.7),Vector2(2.18,.6),
				Vector2(2.18,-1.1),Vector2(4.3,-1.1),
				Vector2(3.3,1.2),Vector2(5.6,1.2)]:
			points.append(Vector3(xz.x,y,xz.y))
	points.append(Vector3(0,.15,6.8))
	for flight: Array in FLIGHTS:
		points.append(flight[0])
		points.append(flight[1])
	points.append(from-Coast.STATION)
	var target:=to-Coast.STATION
	var floor_index:=clampi(roundi((target.y-.15)/Coast.FLOOR_HEIGHT),0,2)
	target.y=FLOOR_Y[floor_index]
	points.append(target)
	var graph:=AStar3D.new()
	for i in points.size():
		graph.add_point(i,points[i])
	for i in points.size():
		for j in range(i):
			var a:=points[i]
			var z:=points[j]
			var stair_link:=false
			for flight: Array in FLIGHTS:
				stair_link=stair_link or (on_flight(a,flight) and on_flight(z,flight))
			if (absf(a.y-z.y)<.25 or stair_link) and clear(space,a+Coast.STATION,z+Coast.STATION):
				graph.connect_points(i,j)
	var result: Array=[]
	for p: Vector3 in graph.get_point_path(points.size()-2,points.size()-1):
		result.append(p+Coast.STATION)
	return result

static func waypoint(manager, b: Dictionary, cur: Vector3, goal: Vector3) -> Vector3:
	var end:=goal if Coast.station_contains(goal) else Coast.STATION+Vector3(0,.15,6.8)
	if end!=b.get("_station_goal",Vector3.INF) or not b.has("_station_path"):
		b["_station_goal"]=end
		b["_station_path"]=path(manager.world,cur,end)
	var route: Array=b["_station_path"]
	while not route.is_empty() and cur.distance_to(route[0])<.22:
		route.pop_front()
	if not route.is_empty():
		return route[0]
	b.erase("_station_path")
	return cur if cur.distance_to(end)>1.5 else end
