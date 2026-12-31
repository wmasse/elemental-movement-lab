shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix, shadows_disabled, fog_disabled;
// Wake ribbon thrown off a fast waterbender. UV.x = age 0..1 along the ribbon, UV.y = across,
// UV2.x = metres along it. Drawn like the tendril: cobalt body, pale edge, foam streak, ink line.
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.88, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

float vnoise(vec2 p) {
	vec2 i = floor(p);
	vec2 f = fract(p);
	f = f * f * (3.0 - 2.0 * f);
	return mix(mix(hash(i), hash(i + vec2(1.0, 0.0)), f.x), mix(hash(i + vec2(0.0, 1.0)), hash(i + vec2(1.0, 1.0)), f.x), f.y);
}

void fragment() {
	float age = UV.x;
	float c = abs(UV.y - 0.5) * 2.0;
	float n = vnoise(vec2(UV2.x * 1.7 - TIME * 3.0, UV2.y * 9.0 + sign(UV.y - 0.5) * 3.0));
	// a lick of water: swells out of the body, then thins and tears into beads at the tail
	float w = smoothstep(0.0, 0.16, age) * (1.0 - smoothstep(0.55, 1.0, age)) * (0.62 + 0.38 * n);
	float tear = vnoise(vec2(UV2.x * 2.6 - TIME * 1.5, UV2.y * 5.0));
	w *= smoothstep(age * 1.25 - 0.45, age * 1.25 - 0.3, tear);
	float aa = fwidth(c) * 1.2 + 0.001;
	if (c > w) {
		discard;
	}
	float k = c / max(w, 0.001);
	vec3 col = mix(c_mid, c_deep, smoothstep(0.35, 0.3, k) * 0.6);
	col = mix(col, c_light, smoothstep(0.62, 0.66, k));
	// foam streak carried along one side
	float fs = abs(UV.y - 0.5 - 0.12 * w) * 2.0 / max(w, 0.001);
	col = mix(col, c_foam, smoothstep(0.16, 0.12, fs) * step(0.35, fract(UV2.x * 0.9 - TIME * 2.0)));
	float inkw = clamp(0.035 / max(w, 0.02), 0.1, 0.45);
	col = mix(col, c_ink, smoothstep(1.0 - inkw - aa, 1.0 - inkw, k));
	ALBEDO = col;
	// carried with the player, but never a sheet of blue in front of the lens
	ALPHA = smoothstep(1.5, 4.0, length(VERTEX)) * 0.97;
}
