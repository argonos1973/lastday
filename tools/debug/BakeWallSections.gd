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

func _initialize() -> void:
	call_deferred("_bake")

func _bake() -> void:
	for i in BAYS.size():
		var solid := PackedVector3Array()
		var x := 0.
		for marker in Village.plan("house_%d"%(i+1)):
			if marker[0] not in ["Left S0","Left S1"]:
				continue
			x = marker[1].x
			var box := BoxMesh.new()
			box.size = marker[2]
			solid.append_array(Transform3D(Basis.IDENTITY,marker[1])*box.get_faces())
		assert(x<0)
		var suffix := "%02d"%(i+1)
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
		skins[key] = Cut.mesh(Art.mesh("distrito",key),hole)
		building.free()
	for group in ["breach_physics","breach_skins"]:
		var resource := Resource.new()
		resource.set_meta("parts",plans if group=="breach_physics" else skins)
		if ResourceSaver.save(resource,Art.DIR+group+".res",ResourceSaver.FLAG_COMPRESS)!=OK:
			push_error("Could not bake "+group)
			quit(1)
			return
	print("BREACH_BAKE lots=",plans.size()," skins=",skins.size())
	quit()

func _wall(key: String, rim: String, x: float, bay: Vector2, solid: PackedVector3Array) -> AABB:
	var marker: Array = LAYOUT.get_meta("lots")[rim][0]
	var scale := Vector3(1,1,bay.y/marker[2].z)
	var pose := Transform3D(Basis.from_scale(scale),Vector3(x,0,bay.x))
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
