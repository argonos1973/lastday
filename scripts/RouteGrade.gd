extends RefCounted
## World-space control points supply both a walking line and its elevation.
## Index short spans once: terrain bakes and grass queries sample millions of points.
const CELL := 64.0
var _near := {}
var paths := []

## Interpolate through the surveyed junctions (also AStar keys). Give both
## spans at a knot the same heading, even where their lengths differ greatly.
## Height advances by distance travelled, not by Bezier parameter: speeding
## through a curve must not make its approach steeper than the design grade.
static func curve(line: Array, end_direction := Vector2.ZERO) -> Array:
	if line.size() < 3:
		return line
	var result := [line.front()]
	var tangent := Vector2.ZERO
	for i in range(1,line.size()):
		var a: Vector3 = line[i-1]
		var b: Vector3 = line[i]
		var start := Vector2(a.x,a.z)
		var end := Vector2(b.x,b.z)
		var forward := start.direction_to(end)
		if i == 1:
			tangent = forward
		var next := end_direction if end_direction != Vector2.ZERO else forward
		if i+1 < line.size():
			var c: Vector3 = line[i+1]
			next = (forward+end.direction_to(Vector2(c.x,c.z))).normalized()
		var turn := maxf(absf(forward.angle_to(tangent)),absf(forward.angle_to(next)))
		var steps := ceili(turn/.021)
		if steps > 1:
			var handle := start.distance_to(end)/3.0
			var p := start+tangent*handle
			var q := end-next*handle
			var length := 0.0
			var last := start
			var first := result.size()
			for j in range(1,steps):
				var point := start.bezier_interpolate(p,q,end,float(j)/steps)
				length += last.distance_to(point)
				result.append(Vector3(point.x,length,point.y))
				last = point
			length += last.distance_to(end)
			for j in range(first,result.size()):
				result[j].y = lerpf(a.y,b.y,result[j].y/length)
		result.append(b)
		tangent = next
	return result

## Footpaths laid out around trees and stairs have less room to move than
## highways. Round just the corner and keep the straight run on its bench.
static func fillets(line: Array, setback: float) -> Array:
	var result := [line.front()]
	for i in range(1,line.size()-1):
		var point: Vector2 = line[i]
		var left: Vector2 = line[i-1]-point
		var right: Vector2 = line[i+1]-point
		var cut := minf(setback,.44*minf(left.length(),right.length()))
		var steps := ceili(absf((-left).angle_to(right))/.075)
		if steps <= 1:
			result.append(point)
			continue
		var a := point+left.normalized()*cut
		var b := point+right.normalized()*cut
		for j in steps+1:
			var t := float(j)/steps
			result.append(a.lerp(point,t).lerp(point.lerp(b,t),t))
	result.append(line.back())
	return result

## Only the drawing stops at the verge. The grade and graph still meet at
## the centreline. Intersect each column separately for oblique turnoffs.
static func mouth(a: Vector2, b: Vector2, width: float, gap: Callable) -> PackedFloat32Array:
	var cuts := PackedFloat32Array([0,0,0,0,0])
	if gap.call(a) >= 0:
		return cuts
	var along := a.direction_to(b)
	for col in 5:
		var p := a+along.orthogonal()*width*(col*.5-1)
		var lo := 0.0
		var hi := minf(a.distance_to(b),20.0)
		for step in 12:
			var t := (lo+hi)*.5
			if gap.call(p+along*t) < -.18:
				lo = t
			else:
				hi = t
		cuts[col] = hi
	return cuts

func _init(lines: Array, reach: float) -> void:
	for line: Array in lines:
		var path := []
		for p: Vector3 in line:
			var b := Vector2(p.x,p.z)
			if not path.is_empty():
				var a: Vector2 = path.back()
				var from: Vector3 = line[path.size()-1]
				var axis := b-a
				var edge := [a,axis,1.0/axis.length_squared(),from.y,p.y]
				var bounds := Rect2(a,Vector2.ZERO).expand(b).grow(reach)
				for x in range(floori(bounds.position.x/CELL),floori(bounds.end.x/CELL)+1):
					for z in range(floori(bounds.position.y/CELL),floori(bounds.end.y/CELL)+1):
						_near.get_or_add(Vector2i(x,z),[]).append(edge)
			path.append(b)
		paths.append(path)

func section(x: float, z: float) -> Vector2:
	var p := Vector2(x,z)
	var best := INF
	var h := 0.0
	for edge: Array in _near.get(Vector2i((p/CELL).floor()),[]):
		var delta: Vector2 = p-edge[0]
		var t := clampf(delta.dot(edge[1])*edge[2],0,1)
		var d := (delta-(edge[1] as Vector2)*t).length_squared()
		if d < best:
			best = d
			h = lerpf(edge[3],edge[4],t)
	return Vector2(sqrt(best),h)
