extends SceneTree
## Bake the actual mesh silhouettes, not stock tree billboards. Run windowed
## with gl_compatibility after importing alpine_pines and alpine_sprays.
## Pass -- --west to project the mainland pack for the western sectors.
const Forest = preload("res://scripts/AlpineForest.gd")
const Trees = preload("res://scripts/FlightTrees.gd")
const TILE := 256
var view := SubViewport.new()
var camera := Camera3D.new()

func _initialize() -> void:
	process_frame.connect(_draw_when_hidden, CONNECT_DEFERRED)
	call_deferred("_bake")

func _draw_when_hidden() -> void:
	if not DisplayServer.window_can_draw():
		RenderingServer.force_draw(false)

func _bake() -> void:
	view.size = Vector2i.ONE * (TILE * 4)
	view.transparent_bg = true
	view.render_target_update_mode = SubViewport.UPDATE_ALWAYS
	root.add_child(view)
	camera.projection = Camera3D.PROJECTION_ORTHOGONAL
	view.add_child(camera)
	camera.make_current()
	if "--west" in OS.get_cmdline_user_args():
		await _west()
		return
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
		if not await _project(result,id,row):
			return
		row += 1
	pack.free()
	_save(result,Forest.ASSETS + "alpine_crowns.png")

func _west() -> void:
	var world := preload("res://scripts/RowboatRegression.gd").TestWorld.new()
	root.add_child(world)
	world._load_forest_tree_pack()
	var result := Image.create(TILE*4,TILE*2,false,Image.FORMAT_RGBA8)
	for id: int in [Trees.FOREST,Trees.BIRCH]:
		var basis := Basis(Vector3.RIGHT,-PI*.5).scaled(Vector3.ONE / Trees.TOP[id])
		world._create_individual_tree_visual("Tree",Vector3.ZERO,id,Transform3D(basis,Vector3.ZERO))
		var tree := world.get_node("Tree")
		tree.reparent(view,false)
		for part: MeshInstance3D in tree.get_children():
			var source := part.mesh.surface_get_material(0)
			var mat := StandardMaterial3D.new()
			mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			if source is ShaderMaterial:
				mat.albedo_texture = source.get_shader_parameter("albedo_texture")
				mat.albedo_color = source.get_shader_parameter("albedo_tint")
				mat.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA_SCISSOR
				mat.alpha_scissor_threshold = source.get_shader_parameter("alpha_cutoff")
				mat.cull_mode = BaseMaterial3D.CULL_DISABLED
			else:
				mat.albedo_texture = source.albedo_texture
				mat.albedo_color = source.albedo_color
			part.material_override = mat
		if not await _project(result,id,id):
			return
		tree.free()
	world.free()
	_save(result,Forest.WEST_CROWNS)

func _project(result: Image, id: int, row: int) -> bool:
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
		var rect := image.get_used_rect()
		var narrow_top := id < Trees.PINE and i == 3
		if rect.size.y < (TILE/6 if narrow_top else TILE/2) or rect.position.y == 0:
			push_error("Invalid crown projection %d/%d: %s" % [id,i,rect])
			quit(1)
			return false
		result.blit_rect(image, Rect2i(Vector2i.ZERO,image.get_size()),Vector2i(i,row)*TILE)
	return true

func _save(result: Image, filename: String) -> void:
	var path := ProjectSettings.globalize_path(filename)
	var error := result.save_png(path)
	print("CROWNS ", result.get_size(), " ", path, " error=", error)
	quit(error)
