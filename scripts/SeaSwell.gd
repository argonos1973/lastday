extends RefCounted
## Broad crests resolved by the 8 m coastal grid. Shader and hull share the
## wave vectors (radians/metre), frequencies (radians/second) and amplitudes.
const WAVE_A := Vector4(.166, .07, 1.03, .38)
const WAVE_B := Vector4(.064, -.18, .83, .17)

static func seconds() -> float:
	return Time.get_ticks_msec() * .001

static func configure(mat: ShaderMaterial) -> void:
	mat.set_shader_parameter("sea_wave_a", WAVE_A)
	mat.set_shader_parameter("sea_wave_b", WAVE_B)
	mat.set_shader_parameter("sea_seconds", seconds())

static func pose(pos: Vector3, yaw_basis: Basis, t: float, strength: float) -> Transform3D:
	var a := pos.x * WAVE_A.x + pos.z * WAVE_A.y + t * WAVE_A.z
	var b := pos.x * WAVE_B.x + pos.z * WAVE_B.y + t * WAVE_B.z
	var da := cos(a) * WAVE_A.w * strength
	var db := cos(b) * WAVE_B.w * strength
	var up := Vector3(-WAVE_A.x * da - WAVE_B.x * db, 1, -WAVE_A.y * da - WAVE_B.y * db)
	var local_up := yaw_basis.inverse() * up.normalized()
	return Transform3D(Basis(Quaternion(Vector3.UP, local_up)),
		Vector3.UP * (sin(a) * WAVE_A.w + sin(b) * WAVE_B.w) * strength)
