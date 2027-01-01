extends RefCounted
## Finishing pass shared by the five hero rigs, so they read as solid, richly coloured
## figures from the gameplay camera (small on screen, seen from behind).
##
##     const Figure = preload("res://scripts/characters/figure.gd")
##     Figure.apply(rig, {...})                 every wash material under rig
##     ribbon.mat = Figure.mat(Style.wash_ex(...), {...})   a material used on a runtime mesh
##
## What it does to each wash material (on a cached private copy, the shared one is untouched):
##   - "figure lines" (see the "figure" option at the top of scripts/style/style.gd): thin,
##     opaque outlines sized in the world instead of wide half-transparent bands.
##   - deeper shadow tone ("shade" above 1) so the figure has its own value range and does
##     not melt into the pale sand.
##   - optional colour push and a rim on the sunlit edge.
## Options (all optional):
##   "shade": float (1.3)     shadow depth for materials that still have the default 1.0
##   "sat": float (1.0)       saturation multiplier        "val": float (1.0)  value multiplier
##   "lift": float (0.0)      minimum value (brightness) of a colour: keeps near-black cloth
##                            from collapsing into a flat silhouette
##   "rim": float (0.0)       rim strength for materials that have none
##   "rim_color": Color       (white)
##   "lines": bool (true)     false = leave the outline weight alone

const Style = preload("res://scripts/style/style.gd")
const HULL_SHADER := "res://scripts/characters/hull.gdshader"

const HULL_FAR := 42.0          # metres: beyond this the ink shell is not drawn (the screen-space
                                # ink pass still outlines the figure, which is a few dozen pixels tall)

static var _hull_mat: ShaderMaterial
static var _shadow_mat: StandardMaterial3D
static var _cache := {}
static var _scenes := {}     # model path -> PackedScene of the parsed file


## A fresh copy of a hero model. The .glb is parsed once; every later call (changing hero,
## another player picking the same one) instantiates the packed result, which shares the
## meshes, skins and materials. Nothing in them may be edited in place: use overrides.
static func load_glb(path: String) -> Node3D:
	var packed: PackedScene = _scenes.get(path)
	if packed != null:
		return packed.instantiate()
	var doc := GLTFDocument.new()
	var st := GLTFState.new()
	if doc.append_from_file(ProjectSettings.globalize_path(path), st) != OK:
		return null
	var scene := doc.generate_scene(st)
	packed = PackedScene.new()
	if scene != null and packed.pack(scene) == OK:
		_scenes[path] = packed
	return scene


## Materials for a hero model built by tools/hero_lib.py: every imported surface becomes a
## figure wash (baked occlusion, optional gloss and glow), chosen by the NAME of its material:
## `table` maps a piece of the name to extra Style.wash_ex options (the longest piece found in
## the name wins), `base` are the options every surface gets. The mesh whose name ends in
## "Hull" is the outline: it gets the ink shell material and casts no shadow.
## A mesh whose name ends in "_Shadow" is the figure's shadow caster (a small shrunken copy of
## the whole figure): when the model has one, it alone casts the shadow and the visible meshes
## cast none, which saves a draw per surface per shadow cascade.
## Call Figure.apply(scene, {...}) afterwards as before.
static func dress(scene: Node, table := {}, base := {}) -> void:
	var meshes := scene.find_children("*", "MeshInstance3D", true, false)
	var proxy := false
	for n in meshes:
		if String(n.name).ends_with("_Shadow") and (n as MeshInstance3D).mesh != null:
			proxy = true
	for n in meshes:
		var mi: MeshInstance3D = n
		mi.extra_cull_margin = 4.0      # skinned: the bind-pose bounds do not follow the pose
		if mi.mesh == null:
			continue
		if String(mi.name).ends_with("_Shadow"):
			if _shadow_mat == null:
				_shadow_mat = StandardMaterial3D.new()
				_shadow_mat.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			mi.material_override = _shadow_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_SHADOWS_ONLY
			continue
		if proxy:
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
		if String(mi.name).ends_with("Hull"):
			if _hull_mat == null:
				_hull_mat = ShaderMaterial.new()
				_hull_mat.shader = load(HULL_SHADER)
			mi.material_override = _hull_mat
			mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
			mi.visibility_range_end = HULL_FAR
			mi.visibility_range_end_margin = 3.0
			continue
		for i in mi.mesh.get_surface_count():
			var src = mi.get_active_material(i)
			if not (src is BaseMaterial3D):
				continue
			var nm: String = src.resource_name.to_lower()
			var o := {"local": true, "variation": 0.6, "fig": true}
			o.merge(base, true)
			var best := ""
			for k in table:
				if nm.contains(k) and String(k).length() > best.length():
					best = k
			if best != "":
				o.merge(table[best], true)
			var c: Color = src.albedo_color
			mi.set_surface_override_material(i, Style.wash_ex(Color(c.r, c.g, c.b), o))


## Cloth guard for the hero rigs (coat skirts, capes, scarves, ribbons simulated in world space).
## `travel` is how far the body moved since the last simulated frame, `vel` / `prev_vel` its
## speed now and a frame ago, `dt` the (clamped) time the simulation is about to step.
## Returns the part of the travel the cloth must be CARRIED over instead of simulated through:
## zero on a normal frame; after a teleport, a respawn, a network correction or a stalled frame
## (where the body covered far more ground than its speed explains in `dt`) everything beyond
## `vel * dt`. Add the result to every simulated point and to the remembered body position.
## Without it one such frame reads as a gust of hundreds of m/s and turns the cloth inside out.
static func cloth_carry(travel: Vector3, vel: Vector3, prev_vel: Vector3, dt: float) -> Vector3:
	if not travel.is_finite():
		return Vector3.ZERO
	var fastest := maxf(vel.length(), prev_vel.length())
	if travel.length() <= fastest * dt * 1.5 + 0.12:
		return Vector3.ZERO
	var seen := vel * dt
	return travel - (seen if seen.is_finite() else Vector3.ZERO)


## How far the ground is below a body's feet, in metres: 0 standing on it, `reach` when there is
## nothing that close. The rigs use it to keep hands, cloth and props out of the floor while the
## body hovers just above it (is_on_floor() is false there, so the old guards let go).
static func floor_gap(body, feet_y := -0.9, reach := 1.5) -> float:
	if body == null or not is_instance_valid(body) or not (body is Node3D) or not body.is_inside_tree():
		return reach
	var world: World3D = body.get_world_3d()
	if world == null:
		return reach
	var from: Vector3 = body.global_position + Vector3(0.0, feet_y + 0.45, 0.0)
	var query := PhysicsRayQueryParameters3D.create(from, from + Vector3(0.0, -(reach + 0.45), 0.0), 1)
	if body is CollisionObject3D:
		query.exclude = [body.get_rid()]
	var hit := world.direct_space_state.intersect_ray(query)
	if hit.is_empty():
		return reach
	return maxf(0.0, from.y - 0.45 - float(hit.position.y))


static func _is_wash(m) -> bool:
	return m is ShaderMaterial and m.shader != null and m.shader.code.contains("uniform float ink")


static func _tune(c: Color, o: Dictionary) -> Color:
	var s := clampf(c.s * float(o.get("sat", 1.0)), 0.0, 1.0)
	var v := clampf(maxf(c.v * float(o.get("val", 1.0)), float(o.get("lift", 0.0))), 0.0, 1.0)
	return Color.from_hsv(c.h, s, v, c.a)


static func mat(src: Material, o := {}) -> Material:
	if not _is_wash(src):
		return src
	var key := "%d|%s" % [src.get_instance_id(), str(o)]
	var m: ShaderMaterial = _cache.get(key)
	if m != null:
		return m
	m = src.duplicate()
	var ink = m.get_shader_parameter("ink")
	if o.get("lines", true) and (ink == null or ink > 0.9):
		m.set_shader_parameter("ink", 0.6)
	var flat: bool = m.get_shader_parameter("shade") != null and m.get_shader_parameter("shade") <= 0.0
	if m.get_shader_parameter("shade") == null:
		m.set_shader_parameter("shade", float(o.get("shade", 1.3)))
	if not flat:   # unshaded parts (visors, eye slits) are deliberate flat darks: leave them
		for k in ["albedo", "albedo2"]:
			var c = m.get_shader_parameter(k)
			if c is Color:
				m.set_shader_parameter(k, _tune(c, o))
	if float(o.get("rim", 0.0)) > 0.0 and m.get_shader_parameter("rim") == null:
		m.set_shader_parameter("rim", float(o["rim"]))
		m.set_shader_parameter("rim_color", o.get("rim_color", Color.WHITE))
	_cache[key] = m
	return m


static func apply(root: Node, o := {}) -> void:
	var nodes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		nodes.append(root)
	for n in nodes:
		var mi: MeshInstance3D = n
		if mi.material_override != null:
			mi.material_override = mat(mi.material_override, o)
			continue
		if mi.mesh == null:
			continue
		for i in mi.mesh.get_surface_count():
			var src = mi.get_active_material(i)
			if _is_wash(src):
				mi.set_surface_override_material(i, mat(src, o))
