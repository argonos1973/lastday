extends StaticBody3D
class_name WindowGlass
## One collision batch per glazed assembly. Intact windows use the original
## imported mesh. Never duplicate a building or mutate a shared GLB resource.
const LAYOUT = preload("res://assets/models/environment/glazing.res")
const LAYER := 1 << 27
const SOUND := "res://assets/audio/glass_shatter.wav"
const LINKS := &"glazing"
const Cut = preload("res://scripts/WallCut.gd")
var site: String
var plan: Dictionary
var broken := {}
var _damage: Node
var _shape: CollisionShape3D
var _panel: MeshInstance3D
var _surface: Array
var _remaining: MeshInstance3D
var _fit := Vector3.ONE
var _radius := 0.0
var _hull := false
var _walls: Array[StaticBody3D] = []
var _originals := {}
var _splits: Array[CollisionShape3D] = []
var _override: Material
var _registered := false
static var _clear: StandardMaterial3D
static var _glint: StandardMaterial3D
static var _chip: Mesh
static var _fracture: Shader
static var _recording: AudioStream

static func install(world, body: Node3D, id: String, model: String, display: Node3D,
		at := Vector3.ZERO, fit := Vector3.ONE) -> WindowGlass:
	if not is_instance_valid(world) or not is_instance_valid(world.get("war_damage")) or not LAYOUT.get_meta("plans").has(model):
		return null
	var batch := new()
	batch.site = id
	batch.plan = LAYOUT.get_meta("plans")[model]
	batch.name = "Glass_"+id
	batch.position = at
	batch._damage = world.war_damage
	batch._fit = fit
	batch._hull = body.has_method("apply_hull_damage")
	# A moving vehicle must never collide with its own windscreen.
	batch.collision_layer = LAYER if batch._hull or model=="gelliswick" else LAYER | 1
	batch.collision_mask = 0
	batch._shape = CollisionShape3D.new()
	batch.add_child(batch._shape)
	if body!=world:
		if body is StaticBody3D:
			batch._walls.append(body)
		elif not batch._hull:
			batch._walls.assign(body.find_children("*","StaticBody3D",true,false))
		for wall in ([body] if batch._hull else batch._walls):
			var links: Array = wall.get_meta(LINKS,[])
			links.append(batch)
			wall.set_meta(LINKS,links)
	body.add_child(batch)
	if display:
		batch.bind_display(display if display is MeshInstance3D else display.find_child(batch.plan.node,true,false))
	world.war_damage.register_glass(batch)
	batch._registered = true
	return batch

func _enter_tree() -> void:
	# A rebuilt lot reattaches the same batch, not a second set of panes.
	if not _registered:
		return
	for wall in _walls:
		var links: Array = wall.get_meta(LINKS,[])
		links.append(self)
		wall.set_meta(LINKS,links)
	_damage.register_glass(self)

func _exit_tree() -> void:
	# Ruins keep their root and replace all the shapes underneath it.
	for wall in ([get_parent()] if _hull else _walls):
		if is_instance_valid(wall) and wall.has_meta(LINKS):
			var links: Array = wall.get_meta(LINKS)
			links.erase(self)
			if links.is_empty():
				wall.remove_meta(LINKS)
	if is_instance_valid(_damage) and _damage.glazing.get(site)==self:
		_damage.glazing.erase(site)

func near_shot(origin: Vector3, direction: Vector3, reach: float) -> bool:
	if collision_layer==0 or _shape.shape==null:
		return false
	var offset := global_position-origin
	var along := clampf(offset.dot(direction),0,reach)
	return offset.distance_squared_to(direction*along)<=pow(_radius+along*.12,2)

## The first physical contact wins. Some shells are thicker than their
## glazing: only look through that skin, and only on the same collider.
static func contact(hit: Dictionary, direction: Vector3) -> void:
	var body = hit.collider
	if not body is CollisionObject3D:
		return
	if not body is WindowGlass and not body.has_meta(LINKS):
		return
	for glass: WindowGlass in ([body] if body is WindowGlass else body.get_meta(LINKS)):
		if not is_instance_valid(glass) or glass.is_queued_for_deletion() or glass.collision_layer==0:
			continue
		var pane := glass._find_pane(hit.position,direction,body==glass)
		if pane.is_empty():
			continue
		glass._damage.shatter(glass.site,pane.index,pane.point,direction,pane.face)
		# Vehicle health still belongs to the hull, not a separate damage target.
		hit.collider = glass.get_parent() if glass._hull else glass
		return

func _find_pane(point: Vector3, direction: Vector3, on_sheet: bool) -> Dictionary:
	return _first_pane(point-direction*.012,point+direction*(.025 if on_sheet else .62))

## A shot may cross the cabin in several physics ticks. Only shatter panes
## before the resolved contact, never the far window behind a survivor.
func pierce(start: Vector3, end: Vector3) -> void:
	while _damage._authority and _shape.shape!=null:
		var pane := _first_pane(start,end)
		if pane.is_empty():
			return
		_damage.shatter(site,pane.index,pane.point,start.direction_to(end),pane.face)
		if not broken.has(pane.index):
			return

func _first_pane(start: Vector3, end: Vector3) -> Dictionary:
	var a := to_local(start)/_fit
	var b := to_local(end)/_fit
	var best := INF
	var nearest := {}
	for i in plan.panes.size():
		var pane: Dictionary = plan.panes[i]
		if broken.has(i) or pane.bounds.grow(.002).intersects_segment(a,b)==null:
			continue
		var points: PackedVector3Array = pane.faces
		for j in range(0,points.size(),3):
			var cut = Geometry3D.segment_intersects_triangle(a,b,points[j],points[j+1],points[j+2])
			if cut!=null and a.distance_squared_to(cut)<best:
				best = a.distance_squared_to(cut)
				nearest = {"index":i,"point":to_global(cut*_fit),"face":j}
	return nearest

func apply(indices: Array) -> void:
	var changed := false
	for index in indices:
		if not index is int or index<0 or index>=plan.panes.size() or broken.has(index):
			continue
		broken[index] = true
		changed = true
		if not _walls.is_empty():
			_open(plan.panes[index].faces)
	if not changed and _radius>0:
		return
	var faces := PackedVector3Array()
	for i in plan.panes.size():
		if not broken.has(i):
			faces.append_array(plan.panes[i].faces)
	if _fit!=Vector3.ONE:
		faces = Transform3D(Basis.from_scale(_fit),Vector3.ZERO)*faces
	if faces.is_empty():
		_shape.shape = null
	else:
		var shell := ConcavePolygonShape3D.new()
		shell.backface_collision = true
		shell.set_faces(faces)
		_shape.shape = shell
		if _radius==0:
			for p in faces:
				_radius = maxf(_radius,p.length())
	if changed and is_instance_valid(_panel):
		_redraw()

func bind_display(display: MeshInstance3D) -> void:
	_panel = display
	# Read only the glass surface during loading. A GPU readback on impact
	# synchronizes the whole render queue, even for a tiny door window.
	if display != null and not plan.divided:
		_surface = display.mesh.surface_get_arrays(plan.surface)
	if not broken.is_empty():
		_redraw()

static func _invisible() -> StandardMaterial3D:
	if _clear == null:
		_clear = StandardMaterial3D.new()
		_clear.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
		_clear.albedo_color = Color.TRANSPARENT
	return _clear

func _redraw() -> void:
	if not _remaining:
		_override = _panel.get_surface_override_material(plan.surface)
		_remaining = _replace_surface(_panel)
	_remaining.mesh = _sheet_mesh(broken)

func repair() -> void:
	if broken.is_empty() or _hull:
		return
	for shape in _splits:
		if is_instance_valid(shape):
			shape.free()
	_splits.clear()
	for shape: CollisionShape3D in _originals:
		shape.shape = _originals[shape]
		shape.disabled = false
	_originals.clear()
	if is_instance_valid(_remaining):
		_panel.set_surface_override_material(plan.surface,_override)
		_remaining.free()
		_remaining = null
	broken.clear()
	_radius = 0.
	apply([])

func _replace_surface(panel: MeshInstance3D) -> MeshInstance3D:
	var remaining := MeshInstance3D.new()
	remaining.name = "RemainingGlass"
	remaining.material_override = panel.get_active_material(plan.surface)
	remaining.visibility_range_end = panel.visibility_range_end
	remaining.visibility_range_end_margin = panel.visibility_range_end_margin
	panel.add_child(remaining)
	panel.set_surface_override_material(plan.surface,_invisible())
	return remaining

## Draw both passes of an actual replacement, not just the fracture shader.
## A clear quad alone doesn't prepare the imported panel's vertex format.
func warm_sheet(holder: Node3D, seen: Dictionary) -> void:
	if not is_instance_valid(_panel) or _remaining or plan.panes.size()<2:
		return
	var key := [plan.divided,_panel.mesh.surface_get_format(plan.surface)]
	if seen.has(key):
		return
	seen[key] = true
	var sample := MeshInstance3D.new()
	sample.mesh = _panel.mesh
	sample.set_surface_override_material(plan.surface,_panel.get_active_material(plan.surface))
	var bounds: AABB = plan.panes[1].bounds
	sample.scale = Vector3.ONE / maxf(bounds.get_longest_axis_size(),.5)
	sample.position = -bounds.get_center()*sample.scale
	holder.add_child(sample)
	_replace_surface(sample).mesh = _sheet_mesh({0:true})

func _sheet_mesh(missing: Dictionary) -> Mesh:
	if missing.size()==plan.panes.size() and plan.fixed.is_empty():
		return null
	if plan.divided:
		# These are untextured sheets cut along the original metal bars.
		var st := SurfaceTool.new()
		st.begin(Mesh.PRIMITIVE_TRIANGLES)
		for i in plan.panes.size():
			if not missing.has(i):
				for point: Vector3 in plan.panes[i].faces:
					st.add_vertex(point)
		st.generate_normals()
		return st.commit()
	else:
		# Keep UVs, tint, curved normals and any non-window pieces sharing
		# the material. Only the glass index buffer changes.
		var indices: PackedInt32Array = plan.fixed.duplicate()
		for i in plan.panes.size():
			if not missing.has(i):
				indices.append_array(plan.panes[i].indices)
		var arrays := _surface.duplicate()
		arrays[Mesh.ARRAY_INDEX] = indices
		var mesh := ArrayMesh.new()
		mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,arrays)
		return mesh

## Split only the wall backing this pane. Keep the original prop, door
## hinge, floor, frame and all other shapes on the same physics body.
func _open(faces: PackedVector3Array) -> void:
	var points := global_transform*Transform3D(Basis.from_scale(_fit),Vector3.ZERO)*faces
	for wall in _walls:
		for child in wall.get_children():
			if not child is CollisionShape3D or child.disabled or child.is_queued_for_deletion():
				continue
			var local: PackedVector3Array = child.global_transform.affine_inverse()*points
			var hole := AABB(local[0],Vector3.ZERO)
			for p in local:
				hole = hole.expand(p)
			var axis := hole.get_shortest_axis_index()
			if hole.size[axis]>.12:
				continue
			hole.position[axis] -= .56
			hole.size[axis] += 1.12
			if child.shape is BoxShape3D:
				var size: Vector3 = child.shape.size
				if size[axis]<=.8 and hole.intersects(AABB(-size*.5,size)):
					_split_box(child,hole,axis,size)
			elif child.shape is ConcavePolygonShape3D:
				_cut_faces(child,hole)

func _split_box(source: CollisionShape3D, hole: AABB, axis: int, size: Vector3) -> void:
	var low := -size*.5
	var high := size*.5
	for i in 3:
		if i==axis:
			continue
		var a := high
		a[i] = minf(a[i],hole.position[i])
		_piece(source,low,a)
		var b := low
		b[i] = maxf(b[i],hole.end[i])
		_piece(source,b,high)
		low[i] = a[i]
		high[i] = b[i]
	source.disabled = true
	# Subsequent panes can split a leftover jamb. Only restore the original
	# wall, never one of the intermediate cut-outs.
	if source not in _splits:
		_originals[source] = source.shape

func _piece(source: CollisionShape3D, low: Vector3, high: Vector3) -> void:
	if (high-low)[(high-low).min_axis_index()]<.002:
		return
	var shape := BoxShape3D.new()
	shape.size = high-low
	var part := CollisionShape3D.new()
	part.shape = shape
	part.transform = source.transform.translated_local((low+high)*.5)
	source.get_parent().add_child(part)
	_splits.append(part)

## The keeper's hut and valley have imported triangle shells, not boxes.
## Clip only intersecting faces; the collision library is shared by peers.
func _cut_faces(source: CollisionShape3D, hole: AABB) -> void:
	var original := source.shape as ConcavePolygonShape3D
	var triangles := original.get_faces()
	var kept := Cut.faces(triangles,hole)
	if kept != triangles:
		_originals.get_or_add(source,original)
		var shell := ConcavePolygonShape3D.new()
		shell.backface_collision = original.backface_collision
		shell.set_faces(kept)
		source.shape = shell

static func prepare_break() -> void:
	if _glint != null:
		return
	_recording = load(SOUND)
	_fracture = load("res://shaders/glass_fracture.gdshader")
	_chip = load("res://assets/models/props/glass_chip.obj")
	_glint = StandardMaterial3D.new()
	_glint.albedo_color = Color(.74,.94,.99,.55)
	_glint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_glint.roughness = .06
	_glint.metallic_specular = .92
	_glint.emission_enabled = true
	_glint.emission = Color(.09,.12,.15)

static func warm_fracture(holder: Node3D) -> void:
	prepare_break()
	# The fracture uses unindexed position/UV triangles, not the vertex
	# format of a QuadMesh. The clear sheet and flying chips are separate passes.
	_web(holder,PackedVector3Array([Vector3.LEFT,Vector3.RIGHT,Vector3.UP]),
		PackedVector2Array([Vector2.LEFT,Vector2.RIGHT,Vector2.UP]),1.0)
	_spray(holder,Vector3.UP)

## The fracture is confined to the original triangles. Even raked tower
## glazing and curved windscreens keep their outline as the cracks spread.
func _crack(index: int, local: Vector3, face: int) -> Vector3:
	var points: PackedVector3Array = plan.panes[index].faces
	var a := (points[face+1]-points[face])*_fit
	var b := (points[face+2]-points[face])*_fit
	var normal := a.cross(b).normalized()
	var u := a.normalized().rotated(normal, float(hash(local) % 631)*.01)
	var v := normal.cross(u)
	var vertices := PackedVector3Array()
	var coords := PackedVector2Array()
	var radius := .01
	for i in range(0,points.size(),3):
		# Draw the struck skin only, not the bevels or the far side.
		var p := (points[i+1]-points[i])*_fit
		var q := (points[i+2]-points[i])*_fit
		if p.cross(q).normalized().dot(normal) < .3:
			continue
		for j in range(i,i+3):
			var vertex := points[j]*_fit
			var delta := vertex-local
			vertices.append(vertex)
			coords.append(Vector2(delta.dot(u),delta.dot(v)))
			radius = maxf(radius,delta.length())
	_web(self,vertices,coords,radius)
	return normal

static func _web(parent: Node3D, vertices: PackedVector3Array, coords: PackedVector2Array, radius: float) -> void:
	var data := []
	data.resize(Mesh.ARRAY_MAX)
	data[Mesh.ARRAY_VERTEX] = vertices
	data[Mesh.ARRAY_TEX_UV] = coords
	var sheet := ArrayMesh.new()
	sheet.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES,data)
	var mat := ShaderMaterial.new()
	mat.shader = _fracture
	mat.set_shader_parameter("radius",radius)
	var web := MeshInstance3D.new()
	web.name = "GlassFracture"
	web.mesh = sheet
	web.material_override = mat
	web.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(web)
	var fall := web.create_tween()
	fall.tween_method(func(t: float): mat.set_shader_parameter("age",t),0.,1.,.24)
	fall.tween_callback(web.queue_free)

func play_break(world: Node3D, index: int, local: Vector3, direction: Vector3, face: int) -> void:
	var point := to_global(local)
	var ear := world.get_viewport().get_camera_3d()
	if ear!=null and ear.global_position.distance_squared_to(point)>85*85:
		return
	prepare_break()
	var sound := AudioStreamPlayer3D.new()
	sound.name = "ShatteringGlass"
	sound.stream = _recording
	sound.bus = AudioSystem.exterior_bus()
	sound.unit_size = 12
	sound.max_distance = 85
	sound.pitch_scale = .94 + float(hash(local) % 121) * .001
	world.add_child(sound)
	sound.global_position = point
	sound.finished.connect(sound.queue_free)
	sound.play()
	if ear!=null and ear.global_position.distance_squared_to(point)>48*48:
		return
	var normal := _crack(index,local,face)
	if normal.dot(direction) < 0:
		normal = -normal
	_spray(sound,(global_basis*(direction.normalized()+normal*.36)).normalized())

static func _spray(parent: Node3D, direction: Vector3) -> void:
	var chips := CPUParticles3D.new()
	chips.name = "GlassSpray"
	chips.one_shot = true
	chips.amount = 62
	chips.explosiveness = .9
	chips.lifetime = .82
	chips.direction = direction
	chips.spread = 75
	chips.particle_flag_rotate_y = true
	chips.initial_velocity_min = .45
	chips.initial_velocity_max = 5.2
	chips.gravity = Vector3.DOWN*10.8
	chips.angular_velocity_max = 920
	chips.angular_velocity_min = -820
	chips.angle_min = -180
	chips.angle_max = 180
	chips.scale_amount_min = .22
	chips.mesh = _chip
	chips.material_override = _glint
	chips.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	parent.add_child(chips)
	chips.restart()
