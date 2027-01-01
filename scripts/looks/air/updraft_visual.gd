extends Node3D
## AIR: the updraft column. "Go here to rise."
## A whirlwind drawn in separate strokes: curled wind strokes of different sizes that each
## climb and wind round the column at their own pace (never one continuous helix, which reads
## as a DNA strand from far away), a few ring gates drifting upward, cloud puffs and ripple
## rings at the base, a small crown of puffs at the top, and a very faint body of rising
## dashes. Origin is the middle of the column.
## It draws itself upward when cast and unravels in its last second (reads `life` from
## scripts/updraft.gd). Everything fades close to the lens, so riding inside it does not fill
## the screen with strokes.

const AirFx = preload("res://scripts/looks/air/air_fx.gd")
const Worn = preload("res://scripts/skins/worn.gd")      # the skin these effects wear
const COLUMN := preload("res://scripts/looks/air/column.gdshader")

const FADE_IN := 0.7
const FADE_OUT := 1.0
const HOOPS := 3
const PUFFS := 6
const CROWN := 3
const RIPPLES := 2
const NEAR := 5.5
# Per wind stroke: radius share, turns it winds, metres it climbs, width, cycles per second, spin (rad/s).
const STROKES := [
	[1.00, 0.45, 9.0, 0.44, 0.17, 0.55],
	[0.95, 0.30, 6.0, 0.40, 0.21, 0.80],
	[1.05, 0.60, 8.0, 0.36, 0.15, 0.45],
	[0.90, 0.25, 4.5, 0.42, 0.24, 0.95],
	[0.68, 0.40, 7.0, 0.26, 0.26, 1.10],
	[0.60, 0.30, 5.0, 0.28, 0.31, 0.70],
	[0.74, 0.50, 6.5, 0.22, 0.22, 1.30],
	[0.40, 0.35, 6.0, 0.17, 0.38, 1.60],
	[0.34, 0.45, 8.0, 0.15, 0.33, 1.20],
	[0.46, 0.25, 4.0, 0.18, 0.44, 1.90],
	[1.08, 0.35, 7.0, 0.40, 0.19, 0.65],
	[0.86, 0.50, 5.5, 0.34, 0.27, 1.05],
]

var structure: Node3D
var radius := 3.0
var height := 24.0
var age := 0.0

var _strokes: Array = []     # {mi, mat, rf, climb, rate, spin, phase, ang}
var _hoops: Array = []       # {mi, mat, phase, rate}
var _puffs: Array = []       # {mi, mat, phase, ang}
var _crown: Array = []       # {mi, mat, phase, ang}
var _ripples: Array = []     # {mi, mat, phase}
var _col_mat: ShaderMaterial

static var _stroke_meshes := {}


## One curled wind stroke: unit radius, winds `turns` while climbing `climb` metres from y = 0.
## A long thin tail below, fullest two thirds up, a quick point at the top that hooks inward.
static func _stroke_mesh(turns: float, climb: float) -> ArrayMesh:
	var key := "%.2f/%.1f" % [turns, climb]
	if not _stroke_meshes.has(key):
		var n := 56
		var pts := PackedVector3Array()
		var taper := PackedFloat32Array()
		for k in n:
			var f := float(k) / float(n - 1)
			# Winds faster toward the head, and the head curls in toward the middle.
			var a := turns * TAU * (0.35 * f + 0.65 * f * f)
			var r := 1.0 - 0.3 * pow(smoothstep(0.72, 1.0, f), 2.0)
			pts.append(Vector3(cos(a) * r, f * climb, sin(a) * r))
			taper.append(smoothstep(0.0, 0.5, f) * (1.0 - smoothstep(0.82, 1.0, f)))
		_stroke_meshes[key] = AirFx.ribbon_mesh(pts, false, taper)
	return _stroke_meshes[key]


func setup(s: Node3D, size: Vector3) -> void:
	structure = s
	radius = size.x * 0.5
	height = size.y
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	var base := -height * 0.5

	# Faint body.
	var cyl := CylinderMesh.new()
	cyl.top_radius = radius * 0.94
	cyl.bottom_radius = radius * 0.94
	cyl.height = height
	cyl.radial_segments = 32
	cyl.rings = 1
	cyl.cap_top = false
	cyl.cap_bottom = false
	_col_mat = ShaderMaterial.new()
	_col_mat.shader = Worn.shader(COLUMN)
	_col_mat.set_shader_parameter("time_off", randf() * 20.0)
	add_child(AirFx.mesh_node(cyl, _col_mat))

	# Wind strokes.
	for i in STROKES.size():
		var d: Array = STROKES[i]
		var mat: ShaderMaterial = AirFx.ribbon_mat(d[3])
		mat.set_shader_parameter("soft_head", 0.05)
		mat.set_shader_parameter("soft_tail", 0.3)
		mat.set_shader_parameter("tip_bright", 0.6)
		mat.set_shader_parameter("far_boost", 0.03)
		mat.set_shader_parameter("near_fade", NEAR)
		mat.set_shader_parameter("head", 0.0)
		var mi: MeshInstance3D = AirFx.mesh_node(_stroke_mesh(d[1], d[2]), mat)
		mi.extra_cull_margin = 4.0
		add_child(mi)
		_strokes.append({"mi": mi, "mat": mat, "rf": d[0], "climb": d[2], "rate": d[4] * randf_range(0.9, 1.1),
			"spin": d[5], "phase": fposmod(i * 0.618 + randf() * 0.1, 1.0), "ang": randf() * TAU})

	# Ring gates drifting upward, unevenly spaced.
	for i in HOOPS:
		var mat: ShaderMaterial = AirFx.ribbon_mat(0.2)
		mat.set_shader_parameter("dash_count", 3.0)
		mat.set_shader_parameter("dash_fill", 0.86)
		mat.set_shader_parameter("soft_head", 0.0001)
		mat.set_shader_parameter("soft_tail", 0.0001)
		mat.set_shader_parameter("tip_bright", 0.0)
		mat.set_shader_parameter("far_boost", 0.03)
		mat.set_shader_parameter("near_fade", NEAR)
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.circle_mesh(), mat)
		add_child(mi)
		_hoops.append({"mi": mi, "mat": mat, "phase": float(i) / HOOPS + randf() * 0.2, "rate": 0.17 + 0.035 * i})

	# Base: ripple rings on the ground and puffs rolling outward.
	for i in RIPPLES:
		var mat: ShaderMaterial = AirFx.ribbon_mat(0.16)
		mat.set_shader_parameter("dash_count", 5.0)
		mat.set_shader_parameter("soft_head", 0.0001)
		mat.set_shader_parameter("soft_tail", 0.0001)
		mat.set_shader_parameter("tip_bright", 0.0)
		mat.set_shader_parameter("scroll", randf())
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.circle_mesh(), mat)
		mi.position.y = base + 0.12
		add_child(mi)
		_ripples.append({"mi": mi, "mat": mat, "phase": float(i) / RIPPLES})
	for i in PUFFS:
		var mat: ShaderMaterial = AirFx.puff_mat(randf())
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.quad_mesh(), mat)
		add_child(mi)
		_puffs.append({"mi": mi, "mat": mat, "phase": float(i) / PUFFS + randf() * 0.1,
			"ang": TAU * i / PUFFS + randf() * 0.5})
	for i in CROWN:
		var mat: ShaderMaterial = AirFx.puff_mat(randf())
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.quad_mesh(), mat)
		add_child(mi)
		_crown.append({"mi": mi, "mat": mat, "phase": float(i) / CROWN + randf() * 0.15,
			"ang": TAU * i / CROWN + randf()})
	_update(0.0)


func _process(delta: float) -> void:
	_update(delta)


func _update(delta: float) -> void:
	age += delta
	var life := 99.0
	if is_instance_valid(structure) and structure.get("life") != null:
		life = structure.life
	var rise := clampf(age / FADE_IN, 0.0, 1.0)             # draws itself upward
	var out := clampf(life / FADE_OUT, 0.0, 1.0)            # 1 -> 0 over the last second
	var base := -height * 0.5

	_col_mat.set_shader_parameter("reveal", rise)
	_col_mat.set_shader_parameter("alpha", out)

	for sk in _strokes:
		var c: float = fposmod(age * sk.rate + sk.phase, 1.0)
		var mi: MeshInstance3D = sk.mi
		var mat: ShaderMaterial = sk.mat
		# Not yet reached by the cast, or already unravelled.
		if c > rise + 0.02:
			mi.visible = false
			continue
		mi.visible = true
		var y: float = base + c * (height - sk.climb * 0.75)
		# Gathers in from the ground, opens toward the top.
		var r: float = radius * sk.rf * (lerpf(0.8, 1.15, c) + 0.45 * pow(1.0 - smoothstep(0.0, 0.16, c), 2.0))
		mi.transform = Transform3D(Basis(Vector3.UP, -(sk.ang + age * sk.spin)).scaled(Vector3(r, 1.0, r)), Vector3(0, y, 0))
		# The stroke draws itself in as it leaves the ground and is eaten from the tail near the top.
		mat.set_shader_parameter("head", smoothstep(0.0, 0.16, c) * 1.06 * (1.0 if rise >= 1.0 else clampf((rise + 0.02 - c) * 7.0, 0.0, 1.0)))
		mat.set_shader_parameter("tail", maxf(smoothstep(0.72, 1.0, c), 1.0 - out) * 1.05 - 0.05)
		mat.set_shader_parameter("alpha", smoothstep(0.0, 0.35, out))

	for h in _hoops:
		var f: float = fposmod(age * h.rate + h.phase, 1.0)
		var mi: MeshInstance3D = h.mi
		mi.position.y = base + 1.0 + f * (height - 3.0)
		mi.scale = Vector3.ONE * radius * lerpf(0.9, 1.2, f)
		mi.rotation = Vector3(sin(age * 0.9 + h.phase * 9.0) * 0.12, age * 0.4 + h.phase * 5.0,
			cos(age * 0.7 + h.phase * 5.0) * 0.12)
		var env := smoothstep(0.0, 0.12, f) * (1.0 - smoothstep(0.75, 1.0, f))
		env *= 1.0 if f <= rise + 0.02 else 0.0
		mi.visible = env > 0.01
		h.mat.set_shader_parameter("alpha", env * out)
		h.mat.set_shader_parameter("width", 0.28 * lerpf(1.0, 0.6, f))
		h.mat.set_shader_parameter("dash_fill", lerpf(1.2, 0.5, smoothstep(0.5, 1.0, f)) * lerpf(0.3, 1.0, out))

	for r in _ripples:
		var f := fposmod(age * 0.55 + r.phase, 1.0)
		var mi: MeshInstance3D = r.mi
		mi.scale = Vector3.ONE * radius * lerpf(0.55, 1.5, 1.0 - pow(1.0 - f, 2.0))
		r.mat.set_shader_parameter("width", 0.17 * (1.0 - 0.7 * f))
		r.mat.set_shader_parameter("dash_fill", lerpf(1.25, 0.3, smoothstep(0.3, 1.0, f)))
		r.mat.set_shader_parameter("alpha", (1.0 - smoothstep(0.75, 1.0, f)) * out)

	for p in _puffs:
		var f := fposmod(age * 0.5 + p.phase, 1.0)
		var mi: MeshInstance3D = p.mi
		var a: float = p.ang + age * 0.5
		var rr := radius * lerpf(0.75, 1.25, 1.0 - pow(1.0 - f, 2.0))
		mi.position = Vector3(cos(a) * rr, base + 0.55 + f * 1.3, sin(a) * rr)
		mi.scale = Vector3.ONE * lerpf(1.5, 2.5, f)
		p.mat.set_shader_parameter("t", f)
		p.mat.set_shader_parameter("alpha", out)

	for p in _crown:
		var f := fposmod(age * 0.42 + p.phase, 1.0)
		var mi: MeshInstance3D = p.mi
		var a: float = p.ang + age * 0.35
		var rr := radius * lerpf(0.5, 1.5, 1.0 - pow(1.0 - f, 2.0))
		mi.position = Vector3(cos(a) * rr, -base - 3.0 + f * 2.6, sin(a) * rr)
		mi.scale = Vector3.ONE * lerpf(2.0, 3.6, f)
		mi.visible = rise >= 1.0
		p.mat.set_shader_parameter("t", f)
		p.mat.set_shader_parameter("alpha", out)
