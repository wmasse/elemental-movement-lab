extends Node
## The sounds of one player body: yours, or a remote player's copy.
##
## It only WATCHES the body (speed, floor, surface, sliding, what the kit is doing, whether an
## ultimate runs) and LISTENS to its fx_fired signal (the one-shot ability effects the kits
## already report for multiplayer). The kits themselves know nothing about sound.
##
## Your own body's sounds are not placed in the world (they would swing about with the
## camera); things that happen at a place (a blast, a slam crater) are. A remote player's
## sounds are all placed at that player and a little quieter, and they get no wind.

const Table = preload("res://scripts/audio/sound_table.gd")
const Worn = preload("res://scripts/skins/worn.gd")

# ---- tuning ----
var step_min_speed := 2.0        # m/s: slower than this makes no footsteps
var stride_base := 1.1           # metres per step standing still...
var stride_per_speed := 0.17     # ...plus this per m/s (9 m/s run = 2.6 m = 3.4 steps a second)
var stride_max := 3.6
var step_rate_max := 4.6         # never more steps a second than this, however fast you are carried
var ice_step_below := 8.0        # on ice you walk below this speed and skate above it
var skate_from := 3.0            # m/s where the skate loop starts to fade in
var skate_full := 18.0
var jump_up := Vector2(5.0, 13.0) # m/s upward when leaving the floor that counts as a jump (more is a launch: the ability's own sound covers it)
var land_min_air := 0.18         # s in the air before a landing makes a sound
var land_hard_from := 15.0       # m/s downward: the heavy landing takes over from the soft one
var land_full := 34.0            # m/s downward at which a landing is at full volume
var wind_from := 5.0             # m/s: the low wind layer starts here...
var wind_full := 30.0            # ...and is at full volume here
var wind_high_from := 17.0       # the bright layer comes in later: it is what "very fast" sounds like
var wind_high_full := 50.0
var wind_margin := 1.5           # m/s above its start speed a layer needs...
var wind_start_after := 0.5      # ...for this long before it begins (a hop on the spot never gets there)...
var wind_at_once := 9.0          # ...or this far above it, and it begins at once (a launch)
var wind_stop_after := 1.0       # s below the start speed before it ends
var launch_up := 13.5            # m/s upward...
var launch_kick := 8.0           # ...gained this suddenly counts as a launch
var launch_window := 0.5         # s after a geyser or blast of your own in which a launch belongs to it
var water_depth := 0.08          # m the feet may be above a map's water and still be in it
var wind_pitch := Vector2(0.8, 1.35)    # pitch of both layers at 0 and at wind_high_full
var wind_ground := 0.8           # wind is a little quieter with feet on the floor
var loop_speed_pitch := 0.18     # ability loops rise this much in pitch by speed_ref
var speed_ref := 40.0
var mode_hold := 0.12            # s a kit mode must be gone before it counts as ended (hover flickers at its climb limit)
var teleport_dist := 12.0        # a move this far in one tick is a respawn, not travel

var audio                         # scripts/audio/audio.gd
var p                             # the body (scripts/player.gd)

var _remote := false
var _map_step := "step_stone"
var _stride := 0.0
var _was_floor := true
var _air := 0.0
var _prev_vel := Vector3.ZERO
var _prev_pos := Vector3.ZERO
var _was_sliding := false
var _el_name := ""
var _mode_key := ""
var _mode_gone := 0.0             # s since the running mode was last seen
var _ult_on := false
var _ready_stamp := -100000
var _loops := {}                  # sound name -> audio Loop
var _mode_loop                    # the Loop of the kit mode that is running, or null
var _water := {}                  # this map's own water (Table.MAP_WATER), or empty
var _wind_on := [false, false]    # low and high layer
var _wind_t := [0.0, 0.0]
var _vy_slow := 0.0               # upward speed, following rises only slowly: shows a sudden kick
var _fx_at := {}                  # effect event -> audio clock when it last came
var _ult_loop_name := ""
var _hauling := false             # an arm of the water ultimate hauls this body
var _guarding := false
var _skin = null                  # scripts/skins/: the skin whose sounds this body makes


func _ready() -> void:
	process_physics_priority = 100    # after the body and its puppet have moved
	_remote = p.remote
	_el_name = p.el_name
	_prev_pos = p.global_position
	var id := ""
	if audio.main.get("world") != null:
		id = load("res://scripts/world/maps.gd").current_id()
	_map_step = Table.GROUND_STEP.get(id, Table.GROUND_STEP[""])
	_water = Table.MAP_WATER.get(id, {})
	if p.get("ult") != null:
		_ready_stamp = p.ult.ready_stamp
	p.fx_fired.connect(_on_fx)
	p.tree_exiting.connect(_gone)


func _gone() -> void:
	for l in _loops.values():
		audio.drop(l)
	_loops.clear()
	queue_free()


# ---------------------------------------------------------------- helpers

## One-shot from this body: not placed for you, placed at the body for a remote player.
func _say(name: String, gain_db := 0.0, pitch_mul := 1.0) -> void:
	if name == "":
		return
	name = Worn.sound(name, _skin)
	if _remote:
		audio.play(name, p.global_position, gain_db + Table.REMOTE_DB, pitch_mul)
	else:
		audio.play(name, null, gain_db, pitch_mul)


## One-shot at a place in the world.
func _say_at(name: String, at: Vector3, gain_db := 0.0) -> void:
	audio.play(Worn.sound(name, _skin), at, gain_db + (Table.REMOTE_DB if _remote else 0.0))


func _loop(name: String):
	name = Worn.sound(name, _skin)
	if not _loops.has(name):
		_loops[name] = audio.loop(name, p if _remote else null)
	return _loops[name]


func _level(name: String, level: float, pitch := 1.0) -> void:
	var l = _loop(name)
	if l != null:
		l.level = level * (db_to_linear(Table.REMOTE_DB) if _remote else 1.0)
		l.pitch = pitch


# ---------------------------------------------------------------- every tick

func _physics_process(delta: float) -> void:
	if p.el == null or not p.visible:
		return
	var pos: Vector3 = p.global_position
	var vel: Vector3 = p.velocity
	var on_floor: bool = p.remote_anim.get("on_floor", false) if _remote else p.is_on_floor()
	var speed := vel.length()
	var hspeed := Vector2(vel.x, vel.z).length()

	# A respawn or restart: nothing carries across it.
	if pos.distance_to(_prev_pos) > maxf(teleport_dist, speed * delta * 4.0):
		_was_floor = on_floor
		_air = 0.0
		_stride = 0.0
		_prev_vel = vel
		_vy_slow = vel.y
	_prev_pos = pos

	if p.el_name != _el_name:
		_el_name = p.el_name
		_end_mode(false)
		if not _remote:
			_say("el_switch", 0.0, Table.ELEMENT_PITCH.get(_el_name, 1.0))

	_wear(speed)
	_floor_sounds(delta, on_floor, hspeed)
	_launch(delta, vel.y)
	_wind(delta, speed, on_floor)
	_kit_mode(delta, speed)
	_ultimate()

	_was_floor = on_floor
	_prev_vel = vel


## Standing in water that is part of the map, not in a built puddle (that one is p.surface "water").
## The sounds of the skin this player wears, and its own loop that follows their speed (skin.motion).
func _wear(speed: float) -> void:
	var skin = Worn.of(p)
	if skin != _skin:
		for l in _loops.values():       # the old skin's loops fade out
			if l != null:
				l.level = 0.0
		_mode_loop = null
		_mode_key = ""
		_skin = skin
		if skin != null:
			for k in skin.sounds:       # read the files now, not at the first blast
				audio._sound_streams(Worn.sound(k, skin))
	if skin == null or skin.motion.is_empty():
		return
	var m: Dictionary = skin.motion
	var lo: float = m.get("from", 4.0)
	var k := clampf((speed - lo) / maxf(float(m.get("full", 30.0)) - lo, 0.1), 0.0, 1.0)
	var pitch: float = lerpf(m.get("slow", 0.8), m.get("fast", 1.3), k)
	if _ult_on:
		pitch = m.get("ult", pitch)
	_level("motion", 0.0 if speed < lo else clampf(0.45 + k, 0.0, 1.0), pitch)


func _in_map_water() -> bool:
	if _water.is_empty() or p.surface != "ground":
		return false
	var at: Vector3 = p.global_position
	if at.y - p.HALF_HEIGHT > float(_water.y) + water_depth:
		return false
	return not _water.has("r") or Vector2(at.x, at.z).distance_to(_water.at) < float(_water.r)


func _floor_sounds(delta: float, on_floor: bool, hspeed: float) -> void:
	var surface: String = p.surface
	var wading := on_floor and _in_map_water()
	if wading:
		surface = "water"
	var sliding: bool = p.sliding and on_floor

	if on_floor and not _was_floor:
		# Landing. An earth slam has its own landing (the "slam" effect), so it is skipped here.
		var impact := -_prev_vel.y
		if _air >= land_min_air and _mode_key != "earth:slam":
			var k := clampf((impact - 4.0) / (land_full - 4.0), 0.0, 1.0)
			if impact >= land_hard_from:
				_say("land_hard", lerpf(-7.0, 2.0, k))
			else:
				_say("land_soft", lerpf(-8.0, 0.0, k * 2.5))
			if wading:
				_say("splash", lerpf(-5.0, 3.0, k))
			elif surface != "ground":
				_say(Table.SURFACE_STEP.get(surface, ""), -3.0)
		_stride = 0.0
	elif _was_floor and not on_floor and p.velocity.y >= jump_up.x and p.velocity.y <= jump_up.y:
		_say("jump")
	_air = 0.0 if on_floor else _air + delta

	# Footsteps: one per stride, and the stride grows with speed. Only while the player is
	# running: a body skidding along after a blast has no footsteps.
	var skating := surface == "ice" and hspeed >= ice_step_below
	var running: bool = p.wish_dir != Vector3.ZERO
	if on_floor and running and not sliding and not skating and hspeed >= step_min_speed:
		_stride += hspeed * delta
		var stride := maxf(minf(stride_base + stride_per_speed * hspeed, stride_max), hspeed / step_rate_max)
		if _stride >= stride:
			_stride -= stride
			var step: String = _map_step if surface == "ground" else Table.SURFACE_STEP.get(surface, _map_step)
			_say(step, lerpf(-6.0, 0.0, clampf(hspeed / 12.0, 0.0, 1.0)))

	if sliding and not _was_sliding:
		_say("splash" if wading else "slide_start", -4.0 if wading else 0.0)
	_was_sliding = sliding
	_level("wade_loop", clampf(hspeed / 14.0, 0.25, 1.0) * (1.0 if sliding else 0.6) if wading and hspeed > 1.5 else 0.0,
		0.9 + 0.3 * clampf(hspeed / 30.0, 0.0, 1.0))
	_level("slide_loop", clampf(hspeed / 14.0, 0.35, 1.0) if sliding and not wading else 0.0, 0.9 + 0.3 * clampf(hspeed / 30.0, 0.0, 1.0))
	var skate := on_floor and surface == "ice" and not sliding
	_level("ice_skate_loop", smoothstep(skate_from, skate_full, hspeed) if skate else 0.0,
		0.85 + 0.35 * clampf(hspeed / 34.0, 0.0, 1.0))


## Thrown upward by your own ability (a pillar, a geyser, a blast): an accent of its own, where
## a hop has the plain jump. Seen from the body: a big upward speed that came all at once.
func _launch(delta: float, vy: float) -> void:
	_vy_slow = minf(vy, _vy_slow + 80.0 * delta)
	if vy < launch_up or vy - _vy_slow < launch_kick:
		return
	_vy_slow = vy
	var l: Dictionary = Table.LAUNCH.get(_el_name, {})
	if l.is_empty() or p.el.vis_mode == "tide":      # Stone Tide climbs in steps of its own
		return
	if l.after == "" or audio.now() - float(_fx_at.get(l.after, -100.0)) < launch_window:
		_say(l.ev)


## Whether a wind layer is running: it takes a while over its start speed to begin and a while
## under it to end, so hopping or stopping for a moment does not switch it on and off.
func _wind_gate(i: int, delta: float, speed: float, from: float) -> bool:
	if _wind_on[i]:
		_wind_t[i] = 0.0 if speed >= from else _wind_t[i] + delta
		if _wind_t[i] >= wind_stop_after:
			_wind_on[i] = false
			_wind_t[i] = 0.0
	else:
		_wind_t[i] = _wind_t[i] + delta if speed > from + wind_margin else 0.0
		if _wind_t[i] >= wind_start_after or speed > from + wind_at_once:
			_wind_on[i] = true
			_wind_t[i] = 0.0
	return _wind_on[i]


## The sound of speed: two layers of rushing air that rise in level and pitch with velocity.
func _wind(delta: float, speed: float, on_floor: bool) -> void:
	if _remote:
		return
	var pitch := lerpf(wind_pitch.x, wind_pitch.y, clampf(speed / wind_high_full, 0.0, 1.0))
	var ground := wind_ground if on_floor else 1.0
	# while a layer runs it never goes quite silent, or its loop would stop and start again
	_level("wind_low_loop", maxf(smoothstep(wind_from, wind_full, speed) * ground, 0.002) if _wind_gate(0, delta, speed, wind_from) else 0.0, pitch)
	_level("wind_high_loop", maxf(smoothstep(wind_high_from, wind_high_full, speed) * ground, 0.002) if _wind_gate(1, delta, speed, wind_high_from) else 0.0, pitch)


## What the kit is doing right now (the "mode" of its vis()): a start sound, a loop, an end sound.
func _kit_mode(delta: float, speed: float) -> void:
	var mode := String(p.el.vis().get("mode", ""))
	var key := "%s:%s" % [_el_name, mode] if mode != "" else ""
	if key == _mode_key:
		_mode_gone = 0.0
	elif key == "" and _mode_gone < mode_hold:
		_mode_gone += delta          # maybe only a flicker: keep the loop going a moment longer
	else:
		_end_mode(true)
		_mode_gone = 0.0
		_mode_key = key
		var m: Dictionary = Table.MODES.get(key, {})
		_say(m.get("start", ""))
		if m.has("loop"):
			_mode_loop = _loop(m.loop)
	if _mode_loop != null:
		_mode_loop.level = db_to_linear(Table.REMOTE_DB) if _remote else 1.0
		_mode_loop.pitch = 1.0 + loop_speed_pitch * clampf(speed / speed_ref, 0.0, 1.0)


func _end_mode(with_sound: bool) -> void:
	if _mode_loop != null:
		_mode_loop.level = 0.0
		_mode_loop = null
	if with_sound:
		_say(Table.MODES.get(_mode_key, {}).get("stop", ""))
	_mode_key = ""


func _ultimate() -> void:
	var on := false
	if _remote:
		var mirror = p.get_node_or_null("UltMirror")    # scripts/ultimates/remote.gd
		var bird = p.get_node_or_null("UltFireRemote")  # scripts/looks/ult_fire/remote.gd
		on = (mirror != null and not mirror.get("ending")) or (bird != null and bird.phase != "") \
			or (_el_name == "earth" and p.el.vis_mode == "tide")
	elif p.get("ult") != null:
		on = p.ult.ult != null
		if p.ult.ready_stamp != _ready_stamp:
			_ready_stamp = p.ult.ready_stamp
			_say("ult_ready")
	if on != _ult_on:
		_ult_on = on
		_say("ult_start_" + _el_name if on else "ult_end")
		if _ult_loop_name != "":
			_level(_ult_loop_name, 0.0)
		_ult_loop_name = "ult_loop_" + _el_name if on else ""
		_guarding = false
	if _ult_loop_name != "":
		_level(_ult_loop_name, 1.0)
	_level("ult_loop", 1.0 if on else 0.0, Table.ELEMENT_PITCH.get(_el_name, 1.0))
	_haul()


## The water ultimate hauling: the taut arm, higher the faster it goes.
func _haul() -> void:
	var u = null
	if _ult_on and _el_name == "water":
		if _remote:
			var mirror = p.get_node_or_null("UltMirror")
			u = mirror.get("ult") if mirror != null else null
		elif p.get("ult") != null:
			u = p.ult.ult
	var k: float = u.grip if u != null and "grip" in u else 0.0
	if k > 0.01:
		_level("ult_water_haul", k, lerpf(0.88, 1.2, clampf(p.velocity.length() / 55.0, 0.0, 1.0)))
		_hauling = true
	elif _hauling:
		_hauling = false
		_level("ult_water_haul", 0.0)


# ---------------------------------------------------------------- one-shot ability effects

## `args` can come from another machine: nothing in it is trusted.
func _on_fx(what: String, args: Array) -> void:
	if what == "ult_pick":
		_pickup(args)
		return
	_fx_at[what] = audio.now()
	if what == "ult_guard":              # [on]; sent again for everyone when a player joins
		var up: bool = args.size() == 1 and args[0] is bool and args[0]
		if up and not _guarding:
			_say("ult_guard")
		_guarding = up
		return
	var f: Dictionary = Table.FX.get("%s:%s" % [p.el_name, what], {})
	if f.is_empty():
		return
	if f.has("at"):
		var i: int = f.at
		if i < args.size() and typeof(args[i]) == TYPE_VECTOR3 and args[i].is_finite():
			_say_at(f.ev, args[i])
			return
	_say(f.ev)


## Someone took a pickup: args are [index, position, seconds until it is back].
func _pickup(args: Array) -> void:
	if args.size() < 2 or typeof(args[0]) != TYPE_INT or typeof(args[1]) != TYPE_VECTOR3 or not args[1].is_finite():
		return
	var kind := "energy"
	var pickups = p.get_parent().get_node_or_null("Pickups")
	if pickups != null and args[0] >= 0 and args[0] < pickups.items.size():
		kind = pickups.items[args[0]].kind
	if _remote:
		_say_at("pickup_" + kind, args[1])
	else:
		_say("pickup_" + kind)
