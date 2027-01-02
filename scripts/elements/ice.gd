extends "res://scripts/elements/base.gd"
## ICE: lay down a path of ice wherever you look and skate on it.

const SEG := 2.0
const IceLook = preload("res://scripts/looks/ice_look.gd")
const IceFx = preload("res://scripts/looks/ice/ice_fx.gd")

var trail_width := 4.0
var trail_lead := 6.0
var trail_life := 7.0
var trail_push := 34.0
var path_follow := 5.0   # how hard your skating direction is pulled along the path you are laying (rad/s at most); 0 = off
var max_pitch := 0.45
var max_bend := 10.0     # most a path piece may bend from the one before it (degrees), so joints never form a lip
var sheet_radius := 7.0
var sheet_life := 16.0
var sheet_same := 0.6    # aiming within this share of an existing rink's radius renews it; further out adds to it
var wall_width := 8.0
var wall_height := 5.0
var wall_dist := 3.5   # how far ahead of you the stop-wall appears
var wall_life := 7.0
var dash_speed := 32.0
var dash_add := 12.0
var dash_cap := 40.0     # dashing never pushes you past this speed

var dash_wait := 0.4
var wall_hp := 100.0     # a shot takes 10 a point of damage (shot_cover.gd): five sidearm shots
var wall_wait := 3.0     # s between two walls: a broken one leaves an opening
var max_walls := 2       # of yours that stand at once; the older one breaks
var path_cost := 2.0     # energy for each 2 m of path
var dash_cost := 18.0
var wall_cost := 24.0
var sheet_cost := 36.0

var wall_cd := 0.0
var _walls: Array = []
var trailing := false
var head := Vector3.ZERO
var dir := Vector3.FORWARD
var dash_cd := 0.0
var _chain = null   # visual only: links consecutive path pieces into one ribbon (see ice_look.gd)
var last_dir := Vector3.ZERO


func title() -> String:
	return "ICE"


func help() -> Array:
	return [
		"LMB (hold) Ice path: freezes a road ahead of you. Aim up or down to climb or dive, even in mid-air. Slide on it (Ctrl) to go insanely fast",
		"RMB        Ice wall: instant cover where you look. It also stops you dead",
		"E          Ice sheet: freezes a big rink where you aim (also freezes puddles)",
		"Q / Shift  Skate dash: burst of speed along your movement",
	]


func enter() -> void:
	IceLook.warm_up()


func exit() -> void:
	trailing = false
	IceFx.get_inst().kit_stop(p)


func frame(delta: float) -> void:
	IceFx.get_inst().kit_frame(p, trailing, head, Vector3(dir.x, 0, dir.z).normalized(), delta)


func _aim_dir() -> Vector3:
	var d = p.cam_forward()
	var flat = p.flat_forward()
	# The camera looks slightly down at the character, so bias up and add a dead zone
	# to make "roughly level" easy to hold.
	var pit = asin(clampf(d.y, -1.0, 1.0)) + (0.0 if p.view and p.view.on else 0.2)   # first person: the path goes where you look
	if absf(pit) < 0.12:
		pit = 0.0
	pit = clampf(pit, -max_pitch, max_pitch)
	return (flat * cos(pit) + Vector3.UP * sin(pit)).normalized()


func skating() -> bool:
	return trailing


func physics(delta: float) -> void:
	dash_cd -= delta
	wall_cd -= delta
	if Input.is_action_just_pressed("ability_1"):
		_start_trail()
	if trailing:
		if Input.is_action_pressed("ability_1"):
			_extend(delta)
		else:
			trailing = false

	vis_mode = "trail" if trailing else ""
	if Input.is_action_just_pressed("ability_2") and wall_cd <= 0.0:
		_wall()
	if Input.is_action_just_pressed("ability_4"):
		_sheet()

	if Input.is_action_just_pressed("ability_3") and dash_cd <= 0.0 and p.spend(dash_cost):
		dash_cd = dash_wait
		since_cast = 0.0
		p.boost(0.8)
		var d = p.wish_dir
		if d == Vector3.ZERO:
			d = p.flat_forward()
		p.set_hv(d * maxf(p.hv().length(), clampf(p.hv().length() + dash_add, dash_speed, dash_cap)))
		IceFx.get_inst().dash(p, d)
		p.fx_event("dash", [d])


func _start_trail() -> void:
	trailing = true
	_chain = null
	last_dir = Vector3.ZERO
	dir = p.flat_forward()  # start level so the first pieces never spawn inside you
	var flat = p.flat_forward()
	var drop := 0.25
	if p.is_on_floor():
		drop = -0.06
	head = p.feet() - Vector3.UP * drop - flat * 1.5


func _extend(delta: float) -> void:
	dir = dir.slerp(_aim_dir(), minf(1.0, 8.0 * delta)).normalized()
	var flat = Vector3(dir.x, 0, dir.z).normalized()
	if head.distance_to(p.feet()) > 12.0:
		_start_trail()
	var made := 0
	while (head - p.feet()).dot(flat) < trail_lead and made < 4:
		if not p.drain(path_cost):
			trailing = false
			p.boost(1.0)  # glide out instead of stopping dead when the bar runs dry
			return
		# Limit how sharply the path can bend from the previous piece.
		if last_dir != Vector3.ZERO:
			var ang = last_dir.angle_to(dir)
			var lim = deg_to_rad(max_bend)
			if ang > lim:
				dir = last_dir.slerp(dir, lim / ang).normalized()
		var nh = head + dir * SEG
		# Hug the ground instead of burrowing under it.
		var g = p.ray(nh + Vector3.UP * 1.5, nh + Vector3.DOWN * 0.5)
		if not g.is_empty() and not g.collider.is_in_group("ice"):
			# ...but never steeper than the path can climb: against a rock wall the piece would
			# otherwise tilt up through whoever is standing on it.
			nh.y = minf(maxf(nh.y, g.position.y + 0.06), maxf(nh.y, head.y + SEG * tan(max_pitch)))
		var d2 = (nh - head).normalized()
		var bs = Basis.looking_at(d2, Vector3.UP)
		var center = (head + nh) * 0.5 - bs.y * 0.15
		# Visual only: tell the look how this piece joins the previous one.
		var under = p.ray(center + Vector3.UP * 0.3, center + Vector3.DOWN * 4.0)
		var clearance := 99.0 if under.is_empty() else float(center.y - under.position.y)
		# For other players: enough to rebuild the same joined-up piece on their screen.
		Fx.build_extra = [_chain == null, Transform3D(bs, nh), head.distance_to(nh), clearance]
		_chain = IceLook.path_next(_chain, Transform3D(bs, nh), Transform3D(bs, center), head.distance_to(nh), clearance)
		Fx.box_structure(p.structures_root, Transform3D(bs, center),
			Vector3(trail_width, 0.3, SEG + 0.4), "ice", 1.0, trail_life, "path")
		IceLook.path_done()
		head = nh
		last_dir = d2
		made += 1
	# The path carries you: skating forward is automatic while you hold it.
	# Pressing against it brakes: the push and the pull of the road wait until you let it carry you.
	if p.is_on_floor() and p.wish_dir.dot(flat) > p.brake_dot:
		var v = p.hv()
		if v.dot(flat) < p.ice_speed:
			v += flat * trail_push * delta
		# ...and it carries you round its bends. The path can only curve so fast (max_bend), so
		# in a turn your heading follows the road, aimed at its leading end, instead of cutting
		# straight to where the camera points and sliding off the side.
		var to: Vector3 = head - p.feet()
		to.y = 0.0
		var sp: float = v.length()
		if path_follow > 0.0 and p.surface == "ice" and sp > 3.0 and to.length() > 1.5:
			var want: Vector3 = to.normalized()
			var ang: float = v.normalized().signed_angle_to(want, Vector3.UP)
			if absf(ang) < 2.0:
				v = v.rotated(Vector3.UP, clampf(ang, -path_follow * delta, path_follow * delta))
				p.steer_lock = 0.1   # the road steers: the free carve toward the camera waits
		p.set_hv(v)


func _wall() -> void:
	# Across where you look: you face what you take cover from, whichever way you are strafing.
	var d: Vector3 = p.flat_forward()
	if not p.spend(wall_cost):
		return
	wall_cd = wall_wait
	_walls = _walls.filter(func(w): return is_instance_valid(w) and not w.dying)
	while _walls.size() >= max_walls:
		_walls.pop_front().destroy(false)
	var center = p.feet() + d * wall_dist + Vector3.UP * (wall_height * 0.5 - 1.0)
	var bs = Basis.looking_at(d, Vector3.UP)
	_walls.append(Fx.box_structure(p.structures_root, Transform3D(bs, center),
		Vector3(wall_width, wall_height, 0.8), "ice", wall_hp, wall_life, "wall"))
	since_cast = 0.0
	vis_target = center
	IceFx.get_inst().cast_wall(p, center, bs, wall_width, wall_height)
	p.fx_event("wall", [center, bs, wall_width, wall_height])


func _sheet() -> void:
	var res = p.aim_ray(32.0)
	if res.is_empty() or res.normal.y < 0.7:
		res = p.ray(p.global_position, p.global_position + Vector3.DOWN * 6.0)
		if res.is_empty():
			return
	if not p.spend(sheet_cost):
		return
	var old = _rink_at(res.position)
	if old != null:
		old.renew(sheet_life)
	else:
		Fx.damage_radius(p.get_tree(), res.position, sheet_radius, 0.0, "ice")
		Fx.disc_structure(p.structures_root, res.position + Vector3.UP * 0.04, sheet_radius, 0.1, "ice", sheet_life, "sheet")
	since_cast = 0.0
	vis_target = res.position
	IceFx.get_inst().cast_sheet(p, res.position, sheet_radius)
	p.fx_event("sheet", [res.position, sheet_radius])


## The full-size rink already lying around `pos`, if any (anyone's).
func _rink_at(pos: Vector3):
	for s in p.get_tree().get_nodes_in_group("ice"):
		if s.kind != "sheet" or s.dying or s.size.x < sheet_radius * 1.8:
			continue
		var l: Vector3 = s.global_transform.affine_inverse() * pos
		if absf(l.y) < 1.0 and Vector2(l.x, l.z).length() < sheet_radius * sheet_same:
			return s
	return null
