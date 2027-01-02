extends CanvasLayer
## Multiplayer screen furniture, in the HUD's Line & Wash language (see scripts/hud.gd):
##   - the PLAY TOGETHER menu: solo / host / join, your name, games found on the network.
##     Shown at launch and toggled with F1. While it is open the game keeps running (you keep
##     falling, sliding, being carried: other players never see you hang in the air) but the
##     keyboard and mouse go to the menu only.
##   - a small plate in the top-right corner listing who is in the game
##   - short notices in the middle of the screen ("Ana joined", "The host left")
## Everything is laid out in 720p design units and scaled to the window, like the HUD.

const Kit = preload("res://scripts/ui/home/kit.gd")
const Hud = preload("res://scripts/hud.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const Boot = preload("res://scripts/ui/home/boot.gd")
const Updater = preload("res://scripts/update/updater.gd")
const Invites = preload("res://scripts/invite/invites.gd")
const Code = preload("res://scripts/invite/code.gd")
const INK: Color = Hud.INK
const PAPER: Color = Hud.PAPER
const PAPER_DIM: Color = Hud.PAPER_DIM
const BAD: Color = Hud.BAD
const SKEW: float = Hud.SKEW
const PANEL_W := 560.0
const PANEL_H := 492.0

var net
var open := false
var s := 1.0
var W := 1280.0
var font: Font
var canvas: Control          # hand-drawn plates
var stage: Control           # scaled holder for the real controls
var offline_box: Control
var online_box: Control
var name_edit: LineEdit
var port_edit: LineEdit
var addr_edit: LineEdit
var found_box: Control
var found_label: Label
var status: Label
var update_btn: Button       # beside the status, after a join failed over the version
var _offer_update := false
var online_title: Label
var online_lines: Label
var teams_box: Control
var _teams_key := ""
var invite_box: Control      # hosting: the invite link and the friends who are in the game now
var _invite_key := ""
var leave_btn: Button
var hide_roster := false      # a match shows the players itself (scripts/ui/match/match_hud.gd)
var toast := ""
var toast_until := 0.0
var toast_t := 0.0
var _error := ""
var _pad_shown := false       # the device the hints were drawn for
var _fps_shown := false       # the frame rate counter has the top-right corner
var _held_events := {}       # action -> its keys / buttons, taken away while the menu is open


func _ready() -> void:
	layer = 5
	var sf := SystemFont.new()
	sf.font_names = PackedStringArray(["Bahnschrift", "Segoe UI Semibold", "Segoe UI", "Arial"])
	sf.font_weight = 700
	sf.antialiasing = TextServer.FONT_ANTIALIASING_GRAY
	sf.multichannel_signed_distance_field = false
	font = sf

	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	canvas.draw.connect(_draw)
	add_child(canvas)

	stage = Control.new()
	stage.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.visible = false
	add_child(stage)
	_build_menu()

	net.changed.connect(_refresh)
	net.notice.connect(_on_notice)
	net.wrong_version.connect(_on_wrong_version)


# ---------------------------------------------------------------- menu construction

func _box(bg: Color, border := 2.0, skew := 0.0) -> StyleBoxFlat:
	var b := StyleBoxFlat.new()
	b.bg_color = bg
	b.border_color = INK
	b.set_border_width_all(int(border))
	b.skew = Vector2(skew, 0)
	b.anti_aliasing = true
	b.content_margin_left = 12
	b.content_margin_right = 12
	b.content_margin_top = 4
	b.content_margin_bottom = 4
	return b


func _label(parent: Control, text: String, size: int, pos: Vector2, col := INK, width := 0.0) -> Label:
	var l := Label.new()
	l.text = text
	l.position = pos
	l.add_theme_font_override("font", font)
	l.add_theme_font_size_override("font_size", size)
	l.add_theme_color_override("font_color", col)
	l.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if width > 0.0:
		l.size = Vector2(width, 0)
		l.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	parent.add_child(l)
	return l


func _button(parent: Control, text: String, pos: Vector2, size: Vector2, fn: Callable, font_size := 20) -> Button:
	var b := Button.new()
	b.text = text
	b.position = pos
	b.size = size
	b.focus_mode = Control.FOCUS_ALL          # arrows and a controller can walk this menu
	b.clip_text = true
	b.add_theme_font_override("font", font)
	b.add_theme_font_size_override("font_size", font_size)
	b.add_theme_stylebox_override("normal", _box(PAPER, 2.0, SKEW))
	b.add_theme_stylebox_override("hover", _box(Color(1.0, 0.84, 0.28), 2.0, SKEW))
	b.add_theme_stylebox_override("pressed", _box(INK, 2.0, SKEW))
	b.add_theme_stylebox_override("disabled", _box(PAPER_DIM, 2.0, SKEW))
	b.add_theme_stylebox_override("focus", _box(Color(1.0, 0.84, 0.28), 3.0, SKEW))
	for c in ["font_color", "font_hover_color", "font_focus_color"]:
		b.add_theme_color_override(c, INK)
	b.add_theme_color_override("font_pressed_color", PAPER)
	b.add_theme_color_override("font_hover_pressed_color", PAPER)
	b.pressed.connect(fn)
	parent.add_child(b)
	return b


func _edit(parent: Control, text: String, hint: String, pos: Vector2, size: Vector2, max_len: int) -> LineEdit:
	var e := LineEdit.new()
	e.text = text
	e.placeholder_text = hint
	e.position = pos
	e.size = size
	e.max_length = max_len
	e.context_menu_enabled = false
	e.add_theme_font_override("font", font)
	e.add_theme_font_size_override("font_size", 17)
	e.add_theme_stylebox_override("normal", _box(Color(1, 1, 1, 0.75), 2.0))
	e.add_theme_stylebox_override("focus", _box(Color(1, 1, 1, 1.0), 3.0))
	e.add_theme_color_override("font_color", INK)
	e.add_theme_color_override("font_placeholder_color", Color(INK.r, INK.g, INK.b, 0.45))
	e.add_theme_color_override("caret_color", INK)
	e.add_theme_color_override("selection_color", Color(1.0, 0.84, 0.28))
	e.add_theme_color_override("font_selected_color", INK)
	parent.add_child(e)
	return e


func _build_menu() -> void:
	# Coordinates are relative to the panel's top-left corner.
	offline_box = Control.new()
	offline_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(offline_box)
	_label(offline_box, "PLAY TOGETHER", 34, Vector2(34, 18))
	_label(offline_box, "One player hosts and sends an invite. Everyone else clicks it, or pastes it here.", 14, Vector2(36, 62),
		Color(INK.r, INK.g, INK.b, 0.7))

	_label(offline_box, "YOUR NAME", 13, Vector2(36, 101))
	name_edit = _edit(offline_box, net.my_name, "Player", Vector2(140, 94), Vector2(220, 32), 16)
	name_edit.set_meta("title", "YOUR NAME")      # shown on the on-screen keyboard
	name_edit.text_changed.connect(func(_t): _take_name())

	_button(offline_box, "PLAY SOLO", Vector2(36, 142), Vector2(210, 40), _on_solo)
	_label(offline_box, "Just you. Nothing is shared.", 13, Vector2(264, 153), Color(INK.r, INK.g, INK.b, 0.6))

	_button(offline_box, "HOST A GAME", Vector2(36, 194), Vector2(210, 40), _on_host)
	_label(offline_box, "PORT", 13, Vector2(264, 206))
	port_edit = _edit(offline_box, str(net.port), str(net.DEFAULT_PORT), Vector2(310, 198), Vector2(92, 32), 5)
	port_edit.set_meta("title", "PORT")

	_button(offline_box, "JOIN", Vector2(36, 246), Vector2(110, 40), _on_join)
	addr_edit = _edit(offline_box, "", "paste an invite here", Vector2(164, 250), Vector2(346, 32), 200)
	addr_edit.set_meta("title", "INVITE OR ADDRESS")
	addr_edit.text_submitted.connect(func(_t): _on_join())

	found_label = _label(offline_box, "GAMES ON YOUR NETWORK", 13, Vector2(36, 304))
	found_box = Control.new()
	found_box.position = Vector2(36, 326)
	found_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	offline_box.add_child(found_box)

	status = _label(offline_box, "", 14, Vector2(36, 428), BAD.darkened(0.2), 490.0)
	update_btn = _button(offline_box, "UPDATE", Vector2(366, 424), Vector2(144, 36), _on_update, 18)
	update_btn.visible = false

	online_box = Control.new()
	online_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	stage.add_child(online_box)
	online_title = _label(online_box, "HOSTING", 34, Vector2(34, 18))
	online_lines = _label(online_box, "", 15, Vector2(36, 70), INK, 490.0)
	_button(online_box, "BACK TO THE GAME", Vector2(36, 430), Vector2(230, 40), close_menu)
	teams_box = Control.new()
	teams_box.position = Vector2(36, 300)
	teams_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	online_box.add_child(teams_box)
	invite_box = Control.new()
	invite_box.position = Vector2(36, 66)
	invite_box.mouse_filter = Control.MOUSE_FILTER_IGNORE
	online_box.add_child(invite_box)
	Invites.of(net.get_tree()).changed.connect(_refresh)
	leave_btn = _button(online_box, "LEAVE", Vector2(290, 430), Vector2(200, 40), _on_leave)


# ---------------------------------------------------------------- open / close

func open_menu() -> void:
	if open:
		return
	if net._tutorial_says_no():
		return            # the notice says why (scripts/net/net.gd, in_tutorial)
	open = true
	stage.visible = true
	_error = ""
	_block_input(true)
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP   # clicks beside the buttons stay in the menu
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	_refresh()
	_pad_focus()


## With a controller something must always be highlighted.
func _pad_focus() -> void:
	var f := get_viewport().gui_get_focus_owner()
	var pad = net.main.get_node_or_null("Pad")
	if pad != null and pad.keyboard_open() and name_edit.is_visible_in_tree():
		return      # typing on the on-screen keyboard: leave the focus on its keys
	if not open or not Settings.pad_mode or (f != null and stage.is_ancestor_of(f) and f.is_visible_in_tree()):
		return
	for b in (online_box if online_box.visible else offline_box).get_children():
		if b is Button:
			b.grab_focus()
			return


func close_menu() -> void:
	if not open:
		return
	open = false
	stage.visible = false
	net.listen_for_games(false)
	var f := get_viewport().gui_get_focus_owner()
	if f != null:
		f.release_focus()
	_block_input(false)
	canvas.mouse_filter = Control.MOUSE_FILTER_IGNORE
	if not net.main.dev:
		Input.mouse_mode = Input.MOUSE_MODE_CAPTURED
	canvas.queue_redraw()


## Typing an address must not move the character, switch element, cast or restart the run.
## The character is NOT frozen (it would hang in mid-air on everyone's screen, and a piece
## rising under it would pass through it): instead every game action loses its keys and
## buttons while the menu is open, and gets them back when it closes.
func _block_input(on: bool) -> void:
	if on:
		if not _held_events.is_empty():
			return
		for act in InputMap.get_actions():
			if String(act).begins_with("ui_"):
				continue
			_held_events[act] = InputMap.action_get_events(act)
			InputMap.action_erase_events(act)
			if Input.get_action_raw_strength(act) > 0.0:      # also a stick resting inside its dead zone
				Input.action_release(act)
	else:
		for act in _held_events:
			if not InputMap.has_action(act):
				continue
			for ev in _held_events[act]:
				if not InputMap.action_has_event(act, ev):
					InputMap.action_add_event(act, ev)
		_held_events.clear()


func _exit_tree() -> void:
	_block_input(false)   # the scene can be reloaded (map change) while the menu is open


func _input(e: InputEvent) -> void:
	if open and e is InputEventJoypadButton and e.pressed and e.button_index in [JOY_BUTTON_B, JOY_BUTTON_START]:
		close_menu()
		get_viewport().set_input_as_handled()
		return
	if e is InputEventKey and e.pressed and not e.echo:
		if e.keycode == KEY_F1:
			if open:
				close_menu()
			else:
				open_menu()
			get_viewport().set_input_as_handled()
		elif e.keycode == KEY_ESCAPE and open:
			close_menu()
			get_viewport().set_input_as_handled()


# ---------------------------------------------------------------- actions

func _take_name() -> void:
	net.my_name = net.clean_name(name_edit.text)


func _on_solo() -> void:
	_take_name()
	net.save_name()
	close_menu()


func _on_host() -> void:
	_take_name()
	net.save_name()
	var p := int(port_edit.text)
	if p < 1024 or p > 65535:
		_error = "The port must be a number between 1024 and 65535."
		_refresh()
		return
	_error = ""
	net.host(p)
	_refresh()


func _on_join() -> void:
	_take_name()
	net.save_name()
	_error = ""
	_offer_update = false
	net.join(addr_edit.text)
	_refresh()


func _join_found(key: String) -> void:
	addr_edit.text = key
	_on_join()


func _on_leave() -> void:
	net.leave()
	_refresh()


func _on_notice(text: String) -> void:
	toast = text
	toast_until = Time.get_ticks_msec() / 1000.0 + 4.5
	if open and not net.online and not net.connecting:
		_error = text
	_refresh()


## The host has another version of the game. Say it in the menu, where it stays, with the update one press away.
func _on_wrong_version(update_helps: bool) -> void:
	var paused = net.main.get_node_or_null("GameMenu")
	if net.main.dev or (paused != null and paused.open):
		return
	_offer_update = update_helps and Updater.of(get_tree()).enabled()
	open_menu()
	_error = toast
	_refresh()
	if _offer_update:
		update_btn.grab_focus()


## The home screen's update page looks for the new version by itself. (Nobody is connected at this point.)
func _on_update() -> void:
	Updater.of(get_tree()).forget()
	update_btn.disabled = true
	Boot.go_home(get_tree(), "update")


# ---------------------------------------------------------------- contents

func _refresh() -> void:
	canvas.queue_redraw()
	if not open:
		return
	var in_game: bool = net.online
	offline_box.visible = not in_game
	online_box.visible = in_game
	net.listen_for_games(not in_game)
	if in_game:
		_refresh_online()
		_pad_focus()
		return
	if net.connecting:
		status.text = "Joining %s ..." % net.host_address
		status.add_theme_color_override("font_color", INK)
	else:
		status.text = _error
		status.add_theme_color_override("font_color", BAD.darkened(0.2))
	update_btn.visible = _offer_update and not net.connecting
	status.size.x = 320.0 if update_btn.visible else 490.0

	var at := get_viewport().gui_get_focus_owner()
	var at_key := String(at.get_meta("found", "")) if at != null else ""      # keep the highlighted game
	for c in found_box.get_children():
		c.queue_free()
	var keys: Array = net.found_games.keys()
	keys.sort()
	var y := 0.0
	for key in keys.slice(0, 3):
		var g: Dictionary = net.found_games[key]
		var text := "%s's game   ·   %s   ·   %d of %d" % [g["name"], key, g["players"], net.MAX_PLAYERS]
		if int(g.get("v", net.PROTOCOL)) != net.PROTOCOL:
			text = "%s's game   ·   %s   ·   different version" % [g["name"], key]
		var fb := _button(found_box, text, Vector2(0, y), Vector2(474, 28), _join_found.bind(key), 14)
		fb.set_meta("found", key)
		if at_key == String(key):
			fb.grab_focus()
		y += 32.0
	found_label.text = "GAMES ON YOUR NETWORK" if not keys.is_empty() else "GAMES ON YOUR NETWORK   (none found yet)"


## The host's buttons under the player list: in 2v2 they move a player to the other team while the match
## waits (scripts/modes/inkshot.gd).
func _team_buttons() -> void:
	var mode = net.main.get("mode")
	var key := ""
	var ids: Array = []
	if net.hosting and mode != null and mode.get("team_size") == 2 and mode.phase == "wait":
		ids = mode.ids.filter(func(id): return mode.sides.has(id))
		for id in ids:
			key += "%s %d %s," % [mode.name_of(id), mode.sides[id], mode.side_name(mode.sides[id])]
	if key == _teams_key:
		return
	_teams_key = key
	var at := get_viewport().gui_get_focus_owner()
	var held: int = at.get_meta("mover", 0) if at != null else 0
	for c in teams_box.get_children():
		teams_box.remove_child(c)
		c.queue_free()
	if ids.size() < 2:
		_refresh_online()
		return
	_label(teams_box, "TEAMS   (press a name to move that player)", 13, Vector2.ZERO)
	for i in ids.size():
		var side: int = mode.sides[ids[i]]
		var b := _button(teams_box, "%s:  %s" % [mode.name_of(ids[i]), "watching" if side < 0 else mode.side_name(side)],
			Vector2((i % 3) * 164.0, 20.0 + int(i / 3.0) * 32.0), Vector2(156, 28), mode.move_player.bind(ids[i]), 13)
		b.set_meta("mover", ids[i])
		if held == ids[i]:
			b.grab_focus()
	_refresh_online()


func _refresh_online() -> void:
	var lines := PackedStringArray()
	if net.hosting:
		online_title.text = "HOSTING"
		leave_btn.text = "STOP HOSTING"
		online_lines.position.y = 196.0
		if net.upnp_state == "failed" or net.upnp_state == "":
			lines.append("For friends elsewhere: forward UDP port %d to this PC, then give them your public IP address." % net.port)
		elif Code.is_public(net.external_address):
			lines.append("By hand:   %s%s" % [net.external_address, _port_suffix()])
	else:
		online_title.text = "IN A GAME"
		online_lines.position.y = 70.0
		leave_btn.text = "LEAVE"
		lines.append("Connected to %s" % net.host_address)
	lines.append("")
	var names: Array = net.player_names()
	lines.append("PLAYERS  %d of %d" % [names.size(), net.MAX_PLAYERS])
	if teams_box.get_child_count() == 0:          # (else the team buttons show the names)
		for i in names.size():
			lines.append("    %s%s" % [names[i], "   (you)" if i == 0 else ""])
	online_lines.text = "\n".join(lines)


## Hosting: COPY INVITE LINK, and INVITE for every friend who has the game open.
func _invite_buttons() -> void:
	var inv = Invites.of(get_tree())
	var key := ""
	var rows: Array = []
	if net.hosting:
		key = "%s %s|" % [net.invite_code(), net.upnp_state]
		var there: Array = inv.latest().filter(inv.is_here)
		rows = (there + inv.latest().filter(func(u): return not u in there)).slice(0, 3)
		for u in rows:
			key += "%s %s %s," % [u, inv.is_here(u), inv.invited.has(u)]
	if key == _invite_key:
		return
	_invite_key = key
	var at := get_viewport().gui_get_focus_owner()
	var held := String(at.get_meta("invite", "")) if at != null else ""
	for c in invite_box.get_children():
		invite_box.remove_child(c)
		c.queue_free()
	if not net.hosting:
		return
	var wait: bool = net.upnp_state == "working"
	var copy := _button(invite_box, "ONE MOMENT ..." if wait else "COPY INVITE LINK", Vector2(0, 0), Vector2(230, 40), _copy_link)
	copy.disabled = wait
	copy.set_meta("invite", "link")
	var outside: bool = Code.is_public(net.external_address)
	_label(invite_box, "Send it to a friend. One click opens the game and joins you." if outside or wait else
		"Works on your own network only: your router did not open the port.", 13, Vector2(248, 3), Color(INK.r, INK.g, INK.b, 0.7), 240.0)
	if held == "link":
		copy.grab_focus()
	if rows.is_empty():
		_label(invite_box, "People you play with show up here, and you can invite them without a link.", 13, Vector2(0, 50), Color(INK.r, INK.g, INK.b, 0.6))
	for i in rows.size():
		var u: String = rows[i]
		var y := 48.0 + i * 28.0
		var name_here: bool = inv.is_here(u)
		_label(invite_box, inv.friends[u]["name"], 15, Vector2(0, y + 3.0), Color(INK.r, INK.g, INK.b, 1.0 if name_here else 0.5))
		var b := _button(invite_box, ("INVITED" if inv.invited.has(u) else "INVITE") if name_here else "not in the game", Vector2(190, y), Vector2(150, 25), inv.invite.bind(u), 13)
		b.disabled = not name_here
		b.set_meta("invite", u)
		if held == u and name_here:
			b.grab_focus()


func _copy_link() -> void:
	DisplayServer.clipboard_set(Code.link(net.invite_code()))
	_on_notice("Invite link copied. Paste it to your friend.")


func _port_suffix() -> String:
	return "" if net.port == net.DEFAULT_PORT else ":%d" % net.port


# ---------------------------------------------------------------- drawing

func _process(delta: float) -> void:
	if open and net.online:
		_team_buttons()
		_invite_buttons()
	var vs := canvas.size
	var ns := clampf(vs.y / 720.0, 0.6, 3.0)
	if ns != s or W != vs.x / ns:
		s = ns
		W = vs.x / s
		canvas.queue_redraw()
	stage.scale = Vector2(s, s)
	var origin := _panel_origin()
	offline_box.position = origin
	online_box.position = origin
	if _fps_shown != bool(Settings.val("show_fps")):
		_fps_shown = bool(Settings.val("show_fps"))
		canvas.queue_redraw()
	if _pad_shown != Settings.pad_mode:
		_pad_shown = Settings.pad_mode
		canvas.queue_redraw()
	var want := 1.0 if Time.get_ticks_msec() / 1000.0 < toast_until else 0.0
	var nt := move_toward(toast_t, want, delta * 5.0)
	if nt != toast_t:
		toast_t = nt
		canvas.queue_redraw()


func _panel_origin() -> Vector2:
	return Vector2((W - PANEL_W) * 0.5, (720.0 - PANEL_H) * 0.5)


func _wash() -> Color:
	var n := ""
	if is_instance_valid(net.player):
		n = net.player.el_name
	if Hud.EL.has(n):
		return Hud.EL[n][0]
	return Color(0.82, 0.43, 0.27)


func _poly(pts: PackedVector2Array, fill: Color, line := 2.2) -> void:
	var p := PackedVector2Array()
	for v in pts:
		p.append(v * s)
	if fill.a > 0.0:
		canvas.draw_colored_polygon(p, fill)
	if line > 0.0:
		p.append(p[0])
		p.append(p[1])
		canvas.draw_polyline(p, Color(INK.r, INK.g, INK.b, fill.a if fill.a > 0.0 else 1.0), line * s, true)


func _text(pos: Vector2, t: String, size: float, c: Color, align := 0, outline := 0.0) -> void:
	var fs := maxi(6, int(round(size * s)))
	var p := pos * s
	if align != 0:
		var w := font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs).x
		p.x -= w * (0.5 if align == 1 else 1.0)
	if outline > 0.0:
		canvas.draw_string_outline(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, int(round(outline * s)),
			Color(INK.r, INK.g, INK.b, c.a))
	canvas.draw_string(font, p, t, HORIZONTAL_ALIGNMENT_LEFT, -1, fs, c)


func _tw(t: String, size: float) -> float:
	return font.get_string_size(t, HORIZONTAL_ALIGNMENT_LEFT, -1, maxi(6, int(round(size * s)))).x / s


func _draw() -> void:
	var wash := _wash()
	if open:
		canvas.draw_rect(Rect2(Vector2.ZERO, canvas.size), Color(INK.r, INK.g, INK.b, 0.42))
		var o := _panel_origin()
		# The panel leans like every HUD plate; the controls sit inside its upright middle.
		var x := o.x - SKEW * PANEL_H - 4.0
		var pw := PANEL_W + SKEW * PANEL_H - 30.0
		_poly(Kit.para(x, o.y, pw, PANEL_H, 8.0), Color(wash.r, wash.g, wash.b, 0.9), 0.0)
		_poly(Kit.para(x, o.y, pw, PANEL_H), PAPER, 3.0)
		_text(Vector2(o.x + PANEL_W - 60.0, o.y + PANEL_H - 14.0), "B closes this" if Settings.pad_mode else "F1 opens and closes this", 12,
			Color(INK.r, INK.g, INK.b, 0.55), 2)
	elif (net.online and not hide_roster) or net.connecting:
		_draw_roster(wash)
	if toast_t > 0.01 and toast != "":
		var tw := _tw(toast, 17)
		var w := tw + 44.0
		var y := (64.0 if open else 118.0) - (1.0 - toast_t) * 10.0
		var x := (W - w) * 0.5 - SKEW * 17.0
		_poly(Kit.para(x, y, w, 34, 4.0), Color(wash.r, wash.g, wash.b, 0.85 * toast_t), 0.0)
		_poly(Kit.para(x, y, w, 34), Color(PAPER.r, PAPER.g, PAPER.b, toast_t), 2.2)
		_text(Vector2(W * 0.5, y + 23.5), toast, 17, Color(INK.r, INK.g, INK.b, toast_t), 1)


## Top-right corner: who is in the game.
func _draw_roster(wash: Color) -> void:
	var names: Array = net.player_names()
	var title := "JOINING ..." if net.connecting else ("HOSTING" if net.hosting else "ONLINE")
	var open_key := "" if Settings.pad_mode else "F1"
	var w := maxf(150.0, _tw(title + "   F1", 13) + 40.0)
	for n in names:
		w = maxf(w, _tw(n, 14) + 52.0)
	var h := 30.0 + names.size() * 19.0
	var x := W - 26.0 - w - SKEW * h
	var y := 34.0 if _fps_shown else 22.0     # under the frame rate counter
	_poly(Kit.para(x, y, w, h, 4.0), Color(wash.r, wash.g, wash.b, 0.85), 0.0)
	_poly(Kit.para(x, y, w, h), Color(PAPER.r, PAPER.g, PAPER.b, 0.95), 2.2)
	var ry := y + 19.0
	_text(Vector2(x + SKEW * (h - 19.0) + 14.0, ry), title, 13, wash.darkened(0.3))
	_text(Vector2(x + SKEW * (h - 19.0) + w - 12.0, ry), open_key, 12, Color(INK.r, INK.g, INK.b, 0.5), 2)
	for i in names.size():
		ry += 19.0
		var rx := x + SKEW * (h - (ry - y)) + 14.0
		canvas.draw_circle(Vector2(rx + 4.0, ry - 5.0) * s, 3.4 * s, INK if i == 0 else wash.darkened(0.15), true, -1.0, true)
		_text(Vector2(rx + 16.0, ry), names[i], 14, INK)
