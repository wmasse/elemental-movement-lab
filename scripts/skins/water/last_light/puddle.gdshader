shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// "Last Light": a pool of night sea with the lit lighthouse standing on its head in it. The reflection
// always points at whoever is looking. Same uniforms as looks/water/puddle.gdshader.
uniform float grow = 1.0;
uniform float dry = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.045, 0.21, 0.27);
uniform vec3 c_mid : source_color = vec3(0.10, 0.50, 0.54);
uniform vec3 c_light : source_color = vec3(0.42, 0.83, 0.76);
uniform vec3 c_sky : source_color = vec3(1.0, 0.90, 0.52);
uniform vec3 c_foam : source_color = vec3(0.97, 0.97, 0.88);
uniform vec3 c_ink : source_color = vec3(0.025, 0.085, 0.12);
uniform vec3 c_red : source_color = vec3(0.80, 0.24, 0.18);
varying flat vec2 v_to;

void vertex() {
	// which way the eye is, in the pool's own plane (UV.x runs along x, UV.y along z)
	vec3 d = (inverse(MODEL_MATRIX) * vec4(CAMERA_POSITION_WORLD, 1.0)).xyz;
	v_to = length(d.xz) > 0.01 ? normalize(d.xz) : vec2(0.0, 1.0);
}

float ripple(vec2 p, vec2 c, float phase, float aa) {
	float k = fract(TIME * 0.24 + phase);
	float rad = k * 0.5 + 0.03;
	float w = 0.012 * (1.0 - k) + 0.004;
	return smoothstep(w + aa, w, abs(length(p - c) - rad)) * (1.0 - k) * smoothstep(0.0, 0.08, k);
}

void fragment() {
	vec2 p0 = (UV - 0.5) * 2.4;          // 1.0 = collision radius
	vec2 p = p0 + 0.035 * vec2(sin(p0.y * 5.0 + seed), sin(p0.x * 4.3 + seed * 1.7));
	float r = length(p);
	float th = atan(p.y, p.x);
	float R = 0.90 + 0.055 * sin(th * 3.0 + seed) + 0.035 * sin(th * 5.0 + seed * 2.3) + 0.02 * sin(th * 9.0 - seed);
	R *= grow * (1.0 - 0.8 * dry);
	float aa = fwidth(r) * 1.3 + 0.0005;
	float m = smoothstep(R + aa, R - aa, r);
	float edge = R - r;

	// long slow swell lines across the view
	float al = dot(p0, v_to);                          // + toward the eye
	float ac = dot(p0, vec2(-v_to.y, v_to.x));
	float swell = sin(al * 17.0 + 1.6 * sin(ac * 3.0 + TIME * 0.7) + TIME * 1.3);
	vec3 col = mix(c_deep, mix(c_deep, c_mid, 0.55), smoothstep(0.25, 0.35, swell));
	col = mix(col, c_mid, smoothstep(0.24, 0.18, edge + 0.04 * sin(th * 4.0 + seed * 3.0)));

	// the beam going round on the water, from the lamp
	vec2 lp = vec2(ac, al - 0.56);
	float la = atan(lp.x, lp.y) - TIME * 0.9;
	float wedge = abs(atan(sin(la), cos(la)));
	col = mix(col, mix(c_mid, c_sky, 0.62), smoothstep(0.25, 0.22, wedge) * step(0.0, edge) * 0.75);

	// the lighthouse, upside down, broken by the swell
	float x = ac + 0.016 * sin(al * 24.0 + TIME * 2.6) + 0.007 * sin(al * 51.0 - TIME * 4.0);
	float y = (al + 0.08) / 0.84;                      // 0 foot (where he stands), 1 top of the roof
	float ax = abs(x);
	float aw = fwidth(x) + 0.002;
	float tower = smoothstep(0.0, 0.01, y) * step(y, 0.74);
	float tw = mix(0.185, 0.115, y / 0.74);
	vec3 tc = fract(y * 3.4 + 0.08) < 0.5 ? c_foam : c_red;
	tc = mix(tc, tc * 0.62, smoothstep(0.02, 0.03, x / max(tw, 0.01) * 0.1));   // shaded side
	float tmask = tower * smoothstep(tw + aw, tw - aw, ax);
	col = mix(col, c_ink, tower * smoothstep(tw + 0.022 + aw, tw + 0.022 - aw, ax));
	col = mix(col, tc, tmask);
	float gal = step(0.74, y) * step(y, 0.775);
	col = mix(col, c_ink, gal * smoothstep(0.180 + aw, 0.180 - aw, ax));
	float room = step(0.775, y) * step(y, 0.885);
	col = mix(col, c_sky, room * smoothstep(0.110 + aw, 0.110 - aw, ax));
	float roof = step(0.885, y) * step(y, 1.0);
	float rw = mix(0.175, 0.0, (y - 0.885) / 0.115);
	col = mix(col, c_red, roof * smoothstep(rw + aw, rw - aw, ax));
	// glitter: the light runs out toward the eye in broken bars
	float ry = al - 0.60;
	float gw = (0.10 + 0.26 * abs(ry)) * (0.55 + 0.45 * sin(al * 37.0 + TIME * 3.1));
	float bar = smoothstep(0.35, 0.5, sin(al * 46.0 + TIME * 2.2)) * smoothstep(gw + aw, gw - aw, ax) * smoothstep(0.62, 0.1, abs(ry));
	col = mix(col, c_sky, bar * (1.0 - tmask) * step(ax, 1.0) * 0.9);

	float rp = ripple(p, vec2(0.45, -0.3), 0.0, aa) + ripple(p, vec2(-0.5, 0.25), 0.47, aa) + ripple(p, vec2(0.0), 0.5 + seed, aa) * step(grow, 0.999);
	col = mix(col, c_foam, clamp(rp, 0.0, 1.0) * 0.7);
	// a lace of foam at the rim, a pale line and the ink
	float lace = abs(sin(th * 11.0 + seed + 0.5 * sin(TIME * 0.8 + th * 3.0)));
	col = mix(col, c_light, smoothstep(0.100, 0.092, edge));
	col = mix(col, c_foam, smoothstep(0.045 + 0.045 * lace, 0.040 + 0.045 * lace, edge));
	col = mix(col, c_ink, smoothstep(0.022 + aa, 0.022, edge));
	ALBEDO = col;
	ALPHA = m * mix(0.95, 0.55, dry);
}
