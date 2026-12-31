extends Node
## Base class for dev scripts that drive the game and take screenshots.
## Make res://tools/<name>.gd with:
##     extends "res://scripts/dev/capture.gd"
##     func run() -> void:
##         await wait(0.5)
##         player().set_element("fire")
##         await tap("ability_1", 0.8)
##         await shot("C:/some/folder/fire.png")
##         finish()
## and launch (WINDOWED, not headless, or nothing is drawn):
##     Godot_console.exe --path <project> --resolution 1280x720 -- --run=res://tools/<name>.gd
## Extra flags after "--": --greybox (old grey test level), --nomode (no game mode).

var main
var _cam: Camera3D


func _ready() -> void:
	run.call_deferred()


func run() -> void:
	finish()


func player():
	return main.player


func wait(t: float) -> void:
	await get_tree().create_timer(t).timeout


func tap(action: String, hold := 0.1) -> void:
	Input.action_press(action)
	await wait(hold)
	Input.action_release(action)


## Aim the player's camera (radians). pitch > 0 looks up.
func look(yaw: float, pitch: float) -> void:
	player().yaw = yaw
	player().pitch = pitch


func teleport(pos: Vector3) -> void:
	player().global_position = pos
	player().velocity = Vector3.ZERO
	player().reset_physics_interpolation()


## Detached beauty camera. Call player_camera() to go back.
func free_camera(pos: Vector3, target: Vector3, fov := 60.0) -> void:
	if _cam == null:
		_cam = Camera3D.new()
		_cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
		_cam.far = 1500.0
		main.add_child(_cam)
	_cam.fov = fov
	_cam.global_position = pos
	_cam.look_at(target, Vector3.UP)
	_cam.make_current()


func player_camera() -> void:
	player().cam.make_current()


func shot(path: String) -> void:
	await RenderingServer.frame_post_draw
	get_viewport().get_texture().get_image().save_png(path)
	print("SHOT ", path)


func finish() -> void:
	print("RUN DONE")
	get_tree().quit()
