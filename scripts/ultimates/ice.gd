extends "res://scripts/ultimates/base.gd"
## ICE ultimate: "WHITEOUT". For a few seconds the ice path is a bobsled run.
##
## While it lasts the path (LMB, as always) costs nothing, is wider, and has no practical speed
## limit: the skating and dash caps are lifted to a high closed-loop ceiling. As the path is
## laid, a low wall of ice crystals rises along both edges, leaning outward like the banks of
## a bobsled run: skate into one and it turns you along the run without taking your speed, so
## the path steers you through its own bends. Puddles the run passes freeze. A snow squall
## streams around the skater and the lane under her glows.
##
## Nothing in the kit is edited: its tunables are overridden through the base class (and put
## back automatically), and the banks are built from the path pieces the kit lays, which are
## seen as new children of the player's structures root.
##
## Multiplayer: the wide path, the banks and the frozen puddles are built pieces, so other
## players see them through the normal channel. The squall, the lane sheen and the start / end
## bursts are drawn by this object, and scripts/ultimates/remote.gd runs a second copy of it on
## the other players' copy of the skater (it finds the `mirror` variable below). In that mode
## it changes no numbers, builds nothing and only draws; its sheen follows the path pieces
## that arrive from that player.

const Fx = preload("res://scripts/fx.gd")
const NetHook = preload("res://scripts/net/hook.gd")
const IceFx = preload("res://scripts/looks/ice/ice_fx.gd")
const WhiteoutFx = preload("res://scripts/looks/ult_ice/whiteout_fx.gd")

# ---- how long ----
var ult_duration := 8.0           # s

# ---- the run: speed ----
var skate_speed := 50.0           # m/s the path carries you up to (normal ice: 20). "No cap", but closed-loop
var max_speed := 56.0             # m/s: hard ceiling for anything (dash, downhill); above it speed bleeds off
var overspeed_drag := 40.0        # m/s^2 of that bleed
var push := 50.0                  # m/s^2 the path pushes you along it (kit trail_push, normal 25)
var friction := 0.2               # ice friction while it lasts (normal 0.45): speed is held, not eaten
var carve := 8.5                  # how fast your travel turns toward your input on ice (normal 5)
var dash_floor := 44.0            # m/s a dash takes you to at least (normal 28)
var dash_gain := 16.0             # m/s a dash adds when already faster (normal 12); never past max_speed
var end_slick := 1.0              # s of low ground friction after the ult ends (momentum carries)
var fov_add := 7.0                # degrees of extra field of view at full speed

# ---- the run: shape ----
var path_width := 6.5             # m (normal 4)
var path_lead := 9.0              # m the path is frozen ahead of you (normal 5; keep below ~10)
var path_life := 4.5              # s a path piece lasts (normal 9): shorter, because at speed far more are laid
var auto_lay := false             # true: the path lays itself for the whole ult without holding LMB

# ---- the banks (side walls) ----
var bank_height := 1.5            # m above the skating surface (low: a jump clears it)
var bank_lean := 24.0             # degrees the wall leans outward
var bank_gap := 0.15              # m between the path edge and the wall's foot
var bank_thick := 0.5             # m
var bank_sink := 1.1              # m of the wall hidden below the surface (its crystals grow out of the ice)
var bank_pieces := 4              # path pieces (2 m each) covered by one wall piece: bigger = fewer structures
var bank_max_bend := 11.0         # degrees: a wall piece ends early when the path has bent this much
var bank_life := 3.5              # s a wall piece lasts
var bank_keep := 0.985            # share of your speed kept when a bank turns you (1 = all)
var bank_min_speed := 9.0         # m/s: slower than this a bank is just a wall
var spawn_clear_time := 0.07      # s: no wall appears across the spot you will reach within this time
var stall_speed := 4.0            # m/s: slower than this while trying to move counts as stuck...
var stall_time := 0.3             # ...and after this long the banks within stall_radius break
var stall_radius := 5.5           # m
var lane_clear := 0.8             # m: a bank standing this far inside a newly laid lane is broken (re-crossing your own run)

# ---- multiplayer mirror ----
var mirror_reach := 30.0          # m: incoming path pieces this close to the copied skater get the lane sheen

# ---- freezing ----
var freeze_extra := 1.5           # m beyond the path edge that puddles are frozen

var mirror := false                # running on another player's copy: visuals only (set in start())
var fxn                            # scripts/looks/ult_ice/whiteout_fx.gd
var top_seen := 0.0                # fastest horizontal speed this ult (for tests)
var banks_made := 0
var banks_cleared := 0             # own banks broken because a new lane was laid through them (for tests)
var bank_turns := 0                # times a bank redirected the skater (for tests)
var _root: Node
var _queue: Array = []             # path pieces added this tick, not yet looked at
var _banks: Array = []             # live wall pieces
var _run_n := 0
var _run_start := Vector3.ZERO
var _run_end := Vector3.ZERO
var _run_dir0 := Vector3.FORWARD
var _run_idle := 0.0
var _run_width := 6.5
var _prev_hv := Vector3.ZERO
var _fov := 0.0
var _stall := 0.0
var _ended := false
var _auto_on := false


func title() -> String:
	return "WHITEOUT"


func help() -> String:
	return "X  Whiteout: your ice path is free, wide and uncapped, with banked walls that hold you in the turns"


func duration() -> float:
	return ult_duration


func can_start() -> bool:
	return p.el_name == "ice"


func start() -> void:
	mirror = p.get("remote") == true
	if mirror:
		active = true
		_start_fx()
		return
	override_kit({
		"trail_width": path_width, "trail_lead": path_lead, "trail_life": path_life, "trail_push": push,
		"dash_cap": max_speed, "dash_speed": dash_floor, "dash_add": dash_gain,
	})
	override_player({"ice_speed": skate_speed, "ice_friction": friction, "ice_carve": carve})
	_prev_hv = p.hv()
	_start_fx()


func _start_fx() -> void:
	_root = p.structures_root
	if _root != null and not _root.child_entered_tree.is_connected(_on_built):
		_root.child_entered_tree.connect(_on_built)
	fxn = WhiteoutFx.new()
	fxn.setup(p)
	p.add_child(fxn)
	fxn.burst()


func end(clean: bool) -> void:
	if _ended:
		if not clean and is_instance_valid(fxn):
			fxn.queue_free()
		return
	_ended = true
	if _root != null and is_instance_valid(_root) and _root.child_entered_tree.is_connected(_on_built):
		_root.child_entered_tree.disconnect(_on_built)
	_queue.clear()
	if mirror:
		active = false
		if is_instance_valid(fxn):
			if clean:
				fxn.finish()
			else:
				fxn.queue_free()
		return
	if _auto_on and p.el != null and "trailing" in p.el and not Input.is_action_pressed("ability_1"):
		p.el.trailing = false
	_auto_on = false
	restore_all()
	if clean:
		_flush_run()
		p.no_friction = maxf(p.no_friction, end_slick)
		if is_instance_valid(fxn):
			fxn.finish()
	else:
		# respawn / element switch: the banks go at once, without a shatter
		for b in _banks:
			if is_instance_valid(b) and not b.dying:
				b.queue_free()
		if is_instance_valid(fxn):
			fxn.queue_free()
	_banks.clear()
	_run_n = 0


func lingering() -> bool:
	return is_instance_valid(fxn) and not fxn.done()


func anim_state() -> Dictionary:
	return {
		"ult_whiteout": true,
		"ult_whiteout_speed": clampf(p.hv().length() / maxf(skate_speed, 1.0), 0.0, 1.0),
	}


func fov_kick() -> float:
	return _fov


func frame(delta: float) -> void:
	if mirror:
		_take_mirror_pieces()
		if is_instance_valid(fxn):
			fxn.frame(delta)
		return
	if active:
		var k := clampf((p.hv().length() - 20.0) / maxf(skate_speed - 20.0, 1.0), 0.0, 1.0)
		_fov = lerpf(_fov, fov_add * k, minf(1.0, 4.0 * delta))
	else:
		_fov = 0.0
	if is_instance_valid(fxn):
		fxn.frame(delta)


func physics(delta: float) -> void:
	if mirror:
		return
	hold_energy()
	var el = p.el
	if el == null or not ("trailing" in el):
		return

	# Optional: the path lays itself. The kit drops the trail on any tick LMB is not held, so
	# pick it up again here with the kit's own functions.
	if auto_lay and not Input.is_action_pressed("ability_1"):
		if not _auto_on or el.head.distance_to(p.feet()) > 12.0:
			el._start_trail()
			_auto_on = true
		el.trailing = true
		el._extend(delta)
		el.vis_mode = "trail"
	else:
		_auto_on = false

	_take_new_pieces()
	if _run_n > 0:
		_run_idle += delta
		if _run_idle > 0.12:
			_flush_run()

	# A bank turns you along the run instead of scrubbing your speed off.
	var hv: Vector3 = p.hv()
	var was := _prev_hv.length()
	# (only when the body really slid on along the wall: if rock or anything else stopped it
	# this tick, it is stopped, and no speed is handed back)
	var real: Vector3 = p.get_real_velocity()
	if was > bank_min_speed and Vector3(real.x, 0, real.z).length() > was * 0.25:
		for i in p.get_slide_collision_count():
			var col = p.get_slide_collision(i).get_collider()
			if col == null or not is_instance_valid(col) or not col.has_meta("whiteout_bank"):
				continue
			var along: Vector3 = col.global_transform.basis.x
			along = Vector3(along.x, 0, along.z).normalized()
			if along.dot(_prev_hv) < 0.0:
				along = -along
			if along.dot(_prev_hv.normalized()) < 0.3:
				continue                  # hit it square on: it is a wall
			var inward: Vector3 = col.get_meta("whiteout_in")
			hv = along * maxf(hv.length(), was * bank_keep) + Vector3(inward.x, 0, inward.z) * 1.5
			bank_turns += 1
			if is_instance_valid(fxn):
				fxn.bank_hit(p.feet() - inward * 0.4, along)
			break

	# Stalled while trying to move (the run led into rock, or you are boxed in): the banks next
	# to you break, so your own walls can never pen you in.
	if hv.length() < stall_speed and (p.wish_dir != Vector3.ZERO or el.trailing):
		_stall += delta
		if _stall > stall_time:
			_stall = 0.0
			_break_near(p.global_position, stall_radius)
	else:
		_stall = 0.0

	# Closed loop: whatever pushed, nothing leaves here faster than max_speed.
	var sp := hv.length()
	if sp > max_speed:
		hv = hv * (maxf(max_speed, sp - overspeed_drag * delta) / sp)
	p.set_hv(hv)
	_prev_hv = hv
	top_seen = maxf(top_seen, hv.length())


# ---------------------------------------------------------------- path pieces -> banks

func _on_built(n: Node) -> void:
	# (the piece has no transform yet: it is looked at in physics(), later this tick)
	# (on another player's copy, the pieces that count are the ones arriving from the network)
	if active and NetHook.applying() == mirror and n.get("kind") == "path" and n.get("element") == "ice":
		_queue.append(n)


## Mirror mode: the sheen follows the path pieces that arrive near the copied skater.
func _take_mirror_pieces() -> void:
	if _queue.is_empty():
		return
	for s in _queue:
		if not is_instance_valid(s) or s.dying or not is_instance_valid(fxn):
			continue
		var xf: Transform3D = s.global_transform
		if xf.origin.distance_to(p.global_position) > mirror_reach:
			continue                           # somebody else's path
		var bs := xf.basis
		var psz: Vector3 = s.size
		var half: float = maxf(psz.z - 0.4, 0.5) * 0.5
		var top: Vector3 = xf.origin + bs.y * (psz.y * 0.5)
		var back: Vector3 = top + bs.z * half
		var front: Vector3 = top - bs.z * half
		if _run_n == 0 or back.distance_to(_run_end) > 1.2:
			fxn.lane_point(back, bs.x, bs.y, psz.x, true)
		_run_n = 1
		_run_end = front
		fxn.lane_point(front, bs.x, bs.y, psz.x, false)
	_queue.clear()


func _take_new_pieces() -> void:
	if _queue.is_empty():
		return
	for s in _queue:
		if not is_instance_valid(s) or s.dying:
			continue
		var xf: Transform3D = s.global_transform
		var bs := xf.basis
		var half: float = maxf(float(s.size.z) - 0.4, 0.5) * 0.5
		var psz: Vector3 = s.size
		var top: Vector3 = xf.origin + bs.y * (psz.y * 0.5)
		var back: Vector3 = top + bs.z * half
		var front: Vector3 = top - bs.z * half
		if _run_n > 0 and back.distance_to(_run_end) > 1.2:
			_flush_run()                      # a new trail started somewhere else
		_clear_lane(xf, s.size)
		if _run_n == 0:
			_run_start = back
			_run_dir0 = -bs.z
			if is_instance_valid(fxn):
				fxn.lane_point(back, bs.x, bs.y, s.size.x, true)
		_run_end = front
		_run_width = s.size.x
		_run_n += 1
		_run_idle = 0.0
		if is_instance_valid(fxn):
			fxn.lane_point(front, bs.x, bs.y, s.size.x, false)
		if _run_n >= bank_pieces or rad_to_deg(_run_dir0.angle_to(-bs.z)) > bank_max_bend:
			_flush_run()
	_queue.clear()


## Build the pair of walls for the stretch of path gathered so far.
func _flush_run() -> void:
	if _run_n == 0:
		return
	_run_n = 0
	var a := _run_start
	var b := _run_end
	var length := a.distance_to(b)
	if length < 0.5 or _root == null or not is_instance_valid(_root):
		return
	var d := (b - a) / length
	var right := d.cross(Vector3.UP)
	if right.length() < 0.2:
		return
	right = right.normalized()
	var up := right.cross(d).normalized()
	var mid := (a + b) * 0.5
	var width := _run_width

	# Puddles under and beside this stretch freeze.
	Fx.damage_radius(p.get_tree(), mid, maxf(length * 0.5, width * 0.5) + freeze_extra, 0.0, "ice")

	var lean := deg_to_rad(bank_lean)
	var h := bank_height + bank_sink
	# whole metres, so the wall look can share its meshes
	var size := Vector3(ceilf(length + 0.4), h, bank_thick)
	for sgn in [-1.0, 1.0]:
		var out: Vector3 = right * sgn
		var yt: Vector3 = (up * cos(lean) + out * sin(lean)).normalized()
		var zt: Vector3 = d.cross(yt).normalized()
		var foot: Vector3 = mid + out * (width * 0.5 + bank_gap)
		var xf := Transform3D(Basis(d, yt, zt), foot + yt * (h * 0.5 - bank_sink))
		if _in_the_way(xf, size):
			continue
		var s = Fx.box_structure(_root, xf, size, "ice", 40.0, bank_life, "wall")
		s.set_meta("whiteout_bank", true)
		s.set_meta("whiteout_in", -out)
		_banks.append(s)
		banks_made += 1
	# forget the walls that are gone
	if _banks.size() > 24:
		var live: Array = []
		for s in _banks:
			if is_instance_valid(s) and not s.dying:
				live.append(s)
		_banks = live


## A wall may never appear on top of the skater or right in front of her feet (a wall further
## down her line of travel is the bank doing its job: it will turn her).
func _in_the_way(xf: Transform3D, size: Vector3) -> bool:
	var inv := xf.affine_inverse()
	var pos: Vector3 = p.global_position
	var l0: Vector3 = inv * pos
	if absf(l0.x) < size.x * 0.5 + 0.7 and absf(l0.z) < size.z * 0.5 + 0.8 and absf(l0.y) < size.y * 0.5 + 1.1:
		return true
	var l1: Vector3 = inv * (pos + p.velocity * spawn_clear_time)
	if l0.z * l1.z < 0.0:
		var t: float = l0.z / (l0.z - l1.z)
		var c: Vector3 = l0.lerp(l1, t)
		if absf(c.x) < size.x * 0.5 + 0.6 and absf(c.y) < size.y * 0.5 + 1.1:
			return true
	return false


## A new path piece is being laid through older banks (re-crossing your own run): break the
## ones that stand in the new lane, so your own walls never block your own road.
func _clear_lane(piece: Transform3D, psize: Vector3) -> void:
	if _banks.is_empty():
		return
	var inv := piece.affine_inverse()
	var hw: float = psize.x * 0.5 - lane_clear
	var hl: float = psize.z * 0.5
	for s in _banks:
		if not is_instance_valid(s) or s.dying:
			continue
		var bx: Transform3D = s.global_transform
		var foot: Vector3 = bx.origin - bx.basis.y * (s.size.y * 0.5 - bank_sink)
		var reach: float = s.size.x * 0.5 - 0.3
		for k in [-1.0, -0.5, 0.0, 0.5, 1.0]:
			var l: Vector3 = inv * (foot + bx.basis.x * reach * k)
			if absf(l.x) < hw and absf(l.z) < hl and l.y > -1.2 and l.y < 2.6:
				s.destroy(false)
				banks_cleared += 1
				break


func _break_near(pos: Vector3, radius: float) -> void:
	for s in _banks:
		if not is_instance_valid(s) or s.dying:
			continue
		var l: Vector3 = s.global_transform.affine_inverse() * pos
		l.x -= clampf(l.x, -s.size.x * 0.5, s.size.x * 0.5)
		if l.length() < radius:
			s.destroy(false)
			banks_cleared += 1
