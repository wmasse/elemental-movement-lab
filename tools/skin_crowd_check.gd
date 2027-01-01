extends "res://tools/skin_check.gd"
## Frame time with 8 players in view, in the normal look and in skins. The seven others are real
## network copies (net.gd _peer, puppet.gd) fed with updates recorded from this player.
##   godot --path <project> -- --run=res://tools/skin_crowd_check.gd --map=sunwash --nopickups --noupnp
##         --port=N --els=ice,fire --skins=0,3 --out=<folder>
## Prints one line per skin for "standing" (bodies only) and "casting" (everybody uses the first ability).

const Puppet = preload("res://scripts/net/puppet.gd")

var ids: Array = []
var packs := {}
var feed := ""
var _times := PackedFloat64Array()
var _last := 0
var _rec := false
var t := 0.0


func _process(_d: float) -> void:
	var now := Time.get_ticks_usec()
	if _rec and _last > 0:
		_times.append((now - _last) / 1000.0)
	_last = now


func _physics_process(d: float) -> void:
	t += d
	if feed == "":
		return
	var els: Array = arg("els", "ice,fire").split(",")
	for i in ids.size():
		var a: Array = packs[els[i % els.size()] + feed].duplicate()
		a[0] = Time.get_ticks_msec()
		var at := ground(SPOT.x - 6.0 - 3.0 * (i % 2), SPOT.z - 7.5 + i * 2.5)
		if feed == "casting":
			at += Vector3(0, 0.0 if els[i % els.size()] != "fire" else 1.5, sin(t * 1.4 + i) * 3.0)
		a[1] = at
		a[6] = (int(a[6]) & ~0xFF00) | (skin << 8)
		main.net.peers[ids[i]]["puppet"].push(a)


func measure(what: String) -> void:
	feed = what
	look(PI * 0.5, -0.1)
	await wait(2.5)
	_times.clear()
	RenderingServer.viewport_set_measure_render_time(get_viewport().get_viewport_rid(), true)
	_rec = true
	var gpu := 0.0
	var n := 0
	for k in 300:
		await get_tree().process_frame
		gpu += RenderingServer.viewport_get_measured_render_time_gpu(get_viewport().get_viewport_rid())
		n += 1
	_rec = false
	var f := Array(_times)
	f.sort()
	var sum := 0.0
	for x in f:
		sum += x
	print("CROWD skin %d %s: frame avg %.2f ms, median %.2f, worst 1%% %.2f, GPU %.2f ms, draws %d, triangles %.2f M, video memory %d MB" % [
		skin, what, sum / f.size(), f[f.size() / 2], f[int(f.size() * 0.99)], gpu / n,
		Performance.get_monitor(Performance.RENDER_TOTAL_DRAW_CALLS_IN_FRAME),
		Performance.get_monitor(Performance.RENDER_TOTAL_PRIMITIVES_IN_FRAME) / 1e6,
		Performance.get_monitor(Performance.RENDER_VIDEO_MEM_USED) / 1048576])
	await shot("%s/crowd_%d_%s.png" % [out, skin, what])


func run() -> void:
	out = arg("out")
	get_window().mode = Window.MODE_WINDOWED
	get_window().size = Vector2i(1600, 900)
	DisplayServer.window_set_vsync_mode(DisplayServer.VSYNC_DISABLED)
	Engine.max_fps = 0
	await wait(3.0)
	player().infinite_energy = true
	var els: Array = arg("els", "ice,fire").split(",")
	for e in els:
		player().set_element(e)
		await reset()
		packs[e + "standing"] = Puppet.pack(player())
		look(PI * 0.5, 0.3)
		hold(["ability_1", "move_forward"])
		await wait(0.9)
		packs[e + "casting"] = Puppet.pack(player())
		await reset()
	player().set_element(els[0])
	main.net.host(int(arg("port")))
	for i in 7:
		var e: Dictionary = main.net._peer(1001 + i)
		e["known"] = true
		e["announced"] = true
		ids.append(1001 + i)
	for s in arg("skins", "0,3").split(","):
		skin = int(s)
		player().set_meta("skin", skin)
		for what in ["standing", "casting"]:
			await reset()
			await measure(what)
	finish()
