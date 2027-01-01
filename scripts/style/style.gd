extends RefCounted
## The game's shared look ("Line & Wash"). Everything solid should get its material here
## so the whole game changes style in one place.
##
##     const Style = preload("res://scripts/style/style.gd")
##
## MATERIALS (all return a ShaderMaterial; identical requests return the SAME cached
## material, so do not call set_shader_parameter on a result)
##
##   Style.wash(color, alpha := 1.0, glow := 0.0) -> Material
##       Flat wash with 3 soft-stepped light bands, cool shadows, subtle pigment variation.
##       alpha < 1 makes it transparent (transparent washes get no ink outline).
##       glow adds emission of the same colour (glow 1.0 = fully self-lit).
##
##   Style.wash_ex(color, opts := {}) -> ShaderMaterial        every key optional:
##       "alpha": float (1.0)            "glow": float (0.0)      "glow_color": Color (= color)
##       "color2": Color                 second colour for a gradient by height, with
##       "grad": Vector2(y0, y1)           the y range it blends over (color at y0, color2 at y1),
##       "grad_world": bool (false)        measured in mesh-local y, or world y when true
##       "vertex_color": bool (false)    multiply by the mesh's vertex colours
##       "texture": Texture2D            multiply by an albedo texture (UV)
##       "rim": float (0.0)              strength of a light rim on grazing edges, on the
##       "rim_color": Color (white)        sunlit side only (0.5 is a good start)
##       "bands": int (3)                2 = lit/shadow only, 3 = lit/mid/shadow
##       "soft": float (0.035)           softness of the band steps (0.3+ = smooth shading)
##       "shade": float (1.0)            0 = completely flat colour, no shading
##       "variation": float (1.0)        strength of the wash mottling (0 = dead flat)
##       "local": bool (false)           mottling follows the mesh instead of the world: use
##                                       this for anything that MOVES (characters, props),
##                                       otherwise the pattern swims across it
##       "double_sided": bool (false)    no backface culling (cloth, capes, leaves)
##       "ink": bool (true)              false = the outline pass ignores this surface
##       "figure": bool (false)          CHARACTERS: outline this surface with "figure lines":
##                                       width fixed in the world (~1.1 cm, never wider than a
##                                       normal line), fully opaque, inner creases fading as
##                                       the figure gets small on screen. Normal lines keep
##                                       their pixel width, which at gameplay distance covers
##                                       a small hero in wide half-transparent bands and made
##                                       the heroes look see-through. The map is unaffected.
##                                       (Implemented as ink = 0.6 in the roughness channel;
##                                       scripts/characters/figure.gd applies it to a rig.)
##       "fig": bool (false)             HERO MESHES (tools/hero_lib.py): use the ambient occlusion
##                                       baked in vertex colour R, and allow
##       "ao": float (0.6)                 how dark the occlusion pools,
##       "gloss": float (0.0)              a hard highlight for metal / lacquer / leather,
##       "gloss_size": float (0.12)        its width, "gloss_color": Color (white),
##       "metal": float (0.0)              polished metal: dark reflection band + bright edge,
##       "paint_depth": float (0.85)       how dark the painted wash in vertex colour B goes,
##       "edge_light": float (0.0)         a lighter line on convex edges (baked in vertex alpha): worn
##                                         metal, chipped stone, cut ice; "edge_color": Color (white),
##       "ice": float (0.0)                ice / glass: deep middle, pale rim toward the silhouette,
##       "grain": float (0.0)              stone speckle,   "terminator": float (0.0)  skin: warm band
##                                         where light turns, "sheen": float (0.0) leather: broad soft light,
##       "cam_rim": float (0.0)            a rim on the upper edges as the camera sees them,
##       "cam_rim_color": Color (white)
##       "priority": int (0)             render_priority (transparent sorting)
##
##   Style.restyle(root)     imported / StandardMaterial3D surfaces under root -> washes
##                           (keeps colour, alpha, albedo texture, emission, culling).
##
## SCENE LOOK (global, can be called at any time, before or after setup)
##   Style.set_sky_colors(horizon, zenith)   colours far geometry fades into (match the sky)
##   Style.set_haze(density := 0.003, start := 35.0, max_amount := 0.9)
##       amount = min(1 - exp(-(distance - start) * density), max_amount). density 0 = off.
##   Style.set_shadow_tint(color)            what unlit wash areas are multiplied by
##                                           (default cool blue-violet Color(0.63, 0.67, 0.86))
##   Style.set_ink(color, strength := 0.9, width := 1.5)   outline colour, opacity and
##                                           thickness in pixels at 720p (scales with resolution)
##   Style.setup(main)       called once by main: installs the ink + haze pass. It works with
##                           whichever camera is current. Outlines appear on every OPAQUE
##                           surface automatically (any material, any runtime mesh);
##                           transparent materials are never outlined and draw on top
##                           (so for outlined "glass"/ice keep the wash opaque and suggest
##                           translucency with a pale gradient + rim instead of alpha).
##                           A StandardMaterial3D with roughness below ~0.1 is also skipped.
##
## Notes for effect shaders: the ink pass uses render_priority -128, so any transparent
## material with a higher priority (the default 0 is fine) draws over the lines and haze.

const WASH_BODY := "res://scripts/style/wash.gdshaderinc"
const INK_SHADER := "res://scripts/style/ink_post.gdshader"
const PASS_NAME := "StyleInkPass"

static var _shaders := {}
static var _mats := {}
static var _body := ""
static var _globals_ready := false
static var _sky_set := false
static var _g := {
	"style_horizon": Color(0.75, 0.82, 0.9),
	"style_zenith": Color(0.25, 0.45, 0.8),
	"style_shadow_tint": Color(0.63, 0.67, 0.86),
	"style_haze": Vector4(0.003, 35.0, 0.9, 2.0),            # density, start, max, hand wobble of the lines (pixels)
	"style_ink": Color(0.13, 0.11, 0.24, 1.0),
	"style_ink_p": Vector4(1.7, 45.0, 130.0, 0.0),           # width, inner creases fade from .. to (m), debug
}


# ------------------------------------------------------------------ materials

## Flat-wash material for a solid surface.
static func wash(color: Color, alpha := 1.0, glow := 0.0) -> Material:
	return wash_ex(color, {"alpha": alpha, "glow": glow})


static func wash_ex(color: Color, opts := {}) -> ShaderMaterial:
	var key := _key(color, opts)
	var m: ShaderMaterial = _mats.get(key)
	if m == null:
		m = _make(color, opts)
		_mats[key] = m
	return m


## Replace every imported material under `root` with a wash of the same colour.
static func restyle(root: Node) -> void:
	var nodes := root.find_children("*", "MeshInstance3D", true, false)
	if root is MeshInstance3D:
		nodes.append(root)
	for n in nodes:
		var mi: MeshInstance3D = n
		if mi.mesh == null:
			continue
		if mi.material_override is BaseMaterial3D:
			mi.material_override = _from_base(mi.material_override)
			continue
		if mi.material_override != null:
			continue
		for i in mi.mesh.get_surface_count():
			var src = mi.get_active_material(i)
			if src is BaseMaterial3D:
				mi.set_surface_override_material(i, _from_base(src))


static func _from_base(src: BaseMaterial3D) -> ShaderMaterial:
	var c := src.albedo_color
	var o := {}
	if src.transparency != BaseMaterial3D.TRANSPARENCY_DISABLED and c.a < 0.999:
		o["alpha"] = c.a
	if src.albedo_texture != null and not src.uv1_triplanar:
		o["texture"] = src.albedo_texture
	if src.vertex_color_use_as_albedo:
		o["vertex_color"] = true
	if src.cull_mode == BaseMaterial3D.CULL_DISABLED:
		o["double_sided"] = true
	if src.emission_enabled:
		o["glow"] = src.emission_energy_multiplier
		o["glow_color"] = src.emission
	if src.shading_mode == BaseMaterial3D.SHADING_MODE_UNSHADED:
		o["shade"] = 0.0
	return wash_ex(Color(c.r, c.g, c.b), o)


static func _q(c: Color) -> String:
	return "%02x%02x%02x%02x" % [clampi(roundi(c.r * 255.0), 0, 255), clampi(roundi(c.g * 255.0), 0, 255),
		clampi(roundi(c.b * 255.0), 0, 255), clampi(roundi(c.a * 255.0), 0, 255)]


static func _key(color: Color, opts: Dictionary) -> String:
	var s := _q(color)
	if opts.is_empty():
		return s
	var ks := opts.keys()
	ks.sort()
	for k in ks:
		var v = opts[k]
		if v is Color:
			s += "|%s=%s" % [k, _q(v)]
		elif v is float:
			s += "|%s=%.3f" % [k, v]
		elif v is Object:
			s += "|%s=%d" % [k, v.get_instance_id()]
		else:
			s += "|%s=%s" % [k, str(v)]
	return s


static func _make(color: Color, opts: Dictionary) -> ShaderMaterial:
	var alpha: float = opts.get("alpha", 1.0)
	var defs := PackedStringArray()
	var modes := "ambient_light_disabled, specular_disabled"
	if alpha < 0.999:
		defs.append("W_ALPHA")
	if opts.get("vertex_color", false):
		defs.append("W_VCOL")
	if opts.has("color2"):
		defs.append("W_GRAD")
		if opts.get("grad_world", false):
			defs.append("W_GRAD_WORLD")
	if opts.get("texture") != null:
		defs.append("W_TEX")
	if opts.get("local", false):
		defs.append("W_LOCAL")
	if opts.get("fig", false):
		defs.append("W_FIG")
	if opts.get("double_sided", false):
		modes += ", cull_disabled"

	var m := ShaderMaterial.new()
	m.shader = _shader(modes, defs)
	m.set_shader_parameter("albedo", Color(color.r, color.g, color.b, alpha))
	if opts.has("color2"):
		var c2: Color = opts["color2"]
		m.set_shader_parameter("albedo2", Color(c2.r, c2.g, c2.b, alpha))
		m.set_shader_parameter("grad_range", opts.get("grad", Vector2(0.0, 1.0)))
	var glow: float = opts.get("glow", 0.0)
	if glow > 0.0:
		m.set_shader_parameter("glow", glow)
		m.set_shader_parameter("glow_color", opts.get("glow_color", Color(color.r, color.g, color.b)))
	if opts.get("rim", 0.0) > 0.0:
		m.set_shader_parameter("rim", float(opts["rim"]))
		m.set_shader_parameter("rim_color", opts.get("rim_color", Color.WHITE))
	if opts.get("texture") != null:
		m.set_shader_parameter("tex", opts["texture"])
	if int(opts.get("bands", 3)) <= 2:
		m.set_shader_parameter("band_mid", 1.0)
	if opts.has("soft"):
		m.set_shader_parameter("band_soft", float(opts["soft"]))
	if opts.has("shade"):
		m.set_shader_parameter("shade", float(opts["shade"]))
	if opts.has("variation"):
		m.set_shader_parameter("variation", float(opts["variation"]))
	if not opts.get("ink", true):
		m.set_shader_parameter("ink", 0.0)
	elif opts.get("figure", false):
		m.set_shader_parameter("ink", 0.6)
	if opts.get("fig", false):
		for k in ["gloss", "gloss_size", "gloss_color", "cam_rim", "cam_rim_color", "metal", "paint_depth",
				"edge_light", "edge_color", "ice", "grain", "terminator", "sheen", "ao_band"]:
			if opts.has(k):
				m.set_shader_parameter(k, opts[k])
		if opts.has("ao"):
			m.set_shader_parameter("ao_depth", float(opts["ao"]))
	if opts.has("priority"):
		m.render_priority = int(opts["priority"])
	return m


static func _shader(modes: String, defs: PackedStringArray) -> Shader:
	var key := modes + "#" + ",".join(defs)
	var sh: Shader = _shaders.get(key)
	if sh != null:
		return sh
	_ensure_globals()
	if _body == "":
		_body = FileAccess.get_file_as_string(WASH_BODY)
	var code := "shader_type spatial;\nrender_mode " + modes + ";\n"
	for d in defs:
		code += "#define " + d + "\n"
	sh = Shader.new()
	sh.code = code + _body
	_shaders[key] = sh
	return sh


# ------------------------------------------------------------------ scene look

static func _gv(v) -> Vector4:
	# Colours are converted to linear here: runtime-added colour globals are not converted
	# by the engine, so the shaders declare plain vec4 globals.
	if v is Color:
		var l: Color = v.srgb_to_linear()
		return Vector4(l.r, l.g, l.b, v.a)
	return v


static func _ensure_globals() -> void:
	if _globals_ready:
		return
	_globals_ready = true
	for k in _g:
		RenderingServer.global_shader_parameter_add(k, RenderingServer.GLOBAL_VAR_TYPE_VEC4, _gv(_g[k]))


static func _set_g(k: String, v) -> void:
	_g[k] = v
	if _globals_ready:
		RenderingServer.global_shader_parameter_set(k, _gv(v))


## Colours that far geometry fades into. Call with the sky's horizon and top colours.
static func set_sky_colors(horizon: Color, zenith: Color) -> void:
	_sky_set = true
	_set_g("style_horizon", Color(horizon.r, horizon.g, horizon.b))
	_set_g("style_zenith", Color(zenith.r, zenith.g, zenith.b))


static func set_haze(density := 0.003, start := 35.0, max_amount := 0.9) -> void:
	var h: Vector4 = _g["style_haze"]
	_set_g("style_haze", Vector4(density, start, max_amount, h.w))


static func set_shadow_tint(color: Color) -> void:
	_set_g("style_shadow_tint", Color(color.r, color.g, color.b))


static func set_ink(color: Color, strength := 0.9, width := 1.5) -> void:
	_set_g("style_ink", Color(color.r, color.g, color.b, strength))
	var p: Vector4 = _g["style_ink_p"]
	_set_g("style_ink_p", Vector4(width, p.y, p.z, p.w))


## Dev: show only the line mask (black lines on white).
static func set_debug_lines(on: bool) -> void:
	var p: Vector4 = _g["style_ink_p"]
	_set_g("style_ink_p", Vector4(p.x, p.y, p.z, 1.0 if on else 0.0))


## Called once by main after the world and player exist: add outlines / post effects.
static func setup(main: Node) -> void:
	_ensure_globals()
	if main == null or main.has_node(PASS_NAME):
		return

	# If nobody told us the sky colours, read them from a procedural sky when there is one.
	if not _sky_set:
		for n in main.find_children("*", "WorldEnvironment", true, false):
			var env: Environment = n.environment
			if env and env.sky and env.sky.sky_material is ProceduralSkyMaterial:
				var sm: ProceduralSkyMaterial = env.sky.sky_material
				set_sky_colors(sm.sky_horizon_color, sm.sky_top_color)
				_sky_set = false   # still open to an explicit call
			break

	# The old grey test level has plain engine materials: wash them so it shows the style.
	if main.get("world") == null:
		for c in main.get_children():
			if c is StaticBody3D and c.get_script() == null:
				restyle(c)

	var quad := QuadMesh.new()
	quad.size = Vector2(2, 2)
	var mat := ShaderMaterial.new()
	mat.shader = load(INK_SHADER)
	mat.render_priority = -128
	var mi := MeshInstance3D.new()
	mi.name = PASS_NAME
	mi.mesh = quad
	mi.material_override = mat
	mi.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	mi.custom_aabb = AABB(Vector3(-1e6, -1e6, -1e6), Vector3(2e6, 2e6, 2e6))
	mi.extra_cull_margin = 16384.0
	mi.gi_mode = GeometryInstance3D.GI_MODE_DISABLED
	mi.physics_interpolation_mode = Node.PHYSICS_INTERPOLATION_MODE_OFF
	main.add_child(mi)
