extends Node
## Keeps every player's character in the skin that player chose.
##
## The chosen skin lives on the player body as the meta value "skin" (an index into
## Skins.list(element)); scripts/net/puppet.gd carries that number between machines. A
## A mythic's parts and colourway are the meta value "skin_parts" and its charge "skin_charge". A
## character is rebuilt whenever its player changes element, and some characters add meshes
## while they run, so this node re-applies the skin when the character node changes and
## re-checks twice a second (see Skins.apply: handled surfaces are skipped).

const Skins = preload("res://scripts/skins/skins.gd")
const Worn = preload("res://scripts/skins/worn.gd")
const Settings = preload("res://scripts/ui/settings/settings.gd")

var main                      # scripts/main.gd
var follow_settings := false  # the local player wears what the home screen saved
var _forced := -1             # `-- --skin=N`: fixed index for the local player (tests)
var _way := -1                # `-- --skinway=N`: packed mythic choice for the local player (tests)
var _charge := -1.0           # `-- --charge=0.66`: a mythic's charge held there (pictures, tests)
var _t := 0.0
var _el := ""


func _ready() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--skin="):
			_forced = maxi(0, int(a.substr(7)))
		elif a.begins_with("--skinway="):
			_way = maxi(0, int(a.substr(10)))
		elif a.begins_with("--charge="):
			_charge = clampf(float(a.substr(9)), 0.0, 1.0)


func _process(delta: float) -> void:
	_t += delta
	var rescan := _t >= 0.5
	if rescan:
		_t = 0.0
		Worn.simple = Settings.val("skin_fx") == "simple"
	var me = main.player
	if is_instance_valid(me):
		if _forced >= 0:
			me.set_meta("skin", _forced)
		elif follow_settings and me.el_name != _el:
			_el = me.el_name
			me.set_meta("skin", Skins.index_of(_el, Settings.skin_of(_el)))
			me.set_meta("skin_parts", Settings.skin_choice(_el, Settings.skin_of(_el)))
		if _way >= 0:
			me.set_meta("skin_parts", _way)
		_keep(me, rescan)
		var skin = Worn.skin_of(me)
		if skin != null and not skin.slots.is_empty():      # a mythic: play fills its charge
			me.set_meta("skin_charge", clampf(skin.charge(me, float(me.get_meta("skin_charge", 0.0)), delta), 0.0, 1.0) if _charge < 0.0 else _charge)
	var net = main.net
	if net != null and net.online:
		for id in net.peers:
			_keep(net.peers[id].get("body"), rescan)


func _keep(body, rescan: bool) -> void:
	if body == null or not is_instance_valid(body) or not is_instance_valid(body.character):
		return
	var id := Skins.id_at(body.el_name, int(body.get_meta("skin", 0)))
	var choice := int(body.get_meta("skin_parts", 0))
	var ch: Node = body.character
	if ch.get_meta("skin_id", "default") != id or ch.get_meta("skin_choice", choice) != choice or (rescan and id != "default"):
		Skins.apply(ch, body.el_name, id, choice)
	# The kit made its flames, ropes and storms when it was entered. If the skin they should have
	# is another one now (it was sent a moment later, or the setting changed), make them again.
	var tag := Worn.tag(Worn.of(body))
	if body.get_meta("skin_kit", ["", ""]) != [body.el_name, tag]:
		var was: Array = body.get_meta("skin_kit", ["", ""])
		body.set_meta("skin_kit", [body.el_name, tag])
		if body.el != null and (tag != "" or (was[0] == body.el_name and was[1] != "")):
			Worn.act(body)
			body.el.exit()
			body.el.enter()
