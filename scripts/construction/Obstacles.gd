extends RefCounted
## Sparse, removable obstacle overlay shared by the native and script bot
## planners. The permanent 2 m grid cannot represent a 1.25 m open doorway.
const Book = preload("res://scripts/construction/Catalog.gd")
const CELL := 8.
const PASSABLE := ["Foot","Floor","Threshold","Loft","Deck","Roof","Hatch","Ladder","Shutter"]
var blocks := {}
var cells := {}
var shots := {}
var cloth := {}
var cover := {}
var plots := {}
var generation := 0

static func cell(p: Vector3) -> Vector2i:
	return Vector2i((Vector2(p.x,p.z)/CELL).floor())

func remove(id: String) -> void:
	shots.erase(id)
	cover.erase(id)
	cloth.erase(id)
	plots.erase(id)
	if not blocks.has(id):
		return
	for key in blocks[id]:
		cells[key].erase(id)
		if cells[key].is_empty():
			cells.erase(key)
	blocks.erase(id)
	generation += 1

func replace(body: Node3D) -> void:
	var row: Dictionary = body.row
	var id: String = row.id
	remove(id)
	if row.hp>0:
		shots[id] = row.pos
	var frame := body.global_transform
	var footprint := Book.footprint(row)
	if not footprint.is_empty():
		plots[id] = [frame.affine_inverse(),footprint]
	if row.kind in ["Screen","Fly","Veil"]:
		var boxes := []
		if row.get("fence",false):
			for entry in Book.mounts(row):
				var at := frame * Book.swing(row,entry)
				boxes.append([at.affine_inverse(),AABB(Vector3(0,.06,-.26),Vector3(1.33,2,.52))])
		elif row.kind=="Screen":
			boxes.append([frame.affine_inverse(),AABB(Vector3(-1.45,.15,.14),Vector3(2.9,2.43,.19))])
		else:
			boxes.append([frame.affine_inverse(),AABB(Vector3(-1.55,-.25,-1.55),Vector3(3.1,.32,3.1))])
		cloth[id] = boxes
	if row.kind=="Fly" or (row.kind=="Roof" and row.hp>0):
		cover[id] = frame.affine_inverse()
	if row.kind in PASSABLE or body.shapes.is_empty():
		return
	var shapes := []
	for box in body.shapes:
		var xf: Transform3D = frame*box[0]
		var size: Vector3 = box[1]
		if row.kind=="Flights" and str(box[2]).begins_with("Ramp"):
			continue
		shapes.append([xf.affine_inverse(),AABB(size*-.5,size)])
	var key := cell(row.pos)
	blocks[id] = []
	for x in range(key.x-1,key.x+2):
		for z in range(key.y-1,key.y+2):
			var coord := Vector2i(x,z)
			if not cells.has(coord):
				cells[coord] = {}
			cells[coord][id] = shapes
			blocks[id].append(coord)
	generation += 1

func on_plot(p: Vector3) -> bool:
	for plot in plots.values():
		var local: Vector3 = plot[0]*p
		if absf(local.y)<2:
			for area: Rect2 in plot[1]:
				if area.has_point(Vector2(local.x,local.z)):
					return true
	return false

func cover_at(p: Vector3) -> String:
	for id in cover:
		var q: Vector3 = cover[id]*p
		if q.y<.02 and q.y>=-8.5 and absf(q.x)<1.53 and absf(q.z)<1.52:
			return id
	return ""

func sheltered(p: Vector3) -> bool:
	return not cover_at(p).is_empty()

func shot_near(origin: Vector3, dir: Vector3, reach: float) -> bool:
	for point: Vector3 in shots.values():
		var v := point-origin
		var t := clampf(v.dot(dir),0,reach)
		var radius := 5.+.12*t
		if v.distance_squared_to(dir*t)<=radius*radius:
			return true
	return false

func concealed(a: Vector3, b: Vector3) -> bool:
	if a.distance_squared_to(b)<16.:
		return false
	for boxes in cloth.values():
		for box in boxes:
			if box[1].intersects_segment(box[0]*a,box[0]*b)!=null:
				return true
	return false

func blocked(p: Vector3, margin: float, origin := Vector2.INF) -> bool:
	if cells.is_empty():
		return false
	var group: Dictionary = cells.get(cell(p),{})
	var chest := p+Vector3.UP*.74
	for parts in group.values():
		for shape in parts:
			var local: Vector3 = shape[0]*chest
			var rect: AABB = shape[1]
			var distance := local.distance_squared_to(local.clamp(rect.position,rect.end))
			if distance<=maxf(.035,margin)**2:
				if origin.is_finite():
					var from: Vector3 = shape[0]*Vector3(origin.x,chest.y,origin.y)
					if from.distance_squared_to(from.clamp(rect.position,rect.end))<distance:
						continue
				return true
	return false

func crosses(a: Vector3, b: Vector3, margin := .0) -> bool:
	if cells.is_empty():
		return false
	var n := maxi(1,ceili(a.distance_to(b)/2.8))
	var start := a + Vector3.UP*.74
	var finish := b + Vector3.UP*.74
	var seen := {}
	for i in mini(n+1,64):
		var key := cell(start.lerp(finish,float(i)/n))
		if not cells.has(key) or seen.has(key):
			continue
		seen[key] = true
		for parts in cells[key].values():
			for shape in parts:
				var rect: AABB = shape[1]
				if rect.grow(margin).intersects_segment(shape[0]*start,shape[0]*finish)!=null:
					return true
	return false

func steer(bot: Dictionary, here: Vector3, goal: Vector3) -> Vector3:
	if cells.is_empty() or not cells.has(cell(here)):
		return goal
	var aim := here+(goal-here).limit_length(7.5)
	aim.y = here.y
	if not crosses(here,aim,.28):
		bot.erase("_work_route")
		return goal
	var route: Dictionary = bot.get("_work_route",{})
	if route.get("gen")!=generation or route.get("goal",Vector3.INF).distance_squared_to(goal)>4 \
			or Time.get_ticks_msec()>route.get("until",0):
		route = {"gen":generation,"goal":goal,"until":Time.get_ticks_msec()+1600,"steps":_detour(here,aim)}
		bot["_work_route"] = route
	while not route.steps.is_empty() and route.steps[0].distance_squared_to(here)<.11:
		route.steps.pop_front()
	return goal if route.steps.is_empty() else route.steps[0]

func _detour(here: Vector3, aim: Vector3) -> Array:
	var grid := AStarGrid2D.new()
	grid.region = Rect2i(-16,-16,33,33)
	grid.diagonal_mode = AStarGrid2D.DIAGONAL_MODE_ONLY_IF_NO_OBSTACLES
	grid.update()
	for x in range(-16,17):
		for z in range(-16,17):
			if blocked(here+Vector3(x,0,z)*.5,.35):
				grid.set_point_solid(Vector2i(x,z))
	grid.set_point_solid(Vector2i.ZERO,false)
	var end := Vector2i(roundi((aim.x-here.x)*2),roundi((aim.z-here.z)*2))
	var out := []
	for step in grid.get_id_path(Vector2i.ZERO,end,true):
		if step != Vector2i.ZERO:
			out.append(here+Vector3(step.x,0,step.y)*.5)
	return out
