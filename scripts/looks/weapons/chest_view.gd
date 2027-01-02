extends Node3D
## A weapon chest. Made by weapon_view.gd: WeaponView.chest(tier), tier 1 (a lacquer trunk) or 2 (taller, gilded).
## It stands on its origin and its front looks along -Z. open() throws the lid back, close() shuts it.
## `slot` is the place above it where something can be shown.
## Full: the ink in it glows and breathes. Open: the glow is gone, so from afar you see it is empty.

const View = "res://scripts/looks/weapons/weapon_view.gd"
const Style = preload("res://scripts/style/style.gd")
const WeaponFx = preload("res://scripts/looks/weapons/weapon_fx.gd")
const INK := [Color(0.25, 0.66, 0.90), Color(0.98, 0.66, 0.16)]      # by tier: blue, gold
const WIDE := 1.95                                # rad the lid opens
const SEEN := 90.0                                # m within which it breathes

var tier := 1
var slot: Node3D

var _skel: Skeleton3D
var _bones := {}
var _glass: ShaderMaterial
var _lid := 0.0                                   # rad, and its speed: a spring
var _lid_v := 0.0
var _goal := 0.0
var _full := 1.0                                  # how full it looks
var _t := randf() * 6.0
var _stand_lid: Node3D


func build(which: int) -> void:
	tier = clampi(which, 1, 2)
	physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	slot = Node3D.new()
	slot.position = Vector3(0, 0.90 if tier == 1 else 0.98, 0)
	add_child(slot)
	var views = load(View)
	# a material of its own: its glow changes, and the shared ones must not
	_glass = views.ink_glass(INK[tier - 1]).duplicate()
	_glass.set_shader_parameter("grain", 9.0)
	var scene: Node3D = views.model("chest_%d" % tier)
	if scene == null:
		_stand_in()
		return
	add_child(scene)
	views.dress(scene, _glass, 0.005)
	var found := scene.find_children("*", "Skeleton3D", true, false)
	if found.is_empty():
		return
	_skel = found[0]
	for i in _skel.get_bone_count():
		_bones[_skel.get_bone_name(i)] = [i, _skel.get_bone_rest(i).origin, _skel.get_bone_rest(i).basis.get_rotation_quaternion()]


func _stand_in() -> void:
	var w := 0.92 if tier == 1 else 1.08
	var h := 0.34 if tier == 1 else 0.42
	_add(self, Vector3(w, h, 0.54), Vector3(0, h * 0.5, 0), Style.wash_ex(Color(0.23, 0.21, 0.33), {"local": true}))
	_add(self, Vector3(0.24, 0.12, 0.03), Vector3(0, h * 0.5, -0.285), _glass)
	_stand_lid = Node3D.new()
	_stand_lid.position = Vector3(0, h, 0.27)
	add_child(_stand_lid)
	var top: Material = Style.wash_ex(Color(0.94, 0.88, 0.76) if tier == 1 else Color(0.86, 0.63, 0.27), {"local": true})
	_add(_stand_lid, Vector3(w + 0.03, 0.14, 0.57), Vector3(0, 0.07, -0.27), top)


func _add(to: Node3D, size: Vector3, at: Vector3, mat: Material) -> void:
	var box := BoxMesh.new()
	box.size = size
	var mi := MeshInstance3D.new()
	mi.mesh = box
	mi.material_override = mat
	mi.position = at
	to.add_child(mi)


func open() -> void:
	if _goal > 0.0:
		return
	_goal = WIDE
	_lid_v = 9.0                                  # thrown, not lifted
	var fx := WeaponFx.of(self)
	if fx != null:
		var at := global_position + Vector3.UP * 0.45
		fx.spark(at, Vector3.UP, 6 if tier == 1 else 9, 0.8 if tier == 1 else 1.2, WeaponFx.CREAM)
		fx.burst(at, Vector3.UP, 10 if tier == 1 else 18, 5.5, 0.5, 0.09, INK[tier - 1], WeaponFx.CREAM)


func close() -> void:
	_goal = 0.0


func _process(delta: float) -> void:
	var dt := minf(delta, 0.05)
	_t += dt
	var still := absf(_lid - _goal) < 0.001 and absf(_lid_v) < 0.01
	if not still:
		var left := dt
		while left > 0.0:
			var h := minf(left, 0.008)
			left -= h
			_lid_v += ((_goal - _lid) * 190.0 - _lid_v * (13.0 if _goal > 0.0 else 22.0)) * h
			_lid += _lid_v * h
			if _lid < 0.0:                        # it falls shut and bounces once
				_lid = 0.0
				_lid_v = -_lid_v * 0.25
		_pose()
	elif _lid != _goal:
		_lid = _goal
		_lid_v = 0.0
		_pose()
	var want := 1.0 if _goal <= 0.0 else 0.0
	var moving := absf(_full - want) > 0.001
	_full = move_toward(_full, want, dt * 2.5)
	if moving or want > 0.0:
		var cam := get_viewport().get_camera_3d()
		if moving or (cam != null and cam.global_position.distance_to(global_position) < SEEN):
			_glass.set_shader_parameter("glow", _full * (0.45 + 0.20 * sin(_t * 2.1)) + 0.02)


func _pose() -> void:
	# the hinge is at the back (+Z): opening lifts the front edge up and over, a turn about +X
	if _stand_lid != null:
		_stand_lid.rotation.x = _lid
	if _skel == null:
		return
	var turn := Quaternion(Vector3.RIGHT, _lid)
	if _bones.has("lid"):
		var b: Array = _bones["lid"]
		_skel.set_bone_pose_rotation(b[0], turn * (b[2] as Quaternion))
	if _bones.has("latch"):
		var l: Array = _bones["latch"]
		_skel.set_bone_pose_rotation(l[0], Quaternion(Vector3.RIGHT, 0.9 * smoothstep(0.0, 0.3, _lid)) * (l[2] as Quaternion))
	if _bones.has("tray"):
		var t: Array = _bones["tray"]
		_skel.set_bone_pose_position(t[0], (t[1] as Vector3) + Vector3.UP * 0.05 * smoothstep(0.0, WIDE, _lid))
