extends Node3D
## Presentation only. The authority has already resolved the hit and decides
## which walls are solid. Nothing in this node owns a collider or a pickup.
const FX = preload("res://scripts/HelicopterDamageFX.gd")
const Impact = preload("res://scripts/CannonImpactFX.gd")
const Wall = preload("res://scripts/WallSection.gd")
const Wind = preload("res://scripts/SeaWind.gd")
const Scatter = preload("res://scripts/RubbleScatter.gd")
const MAX_FALLS := 6
const MAX_PLUMES := 12
const DISTANCE := 1250.
var _columns: MultiMesh
var _fracture: Shader
var _sources := {}
var _falls: Array[Node3D] = []
var _refresh := 0.

func _ready() -> void:
	set_process(false)
	_fracture = load("res://shaders/falling_masonry.gdshader")
	var soot := ShaderMaterial.new()
	soot.shader = load("res://shaders/battle_smoke.gdshader")
	soot.set_shader_parameter("atlas",load(FX.FUEL))
	soot.set_shader_parameter("turbulence",load(FX.CLOUD))
	var card := QuadMesh.new()
	card.material = soot
	_columns = MultiMesh.new()
	_columns.transform_format = MultiMesh.TRANSFORM_3D
	_columns.mesh = card
	_columns.instance_count = 24
	for i in _columns.instance_count:
		_columns.set_instance_transform(i,Transform3D.IDENTITY)
	_columns.custom_aabb = AABB(Vector3(-40,-4,-40),Vector3(80,70,80))

func warm(world: Node, holder: Node3D) -> void:
	Impact.prepare(world)
	holder.add_child(FX.fireball(4.8))
	var plume := _column(holder,Vector3.ZERO,.2,Vector3.ZERO)
	plume.set_instance_shader_parameter("age",3.)
	holder.add_child(FX.flames())
	for key in Scatter.PIECES:
		var mesh := Wall.fragment(key)
		var part := MeshInstance3D.new()
		part.mesh = mesh
		part.material_override = _finish(mesh.surface_get_material(0))
		holder.add_child(part)
		_batch(holder,mesh,1).set_instance_transform(0,Transform3D.IDENTITY)

func start(world: Node, id: String, pose: Transform3D, bounds: AABB, hit: Vector3,
		bay: bool, art: Array, live: bool, age: float, lifetime: float) -> void:
	var size := bounds.size
	var radius := clampf(minf(size.x,size.z)*.5,1.7,10.) if not bay else size.z*.5
	var side := hit.slide(Vector3.UP).normalized() if not bay else Vector3.LEFT
	if side.is_zero_approx():
		side = Vector3.FORWARD
	var vent := hit.slide(Vector3.UP)*.57 + Vector3.UP*.6
	if bay:
		vent = Vector3(-.46,.25,signf(hit.z)*radius*.79)
	# Use the shared weather reading, not each client's local gust clock.
	var weather := Wind.reading(world)
	var wind := Vector3.BACK.rotated(Vector3.UP,-deg_to_rad(weather.y))*clampf(weather.x,2.,10.)
	var scale_m := .35 if bay else clampf(radius*.18,.6,1.25)
	_sources[id] = {"at":pose*vent,"wind":wind,"scale":scale_m,"age":age,"life":lifetime,"column":null}
	_refresh = 0.
	set_process(true)
	var eye := get_viewport().get_camera_3d()
	if not live or (eye and eye.global_position.distance_to(pose.origin)>620.):
		return
	_falls = _falls.filter(is_instance_valid)
	if _falls.size() >= MAX_FALLS:
		_falls.pop_front().queue_free()
	var cloud := FX.collapse(world,pose.origin,radius,bay,wind,age)
	_falls.append(cloud)
	var scene := Node3D.new()
	scene.name = "Fracture"
	cloud.add_child(scene)
	scene.global_transform = pose
	if not bay:
		_fall(scene,art,side,size,age)

func _column(parent: Node3D, at: Vector3, scale_m: float, wind: Vector3) -> MultiMeshInstance3D:
	var node := MultiMeshInstance3D.new()
	node.name = "Column"
	node.multimesh = _columns
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	node.set_instance_shader_parameter("scale_m",scale_m)
	node.set_instance_shader_parameter("drift",wind*2.4)
	node.position = at
	parent.add_child(node,true)
	return node

func extinguish(id: String) -> void:
	if _sources.has(id):
		if _sources[id].column != null:
			_sources[id].column.queue_free()
		_sources.erase(id)

func thin(id: String) -> void:
	extinguish(id)
	var field := get_node_or_null("Debris_"+id)
	if field:
		for batch: MultiMeshInstance3D in field.get_children():
			batch.multimesh.visible_instance_count = ceili(batch.multimesh.instance_count*.33)

func clear_site(id: String) -> void:
	extinguish(id)
	var field := get_node_or_null("Debris_"+id)
	if field:
		field.free()

func _select() -> void:
	var eye := get_viewport().get_camera_3d()
	var ids := _sources.keys()
	var here := eye.global_position if eye else Vector3.ZERO
	if eye and ids.size()>MAX_PLUMES:
		ids.sort_custom(func(a,b): return here.distance_squared_to(_sources[a].at)<here.distance_squared_to(_sources[b].at))
	for i in ids.size():
		var source: Dictionary = _sources[ids[i]]
		if i>=MAX_PLUMES or (eye and here.distance_squared_to(source.at)>DISTANCE*DISTANCE):
			if source.column != null:
				source.column.queue_free()
				source.column = null
			continue
		if source.column == null:
			var plume := _column(self,source.at,source.scale,source.wind)
			for offset: Vector3 in [Vector3.ZERO,Vector3(1.28,-.21,-.54),Vector3(-.97,-.23,.76)]:
				var fire := FX.flames()
				fire.position = offset*source.scale
				fire.scale = Vector3.ONE*(4.3-offset.length())*source.scale
				plume.add_child(fire,true)
			source.column = plume

func _process(delta: float) -> void:
	_refresh -= delta
	if _refresh<=0.:
		_select()
		_refresh = .65
	for id in _sources.keys():
		var source: Dictionary = _sources[id]
		source.age += delta
		if source.age>=source.life:
			extinguish(id)
		elif source.column != null:
			var plume: MultiMeshInstance3D = source.column
			var t: float = source.age/source.life
			plume.set_instance_shader_parameter("age",source.age)
			plume.set_instance_shader_parameter("density",1.-smoothstep(.7,1.,t))
			for fire in plume.get_children():
				fire.set_instance_shader_parameter("envelope",1.-smoothstep(.25,.8,t))
	set_process(not _sources.is_empty())

func _finish(material: Material) -> ShaderMaterial:
	var cut := ShaderMaterial.new()
	cut.shader = _fracture
	if material is BaseMaterial3D:
		var scale_uv: Vector3 = material.uv1_scale
		var offset: Vector3 = material.uv1_offset
		cut.set_shader_parameter("mapping",Vector4(scale_uv.x,scale_uv.y,offset.x,offset.y))
		cut.set_shader_parameter("face",material.albedo_texture)
		cut.set_shader_parameter("tint",material.albedo_color)
		cut.set_shader_parameter("painted",material.vertex_color_use_as_albedo)
	else:
		cut.set_shader_parameter("tint",Color(.34,.29,.26))
	return cut

static func _plane(local: Transform3D, axis: Vector3, offset := 0.) -> Vector4:
	var direction := local.basis.transposed()*axis
	return Vector4(direction.x,direction.y,direction.z,local.origin.dot(axis)-offset)

# Render four pieces of the original facade. A shared jagged cut in lot
# coordinates keeps the brick courses aligned without reading back vertices.
func _fall(scene: Node3D, art: Array, side: Vector3, extent: Vector3, age: float) -> void:
	var inverse := scene.global_transform.affine_inverse()
	var parts: Array[Node3D] = []
	var cross := Vector3.UP.cross(side)
	var height := clampf(extent.y,3.,32.)
	for i in 4:
		var part := Node3D.new()
		scene.add_child(part)
		parts.append(part)
		var delay := .23*(i%2) + (.16 if i>=2 else 0.)
		var duration := sqrt(height/6.)*(1. if i>=2 else .72)
		var tilt := cross*(1. if i%2==0 else -.67) + side*(.29 if i>=2 else -.3)
		var tumble := func(t: float):
			var rotation := Basis(tilt.normalized(),(.62 if i>=2 else .39)*t)
			var move := side*(1.3 if i%2==0 else -.8)*t - Vector3.UP*height*1.23*t*t
			part.transform = Transform3D(rotation,move)
		var start := clampf((age-delay)/duration,0.,1.)
		var drop := part.create_tween()
		drop.tween_method(tumble,start,1.,duration*(1.-start)).set_delay(maxf(0.,delay-age))
		drop.tween_callback(part.queue_free)
	var count := 0
	for root in art:
		if not is_instance_valid(root) or not root.is_visible_in_tree():
			continue
		var surfaces: Array = [root] if root is MeshInstance3D else root.find_children("*","MeshInstance3D",true,false)
		for mesh: MeshInstance3D in surfaces:
			if not mesh.mesh or not mesh.is_visible_in_tree():
				continue
			var local := inverse*mesh.global_transform
			var box := local*mesh.get_aabb()
			if box.end.y<height*.29 or box.size.y<.78 or minf(box.size.x,box.size.z)<minf(extent.x,extent.z)*.43:
				continue
			var finishes := []
			for slot in mesh.mesh.get_surface_count():
				finishes.append(_finish(mesh.get_active_material(slot)))
			for i in 4:
				var piece := MeshInstance3D.new()
				piece.mesh = mesh.mesh
				piece.transform = local
				for slot in finishes.size():
					piece.set_surface_override_material(slot,finishes[slot])
				piece.set_instance_shader_parameter("section",float(i))
				piece.set_instance_shader_parameter("grade",scene.global_position.y)
				piece.set_instance_shader_parameter("along",_plane(local,side))
				piece.set_instance_shader_parameter("across",_plane(local,cross))
				piece.set_instance_shader_parameter("level",_plane(local,Vector3.UP,height*.37))
				parts[i].add_child(piece)
			count += 1
			if count>=3:
				return

static func _batch(parent: Node3D, mesh: Mesh, count: int) -> MultiMesh:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = mesh
	mm.instance_count = count
	var node := MultiMeshInstance3D.new()
	node.name = "Fragments"
	node.multimesh = mm
	node.visibility_range_end = 320.
	node.visibility_range_end_margin = 16.
	parent.add_child(node)
	return mm

class Flight:
	var start: Vector3
	var rest: Transform3D
	var axis: Vector3
	var skip: Vector3
	var spin: float
	var fall: float
	var bounce: float

	func _init(at: Vector3, target: Transform3D, speed: float, turn: float) -> void:
		start = at
		rest = target
		var run := (target.origin-start).slide(rest.basis.y.normalized())
		skip = (run*.1).limit_length(.58)
		axis = Vector3.UP.cross(run).normalized()
		if axis.is_zero_approx():
			axis = Vector3.RIGHT
		spin = turn
		fall = (speed+sqrt(speed*speed+19.62*maxf(0.,start.y-rest.origin.y)))/9.81
		bounce = clampf(fall*.23,.22,.42)

	func pose(t: float) -> Transform3D:
		if t>=fall+bounce:
			return rest
		var p: Vector3
		if t<fall:
			p = start.lerp(rest.origin-skip,t/fall) + Vector3.UP*(4.905*t*(fall-t))
		else:
			var u := (t-fall)/bounce
			p = rest.origin-skip*(1.-u) + Vector3.UP*(4.905*bounce*bounce*u*(1.-u))
		var twist := spin*(maxf(0.,fall-t)+minf(fall+bounce-t,bounce)*.27)
		return Transform3D(Basis(axis,twist)*rest.basis,p)

# These batches belong to the world, never to the dust puff or the old wall.
# Only the short flight needs updates. A returning player gets the same final
# transforms directly, even if the original wall no longer exists.
func scatter(id: String, layout: PackedInt32Array, site: Node3D, hit: Vector3, age: float) -> void:
	var field := Node3D.new()
	field.name = "Debris_"+id
	add_child(field)
	var anchor := Scatter.contact(layout,0).origin
	field.global_position = anchor
	var eye := get_viewport().get_camera_3d()
	var animate := hit.is_finite() and is_instance_valid(site) and (not eye or eye.global_position.distance_to(hit)<185.)
	var count := layout.size()/Scatter.STRIDE/Scatter.PIECES.size()
	var bay := count==Scatter.BAY_COUNT
	var height := 0.
	if animate:
		var bounds: AABB = site.get_meta(&"war_bounds",AABB(Vector3.ZERO,Vector3.ONE*6))
		height = minf(bounds.size.y,26.)
	var rng := RandomNumberGenerator.new()
	rng.seed = id.hash()
	var index := 0
	for key in Scatter.PIECES:
		var mesh := Wall.fragment(key)
		var mm := _batch(field,mesh,count)
		var flights: Array[Flight] = []
		var duration := 0.
		for i in count:
			var rest := Scatter.contact(layout,index).translated_local(Vector3.DOWN*mesh.get_aabb().position.y)
			rest.origin -= anchor
			index += 1
			if not animate:
				mm.set_instance_transform(i,rest)
				continue
			var at := hit-anchor+Vector3.UP*rng.randf_range(-.38,.95)
			if not bay and i%2:
				at = (site.global_position-anchor).lerp(rest.origin,.43)
				at.y = site.global_position.y-anchor.y+height*rng.randf_range(.28,.78)
			var speed := rng.randf_range(2.3,6.5 if bay else 9.1)
			var flight := Flight.new(at,rest,speed,rng.randf_range(-13.,13.))
			flights.append(flight)
			duration = maxf(duration,flight.fall+flight.bounce)
			mm.set_instance_transform(i,flight.pose(age))
		if animate and age<duration:
			field.create_tween().tween_method(_advance.bind(mm,flights),age,duration,duration-age)

static func _advance(t: float, mm: MultiMesh, flights: Array[Flight]) -> void:
	for i in flights.size():
		mm.set_instance_transform(i,flights[i].pose(t))
