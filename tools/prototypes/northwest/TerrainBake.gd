extends SceneTree
## Shared Terrain3D authoring and export primitives. Only the resulting
## float grids and ordinary Godot meshes are shipped.
const BRUSHES := "res://addons/terrain_3d/brushes/"

var erosion := Image.load_from_file(BRUSHES + "terrain4.exr")
var flutes := Image.load_from_file(BRUSHES + "terrain3.exr")
var folds := FastNoiseLite.new()

func _terrain() -> Terrain3D:
	var terrain := Terrain3D.new()
	terrain.free_editor_textures = false
	terrain.collision_mode = Terrain3DCollision.DISABLED
	root.add_child(terrain)
	folds.seed = 43129
	folds.frequency = 0.047
	folds.fractal_octaves = 3
	return terrain

func _brush(im: Image, uv: Vector2) -> float:
	var pos := uv.clamp(Vector2.ZERO, Vector2.ONE) * Vector2(im.get_size() - Vector2i.ONE)
	var p := Vector2i(pos.floor()).min(im.get_size() - Vector2i(2, 2))
	var t := pos - Vector2(p)
	return lerpf(lerpf(im.get_pixelv(p).r, im.get_pixel(p.x+1, p.y).r, t.x),
			lerpf(im.get_pixel(p.x, p.y+1).r, im.get_pixel(p.x+1, p.y+1).r, t.x), t.y)

func _paint_sample(data: Terrain3DData, p: Vector3, world: Vector3, slope: float, exposure := 0.0) -> void:
	var veins := folds.get_noise_2d(world.x + world.z*0.4, world.y*2.8)
	var stone := smoothstep(0.40, 1.03, slope + 0.25*veins)
	stone = maxf(stone, smoothstep(56.5, 66.0, world.y + 4.0*veins))
	stone = maxf(stone, exposure)
	data.set_control_auto(p, false)
	data.set_control_base_id(p, 0)
	data.set_control_overlay_id(p, 1)
	data.set_control_blend(p, stone * smoothstep(0, 3, world.y))

func _rock(data: Terrain3DData, p: Vector3) -> float:
	var base := data.get_control_base_id(p)
	var top := data.get_control_overlay_id(p)
	if maxi(base, top) > 1 or data.get_control_auto(p) or data.get_control_hole(p):
		return -1.0
	return lerpf(base, top, data.get_control_blend(p))

func _paint_color(raw: Image, x: int, z: int, rock: float, step := Vector2.ONE) -> Color:
	var h := raw.get_pixel(x, z).r
	var curvature := 0.0
	var edge := mini(mini(x,z), mini(raw.get_width()-1-x, raw.get_height()-1-z))
	for offset in [2, 6, 16]:
		var dx := mini(maxi(1, roundi(offset / step.x)), edge)
		var dz := mini(maxi(1, roundi(offset / step.y)), edge)
		if dx > 0 and dz > 0:
			curvature += (raw.get_pixel(x-dx,z).r + raw.get_pixel(x+dx,z).r - 2.0*h) / (dx * step.x)
			curvature += (raw.get_pixel(x,z-dz).r + raw.get_pixel(x,z+dz).r - 2.0*h) / (dz * step.y)
	var shade := clampf(0.78 - curvature * 0.095, 0, 1)
	var scree := smoothstep(0.2, 3.6, curvature) * smoothstep(4, 21, h)
	return Color(shade, rock, scree, 0)

func _mesh(surface: SurfaceTool) -> ArrayMesh:
	surface.generate_normals()
	var lod := ImporterMesh.new()
	lod.add_surface(Mesh.PRIMITIVE_TRIANGLES, surface.commit_to_arrays())
	lod.generate_lods(60, 25, [])
	return lod.get_mesh()
