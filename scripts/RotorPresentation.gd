extends RefCounted
## Local shutter effect on the GLB pivots. Never feed the displayed phase
## back into engine RPM, lift, collision or the network state.
var _pivot: Node3D
var _axis: Vector3
var _speed: float
var _limit: float
var _phase := 0.0
var _sweep := MeshInstance3D.new()
var _paint := StandardMaterial3D.new()

func _init(pivot: Node3D, main: bool, apache: bool, radius: float) -> void:
	_pivot = pivot
	_axis = Vector3.UP if main else Vector3.RIGHT
	_speed = 32.0 if main else 102.0
	# Blade roots in the two Blender rigs. The Apache tail has staggered pairs.
	var azimuths := []
	if main:
		for i in 4:
			azimuths.append((-.046 if apache else .252)+i*PI*.5)
	elif apache:
		azimuths = [.08,1.04,PI+.08,PI+1.04]
	else:
		azimuths = [.635,PI+.635]
	var pitch: float = azimuths[1]-azimuths[0]
	_limit = pitch*.38
	var surface := SurfaceTool.new()
	surface.begin(Mesh.PRIMITIVE_TRIANGLES)
	var radial := Vector3.RIGHT if main else Vector3.UP
	var tip := Color(.87,.53,.055) if main else Color(.85,.29,.18)
	var start := 0
	for azimuth: float in azimuths:
		for i in 13:
			var t := i/12.0
			var dir := radial.rotated(_axis,azimuth-t*pitch*.66)
			var alpha := .32*(1.0-t)*(1.0-t)
			for r: float in [.12,.36,.94,.97,1.0]:
				var col := tip if r>.94 else Color(.06,.068,.072)
				col.a = alpha*smoothstep(.12,.36,r)
				surface.set_color(col)
				var rise := r*.08 if main and not apache else 0.0
				surface.add_vertex(dir*radius*r+_axis*rise)
			if i>0:
				for k in range(start,start+4):
					for index in [k-5,k-4,k,k,k-4,k+1]:
						surface.add_index(index)
			start += 5
	_paint.vertex_color_use_as_albedo = true
	_paint.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	_paint.cull_mode = BaseMaterial3D.CULL_DISABLED
	_paint.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_sweep.name = "Shutter"
	_sweep.mesh = surface.commit()
	_sweep.material_override = _paint
	_sweep.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	_sweep.hide()
	_pivot.add_child(_sweep)

## Index stationary blades before draping netting; resume from this same angle.
func park(angle: float) -> void:
	_phase = angle
	advance(0.0,0.0)

func advance(delta: float, rpm: float) -> void:
	# At 20.37 FPS a full-speed four-blade rotor would advance exactly
	# one blade per frame. Stay below half a pitch, including dropped frames.
	_phase = fposmod(_phase + minf(_speed*rpm*delta,_limit), TAU)
	_pivot.basis = Basis(_axis,_phase)
	var opacity := smoothstep(.18,.82,rpm)
	_sweep.visible = opacity>0
	if _paint.albedo_color.a != opacity:
		_paint.albedo_color = Color(1,1,1,opacity)
