extends "res://scripts/dev/capture.gd"
## Pictures of one skin in everything it does, for looking at while building it, and the cards of
## the skins page. Run windowed, with a fixed step so that saving pictures costs no game time:
##
##   godot --path <project> --fixed-fps 60 -- --run=res://tools/skin_check.gd --map=sunwash --nopickups
##         --el=ice --skin=3 --out=<folder> [--only=figure,path,ult] [--cards] [--way=N]
##
##   --skin=N   place in the list: 0 normal, 1-2 dyes, 3-6 legendary, 7 mythic (skin_keeper.gd reads it)
##   --only     sections: figure, move, awake (the first second of the ultimate, close), then the element's own (see ABILITIES), ult
##   --cards    also write the page's pictures into assets/skins/<id>/card_<section>.png
##   --clips    instead of all that: film every ability and the ultimate and write the page's moving
##              pictures, assets/skins/<id>/clip_<section>.ogv (needs ffmpeg with libtheora; --only works)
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
	if "--clips" in OS.get_cmdline_user_args():
		await _all_clips()
		finish()
		return
	for s in ["figure", "move", "awake"] + SECTIONS[el] + ["ult"]:
		if (only.is_empty() and s != "awake") or s in only:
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


## The start of the ultimate, close to the face and from the player's own camera.
func _awake() -> void:
	player().ult.charge = 100.0
	hold(["move_forward"])
	await wait(0.3)
	await tap("ultimate", 0.05)
	for i in range(1, 9):
		await wait(0.14)
		player_camera()
		await snap("awake", "p%d" % i)
		_hud(false)
		var h: Vector3 = _head()
		var fw: Vector3 = player().flat_forward() * (-1.0 if i < 6 else 1.0)
		free_camera(h + fw * 2.0 + fw.cross(Vector3.UP) * 0.5 + Vector3.UP * 0.25, h, 40.0)
		await snap("awake", "f%d" % i)
		_hud(true)
	player_camera()
	hold(["move_forward"], false)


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


# ------------------------------------------------------------------ moving pictures

const CLIP := Vector2i(576, 384)      # multiples of 16: what Theora stores without waste
const CLIP_FPS := 30
const CLIP_Q := 4                     # 0..10
const CLIP_JOIN := 0.25               # s: the end melts into the beginning, so that it loops
## section -> seconds filmed, seconds of run-up before it, camera round the player [right, up, ahead,
## what it looks at above the feet, lens], and true when the camera goes with the player; then how far
## in front of the player it is aimed (for things that are built there), and a camera to swing in from
## over the first 1.6 s. "<section>_<skin id>" goes before "<section>_<element>", and that before "<section>".
const CLIPS := {
	"path": [3.0, 0.8, [3.4, 1.7, 2.8, 0.9, 50.0], true], "dash": [1.8, 0.5, [3.3, 1.5, 1.4, 0.95, 50.0], true],
	"wall": [2.2, 0.0, [6.5, 2.6, -2.6, 1.8, 52.0], false, 3.0], "sheet": [2.4, 0.0, [7.0, 5.0, -2.0, 0.0, 50.0], false, 4.0],
	"jet": [2.6, 0.7, [4.2, 1.3, 1.8, 0.9, 50.0], true], "hover": [2.4, 0.3, [3.6, 1.0, 2.4, 0.9, 50.0], true],
	"blast": [1.45, 0.0, [9.0, 2.6, 0.0, 1.9, 54.0], false, -0.6], "burn": [2.0, 0.5, [4.8, 1.6, 2.6, 0.9, 52.0], true],
	"pillar": [2.2, 0.0, [12.0, 4.6, -0.5, 3.7, 58.0], false, 2.5], "ramp": [2.4, 0.0, [13.5, 5.4, -1.0, 0.7, 60.0], false, 6.0],
	"slam": [2.0, 0.0, [7.5, 3.4, 3.0, 1.0, 54.0], true],
	"jump": [1.8, 0.0, [4.6, 1.4, 1.6, 0.9, 52.0], true], "gust": [2.0, 0.3, [5.4, 1.6, 1.8, 1.0, 52.0], true],
	"glide": [2.6, 0.9, [4.2, 1.2, 2.2, 0.9, 50.0], true], "updraft": [2.6, 0.0, [19.0, 6.5, -4.0, 6.2, 60.0], false, 9.0],
	"swing": [2.6, 0.3, [6.0, 1.4, 2.2, 1.4, 54.0], true], "zip": [1.4, 0.1, [5.4, 1.4, 2.0, 1.3, 54.0], true],
	"geyser": [2.2, 0.0, [11.0, 3.4, 2.0, 3.9, 62.0], false], "puddle": [2.4, 2.2, [6.0, 3.4, 1.0, 0.0, 52.0], false],
	"ult": [3.8, 0.35, [4.4, 1.7, 4.6, 0.9, 54.0], true],
	"ult_fire": [4.0, 0.35, [6.4, 2.4, 4.6, 1.0, 56.0], true],
	"ult_water": [3.4, 0.9, [7.0, 2.6, -3.4, 1.6, 64.0], true],
	"hover_shadow_play": [2.4, 0.3, [5.2, 1.3, 3.4, 0.25, 54.0], true], "blast_shadow_play": [1.45, 0.0, [10.5, 2.8, 0.0, 2.3, 56.0], false, 1.0],
	"ult_shadow_play": [4.0, 0.35, [7.4, 2.8, 5.2, 1.6, 62.0], true],
	"jump_thousand_folds": [1.8, 0.0, [5.0, 2.0, 2.4, 0.3, 54.0], true], "glide_thousand_folds": [2.6, 0.9, [0.7, 3.1, -3.3, 0.9, 52.0], true],
	"updraft_thousand_folds": [2.6, 0.0, [17.0, 5.0, -2.0, 4.2, 56.0], false, 9.0],
	"ult_air": [3.8, 0.35, [8.0, 4.8, 5.2, 2.3, 72.0], true],
	"ult_ice": [3.8, 0.35, [1.7, 1.35, 3.3, 1.05, 52.0], true, 0.0, [1.3, 1.9, -2.6]],
	"pillar_earth": [2.2, 0.0, [12.5, 3.6, 1.5, 3.3, 50.0], false, 1.2], "ramp_earth": [2.4, 0.0, [14.0, 4.6, 2.5, 1.2, 50.0], false, 6.5],
	"slam_earth": [2.0, 0.0, [10.5, 4.6, 2.0, 0.6, 56.0], true, -2.0], "ult_earth": [3.8, 0.35, [7.6, 3.4, 6.6, 0.3, 56.0], true],
	"ult_white_hart": [4.6, 1.2, [3.6, 3.0, 7.5, 1.1, 62.0], true], "dash_white_hart": [1.8, 0.5, [5.0, 1.7, 1.0, 1.1, 56.0], true],
}


func _all_clips() -> void:
	get_window().size = CLIP * 2
	await wait(0.2)
	_hud(false)
	var id: String = Skins.list(el)[skin]["id"]
	var total := 0
	for s in SECTIONS[el] + ["ult"]:
		if only.is_empty() or s in only:
			total += await _clip(s, id)
	_hud(true)
	print("CLIPS %s: %d KB in all. Now run --import, so that the project knows the files." % [id, total / 1024])


func _clip(s: String, id: String) -> int:
	var how: Array = CLIPS.get(s + "_" + id, CLIPS.get(s + "_" + el, CLIPS[s]))
	var n := int(how[0] * CLIP_FPS)
	await reset()
	var dir := "%s/clip_%s_%s" % [out, id, s]
	DirAccess.make_dir_recursive_absolute(dir)
	for f in DirAccess.get_files_at(dir):
		DirAccess.remove_absolute(dir + "/" + f)
	var c: Array = how[2]
	var acting := [true]
	var act := func():
		await _clip_act(s, how[0] + how[1])
		acting[0] = false
	act.call()
	var fwd: Vector3 = player().flat_forward()
	var at: Vector3 = player().visual_position() + Vector3.DOWN * 0.9
	var aim := Vector3.UP * float(c[3])
	if how.size() > 4:
		at += fwd * float(how[4])
	var off: Vector3 = fwd.cross(Vector3.UP) * c[0] + Vector3.UP * c[1] + fwd * c[2]
	var started := Engine.get_process_frames()
	var every := 60 / CLIP_FPS
	var got := 0
	var flew := false
	var landed := 0.0                 # the fire ultimate ends in an impact: stay there and step back
	while got < n:
		flew = flew or (s == "ult" and player().ult.is_active())
		if el == "fire" and flew and not player().ult.is_active():
			landed = minf(landed + 0.12, 1.0)
			hold(["move_forward"], false)
		elif how[3]:
			at = player().visual_position() + Vector3.DOWN * 0.9
		var k := Engine.get_process_frames() - started - int(how[1] * 60.0)
		var from := off
		if how.size() > 5:
			# round the right side, not through the player
			var q := smoothstep(0.45, 1.6, k / 60.0)
			var a: Array = how[5]
			from = fwd.cross(Vector3.UP) * (lerpf(a[0], c[0], q) + 1.6 * sin(q * PI)) + Vector3.UP * lerpf(a[1], c[1], q) + fwd * lerpf(a[2], c[2], q)
		free_camera(at + from * (1.0 + 0.9 * landed), at + aim, c[4])
		if k >= 0 and k % every == 0:
			await RenderingServer.frame_post_draw
			var img := get_viewport().get_texture().get_image()
			img.resize(CLIP.x, CLIP.y, Image.INTERPOLATE_LANCZOS)
			img.save_png("%s/%03d.png" % [dir, got])
			got += 1
		await get_tree().process_frame
	while acting[0]:
		await get_tree().process_frame
	player_camera()
	var to := ProjectSettings.globalize_path("res://assets/skins/%s/clip_%s.ogv" % [id, s])
	var length: float = how[0]
	var melt := "[0]split[a][b];[a]trim=start=%.3f,setpts=PTS-STARTPTS[x];[b]trim=end=%.3f,setpts=PTS-STARTPTS[y];[x][y]xfade=duration=%.3f:offset=%.3f,format=yuv420p" \
		% [CLIP_JOIN, CLIP_JOIN, CLIP_JOIN, length - CLIP_JOIN * 2.0]
	var said := []
	var code := OS.execute("ffmpeg", ["-v", "error", "-y", "-framerate", str(CLIP_FPS), "-i", dir + "/%03d.png", "-filter_complex", melt,
		"-c:v", "libtheora", "-q:v", str(CLIP_Q), "-g", "64", "-an", "-map_metadata", "-1", to], said, true)
	if code != 0:
		print("CLIP %s FAILED (is ffmpeg with libtheora installed?) %s" % [s, said])
		return 0
	var size := FileAccess.get_file_as_bytes(to).size()
	print("CLIP %s %.2f s %d KB" % [s, length - CLIP_JOIN, size / 1024])
	return size


## What the player does while a clip is filmed; `length` includes the run-up.
func _clip_act(s: String, length: float) -> void:
	match s:
		"path", "jet":
			look(PI * 0.5, 0.32 if s == "jet" else 0.06)
			hold(["ability_1", "move_forward"])
			var t := 0.0
			while t < length:
				await get_tree().process_frame
				t += get_process_delta_time()
				look(PI * 0.5 + 0.35 * sin(t * 2.4), (0.30 if s == "jet" else 0.06) + 0.10 * sin(t * 1.9))
		"dash", "burn":
			hold(["move_forward"])
			look(PI * 0.5, 0.12 if s == "burn" else -0.1)
			await wait(0.75)
			await tap("ability_3", 0.05)
			await wait(length - 0.9)
		"wall":
			look(PI * 0.5, -0.05)
			await wait(0.25)
			await tap("ability_2", 0.05)
			await wait(length - 0.4)
		"sheet":
			look(PI * 0.5, -0.35)
			await wait(0.25)
			await tap("ability_4", 0.05)
			await wait(length - 0.4)
		"hover":
			hold(["jump"])
			await wait(0.3)
			hold(["jump"], false)
			await wait(0.1)
			hold(["jump"])
			await wait(length - 0.5)
		"blast":
			look(PI * 0.5, -0.45)
			await wait(0.3)
			await tap("ability_2", 0.05)
			await wait(length - 0.5)
		"pillar", "ramp", "geyser", "puddle", "updraft":
			look(PI * 0.5, {"pillar": -0.15, "ramp": -0.1, "geyser": -0.5, "puddle": -0.5, "updraft": -0.2}[s])
			await wait(0.0 if s == "puddle" else 0.25)
			await tap({"pillar": "ability_1", "ramp": "ability_2"}.get(s, "ability_3"), 0.05)
			await wait(length - 0.4)
		"slam":
			teleport(ground(SPOT.x, SPOT.z, 9.0))
			look(PI * 0.5, -0.4)
			await wait(0.15)
			await tap("ability_3", 0.05)
			await wait(length - 0.3)
		"jump":
			await wait(0.2)
			await tap("jump", 0.1)
			await wait(0.3)
			await tap("jump", 0.05)
			await wait(length - 0.7)
		"gust":
			await tap("jump", 0.1)
			await wait(0.35)
			await tap("ability_1", 0.05)
			await wait(length - 0.6)
		"glide":
			teleport(ground(SPOT.x, SPOT.z, 25.0))
			hold(["ability_2", "move_forward"])
			await wait(length)
		"swing", "zip":
			teleport(ground(SPOT.x, SPOT.z, 12.0 if s == "swing" else 1.0))
			look(PI * 0.5, 0.5 if s == "swing" else 0.2)
			hold(["ability_1" if s == "swing" else "ability_2"])
			await wait(length)
		"ult":
			look(PI * 0.5, -0.12 if el != "fire" else 0.1)
			player().ult.charge = 100.0
			hold(["move_forward"])
			await wait(0.45)
			await tap("ultimate", 0.1)
			if el == "ice":
				hold(["ability_1"])
			if el == "water":
				_throw_arms()
			if el == "air" and player().ult.ult != null and player().ult.ult.get("cyclone") != null:
				player().ult.ult.cyclone.own_view = false      # seen from outside, not through the eye
			await wait(1.6)
			if el == "fire":
				look(PI * 0.5, -1.25)          # down, for the landing
			await wait(length - 2.2)
	hold(["ability_1", "ability_2", "move_forward", "jump"], false)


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

## The water ultimate only moves by throwing: one arm after another, straight ahead, until it ends.
func _throw_arms() -> void:
	var u = player().ult.ult
	while u != null and is_instance_valid(player()) and player().ult.ult == u and player().ult.is_active():
		if u.bot_hint().ready and u.bot_hint().holding == 0:
			for pitch in [0.14, 0.05, -0.05, -0.12]:
				look(PI * 0.5, pitch)
				var hit: Dictionary = player().aim_ray(u.reach)
				if not hit.is_empty() and hit.position.distance_to(player().global_position) > 18.0:
					break
			hold(["ability_1"])
			await get_tree().physics_frame
			await get_tree().physics_frame
			hold(["ability_1"], false)
		await get_tree().physics_frame


func _ult() -> void:
	look(PI * 0.5, -0.12 if el != "fire" else -1.0)
	player().ult.charge = 100.0
	hold(["move_forward"])
	await wait(0.4)
	await tap("ultimate", 0.1)
	if el == "ice":
		hold(["ability_1"])
	if el == "water":
		_throw_arms()
	await both("ult", 1, 7.0, 2.5, 3.0)
	for i in range(2, 9):
		await wait(0.42)
		await both("ult", i, 7.0 if el != "fire" else 9.0, 2.5, 4.0 if el != "water" else -4.0, 1.0, i == (4 if el != "fire" else 3))
	hold(["move_forward", "ability_1"], false)
	await wait(0.3)
