extends "res://tools/skin_check.gd"
## Two copies play together and each films the other: proves that a skin's body, effects and built
## pieces look right on somebody else's screen. Start both (same --tag, --out, --port):
##   godot --path <project> -- --run=res://tools/skin_mp_check.gd --map=sunwash --nopickups --noupnp
##         --port=N --out=<folder> --tag=x --role=a --el=ice  --skin=3        (the host)
##   the same with                                 --role=b --el=fire --skin=3        (joins)
## Each acts once while the other takes pictures: <tag>_<who acts>_<ability>_<n>.png, seen from the
## OTHER copy. --simple switches "Other players' skin effects" to Simple first.
## --late: nothing of that; a builds everything its skin dresses BEFORE b joins, then both take the same
## picture of it (<tag>_late_a.png, <tag>_late_b.png) and print which skins the pieces carry.
## The copies wait for each other through small files in --out: use a fresh --tag for every run.

const Worn = preload("res://scripts/skins/worn.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const DO := {"ice": ["path", "dash", "wall", "sheet", "ult"], "fire": ["jet", "hover", "blast", "burn", "ult"],
	"earth": ["pillar", "ramp", "slam", "ult"], "air": ["jump", "gust", "glide", "updraft", "ult"],
	"water": ["swing", "zip", "geyser", "puddle", "ult"]}

var role := "a"
var tag := "t"


func flag(n: String) -> void:
	FileAccess.open("%s/%s_flag_%s" % [out, tag, n], FileAccess.WRITE).store_string("1")


func await_flag(n: String, limit := 60.0) -> void:
	var t := 0.0
	while not FileAccess.file_exists("%s/%s_flag_%s" % [out, tag, n]):
		await wait(0.02)
		t += 0.02
		if t > limit:
			print("TIMEOUT waiting for ", n)
			return


func them():
	for id in main.net.peers:
		return main.net.peers[id]["body"]
	return null


func run() -> void:
	el = arg("el", "ice")
	skin = int(arg("skin", "0"))
	out = arg("out")
	tag = arg("tag", "t")
	role = arg("role", "a")
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1280, 720)
	for i in 10:
		await get_tree().process_frame
	player().set_element(el)
	player().infinite_energy = true
	if "--simple" in OS.get_cmdline_user_args():
		Settings.put("skin_fx", "simple")
	main.net.my_name = role
	if role == "a":
		main.net.host(int(arg("port")))
		if "--late" in OS.get_cmdline_user_args():
			await _build_all()
		flag("hosting")
	else:
		await await_flag("hosting")
		await wait(0.5)
		main.net.join("127.0.0.1:" + arg("port"))
	for i in 600:
		if them() != null and main.net.peers.values()[0]["known"]:
			break
		await get_tree().process_frame
	await wait(1.5)
	flag("ready_" + role)
	await await_flag("ready_" + ("b" if role == "a" else "a"))
	var o = them()
	print("SEES ", role, ": element ", o.el_name, " skin ", o.get_meta("skin", 0), " parts ", o.get_meta("skin_parts", 0),
		" wears '", o.character.get_meta("skin_wears", ""), "' effects '", Worn.tag(Worn.of(o)), "'")
	if "--late" in OS.get_cmdline_user_args():
		await _late()
		finish()
		return
	for who in ["a", "b"]:
		if who == role:
			for s in DO[el]:
				await reset()
				await await_flag("film_%s_%s" % [who, s])
				await _act(s)
				await wait(0.3)
				flag("did_%s_%s" % [who, s])
		else:
			await _film(who, o)
	flag("end_" + role)
	await await_flag("end_" + ("b" if role == "a" else "a"))
	await wait(0.3)
	finish()


func _build_all() -> void:
	await wait(1.0)
	await reset()
	for s in {"ice": ["path", "wall", "sheet"], "earth": ["ramp", "pillar"], "air": ["updraft"], "water": ["puddle"], "fire": []}[el]:
		await _act(s)
		if s == "path":
			teleport(ground(SPOT.x, SPOT.z + 7.0))
			await wait(0.3)
	await wait(0.5)


func _late() -> void:
	_hud(false)
	var codes := {}
	for s in player().structures_root.get_children():
		if s.has_meta("skin_code"):
			var k := "%s skin %d" % [s.get("kind"), s.get_meta("skin_code")]
			codes[k] = codes.get(k, 0) + 1
	print("SEES ", role, " late, pieces: ", codes)
	var at := ground(SPOT.x - 8.0, SPOT.z + 4.0, 0.0)
	teleport(ground(SPOT.x + 10.0, SPOT.z + (14.0 if role == "a" else 17.0)))
	free_camera(at + Vector3(5.0, 7.0, -14.0), at, 60.0)
	await wait(0.5)
	await shot("%s/%s_late_%s.png" % [out, tag, role])
	flag("end_" + role)
	await await_flag("end_" + ("b" if role == "a" else "a"))
	await wait(0.3)


func _act(s: String) -> void:
	match s:
		"path", "jet":
			look(PI * 0.5, 0.1)
			hold(["ability_1", "move_forward"])
			await wait(1.6)
		"swing", "zip":
			look(PI * 0.5, 0.5)
			hold(["ability_1" if s == "swing" else "ability_2"])
			await wait(1.2)
		"hover":
			hold(["jump"])
			await wait(0.3)
			hold(["jump"], false)
			await wait(0.1)
			hold(["jump"])
			await wait(1.2)
		"dash", "burn", "gust":
			hold(["move_forward"])
			await wait(0.4)
			await tap("ability_1" if s == "gust" else "ability_3", 0.05)
			await wait(1.1)
		"ult":
			player().ult.charge = 100.0
			hold(["move_forward"])
			look(PI * 0.5, -0.1)
			await wait(0.3)
			await tap("ultimate", 0.1)
			if el == "ice":
				hold(["ability_1"])
			await wait(3.2)
		"jump":
			await tap("jump", 0.1)
			await wait(0.25)
			await tap("jump", 0.05)
			await wait(1.0)
		"glide":
			hold(["jump"])
			await wait(0.1)
			hold(["ability_2", "move_forward"])
			await wait(1.4)
		_:
			look(PI * 0.5, -0.3)
			var key: String = {"wall": "ability_2", "sheet": "ability_4", "blast": "ability_2", "pillar": "ability_1",
				"ramp": "ability_2", "slam": "ability_3", "updraft": "ability_3", "geyser": "ability_3", "puddle": "ability_3"}[s]
			if s == "slam":
				await tap("jump", 0.3)
			await tap(key, 0.05)
			await wait(1.6)
	hold(["ability_1", "ability_2", "move_forward", "jump"], false)


## Follow them with a camera while they do each thing.
func _film(who: String, o) -> void:
	_hud(false)
	teleport(ground(SPOT.x + 14.0, SPOT.z + 10.0))
	for s in DO[o.el_name]:
		await wait(0.9)
		flag("film_%s_%s" % [who, s])
		var t := 0.0
		var next := 0.25
		var n := 0
		while not FileAccess.file_exists("%s/%s_flag_did_%s_%s" % [out, tag, who, s]) and t < 12.0:
			t += get_process_delta_time()
			var far := 9.0 if s == "ult" else 6.5
			var at: Vector3 = o.global_position
			var aim := Vector3(0, 0.2, 0)
			if s in ["wall", "sheet", "pillar", "ramp", "puddle", "updraft"]:      # what they built is ahead of them
				aim = o.flat_forward() * 3.5 + Vector3(0, 0.6, 0)
				far = 10.0
			free_camera(at + aim + Vector3(-far * 0.45, far * 0.3, far * 0.85), at + aim, 50.0)
			if t >= next and n < 7:
				next += 0.4
				n += 1
				await shot("%s/%s_%s_%s_%d.png" % [out, tag, who, s, n])
			else:
				await get_tree().process_frame
	_hud(true)
	player_camera()
