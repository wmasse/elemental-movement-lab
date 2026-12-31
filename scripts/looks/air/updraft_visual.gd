extends Node3D
## AIR: the updraft column. "Go here to rise."
## Rising spiral ribbons, a few ring gates drifting upward, cloud puffs and ripple rings at
## the base, and a very faint body of rising dashes. Origin is the middle of the column.
## It draws itself upward when cast and unravels in its last second (reads `life` from
## scripts/updraft.gd).

const AirFx = preload("res://scripts/looks/air/air_fx.gd")
const COLUMN := preload("res://scripts/looks/air/column.gdshader")

const FADE_IN := 0.7
const FADE_OUT := 1.0
const HOOPS := 4
const PUFFS := 6
const RIPPLES := 2

var structure: Node3D
var radius := 3.0
var height := 24.0
var age := 0.0

var _spirals: Array = []     # {mat, speed}
var _spin: Node3D
var _hoops: Array = []       # {mi, mat, phase}
var _puffs: Array = []       # {mi, mat, phase, ang}
var _ripples: Array = []     # {mi, mat, phase}
var _col_mat: ShaderMaterial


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
	_col_mat.shader = COLUMN
	_col_mat.set_shader_parameter("time_off", randf() * 20.0)
	add_child(AirFx.mesh_node(cyl, _col_mat))

	# Spiral ribbons: three bold ones on the outside, two thin fast ones inside.
	_spin = Node3D.new()
	add_child(_spin)
	for i in 5:
		var outer := i < 3
		var n := 120
		var pts := PackedVector3Array()
		var taper := PackedFloat32Array()
		var turns := 2.25 if outer else -3.0
		var ph := TAU * i / 3.0 if outer else PI * i + 0.6
		for k in n:
			var f := float(k) / float(n - 1)
			var r := radius * (0.86 if outer else 0.42)
			# Gathers in from the ground, flares open at the top.
			r += radius * 0.35 * pow(1.0 - smoothstep(0.0, 0.14, f), 2.0)
			r += radius * (0.4 if outer else 0.25) * pow(smoothstep(0.78, 1.0, f), 2.0)
			var a := ph + turns * TAU * f
			pts.append(Vector3(cos(a) * r, base + f * height, sin(a) * r))
			taper.append(smoothstep(0.0, 0.1, f) * (1.0 - smoothstep(0.8, 1.0, f)))
		var mat: ShaderMaterial = AirFx.ribbon_mat(0.40 if outer else 0.2)
		mat.set_shader_parameter("dash_count", 4.0 if outer else 6.0)
		mat.set_shader_parameter("dash_fill", 0.78 if outer else 0.55)
		mat.set_shader_parameter("soft_head", 0.06)
		mat.set_shader_parameter("soft_tail", 0.0001)
		mat.set_shader_parameter("tip_bright", 0.0)
		mat.set_shader_parameter("far_boost", 0.03)
		mat.set_shader_parameter("head", 0.0)
		_spin.add_child(AirFx.mesh_node(AirFx.ribbon_mesh(pts, false, taper), mat))
		_spirals.append({"mat": mat, "speed": 0.5 if outer else 0.95, "scroll": randf()})

	# Ring gates drifting upward.
	for i in HOOPS:
		var mat: ShaderMaterial = AirFx.ribbon_mat(0.2)
		mat.set_shader_parameter("dash_count", 3.0)
		mat.set_shader_parameter("dash_fill", 0.86)
		mat.set_shader_parameter("soft_head", 0.0001)
		mat.set_shader_parameter("soft_tail", 0.0001)
		mat.set_shader_parameter("tip_bright", 0.0)
		mat.set_shader_parameter("far_boost", 0.03)
		var mi: MeshInstance3D = AirFx.mesh_node(AirFx.circle_mesh(), mat)
		add_child(mi)
		_hoops.append({"mi": mi, "mat": mat, "phase": float(i) / HOOPS})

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

	_spin.rotation.y = -age * 0.55
	for sp in _spirals:
		var mat: ShaderMaterial = sp.mat
		sp.scroll += delta * sp.speed
		mat.set_shader_parameter("scroll", sp.scroll)
		mat.set_shader_parameter("head", rise * 1.06)
		# Going out: the strokes shorten into dashes and the tail climbs away.
		mat.set_shader_parameter("tail", (1.0 - out) * 0.9 - 0.001)
		mat.set_shader_parameter("soft_tail", 0.0001 if out >= 1.0 else 0.25)
		mat.set_shader_parameter("alpha", smoothstep(0.0, 0.35, out))

	for h in _hoops:
		var f := fposmod(age * 0.2 + h.phase, 1.0)
		var mi: MeshInstance3D = h.mi
		mi.position.y = base + 1.0 + f * (height - 3.0)
		mi.scale = Vector3.ONE * radius * lerpf(0.92, 1.12, f)
		mi.rotation = Vector3(sin(age * 0.9 + h.phase * 9.0) * 0.07, age * 0.4 + h.phase * 5.0,
			cos(age * 0.7 + h.phase * 5.0) * 0.07)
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
