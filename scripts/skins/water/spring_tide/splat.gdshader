shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// "Spring Tide": where a stream or an arm holds on: a round of night water with a gold dial on it,
// rays at the edge, rings drawn inward.
uniform float seed = 0.0;
uniform float grip = 1.0;
uniform vec3 c_deep : source_color = vec3(0.13, 0.18, 0.50);
uniform vec3 c_mid : source_color = vec3(0.36, 0.53, 0.92);
uniform vec3 c_light : source_color = vec3(0.76, 0.86, 1.0);
uniform vec3 c_foam : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 c_sky : source_color = vec3(0.96, 0.80, 0.44);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);

void fragment() {
	vec2 p = (UV - 0.5) * 2.0;
	float r = length(p);
	float th = atan(p.y, p.x) + seed + TIME * 0.5;
	float n16 = abs(fract(th / 6.28318 * 16.0) - 0.5) * 2.0;             // 0 at a ray
	float n8 = abs(fract(th / 6.28318 * 8.0) - 0.5) * 2.0;
	float ray = mix(0.96, 0.66, pow(n16, 0.55)) + 0.0 * n8;
	float aa = fwidth(r) * 1.2 + 0.0005;
	float body = smoothstep(0.66 + aa, 0.66, r);
	float m = smoothstep(ray + aa, ray - aa, r) * grip;
	vec3 col = c_light;
	col = mix(col, c_sky, smoothstep(0.34, 0.26, n16) * step(0.70, r));
	col = mix(col, mix(c_deep, c_mid, 0.35), body);
	float ring = abs(fract(r * 4.0 + TIME * 1.3) - 0.5);
	col = mix(col, c_mid, smoothstep(0.10, 0.06, ring) * body);
	col = mix(col, c_sky, smoothstep(0.022, 0.014, abs(r - 0.55)));
	col = mix(col, c_foam, smoothstep(0.030, 0.022, abs(r - 0.655)));
	col = mix(col, c_ink, smoothstep(0.030 + aa, 0.030, ray - r));
	ALBEDO = col;
	ALPHA = m * 0.97;
}
