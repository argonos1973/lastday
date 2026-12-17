extends SceneTree
## Bake the actual mesh silhouettes, not stock tree billboards. Run windowed
## with gl_compatibility after importing alpine_pines and alpine_sprays.
const Forest = preload("res://scripts/AlpineForest.gd")
const TILE := 256

func _initialize() -> void:
	process_frame.connect(_draw_when_hidden, CONNECT_DEFERRED)
	call_deferred("_bake")

func _draw_when_hidden() -> void:
	if not DisplayServer.window_can_draw():
		RenderingServer.force_draw(false)

func _bake() -> void:
	var view := SubViewport.new()
	view.size = Vector2i.ONE * (TILE * 4)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	var camera := Camera3D.new()
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	view.add_child(camera)
	camera.make_current()
	var model := MeshInstance3D.new()
	var mat := ShaderMaterial.new()
	mat.shader = Shader.new()
	mat.shader.code = """
shader_type spatial;
render_mode unshaded, cull_disabled;
uniform sampler2D atlas : source_color, filter_linear_mipmap_anisotropic;
varying float light;
void vertex() {
	light = mix(.60, 1.08, clamp(length(VERTEX.xz) * 2.2 + VERTEX.y * .67, 0., 1.));
}
void fragment() {
	vec2 uv = (step(vec2(.5), UV2) + clamp(fract(UV), vec2(.006), vec2(.994))) * .5;
	vec4 tex = textureGrad(atlas, uv, dFdx(UV) * .5, dFdy(UV) * .5);
	ALBEDO = tex.rgb * light;
	ALPHA = tex.a;
	ALPHA_SCISSOR_THRESHOLD = .34;
}"""
	mat.set_shader_parameter("atlas", load(Forest.ASSETS + "alpine_sprays.png"))
	model.material_override = mat
	view.add_child(model)
	var result := Image.create(TILE * 4, TILE * Forest.MODELS.size(), false, Image.FORMAT_RGBA8)
	var pack := (load(Forest.ASSETS + "alpine_pines.glb") as PackedScene).instantiate()
	var row := 0
	for id: int in Forest.MODELS:
		model.mesh = pack.get_node(Forest.MODELS[id]).mesh
		camera.size = Forest.crown_width(id)
		for i in 4:
			var center := Vector3.UP * Forest.CROWN_CENTER
			var direction := Vector3.UP if i == 3 else Vector3.BACK.rotated(Vector3.UP, i * PI / 3.)
			camera.position = center + direction * 2.
			camera.look_at(center, Vector3.FORWARD if i == 3 else Vector3.UP)
			await process_frame
			await RenderingServer.frame_post_draw
			var image := view.get_texture().get_image()
			image.convert(Image.FORMAT_RGBA8)
			image.fix_alpha_edges()
			image.resize(TILE, TILE, Image.INTERPOLATE_LANCZOS)
			if image.get_used_rect().size.y < TILE / 2 or image.get_used_rect().position.y == 0:
				push_error("Empty projection: " + Forest.MODELS[id])
				quit(1)
				return
			result.blit_rect(image, Rect2i(Vector2i.ZERO, image.get_size()), Vector2i(i, row) * TILE)
		row += 1
	pack.free()
	var path := ProjectSettings.globalize_path(Forest.ASSETS + "alpine_crowns.png")
	var error := result.save_png(path)
	print("CROWNS ", result.get_size(), " ", path, " error=", error)
	quit(error)
