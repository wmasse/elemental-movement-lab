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
const Roster = preload("res://scripts/ui/home/roster.gd")
const Fx = preload("res://scripts/fx.gd")

const CHEER := 0.8                 # seconds the tick stays up before the next step
const SKIP_HOLD := 0.55            # seconds to hold the skip key; keep holding for the next one
const PROP_DIST := {"rink": 12.0, "puddle": 5.0}
const PROP_RANGE := 45.0           # a rink or puddle farther away than this counts as gone
## The tutorial's own keys. Put in the InputMap so a controller pass can add buttons to them.
const KEYS := {"tut_skip": KEY_TAB, "tut_play": KEY_ENTER, "tut_again": KEY_BACKSPACE}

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
	checks = Checks.new()
	checks.setup(p)
	panel = Prompt.new()
	panel.t = self
	add_child(panel)
	var maps: Node = main.get_node_or_null("Maps")
	if maps != null and maps.get("_label") != null:
		maps.get("_label").visible = false      # its "next map" note sits where the prompt goes
	begin(element)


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
	if is_finished():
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


func _card_keys() -> void:
	skip_t = 0.0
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
	if action == "move":
		return Settings.key_label("WASD")
	var token := ""
	for row in Settings.ACTIONS:
		if row[0] == action:
			var slots: Array = Settings.slots(action)
			token = slots[0] if slots[0] != "" else slots[1]
			if token == "":
				return "unbound"
	if token == "" and InputMap.has_action(action):
		for ev in InputMap.action_get_events(action):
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
		return Steps.WRONG_ELEMENT % ["el_%d" % (Launch.ORDER.find(w) + 1), w.capitalize()]
	return step()["say"]


func hint() -> String:
	if wrong_element() or step_time < Steps.HINT_AFTER or cheer > 0.0:
		return ""
	return step().get("hint", "")


func hero_name(el := "") -> String:
	return Roster.HEROES[element if el == "" else el]["name"]


## Words for the finish card: [text, text, ...] in reading order.
func card_keys() -> Array:
	return [Steps.COURSE, Steps.NEXT % hero_name(next_element()), Steps.AGAIN]
