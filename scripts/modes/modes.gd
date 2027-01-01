extends RefCounted
## Game mode registry (the sister of scripts/world/maps.gd).
##
##     const Modes = preload("res://scripts/modes/modes.gd")
##     Modes.ids()            the modes to choose from: ["time_trial", "wake", "wellspring", "inkshot"]
##                            (a "hidden" one is left out, unless it is the one being played)
##     Modes.current_id()     the mode that is (or is about to be) loaded
##     Modes.select(id)       choose a mode for the NEXT load (kept across scene reloads)
##     Modes.make()           a new node of the current mode, for scripts/main.gd
##
## Choice order: Modes.select() (the home screen, or the host's mode when joining a game),
## else the `--mode=<id>` user argument, else the time trial.
## Every mode node gets a child "ModeLink" (mode_link.gd): online it tells guests which mode the
## host plays (they reload into it, like they do for the host's map) and carries the modes' own
## messages. The time trial itself is untouched and still not synchronised.
##
## To add a mode: write scripts/modes/<id>.gd (extend mode_base.gd) and add one line to LIST.

const LIST := [
	{"id": "time_trial", "name": "Time Trial", "path": "res://scripts/modes/time_trial.gd",
		"line": "Fly the gates against your own clock. Each hero has their own medals."},
	{"id": "wake", "name": "Wake", "path": "res://scripts/modes/wake.gd",
		"line": "One leads and leaves rings in the air. The rest must fly the same line, any way they can."},
	{"id": "wellspring", "name": "Wellspring", "path": "res://scripts/modes/wellspring.gd",
		"line": "Five wells. Whoever changed a well's matter last owns it: freeze, melt, flood, dry, cap."},
	{"id": "inkshot", "name": "Inkshot", "path": "res://scripts/modes/inkshot.gd",
		"line": "A pistol each. Three hits take a player out; rock and ice are the cover. First to five."},
	# set aside: not on the mode page, still there with --mode=<id>
	{"id": "hotfoot", "name": "Hotfoot", "path": "res://scripts/modes/hotfoot.gd", "hidden": true,
		"line": "The bare ground burns. Live on what is built, and wreck what the others stand on."},
	{"id": "keystone", "name": "Keystone", "path": "res://scripts/modes/keystone.gd", "hidden": true,
		"line": "One heavy stone, two rings. Nobody can carry it: shove it with speed and terrain."},
]
const LINK := "res://scripts/modes/mode_link.gd"

static var _selected := ""


static func ids() -> Array:
	var out: Array = []
	for m in LIST:
		if not m.get("hidden", false) or m["id"] == current_id():
			out.append(m["id"])
	return out


static func entry(id: String) -> Dictionary:
	for m in LIST:
		if m["id"] == id:
			return m
	return {}


static func current_id() -> String:
	if _selected != "" and not entry(_selected).is_empty():
		return _selected
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--mode="):
			var id := a.substr(7).to_lower()
			if not entry(id).is_empty():
				return id
	return LIST[0]["id"]


static func display_name(id: String) -> String:
	return entry(id).get("name", id)


static func line(id: String) -> String:
	return entry(id).get("line", "")


static func select(id: String) -> bool:
	if entry(id).is_empty():
		return false
	_selected = id
	return true


static func make() -> Node:
	var m: Node = load(entry(current_id())["path"]).new()
	var link: Node = load(LINK).new()
	link.name = "ModeLink"
	m.add_child(link)
	return m
