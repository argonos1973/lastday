extends Node3D
## Reused per actor. No per-round nodes, materials or SceneTree timers.
const DURATION := .15
const FLAME := .061
static var _jet: ArrayMesh
var flame: MeshInstance3D
var light: OmniLight3D
var remaining := 0.0
var marker: WeakRef

var owner_body: Node3D = null

## Two axial sheets and the hot centre seen down the bore. All weapons
## use the same three flame crops from the existing fuel atlas.
static func jet_mesh() -> ArrayMesh:
	if _jet != null:
		return _jet
	var st := SurfaceTool.new()
	st.begin(Mesh.PRIMITIVE_TRIANGLES)
	for side in 3:
		var front := side == 2
		var across := Vector3.UP if side == 1 else Vector3.RIGHT
		var along := Vector3.UP if front else Vector3.FORWARD
		for corner: Vector2 in [Vector2.ZERO,Vector2.RIGHT,Vector2.ONE,Vector2.ZERO,Vector2.ONE,Vector2.DOWN]:
			var point := Vector3.FORWARD * .045
			point += across * (corner.x - .5) * (.21 if front else lerpf(.13,.27,corner.y))
			point += along * ((corner.y - .5) * .21 if front else corner.y * (.42 - .08 * side) - .11)
			st.set_uv((corner + Vector2(7 - side,0)) / Vector2(8,6))
			st.add_vertex(point)
	_jet = st.commit()
	var fire := ShaderMaterial.new()
	fire.shader = load("res://shaders/muzzle.gdshader")
	fire.set_shader_parameter("atlas",load("res://assets/textures/fuel_burst.png"))
	_jet.surface_set_material(0,fire)
	return _jet

func _ready() -> void:
	top_level = true
	owner_body = get_parent() as Node3D
	light = OmniLight3D.new()
	light.light_color = Color(1,.72,.3)
	light.light_energy = 0.0
	light.omni_range = 7.0
	light.omni_attenuation = 1.5
	light.shadow_enabled = false
	add_child(light)
	flame = MeshInstance3D.new()
	flame.mesh = jet_mesh()
	flame.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	flame.hide()
	light.add_child(flame)
	# Siempre procesando: en reposo la luz (energía 0, invisible) sigue al
	# portador, así los materiales cercanos ya dibujan la variante "con luz
	# posicional" y el primer fogonazo no compila pipelines en pleno combate.
	set_process(true)

func warm_up() -> void:
	pass

func burst(at: Vector3, direction: Vector3, muzzle: Node3D = null) -> void:
	marker = weakref(muzzle) if is_instance_valid(muzzle) else null
	global_position = muzzle.global_position if is_instance_valid(muzzle) and muzzle.is_inside_tree() else at
	if not direction.is_zero_approx():
		flame.global_basis = Basis.looking_at(direction, Vector3.UP if absf(direction.normalized().y)<.98 else Vector3.RIGHT)
	flame.rotate_object_local(Vector3.BACK, Time.get_ticks_msec() * .027)
	flame.show()
	remaining = DURATION
	light.light_energy = 7.5
	set_process(true)

func _process(delta: float) -> void:
	if not is_inside_tree():
		return
	var muzzle = marker.get_ref() if marker != null else null
	if is_instance_valid(muzzle) and muzzle.is_inside_tree():
		global_position = muzzle.global_position
	elif remaining <= 0.0 and is_instance_valid(owner_body):
		# En reposo acompaña al portador a la altura del pecho.
		global_position = owner_body.global_position + Vector3(0.0, 1.2, 0.0)
	if remaining > 0.0:
		remaining -= delta
		flame.visible = remaining > DURATION - FLAME
		light.light_energy = 7.5 * pow(maxf(0.,remaining / DURATION),3.)
	if remaining <= 0.0:
		light.light_energy = 0.0
		marker = null
