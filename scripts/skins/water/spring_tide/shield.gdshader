shader_type spatial;
// "Spring Tide": the guard is the moon's disc held between the arms: clear in the middle, a pearl rim,
// and the eight phases standing in a ring. Same uniforms as looks/ult_water/shield.gdshader.
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;

uniform float k = 1.0;
uniform float t = 0.0;
uniform vec3 c_deep : source_color = vec3(0.13, 0.18, 0.50);
uniform vec3 c_mid : source_color = vec3(0.36, 0.53, 0.92);
uniform vec3 c_light : source_color = vec3(0.76, 0.86, 1.0);
uniform vec3 c_foam : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 c_sky : source_color = vec3(0.96, 0.80, 0.44);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);

void fragment() {
	vec2 q = (UV - 0.5) * 2.0;
	float r = length(q);
	float ang = atan(q.y, q.x) + t * 0.25;
	float edge = 0.88 * k;
	float aa = fwidth(r) + 0.002;
	float inside = smoothstep(edge + aa, edge - aa, r);
	float rim = smoothstep(0.050 + aa, 0.050, abs(r - (edge - 0.045)));
	float gold = smoothstep(0.010 + aa, 0.010, abs(r - (edge - 0.20)));
	float ink = smoothstep(0.014 + aa, 0.014, abs(r - edge));
	// faint seas
	float sea = smoothstep(0.02, -0.02, length(q - vec2(0.20, 0.18) * k) - 0.20 * k);
	sea = max(sea, smoothstep(0.02, -0.02, length(q + vec2(0.24, 0.10) * k) - 0.15 * k));
	// the phases
	float seg = ang / 6.28318 * 8.0;
	float id = mod(floor(seg + 0.5), 8.0);
	float ta = (seg - floor(seg + 0.5)) * 6.28318 / 8.0;
	vec2 c = vec2(sin(ta) * r, cos(ta) * r - (edge - 0.20)) / 0.070;
	float cr = length(c);
	float ph = 1.0 - abs(id - 4.0) / 4.0;
	float lim = cos(3.14159 * ph) * sqrt(max(1.0 - c.y * c.y, 0.0));
	float lit = (id < 4.5 ? step(lim, c.x) : step(lim, -c.x)) * step(0.01, ph);
	float caa = fwidth(cr) + 0.01;
	float md = smoothstep(1.0 + caa, 1.0, cr);
	float mr = smoothstep(1.25 + caa, 1.25, cr);
	vec3 col = mix(c_light, c_mid, sea * 0.6);
	col = mix(col, c_foam, rim);
	col = mix(col, c_sky, max(gold, mr));
	col = mix(col, mix(c_deep, c_foam, lit), md);
	col = mix(col, c_ink, ink);
	float a = inside * (0.10 + 0.10 * r * r + 0.10 * sea);
	a = max(a, rim * 0.85 * inside);
	a = max(a, gold * 0.8);
	a = max(a, mr * 0.95);
	a = max(a, ink * 0.9);
	ALBEDO = col;
	ALPHA = a * smoothstep(0.0, 0.3, k);
}
