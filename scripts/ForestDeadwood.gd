extends RefCounted
## Thin fallen deadwood, kept low enough to be floor dressing, not a new obstacle.
const Art = preload("res://scripts/Heritage.gd")
const BRANCHES := ["RamaSeca", "Sarmiento", "RamaRota"]

static func mesh() -> Mesh:
	return Art.mesh("monte", "Horquilla")

## The axe drops are spaced across X. Keep the individual logs in their
## lanes on all clients, including when recreated from a saved drop.
static func lay_log(world: Node3D, log_node: Node3D, id: String) -> void:
	var angle := deg_to_rad(float(hash(id) % 25) - 12.0)
	var half := Vector3.BACK.rotated(Vector3.UP, angle) * log_node.scale.z * .5
	var a: float = world._cover_surface_y(log_node.position - half, world._placement_ground_y(log_node.position - half))
	var b: float = world._cover_surface_y(log_node.position + half, world._placement_ground_y(log_node.position + half))
	log_node.position.y = world._cover_surface_y(log_node.position, log_node.position.y)
	log_node.rotation = Vector3(atan2(a - b, half.length() * 2.0), angle, 0)

## The cut is the only solid remnant. The authority already places the
## collectable logs; do not leave uncollectable copies beside them.
static func cut(world: Node3D, pos: Vector3, height: float, alpine: float) -> Array[Node]:
	var rng := RandomNumberGenerator.new()
	rng.seed = hash(Vector2(pos.x, pos.z)) ^ 0xDEA02
	var radius: float = world._alpine_forest.trunk_radius(alpine) if alpine > 0 else .32
	var skirt := radius * 1.15 if alpine > 0 else 0.0
	var stump := StaticBody3D.new()
	stump.name = "CutTreeStump"
	stump.position = pos
	stump.add_to_group("cut_tree_remains")
	stump.add_to_group("prop_collision")
	stump.set_meta("tree_stump", true)
	world.add_child(stump)
	var trunk := Art.place(stump, "monte", "Tocon", Vector3.ZERO, 85)
	trunk.scale = Vector3(radius, height, radius)
	trunk.rotation.y = rng.randf_range(0, TAU)
	var hit := CollisionShape3D.new()
	var shape := CylinderShape3D.new()
	shape.radius = radius
	shape.height = height + skirt
	hit.shape = shape
	hit.position.y = (height - skirt) * .5
	stump.add_child(hit)

	# Use the surveyed slope even when restoring before physics is ready.
	var normal: Vector3 = world._alpine_forest.ground_normals.get(pos, Vector3.UP)
	if alpine <= 0:
		var dx: float = world._get_ground_height(pos + Vector3.LEFT * .5) - world._get_ground_height(pos + Vector3.RIGHT * .5)
		var dz: float = world._get_ground_height(pos + Vector3.FORWARD * .5) - world._get_ground_height(pos + Vector3.BACK * .5)
		normal = Vector3(dx, 1, dz).normalized()
	var size := clampf(alpine / 6.0, .32, .85) if alpine > 0 else 1.0
	var slope := Basis(Quaternion(Vector3.UP, normal)).scaled(Vector3.ONE * size)
	var nodes: Array[Node] = [stump]
	for i in BRANCHES.size():
		var angle := (i - 1) * 1.7 + rng.randf_range(-.32, .32)
		var offset := Vector3.LEFT.rotated(Vector3.UP, angle) * rng.randf_range(.68, 1.12)
		var site := pos + slope * offset
		site.y = world._cover_surface_y(site, world._get_ground_height(site))
		var branch := Art.place(world, "monte", BRANCHES[i], site, 46)
		branch.basis = slope * Basis(Vector3.UP, angle + PI * .5 + rng.randf_range(-.6, .6))
		branch.add_to_group("cut_tree_remains")
		nodes.append(branch)
	return nodes

static func build(world: Node3D, trees: Array) -> void:
	var batches: Dictionary = {}
	for tree: Vector3 in trees:
		var rng := RandomNumberGenerator.new()
		rng.seed = hash(tree)^0xDEA01
		if rng.randf() > .035: continue
		var center := tree + Vector3(rng.randf_range(-3,3),0,rng.randf_range(-3,3))
		var angle := rng.randf_range(0,TAU)
		var axis := Vector3(cos(angle),0,sin(angle))
		var a := center-axis*1.2
		var b := center+axis*1.2
		var valid := true
		for point in [a,center,b]:
			if not world._can_place_forest_floor(point) or world._road_verge_growth(point)<.95: valid=false
		if not valid: continue
		a.y = world._cover_surface_y(a)
		b.y = world._cover_surface_y(b)
		var ground: float = world._cover_surface_y(center)
		# Reject uneven beds rather than leaving the wood suspended in mid-air.
		if absf((a.y+b.y)*.5-ground)>.06 or absf(a.y-b.y)>.65: continue
		center.y = (a.y+b.y)*.5+.005
		var x := (b-a).normalized()
		var z := x.cross(Vector3.UP).normalized()
		var basis := Basis(x,z.cross(x).normalized(),z)
		var key := Vector2i(floori(center.x/32.0),floori(center.z/32.0))
		if not batches.has(key): batches[key]=[]
		batches[key].append(Transform3D(basis,center))
	var source := mesh()
	for key: Vector2i in batches:
		var node := MultiMeshInstance3D.new()
		node.name = "ForestDeadwood_%s_%s"%[key.x,key.y]
		node.position = Vector3((key.x+.5)*32,0,(key.y+.5)*32)
		node.multimesh = MultiMesh.new()
		node.multimesh.transform_format = MultiMesh.TRANSFORM_3D
		node.multimesh.mesh = source
		node.multimesh.instance_count = batches[key].size()
		for i in range(batches[key].size()):
			var transform: Transform3D = batches[key][i]
			transform.origin -= node.position
			node.multimesh.set_instance_transform(i,transform)
		node.visibility_range_end = 85
		node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		world.add_child(node)
