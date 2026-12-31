shader_type spatial;
render_mode unshaded, cull_disabled, depth_draw_never, blend_mix;
// A drawn pool: irregular soft edge with an ink line and a pale meniscus, two layers of
// blue, sky sheen that shifts with the view, ripple rings that open and fade.
uniform float grow = 1.0;
uniform float dry = 0.0;
uniform float seed = 0.0;
uniform vec3 c_deep : source_color = vec3(0.05, 0.19, 0.62);
uniform vec3 c_mid : source_color = vec3(0.08, 0.38, 0.90);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_sky : source_color = vec3(0.74, 0.90, 1.0);
uniform vec3 c_foam : source_color = vec3(0.90, 0.98, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.07, 0.28);
varying vec3 v_view_w;

void vertex() {
	vec3 wp = (MODEL_MATRIX * vec4(VERTEX, 1.0)).xyz;
	v_view_w = normalize(CAMERA_POSITION_WORLD - wp);
}

float blobs(vec2 q) {
	return 0.5 + 0.25 * (sin(q.x * 1.7 + sin(q.y * 1.3) * 1.2) + sin(q.y * 2.1 - sin(q.x * 0.9 + 1.0) * 1.4));
}

float ripple(vec2 p, vec2 c, float phase, float aa) {
	float k = fract(TIME * 0.28 + phase);
	float rad = k * 0.42 + 0.03;
	float d = abs(length(p - c) - rad);
	float w = 0.012 * (1.0 - k) + 0.004;
	return smoothstep(w + aa, w, d) * (1.0 - k) * smoothstep(0.0, 0.08, k);
}

void fragment() {
	vec2 p = (UV - 0.5) * 2.4;          // 1.0 = collision radius
	p += 0.035 * vec2(sin(p.y * 5.0 + seed), sin(p.x * 4.3 + seed * 1.7));
	float r = length(p);
	float th = atan(p.y, p.x);
	float R = 0.90 + 0.055 * sin(th * 3.0 + seed) + 0.035 * sin(th * 5.0 + seed * 2.3) + 0.02 * sin(th * 9.0 - seed);
	R *= grow * (1.0 - 0.8 * dry);
	float aa = fwidth(r) * 1.3 + 0.0005;
	float m = smoothstep(R + aa, R - aa, r);
	float edge = R - r;                 // distance in from the rim

	vec3 col = c_mid;
	// deeper centre, with a wandering boundary
	float deepm = smoothstep(0.34, 0.38, edge + 0.05 * sin(th * 4.0 + seed * 3.0 + TIME * 0.4));
	col = mix(col, c_deep, deepm * 0.85);
	// second layer of blue, offset
	float l2 = blobs(p * 3.1 + vec2(seed, -seed) + TIME * 0.05);
	col = mix(col, mix(c_mid, c_light, 0.35), smoothstep(0.62, 0.66, l2) * 0.6);
	// sky sheen: pale shapes that slide as the camera moves
	vec2 q = p * 2.0 + v_view_w.xz * 1.6 + vec2(seed * 0.7, seed * 1.3);
	float sh = blobs(q + vec2(TIME * 0.04, 0.0));
	float grazing = 1.0 - clamp(v_view_w.y, 0.0, 1.0);
	float thr = mix(0.80, 0.60, grazing);
	col = mix(col, c_sky, smoothstep(thr, thr + 0.03, sh) * 0.85);
	col = mix(col, c_foam, smoothstep(thr + 0.14, thr + 0.16, sh));
	// ripple rings
	float rp = ripple(p, vec2(0.25, -0.1) + 0.1 * vec2(sin(seed), cos(seed)), 0.0, aa)
		+ ripple(p, vec2(-0.3, 0.25), 0.37, aa)
		+ ripple(p, vec2(-0.05, -0.38), 0.71, aa)
		+ ripple(p, vec2(0.0, 0.0), 0.5 + seed, aa) * step(grow, 0.999);
	col = mix(col, c_foam, clamp(rp, 0.0, 1.0) * 0.9);
	// meniscus and ink line
	col = mix(col, c_light, smoothstep(0.075, 0.065, edge));
	col = mix(col, c_foam, smoothstep(0.045, 0.040, edge) * smoothstep(0.022, 0.028, edge) * (0.5 + 0.5 * sin(th * 6.0 + seed + TIME * 0.7)));
	col = mix(col, c_ink, smoothstep(0.022 + aa, 0.022, edge));
	ALBEDO = col;
	ALPHA = m * mix(0.9, 0.55, dry);
}
