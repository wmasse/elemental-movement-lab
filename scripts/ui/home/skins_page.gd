extends Control
## The skins page of the home screen: the list on the left, the hero on the turntable, and a card
## on the right with what the skin changes: its tier, pictures of every ability and the ultimate,
## and for a mythic the part and colour pickers.
##
## Keyboard and controller: up / down walks the list and puts the skin on, right goes to the card,
## left comes back. Mouse: a click puts a skin on (passing over the list does not). Choosing a
## skin plays its intro; choosing it again plays it once more. A picture that has the focus (or
## the mouse over it) is shown large, and moves if the skin has a clip of it: a card_<name>.png with a
## clip_<name>.ogv beside it. Only that one clip is loaded, and it goes when the picture does.

const Skins = preload("res://scripts/skins/skins.gd")
const Worn = preload("res://scripts/skins/worn.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")
const Roster = preload("res://scripts/ui/home/roster.gd")

const LIST_W := 372.0
const CARD_W := 332.0
const TOP := 112.0
const ROW := 49.0
const TIERS := {
	"dye": ["DYE", Color(0.74, 0.70, 0.62)],
	"legendary": ["LEGENDARY", Color(1.0, 0.70, 0.16)],
	"mythic": ["MYTHIC", Color(0.86, 0.36, 0.86)],
}

static var _pics := {}         # path -> Texture2D or null

var home
var kit
var el := ""
var rows: Array = []
var ids: Array = []
var card: Control              # everything on the right, built again for each skin
var card_rect := Rect2()       # design units; home.gd draws the paper under it
var big: Control
var _shown := ""
var _back: Button


## Builds the page inside home's holder; returns the control that gets the focus.
func setup(h) -> Control:
	home = h
	kit = h.kit
	el = h.element
	var x: float = h.fx + h.MARGIN
	var list: Array = Skins.ready_list(el)
	home._panel = Rect2(x, TOP, LIST_W, 72.0 + list.size() * ROW + 66.0)
	var prev: Button = kit.button(self, "<", Vector2(x + 18, TOP + 16), Vector2(46, 38), home._cycle_hero.bind(-1), 20, "card")
	var next: Button = kit.button(self, ">", Vector2(x + LIST_W - 76, TOP + 16), Vector2(46, 38), home._cycle_hero.bind(1), 20, "card")
	var worn := Settings.skin_of(el)
	worn = Skins.entry(el, worn)["id"]          # a skin that is not there any more: the normal look
	var first: Control
	for i in list.size():
		var e: Dictionary = list[i]
		var b: Button = kit.button(self, "", Vector2(x + 18, TOP + 70 + i * ROW), Vector2(LIST_W - 52, 42), _again.bind(e["id"]), 17, "card")
		_no_hover(b)
		var art := Control.new()
		art.mouse_filter = Control.MOUSE_FILTER_IGNORE
		art.draw.connect(_draw_row.bind(art, e))
		b.add_child(art)
		b.focus_entered.connect(_pick.bind(e["id"]))
		rows.append(b)
		ids.append(e["id"])
		if e["id"] == worn:
			first = b
	_back = kit.button(self, "BACK", Vector2(x + 18, TOP + 78 + list.size() * ROW), Vector2(170, 38), home._back, 18, "card")
	var column: Array = [prev]
	column.append_array(rows)
	column.append(_back)
	kit.chain(column)
	for p in [[prev, next], [next, prev]]:
		p[0].focus_neighbor_right = p[0].get_path_to(p[1])
		p[0].focus_neighbor_left = p[0].get_path_to(p[1])
	next.focus_neighbor_bottom = next.get_path_to(rows[0])
	next.focus_neighbor_top = next.get_path_to(_back)
	_build_card(worn)
	return first


## kit buttons take the focus when the mouse passes over them; here that would change the skin.
func _no_hover(b: Button) -> void:
	for c in b.mouse_entered.get_connections():
		b.mouse_entered.disconnect(c["callable"])
	b.add_theme_stylebox_override("hover", kit.box(home.th["paper"].lerp(home.th["accent"], 0.35), 2.0, kit.SKEW))


func _draw_row(art: Control, e: Dictionary) -> void:
	var s: float = kit.s
	for i in e["swatch"].size():
		kit.poly(art, kit.para(16.0 + i * 15.0, 12.0, 13.0, 18.0), e["swatch"][i], 1.4)
	kit.text(art, Vector2(78.0, 27.5), String(e["name"]).to_upper(), 16.5, kit.ink())
	if e["tier"] != "dye":
		var t: Array = TIERS[e["tier"]]
		var w: float = kit.tw(t[0], 10)
		kit.poly(art, kit.para(LIST_W - 52 - w - 32.0, 12.0, w + 14.0, 18.0), t[1], 1.4)
		kit.text(art, Vector2(LIST_W - 52 - w - 22.0, 25.0), t[0], 10, kit.ink())


func _again(id: String) -> void:
	if _shown == id:
		_intro()


func _pick(id: String) -> void:
	if Settings.skin_of(el) != id:
		Settings.set_skin(el, id)
	if _shown == id:
		return
	_build_card(id)
	_wear()
	_intro()
	home.canvas.queue_redraw()


func _wear() -> void:
	home.stage.set_skin(el, _shown, Settings.skin_choice(el, _shown))


func _intro() -> void:
	var skin = _skin()
	home.stage.play_intro(el, skin.intro_time if skin != null else 0.0)
	var audio = home.main.get_node_or_null("Audio")
	if skin != null and skin.intro_sound != "" and audio != null:
		audio.play(Worn.sound(skin.intro_sound, skin))


func _skin():
	return Skins.skin_at(el, Skins.index_of(el, _shown), (Settings.skin_choice(el, _shown) >> 6) & 7)


# ---------------------------------------------------------------- the card

func _build_card(id: String, focus_on := "") -> void:
	_shown = id
	if card != null:
		card.queue_free()
	_hide_big()
	card = Control.new()
	card.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(card)
	var e: Dictionary = Skins.entry(el, id)
	var skin = _skin()
	var x: float = home.fx + home.fw - home.MARGIN - CARD_W
	var ix := x + 22.0
	var wide := CARD_W - 44.0
	var y := TOP + 18.0
	var grid: Array = []          # rows of controls, for the focus
	var words := Control.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	card.add_child(words)
	var t: Array = TIERS[e["tier"]]
	words.draw.connect(func():
		var w: float = kit.tw(t[0], 12)
		kit.poly(words, kit.para(ix - 2.0, TOP + 18.0, w + 24.0, 21.0), t[1], 1.8)
		kit.text(words, Vector2(ix + 11.0, TOP + 33.5), t[0], 12, kit.ink()))
	y += 26.0
	kit.label(card, String(e["name"]).to_upper(), 26, Vector2(ix, y))
	y += 36.0
	kit.label(card, e["note"], 13, Vector2(ix + 1.0, y), kit.ink(0.72), wide)
	y += kit_height(e["note"], 13, wide) + 12.0
	if skin != null and not (skin.slots.is_empty() and skin.colourways.is_empty()):
		y = _pickers(skin, ix, y, wide, grid, focus_on)
	if skin != null and not skin.previews.is_empty():
		var cols := 2 if grid.is_empty() else 3
		var gap := 12.0
		var pw := (wide - gap * (cols - 1)) / cols
		var ph := roundf(pw * 2.0 / 3.0)
		var line: Array = []
		for i in skin.previews.size():
			if i % cols == 0:
				if i > 0:
					y += ph + 24.0
				line = []
				grid.append(line)
			line.append(_picture(skin.previews[i], Vector2(ix + (i % cols) * (pw + gap), y), Vector2(pw, ph)))
		y += ph + 28.0
	if skin != null and skin.rig != "":
		grid.append([kit.button(card, "PLAY INTRO", Vector2(ix, y), Vector2(150, 34), _intro, 15, "card")])
		y += 42.0
	card_rect = Rect2(x, TOP, CARD_W, y - TOP + 12.0)
	home._card = card_rect
	_wire(grid)
	for line in grid:
		for c in line:
			if focus_on != "" and c.name == focus_on:
				c.grab_focus.call_deferred()
	home.canvas.queue_redraw()


func kit_height(text: String, size: float, width: float) -> float:
	return kit.font.get_multiline_string_size(text, HORIZONTAL_ALIGNMENT_LEFT, width * kit.s, kit.fs(size)).y / kit.s


## Mythic: one button per part slot (press = the next choice) and a row of colourway chips.
func _pickers(skin, x: float, y: float, wide: float, grid: Array, _focus_on: String) -> float:
	var packed := Settings.skin_choice(el, _shown)
	var parts: Array = Worn.parts_of(packed)
	for i in mini(skin.slots.size(), 3):
		var s: Dictionary = skin.slots[i]
		var n: int = s["choices"].size()
		var b: Button = kit.button(card, "", Vector2(x, y), Vector2(wide - 12.0, 32), _turn_part.bind(i, n), 14, "card")
		b.name = "slot%d" % i
		kit.label(b, String(s["name"]).to_upper(), 11, Vector2(20, 9), kit.ink(0.6))
		kit.label(b, "%s   %d/%d" % [s["choices"][parts[i] % n], parts[i] % n + 1, n], 14, Vector2(112, 6))
		grid.append([b])
		y += 39.0
	if not skin.colourways.is_empty():
		var line: Array = []
		var way := (packed >> 6) & 7
		for i in skin.colourways.size():
			var c: Dictionary = skin.colourways[i]
			var b: Button = kit.button(card, "", Vector2(x + i * 46.0, y), Vector2(38, 32), _take_colour.bind(i), 12, "card")
			b.name = "way%d" % i
			b.tooltip_text = c["name"]
			var art := Control.new()
			art.mouse_filter = Control.MOUSE_FILTER_IGNORE
			art.draw.connect(func():
				for k in 3:
					kit.poly(art, kit.para(9.0 + k * 7.0, 8.0, 7.0, 15.0), c["swatch"][k], 1.0)
				if i == way:
					kit.line(art, Vector2(4, 36), Vector2(34, 36), kit.ink(), 3.0))
			b.add_child(art)
			line.append(b)
		grid.append(line)
		y += 41.0
		kit.label(card, skin.colourways[mini(way, skin.colourways.size() - 1)]["name"], 12, Vector2(x + 2, y), kit.ink(0.7))
		y += 24.0
	return y


func _turn_part(slot: int, n: int) -> void:
	var packed := Settings.skin_choice(el, _shown)
	var parts: Array = Worn.parts_of(packed)
	parts[slot] = (parts[slot] + 1) % n
	_choose(Worn.pack_parts(parts, (packed >> 6) & 7), "slot%d" % slot)


func _take_colour(i: int) -> void:
	_choose(Worn.pack_parts(Worn.parts_of(Settings.skin_choice(el, _shown)), i), "way%d" % i)


func _choose(packed: int, focus_on: String) -> void:
	Settings.set_skin_choice(el, _shown, packed)
	_wear()
	_build_card(_shown, focus_on)


## Up / down between the lines of the card, left from its first column back to the list.
func _wire(grid: Array) -> void:
	var row: Control = rows[maxi(ids.find(_shown), 0)]
	for r in rows:
		r.focus_neighbor_right = NodePath(".")
		r.focus_neighbor_left = NodePath(".")
	_back.focus_neighbor_right = NodePath(".")
	if grid.is_empty():
		return
	row.focus_neighbor_right = row.get_path_to(grid[0][0])
	_back.focus_neighbor_right = _back.get_path_to(grid[-1][0])
	for i in grid.size():
		var line: Array = grid[i]
		for k in line.size():
			var c: Control = line[k]
			var up: Array = grid[(i - 1 + grid.size()) % grid.size()]
			var down: Array = grid[(i + 1) % grid.size()]
			c.focus_neighbor_top = c.get_path_to(up[mini(k, up.size() - 1)])
			c.focus_neighbor_bottom = c.get_path_to(down[mini(k, down.size() - 1)])
			c.focus_neighbor_left = c.get_path_to(line[k - 1] if k > 0 else row)
			c.focus_neighbor_right = c.get_path_to(line[mini(k + 1, line.size() - 1)])


# ---------------------------------------------------------------- pictures

## Pictures load as imported textures (that is what an exported build holds); one that was made a
## moment ago and is not imported yet is read from the file.
static func picture(path: String) -> Texture2D:
	if not _pics.has(path):
		var tex: Texture2D = null
		if ResourceLoader.exists(path):
			tex = load(path) as Texture2D
		elif FileAccess.file_exists(path):
			var img := Image.new()
			if img.load_png_from_buffer(FileAccess.get_file_as_bytes(path)) == OK:
				tex = ImageTexture.create_from_image(img)
		_pics[path] = tex
	return _pics[path]


func _framed(parent: Control, path: String, pos: Vector2, size_d: Vector2, line: float) -> TextureRect:
	var pic := TextureRect.new()
	pic.texture = picture(path)
	pic.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	pic.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_COVERED
	pic.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	pic.position = Vector2(kit.px(pos.x), kit.px(pos.y))
	pic.size = Vector2(kit.px(size_d.x), kit.px(size_d.y))
	pic.mouse_filter = Control.MOUSE_FILTER_IGNORE
	parent.add_child(pic)
	var frame := ReferenceRect.new()
	frame.border_color = home.th["ink"]
	frame.border_width = maxf(line * kit.s, 1.0)
	frame.editor_only = false
	frame.set_anchors_preset(Control.PRESET_FULL_RECT)
	frame.mouse_filter = Control.MOUSE_FILTER_IGNORE
	pic.add_child(frame)
	return pic


func _picture(p: Array, pos: Vector2, size_d: Vector2) -> Button:
	var b: Button = kit.button(card, "", pos, size_d, func(): pass, 12, "text")
	for st in ["normal", "hover", "pressed"]:
		b.add_theme_stylebox_override(st, StyleBoxEmpty.new())
	var glow := StyleBoxFlat.new()
	glow.bg_color = home.th["accent"]
	glow.set_expand_margin_all(kit.px(4))
	b.add_theme_stylebox_override("focus", glow)
	_framed(b, p[1], Vector2.ZERO, size_d, 2.0)
	kit.label(card, p[0], 11.5, pos + Vector2(1.0, size_d.y + 3.0), kit.ink(0.8))
	b.focus_entered.connect(_show_big.bind(p))
	b.focus_exited.connect(_hide_big)
	return b


func _show_big(p: Array) -> void:
	_hide_big()
	var left: float = home._panel.end.x + 18.0
	var w: float = minf(card_rect.position.x - left - 18.0, 620.0)
	var mid: float = (left + card_rect.position.x - 18.0) * 0.5
	big = Control.new()
	big.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(big)
	_play(_framed(big, p[1], Vector2(mid - w * 0.5, 190.0), Vector2(w, w * 2.0 / 3.0), 3.0), clip_of(p[1]))


## The moving version of a picture, or "" when the skin has none (yet).
static func clip_of(path: String) -> String:
	if not path.get_file().begins_with("card_"):
		return ""
	var clip := path.get_base_dir() + "/" + path.get_file().replace("card_", "clip_").get_basename() + ".ogv"
	return clip if ResourceLoader.exists(clip) else ""


## Runs over the still picture, which stays until the first frame is there.
func _play(pic: TextureRect, clip: String) -> void:
	if clip == "":
		return
	var v := VideoStreamPlayer.new()
	v.stream = load(clip)
	v.expand = true
	v.loop = true
	v.volume = 0.0
	v.texture_filter = CanvasItem.TEXTURE_FILTER_LINEAR
	v.mouse_filter = Control.MOUSE_FILTER_IGNORE
	v.size = pic.size
	pic.add_child(v)
	pic.move_child(v, 0)          # under the frame
	v.play()


func _hide_big() -> void:
	if big != null:
		big.queue_free()
		big = null
