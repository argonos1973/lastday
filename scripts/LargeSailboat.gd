extends "res://scripts/Sailboat.gd"

## Velero grande habitable — "LargeSailboat".
##
## Modelo base: el sloop actual (scripts/Sailboat.gd, HEAD 2ea2aae):
##   - 7,2 m de eslora, 950 kg, 19 m2 de vela, TOP_SPEED 7,0 m/s,
##     BERTH (512.5, .065, 685.15), timonel + 3 tripulantes (CREW_SEATS),
##     física de vela en simulate(), autopilot_input(), docking_route(),
##     ocupación/reserva/red/guardado heredados de Rowboat.gd / EastBoat.gd.
## Este barco hereda TODO eso y añade, sin tocar Sailboat.gd:
##   1. Casco mayor (12,5 m, 3,7 m de manga, calado 0,85 m, 3.200 kg).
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
## TODO (sistemas que NO existen verificados en el repo — no inventados):
##   TODO COOKING-API: no se encontró un sistema de cocina / fogón en el
##     repo. use_galley() marca la estación y cocina SOLO si el actor o
##     el mundo exponen cook_item(); si no, devuelve false con aviso.
##   TODO WEATHER-API: no se verificó una API de lluvia/frío del mundo.
##     is_sheltered() / shelter_factor() son la interfaz que el sistema
##     de clima debe consultar; hoy devuelven 1,0 dentro del camarote.
##   Modelo visual: el usuario prefiere el aspecto SIN el .glb propio, así
##     que se reutiliza el modelo del sloop escalado x1,9/1,45/2,1 (ver _ready()).
##     El archivo large_sailboat.glb existe en el workspace pero NO se usa
##     ni se sube al repo.

const ItemScript = preload("res://scripts/Item.gd")
const EastCoastRef = preload("res://scripts/EastCoast.gd")

# ------------------------------------------------------------------ casco
const LARGE_BERTH := Vector3(524.2, .065, 694.8)
const LEGACY_LARGE_BERTH := Vector3(523.0, .065, 694.8)
const HULL_SCALE := Vector3(1.9, 1.45, 2.1)
const HOLD_ID := "eastlarge_hold"
var action_id := HOLD_ID
var action_type := "ship_hold"
var display_name := "Bodega del velero"
var _wheel: Node3D
var _anchor: Node3D
var _local_bunk := false
var _last_tender_id := "easttender"
const LARGE_LENGTH := 15.1
const LARGE_BEAM := 4.55
const LARGE_HALF_LENGTH := 7.55
const LARGE_HALF_BEAM := 2.27
const LARGE_DRAFT := 1.0          # calado: MIN_DEPTH del sloop era .45
const LARGE_MASS := 6500.0         # sloop: 950 kg
const LARGE_SAIL_AREA := 46.0      # sloop: 19 m2
const LARGE_TOP_SPEED := 6.5       # sloop: 7,0 m/s — más grande, más estable, algo más lento
const LARGE_HULL_SPEED := 5.3      # sloop: 3,6 m/s
const LARGE_CREW_TOTAL := 6        # timonel + 3 en bañera + 2 en literas
const LARGE_BOARD_DISTANCE := 5.5  # sloop: PIER_BOARD_DISTANCE 4,2
const WHEEL_POS := Vector3(0, 1.78, -4.70)
const WHEEL_RADIUS := 0.42

# ------------------------------------------------------------------ bodega
const HOLD_SLOTS := 24
const HOLD_MAX_WEIGHT := 600.0     # kg
const HOLD_HEAVY_FRACTION := 0.75  # a partir de aquí la carga frena el barco
const HOLD_SLOWEST_FACTOR := 0.75   # con la bodega llena, tope de velocidad x0,75

# ------------------------------------------------------------------ camarote
const BUNKS := 2
const BUNK_POS := [Vector3(-.84, 1.48, 2.85), Vector3(.84, 1.48, 2.85)]
const GALLEY_POS := Vector3(0.85, 1.1, 1.45)
const HOLD_HATCH_POS := Vector3(0.0, .95, -1.0)
const CABIN_BOUNDS := Rect2(-1.25, .95, 2.5, 3.45)  # x, z locales del camarote
# Ojos de buey REALES: 3 por banda (y 2,02; z 1,4 / 2,65 / 3,9),
# aberturas redondas en las paredes laterales del camarote, no pegatinas.
# Puerta de popa desplazada a estribor: el mástil atraviesa el camarote
# en z=2,62 y el paso central quedaría bloqueado si la puerta fuera centrada.
const PORTLIGHT_POS := [Vector3(-1.31, 2.02, 1.40), Vector3(-1.31, 2.02, 2.65), Vector3(-1.31, 2.02, 3.90), Vector3(1.31, 2.02, 1.40), Vector3(1.31, 2.02, 2.65), Vector3(1.31, 2.02, 3.90)]
const PORTLIGHT_RADIUS := 0.265
const CABIN_DOOR_POS := Vector3(0.63, 1.6, .8)  # puerta, desplazada a estribor
const MAST_POS := Vector3(0.0, 0.0, 2.62)  # posición del preview; no tapa la puerta
const SLEEP_MIN_SPEED := 0.35      # solo se duerme casi parado / fondeado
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

# ------------------------------------------------------------------ estado
var hold_items: Array = []         # Array[Item]; Item es class_name de Item.gd
var anchored := false
var anchor_position := Vector3.INF
var anchor_yaw := 0.0
var anchor_depth := 0.0
var towed_boat: Node = null        # bote de remos remolcado (Rowboat/EastBoat)
var towed_boat_id := ""
var sleepers: Dictionary = {}      # peer_id (int) -> {"bunk": int, "seconds": float}
var _pending_tow_id := ""
var _tow_rope: MeshInstance3D = null
var _anchor_visual: MeshInstance3D = null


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
	# Sin modelo propio: se reutiliza el modelo del sloop escalado 1,9/1,45/2,1.
	# El usuario prefiere este aspecto al del .glb propio, así que NO se
	# carga large_sailboat.glb aunque exista en assets/models/props/.
	set_meta("contents", [])
	if visual != null:
		_tow_rope = _make_rope_mesh("TowRope")
		_anchor_visual = _make_rope_mesh("AnchorChain")


func _create_visual() -> Node3D:
	# The parent animates the outer transform with swell every frame.
	var rig := super()
	rig.scale = HULL_SCALE
	# Con rueda de timón no hay caña que accionar: se retira la extensión
	# telescópica del agarre (el brazo va integrado en la malla del timón).
	if is_instance_valid(_extension_node):
		_extension_node.visible = false
	# El camarote ocupa la mitad de proa: el foque sube 1,1 m estilo yankee
	# para que su borda no atraviese el techo (0,76 en unidades del rig,
	# que va escalado 1,45 en y).
	if is_instance_valid(_jib_node):
		_jib_node.position.y += 0.76
	# La botavara del crucero va alta, por encima del camarote.
	if is_instance_valid(_boom_node):
		_boom_node.position.y += 0.35
	var assembly := Node3D.new()
	assembly.add_child(rig)
	var fittings: Node3D = preload("res://assets/models/props/sloop_deckhouse.glb").instantiate()
	assembly.add_child(fittings)
	_wheel = fittings.find_child("Wheel", true, false)
	_anchor = fittings.find_child("Anchor", true, false)
	return assembly


func water_mask_transform() -> Transform3D:
	return visual.global_transform * Transform3D(Basis.from_scale(HULL_SCALE), Vector3.ZERO)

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
	var cylinder := CylinderMesh.new()
	cylinder.top_radius = .02
	cylinder.bottom_radius = .02
	cylinder.height = 1.0
	cylinder.radial_segments = 5
	var mat := StandardMaterial3D.new()
	mat.albedo_color = Color(.55, .48, .32)
	mat.roughness = .95
	cylinder.material = mat
	rope.mesh = cylinder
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


func _boarding_distance_local(local: Vector3) -> float:
	var nearest := Vector3(clampf(local.x, -LARGE_HALF_BEAM, LARGE_HALF_BEAM), 0,
		clampf(local.z, -LARGE_HALF_LENGTH, LARGE_HALF_LENGTH))
	return Vector2(local.x - nearest.x, local.z - nearest.z).length()


func can_board_from(pos: Vector3) -> bool:
	return pos.is_finite() and absf(pos.y - global_position.y) <= 3.0 \
		and boarding_distance(pos) <= LARGE_BOARD_DISTANCE


func get_interaction_text(_actor = null) -> String:
	if reserved_by != 0 and occupant != reserved_by:
		return GameLang.t("Velero grande reservado por un superviviente", "Large sailboat reserved by a survivor")
	if anchored:
		return GameLang.t("Velero grande fondeado - [F] subir", "Large sailboat at anchor - [F] board")
	if occupant == 0:
		return GameLang.t("Subir al velero grande al timón - [F]", "Board the large sailboat at the helm - [F]")
	if _crew_count() < CREW_SEATS and _bot_proxy(occupant) == null:
		return GameLang.t("Subir al velero grande como pasajero - [F]", "Board the large sailboat as a passenger - [F]")
	return GameLang.t("Velero grande completo", "Large sailboat full")


func _seat_origin(seat: int) -> Vector3:
	# Asientos heredados: -1 timón, 0..2 bañera (Sailboat._seat_origin).
	# Asientos nuevos: 3 y 4 son las literas del camarote.
	if seat >= CREW_SEATS:
		return BUNK_POS[clampi(seat - CREW_SEATS, 0, BUNKS - 1)]
	var id := occupant if seat < 0 else int(crew[seat])
	if sleepers.has(id):
		return BUNK_POS[int(sleepers[id].bunk)]
	if seat < 0:
		return Vector3(0, 1.12, -5.15)
	return super(seat) * HULL_SCALE

func rider_pose(actor: Node) -> Dictionary:
	var pose := super(actor)
	if pose.is_empty():
		return pose
	var id := occupant if actor == passenger else int(crew_actors.find_key(actor))
	if sleepers.has(id):
		pose["bunk"] = true
	elif actor == passenger:
		pose.seat = Transform3D(Basis.IDENTITY, _seat_origin(-1))
		# The model faces +Z: its anatomical left is +X. The sloop's
		# asymmetric tiller/sheet grips and windward hiking pose do not apply.
		pose.t = 0.0
		pose.clip = "CrewPort"
		for hand: String in ["left","right"]:
			var side := 1.0 if hand == "left" else -1.0
			var angle := side * .45 - rudder * 2.6
			var radial := Vector3(side * cos(angle), side * sin(angle), 0)
			pose[hand] = WHEEL_POS + WHEEL_RADIUS * radial
			pose[hand+"_axis"] = Vector3(-radial.y,radial.x,0)
			pose[hand+"_palm"] = -radial
			pose[hand+"_foot"] = Vector3(side * .20,.65,-4.95)
	return pose


func is_at_helm(peer_id: int) -> bool:
	# Quien gobierna el barco es el occupant (asiento -1, timón).
	return occupant != 0 and occupant == peer_id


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
		"hold_hatch":
			return HOLD_HATCH_POS
		"bunk_0":
			return BUNK_POS[0]
		"bunk_1":
			return BUNK_POS[1]
		"tow_point":
			return Vector3(0, .55, -LARGE_HALF_LENGTH - 0.4)
		"anchor":
			return Vector3(0, .4, LARGE_HALF_LENGTH - 0.3)
		_:
			return Vector3.ZERO


func is_sheltered(local_pos: Vector3) -> bool:
	# Dentro del camarote (x, z locales) el superviviente está a cubierto.
	return CABIN_BOUNDS.has_point(Vector2(local_pos.x, local_pos.z))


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
	# TODO WEATHER-API: el sistema de clima/frío debe consultar esto para
	# no aplicar lluvia ni enfriamiento a quien duerma o esté en camarote.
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


func can_sleep(peer_id: int) -> bool:
	if not carries(peer_id):
		return false
	if velocity.length() > SLEEP_MIN_SPEED and not anchored:
		return false
	return free_bunk() >= 0


func sleep_in_cabin(peer_id: int) -> bool:
	# Acostarse en una litera libre. Solo a bordo y casi parado o fondeado.
	if not _authority():
		return false
	if sleepers.has(peer_id):
		return true
	if not can_sleep(peer_id):
		return false
	var bunk := free_bunk()
	if bunk < 0:
		return false
	sleepers[peer_id] = {"bunk": bunk, "seconds": 0.0}
	_send_state()
	return true


func wake_up(peer_id: int) -> bool:
	if not sleepers.has(peer_id):
		return false
	sleepers.erase(peer_id)
	_send_state()
	return true


func is_sleeping_aboard(peer_id: int) -> bool:
	return sleepers.has(peer_id)


func _tick_sleepers(delta: float) -> void:
	# Cada tick, quien duerme en litera recupera sueño (si la API existe)
	# y se le coloca en su litera. Si el barco arranca sin ancla, se le
	# despierta: no se duerme navegando.
	if sleepers.is_empty():
		return
	for peer_id in sleepers.keys():
		var data = sleepers[peer_id]
		if not data is Dictionary:
			continue
		if not carries(int(peer_id)) or (velocity.length() > SLEEP_MIN_SPEED and not anchored):
			wake_up(int(peer_id))
			continue
		data["seconds"] = float(data.get("seconds", 0.0)) + delta * SLEEP_RATE


func _sync_sleepers() -> void:
	var actor = world.get("player")
	if not is_instance_valid(actor) or not actor.has_method("start_sleep"):
		return
	var in_bunk := carries(local_peer()) and sleepers.has(local_peer())
	if in_bunk != _local_bunk:
		_local_bunk = in_bunk
		if in_bunk:
			actor.start_sleep()
		elif actor.is_sleeping:
			actor.stop_sleep()
	elif in_bunk and not actor.is_sleeping:
		deck_command("wake")


func use_galley(peer_id: int) -> bool:
	# Cocinar / comer en la cocina del camarote.
	# TODO COOKING-API: no se encontró un sistema de cocina en el repo.
	# Hoy solo valida estar a bordo y junto a la cocina; la cocción real
	# se hace cuando el actor o el mundo expongan cook_item().
	if not carries(peer_id):
		return false
	var actor := _actor_for(peer_id)
	if actor == null:
		return false
	if to_local(actor.global_position).distance_to(GALLEY_POS) > 1.6:
		return false
	if actor.has_method("cook_item"):
		return bool(actor.cook_item())
	if world != null and world.has_method("cook_item"):
		return bool(world.cook_item(actor, self))
	return false


# ================================================================ remolque
# Ciclo completo del bote remolcado (pedido por el usuario):
#   atar -> remolcar -> soltar -> usar el bote solo -> volver a atarlo.
# Mientras está remolcado el bote NO se puede usar: _update_tow() lo
# arrastra por la cuerda y cualquier intento de subir a él lo suelta
# (ver _update_tow). Al soltarlo, el bote queda flotando donde está,
# con sus controles y su embarque intactos, listo para usar solo.
# Para volver a atarlo basta con acercarlo a <= TOW_ATTACH_DISTANCE
# (12 m), bajar de él (occupant == 0) y llamar a tow_boat() otra vez.
# can_tow() ya no exige nada más: ni reserva previa, ni estado especial.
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
	return to_global(Vector3(0, .55, -LARGE_HALF_LENGTH - 0.4))


func tender_abeam_position() -> Vector3:
	# Costado despejado del muelle: con la proa al este el lado franco es -x local.
	return global_position - global_basis.z * 2.0 - global_basis.x * (LARGE_HALF_BEAM + 2.3)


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
	var aft: Vector3 = global_position - fwd * (LARGE_HALF_LENGTH + TOW_ROPE_LENGTH)
	var target: Vector3 = tender_abeam_position().lerp(aft, moving)
	var distance: float = towed_boat.global_position.distance_to(global_position)
	if distance > TOW_BREAK_DISTANCE:
		release_tow("cuerda rota por distancia")
		return
	if not towed_boat.has_method("contains_hull_at") \
			or not towed_boat.contains_hull_at(target, rotation.y, true):
		# Aguas demasiado someras para el bote: no lo arrastres a tierra.
		# Se queda donde está; si la distancia crece, la cuerda romperá.
		return
	var step: Vector3 = towed_boat.global_position.lerp(target, 1.0 - exp(-delta * 1.6))
	if not towed_boat.contains_hull_at(step, rotation.y):
		return
	if towed_boat.has_method("_float_at"):
		step = towed_boat._float_at(step)
	towed_boat.global_position = step
	towed_boat.rotation.y = lerp_angle(towed_boat.rotation.y, rotation.y, 1.0 - exp(-delta * 1.2))
	_update_tow_rope()


func _update_tow_rope() -> void:
	if _tow_rope == null:
		return
	if towed_boat == null or not is_instance_valid(towed_boat):
		_tow_rope.visible = false
		return
	_set_rope_mesh(_tow_rope, _tow_point_world(), towed_boat.global_position + Vector3(0, .4, 0), .6)


func _set_rope_mesh(rope: MeshInstance3D, a: Vector3, b: Vector3, sag := 0.0) -> void:
	# Igual que Sailboat._set_rope(), pero a/b llegan en mundo: se pasan a
	# local del barco antes de calcular, porque rope.transform es local.
	if rope == null:
		return
	var a_local := to_local(a)
	var b_local := to_local(b)
	var mid := (a_local + b_local) * .5
	var axis := b_local - a_local
	var length := axis.length()
	if length < .01:
		rope.visible = false
		return
	rope.visible = true
	var y := axis / length
	var x := y.cross(Vector3.FORWARD if absf(y.z) < .9 else Vector3.RIGHT).normalized()
	var z := x.cross(y).normalized()
	rope.transform = Transform3D(Basis(x, y * length, z), mid)


# ================================================================ ancla
func anchor_depth_here() -> float:
	# Misma lógica de profundidad que el código actual: Rowboat._hull_depth
	# (L980-992) usa world.get_sea_depth_at() en mar abierto y
	# world.get_river_depth_at() fuera de Coast.BOUNDS.
	return _hull_depth(global_position)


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
	anchor_position = global_position
	anchor_yaw = rotation.y
	anchor_depth = anchor_depth_here()
	velocity = Vector3.ZERO
	yaw_rate = 0.0
	if _anchor_visual != null:
		_anchor_visual.visible = true
	_send_state()
	return true


func raise_anchor(peer_id := 0) -> bool:
	# Levar el ancla: vuelve a poder navegar.
	if not _authority() or not anchored:
		return false
	anchored = false
	anchor_position = Vector3.INF
	anchor_depth = 0.0
	if _anchor_visual != null:
		_anchor_visual.visible = false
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


func _check_anchor() -> void:
	# Si el fondo es demasiado profundo, el ancla no agarra y se suelta.
	# (El barco solo puede haber llegado allí remolcado o empujado.)
	if not anchored:
		return
	if anchor_depth_here() > ANCHOR_MAX_DEPTH:
		anchored = false
		anchor_position = Vector3.INF
		if _anchor_visual != null:
			_anchor_visual.visible = false
		_send_state()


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
	# Timón: solo quien está al timón (occupant, asiento -1) gobierna el
	# barco. Ni los pasajeros de la bañera ni quien duerme en el camarote
	# pueden moverlo. Fondeado, el timón no responde (ancla echada).
	if anchored or sleepers.has(sender):
		return
	if occupant != 0 and sender != occupant:
		return
	super(sender, axis)


# ================================================================ acciones
func deck_command(action: String) -> void:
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


func passenger_prompt() -> String:
	var controls := GameLang.t("K: bodega | B: litera", "K: hold | B: bunk")
	if is_at_helm(local_peer()):
		controls += GameLang.t(" | G: ancla | Y: remolque | J: al bote", " | G: anchor | Y: tow | J: board tender")
	return super() + "\n" + controls


func request_action(sender: int, action: String) -> void:
	if not _authority() or not _peer_alive(sender):
		return
	if action in ["anchor_down","anchor_up","tow_attach","tow_release"] and not is_at_helm(sender):
		return
	match action:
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
		# Timón: subir al timón es la acción "helm" del sloop (se pasa al
		# padre, que embarca al actor como occupant / timonel). "take_helm"
		# es el alias en claro para la UI. Sin timonel no hay gobierno:
		# accept_input() solo acepta al occupant.
		"helm":
			super(sender, "helm")
			return
		"take_helm":
			super(sender, "helm")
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
func _physics_process(delta: float) -> void:
	super(delta)
	if not _authority():
		return
	_check_anchor()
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
	if _anchor != null:
		_anchor.position.y = -anchor_depth if anchored else 1.26
	if _anchor_visual != null:
		_anchor_visual.visible = anchored
	if _anchor_visual != null and anchored:
		_set_rope_mesh(_anchor_visual,
			to_global(Vector3(0, 1.5, 6.85)),
			to_global(Vector3(0, -anchor_depth, 6.85)), 0.0)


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
		"depth": anchor_depth,
		"hold_weight": hold_weight(),
		"hold_slots": hold_items.size(),
		"tow": towed_boat_id,
		"bunks": sleepers.duplicate(true),
	}
	return state


func apply_network_state(state: Dictionary) -> void:
	if _authority() or int(state.get("seq",-1)) <= _last_sequence:
		return
	super(state)
	var large = state.get("large", {})
	if large is Dictionary:
		anchored = bool(large.get("anchored", anchored))
		anchor_depth = float(large.get("depth", 0))
		sleepers = large.get("bunks", {})
		towed_boat_id = str(large.get("tow", towed_boat_id))
		towed_boat = world.east_boats.get(towed_boat_id)


func save_state() -> Dictionary:
	# Rowboat.save_state() guarda x/z/yaw/return (+ bot_journey); el sloop
	# añade "sailing" y la litera local. Aquí se añade bodega, ancla,
	# remolque y sueño. to_dict() de la bodega usa Item.to_dict().
	var saved := super()
	saved["large_hold"] = hold_to_dict()
	saved["large_anchor"] = {
		"anchored": anchored,
		"depth": anchor_depth,
		"yaw": anchor_yaw,
		"pos": [anchor_position.x, anchor_position.y, anchor_position.z] \
			if anchor_position.is_finite() else [],
	}
	saved["large_tow"] = towed_boat_id
	var sleep_data: Array = []
	for peer_id in sleepers.keys():
		var data = sleepers[peer_id]
		if data is Dictionary:
			sleep_data.append({"peer": int(peer_id), "bunk": int(data.get("bunk", 0)),
				"seconds": float(data.get("seconds", 0.0))})
	saved["large_sleepers"] = sleep_data
	return saved


func restore_state(state: Dictionary, actor: Node3D = null) -> void:
	if not _authority() or state.is_empty():
		return
	super(state, actor)
	# El casco grande creció en 2026-12: un casco guardado exactamente en
	# el antiguo amarre de 12,5 m queda demasiado metido bajo la pasarela.
	# Solo se migra ese amarre de fábrica; cualquier posición navegada se conserva.
	if position.distance_to(LEGACY_LARGE_BERTH) < .35:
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
