extends Node
## Surf ambience for the open sea: one loop whose volume follows the local
## player's distance to the irregular waterline (and goes quiet inland).
const Coast = preload("res://scripts/EastCoast.gd")
const SHORE_VOLUME_DB := -20.0

var _player: AudioStreamPlayer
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

func _process(delta: float) -> void:
	_timer -= delta
	if _timer > 0.0:
		return
	_timer = 0.3
	var world = get_parent()
	if world != null and world.get("_loading_overlay") != null:
		if _player.playing:
			_player.stop()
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
		return
	var vol := lerpf(SHORE_VOLUME_DB, -80.0, clampf((dist - 14.0) / 70.0, 0.0, 1.0))
	_player.volume_db = vol
	if vol > -79.0 and not _player.playing:
		_player.play()
	elif vol <= -79.0 and _player.playing:
		_player.stop()
