extends RefCounted
## Where the tutorial plugs into the game. It is the normal game on the training map with the time
## trial left out, plus one node (scripts/tutorial/tutorial.gd).
##
##     Launch.start(tree, "fire")   from a menu: load the game with Vesper's tutorial
##     Launch.take() -> String      main.gd asks once per scene load: "" = a normal game
##     Launch.is_done("fire")       for the tick on the hero page
##     -- --tutorial[=element]      straight from the command line (default: the chosen hero)
##
## Progress is kept in user://tutorial.cfg (automated runs use user://tutorial_dev.cfg).

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Maps = preload("res://scripts/world/maps.gd")
const ORDER := ["earth", "ice", "air", "fire", "water"]
const MAP := "training"            # scripts/world/training/world.gd
const BASICS := "basics"           # the shared run / slide steps, shown until done once

static var _next := ""             # element asked for by a menu, until the next scene load
static var _args_used := false     # the command line starts one tutorial, not one per map load
static var _done := {}
static var _loaded := false
static var _path := "user://tutorial.cfg"


static func start(tree: SceneTree, element: String) -> void:
	_next = element
	Maps.select(MAP)               # for this load only: the map chosen in the menu is not changed
	load("res://scripts/ui/home/boot.gd").start_game(tree)


## The element to teach in the game that is being built now, or "". Clears the request, so a
## map change or the next Play is a normal game again.
static func take() -> String:
	var el := _next
	_next = ""
	if el == "" and not _args_used:
		for a in OS.get_cmdline_user_args():
			if a == "--tutorial":
				el = String(Settings.val("element"))
			elif a.begins_with("--tutorial="):
				el = a.substr(11).to_lower()
		_args_used = true
		if el in ORDER:
			Maps.select(MAP)
	return el if el in ORDER else ""


## Leave the tutorial for the time trial, on the map the player has chosen.
static func to_course(tree: SceneTree) -> void:
	Maps.select(String(Settings.val("map")))
	load("res://scripts/modes/modes.gd").select("time_trial")
	load("res://scripts/ui/home/boot.gd").start_game(tree)


# ---------------------------------------------------------------- the offer on the first Play

static var _not_now := false       # "Not now": no more asking until the game is started again


## True when Play should first offer the tutorial: nothing of it done yet and no "don't ask".
static func should_offer() -> bool:
	_load()
	if _not_now or _done.values().has(true):
		return false
	var cfg := ConfigFile.new()
	return not (cfg.load(_path) == OK and bool(cfg.get_value("offer", "answered", false)))


## for_good: "Yes" or "Don't ask again"; otherwise "Not now".
static func answer_offer(for_good: bool) -> void:
	if not for_good:
		_not_now = true
		return
	var cfg := ConfigFile.new()
	cfg.load(_path)
	cfg.set_value("offer", "answered", true)
	cfg.save(_path)


# ---------------------------------------------------------------- progress

static func use_dev_file() -> void:
	_path = "user://tutorial_dev.cfg"
	_loaded = false


static func _load() -> void:
	if _loaded:
		return
	_loaded = true
	_done = {}
	var cfg := ConfigFile.new()
	if cfg.load(_path) == OK and cfg.has_section("done"):
		for k in cfg.get_section_keys("done"):
			_done[k] = bool(cfg.get_value("done", k))


static func is_done(what: String) -> bool:
	_load()
	return bool(_done.get(what, false))


static func set_done(what: String, yes := true) -> void:
	_load()
	_done[what] = yes
	var cfg := ConfigFile.new()
	cfg.load(_path)                # keeps the [offer] section
	for k in _done:
		cfg.set_value("done", k, _done[k])
	cfg.save(_path)
