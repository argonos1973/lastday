extends Node3D
## Client-side only. Use the same contact patches, velocity and rear lock
## on a local car, a bot and an interpolated network vehicle.
const Contact = preload("res://scripts/WaterContact.gd")
const Impact = preload("res://scripts/HelicopterDamageFX.gd")
const Tracks = preload("res://scripts/TyreTracks.gd")
const Coast = preload("res://scripts/CoastLandscape.gd")
const RANGE := 75.
const SAMPLE := .05
enum Surface { SOIL, GRAVEL, SAND, GRASS, MUD, PAVED }
# Rubber squeal / loose material, in Surface order.
const SKID_MIX := [Vector2(.22,1),Vector2(.38,.95),Vector2(.1,.65),Vector2(.15,.72),Vector2(0,.55),Vector2(1,0)]
const DUST := [Color("#dfa96d"),Color("#dbc49d"),Color("#f1daaf"),Color("#c6ad78"),Color("#876645"),Color("#c3c6ca")]
const EARTH := [Color("#936437"),Color("#998262"),Color("#caa474"),Color("#736037"),Color("#563621")]
static var _clod: Mesh
static var _puff: QuadMesh
static var _plume: ParticleProcessMaterial
static var _grit: ParticleProcessMaterial
var dust: Array[GPUParticles3D] = []
var clods: Array[GPUParticles3D] = []
var _last := PackedVector3Array([Vector3.INF,Vector3.INF,Vector3.INF,Vector3.INF])
var _tracks: Tracks
var _squeal: AudioStreamPlayer3D
var _scrub: AudioStreamPlayer3D
var _splash: AudioStreamPlayer3D
var _skid_gain := Vector2.ZERO
var _splash_gain := 0.
var _sample_wait := 0.
var _spray_wait := 0.
var _active := false

static func _prepare() -> void:
	if _clod != null:
		return
	var source: Node = load(GameConst.RIVERBANK_DIR+"shore_flatstone_a.glb").instantiate()
	var stone := source.find_children("*","MeshInstance3D",true,false).front() as MeshInstance3D
	_clod = stone.mesh.duplicate()
	source.free()
	var clay := StandardMaterial3D.new()
	clay.vertex_color_use_as_albedo = true
	clay.roughness = 1.
	_clod.surface_set_material(0,clay)
	_grit = ParticleProcessMaterial.new()
	_grit.gravity = Vector3.DOWN*12.5
	_grit.spread = 26
	_grit.particle_flag_align_y = true
	_grit.particle_flag_rotate_y = true
	_grit.angle_min = -180
	_grit.angle_max = 180
	_grit.angular_velocity_min = -620
	_grit.angular_velocity_max = 620
	_grit.scale_min = .075
	_grit.lifetime_randomness = .22
	_grit.color_initial_ramp = GradientTexture1D.new()
	_grit.color_initial_ramp.gradient = Gradient.new()
	_grit.color_initial_ramp.gradient.set_color(0,Color(.4,.38,.32))
	# A billboard centred on a tyre cuts a straight line through the road.
	# Soften just this contact, without changing the shared explosion material.
	_puff = Impact._quad(false).duplicate()
	var cloud := _puff.material.duplicate() as StandardMaterial3D
	cloud.proximity_fade_enabled = true
	cloud.proximity_fade_distance = .47
	_puff.material = cloud
	_plume = ParticleProcessMaterial.new()
	_plume.spread = 36
	_plume.gravity = Vector3(.08,.17,0)
	_plume.damping_min = .45
	_plume.damping_max = 1.15
	_plume.angle_min = -180
	_plume.angle_max = 180
	_plume.angular_velocity_min = -68
	_plume.angular_velocity_max = 68
	_plume.scale_curve = CurveTexture.new()
	var growth := Curve.new()
	growth.max_value = 2.
	growth.add_point(Vector2(0,.27))
	growth.add_point(Vector2(.32,1.1))
	growth.add_point(Vector2(1,2.))
	_plume.scale_curve.curve = growth
	_plume.color_ramp = GradientTexture1D.new()
	var fade := Gradient.new()
	fade.offsets = PackedFloat32Array([0,.08,.38,1])
	fade.colors = PackedColorArray([Color(1,1,1,0),Color.WHITE,Color(1,1,1,.61),Color(1,1,1,0)])
	_plume.color_ramp.gradient = fade

func _stream(at: Vector3, cloud: bool) -> GPUParticles3D:
	var p := GPUParticles3D.new()
	p.name = ("Dust" if cloud else "Earth")+str(get_child_count()/2)
	p.position = at
	p.emitting = false
	p.local_coords = false
	p.amount = 36 if cloud else 32
	p.fixed_fps = 0
	p.lifetime = 1.34 if cloud else .81
	p.visibility_aabb = AABB(Vector3(-13,-3,-40),Vector3(26,10,80))
	p.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	p.draw_pass_1 = _puff if cloud else _clod
	add_child(p)
	p.process_material = (_plume if cloud else _grit).duplicate()
	return p

func setup(car) -> void:
	_prepare()
	name = "TyreEffects"
	car.add_child(self)
	for wheel: Vector3 in car._contacts:
		var at: Vector3 = wheel*car.UNIT+Vector3(signf(wheel.x)*.11,.075,0)
		dust.append(_stream(at,true))
		clods.append(_stream(at,false))
	var rear: Vector3 = (car._contacts[2]+car._contacts[3])*(.5*car.UNIT)
	_squeal = _loop("tyre_squeal",rear)
	_scrub = _loop("tyre_scrub",rear)
	_splash = _loop("tyre_splash",Vector3.ZERO)
	_splash.unit_size = 3.
	_splash.max_db = -4.

func _loop(cue: String, at: Vector3) -> AudioStreamPlayer3D:
	var voice := AudioStreamPlayer3D.new()
	voice.name = cue
	voice.position = at
	voice.bus = AudioSystem.exterior_bus()
	voice.stream = load("res://assets/audio/"+cue+".wav")
	voice.unit_size = 6.
	voice.max_distance = RANGE
	voice.max_db = -6.
	add_child(voice)
	return voice

func _fade(voice: AudioStreamPlayer3D, target: float, delta: float) -> void:
	if not voice.playing and target < .001:
		return
	var gain := voice.volume_linear if voice.playing else 0.
	gain = move_toward(gain,target,delta*(5. if target>gain else 2.6))
	if gain < .001:
		voice.stop()
		return
	voice.volume_linear = gain
	if not voice.playing:
		voice.play()

## The road shader transitions to aggregate before the mesh ends. Farm
## tracks and highland trails are not asphalt even though bots use both.
static func surface(world, p: Vector3) -> Surface:
	if world.NorthPass.Airbase.inside(p.x,p.z) or world.WestTerrain.on_dam(p.x,p.z) \
			or world.CityStreetscape.on_pavement(p) or world.CityExpansion.on_city_road(p,-.45,world._south_road_end()):
		return Surface.PAVED
	if world._is_near_river(p,2.0):
		return Surface.MUD
	var edge: float = world._pavement_edge(p)
	var roads = world.SouthRoutes
	if world.south_terrain != null and p.z > roads.RESERVOIR.z-24:
		if roads.terrace(p.x,p.z,roads.RUNWAY,roads.STRIP) < 0 \
				or roads.terrace(p.x,p.z,roads.FIELD,Vector2(267,118)) < 0:
			return Surface.PAVED
		edge = minf(edge,roads.pavement_gap(Vector2(p.x,p.z)))
	if world.SouthValley.on_road(p,0):
		edge = minf(edge,world.SouthValley.ring_gap(Vector2(p.x,p.z)))
	if edge < -.48:
		return Surface.PAVED
	if world._weather_visual.rain > .35:
		return Surface.MUD
	if edge < .75 or (world.west_terrain != null and world.west_terrain.on_road(p,0)):
		return Surface.GRAVEL
	if p.x > 468 and Coast.mainland_sand_weight(p) > .45:
		return Surface.SAND
	if roads.terrace(p.x,p.z,roads.GRASS_RUNWAY,roads.GRASS_STRIP) < 0 or world.SouthValley.farm_clearing(p):
		return Surface.GRASS
	return Surface.SOIL

func stop() -> void:
	if not _active:
		return
	for i in 4:
		dust[i].emitting = false
		clods[i].emitting = false
	_last.fill(Vector3.INF)
	_squeal.stop()
	_scrub.stop()
	_splash.stop()
	_skid_gain = Vector2.ZERO
	_splash_gain = 0.
	_sample_wait = 0.
	_spray_wait = 0.
	_active = false

func roll(car, delta: float) -> void:
	_active = true
	_sample_wait -= delta
	_spray_wait -= delta
	if _sample_wait <= 0:
		_sample_wait = maxf(0.,_sample_wait+SAMPLE)
		_sample(car)
	_fade(_squeal,_skid_gain.x,delta)
	_fade(_scrub,_skid_gain.y,delta)
	_fade(_splash,_splash_gain,delta)

func _sample(car) -> void:
	var speed: float = car.velocity.length()
	# Compare velocity with the heading from the same snapshot. The smoothed
	# body trails it in a corner, even when all four tyres still have grip.
	var axle: Vector3 = car.global_basis.x if car._authority else car._target.basis.x
	var side_speed: float = car.velocity.dot(axle)
	var forward := -signf(car.velocity.dot(car.global_basis.z))
	var drift := smoothstep(.65,5.,absf(side_speed))
	var braking := .52*smoothstep(4.,11.,speed) if car.gearbox.braking(car._controls.x,car._controls.w>0) else 0.
	var pace := clampf(speed*.081,.0,1.)
	_skid_gain = Vector2.ZERO
	var wet_center := Vector3.ZERO
	var immersion := 0.
	var spray: bool = car._wading and _spray_wait <= .0001
	if spray:
		_spray_wait = Contact.TYRE_INTERVAL
	for i in 4:
		var wheel: Vector3 = car._contacts[i]
		var p: Vector3 = car.to_global(wheel*car.UNIT+Vector3.UP*car._articulation*car.DIAGONAL[i])
		var water: float = car._water_level(p) if car._wading else -INF
		var side := signf(wheel.x)
		if water > p.y:
			dust[i].emitting = false
			clods[i].emitting = false
			_last[i] = Vector3.INF
			var depth := water-p.y
			p.y = water
			var weight := clampf(depth/.32,0.,1.)
			wet_center += car.to_local(p)*weight
			immersion += weight
			if spray:
				var jet: Vector3 = car.global_basis.x*side*(2.5+speed*.29)-car.velocity*.55
				var strength := clampf(speed*.138+.24*depth,.16,.85)
				Contact.splash(car.world,p,strength,jet,Contact.Source.TYRE,car)
			continue
		var ground := surface(car.world,p)
		# A straight brake lock can leave marks without a sideways skid.
		if drift>0 and not car._wading:
			_skid_gain += SKID_MIX[ground]
		var slip := maxf(drift,braking)
		if i >= 2 and car.handbrake:
			slip = maxf(slip,smoothstep(1.,6.,speed))
		var throw := Vector3(side*(.82+slip*.58)-side_speed*.22,1.7,forward*(.78+.33*pace))
		_throw(i,ground,pace,slip,throw)
		# Front and rear follow the same cut until the rear axle breaks free.
		if (i < 2 and slip < .25) or (ground==Surface.PAVED and slip < .12):
			_last[i] = Vector3.INF
			continue
		var gap := p.distance_to(_last[i])
		if gap >= .35:
			if gap < 2.1:
				if _tracks == null:
					_tracks = Tracks.for_world(car.world)
				_tracks.stamp(_last[i],p,car.global_basis.y,car._wheel_radius*.58,slip,ground==Surface.PAVED)
			_last[i] = p
	# Follow the wet axle with one continuous voice, not four overlapping
	# impacts every time the particle emitters are refreshed.
	_splash_gain = 0.
	if immersion > 0.:
		var rush := minf(speed/car.WADING_SPEED,1.4)
		_splash.position = wet_center/immersion
		_splash.pitch_scale = .76+.26*rush
		_splash_gain = (.1+.42*rush)*sqrt(immersion*.25)
	if _skid_gain != Vector2.ZERO:
		_skid_gain *= .1*drift*smoothstep(3.5,9.,speed)
		var pitch := (.86+.16*pace+.07*drift)*sqrt(.55/car._wheel_radius)
		_squeal.pitch_scale = pitch
		_scrub.pitch_scale = pitch

func _throw(i: int, ground: Surface, pace: float, slip: float, throw: Vector3) -> void:
	var paved := ground==Surface.PAVED
	var mud := ground==Surface.MUD
	var force := clampf(.1+pace*.56+slip*.64,0.,1.)
	var cloud := dust[i]
	var stones := clods[i]
	cloud.emitting = not mud and (not paved or slip > .12)
	stones.emitting = not paved
	if cloud.emitting:
		var mist := cloud.process_material as ParticleProcessMaterial
		mist.direction = Vector3(throw.x,.41,throw.z).normalized()
		mist.initial_velocity_min = .52+force*.72
		mist.initial_velocity_max = 1.+force*1.95
		mist.scale_min = .48+force*.39
		mist.scale_max = .89+force*.81
		mist.color = Color(DUST[ground],(.22+.25*force)*(.55 if paved else 1.))
		cloud.amount_ratio = force*(.78 if paved else .5 if ground==Surface.GRASS else 1.)
	if stones.emitting:
		var grit := stones.process_material as ParticleProcessMaterial
		grit.direction = throw.normalized()
		grit.initial_velocity_min = 1.85+force*2.1
		grit.initial_velocity_max = 3.1+force*4.8
		grit.scale_max = (.20+force*.18)*(1.28 if mud else .8 if ground==Surface.GRAVEL else 1.)
		grit.color = EARTH[ground]
		stones.amount_ratio = minf(1.,.23+force)
