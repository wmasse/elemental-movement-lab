extends Node
## ULTIMATES: the generic part. A child node of the local player (player.ult).
##
## Owns the ult charge (0..100, separate from the energy bar), the "ultimate" key (X), and
## the one active ult object (scripts/ultimates/<element>.gd, see base.gd). It also hosts the
## pickup buffs (scripts/pickups/buffs.gd) and starts the map pickups (scripts/pickups/pickups.gd),
## so the player body needs only one hook for all of it.
##
## How the charge works (modelled on Overwatch: a slow passive trickle so everyone gets one
## eventually, most of it earned by playing well, nothing earned while the ult is running,
## all of it spent on use):
##   + charge_passive every second
##   + charge_per_metre for every metre travelled faster than charge_speed_from
##   + charge_air every second of real airtime
##   + charge_cast for every ability used, more when abilities are chained quickly
##   + pickups (add_charge)
##
## Public: charge, is_ready(), is_active(), time_left(), time_frac(), title(), has_ult(),
## add_charge(n), start_ult(), end_ult(clean), blocks(from, to), signals ult_started/ult_ended.
## Dev: `-- --ultready` keeps the charge full (a time-trial run made with it counts as practice).

signal ult_started(element: String)
signal ult_ended(element: String)

const BASE_PATH := "res://scripts/ultimates/%s.gd"
const NetHook = preload("res://scripts/net/hook.gd")
const Remote = preload("res://scripts/ultimates/remote.gd")
const Buffs = preload("res://scripts/pickups/buffs.gd")
const PICKUPS_PATH := "res://scripts/pickups/pickups.gd"

# ---- charge tuning (percent of a full ult) ----
var charge_passive := 0.55        # per second, always (alone: a full ult in ~3 minutes)
var charge_speed_from := 10.0     # m/s: moving faster than this earns charge
var charge_per_metre := 0.04      # per metre travelled above that speed (25 m/s -> 0.6 / s)
var charge_speed_cap := 30.0      # speed above this earns no extra
var charge_air := 0.35            # per second while airborne for longer than charge_air_after
var charge_air_after := 0.4       # s of airtime before it counts (a hop is not flying)
var charge_cast := 1.5            # per ability used
var charge_chain_window := 3.0    # s: another ability inside this window continues a chain
var charge_chain_bonus := 0.5     # each link of a chain is worth this much more (x1, x1.5, x2 ...)
var charge_chain_max := 4         # chain multiplier stops growing after this many links
var cancel_after := 0.75          # s: pressing the key again after this long ends the ult early (0 = never)
var run_start_charge := 0.0       # time trial: charge is set to this when the clock starts (fair runs)

# ---- state ----
var p                              # the player body
var charge := 0.0                  # 0..100
var always_ready := false          # dev: --ultready
var ult                            # active ult object, or null
var _linger: Array = []            # ended ults whose visuals are still finishing
var buffs                          # scripts/pickups/buffs.gd
var pickups                        # scripts/pickups/pickups.gd node, or null (--nopickups)
var _scripts := {}                 # element -> script or null
var _el_obj
var _el_name := ""
var _prev_pos := Vector3.ZERO
var _have_prev := false
var _prev_since := 99.0
var _prev_mode := ""
var _chain := 0
var _chain_t := 99.0
var _mode_state := -1
var note := ""                     # short HUD message beside the meter (see hud_ext.gd)
var note_stamp := -100000          # msec tick it was set
var _peer_count := 0
var _tell_in := 0.0
var _announce_left := 0.0         # s for which a running ult keeps telling a newcomer where it is
var _announce_in := 0.0
var _fov_applied := 0.0
var ready_stamp := -100000         # msec tick when the charge last became full (HUD flash)
var gain_stamp := -100000          # msec tick of the last chunk gained (HUD flash)


class FovPre extends Node:
	## Runs just before the player's _process and takes last frame's FOV kick off again, so the
	## player's own FOV smoothing never sees it (no drift, no change to player.gd's formula).
	var sys
	func _process(_d: float) -> void:
		if sys != null and sys._fov_applied != 0.0 and sys.p != null and sys.p.cam != null:
			sys.p.cam.fov -= sys._fov_applied
			sys._fov_applied = 0.0


func _ready() -> void:
	if not InputMap.has_action("ultimate"):
		InputMap.add_action("ultimate")
		var ev := InputEventKey.new()
		ev.physical_keycode = KEY_X
		InputMap.action_add_event("ultimate", ev)
	if not InputMap.has_action("ult_guard"):
		InputMap.add_action("ult_guard")
		var ev2 := InputEventKey.new()
		ev2.physical_keycode = KEY_V
		InputMap.action_add_event("ult_guard", ev2)
	always_ready = "--ultready" in OS.get_cmdline_user_args()
	if always_ready:
		charge = 100.0

	var pre := FovPre.new()
	pre.sys = self
	pre.process_priority = -100
	add_child(pre)

	buffs = Buffs.new()
	buffs.p = p
	buffs.sys = self
	if not "--nopickups" in OS.get_cmdline_user_args():
		_spawn_pickups.call_deferred()


func _spawn_pickups() -> void:
	var root: Node = p.get_parent()
	if root == null:
		return
	pickups = load(PICKUPS_PATH).new()
	pickups.name = "Pickups"
	pickups.player = p
	pickups.world = root.get("world")
	root.add_child(pickups)
	pickups.collected.connect(_on_collected)


# ---------------------------------------------------------------- multiplayer (see remote.gd)

func _online() -> bool:
	var net = NetHook.inst
	return net != null and is_instance_valid(net) and net.online


func _on_collected(i: int, _kind: String) -> void:
	if is_instance_valid(pickups) and i < pickups.items.size():
		p.fx_event("ult_pick", [i, pickups.items[i].pos, float(pickups.items[i].left)])


## Someone joined: tell them which pickups are gone right now (everyone does; it is idempotent).
func _net_tick(delta: float) -> void:
	Remote.tick(delta)
	var n: int = NetHook.inst.peers.size() if _online() else 0
	if n > _peer_count:
		_tell_in = 1.0
		_announce_left = 2.0
	_peer_count = n
	# A running ult says so several times over the first two seconds, so a newcomer sees it as soon as
	# their game knows this player, and not a second later. Whoever shows it already only takes the time
	# left. Some ults also say where they are (announce(): the Phoenix, the arms that hold).
	if _announce_left > 0.0:
		_announce_left -= delta
		_announce_in -= delta
		if _announce_in <= 0.0 and n > 0 and ult != null:
			_announce_in = 0.15
			p.fx_event("ult_on", [float(ult.time_left)])
			if ult.has_method("announce"):
				ult.announce()
	if _tell_in > 0.0:
		_tell_in -= delta
		if _tell_in <= 0.0 and n > 0:
			if is_instance_valid(pickups):
				var list := []
				for i in pickups.items.size():
					if pickups.items[i].left > 0.0:
						list.append(i)
						list.append(float(pickups.items[i].left))
				if not list.is_empty():
					p.fx_event("ult_picks", list)
			# Re-announce a running ult to a late joiner even when pickups are off.
			if ult != null:
				p.fx_event("ult_on", [float(ult.time_left)])
				if ult.get("guarding") == true:
					p.fx_event("ult_guard", [true])      # water: the newcomer sees the raised shield too


func _exit_tree() -> void:
	end_ult(false)
	for u in _linger:
		u.end(false)
	_linger.clear()
	if is_instance_valid(pickups):
		pickups.queue_free()


# ---------------------------------------------------------------- queries

func has_ult(element := "") -> bool:
	if element == "":
		element = p.el_name
	if not _scripts.has(element):
		var path := BASE_PATH % element
		_scripts[element] = load(path) if ResourceLoader.exists(path) else null
	return _scripts[element] != null


func is_ready() -> bool:
	return charge >= 100.0 and ult == null and has_ult()


func is_active() -> bool:
	return ult != null


func time_left() -> float:
	return ult.time_left if ult != null else 0.0


## 1 at the start of the ult, 0 at its end.
func time_frac() -> float:
	if ult == null:
		return 0.0
	return clampf(ult.time_left / maxf(ult.duration(), 0.01), 0.0, 1.0)


func title() -> String:
	if ult != null:
		return ult.title()
	return _info(p.el_name)[0]


func help() -> String:
	return _info(p.el_name)[1]


var _infos := {}


func _info(element: String) -> Array:
	if not _infos.has(element):
		if has_ult(element):
			var u = _scripts[element].new()
			_infos[element] = [u.title(), u.help()]
		else:
			_infos[element] = ["", ""]
	return _infos[element]


func add_charge(amount: float) -> void:
	if ult != null:
		return                         # nothing is earned while the ult runs
	var was := charge
	charge = clampf(charge + amount, 0.0, 100.0)
	if amount >= 1.0:
		gain_stamp = Time.get_ticks_msec()
	if was < 100.0 and charge >= 100.0:
		ready_stamp = Time.get_ticks_msec()


## Future modes: does the active ult stop something travelling from `from` to `to`?
func blocks(from: Vector3, to: Vector3) -> bool:
	return ult != null and ult.has_method("blocks") and ult.blocks(from, to)


## Extra animation-state keys for the character (called from player.anim_state()):
##   "ult": "" or the element whose ult is running      "ult_t": seconds since it started
##   "ult_left": seconds left                            plus whatever the ult adds (e.g. "ult_guard")
func add_state(st: Dictionary) -> void:
	if ult == null:
		st["ult"] = ""
		return
	st["ult"] = _el_name
	st["ult_t"] = ult.elapsed
	st["ult_left"] = ult.time_left
	st.merge(ult.anim_state(), true)


# ---------------------------------------------------------------- start / end

func start_ult() -> bool:
	if ult != null or not has_ult() or (charge < 100.0 and not always_ready):
		return false
	var u = _scripts[p.el_name].new()
	u.p = p
	u.sys = self
	if not u.can_start():
		return false
	ult = u
	_el_obj = p.el
	_el_name = p.el_name
	charge = 0.0
	u.active = true
	u.time_left = u.duration()
	u.elapsed = 0.0
	u.start()
	p.fx_event("ult_on", [float(u.time_left)])     # multiplayer: see scripts/ultimates/remote.gd
	ult_started.emit(_el_name)
	return true


func end_ult(clean := true) -> void:
	if ult == null:
		return
	var u = ult
	ult = null
	u.active = false
	u.time_left = 0.0
	u.end(clean)
	u.restore_all()
	if is_inside_tree():
		p.fx_event("ult_off", [clean])
	if clean and u.lingering():
		_linger.append(u)
	if always_ready:
		charge = 100.0
	ult_ended.emit(_el_name)


# ---------------------------------------------------------------- ticks

func _physics_process(delta: float) -> void:
	if p == null or p.el == null:
		return
	var pos: Vector3 = p.global_position
	var jumped := false
	if _have_prev:
		# A respawn, a run restart or any other teleport: nothing may carry across it.
		jumped = pos.distance_to(_prev_pos) > maxf(12.0, p.velocity.length() * delta * 4.0)
	# A respawn or run restart from close by is too short a hop to see: go by the key as well.
	for act in ["respawn", "restart_run"]:
		if InputMap.has_action(act) and Input.is_action_just_pressed(act):
			jumped = true
	if ult != null and (p.el != _el_obj or p.el_name != _el_name or jumped):
		end_ult(false)
	if jumped:
		for u in _linger:
			u.end(false)
		_linger.clear()
		buffs.clear()
	_mode_bridge(jumped)

	if ult == null:
		_earn(delta, pos)
	_prev_pos = pos
	_have_prev = true

	if Input.is_action_just_pressed("ultimate"):
		if ult == null:
			start_ult()
		elif cancel_after > 0.0 and ult.elapsed > cancel_after:
			end_ult(true)

	if ult != null:
		ult.elapsed += delta
		ult.time_left -= delta
		ult.physics(delta)
		if ult != null and ult.time_left <= 0.0:
			end_ult(true)
	buffs.physics(delta)
	if always_ready and ult == null:
		charge = 100.0


func _earn(delta: float, pos: Vector3) -> void:
	var gain := charge_passive * delta
	if _have_prev:
		var sp: float = p.velocity.length()
		if sp > charge_speed_from:
			var moved := minf(pos.distance_to(_prev_pos), charge_speed_cap * delta)
			gain += moved * charge_per_metre * clampf((sp - charge_speed_from) / 5.0, 0.0, 1.0)
	if p.air_time > charge_air_after:
		gain += charge_air * delta
	# An ability was used: an instant cast resets el.since_cast, a held one changes the mode.
	_chain_t += delta
	var st: Dictionary = p.el.vis()
	var since: float = st.get("since_cast", 99.0)
	var mode: String = st.get("mode", "")
	var cast := since < _prev_since - 0.05 or (mode != "" and mode != _prev_mode)
	_prev_since = since
	_prev_mode = mode
	if cast:
		_chain = mini(_chain + 1, charge_chain_max) if _chain_t < charge_chain_window else 1
		_chain_t = 0.0
		gain += charge_cast * (1.0 + charge_chain_bonus * (_chain - 1))
	elif _chain_t > charge_chain_window:
		_chain = 0
	var was := charge
	charge = minf(100.0, charge + gain)
	if was < 100.0 and charge >= 100.0:
		ready_stamp = Time.get_ticks_msec()


## Time trial: a run starts with an empty ult (so waiting at the start line buys nothing) and a
## restart puts every pickup back. Works with any mode object that has `state` (0 = idle,
## 1 = running) and start_position(); does nothing without one.
func _mode_bridge(jumped: bool) -> void:
	var root: Node = p.get_parent()
	var mode = root.get("mode") if root != null else null
	if mode == null or mode.get("state") == null:
		return
	var st: int = mode.state
	if st != _mode_state:
		if st == 1 and _mode_state == 0:
			if always_ready:
				mode.set("practice", true)
			else:
				if ult != null or charge > run_start_charge + 1.0:
					# say why the meter just emptied, so it never looks like a bug
					note = "RUN STARTED: ULT RESET"
					note_stamp = Time.get_ticks_msec()
				end_ult(true)
				charge = minf(charge, run_start_charge)
		if st == 0 and _mode_state > 0:
			_on_restart()
		_mode_state = st
	elif st == 0 and jumped and mode.has_method("start_position"):
		if p.global_position.distance_to(mode.start_position()) < 3.0:
			_on_restart()
	if always_ready and st == 1:
		mode.set("practice", true)


func _on_restart() -> void:
	end_ult(false)
	if not always_ready:
		charge = 0.0
	buffs.clear()
	# online the pickups are shared: one player's restart must not put them back for everyone
	if is_instance_valid(pickups) and not _online():
		pickups.reset_all()


func _process(delta: float) -> void:
	if p == null:
		return
	_net_tick(delta)
	if ult != null:
		ult.frame(delta)
	var i := 0
	while i < _linger.size():
		var u = _linger[i]
		u.frame(delta)
		if u.lingering():
			i += 1
		else:
			u.end(false)
			_linger.remove_at(i)
	var kick := 0.0
	if ult != null:
		kick += ult.fov_kick()
	buffs.frame(delta)
	kick += buffs.fov_kick()
	if kick != 0.0 and p.cam != null:
		p.cam.fov += kick
		_fov_applied = kick
