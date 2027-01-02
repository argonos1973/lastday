extends Node3D
## Hinge coordinates are identical on both peers. Move collision to its final
## pose immediately; only the render child interpolates, and never on restore.
const Book = preload("res://scripts/construction/Catalog.gd")
const Surface = preload("res://scripts/WarDamage.gd")
var site
var row: Dictionary
var visual: Node3D
var shapes: Array = []
var rids: Array[RID] = []

class Solid extends StaticBody3D:
	func construction_hit(weapon: String) -> void:
		var assembly = get_parent()
		assembly.site.impact(assembly.row.id,weapon)

class Handle extends Solid:
	var action_type := "building"
	var action_id := ""
	var display_name := ""

	func get_interaction_text(_actor = null) -> String:
		var assembly = get_parent()
		return assembly.site.prompt(assembly.row)

	func construction_in_reach(actor: Node3D) -> bool:
		var assembly = get_parent()
		if action_type == "work_stove":
			return assembly.site.rules.at_fixture(actor,assembly.row)
		return assembly.site.rules.within(actor,assembly.row,2.6 if action_type=="work_chest" else 2.65)

	func interact(actor) -> void:
		get_parent().use(actor)

class Berth extends BedInteractable:
	func get_interaction_text(_actor = null) -> String:
		var assembly = get_parent()
		return assembly.site.prompt(assembly.row)

	func construction_in_reach(actor: Node3D) -> bool:
		var assembly = get_parent()
		return assembly.site.rules.at_fixture(actor,assembly.row)

	func interact(actor) -> void:
		get_parent().use(actor)

class Pickup extends Area3D:
	func get_interaction_text(_actor = null) -> String:
		var assembly = get_parent()
		return assembly.site.prompt(assembly.row)

	func construction_in_reach(actor: Node3D) -> bool:
		var assembly = get_parent()
		return assembly.site.rules.within(actor,assembly.row,2. if assembly.row.kind=="Key" else 2.8)

	func interact(actor) -> void:
		get_parent().use(actor)

func use(actor) -> void:
	if is_instance_valid(actor) and actor == site.world.player and site.fit(actor):
		# F must not also release a skid in Main._input on the same press.
		get_viewport().set_input_as_handled()
		site.interact(row)

static func pose(part: Dictionary) -> Transform3D:
	return Transform3D(Basis(Vector3.UP,part.yaw),part.pos)

static func boxes(part: Dictionary, amount := 1.0) -> Array:
	var result := []
	for entry in Book.mounts(part):
		var transform_ := Book.swing(part,entry,amount)
		var plan := Book.INTERIOR if entry[0] in Book.FITTED else Book.PLAN
		for marker in plan.get_meta("lots").get(entry[0],[]):
			var basis := Basis(Vector3.RIGHT,float(marker[3])) if marker.size()>3 else Basis.IDENTITY
			result.append([transform_*Transform3D(basis,marker[1]),marker[2],marker[0]])
	return result

func _shape(body: CollisionObject3D, movement: Transform3D, size: Vector3) -> void:
	var hit := CollisionShape3D.new()
	var box := BoxShape3D.new()
	box.size = size
	hit.shape = box
	hit.transform = movement
	body.add_child(hit)

## A dent, a lock or a crack changes the artwork, not the solid. Replacing a
## static body mid-volley leaves it out of the physics broad phase for a tick.
func refresh(part: Dictionary, live: bool) -> bool:
	if row.kind != part.kind or row.kind == "Load" or row.mask != part.mask or (row.hp>0)!=(part.hp>0):
		return false
	var previous := row
	row = part.duplicate(true)
	if row.open != previous.open and row.kind in Book.HINGED:
		shapes = boxes(row)
		# Moving a child shape can leave it out of the ray index until the
		# next tick. Move each rigid leaf instead, before accepting a shot.
		for i in shapes.size():
			var leaf: Handle = get_child(i)
			leaf.transform = shapes[i][0]
			leaf.force_update_transform()
		site.obstacles.replace(self)
		if row.kind == "Hatch":
			site._ladder(row.base,row.level)
	elif row.kind == "Screen" and (row.open != previous.open or row.get("split") != previous.get("split")):
		site.obstacles.replace(self)
	if row.steel != previous.steel:
		for child in get_children():
			if child is Solid:
				child.set_meta("war_surface",Surface.Kind.METAL if row.steel else Surface.Kind.TIMBER)
	if site.rendered and (previous.open != row.open or Book.mounts(previous) != Book.mounts(row)):
		visual.hide()
		visual.queue_free()
		visual = site.view.draw(self,row)
		if live:
			site.view.transition(self,previous)
	return true

func setup(parent, part: Dictionary, previous: Dictionary, live: bool) -> void:
	site = parent
	row = part.duplicate(true)
	transform = pose(row)
	if not str(row.get("cargo","")).is_empty():
		var truck = site.world.ground_vehicles.get(row.cargo)
		if row.has("rack") and is_instance_valid(truck) and truck.has_method("tie_timber"):
			truck.tie_timber(row)
		return
	var hinged: bool = row.kind in Book.HINGED
	if row.kind in ["Load","Key"]:
		var handle := Pickup.new()
		handle.collision_layer = 2
		handle.collision_mask = 0
		handle.monitoring = false
		handle.add_to_group("interactable")
		add_child(handle)
		rids.append(handle.get_rid())
		var small: bool = row.kind == "Key"
		_shape(handle,Transform3D(Basis.IDENTITY,Vector3.UP*(.08 if small else .22)),
			Vector3(.42,.18,.26) if small else Vector3(.8,.5,.94))
	else:
		var bodies := {}
		shapes = boxes(row)
		for box in shapes:
			var stair: bool = row.kind in ["Flights","Threshold"] and not str(box[2]).begins_with("Rail") and box[2] not in ["Middle","Back","ReturnRail"]
			var index := bodies.size() if hinged else int(stair)
			if not bodies.has(index):
				var body := Handle.new() if hinged or row.kind in ["Ladder","Crate","Stove"] else Solid.new()
				if hinged:
					body.transform = box[0]
				body.collision_layer = 4 if row.kind == "Roof" else 1
				body.collision_mask = 0
				body.set_meta("work_id",row.id)
				var stone: bool = row.kind in ["Foot","StoneWall"]
				var metal: bool = row.kind=="Stove" or row.get("steel",false)
				body.set_meta("war_surface",Surface.Kind.MASONRY if stone else (Surface.Kind.METAL if metal else Surface.Kind.TIMBER))
				if body is Handle:
					body.add_to_group("interactable")
					if row.kind=="Stove":
						body.action_type = "work_stove"
						body.add_to_group("aim_only")
					if row.kind == "Crate":
						body.action_id = "work_"+row.id
						body.action_type = "work_chest"
						body.display_name = Book.title("Crate")
						body.set_meta("contents",row.contents)
						site.chests[body.action_id] = body
				if stair:
					body.add_to_group("stair_surface")
				add_child(body)
				rids.append(body.get_rid())
				bodies[index] = body
			_shape(bodies[index],Transform3D.IDENTITY if hinged else box[0],box[1])
		for body in bodies.values():
			body.force_update_transform()
	if row.kind == "Bed":
		var bed := Berth.new()
		bed.name = "BedInteractable"
		bed.collision_layer = 2
		bed.collision_mask = 0
		bed.bed_position = Book.anchor(row)
		bed.sleep_yaw = row.yaw
		bed.aisle = to_global(Book.fixture("Bed",true))
		bed.add_to_group("aim_only")
		add_child(bed)
		rids.append(bed.get_rid())
		for box in shapes:
			_shape(bed,box[0],box[1]+Vector3.ONE*.04)
	if row.kind == "Ladder":
		var center := to_global(Vector3(0,0,.53))
		# Land on the side board, never between the next ladder and its hatch.
		var exit := to_global(Vector3(.98,0,.55))
		set_meta("work_ladder",true)
		set_meta("ladder_bottom_y",global_position.y)
		set_meta("ladder_top_y",global_position.y+Book.RISE)
		set_meta("ladder_center_xz",Vector2(center.x,center.z))
		set_meta("ladder_inward_dir",Vector2(-basis.z.x,-basis.z.z))
		set_meta("ladder_top_exit_xz",Vector2(exit.x,exit.z))
		set_meta("ladder_bottom_exit_xz",Vector2(exit.x,exit.z))
	if site.rendered:
		visual = site.view.draw(self,row)
		if live and not previous.is_empty():
			site.view.transition(self,previous)

func discard() -> void:
	if row.has("rack"):
		var truck = site.world.ground_vehicles.get(row.cargo)
		if is_instance_valid(truck) and truck.has_method("untie_timber"):
			truck.untie_timber(row.id)
	if row.kind == "Crate":
		if site.world._backpack_action == get_child(0):
			site.world._close_backpack_ui()
		site.chests.erase("work_"+row.id)
	if is_in_group("ladder_volume"):
		remove_from_group("ladder_volume")
	for child in get_children():
		if child is CollisionObject3D:
			child.collision_layer = 0
			if child.is_in_group("interactable"):
				child.remove_from_group("interactable")
			if child.is_in_group("fixed_beds"):
				child.remove_from_group("fixed_beds")
	hide()
	queue_free()
