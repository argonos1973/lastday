extends SceneTree
## Run after reimporting caserio, distrito or brechas and baking structure_physics.
## Coordinates are relative to the lot, not the world. Repeated city blocks
## share four shell variants, but never the state of an individual breach.
const Art = preload("res://scripts/Heritage.gd")
const Village = preload("res://scripts/VillageArchitecture.gd")
const Physics = preload("res://scripts/StructurePhysics.gd")
const Cut = preload("res://scripts/WallCut.gd")
const LAYOUT = preload("res://assets/models/environment/heritage/brechas_layout.tres")
# Left return between the bed and the basin: centre Z and span of each bay.
const BAYS := [
	Vector2(-.46,2.46), Vector2(-.53,2.68), Vector2(-.26,1.86), Vector2(-.51,2.50),
	Vector2(-.22,1.79), Vector2(-.42,2.13), Vector2(-.61,2.58), Vector2(-.33,2.05),
	Vector2(-.37,2.34), Vector2(-.06,1.72), Vector2(-.46,2.46), Vector2(-.29,1.89),
]
var plans := {}
var skins := {}
const ROOF := 4
const PARTITION := 8
const DIVIDER := 16

func _initialize() -> void:
	call_deferred("_bake")

func _bake() -> void:
	for i in BAYS.size():
		var solid := PackedVector3Array()
		var x := 0.
		var suffix := "%02d"%(i+1)
		for marker in Village.plan("house_%d"%(i+1)):
			if marker[0]=="RoofCollision":
				var sheet := BoxMesh.new()
				sheet.size = marker[2]
				var pitched := Transform3D(Basis.IDENTITY,marker[1])*sheet.get_faces()
				var hole := AABB(Vector3(-1.26,marker[1].y-.49,.56),Vector3(2.52,4.5,2.30))
				var key := "Techo"+suffix
				_cut(key,hole,pitched)
				skins[key] = Cut.mesh(Art.mesh("caserio",key),hole)
			if marker[0] not in ["Left S0","Left S1"]:
				continue
			x = marker[1].x
			var box := BoxMesh.new()
			box.size = marker[2]
			solid.append_array(Transform3D(Basis.IDENTITY,marker[1])*box.get_faces())
		assert(x<0)
		var key := "Casa"+suffix
		var hole := _wall(key,"Mamposteria",x,BAYS[i],solid)
		skins[key] = Cut.mesh(Art.mesh("caserio",key),hole)
		# The fuse box, picture and skirting board cannot hang in mid-air.
		skins["Interior"+suffix] = Cut.mesh(Art.mesh("caserio","Interior"+suffix),hole)
		var picture := AABB(Vector3(x,1.78,hole.position.z-.99),Vector3(.36,1.2,hole.size.z+1.))
		skins["Enseres"+suffix] = Cut.mesh(Art.mesh("caserio","Enseres"+suffix),picture)
	var library: Physics = load(Physics.PATH)
	for i in 4:
		var building := library.instantiate("city_%02d"%(i+1))
		root.add_child(building)
		var shell := building.get_node("Solid_Building/Solid_Building_col/CollisionShape3D") as CollisionShape3D
		var solid := shell.global_transform*(shell.shape as ConcavePolygonShape3D).get_faces()
		var key := "Finca%02d"%(i+1)
		var hole := _wall(key,"Medianera",-6.,Vector2(.29,2.16),solid)
		var facade := Art.mesh("distrito",key)
		skins[key] = Cut.mesh(facade,hole)
		# The upper pier is beside the existing window. Leave the first floor,
		# the beam and the outside corner intact. Either bay can go first.
		var top := _wall(key+"_upper","Medianera",-6.,Vector2(3.08,2.70),solid,4.34)
		_wall(key+"_both","Medianera",-6.,Vector2(3.08,2.70),plans[key].shape.get_faces(),4.34)
		skins[key+"_upper"] = Cut.mesh(facade,top)
		skins[key+"_both"] = Cut.mesh(skins[key],top)
		# The room dividers stop before the stairwell. The roof cut is
		# over the front room, never over the return flight or its landing.
		var holes := {
			ROOF: AABB(Vector3(-1.72,7.66,1.48),Vector3(2.6,5.2,2.4)),
			PARTITION: AABB(Vector3(-1.62,.10,-1.2),Vector3(1.86,2.9,.40)),
			DIVIDER: AABB(Vector3(-1.62,3.90,-1.2),Vector3(1.86,2.9,.40)),
		}
		# Three removable inserts, not 32 copies of a complete block.
		for bit: int in holes:
			var inset := key+"_%d"%bit
			_cut(inset,holes[bit],solid,true)
			skins[inset] = Cut.mesh(facade,holes[bit],true)
			assert(skins[inset].get_surface_count()>0)
		for variant in [key+"_base",key,key+"_upper",key+"_both"]:
			var faces: PackedVector3Array = solid if variant==key+"_base" else plans[variant].shape.get_faces()
			var skin: Mesh = facade if variant==key+"_base" else skins[variant]
			for cut: AABB in holes.values():
				faces = Cut.faces(faces,cut)
				skin = Cut.mesh(skin,cut)
				assert(skin.get_meta(&"slots") == PackedInt32Array(range(facade.get_surface_count())))
			var shell_shape := ConcavePolygonShape3D.new()
			shell_shape.backface_collision = true
			shell_shape.set_faces(faces)
			plans.get_or_add(variant,{})["shape"] = shell_shape
			skins[variant] = skin
		building.free()
	var pile := Art.mesh("brechas","MamposteriaRestos")
	for slot in pile.get_surface_count():
		var material := pile.surface_get_material(slot).resource_name
		if material in ["Ladrillo","Tabla","Sillar"]:
			skins[material] = _fragment(pile,slot)
	assert(skins.has_all(["Ladrillo","Tabla","Sillar"]))
	for group in ["breach_physics","breach_skins"]:
		var resource := Resource.new()
		resource.set_meta("parts",plans if group=="breach_physics" else skins)
		if ResourceSaver.save(resource,Art.DIR+group+".res",ResourceSaver.FLAG_COMPRESS)!=OK:
			push_error("Could not bake "+group)
			quit(1)
			return
	print("BREACH_BAKE lots=",plans.size()," skins=",skins.size())
	quit()

func _cut(key: String, hole: AABB, faces: PackedVector3Array, inset := false) -> void:
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(Cut.faces(faces,hole,inset))
	assert(shape.get_faces().size()>0)
	var center := hole.get_center()
	center.y = hole.position.y
	plans[key] = {"pose":Transform3D(Basis.IDENTITY,center),"hole":hole,"shape":shape,"rim":""}

func _wall(key: String, rim: String, x: float, bay: Vector2, solid: PackedVector3Array, y := 0.) -> AABB:
	var marker: Array = LAYOUT.get_meta("lots")[rim][0]
	var scale := Vector3(1,1,bay.y/marker[2].z)
	var pose := Transform3D(Basis.from_scale(scale),Vector3(x,y,bay.x))
	var hole := pose*AABB(marker[1]-marker[2]*.5,marker[2])
	var carved := Cut.faces(solid,hole)
	# The jagged returns and sloped sill are solid. Small scattered chips
	# are separate in Blender so that they never snag a walking capsule.
	carved.append_array(pose*Art.mesh("brechas",rim).get_faces())
	var shape := ConcavePolygonShape3D.new()
	shape.backface_collision = true
	shape.set_faces(carved)
	plans[key] = {"pose":pose,"hole":hole,"shape":shape,"rim":rim}
	return hole

# Reuse actual loose pieces from the Blender rubble. Weld by position only for
# the flood fill: a split UV or a hard edge must not detach a face in flight.
func _fragment(pile: Mesh, slot: int) -> ArrayMesh:
	var arrays := pile.surface_get_arrays(slot)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var faces := {}
	for i in indices.size():
		faces.get_or_add(vertices[indices[i]],[]).append(i-i%3)
	var best := []
	var bounds := AABB()
	while not faces.is_empty():
		var stack := [faces.keys()[0]]
		var piece := {}
		var box := AABB(stack[0],Vector3.ZERO)
		while not stack.is_empty():
			var point: Vector3 = stack.pop_back()
			box = box.expand(point)
			for i in faces.get(point,[]):
				if not piece.has(i):
					piece[i] = true
					for j in 3:
						stack.append(vertices[indices[i+j]])
			faces.erase(point)
		if box.get_volume()>bounds.get_volume():
			bounds = box
			best = piece.keys()
	# The donor pieces lie at different angles in the pile. Bake each loose
	# piece with its broadest face down, ready to align to a ground normal.
	var foot := Vector3.UP
	var area := 0.
	for face in best:
		var a := vertices[indices[face]]
		var normal := (vertices[indices[face+1]]-a).cross(vertices[indices[face+2]]-a)
		if normal.length_squared()>area:
			area = normal.length_squared()
			foot = normal.normalized()
			if foot.dot(a-bounds.get_center())>0.:
				foot = -foot
	var flat := Basis(Quaternion(foot,Vector3.UP))
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for face in best:
		for j in 3:
			var v := indices[face+j]
			st.set_normal(flat*arrays[Mesh.ARRAY_NORMAL][v])
			st.set_uv(arrays[Mesh.ARRAY_TEX_UV][v])
			st.add_vertex(flat*(vertices[v]-bounds.get_center()))
	st.generate_tangents()
	var fragment := st.commit()
	fragment.set_meta(&"slot",slot)
	return fragment
