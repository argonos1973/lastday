extends "res://scripts/Sailboat.gd"

## Velero grande habitable — "LargeSailboat".
##
## Modelo base: el sloop actual (scripts/Sailboat.gd, HEAD 2ea2aae):
##   - 7,2 m de eslora, 950 kg, 19 m2 de vela, TOP_SPEED 7,0 m/s,
##     BERTH (512.5, .065, 685.15), timonel + 3 tripulantes (CREW_SEATS),
##     física de vela en simulate(), autopilot_input(), docking_route(),
##     ocupación/reserva/red/guardado heredados de Rowboat.gd / EastBoat.gd.
## Este barco hereda TODO eso y añade, sin tocar Sailboat.gd:
##   1. Casco mayor (15,1 m, 4,55 m de manga, calado 1,0 m, 6.500 kg).
##   2. Bodega persistente (peso + slots) con store_item / take_item / list.
##   3. Camarote habitable: 2 literas, cocina, refugio; se duerme a bordo.
##   4. Remolque de un bote de remos por popa (tow_boat / release_tow).
##   5. Ancla (drop_anchor / raise_anchor) con fondo máximo por la cadena.
##
## Convenciones (iguales que el sloop): +X babor, +Y arriba, +Z proa,
## rotation.y crece cuando la proa gira a babor. La popa es -Z, la proa +Z.
## El camarote está a proa de la bañera (z +1,2 .. +5,0); la bodega, bajo
## la cubierta, se abre por la escotilla de la bañera (z -0,6).
##
## NOTA DE ALCANCE — física heredada: Sailboat.simulate() usa las
## constantes del sloop (MASS 950, TOP_SPEED 7,0, HULL_SPEED 3,6...).
## GDScript no permite redefinir una const del padre, así que la masa /
## velocidad del casco grande se aplican como límites POST-paso en
## _physics_process() (_apply_large_boat_limits): velocidad máxima propia,
## ancla fija y arrastre del remolque. Para una física nativa completa
## habría que convertir esas const en vars en Sailboat.gd (ver
## INTEGRACION.md, punto 4). El barco es navegable y coherente sin eso.
##
## Clima: Main consulta is_sheltered() a través de
##   _player_aboard_weather_cover() — dentro del camarote no moja la lluvia
##   y la caseta cuenta como refugio térmico; el pozo y la cubierta siguen
##   expuestos. galley_heat_at() reparte el calor de la cocina encendida.
## Modelo visual: aparejo animado del balandro y casco, cubierta, caseta,
## camarote y herrajes propios de Blender en sloop_deckhouse.glb.

const ItemScript = preload("res://scripts/Item.gd")
const EastCoastRef = preload("res://scripts/EastCoast.gd")
const AuroraConsole = preload("res://scripts/AuroraConsole.gd")

# ------------------------------------------------------------------ casco
const LARGE_BERTH := Vector3(524.2, .065, 694.2)
const PREVIOUS_LARGE_BERTH := Vector3(524.2, .065, 694.8)
const LEGACY_LARGE_BERTH := Vector3(523.0, .065, 694.8)
const HULL_SCALE := Vector3(1.9, 1.70, 2.1)
const HOLD_ID := "eastlarge_hold"
var action_id := HOLD_ID
var action_type := "ship_hold"
var display_name := "Bodega del Aurora"
const VESSEL_NAME := "Aurora"
var _wheel: Node3D
var _anchor: Node3D
var _console: AuroraConsole
var _camera_hull: TriangleMesh
var _local_bunk := false
var _last_tender_id := "easttender"
const LARGE_LENGTH := 15.1
const LARGE_BEAM := 4.55
const LARGE_HALF_LENGTH := 7.55
const LARGE_HALF_BEAM := 2.27
const LARGE_DRAFT := 1.0          # calado: MIN_DEPTH del sloop era .45

## 15,1 m de eslora pivotando con un metro de calado: el grafo marino del bot
## solo admite celdas rodeadas de agua profunda en todo el radio de maniobra.
func nav_requirements() -> Vector2:
	return Vector2(LARGE_DRAFT + .18, 7.8)
const LARGE_MASS := 6500.0         # sloop: 950 kg
const LARGE_SAIL_AREA := 46.0      # sloop: 19 m2
const LARGE_TOP_SPEED := 6.5       # sloop: 7,0 m/s — más grande, más estable, algo más lento
const LARGE_HULL_SPEED := 5.3      # sloop: 3,6 m/s
const LARGE_CREW_TOTAL := 6        # timonel + 3 en bañera + 2 en literas
const LARGE_BOARD_DISTANCE := 5.5  # sloop: PIER_BOARD_DISTANCE 4,2
const WHEEL_POS := Vector3(0, 1.78, -4.70)
const WHEEL_RADIUS := 0.42
# Perfiles del crucero en metros; se mantiene la misma planta que la cubierta
# habitable y la máscara de agua. El nuevo casco no modifica la colisión.
const CRUISER_STERN := -7.45
const CRUISER_BOW := 7.55
const AFT_DECK := -6.0
const FOREDECK := 5.20
const RAIL_MARGIN := .20
const WHEEL_REACH := 1.2
const OVERBOARD_SPEED := 3.0
const CRUISER_SECTIONS := [Vector3(.24, .66, 6.40), Vector3(1.06, 1.0, 3.40),
	Vector3(1.38, 1.13, 0), Vector3(1.31, 1.29, -3.40), Vector3(.61, 1.74, -7.20)]
const SHEET_GUIDE_Y := 4.02

# ------------------------------------------------------------------ bodega
const HOLD_SLOTS := 24
const HOLD_MAX_WEIGHT := 600.0     # kg
const HOLD_HEAVY_FRACTION := 0.75  # a partir de aquí la carga frena el barco
const HOLD_SLOWEST_FACTOR := 0.75   # con la bodega llena, tope de velocidad x0,75

# ------------------------------------------------------------------ camarote
const BUNKS := 2
const CABIN_SOLE := .60
const COCKPIT_SOLE := .68
const BUNK_POS := [Vector3(-.69, 1.25, 4.0), Vector3(.69, 1.25, 4.0)]
const GALLEY_POS := Vector3(-.815, 1.80, 1.70)
const ROD_SOCKET := Vector3(-.87, 1.74, -5.80)
const ROD_TIP := Vector3(-.61, 2.14, -1.70)
const TROLL_SECONDS := PlayerController.FISHING_IDLE_DURATION + 2.0
const GALLEY_SECONDS := 10.0
const HOLD_HATCH_POS := Vector3(0.0, .70, -1.0)
const PORTLIGHT_POS := [Vector3(-1.38, 2.72, 1.68), Vector3(-1.26, 2.72, 3.0), Vector3(-.88, 2.72, 4.25),
	Vector3(1.38, 2.72, 1.68), Vector3(1.26, 2.72, 3.0), Vector3(.88, 2.72, 4.25)]
const CABIN_DOOR_POS := Vector3(.55, 1.0, .8)
const MAST_POS := Vector3(0.0, 0.0, 2.62)  # posición del preview; no tapa la puerta
const SLEEP_RATE := 1.0            # segundos de sueño recuperado por segundo (x1: tiempo real)

# ------------------------------------------------------------------ remolque
const TOW_ROPE_LENGTH := 9.0       # distancia popa -> proa del bote remolcado
const TOW_ATTACH_DISTANCE := 12.0  # hay que estar a <= 12 m del bote para atarlo
const TOW_BREAK_DISTANCE := 22.0   # si se aleja más, la cuerda se rompe
const TOW_SPEED_FACTOR := 0.88     # remolcar un bote frena un 12 %

# ------------------------------------------------------------------ ancla
const ANCHOR_CHAIN := 15.0         # metros de cadena
const ANCHOR_MIN_DEPTH := 0.8      # menos agua: no hay donde fondear
const ANCHOR_MAX_DEPTH := 12.0     # más fondo: la cadena no llega (ANCLAR FALLA)
const ANCHOR_MAX_SPEED := 0.5      # para echar el ancla hay que ir casi parado
const ANCHOR_DROP_Z := 8.20
const ANCHOR_CROWN_OFFSET := .90
const ANCHOR_WINDLASS := Vector3(0, 2.20, 6.65)
const ANCHOR_ROLLER := Vector3(0, 2.18, 7.74)

# ------------------------------------------------------------------ estado
var hold_items: Array = []         # Array[Item]; Item es class_name de Item.gd
var anchored := false
var anchor_position := Vector3.INF
var anchor_yaw := 0.0
var anchor_depth := 0.0
var towed_boat: Node = null        # bote de remos remolcado (Rowboat/EastBoat)
var towed_boat_id := ""
var sleepers: Dictionary = {}      # peer_id (int) -> {"bunk": int, "seconds": float}
var _walk_time: Dictionary = {}
var _water_exit: Dictionary = {}
var sails_lowered := true
var cabin_lights := false:
	set(on):
		if cabin_lights != on and _console != null:
			_console.cabin(on)
		cabin_lights = on
var position_lights := false:
	set(on):
		if position_lights != on and _console != null:
			_console.navigation(on)
		position_lights = on
var _pending_tow_id := ""
var _tow_rope: MeshInstance3D = null
var _anchor_visual: MultiMeshInstance3D
var _anchor_home := Transform3D.IDENTITY
var _anchor_fixed := Transform3D.IDENTITY
var _anchor_progress := 0.0
var _anchor_view_initialized := false
var _station_timer: Timer
var _station_peer := 0
var _station_slot := -1
var _station_food: Item
var _station_action := ""
var _station_close_up := false
var _pending_station := ""
var _station_remaining := 0.0
var _pan_fish := false
var _line_drop := Vector3.ZERO
var _fishing_rod: Node3D
var _fishing_line: MeshInstance3D
var _galley_heat: MeshInstance3D
var _fish_prop: Node3D


func _ready() -> void:
	super()
	# Sailboat._ready() pone mooring = BERTH (el amarre del sloop); el
	# grande usa el suyo, así que se asigna DESPUÉS de super().
	mooring = LARGE_BERTH
	# El sloop pone la caja de colisión a 2,3 x 0,95 x 7,0; el casco grande
	# necesita la suya: 4,7 x 1,35 x 15,2, centrada como en Sailboat._ready().
	for child in get_children():
		if child is CollisionShape3D and child.shape is BoxShape3D:
			(child.shape as BoxShape3D).size = Vector3(4.7, 1.35, 15.2)
			child.position = Vector3(0, .55, .05)
	set_meta("contents", [])
	_station_timer = Timer.new()
	_station_timer.one_shot = true
	_station_timer.timeout.connect(_finish_station)
	add_child(_station_timer)
	if _authority():
		_update_position_lights()
	if visual != null:
		var console := AuroraConsole.new()
		if console.mount(visual):
			_console = console
			_console.cabin(cabin_lights)
			_console.navigation(position_lights)
		visual.find_child("TimberHull", true, false).visibility_range_end = 420.0
		_fishing_rod = visual.find_child("FishingRod", true, false)
		_fishing_line = _make_rope_mesh("FishingLine")
		(_fishing_line.get_meta("rope_material") as StandardMaterial3D).albedo_color = Color(.88, .93, .88)
		_galley_heat = visual.find_child("GalleyHeat", true, false)
		_galley_heat.hide()
		_fish_prop = load("res://assets/models/props/fish.glb").instantiate()
		_fish_prop.scale *= GameConst.CATCH_LENGTH / GameConst.FISH_PROP_LENGTH
		_fish_prop.hide()
		visual.add_child(_fish_prop)
		for part: MeshInstance3D in _fish_prop.find_children("*", "MeshInstance3D", true, false):
			part.layers = 1 << 17
			part.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			part.visibility_range_end = 55.0
		_tow_rope = _make_rope_mesh("TowRope")
		_tow_rope.visible = false
		_create_anchor_chain()


func _water_fx_scale() -> Vector2:
	return Vector2(HULL_SCALE.x, HULL_SCALE.z)


func _wash_sections() -> Array:
	return CRUISER_SECTIONS


func _detail_model() -> PackedScene:
	return load("res://assets/models/props/cruiser_details.glb")


func _create_visual() -> Node3D:
	# The parent animates the outer transform with swell every frame.
	var rig := super()
	rig.scale = HULL_SCALE
	# El casco antiguo se ampliaba de 7 a 15 metros: daba una popa demasiado
	# cuadrada. Conservamos mástil, velas, orza y timón animados, pero el casco
	# exterior ahora tiene sus propias secciones suaves, manga y acabado.
	for part_name in ["Hull", "DeckAndRails", "Cockpit", "Hardware", "QuarterNamePort", "QuarterNameStarboard", "TillerArm"]:
		var part := rig.find_child(part_name, true, false)
		if part != null:
			part.visible = false
	# La rueda sustituye tanto a la caña como a su extensión telescópica.
	if is_instance_valid(_extension_node):
		_extension_node.visible = false
	# Raise both feet clear of the traveller. Move the jib along the forestay
	# rather than lifting it off the wire, and retain the original masthead.
	if is_instance_valid(_jib_node):
		_jib_node.position += _jib_rest_basis.y * 1.15
		_jib_rest_basis.y *= .86
		_jib_node.basis = _jib_rest_basis
	if is_instance_valid(_boom_node):
		_boom_node.position.y += .66
		_boom_node.find_child("MainSail", true, false).scale.y = .92
	var assembly := Node3D.new()
	assembly.add_child(rig)
	# Casco de madera, cubierta clara y franjas en el pie de las velas.
	for cloth in [_main_material, _jib_material]:
		if cloth != null:
			cloth.set_shader_parameter("cruiser_stripes", 1.0)
			cloth.set_shader_parameter("cloth", Color(.98, .98, .97))
	var fittings: Node3D = load("res://assets/models/props/sloop_deckhouse.glb").instantiate()
	assembly.add_child(fittings)
	# Only the rig is scaled from Esperanza. Cache the fixed geometry in
	# Aurora metres, without a moving triangle collider on the server.
	var deck := fittings.find_child("Deckhouse", true, false) as MeshInstance3D
	var hull := fittings.find_child("TimberHull", true, false) as MeshInstance3D
	var mast := rig.find_child("Rig", true, false) as MeshInstance3D
	var faces := deck.mesh.get_faces()
	faces.append_array(hull.mesh.get_faces())
	faces.append_array(rig.transform * mast.mesh.get_faces())
	_camera_hull = TriangleMesh.new()
	_camera_hull.create_from_faces(faces)
	_apply_cruiser_finish(fittings)
	_wheel = fittings.find_child("Wheel", true, false)
	_anchor = fittings.find_child("Anchor", true, false)
	if _anchor != null:
		_anchor_home = _anchor.transform
	var fibre := ShaderMaterial.new()
	fibre.shader = load("res://shaders/tow_rope.gdshader")
	for rope: MeshInstance3D in _ropes.values():
		rope.mesh = ArrayMesh.new()
		rope.material_override = null
		rope.set_meta("rope_material", fibre)
		rope.visibility_range_end = 120.0
	return assembly


func _set_rope(rope_name: String, _a: Vector3, _b: Vector3, _sag := 0.0) -> void:
	# Called by the inherited rig animation. The cruiser has roof-mounted
	# blocks and cockpit winches, not the little sloop's floor/hand anchors.
	var rope: MeshInstance3D = _ropes.get(rope_name)
	if rope == null or _boom_node == null or _jib_node == null:
		return
	var rig := rope.get_parent() as Node3D
	var from_ship := rig.transform.affine_inverse()
	var traveller := from_ship * Vector3(0, SHEET_GUIDE_Y, 1.05)
	var route := PackedVector3Array()
	match rope_name:
		"mainsheet":
			var from_boom := rig.global_transform.affine_inverse() * _boom_node.global_transform
			route = PackedVector3Array([from_boom * BOOM_SHEET_POINT, traveller])
		"mainsheet_tail":
			route = PackedVector3Array([traveller, from_ship * Vector3(1.40,SHEET_GUIDE_Y,.50),
				from_ship * Vector3(1.40,1.94,-.65)])
		"jib_sheet", "lazy_sheet":
			var side := (1.0 if jib >= 0.0 else -1.0) * (-1.0 if rope_name == "lazy_sheet" else 1.0)
			var from_jib := rig.global_transform.affine_inverse() * _jib_node.global_transform
			route = PackedVector3Array([from_jib * Vector3(0,1.0,-2.24),
				from_ship * Vector3(side*1.40,SHEET_GUIDE_Y,.50), from_ship * Vector3(side*1.40,1.94,-.65)])
	_set_rope_path(rope, route, .025 if rope_name == "lazy_sheet" else .008, .008)


func _apply_cruiser_finish(fittings: Node3D) -> void:
	# El GLB de cubierta/camarote es procedural y comparte la textura de teca
	# del sloop; sin este pase la cubierta nueva se veía como resina plana.
	var wood: Texture2D = load(WOOD_TEXTURE) if ResourceLoader.exists(WOOD_TEXTURE) else null
	for mesh_node: MeshInstance3D in fittings.find_children("*", "MeshInstance3D", true, false):
		for surface in mesh_node.mesh.get_surface_count():
			var base := mesh_node.get_surface_override_material(surface) as StandardMaterial3D
			if base == null:
				base = mesh_node.mesh.surface_get_material(surface) as StandardMaterial3D
			if base == null:
				continue
			var finish := base.duplicate() as StandardMaterial3D
			var material_name := base.resource_name.to_lower()
			if mesh_node.name == &"GalleyHeat":
				finish.emission_enabled = true
				finish.emission = Color(1.0, .16, .025)
				finish.emission_energy_multiplier = 2.5
			elif material_name.begins_with("lume "):
				finish.emission_enabled = true
				finish.emission = finish.albedo_color
				finish.emission_energy_multiplier = .78
			elif material_name.find("petrol") >= 0:
				finish.albedo_color = Color(.045, .15, .18)
				finish.roughness = .8
			elif material_name.find("planking") >= 0 and wood != null:
				finish.albedo_texture = wood
				finish.albedo_color = Color(.85, .84, .80) if mesh_node.name == &"TimberHull" else Color.WHITE
				finish.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
				finish.roughness = .43
				finish.clearcoat_enabled = true
				finish.clearcoat = .18
			elif material_name.find("smoked") >= 0:
				finish.albedo_color = Color(.07, .17, .21, .52)
				finish.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
				finish.roughness = .12
			mesh_node.set_surface_override_material(surface, finish)


func can_sync_to(id: int) -> bool:
	var peers = world.net.get("cruiser_peers")
	return peers is Dictionary and peers.has(id)


func find_exit_at(at: Vector3, heading_yaw := NAN) -> Dictionary:
	# The berth lies alongside the outer walkway, beyond the smaller sloop's probes.
	var deck := Vector3(512.0, .78, 695.1)
	var yaw := rotation.y if is_nan(heading_yaw) else heading_yaw
	if at.distance_to(LARGE_BERTH) < 5 and _boarding_distance_local((deck-at).rotated(Vector3.UP,-yaw)) <= LARGE_BOARD_DISTANCE:
		var hit := _shore_hit(deck)
		if not hit.is_empty() and absf(hit.position.y - deck.y) < .25 and _exit_clear(hit.position + Vector3.UP*.08):
			return {"position": hit.position + Vector3.UP*.08}
	return super(at, heading_yaw)


func _make_rope_mesh(mesh_name: String) -> MeshInstance3D:
	var rope := MeshInstance3D.new()
	rope.name = mesh_name
	rope.mesh = ArrayMesh.new()
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(.55, .48, .32)
	mat.roughness = .95
	if mesh_name == "TowRope":
		var fibre := ShaderMaterial.new()
		fibre.shader = load("res://shaders/tow_rope.gdshader")
		rope.set_meta("rope_material", fibre)
	else:
		mat.albedo_color = Color(.22,.25,.26)
		mat.metallic = .7
		rope.set_meta("rope_material", mat)
	rope.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	rope.visible = false
	add_child(rope)
	return rope


# ================================================================ casco
# La geometría del casco es la del sloop escalada: los mismos puntos de
# muestreo de contains_hull_at(), con el calado y la eslora grandes.

func hull_contact_half_length() -> float:
	return LARGE_HALF_LENGTH


func hull_contact_radius() -> float:
	return LARGE_HALF_BEAM


func hull_mass() -> float:
	return LARGE_MASS


func collision_velocity() -> Vector3:
	return velocity


func add_collision_velocity(delta_v: Vector3) -> void:
	if not delta_v.is_finite():
		return
	velocity += delta_v
	velocity.y = 0.0
	if velocity.length() > _current_top_speed():
		velocity = velocity.normalized() * _current_top_speed()


func deck_contains(local: Vector3) -> bool:
	return absf(local.x) <= LARGE_HALF_BEAM and local.z >= -LARGE_HALF_LENGTH \
		and local.z <= LARGE_HALF_LENGTH and local.y > .3


func contains_hull_at(pos: Vector3, yaw: float, ignore_contacts := false) -> bool:
	if not _inside_boating_bounds(pos):
		return false
	var heading := Vector3(sin(yaw), 0, cos(yaw))
	var side := Vector3(cos(yaw), 0, -sin(yaw))
	# Mismo patrón que Sailboat.contains_hull_at() (L1143-1181): centro con
	# el calado completo, extremos y costados con calado parcial. Escala
	# 15,1 m de eslora / 4,55 m de manga; el calado es LARGE_DRAFT (1,0).
	for sample: Array in [[0.0, 0.0, LARGE_DRAFT], [7.2, 0.0, .04], [-7.1, 0.0, .14],
			[-7.1, 2.05, .04], [-7.1, -2.05, .04], [0.0, 2.4, .04], [0.0, -2.4, .04],
			[3.6, 0.0, .75], [-3.8, 0.0, .72], [3.6, 1.7, .04], [3.6, -1.7, .04],
			[-3.8, 2.3, .04], [-3.8, -2.3, .04]]:
		var point: Vector3 = pos + heading * float(sample[0]) + side * float(sample[1])
		if EastCoastRef.pier_hull_blocked(point):
			return false
		if _hull_depth(point) < float(sample[2]):
			return false
	if not ignore_contacts and not _contacts_clear(pos, yaw, .045):
		return false
	return true


func boarding_distance(pos: Vector3) -> float:
	return _boarding_distance_local(to_local(pos))


func _exit_dims() -> Vector2:
	return Vector2(LARGE_HALF_BEAM, LARGE_HALF_LENGTH)

func _board_reach() -> float:
	return LARGE_BOARD_DISTANCE

func _boarding_distance_local(local: Vector3) -> float:
	var nearest := Vector3(clampf(local.x, -LARGE_HALF_BEAM, LARGE_HALF_BEAM), 0,
		clampf(local.z, -LARGE_HALF_LENGTH, LARGE_HALF_LENGTH))
	return Vector2(local.x - nearest.x, local.z - nearest.z).length()


func can_board_from(pos: Vector3) -> bool:
	if not (_networked() or _authority()) or not pos.is_finite() or absf(pos.y - global_position.y) > 3.0:
		return false
	var distance := boarding_distance(pos)
	if pos.y > EastCoastRef.WATER_Y:
		return distance <= LARGE_BOARD_DISTANCE # Reach the outer walkway.
	# Swimmers can grab the outside of the hull, not climb up through the keel.
	var depth := EastCoastRef.WATER_Y - pos.y
	return distance > 0.0 and distance <= 3.0 and depth <= PlayerController.SWIM_SUBMERGED + .25


func _boarding_clear(sender: int) -> bool:
	if carries(sender):
		return false
	if _bot_proxy(sender) != null:
		return true # The parent checks the bot's shore position.
	var body := _actor_for(sender) if sender == local_peer() else _rider_proxy(sender)
	# A dedicated server can have a registered peer before its body exists.
	var pos: Vector3 = body.global_position if body != null else world.net.players[sender].get("pos", Vector3.INF)
	if not can_board_from(pos) or (body != null and (body.get("is_jumping") == true or body.get("_is_falling_from_height") == true)):
		return false
	if pos.y > EastCoastRef.WATER_Y:
		# Only a real shore or walkway supports the longer boarding reach.
		# The hull origin is below the surface, even on the splashdown frame.
		var ground := _shore_hit(pos)
		return not ground.is_empty() and absf(ground.position.y - pos.y) <= .25
	var local := to_local(pos)
	var side := to_global(Vector3(clampf(local.x, -LARGE_HALF_BEAM, LARGE_HALF_BEAM), .65,
		clampf(local.z, CRUISER_STERN, CRUISER_BOW)))
	var surface := Vector3(pos.x, EastCoastRef.WATER_Y, pos.z)
	var ray := PhysicsRayQueryParameters3D.create(surface, side, 1)
	ray.hit_from_inside = true
	ray.exclude = [get_rid(), body.get_rid()] if body is CollisionObject3D else [get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(ray).is_empty()


func get_interaction_text(actor = null) -> String:
	if reserved_by != 0 and occupant != reserved_by:
		return GameLang.t("Aurora · crucero reservado por un superviviente", "Aurora · cruising yacht reserved by a survivor")
	if actor != null and actor.get("_is_swimming") == true and (occupant == 0 or (_crew_count() < CREW_SEATS and _bot_proxy(occupant) == null)):
		return GameLang.t("Aurora · [J] volver a subir", "Aurora · [J] climb back aboard")
	if anchored:
		return GameLang.t("Aurora · fondeado - [F] subir", "Aurora · at anchor - [F] board")
	if occupant == 0:
		return GameLang.t("Aurora · [F] subir al timón", "Aurora · [F] board at the helm")
	if _crew_count() < CREW_SEATS and _bot_proxy(occupant) == null:
		return GameLang.t("Aurora · [F] subir como pasajero", "Aurora · [F] board as a passenger")
	return GameLang.t("Aurora · completo", "Aurora · full")


func bunk_pose_position(bunk: int) -> Vector3:
	# Seat the curled clip's cheek on the pillow at y=1.3175,
	# x=+/-.61, z=4.72; the skeleton root is offset from that contact.
	var center: Vector3 = BUNK_POS[clampi(bunk, 0, BUNKS - 1)]
	return Vector3(signf(center.x) * 1.07, 1.276, 3.66)


func _seat_origin(seat: int) -> Vector3:
	# Asientos heredados: -1 timón, 0..2 bañera (Sailboat._seat_origin).
	# Asientos nuevos: 3 y 4 son las literas del camarote.
	if seat >= CREW_SEATS:
		return BUNK_POS[clampi(seat - CREW_SEATS, 0, BUNKS - 1)]
	var id := occupant if seat < 0 else int(crew[seat])
	if sleepers.has(id):
		return bunk_pose_position(int(sleepers[id].bunk))
	if seat < 0:
		# Pies en el piso real (y=.68), detrás del pedestal de la rueda.
		return Vector3(0, .68, -5.10)
	# Las plazas del balandro NO deben escalarse x1.9: los tripulantes
	# acababan colgando fuera de la borda, por encima de la teca.
	# La altura se mide sobre el cojín real (top ~=1.22), no el agua.
	var side := signf(_side_blend) if absf(_side_blend) > .01 else windward
	var crew_z := [-4.12, -2.88, -1.65]
	return Vector3(side * 1.06, 1.22, float(crew_z[clampi(seat, 0, CREW_SEATS - 1)]))

func rider_pose(actor: Node) -> Dictionary:
	var pose := super(actor)
	if pose.is_empty():
		return pose
	var id := occupant if actor == passenger else int(crew_actors.find_key(actor))
	if sleepers.has(id):
		pose["bunk"] = true
	elif actor == passenger:
		pose.seat = Transform3D(Basis.IDENTITY, _seat_origin(-1))
		# No reutilizar CrewPort: es una animación SENTADA del balandro.
		# El jugador usa idle erguido y contactos IK en manos y pies.
		pose.standing_helm = true
		pose.helm = true
		pose.t = 0.0
		pose.clip = "StandingHelm"
		for hand: String in ["left","right"]:
			var side := 1.0 if hand == "left" else -1.0
			# Regrip the upper rim rather than dragging a hand under the
			# wheel at full rudder, beyond the standing character's reach.
			var angle := side * .45 + clampf(-rudder * 2.6, -.35, .35)
			var radial := Vector3(side * cos(angle), side * sin(angle), 0)
			pose[hand] = WHEEL_POS + WHEEL_RADIUS * radial
			pose[hand+"_axis"] = Vector3(-radial.y,radial.x,0)
			pose[hand+"_palm"] = -radial
			pose[hand+"_foot"] = Vector3(side * .22, .68, -5.10)
	else:
		# The cruiser has a padded backrest. Rest the hands over the front
		# edge of this cushion, not on the much lower gunwale of the sloop.
		pose.t = minf(pose.t, .15)
		var side: float = pose.side
		for hand: String in ["left", "right"]:
			var along := .39 if hand == "left" else -.39
			pose[hand] = pose.seat.origin + Vector3(-side * .26, .07, side * along)
			pose[hand + "_palm"] = Vector3(side, -.35, 0)
	return pose


func is_at_helm(peer_id: int) -> bool:
	return occupant != 0 and occupant == peer_id and not occupant_standing and not sleepers.has(peer_id)


func _near_wheel(feet: Vector3) -> bool:
	return feet.distance_to(Vector3(0, COCKPIT_SOLE, -5.10)) <= WHEEL_REACH


func _cabin_rect_blocked(local: Vector2, center: Vector2, half: Vector2, margin := .25) -> bool:
	return absf(local.x - center.x) <= half.x + margin and absf(local.y - center.y) <= half.y + margin


func _cabin_floor_walkable(local: Vector2) -> bool:
	# Los límites y muebles se evalúan sobre el centro del cuerpo, con un
	# margen aproximado de medio cuerpo (.25 m). Así la colisión representa el
	# hueco real, no solo un punto infinitamente fino.
	if local.y < .95 or local.y > 4.72 or absf(local.x) > cabin_floor_half_width(local.y) - .20:
		return false
	# Escalones de la compañía, en el lado de estribor.
	if local.y < 1.48 and local.x >= .21 and local.x <= .92:
		return true
	# El mástil baja por el salón; se rodea por estribor.
	if Vector2(local.x, local.y - MAST_POS.z).length() <= .42:
		return false
	# Cocina de babor-popa, sofá de babor y literas de proa.
	if _cabin_rect_blocked(local, Vector2(-.94, 1.42), Vector2(.41, .545)):
		return false
	if _cabin_rect_blocked(local, Vector2(-1.00, 2.20), Vector2(.33, .525)):
		return false
	if local.y >= 3.10 and absf(local.x) > .20:
		return false
	return true


# Same continuous sections as tools/blender/aurora_hull.py, including on a
# dedicated server where the rendered shell never exists.
func _station(z: float) -> float:
	return clampf((z - CRUISER_STERN) / (CRUISER_BOW - CRUISER_STERN), 0.0, 1.0)


func deck_half_width(z: float) -> float:
	var t := _station(z)
	return 2.21 - (t - .38) * (t - .38) * (2.90 + 2.76 * pow(t, 5))


func _sheer(t: float) -> float:
	return 1.59 + (t - .40) * (t - .40) * (.68 + .76 * t)


func _keel(t: float) -> float:
	if t < .46:
		return -.53 + .58 * pow((.46 - t) / .46, 2)
	var u := (t - .46) / .54
	return -.53 + .30 * u * u + .85 * pow(u, 8)


func cabin_half_width(z: float) -> float:
	return minf(1.44, deck_half_width(z) - .56)


func cabin_floor_half_width(z: float) -> float:
	var t := _station(z)
	var sheer := _sheer(t)
	var keel := _keel(t)
	var fraction := pow(clampf((CABIN_SOLE - keel) / (sheer - keel), 0.0, 1.0), 1.0 / 1.05)
	var inside := deck_half_width(z) * pow(sin(fraction * PI * .5), .82) - .075
	return minf(cabin_half_width(z) - .06, inside)


func side_deck_height(local: Vector2) -> float:
	var sheer := _sheer(_station(local.y))
	return sheer + .045 * (1.0 - pow(local.x / deck_half_width(local.y), 2))


func boat_local_walkable(local: Vector2) -> bool:
	if not local.is_finite() or local.y < CRUISER_STERN + RAIL_MARGIN or local.y > 7.0 \
			or absf(local.x) > deck_half_width(local.y) - RAIL_MARGIN:
		return false
	# Leave room around the windlass instead of walking through its spindle.
	if local.y > FOREDECK:
		return local.y < 6.30 or absf(local.x) >= .42
	if local.y <= AFT_DECK:
		return true
	if local.y < -5.55:
		return absf(local.x) >= 1.64
	# Cockpit benches, wheel pedestal and cabin furniture are solid. The
	# steps at the front of the well are the only crossing to the side decks.
	if local.y < -1.20 and absf(local.x) <= .60:
		if absf(local.x) < .34 and absf(local.y + 4.58) < .36:
			return false
		return true
	if local.y >= -1.20 and local.y < .68 and absf(local.x) <= .68:
		return true
	if local.y >= -.20 and local.y <= .44:
		return true
	if local.y >= .68 and local.y <= 1.48 and local.x >= .21 and local.x <= .92:
		return true
	if _cabin_floor_walkable(local):
		return true
	return absf(local.x) >= cabin_half_width(local.y) + .20


func boat_local_path_clear(from: Vector2, to: Vector2) -> bool:
	# Los extremos por sí solos permitirían saltar del camarote a la cubierta
	# lateral atravesando el costado; la trayectoria también debe ser caminable.
	if not boat_local_walkable(from) or not boat_local_walkable(to):
		return false
	var steps := maxi(1, ceili(from.distance_to(to) / .08))
	for i in range(1, steps):
		if not boat_local_walkable(from.lerp(to, float(i) / steps)):
			return false
	return true


func clamp_boat_local_move(current: Vector2, desired: Vector2) -> Vector2:
	# The side decks bend and narrow to 16 cm of usable centreline. Slide
	# along the rail on the way out and the cabin on the way back. Only
	# correct a single stride, never snap from the well onto a side deck.
	var stride := desired - current
	if absf(stride.y) > .0001 and stride.length() < .5 and boat_deck_height(current) > 1.5 \
			and desired.y > AFT_DECK and absf(current.x) >= .38:
		var inner := cabin_half_width(desired.y) + .20
		var outer := deck_half_width(desired.y) - RAIL_MARGIN
		var rounding_bow := current.y > FOREDECK and stride.y < 0.0 and absf(stride.x) < absf(stride.y)
		if rounding_bow or not boat_local_walkable(desired):
			var x := clampf(absf(desired.x), inner + .005, outer - .005)
			var along := Vector2(signf(current.x) * x, desired.y)
			if absf(along.x - current.x) <= stride.length() + .005 and boat_local_path_clear(current, along):
				return along
	return super(current, desired)


func boat_deck_height(local: Vector2) -> float:
	if local.y <= AFT_DECK and absf(local.x) >= .195 and absf(local.x) <= 1.465:
		# The three lazarette lids are level, not cambered like the deck.
		var slat := -6.06 + .41 * clampf(roundf((local.y + 6.06) / .41), -2.0, 0.0)
		if absf(local.y - slat) <= .19:
			return side_deck_height(Vector2(.83, slat)) + .034
	if local.y <= AFT_DECK or local.y > FOREDECK:
		return side_deck_height(local)
	if local.y >= -.20 and local.y <= .44 and absf(local.x) > .715 and absf(local.x) < 1.575:
		var step := clampi(int(floor((absf(local.x) - .715) / .21)) + 1, 1, 4)
		return lerpf(COCKPIT_SOLE, side_deck_height(Vector2(1.57, .10)), float(step) / 4)
	if local.y >= .68 and local.y <= 1.48 and local.x >= .21 and local.x <= .92:
		if local.y < 1.01:
			return .68
		if local.y < 1.25:
			return .64
		return CABIN_SOLE
	if _cabin_floor_walkable(local):
		return CABIN_SOLE
	if absf(local.x) >= (1.575 if local.y < .78 else cabin_half_width(local.y) + .20):
		return side_deck_height(local)
	return COCKPIT_SOLE


func boat_local_requires_crouch(_local: Vector2) -> bool:
	# Full height throughout, including the sill and the forward bunks.
	return false


func open_transom(feet: Vector2) -> bool:
	return feet.y <= CRUISER_STERN + .27 and absf(feet.x) >= .65 and absf(feet.x) <= 1.45


func _rail_direction(feet: Vector2) -> Vector3:
	if not boat_local_walkable(feet) or boat_deck_height(feet) < 1.5:
		return Vector3.ZERO
	if feet.y <= -6.35 and absf(feet.x) <= 1.5:
		return Vector3.FORWARD # -Z is the stern
	if feet.y >= 6.1 and absf(feet.x) >= .42:
		return Vector3.BACK
	if deck_half_width(feet.y) - absf(feet.x) <= .62:
		return Vector3.RIGHT * signf(feet.x)
	return Vector3.ZERO


func _leave_for_water(sender: int, jump: bool) -> void:
	if not standing_offset(sender).is_finite() or sleepers.has(sender) or _station_peer == sender:
		return
	var feet := _standing_position_for(sender)
	var point := Vector2(feet.x, feet.z)
	var direction := _rail_direction(point)
	if direction.is_zero_approx() or (not jump and not open_transom(point)) or not _rate_ok(sender):
		return
	var actor := _actor_for(sender)
	if actor != null and (actor.get("is_sitting") == true or actor.get("is_prone") == true \
			or actor.get("is_sleeping") == true or (jump and (actor.get("_is_aiming") == true or actor.get("_is_fishing") == true))):
		return
	var saved_stats := {}
	if sender == local_peer():
		if jump and (actor == null or actor.stats.energy < actor.min_jump_stamina):
			return
	else:
		var state: Dictionary = world.net.players[sender]
		if state.get("sitting", false) or state.get("prone", false) or (jump and state.get("is_aiming", false)):
			return
		var proxy := _rider_proxy(sender)
		if jump and proxy != null:
			var stats = proxy.get_meta("saved_extra", {}).get("stats_extra", {})
			if not stats is Dictionary:
				return
			saved_stats = stats
			var energy = saved_stats.get("energy", 100.0)
			if not (energy is float or energy is int) or not is_finite(energy) or energy < PlayerController.DEFAULT_JUMP_STAMINA:
				return
	# No target or velocity comes from the client. Derive both from this
	# sailor's accepted deck point and the moving, turning hull.
	feet.y = boat_deck_height(point)
	var origin := to_global(feet)
	var drift := velocity + (Vector3.UP * yaw_rate).cross(origin - global_position)
	var outward := global_basis * direction
	# Above hull speed wave drag brakes the transom hard during flight.
	# Compensate for the lost headway only when leaping against it.
	var excess := maxf(0.0, -drift.dot(outward) - HULL_SPEED)
	var push := outward * (OVERBOARD_SPEED + .5 * excess)
	var rise := PlayerController.RAIL_JUMP_FORCE if jump else 0.0
	var gravity := float(ProjectSettings.get_setting("physics/3d/default_gravity"))
	var height := origin.y - EastCoastRef.WATER_Y
	var flight := (rise + sqrt(rise * rise + 2.0 * gravity * height)) / gravity
	var water := origin + drift * flight + push * (flight - (PlayerController.RAIL_RISE_SECONDS if jump else 0.0))
	water.y = EastCoastRef.WATER_Y
	if not water.is_finite() or not EastCoastRef.BOUNDS.has_point(Vector2(water.x, water.z)) \
			or EastCoastRef.pier_hull_blocked(water) or world.get_sea_walk_depth_at(water) <= .1 or not _exit_clear(water):
		return
	var path := PhysicsRayQueryParameters3D.create(origin + Vector3.UP, water + Vector3.UP * .6, 1)
	path.exclude = [get_rid(), actor.get_rid()] if actor is CollisionObject3D else [get_rid()]
	if not get_world_3d().direct_space_state.intersect_ray(path).is_empty():
		return
	# Persist a safe water position even if the peer vanishes in flight.
	# Only the reliable release snapshot carries the initial impulse.
	_water_exit = {"peer": sender, "origin": origin, "drift": drift, "push": push, "jump": jump}
	if sender != local_peer():
		# Preserve the charge on an immediate disconnect. The next inventory
		# snapshot replaces this value with the client's absolute energy.
		if saved_stats.has("energy"):
			saved_stats.energy -= PlayerController.DEFAULT_JUMP_STAMINA
		_request_times[sender] += ceili(flight * 1000) - 250 # No reboarding before splashdown.
	if sender == occupant:
		exit_position = water
		_release_passenger()
		_send_state()
	else:
		_release_crew(sender, water)
	_launch_local_sailor(_water_exit)
	_water_exit = {}


func _launch_local_sailor(event: Dictionary) -> void:
	if event.get("peer") != local_peer():
		return
	var actor := _actor_for(local_peer())
	if is_instance_valid(actor):
		actor.begin_water_exit(event.origin, event.drift, event.push, event.jump)


func request_toggle_stand() -> void:
	deck_command("stand")


func _stand_or_take_wheel(sender: int, action: String) -> void:
	if not carries(sender) or sleepers.has(sender):
		return
	if not standing_offset(sender).is_finite():
		if action not in ["stand", "leave_helm"] or not _rate_ok(sender):
			return
		if sender == occupant:
			_axis = Vector2.ZERO
			occupant_standing = true
			# Step out beside the wheel so forward leads to the open door.
			_stand_offset = Vector3(.50, COCKPIT_SOLE, -5.16)
		else:
			var bench := _seat_origin(crew.find(sender))
			crew_offsets[sender] = Vector3(signf(bench.x) * .50, COCKPIT_SOLE, bench.z)
		_send_state()
		return
	if action == "leave_helm" or not _near_wheel(_standing_position_for(sender)):
		return
	if sender != occupant and occupant != 0 and _peer_alive(occupant):
		return
	var actor := _actor_for(sender)
	if actor != null and not bool(actor.get("is_puppet")) and not actor.prepare_to_row():
		return
	if sender != occupant:
		_swap_helm(sender)
	elif _rate_ok(sender):
		occupant_standing = false
		_stand_offset = Vector3.ZERO
		_axis = Vector2.ZERO
		_send_state()


func station_position(station: String) -> Vector3:
	# Posiciones / estaciones a bordo, en local del barco. Las usa el
	# jugador, los bots y la UI para ir a un punto concreto del barco.
	match station:
		"helm":
			return _seat_origin(-1)
		"deck":
			return Vector3(0, .85, 0.0)
		"galley":
			return GALLEY_POS
		"troll":
			return ROD_SOCKET
		"hold_hatch":
			return HOLD_HATCH_POS
		"bunk_0":
			return BUNK_POS[0]
		"bunk_1":
			return BUNK_POS[1]
		"tow_point":
			return Vector3(0, .55, -LARGE_HALF_LENGTH - 0.4)
		"anchor":
			return Vector3(0, side_deck_height(Vector2(0,6.15)), 6.15)
		_:
			return Vector3.ZERO


func is_sheltered(local_pos: Vector3) -> bool:
	return local_pos.z >= .78 and local_pos.z <= 5.20 \
		and absf(local_pos.x) < cabin_half_width(local_pos.z) \
		and local_pos.y < 3.45


func deck_camera_position(eye: Vector3, desired: Vector3) -> Vector3:
	# Both points are in the heeled visual frame. Shorten the boom without
	# changing the look direction, even at the doorway or under the roof.
	if _camera_hull != null:
		var hit := _camera_hull.intersect_segment(eye, desired)
		if not hit.is_empty():
			return (hit.position as Vector3).move_toward(eye, .16)
	return desired


func nearest_portlight(local_pos: Vector3) -> Vector3:
	# Ojo de buey más cercano a una posición local del barco.
	var best: Vector3 = PORTLIGHT_POS[0]
	var best_d := local_pos.distance_to(best)
	for p in PORTLIGHT_POS:
		var d := local_pos.distance_to(p)
		if d < best_d:
			best_d = d
			best = p
	return best


func can_look_out(peer_id: int) -> bool:
	# Mirar por un ojo de buey: hay que estar dentro del camarote.
	var actor := _actor_for(peer_id)
	if actor == null:
		return false
	return is_sheltered(to_local(actor.global_position))


func look_out_direction(peer_id: int) -> Vector3:
	# Dirección (global) desde el personaje hacia fuera por su ojo de
	# buey más cercano: la cámara / vista del jugador debe apuntar por
	# ahí. El cristal es transparente y la pared tiene un hueco real,
	# así que nada tapa la vista.
	var actor := _actor_for(peer_id)
	if actor == null:
		return Vector3.ZERO
	var local := to_local(actor.global_position)
	var port := nearest_portlight(local)
	var dir_local := (port - local)
	dir_local.y = 0.0
	if dir_local.length() < 0.01:
		dir_local = Vector3(signf(port.x), 0, 0)
	return (global_transform.basis * dir_local.normalized())


func shelter_factor(peer_id: int) -> float:
	# Cobertura de la caseta para un tripulante concreto. El clima del
	# personaje local pasa por Main._player_aboard_weather_cover(); esta
	# consulta queda para cualquier sistema que evalúe a otro tripulante.
	var actor := _actor_for(peer_id)
	if actor == null:
		return 0.0
	return 1.0 if is_sheltered(to_local(actor.global_position)) else 0.0


# ================================================================ bodega
func hold_weight() -> float:
	var total := 0.0
	for item in hold_items:
		if item != null:
			total += float(item.weight) * maxi(1, int(item.quantity))
	return total


func hold_free_weight() -> float:
	return maxf(0.0, HOLD_MAX_WEIGHT - hold_weight())


func hold_load_fraction() -> float:
	return clampf(hold_weight() / HOLD_MAX_WEIGHT, 0.0, 1.0)


func hold_is_full() -> bool:
	return hold_items.size() >= HOLD_SLOTS or hold_free_weight() <= 0.0


func store_item(item: Item) -> bool:
	# Meter una cosa en la bodega. Devuelve false si no cabe (slots o peso).
	if item == null:
		return false
	var item_weight := float(item.weight) * maxi(1, int(item.quantity))
	if item_weight > hold_free_weight():
		return false
	# Apilar con un objeto igual si el juego lo permite (Item.can_stack_with).
	for stored in hold_items:
		if stored != null and stored.can_stack_with(item):
			stored.quantity += int(item.quantity)
			set_meta("contents", hold_to_dict().items)
			_send_state()
			return true
	if hold_items.size() >= HOLD_SLOTS:
		return false
	hold_items.append(item)
	set_meta("contents", hold_to_dict().items)
	_send_state()
	return true


func take_item(item_name: String, quantity := 1) -> Item:
	# Sacar una cosa de la bodega por nombre. Devuelve el Item o null.
	for i in hold_items.size():
		var stored = hold_items[i]
		if stored == null or str(stored.item_name) != item_name:
			continue
		var wanted := maxi(1, quantity)
		if int(stored.quantity) <= wanted:
			hold_items.remove_at(i)
			set_meta("contents", hold_to_dict().items)
			_send_state()
			return stored
		var part = stored.duplicate_stack()
		part.quantity = wanted
		stored.quantity -= wanted
		set_meta("contents", hold_to_dict().items)
		_send_state()
		return part
	return null


func list_hold() -> Array:
	# Lista plana para la UI: [{"name":..., "type":..., "qty":..., "weight":...}]
	var result: Array = []
	for item in hold_items:
		if item == null:
			continue
		result.append({
			"name": str(item.item_name),
			"type": str(item.item_type),
			"qty": int(item.quantity),
			"weight": float(item.weight) * maxi(1, int(item.quantity)),
		})
	return result


func hold_to_dict() -> Dictionary:
	var items_data: Array = []
	for item in hold_items:
		if item != null:
			items_data.append(item.to_dict())  # Item.to_dict() verificado
	return {"slots": HOLD_SLOTS, "max_weight": HOLD_MAX_WEIGHT, "items": items_data}


func hold_from_dict(data: Dictionary) -> void:
	hold_items.clear()
	var items_data = data.get("items", [])
	if items_data is Array:
		for entry in items_data:
			if entry is Dictionary:
				var item = ItemScript.from_dict(entry)  # Item.from_dict() verificado
				if item != null and hold_items.size() < HOLD_SLOTS:
					hold_items.append(item)
	set_meta("contents", hold_to_dict().items)


# ================================================================ camarote
func free_bunk() -> int:
	for i in BUNKS:
		if not _bunk_taken(i):
			return i
	return -1


func _bunk_taken(bunk: int) -> bool:
	for sleeper in sleepers.values():
		if sleeper is Dictionary and int(sleeper.get("bunk", -1)) == bunk:
			return true
	return false


func _nearest_free_bunk(local: Vector3, max_distance := 1.45) -> int:
	var best := -1
	var best_distance := max_distance
	for i in BUNKS:
		if _bunk_taken(i):
			continue
		var flat := Vector2(local.x - BUNK_POS[i].x, local.z - BUNK_POS[i].z).length()
		if flat < best_distance:
			best_distance = flat
			best = i
	return best


## A dedicated server has no rendered player. Its accepted walking offset is
## the authoritative position for deck actions, including bunk proximity.
func _actor_local_on_deck(peer_id: int) -> Vector3:
	if _authority() and _networked() and peer_id != local_peer():
		return standing_offset(peer_id)
	var actor := _actor_for(peer_id)
	return to_local(actor.global_position) if actor != null else Vector3.INF


func can_sleep(peer_id: int) -> bool:
	return sleep_block_reason(peer_id).is_empty()


func sleep_block_reason(peer_id: int) -> String:
	if not carries(peer_id):
		return GameLang.t("Sube al Aurora para usar las literas.", "Board Aurora to use the bunks.")
	if peer_id == occupant and not occupant_standing:
		return GameLang.t("Pulsa E para dejar el timón y acércate a una litera.",
			"Press E to leave the wheel and walk to a bunk.")
	var local := _actor_local_on_deck(peer_id)
	if not is_sheltered(local):
		return GameLang.t("Entra en el camarote y acércate a una litera.",
			"Enter the cabin and approach a bunk.")
	if free_bunk() < 0:
		return GameLang.t("Las dos literas están ocupadas.", "Both bunks are occupied.")
	if _nearest_free_bunk(local) < 0:
		return GameLang.t("Acércate a una litera libre.", "Approach an empty bunk.")
	return ""


func sleep_in_cabin(peer_id: int) -> bool:
	# La litera acompaña al casco, también durante la navegación.
	if not _authority():
		return false
	if sleepers.has(peer_id):
		return true
	if not can_sleep(peer_id):
		return false
	var local := _actor_local_on_deck(peer_id)
	var bunk := _nearest_free_bunk(local)
	if bunk < 0:
		return false
	sleepers[peer_id] = {"bunk": bunk, "seconds": 0.0}
	if peer_id == occupant:
		# Mientras duerme no está de pie: la sincronización y la pose usan la
		# litera exacta. Al despertar volverá al pasillo junto a esa litera.
		occupant_standing = false
	else:
		crew_offsets.erase(peer_id)
	_send_state()
	return true


func _bunk_aisle_position(bunk: int) -> Vector3:
	var aisle_x := signf(BUNK_POS[clampi(bunk, 0, BUNKS - 1)].x) * .16
	var z: float = BUNK_POS[clampi(bunk, 0, BUNKS - 1)].z
	return Vector3(aisle_x, boat_deck_height(Vector2(aisle_x, z)), z)


func wake_up(peer_id: int) -> bool:
	if not sleepers.has(peer_id):
		return false
	var data = sleepers[peer_id]
	sleepers.erase(peer_id)
	var bunk := int(data.get("bunk", 0)) if data is Dictionary else 0
	if peer_id == occupant:
		occupant_standing = true
		_stand_offset = _bunk_aisle_position(bunk)
	elif has_crew(peer_id):
		crew_offsets[peer_id] = _bunk_aisle_position(bunk)
	_send_state()
	return true


func is_sleeping_aboard(peer_id: int) -> bool:
	return sleepers.has(peer_id)


func _tick_sleepers(delta: float) -> void:
	if sleepers.is_empty():
		return
	for peer_id in sleepers.keys():
		var data = sleepers[peer_id]
		if not data is Dictionary:
			continue
		if not carries(int(peer_id)):
			wake_up(int(peer_id))
			continue
		data["seconds"] = float(data.get("seconds", 0.0)) + delta * SLEEP_RATE


func _sync_sleepers() -> void:
	var actor = world.get("player")
	if not is_instance_valid(actor) or not actor.has_method("start_sleep"):
		return
	# Boat snapshots may overtake the reliable inventory restore. Default
	# full rest must not wake a reclaimed sleeper before their stats arrive.
	if restored_riders.has(local_peer()) and world.get("_restored_player_id") != local_peer():
		_local_bunk = false
		return
	var in_bunk := carries(local_peer()) and sleepers.has(local_peer())
	if in_bunk != _local_bunk:
		_local_bunk = in_bunk
		if in_bunk:
			actor.start_sleep(actor.global_position, true)
			if actor.is_sleeping and actor.has_signal("notice"):
				actor.notice.emit(GameLang.t("Durmiendo en la litera... pulsa D para despertar.", "Sleeping in the bunk... press D to wake up."))
		elif actor.is_sleeping:
			actor.stop_sleep()
	elif in_bunk and not actor.is_sleeping:
		deck_command("wake")


# ========================================================== pesca y cocina
func _at_station(peer_id: int, action: String) -> bool:
	if peer_id != occupant or not occupant_standing or sleepers.has(peer_id):
		return false
	var feet := _actor_local_on_deck(peer_id)
	if not feet.is_finite() or not boat_local_walkable(Vector2(feet.x, feet.z)):
		return false
	if action == "galley":
		return is_sheltered(feet) and feet.z >= 1.22 and Vector2(feet.x - GALLEY_POS.x, feet.z - GALLEY_POS.z).length() < 1.5
	return action == "troll" and feet.distance_to(ROD_SOCKET) <= 1.85


func station_target() -> Vector3:
	match _station_action:
		"troll": return ROD_SOCKET
		"galley": return GALLEY_POS
	return Vector3.INF


func viewing_instruments() -> bool:
	return _console != null and Input.is_key_pressed(KEY_Z) and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED \
		and not sleepers.has(local_peer()) and (_station_action.is_empty() or occupant != local_peer())


func release_station_view() -> void:
	_station_close_up = false


func frame_station(camera: Camera3D) -> bool:
	if viewing_instruments():
		_console.frame(camera)
		return true
	if visual == null or occupant != local_peer() or not _station_close_up:
		return false
	# Look past the sailor, not through the mast or the cabin wall.
	var fishing := _station_action == "troll"
	var eye := Vector3(2.9, 3.45, -3.8) if fishing else Vector3(-.51, 3.22, 2.72)
	var at := Vector3(-1.40, 1.98, -7.38) if fishing else GALLEY_POS + Vector3(.16, .17, 0)
	camera.global_position = visual.to_global(eye)
	camera.look_at(visual.to_global(at), visual.global_basis.y)
	return true


## A four-metre cast on a 15 m boat can still be over deck. Test the line
## against the coachroof, then look for unobstructed water beyond the rail.
func fishing_water_point(origin: Vector3, direction: Vector3) -> Vector3:
	var p := to_local(origin)
	var forward := (global_basis.inverse() * direction).slide(Vector3.UP).normalized()
	if is_sheltered(p) or forward.is_zero_approx():
		return Vector3.INF
	for distance: float in [4.0, 6.0, 8.0]:
		var end := p + forward * distance
		if AABB(Vector3(-1.35, 0, .78), Vector3(2.7, 3.75, 4.42)).intersects_segment(p, end) != null:
			return Vector3.INF
		if end.z > CRUISER_STERN - .5 and end.z < CRUISER_BOW + .5 and absf(end.x) < deck_half_width(end.z) + .5:
			continue
		var water := to_global(end)
		if EastCoastRef.pier_hull_blocked(water) or _hull_depth(water) < .4:
			continue
		water.y = surface_height_at(water) if visual != null else global_position.y + FLOAT_OFFSET
		return water
	return Vector3.INF


func _catch() -> Item:
	return ItemScript.create("Pez crudo", "food", .55, 1, 24.0)


func _cooked_food(ingredient: Item) -> Item:
	if ingredient == null or ingredient.item_type != "food" or ingredient.quantity < 1 or ingredient.spoil_state() == 2:
		return null
	var row: Array
	match ingredient.item_name:
		"Pez crudo", "Pez ensartado":
			row = GameConst.COOKED_FISH
		"Carne ensartada", "Carne cruda":
			row = GameConst.COOKED_MEAT.get(str(ingredient.get_meta("species", "")), GameConst.COOKED_MEAT[""])
		_:
			if not ingredient.item_name.begins_with("Carne cruda de "):
				return null
			row = GameConst.COOKED_MEAT.get(ingredient.item_name.trim_prefix("Carne cruda de "), [])
			if row.is_empty():
				return null
	return ItemScript.create(str(row[0]), "food", float(row[2]), 1, float(row[1]))


func _choose_ingredient(actor: Node) -> Item:
	var held: Item = actor.get_held_item()
	if _cooked_food(held) != null:
		return held
	var choice: Item
	for food: Item in actor.inventory.items:
		if _cooked_food(food) == null:
			continue
		if food.item_name == "Pez crudo":
			return food
		if choice == null:
			choice = food
	return choice


func _proxy_ingredient(peer_id: int, slot: int) -> Item:
	var proxy := _rider_proxy(peer_id)
	if not is_instance_valid(proxy) or proxy.get_meta("reconnecting", false):
		return null
	var bag: Array = proxy.get_meta("saved_inventory", [])
	if slot < 0 or slot >= bag.size() or not bag[slot] is Dictionary or bag[slot].get("type") != "food":
		return null
	return ItemScript.from_dict(bag[slot])


## Factor de calor que la cocina encendida aporta a una posición del mundo:
## 1 junto a los fogones y decreciente por el camarote. La estufa solo calienta
## mientras hay una cocción en marcha y su calor queda dentro de la caseta;
## en el pozo o en cubierta no se nota.
func galley_heat_at(world_pos: Vector3) -> float:
	if _station_action != "galley":
		return 0.0
	var local := to_local(world_pos)
	if not is_sheltered(local):
		return 0.0
	var dist := Vector2(local.x - GALLEY_POS.x, local.z - GALLEY_POS.z).length()
	return clampf(1.0 - dist / 3.2, 0.0, 1.0)


func use_galley(peer_id: int) -> bool:
	return _use_station(peer_id, "galley")


func _use_station(peer_id: int, action: String, slot := -1) -> bool:
	var local := peer_id == local_peer()
	var actor := _actor_for(peer_id) if local else null
	# Only the authority has a complete peer/heartbeat table. Clients can
	# already be aboard before their own player entry has been replicated.
	if not _station_action.is_empty() or not _pending_station.is_empty() or (_authority() and not _peer_alive(peer_id)):
		return false
	if local and (actor == null or actor.is_sleeping or actor.is_dead or actor._is_fishing or actor._consumption_pending):
		return false
	if not _at_station(peer_id, action):
		if actor != null:
			actor.notice.emit(GameLang.t("Acércate a la cocina del camarote.", "Approach the cabin galley.") if action == "galley" else
				GameLang.t("Deja el timón con E y acércate a la caña de popa.", "Leave the wheel with E and approach the stern rod."))
		return false
	var food: Item
	var product: Item
	if action == "galley":
		food = _choose_ingredient(actor) if local else _proxy_ingredient(peer_id, slot)
		product = _cooked_food(food)
		if product == null:
			if actor != null:
				actor.notice.emit(GameLang.t("Necesitas pescado o carne sin cocinar y sin pudrir.", "You need unspoiled raw fish or meat."))
			return false
	else:
		var water := fishing_water_point(to_global(ROD_SOCKET), global_basis * ROD_TIP)
		if not water.is_finite():
			if actor != null:
				actor.notice.emit(GameLang.t("Busca agua libre a popa.", "Find clear water astern."))
			return false
		_line_drop = to_local(water)
		product = _catch()
	if local:
		if not actor.inventory.can_receive_food(product, food):
			actor.notice.emit(GameLang.t("Haz sitio en el inventario.", "Make room in your inventory."))
			return false
		if not _authority():
			# The reliable inventory snapshot precedes this request. The client
			# identifies a slot, never a recipe, a reward or a duration.
			_pending_station = action
			_station_food = food
			world._sync_local_player_inventory()
			_remote_action("galley:%d" % actor.inventory.items.find(food) if food != null else action)
			return true
	_station_peer = peer_id
	_station_food = food
	_station_slot = slot
	_pan_fish = action == "galley" and product.item_name == GameConst.COOKED_FISH[0]
	_station_timer.start(GALLEY_SECONDS if action == "galley" else TROLL_SECONDS)
	_show_station(action, _station_timer.time_left)
	_send_state()
	return true


func _show_station(action: String, seconds: float) -> void:
	_station_remaining = seconds
	if _station_action == action:
		return
	_station_action = action
	_station_close_up = not action.is_empty()
	if occupant == local_peer() and is_instance_valid(world.get("hud")):
		if action.is_empty():
			world.hud.hide_countdown()
		else:
			var label := GameLang.t("Cocinando", "Cooking") if action == "galley" else GameLang.t("Pescando a popa", "Fishing astern")
			world.hud.show_countdown(label, seconds)


func _finish_station(cancelled := false) -> void:
	var peer_id := _station_peer
	if not _authority() or peer_id == 0:
		return
	_station_timer.stop()
	var action := _station_action
	var product: Item
	var alive := _peer_alive(peer_id)
	if not cancelled and alive and _at_station(peer_id, action):
		if action == "galley":
			var raw := _station_food if peer_id == local_peer() else _proxy_ingredient(peer_id, _station_slot)
			if raw != null and raw.item_name == _station_food.item_name and raw.get_meta("species", "") == _station_food.get_meta("species", ""):
				product = _cooked_food(raw)
		elif _hull_depth(to_global(_line_drop)) >= .4 and not EastCoastRef.pier_hull_blocked(to_global(_line_drop)):
			product = _catch()
	_station_peer = 0
	_show_station("", 0.0)
	var result: Dictionary = product.to_dict() if product != null else {}
	if peer_id == local_peer():
		receive_station_result(action, result)
	elif alive:
		world.net.cruiser_station_result.rpc_id(peer_id, action, result)
	_station_food = null
	_send_state()


## Only the owner applies a grant, atomically with the exact reserved unit.
## The dedicated server has no player model or local Inventory. Sync the
## result immediately, in reliable order after any earlier inventory packets.
func receive_station_result(action: String, result: Dictionary) -> void:
	if not _authority() and _pending_station != action:
		return
	_pending_station = ""
	var actor := _actor_for(local_peer())
	var food := _station_food
	_station_food = null
	if actor == null or actor.is_dead or not carries(local_peer()):
		return
	var product: Item = ItemScript.from_dict(result) if not result.is_empty() else null
	var cooking := action == "galley"
	var expected := _cooked_food(food) if cooking else _catch()
	if product == null or expected == null or product.item_name != expected.item_name \
			or not actor.inventory.receive_food(product, food if cooking else null):
		actor.notice.emit(GameLang.t("Acción cancelada. Revisa tu posición y el inventario.", "Cancelled. Check your position and inventory."))
		return
	if cooking:
		actor.stats.add_hot_food(2)
		actor.notice.emit(GameLang.t("Listo: %s. Tab para comer." % product.item_name, "Meal ready. Open inventory to eat."))
	else:
		actor.notice.emit(GameLang.t("¡Un pez! Pulsa C junto a la cocina del camarote.", "Fish caught! Press C at the cabin galley."))
	commit_provisions()


func commit_provisions() -> void:
	if _networked() and not _authority():
		world._sync_local_player_inventory()
	else:
		world._save_world_change_silent()


# ================================================================ remolque
# Ciclo completo del bote remolcado (pedido por el usuario):
#   atar -> remolcar -> soltar -> usar el bote solo -> volver a atarlo.
# Mientras está remolcado el bote NO se puede usar: _update_tow() lo
# arrastra por la cuerda y cualquier intento de subir a él lo suelta
# (ver _update_tow). Al soltarlo, el bote queda flotando donde está,
# con sus controles y su embarque intactos, listo para usar solo.
# Para volver a atarlo basta con acercarlo a <= TOW_ATTACH_DISTANCE
# (12 m), bajar de él (occupant == 0) y llamar a tow_boat() otra vez.
# Ambos barcos deben estar casi parados; no se exige una reserva previa.
func can_tow(boat: Node) -> bool:
	if boat == null or boat == self:
		return false
	if towed_boat != null:
		return false
	# Solo botes de remos: un velero (sloop o grande) tiene autopilot_input;
	# un Rowboat / EastBoat, no. Así no se puede remolcar otro velero.
	if boat.has_method("autopilot_input"):
		return false
	if not boat.has_method("hull_contact_half_length"):
		return false
	# El bote debe estar vacío y no estar ya remolcado por otro barco.
	# Si alguien sube a él mientras está atado, _update_tow() lo suelta
	# en vez de arrastrarlo con tripulante (ver abajo).
	if boat.get("occupant") != 0 or boat.get("reserved_by") != 0:
		return false
	if velocity.length() > .5 or absf(float(boat.get("speed"))) > .5:
		return false
	if boat.has_meta("towed_by_large"):
		return false
	if global_position.distance_to(boat.global_position) > TOW_ATTACH_DISTANCE and _tow_point_world().distance_to(boat.global_position) > TOW_ROPE_LENGTH + 1.0:
		return false
	return true


func tow_boat(boat: Node) -> bool:
	# Atar un bote por popa con una cuerda. Devuelve false si no se puede.
	# Se puede volver a atar el mismo bote después de haberlo usado solo:
	# solo hay que acercarlo, bajar de él y llamar a tow_boat() de nuevo.
	if not _authority() or not can_tow(boat):
		return false
	towed_boat = boat
	towed_boat_id = str(boat.get("boat_id"))
	_last_tender_id = towed_boat_id
	# Marcar el bote como remolcado (meta, no toca Rowboat.gd): así otro
	# velero no puede atarlo a la vez y can_tow() lo rechaza.
	boat.set_meta("towed_by_large", boat_id)
	_send_state()
	return true


func release_tow(reason := "") -> bool:
	# Soltar el bote. El bote queda EXACTAMENTE donde está, flotando,
	# sin cuerda y sin ninguna marca de remolque: se puede subir a él
	# y usarlo solo (remo, embarque, guardado) como cualquier bote.
	if towed_boat == null and towed_boat_id.is_empty():
		return false
	if towed_boat != null and is_instance_valid(towed_boat):
		towed_boat.remove_meta("towed_by_large")
		# No se toca su posición, su rotación ni su ocupante: queda
		# usable en el sitio donde se soltó.
	towed_boat = null
	towed_boat_id = ""
	_pending_tow_id = ""
	if _tow_rope != null:
		_tow_rope.visible = false
	if not reason.is_empty():
		push_warning("LargeSailboat: remolque soltado (%s)" % reason)
	_send_state()
	return true


func is_towing() -> bool:
	return towed_boat != null and is_instance_valid(towed_boat)


func _tow_point_world() -> Vector3:
	var attachment := Vector3(0, side_deck_height(Vector2(0,-7.23)) + .09, -7.23)
	return visual.to_global(attachment) if is_instance_valid(visual) else to_global(attachment)


func _tow_ship_attachment_world() -> Vector3:
	if towed_boat == null or velocity.length() >= .6:
		return _tow_point_world()
	var tender_local := to_local(towed_boat.global_position)
	var side := signf(tender_local.x)
	if side == 0.0:
		side = 1.0
	# Fondeado, el cabo del auxiliar va a una cornamusa de costado como un
	# cabo de amarre normal; en marcha se remolca desde popa.
	var x := side * (deck_half_width(-.55) - .15)
	var attachment := Vector3(x, side_deck_height(Vector2(x,-.55)) + .09, -.55)
	return visual.to_global(attachment) if is_instance_valid(visual) else to_global(attachment)


func tender_abeam_position() -> Vector3:
	# Amarrado por la aleta junto a la pasarela. El costado opuesto forma
	# el canal de salida de la lancha, que necesita libre toda su manga.
	return global_position - global_basis.z * 5.6 + global_basis.x * (LARGE_HALF_BEAM + 2.6)


func _update_tow(delta: float) -> void:
	if towed_boat == null:
		return
	if not is_instance_valid(towed_boat):
		release_tow("bote remolcado destruido")
		return
	# Si alguien sube al bote remolcado, NO se lo arrastra con
	# tripulante: se suelta la cuerda y el bote queda usable solo.
	# Es la forma de "usarlo solo" sin pasar por la acción de soltar.
	if towed_boat.get("occupant") != 0:
		release_tow("tripulante subió al bote remolcado")
		return
	var fwd := Vector3(sin(rotation.y), 0, cos(rotation.y))
	# Parado o fondeado el auxiliar se recoge al costado (como un bote
	# amarrado a la aleta); navegando pasa a popa a TOW_ROPE_LENGTH.
	var moving := clampf(velocity.length() / 1.5, 0.0, 1.0)
	var aft: Vector3 = global_position - fwd * (LARGE_HALF_LENGTH + TOW_ROPE_LENGTH + 2.0)
	var target: Vector3 = tender_abeam_position().lerp(aft, moving)
	var distance: float = towed_boat.global_position.distance_to(global_position)
	if distance > TOW_BREAK_DISTANCE:
		release_tow("cuerda rota por distancia")
		return
	if not towed_boat.has_method("contains_hull_at"):
		return
	var start: Vector3 = towed_boat.global_position
	var yaw := rotation.y
	if not towed_boat.contains_hull_at(target, yaw, true):
		# On a turn the projected wake can swing onto the beach. A taut
		# line pulls the tender towards the stern, not sideways onto land.
		var pull := _tow_point_world() - start
		pull.y = 0
		var slack := TOW_ROPE_LENGTH + 2.0
		if pull.length() <= slack:
			return
		target = start + pull.limit_length(pull.length() - slack)
		yaw = atan2(pull.x,pull.z)
	var step := start.lerp(target, 1.0 - exp(-delta * 1.6))
	yaw = lerp_angle(towed_boat.rotation.y, yaw, 1.0 - exp(-delta * 1.2))
	if not towed_boat.contains_hull_at(step, yaw):
		return
	if towed_boat.has_method("_float_at"):
		step = towed_boat._float_at(step)
	towed_boat.global_position = step
	towed_boat.rotation.y = yaw
	_update_tow_rope()


func _update_tow_rope() -> void:
	if _tow_rope == null:
		return
	if towed_boat_id.is_empty() or not is_instance_valid(towed_boat):
		_tow_rope.visible = false
		return
	var tender_visual = towed_boat.get("visual")
	var tender_bow: Vector3 = (tender_visual if is_instance_valid(tender_visual) else towed_boat).to_global(Vector3(0,.48,1.9))
	var ship_point := _tow_ship_attachment_world()
	var span := ship_point.distance_to(tender_bow)
	if span > TOW_BREAK_DISTANCE:
		_tow_rope.visible = false
		return
	var slack := maxf(0.0, TOW_ROPE_LENGTH + 2.0 - span)
	_set_rope_mesh(_tow_rope, ship_point, tender_bow, clampf(.20 + slack * .13, .20, .70))


func _set_rope_mesh(rope: MeshInstance3D, a: Vector3, b: Vector3, sag := 0.0) -> void:
	# A slack painter follows both rendered hulls, with metre-scaled twisted
	# fibres and a smooth hanging curve. Physics stays on the authoritative boats.
	if rope == null:
		return
	_set_rope_path(rope, PackedVector3Array([to_local(a),to_local(b)]), sag, .022)


func _set_rope_path(rope: MeshInstance3D, route: PackedVector3Array, sag: float, radius: float) -> void:
	if route.size() < 2 or route[0].distance_squared_to(route[-1]) < .0001:
		rope.visible = false
		return
	var previous_route: PackedVector3Array = rope.get_meta("route_points", PackedVector3Array())
	var unchanged := previous_route.size() == route.size() and is_equal_approx(sag, float(rope.get_meta("route_sag", -1.0)))
	if unchanged:
		for i in route.size():
			if previous_route[i].distance_squared_to(route[i]) > .000025:
				unchanged = false
				break
	if unchanged:
		rope.visible = true
		return
	rope.set_meta("route_points", route)
	rope.set_meta("route_sag", sag)
	const SIDES := 8
	var points: Array[Vector3] = []
	for segment in route.size() - 1:
		var divisions := clampi(ceili(route[segment].distance_to(route[segment+1]) / .40), 4, 24)
		for i in divisions:
			var t := float(i) / divisions
			var p := route[segment].lerp(route[segment+1],t)
			p.y -= sin(t*PI)*sag
			points.append(p)
	points.append(route[-1])
	var vertices := PackedVector3Array()
	var normals := PackedVector3Array()
	var tangents := PackedFloat32Array()
	var indices := PackedInt32Array()
	var uv := PackedVector2Array()
	var along := 0.0
	for i in points.size():
		if i > 0:
			along += points[i].distance_to(points[i-1])
		var previous: Vector3 = points[maxi(0, i - 1)]
		var next: Vector3 = points[mini(points.size() - 1, i + 1)]
		var tangent := (next - previous).normalized()
		var reference := Vector3.UP if absf(tangent.y) < .9 else Vector3.FORWARD
		var side := tangent.cross(reference).normalized()
		var up := side.cross(tangent).normalized()
		for j in SIDES + 1:
			var angle := TAU * float(j) / float(SIDES)
			var normal := (side * cos(angle) + up * sin(angle)).normalized()
			normals.append(normal)
			tangents.append_array(PackedFloat32Array([tangent.x,tangent.y,tangent.z,1.0]))
			vertices.append(points[i] + normal * radius)
			uv.append(Vector2(along, float(j) / SIDES))
	for i in points.size() - 1:
		for j in SIDES:
			var r0 := i * (SIDES + 1) + j
			var r1 := r0 + 1
			var r2 := (i + 1) * (SIDES + 1) + j
			var r3 := r2 + 1
			indices.append_array([r0, r2, r1, r1, r2, r3])
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = vertices
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_TANGENT] = tangents
	arrays[Mesh.ARRAY_INDEX] = indices
	arrays[Mesh.ARRAY_TEX_UV] = uv
	var mesh := rope.mesh as ArrayMesh
	if mesh == null:
		mesh = ArrayMesh.new()
		rope.mesh = mesh
	if mesh.get_surface_count() > 0:
		mesh.clear_surfaces()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	var material = rope.get_meta("rope_material", null)
	if material is Material:
		mesh.surface_set_material(0, material)
	rope.transform = Transform3D.IDENTITY
	rope.visible = true



# ================================================================ ancla
func anchor_depth_here() -> float:
	# The anchor lands beyond the stem, which can have a very different
	# depth from the hull centre near a sloping beach.
	return _hull_depth(to_global(Vector3(0,0,ANCHOR_DROP_Z)))


func _create_anchor_chain() -> void:
	_anchor_visual = MultiMeshInstance3D.new()
	_anchor_visual.name = "AnchorChain"
	var link := TorusMesh.new()
	link.inner_radius = .016
	link.outer_radius = .025
	link.rings = 10
	link.ring_segments = 6
	var steel := StandardMaterial3D.new()
	steel.albedo_color = Color(.32,.35,.38)
	steel.metallic = .8
	steel.roughness = .48
	link.material = steel
	var chain := MultiMesh.new()
	chain.transform_format = MultiMesh.TRANSFORM_3D
	chain.mesh = link
	chain.instance_count = ceili(ANCHOR_CHAIN/.052)+16
	chain.visible_instance_count = 0
	_anchor_visual.multimesh = chain
	_anchor_visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_anchor_visual.visibility_range_end = 80.0
	add_child(_anchor_visual)


func _update_anchor_visual(delta: float) -> void:
	if _anchor == null or _anchor_visual == null:
		return
	if not _anchor_view_initialized:
		_anchor_progress = 1.0 if anchored else 0.0
		_anchor_view_initialized = true
	if anchored:
		var heading := Basis(Vector3.UP,anchor_yaw)
		var origin := anchor_position if anchor_position.is_finite() else global_position
		_anchor_fixed = Transform3D(heading * Basis(Vector3.RIGHT,PI*.5) * _anchor_home.basis,
			origin + heading * Vector3(0,-anchor_depth+ANCHOR_CROWN_OFFSET,ANCHOR_DROP_Z))
	_anchor_progress = move_toward(_anchor_progress,1.0 if anchored else 0.0,delta/2.4)
	var stowed: Transform3D = visual.global_transform * _anchor_home
	if _anchor_progress <= .001:
		_anchor.transform = _anchor_home
	else:
		# First swing out over the stem, then lower vertically. At full scope
		# the anchor is fixed to the bottom while the bow rocks above it.
		var swung := Transform3D(visual.global_basis * Basis(Vector3.RIGHT,PI*.5) * _anchor_home.basis,
			visual.to_global(Vector3(0,_anchor_home.origin.y,ANCHOR_DROP_Z)))
		_anchor.global_transform = stowed.interpolate_with(swung,_anchor_progress/.25) if _anchor_progress < .25 \
			else swung.interpolate_with(_anchor_fixed,(_anchor_progress-.25)/.75)
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.global_position.distance_squared_to(global_position) > 85.0*85.0:
		return
	var points := PackedVector3Array([to_local(visual.to_global(ANCHOR_WINDLASS))])
	if _anchor_progress > .001:
		points.append(to_local(visual.to_global(ANCHOR_ROLLER)))
	points.append(to_local(_anchor.global_position))
	var total := 0.0
	var lengths: Array[float] = []
	var bounds := AABB(points[0],Vector3.ZERO)
	for i in points.size()-1:
		lengths.append(points[i].distance_to(points[i+1]))
		total += lengths[-1]
		bounds = bounds.expand(points[i+1])
	var chain := _anchor_visual.multimesh
	var count := mini(chain.instance_count,maxi(2,ceili(total/.052)))
	chain.visible_instance_count = count
	chain.custom_aabb = bounds.grow(.20)
	var segment := 0
	var offset := 0.0
	for i in count:
		var distance := total*(float(i)+.5)/count
		while segment < lengths.size()-1 and distance > offset+lengths[segment]:
			offset += lengths[segment]
			segment += 1
		var t := clampf((distance-offset)/maxf(.001,lengths[segment]),0,1)
		var along := (points[segment+1]-points[segment]).normalized()
		var across := along.cross(Vector3.UP if absf(along.y)<.9 else Vector3.FORWARD).normalized()
		var basis := Basis(across,along.cross(across),along) * Basis(Vector3.BACK,(i%2)*PI*.5)
		var point := points[segment].lerp(points[segment+1],t)
		point.y -= sin(t*PI)*minf(.07,lengths[segment]*.015)
		chain.set_instance_transform(i,Transform3D(basis * Basis.from_scale(Vector3(1,1,1.6)),point))
	_anchor_visual.visible = true


func can_drop_anchor() -> bool:
	if anchored:
		return false
	if velocity.length() > ANCHOR_MAX_SPEED:
		return false
	var depth := anchor_depth_here()
	return depth >= ANCHOR_MIN_DEPTH and depth <= ANCHOR_MAX_DEPTH


func drop_anchor(peer_id := 0) -> bool:
	# Echar el ancla: fija el barco y bloquea la navegación.
	if not _authority() or not can_drop_anchor():
		return false
	anchored = true
	sails_lowered = true
	anchor_position = global_position
	anchor_yaw = rotation.y
	anchor_depth = anchor_depth_here()
	velocity = Vector3.ZERO
	yaw_rate = 0.0
	_send_state()
	return true


func raise_anchor(peer_id := 0) -> bool:
	# Levar el ancla: vuelve a poder navegar.
	if not _authority() or not anchored:
		return false
	anchored = false
	anchor_position = Vector3.INF
	anchor_depth = 0.0
	_send_state()
	return true


func anchor_status() -> Dictionary:
	return {
		"anchored": anchored,
		"depth": anchor_depth,
		"max_depth": ANCHOR_MAX_DEPTH,
		"chain": ANCHOR_CHAIN,
		"can_drop": can_drop_anchor(),
	}

func can_operate_anchor(peer_id: int) -> bool:
	return can_operate_deck(peer_id)


# Un superviviente al timón prepara el crucero sin pasar por los comandos
# locales de cubierta (pensados para el jugador humano): leva el ancla si la
# hay y deja el aparejo listo para que el piloto automático izado lo use.
func bot_prepare_departure(peer_id: int) -> void:
	if occupant != peer_id or _bot_proxy(peer_id) == null:
		return
	var changed := false
	if anchored:
		anchored = false
		anchor_position = Vector3.INF
		anchor_depth = 0.0
		changed = true
	if sails_lowered:
		sails_lowered = false
		changed = true
	if changed:
		_send_state()


func can_operate_deck(peer_id: int) -> bool:
	return peer_id != 0 and occupant == peer_id and not sleepers.has(peer_id)


func _desired_hoist(helm: bool, moored: bool, bot: bool) -> float:
	return 0.0 if sails_lowered or anchored else super(helm, moored, bot)


func anchor_block_reason() -> String:
	if velocity.length() > ANCHOR_MAX_SPEED:
		return GameLang.t("Reduce la velocidad para echar el ancla.", "Slow down before dropping anchor.")
	var depth := anchor_depth_here()
	if depth > ANCHOR_MAX_DEPTH:
		return GameLang.t("Fondo demasiado profundo: %.1f m (máximo %.0f m).",
			"Water too deep: %.1f m (maximum %.0f m).") % [depth, ANCHOR_MAX_DEPTH]
	if depth < ANCHOR_MIN_DEPTH:
		return GameLang.t("No hay suficiente agua para echar el ancla.", "Not enough water to drop anchor.")
	return ""


func _check_anchor() -> void:
	# Si el fondo es demasiado profundo, el ancla no agarra y se suelta.
	# (El barco solo puede haber llegado allí remolcado o empujado.)
	if not anchored:
		return
	if anchor_depth_here() > ANCHOR_MAX_DEPTH:
		raise_anchor()


# ================================================================ velocidad
func _current_top_speed() -> float:
	# Tope propio del casco grande, frenado por la carga y el remolque.
	var top := LARGE_TOP_SPEED
	var load := hold_load_fraction()
	if load > HOLD_HEAVY_FRACTION:
		var over := (load - HOLD_HEAVY_FRACTION) / (1.0 - HOLD_HEAVY_FRACTION)
		top *= lerpf(1.0, HOLD_SLOWEST_FACTOR, over)
	if towed_boat != null:
		top *= TOW_SPEED_FACTOR
	return top


func _apply_large_boat_limits(_delta: float) -> void:
	# Límites post-paso sobre la física heredada del sloop (ver nota
	# inicial): el ancla fija el barco, la carga y el remolque frenan.
	if anchored:
		if anchor_position.is_finite():
			global_position = Vector3(anchor_position.x, global_position.y, anchor_position.z)
			rotation.y = anchor_yaw
		velocity = Vector3.ZERO
		yaw_rate = 0.0
		return
	var top := _current_top_speed()
	if velocity.length() > top:
		velocity = velocity.normalized() * top


# ================================================================ autopiloto
func autopilot_input(target: Vector3, final: bool) -> Vector2:
	# Con el ancla echada el piloto automático no navega.
	if anchored:
		return Vector2.ZERO
	return super(target, final)


func passage_speed_estimate() -> float:
	# Como Sailboat.passage_speed_estimate() (L1651-1653), un poco más
	# lento por el casco grande y la carga. Lo usa BotBoatTravel para
	# presupuestar la travesía: el velero grande gasta más sed que el sloop.
	return clampf(Wind.mean(world, Wind.seconds()).x * .20, 0.9, 2.0)


func accept_input(sender: int, axis: Vector2) -> void:
	if not _authority() or not carries(sender) or sleepers.has(sender) or not axis.is_finite():
		return
	var feet := standing_offset(sender)
	if not feet.is_finite():
		if sender == occupant and not anchored and absf(axis.x) <= 1.0 and absf(axis.y) <= 1.0:
			super(sender, axis)
		return
	if not boat_local_walkable(axis):
		return
	var current := Vector2(feet.x, feet.z)
	var target := axis
	# A 10 Hz packet is an absolute point, never a helm axis or an exit.
	# Budget by berth and elapsed time, allowing jitter but not a teleport
	# across the deck or a burst of packets to bypass the walking speed.
	var remote := _networked() and sender != local_peer() and _bot_proxy(sender) == null
	var seat := crew.find(sender)
	var now := Time.get_ticks_msec() * .001
	var rate := PlayerController.BOAT_WALK_SPEED * 1.35
	var credit := clampf((now - float(_walk_time.get(seat, now - .3))) * rate, 0.0, .60)
	if remote:
		target = current.move_toward(target, credit)
	var next := clamp_boat_local_move(current, target)
	if remote:
		_walk_time[seat] = now - maxf(0.0, credit - current.distance_to(next)) / rate
	var offset := Vector3(next.x, boat_deck_height(next), next.y)
	if sender == occupant:
		_stand_offset = offset
	else:
		crew_offsets[sender] = offset


# ================================================================ acciones
func deck_command(action: String) -> void:
	if action in ["galley", "troll"]:
		_use_station(local_peer(), action)
		return
	var reason := ""
	if action in ["anchor_down", "anchor_up"]:
		if not can_operate_anchor(local_peer()):
			reason = GameLang.t("El patrón controla el ancla desde el timón o la cubierta.",
				"The skipper operates the anchor from the wheel or the deck.")
		elif action == "anchor_down":
			reason = anchor_block_reason()
	elif action in ["tow_attach", "tow_release", "sails_lower", "sails_raise"]:
		if not can_operate_deck(local_peer()):
			reason = GameLang.t("El patrón controla las velas y el amarre del auxiliar.",
				"The skipper controls the sails and the tender's line.")
		elif action == "tow_attach":
			if velocity.length() > .5:
				reason = GameLang.t("Detén el Aurora antes de amarrar el bote.", "Stop Aurora before attaching the tender.")
			else:
				var found := false
				for boat in _fleet_boats():
					found = found or can_tow(boat)
				if not found:
					reason = GameLang.t("Acerca un bote vacío y parado al Aurora para amarrarlo.",
						"Bring an empty, stopped rowboat alongside Aurora to attach it.")
	elif action in ["cabin", "sleep", "use_bunk"]:
		reason = sleep_block_reason(local_peer())
	elif action == "overboard":
		var feet := _standing_position_for(local_peer())
		if _rail_direction(Vector2(feet.x, feet.z)).is_zero_approx():
			reason = GameLang.t("Acércate a la borda para saltar al agua.", "Move to the rail to jump into the water.")
	if not reason.is_empty():
		var actor := _actor_for(local_peer())
		if actor != null and actor.has_signal("notice"):
			actor.notice.emit(reason)
		return
	if _authority():
		request_action(local_peer(), action)
	else:
		_remote_action(action)

func transfer_tender(sender: int) -> bool:
	if not _authority() or not _peer_alive(sender) or velocity.length() > .5:
		return false
	var from_tender = world.occupied_boat(sender)
	var tender = towed_boat if occupant == sender else from_tender
	if not is_instance_valid(tender) or tender.has_method("rider_pose") or tender.reserved_by != 0:
		return false
	if tender.global_position.distance_to(global_position) > TOW_BREAK_DISTANCE or absf(tender.speed) > .5:
		return false
	if sleepers.has(sender) or not companion_id.is_empty() or not tender.companion_id.is_empty():
		return false
	var leaving := occupant == sender
	if (leaving and tender.occupant != 0) or (not leaving and (occupant != 0 or reserved_by != 0 or tender.occupant != sender)):
		return false
	var source = self if leaving else tender
	var dest = tender if leaving else self
	if source == dest or not _rate_ok(sender):
		return false
	var dry: Vector3 = source.return_position
	if tender == towed_boat:
		release_tow()
	source.exit_position = dest.global_position
	source._release_passenger()
	source._send_state()
	dest.occupant = sender
	dest.return_position = dry
	dest._axis = Vector2.ZERO
	dest._sync_passenger()
	dest._send_state()
	return true


## Local actions follow the walker's live offset; server actions use the
## accepted deck position even when no rendered actor exists.
func _standing_position_for(peer_id: int) -> Vector3:
	var actual := _actor_local_on_deck(peer_id)
	if actual.is_finite() and boat_local_walkable(Vector2(actual.x, actual.z)):
		return actual
	return standing_offset(peer_id)


func deck_controls() -> PackedStringArray:
	var controls := PackedStringArray()
	if sleepers.has(local_peer()):
		return PackedStringArray([GameLang.t("B/D: despertar", "B/D: wake up")])
	if can_operate_deck(local_peer()):
		controls.append(GameLang.t("Mayús+R: izar velas", "Shift+R: raise sails") if sails_lowered \
			else GameLang.t("Mayús+R: arriar velas", "Shift+R: lower sails"))
		controls.append(GameLang.t("Y: amarrar bote cercano", "Y: attach nearby rowboat") if towed_boat_id.is_empty() \
			else GameLang.t("Y: soltar bote · Mayús+J: pasar al bote", "Y: release tender · Shift+J: board tender"))
	if can_operate_anchor(local_peer()):
		controls.append(GameLang.t("G: levar ancla", "G: weigh anchor") if anchored else GameLang.t("G: echar ancla", "G: drop anchor"))
	controls.append(GameLang.t("Mayús+L: apagar luz del camarote", "Shift+L: turn cabin lights off") if cabin_lights \
		else GameLang.t("Mayús+L: encender luz del camarote", "Shift+L: turn cabin lights on"))
	controls.append(GameLang.t("Ratón: mirar · Rueda: zoom · Clic central: vista", "Mouse: look · Wheel: zoom · Middle click: view"))
	if _station_action.is_empty() or occupant != local_peer():
		controls.append(GameLang.t("Mantén Z: ver instrumentos", "Hold Z: inspect instruments"))
	if standing_offset(local_peer()).is_finite():
		var stand_local := _standing_position_for(local_peer())
		controls.append(GameLang.t("Espacio: saltar desde la borda", "Space: jump overboard at the rail"))
		if _near_wheel(stand_local) and (occupant == local_peer() or not _peer_alive(occupant)):
			controls.append(GameLang.t("E: volver al timón", "E: take the wheel"))
		if is_sheltered(stand_local) and _nearest_free_bunk(stand_local) >= 0:
			controls.append(GameLang.t("F/B/D: dormir en litera", "F/B/D: sleep in bunk"))
		if _at_station(local_peer(), "troll"):
			controls.append(GameLang.t("Mayús+F: pescar con la caña de popa", "Shift+F: fish with the stern rod"))
		if _at_station(local_peer(), "galley"):
			controls.append(GameLang.t("C: cocinar pescado o carne", "C: cook fish or meat"))
	elif is_at_helm(local_peer()):
		controls.append(GameLang.t("←/→: timón · ↑/↓: escota", "←/→: steer · ↑/↓: sheet"))
		controls.append(GameLang.t("R: trimado manual", "R: manual trim") if autotrim \
			else GameLang.t("R: trimado automático", "R: auto trim"))
		controls.append(GameLang.t("E: dejar el timón y caminar", "E: leave wheel and walk"))
	elif has_crew(local_peer()):
		controls.append(GameLang.t("E: levantarse y caminar", "E: stand up and walk"))
	controls.append(GameLang.t("K: bodega · Tab: inventario", "K: hold · Tab: inventory"))
	return controls


func compass_heading() -> float:
	# The bow is +Z, whereas north in SeaWind and on the map is -Z.
	return atan2(global_basis.z.x, -global_basis.z.z)


func heading_degrees() -> int:
	return posmod(roundi(rad_to_deg(compass_heading())), 360)


func sailing_status() -> Dictionary:
	var state := super()
	state["heading"] = heading_degrees()
	state["deck_controls"] = deck_controls()
	return state


func passenger_prompt() -> String:
	# The wind panel already lists the deck keys. Keep the contextual hint
	# short enough to fit between it and the centre of the screen.
	if viewing_instruments() or (not _station_action.is_empty() and occupant == local_peer()):
		return ""
	if sleepers.has(local_peer()):
		return GameLang.t("B/D: despertar", "B/D: wake up")
	if is_at_helm(local_peer()):
		return GameLang.t("F: bajar · E: caminar por cubierta", "F: leave · E: walk on deck") if _can_exit \
			else GameLang.t("E: dejar el timón y caminar", "E: leave wheel and walk")
	if standing_offset(local_peer()).is_finite():
		var feet := _standing_position_for(local_peer())
		if not _rail_direction(Vector2(feet.x, feet.z)).is_zero_approx():
			return GameLang.t("Espacio: saltar al agua", "Space: jump into the water")
		if can_sleep(local_peer()):
			return GameLang.t("F/B/D: dormir en litera", "F/B/D: sleep in bunk")
		if _at_station(local_peer(), "galley"):
			return GameLang.t("C: cocinar pescado o carne", "C: cook fish or meat")
		if _at_station(local_peer(), "troll"):
			return GameLang.t("Mayús+F: pescar a popa", "Shift+F: fish astern")
		return GameLang.t("Flechas: caminar · F: bajar junto a la orilla", "Arrows: walk · F: leave near shore")
	if has_crew(local_peer()):
		return GameLang.t("E: caminar por cubierta · F: bajar", "E: walk on deck · F: leave")
	return super()


func request_action(sender: int, action: String) -> void:
	if not _authority() or not _peer_alive(sender):
		return
	if action == "enter" and not _boarding_clear(sender):
		return
	if action == "troll" or action.begins_with("galley:"):
		var slot := action.get_slice(":", 1)
		if action != "troll" and not slot.is_valid_int():
			return
		var kind := action.get_slice(":", 0)
		if (not _rate_ok(sender) or not _use_station(sender, kind, slot.to_int())) and sender != local_peer():
			world.net.cruiser_station_result.rpc_id(sender, kind, {})
		return
	if action in ["anchor_down","anchor_up"] and not can_operate_anchor(sender):
		return
	if action in ["tow_attach","tow_release","sails_lower","sails_raise"] and not can_operate_deck(sender):
		return
	match action:
		"lights_on", "lights_off":
			var on := action == "lights_on"
			if carries(sender) and not sleepers.has(sender) and cabin_lights != on and _rate_ok(sender):
				cabin_lights = on
				_send_state()
			return
		"sails_lower", "sails_raise":
			if _rate_ok(sender):
				sails_lowered = action == "sails_lower"
				_send_state()
			return
		"stand", "leave_helm", "helm", "take_helm":
			_stand_or_take_wheel(sender, action)
			return
		"overboard", "step_off":
			_leave_for_water(sender, action == "overboard")
			return
		"tender":
			transfer_tender(sender)
			return
		"tow_attach":
			if _rate_ok(sender):
				var last = world.east_boats.get(_last_tender_id)
				if is_instance_valid(last) and tow_boat(last):
					return
				var nearest: Node3D
				for other in _fleet_boats():
					if can_tow(other) and (nearest == null or global_position.distance_to(other.global_position) < global_position.distance_to(nearest.global_position)):
						nearest = other
				if nearest != null:
					tow_boat(nearest)
			return
		"anchor_down":
			if _rate_ok(sender):
				drop_anchor(sender)
			return
		"anchor_up":
			if _rate_ok(sender):
				raise_anchor(sender)
			return
		"tow_release":
			if _rate_ok(sender):
				release_tow("soltado por la tripulación")
			return
		"sleep":
			if _rate_ok(sender):
				sleep_in_cabin(sender)
			return
		"wake":
			if _rate_ok(sender):
				wake_up(sender)
			return
		# Camarote: "cabin" / "use_bunk" acuestan en una litera libre
		# (igual que "sleep"); "galley" usa la cocina del camarote.
		"cabin":
			if _rate_ok(sender):
				sleep_in_cabin(sender)
			return
		"use_bunk":
			if _rate_ok(sender):
				sleep_in_cabin(sender)
			return
		"galley":
			if _rate_ok(sender):
				use_galley(sender)
			return
		# Ojo de buey: desde dentro del camarote se mira fuera por él.
		# No abre ninguna ventana nueva: solo valida estar en el
		# camarote y devuelve la dirección por look_out_direction().
		"look_out":
			if _rate_ok(sender) and can_look_out(sender):
				pass
			return
		"porthole":
			if _rate_ok(sender) and can_look_out(sender):
				pass
			return
		"hold_open":
			if carries(sender) and _networked() and sender != local_peer():
				world.net.backpack_contents_synced.rpc_id(sender, HOLD_ID, hold_to_dict().items)
			return
	super(sender, action)


func reserve_for_bot(peer_id: int) -> bool:
	# Un bot solo reserva el velero grande si no hay nadie a bordo y no
	# está fondeado con gente durmiendo: hereda la regla del sloop.
	return _crew_count() == 0 and sleepers.is_empty() and super(peer_id)


# ================================================================ proceso
func _update_position_lights() -> void:
	var clock := world.get("day_cycle") as DayNightCycle
	var dark := clock != null and clock.is_dark()
	if dark != position_lights:
		position_lights = dark
		# A moored, unoccupied boat does not send regular sailing snapshots.
		_send_state()


func _physics_process(delta: float) -> void:
	super(delta)
	if not _authority():
		return
	_update_position_lights()
	_check_anchor()
	if _station_peer != 0 and (not _peer_alive(_station_peer) or not _at_station(_station_peer, _station_action)):
		_finish_station(true)
	_apply_large_boat_limits(delta)
	_tick_sleepers(delta)
	_update_tow(delta)
	# El bote remolcado puede haberse perdido entre guardados.
	if towed_boat == null and not _pending_tow_id.is_empty():
		_resolve_pending_tow()


func _resolve_pending_tow() -> void:
	if world == null:
		return
	var fleet = world.get("east_boats")
	if fleet is Dictionary and fleet.has(_pending_tow_id):
		var boat = fleet[_pending_tow_id]
		if is_instance_valid(boat) and not boat.has_method("autopilot_input") and boat.occupant == 0 and boat.reserved_by == 0 and global_position.distance_to(boat.global_position) <= TOW_BREAK_DISTANCE:
			# Solo el auxiliar que seguía atado en su amarre de fábrica. Pasarlo
			# al otro costado por interpolación atravesaría el casco del Aurora.
			var old_tender := PREVIOUS_LARGE_BERTH + Vector3(-2, 0, LARGE_HALF_BEAM + 2.3)
			if _pending_tow_id == "easttender" and global_position.distance_to(LARGE_BERTH) < .1 \
					and boat.global_position.distance_to(old_tender) < .1 \
					and boat.contains_hull_at(tender_abeam_position(), rotation.y):
				boat.global_position = tender_abeam_position()
			towed_boat = boat
			towed_boat_id = _pending_tow_id
			boat.set_meta("towed_by_large", boat_id)
			_pending_tow_id = ""


func _process(delta: float) -> void:
	super(delta)
	_sync_sleepers()
	_update_tow_rope()
	if _wheel != null:
		_wheel.rotation.z = -rudder * 2.6
	if _console != null:
		_console.readings(delta, self)
	_update_anchor_visual(delta)
	_update_station_visual(delta)


func _update_station_visual(delta: float) -> void:
	if _fishing_rod == null:
		return
	_station_remaining = maxf(0.0, _station_remaining - delta)
	var fishing := _station_action == "troll"
	_galley_heat.visible = _station_action == "galley"
	_fishing_line.visible = fishing
	_fish_prop.visible = _galley_heat.visible and _pan_fish
	if _fish_prop.visible:
		_fish_prop.position = GALLEY_POS + Vector3.UP * .089
		_fish_prop.rotation = Vector3(0, .35, PI * .5)
	if not fishing:
		_fishing_rod.rotation.x = 0.0
		return
	var reel := 1.0 - smoothstep(0.0, 1.7, _station_remaining)
	var tug := sin(_station_remaining * 7.0) * (.025 + .12 * reel)
	_fishing_rod.rotation.x = -.25 + .48 * reel + tug
	var tip := _fishing_rod.to_global(ROD_TIP)
	var hook := to_global(_line_drop)
	hook.y = surface_height_at(hook)
	hook = hook.lerp(tip - Vector3.UP * .42, reel)
	_set_rope_path(_fishing_line, PackedVector3Array([to_local(tip), to_local(hook)]), .12, .006)
	if reel > .02:
		_fish_prop.visible = true
		_fish_prop.global_position = hook - Vector3.UP * GameConst.CATCH_LENGTH * .5
		_fish_prop.rotation = Vector3(PI * .5, sin(_station_remaining * 18.0) * .7, tug)


func _exit_tree() -> void:
	# Al desaparecer el barco, el remolque se suelta y los durmientes
	# vuelven a su posición de retorno como la tripulación del sloop.
	release_tow()
	for peer_id in sleepers.keys():
		wake_up(int(peer_id))
	super()


# ================================================================ red / guardado
func _snapshot() -> Dictionary:
	var state := super()
	state["large"] = {
		"anchored": anchored,
		"sails_lowered": sails_lowered,
		"cabin_lights": cabin_lights,
		"position_lights": position_lights,
		"depth": anchor_depth,
		"anchor_position": anchor_position if anchor_position.is_finite() else global_position,
		"anchor_yaw": anchor_yaw,
		"hold_weight": hold_weight(),
		"hold_slots": hold_items.size(),
		"tow": towed_boat_id,
		"bunks": sleepers.duplicate(true),
		"walkers": crew_offsets.duplicate(),
	}
	if not _water_exit.is_empty():
		state.large["water_exit"] = _water_exit
	if not _station_action.is_empty():
		state.large["activity"] = _station_action
		state.large["remaining"] = _station_timer.time_left
		state.large["line"] = _line_drop
		state.large["pan_fish"] = _pan_fish
	return state


func apply_network_state(state: Dictionary) -> void:
	if _authority() or int(state.get("seq",-1)) <= _last_sequence:
		return
	var large = state.get("large", {})
	var was_aboard := carries(local_peer())
	# The parent places the crew while applying this same snapshot.
	crew_offsets = large.get("walkers", {}) if large is Dictionary else {}
	super(state)
	if large is Dictionary:
		if was_aboard and not carries(local_peer()) and large.has("water_exit"):
			_launch_local_sailor(large.water_exit)
		anchored = bool(large.get("anchored", anchored))
		sails_lowered = bool(large.get("sails_lowered", anchored or hoist < .05))
		cabin_lights = bool(large.get("cabin_lights", false))
		position_lights = bool(large.get("position_lights", false))
		anchor_depth = float(large.get("depth", 0))
		var fixed = large.get("anchor_position", state.pos)
		anchor_position = fixed if anchored and fixed is Vector3 and fixed.is_finite() else Vector3.INF
		anchor_yaw = float(large.get("anchor_yaw",state.yaw))
		sleepers = large.get("bunks", {})
		_line_drop = large.get("line", Vector3.ZERO)
		_pan_fish = bool(large.get("pan_fish", false))
		_show_station(str(large.get("activity", "")), float(large.get("remaining", 0.0)))
		towed_boat_id = str(large.get("tow", towed_boat_id))
		towed_boat = world.east_boats.get(towed_boat_id)
		_update_tow_rope()


func save_state() -> Dictionary:
	# Rowboat.save_state() guarda x/z/yaw/return (+ bot_journey); el sloop
	# añade "sailing" y la litera local. Aquí se añade bodega, ancla,
	# remolque y sueño. to_dict() de la bodega usa Item.to_dict().
	var saved := super()
	if not _dedicated() and standing_offset(local_peer()).is_finite():
		saved["local_deck_offset"] = rider_save_state(local_peer()).offset
	saved["large_hold"] = hold_to_dict()
	saved["large_anchor"] = {
		"anchored": anchored,
		"depth": anchor_depth,
		"yaw": anchor_yaw,
		"pos": [anchor_position.x, anchor_position.y, anchor_position.z] \
			if anchor_position.is_finite() else [],
	}
	saved["large_tow"] = towed_boat_id
	saved["large_sails_lowered"] = sails_lowered
	saved["large_cabin_lights"] = cabin_lights
	var sleep_data: Array = []
	for peer_id in sleepers.keys():
		var data = sleepers[peer_id]
		if data is Dictionary:
			sleep_data.append({"peer": int(peer_id), "bunk": int(data.get("bunk", 0)),
				"seconds": float(data.get("seconds", 0.0))})
	saved["large_sleepers"] = sleep_data
	return saved


func rider_save_state(peer_id: int) -> Dictionary:
	var saved := super(peer_id)
	if not saved.is_empty() and sleepers.has(peer_id):
		saved["bunk"] = int(sleepers[peer_id].bunk)
		saved["sleep_seconds"] = float(sleepers[peer_id].get("seconds", 0.0))
	return saved


func restore_rider(peer_id: int, saved: Dictionary) -> bool:
	var bunk := int(saved.get("bunk", -1))
	if bunk < -1 or bunk >= BUNKS or (bunk >= 0 and bool(saved.get("standing", false))):
		return false
	if bunk >= 0:
		for id in sleepers:
			if id != peer_id and int(sleepers[id].bunk) == bunk:
				return false
	if not super(peer_id, saved):
		return false
	if bunk >= 0:
		sleepers[peer_id] = {"bunk": bunk, "seconds": maxf(0.0, float(saved.get("sleep_seconds", 0.0)))}
		_sync_authoritative_position()
	return true


func rebind_rider(previous: int, peer_id: int) -> void:
	if not _authority() or previous == peer_id or not carries(previous):
		return
	if sleepers.has(previous):
		sleepers[peer_id] = sleepers[previous]
		sleepers.erase(previous)
	super(previous, peer_id)


func restore_state(state: Dictionary, actor: Node3D = null) -> void:
	if not _authority() or state.is_empty():
		return
	super(state, actor)
	if actor != null and carries(local_peer()):
		var local := _saved_vector(state.get("local_deck_offset"))
		var point := Vector2(local.x, local.z)
		if local.is_finite() and boat_local_walkable(point):
			local.y = boat_deck_height(point)
			if occupant == local_peer():
				occupant_standing = true
				_stand_offset = local
			else:
				crew_offsets[local_peer()] = local
	sails_lowered = bool(state.get("large_sails_lowered", hoist < .05))
	cabin_lights = bool(state.get("large_cabin_lights", false))
	_update_position_lights()
	# Solo migran los dos amarres de fábrica anteriores: el primero se
	# solapaba con la pasarela y el segundo obstruía la salida de la lancha.
	if position.distance_to(LEGACY_LARGE_BERTH) < .35 or position.distance_to(PREVIOUS_LARGE_BERTH) < .1:
		position = LARGE_BERTH
		mooring = LARGE_BERTH
	if state.has("large_hold") and state["large_hold"] is Dictionary:
		hold_from_dict(state["large_hold"])
	var anchor_data = state.get("large_anchor", {})
	if anchor_data is Dictionary:
		anchored = bool(anchor_data.get("anchored", false))
		anchor_depth = float(anchor_data.get("depth", 0.0))
		anchor_yaw = float(anchor_data.get("yaw", rotation.y))
		var pos = anchor_data.get("pos", [])
		if pos is Array and pos.size() == 3:
			anchor_position = Vector3(float(pos[0]), float(pos[1]), float(pos[2]))
			if position.is_equal_approx(LARGE_BERTH) and (anchor_position.distance_to(LEGACY_LARGE_BERTH) < .35 \
					or anchor_position.distance_to(PREVIOUS_LARGE_BERTH) < .1):
				anchor_position = LARGE_BERTH
		else:
			anchor_position = Vector3.INF
		# Un ancla guardada solo vale si el fondo sigue siendo válido.
		if anchored and (not anchor_position.is_finite() or anchor_depth > ANCHOR_MAX_DEPTH):
			anchored = false
			anchor_position = Vector3.INF
		if _anchor_visual != null:
			_anchor_visual.visible = anchored
	# El remolque se reata en el primer _physics_process, cuando los
	# barcos de east_boats ya existen (ver _resolve_pending_tow()).
	if is_instance_valid(towed_boat):
		towed_boat.remove_meta("towed_by_large")
	towed_boat = null
	_pending_tow_id = str(state.get("large_tow", ""))
	towed_boat_id = _pending_tow_id
	sleepers.clear()
	var sleep_data = state.get("large_sleepers", [])
	if not _dedicated() and sleep_data is Array:
		for entry in sleep_data:
			if entry is Dictionary and int(entry.get("peer",0)) == local_peer() and carries(local_peer()):
				sleepers[int(entry.get("peer", 0))] = {
					"bunk": clampi(int(entry.get("bunk", 0)), 0, BUNKS - 1),
					"seconds": float(entry.get("seconds", 0.0)),
				}


# Alias en español para la API de bodega pedida (store/take/list).
func to_dict() -> Dictionary:
	return save_state()


func from_dict(data: Dictionary) -> void:
	restore_state(data)
