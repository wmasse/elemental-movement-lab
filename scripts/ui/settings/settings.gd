extends RefCounted
## The player's settings: one static store, saved to user://settings.cfg, applied at startup.
##
##     const Settings = preload("res://scripts/ui/settings/settings.gd")
##     Settings.boot(dev)            load once (does nothing the second time)
##     Settings.val("fov")           read
##     Settings.put("fov", 90.0)     write + apply + save
##     Settings.apply_startup()      window, vsync, frame cap, scale, quality, volumes
##     Settings.apply_player(p)      mouse sensitivity and field of view on the local player
##
## Key bindings: the game's actions are created in code (scripts/main.gd _setup_input, plus
## hud.gd, time_trial.gd and ult_system.gd for their own keys). The first time an action is
## seen its events are remembered as its defaults; the player's changes are kept as an
## override per action and written back to the InputMap by apply_binds().
## Controller buttons are kept apart from keys (pad_binds, section [pad] in the file); their
## defaults are the table in scripts/input/pad_table.gd. Both work at the same time.
##
## Automated runs (dev: --run, --selftest, --playtest) never read or write the file and never
## touch the window, so tools behave exactly as without this file. `--settings=user://x.cfg`
## (after `--`) turns loading and saving back on for a dev run, on that file.

const Pad = preload("res://scripts/input/pad_table.gd")
const Schemes = preload("res://scripts/ui/match/schemes.gd")
const PATH := "user://settings.cfg"
const BASE_SENS := 0.0025          # player.gd's mouse_sens at 1.0x

const DEFAULTS := {
	"sens": 1.0, "zoom_sens": 1.0, "pad_zoom_sens": 1.0,      # the last two: times the normal speed while zoomed in
	"invert_y": false, "fov": 78.0, "cam_dist": 3.8, "show_fps": false,
	"vol_master": 1.0, "vol_sfx": 1.0, "vol_music": 1.0,
	"window": "windowed", "res_scale": 1.0, "vsync": true, "fps_cap": 0, "quality": "medium",
	"home_theme": "b", "home_theme_chosen": false, "element": "earth", "map": "sunwash", "skins": {},
	"skin_choices": {}, "skin_fx": "full",      # mythic parts per skin; other players' skin effects: full / simple
	"pad_sens": 1.0, "pad_sens_y": 1.0, "pad_deadzone": 0.15, "pad_vibration": true,
	"pad_rumble": 1.0, "pad_assist": "light",
	"match_scheme": "highlighter", "match_own": true, "match_mine": "lime", "match_theirs": "pink",      # scripts/ui/match/schemes.gd
	"ui_scale": 1.0,      # the size of the match display
	"update_check": true,      # look for a new version when the home screen opens (scripts/update/updater.gd)
	"view": "third", "view_motion": "light",      # scripts/view/first_person.gd: third / first; off / light / full
}
const SENS_LO := 0.05
const SENS_HI := 5.0
const WINDOW_MODES := ["windowed", "borderless", "fullscreen"]
const QUALITIES := ["low", "medium", "high"]
const ASSISTS := ["off", "light", "strong"]
const VIEWS := ["third", "first"]
const VIEW_MOTIONS := ["off", "light", "full"]
const FPS_CAPS := [0, 30, 60, 120, 144, 165, 240]
const BUSES := ["SFX", "Music", "UI"]      # Master always exists

## Rebindable actions, in menu order: [action, label]. Actions not in this list keep their keys.
const ACTIONS := [
	["move_forward", "Move forward"], ["move_back", "Move back"],
	["move_left", "Move left"], ["move_right", "Move right"],
	["jump", "Jump"], ["slide", "Slide"],
	["ability_1", "Ability 1"], ["ability_2", "Ability 2"],
	["ability_3", "Ability 3"], ["ability_4", "Ability 4"],
	["ultimate", "Ultimate"], ["ult_guard", "Ultimate: guard"],
	["shoot", "Fire"], ["melee", "Melee"], ["reload", "Reload"], ["zoom", "Zoom"], ["scoreboard", "Scoreboard (hold)"],
	["respawn", "Respawn"], ["restart_run", "Restart run"],
	["clear_builds", "Clear builds"], ["toggle_energy", "Infinite energy"],
	["toggle_help", "Show controls"], ["toggle_view", "Switch view"],
]
## Shown on the home screen for actions whose owner has not created them yet (they are made
## when the game starts). Display only: the real default is read from the InputMap.
const LATE_DEFAULTS := {
	"ultimate": ["k:%d" % KEY_X], "ult_guard": ["k:%d" % KEY_V],
	"restart_run": ["k:%d" % KEY_BACKSPACE, "k:%d" % KEY_DELETE], "toggle_help": ["k:%d" % KEY_H],
	"toggle_view": ["k:%d" % KEY_F5],
	# scripts/modes/inkshot.gd
	"shoot": ["m:%d" % MOUSE_BUTTON_XBUTTON1, "k:%d" % KEY_G], "reload": ["k:%d" % KEY_R],
	"melee": ["m:%d" % MOUSE_BUTTON_MIDDLE, "k:%d" % KEY_B],
	"zoom": ["m:%d" % MOUSE_BUTTON_XBUTTON2, "k:%d" % KEY_Z], "scoreboard": ["k:%d" % KEY_TAB],
}

static var values := {}
static var binds := {}            # action -> [token, token]: the player's overrides
static var pad_binds := {}        # action -> [token, token]: the player's controller overrides
static var pad_mode := false      # the last input came from a controller: prompts show its buttons
static var _defaults := {}        # action -> [token, ...] as first seen in the InputMap
static var _booted := false
static var _persist := false
static var _path := PATH
static var _blocked := {}         # action -> events taken away while a menu is open
static var _stale := false        # bindings changed while a menu held the keys


# ------------------------------------------------------------------ store

static func boot(dev: bool) -> void:
	if _booted:
		return
	_booted = true
	values = DEFAULTS.duplicate(true)
	_persist = not dev
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--settings="):
			_path = a.substr(11)
			_persist = true
	if not _persist:
		return
	var cfg := ConfigFile.new()
	if cfg.load(_path) != OK:
		return
	for k in DEFAULTS:
		var v = cfg.get_value("settings", k, DEFAULTS[k])
		if typeof(v) == typeof(DEFAULTS[k]):
			values[k] = v
	if not values["home_theme_chosen"]:
		# the saved file writes every value, so an old file holds the old default look
		values["home_theme"] = DEFAULTS["home_theme"]
	for k in ["sens", "zoom_sens", "pad_sens", "pad_sens_y", "pad_zoom_sens"]:
		values[k] = clampf(values[k], SENS_LO, SENS_HI)
	values["fov"] = clampf(values["fov"], 60.0, 110.0)
	values["cam_dist"] = clampf(values["cam_dist"], 3.0, 6.5)
	values["res_scale"] = clampf(values["res_scale"], 0.5, 1.0)
	values["pad_deadzone"] = clampf(values["pad_deadzone"], 0.05, 0.4)
	values["ui_scale"] = clampf(values["ui_scale"], 0.8, 1.25)
	if not values["match_scheme"] in Schemes.ORDER:
		values["match_scheme"] = DEFAULTS["match_scheme"]
	values["pad_rumble"] = clampf(values["pad_rumble"], 0.2, 1.5)
	if not values["pad_assist"] in ASSISTS:
		values["pad_assist"] = DEFAULTS["pad_assist"]
	if not values["view"] in VIEWS:
		values["view"] = DEFAULTS["view"]
	if not values["view_motion"] in VIEW_MOTIONS:
		values["view_motion"] = DEFAULTS["view_motion"]
	for k in ["vol_master", "vol_sfx", "vol_music"]:
		values[k] = clampf(values[k], 0.0, 1.0)
	if not values["window"] in WINDOW_MODES:
		values["window"] = DEFAULTS["window"]
	if not values["quality"] in QUALITIES:
		values["quality"] = DEFAULTS["quality"]
	if not values["fps_cap"] in FPS_CAPS:
		values["fps_cap"] = 0
	if cfg.has_section("keys"):
		for act in cfg.get_section_keys("keys"):
			var list = cfg.get_value("keys", act)
			if list is Array:
				var clean := []
				for t in list:
					if t is String and (t == "" or _event(t) != null):
						clean.append(t)
				binds[act] = clean
	if cfg.has_section("pad"):
		for act in cfg.get_section_keys("pad"):
			var list = cfg.get_value("pad", act)
			if list is Array:
				pad_binds[act] = list.filter(Pad.valid)
	_settle_old_binds()


## Saved bindings from before the guns had a reload and a zoom. R was the respawn key then: it is the
## reload now, and respawn is in the pause menu. (Once the player has touched either of them, "reload"
## is saved as well, and what they chose stands.) On a controller, a button they use for something
## else is not taken from it.
static func _settle_old_binds() -> void:
	var r := "k:%d" % KEY_R
	if not binds.has("reload") and r in binds.get("respawn", []):
		binds["respawn"] = binds["respawn"].filter(func(t): return t != r)
	for act in ["reload", "zoom"]:
		if pad_binds.has(act):
			continue
		for other in pad_binds:
			if not Pad.shares(act, other) and pad_binds[other].any(func(t): return t in Pad.defaults(act)):
				pad_binds[act] = ["", ""]
				break


static func save() -> void:
	if not _persist:
		return
	var cfg := ConfigFile.new()
	for k in values:
		cfg.set_value("settings", k, values[k])
	for act in binds:
		cfg.set_value("keys", act, binds[act])
	for act in pad_binds:
		cfg.set_value("pad", act, pad_binds[act])
	cfg.save(_path)


static func val(key: String):
	return values.get(key, DEFAULTS.get(key))


static func put(key: String, v) -> void:
	values[key] = v
	apply(key)
	save()


static func skin_of(element: String) -> String:
	return String(values["skins"].get(element, "default"))


static func set_skin(element: String, id: String) -> void:
	values["skins"][element] = id
	save()


## A mythic's chosen parts and colourway, packed (scripts/skins/worn.gd pack_parts).
static func skin_choice(element: String, id: String) -> int:
	return int(val("skin_choices").get(element + "/" + id, 0))


static func set_skin_choice(element: String, id: String, packed: int) -> void:
	var all: Dictionary = val("skin_choices").duplicate()
	all[element + "/" + id] = packed
	values["skin_choices"] = all
	save()


# ------------------------------------------------------------------ applying

static func _tree() -> SceneTree:
	return Engine.get_main_loop() as SceneTree


## Everything that is not tied to a player. Safe to call again (after a scene reload).
static func apply_startup() -> void:
	_ensure_buses()
	for k in ["vol_master", "vol_sfx", "vol_music", "vsync", "fps_cap", "res_scale", "quality", "match_scheme"]:
		apply(k)
	if values["window"] != DEFAULTS["window"]:
		apply("window")


static func apply(key: String) -> void:
	var tree := _tree()
	if tree == null:
		return
	match key:
		"vol_master":
			_volume("Master", values[key])
		"vol_sfx":
			_volume("SFX", values[key])
			_volume("UI", values[key])
		"vol_music":
			_volume("Music", values[key])
		"vsync":
			DisplayServer.window_set_vsync_mode(
				DisplayServer.VSYNC_ENABLED if values[key] else DisplayServer.VSYNC_DISABLED)
		"fps_cap":
			Engine.max_fps = int(values[key])
		"res_scale":
			tree.root.scaling_3d_scale = float(values[key])
		"window":
			match values[key]:
				"borderless":
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_FULLSCREEN)
				"fullscreen":
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_EXCLUSIVE_FULLSCREEN)
				_:
					DisplayServer.window_set_mode(DisplayServer.WINDOW_MODE_MAXIMIZED)
		"quality":
			_apply_quality(tree)
		"match_scheme", "match_own", "match_mine", "match_theirs":
			Schemes.use(values["match_scheme"], values["match_own"], values["match_mine"], values["match_theirs"])
		"pad_deadzone":
			_apply_deadzone()
			_to_player(tree)
		"sens", "fov", "cam_dist", "invert_y", "pad_sens", "pad_sens_y", "view", "view_motion":
			_to_player(tree)


static func _to_player(tree: SceneTree) -> void:
	var scene := tree.current_scene
	if scene != null and scene.get("player") != null:
		apply_player(scene.get("player"))


static func apply_player(p) -> void:
	if p == null or not is_instance_valid(p):
		return
	p.mouse_sens = BASE_SENS * float(values["sens"])
	p.cam_fov = float(values["fov"])
	p.cam_arm = float(values["cam_dist"])
	p.pad_sens = Vector2(values["pad_sens"], float(values["pad_sens"]) * float(values["pad_sens_y"]))
	p.pad_invert = bool(values["invert_y"])
	p.pad_deadzone = float(values["pad_deadzone"])
	if p.get("view") != null:
		p.view.read_settings()


## Graphics preset: anti-aliasing and the sun's shadows. "medium" is the look the game ships
## with (2x MSAA, soft shadows); "low" drops both for slow machines; "high" doubles them.
static func _apply_quality(tree: SceneTree) -> void:
	var q: String = values["quality"]
	tree.root.msaa_3d = {"low": Viewport.MSAA_DISABLED, "medium": Viewport.MSAA_2X, "high": Viewport.MSAA_4X}[q]
	RenderingServer.directional_shadow_atlas_set_size(8192 if q == "high" else 4096, true)
	RenderingServer.directional_soft_shadow_filter_set_quality(
		RenderingServer.SHADOW_QUALITY_SOFT_HIGH if q == "high" else RenderingServer.SHADOW_QUALITY_SOFT_LOW)
	if tree.current_scene == null:
		return
	for n in tree.current_scene.find_children("*", "DirectionalLight3D", true, false):
		var sun: DirectionalLight3D = n
		if not sun.has_meta("settings_shadow"):
			sun.set_meta("settings_shadow", sun.shadow_enabled)
		sun.shadow_enabled = bool(sun.get_meta("settings_shadow")) and q != "low"


static func _ensure_buses() -> void:
	for n in BUSES:
		if AudioServer.get_bus_index(n) < 0:
			AudioServer.add_bus()
			var i := AudioServer.bus_count - 1
			AudioServer.set_bus_name(i, n)
			AudioServer.set_bus_send(i, "Master")


static func _volume(bus: String, v: float) -> void:
	var i := AudioServer.get_bus_index(bus)
	if i < 0:
		return
	AudioServer.set_bus_mute(i, v <= 0.001)
	AudioServer.set_bus_volume_db(i, linear_to_db(maxf(v, 0.001)))


# ------------------------------------------------------------------ key bindings

## "k:<physical keycode>" or "m:<mouse button>" for an event; "" for anything else.
static func token(ev: InputEvent) -> String:
	if ev is InputEventKey:
		var code: int = ev.physical_keycode if ev.physical_keycode != 0 else ev.keycode
		return "k:%d" % code
	if ev is InputEventMouseButton:
		return "m:%d" % ev.button_index
	return ""


static func _event(t: String) -> InputEvent:
	var n := int(t.substr(2))
	if n <= 0:
		return null
	if t.begins_with("k:"):
		var k := InputEventKey.new()
		k.physical_keycode = n as Key
		return k
	if t.begins_with("m:"):
		var m := InputEventMouseButton.new()
		m.button_index = n as MouseButton
		return m
	return null


## What to print on a key cap.
static func token_text(t: String) -> String:
	if t.begins_with("m:"):
		match int(t.substr(2)):
			MOUSE_BUTTON_LEFT: return "Mouse left"
			MOUSE_BUTTON_RIGHT: return "Mouse right"
			MOUSE_BUTTON_MIDDLE: return "Mouse mid"
			MOUSE_BUTTON_WHEEL_UP: return "Wheel up"
			MOUSE_BUTTON_WHEEL_DOWN: return "Wheel down"
			MOUSE_BUTTON_XBUTTON1: return "Mouse 4"
			MOUSE_BUTTON_XBUTTON2: return "Mouse 5"
		return "Mouse %s" % t.substr(2)
	if t.begins_with("k:"):
		var physical := int(t.substr(2)) as Key
		var label := DisplayServer.keyboard_get_keycode_from_physical(physical)
		var text := OS.get_keycode_string(label if label != 0 else physical)
		return text if text != "" else "Key %d" % physical
	return ""


## What the HUD's control list prints for a key it names by its default ("LMB", "Q / Shift",
## "Ctrl / C", "WASD" ...): the keys the player has bound now. Text it does not know,
## and everything while no key has been rebound, comes back unchanged.
const HUD_KEYS := {
	"LMB": "ability_1", "RMB": "ability_2", "Q / Shift": "ability_3", "Q": "ability_3", "E": "ability_4",
	"Space": "jump", "Ctrl / C": "slide", "Ctrl": "slide", "X": "ultimate", "V": "ult_guard",
	"Backspace": "restart_run", "T": "clear_builds", "F": "toggle_energy", "H": "toggle_help",
	"F5": "toggle_view", "Mouse 4 / G": "shoot", "R": "reload", "Mouse 5 / Z": "zoom", "Tab": "scoreboard",
}
const HUD_GROUPS := {
	"WASD": ["move_forward", "move_left", "move_back", "move_right"],
}
const HUD_SHORT := {"Mouse left": "LMB", "Mouse right": "RMB", "Mouse mid": "MMB"}

static func key_label(text: String) -> String:
	if pad_mode:
		return _pad_label(text)
	if binds.is_empty():
		return text
	var base := text
	var tail := ""
	for suffix in [" (hold)", " (tap)"]:
		if base.ends_with(suffix):
			base = base.trim_suffix(suffix)
			tail = suffix
	if HUD_GROUPS.has(base):
		var changed := false
		var caps := []
		for act in HUD_GROUPS[base]:
			changed = changed or binds.has(act)
			caps.append(_cap(slots(act)[0]))
		return " ".join(caps) if changed else text
	if not HUD_KEYS.has(base) or not binds.has(HUD_KEYS[base]):
		return text
	var caps := []
	for t in slots(HUD_KEYS[base]):
		if t != "":
			caps.append(_cap(t))
	return (" / ".join(caps) if not caps.is_empty() else "unbound") + tail


static func _cap(t: String) -> String:
	var text := token_text(t)
	return HUD_SHORT.get(text, text) if text != "" else "-"


# ------------------------------------------------------------------ controller prompts

## key_label() while a controller is in use: the button for a key named by its default.
static func _pad_label(text: String) -> String:
	var base := text
	var tail := ""
	for suffix in [" (hold)", " (tap)"]:
		if base.ends_with(suffix):
			base = base.trim_suffix(suffix)
			tail = suffix
	match base:
		"WASD":
			return "Left stick"
		"Esc":
			return "Start"
		"F1":
			return "In menu"
	if base == "F" and pad_text("toggle_energy") == "unbound":
		return "Pause menu"
	return pad_text(HUD_KEYS[base]) + tail if HUD_KEYS.has(base) else text


## Every button bound to an action, "A / LB", or "unbound".
static func pad_text(act: String) -> String:
	var caps := []
	for t in pad_slots(act):
		if t != "":
			caps.append(Pad.text(t))
	return " / ".join(caps) if not caps.is_empty() else "unbound"


## One short cap for an action on the device in use: its first key, or its first button.
## "move" and "look" name the sticks. This is what a prompt ("press {jump}") should show.
static func cap_text(act: String) -> String:
	if pad_mode:
		if act == "move":
			return "Left stick"
		if act == "look":
			return "Right stick"
		return pad_text(act).get_slice(" / ", 0)
	if act == "move":
		return key_label("WASD")
	if act == "look":
		return "Mouse"
	var s := slots(act)
	return _cap(s[0] if s[0] != "" else s[1]) if s != ["", ""] else "unbound"


## Key names inside a sentence ("hold Space to rise") -> what the player has to press now: the
## button names while a controller is in use, the new key after rebinding. A key that was not
## rebound keeps the words as written.
const SENTENCE_KEYS := {"Space": "jump", "Ctrl": "slide", "LMB": "ability_1", "RMB": "ability_2",
	"V": "ult_guard", "WASD": "move"}

static func sentence(text: String) -> String:
	if not pad_mode and binds.is_empty():
		return text
	var words := text.split(" ")
	for i in words.size():
		var bare := words[i].rstrip(",.;:)")
		var now := bare
		if SENTENCE_KEYS.has(bare):
			var act: String = SENTENCE_KEYS[bare]
			if pad_mode or act == "move" or binds.has(act):
				now = cap_text(act)
		elif bare == "S":
			now = "Stick back" if pad_mode else (cap_text("move_back") if binds.has("move_back") else bare)
		words[i] = now + words[i].substr(bare.length())
	return " ".join(words)


## Remember the untouched events of every listed action that exists and has not been seen.
static func learn_defaults() -> void:
	if not _blocked.is_empty():
		return      # a menu holds the keys: what the InputMap shows now is not the default
	for row in ACTIONS:
		var act: String = row[0]
		if _defaults.has(act) or not InputMap.has_action(act):
			continue
		var list := []
		for ev in InputMap.action_get_events(act):
			var t := token(ev)
			if t != "" and not t in list:
				list.append(t)
		_defaults[act] = list
	_apply_pad()


## The two slots shown for an action: the player's override, else its defaults.
static func slots(act: String) -> Array:
	var src: Array = binds.get(act, _defaults.get(act, LATE_DEFAULTS.get(act, [])))
	var out := ["", ""]
	for i in mini(2, src.size()):
		out[i] = src[i]
	return out


## Put `t` in a slot of an action ("" clears it). A key can only do one thing: it is taken
## away from any other listed action. Returns the label of the action that lost it, or "".
static func rebind(act: String, slot: int, t: String) -> String:
	var lost := ""
	if t != "":
		for row in ACTIONS:
			var other: String = row[0]
			var s := slots(other)
			for i in 2:
				if s[i] == t and not (other == act and i == slot):
					s[i] = ""
					binds[other] = s
					if other != act:
						lost = row[1]
	var mine := slots(act)
	mine[slot] = t
	binds[act] = mine
	apply_binds()
	save()
	return lost


static func reset_binds() -> void:
	binds.clear()
	apply_binds()
	save()


## The two controller slots of an action: the player's override, else the default layout.
static func pad_slots(act: String) -> Array:
	var src: Array = pad_binds.get(act, Pad.defaults(act))
	var out := ["", ""]
	for i in mini(2, src.size()):
		out[i] = src[i]
	return out


## rebind() for a controller button. Returns the labels of the actions that lost it, or "".
static func rebind_pad(act: String, slot: int, t: String) -> String:
	var lost := PackedStringArray()
	if t != "":
		for row in Pad.ACTIONS:
			var other: String = row[0]
			if Pad.shares(act, other):
				continue
			var s := pad_slots(other)
			for i in 2:
				if s[i] == t and not (other == act and i == slot):
					s[i] = ""
					pad_binds[other] = s
					if other != act:
						lost.append(row[1])
	var mine := pad_slots(act)
	mine[slot] = t
	pad_binds[act] = mine
	apply_binds()
	save()
	return ", ".join(lost)


static func reset_pad() -> void:
	pad_binds.clear()
	apply_binds()
	save()


## Put the controller's buttons and sticks into the InputMap, beside the keys. Safe to repeat.
static func _apply_pad() -> void:
	for act in Pad.OWN_ACTIONS:
		if not InputMap.has_action(act):
			InputMap.add_action(act)
	for act in Pad.STICKS:
		_set_pad_events(act, [Pad.axis(Pad.STICKS[act][0], Pad.STICKS[act][1])])
	for row in Pad.ACTIONS:
		var evs := []
		for t in pad_slots(row[0]):
			if t != "":
				evs.append(Pad.event(t))
		_set_pad_events(row[0], evs)
	for act in Pad.MENU:
		_set_pad_events(act, [Pad.event(Pad.MENU[act])])
	_apply_deadzone()


static func _set_pad_events(act: String, evs: Array) -> void:
	if not InputMap.has_action(act):
		return      # its owner makes it later; learn_defaults() runs again when the game is built
	for old in InputMap.action_get_events(act):
		if old is InputEventJoypadButton or old is InputEventJoypadMotion:
			InputMap.action_erase_event(act, old)
	for ev in evs:
		InputMap.action_add_event(act, ev)


## Input.get_vector() takes its round dead zone from the actions. Keys are always fully on,
## so this does nothing to the keyboard.
static func _apply_deadzone() -> void:
	for act in Pad.STICKS:
		if InputMap.has_action(act):
			InputMap.action_set_deadzone(act, clampf(float(val("pad_deadzone")), 0.05, 0.4))


static func has_overrides() -> bool:
	return not binds.is_empty() or not pad_binds.is_empty()


## Write every known action's keys into the InputMap. Main re-adds its default keys on
## every scene load, so this runs after each load whenever the player has overrides.
static func apply_binds() -> void:
	if not _blocked.is_empty():
		_stale = true   # a menu holds the keys: release_input() writes them when it closes
		return
	learn_defaults()
	for row in ACTIONS:
		var act: String = row[0]
		if not InputMap.has_action(act) or not _defaults.has(act):
			continue
		InputMap.action_erase_events(act)
		for t in binds.get(act, _defaults[act]):
			var ev := _event(t) if t != "" else null
			if ev != null:
				InputMap.action_add_event(act, ev)
	_apply_pad()


## While a menu is open over the running game, game actions lose their keys (typing must
## not move the character), exactly like the Play Together menu does. ui_* actions stay.
static func hold_input() -> void:
	if not _blocked.is_empty():
		return
	for act in InputMap.get_actions():
		if String(act).begins_with("ui_"):
			continue
		_blocked[act] = InputMap.action_get_events(act)
		InputMap.action_erase_events(act)
		if Input.get_action_raw_strength(act) > 0.0:      # also a stick resting inside its dead zone
			Input.action_release(act)


static func release_input() -> void:
	if _blocked.is_empty():
		return
	for act in _blocked:
		if InputMap.has_action(act):
			for ev in _blocked[act]:
				if not InputMap.action_has_event(act, ev):
					InputMap.action_add_event(act, ev)
	_blocked.clear()
	if has_overrides() or _stale:
		_stale = false
		apply_binds()
