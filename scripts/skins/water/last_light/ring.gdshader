shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// "Last Light": a breaker running outward: dark water, a scalloped lip of foam, and the lamp's light
// lying on the water behind it.
uniform float t = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.045, 0.21, 0.27);
uniform vec3 c_mid : source_color = vec3(0.10, 0.50, 0.54);
uniform vec3 c_light : source_color = vec3(0.42, 0.83, 0.76);
uniform vec3 c_foam : source_color = vec3(0.97, 0.97, 0.88);
uniform vec3 c_sky : source_color = vec3(1.0, 0.90, 0.52);
uniform vec3 c_ink : source_color = vec3(0.025, 0.085, 0.12);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float th = atan(p.y, p.x);
	float e = 1.0 - (1.0 - t) * (1.0 - t);
	float scal = abs(sin(th * 7.0 + seed));                            // scallops, not sine lobes: a wave's lip
	float ro = e * 0.86 * (1.0 - 0.10 * (1.0 - scal)) + 0.05;
	float w = mix(0.34, 0.09, t);
	float ri = ro - w * (0.75 + 0.25 * sin(th * 5.0 + seed * 3.0));
	float aa = fwidth(r) * 1.2 + 0.0005;
	float m = smoothstep(ri - aa, ri + aa, r) * smoothstep(ro + aa, ro - aa, r);
	float gap = smoothstep(0.55, 1.0, t);
	m *= smoothstep(gap * 1.1 - 0.1, gap * 1.1 - 0.04, 0.5 + 0.5 * sin(th * 9.0 + seed * 5.0));
	float k = (ro - r) / max(w, 0.001);                                 // 0 at the lip
	vec3 col = mix(c_mid, c_deep, smoothstep(0.52, 0.58, k));
	col = mix(col, c_light, smoothstep(0.36, 0.32, k));
	col = mix(col, c_foam, smoothstep(0.24, 0.21, k + 0.06 * sin(th * 21.0 + seed)));
	col = mix(col, c_ink, smoothstep(0.07 + aa, 0.07, k));
	float a = m * 0.96 * (1.0 - smoothstep(0.8, 1.0, t));
	// the lamp ring: a broken thin line of light inside
	float lr = e * 0.52;
	float lm = smoothstep(0.022 + aa, 0.022, abs(r - lr)) * step(0.28, fract(th * 1.9 + seed + t)) * (1.0 - smoothstep(0.5, 0.95, t)) * smoothstep(0.05, 0.2, t);
	col = mix(col, c_sky, lm);
	ALBEDO = col;
	ALPHA = max(a, lm);
}
