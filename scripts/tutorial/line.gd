extends Node3D
## The closing run of a tutorial: a few gold rings to go through in order, without falling.
## tutorial.gd shows it for the step that needs it and calls tick(); `passed` is how many are done.
## Looks like the time trial's gates (scripts/modes/time_trial.gd) so the course is familiar later.

const RADIUS := 3.25
const TRIGGER := 4.7               # generous, like the gates: clipping a ring counts
const BRIGHT := Color(1.0, 0.84, 0.28)
const SOON := Color(0.98, 0.93, 0.8, 0.55)
const INK := Color(0.13, 0.11, 0.16)
const GOOD := Color(0.36, 0.72, 0.42, 0.5)

var points: Array = []
var passed := 0
var _rings: Array = []             # per ring: [root, ring material, outline material]
var _prev := Vector3.ZERO
var _clock := 0.0


func setup(pts: Array, from: Vector3) -> void:
	points = pts
	var torus := TorusMesh.new()
	torus.inner_radius = RADIUS - 0.24
	torus.outer_radius = RADIUS + 0.24
	torus.rings = 48
	torus.ring_segments = 10
	for i in points.size():
		var before: Vector3 = from if i == 0 else points[i - 1]
		var after: Vector3 = points[mini(i + 1, points.size() - 1)]
		var dir := after - before
		dir.y = 0.0
		var root := Node3D.new()
		add_child(root)
		root.global_transform = Transform3D(Basis.looking_at(dir.normalized(), Vector3.UP), points[i])
		var mats: Array = [root]
		for outline in [false, true]:
			var m := StandardMaterial3D.new()
			m.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
			m.disable_fog = true
			if outline:
				m.cull_mode = BaseMaterial3D.CULL_FRONT
				m.grow = true
				m.grow_amount = 0.11
			else:
				m.render_priority = 1
			var mi := MeshInstance3D.new()
			mi.mesh = torus
			mi.rotation.x = PI * 0.5
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.material_override = m
			root.add_child(mi)
			mats.append(m)
		_rings.append(mats)
	restart(from)


func restart(at: Vector3) -> void:
	passed = 0
	_prev = at
	_paint()


## The ring to go for, or null when all are done.
func next():
	return points[passed] if passed < points.size() else null


## Once per physics tick with the player's position. True when a ring was just passed.
func tick(pos: Vector3) -> bool:
	var from := _prev
	_prev = pos
	if passed >= points.size() or from.distance_to(pos) > 8.0:
		return false                  # done, or a respawn and not a move
	var c: Vector3 = points[passed]
	var n: Vector3 = _rings[passed][0].global_transform.basis.z
	var a := (from - c).dot(n)
	var b := (pos - c).dot(n)
	var hit := pos.distance_to(c) < RADIUS * 0.6
	if a * b <= 0.0 and absf(a - b) > 0.00001:
		hit = hit or from.lerp(pos, a / (a - b)).distance_to(c) <= TRIGGER
	if hit:
		passed += 1
		_paint()
	return hit


func _paint() -> void:
	for i in _rings.size():
		var col := GOOD if i < passed else (BRIGHT if i == passed else SOON)
		_rings[i][1].albedo_color = col
		_rings[i][2].albedo_color = Color(INK.r, INK.g, INK.b, 1.0 if i == passed else 0.35)
		_rings[i][0].scale = Vector3.ONE


func _process(delta: float) -> void:
	_clock += delta
	if passed < _rings.size():
		_rings[passed][0].scale = Vector3.ONE * (1.0 + 0.04 * sin(_clock * 5.0))
