extends "res://scripts/dev/capture.gd"
## Pictures of one skin in everything it does, for looking at while building it, and the cards of
## the skins page. Run windowed, with a fixed step so that saving pictures costs no game time:
##
##   godot --path <project> --fixed-fps 60 -- --run=res://tools/skin_check.gd --map=sunwash --nopickups
##         --el=ice --skin=3 --out=<folder> [--only=figure,path,ult] [--cards] [--way=N]
##
##   --skin=N   place in the list: 0 normal, 1-2 dyes, 3-6 legendary, 7 mythic (skin_keeper.gd reads it)
##   --only     sections: figure, move, then the element's own (see ABILITIES), ult
##   --cards    also write the page's pictures into assets/skins/<id>/card_<section>.png
##   --way=N    mythic parts and colourway, packed (worn.gd pack_parts)
## Pictures are <element><skin>_<section>_<n>.png: "p" from the player's own camera, "s" from the side.

const Skins = preload("res://scripts/skins/skins.gd")

const SPOT := Vector3(100, 0, 97)
var el := "ice"
var out := ""
var skin := 0
var only: Array = []
var cards := false


func arg(name: String, def := "") -> String:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--" + name + "="):
			return a.substr(name.length() + 3)
	return def


func run() -> void:
	el = arg("el", "ice")
	skin = int(arg("skin", "0"))
	out = arg("out")
	only = Array(arg("only").split(",", false))
	cards = "--cards" in OS.get_cmdline_user_args()
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1600, 900)
	for i in 10:
		await get_tree().process_frame
	player().set_meta("skin", skin)
	player().set_meta("skin_parts", int(arg("way", "0")))
	player().set_element(el)
	player().infinite_energy = true
	await wait(1.0)
	for s in ["figure", "move"] + SECTIONS[el] + ["ult"]:
		if only.is_empty() or s in only:
			await reset()
			aim_ahead = {"ramp": 7.0, "updraft": 9.0, "pillar": 2.5}.get(s, 0.0)
			await call("_" + s)
			aim_ahead = 0.0
	finish()


const SECTIONS := {
	"ice": ["path", "dash", "wall", "sheet"],
	"fire": ["jet", "hover", "blast", "burn"],
	"earth": ["pillar", "ramp", "slam"],
	"air": ["jump", "gust", "glide", "updraft"],
	"water": ["swing", "zip", "geyser", "puddle"],
}


func ground(x: float, z: float, up := 1.0) -> Vector3:
	var q := PhysicsRayQueryParameters3D.create(Vector3(x, 200, z), Vector3(x, -50, z), 1)
	var hit: Dictionary = player().get_world_3d().direct_space_state.intersect_ray(q)
	return (hit.position if not hit.is_empty() else Vector3(x, 0, z)) + Vector3.UP * up


func hold(actions: Array, on := true) -> void:
	for a in actions:
		if on:
			Input.action_press(a)
		else:
			Input.action_release(a)


func reset() -> void:
	hold(["ability_1", "ability_2", "ability_3", "ability_4", "move_forward", "move_right", "jump", "slide", "ultimate"], false)
	if player().ult != null and player().ult.is_active():
		player().ult.end_ult(false)
	for c in player().structures_root.get_children():
		c.queue_free()
	teleport(ground(SPOT.x, SPOT.z))
	look(PI * 0.5, -0.12)
	player_camera()
	await wait(0.5)


func snap(section: String, n: String) -> void:
	await shot("%s/%s%d_%s_%s.png" % [out, el, skin, section, n])


## Save the middle of the picture as a card of the skins page.
func card(section: String) -> void:
	if not cards:
		return
	await RenderingServer.frame_post_draw
	var img := get_viewport().get_texture().get_image()
	var h := img.get_height()
	var w := mini(img.get_width(), int(h * 1.5))
	img = img.get_region(Rect2i((img.get_width() - w) / 2, 0, w, h))
	img.resize(480, 320, Image.INTERPOLATE_LANCZOS)
	var id: String = Skins.list(el)[skin]["id"]
	img.save_png(ProjectSettings.globalize_path("res://assets/skins/%s/card_%s.png" % [id, section]))
	print("CARD ", section)


var aim_ahead := 0.0      # m in front of the player that around() looks at (for things they built)


## Camera round the player: metres to her right, up, in front; looks at `aim` m above her feet.
func around(right: float, up: float, ahead: float, aim := 1.0, fov := 45.0) -> void:
	var f: Vector3 = player().flat_forward()
	var at: Vector3 = player().feet()
	at += f * aim_ahead
	free_camera(at + f.cross(Vector3.UP) * right + Vector3.UP * up + f * ahead, at + Vector3.UP * aim, fov)


func _hud(on: bool) -> void:
	for n in main.get_children():
		if n is CanvasLayer:
			n.visible = on


func _head() -> Vector3:
	for s in player().find_children("*", "Skeleton3D", true, false):
		var b: int = s.find_bone("head")
		if b >= 0:
			return s.global_transform * s.get_bone_global_pose(b).origin + Vector3.UP * 0.1
	return player().feet() + Vector3.UP * 1.6


func _figure() -> void:
	teleport(ground(80, 97))          # in the sun
	await tap("move_forward", 0.25)   # (turns the body to face ahead)
	await wait(1.0)
	await snap("figure", "p")
	_hud(false)
	for v in [["front", 0.6, 1.4, 3.9], ["left", -2.5, 1.3, 2.0], ["right", 2.5, 1.3, 2.0], ["back", -0.8, 1.6, -3.9]]:
		around(v[1], v[2], v[3], 1.05, 40.0)
		await snap("figure", v[0])
	var h: Vector3 = _head()
	var fw: Vector3 = player().flat_forward()
	free_camera(h + fw * 1.25 + fw.cross(Vector3.UP) * 0.35 + Vector3.UP * 0.05, h, 34.0)
	await snap("figure", "face")
	_hud(true)


func _move() -> void:
	hold(["move_forward"])
	await wait(0.9)
	await snap("move", "run")
	around(3.0, 1.2, 1.5)
	await snap("move", "run_side")
	player_camera()
	hold(["jump"])
	await wait(0.25)
	await snap("move", "jump")
	hold(["jump", "move_forward"], false)


## A picture from the player's camera and one from the side, at the same moment.
func both(section: String, n: int, right := 7.0, up := 2.2, ahead := 1.5, aim := 1.0, as_card := false) -> void:
	player_camera()
	await snap(section, "p%d" % n)
	_hud(false)
	around(right, up, ahead, aim, 55.0)
	await snap(section, "s%d" % n)
	if as_card:
		await card(section)
	_hud(true)
	player_camera()


# ------------------------------------------------------------------ ice

func _path() -> void:
	hold(["ability_1", "move_forward"])
	await wait(1.2)
	await both("path", 1, 5.5, 2.4, 4.5, 0.8, true)
	look(PI * 0.5 + 0.5, 0.12)
	await wait(0.8)
	await both("path", 2, 9.0, 4.0, 1.5)
	look(PI * 0.5 + 1.1, -0.25)
	await wait(0.8)
	await both("path", 3)
	hold(["ability_1", "move_forward"], false)


func _dash() -> void:
	hold(["move_forward"])
	await wait(0.7)
	await tap("ability_3", 0.05)
	await wait(0.03)
	await both("dash", 1, 5.0, 1.8, 2.0)
	await wait(0.12)
	await both("dash", 2, 5.0, 1.8, 2.0, 1.0, true)
	await wait(0.15)
	await both("dash", 3, 5.0, 1.8, 2.0)
	hold(["move_forward"], false)


func _wall() -> void:
	look(PI * 0.5, -0.05)
	await tap("ability_2", 0.05)
	await wait(0.12)
	await snap("wall", "p0")
	await wait(0.6)
	await both("wall", 1, 8.0, 2.4, -2.0, 1.8, true)
	look(PI * 0.5 + 0.6, 0.0)
	await wait(0.2)
	await snap("wall", "p2")


func _sheet() -> void:
	look(PI * 0.5, -0.35)
	await tap("ability_4", 0.05)
	await wait(0.2)
	await snap("sheet", "p0")
	await wait(1.0)
	await both("sheet", 1, 8.0, 6.0, 2.0, 0.0, true)


# ------------------------------------------------------------------ fire

func _jet() -> void:
	look(PI * 0.5, 0.35)
	hold(["ability_1", "move_forward"])
	await wait(0.7)
	await both("jet", 1, 5.0, 1.2, 2.0, 1.0, true)
	look(PI * 0.5, 0.0)
	await wait(0.6)
	await both("jet", 2)
	hold(["ability_1", "move_forward"], false)


func _hover() -> void:
	hold(["jump"])
	await wait(0.3)
	hold(["jump"], false)
	await wait(0.1)
	hold(["jump"])
	await wait(0.7)
	await both("hover", 1, 4.0, 1.0, 2.5, 0.8, true)
	hold(["jump"], false)


func _blast() -> void:
	look(PI * 0.5, -0.45)
	await tap("ability_2", 0.05)
	for i in 4:
		await wait(0.07)
		await both("blast", i + 1, 6.0, 2.2, 1.0, 1.0, i == 1)


func _burn() -> void:
	look(PI * 0.5, 0.15)
	hold(["move_forward"])
	await tap("ability_3", 0.05)
	await wait(0.15)
	await both("burn", 1, 6.0, 1.5, 3.0)
	await wait(0.3)
	await both("burn", 2, 6.0, 1.5, 3.0, 1.0, true)
	hold(["move_forward"], false)


# ------------------------------------------------------------------ earth

func _pillar() -> void:
	look(PI * 0.5, -0.15)
	await tap("ability_1", 0.05)
	await wait(0.15)
	await snap("pillar", "p0")
	await wait(0.8)
	await both("pillar", 1, 8.0, 3.0, 0.0, 1.8, true)


func _ramp() -> void:
	look(PI * 0.5, -0.1)
	await tap("ability_2", 0.05)
	await wait(0.9)
	await both("ramp", 1, 11.0, 4.0, 0.0, 1.5, true)


func _slam() -> void:
	teleport(ground(SPOT.x, SPOT.z, 14.0))
	look(PI * 0.5, -0.4)
	await wait(0.1)
	await tap("ability_3", 0.05)
	await wait(0.12)
	await both("slam", 1)
	for i in 120:
		if player().is_on_floor():
			break
		await get_tree().physics_frame
	await wait(0.1)
	await both("slam", 2, 9.0, 4.0, 2.0, 1.0, true)


# ------------------------------------------------------------------ air

func _jump() -> void:
	await tap("jump", 0.1)
	await wait(0.25)
	await tap("jump", 0.05)
	await wait(0.1)
	await both("jump", 1, 5.0, 1.0, 1.0, 0.5, true)


func _gust() -> void:
	await tap("jump", 0.1)
	await wait(0.2)
	await tap("ability_1", 0.05)
	await wait(0.1)
	await both("gust", 1, 7.0, 1.5, 2.0, 1.0, true)
	await wait(0.2)
	await both("gust", 2)


func _glide() -> void:
	teleport(ground(SPOT.x, SPOT.z, 25.0))
	hold(["ability_2", "move_forward"])
	await wait(1.2)
	await both("glide", 1, 5.0, 1.0, 2.0, 1.0, true)
	hold(["ability_2", "move_forward"], false)


func _updraft() -> void:
	look(PI * 0.5, -0.2)
	await tap("ability_3", 0.05)
	await wait(1.3)
	await both("updraft", 1, 16.0, 6.0, -6.0, 5.0, true)


# ------------------------------------------------------------------ water

func _swing() -> void:
	teleport(ground(SPOT.x, SPOT.z, 12.0))
	look(PI * 0.5, 0.5)
	hold(["ability_1"])
	await wait(0.5)
	await both("swing", 1, 6.0, 1.0, 2.0, 1.5, true)
	hold(["ability_1"], false)


func _zip() -> void:
	look(PI * 0.5, 0.2)
	hold(["ability_2"])
	await wait(0.35)
	await both("zip", 1, 6.0, 1.0, 2.0, 1.5, true)
	hold(["ability_2"], false)


func _geyser() -> void:
	look(PI * 0.5, -0.5)
	await tap("ability_3", 0.05)
	await wait(0.2)
	await both("geyser", 1, 7.0, 2.0, 1.0, 1.0, true)


func _puddle() -> void:
	look(PI * 0.5, -0.5)
	await tap("ability_3", 0.05)          # a geyser leaves one behind
	await wait(2.4)
	await both("puddle", 1, 7.0, 4.0, 1.0, 0.0, true)


# ------------------------------------------------------------------ every ultimate

func _ult() -> void:
	look(PI * 0.5, -0.12 if el != "fire" else -1.0)
	player().ult.charge = 100.0
	hold(["move_forward"])
	await wait(0.4)
	await tap("ultimate", 0.1)
	if el == "ice":
		hold(["ability_1"])
	await both("ult", 1, 7.0, 2.5, 3.0)
	for i in range(2, 9):
		await wait(0.42)
		await both("ult", i, 7.0 if el != "fire" else 9.0, 2.5, 4.0, 1.0, i == (4 if el != "fire" else 3))
	hold(["move_forward", "ability_1"], false)
	await wait(0.3)
