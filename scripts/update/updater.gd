extends Node
## In-game updates: looks at this project's GitHub releases, downloads the newer version, checks it, and hands it
## to scripts/update/apply_update.ps1, which installs it once the game has closed and opens the game again.
##
##     var up = Updater.of(get_tree())      one node for the whole session, it outlives scene reloads
##     up.check()                           quiet look at start (home screen): at most one per 30 minutes
##     up.check(true)                       the player asked
##     up.start_update() / up.cancel()
##     up.state, up.found, up.error, up.result, signal changed      what the update page shows (update_page.gd)
##
## Safety: only https with certificate checks; the download address must be exactly the one this project's release
## has on github.com, redirects may only go to GitHub's own file hosts; the size and the SHA-256 that GitHub lists
## must match, and without a SHA-256 nothing is downloaded. The helper checks the SHA-256 again before it installs.
## Nothing about the player is sent. Development copies (version "dev") never look and never update.

signal changed

const Version = preload("res://scripts/update/version.gd")
const Boot = preload("res://scripts/ui/home/boot.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")

const REPO := "wmasse/elemental-movement-lab"
const PAGE := "https://github.com/wmasse/elemental-movement-lab/releases"
const API := "https://api.github.com/repos/wmasse/elemental-movement-lab/releases?per_page=10"     # /latest skips prereleases
const DOWNLOADS := "https://github.com/wmasse/elemental-movement-lab/releases/download/"
const FILE_HOSTS := ["release-assets.githubusercontent.com", "objects.githubusercontent.com",
	"github-releases.githubusercontent.com"]
const AGENT := "User-Agent: ElementalMovementLab-Updater"
const HELPER := "res://scripts/update/apply_update.ps1"
const EXE := "ElementalMovementLab.exe"
const ASSET := {"setup": "ElementalMovementLab-Setup-%s.exe", "zip": "ElementalMovementLab-%s-windows-x64.zip"}
const WAIT_BETWEEN := 1800            # seconds between two looks nobody asked for
const CHECK_TIME := 15.0              # seconds a look may take
const MAX_SIZE := 2000000000          # bytes: anything bigger is not this game
const BUSY := ["checking", "downloading", "preparing", "closing"]
const NO_NET := "GitHub could not be reached. Check your internet connection and try again."

static var _inst: Node

## idle, checking, current (nothing newer), available, downloading, preparing, closing, error
var state := "idle"
var version := Version.VERSION
var kind := ""                        # setup (installed), zip (unpacked), "" = neither: cannot replace itself
var found := {}                       # the newer version: version, file, url, size, digest, notes [{version, lines}]
var error := ""
var failed := "check"                 # what to try again after an error: check or update
var result := {}                      # after an update: {"ok", "version", "text"}, until the page is left
var got := 0                          # bytes downloaded
var stall_after := 30.0               # seconds without a byte before the download is given up
var dir := "user://update"
var memory := "user://update.cfg"
var app_dir := ""

var _http: HTTPRequest
var _last_got := 0
var _last_ms := 0
var _test := ""                       # the test server's address; see use_test_server()
var _install := true


static func of(tree: SceneTree) -> Node:
	if not is_instance_valid(_inst):
		_inst = load("res://scripts/update/updater.gd").new()
		_inst.name = "Updater"
		_inst.process_mode = Node.PROCESS_MODE_ALWAYS
		_inst._begin()
		tree.root.add_child.call_deferred(_inst)      # the scene is still being built when this is called
	return _inst


func _begin() -> void:
	app_dir = OS.get_executable_path().get_base_dir()
	kind = _kind_of(app_dir, OS.get_executable_path().get_file())
	if not enabled():
		return
	_read_result()
	if result.is_empty():
		_tidy()
	_recall()


## Can this copy update itself at all? Development copies cannot.
func enabled() -> bool:
	return not numbers(version).is_empty() and OS.get_name() == "Windows"


static func _kind_of(folder: String, exe: String) -> String:
	if exe.to_lower() != EXE.to_lower():
		return ""
	return "setup" if FileAccess.file_exists(folder.path_join("unins000.exe")) else "zip"


## Tests only (tools/update_check.gd): a server on this PC in place of GitHub, and a made-up version. Does nothing in
## a released game: that has a version number and is not run by the Godot editor's program.
func use_test_server(base: String, as_version: String, as_kind: String, install := false, folder := "") -> bool:
	if Version.VERSION != "dev" or not OS.has_feature("editor") or not base.begins_with("http://127.0.0.1:"):
		return false
	_test = base
	version = as_version
	kind = as_kind
	_install = install
	app_dir = folder
	dir = "user://update_test"
	memory = "user://update_test.cfg"
	forget()
	return true


# ------------------------------------------------------------------ versions

## "0.10.2" or "v0.10.2" -> [0, 10, 2]; anything else -> [].
static func numbers(text: String) -> Array:
	var parts := text.trim_prefix("v").split(".")
	if parts.size() != 3:
		return []
	var out := []
	for p in parts:
		if p == "" or p.length() > 6:
			return []
		for i in p.length():
			if not p[i] in "0123456789":
				return []
		out.append(int(p))
	return out


static func newer(a: String, b: String) -> bool:
	var x := numbers(a)
	var y := numbers(b)
	if x.is_empty() or y.is_empty():
		return false
	for i in 3:
		if x[i] != y[i]:
			return x[i] > y[i]
	return false


## The newest release that is newer than `have` and holds the file this copy needs, with the notes of every
## version in between; {} when there is none.
static func pick(list: Array, have: String, for_kind: String) -> Dictionary:
	var best := {}
	var notes: Array = []
	for r in list:
		if not (r is Dictionary) or str(r.get("draft", false)) != "false":
			continue
		var v := str(r.get("tag_name", "")).trim_prefix("v")
		if not newer(v, have):
			continue
		notes.append({"version": v, "lines": note_lines(str(r.get("body", "")))})
		if not best.is_empty() and not newer(v, best["version"]):
			continue
		var wanted: String = ASSET[for_kind if for_kind != "" else "setup"] % v
		var assets = r.get("assets")
		if not (assets is Array):
			continue
		for a in assets:
			if a is Dictionary and str(a.get("name", "")) == wanted and str(a.get("state", "uploaded")) == "uploaded":
				best = {"version": v, "file": wanted, "url": str(a.get("browser_download_url", "")),
					"size": int(str(a.get("size", 0)).to_float()), "digest": str(a.get("digest", ""))}
	if best.is_empty():
		return {}
	notes = notes.filter(func(n): return not newer(n["version"], best["version"]))
	notes.sort_custom(func(a, b): return newer(a["version"], b["version"]))
	best["notes"] = notes.slice(0, 4)
	return best


## The release text as plain lines: the part under the heading "What's new" when it has one.
static func note_lines(body: String) -> Array:
	var all := body.trim_prefix(String.chr(0xFEFF)).replace("\r", "").split("\n")
	var from := 0
	var to := all.size()
	for i in all.size():
		if all[i].begins_with("## ") and all[i].to_lower().contains("what's new"):
			from = i + 1
			for k in range(from, all.size()):
				if all[k].begins_with("## "):
					to = k
					break
			break
	var out := []
	for i in range(from, to):
		var t: String = all[i].strip_edges().replace("**", "").replace("`", "")
		while t.begins_with("#"):
			t = t.substr(1).strip_edges()
		if t.begins_with("- ") or t.begins_with("* "):
			t = "•  " + t.substr(2)
		if t != "" and out.size() < 40:
			out.append(t.left(300))
	return out


# ------------------------------------------------------------------ addresses

## The host of a plain https address in lower case; "" for anything unusual (another scheme, a user name, a port,
## a backslash ...), which is then refused.
static func host_of(url: String) -> String:
	if not url.begins_with("https://"):
		return ""
	var rest := url.substr(8)
	var end := rest.find("/")
	if end <= 0:
		return ""
	var host := rest.left(end).to_lower()
	for i in host.length():
		if not host[i] in "abcdefghijklmnopqrstuvwxyz0123456789.-":
			return ""
	for i in url.length():
		if url.unicode_at(i) <= 32 or url.unicode_at(i) > 126 or url[i] == "\\":
			return ""
	return host


static func redirect_allowed(url: String) -> bool:
	return host_of(url) in FILE_HOSTS


func _download_url() -> String:
	return (DOWNLOADS if _test == "" else _test + "/download/") + "v%s/%s" % [found["version"], found["file"]]


# ------------------------------------------------------------------ looking

func check(manual := false) -> void:
	if not enabled() or state in BUSY or Boot.in_game:
		return
	if not manual and (not bool(Settings.val("update_check")) or _looked_recently()):
		return
	var before := state
	if manual:
		error = ""
		failed = "check"
	_set_state("checking")
	if not is_inside_tree():
		await tree_entered
	if state != "checking":
		return
	var r: Dictionary = await _fetch(API if _test == "" else _test + "/releases", "", 4000000, CHECK_TIME)
	if state != "checking":
		return
	var list = null
	if r["ok"]:
		list = JSON.parse_string(r["body"].get_string_from_utf8())
	if r["code"] > 0:
		_remember("looked_at", int(Time.get_unix_time_from_system()))      # GitHub answered: that counts as a look
	if not (list is Array):
		if manual:
			_fail(r["why"] if not r["ok"] else "GitHub gave an answer the game does not understand. Try again later.")
		else:
			_set_state("available" if before == "available" else "idle")      # offline: say nothing
		return
	found = pick(list, version, kind)
	_remember("found", JSON.stringify(found))
	_set_state("current" if found.is_empty() else "available")


## Forget what an earlier look said, so that the update page looks again (a host had another version).
func forget() -> void:
	if not state in BUSY:
		found = {}
		error = ""
		_set_state("idle")


func _looked_recently() -> bool:
	var cfg := ConfigFile.new()
	cfg.load(memory)
	var ago: int = int(Time.get_unix_time_from_system()) - int(str(cfg.get_value("check", "looked_at", 0)))
	return ago >= 0 and ago < WAIT_BETWEEN


func _remember(key: String, v) -> void:
	var cfg := ConfigFile.new()
	cfg.load(memory)
	cfg.set_value("check", key, v)
	cfg.save(memory)


## What the last look found, so the badge is there at once. It is only a hint: the address and the SHA-256 rules apply
## to it as well.
func _recall() -> void:
	var cfg := ConfigFile.new()
	if cfg.load(memory) != OK:
		return
	var f = JSON.parse_string(str(cfg.get_value("check", "found", "{}")))
	if not (f is Dictionary) or not newer(str(f.get("version", "")), version) or not (f.get("notes") is Array):
		return
	for key in ["file", "url", "digest"]:
		if not (f.get(key) is String):
			return
	if f["file"] != ASSET[kind if kind != "" else "setup"] % str(f["version"]):
		return      # it was found by the other kind of copy
	f["size"] = int(str(f.get("size", 0)).to_float())
	found = f
	state = "available"


# ------------------------------------------------------------------ downloading

func start_update() -> void:
	if not enabled() or state in BUSY or found.is_empty() or Boot.in_game:
		return
	error = ""
	failed = "update"
	if kind == "":
		_fail("The game file has another name than %s, so it cannot replace itself. Download the new version by hand." % EXE)
		return
	var digest := String(found["digest"]).to_lower()
	if not digest.begins_with("sha256:") or digest.length() != 71 or not digest.substr(7).is_valid_hex_number():
		_fail("GitHub lists no checksum for this download, so the game will not install it. Try again later.")
		return
	if String(found["url"]) != _download_url():
		_fail("The download address is not this game's own release page, so nothing was downloaded.")
		return
	var size: int = found["size"]
	if size <= 0 or size > MAX_SIZE:
		_fail("The size of the download cannot be right, so nothing was downloaded.")
		return
	_tidy(String(found["file"]))
	DirAccess.make_dir_recursive_absolute(dir)
	var file := dir.path_join(found["file"])
	got = 0
	_set_state("preparing")
	# A file that is already there and right is used again (the last try stopped after the download).
	var there := false
	if _size_of(file) == size:
		there = (await _sha256(file)) == digest.substr(7)
	if not there:
		var d := DirAccess.open(dir)
		var free := d.get_space_left() if d != null else 0
		if free > 0 and free < size + 50000000:
			_fail("There is not enough free space: the download needs %d MB." % ceili(size / 1000000.0))
			return
		_last_got = 0
		_last_ms = Time.get_ticks_msec()
		_set_state("downloading")
		var r: Dictionary = await _fetch(_download_url(), file, size, 0.0)
		if state != "downloading":
			return
		if not r["ok"]:
			DirAccess.remove_absolute(file)
			_fail("The download was cut off. Try again." if r["why"] == NO_NET and got > 0 else r["why"])
			return
		got = size
		if _size_of(file) != size:
			DirAccess.remove_absolute(file)
			_fail("The download was cut off. Try again.")
			return
		_set_state("preparing")
		if (await _sha256(file)) != digest.substr(7):
			DirAccess.remove_absolute(file)
			_fail("The download is not the file GitHub lists (its checksum differs), so it was thrown away. Try again.")
			return
	if _install:
		await _hand_over(ProjectSettings.globalize_path(file), digest.substr(7))
	else:
		_set_state("ready")           # tests stop here


## Stops a look or a download. Once the files are being put in place there is no way back to stop.
func cancel() -> void:
	if not state in ["checking", "downloading"]:
		return
	var was := state
	_drop_request()
	if was == "downloading" and not found.is_empty():
		DirAccess.remove_absolute(dir.path_join(found["file"]))
	_set_state("idle" if found.is_empty() else "available")


func _process(_delta: float) -> void:
	if Boot.in_game and state in ["checking", "downloading"]:
		cancel()                      # never during a match
	if state == "downloading" and is_instance_valid(_http):
		got = _http.get_downloaded_bytes()
		if got != _last_got:
			_last_got = got
			_last_ms = Time.get_ticks_msec()
		elif Time.get_ticks_msec() - _last_ms > stall_after * 1000.0:
			cancel()
			_fail("The download stopped. Check your internet connection and try again.")


## One GET, following redirects by hand so that every address is checked. `file` "" = keep the answer in memory.
func _fetch(url: String, file: String, limit: int, seconds: float) -> Dictionary:
	for hop in 5:
		var http := HTTPRequest.new()
		# No use_threads: a connection that goes silent would block the thread, and cancelling waits for it.
		http.max_redirects = 0
		http.timeout = seconds
		http.body_size_limit = limit
		http.set_tls_options(TLSOptions.client())      # checks the certificate and its name
		if file != "":
			http.accept_gzip = false
			http.download_chunk_size = 1 << 20
			http.download_file = file
		add_child(http)
		_http = http
		var err := http.request(url, PackedStringArray([AGENT] if file != "" else [AGENT, "Accept: application/vnd.github+json"]))
		if err != OK:
			_drop_request()
			return {"ok": false, "code": 0, "why": NO_NET}
		var a: Array = await http.request_completed
		_drop_request()
		var code: int = a[1]
		if code in [301, 302, 303, 307, 308]:
			url = ""
			for h in a[2]:
				if String(h).to_lower().begins_with("location:"):
					url = String(h).substr(9).strip_edges()
			# The list of releases has no business anywhere else; a file may come from GitHub's file hosts.
			var fine := redirect_allowed(url) if _test == "" else url.begins_with(_test + "/")
			if file == "" or not fine:
				return {"ok": false, "code": code, "why": "The download was sent to an address that is not GitHub's, so it was stopped."}
			continue
		return _judge(a[0], code, a[3])
	return {"ok": false, "code": 0, "why": "GitHub sent the download round in circles. Try again later."}


func _judge(outcome: int, code: int, body: PackedByteArray) -> Dictionary:
	var why := ""
	if outcome in [HTTPRequest.RESULT_DOWNLOAD_FILE_CANT_OPEN, HTTPRequest.RESULT_DOWNLOAD_FILE_WRITE_ERROR]:
		why = "The download could not be saved. Is the disk full?"
	elif outcome == HTTPRequest.RESULT_TLS_HANDSHAKE_ERROR:
		why = "The connection to GitHub was not safe, so nothing was downloaded. Check the date and time of this PC."
	elif outcome == HTTPRequest.RESULT_BODY_SIZE_LIMIT_EXCEEDED:
		why = "The download is bigger than GitHub says, so it was stopped."
	elif code in [403, 429]:
		why = "GitHub is not answering this network for a while (too many requests). Try again in an hour."
	elif code == 404:
		why = "The file is not on GitHub any more. Look again for updates."
	elif outcome != HTTPRequest.RESULT_SUCCESS:
		why = NO_NET if code == 0 else "The download was cut off. Try again."
	elif code != 200:
		why = "GitHub answered with an error (%d). Try again later." % code
	return {"ok": why == "", "code": code, "why": why, "body": body}


func _drop_request() -> void:
	if is_instance_valid(_http):
		_http.cancel_request()
		_http.queue_free()
	_http = null


func _size_of(file: String) -> int:
	var f := FileAccess.open(file, FileAccess.READ)
	return f.get_length() if f != null else -1


## A little every frame, so the page keeps moving.
func _sha256(file: String) -> String:
	var f := FileAccess.open(file, FileAccess.READ)
	if f == null:
		return ""
	var h := HashingContext.new()
	h.start(HashingContext.HASH_SHA256)
	while f.get_position() < f.get_length():
		var part := f.get_buffer(4 << 20)
		if part.is_empty():
			break
		h.update(part)
		await get_tree().process_frame
	f.close()                         # Windows deletes no open file, and a caller may want to
	return h.finish().hex_encode()


# ------------------------------------------------------------------ installing

## Starts the helper, waits until it says that nothing stands in the way, then closes the game. Everything that can
## be known beforehand (another copy open, no space, a protected folder) is answered while the game is still open.
func _hand_over(file: String, sha256: String) -> void:
	for n in ["status.json", "go", "seen", "result.json"]:
		if FileAccess.file_exists(dir.path_join(n)):
			DirAccess.remove_absolute(dir.path_join(n))
	var here := ProjectSettings.globalize_path(dir)
	var ok := _write(dir.path_join("apply_update.ps1"), FileAccess.get_file_as_bytes(HELPER))
	var job := {"pid": OS.get_process_id(), "kind": kind, "file": file, "sha256": sha256, "app": app_dir, "exe": EXE,
		"version": found["version"], "dir": here}
	ok = _write(dir.path_join("job.json"), JSON.stringify(job).to_utf8_buffer()) and ok
	if not ok:
		_fail("The update could not be prepared. Is the disk full?")
		return
	var shell := OS.get_environment("SystemRoot").path_join("System32/WindowsPowerShell/v1.0/powershell.exe")
	var pid := OS.create_process(shell.replace("/", "\\"), PackedStringArray(["-NoProfile", "-NonInteractive",
		"-ExecutionPolicy", "Bypass", "-WindowStyle", "Hidden",
		"-File", here.path_join("apply_update.ps1").replace("/", "\\"), "-Job", here.path_join("job.json").replace("/", "\\")]))
	var start := Time.get_ticks_msec()
	var started := false
	while true:
		var alive := pid > 0 and OS.is_process_running(pid)      # asked before reading its answer
		var answer := _read_json(dir.path_join("status.json"))
		var phase := str(answer.get("phase", ""))
		started = started or phase != ""
		if phase == "ready":
			break
		var late := Time.get_ticks_msec() - start
		if phase == "failed":
			_fail(str(answer.get("text", "")))
			return
		if not alive or (not started and late > 30000) or late > 300000:
			_fail("Windows did not run the part that installs the update. Download the new version by hand.")
			return
		await get_tree().create_timer(0.15, true, false, true).timeout
	if not _write(dir.path_join("go"), PackedByteArray([49])):
		_fail("The update could not be prepared. Is the disk full?")
		return
	_set_state("closing")
	await get_tree().create_timer(0.8, true, false, true).timeout      # the page says what happens
	get_tree().quit()


func _write(path: String, bytes: PackedByteArray) -> bool:
	var f := FileAccess.open(path, FileAccess.WRITE)
	if f == null or bytes.is_empty():
		return false
	f.store_buffer(bytes)
	f.close()
	return _size_of(path) == bytes.size()


func _read_json(path: String) -> Dictionary:
	if not FileAccess.file_exists(path):
		return {}
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(path))
	return parsed if parsed is Dictionary else {}


## The helper's message, read by the game it has just opened. "seen" tells it that this version runs.
func _read_result() -> void:
	var path := dir.path_join("result.json")
	var r := _read_json(path)
	if r.is_empty():
		return
	result = {"ok": r.get("ok") is bool and r["ok"], "version": str(r.get("version", "")), "text": str(r.get("text", ""))}
	if result["ok"] and result["version"] != version:
		result["ok"] = false
		result["text"] = "Version %s was not installed. You still have %s." % [result["version"], version]
	DirAccess.remove_absolute(path)
	_write(dir.path_join("seen"), PackedByteArray([49]))


## Remove what an earlier update left, except `keep`. Not while a helper is at work: it holds helper.lock open.
func _tidy(keep := "") -> void:
	var lock := dir.path_join("helper.lock")
	if FileAccess.file_exists(lock) and DirAccess.remove_absolute(lock) != OK:
		return
	_empty(dir, keep)
	if kind == "zip" and app_dir != "":
		for n in ["_eml_new", "_eml_previous"]:
			if DirAccess.dir_exists_absolute(app_dir.path_join(n)):
				_empty(app_dir.path_join(n))
				DirAccess.remove_absolute(app_dir.path_join(n))


func _empty(folder: String, keep := "") -> void:
	var d := DirAccess.open(folder)
	if d == null:
		return
	d.include_hidden = true
	for f in d.get_files():
		if f != keep:
			d.remove(f)
	for sub in d.get_directories():
		if not d.is_link(sub):
			_empty(folder.path_join(sub))
		d.remove(sub)


# ------------------------------------------------------------------ state

func _set_state(s: String) -> void:
	state = s
	changed.emit()


func _fail(text: String) -> void:
	error = text
	_set_state("error")


## The player has read how the last update went.
func read_it() -> void:
	result = {}


## The notes that ship with this version (scripts/update/whatsnew.json).
static func own_notes(of_version: String) -> Array:
	var parsed = JSON.parse_string(FileAccess.get_file_as_string("res://scripts/update/whatsnew.json"))
	if parsed is Dictionary and parsed.get("releases") is Array:
		for r in parsed["releases"]:
			if r is Dictionary and str(r.get("version", "")) == of_version:
				var lines := []
				if str(r.get("sub", "")) != "":
					lines.append(str(r["sub"]))
				for part in ["new", "changes", "fixes"]:
					if r.get(part) is Array and not r[part].is_empty():
						if part != "new":
							lines.append(part.capitalize())
						for t in r[part]:
							lines.append("•  " + str(t))
				return lines
	return []
