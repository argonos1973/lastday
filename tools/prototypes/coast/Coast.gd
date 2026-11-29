extends Node3D

const TERRAIN := preload("res://assets/littoral.glb")
const STATION := preload("res://assets/station.glb")
const BOAT := preload("res://assets/launch.glb")
const EXHIBIT := preload("res://assets/exhibit.glb")
const NATURE := preload("res://scripts/CoastLandscape.gd")
const MOORINGS := [Vector3(36, .065, 16), Vector3(-36, .065, -18)]
const SPAWN := Vector3(0, 1.1, 12)

var walker := CharacterBody3D.new()
var cam := Camera3D.new()
var boats: Array[Node3D] = []
var helm: Node3D
var yaw := 0.0
var pitch := -.06
var hint := Label.new()
var last_land := SPAWN
var elapsed := 0.0

func _ready() -> void:
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = Sky.new()
	var sky := ProceduralSkyMaterial.new()
	sky.sky_top_color = Color("#84afc2")
	sky.sky_horizon_color = Color("#dddcc3")
	env.sky.sky_material = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	add_child(sun)
	sun.rotation_degrees = Vector3(-48, -36, 0)
	sun.light_color = Color("#fff1cf")
	sun.light_energy = 1.2
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 65
	var terrain:=TERRAIN.instantiate()
	add_child(terrain)
	for m in terrain.find_children("*","MeshInstance3D",true,false):
		if str(m.name) in ["Cayo de Pinos","Bajo de Sal","Faro del Oeste"]:
			m.material_override=load("res://assets/island_ground.res")
		elif str(m.name) in ["Cayo de PinosDetails","Bajo de SalDetails"]:
			m.material_override=NATURE.rock_material()
	add_child(load("res://assets/forest.scn").instantiate())
	add_child(load("res://assets/military.scn").instantiate())
	add_child(STATION.instantiate())
	var prop := EXHIBIT.instantiate() as Node3D
	add_child(prop)
	prop.position = Vector3(4.15, 1.83, -2.45)
	prop.basis = Basis(Vector3.UP,PI/2)*Basis(Vector3.FORWARD,PI/2)
	for m in prop.find_children("*", "MeshInstance3D", true, false):
		m.visibility_range_end = 18
		m.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	for m in find_children("*InteriorDetail*", "MeshInstance3D", true, false):
		m.visibility_range_end = 45
	var sea_bounds:=Rect2(-430,-300,1000,600)
	add_child(NATURE.seabed(sea_bounds))
	var water:=NATURE.water(sea_bounds,_sea_depth,load("res://assets/lake_water.res"))
	add_child(water)
	NATURE.add_horizon(water,sea_bounds,Rect2(-8000,-8000,16000,16000))
	NATURE.add_fish(self,NATURE.fish_specs(Vector3.ZERO,_sea_depth,false))
	for pos in MOORINGS:
		var boat := BOAT.instantiate() as Node3D
		add_child(boat)
		boat.position = pos
		boat.rotation.y = signf(pos.x)*PI/2
		boats.append(boat)
	add_child(walker)
	var capsule := CapsuleShape3D.new()
	capsule.radius = .27
	capsule.height = 1.74
	var col := CollisionShape3D.new()
	col.shape = capsule
	col.position.y = capsule.height/2
	walker.add_child(col)
	walker.position = SPAWN
	add_child(cam)
	cam.far = 1500
	_update_camera()
	var ui := CanvasLayer.new()
	add_child(ui)
	var panel := PanelContainer.new()
	panel.position = Vector2(18, 18)
	ui.add_child(panel)
	var margin := MarginContainer.new()
	for side in ["left","right","top","bottom"]:
		margin.add_theme_constant_override("margin_" + side, 9)
	panel.add_child(margin)
	margin.add_child(hint)
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED

func _sea_depth(p: Vector3) -> float:
	var floor_y:=NATURE.height_at(p)
	if absf(p.x)<36 and absf(p.z)<54:
		floor_y=maxf(floor_y,.61-maxf(0,absf(p.x)-21)*.23)
	return maxf(0,NATURE.WATER_Y-floor_y)

func _unhandled_input(event: InputEvent) -> void:
	if event is InputEventMouseMotion and Input.mouse_mode == Input.MOUSE_MODE_CAPTURED:
		yaw -= event.relative.x * .003
		pitch = clampf(pitch - event.relative.y*.003, -1.3, 1.2)
	elif event is InputEventMouseButton and event.pressed:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	elif event is InputEventKey and event.pressed and not event.echo:
		match event.physical_keycode:
			KEY_ESCAPE: Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
			KEY_E: _interact()
			KEY_R: _reset()

func _ground(p: Vector3) -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(Vector3(p.x, 18, p.z), Vector3(p.x, -3, p.z))
	query.exclude = [walker.get_rid()]
	return get_world_3d().direct_space_state.intersect_ray(query)

func _navigable(p: Vector3, heading: float) -> bool:
	if p.x < -420 or p.x > 560 or absf(p.z)>290:
		return false
	# Sample bow, stern and both beams; the same imported coastline is used for walking.
	for offset in [Vector3.ZERO, Vector3(0,0,-2.1), Vector3(0,0,2.1), Vector3(.93,0,0), Vector3(-.93,0,0)]:
		var hit := _ground(p + offset.rotated(Vector3.UP, heading))
		if not hit.is_empty() and hit.position.y > NATURE.WATER_Y-.27:
			return false
	return true

func _landing() -> Vector3:
	for r in [1.5, 2.5, 3.4,4.4]:
		for i in 12:
			var p := helm.position + Vector3(r,0,0).rotated(Vector3.UP, i*TAU/12)
			var hit := _ground(p)
			if not hit.is_empty() and hit.position.y >= NATURE.WATER_Y+.02 and hit.position.y < 1.65 and hit.normal.y > .7:
				return hit.position + Vector3.UP*.03
	return Vector3.INF

func _interact() -> void:
	if helm != null:
		var dry := _landing()
		if dry.is_finite():
			walker.position = dry
			last_land = dry
			helm = null
	else:
		for boat in boats:
			if walker.position.distance_to(boat.position) < 3.8:
				helm = boat
				yaw = helm.rotation.y + PI # The pointed end faces local +Z.
				break

func _reset() -> void:
	for i in boats.size():
		boats[i].position = MOORINGS[i]
		boats[i].rotation = Vector3(0,signf(boats[i].position.x)*PI/2,0)
	helm = null
	last_land = SPAWN
	walker.position = SPAWN
	walker.velocity = Vector3.ZERO
	yaw = 0
	pitch = -.06

func _update_camera() -> void:
	cam.position = (walker.position + Vector3.UP*1.57 if helm == null else helm.position + Vector3.UP*1.45)
	cam.rotation = Vector3(pitch, yaw, 0)

func _walk(dir: Vector3, dt: float) -> void:
	var step := dir*5.2*dt
	if walker.is_on_floor() and not dir.is_zero_approx() and walker.test_move(walker.transform, step):
		var lift := Vector3.UP*.26
		if not walker.test_move(walker.transform, lift) and not walker.test_move(walker.transform.translated(lift),step):
			walker.position += lift
	walker.velocity.x = dir.x * 5.2
	walker.velocity.z = dir.z * 5.2
	walker.velocity.y -= 16*dt
	walker.move_and_slide()
	if walker.position.y < -.02:
		walker.position = last_land
		walker.velocity = Vector3.ZERO
	elif walker.is_on_floor() and walker.position.y > .15:
		last_land = walker.position

func _row(axis: Vector2, dt: float) -> void:
	var turn := -axis.x*1.25*dt
	var heading := helm.rotation.y + turn
	var dest := helm.position + Vector3(0,0,-axis.y*5*dt).rotated(Vector3.UP,heading)
	if _navigable(dest,heading):
		helm.position = dest
		helm.rotation.y = heading
		yaw += turn

func _physics_process(dt: float) -> void:
	elapsed += dt
	var axis := Vector2(
		int(Input.is_key_pressed(KEY_RIGHT))-int(Input.is_key_pressed(KEY_LEFT)),
		int(Input.is_key_pressed(KEY_DOWN))-int(Input.is_key_pressed(KEY_UP)))
	if helm == null:
		_walk(Vector3(axis.x,0,axis.y).limit_length(1).rotated(Vector3.UP,yaw), dt)
	elif not axis.is_zero_approx():
		_row(axis, dt)
	for i in boats.size():
		boats[i].position.y = .065 + .025*sin(elapsed*1.45+i)
	_update_camera()
	hint.text = "DISTRITO DE MAREAS  /  07\n%s" % (
		"Flechas: arriba/abajo remar, izquierda/derecha virar   E desembarcar   R volver" if helm != null else
		"Flechas caminar   Ratón mirar   E embarcar junto al bote   Esc cursor   R volver")
