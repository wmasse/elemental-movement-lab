extends RefCounted
## The controller layout: which button does what until the player changes it, and what the
## buttons are called on screen. Storage and rebinding live in scripts/ui/settings/settings.gd,
## the camera and movement maths in scripts/player.gd, the menus and rumble in scripts/input/pad.gd.
##
## Tokens (also what settings.cfg stores in its [pad] section):
##   "j:<JoyButton>"   a button        "t:<JoyAxis>"   a trigger (4 = left, 5 = right)
## The sticks are fixed: left moves, right looks. Start is fixed: it opens the pause menu.
##
## Why it looks like this: jump is on A and also on LB, so it can be done without taking the right thumb
## off the camera (the "bumper jumper"
## habit). The two main abilities are on the triggers (mouse buttons), the third on RB, the
## ultimate on Y. The rarer things sit out of the way. Developer switches (infinite energy,
## respawn) have no button: they are in the pause menu. Two actions can share a button only if
## they never get in each other's way (see SHARED).

const START := JOY_BUTTON_START

## [action, label, [default tokens, at most two]] in menu order (two columns on the page).
const ACTIONS := [
	["jump", "Jump", ["j:0", "j:9"]],                # A, LB
	["slide", "Slide", ["j:1"]],                     # B
	["ability_1", "Ability 1", ["t:5"]],             # RT (held: jet, ice path, swing)
	["ability_2", "Ability 2", ["t:4"]],             # LT (held: glide, zip; Water's ultimate: guard)
	["ability_3", "Ability 3", ["j:10"]],            # RB
	["ability_4", "Ability 4", ["j:2"]],             # X (Ice and Earth)
	["ultimate", "Ultimate", ["j:3"]],               # Y
	["ult_guard", "Ultimate: guard", ["j:8"]],       # R3 (Water's ultimate only)
	["shoot", "Fire", ["j:8"]],                      # R3 (the guns are only in 1v1 and 2v2)
	["melee", "Melee", ["j:7"]],                     # L3, in 1v1 and 2v2
	["reload", "Reload", ["j:2"]],                   # X
	["zoom", "Zoom", ["j:13"]],                      # D-pad left: a tap in, a tap out (the longshot)
	["scoreboard", "Scoreboard (hold)", ["j:11"]],   # D-pad up, in 1v1 and 2v2
	["restart_run", "Restart run", ["j:4"]],         # View
	["clear_builds", "Clear builds", ["j:12"]],      # D-pad down
	["toggle_help", "Show controls", ["j:11"]],      # D-pad up
	["toggle_view", "Switch view", ["j:14"]],        # D-pad right: third / first person
	["respawn", "Respawn", []],                      # pause menu (may be bound here)
]
## Pairs that may sit on one button: Ability 4 exists only in the Ice and Earth kits, the guard only in
## Water's ultimate. The guns do not fire while that guard is up (scripts/modes/inkshot.gd).
## The exception is X: for Ice and Earth it raises the cover AND reloads behind it. Nothing is lost by
## that, because the next pull of the trigger breaks off a reload of a gun that still has shots.
const SHARED := [["ability_4", "ult_guard"], ["shoot", "ult_guard"], ["ability_4", "reload"], ["reload", "ult_guard"],
	["scoreboard", "toggle_help"]]      # (the match display keeps the list of controls shut while they share one)

## Actions that exist only for the controller (made by settings.gd, polled by player.gd).
const OWN_ACTIONS := ["look_left", "look_right", "look_up", "look_down"]
## Stick directions: action -> [axis, sign].
const STICKS := {
	"move_left": [JOY_AXIS_LEFT_X, -1.0], "move_right": [JOY_AXIS_LEFT_X, 1.0],
	"move_forward": [JOY_AXIS_LEFT_Y, -1.0], "move_back": [JOY_AXIS_LEFT_Y, 1.0],
	"look_left": [JOY_AXIS_RIGHT_X, -1.0], "look_right": [JOY_AXIS_RIGHT_X, 1.0],
	"look_up": [JOY_AXIS_RIGHT_Y, -1.0], "look_down": [JOY_AXIS_RIGHT_Y, 1.0],
}
## Godot has no controller buttons on its menu actions here, so they are added.
const MENU := {"ui_accept": "j:0", "ui_cancel": "j:1"}

const NAMES := {
	"j:0": "A", "j:1": "B", "j:2": "X", "j:3": "Y", "j:4": "View", "j:6": "Start",
	"j:7": "L3", "j:8": "R3", "j:9": "LB", "j:10": "RB",
	"j:11": "D-pad up", "j:12": "D-pad down", "j:13": "D-pad left", "j:14": "D-pad right",
	"j:15": "Share", "j:16": "Paddle 1", "j:17": "Paddle 2", "j:18": "Paddle 3", "j:19": "Paddle 4",
	"t:4": "LT", "t:5": "RT",
}


static func defaults(act: String) -> Array:
	for row in ACTIONS:
		if row[0] == act:
			return row[2]
	return []


static func label(act: String) -> String:
	for row in ACTIONS:
		if row[0] == act:
			return row[1]
	return act


static func shares(a: String, b: String) -> bool:
	return [a, b] in SHARED or [b, a] in SHARED


## The token for a button or a pulled trigger; "" for anything that cannot be bound.
static func token(ev: InputEvent) -> String:
	if ev is InputEventJoypadButton and ev.button_index != START and ev.button_index != JOY_BUTTON_GUIDE:
		return "j:%d" % ev.button_index
	if ev is InputEventJoypadMotion and ev.axis_value > 0.5 \
			and ev.axis in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		return "t:%d" % ev.axis
	return ""


static func valid(t) -> bool:
	return t is String and (t == "" or event(t) != null)


## The InputMap event for a token. Device -1 = any controller.
static func event(t: String) -> InputEvent:
	if t.length() < 3 or not t.substr(2).is_valid_int():
		return null
	var n := int(t.substr(2))
	if t.begins_with("j:") and n >= 0 and n < JOY_BUTTON_MAX:
		var b := InputEventJoypadButton.new()
		b.device = -1
		b.button_index = n as JoyButton
		return b
	if t.begins_with("t:") and n in [JOY_AXIS_TRIGGER_LEFT, JOY_AXIS_TRIGGER_RIGHT]:
		return axis(n, 1.0)
	return null


static func axis(which: int, side: float) -> InputEventJoypadMotion:
	var m := InputEventJoypadMotion.new()
	m.device = -1
	m.axis = which as JoyAxis
	m.axis_value = side
	return m


static func text(t: String) -> String:
	return NAMES.get(t, "Button %s" % t.substr(2) if t != "" else "")
