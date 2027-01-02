extends "res://scripts/elements/base.gd"
## EARTH: build solid terrain and use it to throw yourself around.

const EarthFx = preload("res://scripts/looks/earth/earth_fx.gd")

var build_cost := 8.0       # pillar and ramp are nearly free: earth is the builder
var pillar_height := 6.0
var pillar_width := 3.2
var pillar_lift := 19.5    # just enough to ride the pillar up and land on top
var pillar_launch := 28.0  # hold Space while it erupts to get thrown instead
var ramp_length := 10.0
var ramp_width := 4.5
var ramp_angle := 24.0
var slam_speed := 55.0
var slam_dash := 32.0
var slam_bounce := 24.0
var run_bonus := 1.5  # earth is the grounded element, so it runs a little faster
var ramp_chain_drop := 2.5   # on your own earth, a ramp aimed at ground this far below your feet starts at your feet instead
var build_gap := 0.1     # shortest time between two builds (s): fast enough to chain, not ten a second
var ride_gap := 0.45     # a pillar only throws you if the last one did so at least this long ago;
                         # in between it just lifts you as it grows (so mashing cannot rocket you)

var slam_cost := 20.0
var step_speed := 30.0   # the same key on the ground: m/s along your keys, at once
var step_cost := 18.0
var step_gap := 0.5      # s between two
var step_wait := 0.0
var slam_keep := 0.5     # share of your ground speed kept as the dive starts
var cover_dist := 4.5    # m ahead of you the cover pillar stands (its near face 1.6 m closer)
var cover_lead := 0.15   # s of your forward speed added to that, so you do not run into it
var max_pieces := 12     # pieces of yours that stand at once; the oldest crumbles for the next one
var max_near := 3        # ... and within near_reach of your feet: nobody walls themselves in
var near_reach := 3.5    # m
var break_wait := 1.2    # s without building after somebody broke a piece of yours: the opening they earned

var slamming := false
var _built: Array = []   # {"s": piece, "rest": where it stands once risen}, oldest first
var build_wait := 0.0
var ride_wait := 0.0

var _dive_fx: MeshInstance3D   # slam dive shell (visual only)
var _dive_amount := 0.0


func title() -> String:
	return "EARTH"


func help() -> Array:
	return [
		"LMB        Pillar: bursts out of any surface you aim at. Stand on the spot to ride it up, hold Space to get launched",
		"RMB        Ramp: raises a launch ramp where you aim",
		"E          Cover: a pillar straight ahead of you, whatever you aim at. It stops shots",
		"Q / Shift  Stone step: a hard dash along your keys. In the air, a slam: lands as a speed burst, or hold Space to bounce",
	]


func enter() -> void:
	p.run_speed += run_bonus


func exit() -> void:
	slamming = false
	if is_instance_valid(_dive_fx):
		_dive_fx.queue_free()
	_dive_fx = null
	p.run_speed -= run_bonus


func physics(_delta: float) -> void:
	build_wait -= _delta
	ride_wait -= _delta
	if Input.is_action_just_pressed("ability_1") and build_wait <= 0.0:
		_pillar()
	if Input.is_action_just_pressed("ability_2") and build_wait <= 0.0:
		_ramp()
	if Input.is_action_just_pressed("ability_4") and build_wait <= 0.0:
		_pillar(true)
	step_wait -= _delta
	if Input.is_action_just_pressed("ability_3") and p.is_on_floor():
		_step()
	elif Input.is_action_just_pressed("ability_3") and not slamming:
		if p.spend(slam_cost):
			slamming = true
			p.velocity.x *= slam_keep
			p.velocity.z *= slam_keep
	if slamming:
		p.velocity.y = minf(p.velocity.y, -slam_speed)
	vis_mode = "slam" if slamming else ""


func frame(delta: float) -> void:
	if slamming and not is_instance_valid(_dive_fx):
		_dive_fx = EarthFx.dive_attach(p)
	if is_instance_valid(_dive_fx):
		_dive_amount = EarthFx.dive_update(_dive_fx, slamming, _dive_amount, delta)


func on_land(_vel: Vector3) -> void:
	if not slamming:
		return
	slamming = false
	Fx.damage_radius(p.get_tree(), p.feet(), 7.0, 80.0, "slam")
	var floor_n: Vector3 = p.get_floor_normal() if p.is_on_floor() else Vector3.UP
	EarthFx.slam_land(p.get_parent(), p.feet(), floor_n, 7.0)
	p.fx_event("slam", [p.feet(), floor_n])
	var dir = p.wish_dir
	if dir == Vector3.ZERO:
		dir = p.flat_forward()
	if Input.is_action_pressed("jump"):
		p.set_hv(dir * 16.0)
		p.velocity.y = slam_bounce
	else:
		p.set_hv(dir * slam_dash)
		p.boost(0.9)


## The dodge: one hard step along the keys (ahead with none held). Your aim stays where it is.
func _step() -> void:
	if step_wait > 0.0 or not p.spend(step_cost):
		return
	step_wait = step_gap
	since_cast = 0.0
	var d: Vector3 = p.wish_dir if p.wish_dir != Vector3.ZERO else p.flat_forward()
	vis_target = p.global_position + d * 3.0
	p.boost(0.7)
	p.set_hv(d * maxf(p.hv().length(), step_speed))
	EarthFx.build_burst(p.get_parent(), p.feet(), p.get_floor_normal(), 0.9)
	p.fx_event("step", [p.feet(), p.get_floor_normal()])


## Rock grows out of the ground, never out of ice. For a crosshair on ice: the ground right
## under that spot when the new piece can come up through it from there, else whatever the
## crosshair would hit without the ice. Empty when there is no such ground.
func _under_ice(hit: Dictionary, reach: float, dist: float) -> Dictionary:
	if hit.is_empty() or not hit.collider.is_in_group("ice"):
		return hit
	var root: Node3D = p.structures_root
	var at: Vector3 = hit.position
	# (just inside a wall, whose face may overhang the ground in front; never down into the ground)
	var inside: Vector3 = at - Vector3(hit.normal.x, 0.0, hit.normal.z) * 0.3
	var low := Fx.ray_past_ice(root, inside + Vector3.UP * 0.2, inside + Vector3.DOWN * reach)
	if not low.is_empty() and low.normal.y > 0.5:
		return low
	var dir: Vector3 = p.cam_forward()
	return Fx.ray_past_ice(root, at, at + dir * dist)


## Where the cover pillar goes: the ground straight ahead. Empty when there is none, or when
## something already stands in between (then that is the cover).
func _cover_spot() -> Dictionary:
	var fwd: Vector3 = p.flat_forward()
	var at: Vector3 = p.global_position
	var far: float = cover_dist + maxf(p.hv().dot(fwd), 0.0) * cover_lead
	var wall := Fx.ray_past_ice(p.structures_root, at, at + fwd * far)
	if not wall.is_empty() and wall.normal.y < 0.5:
		return {}
	var over := at + fwd * far + Vector3.UP * 4.0
	var hit := Fx.ray_past_ice(p.structures_root, over, over + Vector3.DOWN * 13.0)
	if hit.is_empty() or hit.normal.y < 0.5:
		return {}
	return {"position": hit.position + Vector3.DOWN * 0.4, "normal": Vector3.UP}   # upright, its foot in the slope


## A new piece of this kit stands at `rest`: the oldest ones give way (see max_pieces, max_near).
func _count_piece(s: Node3D, rest: Transform3D) -> void:
	_built = _built.filter(func(e): return is_instance_valid(e["s"]) and not e["s"].dying)
	var feet: Vector3 = p.feet()
	var under = null
	var below: Dictionary = p.ray(p.global_position, feet + Vector3.DOWN * 0.5)
	if not below.is_empty():
		under = below.collider
	_built.append({"s": s, "rest": rest})
	s.destroyed.connect(_on_broken.bind(s))
	var near: Array = _built.filter(func(e): return _gap(e, feet) < near_reach)
	var gone: Array = []
	if near.size() > max_near:
		gone.append(_oldest(near, [s, under]))
	if _built.size() > max_pieces and gone.is_empty():
		gone.append(_oldest(_built, [s, under]))
	for e in gone:
		if e != null:
			_built.erase(e)            # (first: this is not somebody breaking it)
			e["s"].destroy(false)


func _oldest(list: Array, keep: Array):
	for e in list:
		if not e["s"] in keep:
			return e
	return null


## Distance from `at` to the box of a piece at rest.
func _gap(e: Dictionary, at: Vector3) -> float:
	var half: Vector3 = e["s"].size * 0.5
	var rest: Transform3D = e["rest"]
	var l: Vector3 = rest.affine_inverse() * at
	return l.distance_to(l.clamp(-half, half))


func _on_broken(_melted: bool, s: Node3D) -> void:
	for e in _built:
		if e["s"] == s:
			_built.erase(e)
			if s.hp < 150.0:           # shot or blasted; not the clear-builds key or a new round
				build_wait = maxf(build_wait, break_wait)
			return


func _pillar(cover := false) -> void:
	var res: Dictionary
	if cover:
		res = _cover_spot()
	else:
		res = p.aim_ray(35.0)
		if res.is_empty():
			res = p.ray(p.global_position, p.global_position + Vector3.DOWN * 5.0)
		res = _under_ice(res, pillar_height, 35.0)
	if res.is_empty():
		return
	if not p.spend(build_cost):
		return
	var pos: Vector3 = res.position
	var n: Vector3 = res.normal
	build_wait = build_gap
	since_cast = 0.0
	vis_target = pos
	# Aiming near your own feet puts the pillar exactly under you, so riding it up is easy.
	var under := false
	if n.y > 0.7 and not cover:
		var off = p.feet() - pos
		off.y = 0.0
		if off.length() < 3.5 and absf(p.feet().y - pos.y) < 2.5:
			pos.x = p.feet().x
			pos.z = p.feet().z
			under = true
	var bs = Fx.basis_from_up(n)
	var size := Vector3(pillar_width, pillar_height, pillar_width)
	# Rising rock shatters any ice in the way.
	Fx.shatter_ice(p.structures_root, Transform3D(bs, pos + n * pillar_height * 0.5), size)
	var s = Fx.box_structure(p.structures_root, Transform3D(bs, pos - n * pillar_height * 0.5),
		size, "earth", 150.0, -1.0, "pillar")
	Fx.rise(s, pos + n * pillar_height * 0.5, 0.22)
	_count_piece(s, Transform3D(bs, pos + n * pillar_height * 0.5))
	if not (p.view and p.view.on):      # first person: it would cover the view
		EarthFx.cast(p.get_parent(), p.hand_position(), pos)
	EarthFx.build_burst(p.get_parent(), pos, n, pillar_width * 0.6)
	p.fx_event("build", [pos, n, pillar_width * 0.6, Vector3.ZERO, 0.0])

	# Standing on the spot it erupts from: get thrown along the surface normal.
	var rel = p.feet() - pos
	var along = rel.dot(n)
	var lateral = (rel - n * along).length()
	if lateral < pillar_width * 0.5 + 0.6 and along > -0.6 and along < 2.2 and ride_wait <= 0.0:
		ride_wait = ride_gap
		var big := Input.is_action_pressed("jump")
		var power := pillar_launch if big else pillar_lift
		if n.y > 0.7:
			# Straight lift: set, do not add, so it never stacks with a jump.
			p.velocity.y = power
			if not big and under:
				p.set_hv(p.hv() * 0.15)
		else:
			# Out of a wall: shove sideways with a little lift, and let the speed carry.
			p.launch(n * power)
			p.velocity.y += 6.0
			p.boost(0.6)
		p.add_collision_exception_with(s)
		# If the pillar is destroyed or cleared first, lift the exception as it leaves: the
		# physics server otherwise keeps the dead body in the list for good (an error a tick).
		s.tree_exiting.connect(p.remove_collision_exception_with.bind(s))
		var body_id: int = p.get_instance_id()
		var s_id: int = s.get_instance_id()
		# Counted in physics ticks, like the rise itself, so a slow frame cannot end it early.
		p.get_tree().create_timer(0.5, true, true).timeout.connect(func():
			var b = instance_from_id(body_id)
			var st = instance_from_id(s_id)
			if b != null and st != null:
				b.remove_collision_exception_with(st))


func _ramp() -> void:
	var fwd = p.flat_forward()
	var res = p.aim_ray(30.0)
	res = _under_ice(res, 8.0, 30.0)               # a wall of ice: the ramp starts at its foot
	if res.is_empty() or res.normal.y < 0.5:
		var top = p.global_position + fwd * 5.0 + Vector3.UP * 2.0
		res = Fx.ray_past_ice(p.structures_root, top, top + Vector3.DOWN * 10.0)
	# Chain building: standing on your own earth with nothing to aim at but the drop below
	# (a pillar top, the lip of a ramp), the next ramp starts from your feet and carries on up.
	var feet: Vector3 = p.feet()
	if p.is_on_floor() and p.surface == "earth" and (res.is_empty() or res.position.y < feet.y - ramp_chain_drop):
		res = {"position": feet + fwd * 1.5, "normal": Vector3.UP}
	if res.is_empty():
		return
	if not p.spend(build_cost):
		return
	build_wait = build_gap
	since_cast = 0.0
	vis_target = res.position
	var bs = Basis.looking_at(fwd, Vector3.UP) * Basis(Vector3.RIGHT, deg_to_rad(ramp_angle))
	var slope_dir = bs * Vector3.FORWARD
	var thick := 0.6
	var center = res.position + slope_dir * (ramp_length * 0.5) - bs.y * (thick * 0.5) - Vector3.UP * 0.15
	# Like a pillar, it breaks the ice it comes up through (and its columns do, down to the ground).
	Fx.shatter_ice(p.structures_root, Transform3D(bs, center), Vector3(ramp_width, thick, ramp_length), res.position.y)
	var s = Fx.box_structure(p.structures_root, Transform3D(bs, center - Vector3.UP * 3.0),
		Vector3(ramp_width, thick, ramp_length), "earth", 150.0, -1.0, "ramp")
	Fx.rise(s, center, 0.18)
	_count_piece(s, Transform3D(bs, center))
	if not (p.view and p.view.on):
		EarthFx.cast(p.get_parent(), p.hand_position(), res.position)
	EarthFx.build_burst(p.get_parent(), res.position, Vector3.UP, ramp_width * 0.45, fwd, ramp_length * 0.5)
	p.fx_event("build", [res.position, Vector3.UP, ramp_width * 0.45, fwd, ramp_length * 0.5])
