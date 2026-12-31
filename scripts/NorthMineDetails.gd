extends RefCounted
## Client wayfinding and narrow gauge. NorthSites installs the
## machinery and timber from the same drawings as the dedicated colliders.
const Pass = preload("res://scripts/NorthPass.gd")
const Caves = preload("res://scripts/SouthCaves.gd")
const Camp = preload("res://scripts/MilitaryCamp.gd")
const Lang = preload("res://scripts/GameLang.gd")
const Sites = preload("res://scripts/FrontierSites.gd")
const GALLERY_LAYER := 1 << 15

var _site: StaticBody3D
var _batches := {}

# Local offsets, turns and sizes on the imported granite model. The four
# pieces share a visual root, one interaction target and one pickup gesture.
const STONES := [Vector4(-1.15,-1.04,.1,1), Vector4(1.22,1.06,2.4,.94),
	Vector4(-.98,1.2,-.84,.76), Vector4(1.13,-1.17,1.57,.85)]

static func show_pile(root: Node3D, quantity: int) -> void:
	var rocks := []
	NodeUtils.collect_mesh_instances(root, rocks)
	if rocks.size() == 1 and quantity > 1:
		var first: MeshInstance3D = rocks[0]
		root.rotation.y = .42
		for i in range(1,STONES.size()):
			var piece := first.duplicate(0) as MeshInstance3D
			first.get_parent().add_child(piece)
			rocks.append(piece)
	if rocks.size() != STONES.size():
		return
	for i in rocks.size():
		var rock: MeshInstance3D = rocks[i]
		var pose: Vector4 = STONES[i]
		rock.visible = i < quantity
		rock.position = Vector3(pose.x,rock.get_aabb().position.y*(1.0-pose.w),pose.y) if quantity > 1 else Vector3.ZERO
		rock.rotation.y = pose.z
		rock.scale = Vector3.ONE*pose.w

func build(world, tiles: Array) -> void:
	_site = world.get_node("NorthMine")
	var material := Caves.stone_material(world,Vector2(Pass.FACES[2].x,Pass.FACES[2].z))
	for mesh: ArrayMesh in tiles:
		var stone := MeshInstance3D.new()
		stone.name = "Tejo"
		stone.mesh = mesh
		stone.material_override = material
		stone.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_DOUBLE_SIDED
		stone.visibility_range_end = 800 if mesh.get_aabb().end.y > 0 else 160
		stone.visibility_range_end_margin = 16
		_site.add_child(stone)
	Camp.add_helipad(world,"NorthMineApron",Pass.LANDING,0)
	_headframe()
	_rails([Vector3(Pass.PORTAL,0,22)]+Pass.DECLINE)
	for i in Pass.HEADINGS.size():
		var approach := Vector3.RIGHT if i==1 else Vector3.BACK
		_rails([Pass.LEVELS[i]+approach*5]+Pass.HEADINGS[i])
	for siding: Array in Pass.SIDINGS:
		var split: Vector3 = siding[0]
		var cart: Vector3 = siding[1]
		var run: Vector3 = siding[2]
		var direction := run.normalized()
		var lead := cart-direction*1.25
		var tangent := direction*direction.dot(lead-split)*.4
		_curve(split,split+tangent,lead-tangent,lead)
		_straight(lead,cart+run)
	for i in Pass.DRIVES.size():
		_dress_drive(Pass.sets(Pass.DRIVES[i]),i)
	for room: Vector3 in Pass.ROOMS:
		var hook := room+Vector3.UP*4.32
		Sites.Art.place(_site,"PitChain",hook,0,112)
		Sites.Art.place(_site,"PitLamp",hook,0,112)
	for i in Pass.FACES.size():
		var frame := Pass.vein_frame(i)
		var bracket := Sites.Art.place(_site,"PitSurvey",frame.origin,frame.basis.get_euler().y,95)
		Sites.lettering(bracket,"%s %02d"%[Lang.t("VETA","VEIN"),i+1],Vector3(0,2.41,.063),.18,0,62)
		Sites.Art.place(_site,"PitLamp",frame*Vector3(0,2.82,1.14),0,112)
	for key: Array in _batches:
		_batch(key[0],_batches[key])
	_shelter_gallery(world.day_cycle)

static func _sky_access_at(eye: Vector3) -> float:
	if not Pass.inside_gallery(eye):
		return 1.0
	# The first 12 m are level; the tracks then descend out of daylight.
	return 1.0 - smoothstep(.5,28.0,Pass.MOUTH.z-eye.z)

func _shelter_gallery(cycle: DayNightCycle) -> void:
	if cycle and cycle.sun:
		cycle.sky_access_at = _sky_access_at
		cycle.sun.light_cull_mask &= ~GALLERY_LAYER
	# The short cloud shadow atlas ends partway down the ramp. Keep sunlight
	# off the distant tunnel even when viewed from the sunlit entrance.
	for part: GeometryInstance3D in _site.find_children("*","GeometryInstance3D",true,false):
		if part is Label3D:
			part.shaded = true
		var bounds: AABB = part.global_transform * part.get_aabb()
		if bounds.end.z < Pass.MOUTH.z-5 and bounds.end.y < Pass.MINE.y+5:
			part.layers = GALLERY_LAYER

func _headframe() -> void:
	# The trees screen the lower shed. Mount the enamel signs on the
	# winding deck, facing the landing pad and the trail from the lake.
	var base := Pass.HEADFRAME
	var front := Sites.Art.place(_site,"PitBoard",base+Vector3(0,11.52,3.16),0,310)
	var side := Sites.Art.place(_site,"PitBoard",base+Vector3(3.33,11.52,0),PI*.5,310)
	front.scale = Vector3.ONE*1.86
	side.scale = Vector3.ONE*1.78
	Sites.lettering(front,"LA VETA",Vector3(0,0,.079),.45,0)
	Sites.lettering(side,"%d m" % Pass.LEVELS[-1].y,Vector3(0,0,.079),.46,0)
	Sites.Art.place(_site,"PitLamp",base+Vector3(-.4,12.62,3),0,125)

func _dress_drive(frames: Array[Transform3D], drive: int) -> void:
	for i in frames.size():
		var frame := frames[i]
		var p := frame.origin
		if i>0 and frames[i-1].origin.distance_to(p)<7.5:
			var cable := frame
			cable.basis.z = frames[i-1].origin-p
			cable.origin += cable.basis.z*.5+Vector3.UP*3.13
			_instance("PitLines",cable)
		if i%2==0:
			Sites.Art.place(_site,"PitLamp",p+Vector3.UP*3.28,0,112)
		if drive>0:
			if i==0:
				_plate(frame,"%s %02d" % [Lang.t("FRENTE","FACE"),drive])
			continue
		if i==0:
			_plate(frame,"LA VETA")
		elif p==Pass.DECLINE[-2]:
			_plate(frame,"%s %02d" % [Lang.t("FRENTE","FACE"),Pass.FACES.size()])
		for level in Pass.LEVELS.size():
			if p==Pass.DECLINE[[1,4,7][level]]:
				_plate(frame,"%s  /  %d m" % [Lang.t("RAMPA","RAMP"),Pass.LEVELS[level].y])
			if p==Pass.DECLINE[[2,5,8][level]]:
				_plate(frame,"%s %02d  /  %d m" % [Lang.t("NIVEL","LEVEL"),level+1,Pass.LEVELS[level].y])

func _rails(points: Array) -> void:
	var a: Vector3 = points[0]
	for i in range(1,points.size()):
		var b: Vector3 = points[i]
		if i+1<points.size() and a.y==b.y and b.y==points[i+1].y:
			# Short tangent curves on the level landings, never on an incline.
			var c: Vector3 = points[i+1]
			var r := minf(4.3,minf(a.distance_to(b),b.distance_to(c))*.7)
			var entry := b.move_toward(a,r)
			var exit := b.move_toward(c,r)
			_straight(a,entry)
			_curve(entry,entry.lerp(b,.667),exit.lerp(b,.667),exit)
			a = exit
		else:
			_straight(a,b)
			a = b

func _curve(a: Vector3, out_handle: Vector3, in_handle: Vector3, b: Vector3) -> void:
	var prev := a
	var pieces := maxi(7,ceili(a.distance_to(b)))
	for i in range(1,pieces+1):
		var next := a.bezier_interpolate(out_handle,in_handle,b,float(i)/pieces)
		# Overlap the rail heads at the outside of the bend.
		_straight(prev,next,.14)
		prev = next

func _straight(a: Vector3, b: Vector3, overlap := .016) -> void:
	var count := maxi(1,roundi(a.distance_to(b)))
	var axis := Basis.looking_at(b-a).scaled_local(Vector3(1,1,a.distance_to(b)/count+overlap))
	for i in count:
		_instance("PitTrack",Transform3D(axis,a.lerp(b,(i+.5)/count)))

func _plate(frame: Transform3D, title: String) -> void:
	for side in [-1,1]:
		var yaw := frame.basis.get_euler().y+(PI if side<0 else 0.)
		var board := Sites.Art.place(_site,"PitBoard",frame*Vector3(0,3.79,.28*side),yaw,95)
		var text := title if side==1 else Lang.t("SALIDA","EXIT")
		Sites.lettering(board,text,Vector3(0,0,.079),minf(.41,3.51/text.length()),0,74)

func _instance(model: String, xf: Transform3D) -> void:
	# Small spatial batches keep distant track out of the lights and frustum.
	_batches.get_or_add([model,Vector3i((xf.origin/32).floor())],[]).append(xf)

func _batch(label: String, group: Array) -> void:
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.mesh = Sites.Art.mesh(label)
	mm.instance_count = group.size()
	for i in group.size():
		mm.set_instance_transform(i,group[i])
	var node := MultiMeshInstance3D.new()
	node.name = label
	node.multimesh = mm
	node.visibility_range_end = 128
	node.visibility_range_end_margin = 12
	_site.add_child(node)
