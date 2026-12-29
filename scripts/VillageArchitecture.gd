extends RefCounted
## The Blender aperture markers, not the visual bounds of a roof or a shutter,
## drive the colliders, hinges, ivy clearance and chimney outlets on both peers.
const Art = preload("res://scripts/Heritage.gd")
const LAYOUT = preload("res://assets/models/environment/heritage/caserio_layout.tres")
const FENCES := {"CercaHuerto": Vector2(-8, -9), "CercaCamino": Vector2(16, 32)}
const MOSS_MAX_HEIGHT := .85
const FITTINGS := {
	"Bed": ["post_apocalyptic_bed", 0],
	"Furniture": ["post_apocalyptic_furniture", -90],
	"Fridge": ["post_apocalyptic_fridge", -90],
	"Stove": ["old_rusty_kitchen_stove__dirty_damaged", -90],
	"SinkCabinet": ["clogged_old_sink_cabinet", -90],
	"Toilet": ["souce_toilet_dirty_2", 90],
	"Sink": ["source_bathroom_sink", 90],
}

class Lot:
	var door: Door
	var entry: Vector3
	var windows: Array[AABB] = []

static func fences(world, collision_only: bool) -> void:
	for part: String in FENCES:
		var start: Vector2 = FENCES[part]
		var body := Art.add_fittings(world, "monte", part)
		body.position = Vector3(start.x, world.FOREST_PLANE_Y, start.y)
		if not collision_only:
			Art.place(body, "monte", part, Vector3.ZERO, 155)
		# Both plans run along local Z. Cover the rail with small overlapping
		# blockers rather than closing the road with one enclosing circle.
		var rail := body.get_node("Tabla0") as CollisionShape3D
		var length := (rail.shape as BoxShape3D).size.z
		var steps := ceili(length)
		for i in steps + 1:
			var z := rail.position.z + length * (float(i) / steps - .5)
			world._register_wildlife_blocker(body.position + Vector3.BACK * z, .65)

static func plan(id: String) -> Array:
	return LAYOUT.get_meta("lots")["Casa%02d" % id.trim_prefix("house_").to_int()]

static func loot_obstacles(id: String) -> Array[Rect2]:
	var obstacles: Array[Rect2] = []
	for marker: Array in plan(id):
		if marker[0].begins_with("Fit_"):
			var size: Vector3 = marker[2]
			var lower: Vector3 = marker[1] - size * .5
			obstacles.append(Rect2(lower.x, lower.z, size.x, size.z))
	return obstacles

static func install(world, origin: Vector3, label: String, id: String, collision_only: bool) -> Lot:
	var number := "%02d" % id.trim_prefix("house_").to_int()
	var lot := Lot.new()
	var footprint := Rect2()
	var outlet := Vector3.ZERO
	for marker: Array in plan(id):
		var key: String = marker[0]
		var center: Vector3 = marker[1]
		var size: Vector3 = marker[2]
		var bottom := origin + center - Vector3.UP * size.y * .5
		if key.begins_with("Window"):
			lot.windows.append(AABB(center - size * .5, size))
			continue
		if key.begins_with("Fit_"):
			_fixture(world, key.trim_prefix("Fit_"), label, bottom, size, collision_only)
			continue
		if key == "Entry":
			lot.entry = bottom
			lot.door = Door.new()
			lot.door.name = label + " Door"
			lot.door.position = bottom - Vector3.RIGHT * size.x * .5
			world.add_child(lot.door)
			lot.door.setup("Puerta", size, Color.SADDLE_BROWN, -96, "", collision_only)
			lot.door.fit_glass(world,id+"_door",size)
			continue
		if key == "Chimney":
			outlet = bottom + Vector3.UP * size.y
		if key == "RoofCollision":
			var span := Vector2(size.x, size.z)
			footprint = Rect2(Vector2(bottom.x, bottom.z) - span * .5, span)
		world._create_invisible_collision_box(label + " " + key, bottom, size, 4 if key == "RoofCollision" else 1)
	world._house_chimneys.append({"bounds": footprint, "top": outlet})
	var trim: MeshInstance3D
	if not collision_only:
		Art.place(world, "caserio", "Casa" + number, origin, 0, label + " Shell")
		Art.place(world, "caserio", "Techo" + number, origin, 0, label + " Roof")
		trim = Art.place(world, "caserio", "Carpinteria" + number, origin, 100, label + " Joinery")
		Art.place(world, "caserio", "Interior" + number, origin, 65, label + " InteriorFinish")
		Art.place(world, "caserio", "Enseres" + number, origin, 46, label + " Dressing")
		# Leave both casings and the hanging curtain free on the two narrow piers.
		var sheet_width := 1.04 if number in ["05","10"] else 1.38
		world.refuge_map.hang(world, origin + Vector3(0, 1.7, -.5 * footprint.size.y + .23), 0, sheet_width)
	WindowGlass.install(world,world,id,"Carpinteria"+number,trim,origin)
	return lot

static func _fixture(world, key: String, label: String, bottom: Vector3, size: Vector3, server: bool) -> void:
	var center := bottom + Vector3.UP * size.y * .5
	var name := label + " " + key
	if key == "Bed":
		# The sleep clip places the player on the mattress. Never push a
		# sleeping player out of that pose with a full-height frame collider.
		if not server:
			var bed := BedInteractable.new()
			bed.name = name + "Interactable"
			bed.position = center
			bed.bed_position = bottom + Vector3.UP * .90
			var hit := CollisionShape3D.new()
			var box := BoxShape3D.new()
			box.size = size + Vector3.ONE * .12
			hit.shape = box
			bed.add_child(hit)
			world.add_child(bed)
	else:
		var body: StaticBody3D = world._create_invisible_collision_box(name + " Solid", bottom, size)
		body.add_to_group("prop_collision")
	# Small desk sets are packed directly in the room. Large shared models
	# keep their own scene resources and are fitted to the same survey boxes.
	if server or not FITTINGS.has(key):
		return
	var spec: Array = FITTINGS[key]
	var node: Node3D = load("res://assets/models/props/" + spec[0] + ".glb").instantiate()
	node.name = name
	node.rotation_degrees.y = spec[1]
	world._remove_collision_from_node(node)
	world.add_child(node)
	var bounds := NodeUtils.compute_node_world_aabb(node)
	var scale := size / bounds.size
	node.basis = node.basis.scaled(scale)
	node.position = center - bounds.get_center() * scale
	for part: GeometryInstance3D in node.find_children("*", "GeometryInstance3D", true, false):
		part.visibility_range_end = 65
		part.visibility_range_end_margin = 8
