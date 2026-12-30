extends "res://scripts/Rowboat.gd"

# Per-boat waterline home: the pier launch uses the authored launch mesh and
# the historic berth; beach boats are rowboats moored in the shallows.
var mooring := Coast.MOORING

## Bot sea-graph requirements as Vector2(min depth, swing clearance): the
## rowboat floor matches the shared .32 m navigation grid.
func nav_requirements() -> Vector2:
	return Vector2(.32, 3.2)
var rowboat_visual := false
var _mooring_settled := false
var _settle_tries := 0
const LAUNCH_SECTIONS := [Vector3(.14, .45, 1.98), Vector3(.47, .64, 1.08),
	Vector3(.70, .74, 0), Vector3(.68, .78, -1.08), Vector3(.46, .80, -2.07)]

func can_sync_to(id: int) -> bool:
	if boat_id == "eastfishtender":
		var fishing = world.net.get("fishing_boat_peers")
		return fishing is Dictionary and fishing.has(id)
	if boat_id == "easttender":
		var peers = world.net.get("cruiser_peers")
		return peers is Dictionary and peers.has(id)
	return super(id)

func passenger_prompt() -> String:
	var text := super()
	var ship := nearby_ship()
	if ship != null:
		text += preload("res://scripts/GameLang.gd").t(" | Mayús+J: subir al ", " | Shift+J: board ") \
			+ ("Gelliswick" if ship.boat_id == "eastfish" else "Aurora")
	return text

# Beach moorings come from the analytic shore profile but the hull check uses
# the baked physics mesh plus Coast.BOUNDS — where shore_shift dips the berth
# below the shrunken bounds edge (outer beach z) the check fails forever and
# the rower paddles in place. On first use, walk the mooring seaward until
# the real depth floats the hull inside the allowed rect; the berth then stays.
func settle_mooring() -> void:
	if _mooring_settled:
		return
	if not rowboat_visual or world == null or not world.has_method("get_sea_depth_at"):
		_mooring_settled = true
		return
	# The bed colliders only answer rays after their first physics step: a
	# scan that sees no water anywhere is retried instead of being trusted.
	_settle_tries += 1
	var seaward := Vector3.RIGHT
	var min_x: float = Coast.BOUNDS.grow(-3).position.x + .5
	var probe := mooring
	var wet := false
	for i in 46:
		var depth: float = world.get_sea_depth_at(probe)
		wet = wet or depth > 0.0
		# Keep the stern above its .27 m hull clearance, not .5 m: the
		# latter pushes every beach berth beyond the dry boarding radius.
		if probe.x >= min_x and depth >= .5 and world.get_sea_depth_at(probe - seaward*2.35) >= .30:
			# Only a boat still resting on its analytic berth follows the
			# correction: a restored save, a network snapshot or a rower may
			# already have placed it elsewhere.
			if occupant == 0 and position.distance_to(mooring) < .05:
				position = probe
			mooring = probe
			_mooring_settled = true
			return
		probe += seaward*.5
	if wet or _settle_tries >= 120:
		_mooring_settled = true

func _physics_process(delta: float) -> void:
	settle_mooring()
	super(delta)

func _ready() -> void:
	super()
	if visual:
		for m in visual.find_children("*","MeshInstance3D",true,false):
			m.visibility_range_end = 145
			if rowboat_visual:
				for i in m.mesh.get_surface_count():
					var base := m.get_active_material(i) as StandardMaterial3D
					if base and base.resource_name.contains("Wooden_Rowboat"):
						var paint := ShaderMaterial.new()
						paint.shader=load("res://shaders/beach_boat_paint.gdshader")
						paint.set_shader_parameter("wood",base.albedo_texture)
						var finishes := [Color("#32615e"),Color("#854a38"),Color("#3b586a"),Color("#65704d"),Color("#ac722d")]
						var enamel := Color("#28605b")
						if boat_id == "eastfishtender":
							enamel = Color("#bd652f")
						elif boat_id != "easttender":
							enamel = finishes[int(boat_id.trim_prefix("east"))-2]
						paint.set_shader_parameter("enamel", enamel)
						m.set_surface_override_material(i,paint)

func _visual_model() -> PackedScene:
	return super() if rowboat_visual else load(Coast.DIR+"launch.glb")

func _create_visual() -> Node3D:
	if rowboat_visual:
		return super()
	# Keep the rowing rig, grip coordinates and splash contacts shared with
	# the lake boat, replacing only its hull with the authored pier launch.
	var rig := super._visual_model().instantiate()
	for part in rig.find_children("*","MeshInstance3D",true,false):
		if str(part.name) not in ["OarLeft","OarRight","paddle holder"]:
			part.free()
	rig.add_child(_visual_model().instantiate())
	return rig

func _wash_sections() -> Array:
	return super() if rowboat_visual else LAUNCH_SECTIONS

func hull_mass() -> float:
	# The authored pier launch is a heavier double-ended workboat; the beach
	# rowboats keep the light skiff response.
	return 280.0 if rowboat_visual else 430.0

func contains_hull_at(pos: Vector3, yaw: float, ignore_contacts := false) -> bool:
	settle_mooring()
	return super(pos, yaw, ignore_contacts)

func clamp_to_lake(pos: Vector3) -> Vector3:
	return _float_at(pos) if contains_hull(pos) else mooring
