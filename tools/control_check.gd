extends "res://tools/clips/clip_base.gd"
## How much is the player in command? For every way the game can carry the body along (landings,
## bursts, slides, ice, flight, the rope, slopes), put the body in that state and then let go of
## the keys, press against the motion, press sideways, or turn the view round. Prints how long it
## takes to stop or to turn and how far the body drifts meanwhile. Flat grey-box floor.
##
##   godot --headless --fixed-fps 60 --path <project> -- --greybox --nomode --nopickups \
##         --run=res://tools/control_check.gd [--cc-only=slide,air]
##
## Every line starts with "CC |":  state | what the player does | entry speed | seconds until
## slower than 1 m/s ("-" = not in 4 s) | metres drifted by then | speed after 0.4 s | seconds
## until travelling within 12 degrees of the new direction at 3 m/s or more

const Fx = preload("res://scripts/fx.gd")
const LANE := Vector3(110, 0.95, 120)
const LIMIT := 240
var only: Array = []


func run() -> void:
	for a in OS.get_cmdline_user_args():
		if a.begins_with("--cc-only="):
			only = Array(a.substr(10).split(","))
	await tick(30)
	var ground := ["let go", "against", "sideways"]
	await sweep("run", "air", _s_run, ground)
	await sweep("earth run on built earth", "earth", _s_earth_run, ground)
	await sweep("landing at 24, W held", "air", _s_land, ground + ["hold W"])
	await sweep("slam burst, W held", "earth", _s_slam, ground + ["hold W"])
	await sweep("slam burst, no keys", "earth", _s_slam_idle, ["let go"])
	await sweep("air dash on the ground, W held", "air", _s_dash, ground)
	await sweep("air dash on the ground, no keys", "air", _s_dash_idle, ["let go"])
	await sweep("ice dash on plain ground, W held", "ice", _s_icedash, ground)
	await sweep("jet skim, jet just let go", "fire", _s_jet_end, ground)
	await sweep("water fling landing", "water", _s_fling, ground)
	await sweep("puddle at 12", "water", _s_puddle, ground)
	await sweep("slide (Ctrl stays down)", "air", _s_slide, ground)
	await sweep("slide (everything let go)", "air", _s_slide, ["let go all"])
	await sweep("ice rink at 18", "ice", _s_rink, ground)
	await sweep("ice path (LMB stays down)", "ice", _s_path, ["let go", "against", "sideways", "look 90", "look 180"])
	await sweep("ice path (everything let go)", "ice", _s_path, ["let go all", "against all"])
	await sweep("air, jump at run speed", "air", _s_jump, ground)
	await sweep("air at 24", "air", _s_air, ground + ["look 90", "look 180"])
	await sweep("air dash in the air", "air", _s_air_dash, ground)
	await sweep("glide (RMB stays down)", "air", _s_glide, ground + ["look 90"])
	await sweep("glide from a standstill, no keys", "air", _s_glide_idle, ["drift"])
	await sweep("jet (LMB stays down)", "fire", _s_jet, ["against", "sideways", "look 90", "look 180"])
	await sweep("afterburner 0.3 s in", "fire", _s_burn, ["let go", "against", "look 90"])
	await sweep("air after the afterburner", "fire", _s_burn_end, ground)
	await sweep("swing (LMB stays down)", "water", _s_swing, ["let go", "against", "sideways", "look 90"])
	await sweep("zip (RMB stays down)", "water", _s_zip, ["let go", "against", "let go all"])
	await sweep("water puddle on landing geyser", "water", _s_geyser, ground)
	await _slopes()
	finish()


func sweep(label: String, el: String, start: Callable, whats: Array) -> void:
	if not only.is_empty():
		var hit := false
		for o in only:
			hit = hit or label.contains(o)
		if not hit:
			return
	for w in whats:
		await setup(el, LANE, 0.0, -0.2)
		p.infinite_energy = true
		await start.call()
		await _respond(label, w)


## From here the scripted player changes what it asks for; measure the body.
func _respond(label: String, what: String) -> void:
	var from: Vector3 = p.global_position
	var v0: Vector3 = p.hv()
	var dir := v0.normalized() if v0.length() > 0.5 else Vector3.FORWARD
	var right := dir.cross(Vector3.UP)
	var want := Vector3.ZERO
	match what:
		"let go", "drift":
			_keys("")
		"let go all":
			release_all()
		"against":
			_keys("move_back")
			want = -dir
		"against all":
			release_all()
			_keys("move_back")
			want = -dir
		"sideways":
			_keys("move_right")
			want = right
		"look 90":
			p.yaw -= PI * 0.5
			want = right
		"look 180":
			p.yaw -= PI
			want = -dir
	var t_stop := -1.0
	var drift := 0.0
	var t_turn := -1.0
	var v04 := 0.0
	for i in LIMIT:
		await tick()
		var v: Vector3 = p.hv()
		if t_stop < 0.0:
			drift = maxf(drift, (p.global_position - from).dot(dir))
			if v.length() < 1.0 or v.dot(dir) < 0.0:
				t_stop = (i + 1) * DT
		if log_on and i % 6 == 0:
			print("CC   t=%.2f v=%s pos=%s floor=%s surf=%s" % [(i + 1) * DT, str(p.velocity.snapped(Vector3.ONE * 0.1)), str(p.global_position.snapped(Vector3.ONE * 0.1)), p.is_on_floor(), p.surface])
		if i == 23:
			v04 = v.length()
		if want != Vector3.ZERO and t_turn < 0.0 and v.length() >= 3.0 and v.angle_to(want) < deg_to_rad(12.0):
			t_turn = (i + 1) * DT
		if t_stop >= 0.0 and (want == Vector3.ZERO or t_turn >= 0.0):
			break
	print("CC | %-34s | %-10s | v0=%5.1f | stop=%s | drift=%5.1f m | v(0.4s)=%5.1f | turn=%s" % [label, what, v0.length(),
		"   -" if t_stop < 0.0 else "%4.2f" % t_stop, drift, v04, "   -" if t_turn < 0.0 else "%4.2f" % t_turn])
	release_all()


func _keys(k: String) -> void:
	for a in ["move_forward", "move_back", "move_left", "move_right"]:
		release(a)
	if k != "":
		press(k)


func _throw(height: float, v: Vector3) -> void:
	teleport(LANE + Vector3.UP * height)
	p.velocity = v


func _land() -> void:
	await until(func(): return not p.is_on_floor(), 1.0)
	await until(func(): return p.is_on_floor(), 4.0)
	await tick(2)


func _s_run() -> void:
	press("move_forward")
	await tick(60)

func _s_earth_run() -> void:
	Fx.box_structure(p.structures_root, Transform3D(Basis(), LANE + Vector3(0, -0.9, -60)), Vector3(30, 0.3, 160), "earth", 150.0, -1.0, "ramp")
	teleport(LANE + Vector3.UP * 0.5)
	press("move_forward")
	await tick(70)

func _s_land() -> void:
	press("move_forward")
	_throw(2.0, Vector3(0, -6, -24))
	await _land()

func _s_slam() -> void:
	press("move_forward")
	await _s_slam_idle()

func _s_slam_idle() -> void:
	_throw(10.0, Vector3(0, 0, -3))
	await tick(3)
	pulse("ability_3")
	await _land()

func _s_dash() -> void:
	press("move_forward")
	p.pitch = 0.0
	await tick(40)
	pulse("ability_1")
	await tick(6)

func _s_dash_idle() -> void:
	p.pitch = 0.0
	pulse("ability_1")
	await tick(3)

func _s_icedash() -> void:
	press("move_forward")
	await tick(40)
	pulse("ability_3")
	await tick(6)

func _s_jet_end() -> void:
	press("move_forward")
	p.pitch = 0.0
	press("ability_1")
	await tick(50)
	release("ability_1")
	await until(func(): return p.is_on_floor(), 3.0)

func _s_fling() -> void:
	press("move_forward")
	_throw(3.0, Vector3(0, -2, -24))
	p.el.since_fling = 0.0
	await _land()

func _s_puddle() -> void:
	Fx.disc_structure(p.structures_root, LANE + Vector3(0, -0.9, -20), 60.0, 0.1, "water", 60.0, "puddle")
	press("move_forward")
	await tick(90)

func _s_slide() -> void:
	press("move_forward")
	await tick(40)
	press("slide")
	await tick(20)

func _s_rink() -> void:
	Fx.disc_structure(p.structures_root, LANE + Vector3(0, -0.9, -60), 90.0, 0.1, "ice", 60.0, "sheet")
	teleport(LANE + Vector3.UP * 0.3)
	await tick(10)
	press("move_forward")
	p.velocity = Vector3(0, 0, -18)
	await tick(10)

func _s_path() -> void:
	press("move_forward")
	press("ability_1")
	await tick(90)

func _s_jump() -> void:
	press("move_forward")
	await tick(40)
	pulse("jump", 20)
	await tick(6)

func _s_air() -> void:
	press("move_forward")
	_throw(90.0, Vector3(0, 0, -24))
	await tick(4)

func _s_air_dash() -> void:
	p.pitch = 0.0
	press("move_forward")
	_throw(90.0, Vector3(0, 0, -6))
	await tick(4)
	pulse("ability_1")
	await tick(6)

func _s_glide() -> void:
	press("move_forward")
	_throw(90.0, Vector3(0, 0, -14))
	press("ability_2")
	await tick(20)

func _s_glide_idle() -> void:
	_throw(90.0, Vector3.ZERO)
	press("ability_2")
	await tick(60)

func _s_jet() -> void:
	p.pitch = 0.15
	press("move_forward")
	_throw(60.0, Vector3(0, 0, -6))
	press("ability_1")
	await tick(50)

func _s_burn() -> void:
	p.pitch = 0.05
	press("move_forward")
	_throw(60.0, Vector3(0, 0, -9))
	await tick(2)
	pulse("ability_3")
	await tick(18)

func _s_burn_end() -> void:
	await _s_burn()
	await tick(46)

func _anchor_block(at: Vector3) -> void:
	var s := StaticBody3D.new()
	var c := CollisionShape3D.new()
	var b := BoxShape3D.new()
	b.size = Vector3(30, 3, 30)
	c.shape = b
	s.add_child(c)
	s.add_to_group("cc_block")
	main.add_child(s)
	s.global_position = at

func _s_swing() -> void:
	for n in get_tree().get_nodes_in_group("cc_block"):
		n.free()
	_anchor_block(LANE + Vector3(0, 60, -40))
	p.pitch = 0.6
	_throw(25.0, Vector3(0, 0, -12))
	press("move_forward")
	press("ability_1")
	await tick(20)

func _s_zip() -> void:
	for n in get_tree().get_nodes_in_group("cc_block"):
		n.free()
	_anchor_block(LANE + Vector3(0, 40, -60))
	_throw(35.0, Vector3(0, 0, -5))
	_anchor_block(LANE + Vector3(0, 45, -55))
	aim_at(LANE + Vector3(0, 45, -40))
	await tick(2)
	press("ability_2")
	await tick(20)

func _s_geyser() -> void:
	press("move_forward")
	await tick(40)
	pulse("ability_3")
	await tick(10)


## Standing still on a slope: does the body creep?
func _slopes() -> void:
	if not only.is_empty() and not "slopes" in only:
		return
	for g in ["rock", "earth", "ice"]:
		for deg in [5.0, 15.0, 25.0, 35.0, 45.0, 55.0]:
			await setup("air", LANE)
			var b := Basis(Vector3.RIGHT, deg_to_rad(deg))
			var at := Vector3(60, 40, 120)
			var s
			if g == "rock":
				s = StaticBody3D.new()
				var c := CollisionShape3D.new()
				c.shape = BoxShape3D.new()
				c.shape.size = Vector3(20, 1, 60)
				s.add_child(c)
				main.add_child(s)
				s.global_transform = Transform3D(b, at)
			else:
				s = Fx.box_structure(p.structures_root, Transform3D(b, at), Vector3(20, 1, 60), g, 150.0, -1.0, "ramp")
			await tick(2)
			teleport(at + b.y * 0.5 + Vector3.UP * (0.95 + 0.4 * (1.0 / cos(deg_to_rad(deg)) - 1.0)))
			await tick(20)
			var a: Vector3 = p.global_position
			await tick(120)
			print("CC | standing on %s, %2.0f deg, no keys | creeps %.2f m in 2 s, speed %.2f" % [g, deg, a.distance_to(p.global_position), p.get_real_velocity().length()])
			s.queue_free()
