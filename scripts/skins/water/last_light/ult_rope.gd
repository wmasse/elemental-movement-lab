extends "res://scripts/skins/water/last_light/rope.gd"
## "Last Light" on the water ultimate: an arm he THROWS is the anchor on its chain, with a thinner
## rope of water wound through the links. Draws on top of scripts/looks/ult_water/arms.gd, which goes
## on doing all the work (where the arm is, its whip, its landing). One of these per arm that is
## thrown at the same time.

const SPARE := 2               # made at the start; a third arm out at once gets its own then

var arms
var _lines: Array = []         # [chain, anchor, its way back]


func _ready() -> void:
	process_priority = 20      # after the ult has moved its arms
	for i in SPARE:
		_add()


func _add() -> void:
	var an := Props.node("anchor")
	an.visible = false
	add_child(an)
	_lines.append([_line(Props.link_mesh(), LINK, 0.0), an, Vector3.UP])


func _process(_d: float) -> void:
	if not is_instance_valid(arms):
		return
	var used := 0
	for a in arms._arms:
		if a.power > 0.5 and (a.mode == arms.THROW or a.mode == arms.HOLD) and a.grow > 0.5:
			if used >= _lines.size():
				_add()
			a.mat.set_shader_parameter("thick", 0.5)
			_lay(_lines[used], a)
			used += 1
	for i in range(used, _lines.size()):
		_lines[i][0].visible = false
		_lines[i][1].visible = false


## A point `f` (0..1) of the way along the part of the arm that is in the air.
func _along(a, f: float, upto: float) -> Vector3:
	var s := f * upto
	var n: int = a.pts.size()
	for k in range(1, n):
		if arms.SF[k] >= s or k == n - 1:
			var q := clampf((s - arms.SF[k - 1]) / (arms.SF[k] - arms.SF[k - 1]), 0.0, 1.0)
			return a.pts[k - 1].cubic_interpolate(a.pts[k], a.pts[maxi(k - 2, 0)], a.pts[mini(k + 1, n - 1)], q)
	return a.pts[n - 1]


func _lay(l: Array, a) -> void:
	var held: bool = a.mode == arms.HOLD
	var upto: float = a.pad_from if held else 1.0
	var p0: Vector3 = a.pts[0]
	var p3: Vector3 = a.anchor if held else a.pts[a.pts.size() - 1]
	var q1 := _along(a, 1.0 / 3.0, upto)
	var q2 := _along(a, 2.0 / 3.0, upto)
	var p1 := (p0 * -5.0 + q1 * 18.0 - q2 * 9.0 + p3 * 2.0) / 6.0      # the Bezier through those four
	var p2 := (p0 * 2.0 - q1 * 9.0 + q2 * 18.0 - p3 * 5.0) / 6.0
	var total := 0.0
	var was := p0
	var near_end := p0
	for i in range(1, 13):
		var at := p0.bezier_interpolate(p1, p2, p3, i / 12.0)
		total += was.distance_to(at)
		near_end = was
		was = at
	var back := near_end - p3
	if back.length() > 0.01:
		l[2] = back.normalized()
	var way: Vector3 = l[2]
	var far: float = arms._far(get_viewport().get_camera_3d(), p3)
	var side := way.cross(Vector3.UP)
	side = side.normalized() if side.length() > 0.05 else Vector3.RIGHT
	var k := clampf(total / 2.0, 0.05, 1.0) * 1.7 * far
	l[1].global_transform = Transform3D(Basis(side, way, side.cross(way)).scaled(Vector3.ONE * k), p3)
	l[1].visible = true
	var line: MultiMeshInstance3D = l[0]
	line.visible = true
	var end := 1.65 * far
	line.multimesh.visible_instance_count = clampi(int(ceil((total - end) / LINK)), 0, MOST)
	for m in line.get_meta("mats"):
		m.set_shader_parameter("p0", p0)
		m.set_shader_parameter("p1", p1)
		m.set_shader_parameter("p2", p2)
		m.set_shader_parameter("p3", p3)
		m.set_shader_parameter("len", maxf(total, 0.05))
		m.set_shader_parameter("end_gap", minf(end, total * 0.9))