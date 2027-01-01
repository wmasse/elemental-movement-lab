shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// "Spring Tide": a splash runs out as a ring that is a crescent: heavy on one side, a hair on the other,
// turning as it opens, with a fine gold orbit outside it and one small moon running on that.
uniform float t = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.13, 0.18, 0.50);
uniform vec3 c_mid : source_color = vec3(0.36, 0.53, 0.92);
uniform vec3 c_light : source_color = vec3(0.76, 0.86, 1.0);
uniform vec3 c_foam : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 c_sky : source_color = vec3(0.96, 0.80, 0.44);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float e = 1.0 - (1.0 - t) * (1.0 - t);
	float turn = seed + t * 2.2;
	vec2 d = vec2(cos(turn), sin(turn));
	float ro = e * 0.80 + 0.04;
	float w = mix(0.34, 0.16, t) * ro * (1.0 - 0.55 * smoothstep(0.55, 1.0, t));
	// inner circle pushed to one side: what is left is a crescent
	float ri = ro - w * 0.60;
	float q = length(p + d * w * 0.52) - ri;
	float aa = fwidth(r) * 1.2 + 0.0005;
	float m = smoothstep(ro + aa, ro - aa, r) * smoothstep(-aa, aa, q);
	float edge = min(ro - r, q);
	vec3 col = mix(c_mid, c_light, smoothstep(0.015, 0.025, q - 0.25 * w));
	col = mix(col, c_deep, smoothstep(0.35 * w, 0.30 * w, q) * 0.6);
	col = mix(col, c_foam, smoothstep(0.34 * w, 0.28 * w, ro - r));
	col = mix(col, c_ink, smoothstep(0.016 + aa, 0.016, ro - r));
	float a = m * 0.97 * (1.0 - smoothstep(0.78, 1.0, t));
	// the orbit
	float oro = ro + 0.085;
	float orb = smoothstep(0.014 + aa, 0.012, abs(r - oro)) * (1.0 - smoothstep(0.5, 0.95, t));
	vec2 mc = -d * oro;
	float md = length(p - mc);
	float mn = smoothstep(0.050 + aa, 0.050, md) * (1.0 - smoothstep(0.7, 1.0, t));
	col = mix(col, c_sky, orb * (1.0 - a));
	col = mix(col, mix(c_sky, c_foam, smoothstep(0.036 + aa, 0.036, md)), mn);
	ALBEDO = col;
	ALPHA = max(a, max(orb, mn));
}
