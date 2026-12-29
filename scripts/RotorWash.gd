extends RefCounted
## One upload for the shared sea, lake and river surface. The aircraft have
## already interpolated their network positions when the water owner runs.
const Swell = preload("res://scripts/SeaSwell.gd")
const Effects = preload("res://scripts/HelicopterDamageFX.gd")
const MAX_ROTORS := 6
const RANGE := 240.0
var _sources := PackedVector4Array()
var _sprays := {}
var _count := 0

func _init() -> void:
	_sources.resize(MAX_ROTORS)

func update(water: MeshInstance3D, material: ShaderMaterial, sea: Swell.SurfaceSampler) -> void:
	var world = water.get_parent()
	var fleet = world.get("helicopters")
	if not fleet is Dictionary:
		return
	var camera := water.get_viewport().get_camera_3d()
	var count := 0
	var now := Swell.seconds()
	for id in fleet:
		var heli = fleet[id]
		if not is_instance_valid(heli) or heli.landed or heli.destroyed or not heli.is_visible_in_tree() or heli.rpm < .2 or heli._rotor_radius <= 0:
			continue
		var p: Vector3 = heli.global_position
		if camera != null and camera.global_position.distance_squared_to(p) > RANGE*RANGE:
			continue
		var level := -INF
		var offshore := Swell.BOUNDS.has_point(Vector2(p.x,p.z))
		if offshore:
			if p.y > 22 or world.get_sea_walk_depth_at(p) < .06:
				continue
			level = sea.height_at(p,now)
		elif world.get_river_depth_at(p) > .06:
			level = world.get_river_surface_y_at(p)
		if not is_finite(level):
			continue
		var height := maxf(0,p.y-level)
		var radius: float = heli._rotor_radius
		var power := smoothstep(.2,1.0,heli.rpm)*(1.0-smoothstep(.32,3.0,height/radius))
		power *= 1.0-.63*smoothstep(3.0,29.0,Vector2(heli.velocity.x,heli.velocity.z).length())
		if power < .01:
			continue
		radius += height*.16
		_sources[count] = Vector4(p.x,p.z,radius,power)
		count += 1
		if power > .18:
			if not _sprays.has(id):
				var mist := _mist()
				water.add_child(mist,true)
				_sprays[id] = mist
			var spray: CPUParticles3D = _sprays[id]
			spray.global_position = Vector3(p.x,level+.08,p.z)
			spray.emission_ring_inner_radius = radius*.68
			spray.emission_ring_radius = radius*1.08
			spray.color = Color(.81,.92,.97,.48*power)
			spray.emitting = true
			spray.set_meta("last_wash",now)
		if count == MAX_ROTORS:
			break
	for id in _sprays.keys():
		var mist: CPUParticles3D = _sprays[id]
		var elapsed: float = now-mist.get_meta("last_wash")
		if elapsed > 0:
			mist.emitting = false
		if elapsed > mist.lifetime:
			mist.queue_free()
			_sprays.erase(id)
	if count != _count:
		material.set_shader_parameter("rotor_count",count)
		_count = count
	if count:
		material.set_shader_parameter("rotor_wash",_sources)

func _mist() -> CPUParticles3D:
	var mist := Effects._cloud(false)
	mist.name = "RotorMist"
	mist.emitting = false
	mist.top_level = true
	mist.amount = 100
	mist.lifetime = .64
	mist.emission_shape = CPUParticles3D.EMISSION_SHAPE_RING
	mist.emission_ring_axis = Vector3.UP
	mist.emission_ring_height = .18
	mist.scale_amount_min = .76
	mist.scale_amount_max = 1.63
	mist.radial_accel_min = 12
	mist.radial_accel_max = 31
	mist.initial_velocity_min = 1.12
	mist.initial_velocity_max = 3.6
	mist.gravity = Vector3.DOWN*7.8
	return mist
