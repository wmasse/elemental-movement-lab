extends Node
## Tests in-game updates (scripts/update/updater.gd) against a stand-in release server inside this process: loopback
## only, port 47831 (--update-port=N for another). No window, no internet, nothing installed. Under a minute.
##   <godot console exe> --headless --audio-driver Dummy --path . -- --run=res://tools/update_check.gd
## Ends with "UPDATE CHECK: all N passed" or a list of failures (exit code 1).
## With --live it does something else: as if it were 0.3.0 it asks the real GitHub, downloads the newest setup (80 MB or
## more), checks it, deletes it. Shows that certificates, redirects and checksums work for real. Installs nothing.
## Installing and putting the old version back is tested by tools/update_swap_check.ps1 (no Godot needed).

const Updater = preload("res://scripts/update/updater.gd")
const Boot = preload("res://scripts/ui/home/boot.gd")
const APP := "user://update_test_app"

var main
var port := 47831
var up
var server := TCPServer.new()
var clients: Array = []           # [peer, request text, answer bytes, bytes sent]
var releases: Array = []
var payload := PackedByteArray()
var mode := "ok"                  # how the file is served: ok, cut, hang, slow, elsewhere, gone
var list_code := 200
var list_hits := 0
var file_hits := 0
var passed := 0
var failures: Array = []


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--update-port="):
			port = int(a.substr(14))
	process_mode = Node.PROCESS_MODE_ALWAYS
	run.call_deferred()


func base() -> String:
	return "http://127.0.0.1:%d" % port


func ok(what: String, good: bool, detail = "") -> void:
	if good:
		passed += 1
	else:
		failures.append(what)
	print("PASS  " if good else "FAIL  ", what, "" if good else "   <- %s" % [detail])


# ------------------------------------------------------------------ the server

func _process(_delta: float) -> void:
	while server.is_connection_available():
		clients.append([server.take_connection(), "", PackedByteArray(), 0])
	for c in clients.duplicate():
		var peer: StreamPeerTCP = c[0]
		peer.poll()
		if peer.get_status() != StreamPeerTCP.STATUS_CONNECTED:
			clients.erase(c)
			continue
		if c[2].is_empty():
			if peer.get_available_bytes() > 0:
				c[1] += peer.get_utf8_string(peer.get_available_bytes())
			if c[1].contains("\r\n\r\n"):
				c[2] = answer(c[1].get_slice(" ", 1), c[1])
			continue
		var left: int = c[2].size() - c[3]
		if left > 0:
			var step := mini(left, 20000 if mode == "slow" else 400000)
			var sent: Array = peer.put_partial_data(c[2].slice(c[3], c[3] + step))
			c[3] += sent[1]
		elif mode != "hang" or not c[1].contains("/download/"):
			peer.disconnect_from_host()
			clients.erase(c)


func http(code: int, body: PackedByteArray, extra := "", claim := -1) -> PackedByteArray:
	var head := "HTTP/1.1 %d X\r\nContent-Length: %d\r\nConnection: close\r\n%s\r\n" % [code, body.size() if claim < 0 else claim, extra]
	var out := head.to_utf8_buffer()
	out.append_array(body)
	return out


func answer(path: String, request: String) -> PackedByteArray:
	if path.begins_with("/releases"):
		list_hits += 1
		if list_hits == 1:
			ok("the request names no player or PC", request.contains("User-Agent: ElementalMovementLab-Updater\r\n"), request)
		return http(list_code, JSON.stringify(releases).to_utf8_buffer())
	file_hits += 1
	match mode:
		"cut", "hang":
			return http(200, payload.slice(0, payload.size() / 2), "", payload.size())
		"elsewhere":
			return http(302, PackedByteArray(), "Location: http://127.0.0.1:%d/evil.exe\r\n" % (port + 1))
		"gone":
			return http(404, "no".to_utf8_buffer())
	return http(200, payload)


func sha(b: PackedByteArray) -> String:
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	h.update(b)
	return h.finish().hex_encode()


func release(v: String, more := {}) -> Dictionary:
	var file := "ElementalMovementLab-%s-windows-x64.zip" % v
	var asset := {"name": file, "state": "uploaded", "size": payload.size(), "digest": "sha256:" + sha(payload),
		"browser_download_url": base() + "/download/v%s/%s" % [v, file]}
	asset.merge(more.get("asset", {}), true)
	return {"tag_name": "v" + v, "draft": more.get("draft", false), "prerelease": true, "assets": [asset],
		"body": "## What's new\n\n- Thing of %s\n\n## Install\n\nnot this" % v}


# ------------------------------------------------------------------ the checks

func settle(seconds := 15.0) -> void:
	var until := Time.get_ticks_msec() + int(seconds * 1000.0)
	await get_tree().process_frame
	while up.state in Updater.BUSY and Time.get_ticks_msec() < until:
		await get_tree().process_frame


func fresh(list: Array, how := "ok") -> void:
	releases = list
	mode = how
	list_code = 200
	up.forget()


## Look, then download the newest of `list`, served as `how`.
func attempt(list: Array, how := "ok") -> void:
	fresh(list, how)
	up.check(true)
	await settle()
	up.start_update()
	await settle()


func file_there() -> bool:
	return not up.found.is_empty() and FileAccess.file_exists(up.dir.path_join(up.found["file"]))


func rules() -> void:
	ok("0.10.0 is newer than 0.9.9", Updater.newer("0.10.0", "0.9.9"))
	ok("the same is not newer", not Updater.newer("v0.5.0", "0.5.0"))
	ok("nonsense is never newer", not Updater.newer("9.9", "0.5.0") and not Updater.newer("9.9.9-x", "0.5.0") and not Updater.newer("1.0.0", "dev"))
	ok("GitHub's file host is allowed", Updater.redirect_allowed("https://release-assets.githubusercontent.com/x/1?sig=a%2Fb&z=1"))
	for bad in ["http://release-assets.githubusercontent.com/x", "https://evil.example/x", "https://objects.githubusercontent.com.evil.example/x",
			"https://objects.githubusercontent.com@evil.example/x", "https://objects.githubusercontent.com:444/x", "https://evil.example\\@objects.githubusercontent.com/x",
			"https://evil.example?objects.githubusercontent.com/x", "file:///c:/x", ""]:
		ok("refused: " + bad, not Updater.redirect_allowed(bad))
	var notes := Updater.note_lines("**Hello**\n\n## What's new\n\n- One `thing`\n### Fixes\n* Two\n\n## Install\n- no")
	ok("release text as plain lines", notes == ["•  One thing", "Fixes", "•  Two"], notes)
	ok("old release text without the heading", Updater.note_lines("**Easy**\r\n- a") == ["Easy", "•  a"])
	ok("the shipped notes can be read", not Updater.own_notes("0.5.0").is_empty())


func run() -> void:
	payload.resize(3000000)
	for i in range(0, payload.size(), 997):
		payload[i] = i % 251
	rules()
	up = Updater.of(get_tree())
	if "--live" in OS.get_cmdline_user_args():
		await live()
		return
	ok("a development copy does not update", not up.enabled())
	up.check(true)
	ok("and does not look", up.state == "idle")
	ok("another test server than this PC is refused", not up.use_test_server("http://127.0.0.1.evil.example", "0.5.0", "zip"))
	DirAccess.remove_absolute("user://update_test.cfg")
	ok("test server accepted", up.use_test_server(base(), "0.5.0", "zip"))
	var err := server.listen(port, "127.0.0.1")
	ok("server listens on port %d" % port, err == OK, err)
	if err != OK:
		finish()
		return
	await get_tree().process_frame

	fresh([release("0.5.0"), release("0.4.0")])
	up.check()
	await settle()
	ok("same and older releases: no update", up.state == "current", [up.state, up.error])
	var hits := list_hits
	fresh([release("0.6.0")])
	up.check()
	await settle()
	ok("no second look within 30 minutes", up.state == "idle" and list_hits == hits, up.state)
	Boot.in_game = true
	up.check(true)
	ok("no look during a match", up.state == "idle")
	Boot.in_game = false

	fresh([release("0.9.0", {"draft": true}), release("0.5.1"), release("0.10.0"), release("0.6.0"), release("0.4.0")])
	up.check(true)
	await settle()
	ok("the newest is found, drafts are not", up.state == "available" and up.found.get("version") == "0.10.0", [up.state, up.found.get("version"), up.error])
	ok("with the notes of every version since", up.found.get("notes", []).map(func(n): return n["version"]) == ["0.10.0", "0.6.0", "0.5.1"])
	up.found = {}
	up._recall()
	ok("remembered for the next start", up.found.get("version") == "0.10.0" and up.found["size"] == payload.size())
	up.start_update()
	await settle()
	ok("downloaded, the size and checksum are right", up.state == "ready" and file_there()
		and FileAccess.get_sha256(up.dir.path_join(up.found["file"])) == sha(payload), [up.state, up.error])

	await attempt([release("0.6.0", {"asset": {"digest": "sha256:" + "0".repeat(64)}})])
	ok("wrong checksum: thrown away", up.state == "error" and up.error.contains("checksum") and not file_there(), [up.state, up.error, file_there()])
	hits = file_hits
	await attempt([release("0.6.0", {"asset": {"digest": null}})])
	ok("no checksum: nothing downloaded", up.state == "error" and file_hits == hits, up.error)
	await attempt([release("0.6.0", {"asset": {"browser_download_url": "http://127.0.0.1:%d/other/v0.6.0/x.zip" % port}})])
	ok("wrong address: nothing downloaded", up.state == "error" and file_hits == hits, up.error)
	await attempt([release("0.6.0")], "elsewhere")
	ok("redirect to another host: refused", up.state == "error" and up.error.contains("not GitHub") and not file_there(), [up.state, up.error, file_there()])
	await attempt([release("0.6.0")], "cut")
	ok("cut-off download: thrown away", up.state == "error" and up.error.contains("cut off") and not file_there(), [up.state, up.error, file_there()])
	await attempt([release("0.6.0", {"asset": {"size": payload.size() - 10}})])
	ok("longer than GitHub says: thrown away", up.state == "error" and not file_there(), [up.state, up.error, file_there()])
	await attempt([release("0.6.0")], "gone")
	ok("file not there: said", up.state == "error" and up.error.contains("not on GitHub"), up.error)
	up.stall_after = 1.5
	await attempt([release("0.6.0")], "hang")
	ok("a download that stops is given up", up.state == "error" and up.error.contains("stopped") and not file_there(), [up.state, up.error, file_there()])
	up.stall_after = 30.0

	fresh([release("0.6.0")], "slow")
	up.check(true)
	await settle()
	up.start_update()
	var until := Time.get_ticks_msec() + 8000
	while up.got == 0 and Time.get_ticks_msec() < until:
		await get_tree().process_frame
	ok("progress moves", up.state == "downloading" and up.got > 0, [up.state, up.got])
	up.cancel()
	ok("cancel: back to the offer, file gone", up.state == "available" and not file_there(), up.state)

	fresh([])
	list_code = 403
	up.check(true)
	await settle()
	ok("GitHub's limit is explained", up.state == "error" and up.error.contains("hour"), up.error)

	await refused_by_helper()
	offer_after_join()

	up._write(up.dir.path_join("result.json"), '{"ok":true,"version":"0.5.0","text":""}'.to_utf8_buffer())
	up._read_result()
	ok("the message after a restart is read and answered", up.result.get("ok") == true and FileAccess.file_exists(up.dir.path_join("seen"))
		and not FileAccess.file_exists(up.dir.path_join("result.json")))
	up.read_it()

	server.stop()
	DirAccess.remove_absolute("user://update_test.cfg")
	up.forget()
	up.check()
	await settle(20.0)
	ok("offline at start: silent", up.state == "idle" and up.error == "", [up.state, up.error])
	up.check(true)
	await settle(20.0)
	ok("offline when asked: explained", up.state == "error" and up.error.contains("internet"), up.error)
	finish()


## A join that failed over the version shows the menu with UPDATE, unless the host is the one with the old game.
func offer_after_join() -> void:
	var menu = main.net.ui
	main.dev = false      # (automated runs are left alone)
	main.net.notice.emit("Could not join: the host has a newer version of the game. Everyone needs the same version.")
	main.net.wrong_version.emit(true)
	ok("a failed join offers the update", menu.open and menu.update_btn.visible and menu.status.text.begins_with("Could not join"), menu.status.text)
	main.net.wrong_version.emit(false)
	ok("not when the host has the older game", menu.open and not menu.update_btn.visible)
	main.dev = true
	menu.close_menu()


## The real helper, with a download that is right but is no zip: it must refuse while the game is still open.
func refused_by_helper() -> void:
	DirAccess.make_dir_recursive_absolute(APP)
	up._write(APP.path_join(Updater.EXE), "old".to_utf8_buffer())
	up.use_test_server(base(), "0.5.0", "zip", true, ProjectSettings.globalize_path(APP))
	fresh([release("0.6.0")])
	up.check(true)
	await settle()
	up.start_update()
	await settle(40.0)
	ok("the helper answers, the game stays open", up.state == "error" and up.error.contains("zip could not"), [up.state, up.error])
	ok("the old game is untouched", FileAccess.get_file_as_string(APP.path_join(Updater.EXE)) == "old")
	var hits := file_hits
	up.start_update()
	await settle(40.0)
	ok("trying again does not download again", file_hits == hits and up.state == "error", [file_hits - hits, up.state])
	up.use_test_server(base(), "0.5.0", "zip")


func live() -> void:
	up.use_test_server(base(), "0.3.0", "setup")
	up._test = ""
	up.check(true)
	await settle(30.0)
	ok("GitHub lists a newer version", up.state == "available", [up.state, up.error])
	print("found ", up.found)
	var t := Time.get_ticks_msec()
	up.start_update()
	await settle(300.0)
	ok("downloaded and checked", up.state == "ready" and file_there(), [up.state, up.error])
	print("%d MB in %.1f s" % [up.got / 1000000, (Time.get_ticks_msec() - t) / 1000.0])
	finish()


func finish() -> void:
	server.stop()
	for folder in ["user://update_test", APP]:
		up._empty(folder)
		DirAccess.remove_absolute(folder)
	DirAccess.remove_absolute("user://update_test.cfg")
	print("UPDATE CHECK: all %d passed" % passed if failures.is_empty() else "UPDATE CHECK: %d FAILED: %s" % [failures.size(), ", ".join(failures)])
	get_tree().quit(0 if failures.is_empty() else 1)
