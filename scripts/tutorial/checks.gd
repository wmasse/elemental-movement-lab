extends RefCounted
## Did the player do it? Watches the real game (the body, the kit's state, its effect events and
## the built pieces) and answers each step's `need` with a number from 0 to 1; 1 = done.
## Only reads: it never changes movement or the kits. tick() runs once per physics tick, after
## the player has moved.
##
## To add a check: write `func c_<name>(args) -> float` and use ["<name>", ...] in steps.gd.
## Everything in the "since the step began" block is cleared by reset().

const MELT_BITE := 0.05            # share of a piece of ice that has to go for "you melted it"

var p                              # the player body
var line                           # line.gd: the rings of the closing run, or null

# ---- watched all the time ----
var mode := ""                     # the kit's current mode ("jet", "swing", "trail", ...)
var _prev_mode := ""
var _prev_sliding := false
var _prev_pos := Vector3.ZERO
var _floor = null                  # the built piece underfoot, or null
var _trail_y := 0.0                # feet height when the current ice road began
var _thrown := false               # in the air since an Earth pillar threw the player
var _build_age := 99.0             # seconds since the last pillar / ramp
var _smash_age := 99.0             # seconds since Earth last hit something (slam or build)
var _broke_age := 99.0             # seconds since a piece of ice was broken before its time
var _blast_age := 99.0
var _wall_age := 99.0              # seconds since an ice wall went up at speed
var _ramp = null                   # the ramp last stood on
var _ramp_air := 0.0
var _off_ramp := false             # in the air since running off a ramp
var _drafts: Array = []            # updraft nodes
var _puddles: Array = []           # puddle pieces, to notice one freezing
var _speed := 0.0                  # speed a tick ago

# ---- since the step began ----
var held := {}                     # name -> seconds, or metres
var seen := {}                     # name -> times
var made: Array = []               # pieces built


func setup(player) -> void:
	p = player
	_prev_pos = p.global_position
	p.fx_fired.connect(_on_fx)
	p.structures_root.child_entered_tree.connect(_on_piece)
	if p.ult != null:
		p.ult.ult_started.connect(func(_el): seen["ult"] = 1)
		p.ult.ult_ended.connect(func(_el): _count("ult_over"))


func reset() -> void:
	held.clear()
	seen.clear()
	made.clear()
	_trail_y = p.feet().y


func value(need: Array) -> float:
	return clampf(call("c_" + need[0], need.slice(1)), 0.0, 1.0)


func _count(what: String) -> void:
	seen[what] = int(seen.get(what, 0)) + 1


func _hold(what: String, yes: bool, amount: float) -> void:
	if yes:
		held[what] = float(held.get(what, 0.0)) + amount


func _got(what: String, want: float) -> float:
	return float(held.get(what, 0.0)) / maxf(want, 0.001)


func _has(what: String) -> float:
	return 1.0 if seen.has(what) else 0.0


# ---------------------------------------------------------------- watching

func _on_fx(what: String, _args: Array) -> void:
	_count(what)
	match what:
		"build":
			_build_age = 0.0
			_smash_age = 0.0
		"slam":
			_smash_age = 0.0
		"blast":
			_blast_age = 0.0
		"wall":
			if _speed > 6.0:
				_wall_age = 0.0


func _on_piece(n: Node) -> void:
	made.append(n)
	if n is Area3D:
		_drafts.append(n)
	if n.has_signal("destroyed"):
		n.destroyed.connect(_on_broken.bind(n))
		if n.get("kind") == "puddle":
			_puddles.append(n)


func _on_broken(melted: bool, n: Node) -> void:
	if n.get("element") != "ice":
		return
	if melted:
		if n.heated_here:              # by this player's fire, not by its own age
			_count("melt")
	elif n.lifetime <= 0.0 or n.age < n.lifetime:
		_broke_age = 0.0               # not worn out: something hit it (see tick())


func tick(delta: float) -> void:
	_build_age += delta
	_smash_age += delta
	_broke_age += delta
	_blast_age += delta
	_wall_age += delta
	mode = String(p.el.vis().get("mode", ""))
	var pos: Vector3 = p.global_position
	var feet: Vector3 = p.feet()
	var air: bool = not p.is_on_floor()
	var moved := pos - _prev_pos
	if moved.length() > 8.0:
		moved = Vector3.ZERO           # a respawn, not a move
	_floor = null
	if not air:
		var hit: Dictionary = p.ray(pos, pos + Vector3.DOWN * (p.HALF_HEIGHT + 0.5))
		if not hit.is_empty() and hit.collider.is_in_group("structure"):
			_floor = hit.collider

	_hold("travel", p.wish_dir != Vector3.ZERO, Vector2(moved.x, moved.z).length())
	_hold("slide", p.sliding, delta)
	if _prev_sliding and air and p.velocity.y > 5.0:
		_count("slide_jump")

	# earth
	if _build_age < 0.4 and p.velocity.y > 20.0 and p.el_name == "earth":
		_thrown = true
		held["throw"] = maxf(float(held.get("throw", 0.0)), p.velocity.y)
	elif not air and _build_age > 0.4:
		_thrown = false
	if _floor != null and _floor.get("kind") == "ramp":
		_ramp = _floor
		_ramp_air = 0.0
	elif is_instance_valid(_ramp):
		# (the body's round foot still touches for a tick or two past the lip)
		_ramp_air += delta
		if not air and _ramp_air > 0.25:
			_ramp = null
		if air and _ramp != null and _ramp_air > 0.12 and _ramp_air < 1.0 and feet.y > _ramp.global_position.y:
			_count("ramp_off")
			_off_ramp = true
	if not air and _ramp == null:
		_off_ramp = false

	if _smash_age < 0.2 and _broke_age < 0.2:
		_count("shatter")              # the ice breaks a moment before the kit reports its cast

	# ice
	if mode == "trail" and _prev_mode != "trail":
		_trail_y = feet.y
	_hold("skate", mode == "trail" and p.surface == "ice" and not air and p.hv().length() > 9.0, delta)
	if mode == "trail" and p.surface == "ice" and not air:
		held["climb"] = maxf(float(held.get("climb", 0.0)), feet.y - _trail_y)
	if _wall_age < 1.5 and p.hv().length() < 3.0:
		_count("wall_stop")
	if _floor != null and p.hv().length() > 2.0 and _floor.get("element") == "ice":
		_hold("on_" + String(_floor.get("kind")), true, delta)

	# air
	_hold("mode_glide", mode == "glide", delta)
	if not air:
		seen.erase("jump")             # air jumps are counted within one flight
	_hold("ramp_glide", mode == "glide" and _off_ramp, delta)
	for i in range(_drafts.size() - 1, -1, -1):
		var d = _drafts[i]
		if not is_instance_valid(d):
			_drafts.remove_at(i)
			continue
		var off: Vector3 = pos - d.global_position
		_hold("updraft", Vector2(off.x, off.z).length() < 3.4 and off.y < 25.0 and moved.y > 0.0, moved.y)

	# fire
	if _blast_age < 0.25:
		held["rocket"] = maxf(float(held.get("rocket", 0.0)), p.velocity.y)

	# water
	_hold("swing_earth", mode == "swing" and _on_earth(p.el.vis()["target"]), delta)
	if _prev_mode == "swing" and mode != "swing":
		held["fling"] = maxf(float(held.get("fling", 0.0)), p.velocity.y)
	if _prev_mode == "zip" and mode != "zip" and p.el_name == "water":
		held["zip_left"] = minf(float(held.get("zip_left", 999.0)), pos.distance_to(p.el.vis()["target"]))
	for i in range(_puddles.size() - 1, -1, -1):
		var w = _puddles[i]
		if not is_instance_valid(w):
			_puddles.remove_at(i)
		elif w.element == "ice":
			_count("freeze")
			_puddles.remove_at(i)

	if mode != "" and mode != "glide":
		_hold("mode_" + mode, true, delta)
	if seen.has("ult"):
		_hold("ult", true, delta)
	_prev_mode = mode
	_prev_sliding = p.sliding
	_prev_pos = pos
	_speed = p.hv().length()


## Is this world point on the surface of a piece of built earth?
func _on_earth(at: Vector3) -> bool:
	for s in p.structures_root.get_children():
		if s.get("element") == "earth" and s.get("size") is Vector3:
			var l: Vector3 = (s.global_transform.affine_inverse() * at).abs() - s.size * 0.5
			if maxf(l.x, maxf(l.y, l.z)) < 0.3:
				return true
	return false


# ---------------------------------------------------------------- the checks

## Run this many metres.
func c_travel(a: Array) -> float:
	return _got("travel", a[0])

## Slide for this many seconds.
func c_slide(a: Array) -> float:
	return _got("slide", a[0])

func c_slide_jump(_a: Array) -> float:
	return _has("slide_jump")

## The kit reported this one-shot effect (p.fx_event).
func c_event(a: Array) -> float:
	return _has(a[0])

## Be this element.
func c_element(a: Array) -> float:
	return 1.0 if p.el_name == a[0] else 0.0

## The kit was in this mode for this many seconds, all told.
func c_mode(a: Array) -> float:
	return _got("mode_" + a[0], a[1])

## Stand on a piece of this kind, built during the step.
func c_stand_on(a: Array) -> float:
	return 1.0 if is_instance_valid(_floor) and _floor.get("kind") == a[0] and _floor in made else 0.0

## Be thrown by a pillar at this speed (m/s upward).
func c_thrown(a: Array) -> float:
	return 1.0 if float(held.get("throw", 0.0)) >= a[0] else 0.0

## Leave a ramp from its upper half.
func c_ramp_off(_a: Array) -> float:
	return _has("ramp_off")

func c_shatter(_a: Array) -> float:
	return _has("shatter")

## Melt a piece of ice, or a bite out of one that anybody can see (a blast takes about a third of a rink).
func c_melt(_a: Array) -> float:
	for s in p.get_tree().get_nodes_in_group("ice"):
		if s.heated_here and (s.melt > MELT_BITE or not s.mask.is_empty() and s.Drape.left_of(s.mesh_data, s.mask) < 1.0 - MELT_BITE):
			return 1.0
	return _has("melt")

func c_freeze(_a: Array) -> float:
	return _has("freeze")

## Skate your own road at speed for this many seconds.
func c_skate(a: Array) -> float:
	return _got("skate", a[0])

## Gain this much height (m) on one road.
func c_climb(a: Array) -> float:
	return _got("climb", a[0])

## Raise a wall while fast and be stopped by it.
func c_wall_stop(_a: Array) -> float:
	return _has("wall_stop")

## Move on a piece of ice of this kind for this many seconds.
func c_on_ice(a: Array) -> float:
	return _got("on_" + a[0], a[1])

## This many air jumps without landing.
func c_air_jumps(a: Array) -> float:
	return float(seen.get("jump", 0)) / float(a[0])

func c_glide(a: Array) -> float:
	return _got("mode_glide", a[0])

## Be carried up this far (m) by an updraft.
func c_updraft(a: Array) -> float:
	return _got("updraft", a[0])

## Glide this long in the flight that began off the top of a ramp.
func c_ramp_glide(a: Array) -> float:
	return _got("ramp_glide", a[0])

## Swing this long from a piece of built earth.
func c_swing_earth(a: Array) -> float:
	return _got("swing_earth", a[0])

## Go through every ring of the closing run, in order.
func c_line(_a: Array) -> float:
	return line.passed / maxf(line.points.size(), 1.0) if line != null else 0.0

## A blast that throws you up at this speed (m/s).
func c_rocket(a: Array) -> float:
	return 1.0 if float(held.get("rocket", 0.0)) >= a[0] else 0.0

## Let go of a swing while rising at this speed (m/s).
func c_fling(a: Array) -> float:
	return 1.0 if float(held.get("fling", -99.0)) >= a[0] else 0.0

## Ride a zip to within this distance (m) of its end.
func c_zip_arrive(a: Array) -> float:
	return 1.0 if float(held.get("zip_left", 999.0)) <= a[0] else 0.0

## Start the ultimate (and have a moment to enjoy it).
func c_ult(_a: Array) -> float:
	return 1.0 if seen.has("ult") and (_got("ult", 1.5) >= 1.0 or seen.has("ult_over")) else 0.0
