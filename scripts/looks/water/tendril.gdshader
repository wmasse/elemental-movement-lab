shader_type spatial;
// ALPHA is written so these draw in the transparent pass, after the screen-space ink:
// the rope keeps its own thin drawn outline instead of being swallowed by the post lines.
render_mode unshaded, cull_disabled, depth_draw_always, blend_mix;
// A living water tendril: a tube bent along a cubic Bezier entirely in the vertex shader.
// The node sits at the world origin, so model space is world space.

uniform vec3 p0;
uniform vec3 p1;
uniform vec3 p2;
uniform vec3 p3;
uniform vec3 ref_dir = vec3(1.0, 0.0, 0.0);
uniform float len = 10.0;
uniform float r_hand = 0.15;
uniform float r_tip = 0.065;
uniform float thick = 1.0;
uniform float flow = 0.0;      // metres the water has travelled along the rope
uniform float wob_amp = 0.1;
uniform float wob_t = 0.0;
uniform float bulge = 0.35;
uniform float bulge_k = 1.2;
uniform float zip = 0.0;
uniform float outline = 0.0;
// A strand is a thin second rope wound round the main one (helix_r > 0); the main rope has helix_r = 0.
uniform float helix_r = 0.0;
uniform float helix_k = 1.0;
uniform float helix_ph = 0.0;
uniform float pale = 0.0;      // 0 = cobalt body, 1 = light strand
uniform float far_k = 9.0;     // beyond this many metres the rope is drawn thicker, so it holds its width end-on
uniform vec2 lens_fade = vec2(0.8, 5.5);   // m from the lens: no rope .. full rope (first person: it starts at the hand)
uniform float ink_min = 0.022;
uniform vec3 c_deep : source_color = vec3(0.04, 0.15, 0.56);
uniform vec3 c_mid : source_color = vec3(0.07, 0.37, 0.92);
uniform vec3 c_light : source_color = vec3(0.36, 0.78, 0.98);
uniform vec3 c_foam : source_color = vec3(0.86, 0.97, 1.0);
uniform vec3 c_ink : source_color = vec3(0.02, 0.06, 0.26);

varying float v_s;
varying float v_b;
varying vec3 v_tan;

vec3 bez(float t) {
	float u = 1.0 - t;
	return u * u * u * p0 + 3.0 * u * u * t * p1 + 3.0 * u * t * t * p2 + t * t * t * p3;
}

vec3 dbez(float t) {
	float u = 1.0 - t;
	return 3.0 * u * u * (p1 - p0) + 6.0 * u * t * (p2 - p1) + 3.0 * t * t * (p3 - p2);
}

float hash(vec2 p) {
	return fract(sin(dot(p, vec2(127.1, 311.7))) * 43758.5453);
}

void vertex() {
	// Rings are packed at both ends so the caps stay round whatever the rope length.
	float k = UV.y;
	float L = max(len, 0.05);
	float cap_a = min(0.3 / L, 0.3);
	float cap_b = min(0.7 / L, 0.3);
	float t;
	if (k < 0.12) {
		t = k / 0.12 * cap_a;
	} else if (k > 0.8) {
		t = 1.0 - (1.0 - k) / 0.2 * cap_b;
	} else {
		t = mix(cap_a, 1.0 - cap_b, (k - 0.12) / 0.68);
	}
	vec3 c = bez(t);
	vec3 T = normalize(dbez(t) + vec3(0.0, 1e-4, 0.0));
	vec3 N = normalize(cross(T, ref_dir) + vec3(1e-5));
	vec3 B = cross(T, N);
	float s = t * L;
	float env = sin(3.14159 * t);
	c += (N * sin(s * 0.42 - wob_t * 6.0) + B * sin(s * 0.3 - wob_t * 4.6 + 1.7)) * wob_amp * env;
	c += (N * sin(s * 1.3 + wob_t * 9.0) + B * sin(s * 1.0 - wob_t * 8.0)) * wob_amp * 0.25 * env;

	float r = mix(r_hand, r_tip, pow(t, 0.6));
	float b = pow(0.5 + 0.5 * sin((s - flow) * bulge_k), 5.0);
	float b2 = pow(0.5 + 0.5 * sin((s - flow * 1.6) * bulge_k * 2.7 + 1.0), 8.0);
	r *= 1.0 + bulge * b + bulge * 0.35 * b2;
	float d_tip = L * (1.0 - t);
	float d_hand = s;
	r *= 1.0 + 1.1 * smoothstep(0.55, 0.16, d_tip);          // blob head
	r *= sqrt(clamp(d_tip / 0.16, 0.0, 1.0));
	r *= 1.0 + 0.35 * smoothstep(0.5, 0.1, d_hand);          // ball of water at the hand
	r *= sqrt(clamp(d_hand / 0.14, 0.0, 1.0));
	r *= thick;
	float dist = length(c - CAMERA_POSITION_WORLD);
	float far = max(1.0, dist / far_k);                       // stay readable far away / seen end-on
	r *= far;
	r *= smoothstep(lens_fade.x, lens_fade.y, dist);                          // a rope whipping past the lens must not fill the screen
	if (helix_r > 0.0) {
		// wound round the main rope, joining it at both ends; unwinds a little with the flow
		float ha = s * helix_k + helix_ph - flow * 0.35;
		float henv = smoothstep(0.0, 1.2, d_hand) * smoothstep(0.0, 1.6, d_tip);
		float hr = helix_r * sqrt(far) * henv * (1.0 + bulge * b);
		c += (N * cos(ha) + B * sin(ha)) * hr;
	}
	float a = UV.x * 6.28318;
	vec3 n = N * cos(a) + B * sin(a);
	float ow = outline * max(ink_min, dist * 0.0019) * step(0.001, r);
	VERTEX = c + n * (r + ow);
	NORMAL = n;
	v_s = s;
	v_b = b;
	v_tan = (VIEW_MATRIX * vec4(T, 0.0)).xyz;
}

void fragment() {
	if (outline > 0.5) {
		if (FRONT_FACING) {
			discard;
		}
		ALBEDO = c_ink;
		ALPHA = 1.0;
	} else {
		if (!FRONT_FACING) {
			discard;
		}
		vec3 n = normalize(NORMAL);
		// Shade across the rope's width, not by true facing: looking along the rope (the
		// player's usual view) would otherwise turn the whole thing into pale edge colour.
		vec3 tv = normalize(v_tan);
		vec3 vv = normalize(VIEW);
		vec3 vp = vv - tv * dot(vv, tv);
		vp = length(vp) > 0.05 ? normalize(vp) : vv;
		float ndv = clamp(dot(n, vp), 0.0, 1.0);
		float s = v_s - flow;
		float u = UV.x;
		// washes: dark core, cobalt body, pale edge
		vec3 col = c_deep;
		col = mix(col, c_mid, smoothstep(0.86, 0.82, ndv));
		// Seen end-on (the player's own view of a zip) nearly all of the tube is 'edge': keep it cobalt
		// there, or the rope turns into a pale stub.
		float endon = smoothstep(0.7, 0.96, abs(dot(vv, tv)));
		col = mix(col, c_light, smoothstep(0.50, 0.46, ndv) * (1.0 - 0.8 * endon));
		// a broad band of lighter water winding along the rope and carried by the flow:
		// this is what shows the stream moving when the rope is seen end-on
		float wind = fract(u + s * 0.115 + 0.05 * sin(s * 0.9));
		float wband = smoothstep(0.0, 0.03, wind) * smoothstep(0.34, 0.31, wind);
		col = mix(col, mix(c_mid, c_light, 0.5), wband * smoothstep(0.22, 0.3, ndv) * 0.7 * (1.0 - pale));
		col = mix(col, c_foam, smoothstep(0.31, 0.325, wind) * smoothstep(0.36, 0.345, wind) * smoothstep(0.3, 0.4, ndv) * 0.7);
		col = mix(col, mix(c_light, c_foam, 0.35), pale * (1.0 - 0.7 * endon));
		// current lines spiralling along the rope
		float sw = abs(fract(u * 2.0 + s * 0.21 + 0.06 * sin(s * 1.3)) - 0.5);
		float line = smoothstep(0.06, 0.035, sw) * smoothstep(0.42, 0.55, ndv);
		col = mix(col, mix(c_mid, c_light, 0.55), line * 0.85);
		// bubbles of different sizes carried by the flow
		vec2 bp = vec2(u * 5.0, s * 1.6 + 0.3 * u);
		vec2 cell = floor(bp);
		vec2 f = fract(bp) - 0.5;
		float hsh = hash(cell);
		vec2 off = vec2(hash(cell + 3.1), hash(cell + 7.7)) * 0.4 - 0.2;
		float br = mix(0.08, 0.26, hash(cell + 1.3)) * step(0.55, hsh);
		float bd = length((f - off) * vec2(1.0, 1.6));
		float bub = smoothstep(br, br - 0.03, bd) * smoothstep(br - 0.11, br - 0.07, bd);
		col = mix(col, c_light, bub * smoothstep(0.5, 0.6, ndv));
		// travelling bulges carry lighter water (bright pulses when zipping)
		col = mix(col, c_light, smoothstep(0.45, 0.8, v_b) * smoothstep(0.5, 0.6, ndv) * 0.3);
		// zipping: bright pulses race toward the anchor
		col = mix(col, mix(c_light, c_foam, 0.5), zip * smoothstep(0.72, 0.8, v_b) * smoothstep(0.35, 0.45, ndv));
		// drawn highlight: broken glossy streak that flows with the water
		vec3 l = normalize(vec3(-0.45, 0.75, 0.5));
		float h = dot(n, l);
		float d = fract(s * 0.33 + 0.15 * sin(s * 0.7));
		float dm = smoothstep(0.0, 0.1, d) * smoothstep(0.72, 0.55, d);
		col = mix(col, c_foam, smoothstep(0.0, 0.02, h - mix(1.01, 0.88, dm)));
		float d2 = fract(s * 0.6 + 0.4);
		float dm2 = smoothstep(0.0, 0.12, d2) * smoothstep(0.34, 0.2, d2);
		float band2 = smoothstep(0.0, 0.015, 0.045 * dm2 - abs(h - 0.56));
		col = mix(col, c_foam, band2 * 0.85);
		ALBEDO = col;
		ALPHA = 1.0;
	}
}
