extends Node3D
## The hero's arms in first person: copies of the arm meshes the character wears right now (its own
## or its skin's) on a small skeleton of their own, hung on the camera. Nothing is modelled for it, so
## every hero and every skin has them. Poses are two hand targets per kit state, reached by
## two-bone arms, eased; fingers copy the live character's.
##
## Hand targets are in camera space: x to the side (for the right hand; mirrored for the left),
## y up, z back. The whole thing is drawn at SIZE and that much closer, which looks the same on screen but
## does not stick into a wall the player stands against.

const Dress = preload("res://scripts/skins/dress.gd")
const SIZE := 0.55
const UPPER := ["upperarm_", "upper_arm_", "arm_u_"]
const LOWER := ["forearm_", "arm_l_"]
const LEFT_CASTS := ["cast", "swing", "zip", "trail"]      # with a gun in the right hand these are the left one's
const WIDE_SLEEVE := 0.62
const SHOULDER_DROP := 0.24       # shoulders below the eye (m) ...
const SHOULDER_BACK := 0.10       # ... and behind it

## state -> [right hand, right fingers point, left hand, left fingers point]; x is mirrored for the left.
const POSES := {
	"idle": [Vector3(0.29, -0.33, -0.40), Vector3(-0.25, 0.25, -1.0), Vector3(0.29, -0.33, -0.40), Vector3(-0.25, 0.25, -1.0)],
	"run": [Vector3(0.28, -0.33, -0.38), Vector3(-0.3, 0.45, -1.0), Vector3(0.28, -0.33, -0.38), Vector3(-0.3, 0.45, -1.0)],
	"air": [Vector3(0.38, -0.27, -0.38), Vector3(0.35, 0.3, -1.0), Vector3(0.38, -0.27, -0.38), Vector3(0.35, 0.3, -1.0)],
	"cast": [Vector3(0.17, -0.15, -0.60), Vector3(-0.1, 0.5, -1.0), Vector3(0.30, -0.34, -0.36), Vector3(-0.2, 0.2, -1.0)],
	"swing": [Vector3(0.20, -0.02, -0.56), Vector3(0.0, 0.8, -1.0), Vector3(0.34, -0.33, -0.36), Vector3(0.2, 0.3, -1.0)],
	"zip": [Vector3(0.16, -0.14, -0.62), Vector3(0.0, 0.2, -1.0), Vector3(0.34, -0.33, -0.36), Vector3(0.1, 0.1, -1.0)],
	"trail": [Vector3(0.20, -0.22, -0.56), Vector3(0.0, -0.1, -1.0), Vector3(0.38, -0.32, -0.34), Vector3(0.5, 0.1, -1.0)],
	"glide": [Vector3(0.50, -0.17, -0.38), Vector3(1.0, 0.1, -0.5), Vector3(0.50, -0.17, -0.38), Vector3(1.0, 0.1, -0.5)],
	"jet": [Vector3(0.36, -0.26, -0.40), Vector3(0.35, -0.7, -0.5), Vector3(0.36, -0.26, -0.40), Vector3(0.35, -0.7, -0.5)],
	"hover": [Vector3(0.36, -0.26, -0.42), Vector3(0.4, -0.3, -1.0), Vector3(0.36, -0.26, -0.42), Vector3(0.4, -0.3, -1.0)],
	"burn": [Vector3(0.38, -0.36, -0.30), Vector3(0.35, -0.8, 0.1), Vector3(0.38, -0.36, -0.30), Vector3(0.35, -0.8, 0.1)],
	"slam": [Vector3(0.20, -0.24, -0.52), Vector3(-0.2, -0.7, -0.8), Vector3(0.20, -0.24, -0.52), Vector3(-0.2, -0.7, -0.8)],
	"slide": [Vector3(0.28, -0.28, -0.42), Vector3(-0.1, 0.5, -1.0), Vector3(0.42, -0.36, -0.28), Vector3(0.5, -0.4, -0.5)],
	"ult": [Vector3(0.42, -0.27, -0.46), Vector3(0.25, 0.7, -0.8), Vector3(0.42, -0.27, -0.46), Vector3(0.25, 0.7, -0.8)],
}

var view                         # first_person.gd
var skel: Skeleton3D
var _from: Skeleton3D            # the live skeleton
var _sig := []
var _chk := 0.0
var _sides := []                 # per side (0 left, 1 right): bones and measures
var _at := [Vector3(-0.3, -0.6, -0.3), Vector3(0.3, -0.6, -0.3)]    # eased hand targets, camera space
var _dir := [Vector3.FORWARD, Vector3.FORWARD]
var _hands := [Vector3(-0.3, -0.3, -0.4), Vector3(0.3, -0.3, -0.4)] # where the hands ended up, camera space (drawn size)
var _t := 0.0
var _sway := Vector3.ZERO
var _look := Vector2.ZERO
var gun                          # the weapon in hand (scripts/looks/weapons/weapon_view.gd sets it every frame), or null
var _gun_k := [0.0, 0.0]         # how far each hand is on it
var _thumb := [Vector3(0.7, 0.75, 0.0), Vector3(-0.7, 0.75, 0.0)]


## A gun is in the hands (a dropped one is freed, so this can change from one frame to the next).
func armed() -> bool:
	return gun != null and is_instance_valid(gun) and gun.is_inside_tree()


func hand(i: int) -> Vector3:
	return view.p.cam.global_transform * (_hands[i] as Vector3)


# ---------------------------------------------------------------- building

func _signature() -> Array:
	var ch = view.p.character
	if ch == null or not is_instance_valid(ch):
		return []
	return [ch.get_instance_id(), ch.get_meta("skin_id", ""), ch.get_meta("skin_choice", 0)]


func _bone(s: Skeleton3D, names: Array, tag: String) -> int:
	for n in names:
		var b := s.find_bone(n + tag)
		if b >= 0:
			return b
	return -1


func build() -> void:
	_sides.clear()
	if skel != null:
		skel.queue_free()
		skel = null
	var ch = view.p.character
	_from = Dress.skeleton(ch) if ch != null and is_instance_valid(ch) else null
	if _from == null:
		return
	skel = Skeleton3D.new()
	for b in _from.get_bone_count():
		skel.add_bone(_from.get_bone_name(b))
	for b in _from.get_bone_count():
		skel.set_bone_parent(b, _from.get_bone_parent(b))
		skel.set_bone_rest(b, _from.get_bone_rest(b))
	skel.reset_bone_poses()
	skel.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	add_child(skel)
	# the water hero's skeleton faces the other way: character space is what everything below is in
	skel.basis = (ch.global_transform.affine_inverse() * _from.global_transform).basis.orthonormalized()
	for m in _from.get_children():
		if not m is MeshInstance3D or not m.visible:
			continue
		var group: String = Dress.group_of(String(m.get_meta("part", m.name)))
		if group != "arms" and not group.begins_with("hand"):      # (a mythic's choice of hands: "handA" ...)
			continue
		var c := MeshInstance3D.new()
		c.mesh = m.mesh
		c.skin = m.skin
		c.material_override = m.material_override
		for i in m.get_surface_override_material_count():
			c.set_surface_override_material(i, m.get_surface_override_material(i))
		c.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		c.extra_cull_margin = 4.0
		skel.add_child(c)
		c.skeleton = NodePath("..")
	for tag in ["L", "R"]:
		var s := {"u": _bone(skel, UPPER, tag), "l": _bone(skel, LOWER, tag), "h": skel.find_bone("hand_" + tag)}
		if s.u < 0 or s.l < 0 or s.h < 0:
			_sides.clear()
			return
		for k in ["u", "l", "h"]:
			var r: Transform3D = skel.transform * skel.get_bone_global_rest(s[k])
			s["r" + k] = r.basis
			s["o" + k] = r.origin
		s["l1"] = s.ou.distance_to(s.ol)
		s["l2"] = s.ol.distance_to(s.oh)
		# wide sleeves (water) hide the hands from above: a slimmer, shorter forearm pulls the cuff back
		s["slim"] = WIDE_SLEEVE if view.p.el_name == "water" else 1.0
		s["l2"] *= s.slim
		skel.set_bone_pose_scale(s.l, Vector3.ONE * s.slim)
		skel.set_bone_pose_scale(s.h, Vector3.ONE / s.slim)
		s["ru_f"] = _frame(s.ol - s.ou, Vector3.FORWARD).inverse() * s.ru
		s["rl_f"] = _frame(s.oh - s.ol, Vector3.FORWARD).inverse() * s.rl
		s["rh_f"] = _frame(s.oh - s.ol, Vector3.FORWARD).inverse() * s.rh
		var fingers := []
		for b in skel.get_bone_count():
			if skel.get_bone_parent(b) == s.h or skel.get_bone_parent(b) in fingers:
				fingers.append(b)
		s["fingers"] = fingers
		_sides.append(s)


## A frame whose first axis runs along `d`, the second as near to `ref` as it can.
static func _frame(d: Vector3, ref: Vector3) -> Basis:
	var x := d.normalized()
	var y := ref - x * ref.dot(x)
	if y.length() < 0.01:
		y = Vector3.UP - x * x.y
	y = y.normalized()
	return Basis(x, y, x.cross(y))


# ---------------------------------------------------------------- per frame

func _state() -> String:
	var p = view.p
	var st: Dictionary = p.el.vis()
	var mode := String(st.get("mode", ""))
	var since := float(st.get("since_cast", 99.0))
	if since < 0.28:
		return "cast"
	if POSES.has(mode):
		return mode
	if p.ult != null and p.ult.is_active():
		return "ult"
	if p.sliding:
		return "slide"
	if not p.is_on_floor():
		return "air"
	return "run" if p.hv().length() > 2.0 else "idle"


## Runs right after the camera has been placed.
func pose(delta: float) -> void:
	_chk -= delta
	if _chk <= 0.0 or (not _sig.is_empty() and (not is_instance_valid(view.p.character) or _sig[0] != view.p.character.get_instance_id())):
		_chk = 0.2
		var sig := _signature()
		if sig != _sig:
			_sig = sig
			build()
	if _sides.size() < 2 or not is_instance_valid(_from):
		return
	_t += delta
	var p = view.p
	var state := _state()
	var ps: Array = POSES[state]
	# the arms trail the view a little, and a run swings them
	var turned := Vector2(wrapf(p.yaw - _look.x, -PI, PI), p.pitch - _look.y)
	_look = Vector2(p.yaw, p.pitch)
	var m: float = view.motion
	var want := Vector3(clampf(turned.x / maxf(delta, 0.001), -8.0, 8.0) * 0.006, clampf(-turned.y / maxf(delta, 0.001), -6.0, 6.0) * 0.006
		- clampf(p.velocity.y, -30.0, 30.0) * 0.0015, 0.0) * m
	_sway = _sway.lerp(want, 1.0 - exp(-10.0 * delta))
	var quick := 1.0 - exp(-(22.0 if state in ["cast", "swing", "zip"] else 11.0) * delta)
	var chest := Vector3(0, -SHOULDER_DROP, SHOULDER_BACK)
	var left_casts: bool = armed() and state in LEFT_CASTS
	for i in 2:
		var sg := -1.0 if i == 0 else 1.0
		var mir := Vector3(sg, 1, 1)
		var casts: bool = i == (0 if left_casts else 1)
		var as_left: bool = i == 0 and not left_casts
		var to: Vector3 = ps[2 if as_left else 0] * mir
		var fd: Vector3 = ps[3 if as_left else 1] * mir
		if state == "run":
			var s: float = sin(view._phase * PI) * sg * 0.5 * view._bob
			to += Vector3(0, 0.05 * absf(s) + 0.03 * s, -0.12 * s) * lerpf(0.4, 1.0, m)
		elif state == "idle":
			to.y += sin(_t * 1.7 + i) * 0.005
		if casts and state in ["swing", "zip"]:
			# the casting arm follows the rope
			var d: Vector3 = (p.cam.global_transform.basis.inverse() * (p.el.vis().get("target", p.global_position) - p.cam.global_position)).normalized()
			if d.z < -0.15:
				to = Vector3(0.20 * sg, -0.16, -0.16) + d * 0.40
				fd = d
		_at[i] = (_at[i] as Vector3).lerp(to, quick)
		_dir[i] = (_dir[i] as Vector3).lerp(fd.normalized(), quick)
		var point: Vector3 = _at[i] + _sway
		var along: Vector3 = _dir[i]
		_thumb[i] = Vector3(-sg * 0.7, 0.75, 0.0)       # palms turned in and a little down
		if armed():
			# a gun: the right hand on its grip, the left under its fore-end unless the kit needs it
			var one: bool = gun.id == "sidearm"
			var on := 1.0 if i == 1 else (0.0 if not state in ["idle", "run", "air", "slide"] else 1.0)
			_gun_k[i] = lerpf(_gun_k[i], on, 1.0 - exp(-14.0 * delta))
			var g: Transform3D = gun.eye_place() * gun.handling()
			var fingers := Vector3(0.0, -0.22, -1.0) if i == 1 else Vector3(0.62, 0.30, -0.72)
			var spot: Vector3 = Vector3(0.008, -0.012, 0.012) if i == 1 else gun.left_hand() + Vector3(-0.024, -0.030, 0.0)
			var up: Vector3 = Vector3(0, 1, -0.25) if i == 1 else Vector3(-0.75, 0.3, -0.55)
			if one and i == 0 and not gun.reloading():
				# a pistol: the left hand lies round the right one
				fingers = Vector3(0.70, -0.05, -0.70)
				up = Vector3(-0.35, 1.0, -0.35)
				spot = gun.left_hand() + Vector3(-0.030, -0.020, -0.010)
			var w: float = smoothstep(0.0, 1.0, _gun_k[i])
			fingers = (g.basis * fingers).normalized()
			point = point.lerp(g * spot - fingers * 0.075, w)
			along = along.lerp(fingers, w)
			_thumb[i] = (_thumb[i] as Vector3).lerp(g.basis * up, w)
		else:
			_gun_k[i] = 0.0
		_reach(i, sg, chest, point, along)
	position = Vector3.ZERO
	scale = Vector3.ONE * SIZE


func _reach(i: int, sg: float, chest: Vector3, to: Vector3, fingers: Vector3) -> void:
	var s: Dictionary = _sides[i]
	var root := Vector3(s.ou.x, 0, 0) + chest
	if i == 0:
		# one origin for both: the skeleton sits so that its shoulders are at the chest point
		skel.position = chest - Vector3(0, s.ou.y, s.ou.z)
	var d := to - root
	var l1: float = s.l1
	var l2: float = s.l2
	# on a gun the shoulder comes along (it is below the picture), so that the hand always reaches
	var push := d.normalized() * maxf(0.0, d.length() - (l1 + l2) * 0.93) * smoothstep(0.0, 1.0, float(_gun_k[i]))
	root += push
	d -= push
	var par := skel.get_bone_parent(s.u)
	var above := skel.basis * (skel.get_bone_global_pose(par).basis if par >= 0 else Basis.IDENTITY)
	skel.set_bone_pose_position(s.u, skel.get_bone_rest(s.u).origin + above.inverse() * push)
	var len := clampf(d.length(), absf(l1 - l2) + 0.02, (l1 + l2) * 0.995)
	d = d.normalized()
	var a := (l1 * l1 - l2 * l2 + len * len) / (2.0 * len)
	var h := sqrt(maxf(l1 * l1 - a * a, 0.0))
	var pole := Vector3(sg * 0.55, -1.0, 0.25)
	pole = (pole - d * pole.dot(d)).normalized()
	var elbow := root + d * a + pole * h
	var wrist := root + d * len
	var thumb: Vector3 = _thumb[i]
	_turn(s.u, _frame(elbow - root, wrist - elbow) * s.ru_f)
	_turn(s.l, _frame(wrist - elbow, thumb) * s.rl_f)
	_turn(s.h, _frame(fingers, thumb) * s.rh_f)
	for b in s.fingers:
		skel.set_bone_pose_rotation(b, _from.get_bone_pose_rotation(b))
	_hands[i] = (wrist + fingers.normalized() * 0.09) * SIZE


## Give a bone this orientation in character space.
func _turn(b: int, want: Basis) -> void:
	var par := skel.get_bone_parent(b)
	var above := skel.basis * (skel.get_bone_global_pose(par).basis if par >= 0 else Basis.IDENTITY)
	skel.set_bone_pose_rotation(b, (above.inverse() * want).get_rotation_quaternion())
