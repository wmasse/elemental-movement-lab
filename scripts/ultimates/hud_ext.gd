extends RefCounted
## HUD additions for ultimates, drawn with the HUD's own helpers (same tilt,
## ink, paper and element colours: see the rules at the top of scripts/hud.gd).
## Lives under the energy cells, top-left: the ult meter (key chip, bar, percent / READY /
## countdown). Also adds the ult's line to the controls list.
## Called from hud._draw_hud() as  ext.draw(hud, main_c, acc_c).

const X0 := 108.0                 # left edge, lined up with the energy cells
const Y_ULT := 104.0
const BAR_W := 150.0
const BAR_H := 13.0

var _shown := 0.0                 # smoothed charge
var _ready_t := 0.0               # 0..1 how "ready" the meter looks
var _last_usec := 0
var _help_for := ""


func draw(hud, main_c: Color, acc_c: Color) -> void:
	var p = hud.player
	var sys = p.get("ult")
	if sys == null:
		return
	var now := Time.get_ticks_usec()
	var dt := clampf((now - _last_usec) / 1000000.0, 0.0, 0.1)
	_last_usec = now
	if sys.has_ult():
		_ult(hud, sys, main_c, acc_c, dt)
		_help(hud, sys, p)


func _ult(hud, sys, main_c: Color, acc_c: Color, dt: float) -> void:
	var ink: Color = hud.INK
	var paper: Color = hud.PAPER
	var active: bool = sys.is_active()
	var ready: bool = sys.is_ready()
	var frac: float = sys.time_frac() if active else clampf(sys.charge / 100.0, 0.0, 1.0)
	_shown = frac if active else hud._lazy(_shown, frac, dt, 0.25)
	_ready_t = hud._lazy(_ready_t, 1.0 if (ready or active) else 0.0, dt, 0.2)
	var clock: float = hud.clock
	var ms := Time.get_ticks_msec()
	var pop := clampf(1.0 - (ms - sys.ready_stamp) / 500.0, 0.0, 1.0)
	var gain := clampf(1.0 - (ms - sys.gain_stamp) / 400.0, 0.0, 1.0)

	# key chip: ink when waiting, element colour when it can be pressed
	var chip_fill := ink
	var chip_text := paper
	if ready:
		chip_fill = acc_c.lerp(paper, 0.5 + 0.5 * sin(clock * 7.0))
		chip_text = ink
	var grow := 3.0 * pop
	# the chip is as wide as the key's name, so a rebound key ("Mouse 4", "Tab") can be read
	var cap: String = hud._key("X").get_slice(" / ", 0)
	var cw := maxf(19.0, hud._tw(cap, 12) + 10.0)
	hud._shape(hud._para(X0 - grow, Y_ULT - grow, cw + grow * 2.0, BAR_H + 3.0 + grow * 2.0), chip_fill, 1.8 if ready else 0.0)
	hud._text(Vector2(X0 + cw * 0.5 + 1.5, Y_ULT + 12.5), cap, 12, chip_text, 1)

	# the bar
	var bx := X0 + cw + 8.0
	var bw := BAR_W - (cw - 19.0)      # the words after it stay where they are
	var by := Y_ULT + 1.5
	if _ready_t > 0.02:
		# the misregistered wash only appears once the ult is there to be used
		var wa := 0.85 * _ready_t
		hud._shape(hud._shift(hud._para(bx, by, bw, BAR_H), Vector2(3.5, 3.5)), Color(main_c.r, main_c.g, main_c.b, wa), 0.0)
	hud._shape(hud._para(bx, by, bw, BAR_H), Color(ink.r, ink.g, ink.b, 0.45), 0.0)
	var fill := acc_c.lerp(paper, 0.6 * gain)
	if active:
		fill = paper.lerp(acc_c, 0.5 + 0.5 * sin(clock * 9.0))
	elif ready:
		fill = acc_c.lerp(paper, 0.35 + 0.35 * sin(clock * 7.0))
	if _shown > 0.01:
		hud._shape(hud._para(bx, by, bw * _shown, BAR_H), fill, 0.0)
	hud._shape(hud._para(bx, by, bw, BAR_H), Color(0, 0, 0, 0), 1.8)

	# the words
	var lx := bx + bw + 12.0
	if active:
		hud._text(Vector2(lx, by + 11.5), "%s  %.1f" % [sys.title(), maxf(sys.time_left(), 0.0)], 13, paper, 0, 5.0)
	elif ready:
		hud._text(Vector2(lx, by + 11.5), "%s READY" % sys.title(), 13 + 2.0 * pop, paper, 0, 5.0, null, main_c.darkened(0.45))
	elif sys.note != "" and Time.get_ticks_msec() - sys.note_stamp < 3000:
		hud._text(Vector2(lx, by + 11.5), sys.note, 13, paper, 0, 5.0, null, main_c.darkened(0.45))
	else:
		hud._text(Vector2(lx, by + 11.5), "%d%%" % int(floor(sys.charge)), 13, paper, 0, 5.0)


## Put the ult's line at the end of the element's ability list in the controls panel.
func _help(hud, sys, p) -> void:
	var key: String = p.el_name
	if _help_for == key and not hud.help_lines.is_empty() and hud.help_lines[-1][0] == "X":
		return
	for l in hud.help_lines:
		if l[0] == "X":
			_help_for = key
			return
	var line: String = sys.help()
	if line == "":
		return
	var head := line
	var desc := ""
	var ci := line.find(":")
	if ci >= 0:
		head = line.substr(0, ci).strip_edges()
		desc = line.substr(ci + 1).strip_edges()
	if head.begins_with("X"):
		head = head.substr(1).strip_edges()
	hud.help_lines.append(["X", head, desc])
	_help_for = key
