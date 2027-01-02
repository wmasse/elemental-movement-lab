extends Node3D
## The home screen: title, Play, Play together, hero, map, skins, settings, controls, quit.
## Opened by scripts/ui/home/boot.gd instead of the game; pressing Play reloads the scene
## into the game, which frees everything made here.
##
## Three swappable looks (scripts/ui/home/themes.gd). The pages and their controls are the
## same in all three; a theme decides the backdrop, the colours, the button style and where
## the main menu sits.
##
## Layout: 720p design units scaled to the window (like the HUD). Content stays inside a
## centred frame at most FRAME units wide, so on an ultrawide screen the menu does not
## stretch to the far edges while the backdrop fills the whole width.
##
## Input: arrows / Tab / d-pad move the focus, Enter or A selects, Esc or B goes back, the
## mouse hovers and clicks the same controls; drag on the picture to turn the hero.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const Themes = preload("res://scripts/ui/home/themes.gd")
const Kit = preload("res://scripts/ui/home/kit.gd")
const Boot = preload("res://scripts/ui/home/boot.gd")
const Roster = preload("res://scripts/ui/home/roster.gd")
const Stage = preload("res://scripts/ui/home/stage.gd")
const SettingsPage = preload("res://scripts/ui/settings/settings_page.gd")
const ControlsPage = preload("res://scripts/ui/settings/controls_page.gd")
const Skins = preload("res://scripts/skins/skins.gd")
const SkinsPage = preload("res://scripts/ui/home/skins_page.gd")
const Maps = preload("res://scripts/world/maps.gd")
const Modes = preload("res://scripts/modes/modes.gd")      # game modes: PLAY asks which one
const Style = preload("res://scripts/style/style.gd")
const Hud = preload("res://scripts/hud.gd")
const Tutorial = preload("res://scripts/tutorial/launch.gd")
const Updater = preload("res://scripts/update/updater.gd")      # in-game updates
const UpdatePage = preload("res://scripts/update/update_page.gd")

const WORKING_TITLE := ["ELEMENTAL", "MOVEMENT LAB"]
const FRAME := 1500.0
const MARGIN := 56.0
const FOV := 30.0
const MENU := [
	["PLAY", "play"], ["PLAY TOGETHER", "together"], ["TUTORIAL", "tutorial"], ["HERO", "hero"], ["MAP", "map"],
	["SKINS", "skins"], ["SETTINGS", "settings"], ["CONTROLS", "controls"], ["QUIT", "quit"],
]
## The main page's button row (theme B, "block" menu). All three are kept; change the number:
##   1  a big PLAY in the middle, everything else on one quiet strip under it   (the default)
##   2  a tall PLAY block on the left, the rest in two short rows beside it
##   3  one banner across the screen, PLAY standing taller in its middle
const MENU_ROW := 1
const TITLES := {"together": "PLAY TOGETHER", "hero": "HERO", "map": "MAP", "skins": "SKINS", "mode": "GAME MODE",
	"settings": "SETTINGS", "controls": "CONTROLS", "update": "UPDATE"}
## Theme A: where the plinth floats over each map and which way the camera looks (degrees).
const VIEWS := {
	"sunwash": {"pos": Vector3(0, 34, 0), "yaw": 238.0},     # dune, spires and the oasis
	"duskwater": {"pos": Vector3(60, 45, 60), "yaw": 4.0},   # lighthouse and the aqueduct
	"cloudrest": {"pos": Vector3(0, 52, 0), "yaw": 0.0},     # the pagoda court
}
const VIEW_DEFAULT := {"pos": Vector3(0, 40, 0), "yaw": 0.0}   # a map added later, until it gets a view

var main
var theme_id := "b"
var th: Dictionary
var kit
var page := ""
var element := "earth"
var map_id := "sunwash"

var world: Node3D             # theme A: the live map
var stage                     # the heroes
var rig: Node3D               # camera pivot at the hero's chest
var cam: Camera3D
var ui: CanvasLayer
var canvas: Control           # hand-drawn plates, title, notes (under the controls)
var holder: Control           # the current page's controls
var W := 1280.0               # design width of the window
var fx := 0.0                 # left edge of the content frame
var fw := 1280.0              # its width
var _size := Vector2.ZERO
var _panel := Rect2()         # the page's paper panel, design units (no size = none)
var _card := Rect2()          # hero page: the kit card
var _shot := Vector3(800, 628, 250)    # hero on screen: x, feet y (design units), pixels per metre
var _cur := Vector3(800, 628, 250)
var _menu_focus := 0
var _content: Control         # settings / controls page while shown
var _thumbs := {}             # map id -> Texture2D or null
var _kits := {}               # element -> [[keys, name, text], ...]
var _busy := ""               # text of the "loading" card, while a reload is on its way
var _status := ""             # Play together: what is wrong with the entry
var _name_edit: LineEdit
var _port_edit: LineEdit
var _addr_edit: LineEdit
var _again                    # the line under FIND GAMES (names F1, or the pause menu on a controller)
var _drag := false
var _settings_at := [0, -1]   # settings page: tab and row to come back to after a window change
var _t := 0.0
var _pad_shown := false       # the device the hints and key caps were drawn for
var _play: Button             # the main page's first button, and the update badge above it
var _badge: Button


func _ready() -> void:
	element = String(Settings.val("element"))
	if not Roster.HEROES.has(element):
		element = "earth"
	map_id = String(Settings.val("map"))
	if not map_id in Maps.ids():
		map_id = Maps.ids()[0]
	Maps.select(map_id)
	theme_id = Themes.pick(String(Settings.val("home_theme")))
	th = Themes.theme(theme_id)
	kit = Kit.new(th)
	_build_backdrop()
	_build_stage()
	Style.setup(self)
	_build_ui()
	Input.mouse_mode = Input.MOUSE_MODE_VISIBLE
	var first := Boot.reopen if TITLES.has(Boot.reopen) else "main"
	Boot.reopen = ""
	# Updates: look quietly (at most every 30 minutes, never in a game); just updated = say how it went.
	var up = Updater.of(get_tree())
	up.changed.connect(_show_badge)
	if not up.result.is_empty():
		first = "update"
	elif first != "update":
		up.check()
	_open(first)
	_cur = _shot
	_add_sound()
	# Loading ahead: scripts/warmup.gd (added by main before this screen opens) compiles the
	# hero, kit and effect scripts in the background while the player reads these menus.


## The game's own sound node, so the menus click and the theme plays here too. It wires
## every button by itself (scripts/audio/world_voice.gd); only its in-game key sounds
## (respawn, restart) are switched off, they mean nothing on this screen.
func _add_sound() -> void:
	if DisplayServer.get_name() == "headless":
		return
	var audio: Node = load("res://scripts/audio/audio.gd").new()
	audio.name = "Audio"
	audio.set("main", main)
	main.add_child(audio)
	audio.get("world_voice").set_physics_process(false)
	audio.get("world_voice").set_map(map_id)      # the chosen map's ambience


# ================================================================== the picture

func _build_backdrop() -> void:
	match th["backdrop"]:
		"map":
			world = load(Maps.world_path()).new()
			world.name = "World"
			add_child(world)
		"card":
			# A painted dusk: the game's own sky shader with a low sun, and a flat ground
			# wash that the haze fades into the horizon.
			var horizon := Color(1.0, 0.8, 0.62)
			var zenith := Color(0.32, 0.42, 0.7)
			var ground := Color(0.86, 0.6, 0.47)
			var sun_dir := Vector3(-0.55, 0.42, 0.72)
			var sm := ShaderMaterial.new()
			sm.shader = load("res://scripts/world/sky.gdshader")
			sm.set_shader_parameter("horizon_col", horizon)
			sm.set_shader_parameter("zenith_col", zenith)
			sm.set_shader_parameter("ground_col", horizon.lerp(ground, 0.35))
			sm.set_shader_parameter("cloud_lit", Color(1.0, 0.93, 0.8))
			sm.set_shader_parameter("cloud_shade", Color(0.8, 0.62, 0.72))
			sm.set_shader_parameter("sun_col", Color(1.0, 0.95, 0.78))
			sm.set_shader_parameter("sun_dir", Vector3(0.35, 0.16, -0.9).normalized())
			_environment(sm, sun_dir, Color(1.0, 0.93, 0.82))
			Style.set_sky_colors(horizon.lerp(ground, 0.35), zenith)
			Style.set_haze(0.02, 9.0, 0.96)
			Style.set_shadow_tint(Color(0.62, 0.56, 0.82))
			var floor_mi := MeshInstance3D.new()
			var plane := PlaneMesh.new()
			plane.size = Vector2(900, 900)
			floor_mi.mesh = plane
			floor_mi.material_override = Style.wash_ex(ground, {"variation": 0.6})
			add_child(floor_mi)
		_:
			var pm := ShaderMaterial.new()
			pm.shader = load("res://scripts/ui/home/paper_sky.gdshader")
			pm.set_shader_parameter("paper", th["paper"])
			pm.set_shader_parameter("mark", th["ink"])
			_environment(pm, Vector3(-0.45, 0.75, 0.6), Color(1.0, 0.98, 0.94))
			Style.set_sky_colors(th["paper"], th["paper"])
			Style.set_haze(0.0)
			Style.set_shadow_tint(Color(0.66, 0.68, 0.84))


func _environment(sky_material: ShaderMaterial, sun_dir: Vector3, sun_color: Color) -> void:
	var sky := Sky.new()
	sky.sky_material = sky_material
	sky.radiance_size = Sky.RADIANCE_SIZE_32
	var env := Environment.new()
	env.background_mode = Environment.BG_SKY
	env.sky = sky
	env.ambient_light_source = Environment.AMBIENT_SOURCE_COLOR
	env.ambient_light_color = Color(0.78, 0.74, 0.88)
	env.ambient_light_energy = 0.55
	env.reflected_light_source = Environment.REFLECTION_SOURCE_DISABLED
	env.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	var we := WorldEnvironment.new()
	we.environment = env
	add_child(we)
	var sun := DirectionalLight3D.new()
	sun.basis = Basis.looking_at(-sun_dir.normalized(), Vector3.UP)
	sun.light_color = sun_color
	sun.shadow_enabled = true
	sun.directional_shadow_max_distance = 40.0
	add_child(sun)


func _build_stage() -> void:
	stage = Stage.new()
	stage.base = {"map": "plinth", "card": "none", "paper": "shadow"}[th["backdrop"]]
	add_child(stage)
	if world != null:
		stage.position = VIEWS.get(map_id, VIEW_DEFAULT)["pos"]
	rig = Node3D.new()
	rig.position = Vector3(0, 1.0, 0)
	stage.add_child(rig)
	cam = Camera3D.new()
	cam.fov = FOV
	cam.far = 1500.0
	cam.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	rig.add_child(cam)
	cam.make_current()
	for el in Roster.ORDER:
		if th["lineup"] or el == element:
			stage.set_skin(el, Settings.skin_of(el), Settings.skin_choice(el, Settings.skin_of(el)))


## Where the hero should stand on screen for the page that is open.
func _aim_shot() -> void:
	if page in ["main", "offer"] and th["lineup"]:
		_shot = Vector3(W * 0.5, 528.0, 126.0)
	elif page == "main":
		_shot = Vector3(fx + fw * 0.67, 624.0, 248.0)
	elif page == "skins":
		_shot = Vector3((_panel.end.x + _card.position.x) * 0.5, 634.0, 250.0)
	elif page == "hero":
		_shot = Vector3((_panel.end.x + _card.position.x) * 0.5, 640.0, 262.0)
	else:
		_shot = Vector3((_panel.end.x + fx + fw) * 0.5, 624.0, 236.0)
	stage.show_hero(element, page in ["main", "offer"] and th["lineup"])
	stage.spin = 0.45 if page in ["hero", "skins"] else 0.0
	if stage.spin == 0.0:
		stage.turn = 0.0 if (page in ["main", "offer"] and th["lineup"]) else 0.35


func _place_camera(delta: float) -> void:
	_cur = _cur.lerp(_shot, minf(1.0, 7.0 * delta))
	var ppm := _cur.z
	var dist := 720.0 / (2.0 * tan(deg_to_rad(FOV) * 0.5) * ppm)
	cam.position = Vector3(-(_cur.x - W * 0.5) / ppm, (_cur.y - 360.0) / ppm - rig.position.y, dist)
	if world != null:
		# The live map drifts slowly behind the hero; a slight downward tilt shows more of it.
		rig.rotation = Vector3(deg_to_rad(-5.0), 0.0, 0.0)
		stage.rotation.y = deg_to_rad(VIEWS.get(map_id, VIEW_DEFAULT)["yaw"]) + sin(_t * 0.11) * 0.09


# ================================================================== the controls

func _build_ui() -> void:
	ui = CanvasLayer.new()
	ui.layer = 10
	add_child(ui)
	canvas = Control.new()
	canvas.set_anchors_preset(Control.PRESET_FULL_RECT)
	canvas.mouse_filter = Control.MOUSE_FILTER_STOP
	canvas.draw.connect(_draw)
	canvas.gui_input.connect(_on_canvas_input)
	ui.add_child(canvas)


func _measure() -> void:
	_size = canvas.size
	if _size.y < 1.0:
		_size = Vector2(get_viewport().get_visible_rect().size)
	kit.s = clampf(_size.y / 720.0, 0.5, 4.0)
	W = _size.x / kit.s
	fw = minf(W, FRAME)
	fx = (W - fw) * 0.5


func _open(which: String, focus_back := false) -> void:
	if holder != null:
		holder.queue_free()
	_content = null
	_name_edit = null
	page = which
	_measure()
	holder = Control.new()
	holder.set_anchors_preset(Control.PRESET_FULL_RECT)
	holder.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ui.add_child(holder)
	_panel = Rect2()
	_card = Rect2()
	var first: Control
	if which == "hero":
		_kits.clear()      # key caps on the kit card follow the bindings
	match which:
		"together": first = _page_together()
		"hero": first = _page_hero()
		"map": first = _page_map()
		"mode": first = _page_mode()
		"skins": first = _page_skins()
		"settings": first = _page_settings()
		"controls": first = _page_controls()
		"offer": first = _page_offer()
		"update": first = _page_update()
		_: first = _page_main(focus_back)
	_aim_shot()
	if first != null:
		first.grab_focus.call_deferred()
	canvas.queue_redraw()


func _at(x: float, y: float) -> Vector2:
	return Vector2(_panel.position.x + x, _panel.position.y + y)


func _wash() -> Color:
	var c: Color = Hud.EL[element][0]
	return Color(c.r, c.g, c.b, 0.9)


func _page_main(focus_back: bool) -> Control:
	var buttons: Array = []
	if th["menu"] == "block":
		buttons = _button_row(MENU_ROW)
	else:
		for i in MENU.size():
			buttons.append(kit.button(holder, MENU[i][0], Vector2(fx + MARGIN + 8.0, 236.0 + i * 48.0),
				Vector2(300, 40), _menu.bind(i), 21, "", _wash()))
		kit.chain(buttons)
	_play = buttons[0]
	_badge = null
	_show_badge()
	return buttons[_menu_focus if focus_back else 0]


## "Update available", a small plate under the mode and map in the top right corner; up from PLAY reaches it.
func _show_badge() -> void:
	var up = Updater.of(get_tree())
	if page != "main" or is_instance_valid(_badge) or up.found.is_empty() or not is_instance_valid(_play):
		return
	var text := "UPDATE AVAILABLE   %s" % up.found["version"]
	var w: float = kit.tw(text, 14) + 44.0
	_badge = kit.button(holder, text, Vector2(fx + fw - MARGIN - w, 86.0), Vector2(w, 30), _open.bind("update"), 14, "card", _wash())
	var above: Control = _play.get_node(_play.focus_neighbor_top)
	_badge.focus_neighbor_top = _badge.get_path_to(above)
	_badge.focus_neighbor_bottom = _badge.get_path_to(_play)
	_badge.focus_neighbor_left = NodePath(".")
	_badge.focus_neighbor_right = NodePath(".")
	_badge.focus_next = _badge.get_path_to(_play)
	_badge.focus_previous = _badge.get_path_to(above)
	_play.focus_neighbor_top = _play.get_path_to(_badge)


func _page_update() -> Control:
	_panel = Rect2(fx + MARGIN, 128.0, 580.0, UpdatePage.H + 44.0)
	var up = Updater.of(get_tree())
	if up.state == "idle" and up.result.is_empty():
		up.check(true)
	_content = UpdatePage.new()
	_content.position = Vector2(kit.px(_panel.position.x + 24.0), kit.px(_panel.position.y + 22.0))
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_content)
	return _content.setup(self)


## The row in the settings: look now, and show what came of it.
func _on_look_for_updates() -> void:
	Updater.of(get_tree()).forget()
	_open("update")


# ---------------------------------------------------------------- the title card's button row

## One clear primary (PLAY: large, always filled, with a play mark), the others quieter; every
## plate leans like the title; the focused one fills, gets a second outline and lifts.
## Returns the buttons in MENU order.
func _button_row(style: int) -> Array:
	var out: Array = []
	out.resize(MENU.size())
	var rows: Array = []          # visual rows of MENU indices, left to right
	match style:
		2:
			var bw := 176.0
			var x0 := (W - (300.0 + 18.0 + 4.0 * bw + 3.0 * 8.0)) * 0.5
			out[0] = _row_button(0, Rect2(x0, 586.0, 300.0, 96.0), 40.0, true)
			for i in range(1, MENU.size()):
				var k := i - 1
				out[i] = _row_button(i, Rect2(x0 + 318.0 + (k % 4) * (bw + 8.0), 586.0 + (k / 4) * 52.0, bw, 44.0), 17.0, false)
			rows = [[0, 1, 2, 3, 4], [0, 5, 6, 7, 8]]
		3:
			var order := [1, 2, 3, 4, 0, 5, 6, 7, 8]
			var widths := {}
			var total := 8.0 * 4.0
			for i in order:
				widths[i] = 240.0 if i == 0 else maxf(kit.tw(MENU[i][0], 16) + 34.0, 86.0)
				total += widths[i]
			var k := minf(1.0, (W - 60.0) / total)
			var x := (W - total * k) * 0.5
			for i in order:
				var r := Rect2(x, 594.0, widths[i] * k, 80.0) if i == 0 else Rect2(x, 611.0, widths[i] * k, 46.0)
				out[i] = _row_button(i, r, 36.0 if i == 0 else 16.0 * k, i == 0)
				x += (widths[i] + 4.0) * k
			rows = [order]
		_:
			out[0] = _row_button(0, Rect2(W * 0.5 - 175.0, 574.0, 350.0, 62.0), 36.0, true)
			var widths: Array = []
			var total := 7.0 * 8.0 + 2.0 * 16.0      # gaps, and two wider ones between the groups
			for i in range(1, MENU.size()):
				var bw := maxf(kit.tw(MENU[i][0], 15) + 38.0, 90.0)
				widths.append(bw)
				total += bw
			var x := (W - total) * 0.5
			for i in range(1, MENU.size()):
				out[i] = _row_button(i, Rect2(x, 647.0, widths[i - 1], 38.0), 15.0, false)
				x += widths[i - 1] + 8.0 + (16.0 if i == 2 or i == 5 else 0.0)
			rows = [[0], [1, 2, 3, 4, 5, 6, 7, 8]]
	_link_row(out, rows, style)
	return out


func _row_button(i: int, r: Rect2, font_size: float, primary: bool) -> Button:
	var b: Button = kit.button(holder, MENU[i][0], r.position, r.size, _menu.bind(i), font_size, "card",
		_wash() if primary else Color(0, 0, 0, 0))
	var paper: Color = th["paper"]
	var accent: Color = th["accent"]
	var rest: Color = accent if primary else Color(paper.r, paper.g, paper.b, 0.9)
	for st in ["normal", "hover"]:
		b.add_theme_stylebox_override(st, kit.box(rest, 3.0 if primary else 1.6, kit.SKEW, _wash() if primary else Color(0, 0, 0, 0)))
	b.add_theme_stylebox_override("focus", kit.box(accent.lightened(0.18) if primary else accent, 3.5, kit.SKEW))
	# the second outline round the focused plate: paper, then a hair of ink
	var ring := Control.new()
	ring.mouse_filter = Control.MOUSE_FILTER_IGNORE
	ring.set_anchors_preset(Control.PRESET_FULL_RECT)
	ring.visible = false
	var outer: StyleBoxFlat = kit.box(Color.WHITE, 1.6, kit.SKEW)
	outer.draw_center = false
	outer.set_expand_margin_all(kit.px(6.5))
	var inner: StyleBoxFlat = kit.box(Color.WHITE, 3.0, kit.SKEW)
	inner.draw_center = false
	inner.border_color = paper
	inner.set_expand_margin_all(kit.px(5.0))
	ring.draw.connect(func():
		var rect := Rect2(Vector2.ZERO, ring.size)
		ring.draw_style_box(inner, rect)
		ring.draw_style_box(outer, rect))
	b.add_child(ring)
	if primary:
		var mark := Control.new()
		mark.mouse_filter = Control.MOUSE_FILTER_IGNORE
		mark.set_anchors_preset(Control.PRESET_FULL_RECT)
		mark.draw.connect(func():
			var h: float = kit.px(font_size * 0.62)
			var at := Vector2(mark.size.x * 0.5 - kit.px(kit.tw(MENU[i][0], font_size) * 0.5 + font_size * 0.9), mark.size.y * 0.5)
			mark.draw_colored_polygon(PackedVector2Array([at + Vector2(h * kit.SKEW * 0.5, -h * 0.5),
				at + Vector2(h * 0.9, 0), at + Vector2(-h * kit.SKEW * 0.5, h * 0.5)]), kit.ink()))
		b.add_child(mark)
	var home_y: float = b.position.y
	b.focus_entered.connect(func():
		ring.visible = true
		b.position.y = home_y - kit.px(3))
	b.focus_exited.connect(func():
		ring.visible = false
		b.position.y = home_y)
	return b


## Left / right (and Tab) walk every button in reading order; up / down change row.
func _link_row(buttons: Array, rows: Array, style: int) -> void:
	var order: Array = [1, 2, 3, 4, 0, 5, 6, 7, 8] if style == 3 else range(MENU.size())
	var n := order.size()
	for k in n:
		var b: Button = buttons[order[k]]
		var prev: Button = buttons[order[(k - 1 + n) % n]]
		var next: Button = buttons[order[(k + 1) % n]]
		b.focus_neighbor_left = b.get_path_to(prev)
		b.focus_neighbor_right = b.get_path_to(next)
		b.focus_previous = b.get_path_to(prev)
		b.focus_next = b.get_path_to(next)
	for i in MENU.size():
		var b: Button = buttons[i]
		var other: Button
		if style == 3:
			other = buttons[1] if i == 0 else buttons[0]      # one row: up / down hop to PLAY and back
		elif i == 0:
			other = buttons[1]
		elif style == 1:
			other = buttons[0]
		else:
			other = buttons[i + 4] if i <= 4 else buttons[i - 4]
		b.focus_neighbor_top = b.get_path_to(other)
		b.focus_neighbor_bottom = b.get_path_to(other)


# ---------------------------------------------------------------- first Play: offer the tutorial

## Automated runs never see the card (they would stop on it) unless asked with --offer-tutorial.
func _offers_tutorial() -> bool:
	if main.dev:
		if not "--offer-tutorial" in OS.get_cmdline_user_args():
			return false
		Tutorial.use_dev_file()
	return Tutorial.should_offer()


func _page_offer() -> Control:
	_panel = Rect2((W - 600.0) * 0.5, 262.0, 600.0, 210.0)
	var yes: Button = kit.button(holder, "YES, TEACH ME", _at(28, 142), Vector2(210, 46), _offer.bind("yes"), 19, "card", _wash())
	var later: Button = kit.button(holder, "NOT NOW", _at(252, 142), Vector2(140, 46), _offer.bind("later"), 17, "card")
	var never: Button = kit.button(holder, "DON'T ASK AGAIN", _at(406, 142), Vector2(166, 46), _offer.bind("never"), 15, "card")
	var row := [yes, later, never]
	kit.grid(row, 3)
	return yes


func _offer(answer: String) -> void:
	match answer:
		"yes":
			Tutorial.answer_offer(true)
			_menu(2)
		"never":
			Tutorial.answer_offer(true)
			_start({})
		_:
			Tutorial.answer_offer(false)
			_start({})


func _draw_offer() -> void:
	_rect(Rect2(0, 0, W, 720), kit.ink(0.4))
	_sheet(_panel)
	kit.text(canvas, _at(28, 54), "FIRST TIME?", 34, kit.ink(), 0, 0.0, kit.slant)
	kit.text(canvas, _at(28, 88), "The tutorial teaches %s one move at a time." % Roster.HEROES[element]["name"], 17, kit.ink())
	kit.text(canvas, _at(28, 114), "It is always on the home screen if you want it later.", 14, kit.ink(0.68))


func _menu(i: int) -> void:
	_menu_focus = i
	match MENU[i][1]:
		"play":
			if _offers_tutorial():
				_open("offer")
			elif main.dev and not "--pick-mode" in OS.get_cmdline_user_args():
				_start({})          # automated runs go straight in, as before the mode page existed
			else:
				_mode_then = "play"
				_open("mode")
		"tutorial":
			# The chosen hero's tutorial, always on Sunwash (scripts/tutorial/launch.gd).
			Settings.put("element", element)
			_busy = "Inking the map ..."
			canvas.queue_redraw()
			Tutorial.start(get_tree(), element)
		"quit":
			get_tree().quit()
		_:
			_open(MENU[i][1])


func _back() -> void:
	if page == "update" and _content != null and not _content.may_leave():
		return      # the press stopped the download, or the update is being put in place
	if page != "main":
		_open("main", true)


func _start(net_request: Dictionary) -> void:
	Settings.put("element", element)
	Settings.put("map", map_id)
	Maps.select(map_id)
	_busy = "Inking the map ..."
	canvas.queue_redraw()
	Boot.start_game(get_tree(), net_request)


# ---------------------------------------------------------------- game mode (PLAY asks; Play together has a button)

var _mode_then := "play"      # what picking a mode does: "play" starts the game, "together" goes back to that page


func _page_mode() -> Control:
	_panel = Rect2(fx + MARGIN, 128.0, 560.0, 452.0)
	var buttons: Array = []
	var first: Control
	for id in Modes.ids():
		var b: Button = kit.button(holder, "", _at(20, 16 + buttons.size() * 61.0), Vector2(510, 54), _pick_mode.bind(id), 19, "card")
		var shift: float = kit.SKEW * 27.0
		kit.label(b, _mode_name(id), 19, Vector2(22.0 + shift, 6.0))
		kit.label(b, Modes.line(id), 12, Vector2(22.0 + shift, 30.0), kit.ink(0.68), 470.0)
		if id == Modes.current_id():
			kit.label(b, "CHOSEN", 12, Vector2(420.0 + shift, 7.0), Hud.GOOD.darkened(0.25))
			first = b
		buttons.append(b)
	buttons.append(kit.button(holder, "BACK", _at(20, 392), Vector2(180, 40), _mode_back, 19, "card"))
	kit.chain(buttons)
	return first


## 1v1 and 2v2 stay as they are written; the other names are in capitals like the rest of the menus.
func _mode_name(id: String) -> String:
	var n := Modes.display_name(id)
	return n if n in Modes.ALSO else n.to_upper()


## Play together: 1v1 or 2v2 at one press.
func _pick_size(id: String) -> void:
	Modes.select(id)
	_open("together")


func _pick_mode(id: String) -> void:
	Modes.select(id)
	if _mode_then == "together":
		_open("together")
	else:
		_start({})


func _mode_back() -> void:
	if _mode_then == "together":
		_open("together")
	else:
		_back()


func _on_mode_button() -> void:
	_mode_then = "together"
	_open("mode")


# ---------------------------------------------------------------- play together

func _page_together() -> Control:
	_panel = Rect2(fx + MARGIN, 128.0, 476.0, 480.0)
	var saved_name := "Player"
	var cfg := ConfigFile.new()
	if not main.dev and cfg.load("user://multiplayer.cfg") == OK:
		saved_name = String(cfg.get_value("player", "name", saved_name))
	kit.label(holder, "One player hosts and sends an invite. Everyone else clicks it, or pastes it here.", 13, _at(22, 18), kit.ink(0.7), 430.0)
	kit.label(holder, "YOUR NAME", 13, _at(22, 66))
	_name_edit = kit.edit(holder, saved_name, "Player", _at(126, 58), Vector2(220, 34), 16)
	_name_edit.set_meta("title", "YOUR NAME")      # shown on the on-screen keyboard
	var host: Button = kit.button(holder, "HOST A GAME", _at(22, 112), Vector2(220, 42), _on_host, 19, "card")
	kit.label(holder, "PORT", 13, _at(262, 125))
	_port_edit = kit.edit(holder, "24565", "24565", _at(308, 116), Vector2(92, 34), 5)
	_port_edit.set_meta("title", "PORT")
	var join: Button = kit.button(holder, "JOIN", _at(22, 170), Vector2(120, 42), _on_join, 19, "card")
	_addr_edit = kit.edit(holder, "", "paste an invite here", _at(160, 174), Vector2(294, 34), 200)
	_addr_edit.set_meta("title", "INVITE OR ADDRESS")
	_addr_edit.text_submitted.connect(func(_text): _on_join())
	var find: Button = kit.button(holder, "FIND GAMES ON MY NETWORK", _at(22, 228), Vector2(340, 42), _on_browse, 18, "card")
	_again = kit.label(holder, "", 12, _at(22, 278), kit.ink(0.6), 430.0)
	_again_text()
	# The host's mode is everybody's (guests are switched to it, like the map).
	kit.label(holder, "MODE", 13, _at(22, 334))
	var sizes: Array = []
	for id in ["inkshot", "inkshot2"]:
		sizes.append(kit.button(holder, _mode_name(id), _at(22 + sizes.size() * 108.0, 358), Vector2(98, 42), _pick_size.bind(id), 19, "card",
			_wash() if id == Modes.current_id() else Color(0, 0, 0, 0)))
	var other: bool = not Modes.current_id() in ["inkshot", "inkshot2"]
	var mode_b: Button = kit.button(holder, _mode_name(Modes.current_id()) if other else "OTHER MODES", _at(238, 358), Vector2(204, 42), _on_mode_button,
		16, "card", _wash() if other else Color(0, 0, 0, 0))
	var back: Button = kit.button(holder, "BACK", _at(22, 420), Vector2(180, 40), _back, 19, "card")
	kit.chain([_name_edit, host, _port_edit, join, _addr_edit, find, sizes[0], back])
	# Side by side pairs: left / right move between the button and its field.
	for pair in [[host, _port_edit], [join, _addr_edit]]:
		pair[0].focus_neighbor_right = pair[0].get_path_to(pair[1])
		pair[1].focus_neighbor_left = pair[1].get_path_to(pair[0])
	var line := sizes + [mode_b]
	for i in 3:
		line[i].focus_neighbor_left = line[i].get_path_to(line[(i + 2) % 3])
		line[i].focus_neighbor_right = line[i].get_path_to(line[(i + 1) % 3])
		line[i].focus_neighbor_top = line[i].get_path_to(find)
		line[i].focus_neighbor_bottom = line[i].get_path_to(back)
	_status = ""
	return host


## F1 is a key only a keyboard has: a controller opens that menu from the pause menu.
func _again_text() -> void:
	if is_instance_valid(_again):
		_again.text = "Opens the game with the list of games found on your network. %s shows it again." % (
			"PLAY TOGETHER in the pause menu (Start)" if Settings.pad_mode else "F1 or the pause menu")


func _net_request() -> Dictionary:
	return {"name": _name_edit.text}


func _on_host() -> void:
	var p := int(_port_edit.text)
	if p < 1024 or p > 65535:
		_status = "The port must be a number between 1024 and 65535."
		canvas.queue_redraw()
		return
	var r := _net_request()
	r["host"] = p
	_start(r)


func _on_join() -> void:
	if _addr_edit.text.strip_edges() == "":
		_status = "Paste the invite first."
		canvas.queue_redraw()
		_addr_edit.grab_focus()
		return
	var r := _net_request()
	r["join"] = _addr_edit.text.strip_edges()
	_start(r)


func _on_browse() -> void:
	var r := _net_request()
	r["browse"] = true
	_start(r)


# ---------------------------------------------------------------- hero

func _kit_lines(el: String) -> Array:
	if not _kits.has(el):
		var lines: Array = []
		for l in load("res://scripts/elements/%s.gd" % el).new().help():
			var parts: Array = Roster.split_help(String(l))
			parts[0] = Settings.key_label(parts[0])
			parts[2] = Settings.sentence(parts[2])
			lines.append(parts)
		_kits[el] = lines
	return _kits[el]


## A button with an element mark, a big line and a small line (hero list, skin list).
func _rich_button(text: String, sub: String, pos: Vector2, size: Vector2, fn: Callable, mark: Callable, sub_width := 0.0) -> Button:
	var b: Button = kit.button(holder, "", pos, size, fn, 19, "card")
	var art := Control.new()
	art.mouse_filter = Control.MOUSE_FILTER_IGNORE
	art.draw.connect(mark.bind(art))
	b.add_child(art)
	var shift: float = kit.SKEW * size.y * 0.5
	kit.label(b, text, 19, Vector2(64.0 + shift, 7.0))
	kit.label(b, sub, 12, Vector2(64.0 + shift, 33.0), kit.ink(0.65), sub_width)
	return b


func _page_hero() -> Control:
	_panel = Rect2(fx + MARGIN, 128.0, 356.0, 452.0)
	_card = Rect2(fx + fw - MARGIN - 390.0, 96.0, 390.0, 0.0)      # height follows the text
	var buttons: Array = []
	var first: Control
	for i in Roster.ORDER.size():
		var el: String = Roster.ORDER[i]
		var h: Dictionary = Roster.HEROES[el]
		var b := _rich_button(String(h["name"]).to_upper(), "%s  ·  %s" % [el.to_upper(), h["title"]],
			_at(20, 20 + i * 68.0), Vector2(300, 58), _back, _draw_mark.bind(el))
		b.focus_entered.connect(_pick_hero.bind(el))
		buttons.append(b)
		if el == element:
			first = b
	buttons.append(kit.button(holder, "BACK", _at(20, 392), Vector2(180, 40), _back, 19, "card"))
	kit.chain(buttons)
	return first


func _draw_mark(art: Control, el: String) -> void:
	var c: Color = Hud.EL[el][0]
	var centre := Vector2(34.0 + kit.SKEW * 29.0, 29.0)
	art.draw_circle(centre * kit.s, 19.0 * kit.s, c, true, -1.0, true)
	art.draw_arc(centre * kit.s, 19.0 * kit.s, 0.0, TAU, 40, kit.ink(), 2.0 * kit.s, true)
	kit.glyph(art, el, centre, 11.0, th["paper"])
	if Tutorial.is_done(el):
		# tutorial finished: a small green tick in the button's top right corner
		var t := Vector2(284.0, 17.0)
		art.draw_circle(t * kit.s, 9.0 * kit.s, Hud.GOOD, true, -1.0, true)
		art.draw_polyline(PackedVector2Array([(t + Vector2(-4, 0)) * kit.s, (t + Vector2(-1, 3.5)) * kit.s,
			(t + Vector2(4.5, -3.5)) * kit.s]), th["paper"], 2.2 * kit.s, true)


func _pick_hero(el: String) -> void:
	if el == element:
		return
	element = el
	Settings.put("element", el)
	stage.set_skin(el, Settings.skin_of(el), Settings.skin_choice(el, Settings.skin_of(el)))
	stage.turn = 0.35
	_aim_shot()
	canvas.queue_redraw()


# ---------------------------------------------------------------- skins

func _page_skins() -> Control:
	_content = SkinsPage.new()
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_content)
	return _content.setup(self)


func _cycle_hero(dir: int) -> void:
	var i: int = Roster.ORDER.find(element)
	element = Roster.ORDER[(i + dir + Roster.ORDER.size()) % Roster.ORDER.size()]
	Settings.put("element", element)
	stage.set_skin(element, Settings.skin_of(element), Settings.skin_choice(element, Settings.skin_of(element)))
	_open("skins")


# ---------------------------------------------------------------- map

func _thumb(id: String) -> Texture2D:
	if not _thumbs.has(id):
		var tex: Texture2D = null
		var bytes := FileAccess.get_file_as_bytes("res://assets/ui/maps/%s.png" % id)
		var img := Image.new()
		if not bytes.is_empty() and img.load_png_from_buffer(bytes) == OK:
			img.generate_mipmaps()
			tex = ImageTexture.create_from_image(img)
		_thumbs[id] = tex
	return _thumbs[id]


func _page_map() -> Control:
	_panel = Rect2(fx + MARGIN, 128.0, 500.0, 452.0)
	var buttons: Array = []
	var first: Control
	for id in Maps.ids():
		var b: Button = kit.button(holder, "", _at(20, 20 + buttons.size() * 122.0), Vector2(450, 112), _pick_map.bind(id), 19, "card")
		var shift: float = kit.SKEW * 56.0
		var pic := TextureRect.new()
		pic.texture = _thumb(id)
		pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
		pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
		pic.position = Vector2(kit.px(20.0 + shift), kit.px(10))
		pic.size = Vector2(kit.px(164), kit.px(92))
		pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
		b.add_child(pic)
		var frame := ReferenceRect.new()
		frame.border_color = th["ink"]
		frame.border_width = maxf(2.0 * kit.s, 1.0)
		frame.editor_only = false
		frame.set_anchors_preset(Control.PRESET_FULL_RECT)
		frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
		pic.add_child(frame)
		kit.label(b, Maps.display_name(id).to_upper(), 19, Vector2(198.0 + shift, 12.0))
		kit.label(b, Roster.MAP_LINES.get(id, ""), 12, Vector2(198.0 + shift, 40.0), kit.ink(0.68), 196.0)
		if id == map_id:
			kit.label(b, "CHOSEN", 12, Vector2(198.0 + shift, 86.0), Hud.GOOD.darkened(0.25))
			first = b
		buttons.append(b)
	buttons.append(kit.button(holder, "BACK", _at(20, 392), Vector2(180, 40), _back, 19, "card"))
	kit.chain(buttons)
	return first


func _pick_map(id: String) -> void:
	var changed := id != map_id
	map_id = id
	Settings.put("map", id)
	Maps.select(id)
	var audio = main.get_node_or_null("Audio")
	if changed and audio != null:
		if world != null:
			audio.world_voice.leave_bed()      # it fades out while the other map is loaded
		else:
			audio.world_voice.set_map(id)
	if changed and world != null:
		# Theme A shows the chosen map behind the menu: load it in.
		_busy = "Inking the map ..."
		canvas.queue_redraw()
		Boot.go_home(get_tree())
		return
	_back()


# ---------------------------------------------------------------- settings, controls

func _page_settings() -> Control:
	_panel = Rect2(fx + MARGIN, 128.0, 580.0, SettingsPage.HEIGHT + 44.0)
	_content = SettingsPage.new()
	_content.position = Vector2(kit.px(_panel.position.x + 24.0), kit.px(_panel.position.y + 22.0))
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_content)
	_content.setup(kit, 532.0, {"back": _back, "theme": _on_theme, "update": _on_look_for_updates, "at": _settings_at})
	return _content.first_focus()


func _on_theme(_id: String) -> void:
	# A different look has a different backdrop: open the home screen again, on this page.
	_busy = "Changing the look ..."
	canvas.queue_redraw()
	Boot.go_home(get_tree(), "settings")


func _page_controls() -> Control:
	_panel = Rect2(fx + MARGIN, 112.0, ControlsPage.WIDTH + 48.0, ControlsPage.HEIGHT + 44.0)
	_content = ControlsPage.new()
	_content.position = Vector2(kit.px(_panel.position.x + 24.0), kit.px(_panel.position.y + 22.0))
	_content.mouse_filter = Control.MOUSE_FILTER_IGNORE
	holder.add_child(_content)
	_content.setup(kit, {"back": _back})
	return _content.first_focus()


# ================================================================== input, frame

func _input(e: InputEvent) -> void:
	if e.is_action_pressed("ui_cancel") and _busy == "":
		_back()
		get_viewport().set_input_as_handled()


func _on_canvas_input(e: InputEvent) -> void:
	if e is InputEventMouseButton and e.button_index == MOUSE_BUTTON_LEFT:
		_drag = e.pressed
	elif e is InputEventMouseMotion and _drag:
		stage.turn = wrapf(stage.turn + e.relative.x * 0.012, -PI, PI)


func _process(delta: float) -> void:
	_t += delta
	if canvas.size != _size and _busy == "":
		# The window changed size: lay the page out again, at the same tab and row.
		_settings_at = _content.place() if _content != null and _content.has_method("place") else [0, -1]
		_open(page)
		_settings_at = [0, -1]
		_cur = _shot
	if _pad_shown != Settings.pad_mode:
		_pad_shown = Settings.pad_mode
		_kits.clear()
		_again_text()
		canvas.queue_redraw()
	if page in ["hero", "skins"]:      # controller: the right stick turns the hero, like dragging
		stage.turn = wrapf(stage.turn + Input.get_axis("look_left", "look_right") * 2.5 * delta, -PI, PI)
	_place_camera(delta)
	if page in ["main", "offer"] and (th["lineup"] or theme_id == "c"):
		canvas.queue_redraw()      # name tags follow the figures


# ================================================================== drawing

func _rect(r: Rect2, fill: Color, border := 0.0) -> void:
	canvas.draw_rect(Rect2(r.position * kit.s, r.size * kit.s), fill)
	if border > 0.0:
		canvas.draw_rect(Rect2(r.position * kit.s, r.size * kit.s), kit.ink(), false, border * kit.s)


func _sheet(r: Rect2) -> void:
	if theme_id != "c":
		var w := _wash()
		_rect(Rect2(r.position + Vector2(8, 8), r.size), w)
	_rect(r, th["paper"], 3.0 if theme_id != "c" else 2.0)


func _draw() -> void:
	if _busy != "":
		_rect(Rect2(0, 0, W, 720), th["paper"])
		kit.text(canvas, Vector2(W * 0.5, 372.0), _busy, 30, kit.ink(), 1, 0.0, kit.slant)
		return
	if page == "main":
		_draw_title()
		_draw_main()
	elif page == "offer":
		_draw_title()
		_draw_main()
		_draw_offer()
	else:
		var title: String = TITLES[page]
		var tw: float = kit.tw(title, 34, kit.slant)
		kit.plate(canvas, fx + MARGIN - 4.0, 44.0, tw + 64.0, 54.0, _wash())
		kit.text(canvas, Vector2(fx + MARGIN + 34.0, 83.0), title, 34, kit.ink(), 0, 0.0, kit.slant)
		_sheet(_panel)
		match page:
			"hero":
				_draw_kit_card()
			"skins":
				var h: Dictionary = Roster.HEROES[element]
				_sheet(_card)
				kit.text(canvas, _at(SkinsPage.LIST_W * 0.5 - 6.0, 42), String(h["name"]).to_upper(), 20, kit.ink(), 1)
				_draw_nameplate(_shot.x, 664.0, Skins.entry(element, Settings.skin_of(element))["name"], "skin  ·  " + h["name"])
			"together":
				if _status != "":
					kit.text(canvas, _at(22, 340), _status, 14, Hud.BAD.darkened(0.2))
	pass   # no key hints on the home screen (owner's choice); _draw_hint() is kept


func _on_bg(c := 1.0) -> Color:
	var col: Color = th["text_on_bg"]
	return Color(col.r, col.g, col.b, c)


func _draw_title() -> void:
	var centred: bool = th["menu"] == "block"
	var k := 1.12 if centred else 1.0
	var w1: float = kit.tw(WORKING_TITLE[0], 64.0 * k, kit.slant)
	var w2: float = kit.tw(WORKING_TITLE[1], 30.0 * k)
	var x := (W - w1) * 0.5 if centred else fx + MARGIN + 8.0
	var y := 104.0 if centred else 112.0
	# Five washes, one per element, slipped behind the first word.
	var bw := (w1 + 30.0) / 5.0
	for i in 5:
		var c: Color = Hud.EL[Roster.ORDER[i]][0]
		if theme_id == "c":
			kit.poly(canvas, kit.para(x - 6.0 + i * bw, y + 8.0 * k + (i % 2) * 3.0, bw + 5.0, 9.0 * k), Color(c.r, c.g, c.b, 0.95), 0.0)
		else:
			kit.poly(canvas, kit.para(x - 22.0 + i * bw, y - 52.0 * k + (i % 2) * 7.0, bw + 6.0, 62.0 * k), Color(c.r, c.g, c.b, 0.95), 0.0)
	if theme_id == "c":
		kit.text(canvas, Vector2(x, y), WORKING_TITLE[0], 64.0 * k, kit.ink(), 0, 0.0, kit.slant)
		kit.text(canvas, Vector2(x + 6.0, y + 52.0 * k), WORKING_TITLE[1], 30.0 * k, kit.ink())
		kit.text(canvas, Vector2(x + w2 + 22.0, y + 50.0 * k), "(working title)", 15, kit.ink(0.6), 0, 0.0, kit.hand)
	else:
		kit.text(canvas, Vector2(x, y), WORKING_TITLE[0], 64.0 * k, th["title_fill"], 0, 11.0 * k, kit.slant, th["title_ink"])
		var px := x + (w1 - w2 - 44.0) * 0.5 if centred else x + 2.0
		kit.plate(canvas, px, y + 16.0 * k, w2 + 44.0, 42.0 * k, Color(0, 0, 0, 0))
		kit.text(canvas, Vector2(px + 24.0 + kit.SKEW * 12.0, y + 47.0 * k), WORKING_TITLE[1], 30.0 * k, kit.ink())
		kit.text(canvas, Vector2(px + w2 + 62.0, y + 44.0 * k), "working title", 13, _on_bg(), 0, 5.0)


func _screen(world_point: Vector3) -> Vector2:
	return cam.unproject_position(world_point) / kit.s


func _draw_main() -> void:
	var h: Dictionary = Roster.HEROES[element]
	if th["lineup"]:
		# A name under every figure; the chosen one on a plate.
		for i in Roster.ORDER.size():
			var el: String = Roster.ORDER[i]
			var foot := _screen(stage.global_transform * Vector3((i - 2) * Stage.SPACING, 0, 0.5 if el == element else 0.0))
			var nm := String(Roster.HEROES[el]["name"]).to_upper()
			if el == element:
				var tw: float = kit.tw(nm, 17)
				kit.plate(canvas, foot.x - tw * 0.5 - 20.0, foot.y + 8.0, tw + 34.0, 28.0, _wash(), th["accent"], 4.0)
				kit.text(canvas, Vector2(foot.x, foot.y + 28.5), nm, 17, kit.ink(), 1)
			else:
				kit.text(canvas, Vector2(foot.x, foot.y + 26.0), nm, 14, _on_bg(), 1, 5.0)
	elif theme_id == "c":
		_draw_study(h)
	else:
		_draw_nameplate(_shot.x, 664.0, String(h["name"]).to_upper(), h["title"])
	# Which map Play starts on.
	var label := _mode_name(Modes.current_id()) + "   ·   MAP   " + Maps.display_name(map_id).to_upper()
	var lw: float = kit.tw(label, 14)
	if theme_id == "c":
		kit.text(canvas, Vector2(fx + fw - MARGIN, 64.0), label, 14, kit.ink(0.75), 2)
	else:
		kit.plate(canvas, fx + fw - MARGIN - lw - 40.0, 44.0, lw + 34.0, 30.0, _wash(), null, 4.0)
		kit.text(canvas, Vector2(fx + fw - MARGIN - lw - 18.0, 65.0), label, 14, kit.ink())


func _draw_nameplate(cx: float, y: float, big: String, small: String) -> void:
	var wb: float = kit.tw(big, 24)
	var ws: float = kit.tw(small, 14, kit.slant)
	var w := wb + ws + 100.0
	var x := cx - w * 0.5
	kit.plate(canvas, x, y, w, 40.0, _wash())
	var c: Color = Hud.EL[element][0]
	var centre := Vector2(x + 30.0, y + 20.0)
	canvas.draw_circle(centre * kit.s, 14.0 * kit.s, c, true, -1.0, true)
	canvas.draw_arc(centre * kit.s, 14.0 * kit.s, 0.0, TAU, 36, kit.ink(), 2.0 * kit.s, true)
	kit.glyph(canvas, element, centre, 8.0, th["paper"])
	kit.text(canvas, Vector2(x + 56.0, y + 29.0), big, 24, kit.ink())
	kit.text(canvas, Vector2(x + 68.0 + wb, y + 28.0), small, 14, kit.ink(0.7), 0, 0.0, kit.slant)


## Theme C: pencil notes around the figure, like a costume study.
func _draw_study(h: Dictionary) -> void:
	var feet := _screen(stage.global_transform * Vector3.ZERO)
	var head := _screen(stage.global_transform * Vector3(0, 1.8, 0))
	var pencil: Color = kit.ink(0.55)
	# ground line and a height rule
	kit.line(canvas, feet + Vector2(-190, 6), feet + Vector2(210, 2), pencil, 1.6)
	var rx := feet.x - 165.0
	kit.line(canvas, Vector2(rx, head.y), Vector2(rx, feet.y), pencil, 1.4)
	for k in 5:
		var ty: float = lerpf(feet.y, head.y, k / 4.0)
		kit.line(canvas, Vector2(rx - 7.0, ty), Vector2(rx + 7.0, ty), pencil, 1.4)
	kit.text(canvas, Vector2(rx - 14.0, head.y - 8.0), "1.8 m", 15, pencil, 2, 0.0, kit.hand)
	# the name, handwritten, with a marker underline in the hero's colour
	var nm: String = h["name"]
	var nx := feet.x + 150.0
	var ny := head.y + 46.0
	var nw: float = kit.tw(nm, 34, kit.hand)
	var c: Color = Hud.EL[element][0]
	kit.poly(canvas, kit.para(nx - 6.0, ny + 6.0, nw + 14.0, 10.0), Color(c.r, c.g, c.b, 0.9), 0.0)
	kit.text(canvas, Vector2(nx, ny), nm, 34, kit.ink(), 0, 0.0, kit.hand)
	kit.text(canvas, Vector2(nx + 2.0, ny + 40.0), h["title"], 19, kit.ink(0.75), 0, 0.0, kit.hand)
	kit.text(canvas, Vector2(nx + 2.0, ny + 66.0), "fig. %d  -  %s" % [Roster.ORDER.find(element) + 1, element], 15, pencil, 0, 0.0, kit.hand)
	kit.line(canvas, Vector2(nx - 12.0, ny - 8.0), Vector2(feet.x + 74.0, ny + 26.0), pencil, 1.4)


func _draw_kit_card() -> void:
	_card.size.y = _kit_card(false) - _card.position.y + 18.0
	_sheet(_card)
	_kit_card(true)


## Lay the kit card out (and draw it when `ink_it`); returns the y where its text ends.
func _kit_card(ink_it: bool) -> float:
	var h: Dictionary = Roster.HEROES[element]
	var c: Color = Hud.EL[element][0]
	var x := _card.position.x + 24.0
	var y := _card.position.y + 20.0
	var wide := _card.size.x - 48.0
	if ink_it:
		var tag := element.to_upper()
		var tag_w: float = kit.tw(tag, 13)
		kit.poly(canvas, kit.para(x - 4.0, y, tag_w + 26.0, 22.0), c, 2.0)
		kit.text(canvas, Vector2(x + 12.0, y + 16.0), tag, 13, kit.ink())
		kit.text(canvas, Vector2(x, y + 58.0), String(h["name"]).to_upper(), 32, kit.ink())
		kit.text(canvas, Vector2(x + 2.0, y + 80.0), h["title"], 16, kit.ink(0.7), 0, 0.0, kit.slant)
	y += 92.0
	y += _paragraph(Vector2(x, y), h["role"], 14, kit.ink(), wide, ink_it) + 4.0
	y += _paragraph(Vector2(x, y), h["story"], 12, kit.ink(0.68), wide, ink_it) + 12.0
	if ink_it:
		kit.line(canvas, Vector2(x, y), Vector2(x + wide, y), kit.ink(0.35), 1.6)
	y += 10.0
	for l in _kit_lines(element):
		if ink_it:
			var key_w: float = kit.tw(l[0], 11) + 18.0
			kit.poly(canvas, kit.para(x - 2.0, y, key_w, 20.0), th["dim"], 1.6)
			kit.text(canvas, Vector2(x + 9.0, y + 14.5), l[0], 11, kit.ink())
			kit.text(canvas, Vector2(x + key_w + 14.0, y + 16.0), l[1], 15, kit.ink())
		y += 24.0
		if l[2] != "":
			y += _paragraph(Vector2(x + 4.0, y), l[2], 11.5, kit.ink(0.68), wide - 4.0, ink_it)
		y += 8.0
	return y


## Wrapped text; returns its height in design units.
func _paragraph(pos: Vector2, t: String, size: float, col: Color, width: float, ink_it := true) -> float:
	var f: Font = kit.font
	var fs: int = kit.fs(size)
	if ink_it:
		Kit.MouseIcon.draw_wrapped(canvas, f, Vector2(pos.x, pos.y) * kit.s + Vector2(0, f.get_ascent(fs)), t,
			fs, width * kit.s, col)
	return Kit.MouseIcon.height(f, t, fs, width * kit.s) / kit.s


func _draw_hint() -> void:
	var t := "Arrows / mouse: choose      Enter: select      Esc: back"
	if page == "main":
		t = "Arrows / mouse: choose      Enter: select"
	elif page in ["hero", "skins"]:
		t += "      Drag: turn the hero"
	if Settings.pad_mode:
		t = t.replace("Arrows / mouse", "D-pad / left stick").replace("Enter", "A").replace("Esc", "B").replace("Drag", "Right stick")
	if theme_id == "c":
		kit.text(canvas, Vector2(fx + MARGIN + 8.0, 704.0), t, 12, kit.ink(0.6))
	elif th["menu"] == "block" and page == "main":
		# on a paper chip: light text on the pale ground of the title card could not be read
		var tw: float = kit.tw(t, 12)
		kit.poly(canvas, kit.para((W - tw) * 0.5 - 16.0, 694.0, tw + 28.0, 20.0), th["paper"], 1.6)
		kit.text(canvas, Vector2(W * 0.5, 708.5), t, 12, kit.ink(), 1)
	else:
		kit.text(canvas, Vector2(fx + MARGIN + 8.0, 704.0), t, 12, _on_bg(0.95), 0, 4.0)
