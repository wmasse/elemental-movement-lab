// "Line & Wash" surface shader body. NOT a complete shader: style.gd prepends
// `shader_type spatial;`, the render_mode line and the #defines for each variant
// (W_ALPHA, W_VCOL, W_GRAD, W_GRAD_WORLD, W_TEX, W_LOCAL).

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
}
