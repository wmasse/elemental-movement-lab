extends CanvasLayer
## Everything a player sees during a 1v1 / 2v2 match. The mode makes it:
##
##     var hud = load("res://scripts/ui/match/match_hud.gd").new()
##     add_child(hud)
##     hud.setup(self)
##     hud.event("out", {...})
##
## It only reads the mode and never changes the game; what it reads and the events it gets are listed at the
## top of scripts/modes/inkshot.gd. state.gd is the only file here that knows those names.
##
## THE LOOK is "Wash" (paper, brush marks, round faces): look_b.gd draws it, on top of look.gd (the aim, the
## marks in the world, what the scoreboard holds). Its COLOURS: schemes.gd. Type and motion: kit.gd. Also
## icons.gd and portraits.gd.
##
## COST: a canvas for each thing that changes at its own pace (CANVASES). Only the aim and the marks in the
## world are drawn every frame; the others 25 times a second at most, when something on them has changed, and
## every frame only while they move.
## SIZE: units of 1/720 of the height, times the setting "ui_scale" if there is one. On a very wide
## screen the corners move in, so that nothing is out at the edge of sight.

const Kit = preload("res://scripts/ui/match/kit.gd")
const State = preload("res://scripts/ui/match/state.gd")
const Portraits = preload("res://scripts/ui/match/portraits.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const Schemes = preload("res://scripts/ui/match/schemes.gd")
const Look = preload("res://scripts/ui/match/look_b.gd")
const CANVASES := ["world", "aim", "energy", "foot", "kit", "gun", "top", "feed", "big"]      # back to front
const EVERY := 0.04                # s between two looks at whether a canvas must be drawn again
const WIDEST := 1500.0             # units from corner to corner

var mode
var st: RefCounted
var look
var portraits
var held := false                  # the scoreboard is held open
var roster := 0.0                  # units the list of who is online takes in the top right corner
var frame_usec := 0                # what the last frame cost here (tools/match_ui_capture.gd)

var parts := {}                    # the same, by part
var _layers := {}                  # name -> Control
var _keys := {}                    # name -> what it showed when last drawn
var _old_hud
var _stamp := -1                   # the colours it was drawn in
var _draw_usec := 0
var _wait := 0.0
var _drawn := {}


func setup(m) -> void:
	mode = m
	layer = 5
	process_mode = Node.PROCESS_MODE_ALWAYS      # other colours chosen in the pause menu show at once
	Kit.fonts()
	st = State.new()
	st.mode = m
	portraits = Portraits.new()
	add_child(portraits)
	for n in CANVASES:
		var c := Control.new()
		c.name = n
		c.set_anchors_preset(Control.PRESET_FULL_RECT)
		c.mouse_filter = Control.MOUSE_FILTER_IGNORE
		c.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS
		c.draw.connect(_paint.bind(n))
		add_child(c)
		_layers[n] = c
	look = Look.new()
	look.st = st
	look.portraits = portraits
	look.hud = self
	for id in preload("res://scripts/weapons/arsenal.gd").LIST:
		portraits.gun(id)              # so that no gun is without its picture when it is first taken
	var ults = m.player.get("ult") if m.get("player") != null else null
	if ults != null and ults.has_method("has_ult"):
		for el in preload("res://scripts/ui/match/icons.gd").KITS:
			ults.has_ult(el)           # loads it: here, and not in the first frame that asks


func event(what: String, data := {}) -> void:
	st.event(what, data)


## On a controller the scoreboard (held) and the list of controls (a press) have the same button unless the
## player has changed it; then that button is the scoreboard's here.
func _same_button() -> bool:
	if not Settings.pad_mode:
		return false
	for t in Settings.pad_slots("scoreboard"):
		if t != "" and t in Settings.pad_slots("toggle_help"):
			return true
	return false


func _exit_tree() -> void:
	if is_instance_valid(_old_hud):
		_old_hud.set("match_mode", false)
		_old_hud.set("help_locked", false)
	if mode != null and is_instance_valid(mode) and mode.link != null and mode.link.net != null and is_instance_valid(mode.link.net.ui) \
			and mode.link.net.ui.get("hide_roster") != null:
		mode.link.net.ui.hide_roster = false


func _process(delta: float) -> void:
	if mode == null or not is_instance_valid(mode) or mode.player == null or not is_instance_valid(mode.player):
		return
	var t0 := Time.get_ticks_usec()
	if get_tree().paused:
		delta = 0.0
		_wait = 0.0
	if _old_hud == null:
		for c in get_tree().current_scene.get_children():
			if c is CanvasLayer and c.get("match_mode") != null:
				_old_hud = c
	_wait -= delta
	var full: bool = _wait <= 0.0 or mode.phase != st.phase or _stamp != Schemes.stamp
	if full:
		_wait = EVERY
		if _old_hud != null:
			_old_hud.match_mode = true
			_old_hud.help_locked = _same_button()
		_quiet_others()
	if _stamp != Schemes.stamp:        # other colours: everything is drawn again
		_stamp = Schemes.stamp
		Kit.sync()
		_keys.clear()
	parts.clear()
	st.pull(delta, full)
	parts["state"] = Time.get_ticks_usec() - t0
	# the names over other players are drawn here, and only where they can be seen
	for id in st.people:
		var b = st.people[id]["body"]
		var pup = b.get("puppet") if b != null and id != st.me else null
		if pup != null and pup.get("tag") != null:
			pup.tag.visible = false
	held = InputMap.has_action("scoreboard") and Input.is_action_pressed("scoreboard")
	_layers["world"].visible = st.phase in ["wait", "play"]
	_layers["aim"].visible = st.phase in ["wait", "play"] and not st.watching
	# before the start and after the end there is one big card, and nothing beside it says the same again
	for n in ["top", "energy", "foot", "kit", "gun"]:
		_layers[n].visible = st.phase in ["wait", "play"]
	look.tick(delta)
	_layers["world"].queue_redraw()
	_layers["aim"].queue_redraw()
	for n in CANVASES:
		if n == "world" or n == "aim":
			continue
		if look.busy(n):
			_layers[n].queue_redraw()
		elif full:
			var key: Array = look.call(n + "_key")
			key.append_array([_layers[n].size, scale_of(_layers[n])])
			if _keys.get(n) != key:
				_keys[n] = key
				_layers[n].queue_redraw()
	frame_usec = Time.get_ticks_usec() - t0 + _draw_usec
	parts["all"] = frame_usec - _draw_usec
	parts.merge(_drawn)                # (drawn in the frame before)
	_drawn.clear()
	_draw_usec = 0


## The countdowns over the chests and the list of who is online are drawn here in a match, not there.
func _quiet_others() -> void:
	var items: Array = mode.chests.items if mode.get("chests") != null else []
	for it in items:
		if it["label"].layers != 0:
			it["label"].layers = 0      # no camera draws it
	var net = mode.link.net if mode.link != null else null
	roster = 0.0
	if net == null or net.ui == null:
		return
	if net.ui.get("hide_roster") != null:
		net.ui.hide_roster = true
	elif net.online:
		roster = 44.0 + 19.0 * net.player_names().size()


func scale_of(c: Control) -> float:
	var ui = Settings.val("ui_scale")
	return maxf(c.size.y / 720.0, 0.5) * (clampf(float(ui), 0.7, 1.4) if ui != null else 1.0)


func _paint(n: String) -> void:
	if look == null or mode == null or mode.player == null:
		return
	var t0 := Time.get_ticks_usec()
	var c: Control = _layers[n]
	var s := scale_of(c)
	look.W = c.size.x / s
	look.H = c.size.y / s
	look.k.use(c, s)
	# the corners: inside a margin, and never farther apart than WIDEST
	look.x0 = maxf((look.W - WIDEST) * 0.5, 0.0) + 24.0
	look.x1 = look.W - look.x0
	look.call("draw_" + n)
	var took := Time.get_ticks_usec() - t0
	_draw_usec += took
	_drawn[n] = took
