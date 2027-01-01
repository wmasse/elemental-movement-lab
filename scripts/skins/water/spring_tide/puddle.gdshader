shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// "Spring Tide": a still pool at night that holds the full moon. The moon keeps its place on the water
// as he walks round it, with its road of light running toward whoever is looking; the eight phases
// stand round the rim like the hours on a dial. Same uniforms as looks/water/puddle.gdshader.
#include "res://scripts/skins/water/spring_tide/moon.gdshaderinc"
uniform float grow = 1.0;
uniform float dry = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.13, 0.18, 0.50);
uniform vec3 c_mid : source_color = vec3(0.36, 0.53, 0.92);
uniform vec3 c_light : source_color = vec3(0.76, 0.86, 1.0);
uniform vec3 c_sky : source_color = vec3(0.96, 0.80, 0.44);
uniform vec3 c_foam : source_color = vec3(1.0, 0.98, 0.94);
uniform vec3 c_ink : source_color = vec3(0.045, 0.05, 0.18);
varying flat vec2 v_to;

void vertex() {
	vec3 d = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	v_to = length(d.xz) > 0.01 ? normalize(d.xz) : vec2(0.0, 1.0);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void fragment() {
	vec2 p0 = (UV - 0.5) * 2.4;          // 1.0 = collision radius
	vec2 p = p0 + 0.03 * vec2(sin(p0.y * 5.0 + seed), sin(p0.x * 4.3 + seed * 1.7));
	float r = length(p);
	float th = atan(p.y, p.x);
	float R = 0.93 + 0.040 * sin(th * 3.0 + seed) + 0.022 * sin(th * 5.0 + seed * 2.3);
	R *= grow * (1.0 - 0.8 * dry);
	float aa = fwidth(r) * 1.3 + 0.0005;
	float m = smoothstep(R + aa, R - aa, r);
	float edge = R - r;

	float al = dot(p0, v_to);                          // + toward the eye
	float ac = dot(p0, vec2(-v_to.y, v_to.x));
	vec3 night = mix(c_deep, c_ink, 0.25);
	vec3 col = night;
	// slow swell, and the stars in it
	float swell = sin(al * 15.0 + 1.4 * sin(ac * 2.6 + TIME * 0.6) + TIME * 1.1);
	col = mix(col, mix(c_deep, c_mid, 0.16), smoothstep(0.55, 0.65, swell));
	vec2 sq = p0 * 6.5;
	vec2 cell = floor(sq);
	vec2 sf = fract(sq) - 0.5 - 0.5 * (vec2(hash(cell + seed), hash(cell + 4.1)) - 0.5);
	float tw = 0.6 + 0.4 * sin(TIME * 2.0 + hash(cell) * 20.0);
	float star = smoothstep(0.10 * tw + 0.02, 0.10 * tw - 0.01, abs(sf.x) + abs(sf.y) + 2.5 * min(abs(sf.x), abs(sf.y)));
	col = mix(col, c_foam, star * step(0.62, hash(cell + 9.0)) * step(0.28, edge));

	// the road of light, in broken bars that widen toward the eye
	float ry = al - 0.10;
	float gw = (0.10 + 0.34 * max(ry, 0.0)) * (0.60 + 0.40 * sin(al * 31.0 + TIME * 2.6));
	float bar = smoothstep(0.10, 0.22, sin(al * 38.0 + TIME * 1.9 + 0.6 * sin(ac * 5.0))) * smoothstep(gw + 0.01, gw - 0.01, abs(ac)) * step(0.0, ry);
	col = mix(col, mix(c_light, c_sky, 0.45), bar * 0.95);

	// the moon, trembling with the water
	float am = clamp(grow, 0.0, 1.0) * (1.0 - dry);
	vec2 q = vec2(ac + 0.005 * sin(al * 24.0 + TIME * 2.3) + 0.003 * sin(al * 51.0 - TIME * 3.7), al + 0.16);
	float MR = 0.40 * am + 0.001;
	float mr = length(q * vec2(1.0, 0.94));
	float ma = fwidth(mr) + 0.002;
	col = mix(col, night, smoothstep(MR + 0.10, MR + 0.09, mr));
	col = mix(col, c_sky, smoothstep(0.010, 0.005, abs(mr - MR - 0.050)));
	vec3 no = vec3(q.x, -q.y, sqrt(max(MR * MR - dot(q, q), 0.0))) / MR;
	vec3 mc = moon_paint(no, no, 1.0, c_foam, mix(c_light, c_mid, 0.25), c_deep, c_light);
	col = mix(col, mc, smoothstep(MR + ma, MR - ma, mr));

	// one ripple opening from under the moon
	float k = fract(TIME * 0.22 + seed);
	float rip = smoothstep(0.014 + aa, 0.006, abs(length(q) - MR - 0.10 - k * 0.45)) * (1.0 - k);
	col = mix(col, c_light, rip * 0.8);

	// the phases round the rim
	float seg = th / 6.28318 * 8.0;
	float id = mod(floor(seg + 0.5), 8.0);
	float ta = (seg - floor(seg + 0.5)) * 6.28318 / 8.0;
	vec2 c = vec2(sin(ta) * r, cos(ta) * r - (R - 0.125)) / 0.058;
	float cr = length(c);
	float ph = 1.0 - abs(id - 4.0) / 4.0;
	float lim = cos(3.14159 * ph) * sqrt(max(1.0 - c.y * c.y, 0.0));
	float lit = (id < 4.5 ? step(lim, c.x) : step(lim, -c.x)) * step(0.01, ph);
	float caa = fwidth(cr) + 0.01;
	float small = smoothstep(0.75, 0.95, am);
	col = mix(col, c_sky, smoothstep(1.28 + caa, 1.28, cr) * small);
	col = mix(col, mix(c_ink, c_foam, lit), smoothstep(1.0 + caa, 1.0, cr) * small);

	// rim: pale water, a gold line, ink
	col = mix(col, c_light, smoothstep(0.050, 0.044, edge));
	col = mix(col, c_foam, smoothstep(0.034, 0.030, edge));
	col = mix(col, c_ink, smoothstep(0.018 + aa, 0.018, edge));
	ALBEDO = col;
	ALPHA = m * mix(0.96, 0.55, dry);
}
