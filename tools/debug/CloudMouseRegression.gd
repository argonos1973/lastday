extends SceneTree
## Run graphically, both with and without -- --cloud-mode.
## No world generation, network connection, model loading or save writes.

class World extends Node3D:
	var hud = null
	var _drink_hold_actor = null

class Actor extends "res://scripts/PlayerController.gd":
	func _ready(): pass
	func _process(_delta): pass
	func _physics_process(_delta): pass
	func _notification(_what): pass

var errors := 0

func check(ok: bool, label: String) -> void:
	if not ok:
		errors += 1
		push_error(label)

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var world := World.new()
	root.add_child(world)
	current_scene = world
	var actor := Actor.new()
	world.add_child(actor)
	actor.set_process_input(false)
	actor.camera = Camera3D.new()
	actor.add_child(actor.camera)
	var cloud := preload("res://scripts/GraphicsSettings.gd").cloud_mode()
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Requires a graphical display with mouse capture")
	var motion := InputEventMouseMotion.new()
	motion.relative = Vector2(40, 10)
	actor._input(motion)
	var before_escape := actor.rotation.y
	check(absf(before_escape) > 0.01, "Captured movement turns the real player")
	var escape := InputEventKey.new()
	escape.keycode = KEY_ESCAPE
	escape.pressed = true
	actor._input(escape)
	escape.echo = true
	actor._input(escape)
	if cloud:
		check(Input.mouse_mode == Input.MOUSE_MODE_CAPTURED, "Browser Escape must not leave the cloud game uncaptured")
		actor._input(motion)
		check(absf(actor.rotation.y - before_escape) > 0.01, "Camera still turns after browser Escape and recapture")
	else:
		check(Input.mouse_mode == Input.MOUSE_MODE_VISIBLE, "Desktop Escape behavior stays unchanged")
	# Menus explicitly release the game's cursor; camera input must respect it.
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var menu_yaw := actor.rotation.y
	actor._input(motion)
	check(is_equal_approx(actor.rotation.y, menu_yaw), "Visible menu cursor does not turn the camera")
	Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	actor._input(motion)
	check(absf(actor.rotation.y - menu_yaw) > 0.01, "Closing a menu restores camera movement")
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	world.free()
	print("CLOUD_MOUSE_ERRORS=", errors, " cloud=", cloud)
	quit(1 if errors else 0)
