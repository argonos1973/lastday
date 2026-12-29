extends SceneTree
## Run after importing edited GLBs. The server needs the glass triangles,
## not the buildings, materials or textures. Window numbers follow position,
## not the order in which the importer happened to optimise a surface.
const OUTPUT := "res://assets/models/environment/glazing.res"
const KITS := ["heritage/caserio","heritage/portal","heritage/sierra","heritage/litoral",
	"heritage/valle","village/las_tejeras","frontier_works"]
const FLEET := {
	"vega":"Nissan - glazing","senda":"UCB_GLASS_CLEAN","jeep":"WillysGlass",
	"humvee":"us_hmmwv_light_glass","cessna_172":"glass","rescue_helicopter":"Pines_Acrylic",
	"apache":"57587d3f-81de-48e3-a773-487825c24881","gelliswick":"Pines_Acrylic",
}
const DIVIDED := ["ControlHouse","AircraftBay","Terminal"]
var plans := {}

func _initialize() -> void:
	for kit in KITS:
		_read("environment/"+kit)
	for model in FLEET:
		_read("props/"+model,model)
	var result := Resource.new()
	result.set_meta("plans",plans)
	for key in plans:
		print("PANES ",key," ",plans[key].panes.size())
	var expected := {"ControlHouse":56,"Terminal":264,"AircraftBay":112,"gelliswick":50,
		"humvee":6,"jeep":1,"vega":6,"senda":5,"cessna_172":6,"rescue_helicopter":8,"Hall":720}
	for key in expected:
		if not plans.has(key) or plans[key].panes.size()!=expected[key]:
			push_error("Check glazing: "+key)
			quit(1)
			return
	if ResourceSaver.save(result,OUTPUT,ResourceSaver.FLAG_COMPRESS)!=OK:
		push_error("Cannot write "+OUTPUT)
		quit(1)
		return
	print("GLAZING ",plans.size()," assemblies")
	quit()

func _read(path: String, vehicle := "") -> void:
	var root: Node3D = load("res://assets/models/"+path+".glb").instantiate()
	for part: MeshInstance3D in root.find_children("*","MeshInstance3D",true,false):
		if vehicle!="" and part.name!=(&"GelliswickRefit" if vehicle=="gelliswick" else &"Airframe"):
			continue
		for i in part.mesh.get_surface_count():
			var name := part.get_active_material(i).resource_name
			if vehicle!="":
				if name!=FLEET[vehicle]:
					continue
			elif name not in ["Wavy glass","Cristal","modular_factory_facade_windows_glass","Pines_Acrylic","glass"] \
					or part.name==&"WeatherStation":
				continue
			var key := vehicle if vehicle!="" else str(part.name)
			if name=="Cristal":
				key = key.get_slice("_",0)
			assert(not plans.has(key) and part.transform.is_equal_approx(Transform3D.IDENTITY))
			_bake(key,i,part.mesh.surface_get_arrays(i))
			plans[key].node = str(part.name)
	root.free()

func _bake(key: String, surface: int, arrays: Array) -> void:
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var panes := []
	var fixed := PackedInt32Array()
	for group: PackedInt32Array in _islands(vertices,indices,key in DIVIDED):
		var faces := PackedVector3Array()
		for index in group:
			faces.append(vertices[index])
		var box := _bounds(faces)
		if key in DIVIDED:
			_divide(key,faces,box,panes)
			continue
		# The transport light and the Apache's optics share the window finish.
		if (key=="vega" and box.size.y<.1) or (key=="apache" and box.get_longest_axis_size()<.9):
			fixed.append_array(group)
			continue
		var pane := {"faces":faces,"bounds":box,"indices":group}
		if key in ["humvee","vega","apache"]:
			# Inner and outer skins are the same sheet of laminated glass.
			var other := panes.find_custom(func(p): return p.bounds.get_center().distance_to(box.get_center())<.065)
			if other>=0:
				panes[other].faces.append_array(faces)
				panes[other].indices.append_array(group)
				panes[other].bounds = box.merge(panes[other].bounds)
				continue
		panes.append(pane)
	panes.sort_custom(func(a,b): return a.bounds.get_center().snappedf(.01)<b.bounds.get_center().snappedf(.01))
	plans[key] = {"surface":surface,"panes":panes,"fixed":fixed,"divided":key in DIVIDED}

func _bounds(points: PackedVector3Array) -> AABB:
	var box := AABB(points[0],Vector3.ZERO)
	for p in points:
		box = box.expand(p)
	return box

## Weld the UV and normal seams of each sheet, but keep adjacent framed
## quads separate where several bays were exported as a single strip.
func _islands(vertices: PackedVector3Array, indices: PackedInt32Array, quads: bool) -> Array:
	var owner := {}
	var groups := {}
	for i in range(0,indices.size(),3):
		var triangle := indices.slice(i,i+3)
		var ids := []
		for vertex in triangle:
			var point = vertex if quads else vertices[vertex].snappedf(.001)
			if owner.has(point) and not ids.has(owner[point]):
				ids.append(owner[point])
		var id: int = i if ids.is_empty() else ids.pop_back()
		var group: PackedInt32Array = groups.get(id,PackedInt32Array())
		for previous in ids:
			group.append_array(groups[previous])
			groups.erase(previous)
		group.append_array(triangle)
		groups[id] = group
		for vertex in (triangle if ids.is_empty() else group):
			owner[vertex if quads else vertices[vertex].snappedf(.001)] = id
	return groups.values()

## The terminal, hangars and tower were glazed with large continuous quads.
## Interpolate their actual four corners along the fitted mullions. This also
## follows the outward rake and flared corners of the observation room.
func _divide(key: String, faces: PackedVector3Array, box: AABB, panes: Array) -> void:
	assert(faces.size()==6)
	var corners := []
	for v in faces:
		if not corners.has(v):
			corners.append(v)
	var side := box.size.x<box.size.z
	var u := 2 if side else 0
	corners.sort_custom(func(a,b): return a[u]<b[u] if is_equal_approx(a.y,b.y) else a.y<b.y)
	var grid := Vector2i(4,2)
	var gap := .028
	match key:
		"ControlHouse":
			var cabin := box.position.y>15
			grid = Vector2i(8 if cabin else 4,1)
			gap = .055 if cabin else .028
		"Terminal": grid = Vector2i(3,2 if side else 4)
	for y in grid.y:
		for x in grid.x:
			var p := PackedVector3Array()
			for offset in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.DOWN]:
				var t: float = (y+offset.y)/grid.y
				var a: Vector3 = corners[0].lerp(corners[2],t)
				var b: Vector3 = corners[1].lerp(corners[3],t)
				var s: float = (x+offset.x)/grid.x+(1-2*offset.x)*gap/a.distance_to(b)
				var v := a.lerp(b,s)
				v.y += (1-2*offset.y)*gap
				if key=="Terminal" and not side:
					v.y = maxf(v.y,.68)
				p.append(v)
			panes.append({"bounds":_bounds(p),"faces":PackedVector3Array([p[0],p[2],p[1],p[0],p[3],p[2]])})
