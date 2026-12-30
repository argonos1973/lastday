@tool
extends EditorScenePostImport
## The authored ceiling diffusers share a mesh across three decks. Split
## their index buffer on import, not on every ship or light switch.
func _post_import(scene: Node) -> Object:
	var house: MeshInstance3D = scene.get_node("HouseLights")
	var bridge := MeshInstance3D.new()
	bridge.name = "BridgeLights"
	scene.add_child(bridge)
	bridge.owner = scene
	bridge.transform = house.transform
	var arrays := house.mesh.surface_get_arrays(0)
	var material := house.get_active_material(0)
	var vertices: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
	var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
	var lower := PackedInt32Array()
	var upper := PackedInt32Array()
	for i in indices:
		if vertices[i].y > 9.1:
			upper.append(i)
		else:
			lower.append(i)
	for part: MeshInstance3D in [house,bridge]:
		arrays[Mesh.ARRAY_INDEX] = upper if part == bridge else lower
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		mesh.surface_set_material(0,material)
		part.mesh = mesh
	return scene
