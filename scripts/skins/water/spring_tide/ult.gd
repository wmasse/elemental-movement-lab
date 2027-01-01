extends Node3D
## "Spring Tide" on the water ultimate (child of looks/ult_water/arms.gd). The eight moons that go round
## him are handed to the eight arms, new to full: an idle arm keeps its moon in the curl of its tip, a
## thrown arm carries it to the hold, where it swells and waxes full while it hauls him there.
## The arms, the mantle and the guard are drawn by this folder's arm / mantle / shield shaders.

const Moons = preload("res://scripts/skins/water/spring_tide/moons.gd")

var arms
var _moons: Array = []         # [MeshInstance3D, own phase, 0..1 how far it has risen at a hold]


func _init() -> void:
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF


func _ready() -> void:
	process_priority = 20
	arms = get_parent()
	for i in arms._arms.size():
		var ph: float = i / float(arms._arms.size() - 1)
		arms._arms[i].mat.set_shader_parameter("phase", ph)
		var m := Moons.moon(ph, [1.6, 3.4], 18)
		m.visible = false
		add_child(m)
		_moons.append([m, ph, 0.0])


func _process(d: float) -> void:
	if arms == null or not is_instance_valid(arms):
		return
	var cam := get_viewport().get_camera_3d()
	for i in _moons.size():
		var a = arms._arms[i]
		var mi: MeshInstance3D = _moons[i][0]
		mi.visible = a.mode != arms.OFF and a.grow > 0.05
		var held: bool = a.mode == arms.HOLD
		_moons[i][2] = move_toward(_moons[i][2], 1.0 if held else 0.0, d * (7.0 if held else 4.0))
		var h: float = _moons[i][2]
		a.mat.set_shader_parameter("glow", h * a.power)
		if not mi.visible:
			continue
		var n: int = arms.NP
		var tip: Vector3 = a.pts[n - 1]
		var at := tip
		var r: float = 0.20
		if not held and a.mode != arms.THROW:
			# the middle of the curl
			at = (a.pts[n - 1] + a.pts[n - 3] + a.pts[n - 5] + a.pts[n - 7]) * 0.25
			r = lerpf(0.235, 0.17, arms.trail)
		elif held:
			var far: float = arms._far(cam, a.anchor)
			r = lerpf(0.30, (0.34 + 0.44 * a.power) * far, h)
			r *= 1.0 + 0.30 * sin(PI * h) * a.power
			at = a.anchor + a.lay * 0.30 + a.normal * r * 0.65
		else:
			r = 0.34
		# (glides from the one place to the next: no jump when the arm changes its mind)
		var was: Vector3 = mi.position if mi.has_meta("on") else at
		mi.set_meta("on", true)
		if was.distance_to(at) < 9.0 and not held and a.mode != arms.THROW:
			at = was.lerp(at, 1.0 - exp(-22.0 * d)) + arms.p.velocity * d * exp(-22.0 * d)
		mi.transform = Transform3D(Basis(Vector3.UP, arms._t * 0.8 + i).scaled(Vector3.ONE * maxf(r * a.grow, 0.01)), at)
		Moons.set_phase(mi, lerpf(_moons[i][1], 1.0, h * maxf(a.power, 0.35)))
