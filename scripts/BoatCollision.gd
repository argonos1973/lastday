extends RefCounted
## 2D hull contact geometry for the kinematic boats. Hulls are represented
## as waterline capsules: a centre segment plus a radius. This matches the
## long, narrow footprint much better than a circle without paying for full
## rigid-body dynamics.

const BUOY_RADIUS := .58
const FLOAT_TRACK := 1.34 # Half the distance between the two keels.

static func closest_points_between_segments(p1: Vector2, q1: Vector2, p2: Vector2, q2: Vector2) -> Array:
	var d1 := q1 - p1
	var d2 := q2 - p2
	var r := p1 - p2
	var a := d1.dot(d1)
	var e := d2.dot(d2)
	var f := d2.dot(r)
	const EPS := 0.00000001
	var s := 0.0
	var t := 0.0
	if a <= EPS and e <= EPS:
		return [p1, p2]
	if a <= EPS:
		s = 0.0
		t = clampf(f / e, 0.0, 1.0)
	else:
		var c := d1.dot(r)
		if e <= EPS:
			t = 0.0
			s = clampf(-c / a, 0.0, 1.0)
		else:
			var b := d1.dot(d2)
			var denom := a * e - b * b
			if absf(denom) > EPS:
				s = clampf((b * f - c * e) / denom, 0.0, 1.0)
			else:
				s = 0.0
			t = (b * s + f) / e
			if t < 0.0:
				t = 0.0
				s = clampf(-c / a, 0.0, 1.0)
			elif t > 1.0:
				t = 1.0
				s = clampf((b - c) / a, 0.0, 1.0)
	return [p1 + d1 * s, p2 + d2 * t]

static func _capsule_segment(pos: Vector3, yaw: float, half_length: float, radius: float) -> Array:
	var centre := Vector2(pos.x, pos.z)
	var fwd := Vector2(sin(yaw), cos(yaw))
	var reach := maxf(0.0, half_length - radius)
	return [centre - fwd * reach, centre + fwd * reach, fwd, centre]

static func _fallback_normal(a: Vector2, b: Vector2, fwd: Vector2) -> Vector2:
	var delta := a - b
	if delta.length_squared() > 0.000001:
		return delta.normalized()
	return Vector2(fwd.y, -fwd.x)

static func capsule_contact(a_pos: Vector3, a_yaw: float, a_half_length: float, a_radius: float,
		b_pos: Vector3, b_yaw: float, b_half_length: float, b_radius: float) -> Dictionary:
	var a := _capsule_segment(a_pos, a_yaw, a_half_length, a_radius)
	var b := _capsule_segment(b_pos, b_yaw, b_half_length, b_radius)
	var points := closest_points_between_segments(a[0], a[1], b[0], b[1])
	var delta: Vector2 = points[0] - points[1]
	var distance := delta.length()
	var penetration := a_radius + b_radius - distance
	if penetration <= 0.0:
		return {}
	var normal2 := delta / distance if distance > 0.0001 else _fallback_normal(a[3], b[3], a[2])
	var midpoint: Vector2 = (points[0] + points[1]) * .5
	return {"penetration": penetration, "normal": Vector3(normal2.x, 0.0, normal2.y),
		"contact": Vector3(midpoint.x, a_pos.y, midpoint.y)}

static func capsule_circle_contact(pos: Vector3, yaw: float, half_length: float, radius: float,
		circle: Vector2, circle_radius: float) -> Dictionary:
	var capsule := _capsule_segment(pos, yaw, half_length, radius)
	var axis: Vector2 = capsule[1] - capsule[0]
	var denom := axis.length_squared()
	var u := 0.0 if denom <= 0.00000001 else clampf((circle - capsule[0]).dot(axis) / denom, 0.0, 1.0)
	var closest: Vector2 = capsule[0] + axis * u
	var delta := closest - circle
	var distance := delta.length()
	var penetration := radius + circle_radius - distance
	if penetration <= 0.0:
		return {}
	var normal2 := delta / distance if distance > 0.0001 else _fallback_normal(capsule[3], circle, capsule[2])
	var midpoint: Vector2 = (closest + circle) * .5
	return {"penetration": penetration, "normal": Vector3(normal2.x, 0.0, normal2.y),
		"contact": Vector3(midpoint.x, pos.y, midpoint.y), "closest": Vector3(closest.x, pos.y, closest.y)}

## A boat or a marker can touch either float, not the full wingspan.
static func float_contact(plane: Transform3D, pos: Vector3, yaw: float, half_length: float, radius: float) -> Dictionary:
	var offset := pos-plane.origin
	if maxf(absf(offset.x),absf(offset.z))>half_length+4.7:
		return {}
	var heading := plane.basis.get_euler().y
	var deepest := {}
	for side: float in [-FLOAT_TRACK,FLOAT_TRACK]:
		var hit := capsule_contact(pos,yaw,half_length,radius,plane*Vector3(side,0,-.73),heading,3.45,.43)
		if not hit.is_empty() and (deepest.is_empty() or hit.penetration>deepest.penetration):
			deepest = hit
	return deepest

static func capsule_surface_distance(pos: Vector3, yaw: float, half_length: float, radius: float, point: Vector3) -> float:
	var capsule := _capsule_segment(pos, yaw, half_length, radius)
	var p := Vector2(point.x, point.z)
	var axis: Vector2 = capsule[1] - capsule[0]
	var denom := axis.length_squared()
	var u := 0.0 if denom <= 0.00000001 else clampf((p - capsule[0]).dot(axis) / denom, 0.0, 1.0)
	var closest: Vector2 = capsule[0] + axis * u
	return p.distance_to(closest) - radius
