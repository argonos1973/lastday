extends RefCounted
## No transforms are accepted for attached parts. The client chooses a bay,
## storey and edge; preview and authority derive the same socket from them.
const Book = preload("res://scripts/construction/Catalog.gd")
const Assembly = preload("res://scripts/construction/Assembly.gd")
const Galley = preload("res://scripts/Galley.gd")
const Lang = preload("res://scripts/GameLang.gd")
const Pass = preload("res://scripts/NorthPass.gd")
const Caves = preload("res://scripts/SouthCaves.gd")
const Fuel = preload("res://scripts/VehicleService.gd")
const South = preload("res://scripts/SouthSites.gd")
const SKINS := ["Screen","Fly","Veil"]
var site
var world

func _init(parent) -> void:
	site = parent
	world = site.world

func alive(part: Dictionary) -> bool:
	return not part.is_empty() and (Book.max_hp(part) == 0 or part.hp > 0)

func find(base: String, kind: String, level := 0, side := 0) -> Dictionary:
	return site.slots.get(slot(base,kind,level,side),{})

static func slot(base: String, kind: String, level: int, side: int) -> String:
	var key := "edge" if kind in Book.EDGE else kind
	if kind == "Gate": key = "Fence"
	if kind in Book.FURNITURE: key = "fitting"
	return "%s/%s/%d/%d" % [base,key,level,side]

func has(base: String, kind: String, level := 0, side := 0) -> bool:
	var part := find(base,kind,level,side)
	return alive(part) and part.kind == kind

func neighbor(base: Dictionary, side: int) -> Dictionary:
	var pos: Vector3 = base.pos + (Basis(Vector3.UP,base.yaw)*Book.axis(side)).z * Book.BAY
	for foot in site.bases.values():
		if foot.kind == "Foot" and foot.pos.distance_squared_to(pos) < .001:
			return foot
	return {}

## A fly stops rain but not the wind. Follow open sides to adjoining bays:
## one unsealed outside door exposes every connected room, not just its tile.
func enclosed(p: Vector3) -> bool:
	var roof: Dictionary = site.rows.get(site.obstacles.cover_at(p),{})
	if roof.get("kind")!="Roof" or roof.pos.y-p.y>Book.RISE+.35:
		return false
	var rooms := [roof.base]
	var level: int = roof.level
	var index := 0
	while index<rooms.size():
		var id: String = rooms[index]
		index += 1
		if not has(id,"Roof",level):
			return false
		for side in 4:
			var edge := find(id,"edge",level,side)
			var adjacent := {}
			if not alive(edge):
				adjacent = neighbor(site.bases[id],side)
				if adjacent.is_empty():
					return false
				edge = find(adjacent.id,"edge",level,(side+2)%4)
			if not alive(edge):
				if not rooms.has(adjacent.id):
					rooms.append(adjacent.id)
				continue
			if edge.kind=="Wall":
				continue
			if edge.kind not in ["Window","Jamb"]:
				return false
			var leaf := find(edge.base,"Leaf" if edge.kind=="Jamb" else "Shutter",level,edge.side)
			if not alive(leaf) or leaf.open:
				return false
	return true

func _edge_busy(base: Dictionary, side: int, level: int) -> bool:
	var adjacent := neighbor(base,side)
	if adjacent.is_empty():
		return false
	var across := (side+2)%4
	return alive(find(adjacent.id,"edge",level,across)) or has(adjacent.id,"Flights",level,across)

func _mask(part: Dictionary) -> int:
	var mask := 255 if part.kind == "Frame" else 15
	var xf := Assembly.pose(part)
	for foot in site.bases.values():
		if foot.kind != "Foot" or foot.id == part.base or foot.pos.distance_squared_to(xf.origin-Vector3.UP*part.level*Book.RISE) > 20:
			continue
		var other: Dictionary = foot if part.kind == "Foot" else find(foot.id,"Frame",part.level)
		if other.is_empty():
			continue
		var frame := Assembly.pose(other)
		for i in 4:
			for j in 4:
				if (xf*Book.CORNERS[i]).distance_squared_to(frame*Book.CORNERS[j]) < .001:
					mask &= ~(1 << i)
				if (xf*(Book.axis(i).z*1.5)).distance_squared_to(frame*(Book.axis(j).z*1.5)) < .001:
					mask &= ~(16 << i)
	return mask

static func bits(mask: int) -> int:
	var count := 0
	for i in 4:
		count += (mask >> i) & 1
	return count

func ground(at: Vector3, yaw: float, adjoining := false, fence := false) -> Dictionary:
	var low := INF
	var high := -INF
	var xf := Transform3D(Basis(Vector3.UP,yaw),at)
	for x in [-1.5,0,1.5]:
		for z in ([0] if fence else [-1.5,0,1.5]):
			var p: Vector3 = xf * Vector3(x,0,z)
			p.y = world._placement_ground_y(p)
			if not p.is_finite() or p.x <= GameConst.MOUNTAIN_WEST or p.z < GameConst.NORTH_FAR or p.z > GameConst.SOUTH_FAR \
					or world.get_river_depth_at(p) > .02 or world.get_sea_depth_at(p) > .02:
				return {"error":Lang.t("Busca terreno seco.","Find dry ground.")}
			if world._is_near_road(p,2.0) or Pass.Airbase.inside(p.x,p.z,4.) or Pass.WORKINGS.has_point(Vector2(p.x,p.z)) \
					or Caves.clearing(p,3.) or world._is_near_house(p,2.5) or world._inside_city_base(p,3.) \
					or world._is_in_house_doorway(p,3.) or Fuel.nearby(world,p) \
					or (absf(p.x-South.FIELD.x) < 240 and absf(p.z-South.FIELD.z) < 70) \
					or (is_instance_valid(world.war_damage) and world.war_damage.in_ruins(p)):
				return {"error":Lang.t("No cierres caminos, accesos o instalaciones.","Keep roads, entrances and facilities clear.")}
			low = minf(low,p.y)
			high = maxf(high,p.y)
	if fence:
		if high-low > .16 or (adjoining and (at.y-low>.17 or high-at.y>.03)):
			return {"error":Lang.t("Nivela la cerca en terreno más llano.","Find flatter ground for the fence.")}
		return {"y":at.y if adjoining else high}
	var y := at.y if adjoining else high+.275
	if high-low > .30 or y-low > .569 or y-high < .216:
		return {"error":Lang.t("Desnivel excesivo para los apoyos.","Too steep for the footings.")}
	return {"y":y}

static func _shared_posts(xf: Transform3D, other: Transform3D) -> int:
	var shared := 0
	if xf.origin.distance_squared_to(other.origin)<=8.2:
		for i in 2:
			var post: Vector3 = xf*Book.POSTS[i]
			for end in Book.POSTS:
				if post.distance_squared_to(other*end)<.001:
					shared |= 1<<i
	return shared

func _clear_plot(part: Dictionary, adjoining: bool, actor: Node3D = null) -> String:
	var xf := Assembly.pose(part)
	var p := xf.origin
	var fence: bool = part.kind == "Stakes"
	var exclusions: Array[RID] = []
	for base in site.bases.values():
		if absf(base.pos.y-p.y)>6.0:
			continue
		var delta: Vector3 = xf.affine_inverse()*base.pos
		if delta.length_squared() > 42.25:
			continue
		if fence or base.kind == "Stakes":
			if fence and base.kind == "Stakes":
				if delta.length_squared() < 1.0:
					return Lang.t("Cerca superpuesta.","Overlapping fences.")
				var shared := _shared_posts(xf,Assembly.pose(base))
				if adjoining and shared:
					if not site.can_build(actor,base):
						return Lang.t("No tienes permiso para unir las cercas.","Cannot join this fence without permission.")
					part.mask &= ~shared
					exclusions.append_array(site.bodies[base.id].rids)
			elif delta.length_squared()<10.24:
				return Lang.t("Separa la cerca de la casa.","Move the fence away from the house.")
			continue
		var same: bool = adjoining and absf(wrapf(base.yaw-part.yaw,-PI,PI)) < .001 and absf(delta.y)<.025 \
			and absf(delta.x-snappedf(delta.x,3)) < .01 and absf(delta.z-snappedf(delta.z,3)) < .01
		if not same or delta.length_squared() < 1.:
			return Lang.t("Otra obra está demasiado cerca. Usa Ampliar.","Another site is too close. Use Extend.")
		if absf(delta.x)<=3.01 and absf(delta.z)<=3.01 and not site.can_build(actor,base):
			return Lang.t("No tienes permiso para compartir esos apoyos.","Cannot share these footings without permission.")
	for group in [world._built_shelters,world._built_campfires,world._planted_crops]:
		for entry in group:
			if world._entry_position(entry).distance_squared_to(p) < 20.25:
				return Lang.t("Hay un refugio, fuego o cultivo.","Shelter, fire or crops in the way.")
	if _over_tree(part):
		return Lang.t("Despeja el árbol antes de cimentar.","Clear the tree before building.")
	# A whole bay, not just four small stones, must fit below the sky.
	var size := Vector3(2.75 if adjoining else 3.36,3.86,2.75 if adjoining else 3.36)
	if fence:
		if occupied(xf.translated(Vector3.UP*1.21),Vector3(2.49 if adjoining else 3.05,2.25,.38),exclusions):
			return Lang.t("Deja libre el trazado.","Clear the fence line.")
	elif occupied(xf.translated(Vector3.UP*1.905),size):
		return Lang.t("Hay un obstáculo o un personaje en el vano.","The bay is occupied.")
	return ""

func _over_tree(part: Dictionary) -> bool:
	var areas := Book.footprint(part)
	var inverse := Assembly.pose(part).affine_inverse()
	var key: Vector2i = world._tree_grid_key(part.pos)
	for x in range(key.x-1,key.x+2):
		for z in range(key.y-1,key.y+2):
			for tree in world._tree_grid.get(Vector2i(x,z),[]):
				if world._felled_tree_positions.has(world._tree_mm_slot_key(tree.pos)):
					continue
				var local: Vector3 = inverse*tree.pos
				for area in areas:
					if area.has_point(Vector2(local.x,local.z)):
						return true
	return false

func _bodies(except: Node3D = null) -> Array:
	var points := []
	if is_instance_valid(world.player) and world.player!=except:
		points.append(world.player.global_position)
	var known := {}
	for collection in [world.server_proxies,world.proxy_by_client_id,world.remote_players]:
		for actor in collection.values():
			if is_instance_valid(actor):
				if actor!=except:
					points.append(actor.global_position)
				known[actor.get_meta("client_id","")] = true
	for cid in world._server_saved_players:
		if not known.has(cid) and not world._server_saved_players[cid].get("dead",false):
			var p: Vector3 = world._entry_position(world._server_saved_players[cid])
			if p.is_finite():
				points.append(p)
	return points

static func contains_actor(xf: Transform3D, size: Vector3, points: Array) -> bool:
	var inv := xf.affine_inverse()
	for point: Vector3 in points:
		var local := inv*(point+Vector3.UP*.87)
		if absf(local.x) < size.x*.5+.35 and absf(local.z) < size.z*.5+.35 and absf(local.y)<size.y*.5+.85:
			return true
	return false

func occupied(xf: Transform3D, size: Vector3, skip: Array[RID] = [], points := []) -> bool:
	if contains_actor(xf,size,points if not points.is_empty() else _bodies()):
		return true
	var query := PhysicsShapeQueryParameters3D.new()
	var shape := BoxShape3D.new()
	shape.size = size
	query.shape = shape
	query.transform = xf
	query.exclude = skip
	query.collision_mask = 5
	return not world.get_world_3d().direct_space_state.intersect_shape(query,1).is_empty()

func _clear_part(part: Dictionary) -> String:
	if part.kind in SKINS or part.kind in Book.ROOTS:
		return ""
	var xf := Assembly.pose(part)
	var ignore: Array[RID] = []
	for body in site.bodies.values():
		if (body.row.base == part.base and body.row.kind not in Book.FURNITURE) or body.row.kind in ["Frame","Foot","Floor","Deck","Loft"] \
				and body.global_position.distance_squared_to(part.pos) < 34:
			ignore.append_array(body.rids)
	var busy := Lang.t("El montaje está ocupado. Deja libre el hueco.","Clear the assembly area first.")
	if part.kind in ["Flights","Threshold"] and part.level==0 and _over_tree(part):
		return Lang.t("Despeja el árbol antes de montar los peldaños.","Clear the tree before fitting the steps.")
	if part.kind == "Flights":
		if occupied(xf.translated_local(Vector3(0,1.85,2.15)),Vector3(2.8,3.83,4.1),ignore):
			return busy
		if part.level == 0:
			if occupied(xf.translated_local(Book.STAIR_ENTRY+Vector3(-.52,.96,0)),Vector3(1.05,2.12,1.05),ignore):
				return busy
			for pivot in [Vector3(-1.29,0,4.12),Vector3(1.29,0,4.12),Vector3(-1.29,0,1.16),
					Vector3(1.29,0,1.16),Vector3(-1.29,0,3.12),Vector3(1.29,0,3.12),Book.STAIR_ENTRY+Vector3.LEFT]:
				var p: Vector3 = xf * pivot
				if world._is_near_road(p,2.) or world.get_river_depth_at(p) > .02 or world.get_sea_depth_at(p) > .02 \
						or absf(world._placement_ground_y(p) - p.y + .325) > .175:
					return busy
		return ""
	if part.kind == "Threshold":
		if occupied(xf.translated_local(Vector3(0,.64,.58)),Vector3(1.47,1.55,1.02),ignore):
			return busy
		return ""
	var points := _bodies()
	if part.kind in Book.FITTED:
		# Loose supplies and dropped bags have no solid body. Never build
		# over them, even when the kit is included in another order.
		for row in site.rows.values():
			if row.kind in ["Load","Key"] and not row.has("cargo") and not row.get("carrier",0):
				points.append(row.pos)
		for drop in world._dropped_items:
			var pos: Vector3 = world._entry_position(drop)
			if pos.is_finite() and not world.is_action_depleted(drop.id):
				points.append(pos)
	for box in Assembly.boxes(part):
		var center: Transform3D = xf * box[0]
		var size: Vector3 = box[1]
		# Inset the bedding surfaces, not a capsule-sized hole in the wall.
		size = (size-Vector3(.035,.035,.035)).max(Vector3(.01,.01,.01))
		if occupied(center,size,ignore,points):
			return busy
	return ""

func can_swing(part: Dictionary) -> bool:
	var xf := Assembly.pose(part)
	var skip: Array[RID] = []
	for body in site.bodies.values():
		# An extended fence's hinge can be mounted on its neighbour's post.
		# Only exempt the support, never the adjacent panel or its open wing.
		if part.kind=="Gate" and body.row.kind=="Stakes" and _shared_posts(xf,body.global_transform):
			skip.append_array(body.rids)
			continue
		if body.row.id == part.id or (body.row.base == part.base and body.row.level == part.level \
				and body.row.side == part.side and body.row.kind in ["Window","Jamb","Loft","Ladder","Threshold","Fence"]):
			skip.append_array(body.rids)
	var open := part.duplicate()
	open.open = true
	var points := _bodies()
	for i in 9:
		for box in Assembly.boxes(open,i/8.0):
			var size: Vector3 = box[1] - Vector3(.025,.02,.026)
			if occupied(xf*box[0],size,skip,points):
				return false
	return true

func within(actor: Node3D, part: Dictionary, distance: float = Book.REACH) -> bool:
	var at := Book.anchor(part)
	var eye := actor.global_position + Vector3.UP * 1.36
	if minf(eye.distance_to(at),actor.global_position.distance_to(at)) > distance:
		return false
	if part.kind in ["Floor","Deck","Loft","Foot","Threshold","Load","Key"]:
		at += Vector3.UP*.19
	elif part.kind in Book.FITTED:
		pass # The interaction socket is already on the mattress or pan.
	elif part.kind in Book.FURNITURE:
		at += Vector3.UP*.5
	elif part.kind not in Book.HINGED and part.kind not in ["Load","Key","Roof","Veil","Fly"]:
		at += Vector3.UP
	var excluded: Array[RID] = []
	if actor is CollisionObject3D:
		excluded.append(actor.get_rid())
	if site.bodies.has(part.id):
		excluded.append_array(site.bodies[part.id].rids)
	var ray := PhysicsRayQueryParameters3D.create(eye,at,5,excluded)
	var hit := actor.get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.position.distance_to(at)<.135:
		return true
	var target: Dictionary = site.rows.get(hit.collider.get_meta("work_id",""),{})
	# A joint is reachable on the near face of its own wall.
	return not target.is_empty() and target.base == part.base and target.side == part.side \
		and target.kind in ["Frame","Jamb","Window","Loft"] and hit.position.distance_to(at)<.45

func at_fixture(actor: Node3D, part: Dictionary) -> bool:
	if not site.bases.has(part.base) or Galley.pan_distance(actor.global_position,Book.anchor(part)) > Galley.REACH:
		return false
	# Even an open window must not let someone climb into bed from outside.
	var feet := Assembly.pose(site.bases[part.base]).inverse()*actor.global_position
	return absf(feet.y)<.32 and maxf(absf(feet.x),absf(feet.z))<1.5 and within(actor,part)

func under_house_roof(point: Vector3) -> bool:
	if not site.obstacles.cells.has(site.obstacles.cell(point)):
		return false
	var roof: Dictionary = site.rows.get(site.obstacles.cover_at(point),{})
	return roof.get("kind")=="Roof" and roof.level==0 and roof.pos.y-point.y<Book.RISE+.35

func bed_busy(part: Dictionary, except: Node3D = null) -> bool:
	if part.id in site.work.settling.values():
		return true
	var pillow := Book.anchor(part)
	# Include parked bodies and sleepers that have no proxy after a restart.
	for point: Vector3 in _bodies(except):
		if point.distance_squared_to(pillow)<.16:
			return true
	return false

## A pose or inventory snapshot cannot grant a bunk. Only the Rest order
## or the same survivor's last accepted sleeping position can do that.
func accepts_rest(actor: Node3D, point: Vector3, sleeping: bool, anim := "") -> bool:
	if not sleeping and anim==PlayerController.HOUSE_SLEEP:
		return false
	var cell: Vector2i = site.obstacles.cell(point)
	if site.obstacles.cells.has(cell):
		for id in site.obstacles.cells[cell]:
			var row: Dictionary = site.rows[id]
			if row.kind!="Bed":
				continue
			var pillow := Book.anchor(row)
			var distance := pillow.distance_squared_to(point)
			if distance>=.16:
				continue
			if not sleeping:
				return not bed_busy(row,actor)
			return distance<.01 and (site.work.settling.get(site.peer_of(actor))==id or (actor.get_meta("saved_sleeping",false) \
				and pillow.distance_squared_to(actor.get_meta("saved_pos",Vector3.INF))<.01))
	return anim!=PlayerController.HOUSE_SLEEP

func _wall(id: String, side: int) -> bool:
	return has(id,"Wall",0,side) or has(id,"Window",0,side)

func _installed(id: String, kind: String) -> bool:
	for side in 4:
		if has(id,kind,0,side):
			return true
	return false

func _support(base: Dictionary, part: Dictionary) -> String:
	var id: String = base.id
	var level: int = part.level
	var side: int = part.side
	var k: String = part.kind
	var used := Lang.t("Encaje ocupado.","Socket already occupied.")
	if alive(find(id,k,level,side)):
		return used
	if base.kind == "Stakes":
		if level != 0 or side != 0 or k not in ["Fence","Screen"]:
			return Lang.t("Selecciona un vano de casa.","Select a house bay.")
		if k == "Screen" and not alive(find(id,"Fence")):
			return Lang.t("Monta la empalizada.","Fit the palisade panel first.")
		return ""
	if k == "Fence":
		return Lang.t("Selecciona los postes de una cerca.","Select a pair of fence posts.")
	if k == "Floor":
		return "" if level == 0 else used
	if not has(id,"Floor") or level > 0 and not (has(id,"Deck",level-1) or has(id,"Loft",level-1)):
		return Lang.t("Monta primero el suelo o la plataforma.","Fit the floor or platform first.")
	if k == "Threshold":
		return "" if level == 0 and neighbor(base,side).is_empty() and not has(id,"Flights",0,side) else used
	if k in Book.FURNITURE:
		if level != 0 or has(id,"Jamb",level,side) or has(id,"Loft",level):
			return used
		if k in Book.FITTED:
			if not has(id,"Roof") or not _wall(id,side):
				return Lang.t("Elige una pared bajo el tejado.","Choose a wall under the roof.")
			if _installed(id,k):
				return Lang.t("Ya está instalado en este vano.","Already installed in this bay.")
			if k=="Bed" and has(id,"Jamb",0,(side+1)%4):
				return Lang.t("Deja libre el giro de la puerta.","Leave room for the door to swing.")
		return ""
	if k in ["Parapet","Rail"] and level > 0:
		if has(id,"Flights",level-1,side) or _edge_busy(base,side,level):
			return used
		return ""
	if k == "Frame":
		return ""
	if not has(id,"Frame",level):
		return Lang.t("Faltan pilares y vigas de atado.","Fit posts and ring beams first.")
	if k in Book.EDGE:
		if k=="Jamb" and has(id,"Bed",level,(side+3)%4):
			return used
		if _edge_busy(base,side,level) or has(id,"Flights",level,side) or (level>0 and has(id,"Flights",level-1,side)) \
				or (k == "Jamb" and (has(id,"Screen",level,side) or alive(find(id,"fitting",level,side)))):
			return used
		if k == "StoneWall" and level>0:
			return Lang.t("La piedra necesita la base.","Stone requires a ground floor.")
	elif k == "Leaf" and not has(id,"Jamb",level,side):
		return Lang.t("Monta un marco de puerta en este lado.","Fit a doorway on this edge.")
	elif k == "Shutter" and not has(id,"Window",level,side):
		return Lang.t("Falta la ventana.","Fit a window first.")
	elif k == "Screen":
		if has(id,"Jamb",level,side) or has(id,"Flights",level,side):
			return Lang.t("Deja libre el acceso.","Keep the entrance clear.")
	elif k == "Veil" and not has(id,"Roof",level):
		return Lang.t("Falta el tejado.","Fit the roof first.")
	elif k in ["Deck","Loft","Fly","Roof"]:
		if k == "Loft":
			for i in 4:
				if alive(find(id,"fitting",level,i)):
					return used
		for cover in ["Deck","Loft","Fly","Roof"]:
			if has(id,cover,level):
				return used
		if k in ["Deck","Loft"]:
			if level >= 2:
				return Lang.t("Altura máxima: 5,40 m.","Maximum height: 5.40 m.")
			var braces := 0
			for i in 4:
				if has(id,"Brace",level,i):
					braces += 1
			if braces < 3:
				return Lang.t("Arriostra tres caras con cruces.","Brace three sides first.")
	elif k == "Flights":
		if not has(id,"Deck",level):
			return Lang.t("Falta la plataforma superior.","Fit the upper platform.")
		if not neighbor(base,side).is_empty() or alive(find(id,"edge",level,side)) or alive(find(id,"edge",level+1,side)) \
				or has(id,"Threshold",level,side) or has(id,"Screen",level,side):
			return used
		if level>0 and not has(id,"Flights",level-1,side):
			return Lang.t("Apoya el tramo en la escalera inferior.","Align with the stairs below.")
	elif k in ["Ladder","Hatch"] and not has(id,"Loft",level):
		return Lang.t("Monta la plataforma con hueco.","Fit the hatch platform.")
	return ""

func _socket(part: Dictionary, base: Dictionary, entrance := -1) -> void:
	var frame := Assembly.pose(base) * Transform3D(Book.axis(part.side),Vector3.UP*part.level*Book.RISE)
	if part.kind in Book.EDGE or part.kind in Book.ATTACH:
		frame.origin += frame.basis.z*1.5
	if part.kind in Book.FURNITURE:
		var depth := 1.0 if part.kind=="Bed" else (1.17 if part.kind=="Stove" else .945)
		frame.origin += frame.basis.z*depth
		frame.basis *= Book.axis(2)
		if part.kind=="Stove":
			# Leave the cupboard clear of the headboard, but keep the pan
			# visible from the aisle past the end of the open door.
			var adjacent: int = (part.side+3)%4
			var right := entrance==adjacent or has(base.id,"Jamb",0,adjacent) or has(base.id,"Bed",0,(part.side+1)%4)
			frame.origin += frame.basis.x*(.21 if right else -.21)
	if base.kind == "Stakes":
		frame = Assembly.pose(base)
		if part.kind == "Screen":
			part.fence = true
			part.split = has(base.id,"Gate")
			part.open = part.split and find(base.id,"Gate").open
	if part.kind in ["Roof","Fly","Veil","Loft","Deck","Hatch"]:
		frame.origin.y += Book.RISE
	if part.kind in ["Ladder","Hatch"]:
		frame.basis *= Book.axis((part.level%2)*2)
	match part.kind:
		"Leaf": frame.origin += frame.basis * Vector3(-.616,0,.021)
		"Shutter": frame.origin += frame.basis * Vector3(0,2.064,.145)
		"Hatch": frame.origin -= frame.basis.z*.6
		# Mount the uprights on the solid side of the 1.20 m opening, clear
		# of the arc swept by the previous storey's trapdoor.
		"Ladder": frame.origin -= frame.basis.z*.72
	part.pos = frame.origin
	part.yaw = atan2(frame.basis.z.x,frame.basis.z.z)

## Plan both fittings against the finished shell before spending the last
## order. The pending wall or roof is not in the live ledger yet.
func plan_interior(plan: Dictionary) -> String:
	var part: Dictionary = plan.part
	if part.level!=0 or part.kind not in ["Roof","Wall","Window","Jamb"]:
		return ""
	var id: String = part.base
	var floor_ := find(id,"Floor")
	if floor_.is_empty() or floor_.get("furnished",false) or (part.kind!="Roof" and not has(id,"Roof")):
		return ""
	var base: Dictionary = site.bases[id]
	var walls: Array[int] = []
	var doors: Array[int] = []
	for side in 4:
		var edge := part if part.kind!="Roof" and side==part.side else find(id,"edge",0,side)
		if alive(edge) and edge.kind in ["Wall","Window"]:
			walls.append(side)
		elif alive(edge) and edge.kind=="Jamb":
			doors.append(side)
		elif neighbor(base,side).is_empty():
			return "" # An opening into the next bay counts as a passage.
	if doors.is_empty() or walls.size()<2:
		return ""
	var entrance := doors[0]
	var rear := (entrance+2)%4
	var left := (entrance+3)%4
	var right := (entrance+1)%4
	plan.fittings = []
	for kind in Book.FITTED:
		if _installed(id,kind):
			continue
		var piece: Dictionary = site.create(kind,base.pos,base.yaw)
		piece.base = id
		var fitted := false
		for side in ([rear,right] if kind=="Bed" else [left,right,rear]):
			if side not in walls or alive(find(id,"fitting",0,side)) or (kind=="Bed" and (side+1)%4 in doors):
				continue
			piece.side = side
			_socket(piece,base,entrance)
			if not _clear_part(piece).is_empty():
				continue
			plan.fittings.append(piece)
			plan.resources.append(slot(id,kind,0,side))
			walls.erase(side)
			fitted = true
			break
		if not fitted:
			return Lang.t("Despeja el fondo y el lado de las bisagras para la cama y la cocina.",
				"Clear the far wall and the hinge side for the bed and galley.")
	return ""

func furnish(plan: Dictionary) -> void:
	var floor_ := find(plan.part.base,"Floor")
	floor_.furnished = true
	site.put(floor_)
	for piece in plan.fittings:
		site.put(piece)

func place(actor: Node3D, request: Dictionary, plan: Dictionary) -> String:
	var op: String = plan.op
	var base: Dictionary = site.bases.get(request.get("base",""),{})
	var p := actor.global_position
	var side: int = request.get("side",0)
	var level: int = request.get("level",0)
	var part: Dictionary = site.create({"Extend":"Foot","Stretch":"Stakes"}.get(op,op),p,0.)
	plan.part = part
	if op not in Book.ROOTS:
		if base.is_empty() or not site.can_build(actor,base):
			return Lang.t("Selecciona un cimiento propio o compartido.","Select your own or a shared foundation.")
		part.base = base.id
		part.level = level
		part.side = 0 if op in Book.CENTER or base.kind=="Stakes" else side
	if part.kind in Book.ROOTS:
		var fence: bool = part.kind == "Stakes"
		var adjoining := op in ["Extend","Stretch"]
		part.base = ""
		part.side = 0
		part.level = 0
		if adjoining and base.kind != part.kind:
			return Lang.t("Tipo de apoyo incompatible.","Incompatible foundation.")
		if op == "Extend":
			if has(base.id,"Flights",0,side) or has(base.id,"Threshold",0,side):
				return Lang.t("Hay una escalera en ese borde.","Stairs on this edge.")
			part.yaw = base.yaw
			part.pos = base.pos + (Basis(Vector3.UP,base.yaw)*Book.axis(side)).z*Book.BAY
		elif op == "Stretch":
			var sign_ := -1 if side%2 else 1
			part.yaw = base.yaw+(sign_*PI*.5 if side>=2 else 0.)
			part.pos = base.pos + (Basis(Vector3.UP,base.yaw).x+Basis(Vector3.UP,part.yaw).x)*Book.POSTS[1].x*sign_
		else:
			part.pos = request.get("point",Vector3.INF)
			part.yaw = deg_to_rad(float(request.get("turn",0))*15.)
		if not part.pos.is_finite() or p.distance_squared_to(part.pos)>20.25:
			return Lang.t("Cimiento fuera de alcance.","Out of reach.")
		var terrain := ground(part.pos,part.yaw,adjoining,fence)
		if terrain.has("error"):
			return terrain.error
		part.pos.y = terrain.y
		if absf(p.y-terrain.y) > 1.2:
			return Lang.t("Trabaja desde el terreno.","Stand on the ground.")
		part.mask = 3 if fence else _mask(part)
		var problem := _clear_plot(part,adjoining,actor)
		if not problem.is_empty():
			return problem
		for k in plan.cost:
			plan.cost[k] *= bits(part.mask)
	else:
		_socket(part,base)
		if op == "Crate":
			part.contents = []
		if op == "Frame":
			part.mask = _mask(part)
			plan.cost = {"V":bits(part.mask)+bits(part.mask>>4),"T":bits(part.mask),"C":8*bits(part.mask),"H":bits(part.mask>>4)}
		var support := _support(base,part)
		if not support.is_empty():
			return support
		var previous := find(base.id,op,part.level,part.side)
		if not previous.is_empty():
			plan.replace = previous.id
	plan.at = Book.anchor(part)
	if not within(actor,part):
		return Lang.t("Acércate al encaje por el lado libre.","Move closer to the unobstructed joint.")
	if op in Book.HINGED and not can_swing(part):
		return Lang.t("Deja libre el giro.","Leave room for the door to swing.")
	var obstruction := _clear_part(part)
	return plan_interior(plan) if obstruction.is_empty() else obstruction

func removal_error(part: Dictionary) -> String:
	var k: String = part.kind
	var id: String = part.base
	var level: int = part.level
	var side: int = part.side
	var danger := Lang.t("Desmonta primero lo que se apoya aquí.","Remove dependent parts first.")
	if k == "Bed" and bed_busy(part):
		return Lang.t("La cama está ocupada.","The bed is occupied.")
	if k == "Crate" and not part.contents.is_empty():
		return Lang.t("Vacía el arcón primero.","Empty the chest first.")
	if k == "Stakes":
		if alive(find(id,"Fence")) or has(id,"Screen"):
			return danger
		for other in site.bases.values():
			if other.kind == "Stakes" and other.serial > part.serial and part.pos.distance_squared_to(other.pos) < 8.2:
				return danger
	if (k in ["Gate","Fence"] or k in Book.EDGE) and has(id,"Screen",level,side):
		return danger
	if k == "Foot" or k == "Frame":
		# Construction order of the two frames need not match the footings.
		# A diagonally adjoining bay can also be relying on a shared corner.
		for base in site.bases.values():
			if base.kind!="Foot" or base.id==id:
				continue
			var other: Dictionary = base if k=="Foot" else find(base.id,k,level)
			if other.is_empty() or other.serial<=part.serial or part.pos.distance_squared_to(other.pos)>18.1:
				continue
			for i in 4:
				if part.mask & (1<<i):
					var point: Vector3 = Assembly.pose(part)*Book.CORNERS[i]
					for j in 4:
						if point.distance_squared_to(Assembly.pose(other)*Book.CORNERS[j])<.001:
							return danger
	if k in ["Foot","Floor","Deck","Loft","Frame","Flights","Ladder"]:
		for row in site.rows.values():
			if part.id == row.id or row.base != id or not alive(row):
				continue
			if k == "Foot" or (k == "Floor" and row.kind != "Foot") \
					or (k == "Frame" and row.level >= level and row.kind not in ["Foot","Floor","Threshold"]) \
					or (k in ["Deck","Loft"] and (row.level > level or (row.level == level and row.kind in ["Hatch","Ladder","Flights"]))) \
					or (k in ["Flights","Ladder"] and row.level > level):
				return danger
		if k in ["Floor","Loft","Deck","Flights","Ladder"]:
			var bounds := Assembly.pose(part)
			if contains_actor(bounds.translated_local(Vector3(0,1.6,2 if k=="Flights" else 0)),Vector3(3,4,4.3),_bodies()):
				return Lang.t("Despeja el suelo antes de quitarlo.","Clear the floor first.")
	if k == "Jamb" and has(id,"Leaf",level,side) or k == "Window" and has(id,"Shutter",level,side) \
			or k == "Roof" and has(id,"Veil",level) or k=="Brace" and (has(id,"Deck",level) or has(id,"Loft",level)):
		return danger
	return ""
