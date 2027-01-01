extends Node
## Runs one element's tutorial: shows a step (steps.gd), watches the game (checks.gd), moves on
## when the player has done it. main.gd adds this node at the end of a tutorial launch
## (launch.gd); without it nothing in the game changes.
##
## It never takes control away: no freezing, no locked keys, no teleporting. All it does to the
## game is fill the ultimate for the last step and put down a rink or a puddle when a step
## needs one and there is none.

signal step_done(index: int, skipped: bool)
signal finished(element: String)

const Launch = preload("res://scripts/tutorial/launch.gd")
const Steps = preload("res://scripts/tutorial/steps.gd")
const Checks = preload("res://scripts/tutorial/checks.gd")
const Prompt = preload("res://scripts/tutorial/panel.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const PadTable = preload("res://scripts/input/pad_table.gd")
const Roster = preload("res://scripts/ui/home/roster.gd")
const Fx = preload("res://scripts/fx.gd")

const CHEER := 0.8                 # seconds the tick stays up before the next step
const SKIP_HOLD := 0.55            # seconds to hold the skip key; keep holding for the next one
const PROP_DIST := {"rink": 12.0, "puddle": 5.0}
const PROP_RANGE := 45.0           # a rink or puddle farther away than this counts as gone
## The tutorial's own keys and controller buttons (View, Y, X). They share buttons with the
## game: see _ready() for View and _card_buttons() for Y and X.
const KEYS := {"tut_skip": KEY_TAB, "tut_play": KEY_ENTER, "tut_again": KEY_BACKSPACE}
const BUTTONS := {"tut_skip": "j:4", "tut_play": "j:3", "tut_again": "j:2"}
const CARD_WAIT := 0.4             # the card must be up this long before it listens: nobody
                                   # leaves by mashing the button that ended an ultimate

var main
var element := "earth"

# ---- state, read by the panel ----
var steps: Array = []
var at := 0                        # current step; steps.size() = the finish card
var results: Array = []            # per step: "" not yet, "done", "skipped"
var progress := 0.0                # 0..1 within the step
var cheer := 0.0                   # > 0 while a finished step is still shown
var skip_t := 0.0                  # 0..1 of the skip hold
var step_time := 0.0
var target = null                  # Vector3 the marker points at, or null

var p
var checks
var panel
var _prop: Node3D
var _look_t := 0.0
var _basics := 0                   # how many of the steps are the shared basics
var _need_release := false         # the key that closed something must be let go first
var _card_age := 0.0               # seconds the finish card has been up
var _took_buttons := false         # the card has Y, X and View to itself


func _ready() -> void:
	p = main.player
	if main.dev:
		Launch.use_dev_file()
	for act in KEYS:
		if not InputMap.has_action(act):
			InputMap.add_action(act)
			var ev := InputEventKey.new()
			ev.physical_keycode = KEYS[act]
			InputMap.action_add_event(act, ev)
			InputMap.action_add_event(act, PadTable.event(BUTTONS[act]))
	# There is no run to restart here, but the sound and the ultimates listen for that button
	# (View, Backspace) too. The time trial makes the action again with the next normal game.
	if InputMap.has_action("restart_run"):
		InputMap.erase_action("restart_run")
	checks = Checks.new()
	checks.setup(p)
	panel = Prompt.new()
	panel.t = self
	add_child(panel)
	var maps: Node = main.get_node_or_null("Maps")
	if maps != null and maps.get("_label") != null:
		maps.get("_label").visible = false      # its "next map" note sits where the prompt goes
	begin(element)


func _exit_tree() -> void:
	_card_buttons(false)


## M is "next map" in the normal game. Here it would throw the tutorial away, so it does nothing.
## (This node comes after Maps in the tree, so it gets the key first.)
func _unhandled_key_input(event: InputEvent) -> void:
	if event is InputEventKey and event.physical_keycode == KEY_M:
		get_viewport().set_input_as_handled()


## Start (or restart) the tutorial of an element, right where the player is.
func begin(el: String, with_basics = null) -> void:
	element = el
	var basics: bool = with_basics if with_basics != null else not Launch.is_done(Launch.BASICS)
	_basics = Steps.BASICS.size() if basics else 0
	steps = Steps.of(el, basics)
	results.clear()
	for s in steps:
		results.append("")
	if p.el_name != el:
		p.set_element(el)
	p.energy = p.max_energy
	if p.ult != null and not p.ult.is_active():
		p.ult.charge = 0.0
	_enter(0)


func step() -> Dictionary:
	return steps[at] if at < steps.size() else {}


func is_finished() -> bool:
	return at >= steps.size()


## The finish card waits until the last step's ultimate is over.
func card_open() -> bool:
	return is_finished() and (p.ult == null or not p.ult.is_active())


## The element the current step is played with.
func wanted_element() -> String:
	return String(step().get("el", element))


func wrong_element() -> bool:
	var w := wanted_element()
	return not is_finished() and w != "any" and p.el_name != w


func _enter(i: int) -> void:
	at = i
	progress = 0.0
	cheer = 0.0
	step_time = 0.0
	target = null
	_look_t = 0.0
	checks.reset()
	if _basics > 0 and i == _basics and "done" in results.slice(0, _basics):
		Launch.set_done(Launch.BASICS)
	if is_finished():
		if results.count("done") > results.count("skipped"):
			Launch.set_done(element)
		_sound("tt_finish")
		finished.emit(element)


func _finish_step(skipped: bool) -> void:
	results[at] = "skipped" if skipped else "done"
	var i := at
	if skipped:
		_enter(at + 1)
	else:
		progress = 1.0
		cheer = CHEER
		_sound("tt_gate")
	step_done.emit(i, skipped)


func _sound(what: String) -> void:
	var audio = main.get_node_or_null("Audio")
	if audio != null and audio.has_method("play"):
		audio.play(what)


# ---------------------------------------------------------------- every tick

func _physics_process(delta: float) -> void:
	if p == null or p.el == null:
		return
	checks.tick(delta)
	_no_pickups()
	if _need_release:
		_need_release = Input.is_action_pressed("tut_skip")
	_card_age = _card_age + delta if card_open() else 0.0
	_card_buttons(card_open())
	if is_finished():
		skip_t = 0.0
		if _card_age > CARD_WAIT:
			_card_keys()
		return
	if cheer > 0.0:
		cheer -= delta
		if cheer <= 0.0:
			_enter(at + 1)
		return
	step_time += delta
	if _skipping(delta):
		_finish_step(true)
		return
	var s := step()
	if s.get("charge", false) and p.ult != null and not p.ult.is_active() and not checks.seen.has("ult"):
		p.ult.charge = 100.0
	_look_t -= delta
	if _look_t <= 0.0:
		_look_t = 0.2
		_keep_prop(String(s.get("prop", "")))
		target = _marker(String(s.get("mark", "")))
	progress = checks.value(s["need"])
	if progress >= 1.0:
		_finish_step(false)


func _skipping(delta: float) -> bool:
	if _need_release or not Input.is_action_pressed("tut_skip"):
		skip_t = 0.0
		return false
	skip_t += delta / SKIP_HOLD
	if skip_t < 1.0:
		return false
	skip_t = 0.0
	# Holding on skips the next step too, but never runs on into the finish card.
	_need_release = at + 1 >= steps.size()
	return true


## While the card is up its buttons belong to it alone: Y must not also fire the ultimate, nor X
## clear the builds. Everything else still plays. Repeated every tick because closing the pause
## menu or changing a button in the settings puts the events back.
func _card_buttons(take: bool) -> void:
	if take:
		_took_buttons = true
		for row in PadTable.ACTIONS:
			if not InputMap.has_action(row[0]):
				continue
			for ev in InputMap.action_get_events(row[0]):
				if ev is InputEventJoypadButton and PadTable.token(ev) in BUTTONS.values():
					InputMap.action_erase_event(row[0], ev)
	elif _took_buttons:
		_took_buttons = false
		Settings.learn_defaults()      # puts every controller button back


func _card_keys() -> void:
	if Input.is_action_just_pressed("tut_play"):
		Launch.to_course(get_tree())
	elif Input.is_action_just_pressed("tut_again"):
		begin(element, false)
	elif Input.is_action_just_pressed("tut_skip") and not _need_release:
		_need_release = true
		var nxt := next_element()
		Settings.put("element", nxt)
		begin(nxt)


## The next hero whose tutorial has not been done, else simply the next one.
func next_element() -> String:
	var i := Launch.ORDER.find(element)
	for k in range(1, 5):
		var el: String = Launch.ORDER[(i + k) % 5]
		if not Launch.is_done(el):
			return el
	return Launch.ORDER[(i + 1) % 5]


# ---------------------------------------------------------------- the world

## Pickups are for the time trial: they would hand out energy and charge in the middle of a step.
func _no_pickups() -> void:
	if p.ult != null and is_instance_valid(p.ult.pickups):
		p.ult.pickups.queue_free()
		p.ult.pickups = null


## Keep a rink / puddle within reach while a step needs one (they melt away by themselves).
func _keep_prop(kind: String) -> void:
	if kind == "":
		_prop = null
		return
	if _usable(_prop, kind):
		return
	_prop = null
	var best := PROP_RANGE
	for s in p.structures_root.get_children():
		if _usable(s, kind):
			var d: float = s.global_position.distance_to(p.global_position)
			if d < best:
				best = d
				_prop = s
	if _prop != null or not p.is_on_floor():
		return
	# None left: put one on the ground ahead, turning away from whatever is in the way.
	for turn in [0.0, 0.5, -0.5, 1.0, -1.0, 1.6, -1.6, 2.4, -2.4, PI]:
		var dir: Vector3 = p.flat_forward().rotated(Vector3.UP, turn)
		var there: Vector3 = p.global_position + dir * float(PROP_DIST[kind])
		if not p.ray(p.global_position, there).is_empty():
			continue
		var hit: Dictionary = p.ray(there + Vector3.UP * 2.0, there + Vector3.DOWN * 6.0)
		if hit.is_empty() or hit.normal.y < 0.95 or hit.collider.is_in_group("structure"):
			continue
		if kind == "rink":
			_prop = Fx.disc_structure(p.structures_root, hit.position + Vector3.UP * 0.04, 7.0, 0.1, "ice", 30.0, "sheet")
		else:
			_prop = Fx.puddle(p.structures_root, hit.position)
		return


func _usable(s, kind: String) -> bool:
	if s == null or not is_instance_valid(s) or not s.has_method("destroy") or s.dying:
		return false
	if s.global_position.distance_to(p.global_position) > PROP_RANGE:
		return false
	return (s.element == "ice" and s.kind == "sheet") if kind == "rink" else s.element == "water"


func _marker(kind: String):
	match kind:
		"prop":
			return _prop.global_position if is_instance_valid(_prop) else null
		"anchor":
			if p.el.has_method("_find_anchor") and p.el.get("mode") == 0:
				var found: Dictionary = p.el._find_anchor(true)
				return found.pos if found.ok else _rock_around()
	return null


## Nothing to swing from straight ahead: the rock in tendril reach that needs the least turning,
## or, out in the open, the tall rock to run toward.
func _rock_around():
	var from: Vector3 = p.global_position + Vector3.UP * 0.5
	for reach in [float(p.el.get("tendril_range")) - 4.0, 120.0]:
		for turn in [0.0, 0.3, -0.3, 0.6, -0.6, 1.0, -1.0, 1.4, -1.4, 1.9, -1.9, 2.4, -2.4, PI]:
			var flat: Vector3 = p.flat_forward().rotated(Vector3.UP, turn)
			for rise in [0.6, 0.4, 0.25, 0.14]:
				var hit: Dictionary = p.ray(from, from + (flat * cos(rise) + Vector3.UP * sin(rise)) * reach)
				if not hit.is_empty() and hit.position.y > from.y + 4.0:
					return hit.position
	return null


# ---------------------------------------------------------------- words

## Text for a key cap: what the player has bound to an action right now.
static func key_text(action: String) -> String:
	if action == "el_cycle":
		return Settings.key_label("1-5")
	if Settings.pad_mode:
		return PadTable.text(BUTTONS[action]) if BUTTONS.has(action) else Settings.cap_text(action)
	if action in ["move", "look"]:
		return Settings.cap_text(action)
	var token := ""
	for row in Settings.ACTIONS:
		if row[0] == action:
			var slots: Array = Settings.slots(action)
			token = slots[0] if slots[0] != "" else slots[1]
			if token == "":
				return "unbound"
	if token == "" and InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
			if not ev is InputEventKey and not ev is InputEventMouseButton:
				continue
			token = Settings.token(ev)
			if token == "":
				return ev.as_text()
			break
	var text := Settings.token_text(token)
	return Settings.HUD_SHORT.get(text, text)


## The prompt for right now: the step's, or the way back to the right element.
func say() -> String:
	if wrong_element():
		var w := wanted_element()
		var act := "el_%d" % (Launch.ORDER.find(w) + 1)
		if _cycles("{%s}" % act):
			return Steps.WRONG_ELEMENT_PAD % w.capitalize()
		return Steps.WRONG_ELEMENT % [act, w.capitalize()]
	return _words("say")


## A step's line; its "pad_" version while a controller is in use, unless that version is about
## cycling through the elements and the player has given the element a button of its own.
func _words(which: String) -> String:
	var plain := String(step().get(which, ""))
	var other := String(step().get("pad_" + which, ""))
	if other == "" or not Settings.pad_mode or (other.contains("{el_cycle}") and not _cycles(plain)):
		return plain
	return other


## True if a line names an element key that has no button on the controller in use.
func _cycles(text: String) -> bool:
	if Settings.pad_mode:
		for i in range(1, 6):
			if text.contains("{el_%d}" % i) and Settings.pad_text("el_%d" % i) == "unbound":
				return true
	return false


func hint() -> String:
	if wrong_element() or step_time < Steps.HINT_AFTER or cheer > 0.0:
		return ""
	return _words("hint")


func hero_name(el := "") -> String:
	return Roster.HEROES[element if el == "" else el]["name"]


## Words for the finish card: [text, text, ...] in reading order.
func card_keys() -> Array:
	return [Steps.COURSE, Steps.NEXT % hero_name(next_element()), Steps.AGAIN]
