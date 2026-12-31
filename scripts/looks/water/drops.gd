extends MultiMeshInstance3D
## One pooled multimesh for every loose water droplet (rope drips, splashes, spray, geyser).
## Droplets are simulated here in world space so they are left behind by a fast player.

const WaterFx = preload("res://scripts/looks/water/water_fx.gd")
const COUNT := 140
const GRAVITY := 16.0

var _pos := PackedVector3Array()
var _vel := PackedVector3Array()
var _life := PackedFloat32Array()
var _max := PackedFloat32Array()
var _size := PackedFloat32Array()
var _next := 0
var _alive := 0


func _init() -> void:
	_pos.resize(COUNT)
	_vel.resize(COUNT)
	_life.resize(COUNT)
	_max.resize(COUNT)
	_size.resize(COUNT)
	var mm := MultiMesh.new()
	mm.transform_format = MultiMesh.TRANSFORM_3D
	mm.use_colors = true
	var sm := SphereMesh.new()
	sm.radius = 0.5
	sm.height = 1.0
	sm.radial_segments = 8
	sm.rings = 4
	mm.mesh = sm
	mm.instance_count = COUNT
	var hidden := Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), Vector3.ZERO)
	for i in COUNT:
		mm.set_instance_transform(i, hidden)
		mm.set_instance_color(i, Color(0, 0, 0))
	mm.custom_aabb = AABB(Vector3.ONE * -5000.0, Vector3.ONE * 10000.0)
	multimesh = mm
	material_override = WaterFx.material("drops")
	cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	top_level = true


## `pale` 0..1 tints the drop toward light spray.
func emit(pos: Vector3, vel: Vector3, size := 0.1, life := 0.5, pale := 0.0) -> void:
	var i := _next
	_next = (_next + 1) % COUNT
	_pos[i] = pos
	_vel[i] = vel
	_life[i] = life
	_max[i] = life
	_size[i] = size
	multimesh.set_instance_color(i, Color(pale, 0, 0))


## A burst of droplets thrown out around `dir` (cone half-angle `spread`, radians).
func burst(pos: Vector3, dir: Vector3, n: int, speed: float, spread := 0.8, size := 0.12) -> void:
	for k in n:
		var d := (dir + Vector3(randf_range(-1, 1), randf_range(-1, 1), randf_range(-1, 1)) * spread).normalized()
		emit(pos + d * 0.1, d * speed * randf_range(0.45, 1.0), size * randf_range(0.5, 1.3),
			randf_range(0.35, 0.7), randf() * 0.6)


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	var mm := multimesh
	for i in COUNT:
		var l := _life[i]
		if l <= 0.0:
			continue
		l -= dt
		_life[i] = l
		if l <= 0.0:
			mm.set_instance_transform(i, Transform3D(Basis.IDENTITY.scaled(Vector3.ZERO), _pos[i]))
			continue
		var v := _vel[i]
		v.y -= GRAVITY * dt
		v *= 1.0 - 0.8 * dt
		_vel[i] = v
		var p := _pos[i] + v * dt
		_pos[i] = p
		var k := l / _max[i]
		# pop in, hold, then shrink away like a bead losing its water
		var s := _size[i] * minf(1.0, (1.0 - k) * 8.0 + 0.3) * smoothstep(0.0, 0.45, k)
		var sp := v.length()
		var y := v / sp if sp > 0.2 else Vector3.UP
		var x := y.cross(Vector3.RIGHT if absf(y.x) < 0.9 else Vector3.FORWARD).normalized()
		var z := x.cross(y)
		var stretch := 1.0 + minf(sp * 0.09, 1.6)
		mm.set_instance_transform(i, Transform3D(Basis(x * s, y * s * stretch, z * s), p))
