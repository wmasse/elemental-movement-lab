extends Node
## Keeps every player's character in the skin that player chose.
##
## The chosen skin lives on the player body as the meta value "skin" (an index into
## Skins.list(element)); scripts/net/puppet.gd carries that number between machines. A
## character is rebuilt whenever its player changes element, and some characters add meshes
## while they run, so this node re-applies the skin when the character node changes and
## re-checks twice a second (see Skins.apply: handled surfaces are skipped).

const Skins = preload("res://scripts/skins/skins.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")

var main                      # scripts/main.gd
var follow_settings := false  # the local player wears what the home screen saved
var _forced := -1             # `-- --skin=N`: fixed index for the local player (tests)
var _t := 0.0
var _el := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skin="):
			_forced = maxi(0, int(a.substr(7)))


func _process(delta: float) -> void:
	_t += delta
	var rescan := _t >= 0.5
	if rescan:
		_t = 0.0
	var me = main.player
	if is_instance_valid(me):
		if _forced >= 0:
			me.set_meta("skin", _forced)
		elif follow_settings and me.el_name != _el:
			_el = me.el_name
			me.set_meta("skin", Skins.index_of(_el, Settings.skin_of(_el)))
		_keep(me, rescan)
	var net = main.net
	if net != null and net.online:
		for id in net.peers:
			_keep(net.peers[id].get("body"), rescan)


func _keep(body, rescan: bool) -> void:
	if body == null or not is_instance_valid(body) or not is_instance_valid(body.character):
		return
	var id := Skins.id_at(body.el_name, int(body.get_meta("skin", 0)))
	if body.character.get_meta("skin_id", "default") != id or (rescan and id != "default"):
		Skins.apply(body.character, body.el_name, id)
