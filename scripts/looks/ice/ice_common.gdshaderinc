// Shared by the ice structure shaders (path, wall, sheet).
// The ice is OPAQUE on purpose: it gets the game's ink outlines, haze and shadows, never
// has sorting problems with 100+ pieces, and its "glass" depth is painted with parallax
// layers (colour washes and cracks that sit below the surface) instead of real alpha.

global uniform vec4 style_shadow_tint;

// r, g: two soft cloud noises   b: cell edges (0 on the crack lines)   a: fine speckle
uniform sampler2D noise_tex : filter_linear_mipmap, repeat_enable;
uniform float clock = 0.0;   // seconds, advanced by ice_fx.gd (shader TIME cannot be read from scripts)

// Palette (linear values of the sRGB picks): glacier cyan, arctic violet, mint frost.
const vec3 C_CYAN = vec3(0.150, 0.600, 0.870);
const vec3 C_DEEP = vec3(0.016, 0.150, 0.540);
const vec3 C_VIOLET = vec3(0.250, 0.180, 0.800);
const vec3 C_MINT = vec3(0.330, 0.900, 0.680);
const vec3 C_FROST = vec3(0.740, 0.950, 0.940);
const vec3 C_SNOW = vec3(0.930, 0.960, 1.000);
const vec3 C_SNOW_SH = vec3(0.520, 0.570, 0.930);   // snow shadow: blue-violet, never grey
const vec3 C_INK = vec3(0.012, 0.030, 0.160);

float band(float x, float e, float w) {
	return smoothstep(e - w, e + w, x);
}

// Glass body with painted depth. p: surface coordinates in metres. par: how far the view
// ray travels sideways per metre it sinks into the ice (parallax).
// Three depths: broad deep washes (far), mint pools and cracks (middle), cracks (near).
vec3 ice_glass(vec2 p, vec2 par, out float crack) {
	vec4 deep = texture(noise_tex, (p + par * 1.3) * 0.041);
	vec4 mid = texture(noise_tex, (p + par * 0.55) * 0.093 + vec2(0.37, 0.11));
	vec4 near = texture(noise_tex, (p + par * 0.12) * 0.21 + vec2(0.71, 0.53));
	vec3 col = mix(C_DEEP, C_CYAN, band(deep.r, 0.44, 0.03));
	col = mix(col, C_VIOLET, band(deep.g, 0.56, 0.03) * 0.8);
	col = mix(col, mix(C_CYAN, C_MINT, 0.75), band(mid.r, 0.60, 0.025) * 0.75);
	col = mix(col, C_VIOLET, band(mid.g, 0.66, 0.02) * 0.45);
	float c_mid = 1.0 - smoothstep(0.035, 0.075, mid.b);
	float c_near = 1.0 - smoothstep(0.03, 0.06, near.b);
	col = mix(col, mix(C_CYAN, C_FROST, 0.5), c_mid * 0.45);
	crack = c_near;
	return col;
}

// Same two-step light as the shared wash material, so ice sits in the same world.
vec3 ice_diffuse(vec3 n, vec3 l, float att, bool directional, vec3 lc, float shade) {
	float ndl = dot(n, l);
	float b0 = smoothstep(-0.035, 0.035, ndl);
	float b1 = smoothstep(0.41, 0.49, ndl);
	float s = b0 * 0.6 + b1 * 0.4;
	if (directional) {
		att = smoothstep(0.38, 0.62, att);
	}
	s *= att;
	vec3 amb = mix(vec3(1.0), style_shadow_tint.rgb, shade);
	return lc / PI * s * (vec3(1.0) - amb);
}
