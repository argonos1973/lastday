extends Control
## Pilot only. Keep the horizon clear and separate the timed card from telemetry.
const Lang = preload("res://scripts/GameLang.gd")
const Service = preload("res://scripts/VehicleService.gd")
const ACCENT := Color("#ffd179")
const INK := Color("#f1f5ef")
const MUTED := Color("#b8c6c7")
const MINT := Color("#88f2c5")
const TOOLS := Color("#92d6ff")
const ALERT := Color("#ff865e")
var player: Node
var inventory_panel: Control
var _status := ""
var _gear := ""
var _rev := 0
var _manual := false
var _mode := 0
var _help := 0.0
var _condition := 1.0
var _kind := ""
var _aim := Vector2.INF
var _ammo := ""
var _fuel := ""
var _reserve := ""
var _level := 0
var _service := ""
var _distance := ""
var _bearing := Vector2.ZERO
var _yard := {}
var _restock := ""
var _box := ""
var _box_distance := ""
var _box_bearing := Vector2.ZERO
var _vehicle: Node
var _last_tank := 0.0
var _last_reserve := 0.0
var _confirmed := 0.0
var _check_time := 0.0
var _site := Vector3.INF
var _obstacle := false
var _low := false
var _camper := false
var _rear := false
var _headlights := false
var _searchlight := false
var _panel := StyleBoxFlat.new()
var _card := StyleBoxFlat.new()
var _key := StyleBoxFlat.new()

func _ready() -> void:
	mouse_filter = Control.MOUSE_FILTER_IGNORE
	process_priority = 110 # Project the reticle after the pilot camera moves.
	set_anchors_and_offsets_preset(Control.PRESET_CENTER_RIGHT)
	offset_left = -322
	offset_right = -18
	offset_top = -167
	offset_bottom = 167
	_panel.bg_color = Color(.027, .047, .057, .92)
	_panel.set_corner_radius_all(7)
	_card.set_corner_radius_all(7)
	_key.set_corner_radius_all(4)
	hide()

func _process(delta: float) -> void:
	if not is_instance_valid(player) or not is_instance_valid(player.rowing_boat) \
			or player._flight_view == null or player.is_dead \
			or (is_instance_valid(inventory_panel) and inventory_panel.is_visible_in_tree()):
		_vehicle = null
		hide()
		return
	var help := clampf(player._boat_prompt_timer / .35, 0, 1)
	var mode: int = player._flight_view.mode
	var vehicle = player.rowing_boat
	var kind: String = vehicle.vehicle_kind
	var pilot: bool = vehicle.passenger==player and not vehicle.destroyed and not vehicle.bunk
	_confirmed = maxf(0,_confirmed-delta)
	if _vehicle != vehicle:
		_vehicle = vehicle
		_check_time = 0.0
		_confirmed = 0.0
	elif pilot and (vehicle.fuel > _last_tank+.001 or vehicle.reserve > _last_reserve+.001):
		# A keypress is not a receipt. Wait for the host's actual litres.
		_confirmed = 2.5
	_last_tank = vehicle.fuel
	_last_reserve = vehicle.reserve
	_check_time -= delta
	var position: Vector3 = vehicle.global_position
	var site = vehicle.world.get("construction") if vehicle.road_vehicle else null
	var ready_for_boxes: bool = is_instance_valid(site) and (site.authority or site.synced)
	if _check_time <= 0.0:
		_check_time = .2
		_site = Service.closest(vehicle.world,position,vehicle.road_vehicle)
		_yard = site.supplies.next_box(position) if ready_for_boxes else {}
		_restock = site.supplies.box_wait() if ready_for_boxes and _yard.is_empty() else ""
		_obstacle = pilot and not vehicle.road_vehicle and not vehicle.landed and vehicle.velocity.length() > 7.0 \
			and not (kind == "cessna" and vehicle.velocity.y < 0 and vehicle.velocity.y > -4.0) \
			and not vehicle._clear_flight(vehicle.global_transform,vehicle.velocity*1.8) \
			and vehicle.test_move(vehicle.global_transform,vehicle.velocity*1.8)
	var close := _site.is_finite() and Service.in_range(position,_site)
	# Both front seats can read the real panel. Keep landing and damage alerts.
	if kind == "rescue" and not vehicle.beam_sight and mode in [1, 2] and help <= 0.0 and not vehicle.landed and not vehicle.destroyed \
			and vehicle.fuel>vehicle.fuel_capacity*.15 and not close and not _obstacle:
		hide()
		return
	var status: String = Lang.t("¡OBSTÁCULO!","OBSTACLE!") if _obstacle else vehicle.passenger_prompt()
	var gear := ""
	var rev := 0
	var rear: bool = kind=="van" and vehicle.in_camper(vehicle.local_peer())
	if vehicle.road_vehicle and not vehicle.destroyed and not vehicle.bunk and not rear:
		gear = vehicle.gearbox.label()
		rev = roundi(vehicle.rpm*100)
		if vehicle.landed and not vehicle.searchlight:
			status = "0 km/h    " + status
	var condition: float = vehicle.health / vehicle.MAX_HEALTH
	var ammo := ""
	var low: bool = vehicle.fuel <= vehicle.fuel_capacity*.15
	var label := "%d L  /  %d L" % [ceili(vehicle.fuel),vehicle.fuel_capacity]
	var reserve := Lang.t("Reserva %d L","Reserve %d L") % ceili(vehicle.reserve)
	var level := ceili(100*vehicle.fuel/vehicle.fuel_capacity)
	var service := ""
	var distance := ""
	var bearing := Vector2.ZERO
	var box := ""
	var box_distance := ""
	var box_bearing := Vector2.ZERO
	if pilot:
		if vehicle.landed and _confirmed > 0.0:
			service = Lang.t("Repostado","Refuelled") if vehicle.at_depot() else Lang.t("Reserva transferida","Reserve transferred")
		elif vehicle.landed and vehicle.at_depot():
			service = Lang.t("[R] Repostar + reserva","[R] Refuel + fill reserve")
		elif close and not vehicle.landed:
			service = Lang.t("FUEL  /  Frena para repostar","FUEL  /  Stop to refuel") if vehicle.road_vehicle \
				else Lang.t("FUEL  /  Aterriza para repostar","FUEL  /  Land to refuel")
		else:
			service = Lang.t("FUEL cercano","Nearest fuel")
			if vehicle.landed:
				service = Lang.t("[R] Usar reserva","[R] Use reserve") if vehicle.reserve>0 else Lang.t("Sin reserva","No reserve")
			if _site.is_finite():
				var flat := _offset(_site)
				bearing = _direction(flat)
				distance = _metres(flat.length())
				if vehicle.landed:
					distance = "FUEL  "+distance
		if ready_for_boxes:
			if _yard.is_empty():
				box = _restock
			elif position.distance_to(_yard.pos) <= site.supplies.YARD_REACH:
				box = Lang.t("Caja de obra  ·  Q al bajar","Building supplies  ·  Q on foot") if vehicle.landed \
					else Lang.t("Frena para recoger la caja","Stop for building supplies")
			else:
				box = Lang.t("CAJA · %s","TOOLS · %s") % _yard.id
				box_distance = _metres(position.distance_to(_yard.pos))
				box_bearing = _direction(_offset(_yard.pos))
	var aim := Vector2.INF
	if pilot and vehicle.beam_sight:
		aim = player.camera.get_viewport().get_visible_rect().size*.5
		help = 0.0
	if vehicle.armed and vehicle.gunner_actor() == player and not vehicle.destroyed:
		ammo = Lang.t("CAÑÓN  %03d", "CANNON  %03d") % vehicle.ammo
		var stock: int = vehicle.service_stock()
		if stock >= 0:
			ammo += Lang.t("   BASE %d","   DEPOT %d") % stock
			if vehicle.rearming > 0:
				ammo += "   +%ds" % ceili(vehicle.REARM_SECONDS-vehicle.rearming)
		elif vehicle.ammo == 0:
			ammo += "   > LINCE" if kind == "apache" else "   > LINCE / VEGA"
		if vehicle.can_fire() and vehicle.ammo > 0:
			aim = vehicle.reticle_position(player.camera).round()
		if vehicle.sight:
			help = 0.0
	var lights: bool = vehicle.road_vehicle and vehicle.headlights
	if visible and status == _status and gear == _gear and rev == _rev and help == _help and mode == _mode and _condition == condition \
			and kind == _kind and ammo == _ammo and aim == _aim and label == _fuel and low == _low \
			and reserve == _reserve and level == _level and service == _service and distance == _distance and bearing == _bearing \
			and box == _box and box_distance == _box_distance and box_bearing == _box_bearing \
			and vehicle.camper == _camper and rear == _rear and lights == _headlights and vehicle.searchlight == _searchlight:
		return
	_fuel = label
	_reserve = reserve
	_level = level
	_service = service
	_distance = distance
	_bearing = bearing
	_box = box
	_box_distance = box_distance
	_box_bearing = box_bearing
	_low = low
	_camper = vehicle.camper
	_rear = rear
	_headlights = lights
	_searchlight = vehicle.searchlight
	_kind = kind
	_aim = aim
	_ammo = ammo
	_condition = condition
	_status = status
	_gear = gear
	_rev = rev
	_manual = vehicle.road_vehicle and vehicle.gearbox.manual
	_help = help
	_mode = mode
	show()
	queue_redraw()

func _offset(target: Vector3) -> Vector2:
	var offset: Vector3 = _vehicle.to_local(target)
	return Vector2(offset.x,offset.z)

static func _direction(offset: Vector2) -> Vector2:
	return offset.normalized().snapped(Vector2(.04,.04))

static func _metres(distance: float) -> String:
	return "%d m" % roundi(distance) if distance<1000 else "%.1f km" % (distance*.001)

func _draw() -> void:
	var font := ThemeDB.fallback_font
	var truck: bool = _vehicle.road_vehicle
	var y := 0.0 if _help > 0 else size.y * .5 - 17
	var width := size.x if _help > 0 or _headlights or _searchlight else (266.0 if truck else 178.0)
	draw_style_box(_panel, Rect2(size.x-width, y, width, 34))
	draw_string(font, Vector2(size.x-width+8, y+22), _status, HORIZONTAL_ALIGNMENT_RIGHT, width-22, 14, ALERT if _obstacle else INK)
	if _searchlight:
		var lens := Vector2(108 if truck else 95,y+13)
		draw_arc(lens,6,PI,TAU,12,Color.SKY_BLUE,1.8,true)
		draw_line(lens+Vector2.LEFT*6,lens+Vector2.RIGHT*6,Color.SKY_BLUE,1.8,true)
		for dx in [-4,0,4]:
			draw_line(lens+Vector2(dx,3),lens+Vector2(dx*1.6,10),Color.SKY_BLUE,1.6,true)
	if not _gear.is_empty():
		var x := size.x-width+12.0
		draw_string(font,Vector2(x,y+22),_gear,HORIZONTAL_ALIGNMENT_LEFT,-1,15,ACCENT)
		if _headlights:
			var lamp := Vector2(x+70,y+16)
			draw_arc(lamp,6,-PI*.5,PI*.5,12,MINT,1.8,true)
			draw_line(lamp+Vector2.UP*6,lamp+Vector2.DOWN*6,MINT,1.8,true)
			for dy in [-4,0,4]:
				draw_line(lamp+Vector2(-4,dy),lamp+Vector2(-11,dy+2),MINT,1.6,true)
		draw_rect(Rect2(x,y+29,width-24,2),Color("#445457"))
		draw_rect(Rect2(x,y+29,(width-24)*_rev/100.0,2),ALERT if _rev>=88 else MINT)
	_draw_fuel(font,y-int(_condition<1.0)*32-int(not _ammo.is_empty())*32)
	if _aim.is_finite():
		var centre := get_global_transform_with_canvas().affine_inverse()*_aim
		for c in [Color(0,0,0,.8),Color("#c3fa92")]:
			var thickness := 3.5 if c.r == 0 else 1.6
			draw_arc(centre,13,0,TAU,48,c,thickness,true)
			for dir in [Vector2.UP,Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT]:
				draw_line(centre+dir*8,centre+dir*19,c,thickness,true)
			draw_circle(centre,thickness*.8,c)
	if not _ammo.is_empty():
		var top := y-64 if _condition < 1.0 else y-32
		var belt_width := maxf(178.,font.get_string_size(_ammo,HORIZONTAL_ALIGNMENT_LEFT,-1,14).x+18.)
		draw_style_box(_panel,Rect2(size.x-belt_width,top,belt_width,29))
		draw_string(font,Vector2(size.x-belt_width+9,top+19),_ammo,HORIZONTAL_ALIGNMENT_CENTER,belt_width-18,14,ACCENT)
	if _condition < 1.0:
		draw_style_box(_panel, Rect2(size.x-width, y-32, width, 29))
		var x := size.x-width+12
		var color := Color("#fd7651") if _condition <= .35 else ACCENT
		var hull := Lang.t("Blindaje","Armour") if truck else Lang.t("Fuselaje","Hull")
		draw_string(font, Vector2(x, y-13), hull, HORIZONTAL_ALIGNMENT_LEFT, 60, 13, color)
		var bar := Rect2(x+65, y-20, width-89, 5)
		draw_rect(bar, Color("#4b5357"))
		bar.size.x *= _condition
		draw_rect(bar, color)
	if _help <= 0:
		return
	# The whole help card (including the shortcut reminder) fades out.
	var title := Lang.t("VUELO","FLIGHT") if _kind == "rescue" else _kind.to_upper()
	if _kind=="van":
		title = "CAMPER" if _camper else "SENDA"
	elif _kind=="jeep":
		title = "JEEP WILLYS"
	elif _kind=="pickup":
		title = "VEGA"
	elif _kind=="cessna":
		title = Lang.t("CESSNA ANFIBIA","AMPHIBIOUS 172")
	if _gear.is_empty() and not _rear:
		draw_string(font, Vector2(14,22), title, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, ACCENT * Color(1,1,1,_help))
	var fade := Color(1, 1, 1, _help)
	_card.bg_color = _panel.bg_color * fade
	_key.bg_color = Color(1, 1, 1, .10 * _help)
	draw_style_box(_card, Rect2(0, 38, size.x, 294))
	var gunner := truck and not _ammo.is_empty()
	var rows := [
		["W / S", Lang.t("Avanzar / retroceder", "Forward / reverse")],
		["A / D", Lang.t("Girar", "Turn")],
		["Q / E", Lang.t("Desplazarse de lado", "Strafe")],
		[Lang.t("Espacio / Ctrl", "Space / Ctrl"), Lang.t("Subir / bajar", "Ascend / descend")],
		["F", Lang.t("Salir en tierra", "Exit when landed")],
	]
	if truck:
		rows[0][1] = Lang.t("Acelerar / frenar","Throttle / brake") if _manual else Lang.t("Avanzar / frenar y atrás","Drive / brake and reverse")
		rows[2] = [Lang.t("Mayús + giro","Shift + steer"),Lang.t("Freno de mano / derrape","Handbrake / drift")]
		rows[3] = [Lang.t("Espacio / F","Space / F"),Lang.t("Frenar / salir en parado","Brake / exit when stopped")]
		rows[4] = ["M   /   Q E",Lang.t("Auto o manual  /  - +","Auto or manual  /  - +")]
		if _rear:
			rows = [
				["G",Lang.t("Ir a la cabina","Go to front seats")],
				["C",Lang.t("Cocinar en parado","Cook when parked")],
				["B",Lang.t("Dormir / despertar","Sleep / wake up")],
				["K",Lang.t("Abrir maletero","Open trunk")],
				["F",Lang.t("Salir por la corredera","Exit via sliding door")],
			]
		elif _kind=="van" and _vehicle.passenger!=player:
			rows = [
				["G",Lang.t("Pasar a la camper","Go to camper")],
				["K",Lang.t("Abrir maletero","Open trunk")],
				["F",Lang.t("Salir en parado","Exit when stopped")],
			]
		elif gunner:
			rows[0] = ["1 / 6",Lang.t("Mira / exterior","Gun sight / exterior")]
			rows[1] = [Lang.t("Ratón","Mouse"),Lang.t("Apuntar","Aim")]
			rows[2] = [Lang.t("Izq. / Der.","Left / Right"),Lang.t("Disparar / acercar","Fire / zoom")]
			rows[3] = ["G",Lang.t("Volver a la cabina","Return to cabin")]
			rows[4] = ["F",Lang.t("Salir en parado","Exit when stopped")]
		else:
			rows.append(["L   /   K",Lang.t("Faros / baúl al parar","Lights / trunk if parked")])
	elif _kind == "rescue":
		rows.append(["L", Lang.t("Foco de búsqueda","Searchlight")])
	elif _kind == "cessna":
		rows[0] = ["W / S",Lang.t("Acelerar / frenar","Throttle / brake")]
		rows[2] = ["Q / E",Lang.t("Timón de vuelo y agua","Air and water rudders")]
		rows[3] = [Lang.t("Espacio / Ctrl","Space / Ctrl"),Lang.t("Subir a 83 km/h / bajar","Lift at 83 km/h / descend")]
		rows[4] = ["F",Lang.t("Salir en parado","Exit when stopped")]
		rows.append(["AUTO",Lang.t("Ruedas / flotadores","Wheels / floats")])
	for i in rows.size():
		var y_row := 44 + i * 23 if rows.size()==6 else 49 + i * 26
		_row(12, y_row, 101, rows[i][0], rows[i][1], false, fade)
	draw_line(Vector2(14,185), Vector2(size.x-14,185), Color(1,1,1,.16*_help))
	var names := [Lang.t("Piloto","Pilot"), Lang.t("Copiloto","Co-pilot"),
		Lang.t("Izquierda","Left"), Lang.t("Derecha","Right"), Lang.t("Trasera","Rear cabin"), Lang.t("Exterior","Exterior")]
	if truck:
		names[0] = Lang.t("Conductor","Driver")
		names[4] = Lang.t("Capó","Bonnet")
		if gunner:
			names[0] = Lang.t("Cañón","Gun")
		if _kind=="van":
			names[2] = Lang.t("Interior","Inside")
			names[3] = Lang.t("Cocina","Stove")
	elif _kind == "apache":
		names[4] = Lang.t("Cola","Tail")
	for i in names.size():
		_row(12 + (i % 2)*144, 195 + floori(i*.5)*26, 26, str(i+1), names[i], _mode == i+1, fade)
	_row(12, 280, 26, "0", Lang.t("Mostrar controles", "Show controls"), false, fade)
	var hint := Lang.t("Ratón para mirar alrededor", "Move mouse to look around")
	if gunner:
		hint = Lang.t("Rearme: 5 s en FUEL de Lince o La Vega","Rearm: 5 s at Lince or La Vega FUEL")
	elif _kind == "apache":
		hint = Lang.t("Ratón: apuntar  /  Izq.: fuego  /  Der.: mira", "Mouse: aim  /  Left: fire  /  Right: sight")
	elif _kind == "rescue":
		hint = Lang.t("Mantén el botón derecho para dirigir el foco", "Hold right mouse to aim the searchlight")
	elif _kind == "cessna" and (_vehicle.afloat or _vehicle.on_wheels):
		hint = Lang.t("En parado: S + A/D para apartarse","At rest: S + A/D to push back")
	elif _kind=="van" and _rear:
		hint = Lang.t("Cocina pescado o carne sin pudrir","Cook fresh fish or meat")
	elif _kind=="van" and _vehicle.passenger==player:
		hint = Lang.t("G: ir atrás   C: plegar   B: dormir","G: go back   C: fold   B: sleep") if _camper \
			else Lang.t("G: ir atrás   C: desplegar en parado","G: go back   C: set up when parked")
	elif _kind == "humvee":
		hint = Lang.t("Mayús+L: foco  /  G: torreta en parado", "Shift+L: spotlight  /  G: gun when stopped")
	elif truck:
		hint = title+"   /   "+Lang.t("Ratón para mirar","Move mouse to look")
	elif not Input.get_connected_joypads().is_empty():
		hint = Lang.t("Mando: izq. mover / der. giro y altura", "Gamepad: left move / right turn and lift")
	draw_string(font, Vector2(12,319), hint, HORIZONTAL_ALIGNMENT_LEFT, -1, 13, MUTED * fade)

func _draw_fuel(font: Font, bottom: float) -> void:
	var height := 48 if _service.is_empty() else 81
	if not _box.is_empty():
		height += 32
	var p := Vector2(size.x-266,bottom-height-4)
	draw_style_box(_panel,Rect2(p,Vector2(266,height)))
	if not _gear.is_empty():
		draw_style_box(_panel,Rect2(p+Vector2(-38,0),Vector2(34,28)))
		draw_string(font,p+Vector2(-38,19),"4x4",HORIZONTAL_ALIGNMENT_CENTER,34,13,MINT)
	var tint := ALERT if _low else MINT
	# Pump, sight glass and hose.
	draw_rect(Rect2(p+Vector2(13,10),Vector2(13,17)),tint)
	draw_rect(Rect2(p+Vector2(15,12),Vector2(9,6)),_panel.bg_color)
	draw_line(p+Vector2(11,27),p+Vector2(28,27),tint,2)
	draw_polyline(PackedVector2Array([p+Vector2(25,20),p+Vector2(29,20),p+Vector2(29,25),
		p+Vector2(33,25),p+Vector2(33,14),p+Vector2(29,10)]),tint,2,true)
	draw_string(font,p+Vector2(43,24),_fuel,HORIZONTAL_ALIGNMENT_LEFT,-1,16,ALERT if _low else INK)
	draw_string(font,p+Vector2(155,24),_reserve,HORIZONTAL_ALIGNMENT_RIGHT,98,14,MUTED)
	draw_rect(Rect2(p+Vector2(13,34),Vector2(240,5)),Color("#405157"))
	draw_rect(Rect2(p+Vector2(13,34),Vector2(2.4*_level,5)),tint)
	if _service.is_empty():
		return
	var key := _service.begins_with("[R]")
	var x := 13 if not key else 48
	if key:
		draw_rect(Rect2(p+Vector2(13,48),Vector2(26,24)),ACCENT)
		draw_string(font,p+Vector2(13,66),"R",HORIZONTAL_ALIGNMENT_CENTER,26,16,_panel.bg_color)
	draw_string(font,p+Vector2(x,65),_service.trim_prefix("[R] "),HORIZONTAL_ALIGNMENT_LEFT,-1,15,ACCENT if key else MINT)
	_draw_guide(font,p+Vector2(245,59),_distance,_bearing,ACCENT)
	if not _box.is_empty():
		draw_line(p+Vector2(13,77),p+Vector2(253,77),Color("#405157"))
		draw_rect(Rect2(p+Vector2(19,84),Vector2(8,5)),TOOLS,false,2)
		draw_rect(Rect2(p+Vector2(13,87),Vector2(20,14)),TOOLS)
		draw_line(p+Vector2(13,93),p+Vector2(33,93),_panel.bg_color,2)
		draw_rect(Rect2(p+Vector2(21,92),Vector2(4,4)),TOOLS)
		draw_string(font,p+Vector2(42,99),_box,HORIZONTAL_ALIGNMENT_LEFT,-1,14,TOOLS)
		_draw_guide(font,p+Vector2(245,93),_box_distance,_box_bearing,TOOLS)

func _draw_guide(font: Font, point: Vector2, distance: String, bearing: Vector2, color: Color) -> void:
	if distance.is_empty():
		return
	draw_string(font,point+Vector2(-112,6),distance,HORIZONTAL_ALIGNMENT_RIGHT,95,13,INK)
	if not bearing.is_zero_approx():
		draw_colored_polygon(PackedVector2Array([point+bearing*11,point+bearing.rotated(2.45)*10,
			point-bearing*4,point+bearing.rotated(-2.45)*10]),color)

func _row(x: int, y: int, w: int, label: String, description: String, active: bool, fade: Color) -> void:
	var font := ThemeDB.fallback_font
	draw_style_box(_key, Rect2(x, y, w, 22))
	draw_string(font, Vector2(x, y+16), label, HORIZONTAL_ALIGNMENT_CENTER, w, 13, ACCENT * fade)
	draw_string(font, Vector2(x+w+10,y+16), description, HORIZONTAL_ALIGNMENT_LEFT, -1, 14, (ACCENT if active else INK) * fade)
