extends StaticBody3D
## A hollow spur west of the farms. The existing dry valley floor continues
## through both mouths; only the rock is new collision geometry.
const Supplies = preload("res://scripts/CoastSupplies.gd")
const GameLang = preload("res://scripts/GameLang.gd")
const ORIGIN := Vector3(-172, .1, 956)
const OFFSET := Vector2(-108,-44)
const BOUNDS := Rect2(Vector2(ORIGIN.x, ORIGIN.z) + OFFSET, Vector2(140,170))
const DIR := "res://assets/models/environment/"
const COLLISION := DIR + "south_caves_collision.res"
const SURFACE := DIR + "south_caves.res"
const SAMPLES := 3
const MOUTHS := [Vector2(10,-35), Vector2(-8,35)]
const CHAMBERS := [
	Vector3(0,0,-6), Vector3(-12,0,6), Vector3(12,0,6), Vector3(0,0,18),
	Vector3(-88,0,10), Vector3(-44,0,106),
]
const RADII := [8.6, 7.2, 7.1, 7.7, 6.4, 7.4]
const DEEP_ROUTE := [
	Vector2(-12,6), Vector2(-26,4), Vector2(-38,10), Vector2(-54,6), Vector2(-70,12), Vector2(-88,10),
	Vector2(-82,24), Vector2(-72,28), Vector2(-66,42), Vector2(-58,52), Vector2(-64,70),
	Vector2(-50,84), Vector2(-44,106), Vector2(-32,92), Vector2(-30,78), Vector2(-38,60),
	Vector2(-32,46), Vector2(-22,40), Vector2(-18,30), Vector2(-8,26),
]
const SHALLOW_ROUTES := [
	[Vector2(10,-41), Vector2(10,-26), Vector2(4,-20), Vector2(4,-14), Vector2(0,-6)],
	[Vector2(0,-6), Vector2(-10,0), Vector2(-12,6), Vector2(-12,12), Vector2(-6,18), Vector2(0,18)],
	[Vector2(0,-6), Vector2(10,-2), Vector2(12,6), Vector2(12,10), Vector2(6,16), Vector2(0,18)],
	[Vector2(0,18), Vector2(-8,26), Vector2(-8,41)],
]
const PASSAGES := SHALLOW_ROUTES + [DEEP_ROUTE]
const PUMP := Vector3(15.6,0,3.8)
const PUMP_ID := "cave_pump_spring"
const PUMP_STAND := ORIGIN + PUMP + Vector3(0,0,1.8)
# Keep the four-metre heat rings off both through routes to the spring.
const CAMPS := {
	"cave_cache_north": {
		"rest": Vector3(-4,0,-8), "chest": Vector3(-5.7,0,-8),
		"beds": [Vector3(-4.6,0,-10), Vector3(-4.6,0,-6)],
		"pit": Vector3(-.45,0,-12.65), "fire_id": "cave_fire_north",
	},
	"cave_cache_south": {
		"rest": Vector3(3.6,0,20.25), "chest": Vector3(5.2,0,20.25),
		"beds": [Vector3(4.35,0,18.55), Vector3(4.1,0,22)],
		"pit": Vector3(.1,0,23.75), "fire_id": "cave_fire_south",
	},
}
# Imported frame, mattress top and headboard, in the same units on both peers.
const COT_SCALE := Vector3(1.64, 1.55, 1.77)
const COT_SIZE := Vector3(2.07, .45, .87) * COT_SCALE
const HEADBOARD := .80 * COT_SCALE.y
const STORE_REACH := 3.5
const STORE_CAPACITY := 18
# Stop in the aisle. The normal 1.8 m tolerance can put a sleeper back
# inside the four-metre heating radius after they light the fire.
const REST_REACH := .55

class Cot extends BedInteractable:
	func get_interaction_text(_player = null) -> String:
		return GameLang.t("Pulsa F para dormir en la cama", "Press F to sleep in the cot")

	func interact(player: Node) -> void:
		if not player is PlayerController or player.is_dead or player.is_sleeping or player._interact_busy:
			return
		var world := get_parent().get_parent()
		var serial: int = player._mark_action_started()
		player._interact_busy = true
		var allowed: bool = await world.confirm_cave_use(str(name), player)
		if not is_instance_valid(player) or serial != player._action_serial:
			return
		player._interact_busy = false
		if not allowed:
			player.notice.emit(GameLang.t("La cama esta ocupada o fuera de alcance.", "The cot is occupied or out of reach."))
			return
		player.start_sleep(bed_position, true)
		if player.is_sleeping:
			player.notice.emit(GameLang.t("Durmiendo en la cama... pulsa D para despertar.", "Sleeping in the cot... press D to wake up."))

# Shared shelter records, not player-built lean-tos. A resident's position
# is on the aisle between the cots, not in the collision of the chest.
var homes := {}
var beds: Array[BedInteractable] = []
var _cot_holds := {}

static var _plan: Image

# Baked from the same rock samples as the physics mesh: clearance at body
# height, underside of the vault, distance into the spur and upper surface.
static func section(xz: Vector2) -> Color:
	if not BOUNDS.has_point(xz):
		return Color(100, 0, -100, 0)
	if _plan == null:
		_plan = load(COLLISION).get_meta("section")
	var pixel := Vector2i(((xz - BOUNDS.position) * SAMPLES).round())
	return _plan.get_pixelv(pixel)

static func clearing(pos: Vector3, margin: float = 0.0) -> bool:
	var p := Vector2(pos.x, pos.z)
	if not BOUNDS.has_point(p):
		return false
	var local := p - Vector2(ORIGIN.x, ORIGIN.z)
	for lip: Vector2 in MOUTHS:
		if absf(local.y - lip.y) < 10 and absf(local.x - lip.x) < 3.6:
			return true
	return section(p).b >= -margin

# A separate forest pass keeps the valley seed and the original tree IDs.
# Use real batched trees so felling, flight collision and regrowth still agree.
static func plant_fringe(world, batches: Array, trunks: Array, data_only: bool) -> void:
	if batches.is_empty():
		return
	var rng := RandomNumberGenerator.new()
	rng.seed = GameConst.WORLD_SEED ^ 71490
	# Start at the exposed shoulders, then fill the longer foothills.
	var shoulders := [Vector2(14.3,-40.1), Vector2(5.8,-42.2), Vector2(-3.8,42.65), Vector2(-14.5,47)]
	for i in range(-shoulders.size(), 1600):
		var xz: Vector2 = shoulders[i] if i < 0 else Vector2(rng.randf_range(-105,31), rng.randf_range(-44,122))
		var p := ORIGIN + Vector3(xz.x, 0, xz.y)
		var cut := section(Vector2(p.x, p.z))
		if cut.b < -11 or cut.r < 1.2 or clearing(p, 1.6) or world._alpine_forest.crowded(world, p, 3.1):
			continue
		if not world._can_place_ground_vegetation(p, 2) or world._is_near_road(p, 3) or world.get_river_depth_at(p) > 0:
			continue
		p.y = world._get_ground_height(p)
		var variant: int = world._pick_forest_tree_variant(rng)
		var entry: Dictionary = world._forest_tree_meshes[variant]
		var scale := rng.randf_range(8.0, 17.5) / float(entry.height)
		var basis := Basis.from_euler(Vector3(deg_to_rad(entry.get("up_fix_deg", -90.0)), 0, rng.randf()*TAU))
		world._append_forest_tree(batches, trunks, variant, Transform3D(basis.scaled(Vector3.ONE * scale), p), data_only)

static func inside(pos: Vector3) -> bool:
	var p := Vector2(pos.x, pos.z)
	if not BOUNDS.has_point(p) or pos.y < ORIGIN.y - .3:
		return false
	var cut := section(p)
	return cut.g > 0.0 and pos.y < ORIGIN.y + cut.g

# The sleeping clip spans 2.90 x 1.13 m at this yaw. Its root is off the
# centreline, on opposite sides of the mattress in the two mirrored camps.
static func cot_position(centre: Vector3) -> Vector3:
	return ORIGIN + centre + Vector3(0, COT_SIZE.y + .07, signf(centre.x) * .49)

static func cot_yaw(pos: Vector3) -> float:
	return (PI if pos.x < ORIGIN.x else 0.0) - deg_to_rad(12)

static func on_cot(pos: Vector3) -> bool:
	if not BOUNDS.has_point(Vector2(pos.x, pos.z)):
		return false
	for camp: Dictionary in CAMPS.values():
		for bed: Vector3 in camp.beds:
			if pos.distance_squared_to(cot_position(bed)) < .01:
				return true
	return false

static func blocked(pos: Vector3, margin: float, from := Vector2.INF) -> bool:
	var p := Vector2(pos.x, pos.z)
	if not BOUNDS.has_point(p):
		return false
	var distance := section(p).r
	return distance < maxf(.1, margin) and (not from.is_finite() or distance < section(from).r)

static func wildlife_blocked(pos: Vector3, margin: float) -> bool:
	var p := Vector2(pos.x, pos.z)
	if not BOUNDS.has_point(p):
		return false
	var cut := section(p)
	return cut.g > 0 or cut.r < maxf(.1, margin)

func setup(world, server: bool) -> void:
	name = "SouthCaves"
	position = ORIGIN
	collision_mask = 0
	add_to_group("prop_collision")
	var collision := CollisionShape3D.new()
	collision.shape = load(COLLISION)
	add_child(collision)
	world.add_child(self)
	for id: String in CAMPS:
		_camp(world, id, CAMPS[id])
	Supplies.hand_pump(world, server, "spring", ORIGIN + PUMP, "cave_pump_")
	if not server:
		var surface := load(SURFACE)
		var material := stone_material(world,Vector2(PUMP.x,PUMP.z))
		for tile: ArrayMesh in surface.get_meta("tiles"):
			var stone := MeshInstance3D.new()
			stone.mesh = tile
			stone.material_override = material
			stone.lod_bias = .26
			stone.visibility_range_end = 740
			stone.visibility_range_end_margin = 35
			add_child(stone)
		for slope: ArrayMesh in surface.get_meta("slopes"):
			var ridge := MeshInstance3D.new()
			ridge.mesh = slope
			ridge.material_override = MaterialFactory.make_mountain_terrain_material()
			add_child(ridge)
		load("res://scripts/SouthCaveDetails.gd").new().build(self, world)

func _camp(world, id: String, camp: Dictionary) -> void:
	var north: bool = camp.rest.x < 0
	var title := GameLang.t("Cofre de la cueva norte", "North cave chest") if north else GameLang.t("Cofre de la cueva sur", "South cave chest")
	var action = world._create_world_action(id, "cave_cache", title, ORIGIN + camp.chest + Vector3.UP * .4,
		Vector3(.98, .92, 1.43), Color.TRANSPARENT, true, false)
	var contents := [Item.create("Lata de guiso", "food", .5, 2, 35).to_dict(),
		Item.create("Botella de agua llena", "water", .5, 1, 45).to_dict(),
		Item.create("Cuchillo", "weapon", .35).to_dict(),
		Item.create("Cerillas", "tool_matches", .1).to_dict(), Item.create("Venda", "medical", .12, 1, 24).to_dict()]
	action.set_meta("contents", contents)
	homes[id] = {"id":id, "pos":ORIGIN + camp.rest, "contents":contents}
	_box(world, camp.chest, Vector3(.75,.64,1.25))
	for p: Vector3 in camp.beds:
		var bed := Cot.new()
		bed.name = "CaveBed%d" % beds.size()
		bed.position = p + Vector3.UP * HEADBOARD * .5
		bed.bed_position = cot_position(p)
		var col := CollisionShape3D.new()
		var box := BoxShape3D.new()
		box.size = Vector3(COT_SIZE.x, HEADBOARD, COT_SIZE.z) + Vector3(.16, .1, .16)
		col.shape = box
		bed.add_child(col)
		add_child(bed)
		beds.append(bed)
		_box(world, p, COT_SIZE)
		# Cover the ends without expanding the centre blocker into the aisle.
		for side in [-1, 1]:
			world._register_wildlife_blocker(ORIGIN + p + Vector3.RIGHT * side * (COT_SIZE.x - COT_SIZE.z) * .5, COT_SIZE.z * .5)
	if not world.is_action_depleted(camp.fire_id):
		world._net_campfire_built(camp.fire_id, ORIGIN + camp.pit)

func _box(world, p: Vector3, size: Vector3) -> void:
	var col := CollisionShape3D.new()
	col.position = p + Vector3.UP * size.y * .5
	var box := BoxShape3D.new()
	box.size = size
	col.shape = box
	add_child(col)
	world._register_wildlife_blocker(ORIGIN + p, .77)

static func prepared_fire(id: String) -> bool:
	return id == CAMPS.cave_cache_north.fire_id or id == CAMPS.cave_cache_south.fire_id

static func fixed_action(id: String) -> bool:
	return CAMPS.has(id) or id == PUMP_ID or prepared_fire(id)

func fire_site(pos: Vector3) -> Vector3:
	var p := Vector2(pos.x, pos.z)
	if not BOUNDS.has_point(p):
		return pos
	var cut := section(p)
	var local := pos - ORIGIN
	if cut.a > 0 and local.y >= cut.a - .2:
		return pos
	if cut.r < .65 or (cut.g > 0 and absf(local.y) > .15) or local.distance_to(PUMP) < 1.4:
		return Vector3.INF
	for camp: Dictionary in CAMPS.values():
		if local.distance_to(camp.chest) < 1.4:
			return Vector3.INF
		for bed: Vector3 in camp.beds:
			if ((local - bed).abs() - COT_SIZE * .5).max(Vector3.ZERO).length() < .9:
				return Vector3.INF
		# The ring is permanent, the load of firewood is not.
		if local.distance_to(camp.pit) < 1.25:
			pos = ORIGIN + camp.pit
	var world := get_parent()
	for fire: Dictionary in world._built_campfires:
		if pos.distance_to(world._entry_position(fire)) < 1.25:
			return Vector3.INF
	return pos

static func reaches(actor: Node3D, target: Vector3, reach: float) -> bool:
	if not is_instance_valid(actor) or not actor.is_inside_tree() or not target.is_finite() \
			or (actor is PlayerController and (actor.is_sleeping or actor.is_dead)) \
			or actor.get_meta("reconnecting", false) or actor.get_meta("disconnected", false) \
			or actor.get_meta("proxy_dead", false) or not actor.get_meta("client_live", true):
		return false
	var start := actor.global_position
	if not inside(start) or start.distance_squared_to(target) > reach * reach:
		return false
	# Sample the baked clearance, not the furniture's interaction colliders.
	# Two nearby points can be on opposite sides of a bend in the rock.
	var steps := maxi(1, ceili(start.distance_to(target) * SAMPLES))
	for i in range(1, steps + 1):
		if blocked(start.lerp(target, float(i) / steps), .1):
			return false
	return true

func _cot_free(pos: Vector3, actor: Node3D) -> bool:
	# Cover the round trip between permission and the first sleeping pose.
	if Time.get_ticks_msec() < int(_cot_holds.get(pos, 0)):
		return false
	var world := get_parent()
	var bodies: Array = world.server_proxies.values() + world.proxy_by_client_id.values()
	bodies.append(world.player)
	for body in bodies:
		if is_instance_valid(body) and body != actor and body.global_position.distance_squared_to(pos) < .64:
			return false
	# After a dedicated restart, land sleepers may not have a proxy yet.
	for cid in world._server_saved_players:
		var saved: Dictionary = world._server_saved_players[cid]
		if saved.get("sleeping", false) and not saved.get("dead", false) and world._entry_position(saved).distance_squared_to(pos) < .01:
			# The host has a live player, not a proxy carrying client_id.
			if is_instance_valid(world.player) and world.net != null and world.net.is_host \
					and not world.net.is_dedicated_server and world.net.client_id == cid:
				continue
			if not bodies.any(func(body): return is_instance_valid(body) and body.get_meta("client_id", "") == cid):
				return false
	return true

func free_cot(id: String, actor: Node3D) -> Vector3:
	if not homes.has(id) or not reaches(actor, homes[id].pos, 1.0):
		return Vector3.INF
	for bed in beds:
		if bed.bed_position.distance_squared_to(homes[id].pos) < 9 and _cot_free(bed.bed_position, actor):
			return bed.bed_position
	return Vector3.INF

func allow_use(fixture: String, actor: Node3D, facing := Vector3.INF, reserve := false) -> bool:
	if fixture == PUMP_ID:
		var pump: WorldAction = get_parent().world_actions_by_id.get(PUMP_ID)
		return is_instance_valid(pump) and reaches(actor, pump.global_position, 3.5) \
			and pump.water_interaction_error(actor, facing).is_empty()
	for bed in beds:
		if fixture != str(bed.name):
			continue
		if not reaches(actor, bed.bed_position, 3.5) or not _cot_free(bed.bed_position, actor):
			return false
		if reserve:
			_cot_holds[bed.bed_position] = Time.get_ticks_msec() + 2000
		return true
	return false

static func vent(pos: Vector3) -> Vector3:
	# A fissure above the nearest chamber vents smoke, not light or heat.
	var outlet: Vector3 = CHAMBERS[0]
	for centre: Vector3 in CHAMBERS:
		if centre.distance_squared_to(pos - ORIGIN) < outlet.distance_squared_to(pos - ORIGIN):
			outlet = centre
	outlet += ORIGIN + Vector3(.8,0,-1.2)
	outlet.y += section(Vector2(outlet.x,outlet.z)).a + .4
	return outlet

# A character from a pre-cave save might have camped where a wall is now.
# Never relocate someone already in a gallery, flying, or on top of the spur.
static func restored_position(pos: Vector3) -> Vector3:
	if pos.y > ORIGIN.y + 1.8 or not blocked(pos, .16):
		return pos
	var best := Vector3.INF
	for line: Array in PASSAGES:
		for i in range(1, line.size()):
			var local := pos - ORIGIN
			var q := Geometry2D.get_closest_point_to_segment(Vector2(local.x, local.z), line[i-1], line[i])
			var candidate := ORIGIN + Vector3(q.x,.04,q.y)
			if pos.distance_squared_to(candidate) < pos.distance_squared_to(best):
				best = candidate
	return best

# Both mainland pathfinders sample even metre centres. Feed just these cells
# to build(), not hundreds of rock samples to every runtime avoidance query.
func nav_blockers(wildlife := false) -> Array:
	var result := []
	for x in range(int(BOUNDS.position.x), int(BOUNDS.end.x), 2):
		for z in range(int(BOUNDS.position.y), int(BOUNDS.end.y), 2):
			var cut := section(Vector2(x,z))
			if cut.r < 1.15 or (wildlife and cut.g > 0):
				result.append({"pos": Vector3(x,0,z), "radius": 1.0})
	return result

func clip_camera(feet: Vector3, target: Vector3) -> Vector3:
	if not BOUNDS.has_point(Vector2(feet.x,feet.z)):
		return target
	# Trace from the eyes, not from a point 2.8 m up that may already be
	# inside the overhang. This also covers a jump or a sudden turn at a lip.
	var eye := feet + Vector3.UP * 1.55
	var ray := PhysicsRayQueryParameters3D.create(eye, target, 1)
	var hit := get_world_3d().direct_space_state.intersect_ray(ray)
	if hit.is_empty() or hit.collider != self:
		return target
	var result := eye.move_toward(hit.position, maxf(0, eye.distance_to(hit.position) - .24))
	# A slanted face can leave the near plane looking out through the lip
	# even when the centre ray is still clear at eye height.
	if inside(feet):
		while result != eye and blocked(result, .15):
			result = result.move_toward(eye, .2)
	return result

static func stone_material(world, spring: Vector2) -> ShaderMaterial:
	var mountain := MaterialFactory.make_mountain_terrain_material(true)
	var stone := ShaderMaterial.new()
	stone.shader = load("res://shaders/south_caves.gdshader")
	stone.set_shader_parameter("spring",spring)
	stone.set_shader_parameter("moss_albedo", load(world.TEX_BASE_MOSS))
	for key in ["rock_albedo", "rock_height", "soil_albedo", "granite_albedo", "variation", "leaf_albedo"]:
		stone.set_shader_parameter(key, mountain.get_shader_parameter(key))
	return stone
