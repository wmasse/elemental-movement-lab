shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// Expanding drawn splash ring on a flat quad.
uniform float t = 0.0;
uniform float seed = 0.0;
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.88, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float th = atan(p.y, p.x);
	float e = 1.0 - (1.0 - t) * (1.0 - t);
	float lobes = 0.07 * sin(th * 7.0 + seed) + 0.04 * sin(th * 13.0 - seed * 2.0);
	float ro = e * 0.84 * (1.0 + lobes) + 0.04;
	float w = mix(0.30, 0.05, t) * (0.7 + 0.3 * sin(th * 5.0 + seed * 3.0));
	float ri = ro - w;
	float aa = fwidth(r) * 1.2 + 0.0005;
	float m = smoothstep(ri - aa, ri + aa, r) * smoothstep(ro + aa, ro - aa, r);
	float gap = smoothstep(0.45, 1.0, t);
	float seg = 0.5 + 0.5 * sin(th * 9.0 + seed * 5.0);
	m *= smoothstep(gap * 1.1 - 0.1, gap * 1.1 - 0.04, seg);
	float ink_w = min(0.03, w * 0.3);
	vec3 col = c_light;
	col = mix(col, c_mid, smoothstep(ri + w * 0.45, ri + w * 0.35, r));
	col = mix(col, c_foam, smoothstep(ro - ink_w * 2.6, ro - ink_w * 2.2, r));
	col = mix(col, c_ink, smoothstep(ro - ink_w - aa, ro - ink_w, r));
	ALBEDO = col;
	ALPHA = m * 0.95 * (1.0 - smoothstep(0.8, 1.0, t));
}
