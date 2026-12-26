extends RefCounted
## Heights are sampled at grid corners; tree counts belong to the cells between them.

static func sample(origin: Vector2, last: Vector2, pitch: int, height: Callable, stands: Array) -> Dictionary:
	var size := Vector2i(((last-origin)/pitch).ceil()) + Vector2i.ONE
	var bounds := Rect2i(Vector2i.ZERO, size)
	var heights := []
	var forest := []
	for z in size.y:
		var row := []
		for x in size.x:
			var p := (origin + Vector2(x,z)*pitch).min(last)
			row.append(snappedf(height.call(p.x,p.y), .5))
		heights.append(row)
		var cover := []
		cover.resize(size.x)
		cover.fill(0)
		forest.append(cover)
	for source: Dictionary in stands:
		for sector: Dictionary in source.values():
			for trees in sector.values():
				for tree: Vector4 in trees:
					var cell := Vector2i(((Vector2(tree.x,tree.z)-origin)/pitch).floor())
					if bounds.has_point(cell):
						forest[cell.y][cell.x] = mini(15,forest[cell.y][cell.x]+1)
	return {"origin":[origin.x,origin.y],"step":pitch,"heights":heights,"forest":forest}
