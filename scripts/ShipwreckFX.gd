extends Node3D
## The physical hull descends on the authority too. Only the visible model
## lists, so ejected swimmers and world-space smoke never rotate with it.
const FX = preload("res://scripts/HelicopterDamageFX.gd")
const Contact = preload("res://scripts/WaterContact.gd")
const Wind = preload("res://scripts/SeaWind.gd")

# Local ignition points on the actual decks; W is flame height in metres.
const SKIFF := [Vector4(.23,.54,.74,2.5), Vector4(-.38,.45,-.18,1.9), Vector4(.1,.65,-1.47,1.35)]
const SLOOP := [Vector4(.24,1,1.2,3.8), Vector4(-.42,.72,-.54,2.9), Vector4(.73,1,-1.79,2.2)]
const CRUISER := [Vector4(-.58,1.75,-1.5,5), Vector4(.34,3.76,2.14,4.1),
	Vector4(.97,1.85,-4.26,3.45), Vector4(-1.28,2.29,3.62,2.75)]
const TRAWLER := [Vector4(1.38,2.4,-8.68,9), Vector4(-3.6,3.45,-5.72,6.5),
	Vector4(4.16,6.55,-1.05,5.65), Vector4(-4.16,6.5,1.67,5.9),
	Vector4(-.85,12.46,4.04,6.6), Vector4(1.65,12.46,5.97,4.65),
	Vector4(3.56,4.02,10.13,4.41), Vector4(-3.6,3.9,10.16,4.95)]

var _hull
var _start: Transform3D
var _side: float
var _end: float
var _level: float
var _vents: Array
var _fires: Array[MeshInstance3D] = []
var _canvas: Array[ShaderMaterial] = []
var _scorched: Array[MeshInstance3D] = []
var _rig_hit := false
var _soot: ShaderMaterial
var _smoke: CPUParticles3D
var _glow: OmniLight3D
var _last := -1.0

func setup(hull, hit: Vector3, ignite: bool) -> void:
	_hull = hull
	_start = hull.visual.transform
	_level = hull.world.get_river_surface_y_at(hull.global_position)
	var local: Vector3 = hull.visual.to_local(hit)
	_side = -1.0 if local.x < 0 else 1.0
	_end = -1.0 if local.z < 0 else 1.0
	match hull.boat_id:
		"eastfish": _vents = TRAWLER.duplicate()
		"eastlarge": _vents = CRUISER.duplicate()
		"eastsail": _vents = SLOOP.duplicate()
		_: _vents = SKIFF.duplicate()
	_scorch(hull.visual,local)
	_rig_hit = not _canvas.is_empty() and local.y > (4.1 if hull.boat_id == "eastlarge" else 1.8)
	if ignite:
		FX.burst(self,hit,Vector3.UP,true,false,true)
		if hit.y < _level+1.4:
			Contact.splash(hull.world,Vector3(hit.x,_level,hit.z),1,Vector3.ZERO,Contact.Source.CANNON)
	var size: float = _vents[0].w
	_vents.push_front(Vector4(local.x, maxf(.42,local.y), local.z, size*.82))
	for vent in _vents:
		var fire := FX.flames()
		fire.visibility_range_end = 530
		fire.layers = 1 << 17
		fire.scale = Vector3.ONE * vent.w
		add_child(fire)
		_fires.append(fire)
	_smoke = FX._cloud(false)
	_smoke.color = Color(.1,.095,.09,.9)
	_smoke.scale_amount_min = size * .48
	_smoke.scale_amount_max = size * .89
	_smoke.initial_velocity_min = size*.55
	_smoke.initial_velocity_max = size*.78
	_smoke.gravity = Wind.velocity(hull.world,Wind.seconds())*.45 + Vector3.UP
	_smoke.lifetime = 3.25
	add_child(_smoke)
	_glow = OmniLight3D.new()
	_glow.light_color = Color("#ff792c")
	_glow.omni_range = size * 2.4
	add_child(_glow)

func _scorch(model: Node3D, strike: Vector3) -> void:
	var grain := load("res://shaders/wave_field.png")
	_soot = ShaderMaterial.new()
	_soot.shader = load("res://shaders/hull_scorch.gdshader")
	_soot.set_shader_parameter("grain",grain)
	_soot.set_shader_parameter("impact",strike)
	_soot.set_shader_parameter("seat",_vents[0])
	var upper: Vector4 = _vents[0]
	for vent: Vector4 in _vents:
		if vent.y > upper.y:
			upper = vent
	_soot.set_shader_parameter("upper",upper)
	for part in model.find_children("*","Node3D",true,false):
		if part is Light3D or part.name in [&"HouseLights", &"RunningLights", &"PanelLights", &"GalleyHeat"]:
			part.hide()
		elif part.name in [&"JibSail", &"MainSail"]:
			# The sail shader already knows the furled shape and cloth UVs.
			var canvas: ShaderMaterial = part.get_active_material(0)
			canvas.set_shader_parameter("grain",grain)
			canvas.set_shader_parameter("impact",part.to_local(model.to_global(strike)))
			canvas.set_shader_parameter("waterline",_level)
			_canvas.append(canvas)
		elif part is MeshInstance3D and part.name in [&"Wooden Rowboat", &"Lancha", &"seats", &"floor", &"Hull",
				&"DeckAndRails", &"TimberHull", &"Deckhouse", &"GelliswickRefit", &"SvitzerGelliswick"]:
			part.material_overlay = _soot
			_scorched.append(part)

func _exit_tree() -> void:
	# Unbind our pass before Godot releases the per-instance paint on meshes
	# shared by Esperanza and Aurora, including a disconnect during descent.
	for part in _scorched:
		if is_instance_valid(part) and part.material_overlay == _soot:
			part.material_overlay = null

func advance(t: float) -> void:
	var time: float = t * _hull._sink_profile().x
	var roll := smoothstep(.07,.87,t)
	var pitch := smoothstep(.13,.81,t)
	var pose := _start.interpolate_with(Transform3D.IDENTITY, smoothstep(.0,.38,t))
	pose.basis = Basis(Vector3.RIGHT,_end * .41 * pitch) * Basis(Vector3.BACK,
		-_side * (1.17 * roll + sin(time*5.5)*.045*(1.-t))) * pose.basis
	_hull.visual.transform = pose
	_soot.set_shader_parameter("to_hull",_hull.visual.global_transform.affine_inverse())
	_soot.set_shader_parameter("age",time)
	for sail in _canvas:
		sail.set_shader_parameter("burn",t)
	var hottest := 0.0
	for i in _fires.size():
		var vent: Vector4 = _vents[i]
		var fire := _fires[i]
		fire.position = pose * Vector3(vent.x,vent.y,vent.z)
		var above := fire.global_position.y - _level
		var intensity := smoothstep(-.08,.5,above) * smoothstep(i*.24,i*.24+.68,time+.32)
		if i == 0 and _rig_hit:
			# The cloth burns away. Only its moving, charred edge is still alight.
			intensity *= 1.0 - smoothstep(.035,.12,t)
		var height := vent.w * intensity
		fire.visible = height > .08
		if not fire.visible:
			continue
		fire.set_instance_shader_parameter("envelope",intensity)
		if height > hottest:
			hottest = height
			_glow.position = fire.position + Vector3.UP*height*.25
			_smoke.position = fire.position + Vector3.UP*height*.51
	_glow.light_energy = minf(hottest,1.) * (4.2+.72*sin(time*13.)+.43*sin(time*22.7))
	_smoke.emitting = hottest > .15
	# Crossings, not equality: a late observer sees the remaining wash
	# without repeating any splash that happened before their snapshot.
	if _last >= 0:
		for step in 9:
			var phase := .29 + step*.059
			if _last < phase and t >= phase:
				var x: float = _hull.hull_contact_radius()*_side
				var z: float = _hull.hull_contact_half_length()*_end*(.83-step*.2)
				var contact := to_global(Vector3(x,0,z))
				contact.y = _level
				if step == 5:
					FX.spray(_hull.world,contact,Vector3.DOWN,true)
				else:
					Contact.splash(_hull.world,contact,1.,global_basis.x*_side,Contact.Source.CANNON)
	_last = t
