@tool
extends EditorScenePostImport

# Apply to the mesh resource: worn garments copy its skin and mesh, whereas
# drops, held items and thumbnails instantiate the entire imported scene.
func _post_import(scene: Node) -> Object:
	for instance: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		var mesh := instance.mesh
		for surface in mesh.get_surface_count():
			var source := mesh.surface_get_material(surface) as StandardMaterial3D
			if source == null or source.resource_name.to_lower().contains("zipper"):
				continue
			var cloth := source.duplicate() as StandardMaterial3D
			cloth.albedo_color = MaterialFactory.KHAKI.darkened(.18) if surface > 0 else MaterialFactory.KHAKI
			cloth.albedo_texture = null
			mesh.surface_set_material(surface, cloth)
	return scene
