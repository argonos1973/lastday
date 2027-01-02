extends RefCounted
## Only the permanent lots belong to a district. Never infer ownership from
## the name of a collider, the current streaming radius or the number of bays.
const DISTRICTS := {
	"pueblo": ["house_1","house_2","house_3","house_4","house_5","house_6","house_7","house_8",
		"house_9","house_10","barn","barn_Remote"],
	"valle": ["house_11","house_12","barn_Valley0","barn_Valley1"],
	"ciudad": ["city_01","city_02","city_03","city_04","city_05","city_06","city_07","city_08",
		"city_09","city_10","city_11","city_12","city_13","city_14","city_15","city_16","city_17",
		"clock_tower","litoral_07","city_watch"],
	"tejeras": ["tejeras_botica","tejeras_ermita","tejeras_horno","tejeras_olmo","tejeras_venta"],
	"lince": ["LinceControl","LinceSupply0","LinceSupply1","lince_bay_-36","lince_bay_0","lince_bay_36",
		"lince_motor","lince_guard_0","lince_guard_1","lince_store_0","lince_store_1"],
	"costa": ["CoastTower_cay_base_0","CoastTower_cay_base_1","CoastTower_salt_camp_0",
		"CoastTower_salt_camp_1","coast_depot"],
	"islas": ["faro","NorthIslandHouse","IslandLodge_brezo","IslandLodge_alisos","IslandLodge_vigia",
		"IslandLodge_junco","IslandLodge_arco","IslandLodge_horizonte"],
	"norte": ["HikingHut","summit_watch","summit_comms","NorthRefuge","ForestLodge1",
		"ForestLodge2","ForestLodge3","Observatory"],
	"oeste": ["west_Hall","west_Power","west_Mill","west_Landing"],
	"ferrera": ["FerreraMill1","FerreraMill2","FerreraMill3","FerreraMill4","FerreraMill5","FerreraMill6",
		"ferrera_0","ferrera_1","ferrera_2","ferrera_3","ferrera_4","ferrera_5"],
	"vega": ["VegaTerminal","VegaControl","VegaSupply0","VegaSupply1","Hangar1","Hangar2","Hangar3",
		"Hangar4","Hangar5","FlightCrew"],
	"llanos": ["Roadhouse_puerto","Roadhouse_ventorro","Roadhouse_llanos","Roadhouse_junquera",
		"Roadhouse_canal","Roadhouse_sauceda","Roadhouse_salinas","Roadhouse_encinar"],
}
const HOUR := 3600.
const QUIET := 600.
const CLEARANCE := 150.
const ROUND_DAMAGE := 42.
const GLASS := ":glass"
const SECTIONS := ["_breach","_upper","_roof","_partition","_divider"]
const HEAVY := ["summit_watch","summit_comms","faro","Observatory","tejeras_ermita","tejeras_horno","tejeras_venta"]
enum Status { INTACT, DAMAGED, PARTIAL, FALLEN, REBUILDING }
var districts := {}
var supports := {}
var repairs := {}
var stages := {}
var combat := {}

func _init() -> void:
	for area: String in DISTRICTS:
		for id: String in DISTRICTS[area]:
			districts[id] = area

func owner(id: String) -> String:
	id = id.trim_suffix(GLASS)
	if id in ["RadioRoom","Relay"]:
		return "summit_comms"
	if districts.has(id):
		return id
	if id.ends_with("_door"):
		id = id.trim_suffix("_door")
	else:
		for suffix in SECTIONS:
			if id.ends_with(suffix):
				id = id.trim_suffix(suffix)
				break
	return id if districts.has(id) else ""

func large(id: String) -> bool:
	return districts.get(id,"") in ["ciudad","lince","costa","oeste","ferrera","vega"] or id in HEAVY

func room_for(id: String, fallen: Dictionary) -> bool:
	if not districts.has(id):
		return true
	var lots: Array = DISTRICTS[districts[id]]
	var count := 0
	for lot in lots:
		if fallen.has(lot):
			count += 1
	return (count+1)*4 <= lots.size()

## A column and both storeys above it share one load path. Pick the nearest
## exterior in lot space, not the incoming direction (or the shooter's side).
static func support(lot, point: Vector3) -> int:
	var p: Vector3 = (lot.to_local(point)-lot.bounds.get_center()) / lot.bounds.size
	if absf(p.x) > absf(p.z):
		return 0 if p.x < 0 else 1
	return 2 if p.z < 0 else 3

func required(id: String) -> int:
	return 3 if large(id) else 2

func _capacity(id: String, strength: float) -> float:
	return ceilf(strength/(required(id)*ROUND_DAMAGE))*ROUND_DAMAGE

func load_paths(id: String, strength: float, previous: float, saved = null) -> Array:
	var n := required(id)
	var paths := [0.,0.,0.,0.]
	if saved is Array and saved.size()==4 and saved.all(func(v): return (v is int or v is float) and is_finite(v)):
		for i in 4:
			paths[i] = clampf(saved[i],0.,_capacity(id,strength))
	else:
		# Legacy worlds stored one number. Keep it as distributed stress,
		# never assign old hits to a particular surviving column by guesswork.
		for i in n:
			paths[i] = clampf(previous/n,0.,strength/n)
	supports[id] = paths
	return paths

func weaken(id: String, lot, strength: float, amount: float, point: Vector3) -> bool:
	var paths: Array = supports[id] if supports.has(id) else load_paths(id,strength,0.)
	var n := required(id)
	var limit := _capacity(id,strength)
	if point.is_finite():
		var index := support(lot,point)
		paths[index] = minf(limit,paths[index]+amount)
	else:
		# Whole-structure loads have no impact point. Weapon and wreck hits
		# always have one and must never spill into another support.
		for i in n:
			paths[i] = minf(limit,paths[i]+amount/n)
	# Eight rounds on a three-pier building can be distributed 3+3+2.
	# Do not round every pier up and silently raise the building's rating.
	var minimum := floorf(strength/(n*ROUND_DAMAGE))*ROUND_DAMAGE
	var total := 0.
	var weakened := 0
	for value: float in paths:
		total += value
		if value >= minimum:
			weakened += 1
	return weakened>=n and total>=strength

func duration(id: String, fallen: Dictionary) -> float:
	if id.ends_with(GLASS):
		return HOUR
	if not fallen.has(id):
		return 2.*HOUR
	if districts.has(id):
		return (24. if large(id) else 12.)*HOUR
	return (6. if id.ends_with("_upper") or id.ends_with("_roof") or id.ends_with("_divider") else 4.)*HOUR

func begin(id: String, now: float) -> void:
	if not owner(id).is_empty():
		repairs[id] = now

func forget(id: String) -> void:
	repairs.erase(id)
	supports.erase(id)
	stages.erase(id)

func fighting(sites: Dictionary, point: Vector3, now: float) -> void:
	if repairs.is_empty() or not point.is_finite():
		return
	for id: String in repairs:
		var key := owner(id)
		if sites.has(key) and near(sites[key].root,point):
			combat[key] = now

static func near(lot, pos: Vector3) -> bool:
	var p: Vector3 = lot.to_local(pos)
	var d := p - p.clamp(lot.bounds.position,lot.bounds.end)
	return d.x*d.x + d.z*d.z <= CLEARANCE*CLEARANCE

static func _alive(actor: Node3D) -> bool:
	return not actor.get("is_dead") and not actor.get_meta("proxy_dead",false) and actor.get_meta("proxy_health",100.)>0.

func safe(world, lot, now: float) -> bool:
	if now-float(combat.get(str(lot.name),0.)) < QUIET:
		return false
	if is_instance_valid(world.player) and _alive(world.player) and near(lot,world.player.global_position):
		return false
	var known := {}
	var room: AABB = lot.bounds.grow(1.)
	# Count a climber on the trusses as an occupant even at a low hut.
	room.end.y = maxf(room.end.y,11.)
	for group in [world.server_proxies,world.proxy_by_client_id,world.remote_players]:
		for actor in group.values():
			if not is_instance_valid(actor) or not actor.is_inside_tree():
				continue
			known[actor.get_meta("client_id","")] = true
			if not _alive(actor):
				continue
			var offline: bool = actor.get_meta("disconnected",false) or is_same(group,world.proxy_by_client_id)
			if not offline and not actor.get_meta("is_ai_bot",false) and near(lot,actor.global_position):
				return false
			if room.has_point(lot.to_local(actor.global_position)) or (offline and
					room.has_point(lot.to_local(actor.get_meta("saved_pos",actor.global_position)))):
				return false
	# A parked player may have no live node yet after a dedicated restart.
	for cid in world._server_saved_players:
		var entry: Dictionary = world._server_saved_players[cid]
		if known.has(cid) or entry.get("dead",false) or float(entry.get("health",100.))<=0:
			continue
		var point: Vector3 = world._entry_position(entry)
		if point.is_finite() and room.has_point(lot.to_local(point)):
			return false
	for fleet in [world.ground_vehicles,world.helicopters,world.east_boats]:
		for vehicle in fleet.values():
			if is_instance_valid(vehicle) and _overlap(lot,room,vehicle):
				return false
	if is_instance_valid(world.lake_rowboat) and _overlap(lot,room,world.lake_rowboat):
		return false
	for group in [world._built_campfires,world._built_shelters,world._planted_crops]:
		for entry in group:
			var p: Vector3 = world._entry_position(entry)
			if p.is_finite() and room.grow(1.).has_point(lot.to_local(p)):
				return false
	if is_instance_valid(world.construction):
		for part in world.construction.rows.values():
			if (part.base.is_empty() or part.base==part.id) and room.grow(1.5).has_point(lot.to_local(part.pos)):
				return false
	return true

static func _overlap(lot, room: AABB, vehicle: Node3D) -> bool:
	var at: Vector3 = lot.to_local(vehicle.global_position)
	if room.has_point(at):
		return true
	if not room.grow(45.).has_point(at):
		return false
	# A wing, mast or bumper can reach inside with the pivot outside.
	var inverse: Transform3D = lot.global_transform.affine_inverse()
	for part in vehicle.get_children():
		if not part is CollisionShape3D or part.disabled:
			continue
		var shape: Shape3D = part.shape
		var size: Vector3
		if shape is BoxShape3D:
			size = shape.size
		elif shape is CylinderShape3D or shape is CapsuleShape3D:
			size = Vector3(shape.radius*2,shape.height,shape.radius*2)
		else:
			continue
		if room.intersects(inverse*part.global_transform*AABB(-size*.5,size)):
			return true
	return false
