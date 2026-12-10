extends RefCounted
## Shared authored profile: Blender timber, walkable collision and server support.
const SPEC = preload("res://assets/models/environment/river_bridges/profile.json")
const MODEL := "res://assets/models/environment/river_bridges/timber_footbridge.glb"

static func deck_height(z: float) -> float:
	var profile: Array = SPEC.data.profile
	if z < float(profile.front()[0]) or z > float(profile.back()[0]):
		return -INF
	for i in range(1, profile.size()):
		var a: Array = profile[i-1]
		var b: Array = profile[i]
		if z <= float(b[0]):
			return lerpf(float(a[1]), float(b[1]), (z-float(a[0]))/(float(b[0])-float(a[0])))
	return -INF

static func surface_height(bridges: Array[Node3D], position: Vector3, from_y := INF) -> float:
	for bridge in bridges:
		if not is_instance_valid(bridge):
			continue
		var local := bridge.to_local(position)
		if absf(local.x) > float(SPEC.data.width) * 0.5:
			continue
		var height := deck_height(local.z) + bridge.global_position.y
		if height != -INF and height <= from_y + 0.02:
			return height
	return -INF

## -1 outside a crossing; 0 beside the deck; 1 on its pedestrian lane.
## The old road is still flooded below. Navigation must prefer the dry deck.
static func crossing_cell(bridges: Array[Node3D], position: Vector3) -> int:
	for bridge in bridges:
		if not is_instance_valid(bridge):
			continue
		var local := bridge.to_local(position)
		if absf(local.x) <= 12.0 and absf(local.z) <= float(SPEC.data.profile.back()[0]):
			return 1 if absf(local.x) <= float(SPEC.data.width)*.5-.4 else 0
	return -1

static func create(world: Node3D, render: bool) -> Array[Node3D]:
	var bridges: Array[Node3D] = []
	var model: PackedScene = load(MODEL) if render else null
	for crossing: Dictionary in SPEC.data.crossings:
		var origin := Vector3(crossing.x, 0, crossing.z)
		if world.get_river_depth_at(origin) <= 0.0:
			continue
		var bridge := Node3D.new()
		bridge.name = "TimberBridge" + str(crossing.id)
		world.add_child(bridge)
		bridge.position = origin
		bridge.add_to_group("river_bridge")
		if model != null:
			bridge.add_child(model.instantiate())
		var deck := StaticBody3D.new()
		deck.name = "WoodBridgeDeck"
		deck.collision_mask = 3
		bridge.add_child(deck)
		var rails := StaticBody3D.new()
		rails.name = "WoodBridgeRails"
		rails.collision_mask = 3
		rails.add_to_group("prop_collision")
		bridge.add_child(rails)
		var profile: Array = SPEC.data.profile
		for i in range(1, profile.size()):
			var a := Vector2(profile[i-1][0], profile[i-1][1])
			var b := Vector2(profile[i][0], profile[i][1])
			_add_prism(deck, -float(SPEC.data.width)*.5, float(SPEC.data.width)*.5,
				a, b, -float(SPEC.data.deck_thickness), 0.0)
			for side in [-1, 1]:
				var x: float = side * float(SPEC.data.rail_x)
				_add_prism(rails, x-.07, x+.07, a, b, 0.0, float(SPEC.data.rail_height))
		# Bank-side supports leave the central channel completely open.
		for z in [-12.0, -6.0, 6.0, 12.0]:
			for side in [-1, 1]:
				var x := float(side) * 1.42
				_add_prism(rails, x-.12, x+.12, Vector2(z-.12,-.2), Vector2(z+.12,-.2),
					0.0, deck_height(z)+.05)
		# Existing native and GDScript grids both use two-metre cells.
		# Small rail blockers close the side columns without sealing the
		# entrance or the centre lane. Boats use the actual 3D colliders.
		var start := floori((origin.z+float(profile.front()[0]))/2.0)
		var end := ceili((origin.z+float(profile.back()[0]))/2.0)
		for station in range(start, end+1):
			for side in [-1, 1]:
				world._register_wildlife_blocker(
					Vector3(origin.x+side*float(SPEC.data.rail_x),0,station*2.0), .55)
		bridges.append(bridge)
	return bridges

static func _add_prism(body: StaticBody3D, left: float, right: float, a: Vector2, b: Vector2, bottom: float, top: float) -> void:
	var points := PackedVector3Array()
	for x in [left, right]:
		for station in [a, b]:
			for height in [bottom, top]:
				points.append(Vector3(x, station.y+height, station.x))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	var collision := CollisionShape3D.new()
	collision.shape = shape
	body.add_child(collision)
