extends Node3D
## Cosmetic cases: three shared mesh batches, bounded physics and landing voices.
signal case_landed(kind: String, point: Vector3, hard_surface: bool)

const CAPACITY := 24
const LIFETIME := 4.0
const HARD_SOUNDS := [
	"res://assets/audio/casing_hard_1.wav",
	"res://assets/audio/casing_hard_2.wav",
	"res://assets/audio/casing_hard_3.wav",
]
const SOFT_SOUND := "res://assets/audio/casing_soft.wav"
var batches: Dictionary = {}
var slots: Dictionary = {}
var cursors: Dictionary = {}
var voices: Array[AudioStreamPlayer3D] = []
var hard_sounds: Array[AudioStream] = []
var soft_sound: AudioStream
var voice_cursor := 0
var rng := RandomNumberGenerator.new()
var ray := PhysicsRayQueryParameters3D.new()
var hidden_transform := Transform3D(Basis().scaled(Vector3.ZERO), Vector3.ZERO)

func _ready() -> void:
	top_level = true
	rng.randomize()
	ray.collision_mask = 1
	ray.collide_with_areas = false
	for path in HARD_SOUNDS:
		hard_sounds.append(load(path))
	soft_sound = load(SOFT_SOUND)
	for kind in ["m4", "rifle", "shotgun"]:
		var mesh := CylinderMesh.new()
		mesh.top_radius = 0.009 if kind == "shotgun" else (0.005 if kind == "rifle" else 0.004)
		mesh.bottom_radius = mesh.top_radius * 1.12
		mesh.height = 0.07 if kind == "shotgun" else (0.051 if kind == "rifle" else 0.045)
		mesh.radial_segments = 10
		mesh.rings = 1
		mesh.cap_top = false
		var material := StandardMaterial3D.new()
		material.albedo_color = Color(0.45, 0.055, 0.025) if kind == "shotgun" else Color(0.65, 0.43, 0.16)
		material.metallic = 0.15 if kind == "shotgun" else 0.75
		material.roughness = 0.42
		mesh.material = material
		var batch := MultiMesh.new()
		batch.transform_format = MultiMesh.TRANSFORM_3D
		batch.mesh = mesh
		batch.instance_count = CAPACITY
		var visual := MultiMeshInstance3D.new()
		visual.name = kind + "Cases"
		visual.multimesh = batch
		visual.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		add_child(visual)
		batches[kind] = batch
		slots[kind] = []
		cursors[kind] = 0
		for index in CAPACITY:
			batch.set_instance_transform(index, hidden_transform)
			slots[kind].append({"active": false})
	for index in 8:
		var voice := AudioStreamPlayer3D.new()
		voice.unit_size = 2.0
		voice.max_distance = 18.0
		voice.max_db = 0.0
		voice.attenuation_model = AudioStreamPlayer3D.ATTENUATION_INVERSE_SQUARE_DISTANCE
		add_child(voice)
		voices.append(voice)
	set_physics_process(false)

func eject(kind: String, point: Vector3, direction: Vector3, carry_velocity: Vector3, excluded: Array[RID], delay := 0.0) -> void:
	if not slots.has(kind):
		return
	var camera := get_viewport().get_camera_3d()
	if camera != null and camera.global_position.distance_squared_to(point) > 45.0 * 45.0:
		return
	var side := direction.cross(Vector3.UP).normalized()
	if side.length_squared() < 0.1:
		side = Vector3.RIGHT
	var index: int = cursors[kind]
	cursors[kind] = (index + 1) % CAPACITY
	batches[kind].set_instance_transform(index, hidden_transform)
	slots[kind][index] = {
		"active": true, "age": -delay, "point": point,
		"velocity": side * rng.randf_range(1.4, 2.2) + Vector3.UP * rng.randf_range(0.8, 1.4) + carry_velocity,
		"basis": Basis(Vector3.FORWARD, rng.randf_range(-PI, PI)),
		"spin": Vector3(rng.randf_range(6, 12), rng.randf_range(-5, 5), rng.randf_range(4, 10)),
		"bounces": 0, "settled": false, "excluded": excluded.duplicate(),
	}
	set_physics_process(true)

func _physics_process(delta: float) -> void:
	var active := false
	var space := get_world_3d().direct_space_state
	for kind: String in slots:
		var batch: MultiMesh = batches[kind]
		for index in CAPACITY:
			var state: Dictionary = slots[kind][index]
			if not state.active:
				continue
			state.age += delta
			if state.age >= LIFETIME:
				state.active = false
				batch.set_instance_transform(index, hidden_transform)
				continue
			active = true
			if state.age < 0.0:
				continue
			if not state.settled:
				var velocity: Vector3 = state.velocity + Vector3.DOWN * 9.81 * delta
				ray.from = state.point
				ray.to = state.point + (state.velocity + velocity) * (0.5 * delta)
				ray.exclude = state.excluded
				var hit := space.intersect_ray(ray)
				if hit.is_empty():
					state.point = ray.to
				else:
					if state.bounces == 0:
						var hard := _hard_surface(hit.collider)
						case_landed.emit(kind, hit.position, hard)
						_play_landing(kind, hit.position, hard)
					state.point = hit.position + hit.normal * 0.008
					velocity = velocity.bounce(hit.normal) * 0.25
					state.bounces += 1
					state.settled = state.bounces >= 2 or velocity.length_squared() < 0.12
					if state.settled:
						var along := velocity.slide(hit.normal).normalized()
						if along.length_squared() < 0.1:
							along = (Vector3.FORWARD if absf(hit.normal.z) < 0.9 else Vector3.RIGHT).slide(hit.normal).normalized()
						state.basis = Basis(along.cross(hit.normal), along, hit.normal)
						var radius := 0.009 if kind == "shotgun" else (0.005 if kind == "rifle" else 0.004)
						state.point = hit.position + hit.normal * radius * 1.12
				state.velocity = velocity
				if not state.settled:
					var spin: Vector3 = state.spin
					state.basis = Basis(spin.normalized(), spin.length() * delta) * state.basis
			var fade := clampf((LIFETIME - float(state.age)) / 0.4, 0.0, 1.0)
			batch.set_instance_transform(index, Transform3D((state.basis as Basis).scaled(Vector3.ONE * fade), state.point))
	set_physics_process(active)

func _hard_surface(collider: Node) -> bool:
	var surface := collider
	for depth in 6:
		if surface == null:
			break
		var label := String(surface.name).to_lower()
		for word in ["floor", "wood", "plank", "pier", "metal", "stone", "rock", "concrete", "house", "city", "solid_", "stair", "road"]:
			if word in label:
				return true
		surface = surface.get_parent()
	return false

func _play_landing(kind: String, point: Vector3, hard: bool) -> void:
	var world := get_tree().current_scene
	if world != null and world.has_method("get_river_depth_at") and world.has_method("get_river_surface_y_at") \
			and world.get_river_depth_at(point) > 0.05 and point.y < world.get_river_surface_y_at(point):
		return
	var voice := voices[voice_cursor]
	voice_cursor = (voice_cursor + 1) % voices.size()
	voice.stop()
	voice.global_position = point
	voice.stream = hard_sounds[rng.randi_range(0, hard_sounds.size() - 1)] if hard else soft_sound
	voice.volume_db = -8.0 if hard else -15.0
	voice.pitch_scale = rng.randf_range(0.9, 1.12) * (0.88 if kind != "m4" else 1.0)
	voice.play()
