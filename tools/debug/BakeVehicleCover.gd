extends SceneTree
## Run after BakeGlazing when a vehicle changes. Only positions are needed
## for the dedicated server, never the GLBs, textures or render meshes.
const OUTPUT := "res://assets/models/environment/vehicle_cover.res"
const MODELS := {"jeep":"jeep","humvee":"humvee","pickup":"vega","van":"senda",
	"rescue":"rescue_helicopter","apache":"apache","cessna":"cessna_172"}

func _initialize() -> void:
	var result := Resource.new()
	for kind in MODELS:
		var model: String = MODELS[kind]
		var glass: Dictionary = WindowGlass.LAYOUT.get_meta("plans")[model]
		var root: Node3D = load("res://assets/models/props/"+model+".glb").instantiate()
		var hull := PackedVector3Array()
		var gear := PackedVector3Array()
		for part: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
			var key := str(part.name)
			if key in ["SlidingDoor","Camper","Galley","TurretRing"] or (key=="CannonMount" and kind=="humvee"):
				# Independently moving pieces are queried in their own frame.
				result.set_meta(key,part.mesh.get_faces())
			elif key == glass.node:
				for i in part.mesh.get_surface_count():
					if i == glass.surface:
						continue
					var arrays := part.mesh.surface_get_arrays(i)
					var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
					for j in arrays[Mesh.ARRAY_INDEX]:
						hull.append(vertices[j])
			elif key in ["MainWheels","NoseWheel","BowGear","MainGear"]:
				gear.append_array(part.transform*part.mesh.get_faces())
			elif key in ["FrontLeft","FrontRight","RearLeft","RearRight","Steering","Instruments"]:
				hull.append_array(part.transform*part.mesh.get_faces())
		if kind=="cessna":
			assert(not gear.is_empty())
			result.set_meta("CessnaGear",gear)
		assert(not hull.is_empty())
		result.set_meta(kind,hull)
		print("COVER ",kind," ",hull.size()/3)
		root.free()
	assert(result.has_meta("SlidingDoor") and result.has_meta("Galley") and result.has_meta("TurretRing"))
	var status := ResourceSaver.save(result,OUTPUT,ResourceSaver.FLAG_COMPRESS)
	quit(int(status!=OK))
