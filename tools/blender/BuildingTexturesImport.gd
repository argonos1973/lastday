@tool
extends "res://tools/blender/RescuePaintImport.gd"
## Several packed Blender scenes use the same photographs under different
## names. Compare the actual image data at import, never on a running GPU.

func _post_import(scene: Node) -> Object:
	if get_source_file().ends_with("/frontier_works.glb"):
		super(scene)
	var keys := {}
	var shared := {}
	for part: MeshInstance3D in scene.find_children("*","MeshInstance3D",true,false):
		for i in part.mesh.get_surface_count():
			var material := part.get_active_material(i) as BaseMaterial3D
			if not material or material.has_meta(&"map_keys"):
				continue
			var slots := {}
			for slot in BaseMaterial3D.TEXTURE_MAX:
				var texture := material.get_texture(slot)
				if not texture is PortableCompressedTexture2D:
					continue
				if not keys.has(texture):
					var image := texture.get_image()
					if image == null or image.is_empty():
						continue
					var digest := HashingContext.new()
					digest.start(HashingContext.HASH_SHA256)
					digest.update(image.get_data())
					keys[texture] = "%dx%d:%d:%d:%s" % [image.get_width(),image.get_height(),
						image.get_format(),image.get_mipmap_count(),digest.finish().hex_encode()]
				var key: String = keys[texture]
				slots[slot] = key
				material.set_texture(slot,shared.get_or_add(key,texture))
			if not slots.is_empty():
				material.set_meta(&"map_keys",slots)
	return scene
