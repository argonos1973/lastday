extends Node
## Surf ambience for the open sea: one loop whose volume follows the local
## player's distance to the irregular waterline (and goes quiet inland).
const Coast = preload("res://scripts/EastCoast.gd")
const Wind = preload("res://scripts/SeaWind.gd")
const SHORE_VOLUME_DB := -20.0

var _player: AudioStreamPlayer
var _offshore: AudioStreamPlayer
var _timer := 0.0

func _ready() -> void:
	_player = AudioStreamPlayer.new()
	_player.name = "SeaLoop"
	var stream := load("res://ruido_de_mar.mp3")
	if stream is AudioStreamMP3:
		stream.loop = true
	_player.stream = stream
	_player.volume_db = -80.0
	add_child(_player)
	_offshore = AudioStreamPlayer.new()
	_offshore.name = "OffshoreLoop"
	var offshore := load("res://assets/audio/sailing/open_sea_loop.wav") as AudioStreamWAV
	offshore = offshore.duplicate()
	offshore.loop_mode = AudioStreamWAV.LOOP_FORWARD
	offshore.loop_end = int(offshore.get_length() * offshore.mix_rate)
	_offshore.stream = offshore
	_offshore.volume_db = -80.0
	add_child(_offshore)

func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.3
	var world = get_parent()
	if world != null and world.get("_loading_overlay") != null:
		if _player.playing:
			_player.stop()
		_offshore.stop()
		return
	var player = world.get("player") if world != null else null
	var dist := INF
	if is_instance_valid(player):
		var p: Vector3 = player.global_position
		var zc := clampf(p.z, Coast.BOUNDS.position.y, Coast.BOUNDS.end.y)
		var dx := absf(p.x - Coast.shore_x(zc))
		var dz := absf(p.z - zc)
		dist = sqrt(dx*dx + dz*dz)
	if dist == INF:
		if _player.playing:
			_player.stop()
		_offshore.stop()
		return
	var vol := lerpf(SHORE_VOLUME_DB, -80.0, clampf((dist - 14.0) / 70.0, 0.0, 1.0))
	_player.volume_db = vol
	if vol > -79.0 and not _player.playing:
		_player.play()
	elif vol <= -79.0 and _player.playing:
		_player.stop()
	var p: Vector3 = player.global_position
	var at_sea := Coast.BOUNDS.has_point(Vector2(p.x, p.z)) and Coast.EastCoastDepth.depth(p) > .05
	var target := -80.0
	if at_sea:
		var strength := Wind.sea_state(world, Wind.seconds())
		target = lerpf(-32.0, -22.0, strength) - (1.0 - smoothstep(8.0, 45.0, dist)) * 12.0
	_offshore.volume_db = lerpf(_offshore.volume_db, target, .32)
	if _offshore.volume_db > -55 and not _offshore.playing:
		_offshore.play()
	elif _offshore.volume_db < -60 and _offshore.playing:
		_offshore.stop()
