extends Node
## Runs one element's tutorial: shows a step (steps.gd), watches the game (checks.gd), moves on
## when the player has done it. main.gd adds this node at the end of a tutorial launch
## (launch.gd); without it nothing in the game changes.
##
## It plays on the training map (scripts/world/training/world.gd), which has a station for every
## lesson. It never takes control away: no freezing, no locked keys, and nobody is moved in the
## middle of anything. What it does to the game:
##   - a tutorial begins at its first station; falling off the map (or Respawn) puts the player
##     back at the station of the step they are on, with a full bar, at once;
##   - it sets down what "another hero" built for the element-combo step (a rink, a puddle, a
##     ramp, a pillar), so nobody ever has to change element;
##   - it shows the rings of the closing run (line.gd) and fills the ultimate for the last step.
## On any other map (no stations) everything still works, right where the player stands.

signal finished(element: String)

const Launch = preload("res://scripts/tutorial/launch.gd")
const Steps = preload("res://scripts/tutorial/steps.gd")
const Checks = preload("res://scripts/tutorial/checks.gd")
const Line = preload("res://scripts/tutorial/line.gd")
const Prompt = preload("res://scripts/tutorial/panel.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const PadTable = preload("res://scripts/input/pad_table.gd")
const Roster = preload("res://scripts/ui/home/roster.gd")
const Fx = preload("res://scripts/fx.gd")

const CHEER := 0.8                 # seconds the tick stays up before the next step
const SKIP_HOLD := 0.55            # seconds to hold the skip key; keep holding for the next one
const PROP_DIST := {"rink": 12.0, "puddle": 5.0, "ramp": 8.0, "pillar": 14.0}   # maps without a prop spot
const PROP_RANGE := 45.0           # a prop farther away than this counts as gone (maps without a prop spot)
const PILLAR := Vector3(3.2, 13.0, 3.2)   # the pillar to swing from: taller than the kit's own 6 m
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
var world                          # the map, when it has stations; else null
var line                           # line.gd while the closing run is on, else null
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
	world = main.world if main.world != null and main.world.has_method("station") else null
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


## Start (or restart) the tutorial of an element, from its first station.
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
	if world != null:
		if p.structures_root != null:
			Fx.clear_builds(p.structures_root)     # a pillar left at a station would be in the way
		to_station()


func step() -> Dictionary:
	return steps[at] if at < steps.size() else {}


func is_finished() -> bool:
	return at >= steps.size()


## The finish card waits until the last step's ultimate is over.
func card_open() -> bool:
	return is_finished() and (p.ult == null or not p.ult.is_active())


## The hero picked is the hero. Only a developer build can still change element in a game; then
## the tutorial puts its own hero back on the next tick, so this is never true for long.
func wrong_element() -> bool:
	return not is_finished() and p.el_name != element


func _enter(i: int) -> void:
	at = i
	progress = 0.0
	cheer = 0.0
	step_time = 0.0
	target = null
	_look_t = 0.0
	checks.reset()
	if world != null and is_instance_valid(_prop) and _prop.element == "earth" and not _prop.dying:
		_prop.destroy(false)           # done with: it would stand in the way of the closing run
	_prop = null
	_set_line(not is_finished() and step()["need"][0] == "line")
	if world != null and not is_finished():
		p.spawn = world.station(step()["at"])["pos"] + Vector3.UP * p.HALF_HEIGHT
	if _basics > 0 and i == _basics and "done" in results.slice(0, _basics):
		Launch.set_done(Launch.BASICS)
	if is_finished():
		if results.count("done") > results.count("skipped"):
			Launch.set_done(element)
		_sound("tt_finish")
		finished.emit(element)


func _finish_step(skipped: bool) -> void:
	results[at] = "skipped" if skipped else "done"
	if skipped:
		_enter(at + 1)
	else:
		progress = 1.0
		cheer = CHEER
		_sound("tt_gate")


func _sound(what: String) -> void:
	var audio = main.get_node_or_null("Audio")
	if audio != null and audio.has_method("play"):
		audio.play(what)


# ---------------------------------------------------------------- stations

## Put the player at the station of the current step (the last one, once all are done), looking
## at what the step is about.
func to_station() -> void:
	p.respawn()
	p.energy = p.max_energy
	_face_station()


func _face_station() -> void:
	var s: Dictionary = world.station((step() if not is_finished() else steps[-1])["at"])
	var d: Vector3 = s["look"] - s["pos"] - Vector3.UP * 1.6
	p.yaw = atan2(-d.x, -d.z)
	p.pitch = atan2(d.y, Vector2(d.x, d.z).length()) - 0.06
	if line != null:
		line.restart(p.global_position)


## Off the edge: straight back to the station. Respawn leads there too, and turns you the right way.
func _watch_fall() -> void:
	if world == null:
		return
	if p.global_position.y < world.fall_y():
		to_station()
	elif Input.is_action_just_pressed("respawn"):
		p.energy = p.max_energy
		_face_station()


func _set_line(on: bool) -> void:
	if line != null:
		line.queue_free()
		line = null
	if on:
		line = Line.new()
		main.add_child(line)
		line.setup(world.line_points() if world != null else _loose_line(), p.global_position)
	checks.line = line


## Five rings ahead of the player, for a map without a line of its own.
func _loose_line() -> Array:
	var out: Array = []
	for i in 5:
		out.append(p.global_position + p.flat_forward() * (14.0 + 16.0 * i) + Vector3.UP * (3.0 + 2.0 * (i % 2)))
	return out


# ---------------------------------------------------------------- every tick

func _physics_process(delta: float) -> void:
	if p == null or p.el == null:
		return
	_watch_fall()
	checks.tick(delta)
	if line != null and cheer <= 0.0 and line.tick(p.global_position) and line.next() != null:
		_sound("tt_gate")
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
	if wrong_element():
		p.set_element(element)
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
## cast. Everything else still plays. Repeated every tick because closing the pause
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


## Keep the step's prop standing while the step is on (ice melts away, puddles dry up). On the
## training map it has its own spot; elsewhere it goes on the ground ahead.
func _keep_prop(kind: String) -> void:
	if kind == "":
		_prop = null
		return
	if _usable(_prop, kind):
		return
	_prop = null
	if world != null:
		_clear_spot(kind)
		_prop = _make_prop(kind, world.prop_spot(), Vector3.BACK)
		return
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
		_prop = _make_prop(kind, hit.position, dir)
		return


## Anything of the same kind of trouble lying on the spot goes first: a puddle needs bare stone.
func _clear_spot(_kind: String) -> void:
	for s in p.structures_root.get_children():
		if s.has_method("destroy") and not s.dying and s.element != "earth" \
				and s.global_position.distance_to(world.prop_spot()) < s.reach + 4.0:
			s.queue_free()


## Build a prop on the ground at `at`. `dir` is the way a ramp climbs.
func _make_prop(kind: String, at: Vector3, dir: Vector3) -> Node3D:
	var root: Node3D = p.structures_root
	match kind:
		"rink":
			return Fx.disc_structure(root, at + Vector3.UP * 0.04, 7.0, 0.1, "ice", 30.0, "sheet")
		"puddle":
			return Fx.puddle(root, at, 4.2)
		"pillar":
			var top := at + Vector3.UP * PILLAR.y * 0.5
			var s = Fx.box_structure(root, Transform3D(Basis.IDENTITY, top - Vector3.UP * PILLAR.y), PILLAR, "earth", 9999.0, -1.0, "pillar")
			Fx.rise(s, top, 0.5)
			return s
		"ramp":                     # the same ramp the earth kit raises
			var bs := Basis.looking_at(dir, Vector3.UP) * Basis(Vector3.RIGHT, deg_to_rad(24.0))
			var c := at - dir * 4.5 + bs * Vector3.FORWARD * 5.0 - bs.y * 0.3 - Vector3.UP * 0.15
			var s = Fx.box_structure(root, Transform3D(bs, c - Vector3.UP * 3.0), Vector3(4.5, 0.6, 10.0), "earth", 9999.0, -1.0, "ramp")
			Fx.rise(s, c, 0.3)
			return s
	return null


func _usable(s, kind: String) -> bool:
	if s == null or not is_instance_valid(s) or not s.has_method("destroy") or s.dying:
		return false
	if s.global_position.distance_to(world.prop_spot() if world != null else p.global_position) > (12.0 if world != null else PROP_RANGE):
		return false
	match kind:
		"rink":
			return s.element == "ice" and s.kind == "sheet"
		"puddle":
			return s.element == "water"
	return s.element == "earth" and s.kind == kind


func _marker(kind: String):
	# First the way to the place, then what to do there.
	if world != null and kind != "ring" and p.is_on_floor():
		var s: Dictionary = world.station(step()["at"])
		if p.global_position.distance_to(s["pos"]) > s["r"] and not (is_instance_valid(_prop)
				and p.global_position.distance_to(_prop.global_position) < s["r"]):
			return s["pos"] + Vector3.UP * 1.2
	match kind:
		"ring":
			return line.next() if line != null else null
		"prop":
			if not is_instance_valid(_prop):
				return null
			return _prop.global_position + Vector3.UP * (PILLAR.y * 0.35 if _prop.kind == "pillar" else 0.0)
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


## The prompt for right now.
func say() -> String:
	return _words("say")


## A step's line, or its "pad_" version while a controller is in use and there is one.
func _words(which: String) -> String:
	var plain := String(step().get(which, ""))
	var text := String(step().get("pad_" + which, plain)) if Settings.pad_mode else plain
	if text.contains("{respawn}") and key_text("respawn") == "unbound":
		text = text.replace("{respawn}", "A fall")     # no button for it: falling does the same
	return text


func hint() -> String:
	if step_time < Steps.HINT_AFTER or cheer > 0.0:
		return ""
	return _words("hint")


func hero_name(el := "") -> String:
	return Roster.HEROES[element if el == "" else el]["name"]


## Words for the finish card: [text, text, ...] in reading order.
func card_keys() -> Array:
	return [Steps.COURSE, Steps.NEXT % hero_name(next_element()), Steps.AGAIN]
