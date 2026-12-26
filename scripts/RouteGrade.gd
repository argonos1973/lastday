extends RefCounted
## World-space control points supply both a walking line and its elevation.
## Index short spans once: terrain bakes and grass queries sample millions of points.
const CELL := 64.0
var _near := {}
var paths := []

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
