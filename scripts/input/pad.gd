extends Node
## Everything about a controller that is not a plain button -> action binding:
##   - notices which device was used last (Settings.pad_mode: prompts follow it)
##   - walks the menus with the d-pad and the left stick, with a repeat while held. Menus see
##     ordinary ui_up / ui_down / ui_left / ui_right steps, so one push is one step
##   - A on a text field opens the on-screen keyboard (scripts/ui/home/osk.gd)
##   - rumble on the strong moments: hard landings, launches, the ultimate starting and
##     landing, course gates and the finish (settings: "Vibration" and its strength)
##   - a controller that is unplugged lets go of everything and opens the pause menu
## Added by scripts/ui/home/boot.gd, to the home screen and to the game. A, B and Start are
## handled by the menus themselves; the camera and movement by scripts/player.gd.

const Settings = preload("res://scripts/ui/settings/settings.gd")

const STICK_ON := 0.55             # menu stick: counts as a push above this ...
const STICK_OFF := 0.35            # ... and as let go below this
const REPEAT_WAIT := 0.38          # seconds held before a step repeats
const REPEAT_EVERY := 0.09
const MOUSE_WAKES := 12.0          # pixels of mouse travel that mean "the mouse is in use"
const QUIET_MS := 300              # mouse motion ignored after the cursor is grabbed or freed (it jumps)
const HARD_LANDING := 16.0         # m/s downward; a jump on the flat lands at about 9.5
const DIRS := {JOY_BUTTON_DPAD_UP: "ui_up", JOY_BUTTON_DPAD_DOWN: "ui_down",
	JOY_BUTTON_DPAD_LEFT: "ui_left", JOY_BUTTON_DPAD_RIGHT: "ui_right"}
## What shakes: effect event -> [weak motor, strong motor, seconds].
const RUMBLE := {"slam": [0.25, 0.55, 0.16], "geyser": [0.2, 0.4, 0.2], "blast": [0.2, 0.45, 0.14],
	"ult_on": [0.4, 0.35, 0.3], "ult_impact": [0.45, 0.8, 0.3]}
const LAUNCH := [0.2, 0.35, 0.16]  # any other sudden throw upward (ramps, pads, rockets)
const LAUNCH_UP := 12.0            # ... leaving this fast (m/s; a jump is 9.5)
const LAUNCH_KICK := 10.0          # ... and gaining this much in one tick
const GATE := [0.35, 0.0, 0.07]    # a course gate
const FINISH := [0.5, 0.6, 0.45]   # the finish gate

var main
var device := 0                    # the controller used last
var last_rumble := []              # the last rumble asked for (for tests)

var _stick := Vector2.ZERO
var _stick_dir := ""
var _dpad := ""
var _dir := ""
var _repeat := 0.0
var _root: Node                    # the open menu, or null
var _osk                           # the on-screen keyboard while it is open
var _wait_centre := false          # a stick held while a menu opens does nothing until let go
var _mouse_travel := 0.0
var _mouse_stamp := 0
var _mouse_mode := -1
var _quiet_until := 0
var _body                          # the player whose effects we listen to
var _fall := 0.0
var _was_floor := true
var _vy := 0.0
var _passes := 0                   # course gates passed, last seen
var _result := -100000             # the last finish seen (its time stamp)
var _last_msec := -100000          # when something last shook
var _busy_until := 0               # a heavy shake is running until then: a gate tick waits


## Sees every event before any menu can take it. Kept last in the tree by _ready().
class Watch extends Node:
	var pad
	func _input(e: InputEvent) -> void:
		pad.note(e)


func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	Input.joy_connection_changed.connect(_on_connection)
	if not main.dev:
		Input.ignore_joypad_on_unfocused_application = true
	var w := Watch.new()
	w.name = "PadWatch"
	w.pad = self
	w.process_mode = Node.PROCESS_MODE_ALWAYS
	main.add_child.call_deferred(w)


# ------------------------------------------------------------------ which device

func note(e: InputEvent) -> void:
	if e is InputEventJoypadButton:
		if e.pressed:
			device = e.device
			Settings.pad_mode = true
	elif e is InputEventJoypadMotion:
		if absf(e.axis_value) > 0.4:
			device = e.device
			Settings.pad_mode = true
	elif (e is InputEventKey or e is InputEventMouseButton) and e.pressed:
		Settings.pad_mode = false
	elif e is InputEventMouseMotion and Settings.pad_mode:
		var now := Time.get_ticks_msec()
		if now < _quiet_until or Input.mouse_mode != _mouse_mode:
			return
		if now - _mouse_stamp > 400:
			_mouse_travel = 0.0
		_mouse_stamp = now
		_mouse_travel += e.relative.length()
		if _mouse_travel > MOUSE_WAKES:
			_mouse_travel = 0.0
			Settings.pad_mode = false


func _on_connection(_which: int, connected: bool) -> void:
	if connected:
		return
	# Nothing sends the releases any more: let go of whatever was held.
	_stick = Vector2.ZERO
	_stick_dir = ""
	_dpad = ""
	for act in InputMap.get_actions():
		if not String(act).begins_with("ui_") and Input.get_action_raw_strength(act) > 0.0:
			Input.action_release(act)
	if Settings.pad_mode:
		var menu = main.get_node_or_null("GameMenu")
		if menu != null and menu_root() == null:
			menu.open_menu()
		if Input.get_connected_joypads().is_empty():
			Settings.pad_mode = false


# ------------------------------------------------------------------ menus

## The open menu's controls, or null while the game is being played.
func menu_root() -> Node:
	if keyboard_open():
		return _osk.holder
	var home = main.get_node_or_null("Home")
	if home != null:
		return home.holder
	var menu = main.get_node_or_null("GameMenu")
	if menu != null and menu.open:
		return menu.holder
	var net = main.get("net")
	if net != null and net.get("ui") != null and net.ui.open:
		return net.ui.stage
	return null


func keyboard_open() -> bool:
	return is_instance_valid(_osk) and not _osk.is_queued_for_deletion()


## A on a text field: nothing can be typed with a controller, so bring up the keys.
func _open_keyboard() -> bool:
	var f := get_viewport().gui_get_focus_owner() as LineEdit
	if f == null or keyboard_open() or not f.editable or not f.is_visible_in_tree() or menu_root() == null:
		return false
	var home = main.get_node_or_null("Home")
	_osk = load("res://scripts/ui/home/osk.gd").new()
	_osk.name = "ScreenKeyboard"
	main.add_child(_osk)
	var p = main.get("player")
	var el: String = home.element if home != null else (p.el_name if is_instance_valid(p) else "earth")
	_osk.open_for(f, home.th if home != null else load("res://scripts/ui/home/themes.gd").theme("a"),
		load("res://scripts/hud.gd").EL[el][0], String(f.get_meta("title", "TYPE")))
	return true


func _input(e: InputEvent) -> void:
	if e is InputEventJoypadButton and e.button_index == JOY_BUTTON_A and e.pressed and _open_keyboard():
		get_viewport().set_input_as_handled()
		return
	if e is InputEventJoypadMotion and e.axis in [JOY_AXIS_LEFT_X, JOY_AXIS_LEFT_Y]:
		if e.axis == JOY_AXIS_LEFT_X:
			_stick.x = e.axis_value
		else:
			_stick.y = e.axis_value
		if menu_root() != null:
			get_viewport().set_input_as_handled()
	elif e is InputEventJoypadButton and DIRS.has(e.button_index):
		if e.pressed:
			_dpad = DIRS[e.button_index]
		elif _dpad == DIRS[e.button_index]:
			_dpad = ""
		if menu_root() != null:
			get_viewport().set_input_as_handled()


func _process(delta: float) -> void:
	if Input.mouse_mode != _mouse_mode:
		_mouse_mode = Input.mouse_mode
		_quiet_until = Time.get_ticks_msec() + QUIET_MS
	var root := menu_root()
	var opened := (root != null) != (_root != null)
	_root = root
	if root == null:
		_dir = ""
		if Input.mouse_mode == Input.MOUSE_MODE_HIDDEN and not Settings.pad_mode:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
		return
	if not main.dev:
		# No cursor lying over the menu while it is driven from the controller.
		if Settings.pad_mode and Input.mouse_mode == Input.MOUSE_MODE_VISIBLE:
			Input.mouse_mode = Input.MOUSE_MODE_HIDDEN
		elif not Settings.pad_mode and Input.mouse_mode == Input.MOUSE_MODE_HIDDEN:
			Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	if opened:
		_wait_centre = true
	_read_stick()
	if _wait_centre:
		if _stick_dir != "" or _dpad != "":
			return
		_wait_centre = false
	var dir := _dpad if _dpad != "" else _stick_dir
	if dir == "":
		_dir = ""
		return
	if dir != _dir:
		_dir = dir
		_repeat = REPEAT_WAIT
		_step(dir)
		return
	_repeat -= delta
	if _repeat <= 0.0:
		_repeat = REPEAT_EVERY
		_step(dir)


func _read_stick() -> void:
	var size := maxf(absf(_stick.x), absf(_stick.y))
	if size < STICK_OFF:
		_stick_dir = ""
	elif size > STICK_ON and _stick_dir == "":
		if absf(_stick.x) > absf(_stick.y):
			_stick_dir = "ui_right" if _stick.x > 0.0 else "ui_left"
		else:
			_stick_dir = "ui_down" if _stick.y > 0.0 else "ui_up"


func _step(dir: String) -> void:
	var at := get_viewport().gui_get_focus_owner()
	if at == null or not at.is_visible_in_tree():
		var first := _first(_root)
		if first != null:
			first.grab_focus()
		return
	var e := InputEventAction.new()
	e.action = dir
	e.pressed = true
	get_viewport().push_input(e)


## The first button of a menu, for when nothing has the focus.
func _first(n: Node) -> Control:
	if n is CanvasItem and not n.visible:
		return null
	if n is BaseButton and n.focus_mode == Control.FOCUS_ALL and not n.disabled:
		return n
	for c in n.get_children():
		var hit := _first(c)
		if hit != null:
			return hit
	return null


# ------------------------------------------------------------------ rumble

func rumble(weak: float, strong: float, seconds: float) -> void:
	if not Settings.pad_mode or not Settings.val("pad_vibration"):
		return
	var k := float(Settings.val("pad_rumble"))
	last_rumble = [minf(weak * k, 1.0), minf(strong * k, 1.0), seconds]
	_last_msec = Time.get_ticks_msec()
	if strong > 0.1:
		_busy_until = _last_msec + int(seconds * 1000.0)
	if device in Input.get_connected_joypads():
		Input.start_joy_vibration(device, last_rumble[0], last_rumble[1], seconds)      # does nothing without motors


func _on_fx(what: String, _args: Array) -> void:
	if RUMBLE.has(what):
		var r: Array = RUMBLE[what]
		rumble(r[0], r[1], r[2])


func _physics_process(_delta: float) -> void:
	var p = main.get("player")
	if p == null or not is_instance_valid(p) or get_tree().paused:
		return
	if p != _body:
		_body = p
		p.fx_fired.connect(_on_fx)
	var floor_now: bool = p.is_on_floor()
	if floor_now and not _was_floor and _fall > HARD_LANDING:
		var k := clampf((_fall - HARD_LANDING) / 24.0, 0.0, 1.0)
		rumble(0.15 + 0.15 * k, 0.2 + 0.35 * k, 0.1 + 0.08 * k)
	_was_floor = floor_now
	_fall = -p.velocity.y if not floor_now else 0.0
	var vy: float = p.velocity.y
	if vy > LAUNCH_UP and vy - _vy > LAUNCH_KICK and Time.get_ticks_msec() - _last_msec > 200:
		rumble(LAUNCH[0], LAUNCH[1], LAUNCH[2])
	_vy = vy
	_course()


## Gates and the finish of the time trial (there is none online or in the tutorials).
func _course() -> void:
	var m = main.get("mode")
	if m == null or not is_instance_valid(m) or m.get("passes") == null:
		return
	if m.result_stamp != _result:
		_result = m.result_stamp
		if not m.result.is_empty():
			rumble(FINISH[0], FINISH[1], FINISH[2])
	elif m.passes > _passes and m.result.is_empty() and Time.get_ticks_msec() >= _busy_until:
		rumble(GATE[0], GATE[1], GATE[2])
	_passes = m.passes
