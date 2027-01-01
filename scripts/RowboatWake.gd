extends MeshInstance3D
# World-space wave ribbons: samples stay on the water while the hull turns.
const Swell = preload("res://scripts/SeaSwell.gd")
const LIFETIME := 8.0
const SAMPLE_INTERVAL := 0.08
var samples: Array[Dictionary] = []
var clock := 0.0
var sample_timer := 0.0
var distance_along := 0.0
var last_sample := Vector3.ZERO
var last_strength := 0.0
var track := 0
var surface_height: Callable
# Set by the beam at the waterline, not the maximum width at the deck.
var wake_scale := 1.0
# A powered hull sheds two propeller streams inside the quarter waves.
var screw_spacing := 0.0
var transom_radius := 0.0
var float_track := 0.0

func _ready() -> void:
	top_level = true
	global_transform = Transform3D.IDENTITY
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	layers = 1 << 17
	var material := ShaderMaterial.new()
	material.shader = preload("res://shaders/rowboat_wake.gdshader")
	material.set_shader_parameter("turbulence", preload("res://shaders/wave_field.png"))
	material.set_shader_parameter("foam_cells", preload("res://shaders/water_foam.tres"))
	material.set_shader_parameter("breadth", smoothstep(3.0, 6.0, wake_scale))
	# Surface foam follows the refracting water pass, independent of mesh centers.
	material.render_priority = 3
	material_override = material
	mesh = ImmediateMesh.new()

func advance(delta: float, stern: Vector3, right: Vector3, strength: float, teleported: bool, astern := false) -> void:
	if delta <= 0.0:
		return
	clock += delta
	sample_timer += delta
	if teleported:
		samples.clear()
		distance_along = 0.0
		last_sample = stern
		track += 1
	# A restart or reversal must not connect two unrelated trails across the hull.
	if strength > 0.06 and last_strength <= 0.06:
		track += 1
	# A floatplane covers more than two metres between samples on its run.
	var gap := 6.0 if float_track>0 else 2.0
	if not samples.is_empty() and samples.back().track == track and (
			astern != samples.back().astern or stern.distance_to(last_sample) > gap):
		track += 1
	last_strength = strength
	while not samples.is_empty() and clock - float(samples[0].born) > LIFETIME:
		samples.pop_front()
	var interval := .14 if screw_spacing > 0.0 else SAMPLE_INTERVAL
	if strength > 0.06 and sample_timer >= interval and not teleported:
		var distance := stern.distance_to(last_sample)
		if samples.is_empty() or distance > 0.07:
			distance_along += minf(distance, gap if float_track>0 else 1.0)
			var flat_right := Vector3(right.x, 0.0, right.z).normalized()
			samples.append({"pos": stern, "right": flat_right, "born": clock, "strength": strength, "distance": distance_along, "track": track, "astern": astern})
			last_sample = stern
		sample_timer = 0.0
	# Close the gap to the moving stern between samples. Keep this edge
	# transient so the density of the stored trail stays frame independent.
	var tip: bool = (strength > 0.06 and sample_timer > 0.0
		and not samples.is_empty() and samples.back().track == track)
	if tip:
		samples.append({"pos": stern, "right": Vector3(right.x, 0, right.z).normalized(),
			"born": clock, "strength": strength, "distance": distance_along + stern.distance_to(last_sample), "track": track, "astern": astern})
	if not samples.is_empty() or mesh.get_surface_count() > 0:
		_rebuild()
	if tip:
		samples.pop_back()

func _rebuild() -> void:
	var surface := mesh as ImmediateMesh
	surface.clear_surfaces()
	if samples.size() < 2:
		return
	for sample in samples:
		var age: float = clock - sample.born
		var p: Vector3 = sample.pos
		# Width starts at the transom. Wave propagation depends on the speed
		# when the sample was shed, not how fast the boat is moving now.
		if float_track>0:
			sample.span = float_track + .38 + age * (.36 + 1.12 * float(sample.strength))
			sample.width = .42 + age * .23
		elif screw_spacing > 0.0:
			var radius := 1.0 if sample.astern else transom_radius
			sample.span = radius + age * (.22 + 1.68 * float(sample.strength))
			sample.width = (1.18 if sample.astern else 2.65) + age * .49
		else:
			sample.span = .54 * wake_scale + age * (.34 + .82 * float(sample.strength))
			sample.width = .38 * wake_scale + age * .17
		sample.lift = Vector2.ZERO
		if surface_height.is_valid() and Swell.BOUNDS.has_point(Vector2(p.x, p.z)):
			# Fit both arms independently. Extrapolating the slope of the
			# centre metre left the outer crests suspended over the troughs.
			var reach: float = sample.span if screw_spacing > 0.0 else sample.span + sample.width
			var cross_beam: Vector3 = sample.right * reach
			var y: float = surface_height.call(p)
			p.y = y + .02
			sample.pos = p
			sample.lift = Vector2(surface_height.call(p + cross_beam) - y,
				surface_height.call(p - cross_beam) - y) / reach
	# Two widening pairs of crests plus broken turbulence down the middle.
	# Each continuous strip shares its vertices; never bridge separate tracks.
	for band in [-2.0, -1.0, 0.0, 1.0, 2.0]:
		if (screw_spacing>0 or float_track>0) and band == 0.0:
			continue
		var begun := false
		for index in samples.size():
			var sample := samples[index]
			var last: bool = index + 1 == samples.size() or sample.track != samples[index + 1].track
			if not begun and last:
				continue
			if not begun:
				surface.surface_begin(Mesh.PRIMITIVE_TRIANGLE_STRIP)
				begun = true
			_append_vertex(surface, sample, band, -1.0)
			_append_vertex(surface, sample, band, 1.0)
			if last:
				surface.surface_end()
				begun = false

func _append_vertex(surface: ImmediateMesh, sample: Dictionary, band: float, edge: float) -> void:
	var age: float = clock - float(sample.born)
	var fade := smoothstep(0.0, .055, age) * (1.0 - smoothstep(.75, LIFETIME, age))
	var width: float = sample.width
	var expansion: float = sample.span
	var crest := band != 0.0
	if float_track>0:
		# Parallel churn behind the two steps, diverging waves outboard.
		crest = absf(band)==2.0
		if not crest:
			expansion = float_track
			width = .54 + age*.38
			fade *= 1.0-smoothstep(.45,4.0,age)
	elif screw_spacing > 0.0:
		crest = absf(band) == 2.0
		if crest:
			fade *= .65 * smoothstep(0.0, .61, age)
		else:
			# At the stem in reverse only a weak, narrow disturbance survives.
			expansion = .33 if sample.astern else .5 * screw_spacing
			width = (.58 if sample.astern else 2.2) + age * .94
			fade *= (.28 if sample.astern else .94) * (1.0 - smoothstep(.6, 6.8, age))
		# Dissolve the two ends of a slow start instead of stamping four
		# blunt edges onto the water as soon as a second sample arrives.
		fade *= smoothstep(.06, .34, float(sample.strength))
	elif absf(band) == 2.0:
		expansion *= 1.40
		fade *= .46
	if band == 0.0:
		width = .87 * wake_scale + age * .36
		fade *= .90 * (1.0 - smoothstep(1.0, 6.5, age))
	var x := signf(band) * expansion + edge * width
	var vertex: Vector3 = sample.pos + sample.right * x
	vertex.y += absf(x) * (sample.lift.x if x >= 0 else sample.lift.y)
	surface.surface_set_normal(Vector3.UP)
	surface.surface_set_color(Color(1 if crest else 0, age / LIFETIME, float(sample.strength), fade * sqrt(float(sample.strength))))
	surface.surface_set_uv(Vector2((edge + 1.0) * 0.5, float(sample.distance)))
	surface.surface_add_vertex(vertex)
