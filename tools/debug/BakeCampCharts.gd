extends SceneTree
## Offline only. Fill the two unused tiles next to F-01/R-01 in plates.png.
## Sample the shipped relief and coast, never bake a second terrain at runtime.

const Mountain = preload("res://scripts/HighMountainZone.gd")
const Islands = preload("res://scripts/CoastMilitary.gd")
const ATLAS := "res://assets/models/environment/field_camp/plates.png"

func _initialize() -> void:
	var atlas := Image.load_from_file(ATLAS)
	if atlas == null or atlas.get_size() != Vector2i(1024, 1024):
		push_error("Run field_camp_signs.py before baking the charts")
		quit(1)
		return
	for row in 244:
		for col in 244:
			var uv := Vector2(col, row) / 243.0
			var p := Vector2.ONE * Mountain.MASSIF_MIN + uv * Mountain.MASSIF_SPAN
			var height := Mountain.ground_height_at(Vector3(p.x, 0, p.y))
			var paper := _ink(uv, height * .014, 5.0 * fposmod(height / 5.0, 1.0))
			if Mountain._terrain_road_info(p).x < 1.45:
				paper = Color("a64b30")
			atlas.set_pixel(518 + col, 262 + row, paper)
			var shore := Vector3(640 + uv.x * 384, 0, 432 + uv.y * 384)
			var h := Islands.Landscape.height_at(shore, Islands.OFFSET) - Islands.Landscape.WATER_Y
			atlas.set_pixel(774 + col, 262 + row, _ink(uv, h * .079, fposmod(h, 2.0) * 2.5))
	var err := atlas.save_png(ATLAS)
	print("CAMP_CHARTS ", error_string(err))
	quit(err)

func _ink(uv: Vector2, height: float, contour: float) -> Color:
	var c := Color("b8c294").lerp(Color("ecdbaf"), clampf(height, 0, 1))
	if height < 0:
		c = Color("97b9ae").lerp(Color("4c7880"), -height * 2.0)
	if height > .015 and contour < .83:
		c = c.lerp(Color("6c5535"), .42)
	var grid := (uv * 8).posmod(1.0)
	if minf(grid.x, grid.y) < .029:
		c = c.lerp(Color("2e4951"), .32)
	return c
