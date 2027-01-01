extends Node
## Map registry and the in-game map switch.
##
##     const Maps = preload("res://scripts/world/maps.gd")
##     Maps.current_id()            id of the map that is (or is about to be) loaded
##     Maps.world_path()            its world script (a Node3D that builds everything in _ready)
##     Maps.display_name(id)        "Sunwash Basin"
##     Maps.ids()                   ["sunwash", "duskwater", "cloudrest"]
##     Maps.select(id)              choose a map for the NEXT load (returns false if unknown)
##     Maps.switch_to(tree, id)     choose it and reload the scene into it
##
## Choice order: Maps.select() (kept across scene reloads), else the `--map=<id>` user
## argument (after `--` on the command line), else the first entry.
## In game, M cycles to the next map (ignored while a multiplayer session is live: a host
## that wants to change map can call Maps.select(id) on every peer and reload).
##
## To add a map: write scripts/world/<id>/world.gd and add one line to MAPS.

const Settings = preload("res://scripts/ui/settings/settings.gd")
const MAPS := [
	{"id": "sunwash", "name": "Sunwash Basin", "path": "res://scripts/world/world.gd"},
	{"id": "duskwater", "name": "Duskwater Ruins", "path": "res://scripts/world/duskwater/world.gd"},
	{"id": "cloudrest", "name": "Cloudrest Monastery", "path": "res://scripts/world/cloudrest/world.gd"},
	# add "hidden": true to an entry to load it by name only (kept out of the map lists and M)
	{"id": "training", "name": "The Practice Court", "path": "res://scripts/world/training/world.gd"},
]

static var _selected := ""

var main            # set by main.gd
var _label: Label
var _shown := 0.0


static func ids() -> Array:
	var out: Array = []
	for m in MAPS:
		if not m.get("hidden", false):
			out.append(m["id"])
	return out


static func _entry(id: String) -> Dictionary:
	for m in MAPS:
		if m["id"] == id:
			return m
	return {}


static func current_id() -> String:
	if _selected != "" and not _entry(_selected).is_empty():
		return _selected
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--map="):
			var id := a.substr(6).to_lower()
			if not _entry(id).is_empty():
				return id
	return MAPS[0]["id"]


static func world_path() -> String:
	return _entry(current_id())["path"]


static func display_name(id: String) -> String:
	var e := _entry(id)
	return e.get("name", id)


static func select(id: String) -> bool:
	if _entry(id).is_empty():
		return false
	_selected = id
	return true


static func next_id(id: String) -> String:
	var all := ids()
	return all[(all.find(id) + 1) % all.size()]


static func switch_to(tree: SceneTree, id: String) -> void:
	if select(id):
		tree.reload_current_scene.call_deferred()


# ------------------------------------------------------------------ the in-game node

func _ready() -> void:
	process_mode = Node.PROCESS_MODE_ALWAYS
	# A short "which map / how to change" note, bottom centre, that fades. Not in dev runs
	# (capture scripts, self test) so it never lands in anyone's screenshots.
	if main != null and main.get("dev"):
		set_process(false)
		return
	var layer := CanvasLayer.new()
	layer.layer = 5
	add_child(layer)
	_label = Label.new()
	_label.text = "%s   ·   M: next map" % display_name(current_id())
	_label.add_theme_font_size_override("font_size", 20)
	_label.add_theme_color_override("font_color", Color(1.0, 0.97, 0.88))
	_label.add_theme_color_override("font_outline_color", Color(0.13, 0.11, 0.2))
	_label.add_theme_constant_override("outline_size", 6)
	_label.set_anchors_and_offsets_preset(Control.PRESET_CENTER_BOTTOM)
	_label.grow_horizontal = Control.GROW_DIRECTION_BOTH
	_label.grow_vertical = Control.GROW_DIRECTION_BEGIN
	_label.offset_bottom = -18.0
	_label.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_label)


func _process(delta: float) -> void:
	_shown += delta
	if _label != null and Settings.pad_mode:
		_label.text = display_name(current_id())      # M has no button on a controller
	if _label != null:
		_label.modulate.a = clampf(7.0 - _shown, 0.0, 1.0)
		if _shown > 7.0:
			set_process(false)


func _unhandled_key_input(event: InputEvent) -> void:
	if not (event is InputEventKey) or not event.pressed or event.echo:
		return
	if event.physical_keycode != KEY_M:
		return
	if main != null:
		var net = main.get("net")
		if net != null and (net.get("online") or net.get("connecting")):
			return
	get_viewport().set_input_as_handled()
	switch_to(get_tree(), next_id(current_id()))
