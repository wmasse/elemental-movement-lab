// "Line & Wash" surface shader body. NOT a complete shader: style.gd prepends
// `shader_type spatial;`, the render_mode line and the #defines for each variant
// (W_ALPHA, W_VCOL, W_GRAD, W_GRAD_WORLD, W_TEX, W_LOCAL, W_FIG).
// W_FIG = hero figures (tools/hero_lib.py meshes): vertex colour R is baked ambient occlusion,
// which pools a darker wash in the folds and pulls them into the shadow band; vertex colour B is
// a painted wash (cloth folds, gradients: 1 = none); plus an optional hard highlight for glossy
// materials, a dark reflection band for metal, and a rim that follows the camera.

global uniform vec4 style_shadow_tint;   // colour (linear) that unlit areas are multiplied by
global uniform vec4 style_horizon;
global uniform vec4 style_zenith;
global uniform vec4 style_haze;          // x density, y start distance, z max amount, w unused

uniform vec4 albedo : source_color = vec4(1.0);
uniform vec4 albedo2 : source_color = vec4(1.0);     // W_GRAD: colour at the top of the gradient
uniform vec2 grad_range = vec2(0.0, 1.0);            // W_GRAD: y where it starts / ends
uniform float glow = 0.0;
uniform vec4 glow_color : source_color = vec4(1.0);
uniform float rim = 0.0;
uniform vec4 rim_color : source_color = vec4(1.0);
uniform float variation = 1.0;
uniform float band_mid = 0.5;      // brightness of the middle band (0..1 between shadow and lit)
uniform float band_edge = 0.45;    // N.L where the middle band turns into full light
uniform float band_soft = 0.035;   // softness of the band steps
uniform float shade = 1.0;         // 0 = no shading at all (flat), 1 = full
uniform float edge_dark = 0.1;     // watercolour "edge darkening" where a tone band ends
uniform float ink = 1.0;           // 0 = the outline pass skips this surface
#ifdef W_FIG
uniform float ao_depth = 0.6;      // how dark the baked occlusion pools
uniform float ao_band = 0.55;      // how far occlusion pushes a surface toward the shadow band
uniform float gloss = 0.0;         // strength of the hard highlight (0 = matte cloth)
uniform float gloss_size = 0.12;   // how wide the highlight is
uniform vec4 gloss_color : source_color = vec4(1.0);
uniform float paint_depth = 0.85;  // how dark the painted wash (vertex colour B) goes
uniform float metal = 0.0;         // polished metal: a dark band turning away from the eye, a bright edge
uniform float cam_rim = 0.0;       // rim on the upper edges as seen from the camera
uniform vec4 cam_rim_color : source_color = vec4(1.0);
// material character (pass 3): what a surface is MADE of, beyond its colour
uniform float edge_light = 0.0;    // worn / catching edges: convex edges baked in vertex alpha get a lighter line
uniform vec4 edge_color : source_color = vec4(1.0);
uniform float ice = 0.0;           // ice / glass: deep saturated middle, pale frosted rim toward the silhouette
uniform float grain = 0.0;         // stone: coarse speckle and chipped flecks
uniform float terminator = 0.0;    // skin: a warm band where light turns to shadow
uniform float sheen = 0.0;         // leather / lacquer: a broad soft band of light across the form
varying float v_ao;
varying float v_edge;
#endif
#ifdef W_TEX
uniform sampler2D tex : source_color, filter_linear_mipmap, repeat_enable;
#endif

varying vec3 v_np;      // position used for the wash variation noise
varying float v_gy;     // height used for the gradient

float w_hash(vec3 p) {
	p = fract(p * 0.3183099 + vec3(0.71, 0.113, 0.419));
	p *= 17.0;
	return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
}

float w_noise(vec3 x) {
	vec3 i = floor(x);
	vec3 f = fract(x);
	f = f * f * (3.0 - 2.0 * f);
	return mix(
		mix(mix(w_hash(i), w_hash(i + vec3(1, 0, 0)), f.x),
			mix(w_hash(i + vec3(0, 1, 0)), w_hash(i + vec3(1, 1, 0)), f.x), f.y),
		mix(mix(w_hash(i + vec3(0, 0, 1)), w_hash(i + vec3(1, 0, 1)), f.x),
			mix(w_hash(i + vec3(0, 1, 1)), w_hash(i + vec3(1, 1, 1)), f.x), f.y), f.z);
}

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
#ifdef W_LOCAL
	v_np = VERTEX * vec3(length(MODEL_MATRIX[0].xyz), length(MODEL_MATRIX[1].xyz), length(MODEL_MATRIX[2].xyz));
#else
	v_np = wp;
#endif
#ifdef W_GRAD_WORLD
	v_gy = wp.y;
#else
	v_gy = VERTEX.y;
#endif
}

void fragment() {
	vec4 base = albedo;
#ifdef W_GRAD
	float g = smoothstep(grad_range.x, grad_range.y, v_gy);
	base = mix(albedo, albedo2, g);
#endif
#ifdef W_VCOL
	base *= COLOR;
#endif
#ifdef W_TEX
	base *= texture(tex, UV);
#endif
	vec3 col = base.rgb;
#ifdef W_FIG
	v_ao = COLOR.r;
	col *= mix(vec3(1.0), style_shadow_tint.rgb * vec3(0.78, 0.74, 0.86), (1.0 - v_ao) * ao_depth);
	// painted wash: a second, darker and slightly richer layer of the same pigment
	float w_paint = (1.0 - COLOR.b) * paint_depth;
	col *= mix(vec3(1.0), style_shadow_tint.rgb * vec3(0.92, 0.84, 0.9), w_paint);
	float w_fr = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	if (metal > 0.0) {
		float band = smoothstep(0.30, 0.36, w_fr) * (1.0 - smoothstep(0.60, 0.66, w_fr));
		col *= 1.0 - 0.34 * metal * band;
	}
	// vertex alpha: 1 = flat, lower = a convex edge (older models have 1 everywhere)
	v_edge = clamp((1.0 - COLOR.a) * 1.6, 0.0, 1.0);
	if (ice > 0.0) {
		float fr_i = smoothstep(0.38, 0.82, w_fr);
		col = mix(col * mix(vec3(1.0), vec3(0.62, 0.78, 0.96), ice), mix(col, vec3(1.0), 0.62), ice * fr_i);
	}
	if (grain > 0.0) {
		float g1 = w_noise(v_np * 34.0);
		float g2 = w_noise(v_np * 9.0 + vec3(5.0, 17.0, 3.0));
		col *= 1.0 - grain * (0.16 * step(0.7, g1) + 0.10 * smoothstep(0.45, 0.5, g2));
		col += col * grain * 0.12 * step(0.86, w_noise(v_np * 21.0 + vec3(9.0)));
	}
#endif

	// Wash variation ("pigment turbulence"): broad pooled patches plus a finer mottle.
	float n1 = w_noise(v_np * vec3(0.23, 0.55, 0.23));
	float n2 = w_noise(v_np * 1.9 + vec3(31.0, 7.0, 13.0));
	float v = ((n1 - 0.5) * 0.13 + (n2 - 0.5) * 0.045) * variation;
	col *= 1.0 + v;
	col = mix(col, col * vec3(1.05, 1.0, 0.93), clamp((n1 - 0.35) * variation, 0.0, 1.0) * 0.6);

	ALBEDO = col;
	ROUGHNESS = ink;
	METALLIC = 0.0;
	SPECULAR = 0.0;

	// Unlit base tone (cool shadow); the light() pass adds the rest.
	vec3 amb = mix(vec3(1.0), style_shadow_tint.rgb, shade);
	vec3 em = col * amb + glow_color.rgb * glow;
#ifdef W_FIG
	float c_fr = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	float c_up = smoothstep(-0.15, 0.55, NORMAL.y + NORMAL.x * 0.25);
	em += cam_rim_color.rgb * (cam_rim * smoothstep(0.62, 0.76, c_fr) * c_up * v_ao);
	em += col * (metal * 0.55 * smoothstep(0.74, 0.8, c_fr) * c_up);
	// the edge line is there in shade too, fainter (a drawn highlight, not a reflection)
	em += edge_color.rgb * col * (edge_light * 0.35 * v_edge);
#endif
	EMISSION = em;

#ifdef W_ALPHA
	ALPHA = base.a;
	// Transparent washes are not covered by the screen-space haze pass, so haze here.
	float dist = length(VERTEX);
	float hz = min((1.0 - exp(-max(dist - style_haze.y, 0.0) * style_haze.x)), style_haze.z);
	FOG = vec4(style_horizon.rgb, hz);
#endif
}

void light() {
	float ndl = dot(NORMAL, LIGHT);
#ifdef W_FIG
	ndl -= (1.0 - v_ao) * ao_band;
#endif
	float b0 = smoothstep(-band_soft, band_soft, ndl);
	float b1 = smoothstep(band_edge - band_soft, band_edge + band_soft, ndl);
	float s = b0 * band_mid + b1 * (1.0 - band_mid);
	float att = ATTENUATION;
	if (LIGHT_IS_DIRECTIONAL) {
		att = smoothstep(0.38, 0.62, att);   // crisp, drawn shadow edge
		// Pigment pools where a wash stops: a faint darker fringe on the band edges.
		float fringe = max(4.0 * b0 * (1.0 - b0), 4.0 * att * (1.0 - att) * b0);
		s = max(s * att - edge_dark * fringe, 0.0);
	} else {
		s *= att;
	}
	vec3 amb = mix(vec3(1.0), style_shadow_tint.rgb, shade);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * s * (vec3(1.0) - amb);
	// Rim: a lighter lick of the wash on grazing edges, only where the light reaches.
	float fres = 1.0 - clamp(dot(NORMAL, VIEW), 0.0, 1.0);
	DIFFUSE_LIGHT += LIGHT_COLOR / PI * rim_color.rgb * (rim * smoothstep(0.6, 0.72, fres) * b0 * att);
#ifdef W_FIG
	if (gloss > 0.0) {
		float nh = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
		float hl = smoothstep(1.0 - gloss_size, 1.0 - gloss_size * 0.82, nh);
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * gloss_color.rgb * (gloss * hl * b0 * att);
	}
	if (edge_light > 0.0) {
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * edge_color.rgb * (edge_light * v_edge * (0.35 + 0.65 * b0 * att));
	}
	if (terminator > 0.0) {
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * vec3(1.0, 0.34, 0.2) * (terminator * 4.0 * b0 * (1.0 - b0) * att);
	}
	if (sheen > 0.0) {
		float nh2 = max(dot(NORMAL, normalize(LIGHT + VIEW)), 0.0);
		DIFFUSE_LIGHT += LIGHT_COLOR / PI * gloss_color.rgb * (sheen * smoothstep(0.55, 0.62, nh2) * (1.0 - smoothstep(0.93, 0.97, nh2) * 0.5) * b0 * att);
	}
#endif
}
