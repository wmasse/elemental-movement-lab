extends RefCounted
## Where the home screen plugs into scripts/main.gd. Main calls two static functions:
##
##     open_home(main, run_script) -> bool    at the top of main._ready(). True = the home
##         screen was opened INSTEAD of the game (main returns and builds nothing).
##     game_ready(main)                       at the end of main._ready(), when the game
##         is built: settings, key bindings, chosen hero and skin, pause menu.
##
## The home screen and the game are the same scene (main.tscn) loaded twice: pressing Play
## reloads the scene with `in_game` set, "back to home" reloads it with `in_game` cleared.
## Everything the home screen made is freed by that reload.
##
## The home screen is skipped (the game starts directly, exactly as before this file
## existed) for automated runs and direct-launch flags: --run= --selftest --playtest
## --host --join= --solo --shot= --nomode --greybox --map= --tutorial, and when running headless.
## `-- --home` forces it, also together with --run= (that is how tools drive the menus).

const Settings = preload("res://scripts/ui/settings/settings.gd")
const NetHook = preload("res://scripts/net/hook.gd")
const Invites = preload("res://scripts/invite/invites.gd")
const SKIP_FLAGS := ["--selftest", "--playtest", "--host", "--solo", "--nomode", "--greybox"]
const SKIP_PREFIXES := ["--run=", "--join=", "--shot=", "--map=", "--mode=", "--tutorial"]

static var in_game := false      # survives scene reloads
static var from_home := false    # this session went through the home screen
static var pending := {}         # what Play Together asked for: {"name", "host": port} / {"join": address} / {"browse": true}
static var _invite_done := false # the invite this copy was started with is used once
static var reopen := ""          # home page to show after a reload (theme change)


static func _wants_home(main: Node) -> bool:
	var args := OS.get_cmdline_user_args()
	if "--home" in args:
		return true
	if main.get("dev") or DisplayServer.get_name() == "headless" or NetHook.rejoin != "":
		return false
	for a in args:
		if a in SKIP_FLAGS:
			return false
		for p in SKIP_PREFIXES:
			if a.begins_with(p):
				return false
	return true


static func open_home(main: Node, run_script: String) -> bool:
	Settings.boot(bool(main.get("dev")))
	Settings.learn_defaults()      # main's actions exist by now, untouched
	if in_game or not _wants_home(main):
		return false
	if not main.get("dev"):
		Settings.apply_startup()
	from_home = true
	if not main.get("dev"):
		var invite := Invites.started_with()
		if invite != "" and not _invite_done:
			_invite_done = true
			if Invites.hand_over(invite):
				main.get_tree().quit()
				return true
			start_game.call_deferred(main.get_tree(), {"join": invite})
		Invites.of(main.get_tree())
	_add_pad(main)
	var home: Node = load("res://scripts/ui/home/home.gd").new()
	home.name = "Home"
	home.set("main", main)
	main.add_child(home)
	if run_script != "":
		var n: Node = load(run_script).new()
		n.set("main", main)
		main.add_child(n)
	return true


## Controller: device detection, menu steps, rumble. Before the menus in the tree, so a menu
## that is waiting for a button to bind gets that button first.
static func _add_pad(main: Node) -> void:
	var pad: Node = load("res://scripts/input/pad.gd").new()
	pad.name = "Pad"
	pad.set("main", main)
	main.add_child(pad)


static func game_ready(main: Node) -> void:
	var dev := bool(main.get("dev"))
	var player = main.get("player")
	Settings.learn_defaults()      # the actions made by the HUD, the time trial and the ultimates
	# Skins are kept for every player, also in automated multiplayer runs (costs two
	# comparisons a frame; wears the default skin unless one was chosen or sent).
	var keeper: Node = load("res://scripts/skins/skin_keeper.gd").new()
	keeper.name = "Skins"
	keeper.set("main", main)
	keeper.set("follow_settings", from_home or not dev)
	main.add_child(keeper)
	_add_pad(main)
	for c in main.get_children():
		if c.get("key_label") is Callable:
			c.set("key_label", Settings.key_label)      # the HUD's control list follows rebinding
			c.set("sentence", Settings.sentence)
	if dev and not from_home:
		return
	Settings.apply_startup()
	Settings.apply_player(player)
	if Settings.has_overrides():
		Settings.apply_binds()
	var el := String(Settings.val("element"))
	if player.el_name != el and player.ELEMENT_SCRIPTS.has(el):
		player.set_element(el)
	var menu: Node = load("res://scripts/ui/home/pause.gd").new()
	menu.name = "GameMenu"
	menu.set("main", main)
	main.add_child(menu)
	_start_net(main)


## Play Together on the home screen only collects a name and an address: hosting, joining,
## finding games and the player list stay in scripts/net/net.gd and net_ui.gd.
static func _start_net(main: Node) -> void:
	var net = main.get("net")
	var want := pending
	pending = {}
	if net == null or want.is_empty():
		return
	if want.has("name"):
		net.my_name = net.clean_name(String(want["name"]))
		net.save_name()
	if want.has("host"):
		net.host(int(want["host"]))
	elif want.has("join"):
		net.join(String(want["join"]))
	elif want.has("browse") and net.get("ui") != null:
		# net_ui's own menu: the list of games found. Its name field was filled before the
		# name typed on the home screen arrived, so show that one.
		if net.ui.get("name_edit") != null:
			net.ui.name_edit.text = net.my_name
		net.ui.open_menu.call_deferred()


static func start_game(tree: SceneTree, net_request := {}) -> void:
	in_game = true
	pending = net_request
	NetHook.menu_seen = true      # the home screen replaces net.gd's launch menu
	_reload(tree)


static func go_home(tree: SceneTree, page := "") -> void:
	in_game = false
	reopen = page
	tree.paused = false
	Settings.release_input()
	_reload(tree)


## Reload a moment later, so the caller's "loading" card is on screen while the map builds.
static func _reload(tree: SceneTree) -> void:
	tree.create_timer(0.05, true, false, true).timeout.connect(tree.reload_current_scene)
