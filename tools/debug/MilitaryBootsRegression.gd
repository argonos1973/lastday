extends SceneTree
# Military boots regression: the "Botas militares" clothing item must be wired
# into every table so it equips, previews, drops and protects bare feet like
# the survival boots. Exercise the actual fitted meshes, not just the donors.

const Boots = preload("res://scripts/MilitaryBoots.gd")

var failures := 0

class Actor extends PlayerController:
	func _capture_mouse() -> void: pass

func _initialize() -> void:
	call_deferred("run")

func check(cond: bool, msg: String) -> void:
	if not cond:
		failures += 1
		print("FAIL: ", msg)

func _section(vertices: PackedVector3Array, side: int, bottom: float, top: float) -> Rect2:
	var bounds := Rect2()
	var found := false
	for v in vertices:
		if side * v.x <= 0 or v.y < bottom or v.y > top:
			continue
		var point := Vector2(v.x, v.z)
		bounds = bounds.expand(point) if found else Rect2(point, Vector2.ZERO)
		found = true
	return bounds

func _check_hem(boots: MeshInstance3D, part: String) -> void:
	var rig := boots.get_parent()
	var pants := rig.get_node_or_null(part) as MeshInstance3D
	check(boots.visible and pants != null and pants.visible, "Missing boots or " + part)
	if pants == null:
		return
	for name in ["military_boots_001", "Desnudo_feet", "Body_feet", "Shoes"]:
		var hidden := rig.get_node_or_null(name) as MeshInstance3D
		check(hidden == null or not hidden.visible, part + " overlaps " + name)
	# Compare each leg in the shared Y-up bind pose. Measuring the whole pair
	# hides a pinched cuff because the distance between feet dominates its width.
	var leather: PackedVector3Array = boots.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	var fabric: PackedVector3Array = pants.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]
	_check_trouser_mesh(pants.mesh, part)
	for side in [-1, 1]:
		var shaft := _section(leather, side, 0.35, 0.48)
		var hem := _section(fabric, side, 0.35, 0.48)
		var calf := _section(fabric, side, 0.57, 0.69)
		check(shaft.has_area() and hem.encloses(shaft), "%s: hem must cover shaft (%d)" % [part, side])
		check(calf.has_area() and hem.size.x >= calf.size.x * 0.8, "%s: pinched cuff (%d)" % [part, side])

func _check_trouser_mesh(mesh: Mesh, label: String) -> void:
	# Pickups are centred, sometimes laid flat (-Z up, +Y forward). Compare
	# each cuff with its own shin rather than assuming a world-space floor.
	var box := mesh.get_aabb()
	var vertices := mesh.get_faces()
	var bottom := box.position.y
	var height := box.size.y
	if box.size.z > box.size.y:
		bottom = -box.end.z
		height = box.size.z
		for i in vertices.size():
			var p := vertices[i]
			vertices[i] = Vector3(p.x, -p.z, p.y)
	for side in [-1, 1]:
		var hem := _section(vertices, side, bottom, bottom + height * 0.125)
		var shin := _section(vertices, side, bottom + height * 0.125, bottom + height * 0.30)
		check(hem.has_area() and shin.has_area() and hem.end.y <= shin.end.y + height * 0.03,
			"%s: trouser toe projects beyond shin (%d)" % [label, side])

func _check_trouser_items(remote: Actor) -> void:
	var catalog := preload("res://scripts/Main.gd").new()
	for item in PlayerController.CLOTHING_SLOTS:
		if PlayerController.CLOTHING_SLOTS[item] != "legs":
			continue
		remote.puppet_apply_visuals("Camiseta," + item, item, "")
		check(remote._find_mesh_in_third_person("Desnudo_feet").visible and not remote._survival_body_nodes["Shoes"].visible,
			item + ": barefoot puppet retained starter shoes")
		var worn: MeshInstance3D = remote._survival_body_nodes["Bottoms"]
		if item != "Pantalones":
			worn = remote._survival_cloth_nodes[PlayerController.SURVIVAL_CLOTHING[item].mesh]
		check(worn.visible and worn.mesh.get_aabb().position.y > 0.15, item + ": fabric reaches the foot")
		_check_trouser_mesh(worn.mesh, item)
		var path: String = catalog._get_drop_model_paths(item, "clothing")[0]
		var pickup: Node = load(path).instantiate()
		var parts := pickup.find_children("*", "MeshInstance3D", true, false)
		var held := remote.third_person_hand_item_root.find_children("*", "MeshInstance3D", true, false)
		check(parts.size() == 1 and held.size() == 1 and parts[0].mesh == held[0].mesh,
			item + ": inventory, ground and held item must share one garment")
		if parts.size() == 1:
			_check_trouser_mesh(parts[0].mesh, path)
		pickup.free()
	catalog.free()

func _check_collar(actor: Actor, calf_name: String, boot_name := "military_boots") -> void:
	var boot: MeshInstance3D = actor._survival_cloth_nodes[boot_name]
	var calf := boot.get_parent().get_node(calf_name) as MeshInstance3D
	check(boot.visible and calf.visible, "Missing boot or " + calf_name)
	check(calf.get_aabb().position.y < boot.get_aabb().end.y, calf_name + " ends above " + boot_name)
	for part in ["Body_feet", "Desnudo_feet", "Shoes"]:
		check(not boot.get_parent().get_node(part).visible, boot_name + " exposes " + part)
	var shell := boot.mesh.generate_triangle_mesh()
	# The foot is hidden, but both lower-leg donors continue into the shaft.
	# Neither one's ankle edges may cross the leather at the tongue or sides.
	var faces := calf.mesh.get_faces()
	if boot_name == "cloth_feet" and calf_name in ["Body_legs", "Desnudo_legs"]:
		# The ankle cut must sit over the lining, not look through to the
		# back of the outer leather when the heel lifts.
		var cut := calf.get_aabb().position.y
		for point in faces:
			if is_equal_approx(point.y, cut) and shell.intersect_segment(point, point + Vector3.DOWN * .08).is_empty():
				check(false, "Open lining below " + calf_name + " at " + str(point))
				return
	for i in range(0, faces.size(), 3):
		for j in 3:
			var a := faces[i + j]
			var b := faces[i + (j + 1) % 3]
			if minf(a.y, b.y) < boot.get_aabb().end.y and not shell.intersect_segment(a, b).is_empty():
				check(false, calf_name + " intersects " + boot_name + " at " + str(a))
				return

func _check_shorts(actor: Actor) -> void:
	# Both the starter and fitted calves must overlap the hem. Detached
	# pieces higher up on the thigh showed through the fabric mid-stride.
	var shorts: MeshInstance3D = actor._survival_body_nodes["Bottoms"]
	var calf := actor._find_mesh_in_third_person("Body_legs")
	var fabric := shorts.mesh.get_aabb()
	var skin := calf.mesh.get_aabb()
	var overlap := skin.end.y - fabric.position.y
	check(shorts.visible and calf.visible and skin.position.y < fabric.position.y
		and overlap > 0 and overlap < fabric.size.y * .25,
		"Calves must end inside the lower hem: " + str(actor._equipped_slots.get("feet", "")))

func _check_changes() -> void:
	var world := Node3D.new()
	root.add_child(world)
	current_scene = world
	var actor := Actor.new()
	world.add_child(actor)
	_check_shorts(actor)
	actor.equip_clothing("Botas militares")
	_check_collar(actor, "Body_legs")
	_check_shorts(actor)
	actor.equip_clothing("Botas survival")
	_check_collar(actor, "Body_legs", "cloth_feet")
	var leather := actor._survival_cloth_nodes["cloth_feet"] as MeshInstance3D
	var material := leather.get_active_material(0) as StandardMaterial3D
	check(material != null and not material.grow, "Split normals open the survival boot sole when inflated")
	actor.equip_clothing("Botas de monta\u00f1a")
	_check_collar(actor, "Body_legs", "autumn_boots")
	actor.unequip_clothing("Pantalones")
	_check_collar(actor, "Desnudo_legs", "autumn_boots")
	actor.equip_clothing("Botas militares")
	_check_collar(actor, "Desnudo_legs")
	actor.unequip_clothing("Botas militares")
	actor.equip_clothing("Pantalones militares")
	var pants: MeshInstance3D = actor._survival_cloth_nodes["soldier_legs"]
	var boots: MeshInstance3D = actor._survival_cloth_nodes["military_boots"]
	var original := pants.mesh
	actor.equip_clothing("Botas militares")
	_check_hem(boots, "soldier_legs")
	var wide := pants.mesh
	for other in ["Botas de monta\u00f1a", "Botas survival", "Botas de piel", "Zapatillas"]:
		actor.equip_clothing(other)
		check(not boots.visible and pants.visible and pants.mesh != wide, "Military cuff retained with " + other)
		check(pants.mesh.get_aabb().position.y > 0.15, "Trousers have their own toes with " + other)
		if other != "Zapatillas":
			_check_collar(actor, "soldier_legs", PlayerController.SURVIVAL_CLOTHING[other].mesh)
	actor.unequip_clothing("Zapatillas")
	check(pants.mesh == original and actor._find_mesh_in_third_person("Desnudo_feet").visible,
		"Bare ankles must recover the low hem and visible feet")
	actor.equip_clothing("Botas militares")
	check(pants.mesh == wide, "Re-equipping military boots must restore their hem")

	var remote := Actor.new()
	remote.is_puppet = true
	world.add_child(remote)
	remote.setup_as_puppet()
	remote.puppet_apply_visuals("", "", "")
	check(remote._equipped_slots.is_empty() and remote._find_mesh_in_third_person("Desnudo_feet").visible
		and not remote._survival_body_nodes["Shoes"].visible, "First empty snapshot kept starter clothes")
	remote.puppet_apply_visuals("Pantalones,Botas de monta\u00f1a,Chaqueta camuflaje,Chaleco t\u00e1ctico", "", "Mochila militar")
	_check_collar(remote, "Body_legs", "autumn_boots")
	_check_shorts(remote)
	remote.puppet_apply_visuals("Camiseta,Botas de piel|zorro", "", "")
	_check_collar(remote, "Desnudo_legs", "cloth_feet")
	_check_trouser_items(remote)
	for item in ["Pantalones camuflaje", "Pantalones de senderismo", "Pantalones cargo con rodilleras"]:
		remote.puppet_apply_visuals("Camiseta,Botas militares," + item, "", "")
		_check_hem(remote._survival_cloth_nodes["military_boots"], PlayerController.SURVIVAL_CLOTHING[item].mesh)
	world.free()

func run() -> void:
	var pc = load("res://scripts/PlayerController.gd")
	var mf = load("res://scripts/MaterialFactory.gd")
	var isi = load("res://scripts/InicioSaveIntegration.gd")
	var it = load("res://scripts/Item.gd")

	# --- item registration ---
	check(pc.SURVIVAL_CLOTHING.has("Botas militares"), "SURVIVAL_CLOTHING missing Botas militares")
	var cfg: Dictionary = pc.SURVIVAL_CLOTHING.get("Botas militares", {})
	check(String(cfg.get("mesh", "")) == "military_boots", "SURVIVAL_CLOTHING mesh != military_boots")
	check("Shoes" in cfg.get("hides", []), "Botas militares must hide Shoes")
	check("Desnudo_feet" in cfg.get("skin_hides", []), "Botas militares must hide Desnudo_feet")
	check("Body_feet" in cfg.get("body_hides", []), "Botas militares must hide Body_feet")
	check(pc.CLOTHING_SLOTS.get("Botas militares", "") == "feet", "CLOTHING_SLOTS feet")
	check(pc.DEFAULT_SKIN_HIDES.get("Botas militares", []) == ["Desnudo_feet"], "DEFAULT_SKIN_HIDES")
	check(pc.CLOTHING_COVERED_ZONES.get("Botas militares", []) == ["pies"], "CLOTHING_COVERED_ZONES")
	check(float(pc.CLOTHING_WARMTH.get("Botas militares", 0.0)) > 0.0, "CLOTHING_WARMTH")
	check(pc.CLOTHING_HEAT_RETENTION.has("Botas militares"), "CLOTHING_HEAT_RETENTION")

	# --- preview/save tables ---
	check(isi._SURV_CLOTH.get("Botas militares", "") == "military_boots", "_SURV_CLOTH")
	check(isi._SKIN_HIDES.get("Botas militares", []) == ["Desnudo_feet"], "_SKIN_HIDES")
	check(isi._BODY_HIDES.get("Botas militares", []) == ["Body_feet"], "_BODY_HIDES")

	# --- storage + material kind ---
	check(int(it.CLOTHING_STORAGE.get("Botas militares", -1)) == 0, "CLOTHING_STORAGE")
	check(mf.clothing_kind_for_mesh("military_boots") == "mboots", "clothing_kind_for_mesh")
	check(mf._cloth_prefix("mboots") == "garment_mboots", "_cloth_prefix")
	var mat: StandardMaterial3D = mf.make_clothing_material("mboots", Color(0.10, 0.10, 0.075))
	check(mat != null, "make_clothing_material mboots")
	if mat != null:
		check(mat.albedo_texture != null, "mboots albedo texture missing")
		check(mat.normal_texture != null, "mboots normal texture missing")
		check(mat.ao_texture != null, "mboots ao texture missing")
		check(mat.vertex_color_use_as_albedo and not mat.grow, "Material must keep the welt sealed")

	# --- skinned mesh inside the character GLB ---
	var scn: Node = load("res://assets/characters/adapted/player_with_clothes.glb").instantiate()
	# Check the sources before the boot fitting can mask leftover geometry.
	_check_trouser_mesh(scn.find_child("soldier_legs", true, false).mesh, GameConst.PLAYER_MODEL)
	var donor: Node = load(PlayerController.SOLDADO_MODEL).instantiate()
	_check_trouser_mesh(donor.find_child("soldier_legs*", true, false).mesh, PlayerController.SOLDADO_MODEL)
	donor.free()
	var mil: MeshInstance3D = null
	for mi in scn.find_children("*", "MeshInstance3D", true, false):
		if mi.name == "military_boots":
			mil = mi
	check(mil != null, "military_boots mesh missing in player_with_clothes.glb")
	if mil != null:
		var original := mil.mesh
		var skin := mil.skin
		isi.apply_saved_equipment_preview(scn, {"server_pd": {"equipped_clothing": "Camiseta,Pantalones militares,Botas militares"}})
		check(mil.mesh != original and mil.skin != null and mil.skin == skin, "Preview must fit boots on the existing rig")
		_check_hem(mil, "soldier_legs")
		var arr: Array = mil.mesh.surface_get_arrays(0)
		check(arr[ArrayMesh.ARRAY_BONES] != null, "military_boots no bone indices")
		check(arr[ArrayMesh.ARRAY_WEIGHTS] != null, "military_boots no weights")
		var wgts: PackedFloat32Array = arr[ArrayMesh.ARRAY_WEIGHTS]
		var bones: PackedInt32Array = arr[ArrayMesh.ARRAY_BONES]
		var count: int = arr[ArrayMesh.ARRAY_VERTEX].size()
		var stride := wgts.size() / count
		check(stride in [4, 8] and bones.size() == wgts.size(), "Fitted boot has no skin influences")
		for i in count:
			var total := 0.0
			for j in stride:
				var k := i * stride + j
				total += wgts[k]
				if wgts[k] > 0.0 and bones[k] >= skin.get_bind_count():
					check(false, "Unknown joint at vertex " + str(i))
					break
			if absf(total - 1.0) > .001:
				check(false, "Unweighted boot vertex " + str(i))
				break
		var aabb := mil.mesh.get_aabb()
		check(aabb.size.y > 0.45 and aabb.size.y < 0.60, "Unexpected fitted shaft height")
		check(aabb.position.y < 0.01, "military_boots sole not at ground")
		var shell := mil.mesh.generate_triangle_mesh()
		for side in [-1, 1]:
			var opening := Vector3(side * .196, .56, -.064)
			var hit := shell.intersect_segment(opening, opening - Vector3.UP * .26)
			check(not hit.is_empty() and hit.position.y < .41, "Missing or blocked inner lining")
	scn.free()
	_check_changes()

	# --- rigid pickup pair for world drops ---
	var pk: Node = load(Boots.PICKUP).instantiate()
	var parts := pk.find_children("*", "MeshInstance3D", true, false)
	check(parts.size() == 1, "Expected one rigid pair for inventory and ground")
	if parts.size() == 1:
		var pair := parts[0] as MeshInstance3D
		var size := pair.mesh.get_aabb().size
		check(pair.skin == null and size.y > 0.4 and size[size.max_axis_index()] < 1.5, "Pickup not rigid or not metre-scale")
		check(MaterialFactory.clothing_kind_for_mesh(pair.name) == "mboots", "Pickup must use the military boot material")
		var soles := [INF, INF]
		for v: Vector3 in pair.mesh.surface_get_arrays(0)[Mesh.ARRAY_VERTEX]:
			var side := int(v.x > 0.0)
			soles[side] = minf(soles[side], v.y)
		check(absf(soles[0]) < .001 and absf(soles[1]) < .001, "Both soles must rest on the pickup floor")
	pk.free()

	if failures == 0:
		print("MilitaryBoots regression: 0 failures")
	else:
		print("MilitaryBoots regression: ", failures, " failures")
	quit(1 if failures > 0 else 0)
