@tool
extends EditorScenePostImport
## The same enamel is shared by the fuselage and both rotors. Preserve the
## GLB's linear paint colours even when the importer defaults to white.
func _post_import(scene: Node) -> Object:
	for part: MeshInstance3D in scene.find_children("*", "MeshInstance3D", true, false):
		for i in part.mesh.get_surface_count():
			var material := part.get_active_material(i) as StandardMaterial3D
			if material and part.mesh.surface_get_format(i) & Mesh.ARRAY_FORMAT_COLOR:
				material.vertex_color_use_as_albedo = true
	return scene
