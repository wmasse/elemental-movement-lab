extends Node
## ULTIMATES AND PICKUPS AS OTHER PLAYERS SEE THEM (multiplayer).
##
## Everything travels on the existing one-shot effect channel (player.fx_event ->
## scripts/net/net.gd -> scripts/net/puppet.gd fx()), with names that start with "ult_":
##
##   sent by ult_system.gd for every element
##     "ult_on"    [seconds]              an ult started           "ult_off" [clean]   it ended
##     "ult_pick"  [index, position, s]   a pickup was collected and is gone for s seconds
##     "ult_picks" [i, s, i, s, ...]      every pickup that is gone right now (for someone who joined)
##   sent by an ult itself
##     water: "ult_guard" [on]
##     any other "ult_..." name goes to that element's script: static remote_fx(body, what, args)
##
## The receiving side is fx() below, called with the remote body (a scripts/player.gd whose
## `remote` is true). An ult script that can draw on such a body says so by having a `mirror`
## variable (water, ice): it then gets a Host node on that body, which runs a second copy of the
## ult object in drawing-only mode: start(), physics(), frame(), end(). Earth needs no events:
## its static mirror(body, delta) is called every frame for every remote earth body (tick()).
##
## Everything here is checked (it comes from another machine), does nothing in solo play, and
## every node it makes is a child of the remote body, so it can never outlive that player.

const Worn = preload("res://scripts/skins/worn.gd")
const BASE_PATH := "res://scripts/ultimates/%s.gd"
const NetHook = preload("res://scripts/net/hook.gd")
const HOST_NAME := "UltMirror"
const MAX_TIME := 30.0             # s: no ult is believed to last longer than this
const GRACE := 1.5                 # s past its announced length before a copy ends by itself (lost "ult_off")

static var _scripts := {}          # element -> [script or null, has remote_fx, has mirror(), has `mirror` var]


static func _info(el_name: String) -> Array:
	if not _scripts.has(el_name):
		var path := BASE_PATH % el_name
		var sc = load(path) if ResourceLoader.exists(path) else null
		var info := [sc, false, false, false]
		if sc != null:
			for m in sc.get_script_method_list():
				if m.name == "remote_fx":
					info[1] = true
				elif m.name == "mirror":
					info[2] = true
			for pr in sc.get_script_property_list():
				if pr.name == "mirror":
					info[3] = true
		_scripts[el_name] = info
	return _scripts[el_name]


## An "ult_..." event from the player whose copy is `body`. Returns true when it was handled.
static func fx(body, el_name: String, what: String, a: Array) -> bool:
	if body == null or not is_instance_valid(body) or not what.begins_with("ult_"):
		return false
	match what:
		"ult_pick":
			if a.size() == 3 and typeof(a[0]) == TYPE_INT and typeof(a[1]) == TYPE_VECTOR3 and typeof(a[2]) == TYPE_FLOAT:
				var pk = _pickups(body)
				if pk != null:
					pk.taken_by_other(pk.index_at(a[1], a[0]), clampf(a[2], 0.1, 600.0))
			return true
		"ult_picks":
			var pk2 = _pickups(body)
			if pk2 != null and a.size() % 2 == 0 and a.size() <= 2000:
				for i in range(0, a.size(), 2):
					if typeof(a[i]) == TYPE_INT and typeof(a[i + 1]) == TYPE_FLOAT:
						pk2.set_taken(a[i], clampf(a[i + 1], 0.0, 600.0))
			return true
		"ult_on":
			if a.size() == 1 and typeof(a[0]) == TYPE_FLOAT and is_finite(a[0]):
				_begin(body, el_name, clampf(a[0], 0.0, MAX_TIME))
			return true
		"ult_off":
			var h = body.get_node_or_null(HOST_NAME)
			if h != null:
				h.stop(a.size() == 1 and a[0] == true)
			return true
		"ult_guard":
			var h2 = body.get_node_or_null(HOST_NAME)
			if h2 != null and a.size() == 1 and typeof(a[0]) == TYPE_BOOL and h2.ult != null and h2.ult.has_method("_set_guard"):
				h2.ult._set_guard(a[0])
			return true
	var info := _info(el_name)
	if info[1]:
		return info[0].remote_fx(body, what, a) == true
	return false


## Call every rendered frame on the local machine: ults that mirror without events (earth).
static func tick(delta: float) -> void:
	var net = NetHook.inst
	if net == null or not is_instance_valid(net) or not net.online:
		return
	for id in net.peers:
		var body = net.peers[id]["body"]
		if is_instance_valid(body) and body.el != null and body.visible:
			var info := _info(body.el_name)
			if info[2]:
				Worn.act(body)
				info[0].mirror(body, delta)


## Is an ult showing on this remote body? (for tests and character owners)
static func showing(body) -> bool:
	var h = body.get_node_or_null(HOST_NAME) if body != null and is_instance_valid(body) else null
	return h != null and h.ult != null and not h.ending


static func _pickups(body):
	var root = body.get_parent()
	return root.get_node_or_null("Pickups") if root != null else null


static func _begin(body, el_name: String, seconds: float) -> void:
	var old = body.get_node_or_null(HOST_NAME)
	if old != null and old.ult != null and not old.ending and old.el_name == el_name and body.el_name == el_name:
		# The same ult, announced again for someone who just joined (ult_system.gd does that):
		# it is already showing here. Starting it over would replay its opening and drop what
		# it is doing (the water shield). Only the time left is taken.
		old.ult.time_left = seconds
		return
	if old != null:
		old.name = HOST_NAME + "Old"
		old.stop(false)
	var info := _info(el_name)
	if info[0] == null or not info[3] or body.el_name != el_name:
		return
	var h = load("res://scripts/ultimates/remote.gd").new()
	h.name = HOST_NAME
	h.body = body
	h.el_name = el_name
	body.add_child(h)
	h.begin(info[0], seconds)


# ---------------------------------------------------------------- the Host (one per remote body with an ult showing)

var body
var el_name := ""
var ult                            # a second copy of the ult object, in mirror mode
var ending := false
var _last := Vector3.ZERO
var _last_usec := 0
var _seen := false                 # the body has been put where that player is (see puppet.gd)
const JUMP_SPEED := 70.0           # m/s: faster than any ult moves a body (teleport test)


func begin(script, seconds: float) -> void:
	_last = body.global_position
	_last_usec = Time.get_ticks_usec()
	Worn.act(body)
	ult = script.new()
	ult.p = body
	ult.sys = null
	ult.active = true
	ult.time_left = seconds
	ult.elapsed = 0.0
	ult.start()


func stop(clean: bool) -> void:
	if ult == null:
		queue_free()
		return
	if not ending:
		ending = true
		ult.active = false
		ult.end(clean)
	if not clean or not ult.lingering():
		ult.end(false)
		ult = null
		queue_free()


func _physics_process(delta: float) -> void:
	if ult == null or ending:
		return
	Worn.act(body)
	ult.elapsed += delta
	ult.time_left -= delta
	ult.physics(delta)


func _process(delta: float) -> void:
	if ult == null:
		return
	if body == null or not is_instance_valid(body):
		stop(false)
		return
	var pos: Vector3 = body.global_position
	if not _seen:
		# Just joined: the copy stands at the start of the map until its first position comes.
		# The step from there to where that player really is, is not a teleport.
		_seen = body.visible
		_last = pos
	var moved := pos.distance_to(_last)
	_last = pos
	var vel: Vector3 = body.velocity
	# That player switched element or was teleported (respawn): nothing is left behind.
	# Real clock, not delta: after a frame hitch here the body has honestly moved a long way.
	var now := Time.get_ticks_usec()
	var real := maxf(float(now - _last_usec) / 1000000.0, delta)
	_last_usec = now
	if body.el_name != el_name or moved > 12.0 + maxf(vel.length(), JUMP_SPEED) * real * 2.0:
		stop(false)
		return
	Worn.act(body)
	ult.frame(delta)
	if ending:
		if not ult.lingering():
			stop(false)
	elif ult.time_left < -GRACE:
		stop(true)


func _exit_tree() -> void:
	if ult != null:
		ult.end(false)
		ult = null
