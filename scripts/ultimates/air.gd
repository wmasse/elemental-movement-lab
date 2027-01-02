extends "res://scripts/ultimates/base.gd"
## AIR ultimate: "EYE OF THE STORM". For a few seconds she IS the storm.
##
##   - air jumps and gust dashes are unlimited and free (the kit is untouched: its counters are
##     topped up every tick, the dash cooldown is shortened, the energy bar is held full)
##   - a cyclone follows her. Inside it she hovers: gravity is mostly cancelled, she falls
##     slowly, and a gentle lift holds her `hover_height` above the ground.
##         Space (tap)   air jump, as always          Space (hold)  rise
##         Ctrl / C      sink (the way back down)      WASD          fly: real air control
##   - the cyclone is an Area3D (layer 0, mask 2 = players) that lifts every OTHER body that has
##     apply_lift(), exactly like an updraft column: it follows her, so in multiplayer it
##     throws other players into the air.
##
## Everything about her own movement is closed-loop, so the ult cannot fly her out of the world:
## upward speed is capped (`max_rise`), it shrinks to nothing as she nears `max_height` above
## the ground under her, total speed bleeds off above `max_speed`. The ground reference follows
## the real ground up at once but down only at `ref_drop` m/s, so running off a cliff does not
## switch her jumps off: the ceiling comes down gradually.
## At the end the cyclone unravels round her and she keeps her momentum, her jumps and dashes.

const Cyclone = preload("res://scripts/looks/ult_air/cyclone.gd")

# ---- how long ----
var ult_duration := 9.0           # s

# ---- unlimited jumps and dashes ----
var dash_cooldown := 0.16         # s between gust dashes during the ult (the kit's own is 0.35)
var kit_scale := {"dash_speed": 1.15, "glide_speed": 1.25}   # multipliers on scripts/elements/air.gd

# ---- hovering in the eye (the owner only) ----
var rise_gravity := 0.45          # share of gravity left while she is moving upward (jumps go higher and float)
var fall_gravity := 0.25          # share of gravity left while she is falling
var slow_fall := 3.0              # m/s: fastest she falls without holding sink
var fall_brake := 30.0            # m/s^2: how hard a faster fall is slowed to that
var hover_height := 3.5           # m above the ground the eye holds her feet at (0 = no hover lift)
var hover_gain := 2.5             # upward speed asked for per metre below that height (1/s)
var hover_lift := 6.0             # m/s: the hover never lifts faster than this
var hover_accel := 40.0           # m/s^2
var rise_speed := 12.0             # m/s while Space is held
var rise_accel := 40.0            # m/s^2
var sink_speed := 16.0            # m/s while Ctrl / C is held
var sink_accel := 50.0            # m/s^2
var takeoff_hop := 9.0            # m/s upward when the ult starts on the ground

# ---- flying (air control inside the storm) ----
var fly_speed := 20.0             # m/s: WASD pulls her up to this in the air (never slows a faster dash)
var fly_accel := 45.0             # m/s^2

# ---- hard limits ----
var max_height := 20.0            # m: feet never climb further than this above the ground under her
var ceiling_gain := 1.5           # upward speed allowed per metre of headroom left under max_height (1/s)
var ceiling_push := 5.0           # downward speed per metre ABOVE max_height (1/s): overshoot is pressed back
var max_rise := 18.0              # m/s: upward speed is never more than this, whatever caused it
var max_speed := 50.0             # m/s: total speed above this bleeds off (dashes add 5 m/s each, without limit)
var overspeed_drag := 45.0        # m/s^2
var ref_drop := 12.0              # m/s: how fast the height limit follows the ground DOWN (off a cliff)
var ground_probe := 70.0          # m: how far down the ground is looked for

# ---- the cyclone (what other bodies feel; also the size of the visual) ----
var cyclone_radius := 4.5         # m: bodies inside this are lifted
var cyclone_above := 5.0          # m: the column reaches this far above her...
var cyclone_below := 14.0         # ...and this far below (or to the ground, whichever is nearer)
var end_slick := 0.4              # s of low ground friction after the ult (momentum carries)
var teleport_hop := 3.5           # m in one tick that counts as a teleport (respawn): the ult ends at once
var fov_burst := 5.0              # degrees of camera FOV kick at the start, fading in ~0.5 s


## The lift, for everyone but the owner. Same rule as scripts/updraft.gd.
class CycloneArea extends Area3D:
	var owner_body
	func _physics_process(delta: float) -> void:
		for b in get_overlapping_bodies():
			if b != owner_body and b.has_method("apply_lift"):
				b.apply_lift(delta)


## A lifting column for `owner_body` (never lifted itself) under `root`.
static func make_area(root: Node, owner_body, radius: float, height: float) -> CycloneArea:
	var a := CycloneArea.new()
	a.name = "StormCyclone"
	a.owner_body = owner_body
	a.collision_layer = 0
	a.collision_mask = 2
	a.set_meta("owner_player", owner_body)
	var cs := CollisionShape3D.new()
	var sh := CylinderShape3D.new()
	sh.radius = radius
	sh.height = height
	cs.shape = sh
	a.add_child(cs)
	root.add_child(a)
	return a


## World heights [bottom, top] the column spans for a body at `pos`.
static func column_span(pos: Vector3, half_height: float, has_ground: bool, ground_y: float,
		above: float, below: float) -> Vector2:
	var bottom := pos.y - below
	if has_ground:
		bottom = maxf(bottom, ground_y)
	return Vector2(minf(bottom, pos.y - half_height), pos.y + above)


static func place_area(a: Area3D, pos: Vector3, span: Vector2) -> void:
	var sh: CylinderShape3D = a.get_child(0).shape
	var h := span.y - span.x
	if absf(sh.height - h) > 0.25:
		sh.height = h
	a.global_position = Vector3(pos.x, span.x + sh.height * 0.5, pos.z)


# ---------------------------------------------------------------- multiplayer
#
# Through the ult framework (scripts/ultimates/remote.gd): because this script has a `mirror`
# variable, every other machine runs a second copy of this object on the owner's remote body
# when the framework's "ult_on" arrives, and ends it on "ult_off" (or by itself if that is
# lost, on an element switch, a respawn, or when that player leaves). In mirror mode the copy
# only draws the cyclone and keeps the lifting column on the body: it never touches movement,
# energy, the kit or the network. So the storm is SEEN there, and it LIFTS the local player of
# that machine (their body is the only one on the players layer), exactly like an updraft.

var mirror := false                # true on another player's copy (set in start())


var cyclone                        # scripts/looks/ult_air/cyclone.gd
var area: Area3D
var _ended := false
var _ground_y := 0.0
var _has_ground := false
var _ref_y := -INF
var _hover := 0.0                  # 0..1: hanging still in the eye
var _rise := 0                     # -1 sinking, 0, 1 rising (held keys)
var _last_pos := Vector3.ZERO
var _have_last := false
var _col_bottom := 0.0
var _col_top := 0.0
# measured, for tests and tuning
var top_speed := 0.0
var top_height := 0.0
var top_rise := 0.0


func title() -> String:
	return "EYE OF THE STORM"


func help() -> String:
	return "X  Eye of the Storm: unlimited air jumps and dashes inside a cyclone that holds you up. Hold Space to rise, Ctrl to sink"


func duration() -> float:
	return ult_duration


func can_start() -> bool:
	return p.el_name == "air"


func start() -> void:
	mirror = p.get("remote") == true
	if not mirror:
		scale_kit(kit_scale)
	var root: Node = p.get_parent()
	_probe_ground()
	_ref_y = _ground_y if _has_ground else p.global_position.y - p.HALF_HEIGHT

	area = make_area(root, p, cyclone_radius, cyclone_above + 1.0)
	_place_area()

	cyclone = Cyclone.new()
	cyclone.wall_radius = cyclone_radius * 0.93
	cyclone.top_height = cyclone_above
	cyclone.own_view = not mirror      # only her own camera gets the cleared view; everyone else sees the whole storm
	root.add_child(cyclone)
	cyclone.follow(0.0, p.global_position, _ground_y, _has_ground)
	Cyclone.burst(root, p.feet(), p.global_position, cyclone_radius)

	if not mirror and p.is_on_floor():
		p.velocity.y = maxf(p.velocity.y, takeoff_hop)


func end(clean: bool) -> void:
	if _ended:
		if not clean and is_instance_valid(cyclone):
			cyclone.queue_free()
		return
	_ended = true
	if not mirror:
		restore_all()
	if is_instance_valid(area):
		area.queue_free()
	area = null
	if is_instance_valid(cyclone):
		if clean:
			cyclone.dissipate()
			if not mirror:
				p.no_friction = maxf(p.no_friction, end_slick)
		else:
			cyclone.queue_free()


func lingering() -> bool:
	return is_instance_valid(cyclone) and not cyclone.done()


## For the character: "ult_storm" true while the storm is up; "ult_storm_hover" 0..1 = hanging
## still in the eye (1) versus flying / jumping (0); "ult_storm_rise" -1 sinking, 0, 1 rising.
func anim_state() -> Dictionary:
	return {"ult_storm": true, "ult_storm_hover": _hover, "ult_storm_rise": _rise}


func fov_kick() -> float:
	return fov_burst * exp(-elapsed * 5.0) * clampf(elapsed * 12.0, 0.0, 1.0)


## Where the cyclone is, for other code (multiplayer replication, future modes):
## "pos" = centre of the column at the owner's height, "bottom" / "top" = world heights it spans,
## "radius", "active", "owner".
func cyclone_info() -> Dictionary:
	return {"active": active, "pos": p.global_position, "radius": cyclone_radius,
		"bottom": _col_bottom, "top": _col_top, "owner": p}


## Is a world point inside the lifting column right now?
func in_cyclone(point: Vector3) -> bool:
	if not active:
		return false
	var c: Vector3 = p.global_position
	return point.y >= _col_bottom and point.y <= _col_top \
			and Vector2(point.x - c.x, point.z - c.z).length() <= cyclone_radius


# ---------------------------------------------------------------- physics

func _probe_ground() -> void:
	var pos: Vector3 = p.global_position
	var hit: Dictionary = p.ray(pos, pos + Vector3.DOWN * ground_probe)
	_has_ground = not hit.is_empty()
	if _has_ground:
		_ground_y = hit.position.y


func _place_area() -> void:
	var pos: Vector3 = p.global_position
	var span := column_span(pos, p.HALF_HEIGHT, _has_ground, _ground_y, cyclone_above, cyclone_below)
	_col_bottom = span.x
	_col_top = span.y
	if is_instance_valid(area):
		place_area(area, pos, span)


func physics(delta: float) -> void:
	if mirror:
		# another player's storm: keep the column on their body, nothing else
		_probe_ground()
		_place_area()
		return
	# A respawn or any other teleport ends it at once, however short the hop (the framework
	# only notices jumps of 12 m or more).
	var here: Vector3 = p.global_position
	var hop := here.distance_to(_last_pos)
	_last_pos = here
	if _have_last and hop > maxf(teleport_hop, p.velocity.length() * delta * 4.0):
		sys.end_ult(false)
		return
	_have_last = true
	hold_energy()
	var kit = p.el
	# Unlimited: the kit spends its counters, we fill them again.
	if "jumps_left" in kit:
		kit.jumps_left = maxi(kit.jumps_left, maxi(int(kit.get("extra_jumps")), 1))
	if "dashes_left" in kit:
		kit.dashes_left = maxi(kit.dashes_left, maxi(int(kit.get("air_dashes")), 1))
	if "dash_cd" in kit:
		kit.dash_cd = minf(kit.dash_cd, dash_cooldown)

	_probe_ground()
	var feet_y: float = p.global_position.y - p.HALF_HEIGHT
	if _has_ground:
		_ref_y = maxf(_ground_y, _ref_y - ref_drop * delta)
	else:
		_ref_y = maxf(_ref_y - ref_drop * delta, feet_y - ground_probe)
	var h_real := feet_y - _ground_y if _has_ground else INF
	var h_ref := feet_y - _ref_y

	var v: Vector3 = p.velocity
	var on_floor: bool = p.is_on_floor()
	var rise_held := Input.is_action_pressed("jump")
	var sink_held := Input.is_action_pressed("slide")
	_rise = (1 if rise_held else 0) - (1 if sink_held else 0)

	if not on_floor:
		# The eye carries most of her weight (the body's own gravity is applied next tick).
		if kit.gravity_scale() >= 0.99:
			v.y += p.gravity * (1.0 - (rise_gravity if v.y > 0.0 else fall_gravity)) * delta
		if sink_held:
			if v.y > -sink_speed:
				v.y = move_toward(v.y, -sink_speed, sink_accel * delta)
		elif rise_held and v.y < rise_speed:
			v.y = move_toward(v.y, rise_speed, rise_accel * delta)
		else:
			if v.y < -slow_fall:
				v.y = move_toward(v.y, -slow_fall, fall_brake * delta)
			if hover_height > 0.0 and h_real < hover_height:
				var want := minf((hover_height - h_real) * hover_gain, hover_lift)
				if v.y < want:
					v.y = move_toward(v.y, want, hover_accel * delta)
		# Real air control: Quake-style, so it never slows a dash down.
		var wish: Vector3 = p.wish_dir
		if wish != Vector3.ZERO:
			var add := fly_speed - Vector3(v.x, 0, v.z).dot(wish)
			if add > 0.0:
				v += wish * minf(fly_accel * delta, add)

	# Hard limits, whatever caused the speed (a jump, a dash straight up, the hover, an updraft).
	# Above the limit the allowed speed turns negative: she is pressed back down, so one-tick
	# impulses (every dash and jump moves her for a tick before this runs) cannot ratchet upward.
	var room := max_height - h_ref
	var allow := clampf(room * (ceiling_gain if room > 0.0 else ceiling_push), -max_rise, max_rise)
	if v.y > allow:
		v.y = allow
	var total := v.length()
	if total > max_speed:
		v *= move_toward(total, max_speed, overspeed_drag * delta) / total
	p.velocity = v

	var still := 1.0 - clampf(v.length() / 8.0, 0.0, 1.0)
	_hover = move_toward(_hover, 0.0 if on_floor else still, delta * 4.0)
	top_speed = maxf(top_speed, v.length())
	top_rise = maxf(top_rise, v.y)
	if _has_ground:
		top_height = maxf(top_height, h_real)
	_place_area()


# ---------------------------------------------------------------- visuals

func frame(delta: float) -> void:
	if not is_instance_valid(cyclone):
		return
	if not active and not mirror:
		_probe_ground()            # unravelling: no physics tick of ours any more
	cyclone.follow(delta, p.visual_position(), _ground_y, _has_ground)
