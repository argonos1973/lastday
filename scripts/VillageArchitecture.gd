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
	var wall: Array[CollisionShape3D] = []
	var panels := {}
	var roof: CollisionShape3D
	var tiles: MeshInstance3D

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

## Paint the real floor rather than laying flat patches over the terrain.
## One quarter-metre survey per neighbourhood, independent of the loot RNG.
static func dress_ground(material: ShaderMaterial, homes: Array) -> void:
	const STEP := .25
	var district := Rect2()
	var lots: Array[Rect2] = []
	for house: Dictionary in homes:
		var half := Vector2(house.w,house.d)*.5
		var rect := Rect2(Vector2(house.pos.x,house.pos.z)-half,half*2)
		lots.append(rect)
		district = district.merge(rect) if district.has_area() else rect
	district = district.grow(8)
	var size := Vector2i((district.size/STEP).ceil())
	var image := Image.create_empty(size.x,size.y,false,Image.FORMAT_RGBA8)
	for lot in lots:
		var low := Vector2i(((lot.position-district.position-Vector2(4,4))/STEP).floor())
		var high := Vector2i(((lot.end-district.position+Vector2(4,7))/STEP).ceil())
		var half := lot.size*.5
		for z in range(low.y,high.y):
			for x in range(low.x,high.x):
				var p := district.position+(Vector2(x,z)+Vector2(.5,.5))*STEP-lot.get_center()
				var edge := (p.abs()-half).max(Vector2.ZERO).length()
				var porch := maxf(p.y-half.y,0)
				var track := absf(p.x+sin(lot.position.x)*porch*.23)
				var tread := (1.-smoothstep(.44,1.64,track))*(1.-smoothstep(1.1,6.8,porch))
				if p.y < half.y-.3:
					tread = 0.
				var old := image.get_pixel(x,z)
				image.set_pixel(x,z,Color(maxf(old.r,1.-smoothstep(.25,3.8,edge)),
					maxf(old.g,tread),maxf(old.b,1.-smoothstep(.10,.94,edge)),1))
	material.set_shader_parameter("yard_mask",ImageTexture.create_from_image(image))
	material.set_shader_parameter("yard_rect",Vector4(district.position.x,district.position.y,size.x*STEP,size.y*STEP))

static func loot_obstacles(id: String) -> Array[Rect2]:
	var obstacles: Array[Rect2] = []
	for marker: Array in plan(id):
		if marker[0].begins_with("Fit_"):
			var size: Vector3 = marker[2]
			var lower: Vector3 = marker[1] - size * .5
			obstacles.append(Rect2(lower.x, lower.z, size.x, size.z))
	return obstacles

## A small contact map under the actual bed, cabinets and appliances. The
## board grain and relief stay on the original floor UVs in the Blender kit.
static func _finish_floor(shell: MeshInstance3D, id: String, span: Vector2) -> void:
	for i in shell.mesh.get_surface_count():
		var wood := shell.get_active_material(i) as StandardMaterial3D
		if not wood or not wood.resource_name.begins_with("old_wooden_floor_"):
			continue
		const DENSITY := 8.
		var size := Vector2i((span * DENSITY).ceil())
		var contact := Image.create_empty(size.x, size.y, false, Image.FORMAT_R8)
		for rect in loot_obstacles(id):
			var mid := rect.get_center() + span * .5
			var start := Vector2i(((rect.position + span * .5 - Vector2.ONE) * DENSITY).floor()).max(Vector2i.ZERO)
			var end := Vector2i(((rect.end + span * .5 + Vector2.ONE) * DENSITY).ceil()).min(size)
			for y in range(start.y, end.y):
				for x in range(start.x, end.x):
					var p := (Vector2(x, y) + Vector2(.5, .5)) * span / Vector2(size)
					var gap := ((p - mid).abs() - rect.size * .5).max(Vector2.ZERO).length()
					var shade := .84 - smoothstep(0., .86, gap) * .84
					if shade > contact.get_pixel(x,y).r:
						contact.set_pixel(x,y,Color(shade,0,0))
		var mat := ShaderMaterial.new()
		mat.shader = load("res://shaders/village_floor.gdshader")
		mat.set_shader_parameter("boards", wood.albedo_texture)
		mat.set_shader_parameter("grain", wood.normal_texture)
		mat.set_shader_parameter("room", span)
		mat.set_shader_parameter("contact", ImageTexture.create_from_image(contact))
		shell.set_surface_override_material(i, mat)
		break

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
		var body: StaticBody3D = world._create_invisible_collision_box(label + " " + key, bottom, size, 4 if key == "RoofCollision" else 1)
		if key in ["Left S0", "Left S1"]:
			lot.wall.append(body.get_child(0))
		elif key == "RoofCollision":
			lot.roof = body.get_child(0)
	world._house_chimneys.append({"bounds": footprint, "top": outlet})
	var trim: MeshInstance3D
	if not collision_only:
		var shell := Art.place(world, "caserio", "Casa" + number, origin, 0, label + " Shell")
		_finish_floor(shell, id, footprint.size)
		lot.panels["Casa" + number] = shell
		lot.tiles = Art.place(world, "caserio", "Techo" + number, origin, 0, label + " Roof")
		trim = Art.place(world, "caserio", "Carpinteria" + number, origin, 100, label + " Joinery")
		lot.panels["Interior" + number] = Art.place(world, "caserio", "Interior" + number, origin, 65, label + " InteriorFinish")
		lot.panels["Enseres" + number] = Art.place(world, "caserio", "Enseres" + number, origin, 46, label + " Dressing")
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
