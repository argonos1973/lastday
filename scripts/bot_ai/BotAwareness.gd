extends RefCounted

# Short-lived observations belong to this life, never to the saved map.
const SIGHT := 52.0
const CONTACT_MS := 18000
const CALL_MS := 120000

static func present(actor: Node3D) -> bool:
	return is_instance_valid(actor) and actor.is_inside_tree() \
		and not bool(actor.get_meta("proxy_dead", false)) and actor.get("is_dead") != true \
		and not bool(actor.get_meta("disconnected", false)) and not bool(actor.get_meta("reconnecting", false)) \
		and bool(actor.get_meta("client_live", true)) and bool(actor.get_meta("has_real_pos", true))

static func in_view(b: Dictionary, offset: Vector3) -> bool:
	# Close company is easy to notice. Farther away, the bot has to face
	# roughly towards the activity, even when the terrain is completely open.
	var horizontal := Vector2(offset.x, offset.z)
	if horizontal.length_squared() <= 12.0 * 12.0:
		return true
	var yaw := float(b.get("rot", 0.0))
	return Vector2(-sin(yaw), -cos(yaw)).dot(horizontal.normalized()) >= -0.17

static func remember(b: Dictionary, peer: int, pos: Vector3, reported := false) -> void:
	if not pos.is_finite():
		return
	var contacts: Dictionary = b.get("_social_contacts", {})
	var now := Time.get_ticks_msec()
	var previous: Dictionary = contacts.get(peer, {})
	var until := now + (CALL_MS if reported else CONTACT_MS)
	# Seeing a caller updates the fix without shortening an accepted call.
	contacts[peer] = {"pos": pos, "until": maxi(until, int(previous.get("until", 0)))}
	b["_social_contacts"] = contacts

static func last_position(b: Dictionary, peer: int) -> Vector3:
	var note: Dictionary = b.get("_social_contacts", {}).get(peer, {})
	if int(note.get("until", 0)) <= Time.get_ticks_msec():
		return Vector3.INF
	return note["pos"]

# Turn, pause, then look across the other side. The body turns only during
# idle time, so hearing something cannot steer a bot off a path or stair.
static func look_around(b: Dictionary, delta: float, remaining: float, curiosity: float) -> void:
	var actor: Node3D = b["proxy"]
	var tick := int(b.get("_ground_tick", 0))
	var look: Dictionary = b.get("_idle_look", {})
	var yaw := float(b.get("rot", actor.rotation.y))
	if look.is_empty() or int(look.tick) != tick - 1:
		var phase := fposmod(float(b["bot_id"]) * 0.618 + tick * 0.043, 1.0)
		look = {"yaw": yaw, "age": 0.0, "time": maxf(remaining + delta, 0.1),
			"sign": -1.0 if phase < 0.5 else 1.0, "width": deg_to_rad(38.0 + 34.0 * curiosity + 18.0 * phase)}
		b["_idle_look"] = look
	look.tick = tick
	look.age += delta
	var progress := float(look.age) / float(look.time)
	var side := 0.0
	if progress >= 0.10 and progress < 0.43:
		side = 1.0
	elif progress >= 0.43 and progress < 0.84:
		side = -0.8
	var goal := float(look.yaw) + side * float(look.sign) * float(look.width)
	var now := Time.get_ticks_msec()
	var cue: Vector3 = Vector3.INF
	if float(b.get("last_heard_until", 0.0)) > now * 0.001:
		cue = b.get("last_heard_pos", Vector3.INF)
	elif int(b.get("_gaze_until", 0)) > now:
		cue = b.get("_gaze_pos", Vector3.INF)
	if cue.is_finite():
		var offset := cue - actor.global_position
		if offset.x * offset.x + offset.z * offset.z > 0.25:
			goal = atan2(-offset.x, -offset.z)
	var speed := 125.0 if cue.is_finite() else 74.0 + 25.0 * curiosity
	var step := deg_to_rad(speed) * minf(delta, 0.12)
	b["rot"] = yaw + clampf(angle_difference(yaw, goal), -step, step)
	actor.rotation.y = float(b["rot"])
